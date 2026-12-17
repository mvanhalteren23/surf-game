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
## How far the falling lip swings back toward the face after it has been thrown out (1.0 = all the
## way back, so it lands on the face; 0.0 = it falls straight down like a curtain). Below 1 the lip
## lands out in front of the rider's line instead of on top of it, so the rider sits inside the tube.
@export_range(0.0, 1.0) var lip_curl_back: float = 0.2
## Lip throw (m) the barrel-zone test uses, measured on the original lip shape. Kept apart from the
## drawn lip so reshaping the lip for looks never changes when you get barrelled (or desyncs ghosts).
@export var barrel_zone_lip_throw_x: float = 4.2
## How far the falling lip's hem is pulled down toward the face below it (0 = hangs where it falls,
## 1 = tucked just under the face so the tube is sealed). Sealed looks best from inside the tube but
## hides the pocket (and the wake) from the follow cam outside; 0.4 keeps both readable.
@export_range(0.0, 1.0) var lip_hem_tuck: float = 0.4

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

@export_group("Inside Flats & Whitewash")
## Rideable flat water between the wave and the beach. s < 0 is past the trough: every -1.0 of s is
## this many metres further inshore (it matches the shoreward water skirt the wave shader draws).
@export var flats_unit_m: float = 10.0
## How far onto the flats the rider can go (in s units; 4.5 = 45 m).
@export var flats_max_s: float = 4.5
## Whitewash: the broken wave rolling along behind the curl.
@export var whitewash_length_m: float = 40.0
## How far behind the curl (metres) before the whitewash takes the rider out.
@export var whitewash_catch_m: float = 6.0
## How far across the flats the whitewash still has power (metres past the trough).
@export var whitewash_reach_m: float = 16.0
## Height of the rolling foam pile right behind the curl (metres, scaled by the set size).
@export var whitewash_height: float = 2.2

## How far under the face the falling lip's hem tucks (m), so no gap shows between curtain and face.
const LIP_TUCK_DEPTH := 0.25

var elapsed_time: float = 0.0
## Time used by _eval_point_fast for the flats swell (set by sample()/get_point()).
var _eval_t: float = 0.0
## 0.0 = flat rolling ocean (start of 8s intro), 1.0 = full curling breaking wave
var wave_build: float = 1.0
var set_size_multiplier: float = 1.0
var set_label: String = "SOLID SET"
var _wave_set_index: int = 0
var _phase_a: float = 0.0
var _phase_b: float = 0.0
var _phase_c: float = 0.0
var _phase_d: float = 0.0
# get_break_z() is called several times per tick with the same time; cache the last result.
var _break_cache_t: float = -1.0
var _break_cache_z: float = 0.0


func _ready() -> void:
	set_swell_seed(swell_seed)


func _physics_process(delta: float) -> void:
	elapsed_time += delta


func set_swell_seed(new_seed: int) -> void:
	swell_seed = new_seed
	_break_cache_t = -1.0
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
	barrel_zone_lip_throw_x = spot.barrel_zone_lip_throw_x
	open_shoulder_length = spot.open_shoulder_length
	closeout_length = spot.closeout_length
	wave_complexity = spot.wave_complexity
	chop_amplitude = spot.chop_amplitude
	backwash_amplitude = spot.backwash_amplitude
	wind_strength = spot.wind_strength
	_break_cache_t = -1.0


func reset_time() -> void:
	elapsed_time = 0.0
	_break_cache_t = -1.0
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
	if time_val == _break_cache_t:
		return _break_cache_z
	var surge_a := (1.0 - cos(time_val * 0.44 + _phase_a)) * racetrack_surge_amp * wave_complexity
	var surge_b := sin(time_val * 0.92 + _phase_b) * (1.2 * wave_complexity)
	_break_cache_t = time_val
	_break_cache_z = time_val * peel_speed + surge_a + surge_b
	return _break_cache_z


## Section intensities packed as (slab, pinch, lull, wedge) — no Dictionary allocation in the hot path.
func _section_vec(z: float, time_val: float) -> Vector4:
	var slab_raw := sin(z * 0.032 + _phase_b) * 0.65 + cos(z * 0.071 + _phase_d) * 0.35
	var pinch_raw := sin(z * 0.048 + _phase_a) * 0.60 + sin(z * 0.112 + _phase_c) * 0.40
	var wedge_raw := cos(z * 0.056 + _phase_c - time_val * 0.15)
	return Vector4(
		clampf((slab_raw - 0.35) / 0.65, 0.0, 1.0) * wave_complexity,
		clampf((pinch_raw - 0.25) / 0.75, 0.0, 1.0) * wave_complexity,
		clampf((-slab_raw - 0.38) / 0.62, 0.0, 1.0) * wave_complexity,
		clampf((wedge_raw - 0.42) / 0.58, 0.0, 1.0) * wave_complexity
	)


static func _section_type_of(sec: Vector4) -> int:
	if sec.x >= 0.45:
		return SectionType.HOLLOW_SLAB
	if sec.y >= 0.48:
		return SectionType.RACETRACK_PINCH
	if sec.z >= 0.45:
		return SectionType.FAT_LULL
	if sec.w >= 0.45:
		return SectionType.AIR_WEDGE
	return SectionType.OPEN_WALL


const _SECTION_NAMES := {
	SectionType.OPEN_WALL: "OPEN WALL",
	SectionType.HOLLOW_SLAB: "HOLLOW SLAB",
	SectionType.RACETRACK_PINCH: "FAST PINCH",
	SectionType.FAT_LULL: "FLAT LULL",
	SectionType.AIR_WEDGE: "AIR WEDGE",
}


func get_section_profile(z: float, t: float = -1.0) -> Dictionary:
	var time_val := elapsed_time if t < 0.0 else t
	var sec := _section_vec(z, time_val)
	var sec_type := _section_type_of(sec)
	return {
		"type": sec_type,
		"name": _SECTION_NAMES[sec_type],
		"slab": sec.x,
		"pinch": sec.y,
		"lull": sec.z,
		"wedge": sec.w,
	}


func get_racetrack_intensity(z: float) -> float:
	var raw := sin(z * 0.048 + _phase_a) * 0.6 + sin(z * 0.112 + _phase_c) * 0.4
	return clampf((raw - 0.12) / 0.88, 0.0, 1.0) * wave_complexity


func get_curl_amount(z: float, t: float = -1.0) -> float:
	var time_val := elapsed_time if t < 0.0 else t
	return _compute_curl(z, get_break_z(time_val), _section_vec(z, time_val))


func _compute_curl(z: float, break_z: float, sec: Vector4) -> float:
	var rel_z := z - break_z
	var offshore_hold := clampf(-wind_strength * 0.10, -0.06, 0.08)
	var section_mod := clampf(
		(sin(z * 0.036 + _phase_a) * 0.65 + sin(z * 0.09 + _phase_b) * 0.35) * section_variation
		+ sec.x * 0.10
		+ sec.y * 0.08
		+ sec.w * 0.06
		- sec.z * 0.18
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
	return _compute_height(z, get_break_z(time_val), _section_vec(z, time_val))


func _compute_height(z: float, break_z: float, sec: Vector4) -> float:
	var h_mod := (
		sin(z * 0.026 + _phase_b) * 0.55
		+ cos(z * 0.062 + _phase_c) * 0.45
	) * 0.14
	var slab_boost: float = sec.x * 0.18 + sec.w * 0.08 - sec.z * 0.12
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
	var sec := _section_vec(z, time_val)
	var curl := _compute_curl(z, break_z, sec)
	var h := _compute_height(z, break_z, sec)
	_eval_t = time_val
	return _eval_point_fast(z, s, curl, h, sec, _line_offset_x(z))


func _line_offset_x(z: float) -> float:
	return (sin(z * 0.020 + _phase_c) * 2.2 + cos(z * 0.048 + _phase_a) * (1.2 * wave_complexity)) * wave_build


## A point on the inside flats, d metres past the trough. Same swell as the shader's shoreward skirt,
## so the board rides exactly on the drawn water.
func _flats_point(z: float, d: float, line_offset_x: float) -> Vector3:
	var x := line_offset_x + face_width + d
	var t_out := pow(clampf(d / 115.0, 0.0, 1.0), 1.0 / 1.55)
	var swell := (
		sin(x * 0.14 - _eval_t * 1.45 + z * 0.025) * 0.24
		+ cos(x * 0.06 - _eval_t * 0.95 - z * 0.018) * 0.16
	) * smoothstep(0.0, 0.12, t_out)
	return Vector3(x, maxf(-0.25, swell), z)


## 0 = clear of the whitewash, 1+ = it has you. Builds as the rider falls behind the curl (rel_z < 0),
## but only where the broken wave still has power: the lower face, the trough and the near flats.
## (Higher up the face, behind the curl, the lip itself crushes you: WHITEWATER_CRUSH.)
func get_whitewash_intensity(z: float, s: float, t: float = -1.0) -> float:
	var time_val := elapsed_time if t < 0.0 else t
	var rel_z := z - get_break_z(time_val)
	if rel_z >= 0.0:
		return 0.0
	var behind := -rel_z / maxf(0.5, whitewash_catch_m)
	var d := maxf(0.0, -s) * flats_unit_m
	var reach_f := 1.0 - smoothstep(whitewash_reach_m * 0.6, whitewash_reach_m, d)
	var face_f := 1.0 - smoothstep(0.45, 0.70, s)
	return behind * reach_f * face_f * smoothstep(0.25, 0.85, wave_build)


func _eval_point_fast(z: float, s: float, curl: float, h: float, sec: Vector4, line_offset_x: float) -> Vector3:
	if s < 0.0:
		return _flats_point(z, -s * flats_unit_m, line_offset_x)
	var clamped_s := clampf(s, 0.0, 1.0)
	var x := 0.0
	var y := 0.0
	if clamped_s <= 0.78:
		var u := clamped_s / 0.78
		var slab_hollow: float = sec.x * 0.36 - sec.z * 0.28
		var steep_exp := clampf(lerpf(1.46, 2.38, clampf(curl, 0.0, 1.15) / 1.15) + slab_hollow, 1.24, 2.75)
		x = face_width * pow(1.0 - u, 1.48)
		y = h * pow(u, steep_exp)
		if sec.w > 0.1 and u > 0.65:
			y += sec.w * pow((u - 0.65) / 0.35, 2.0) * 0.65 * wave_build
	else:
		# Elliptical hollow barrel lip throw: arches cleanly overhead before plunging into trough
		var v := (clamped_s - 0.78) / 0.22
		var throw_scale := clampf(curl + sec.x * 0.16, 0.0, 1.32)
		var max_arc := lerpf(0.32, 0.92, clampf(throw_scale, 0.0, 1.15) / 1.15) * PI
		var angle := v * max_arc
		var reach := sin(angle)
		if angle > PI * 0.5:
			reach = 1.0 - (1.0 - reach) * lip_curl_back
		x = reach * lip_throw_x * throw_scale
		y = h - (1.0 - cos(angle)) * lip_drop_y * (0.55 + 0.45 * throw_scale)
		# A lip that doesn't swing back leaves its hem hanging over the face; past the apex, pull the hem
		# down toward the face below it (lip_hem_tuck) so no wide gap shows from inside the tube.
		var tuck := smoothstep(PI * 0.5, maxf(max_arc, PI * 0.5 + 0.01), angle) * lip_hem_tuck
		if tuck > 0.0 and x < face_width:
			var slab_hollow_l: float = sec.x * 0.36 - sec.z * 0.28
			var steep_exp_l := clampf(lerpf(1.46, 2.38, clampf(curl, 0.0, 1.15) / 1.15) + slab_hollow_l, 1.24, 2.75)
			var face_u := 1.0 - pow(maxf(x, 0.0) / face_width, 1.0 / 1.48)
			var face_y := h * pow(face_u, steep_exp_l)
			y = lerpf(y, minf(y, face_y - LIP_TUCK_DEPTH), tuck)
		y = maxf(y, 0.14)

	return Vector3(x + line_offset_x, y, z)


## x (before the line offset) of the lip tip at s=0.94 on the original, fully curling-back lip shape
## with barrel_zone_lip_throw_x. Only the barrel-zone test uses it.
func _zone_lip_tip_x(curl: float, sec: Vector4) -> float:
	var throw_scale := clampf(curl + sec.x * 0.16, 0.0, 1.32)
	var max_arc := lerpf(0.32, 0.92, clampf(throw_scale, 0.0, 1.15) / 1.15) * PI
	var v := (0.94 - 0.78) / 0.22  # same expression as the lip branch of _eval_point_fast at s=0.94
	return sin(v * max_arc) * barrel_zone_lip_throw_x * throw_scale


func sample(z: float, s: float, t: float = -1.0) -> Dictionary:
	var time_val := elapsed_time if t < 0.0 else t
	var eps_z := 0.18
	var eps_s := 0.008
	var break_z := get_break_z(time_val)

	# Evaluate the Z profile once and reuse it for the point, the s-derivative and the barrel arch.
	var sec := _section_vec(z, time_val)
	var curl := _compute_curl(z, break_z, sec)
	var h := _compute_height(z, break_z, sec)
	var line_x := _line_offset_x(z)
	_eval_t = time_val

	var p := _eval_point_fast(z, s, curl, h, sec, line_x)
	var p_s: Vector3
	if s >= 1.0 - eps_s:
		p_s = p + (p - _eval_point_fast(z, s - eps_s, curl, h, sec, line_x))
	else:
		p_s = _eval_point_fast(z, s + eps_s, curl, h, sec, line_x)

	var z2 := z + eps_z
	var sec_z := _section_vec(z2, time_val)
	var p_z := _eval_point_fast(z2, s, _compute_curl(z2, break_z, sec_z), _compute_height(z2, break_z, sec_z), sec_z, _line_offset_x(z2))

	var tangent_z := (p_z - p).normalized()
	var tangent_s := (p_s - p).normalized()
	var normal := tangent_s.cross(tangent_z).normalized()

	var steepness := clampf(1.0 - maxf(normal.y, 0.0), 0.0, 1.0)
	var racetrack := get_racetrack_intensity(z)
	# Same seam fade as the water shader, so the board sits exactly on the drawn surface near the trough.
	var seam_fade := smoothstep(0.0, 0.08, s)
	var chop := get_chop_offset(z, s, time_val) * seam_fade
	var backwash := get_backwash_bump(z, s, time_val) * seam_fade

	var pocket_energy := clampf((curl - 0.24) / 0.80, 0.0, 1.25)
	var updraft_mag := face_updraft_speed * steepness * pocket_energy * (1.0 + sec.x * 0.35) * clampf(s / 0.65, 0.15, 1.25)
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

	# True overhead barrel arch height at s=0.84 (NOT the falling lip tip at s=0.96!)
	var arch_roof := _eval_point_fast(z, 0.84, curl, h, sec, line_x)
	var barrel_roof_y := maxf(arch_roof.y, h * 0.72)

	# Cheap checks first; only evaluate the lip tip when the rest of the barrel test passes.
	var is_barrel_zone := wave_build >= 0.85 and curl >= 0.70 and curl <= 1.20 and s >= 0.22 and s <= 0.68
	if is_barrel_zone:
		is_barrel_zone = p.x <= maxf(_zone_lip_tip_x(curl, sec) + line_x + 1.8, face_width * 0.52)

	var sec_type := _section_type_of(sec)
	return {
		"position": p + normal * (chop + backwash),
		"normal": normal,
		"tangent_z": tangent_z,
		"tangent_s": tangent_s,
		"steepness": steepness,
		"curl_amount": curl,
		"racetrack": racetrack,
		"section_name": _SECTION_NAMES[sec_type],
		"section_type": sec_type,
		"slab_intensity": sec.x,
		"pinch_intensity": sec.y,
		"lull_intensity": sec.z,
		"wedge_intensity": sec.w,
		"pocket_energy": pocket_energy,
		"water_velocity": water_vel,
		"updraft_speed": updraft_mag,
		"chop_offset": chop,
		"backwash_bump": backwash,
		"is_barrel_zone": is_barrel_zone,
		"barrel_roof_y": barrel_roof_y,
		"zone": zone,
	}


## True if the straight line from a to b passes through the drawn wave sheet (face, lip or curtain).
## Analytic, no collision shapes: each short piece of the line is tested in 2D against the wave's
## cross-section (x, y) at that piece's z. Used to check the camera can actually see the rider.
func segment_hits_surface(a: Vector3, b: Vector3, steps: int = 20, profile_res: int = 32, t: float = -1.0) -> bool:
	return segment_surface_hit(a, b, steps, profile_res, t)["hit"]


## Like segment_hits_surface, but also says where: "frac" (0 at a, 1 at b) and the sheet's "s".
func segment_surface_hit(a: Vector3, b: Vector3, steps: int = 20, profile_res: int = 32, t: float = -1.0) -> Dictionary:
	var time_val := elapsed_time if t < 0.0 else t
	var break_z := get_break_z(time_val)
	for k in steps:
		var p0 := a.lerp(b, float(k) / float(steps))
		var p1 := a.lerp(b, float(k + 1) / float(steps))
		var zm := (p0.z + p1.z) * 0.5
		var sec := _section_vec(zm, time_val)
		var curl := _compute_curl(zm, break_z, sec)
		var h := _compute_height(zm, break_z, sec)
		var line_x := _line_offset_x(zm)
		var r0 := Vector2(p0.x, p0.y)
		var r1 := Vector2(p1.x, p1.y)
		var q0 := _eval_point_fast(zm, 0.0, curl, h, sec, line_x)
		for i in range(1, profile_res + 1):
			var q1 := _eval_point_fast(zm, float(i) / float(profile_res), curl, h, sec, line_x)
			var x = Geometry2D.segment_intersects_segment(r0, r1, Vector2(q0.x, q0.y), Vector2(q1.x, q1.y))
			if x != null:
				var along := (r1 - r0).length()
				var f := 0.0 if along < 1e-6 else ((x as Vector2) - r0).length() / along
				return {"hit": true, "frac": (float(k) + f) / float(steps), "s": (float(i) - 0.5) / float(profile_res)}
			q0 = q1
	return {"hit": false, "frac": 1.0, "s": -1.0}


## Wave time matching what is on screen. With physics interpolation the renderer shows the world
## part-way between two physics ticks, so the water shader must use the same in-between time or the
## board appears to slide over the water on 90/120 Hz phone displays.
func get_render_time() -> float:
	if not is_inside_tree() or not get_tree().physics_interpolation or get_tree().paused:
		return elapsed_time
	var tick_dt := (1.0 / float(Engine.physics_ticks_per_second)) * Engine.time_scale
	var frac := Engine.get_physics_interpolation_fraction()
	return maxf(0.0, elapsed_time - (1.0 - frac) * tick_dt)


func get_shader_uniforms() -> Dictionary:
	return {
		"u_time": elapsed_time,
		"u_wave_build": wave_build,
		"u_break_z": get_break_z(elapsed_time),
		"u_base_height": base_height * set_size_multiplier,
		"u_face_width": face_width,
		"u_lip_throw_x": lip_throw_x,
		"u_lip_drop_y": lip_drop_y,
		"u_lip_curl_back": lip_curl_back,
		"u_lip_hem_tuck": lip_hem_tuck,
		"u_open_shoulder_len": open_shoulder_length,
		"u_closeout_len": closeout_length,
		"u_section_variation": section_variation,
		"u_wave_complexity": wave_complexity,
		"u_chop_amp": chop_amplitude,
		"u_backwash_amp": backwash_amplitude,
		"u_wind_strength": wind_strength,
		"u_phases": Vector4(_phase_a, _phase_b, _phase_c, _phase_d),
		"u_ww_len": whitewash_length_m,
		"u_ww_height": whitewash_height * set_size_multiplier,
		"u_ww_reach": whitewash_reach_m,
	}
