class_name SurfCamera
extends Camera3D

@export var surfer: SurferController
@export var wave_surface: WaveSurface

@export_group("8s Building Wave Beach Intro & Low Paddle Camera")
## Sweeps from the shoreward golden beach out across the rising swell toward the lineup
@export var beach_start_offset: Vector3 = Vector3(68.0, 7.2, 24.0)
@export var beach_mid_offset: Vector3 = Vector3(24.0, 4.6, 10.0)
@export var beach_look_ahead: Vector3 = Vector3(-4.0, 1.8, -6.0)
## Low behind-the-back paddle view (~1 ft above thighs looking down the wave line)
@export var paddle_offset: Vector3 = Vector3(0.55, 0.62, -2.35)
@export var paddle_look_ahead: Vector3 = Vector3(-0.80, 0.78, 11.0)

@export_group("Drop-In Zoom & Third-Person Over-the-Shoulder Ride")
@export var drop_in_offset: Vector3 = Vector3(4.6, 2.5, -5.0)
@export var face_offset: Vector3 = Vector3(7.4, 3.0, -6.8)
## Dead-center above waterline inside the tube framing surfer + curling lip ahead
@export var barrel_offset: Vector3 = Vector3(0.28, 0.82, -3.35)
@export var air_offset: Vector3 = Vector3(9.2, 2.7, -7.2)

@export_group("Look-Ahead Targets")
@export var drop_in_look_ahead: Vector3 = Vector3(-0.3, 0.2, 9.5)
@export var face_look_ahead: Vector3 = Vector3(-1.2, 0.85, 10.5)
@export var barrel_look_ahead: Vector3 = Vector3(0.22, 1.05, 12.5)
@export var air_look_ahead: Vector3 = Vector3(-1.2, 0.1, 7.2)

@export_group("Smoothing & Dynamic FOV")
@export var follow_smooth: float = 6.8
@export var look_smooth: float = 8.5
@export var base_fov: float = 66.0
@export var max_speed_fov: float = 80.0
@export var barrel_fov_bonus: float = 9.0
@export var air_fov_bonus: float = 5.0
@export var spit_boost_fov_bonus: float = 10.0

var _current_look_target: Vector3 = Vector3.ZERO
var _shake_time: float = 0.0
var _initialized: bool = false


func _ready() -> void:
	if surfer == null:
		surfer = get_parent().get_node_or_null("SurferController") as SurferController
	if wave_surface == null:
		wave_surface = get_parent().get_node_or_null("WaveSurface") as WaveSurface
	fov = base_fov


func _physics_process(delta: float) -> void:
	if surfer == null:
		return

	_shake_time += delta
	var b_depth := clampf(surfer.barrel_depth, 0.0, 1.0)
	var st := surfer.state

	var base_off := face_offset.lerp(barrel_offset, smoothstep(0.0, 1.0, b_depth))
	var base_look := face_look_ahead.lerp(barrel_look_ahead, smoothstep(0.0, 1.0, b_depth))
	var smooth_pos := follow_smooth
	var smooth_look := look_smooth

	if st == SurferController.State.INTRO_BEACH:
		# 8-second curved cinematic sweep from the beach out across the rising wave into low paddle cam
		var p := clampf(surfer.intro_progress, 0.0, 1.0)
		var arc_t := smoothstep(0.0, 1.0, p)
		var a := beach_start_offset.lerp(beach_mid_offset, arc_t)
		var b := beach_mid_offset.lerp(paddle_offset, smoothstep(0.42, 1.0, p))
		base_off = a.lerp(b, smoothstep(0.32, 0.96, p))
		base_look = beach_look_ahead.lerp(paddle_look_ahead, smoothstep(0.55, 1.0, p))
		smooth_pos = 5.5
		smooth_look = 6.5
	elif st == SurferController.State.PADDLE:
		var stroke_bob := sin(_shake_time * 4.2) * 0.06
		base_off = paddle_offset + Vector3(0.0, stroke_bob, 0.0)
		base_look = paddle_look_ahead
		smooth_pos = 9.0
		smooth_look = 9.5
	elif st == SurferController.State.DROP_IN:
		# Smoothly zooms back from low paddle view into third-person over-the-shoulder carving view
		var zoom_t := smoothstep(0.0, 1.0, surfer.drop_progress)
		base_off = paddle_offset.lerp(drop_in_offset, zoom_t)
		base_look = paddle_look_ahead.lerp(drop_in_look_ahead, zoom_t)
		smooth_pos = 7.5
		smooth_look = 8.5
	elif st == SurferController.State.AIR:
		base_off = base_off.lerp(air_offset, 0.78)
		base_look = base_look.lerp(air_look_ahead, 0.78)

	var desired_pos := surfer.global_position + base_off
	var desired_look := surfer.global_position + base_look

	# Keep barrel camera dead-center above waterline and safely below the pitching lip roof
	if wave_surface != null and b_depth > 0.20:
		var cam_sample := wave_surface.sample(desired_pos.z, 0.45)
		var max_cam_y: float = cam_sample["barrel_roof_y"] - 0.45
		desired_pos.y = clampf(desired_pos.y, 0.55, maxf(max_cam_y, 0.85))
	elif st != SurferController.State.INTRO_BEACH:
		desired_pos.y = maxf(desired_pos.y, 0.48)

	var shake_amp := 0.0
	if st == SurferController.State.WIPEOUT:
		shake_amp = 0.26
	elif surfer.tube_spit_boost_timer > 0.0:
		shake_amp = 0.11 * clampf(surfer.tube_spit_boost_timer, 0.0, 1.0)
	elif b_depth > 0.45:
		shake_amp = 0.06 * b_depth
	elif st == SurferController.State.DROP_IN:
		shake_amp = 0.035

	if shake_amp > 0.0:
		desired_pos.x += sin(_shake_time * 37.0) * shake_amp
		desired_pos.y += cos(_shake_time * 43.0) * shake_amp * 0.7

	if not _initialized:
		global_position = desired_pos
		_current_look_target = desired_look
		_initialized = true
	else:
		var pos_t := 1.0 - exp(-smooth_pos * delta)
		var look_t := 1.0 - exp(-smooth_look * delta)
		global_position = global_position.lerp(desired_pos, pos_t)
		_current_look_target = _current_look_target.lerp(desired_look, look_t)

	if not global_position.is_equal_approx(_current_look_target):
		look_at(_current_look_target, Vector3.UP)

	var speed_ratio := clampf(
		(surfer.speed_z - surfer.min_speed_z) / maxf(surfer.max_speed_z - surfer.min_speed_z, 0.1),
		0.0,
		1.0
	)
	var target_fov := lerpf(base_fov, max_speed_fov, speed_ratio)
	if st == SurferController.State.INTRO_BEACH:
		target_fov = lerpf(56.0, 72.0, smoothstep(0.0, 1.0, surfer.intro_progress))
	elif st == SurferController.State.PADDLE:
		target_fov = 72.0
	target_fov += b_depth * barrel_fov_bonus
	if st == SurferController.State.AIR:
		target_fov += air_fov_bonus
	if surfer.tube_spit_boost_timer > 0.0:
		target_fov += spit_boost_fov_bonus * clampf(surfer.tube_spit_boost_timer, 0.0, 1.0)

	fov = lerpf(fov, target_fov, clampf(6.0 * delta, 0.0, 1.0))
