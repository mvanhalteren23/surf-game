class_name SurferController
extends Node3D

signal state_changed(new_state: String)
signal trick_landed(trick_name: String, points: int, freshness: float)
signal score_updated(total_score: int, combo_score: int)
signal flow_updated(flow_multiplier: float, is_critical_pocket: bool)
signal special_state_changed(special_meter: float, is_active: bool)
signal wipeout_occurred(reason: String)
signal wave_scored(wave_score: float, band: String, judge_scores: Array, heat_total: float)
signal prompt_updated(prompt_text: String, accent_color: Color)

enum State { INTRO_BEACH, PADDLE, DROP_IN, CARVE, BARREL, AIR, WIPEOUT }
enum BoardType { SHORTBOARD, TWIN_FISH, BIG_WAVE_GUN }

@export var wave_surface: WaveSurface
@export var touch_controls: TouchControls

@export_group("Building Wave Intro, Paddle & Stamina")
## Full 8-second building wave cinematic sweep from the beach as flat ocean rises into a breaking wave
@export var intro_duration: float = 8.0
@export var initial_paddle_lead_z: float = 56.0
@export var respawn_paddle_lead_z: float = 46.0
@export var paddle_cruise_speed: float = 4.6
@export var paddle_stroke_boost: float = 1.85
@export var paddle_hold_accel: float = 2.85
@export var paddle_drag: float = 2.2
@export var duck_dive_duration: float = 0.78
@export var stamina_drain_hold: float = 0.18
@export var stamina_drain_stroke: float = 0.055
@export var stamina_regen_rate: float = 0.22

@export_group("Rated Stand-Up & Drop-In")
@export var drop_in_duration: float = 1.25
@export var drop_sweet_min: float = 0.55
@export var drop_sweet_max: float = 0.82

@export_group("Hydrodynamic Board, Fin Cavitation & CoM Physics")
@export var base_speed_z: float = 11.4
@export var min_speed_z: float = 5.2
@export var max_speed_z: float = 24.5
@export var rail_grip: float = 4.8
@export var gravity_drop_boost: float = 13.5
@export var pump_speed_boost: float = 2.8
@export var pump_spam_drag: float = 3.2
@export var stall_drag: float = 12.5
@export var rail_bog_speed_threshold: float = 9.4
@export var rail_catch_time: float = 0.90
@export var fin_cavitation_deg: float = 17.5
@export var com_stiffness: float = 11.5
@export var com_damping: float = 4.9

@export_group("Lean & Tube Balance")
## Right thumb up = weight forward: raises the trim speed the board settles at (m/s at full lean).
@export var lean_speed_gain: float = 4.2
## Extra drive while leaning forward on a sloped face (m/s per second at full lean).
@export var lean_accel: float = 2.6
## Seconds in the tube until the balance is at full difficulty (it keeps getting harder after).
@export var tube_balance_ramp_sec: float = 3.0
## How hard the left thumb pushes the balance needle back (per second squared at full stick).
@export var tube_balance_control: float = 6.0
## How long the needle can sit pinned at the edge before you get bucked off.
@export var tube_balance_fail_sec: float = 0.32
## Once you stop stalling, how strongly the wave carries you back up to its own speed (per second).
@export var tube_carry: float = 1.8

@export_group("Pop-up")
## Fraction of the drop-in when standing up is optimal (STAND UP flashes in this window).
@export var popup_sweet_from: float = 0.42
@export var popup_sweet_to: float = 0.86

@export_group("Slow Motion")
## The whole world slows in the air and in the tube so the player has more real time to react.
@export var enable_slow_motion: bool = true
## Speed of time while airborne / in the barrel (1.0 = normal).
@export var air_time_scale: float = 0.5
@export var tube_time_scale: float = 0.6
## How quickly time eases in and out of slow motion (higher = snappier), in real time.
@export var slowmo_ease: float = 10.0

@export_group("Tube Entry")
## Getting barrelled is earned: you only get in within a few metres of the curl, and only when set up.
## Minimum curl at the rider's spot to enter (1.0 ~ 6-8 m from the curl; the zone used to start ~15 m out).
@export var tube_entry_curl: float = 1.0
## Positioning: mid-face band.
@export var tube_entry_s_min: float = 0.30
@export var tube_entry_s_max: float = 0.60
## Timing: you must have slowed to let the curl reach you (speed vs the peel speed), or be stalling.
@export var tube_entry_speed_ratio: float = 1.06
## Balance: board trimming down the line and settled, not mid-turn.
@export var tube_entry_max_heading: float = 0.60
@export var tube_entry_max_turn_rate: float = 2.0
## Caught high under the falling lip without the set-up takes you out.
@export var tube_caught_inside_curl: float = 1.07

@export_group("Inside Flats & Whitewash")
## On the flat water past the trough the board bleeds speed: base drag plus more the further inshore.
@export var flats_drag: float = 1.3
@export var flats_drag_per_m: float = 0.07
## Below this speed on the flats the ride is over (a clean finish, not a wipeout).
@export var flats_finish_speed: float = 3.2
## Whitewash on your tail: extra drag (m/s per second) at full intensity.
@export var whitewash_drag: float = 3.6

@export_group("Carving & Steering")
## Stick works in screen directions: up = down the line, right/left = up/down the face (as seen
## on screen), pull back = carve back toward the curl (cutback). Off = legacy axes (tests).
@export var screen_relative_steering: bool = true
## Max board rotation rate on the face (radians/s) at good speed. ~4.6 rad/s = 265 deg/s.
@export var carve_turn_rate: float = 4.6
## Converts board speed into face travel (s-units per metre): 12 m/s straight up the face ~ 1.0 s/s.
@export var carve_face_scale: float = 0.085
## Speed lost per (rad/s)^2 of turning — sharp turns bleed speed, smooth arcs keep it.
@export var carve_turn_drag: float = 0.26
## How fast the board drifts back to trim (down the line) with the stick released.
@export var carve_trim_return: float = 1.1

@export_group("Barrel Hazards & Tube Spit Boost")
@export var barrel_head_height: float = 1.18
@export var barrel_roof_clearance: float = 0.24
@export var tube_spit_charge_sec: float = 1.35

@export_group("Grounded Airs (8 ft Cap Above Lip)")
@export var lip_window_min_s: float = 0.70
@export var lip_blowout_s: float = 0.86
@export var min_air_speed_z: float = 10.5
## Grounded air cap: 8.0 feet (2.44 meters) maximum height above local wave lip crest
@export var max_air_height_above_lip_m: float = 2.44
@export var air_gravity: float = 17.5
@export var spin_speed_deg: float = 480.0
@export var manual_air_spin_rate: float = 230.0
## Height on the face (0 trough .. 1 lip) a hands-off air is aimed to land at.
@export var air_landing_target_s: float = 0.46
## How far the stick can push the landing spot up or down the face while airborne (m/s per second).
@export var air_steer_accel: float = 4.5
## On the way down with the stick released, spins within this many degrees of straight level out.
@export var landing_assist_deg: float = 75.0
@export var clean_spin_tolerance_deg: float = 22.0
@export var sketchy_spin_tolerance_deg: float = 38.0
@export var min_landing_face_s: float = 0.22
@export var enable_haptics: bool = true
@export var show_training_guides: bool = false

@export_group("Surfer Model & Animation Clips")
@export_file("*.glb", "*.gltf", "*.fbx", "*.tscn") var custom_surfer_scene_path: String = "res://assets/characters/surfer.fbx"
@export_file("*.glb", "*.gltf", "*.fbx", "*.tscn") var wipeout_anim_scene_path: String = "res://assets/characters/surfer_wipeout.fbx"
@export_file("*.glb", "*.gltf", "*.fbx", "*.tscn") var paddle_anim_scene_path: String = "res://assets/characters/surfer_paddle.fbx"
@export_file("*.glb", "*.gltf", "*.fbx", "*.tscn") var duck_dive_anim_scene_path: String = "res://assets/characters/surfer_duck_dive.fbx"
@export_file("*.glb", "*.gltf", "*.fbx", "*.tscn") var popup_anim_scene_path: String = "res://assets/characters/surfer_popup.fbx"
@export_file("*.glb", "*.gltf", "*.fbx", "*.tscn") var barrel_anim_scene_path: String = "res://assets/characters/surfer_barrel.fbx"
@export_file("*.glb", "*.gltf", "*.fbx", "*.tscn") var air_anim_scene_path: String = "res://assets/characters/surfer_air.fbx"
@export_file("*.glb", "*.gltf", "*.fbx", "*.tscn") var claim_anim_scene_path: String = "res://assets/characters/surfer_claim.fbx"

# Modular sub-systems
var trick_system: TrickSystem = TrickSystem.new()
var rig: SurferRig
var vfx: SurferVFX

# Public state & telemetry (read by SurfCamera, TunerHUD, AudioController, GhostRecorder)
var state: State = State.INTRO_BEACH
var board_type: BoardType = BoardType.SHORTBOARD
var wave_z: float = 34.0
var wave_s: float = 0.56
var speed_z: float = 7.2
var s_vel: float = 0.0

var intro_progress: float = 0.0
var barrel_depth: float = 0.0
var tube_spit_charge: float = 0.0
var tube_spit_boost_timer: float = 0.0

var paddle_speed_ratio: float = 0.0
var paddle_stamina: float = 1.0
var paddle_eta_sec: float = 10.0
var tail_lift_ratio: float = 0.0
var takeoff_alignment: String = "SHOULDER"
var duck_dive_alert: bool = false
var drop_progress: float = 0.0
var drop_balance: float = 0.0
var bottom_turn_charge: float = 0.0
var rail_catch_risk: float = 0.0
var lip_launch_ready: bool = false
var barrel_balance: float = 0.0
## Tube balance needle: 0 = centred on the tube's line, +1 = shoved up into the lip, -1 = down into the foam.
var tube_balance: float = 0.0
var tube_balance_vel: float = 0.0
## 0 on entry, 1 after tube_balance_ramp_sec, keeps rising to 1.6 for deep holds.
var tube_balance_difficulty: float = 0.0
var tube_time: float = 0.0
## Right-thumb weight this tick (+ forward, - back). For HUD/rig.
var lean_input_now: float = 0.0
## 0..1+ how hard the whitewash is on the rider (>= 1 = wiped out). For HUD/tests.
var whitewash_now: float = 0.0
## True while riding the flat water between the wave and the beach.
var on_flats: bool = false
var _tube_phase: Vector3 = Vector3.ZERO
var _tube_balance_fail_timer: float = 0.0
var _tube_gnarly_announced: bool = false
var fin_slip_deg: float = 0.0
var is_fin_drifting: bool = false
var planing_ratio: float = 0.0
var upcoming_section_name: String = "OPEN WALL"
## Board heading on the wave face (radians): 0 = down the line, +PI/2 = straight up the face,
## -PI/2 = straight down, +/-PI = back toward the curl (cutback).
var carve_heading: float = 0.0
## Current turn rate (rad/s, signed); drives rail lean and turn scoring.
var carve_turn_rate_now: float = 0.0
## Stick mapped into wave axes: x = along the line (+ forward), y = up the face.
var carve_input: Vector2 = Vector2.ZERO
var _turn_arc: float = 0.0
var _turn_dir: int = 0
var _turn_time: float = 0.0
var _turn_start_heading: float = 0.0
var _turn_max_abs_heading: float = 0.0
var _turn_max_s: float = 0.0
var _turn_min_s: float = 1.0
var _turn_quiet_timer: float = 0.0
var _turn_score_cooldown: float = 0.0
var current_air_height_above_lip: float = 0.0
var max_recorded_air_height_m: float = 0.0

# Compatibility accessors delegating to TrickSystem
var total_score: int:
	get: return trick_system.total_score
	set(v): trick_system.total_score = v
var combo_score: int:
	get: return trick_system.combo_score
	set(v): trick_system.combo_score = v
var live_wave_score: float:
	get: return trick_system.live_wave_score
var heat_total: float:
	get: return trick_system.heat_total
var best_waves: Array[float]:
	get: return trick_system.best_waves
var flow_multiplier: float:
	get: return trick_system.flow_multiplier
var is_critical_pocket: bool:
	get: return trick_system.is_critical_pocket
var pocket_ratio: float:
	get: return trick_system.pocket_ratio
var last_judge_note: String:
	get: return trick_system.last_judge_note
var special_meter: float:
	get: return trick_system.special_meter
var special_active: bool:
	get: return trick_system.special_active

# Board quiver properties
var _board_speed_bonus: float = 0.0
var _board_planing_area: float = 1.0
var _board_grip_mult: float = 1.0
var _board_fin_cavitation_deg: float = 17.5
var _board_barrel_stability: float = 1.0
var _board_air_boost: float = 1.0
var _board_spin_mult: float = 1.0

# Damped spring-mass Center of Mass (x = fore/aft trim, y = heel/toe rail lean)
var _com_pos: Vector2 = Vector2.ZERO
var _com_vel: Vector2 = Vector2.ZERO
var _com_crouch: float = 0.16
var _rail_roll_rad: float = 0.0

# Deterministic timers & phase accumulators
var _intro_timer: float = 0.0
var _duck_dive_timer: float = 0.0
var _next_surge_timer: float = 6.0
var _surge_window_timer: float = 0.0
var _time_since_stroke: float = 1.0
var _tail_lift_pulsed: bool = false
var _pump_armed_zone: int = 0
var _time_since_last_pump: float = 1.0
var _pearl_risk_timer: float = 0.0
var _barrel_stall_timer: float = 0.0
var _barrel_haptic_accum: float = 0.0
var _drift_haptic_accum: float = 0.0
var _backwash_cooldown: float = 0.0
var _paddle_rock_phase: float = 0.0
## Overhand crawl animation phase (cycles) and queued stroke from taps (cycles still to play).
var paddle_anim_phase: float = 0.0
var _paddle_anim_debt: float = 0.0
var _paddle_anim_intensity: float = 0.0
## Arm turnover rates (cycles per second). One cycle = a left and a right stroke.
@export var paddle_anim_glide_rate: float = 0.30
@export var paddle_anim_sprint_rate: float = 1.35
@export var paddle_anim_tap_catchup: float = 2.8
var _claim_timer: float = 0.0
var _wipeout_timer: float = 0.0

# Air kinematics
var _air_pos: Vector3 = Vector3.ZERO
var _air_vel: Vector3 = Vector3.ZERO
var _air_launch_lip_y: float = 0.0
var _air_spin_deg: float = 0.0
var _target_spin_deg: float = 0.0
var _active_grab_timer: float = 0.0
var _active_air_trick: String = ""
var _air_trick_lockout_timer: float = 0.0
var _launch_buffer_timer: float = 0.0
var _face_trick_cooldown: float = 0.0
var _lip_coyote_timer: float = 0.0
## While > 0 the board is sliding back down off the lip, whatever the stick asks for.
var _lip_slide_timer: float = 0.0
## Manual air spin only arms once the stick has been centred after take-off.
var _air_spin_armed: bool = false
var _active_face_trick: String = ""
var _face_trick_timer: float = 0.0
var _face_trick_duration: float = 0.42
var _landing_compression: float = 0.0
var _slab_bonus_cooldown: float = 0.0
var _wedge_bonus_cooldown: float = 0.0
var _launched_from_wedge: bool = false
var _pending_tricks: Array[String] = []

# Wipeout kinematics
var _board_wipeout_vel: Vector3 = Vector3.ZERO
var _body_wipeout_vel: Vector3 = Vector3.ZERO


func _ready() -> void:
	if wave_surface == null:
		wave_surface = get_parent().get_node_or_null("WaveSurface") as WaveSurface
	if touch_controls == null:
		touch_controls = get_tree().get_first_node_in_group("touch_controls") as TouchControls
	if touch_controls != null:
		touch_controls.trick_swiped.connect(_on_trick_swiped)
		touch_controls.swipe_up_triggered.connect(_on_swipe_up)
		touch_controls.swipe_down_triggered.connect(_on_swipe_down)
		touch_controls.paddle_stroked.connect(_on_paddle_stroke)
		touch_controls.special_triggered.connect(_on_special_triggered)
		touch_controls.intro_skip_requested.connect(skip_intro)
		touch_controls.right_tapped.connect(_on_right_tapped)

	rig = SurferRig.new()
	rig.name = "SurferRig"
	add_child(rig)
	rig.setup({
		"primary": custom_surfer_scene_path,
		"paddle": paddle_anim_scene_path,
		"duck_dive": duck_dive_anim_scene_path,
		"popup": popup_anim_scene_path,
		"barrel": barrel_anim_scene_path,
		"air": air_anim_scene_path,
		"claim": claim_anim_scene_path,
		"wipeout": wipeout_anim_scene_path,
	})

	vfx = SurferVFX.new()
	vfx.name = "SurferVFX"
	add_child(vfx)
	vfx.setup()

	set_board_type(BoardType.SHORTBOARD)
	reset_run()


func _exit_tree() -> void:
	Engine.time_scale = 1.0


func _physics_process(delta: float) -> void:
	if wave_surface == null:
		return

	if touch_controls != null:
		touch_controls.lean_mode = state == State.CARVE or state == State.BARREL
	_update_time_scale(delta)
	_tube_feedback_cooldown = maxf(0.0, _tube_feedback_cooldown - delta)
	_time_since_last_pump += delta
	_time_since_stroke += delta
	if _claim_timer > 0.0:
		_claim_timer = maxf(0.0, _claim_timer - delta)
	if tube_spit_boost_timer > 0.0:
		tube_spit_boost_timer = maxf(0.0, tube_spit_boost_timer - delta)
	if _air_trick_lockout_timer > 0.0:
		_air_trick_lockout_timer = maxf(0.0, _air_trick_lockout_timer - delta)
	if _launch_buffer_timer > 0.0:
		_launch_buffer_timer = maxf(0.0, _launch_buffer_timer - delta)
	if _face_trick_cooldown > 0.0:
		_face_trick_cooldown = maxf(0.0, _face_trick_cooldown - delta)
	if _lip_coyote_timer > 0.0:
		_lip_coyote_timer = maxf(0.0, _lip_coyote_timer - delta)
	if _lip_slide_timer > 0.0:
		_lip_slide_timer = maxf(0.0, _lip_slide_timer - delta)
	if _face_trick_timer > 0.0:
		_face_trick_timer = maxf(0.0, _face_trick_timer - delta)
		if _face_trick_timer <= 0.0:
			_active_face_trick = ""
	if _landing_compression > 0.0:
		_landing_compression = maxf(0.0, _landing_compression - delta * 2.8)
	if _slab_bonus_cooldown > 0.0:
		_slab_bonus_cooldown = maxf(0.0, _slab_bonus_cooldown - delta)
	if _wedge_bonus_cooldown > 0.0:
		_wedge_bonus_cooldown = maxf(0.0, _wedge_bonus_cooldown - delta)

	var special_ended := trick_system.tick_special(delta)
	if special_ended:
		special_state_changed.emit(trick_system.special_meter, false)

	match state:
		State.INTRO_BEACH:
			_step_intro_beach(delta)
		State.PADDLE:
			_step_paddle(delta)
		State.DROP_IN:
			_step_drop_in(delta)
		State.CARVE:
			_step_carve(delta)
		State.BARREL:
			_step_barrel(delta)
		State.AIR:
			_step_air(delta)
		State.WIPEOUT:
			_step_wipeout(delta)

	var holding_paddle := _is_holding_paddle()
	_advance_paddle_anim(holding_paddle, delta)
	var face_t := (1.0 - _face_trick_timer / maxf(0.1, _face_trick_duration)) if _face_trick_timer > 0.0 else 0.0
	rig.update_rig_pose(
		int(state),
		_com_pos,
		_com_crouch,
		_duck_dive_timer > 0.0,
		holding_paddle,
		paddle_stamina,
		_claim_timer > 0.0,
		_active_air_trick if _active_grab_timer > 0.0 else "",
		delta,
		drop_progress,
		_active_face_trick,
		face_t,
		_landing_compression
	)
	vfx.update_fx(
		delta,
		global_position,
		global_basis,
		int(state),
		speed_z,
		s_vel,
		is_fin_drifting,
		wave_surface,
		wave_z,
		min_air_speed_z,
		show_training_guides,
		wave_s
	)


func set_board_type(new_type: BoardType) -> void:
	board_type = new_type
	match board_type:
		BoardType.SHORTBOARD:
			_board_speed_bonus = 0.0
			_board_planing_area = 1.0
			_board_grip_mult = 1.0
			_board_fin_cavitation_deg = fin_cavitation_deg
			_board_barrel_stability = 1.0
			_board_air_boost = 1.04
			_board_spin_mult = 1.06
		BoardType.TWIN_FISH:
			_board_speed_bonus = 1.5
			_board_planing_area = 1.22
			_board_grip_mult = 0.85
			_board_fin_cavitation_deg = fin_cavitation_deg - 3.8
			_board_barrel_stability = 0.92
			_board_air_boost = 0.92
			_board_spin_mult = 0.96
		BoardType.BIG_WAVE_GUN:
			_board_speed_bonus = 1.2
			_board_planing_area = 1.16
			_board_grip_mult = 1.18
			_board_fin_cavitation_deg = fin_cavitation_deg + 4.5
			_board_barrel_stability = 1.42
			_board_air_boost = 0.78
			_board_spin_mult = 0.76

	if rig != null:
		rig.update_board_shape(int(board_type))


func set_outfit_type(outfit: SurferRig.OutfitType) -> void:
	if rig != null:
		rig.set_outfit(outfit)


func get_outfit_name() -> String:
	return rig.get_outfit_name() if rig != null else "Dawn Patrol Wetsuit"


func reset_run() -> void:
	Engine.time_scale = 1.0
	max_recorded_air_height_m = 0.0
	trick_system.reset_heat()
	if vfx != null:
		vfx.clear_wake()
	_start_beach_intro()
	score_updated.emit(0, 0)
	special_state_changed.emit(0.0, false)


func skip_intro() -> void:
	if state == State.INTRO_BEACH and _intro_timer > 0.35:
		if wave_surface != null:
			wave_surface.set_wave_build(1.0)
		intro_progress = 1.0
		_enter_paddle(initial_paddle_lead_z)


func finalize_active_wave() -> void:
	if trick_system.w_stood_up:
		_finalize_wave_score(false, "HEAT_HORN_FINISH")


func trigger_stand_up() -> void:
	if state == State.DROP_IN:
		_execute_popup()
	elif state == State.PADDLE:
		_stand_up_from_paddle()


## STAND UP works at any time. With a wave rolling in under you it forces the take-off now (an early,
## slower entry than waiting for the flash). With nothing under you, you hop up on flat water and lose
## your paddle speed.
func _stand_up_from_paddle() -> void:
	var rel_z := wave_z - wave_surface.get_break_z()
	if rel_z >= 1.8 and rel_z <= 24.0 and _duck_dive_timer <= 0.0:
		var takeoff := wave_surface.get_takeoff_zone_info(wave_z, wave_s)
		trick_system.takeoff_commitment = float(takeoff["commitment"]) * clampf(paddle_speed_ratio, 0.4, 1.0)
		drop_progress = 0.0
		drop_balance = 0.0
		duck_dive_alert = false
		wave_s = clampf(wave_s, 0.30, 0.70)
		_set_state(State.DROP_IN)
		_execute_popup()
	else:
		speed_z = maxf(3.4, speed_z * 0.45)
		paddle_stamina = maxf(0.0, paddle_stamina - 0.08)
		_vibrate(18)
		prompt_updated.emit("NO WAVE UNDER YOU YET — BACK DOWN AND PADDLE", Color(1.0, 0.80, 0.40))


## The pop-up sweet spot during the drop: STAND UP flashes while this is true.
func is_optimal_stand_up_time() -> bool:
	return state == State.DROP_IN and drop_progress >= popup_sweet_from and drop_progress <= popup_sweet_to


func trigger_special_action() -> void:
	_on_special_triggered()


func quick_restart_wave() -> void:
	if state == State.INTRO_BEACH:
		skip_intro()
		return
	Engine.time_scale = 1.0
	_wipeout_timer = 0.0
	_enter_paddle(respawn_paddle_lead_z)


func award_hazard_bonus(bonus_id: String, display_label: String, _base_points: int, _special_gain: float) -> void:
	var res := trick_system.register_maneuver(bonus_id, 1.0)
	res["label"] = display_label
	_vibrate(24)
	if vfx != null:
		vfx.emit_burst(14)
	_emit_trick_feedback(res)


func trigger_hazard_wipeout(reason: String) -> void:
	if state != State.WIPEOUT:
		_enter_wipeout(reason)


func _vibrate(ms: int) -> void:
	if enable_haptics:
		Input.vibrate_handheld(ms)


func get_target_time_scale() -> float:
	if enable_slow_motion:
		if state == State.AIR:
			return air_time_scale
		if state == State.BARREL:
			return tube_time_scale
	return 1.0


## Eases Engine.time_scale toward the current state's speed. Physics still ticks 60 times per real
## second (each step is just shorter), so controls stay smooth and responsive in slow motion.
func _update_time_scale(delta: float) -> void:
	var target := get_target_time_scale()
	var now := Engine.time_scale
	if absf(now - target) < 0.005:
		Engine.time_scale = target
		return
	var real_dt := delta / maxf(now, 0.1)
	Engine.time_scale = lerpf(now, target, 1.0 - exp(-slowmo_ease * real_dt))


func _reset_visual_parts() -> void:
	_com_pos = Vector2.ZERO
	_com_vel = Vector2.ZERO
	_com_crouch = 0.16
	_rail_roll_rad = 0.0
	_lip_coyote_timer = 0.0
	_active_face_trick = ""
	_face_trick_timer = 0.0
	_landing_compression = 0.0
	_launched_from_wedge = false
	if rig != null:
		rig.reset_pose()


func _start_beach_intro() -> void:
	trick_system.reset_wave()
	_reset_visual_parts()
	if wave_surface != null:
		wave_surface.set_wave_build(0.0)
	var break_z := wave_surface.get_break_z() if wave_surface else 0.0
	wave_z = break_z + initial_paddle_lead_z + 16.0
	wave_s = 0.16
	speed_z = paddle_cruise_speed
	s_vel = 0.0
	intro_progress = 0.0
	_intro_timer = 0.0
	barrel_depth = 0.0
	tube_spit_charge = 0.0
	tube_spit_boost_timer = 0.0
	_set_state(State.INTRO_BEACH)
	prompt_updated.emit("DAWN PATROL — SWELL BUILDING ON THE HORIZON", Color(0.98, 0.93, 0.80))


func _step_intro_beach(delta: float) -> void:
	_intro_timer += delta
	intro_progress = clampf(_intro_timer / maxf(0.1, intro_duration), 0.0, 1.0)

	# Smoothly raise the flat ocean (0.0) into a curling breaking wave (1.0) across the 8-second sweep
	var build_curve := smoothstep(0.08, 0.92, intro_progress)
	if wave_surface != null:
		wave_surface.set_wave_build(build_curve)

	# Wave rolls in from 72m -> 56m behind the surfer while surfer sits in calm outer water
	var target_lead := lerpf(initial_paddle_lead_z + 16.0, initial_paddle_lead_z, smoothstep(0.0, 1.0, intro_progress))
	wave_z = wave_surface.get_break_z() + target_lead
	wave_s = lerpf(0.16, 0.22, smoothstep(0.15, 1.0, intro_progress))
	var sample := wave_surface.sample(wave_z, wave_s)
	_align_to_surface(sample, 0.0, 0.0)

	if intro_progress < 0.40:
		prompt_updated.emit("DAWN PATROL — READING THE INCOMING SWELL", Color(0.98, 0.93, 0.80))
	elif intro_progress < 0.78:
		prompt_updated.emit("OUTSIDE SET BUILDING BEHIND YOU — GET READY", Color(0.65, 0.95, 0.94))
	else:
		prompt_updated.emit("WAVE APPROACHING — TAP RIGHT TO PADDLE IN!", Color(0.45, 0.98, 0.76))

	if _intro_timer >= intro_duration:
		if wave_surface != null:
			wave_surface.set_wave_build(1.0)
		_enter_paddle(initial_paddle_lead_z)


func _enter_paddle(lead_z: float) -> void:
	Engine.time_scale = 1.0
	trick_system.reset_wave()
	_reset_visual_parts()
	if vfx != null:
		vfx.clear_wake()
	if wave_surface != null:
		wave_surface.set_wave_build(1.0)
		wave_surface.advance_set_wave()
	var break_z := wave_surface.get_break_z() if wave_surface else 0.0
	wave_z = break_z + lead_z
	wave_s = 0.22
	speed_z = paddle_cruise_speed
	s_vel = 0.0
	barrel_depth = 0.0
	tube_spit_charge = 0.0
	tube_spit_boost_timer = 0.0
	paddle_speed_ratio = 0.40
	paddle_stamina = 1.0
	tail_lift_ratio = 0.0
	_tail_lift_pulsed = false
	duck_dive_alert = false
	_duck_dive_timer = 0.0
	_next_surge_timer = 7.5
	_surge_window_timer = 0.0
	drop_progress = 0.0
	drop_balance = 0.0
	bottom_turn_charge = 0.0
	rail_catch_risk = 0.0
	fin_slip_deg = 0.0
	is_fin_drifting = false
	planing_ratio = 0.0
	lip_launch_ready = false
	barrel_balance = 0.0
	whitewash_now = 0.0
	on_flats = false
	_reset_tube_balance()
	lean_input_now = 0.0
	_pump_armed_zone = 0
	_pearl_risk_timer = 0.0
	_barrel_stall_timer = 0.0
	_set_state(State.PADDLE)
	prompt_updated.emit("WAVE ROLLING IN BEHIND YOU — PADDLE INTO POSITION", Color(0.86, 0.95, 0.98))


func _update_com_spring(target: Vector2, target_crouch: float, delta: float) -> void:
	var accel := (target - _com_pos) * com_stiffness - _com_vel * com_damping
	_com_vel += accel * delta
	_com_pos += _com_vel * delta
	_com_pos.x = clampf(_com_pos.x, -1.0, 1.0)
	_com_pos.y = clampf(_com_pos.y, -1.0, 1.0)
	_com_crouch = lerpf(_com_crouch, clampf(target_crouch, 0.0, 1.0), clampf(8.5 * delta, 0.0, 1.0))


func _lean_input() -> float:
	return clampf(touch_controls.lean_input, -1.0, 1.0) if touch_controls != null else 0.0


## 0..1 braking: lean back on the right thumb (or Space) to slow down and stall.
func _stall_amount() -> float:
	var amt := clampf((-_lean_input() - 0.15) / 0.6, 0.0, 1.0)
	if touch_controls != null and touch_controls.is_stalling:
		amt = 1.0
	return amt


## 0..1 how close the pinned needle is to bucking the rider off.
func get_tube_balance_fail_ratio() -> float:
	return clampf(_tube_balance_fail_timer / maxf(0.01, tube_balance_fail_sec), 0.0, 1.0)


## A clean finish: the rider glides to a stop on the inside flats. Scores the wave, no wipeout.
func _finish_ride_on_flats() -> void:
	on_flats = false
	whitewash_now = 0.0
	_vibrate(20)
	_finalize_wave_score(false, "RODE_IT_IN")
	prompt_updated.emit("RIDE COMPLETE — PADDLING BACK OUT FOR THE NEXT ONE", Color(0.55, 1.0, 0.72))
	_enter_paddle(respawn_paddle_lead_z)


func _reset_tube_balance() -> void:
	tube_balance = 0.0
	tube_balance_vel = 0.0
	tube_balance_difficulty = 0.0
	tube_time = 0.0
	_tube_balance_fail_timer = 0.0
	_tube_gnarly_announced = false


## Hold anywhere on the right half, or hold the PADDLE button, to sprint-paddle.
func _is_holding_paddle() -> bool:
	if touch_controls == null:
		return false
	return touch_controls.is_stalling or touch_controls.paddle_button_held


func _advance_paddle_anim(holding: bool, delta: float) -> void:
	var prone := state == State.PADDLE or state == State.INTRO_BEACH
	if not prone or _duck_dive_timer > 0.0:
		_paddle_anim_debt = 0.0
		return
	var rate := paddle_anim_glide_rate * (0.6 if state == State.INTRO_BEACH else 1.0)
	if holding and state == State.PADDLE and paddle_stamina > 0.04:
		rate = paddle_anim_sprint_rate * lerpf(0.65, 1.0, clampf(paddle_stamina / 0.4, 0.0, 1.0))
	# Each tap queues half a cycle (one arm) that plays out fast, so taps read as snappy strokes.
	var catchup := minf(_paddle_anim_debt, paddle_anim_tap_catchup * delta)
	_paddle_anim_debt -= catchup
	paddle_anim_phase = fposmod(paddle_anim_phase + rate * delta + catchup, 1000.0)
	var want := 1.0 if (holding or _paddle_anim_debt > 0.05) else 0.2
	_paddle_anim_intensity = lerpf(_paddle_anim_intensity, want, clampf(6.0 * delta, 0.0, 1.0))
	if rig != null:
		rig.paddle_phase = paddle_anim_phase
		rig.paddle_intensity = _paddle_anim_intensity


func _step_paddle(delta: float) -> void:
	var steer := touch_controls.steer_input if touch_controls else Vector2.ZERO
	var holding_paddle := _is_holding_paddle()

	if _duck_dive_timer > 0.0:
		_duck_dive_timer = maxf(0.0, _duck_dive_timer - delta)
	else:
		_next_surge_timer -= delta
		if _next_surge_timer <= 0.0 and paddle_eta_sec > 4.2:
			_surge_window_timer = 1.40
			_next_surge_timer = 8.2
			duck_dive_alert = true
			_vibrate(16)

	if _surge_window_timer > 0.0:
		_surge_window_timer -= delta
		if _duck_dive_timer > 0.0:
			_surge_window_timer = 0.0
			duck_dive_alert = false
			speed_z = minf(wave_surface.peel_speed * 1.08, speed_z + 1.4)
			vfx.emit_burst(12)
			prompt_updated.emit("CLEAN DUCK DIVE — HOLD YOUR LINE", Color(0.65, 0.95, 0.85))
		elif _surge_window_timer <= 0.0:
			duck_dive_alert = false
			wave_z += 3.5
			speed_z = maxf(4.2, speed_z - 2.2)
			paddle_stamina = maxf(0.0, paddle_stamina - 0.12)
			_vibrate(40)
			vfx.emit_burst(16)
			prompt_updated.emit("WASHED BACK BY CHOP — SWIPE DOWN TO DUCK DIVE", Color(1.0, 0.52, 0.34))

	var pre_rel_z := wave_z - wave_surface.get_break_z()
	var target_s_vel := steer.y * 0.52
	# Natural ocean swell draw-up lifts the surfer smoothly from the calm outer shoulder onto the face
	# as the approaching wave rolls within 32m
	if absf(steer.y) < 0.12 and pre_rel_z < 34.0 and wave_s < 0.50:
		target_s_vel += 0.13
	s_vel = lerpf(s_vel, target_s_vel, 5.0 * delta)
	wave_s = clampf(wave_s + s_vel * delta, 0.14, 0.78)

	var base_cruise := minf(paddle_cruise_speed, wave_surface.peel_speed * 0.36)
	var target_paddle := base_cruise + steer.x * 1.4
	# While the wave rolls in from 56m back, keep paddle speed well below peel_speed so the wave
	# steadily closes the gap in ~5-6s, then open full sprint speed inside 22m as the tail lifts!
	var paddle_speed_cap := wave_surface.peel_speed * (1.08 if pre_rel_z <= 22.0 else 0.44)
	if holding_paddle and _duck_dive_timer <= 0.0 and paddle_stamina > 0.04:
		var fatigue_mult := lerpf(0.42, 1.0, clampf(paddle_stamina / 0.35, 0.0, 1.0))
		speed_z += paddle_hold_accel * _board_planing_area * fatigue_mult * delta
		var drain_scale := 0.20 if pre_rel_z > 22.0 else 1.0
		paddle_stamina = maxf(0.50 if pre_rel_z > 22.0 else 0.0, paddle_stamina - stamina_drain_hold * drain_scale * delta)
		_paddle_rock_phase += delta * 13.5
		if _time_since_stroke >= 0.48:
			_on_paddle_stroke(true)
	else:
		speed_z = lerpf(speed_z, target_paddle, paddle_drag * delta)
		paddle_stamina = minf(1.0, paddle_stamina + stamina_regen_rate * delta)
		_paddle_rock_phase += delta * 4.5
	speed_z = clampf(speed_z, 3.4, paddle_speed_cap)

	wave_z += speed_z * delta
	var sample := wave_surface.sample(wave_z, wave_s)
	var takeoff := wave_surface.get_takeoff_zone_info(wave_z, wave_s)
	takeoff_alignment = takeoff["alignment"]
	var rel_z: float = takeoff["rel_z"]
	var closing_speed := maxf(1.5, wave_surface.peel_speed - speed_z)
	paddle_eta_sec = maxf(0.0, (rel_z - 14.0) / closing_speed)

	var updraft: float = sample["updraft_speed"]
	tail_lift_ratio = clampf(1.0 - (rel_z - 5.0) / 16.0, 0.0, 1.0) * clampf(sample["steepness"] * 1.5 + updraft * 0.08, 0.0, 1.0)
	if tail_lift_ratio >= 0.48 and not _tail_lift_pulsed:
		_tail_lift_pulsed = true
		_vibrate(14)

	var catch_speed := wave_surface.peel_speed * (0.80 / sqrt(_board_planing_area))
	paddle_speed_ratio = clampf(speed_z / catch_speed, 0.0, 1.0)
	planing_ratio = paddle_speed_ratio

	_align_to_surface(sample, s_vel * 0.25, 0.0)
	if _duck_dive_timer > 0.0:
		global_position -= sample["normal"] * 0.85
	elif rig.visual_root != null:
		# Body rolls toward the pulling arm, in step with the stroke.
		rig.visual_root.rotation_degrees.z = sin(paddle_anim_phase * TAU) * lerpf(2.5, 7.0, _paddle_anim_intensity)
		rig.visual_root.rotation_degrees.x = -tail_lift_ratio * 14.0

	if takeoff_alignment == "TOO_DEEP" and rel_z < 2.2:
		_enter_wipeout("LIP_GUILLOTINE")
		return

	if rel_z < 1.8 and paddle_speed_ratio < 0.78:
		if takeoff_alignment == "TOO_DEEP" or sample["curl_amount"] > 1.06:
			_enter_wipeout("OVER_THE_FALLS")
		else:
			_handle_missed_wave()
		return

	if rel_z <= 16.0 and paddle_speed_ratio >= 0.78 and wave_s >= 0.32 and wave_s <= 0.78 and _duck_dive_timer <= 0.0:
		trick_system.takeoff_commitment = float(takeoff["commitment"])
		drop_progress = 0.0
		drop_balance = clampf(-steer.x * 0.22, -0.30, 0.30)
		duck_dive_alert = false
		_vibrate(32)
		_set_state(State.DROP_IN)
		var zone_tag := "CRITICAL PEAK" if takeoff_alignment == "SWEET_SPOT" else "SHOULDER ENTRY"
		prompt_updated.emit("%s — STAND UP WHEN THE BUTTON FLASHES!" % zone_tag, Color(0.88, 0.98, 0.90))
	elif duck_dive_alert:
		prompt_updated.emit("INCOMING CHOP — SWIPE DOWN TO DUCK DIVE", Color(1.0, 0.78, 0.32))
	elif takeoff_alignment == "TOO_DEEP":
		prompt_updated.emit("TOO DEEP BEHIND THE PEAK — ANGLE OUT (D)", Color(1.0, 0.42, 0.34))
	elif paddle_stamina < 0.22:
		prompt_updated.emit("ARMS BURNING — GLIDE & RECOVER STAMINA", Color(1.0, 0.64, 0.30))
	elif rel_z <= 19.0:
		prompt_updated.emit("TAIL LIFTING — TAP TO SPRINT PADDLE INTO THE DROP!", Color(0.45, 0.96, 0.82))
	else:
		prompt_updated.emit("PADDLING INTO POSITION (%.0fs TO PEAK)" % paddle_eta_sec, Color(0.88, 0.92, 0.96))


func _handle_missed_wave() -> void:
	_vibrate(24)
	prompt_updated.emit("MISSED WAVE — CATCHING NEXT SET WAVE", Color(1.0, 0.72, 0.35))
	_enter_paddle(respawn_paddle_lead_z)


func _step_drop_in(delta: float) -> void:
	var steer := touch_controls.steer_input if touch_controls else Vector2.ZERO
	drop_progress += delta / drop_in_duration

	var sample := wave_surface.sample(wave_z, wave_s)
	var steepness: float = sample["steepness"]

	speed_z = lerpf(speed_z, wave_surface.peel_speed * 1.08 + _board_speed_bonus * 0.5, 3.0 * delta)
	wave_z += speed_z * delta
	wave_s = clampf(wave_s - (0.28 + steepness * 0.22) * delta, 0.22, 0.80)

	var wobble := sin(wave_surface.elapsed_time * 8.2) * (0.30 + trick_system.takeoff_commitment * 0.34) / _board_barrel_stability
	drop_balance = drop_balance * clampf(1.0 - 0.85 * delta, 0.0, 1.0) + (wobble + steer.x * 2.2) * delta
	_update_com_spring(Vector2(steer.x * 0.5, drop_balance), 0.72, delta)

	sample = wave_surface.sample(wave_z, wave_s)
	_align_to_surface(sample, -0.45, drop_balance * 0.35)
	if rig.visual_root != null:
		rig.visual_root.rotation_degrees.z = clampf(drop_balance * 28.0, -32.0, 32.0)

	if absf(drop_balance) >= 1.15:
		_enter_wipeout("LOST_DROP_BALANCE")
		return
	if drop_progress >= 0.96:
		if absf(drop_balance) >= 0.88:
			_enter_wipeout("PEARLED_DROP")
		else:
			_execute_popup()
		return

	if drop_progress >= popup_sweet_from and drop_progress <= popup_sweet_to:
		prompt_updated.emit("STAND UP NOW!", Color(0.40, 0.98, 0.68))


func _execute_popup() -> void:
	trick_system.w_stood_up = true
	var bal_err := absf(drop_balance)
	var in_sweet := drop_progress >= popup_sweet_from and drop_progress <= popup_sweet_to

	if in_sweet and bal_err < 0.46:
		trick_system.w_commitment += 1.55 * trick_system.takeoff_commitment
		trick_system.takeoff_quality = "Critical late drop" if trick_system.takeoff_commitment >= 0.78 else "Clean entry"
		trick_system.flow_multiplier = 1.4
		speed_z = minf(max_speed_z + _board_speed_bonus, base_speed_z + 4.2 + _board_speed_bonus)
		_vibrate(46)
		vfx.emit_burst(20)
		var res := trick_system.register_maneuver("PERFECT_POPUP", 1.2 if trick_system.takeoff_commitment >= 0.78 else 1.0)
		_emit_trick_feedback(res)
	elif drop_progress >= 0.30 and drop_progress <= 0.94:
		trick_system.w_commitment += 0.85 * trick_system.takeoff_commitment
		trick_system.takeoff_quality = "Steady drop-in"
		trick_system.flow_multiplier = 1.15
		speed_z = base_speed_z + 1.6 + _board_speed_bonus
		_vibrate(24)
		trick_landed.emit("CLEAN ENTRY", 150, 1.0)
	else:
		trick_system.w_commitment += 0.30
		trick_system.takeoff_quality = "Early shoulder takeoff"
		trick_system.flow_multiplier = 1.0
		speed_z = base_speed_z - 1.0 + _board_speed_bonus
		trick_landed.emit("EARLY SHOULDER ENTRY", 80, 0.65)

	_reset_visual_parts()
	_set_state(State.CARVE)
	prompt_updated.emit("RIDE THE OPEN SHOULDER — PUMP, CARVE, OR STALL FOR THE TUBE", Color(0.90, 0.95, 0.98))


func _step_carve(delta: float) -> void:
	var lean := _lean_input()
	var stall_amt := _stall_amount()
	on_flats = wave_s < 0.0
	# On the flats the board is allowed to slow right down (that's how the ride ends).
	var speed_floor := flats_finish_speed * 0.8 if on_flats else min_speed_z
	var stalling := stall_amt >= 0.5
	lean_input_now = lean

	var sample := wave_surface.sample(wave_z, wave_s)
	var steer := _map_steer_to_wave(touch_controls.steer_input if touch_controls else Vector2.ZERO, sample)
	if _lip_slide_timer > 0.0:
		steer = Vector2(0.75, -0.55)
	carve_input = steer
	var steepness: float = sample["steepness"]
	var curl: float = sample["curl_amount"]
	var pocket_energy: float = sample["pocket_energy"]
	var updraft_speed: float = sample["updraft_speed"]
	var chop_offset: float = sample["chop_offset"]
	var backwash_bump: float = sample["backwash_bump"]
	var ahead_sec := wave_surface.get_section_profile(wave_z + 16.0)
	upcoming_section_name = str(ahead_sec["name"])

	if _backwash_cooldown > 0.0:
		_backwash_cooldown = maxf(0.0, _backwash_cooldown - delta)
	elif backwash_bump > 0.28 and speed_z > 11.0:
		# Deterministic backwash buck direction based on wave phase (zero randf()!)
		_backwash_cooldown = 0.85
		var absorb := lerpf(1.0, 0.30, _com_crouch)
		var buck_dir := 1.0 if sin(wave_z * 1.7 + wave_surface.elapsed_time * 3.1) >= 0.0 else -1.0
		_com_vel.y += buck_dir * 3.4 * absorb
		s_vel += 0.20 * absorb
		_vibrate(22)
		vfx.emit_burst(14)
		if absorb > 0.65:
			rail_catch_risk = minf(1.0, rail_catch_risk + 0.34)

	# Leaning forward (+x) trims board flat for speed; leaning back (-x) weights tail for sharper rail carves
	var desired_crouch := 0.24 + clampf(absf(chop_offset) * 1.5, 0.0, 0.16)
	if stalling or (wave_s <= 0.36 and bottom_turn_charge > 0.20):
		desired_crouch = 0.78
	elif absf(steer.y) > 0.55:
		desired_crouch = 0.52
	# Fore/aft weight comes from the right thumb; the left thumb only points the board.
	var fore_aft := minf(lean, -stall_amt * 0.8) if stall_amt > 0.0 else lean
	_update_com_spring(Vector2(fore_aft, steer.y), desired_crouch, delta)

	var rel_flow_speed := speed_z + updraft_speed * 0.38
	planing_ratio = clampf((rel_flow_speed * _board_planing_area - 5.5) / 13.0, 0.0, 1.25)

	var back_foot_load := clampf(-_com_pos.x, 0.0, 1.0)
	# Fin slip comes from how hard the rider is asking the board to turn beyond what it is doing.
	# A committed turn always has heading error (the board is still coming round), so only the first
	# ~50 degrees of it count as fin load; low speed makes the same demand much harder on the rail.
	var heading_error := absf(angle_difference(carve_heading, _carve_target_heading(steer)))
	var turn_demand := clampf(heading_error / 0.9, 0.0, 1.0) * clampf(steer.length() * 1.4, 0.0, 1.0)
	var bog_speed := rail_bog_speed_threshold * 0.75
	var slow_f := clampf((bog_speed + 0.5 - speed_z) / 2.0, 0.0, 1.0)
	var raw_slip := turn_demand * 12.5 * (1.0 + back_foot_load * 0.55) * (1.0 + slow_f * 0.6)
	fin_slip_deg = lerpf(fin_slip_deg, raw_slip, clampf(10.0 * delta, 0.0, 1.0))

	var cav_thresh := _board_fin_cavitation_deg
	is_fin_drifting = fin_slip_deg >= cav_thresh and speed_z >= bog_speed and back_foot_load > 0.18
	var over_carving := (fin_slip_deg >= cav_thresh * 1.18 and not is_fin_drifting and speed_z < bog_speed) or (absf(steer.y) > 0.82 and planing_ratio < 0.12)

	if over_carving:
		speed_z = maxf(speed_floor, speed_z - 5.5 * delta)
		rail_catch_risk = minf(1.0, rail_catch_risk + (delta / rail_catch_time) / _board_barrel_stability)
		if rail_catch_risk >= 1.0:
			_enter_wipeout("RAIL_CATCH")
			return
	else:
		rail_catch_risk = maxf(0.0, rail_catch_risk - delta * 2.2)

	var fin_hold_mult := 1.0
	if is_fin_drifting:
		fin_hold_mult = 0.70
		speed_z = maxf(speed_floor, speed_z - 2.2 * delta)
		_drift_haptic_accum += delta
		if _drift_haptic_accum >= 0.14:
			_drift_haptic_accum = 0.0
			_vibrate(8)
	elif over_carving:
		fin_hold_mult = 0.50
	else:
		_drift_haptic_accum = 0.0

	var special_drive := trick_system.get_carve_drive_mult()
	var rail_edge_drag := absf(_com_pos.y) * 2.0 * _board_grip_mult
	var effective_grip := rail_grip * _board_grip_mult * (1.0 + back_foot_load * 0.36) * fin_hold_mult * special_drive
	_update_carve_heading(steer, back_foot_load, delta)
	var target_s_vel := sin(carve_heading) * speed_z * carve_face_scale * special_drive * (1.0 + back_foot_load * 0.10) + updraft_speed * 0.020
	# Heading drives face travel directly; impulses (pumps, backwash) still nudge s_vel briefly.
	s_vel = lerpf(s_vel, target_s_vel, clampf((effective_grip + 9.0) * delta, 0.0, 1.0))
	# Sharp turns bleed speed; smooth arcs keep it.
	speed_z = maxf(speed_floor, speed_z - carve_turn_rate_now * carve_turn_rate_now * carve_turn_drag * delta)

	# Gravity-driven speed boost dropping down the face; climb trades modest speed for lip projection
	if s_vel < -0.05:
		speed_z += absf(s_vel) * steepness * gravity_drop_boost * delta
	elif s_vel > 0.15:
		speed_z -= (s_vel * 1.65 + rail_edge_drag * 0.22) * delta

	_process_timing_pump(steer.y, steepness, delta)

	if wave_s <= 0.36 and speed_z >= 10.5:
		bottom_turn_charge = minf(1.0, bottom_turn_charge + delta * (0.95 + _com_crouch * 0.35))
	elif wave_s > 0.56:
		bottom_turn_charge = maxf(0.0, bottom_turn_charge - delta * 0.32)

	var forward_risk := 1.35 if _com_pos.x > 0.38 else 1.0
	if curl >= 0.92 and wave_s >= 0.58 and s_vel <= -0.52 and _com_pos.x > -0.15:
		_pearl_risk_timer += delta * forward_risk / _board_barrel_stability
		if _pearl_risk_timer >= 0.26:
			_enter_wipeout("PEARLED_NOSEDIVE")
			return
	else:
		_pearl_risk_timer = maxf(0.0, _pearl_risk_timer - delta * 2.2)

	# Open-Shoulder Sweet Spot: drifting too far out in front naturally slows down below peel_speed
	# so the breaking power pocket catches back up (allowing a roundhouse cutback!) instead of kicking out.
	var rel_z := wave_z - wave_surface.get_break_z()
	var on_flat_shoulder := curl < 0.34 or rel_z > wave_surface.open_shoulder_length * 0.72
	# Whitewash behind the curl: drags you back and shoves you inshore; let it catch you and it's over.
	whitewash_now = wave_surface.get_whitewash_intensity(wave_z, wave_s)
	if whitewash_now > 0.0:
		speed_z = maxf(speed_floor, speed_z - whitewash_drag * minf(whitewash_now, 1.0) * delta)
		s_vel -= minf(whitewash_now, 1.0) * 0.18 * delta
		_com_pos.y += sin(wave_surface.elapsed_time * 17.0) * minf(whitewash_now, 1.0) * 0.6 * delta
		if whitewash_now >= 1.0:
			_enter_wipeout("WHITEWASHED")
			return
	if stall_amt > 0.05:
		speed_z = maxf(speed_floor, speed_z - stall_drag * stall_amt * delta)
	elif on_flats:
		# Flat water: no wave pushing you, so speed bleeds off — faster the further inshore.
		var d := -wave_s * wave_surface.flats_unit_m
		var drag := flats_drag + flats_drag_per_m * d - maxf(lean, 0.0) * 0.5
		speed_z = maxf(speed_floor, speed_z - maxf(0.2, drag) * delta)
	elif on_flat_shoulder:
		var catchup_speed := maxf(speed_floor, wave_surface.peel_speed * 0.68 + maxf(lean, 0.0) * 1.2)
		speed_z = lerpf(speed_z, catchup_speed, 1.85 * delta)
	else:
		if lean > 0.0:
			speed_z += lean * lean_accel * clampf(steepness + 0.3, 0.3, 1.2) * delta
		# Drive comes from the power zone ahead of the curl, not from hugging the curl itself.
		var power_zone: float = sample.get("power_zone", 0.0)
		var pocket_push := (power_zone * 2.4 + pocket_energy * 0.45) * special_drive
		var trim_target := base_speed_z + _board_speed_bonus + _com_pos.x * lean_speed_gain + pocket_push - rail_edge_drag * 0.18
		# Preserve pump-earned speed above trim_target with gentle hydrodynamic glide decay
		var decay_rate := 0.22 if speed_z > trim_target else 0.60
		speed_z = lerpf(speed_z, trim_target, decay_rate * delta)

	speed_z = clampf(speed_z, speed_floor, max_speed_z + _board_speed_bonus)
	# Along-the-line travel follows the board heading: carving back toward the curl moves you back into the pocket.
	wave_z += speed_z * cos(carve_heading) * delta
	wave_s = clampf(wave_s + s_vel * delta, -wave_surface.flats_max_s, 0.87)

	sample = wave_surface.sample(wave_z, wave_s)
	_update_flow_and_judging(sample, delta, false)
	_score_carved_turns(delta)
	barrel_depth = lerpf(barrel_depth, 0.0, 6.0 * delta)
	tube_spit_charge = maxf(0.0, tube_spit_charge - delta * 0.9)
	_rail_roll_rad = lerpf(_rail_roll_rad, clampf(-_com_pos.y * 0.58, -0.62, 0.62), clampf(9.0 * delta, 0.0, 1.0))
	_align_to_surface(sample, s_vel + (0.28 * signf(steer.y) if is_fin_drifting else 0.0), _rail_roll_rad)
	if rig != null and rig.visual_root != null:
		if _face_trick_timer > 0.0:
			var ft := 1.0 - (_face_trick_timer / maxf(0.1, _face_trick_duration))
			var env := sin(clampf(ft, 0.0, 1.0) * PI)
			match _active_face_trick:
				"ROUNDHOUSE_CUTBACK", "POWER_CUTBACK":
					rig.visual_root.rotation_degrees = Vector3(-10.0 * env, 72.0 * env, -22.0 * env)
				"LAYBACK_SNAP":
					rig.visual_root.rotation_degrees = Vector3(14.0 * env, -42.0 * env, -34.0 * env)
				"VERTICAL_SNAP":
					rig.visual_root.rotation_degrees = Vector3(-18.0 * env, -68.0 * env, 24.0 * env)
				"LIP_FLOATER":
					rig.visual_root.rotation_degrees = Vector3(6.0 * env, 26.0 * env, -16.0 * env)
				"REVERT":
					rig.visual_root.rotation_degrees = Vector3(0.0, clampf(ft, 0.0, 1.0) * 360.0, 0.0)
				_:
					rig.visual_root.rotation_degrees = Vector3.ZERO
		else:
			rig.visual_root.rotation_degrees = Vector3.ZERO

	var raw_lip_ready: bool = (
		wave_s >= 0.68
		and wave_s < lip_blowout_s
		and s_vel >= 0.05
		and speed_z >= min_air_speed_z
		and float(sample["curl_amount"]) >= 0.34
	)
	if raw_lip_ready:
		_lip_coyote_timer = 0.14
	lip_launch_ready = raw_lip_ready or (_lip_coyote_timer > 0.0 and wave_s >= 0.62 and speed_z >= min_air_speed_z)

	if lip_launch_ready and _launch_buffer_timer > 0.0:
		_launch_buffer_timer = 0.0
		_launch_air(sample)
		return

	# Behind the curl high on the face the lip lands on you; lower down the whitewash (above) gets you.
	if sample["curl_amount"] > 1.24 and wave_s > 0.45:
		_enter_wipeout("WHITEWATER_CRUSH")
		return
	if on_flats and speed_z <= flats_finish_speed and whitewash_now < 0.5:
		_finish_ride_on_flats()
		return
	elif wave_s >= lip_blowout_s:
		if speed_z >= min_air_speed_z and s_vel >= 0.08:
			_launch_air(sample)
		elif float(sample["curl_amount"]) >= tube_caught_inside_curl:
			# Right under the throwing lip there is no saving it.
			_enter_wipeout("BLOWN_OVER_LIP")
		else:
			_slide_off_lip()
		return
	elif sample["is_barrel_zone"] and float(sample["curl_amount"]) >= tube_entry_curl and not _tube_entry_ready(stall_amt):
		_tube_entry_feedback(stall_amt)
		if float(sample["curl_amount"]) >= tube_caught_inside_curl and wave_s >= tube_entry_s_max:
			_enter_wipeout("CAUGHT_INSIDE")
			return
	elif sample["is_barrel_zone"] and float(sample["curl_amount"]) >= tube_entry_curl:
		barrel_balance = 0.0
		_barrel_stall_timer = 0.0
		tube_spit_charge = 0.0
		_active_face_trick = ""
		_face_trick_timer = 0.0
		var sec_now := wave_surface.get_section_profile(wave_z)
		if int(sec_now.get("type", 0)) == WaveSurface.SectionType.HOLLOW_SLAB and _slab_bonus_cooldown <= 0.0:
			_slab_bonus_cooldown = 3.5
			var slab_res := trick_system.register_maneuver("SLAB_TUBE_ENTRY", 1.0)
			_emit_trick_feedback(slab_res)
		var entry_err := clampf((wave_s - 0.45) * 2.2 + carve_heading * 0.55 + carve_turn_rate_now * 0.08, -0.55, 0.55)
		_set_state(State.BARREL)
		# A sloppy entry starts you off balance.
		tube_balance = entry_err
		prompt_updated.emit("IN THE TUBE — LEFT THUMB KEEPS THE BALANCE NEEDLE CENTRED", Color(0.45, 0.96, 0.94))
	elif whitewash_now > 0.35:
		prompt_updated.emit("WHITEWASH ON YOUR TAIL — LEAN FORWARD & GET AHEAD OF IT!", Color(1.0, 0.62, 0.34))
	elif on_flats:
		prompt_updated.emit("INSIDE FLATS — SPEED BLEEDING OFF. TURN BACK TO THE WAVE OR RIDE IT IN", Color(0.80, 0.92, 1.0))
	elif _tube_forming(sample, rel_z):
		prompt_updated.emit("TUBE FORMING — STALL, HOLD MID-FACE, TRIM STRAIGHT TO PULL IN", Color(0.45, 0.96, 0.94))
	elif on_flat_shoulder:
		prompt_updated.emit("FAR OUT ON SHOULDER — PULL BACK TO CUT BACK INTO THE POCKET", Color(1.0, 0.78, 0.36))
	elif rail_catch_risk > 0.35:
		prompt_updated.emit("RAIL BOGGING — EASE CARVE & BUILD SPEED", Color(1.0, 0.38, 0.30))
	elif is_fin_drifting:
		prompt_updated.emit("TAIL DRIFTING — SWIPE TO SNAP OR CUTBACK", Color(0.62, 0.94, 1.0))
	elif lip_launch_ready:
		prompt_updated.emit("LIP READY — SWIPE UP TO BOOST AIR!", Color(0.98, 0.92, 0.62))
	elif trick_system.special_active:
		prompt_updated.emit("SPECIAL ACTIVE — DOUBLE-TAP RIGHT IN AIR FOR CHRIST AIR / BENIHANA!", Color(1.0, 0.86, 0.28))
	else:
		prompt_updated.emit("", Color.WHITE)


## Reached the lip too slowly to launch: the board slides back down the face instead of wiping out.
func _slide_off_lip() -> void:
	_lip_slide_timer = 0.40
	wave_s = lip_blowout_s - 0.02
	s_vel = -0.35
	carve_heading = -0.35
	_vibrate(14)
	prompt_updated.emit("TOO SLOW TO LAUNCH — DROP DOWN THE FACE FOR SPEED", Color(1.0, 0.80, 0.40))


func _process_timing_pump(steer_y: float, steepness: float, delta: float) -> void:
	if wave_s >= 0.18 and wave_s <= 0.46 and steer_y < -0.35:
		_pump_armed_zone = -1
	elif wave_s >= 0.44 and wave_s <= 0.74 and steer_y > 0.35:
		_pump_armed_zone = 1

	var reversed_up := _pump_armed_zone == -1 and steer_y > 0.38
	var reversed_down := _pump_armed_zone == 1 and steer_y < -0.38

	if reversed_up or reversed_down:
		if _time_since_last_pump < 0.26 or steepness < 0.14:
			speed_z = maxf(min_speed_z, speed_z - pump_spam_drag * delta * 6.0)
		else:
			var effective_steep := clampf(steepness * 1.45, 0.38, 1.15)
			speed_z = minf(max_speed_z + _board_speed_bonus, speed_z + pump_speed_boost * effective_steep * trick_system.get_carve_drive_mult())
			_com_crouch = 0.84
			_vibrate(12)
			if trick_system.combo_chain > 0:
				trick_system.extend_combo_link(1.8)
				score_updated.emit(trick_system.total_score, trick_system.combo_score)
		_time_since_last_pump = 0.0
		_pump_armed_zone = 0


func _step_barrel(delta: float) -> void:
	var lean := _lean_input()
	var stall_amt := _stall_amount()
	var stalling := stall_amt >= 0.5
	lean_input_now = lean

	var sample := wave_surface.sample(wave_z, wave_s)
	# Fixed axes in the tube (stick up = up the wall toward the lip) so the controls never flip
	# while the camera swings in behind the rider.
	var steer := touch_controls.steer_input if touch_controls else Vector2.ZERO
	carve_input = steer
	carve_heading = lerp_angle(carve_heading, 0.0, clampf(6.0 * delta, 0.0, 1.0))
	carve_turn_rate_now = 0.0
	var curl: float = sample["curl_amount"]
	var updraft_speed: float = sample["updraft_speed"]
	var pocket_closeness := clampf((curl - 0.66) / 0.50, 0.0, 1.0)

	var fore_aft := minf(lean, -stall_amt * 0.8) if stall_amt > 0.0 else lean
	# Balance input: stick right (= up the wall toward the lip in the behind-the-rider view) or up.
	var bal_in := clampf(steer.x + steer.y, -1.0, 1.0)
	_update_com_spring(Vector2(fore_aft, bal_in * 0.5), 0.92, delta)

	# Tube balance: the barrel keeps shoving the board up toward the lip or down into the foam ball.
	# It is an unstable balance that gets steadily harder the longer you stay in; the left thumb
	# pushes the needle back. Turbulence is pure sin() of elapsed time and seed-derived phases
	# (no randf), so ghosts and replays stay in sync.
	tube_time += delta
	tube_balance_difficulty = clampf(tube_time / maxf(0.5, tube_balance_ramp_sec), 0.0, 1.6)
	var diff := tube_balance_difficulty
	var stab := _board_barrel_stability
	var instab := (1.35 + 2.1 * minf(diff, 1.0) + maxf(0.0, diff - 1.0) * 2.0) / stab
	var tt := wave_surface.elapsed_time
	var turb_amp := (0.55 + 1.15 * diff + pocket_closeness * 0.30 + stall_amt * 0.35) / stab
	var turb := (
		sin(tt * 0.8 + _tube_phase.y * 1.7) * 0.55
		+ sin(tt * 2.1 + _tube_phase.x) * 0.62
		+ sin(tt * 3.9 + _tube_phase.y) * 0.28
		+ sin(tt * 6.7 + _tube_phase.z) * 0.16
	) * turb_amp
	# Too slow and the foam ball sucks you down; the tube's updraft lifts you a touch.
	var foam_pull := (-0.40 * pocket_closeness if speed_z < base_speed_z * 0.94 else -0.08) / stab
	var suction_hold := updraft_speed * 0.024
	tube_balance_vel += (
		instab * tube_balance + turb + (foam_pull + suction_hold) * 2.0
		+ bal_in * tube_balance_control - tube_balance_vel * 1.6
	) * delta
	tube_balance = clampf(tube_balance + tube_balance_vel * delta, -1.25, 1.25)
	if absf(tube_balance) >= 1.25 and signf(tube_balance_vel) == signf(tube_balance):
		tube_balance_vel = 0.0
	barrel_balance = clampf(tube_balance, -1.0, 1.0)

	# The needle is where the board sits on the wall: centre line ~ s 0.42.
	var s_target := 0.42 + tube_balance * 0.21
	s_vel = lerpf(s_vel, (s_target - wave_s) * 5.0, 6.5 * delta)
	wave_s = clampf(wave_s + s_vel * delta, 0.14, 0.72)

	if absf(tube_balance) >= 1.0:
		_tube_balance_fail_timer += delta
		if _tube_balance_fail_timer >= tube_balance_fail_sec:
			_enter_wipeout("LOST_BALANCE")
			return
	else:
		_tube_balance_fail_timer = maxf(0.0, _tube_balance_fail_timer - delta * 2.0)
	if diff >= 1.0 and not _tube_gnarly_announced:
		_tube_gnarly_announced = true
		prompt_updated.emit("DEEP AND GNARLY — HOLD THE NEEDLE!", Color(1.0, 0.70, 0.34))

	fin_slip_deg = lerpf(fin_slip_deg, 4.0, 6.0 * delta)
	is_fin_drifting = false

	if stall_amt > 0.05:
		speed_z = maxf(min_speed_z, speed_z - stall_drag * 0.82 * stall_amt * delta)
		if stalling:
			_barrel_stall_timer += delta
	else:
		var carry := maxf(0.0, wave_surface.peel_speed - speed_z) * tube_carry
		speed_z = clampf(speed_z + (2.0 + _com_pos.x * 4.4 + carry) * delta, min_speed_z, max_speed_z + _board_speed_bonus)
		_barrel_stall_timer = maxf(0.0, _barrel_stall_timer - delta * 1.6)

	# Holding deep inside the barrel charges compressed-mist Tube Spit Boost
	var deep_rate := (0.65 + pocket_closeness * 0.85) / maxf(0.5, tube_spit_charge_sec)
	tube_spit_charge = clampf(tube_spit_charge + delta * deep_rate, 0.0, 1.0)

	wave_z += speed_z * delta
	sample = wave_surface.sample(wave_z, wave_s)
	barrel_depth = lerpf(barrel_depth, 1.0, 5.8 * delta)
	_update_flow_and_judging(sample, delta, true)
	_align_to_surface(sample, s_vel, -_com_pos.y * 0.35)

	_barrel_haptic_accum += delta
	if _barrel_haptic_accum >= 0.24:
		_barrel_haptic_accum = 0.0
		_vibrate(10)

	var head_y := global_position.y + barrel_head_height * lerpf(1.0, 0.74, _com_crouch)
	var roof_y: float = sample["barrel_roof_y"]
	if wave_s > 0.64 and head_y >= roof_y - barrel_roof_clearance:
		_enter_wipeout("LIP_CLIP")
		return
	if sample["curl_amount"] > 1.26 or wave_s < 0.16:
		_enter_wipeout("FOAM_BALL")
		return
	if _barrel_stall_timer > 2.10 * _board_barrel_stability and speed_z < 8.0:
		_enter_wipeout("CLAMPED_SHUT")
		return

	# The longer (and harder) the hold, the more it is worth.
	trick_system.w_commitment += (0.55 + pocket_closeness * 0.95) * (1.0 + diff * 0.6) * delta

	if float(sample["curl_amount"]) >= 1.10:
		prompt_updated.emit("CURL CLOSING BEHIND YOU — LEAN FORWARD!", Color(1.0, 0.62, 0.34))
	elif tube_spit_charge >= 0.98:
		prompt_updated.emit("SPIT BOOST PRIMED — LEAN FORWARD TO BLAST OUT!", Color(0.42, 1.0, 0.92))

	if not sample["is_barrel_zone"]:
		# Only out the front counts. Pinned off-balance on the way out = bucked; let the curl swallow
		# you from behind = clamped.
		if absf(tube_balance) >= 0.9:
			_enter_wipeout("LOST_BALANCE")
			return
		if float(sample["curl_amount"]) >= 1.16:
			_enter_wipeout("CLAMPED_SHUT")
			return
		var is_spit := tube_spit_charge >= 0.70
		var trick_id := "TUBE_SPIT_BOOST" if is_spit else "CLEAN_TUBE_EXIT"
		var power := clampf(trick_system.w_barrel_time / 2.0, 0.65, 1.55) * (1.25 if is_spit else 1.0)
		var res := trick_system.register_maneuver(trick_id, power)
		trick_system.w_completion = minf(1.4, trick_system.w_completion + (0.95 if is_spit else 0.70))

		_vibrate(65 if is_spit else 48)
		vfx.emit_burst(30)
		vfx.emit_barrel_spit(1.45 if is_spit else 0.9)
		if is_spit:
			tube_spit_boost_timer = 1.65
			speed_z = minf(max_speed_z + _board_speed_bonus + 2.5, speed_z + 5.8)
		else:
			speed_z = minf(max_speed_z + _board_speed_bonus, speed_z + 3.0)

		_claim_timer = 1.25
		tube_spit_charge = 0.0
		_emit_trick_feedback(res)
		_set_state(State.CARVE)
		prompt_updated.emit(
			"TUBE SPIT BOOST! BLAST ONTO THE OPEN FACE!" if is_spit else "CLEAN EXIT — LINK INTO YOUR NEXT SECTION",
			Color(0.45, 1.0, 0.88)
		)


func _launch_air(sample: Dictionary) -> void:
	lip_launch_ready = false
	_lip_coyote_timer = 0.0
	is_fin_drifting = false
	_air_trick_lockout_timer = 0.05
	_active_face_trick = ""
	_face_trick_timer = 0.0
	_air_pos = sample["position"] + sample["normal"] * 0.34
	_air_launch_lip_y = wave_surface.get_point(wave_z, 0.78).y
	current_air_height_above_lip = 0.0

	var sec_profile := wave_surface.get_section_profile(wave_z)
	var is_wedge := int(sec_profile.get("type", 0)) == WaveSurface.SectionType.AIR_WEDGE
	var wedge_mult := 1.08 if is_wedge else 1.0

	# Grounded realistic air height: analytically capped at max_air_height_above_lip_m (8.0 ft = 2.44 m)
	var timing_acc := 1.0 - clampf(absf(wave_s - 0.78) / 0.12, 0.0, 1.0)
	var speed_factor := clampf((speed_z - min_air_speed_z) / 9.0, 0.15, 1.0)
	var charge_factor := 0.55 + bottom_turn_charge * 0.45
	var desired_apex_m := clampf(
		(0.95 + speed_factor * 1.15) * charge_factor * _board_air_boost * lerpf(0.82, 1.12, timing_acc) * wedge_mult,
		0.80,
		max_air_height_above_lip_m
	)
	var up_boost := sqrt(2.0 * air_gravity * desired_apex_m)
	_air_vel = Vector3(0.0, up_boost, speed_z * 0.96)
	# Aim the arc so a hands-off air comes down mid-face on every break, whatever its height.
	# The stick then moves the landing up or down from there.
	var hang := _air_time_to_land()
	var land_z := wave_z + (_air_vel.z - wave_surface.peel_speed) * hang
	_air_vel.x = clampf((wave_surface.get_point(land_z, air_landing_target_s).x - _air_pos.x) / maxf(0.4, hang), -2.2, 3.0) # negative on hollow waves, where the lip hangs out past mid-face

	_air_spin_deg = 0.0
	_target_spin_deg = 0.0
	_air_spin_armed = false
	_active_grab_timer = 0.0
	_active_air_trick = ""
	_pending_tricks.clear()
	_launched_from_wedge = is_wedge and _wedge_bonus_cooldown <= 0.0
	if _launched_from_wedge:
		_wedge_bonus_cooldown = 3.5
	bottom_turn_charge = 0.0
	_vibrate(30)
	vfx.emit_burst(18)
	_set_state(State.AIR)
	prompt_updated.emit(
		"AIR WEDGE LAUNCH! SWIPE GRABS OR SPINS!" if is_wedge else "AIRBORNE — SWIPE FOR GRABS / SPINS & LAND CLEAN",
		Color(0.98, 0.92, 0.68)
	)


func _step_air(delta: float) -> void:
	var steer := touch_controls.steer_input if touch_controls else Vector2.ZERO
	_air_vel.y -= air_gravity * delta
	var wind_v := wave_surface.get_wind_vector()
	_air_vel += wind_v * 0.12 * delta
	# Subtle mid-air body drift lets players pull back onto the upper face or push deeper into transition
	_air_vel.x = clampf(_air_vel.x - steer.y * air_steer_accel * delta, -2.6, 3.6)
	_air_pos += _air_vel * delta

	# Hard-cap apex height at 8.0 ft (2.44 m) above local lip crest so airs stay grounded and realistic
	var local_lip_y := wave_surface.get_point(_air_pos.z, 0.78).y
	var max_allowed_y := maxf(_air_launch_lip_y, local_lip_y) + max_air_height_above_lip_m
	if _air_pos.y > max_allowed_y:
		_air_pos.y = max_allowed_y
		if _air_vel.y > 0.0:
			_air_vel.y = 0.0

	current_air_height_above_lip = maxf(0.0, _air_pos.y - local_lip_y)
	max_recorded_air_height_m = maxf(max_recorded_air_height_m, current_air_height_above_lip)

	global_position = _air_pos
	wave_z = _air_pos.z
	barrel_depth = lerpf(barrel_depth, 0.0, 8.0 * delta)
	_update_com_spring(steer * 0.5, 0.88 if _active_grab_timer > 0.0 else 0.58, delta)

	var spin_mult := _board_spin_mult * trick_system.get_spin_speed_mult()
	# The stick is usually still held over from the take-off turn; don't let that spin the board.
	if absf(steer.x) < 0.25:
		_air_spin_armed = true
	var spin_left := absf(_target_spin_deg - _air_spin_deg)
	if spin_left > 1.0:
		# A swiped spin speeds up if needed to come round before touchdown.
		var need := spin_left / maxf(0.08, _air_time_to_land() * 0.80)
		_air_spin_deg = move_toward(_air_spin_deg, _target_spin_deg, clampf(need, spin_speed_deg, 1000.0) * spin_mult * delta)
	elif _air_spin_armed and absf(steer.x) > 0.30:
		_air_spin_deg += steer.x * manual_air_spin_rate * spin_mult * delta
		_target_spin_deg = _air_spin_deg
	elif _air_vel.y < -1.0:
		# Subtle snap-spin landing assist when approaching clean alignment
		var wrap_err := fposmod(_air_spin_deg + 180.0, 360.0) - 180.0
		if absf(wrap_err) <= landing_assist_deg:
			_air_spin_deg -= wrap_err * clampf(9.0 * delta, 0.0, 1.0)
			_target_spin_deg = _air_spin_deg

	_active_grab_timer = maxf(0.0, _active_grab_timer - delta)
	if rig.visual_root != null:
		var grab_pitch := -20.0 if _active_grab_timer > 0.0 else clampf(_air_vel.y * 2.2 + steer.y * 10.0, -24.0, 26.0)
		var grab_roll := 22.0 if _active_grab_timer > 0.0 else steer.x * 14.0
		if _active_grab_timer > 0.0 and _active_air_trick == "METHOD_AIR":
			grab_roll = 34.0
		elif _active_grab_timer > 0.0 and _active_air_trick == "CHRIST_AIR":
			grab_pitch = -6.0
			grab_roll = 0.0
		rig.visual_root.rotation_degrees = Vector3(grab_pitch, _air_spin_deg, grab_roll)

	if _air_vel.y < 0.0:
		var land_s := _find_nearest_s(wave_z, _air_pos.x)
		if land_s > 0.72:
			# On hollow waves the lip folds out over the face; if there is open face below, land on that.
			var face_s := _find_nearest_s(wave_z, _air_pos.x, 0.70)
			if absf(wave_surface.get_point(wave_z, face_s).x - _air_pos.x) < 0.35:
				land_s = face_s
		var land_sample := wave_surface.sample(wave_z, land_s)
		if _air_pos.y <= land_sample["position"].y + 0.28:
			_resolve_air_landing(land_s)


## Seconds (game time) until the board comes back down to mid-face height.
func _air_time_to_land() -> float:
	var drop := _air_pos.y - wave_surface.get_point(_air_pos.z, 0.45).y
	var disc := _air_vel.y * _air_vel.y + 2.0 * air_gravity * maxf(0.0, drop)
	return maxf(0.0, (_air_vel.y + sqrt(disc)) / air_gravity)


func _resolve_air_landing(land_s: float) -> void:
	current_air_height_above_lip = 0.0

	if land_s < min_landing_face_s:
		_enter_wipeout("FLAT_TROUGH_LANDING")
		return
	if land_s > 0.78:
		_enter_wipeout("LIP_SLAM")
		return

	var spin_err := absf(fposmod(_air_spin_deg + 180.0, 360.0) - 180.0)
	if spin_err > sketchy_spin_tolerance_deg:
		_enter_wipeout("CROOKED_LANDING")
		return

	wave_s = clampf(land_s, min_landing_face_s, 0.72)
	s_vel = -0.35
	_com_crouch = 0.90
	_landing_compression = 1.0
	if rig.visual_root != null:
		rig.visual_root.rotation = Vector3.ZERO
	vfx.emit_burst(24)

	var is_clean := spin_err <= clean_spin_tolerance_deg
	var steer := touch_controls.steer_input if touch_controls else Vector2.ZERO
	var revert_bonus := is_clean and absf(steer.x) > 0.55 and _pending_tricks.size() > 0

	if is_clean:
		# Speed-boosting re-entry onto the wave face
		speed_z = clampf(_air_vel.z + 2.6, min_speed_z, max_speed_z + _board_speed_bonus)
		_vibrate(40)
		if _pending_tricks.size() > 0:
			var total_pts := 0
			var labels: Array[String] = []
			var last_fresh := 1.0
			var triggered_special := false
			for t_id in _pending_tricks:
				var res := trick_system.register_maneuver(t_id, 1.15 if revert_bonus else 1.0)
				total_pts += int(res["points"])
				labels.append(str(res["label"]))
				last_fresh = float(res["freshness"])
				triggered_special = triggered_special or bool(res["triggered_special"])
			if revert_bonus:
				var rev := trick_system.register_maneuver("REVERT", 1.0)
				total_pts += int(rev["points"])
				labels.append("REVERT")
				triggered_special = triggered_special or bool(rev["triggered_special"])
			if _launched_from_wedge:
				var wd := trick_system.register_maneuver("WEDGE_AIR_LAUNCH", 1.0)
				total_pts += int(wd["points"])
				labels.append("WEDGE BOOST")
				triggered_special = triggered_special or bool(wd["triggered_special"])
			trick_system.w_completion = minf(1.4, trick_system.w_completion + 0.35)
			trick_landed.emit(" + ".join(labels), total_pts, last_fresh)
			if triggered_special:
				special_state_changed.emit(trick_system.special_meter, trick_system.special_active)
		else:
			var res := trick_system.register_maneuver("STRAIGHT_AIR", 1.0)
			if _launched_from_wedge:
				var wd2 := trick_system.register_maneuver("WEDGE_AIR_LAUNCH", 1.0)
				res["points"] = int(res["points"]) + int(wd2["points"])
				res["label"] = "WEDGE BOOST"
				res["triggered_special"] = bool(res["triggered_special"]) or bool(wd2["triggered_special"])
			_emit_trick_feedback(res)
	else:
		speed_z = maxf(min_speed_z, _air_vel.z * 0.62)
		_vibrate(18)
		trick_landed.emit("SKETCHY LANDING", 90, 0.30)

	_launched_from_wedge = false
	score_updated.emit(trick_system.total_score, trick_system.combo_score)
	special_state_changed.emit(trick_system.special_meter, trick_system.special_active)
	_set_state(State.CARVE)
	prompt_updated.emit("", Color.WHITE)


func _emit_trick_feedback(res: Dictionary) -> void:
	trick_landed.emit(str(res["label"]), int(res["points"]), float(res["freshness"]))
	score_updated.emit(trick_system.total_score, trick_system.combo_score)
	special_state_changed.emit(trick_system.special_meter, trick_system.special_active)


func _finalize_wave_score(wiped_out: bool, finish_tag: String = "") -> void:
	var summary := trick_system.finalize_wave(wiped_out, finish_tag)
	if summary.is_empty():
		return
	wave_scored.emit(
		float(summary["wave_score"]),
		str(summary["band"]),
		summary["judges"],
		float(summary["heat_total"])
	)
	score_updated.emit(trick_system.total_score, 0)


func _update_flow_and_judging(sample: Dictionary, delta: float, in_barrel: bool) -> void:
	var prev_combo := trick_system.combo_score
	var triggered := trick_system.update_flow(float(sample["curl_amount"]), wave_s, delta, in_barrel, float(sample.get("power_zone", -1.0)))
	if triggered:
		special_state_changed.emit(trick_system.special_meter, true)
		_vibrate(45)
	if prev_combo > 0 and trick_system.combo_score == 0:
		score_updated.emit(trick_system.total_score, 0)
	flow_updated.emit(trick_system.flow_multiplier, trick_system.is_critical_pocket)


func _step_wipeout(delta: float) -> void:
	_wipeout_timer -= delta
	barrel_depth = lerpf(barrel_depth, 0.0, 6.0 * delta)

	var sample := wave_surface.sample(wave_z, wave_s)
	var water_drag: Vector3 = sample["water_velocity"] * 0.25

	if rig != null and rig.board_node != null and rig.body_root != null:
		var leash_vec := rig.body_root.position - rig.board_node.position
		var leash_dist := leash_vec.length()
		if leash_dist > 2.4:
			var pull := leash_vec.normalized() * (leash_dist - 2.4) * 18.0
			_board_wipeout_vel += pull * delta
			_body_wipeout_vel -= pull * 0.45 * delta

		_board_wipeout_vel += (Vector3(0.0, -14.0, 0.0) + water_drag * 0.5) * delta
		rig.board_node.position += _board_wipeout_vel * delta
		rig.board_node.rotate_x(8.2 * delta)
		rig.board_node.rotate_z(10.5 * delta)

		_body_wipeout_vel += (Vector3(0.0, -11.5, 0.0) + water_drag * 0.35) * delta
		rig.body_root.position += _body_wipeout_vel * delta
		rig.body_root.rotate_x(-6.0 * delta)
		rig.body_root.rotate_y(7.2 * delta)

		rig.draw_ankle_leash()

	if _wipeout_timer <= 0.0:
		_enter_paddle(respawn_paddle_lead_z)


## Public entry for the on-screen PADDLE button.
func paddle_stroke() -> void:
	_on_paddle_stroke()


## Public entry for the on-screen DUCK DIVE button.
func duck_dive() -> void:
	_on_swipe_down()


func _on_paddle_stroke(auto_stroke: bool = false) -> void:
	if state == State.PADDLE and _duck_dive_timer <= 0.0:
		if paddle_stamina <= 0.04:
			return
		if not auto_stroke:
			_paddle_anim_debt = minf(_paddle_anim_debt + 0.5, 1.0)
		var pre_rel_z := wave_z - wave_surface.get_break_z()
		var rhythm_eff := 1.0 if _time_since_stroke >= 0.34 else 0.55
		var drain_scale := 0.20 if pre_rel_z > 22.0 else 1.0
		var drain := stamina_drain_stroke * (1.0 if _time_since_stroke >= 0.34 else 1.25) * drain_scale
		paddle_stamina = maxf(0.50 if pre_rel_z > 22.0 else 0.0, paddle_stamina - drain)
		var paddle_cap := wave_surface.peel_speed * (1.08 if pre_rel_z <= 22.0 else 0.44)
		speed_z = minf(paddle_cap, speed_z + paddle_stroke_boost * _board_planing_area * rhythm_eff)
		_time_since_stroke = 0.0
		_vibrate(14)


func _on_right_tapped() -> void:
	if state == State.DROP_IN:
		_execute_popup()
	elif state == State.WIPEOUT and _wipeout_timer < 1.25:
		quick_restart_wave()


func _on_swipe_up() -> void:
	if state == State.DROP_IN:
		_execute_popup()
	elif state == State.CARVE:
		if lip_launch_ready:
			var sample := wave_surface.sample(wave_z, wave_s)
			_launch_air(sample)
		else:
			# 0.26s forgiving mobile swipe buffer while climbing into the lip window
			_launch_buffer_timer = 0.26


func _on_swipe_down() -> void:
	if state == State.PADDLE and _duck_dive_timer <= 0.0:
		_duck_dive_timer = duck_dive_duration
		_vibrate(20)
		vfx.emit_burst(12)


func _on_special_triggered() -> void:
	if not trick_system.special_active:
		if trick_system.activate_special():
			special_state_changed.emit(trick_system.special_meter, true)
			_vibrate(45)
			prompt_updated.emit("SPECIAL MODE ACTIVATED! AIR SIGNATURE TRICKS UNLOCKED!", Color(1.0, 0.86, 0.28))
		return

	# Execute signature special trick when airborne (both land cleanly without forced 180 crookedness)
	if state == State.AIR:
		var steer := touch_controls.steer_input if touch_controls else Vector2.ZERO
		var sig_id := "CHRIST_AIR" if steer.x >= 0.0 else "BENIHANA"
		if sig_id not in _pending_tricks:
			_active_grab_timer = 0.62
			_active_air_trick = sig_id
			_pending_tricks.append(sig_id)
			_vibrate(32)


func _on_trick_swiped(_dir: Vector2, trick_name: String) -> void:
	if state == State.AIR:
		if _air_trick_lockout_timer > 0.0:
			return
		match trick_name:
			"SPIN_360":
				if "AIR_REVERSE" not in _pending_tricks and "ALLEY_OOP" not in _pending_tricks:
					_target_spin_deg += 360.0
					_pending_tricks.append("AIR_REVERSE")
			"ALLEY_OOP":
				if "ALLEY_OOP" not in _pending_tricks and "AIR_REVERSE" not in _pending_tricks:
					_target_spin_deg -= 360.0
					_pending_tricks.append("ALLEY_OOP")
			"BIG_SPIN":
				if "BIG_SPIN" not in _pending_tricks:
					_target_spin_deg += 360.0
					_active_grab_timer = 0.45
					_active_air_trick = "BIG_SPIN"
					_pending_tricks.append("BIG_SPIN")
			"POP_SHUVIT":
				if "POP_SHUVIT" not in _pending_tricks:
					_target_spin_deg += 360.0
					_active_grab_timer = 0.38
					_active_air_trick = "POP_SHUVIT"
					_pending_tricks.append("POP_SHUVIT")
			"INDY_GRAB", "TAIL_GRAB", "STALEFISH", "METHOD_AIR":
				if trick_name not in _pending_tricks:
					_active_grab_timer = 0.48
					_active_air_trick = trick_name
					_pending_tricks.append(trick_name)
	elif state == State.CARVE and wave_s >= 0.36 and _face_trick_cooldown <= 0.0:
		# Face & Lip tricks directly on the wave face and lip
		var move_id := ""
		if wave_s >= 0.68 and trick_name in ["TAIL_GRAB", "INDY_GRAB", "METHOD_AIR"]:
			move_id = "LIP_FLOATER"
		elif trick_name == "SPIN_360":
			move_id = "VERTICAL_SNAP" if wave_s >= 0.56 else "POWER_CUTBACK"
		elif trick_name == "ALLEY_OOP":
			move_id = "ROUNDHOUSE_CUTBACK"
		elif trick_name == "INDY_GRAB" or trick_name == "STALEFISH":
			move_id = "LAYBACK_SNAP"
		elif trick_name in ["POP_SHUVIT", "BIG_SPIN"]:
			move_id = "REVERT"

		if move_id == "":
			return

		_face_trick_cooldown = 0.42
		_active_face_trick = move_id
		_face_trick_duration = 0.46 if move_id == "LIP_FLOATER" else 0.40
		_face_trick_timer = _face_trick_duration
		if move_id == "LIP_FLOATER":
			wave_s = clampf(maxf(wave_s, 0.74), 0.12, 0.80)
			s_vel = -0.18
			speed_z = minf(max_speed_z + _board_speed_bonus + 1.5, speed_z + 2.6)
		else:
			s_vel = -0.64
		var drift_bonus := 1.15 if is_fin_drifting else 1.0
		var pocket_bonus := 1.20 if trick_system.is_critical_pocket else 0.85
		var fish_bonus := 1.18 if (board_type == BoardType.TWIN_FISH and "CUTBACK" in move_id) else 1.0
		var power := (0.72 + bottom_turn_charge * 0.75) * drift_bonus * pocket_bonus * fish_bonus
		bottom_turn_charge = 0.0
		_vibrate(28)
		vfx.emit_burst(22)
		var res := trick_system.register_maneuver(move_id, power)
		_emit_trick_feedback(res)


func _align_to_surface(sample: Dictionary, vertical_vel: float, rail_roll: float) -> void:
	# Seat the board in the water: the rig's board sits 5 cm above this origin and its hull is ~1.5 cm
	# deep, so a small negative offset puts the bottom just under the drawn surface (rails at the
	# waterline when riding, deeper when lying on it paddling) instead of hovering above it.
	var float_offset := -0.075 if (state == State.INTRO_BEACH or state == State.PADDLE) else -0.05
	global_position = sample["position"] + sample["normal"] * float_offset
	var up: Vector3 = sample["normal"]
	var fwd: Vector3 = (sample["tangent_z"] - up * sample["tangent_z"].dot(up)).normalized()
	var right: Vector3 = fwd.cross(up).normalized()
	var surf_basis := Basis(right, up, -fwd)

	var target_basis: Basis
	if state == State.CARVE:
		# Point the board where it's actually heading on the face, leaning into the turn.
		var ts: Vector3 = sample["tangent_s"]
		var face_dir: Vector3 = ts - up * ts.dot(up)
		face_dir = face_dir.normalized() if face_dir.length() > 0.001 else right
		var dir := (fwd * cos(carve_heading) + face_dir * sin(carve_heading)).normalized()
		var dir_right := dir.cross(up).normalized()
		var lean := clampf(-carve_turn_rate_now * 0.13 * clampf(speed_z / 12.0, 0.5, 1.2) + rail_roll * 0.6, -0.78, 0.78)
		target_basis = Basis(dir_right, up, -dir).rotated(dir, lean)
	else:
		var yaw_rad := clampf(vertical_vel * 0.82, -0.76, 0.76)
		var roll_rad := clampf(-vertical_vel * 0.48 + rail_roll, -0.68, 0.68)
		target_basis = surf_basis.rotated(up, yaw_rad).rotated(fwd, roll_rad)
	global_basis = global_basis.slerp(target_basis, 0.28).orthonormalized()


func _find_nearest_s(z: float, target_x: float, max_s: float = 0.80) -> float:
	var best_s := 0.4
	var best_dist := INF
	for i in range(18):
		var s := float(i) / 17.0 * max_s
		var px := wave_surface.get_point(z, s).x
		var d := absf(px - target_x)
		if d < best_dist:
			best_dist = d
			best_s = s
	return best_s


func _enter_wipeout(reason: String) -> void:
	Engine.time_scale = 1.0
	_finalize_wave_score(true, reason)
	trick_system.reset_special()
	trick_system.combo_score = 0
	trick_system.flow_multiplier = 1.0
	rail_catch_risk = 0.0
	bottom_turn_charge = 0.0
	fin_slip_deg = 0.0
	is_fin_drifting = false
	lip_launch_ready = false
	duck_dive_alert = false
	tube_spit_charge = 0.0
	_pearl_risk_timer = 0.0
	_board_wipeout_vel = Vector3(2.8, 7.2, -1.6)
	_body_wipeout_vel = Vector3(-1.8, 4.4, 1.2)
	_vibrate(85)
	vfx.emit_burst(30)
	flow_updated.emit(1.0, false)
	special_state_changed.emit(0.0, false)
	wipeout_occurred.emit(reason)
	prompt_updated.emit("WIPEOUT: %s" % reason.replace("_", " "), Color(1.0, 0.34, 0.32))
	_wipeout_timer = 1.65
	_set_state(State.WIPEOUT)
	if rig != null:
		rig.play_wipeout_anim()


# ---------- Carving: screen-relative stick, board heading and scored turns ----------

## Maps the thumbstick (screen directions) into wave axes: x = along the line, y = up the face.
## Uses where the down-the-line and up-the-face directions actually appear on screen, so it stays
## intuitive for any camera (including the tube cam).
func _map_steer_to_wave(stick: Vector2, sample: Dictionary) -> Vector2:
	if not screen_relative_steering or stick.length() < 0.001 or not is_inside_tree():
		return stick
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return stick
	var up: Vector3 = sample["normal"]
	var tz: Vector3 = sample["tangent_z"]
	var ts: Vector3 = sample["tangent_s"]
	var line_dir := (tz - up * tz.dot(up))
	var face_dir := (ts - up * ts.dot(up))
	if line_dir.length() < 0.01 or face_dir.length() < 0.01:
		return stick
	line_dir = line_dir.normalized()
	face_dir = face_dir.normalized()
	var p: Vector3 = sample["position"]
	if cam.is_position_behind(p) or cam.is_position_behind(p + line_dir * 2.0) or cam.is_position_behind(p + face_dir * 2.0):
		return stick
	var sp := cam.unproject_position(p)
	var l2 := cam.unproject_position(p + line_dir * 2.0) - sp
	var f2 := cam.unproject_position(p + face_dir * 2.0) - sp
	if l2.length() < 2.0 or f2.length() < 2.0:
		return stick
	l2 = l2.normalized()
	f2 = f2.normalized()
	var v := Vector2(stick.x, -stick.y) # stick y is up; screen y is down
	var det := f2.x * l2.y - f2.y * l2.x
	if absf(det) < 0.25:
		return stick
	var a := (v.x * l2.y - v.y * l2.x) / det # up-the-face amount
	var b := (f2.x * v.y - f2.y * v.x) / det # along-the-line amount
	var out := Vector2(b, a)
	if out.length() < 0.0001:
		return Vector2.ZERO
	return out.normalized() * minf(stick.length(), 1.0)


## Heading the stick asks for. A light touch asks for a gentle angle; full stick points the board.
func _carve_target_heading(steer: Vector2) -> float:
	var mag := clampf(steer.length(), 0.0, 1.0)
	if mag < 0.12:
		return 0.0
	var aim := atan2(steer.y, steer.x)
	return aim * clampf((mag - 0.12) / 0.38, 0.0, 1.0)


func _update_carve_heading(steer: Vector2, back_foot_load: float, delta: float) -> void:
	var mag := clampf(steer.length(), 0.0, 1.0)
	var target := _carve_target_heading(steer)
	var err := angle_difference(carve_heading, target)
	var speed_f := clampf((speed_z - 3.0) / 7.0, 0.7, 1.2)
	var rate := 0.0
	if mag >= 0.12:
		rate = carve_turn_rate * clampf(mag * 1.35, 0.35, 1.0) * speed_f * (1.0 + back_foot_load * 0.35)
		if is_fin_drifting:
			rate *= 1.15 # a sliding tail pivots faster
		rate *= trick_system.get_carve_drive_mult()
	else:
		rate = carve_trim_return
	var step := clampf(err, -rate * delta, rate * delta)
	# Ease into the target so the board doesn't snap at the end of a turn.
	if absf(err) < 0.25:
		step *= absf(err) / 0.25 + 0.15
	carve_heading = wrapf(carve_heading + step, -PI, PI)
	var turn_now := step / maxf(delta, 0.0001)
	carve_turn_rate_now = lerpf(carve_turn_rate_now, turn_now, clampf(18.0 * delta, 0.0, 1.0))


func _reset_turn_tracking() -> void:
	_turn_arc = 0.0
	_turn_dir = 0
	_turn_time = 0.0
	_turn_quiet_timer = 0.0
	_turn_start_heading = carve_heading
	_turn_max_abs_heading = absf(carve_heading)
	_turn_max_s = wave_s
	_turn_min_s = wave_s


## Recognises carved turns and scores them: cutbacks (turning back toward the curl and around)
## and snaps (sharp redirect off the top). Uses the same trick catalog as swipe tricks.
func _score_carved_turns(delta: float) -> void:
	_turn_score_cooldown = maxf(0.0, _turn_score_cooldown - delta)
	var r := carve_turn_rate_now
	var dir := 1 if r > 0.0 else -1
	if absf(r) >= 1.1:
		if _turn_dir != 0 and dir != _turn_dir:
			_finish_turn()
		if _turn_dir == 0:
			_reset_turn_tracking()
			_turn_dir = dir
		_turn_arc += absf(r) * delta
		_turn_time += delta
		_turn_quiet_timer = 0.0
		_turn_max_abs_heading = maxf(_turn_max_abs_heading, absf(carve_heading))
		_turn_max_s = maxf(_turn_max_s, wave_s)
		_turn_min_s = minf(_turn_min_s, wave_s)
	elif _turn_dir != 0:
		_turn_quiet_timer += delta
		if _turn_quiet_timer >= 0.12:
			_finish_turn()


func _finish_turn() -> void:
	var arc := _turn_arc
	var start_h := _turn_start_heading
	var end_h := carve_heading
	var dur := _turn_time
	var max_abs := _turn_max_abs_heading
	var max_s := _turn_max_s
	var min_s := _turn_min_s
	_turn_dir = 0
	_turn_arc = 0.0
	if _turn_score_cooldown > 0.0 or state != State.CARVE:
		return
	var trick_id := ""
	if arc >= 2.4 and max_abs >= 1.75:
		trick_id = "ROUNDHOUSE_CUTBACK" if arc >= 3.6 else "POWER_CUTBACK"
	elif arc >= 1.35 and start_h >= 0.55 and end_h <= -0.30 and max_s >= 0.58 and dur <= 0.6:
		trick_id = "VERTICAL_SNAP"
	elif start_h <= -0.35 and end_h >= 0.45 and min_s <= 0.40 and arc >= 1.1:
		# Driving bottom turn: loads up the next top turn / air.
		bottom_turn_charge = minf(1.0, bottom_turn_charge + 0.35)
		prompt_updated.emit("BIG BOTTOM TURN — HIT THE LIP!", Color(0.62, 0.94, 1.0))
		return
	if trick_id.is_empty():
		return
	_turn_score_cooldown = 0.45
	var power := clampf(speed_z / 14.0, 0.7, 1.3) * clampf(arc / 2.6, 0.8, 1.25)
	var res := trick_system.register_maneuver(trick_id, power)
	_emit_trick_feedback(res)
	_vibrate(30)
	vfx.emit_burst(18)


## The three things a tube entry needs: positioning (mid-face), timing (slowed so the curl reaches you)
## and balance (trimming straight, board settled).
func _tube_entry_ready(stall_amt: float) -> bool:
	return _tube_entry_problem(stall_amt) == ""


func _tube_entry_problem(stall_amt: float) -> String:
	if wave_s < tube_entry_s_min:
		return "TOO LOW — CLIMB TO MID-FACE FOR THE TUBE"
	if wave_s > tube_entry_s_max:
		return "TOO HIGH — DROP TO MID-FACE OR THE LIP WILL TAKE YOU"
	if speed_z > wave_surface.peel_speed * tube_entry_speed_ratio and stall_amt < 0.35:
		return "TOO FAST — LEAN BACK TO STALL AND LET IT CATCH YOU"
	if absf(carve_heading) > tube_entry_max_heading or absf(carve_turn_rate_now) > tube_entry_max_turn_rate:
		return "SQUARE UP — TRIM STRAIGHT DOWN THE LINE TO PULL IN"
	return ""


var _tube_feedback_cooldown: float = 0.0


func _tube_entry_feedback(stall_amt: float) -> void:
	if _tube_feedback_cooldown > 0.0:
		return
	_tube_feedback_cooldown = 0.8
	prompt_updated.emit(_tube_entry_problem(stall_amt), Color(1.0, 0.78, 0.36))


func _tube_forming(sample: Dictionary, rel_z: float) -> bool:
	var curl: float = sample["curl_amount"]
	return rel_z > -1.0 and rel_z < 18.0 and curl >= 0.80 and curl < tube_entry_curl and wave_s >= 0.24 and wave_s <= 0.66 and wave_surface.wave_build >= 0.85


func _set_state(new_state: State) -> void:
	if new_state == State.CARVE and state != State.CARVE:
		# Start the carve pointing where the board is already travelling on the face.
		var denom := maxf(speed_z * carve_face_scale, 0.2)
		carve_heading = asin(clampf(s_vel / denom, -0.95, 0.95))
		carve_turn_rate_now = 0.0
		_reset_turn_tracking()
	if new_state == State.BARREL and state != State.BARREL:
		_reset_tube_balance()
		# Seed-derived turbulence phases: every tube on a given swell plays out the same way.
		var seed_f := float(posmod(wave_surface.swell_seed, 100003)) if wave_surface != null else 0.0
		_tube_phase = Vector3(
			fposmod(seed_f * 0.731 + wave_z * 0.37, TAU),
			fposmod(seed_f * 1.913 + wave_z * 0.61, TAU),
			fposmod(seed_f * 0.277 + wave_z * 1.13, TAU)
		)
		tube_balance_vel = (0.35 + 0.25 * absf(sin(_tube_phase.z))) * (1.0 if sin(_tube_phase.x) >= 0.0 else -1.0)
	state = new_state
	state_changed.emit(State.keys()[new_state])
