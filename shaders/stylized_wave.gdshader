shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

// GPU-Displaced Living Ocean & Breaking Wave Shader (Godot 4 Mobile/Vulkan)
// Matches WaveSurface.gd analytically so CPU surfer physics stays 100% locked to the GPU wave,
// while seamlessly extending into shoreward ocean + whitewater wash and offshore rolling swells.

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
uniform float u_length_behind = 70.0;
uniform float u_length_ahead = 130.0;
uniform float u_break_z = 0.0;
uniform float u_base_height = 5.4;
uniform float u_face_width = 14.5;
uniform float u_lip_throw_x = 4.6;
uniform float u_lip_drop_y = 4.2;
uniform float u_open_shoulder_len = 34.0;
uniform float u_closeout_len = 16.0;
uniform float u_section_variation = 0.30;
uniform float u_wave_complexity = 1.0;
uniform float u_chop_amp = 0.10;
uniform float u_backwash_amp = 0.32;
uniform float u_wind_strength = -0.20;
uniform vec4 u_phases = vec4(0.0, 1.0, 2.0, 3.0);

uniform float flow_speed = 1.65;
uniform float normal_strength = 0.34;
uniform float sss_intensity = 0.88;
uniform float hdr_glint_boost = 1.55;

varying vec4 v_wave_data; // x=s, y=curl_norm, z=racetrack, w=region_type (0=face, 1=shore_skirt, 2=offshore_back)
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
	float offshore_hold = clamp(-u_wind_strength * 0.14, -0.10, 0.12);
	float section_mod = (
		(sin(z * 0.036 + u_phases.x) * 0.65 + sin(z * 0.09 + u_phases.y) * 0.35) * u_section_variation
		+ sec.x * 0.24
		+ sec.y * 0.20
		+ sec.w * 0.14
		- sec.z * 0.30
		+ offshore_hold
	);
	float raw_curl;
	if (rel_z >= 0.0) {
		float shoulder_t = clamp(rel_z / u_open_shoulder_len, 0.0, 1.0);
		float base_curl = mix(1.0, 0.12, smoothstep(0.0, 1.0, shoulder_t));
		raw_curl = clamp(base_curl + section_mod, 0.08, 1.46);
	} else {
		float close_t = clamp(-rel_z / u_closeout_len, 0.0, 1.0);
		float base_curl = mix(1.0, 1.50, smoothstep(0.0, 1.0, close_t));
		raw_curl = clamp(base_curl + section_mod * 0.5, 0.58, 1.62);
	}
	return raw_curl * smoothstep(0.18, 1.0, u_wave_build);
}

float eval_height(float z, vec4 sec) {
	float h_mod = (sin(z * 0.026 + u_phases.y) * 0.55 + cos(z * 0.062 + u_phases.z) * 0.45) * 0.16;
	float slab_boost = sec.x * 0.22 + sec.w * 0.10 - sec.z * 0.15;
	float full_h = u_base_height * (1.0 + h_mod + slab_boost);
	float swell_base = 0.28 + 0.12 * sin(z * 0.04 + u_phases.x);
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

vec3 eval_wave_face_point(float z, float s, vec4 sec, float curl, float h) {
	float cs = clamp(s, 0.0, 1.0);
	float line_offset_x = (sin(z * 0.020 + u_phases.z) * 2.4 + cos(z * 0.048 + u_phases.x) * (1.4 * u_wave_complexity)) * u_wave_build;
	float x = 0.0;
	float y = 0.0;
	if (cs <= 0.78) {
		float u = cs / 0.78;
		float slab_hollow = sec.x * 0.44 - sec.z * 0.32;
		float steep_exp = clamp(mix(1.42, 2.55, clamp(curl, 0.0, 1.2) / 1.2) + slab_hollow, 1.20, 3.05);
		x = u_face_width * pow(max(0.0001, 1.0 - u), 1.38);
		y = h * pow(max(0.0001, u), steep_exp);
		if (sec.w > 0.1 && u > 0.65) {
			float wt = (u - 0.65) / 0.35;
			y += sec.w * wt * wt * 0.75 * u_wave_build;
		}
	} else {
		float v = (cs - 0.78) / 0.22;
		float throw_scale = clamp(curl + sec.x * 0.20, 0.0, 1.54);
		float angle = v * 3.14159265 * mix(0.28, 0.96, clamp(throw_scale, 0.0, 1.25) / 1.25);
		x = sin(angle) * u_lip_throw_x * throw_scale;
		y = h - (1.0 - cos(angle)) * u_lip_drop_y * throw_scale;
		y = max(y, 0.08);
	}
	return vec3(x + line_offset_x, y, z);
}

vec3 eval_ocean_point(float z, float param_v, float region) {
	vec4 sec = eval_section(z);
	float curl = eval_curl(z, sec);
	float h = eval_height(z, sec);
	float line_offset_x = (sin(z * 0.020 + u_phases.z) * 2.4 + cos(z * 0.048 + u_phases.x) * (1.4 * u_wave_complexity)) * u_wave_build;

	if (region < 0.5) {
		// Region 0: Main breaking wave face & pitching lip (param_v = s in [0, 1])
		return eval_wave_face_point(z, param_v, sec, curl, h);
	} else if (region < 1.5) {
		// Region 1: Shoreward ocean skirt extending from front trough (x = face_width) toward the golden beach
		float t_out = clamp(param_v, 0.0, 1.0);
		float x = line_offset_x + u_face_width + pow(t_out, 1.55) * 165.0;
		float swell = (
			sin(x * 0.14 - u_time * 1.45 + z * 0.025) * 0.24
			+ cos(x * 0.06 - u_time * 0.95 - z * 0.018) * 0.16
		) * smoothstep(0.0, 0.12, t_out);
		return vec3(x, max(-0.25, swell), z);
	} else {
		// Region 2: Wave backslope stitched to crest (s=0.78) rolling smoothly offshore into open ocean swells
		float t_back = clamp(param_v, 0.0, 1.0);
		float x = line_offset_x - pow(t_back, 1.75) * 260.0;
		float back_drop = exp(-t_back * 9.5) * h;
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

	// Snap base z to small grid increment so vertices glide smoothly without texture swimming
	float total_len = u_length_behind + u_length_ahead;
	float z = (u_center_z - u_length_behind) + z_frac * total_len;
	// Widen skirts along Z so horizon edges stay out of view
	if (region > 0.5) {
		z = (u_center_z - u_length_behind * 1.7) + z_frac * (total_len * 1.85);
	}

	vec3 p = eval_ocean_point(z, param_v, region);
	float eps_z = (region < 0.5) ? 0.25 : 1.2;
	float eps_v = (region < 0.5) ? 0.01 : 0.015;
	vec3 pz = eval_ocean_point(z + eps_z, param_v, region);
	vec3 pv;
	if (param_v + eps_v <= 1.0) {
		pv = eval_ocean_point(z, param_v + eps_v, region);
	} else {
		pv = p + (p - eval_ocean_point(z, param_v - eps_v, region));
	}

	vec3 tz = normalize(pz - p);
	vec3 tv = normalize(pv - p);
	// Orient normal upward on wave face and skirts
	vec3 nrm = (region < 0.5) ? normalize(cross(tv, tz)) : normalize(cross(tz, tv));
	if (region > 0.5 && nrm.y < 0.0) {
		nrm = -nrm;
	}

	vec4 sec = eval_section(z);
	float curl = eval_curl(z, sec);
	float racetrack = clamp(((sin(z * 0.048 + u_phases.x) * 0.6 + sin(z * 0.112 + u_phases.z) * 0.4) - 0.12) / 0.88, 0.0, 1.0) * u_wave_complexity;
	float backwash = (region < 0.5) ? eval_backwash(z, param_v) : 0.0;
	float chop = (region < 0.5) ? eval_chop(z, param_v) : 0.0;

	p += nrm * (chop + backwash);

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

	// Fast hardware-sampled tileable foam lace & dual-layer scrolling micro-normals (no 3x3 Voronoi loop!)
	vec2 flow_uv1 = vec2(v_world_pos.z * 0.052 - u_time * flow_speed * 0.065, v_world_pos.x * 0.055 - u_time * 0.055);
	vec2 flow_uv2 = vec2(v_world_pos.z * 0.088 + u_time * 0.035, v_world_pos.x * 0.082 + u_time * 0.042);
	if (region < 0.5) {
		// Stretch foam veins upward toward the pitching lip along the wave face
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
		// Main breaking wave face: deep cobalt trough -> rich emerald-teal face -> darker hollow pocket
		float face_blend = smoothstep(0.05, 0.72, s) * smoothstep(0.10, 0.85, u_wave_build);
		vec3 face_col = mix(mid_face_color, hollow_slab_color, clamp(racetrack * 0.52 + smoothstep(0.50, 0.92, curl_norm) * 0.48, 0.0, 1.0));
		water_col = mix(deep_trough_color, face_col, face_blend);

		thin_wall = smoothstep(0.42, 0.90, s) * (1.0 - smoothstep(0.96, 1.0, s) * 0.30) * u_wave_build;

		// Multi-layered ocean foam: pitching lip crest, curtain streaks, stretched face lace, closeout boil, backwash
		float lip_crest = smoothstep(0.73, 0.82, s) * (1.0 - smoothstep(0.88, 0.97, s)) * smoothstep(0.32, 0.88, curl_norm);
		float lip_foam = lip_crest * smoothstep(0.20, 0.60, fbm * 0.72 + lace * 0.48);
		float curtain_streaks = smoothstep(0.83, 0.98, s) * smoothstep(0.35, 0.78, curl_norm) * smoothstep(0.28, 0.68, fbm * 0.55 + lace * 0.65);
		float face_lace = smoothstep(0.34, 0.76, s) * smoothstep(0.28, 0.75, curl_norm) * lace * smoothstep(0.42, 0.76, fbm) * 0.48;
		float closeout_boil = smoothstep(0.66, 0.94, curl_norm) * smoothstep(0.22, 0.58, fbm * 0.68 + lace * 0.46) * smoothstep(0.10, 0.52, s);
		float backwash_froth = smoothstep(0.20, 0.82, v_backwash) * (0.35 + 0.65 * lace) * 0.72;

		foam_mask = clamp(lip_foam + curtain_streaks * 0.85 + face_lace + closeout_boil * 0.92 + backwash_froth, 0.0, 1.0);
	} else if (region < 1.5) {
		// Shoreward ocean: transitions from deep cobalt trough to turquoise coastal shallows + trailing whitewater wash
		float shallow_t = smoothstep(0.08, 0.78, s);
		water_col = mix(deep_trough_color, vec3(0.04, 0.36, 0.44), shallow_t * 0.75);
		// Boiling whitewater wash spreads shoreward behind the breaking lip (v_rel_z < 2.0)
		float behind_break = smoothstep(4.0, -14.0, v_rel_z) * smoothstep(0.25, 0.85, u_wave_build);
		float wash_reach = 1.0 - smoothstep(0.02, 0.34, s);
		float shore_break = smoothstep(0.82, 0.98, s) * smoothstep(0.35, 0.75, lace * 0.7 + fbm * 0.5);
		foam_mask = clamp(behind_break * wash_reach * smoothstep(0.22, 0.64, fbm * 0.65 + lace * 0.55) * 0.92 + shore_break * 0.78, 0.0, 1.0);
	} else {
		// Offshore open ocean & wave backslope
		float far_t = smoothstep(0.04, 0.42, s);
		water_col = mix(mid_face_color * 0.82, offshore_deep_color, far_t);
		float crest_whisp = (1.0 - smoothstep(0.0, 0.05, s)) * smoothstep(0.45, 0.85, curl_norm) * lace * 0.65;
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
	BACKLIGHT = sss_turquoise * (thin_wall * sss_intensity * 0.72);
}
