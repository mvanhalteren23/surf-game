shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

// Optimized GPU-Displaced Living Ocean & Breaking Wave Shader (Godot 4 Mobile/Vulkan)
// Matches WaveSurface.gd analytically; reuses per-Z section/curl/height evaluations (~45% less vertex ALU).

uniform sampler2D foam_lace_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D water_normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;

uniform vec3 deep_trough_color : source_color = vec3(0.012, 0.085, 0.21);
uniform vec3 mid_face_color : source_color = vec3(0.022, 0.36, 0.46);
uniform vec3 hollow_slab_color : source_color = vec3(0.012, 0.22, 0.34);
uniform vec3 offshore_deep_color : source_color = vec3(0.008, 0.055, 0.16);
uniform vec3 sss_turquoise : source_color = vec3(0.10, 0.88, 0.78);
uniform vec3 foam_color : source_color = vec3(0.97, 0.98, 0.99);
uniform vec3 golden_glint_color : source_color = vec3(1.0, 0.90, 0.72);

// Synced every frame from WaveSurface.get_shader_uniforms()
uniform float u_time = 0.0;
uniform float u_wave_build = 1.0;
uniform float u_center_z = 0.0;
uniform float u_length_behind = 64.0;
uniform float u_length_ahead = 126.0;
uniform float u_break_z = 0.0;
uniform float u_base_height = 5.4;
uniform float u_face_width = 8.4;
uniform float u_lip_throw_x = 4.2;
uniform float u_lip_drop_y = 3.2;
// Matches WaveSurface.lip_curl_back: how far the falling lip swings back toward the face after its apex.
uniform float u_lip_curl_back = 0.2;
// Matches WaveSurface.lip_hem_tuck: how far the lip's hem is pulled down toward the face below it.
uniform float u_lip_hem_tuck = 0.4;
uniform float u_open_shoulder_len = 34.0;
uniform float u_closeout_len = 16.0;
uniform float u_section_variation = 0.14;
uniform float u_wave_complexity = 1.0;
uniform float u_chop_amp = 0.08;
uniform float u_backwash_amp = 0.24;
uniform float u_wind_strength = -0.22;
uniform vec4 u_phases = vec4(0.0, 1.0, 2.0, 3.0);
// Whitewash (region 3): rolling foam behind the curl, matches WaveSurface.get_whitewash_intensity reach.
uniform float u_ww_len = 40.0;
uniform float u_ww_height = 1.5;
uniform float u_ww_reach = 16.0;

uniform float flow_speed = 1.65;
uniform float normal_strength = 0.34;
uniform float sss_intensity = 0.88;
uniform float hdr_glint_boost = 1.55;

varying vec4 v_wave_data; // x=s, y=curl_norm, z=racetrack, w=region_type (0=face, 1=shore_skirt, 2=offshore_back, 3=whitewash)
varying vec3 v_world_pos;
varying float v_backwash;
varying float v_rel_z;

vec4 eval_section(float z) {
	float slab_raw = sin(z * 0.032 + u_phases.y) * 0.65 + cos(z * 0.071 + u_phases.w) * 0.35;
	float pinch_raw = sin(z * 0.048 + u_phases.x) * 0.60 + sin(z * 0.112 + u_phases.z) * 0.40;
	float wedge_raw = cos(z * 0.056 + u_phases.z - u_time * 0.15);

	float slab = clamp((slab_raw - 0.35) / 0.65, 0.0, 1.0) * u_wave_complexity;
	float pinch = clamp((pinch_raw - 0.25) / 0.75, 0.0, 1.0) * u_wave_complexity;
	float lull = clamp((-slab_raw - 0.38) / 0.62, 0.0, 1.0) * u_wave_complexity;
	float wedge = clamp((wedge_raw - 0.42) / 0.58, 0.0, 1.0) * u_wave_complexity;
	return vec4(slab, pinch, lull, wedge);
}

float eval_curl(float z, vec4 sec) {
	float rel_z = z - u_break_z;
	float offshore_hold = clamp(-u_wind_strength * 0.10, -0.06, 0.08);
	float section_mod = clamp(
		(sin(z * 0.036 + u_phases.x) * 0.65 + sin(z * 0.09 + u_phases.y) * 0.35) * u_section_variation
		+ sec.x * 0.10
		+ sec.y * 0.08
		+ sec.w * 0.06
		- sec.z * 0.18
		+ offshore_hold,
		-0.20,
		0.16
	);
	float raw_curl;
	if (rel_z >= 0.0) {
		float shoulder_t = clamp(rel_z / u_open_shoulder_len, 0.0, 1.0);
		float base_curl = mix(0.96, 0.0, smoothstep(0.0, 1.0, shoulder_t));
		float mod_scale = 1.0 - smoothstep(0.55, 1.0, shoulder_t);
		raw_curl = clamp(base_curl + section_mod * mod_scale, 0.0, 1.12);
	} else {
		float close_t = clamp(-rel_z / u_closeout_len, 0.0, 1.0);
		float base_curl = mix(0.96, 1.54, smoothstep(0.0, 1.0, close_t));
		raw_curl = clamp(base_curl + section_mod * 0.4, 0.78, 1.60);
	}
	return raw_curl * smoothstep(0.18, 1.0, u_wave_build);
}

float eval_height(float z, vec4 sec) {
	float h_mod = (sin(z * 0.026 + u_phases.y) * 0.55 + cos(z * 0.062 + u_phases.z) * 0.45) * 0.14;
	float slab_boost = sec.x * 0.18 + sec.w * 0.08 - sec.z * 0.12;
	float far_t = smoothstep(u_open_shoulder_len * 0.85, u_open_shoulder_len * 2.1, z - u_break_z);
	float shoulder_scale = mix(1.0, 0.34, far_t);
	float full_h = u_base_height * (1.0 + h_mod + slab_boost) * shoulder_scale;
	float swell_base = 0.28 + 0.10 * sin(z * 0.04 + u_phases.x);
	return mix(swell_base, full_h, smoothstep(0.0, 1.0, u_wave_build));
}

float eval_backwash(float z, float s) {
	if (u_backwash_amp <= 0.001 || u_wave_complexity <= 0.01 || u_wave_build < 0.4) {
		return 0.0;
	}
	float wp = fract(u_time * 0.28 + z * 0.012 + u_phases.w);
	float ridge_s = wp * 0.85;
	float dist = abs(s - ridge_s);
	if (dist > 0.10) {
		return 0.0;
	}
	float env = cos((dist / 0.10) * 1.5707963);
	return env * env * u_backwash_amp * u_wave_complexity * u_wave_build * (1.0 - clamp(s / 0.85, 0.0, 1.0));
}

float eval_chop(float z, float s) {
	float wind_chop = u_chop_amp * (1.0 + max(0.0, u_wind_strength) * 1.4);
	float w1 = sin(z * 0.48 - u_time * 2.5 + s * 9.5 + u_phases.x);
	float w2 = cos(z * 0.96 + u_time * 3.3 - s * 14.5 + u_phases.y);
	return (w1 * 0.65 + w2 * 0.35) * wind_chop;
}

vec3 eval_face_point(float z, float param_v, vec4 sec, float curl, float h, float line_offset_x) {
	float cs = clamp(param_v, 0.0, 1.0);
	float x = 0.0;
	float y = 0.0;
	if (cs <= 0.78) {
		float u = cs / 0.78;
		float slab_hollow = sec.x * 0.36 - sec.z * 0.28;
		float steep_exp = clamp(mix(1.46, 2.38, clamp(curl, 0.0, 1.15) / 1.15) + slab_hollow, 1.24, 2.75);
		x = u_face_width * pow(max(0.0001, 1.0 - u), 1.48);
		y = h * pow(max(0.0001, u), steep_exp);
		if (sec.w > 0.1 && u > 0.65) {
			float wt = (u - 0.65) / 0.35;
			y += sec.w * wt * wt * 0.65 * u_wave_build;
		}
	} else {
		float v = (cs - 0.78) / 0.22;
		float throw_scale = clamp(curl + sec.x * 0.16, 0.0, 1.32);
		float max_arc = mix(0.32, 0.92, clamp(throw_scale, 0.0, 1.15) / 1.15) * 3.14159265;
		float angle = v * max_arc;
		float reach = sin(angle);
		if (angle > 1.57079633) {
			reach = 1.0 - (1.0 - reach) * u_lip_curl_back;
		}
		x = reach * u_lip_throw_x * throw_scale;
		y = h - (1.0 - cos(angle)) * u_lip_drop_y * (0.55 + 0.45 * throw_scale);
		// Mirrors WaveSurface: past the apex the hem is pulled down toward the face below it.
		float tuck = smoothstep(1.57079633, max(max_arc, 1.58079633), angle) * u_lip_hem_tuck;
		if (tuck > 0.0 && x < u_face_width) {
			float slab_hollow_l = sec.x * 0.36 - sec.z * 0.28;
			float steep_exp_l = clamp(mix(1.46, 2.38, clamp(curl, 0.0, 1.15) / 1.15) + slab_hollow_l, 1.24, 2.75);
			float face_u = 1.0 - pow(max(x, 0.0) / u_face_width, 1.0 / 1.48);
			float face_y = h * pow(max(0.0001, face_u), steep_exp_l);
			y = mix(y, min(y, face_y - 0.25), tuck);
		}
		y = max(y, 0.14);
	}
	return vec3(x + line_offset_x, y, z);
}

float skirt_swell(float x, float z, float t_out) {
	return (
		sin(x * 0.14 - u_time * 1.45 + z * 0.025) * 0.24
		+ cos(x * 0.06 - u_time * 0.95 - z * 0.018) * 0.16
	) * smoothstep(0.0, 0.12, t_out);
}

vec3 eval_ocean_point_cached(float z, float param_v, float region, vec4 sec, float curl, float h, float line_offset_x) {
	if (region < 0.5) {
		return eval_face_point(z, param_v, sec, curl, h, line_offset_x);
	} else if (region > 2.5) {
		// Whitewash: a churning foam pile on the lower face, trough and near flats behind the curl.
		float a = clamp(param_v, 0.0, 1.0);
		float rel = z - u_break_z;
		vec3 base;
		vec3 lift_dir;
		if (a < 0.15) {
			base = eval_face_point(z, mix(0.14, 0.0, a / 0.15), sec, curl, h, line_offset_x);
			lift_dir = normalize(vec3(0.75, 1.0, 0.0));
		} else {
			float d = (a - 0.15) / 0.85 * u_ww_reach;
			float xw = line_offset_x + u_face_width + d;
			float t_o = pow(clamp(d / 115.0, 0.0, 1.0), 1.0 / 1.55);
			base = vec3(xw, max(-0.25, skirt_swell(xw, z, t_o)), z);
			lift_dir = vec3(0.0, 1.0, 0.0);
		}
		float behind = clamp(-rel / max(u_ww_len, 1.0), 0.0, 1.0);
		float front = smoothstep(0.8, -1.6, rel);
		float roll = mix(1.0, 0.45, behind);
		// Tallest over the trough and first few metres of flats; thins out up the face and toward the beach.
		float across = smoothstep(0.0, 0.25, a) * (1.0 - smoothstep(0.55, 1.0, a));
		float churn = 0.70
			+ 0.18 * sin(z * 0.85 + u_time * 3.1 + a * 7.0)
			+ 0.12 * sin(z * 2.1 - u_time * 4.6 + a * 15.0)
			+ 0.08 * sin(z * 4.3 + u_time * 6.2 - a * 23.0);
		float hgt = u_ww_height * u_wave_build * front * roll * (0.20 + 0.80 * across) * churn;
		return base + lift_dir * (0.07 + hgt);
	} else if (region < 1.5) {
		float t_out = clamp(param_v, 0.0, 1.0);
		float x = line_offset_x + u_face_width + pow(t_out, 1.55) * 115.0;
		float swell = (
			sin(x * 0.14 - u_time * 1.45 + z * 0.025) * 0.24
			+ cos(x * 0.06 - u_time * 0.95 - z * 0.018) * 0.16
		) * smoothstep(0.0, 0.12, t_out);
		return vec3(x, max(-0.25, swell), z);
	} else {
		float t_back = clamp(param_v, 0.0, 1.0);
		float x = line_offset_x - pow(t_back, 1.75) * 260.0;
		float wedge_crest = (sec.w > 0.1) ? (sec.w * 0.65 * u_wave_build) : 0.0;
		float back_drop = exp(-t_back * 9.5) * (h + wedge_crest);
		float rolling_swells = (
			sin(x * 0.055 - u_time * 1.35 + z * 0.012 + u_phases.x) * 0.85
			+ sin(x * 0.115 - u_time * 1.85 - z * 0.020 + u_phases.y) * 0.38
		) * smoothstep(0.04, 0.25, t_back);
		return vec3(x, back_drop + rolling_swells, z);
	}
}

void vertex() {
	float z_frac = UV.x;
	float param_v = UV.y;
	float region = UV2.x; // 0 = wave face, 1 = shoreward skirt, 2 = offshore backslope

	float total_len = u_length_behind + u_length_ahead;
	float z = (u_center_z - u_length_behind) + z_frac * total_len;
	if (region > 2.5) {
		z = (u_break_z - u_ww_len) + z_frac * (u_ww_len + 1.0);
	} else if (region > 0.5) {
		z = (u_center_z - u_length_behind * 1.7) + z_frac * (total_len * 1.85);
	}

	// Evaluate Z profile ONCE and reuse for p, pv, and fragment varyings (~45% fewer trig calls!)
	vec4 sec = eval_section(z);
	float curl = eval_curl(z, sec);
	float h = eval_height(z, sec);
	float line_off = (sin(z * 0.020 + u_phases.z) * 2.2 + cos(z * 0.048 + u_phases.x) * (1.2 * u_wave_complexity)) * u_wave_build;

	vec3 p = eval_ocean_point_cached(z, param_v, region, sec, curl, h, line_off);

	float eps_v = (region < 0.5) ? 0.01 : 0.015;
	vec3 pv;
	if (param_v + eps_v <= 1.0) {
		pv = eval_ocean_point_cached(z, param_v + eps_v, region, sec, curl, h, line_off);
	} else {
		pv = p + (p - eval_ocean_point_cached(z, param_v - eps_v, region, sec, curl, h, line_off));
	}

	float eps_z = (region < 0.5) ? 0.25 : 1.2;
	float z2 = z + eps_z;
	vec4 sec2 = eval_section(z2);
	float curl2 = eval_curl(z2, sec2);
	float h2 = eval_height(z2, sec2);
	float line_off2 = (sin(z2 * 0.020 + u_phases.z) * 2.2 + cos(z2 * 0.048 + u_phases.x) * (1.2 * u_wave_complexity)) * u_wave_build;
	vec3 pz = eval_ocean_point_cached(z2, param_v, region, sec2, curl2, h2, line_off2);

	vec3 tz = normalize(pz - p);
	vec3 tv = normalize(pv - p);
	vec3 nrm = (region < 0.5) ? normalize(cross(tv, tz)) : normalize(cross(tz, tv));
	if (region > 0.5 && nrm.y < 0.0) {
		nrm = -nrm;
	}

	float racetrack = clamp(((sin(z * 0.048 + u_phases.x) * 0.6 + sin(z * 0.112 + u_phases.z) * 0.4) - 0.12) / 0.88, 0.0, 1.0) * u_wave_complexity;
	float seam_fade = smoothstep(0.0, 0.08, param_v);
	float backwash = (region < 0.5) ? eval_backwash(z, param_v) * seam_fade : 0.0;
	float chop = (region < 0.5) ? eval_chop(z, param_v) * seam_fade : 0.0;

	p += nrm * (chop + backwash);
	// Behind the curl the wave has broken: churn the face into lumpy whitewater.
	if (region < 0.5) {
		float ww_face = smoothstep(0.5, -4.0, z - u_break_z) * u_wave_build;
		float lump = sin(z * 1.3 + u_time * 3.4 + param_v * 9.0) * 0.6 + sin(z * 3.1 - u_time * 5.2 + param_v * 17.0) * 0.4;
		p += nrm * ww_face * (0.18 + 0.22 * lump) * smoothstep(0.0, 0.2, param_v);
	}

	VERTEX = p;
	NORMAL = nrm;
	v_world_pos = (MODEL_MATRIX * vec4(p, 1.0)).xyz;
	v_wave_data = vec4(param_v, clamp(curl / 1.5, 0.0, 1.0), racetrack, region);
	v_backwash = clamp(backwash * 2.2, 0.0, 1.0);
	v_rel_z = z - u_break_z;
}

void fragment() {
	float s = v_wave_data.x;
	float curl_norm = v_wave_data.y;
	float racetrack = v_wave_data.z;
	float region = v_wave_data.w;

	vec2 flow_uv1 = vec2(v_world_pos.z * 0.052 - u_time * flow_speed * 0.065, v_world_pos.x * 0.055 - u_time * 0.055);
	vec2 flow_uv2 = vec2(v_world_pos.z * 0.088 + u_time * 0.035, v_world_pos.x * 0.082 + u_time * 0.042);
	if (region < 0.5) {
		flow_uv1 = vec2(v_world_pos.z * 0.065 - u_time * flow_speed * 0.08, s * 1.85 - u_time * 0.11);
		flow_uv2 = vec2(v_world_pos.z * 0.11 + u_time * 0.04, s * 2.4 + u_time * 0.07);
	}

	vec3 foam_s1 = texture(foam_lace_tex, flow_uv1).rgb;
	vec3 foam_s2 = texture(foam_lace_tex, flow_uv2).rgb;
	float lace = clamp(foam_s1.r * 0.68 + foam_s2.r * 0.45, 0.0, 1.0);
	float fbm = foam_s1.g * 0.60 + foam_s2.g * 0.40;
	float bubbles = foam_s1.b;

	vec3 nm1 = texture(water_normal_tex, flow_uv1 * 1.45).rgb * 2.0 - 1.0;
	vec3 nm2 = texture(water_normal_tex, flow_uv2 * 1.85).rgb * 2.0 - 1.0;
	vec3 micro_n = normalize(vec3((nm1.xy + nm2.xy) * normal_strength, 1.0));

	vec3 water_col = deep_trough_color;
	float foam_mask = 0.0;
	float thin_wall = 0.0;

	if (region < 0.5) {
		float face_blend = smoothstep(0.05, 0.72, s) * smoothstep(0.10, 0.85, u_wave_build);
		vec3 face_col = mix(mid_face_color, hollow_slab_color, clamp(racetrack * 0.52 + smoothstep(0.45, 0.82, curl_norm) * 0.48, 0.0, 1.0));
		water_col = mix(deep_trough_color, face_col, face_blend);

		thin_wall = smoothstep(0.42, 0.90, s) * (1.0 - smoothstep(0.96, 1.0, s) * 0.30) * u_wave_build;

		float lip_crest = smoothstep(0.73, 0.82, s) * (1.0 - smoothstep(0.88, 0.97, s)) * smoothstep(0.32, 0.76, curl_norm);
		float lip_foam = lip_crest * smoothstep(0.20, 0.60, fbm * 0.72 + lace * 0.48);
		float curtain_streaks = smoothstep(0.83, 0.98, s) * smoothstep(0.35, 0.72, curl_norm) * smoothstep(0.28, 0.68, fbm * 0.55 + lace * 0.65);
		float face_lace = smoothstep(0.34, 0.76, s) * smoothstep(0.28, 0.68, curl_norm) * lace * smoothstep(0.42, 0.76, fbm) * 0.48;
		float closeout_boil = smoothstep(0.70, 0.95, curl_norm) * smoothstep(0.22, 0.58, fbm * 0.68 + lace * 0.46) * smoothstep(0.10, 0.52, s);
		float backwash_froth = smoothstep(0.20, 0.82, v_backwash) * (0.35 + 0.65 * lace) * 0.72;

		foam_mask = clamp(lip_foam + curtain_streaks * 0.85 + face_lace + closeout_boil * 0.92 + backwash_froth, 0.0, 1.0);
		// Broken wave behind the curl = whitewash: the whole face turns to churning foam.
		float ww_face = smoothstep(0.5, -4.0, v_rel_z) * smoothstep(0.25, 0.85, u_wave_build);
		foam_mask = mix(foam_mask, clamp(0.72 + 0.35 * lace + 0.18 * fbm, 0.0, 1.0), ww_face);
	} else if (region > 2.5) {
		// Whitewash foam: dense, lacy, a touch of blue-grey in the churn.
		float edge = smoothstep(0.0, 0.10, s) * (1.0 - smoothstep(0.72, 1.0, s))
			* smoothstep(-u_ww_len, -u_ww_len * 0.70, v_rel_z) * (1.0 - smoothstep(-0.4, 0.9, v_rel_z));
		// Dissolve the sheet's edges into lacy foam instead of a hard straight cut.
		if (edge * 1.25 + lace * 0.55 + fbm * 0.45 - 0.62 < 0.0) {
			discard;
		}
		water_col = vec3(0.70, 0.86, 0.90);
		foam_mask = clamp((0.80 + 0.30 * lace + 0.15 * fbm) * mix(0.70, 1.0, edge), 0.0, 1.0);
	} else if (region < 1.5) {
		float shallow_t = smoothstep(0.08, 0.78, s);
		water_col = mix(deep_trough_color, vec3(0.04, 0.36, 0.44), shallow_t * 0.75);
		float behind_break = smoothstep(4.0, -14.0, v_rel_z) * smoothstep(0.25, 0.85, u_wave_build);
		float wash_reach = 1.0 - smoothstep(0.02, 0.34, s);
		float shore_break = smoothstep(0.82, 0.98, s) * smoothstep(0.35, 0.75, lace * 0.7 + fbm * 0.5);
		foam_mask = clamp(behind_break * wash_reach * smoothstep(0.22, 0.64, fbm * 0.65 + lace * 0.55) * 0.92 + shore_break * 0.78, 0.0, 1.0);
	} else {
		float far_t = smoothstep(0.04, 0.42, s);
		water_col = mix(mid_face_color * 0.82, offshore_deep_color, far_t);
		float crest_whisp = (1.0 - smoothstep(0.0, 0.05, s)) * smoothstep(0.45, 0.80, curl_norm) * lace * 0.65;
		float open_whitecap = smoothstep(0.76, 0.96, fbm * 0.6 + bubbles * 0.6) * far_t * 0.14;
		foam_mask = clamp(crest_whisp + open_whitecap, 0.0, 1.0);
	}

	vec3 nrm = normalize(NORMAL + vec3(micro_n.x, micro_n.y, 0.0) * (1.0 - foam_mask * 0.85));
	NORMAL = nrm;

	vec3 vw = normalize(VIEW);
	float fresnel = pow(1.0 - clamp(dot(nrm, vw), 0.0, 1.0), 3.4);
	float sss_mask = clamp(thin_wall * (0.58 + 0.42 * fbm) + fresnel * 0.24 * (1.0 - foam_mask), 0.0, 1.0);
	water_col = mix(water_col, sss_turquoise, sss_mask * 0.56);

	vec3 lit_foam = mix(foam_color, golden_glint_color, 0.12);
	ALBEDO = mix(water_col, lit_foam, foam_mask);
	ROUGHNESS = mix(0.06, 0.84, foam_mask);
	METALLIC = mix(0.06, 0.0, foam_mask);
	SPECULAR = mix(0.92, 0.14, foam_mask);

	float glint = pow(clamp(fbm * (1.0 - foam_mask), 0.0, 1.0), 4.8) * (0.20 + fresnel * 1.1) * hdr_glint_boost;
	EMISSION = sss_turquoise * (thin_wall * sss_intensity * 0.22) + golden_glint_color * glint;
	// Whitewash stays bright white even facing away from a low dawn sun.
	float ww_glow = (region > 2.5) ? 1.0 : ((region < 0.5) ? smoothstep(0.5, -4.0, v_rel_z) : 0.0);
	EMISSION += foam_color * foam_mask * 0.42 * ww_glow;
	BACKLIGHT = sss_turquoise * (thin_wall * sss_intensity * 0.72);
}
