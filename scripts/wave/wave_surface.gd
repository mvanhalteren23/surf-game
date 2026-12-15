class_name WaveSurface
extends Node

enum Zone { TROUGH, FACE, LIP, BARREL_CURTAIN }
enum SectionType { OPEN_WALL, HOLLOW_SLAB, RACETRACK_PINCH, FAT_LULL, AIR_WEDGE }

@export_group("Daily Swell Seed")
@export var swell_seed: int = 20261208

@export_group("Realistic Concave Ocean Wave Geometry")
@export var base_height: float = 5.4
@export var face_width: float = 8.4
@export var peel_speed: float = 11.8
@export var lip_throw_x: float = 4.2
@export var lip_drop_y: float = 3.2

@export_group("Dynamic Ocean Complexity & Hazards")
@export var open_shoulder_length: float = 34.0
@export var closeout_length: float = 16.0
@export var section_variation: float = 0.14
@export var racetrack_surge_amp: float = 3.4
@export var wave_complexity: float = 1.0
@export var face_updraft_speed: float = 4.2
@export var chop_amplitude: float = 0.08
@export var backwash_amplitude: float = 0.24
## Negative = clean offshore (holds lip up), positive = bumpy cross-shore
@export var wind_strength: float = -0.22

var elapsed_time: float = 0.0
## 0.0 = flat rolling ocean (start of 8s intro), 1.0 = full curling breaking wave
var wave_build: float = 1.0
var set_size_multiplier: float = 1.0
var set_label: String = "SOLID SET"
var _wave_set_index: int = 0
var _phase_a: float = 0.0
var _phase_b: float = 0.0
var _phase_c: float = 0.0
var _phase_d: float = 0.0


func _ready() -> void:
	set_swell_seed(swell_seed)


func _physics_process(delta: float) -> void:
	elapsed_time += delta


func set_swell_seed(new_seed: int) -> void:
	swell_seed = new_seed
	_wave_set_index = 0
	var rng := RandomNumberGenerator.new()
	rng.seed = swell_seed
	_phase_a = rng.randf_range(0.0, TAU)
	_phase_b = rng.randf_range(0.0, TAU)
	_phase_c = rng.randf_range(0.0, TAU)
	_phase_d = rng.randf_range(0.0, TAU)
	advance_set_wave()


func apply_spot(spot: SurfSpotConfig) -> void:
	if spot == null:
		return
	base_height = spot.base_height
	face_width = spot.face_width
	peel_speed = spot.peel_speed
	lip_throw_x = spot.lip_throw_x
	lip_drop_y = spot.lip_drop_y
	open_shoulder_length = spot.open_shoulder_length
	closeout_length = spot.closeout_length
	wave_complexity = spot.wave_complexity
	chop_amplitude = spot.chop_amplitude
	backwash_amplitude = spot.backwash_amplitude
	wind_strength = spot.wind_strength


func reset_time() -> void:
	elapsed_time = 0.0
	_wave_set_index = 0
	advance_set_wave()


func set_wave_build(factor: float) -> void:
	wave_build = clampf(factor, 0.0, 1.0)


func advance_set_wave() -> void:
	_wave_set_index += 1
	var h := sin(float(_wave_set_index) * 2.17 + _phase_d)
	if h > 0.45:
		set_size_multiplier = 1.18
		set_label = "BOMB SET"
	elif h < -0.45:
		set_size_multiplier = 0.86
		set_label = "INSIDER"
	else:
		set_size_multiplier = 1.00
		set_label = "SOLID SET"


func get_break_z(t: float = -1.0) -> float:
	var time_val := elapsed_time if t < 0.0 else t
	var surge_a := (1.0 - cos(time_val * 0.44 + _phase_a)) * racetrack_surge_amp * wave_complexity
	var surge_b := sin(time_val * 0.92 + _phase_b) * (1.2 * wave_complexity)
	return time_val * peel_speed + surge_a + surge_b


func get_section_profile(z: float, t: float = -1.0) -> Dictionary:
	var time_val := elapsed_time if t < 0.0 else t
	var slab_raw := sin(z * 0.032 + _phase_b) * 0.65 + cos(z * 0.071 + _phase_d) * 0.35
	var pinch_raw := sin(z * 0.048 + _phase_a) * 0.60 + sin(z * 0.112 + _phase_c) * 0.40
	var wedge_raw := cos(z * 0.056 + _phase_c - time_val * 0.15)

	var slab := clampf((slab_raw - 0.35) / 0.65, 0.0, 1.0) * wave_complexity
	var pinch := clampf((pinch_raw - 0.25) / 0.75, 0.0, 1.0) * wave_complexity
	var lull := clampf((-slab_raw - 0.38) / 0.62, 0.0, 1.0) * wave_complexity
	var wedge := clampf((wedge_raw - 0.42) / 0.58, 0.0, 1.0) * wave_complexity

	var sec_type := SectionType.OPEN_WALL
	var sec_name := "OPEN WALL"
	if slab >= 0.45:
		sec_type = SectionType.HOLLOW_SLAB
		sec_name = "HOLLOW SLAB"
	elif pinch >= 0.48:
		sec_type = SectionType.RACETRACK_PINCH
		sec_name = "FAST PINCH"
	elif lull >= 0.45:
		sec_type = SectionType.FAT_LULL
		sec_name = "FLAT LULL"
	elif wedge >= 0.45:
		sec_type = SectionType.AIR_WEDGE
		sec_name = "AIR WEDGE"

	return {
		"type": sec_type,
		"name": sec_name,
		"slab": slab,
		"pinch": pinch,
		"lull": lull,
		"wedge": wedge,
	}


func get_racetrack_intensity(z: float) -> float:
	var raw := sin(z * 0.048 + _phase_a) * 0.6 + sin(z * 0.112 + _phase_c) * 0.4
	return clampf((raw - 0.12) / 0.88, 0.0, 1.0) * wave_complexity


func get_curl_amount(z: float, t: float = -1.0) -> float:
	var time_val := elapsed_time if t < 0.0 else t
	var sec := get_section_profile(z, time_val)
	return _compute_curl(z, get_break_z(time_val), sec)


func _compute_curl(z: float, break_z: float, sec: Dictionary) -> float:
	var rel_z := z - break_z
	var offshore_hold := clampf(-wind_strength * 0.10, -0.06, 0.08)
	var section_mod := clampf(
		(sin(z * 0.036 + _phase_a) * 0.65 + sin(z * 0.09 + _phase_b) * 0.35) * section_variation
		+ float(sec["slab"]) * 0.10
		+ float(sec["pinch"]) * 0.08
		+ float(sec["wedge"]) * 0.06
		- float(sec["lull"]) * 0.18
		+ offshore_hold,
		-0.20,
		0.16
	)

	# Calibrated so rel_z in [0..11m] sits cleanly in the hollow rideable barrel zone [0.72..1.12],
	# rel_z > 12m opens smoothly into the carving shoulder, and rel_z < -3m closes out > 1.24.
	var raw_curl := 0.0
	if rel_z >= 0.0:
		var shoulder_t := clampf(rel_z / open_shoulder_length, 0.0, 1.0)
		var base_curl := lerpf(0.96, 0.0, smoothstep(0.0, 1.0, shoulder_t))
		var mod_scale := 1.0 - smoothstep(0.55, 1.0, shoulder_t)
		raw_curl = clampf(base_curl + section_mod * mod_scale, 0.0, 1.12)
	else:
		var close_t := clampf(-rel_z / closeout_length, 0.0, 1.0)
		var base_curl := lerpf(0.96, 1.54, smoothstep(0.0, 1.0, close_t))
		raw_curl = clampf(base_curl + section_mod * 0.4, 0.78, 1.60)

	var curl_build := smoothstep(0.18, 1.0, wave_build)
	return raw_curl * curl_build


func get_local_height(z: float, t: float = -1.0) -> float:
	var time_val := elapsed_time if t < 0.0 else t
	var sec := get_section_profile(z, time_val)
	return _compute_height(z, get_break_z(time_val), sec)


func _compute_height(z: float, break_z: float, sec: Dictionary) -> float:
	var h_mod := (
		sin(z * 0.026 + _phase_b) * 0.55
		+ cos(z * 0.062 + _phase_c) * 0.45
	) * 0.14
	var slab_boost: float = float(sec["slab"]) * 0.18 + float(sec["wedge"]) * 0.08 - float(sec["lull"]) * 0.12
	var far_t := smoothstep(open_shoulder_length * 0.85, open_shoulder_length * 2.1, z - break_z)
	var shoulder_scale := lerpf(1.0, 0.34, far_t)
	var full_h := base_height * set_size_multiplier * (1.0 + h_mod + slab_boost) * shoulder_scale
	var swell_base := 0.28 + 0.10 * sin(z * 0.04 + _phase_a)
	return lerpf(swell_base, full_h, smoothstep(0.0, 1.0, wave_build))


func get_backwash_bump(z: float, s: float, t: float = -1.0) -> float:
	if backwash_amplitude <= 0.001 or wave_complexity <= 0.01 or wave_build < 0.4:
		return 0.0
	var time_val := elapsed_time if t < 0.0 else t
	var wave_phase := fposmod(time_val * 0.28 + z * 0.012 + _phase_d, 1.0)
	var ridge_s := wave_phase * 0.85
	var dist := absf(s - ridge_s)
	if dist > 0.10:
		return 0.0
	var envelope := cos((dist / 0.10) * PI * 0.5)
	return envelope * envelope * backwash_amplitude * wave_complexity * wave_build * (1.0 - clampf(s / 0.85, 0.0, 1.0))


func get_chop_offset(z: float, s: float, t: float = -1.0) -> float:
	var wind_chop := chop_amplitude * (1.0 + maxf(0.0, wind_strength) * 1.4)
	if wind_chop <= 0.001:
		return 0.0
	var time_val := elapsed_time if t < 0.0 else t
	var w1 := sin(z * 0.48 - time_val * 2.5 + s * 9.5 + _phase_a)
	var w2 := cos(z * 0.96 + time_val * 3.3 - s * 14.5 + _phase_b)
	return (w1 * 0.65 + w2 * 0.35) * wind_chop


func get_wind_vector(t: float = -1.0) -> Vector3:
	var time_val := elapsed_time if t < 0.0 else t
	var gust := 1.0 + sin(time_val * 0.65 + _phase_c) * 0.35
	return Vector3(wind_strength * 3.2 * gust, 0.0, wind_strength * 1.4 * gust)


func get_takeoff_zone_info(z: float, s: float, t: float = -1.0) -> Dictionary:
	var rel_z := z - get_break_z(t)
	var curl := get_curl_amount(z, t)
	var alignment := "SHOULDER"
	var commitment := 0.45

	if rel_z < 2.2 or curl > 1.12:
		alignment = "TOO_DEEP"
		commitment = 1.0
	elif rel_z <= 14.5 and s >= 0.44 and s <= 0.78:
		alignment = "SWEET_SPOT"
		commitment = lerpf(1.0, 0.72, clampf((rel_z - 2.2) / 12.3, 0.0, 1.0))
	elif rel_z <= 25.0:
		alignment = "SHOULDER"
		commitment = 0.50
	else:
		alignment = "FLAT"
		commitment = 0.20

	return {
		"rel_z": rel_z,
		"curl": curl,
		"alignment": alignment,
		"commitment": commitment * clampf(set_size_multiplier, 0.85, 1.25),
	}


func get_point(z: float, s: float, t: float = -1.0) -> Vector3:
	var time_val := elapsed_time if t < 0.0 else t
	var break_z := get_break_z(time_val)
	var sec := get_section_profile(z, time_val)
	var curl := _compute_curl(z, break_z, sec)
	var h := _compute_height(z, break_z, sec)
	return _eval_point_fast(z, s, curl, h, sec)


func _eval_point_fast(z: float, s: float, curl: float, h: float, sec: Dictionary) -> Vector3:
	var clamped_s := clampf(s, 0.0, 1.0)
	var line_offset_x := (sin(z * 0.020 + _phase_c) * 2.2 + cos(z * 0.048 + _phase_a) * (1.2 * wave_complexity)) * wave_build

	var x := 0.0
	var y := 0.0
	if clamped_s <= 0.78:
		var u := clamped_s / 0.78
		var slab_hollow: float = float(sec["slab"]) * 0.36 - float(sec["lull"]) * 0.28
		var steep_exp := clampf(lerpf(1.46, 2.38, clampf(curl, 0.0, 1.15) / 1.15) + slab_hollow, 1.24, 2.75)
		x = face_width * pow(1.0 - u, 1.48)
		y = h * pow(u, steep_exp)
		if float(sec["wedge"]) > 0.1 and u > 0.65:
			y += float(sec["wedge"]) * pow((u - 0.65) / 0.35, 2.0) * 0.65 * wave_build
	else:
		# Elliptical hollow barrel lip throw: arches cleanly overhead before plunging into trough
		var v := (clamped_s - 0.78) / 0.22
		var throw_scale := clampf(curl + float(sec["slab"]) * 0.16, 0.0, 1.32)
		var max_arc := lerpf(0.32, 0.92, clampf(throw_scale, 0.0, 1.15) / 1.15) * PI
		var angle := v * max_arc
		x = sin(angle) * lip_throw_x * throw_scale
		y = h - (1.0 - cos(angle)) * lip_drop_y * (0.55 + 0.45 * throw_scale)
		y = maxf(y, 0.14)

	return Vector3(x + line_offset_x, y, z)


func sample(z: float, s: float, t: float = -1.0) -> Dictionary:
	var time_val := elapsed_time if t < 0.0 else t
	var eps_z := 0.18
	var eps_s := 0.008
	var break_z := get_break_z(time_val)

	var sec := get_section_profile(z, time_val)
	var curl := _compute_curl(z, break_z, sec)
	var h := _compute_height(z, break_z, sec)

	var p := _eval_point_fast(z, s, curl, h, sec)
	var p_s := _eval_point_fast(z, minf(s + eps_s, 1.0), curl, h, sec)
	if s >= 1.0 - eps_s:
		p_s = p + (p - _eval_point_fast(z, s - eps_s, curl, h, sec))

	var sec_z := get_section_profile(z + eps_z, time_val)
	var curl_z := _compute_curl(z + eps_z, break_z, sec_z)
	var h_z := _compute_height(z + eps_z, break_z, sec_z)
	var p_z := _eval_point_fast(z + eps_z, s, curl_z, h_z, sec_z)

	var tangent_z := (p_z - p).normalized()
	var tangent_s := (p_s - p).normalized()
	var normal := tangent_s.cross(tangent_z).normalized()

	var steepness := clampf(1.0 - maxf(normal.y, 0.0), 0.0, 1.0)
	var racetrack := get_racetrack_intensity(z)
	var chop := get_chop_offset(z, s, time_val)
	var backwash := get_backwash_bump(z, s, time_val)

	var pocket_energy := clampf((curl - 0.24) / 0.80, 0.0, 1.25)
	var updraft_mag := face_updraft_speed * steepness * pocket_energy * (1.0 + float(sec["slab"]) * 0.35) * clampf(s / 0.65, 0.15, 1.25)
	var water_vel := tangent_s * updraft_mag
	if s > 0.78:
		water_vel += Vector3(lip_throw_x * 0.45 * curl, -2.2 * curl, peel_speed * 0.18)

	var zone := Zone.FACE
	if s < 0.22:
		zone = Zone.TROUGH
	elif s < 0.78:
		zone = Zone.FACE
	elif s < 0.87:
		zone = Zone.LIP
	else:
		zone = Zone.BARREL_CURTAIN

	# Sample true overhead barrel arch height at s=0.84 (NOT the falling lip tip at s=0.96!)
	var arch_roof := _eval_point_fast(z, 0.84, curl, h, sec)
	var lip_tip := _eval_point_fast(z, 0.94, curl, h, sec)
	var barrel_roof_y := maxf(arch_roof.y, h * 0.72)

	var is_barrel_zone := (
		wave_build >= 0.85
		and curl >= 0.70
		and curl <= 1.20
		and s >= 0.22
		and s <= 0.68
		and p.x <= maxf(lip_tip.x + 1.8, face_width * 0.52)
	)

	return {
		"position": p + normal * (chop + backwash),
		"normal": normal,
		"tangent_z": tangent_z,
		"tangent_s": tangent_s,
		"steepness": steepness,
		"curl_amount": curl,
		"racetrack": racetrack,
		"section_name": sec["name"],
		"section_type": sec["type"],
		"slab_intensity": sec["slab"],
		"pinch_intensity": sec["pinch"],
		"lull_intensity": sec["lull"],
		"wedge_intensity": sec["wedge"],
		"pocket_energy": pocket_energy,
		"water_velocity": water_vel,
		"updraft_speed": updraft_mag,
		"chop_offset": chop,
		"backwash_bump": backwash,
		"is_barrel_zone": is_barrel_zone,
		"barrel_roof_y": barrel_roof_y,
		"zone": zone,
	}


func get_shader_uniforms() -> Dictionary:
	return {
		"u_time": elapsed_time,
		"u_wave_build": wave_build,
		"u_break_z": get_break_z(elapsed_time),
		"u_base_height": base_height * set_size_multiplier,
		"u_face_width": face_width,
		"u_lip_throw_x": lip_throw_x,
		"u_lip_drop_y": lip_drop_y,
		"u_open_shoulder_len": open_shoulder_length,
		"u_closeout_len": closeout_length,
		"u_section_variation": section_variation,
		"u_wave_complexity": wave_complexity,
		"u_chop_amp": chop_amplitude,
		"u_backwash_amp": backwash_amplitude,
		"u_wind_strength": wind_strength,
		"u_phases": Vector4(_phase_a, _phase_b, _phase_c, _phase_d),
	}
