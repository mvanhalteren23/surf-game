class_name GameLoop
extends Node3D

signal spot_changed(spot: SurfSpotConfig)
signal daily_run_completed(score: int, heat_total: float, spot_id: String, ghost_b64: String)

@export var heat_duration_sec: float = 90.0

@onready var world_env: WorldEnvironment = $WorldEnvironment
@onready var sun_light: DirectionalLight3D = $DirectionalLight3D
@onready var wave_surface: WaveSurface = $WaveSurface
@onready var wave_mesh: WaveMesh = $WaveMesh
@onready var coastal_backdrop: CoastalBackdrop = get_node_or_null("CoastalBackdrop") as CoastalBackdrop
@onready var hazard_manager: HazardManager = $HazardManager
@onready var surfer: SurferController = $SurferController
@onready var ghost_recorder: GhostRecorder = $GhostRecorder
@onready var social_client: SocialClient = $SocialClient
@onready var tuner_hud: TunerHUD = $TunerHUD

var current_spot: SurfSpotConfig = SurfSpotConfig.get_spot("DAWN_REEF")
var is_daily_challenge_mode: bool = false
var active_attempt_source: String = "free"
var time_remaining: float = 90.0
var _heat_timer: float = 0.0
var _best_score: int = 0


func _ready() -> void:
	if tuner_hud != null:
		tuner_hud.reset_heat_requested.connect(start_new_heat)
	apply_surf_spot("DAWN_REEF", false)
	start_new_heat()


func _physics_process(delta: float) -> void:
	_heat_timer += delta
	time_remaining = maxf(0.0, heat_duration_sec - _heat_timer)
	if _heat_timer >= heat_duration_sec:
		_finish_heat()
		start_new_heat()


func apply_surf_spot(spot_id: String, restart_heat: bool = true) -> void:
	current_spot = SurfSpotConfig.get_spot(spot_id)
	if wave_surface != null:
		wave_surface.apply_spot(current_spot)
	if wave_mesh != null:
		wave_mesh.apply_spot_palette(current_spot)
	if coastal_backdrop != null:
		coastal_backdrop.apply_spot_theme(current_spot)
	if hazard_manager != null:
		hazard_manager.apply_spot(current_spot)
	if sun_light != null:
		sun_light.light_color = current_spot.sun_color
		sun_light.light_energy = current_spot.sun_energy
		sun_light.rotation_degrees = Vector3(current_spot.sun_pitch_deg, -105.0, 0.0)
	if world_env != null and world_env.environment != null:
		world_env.environment.fog_light_color = current_spot.fog_color
		world_env.environment.fog_density = current_spot.fog_density
		if world_env.environment.sky != null and world_env.environment.sky.sky_material is PanoramaSkyMaterial:
			(world_env.environment.sky.sky_material as PanoramaSkyMaterial).energy_multiplier = current_spot.sky_energy

	spot_changed.emit(current_spot)
	if restart_heat:
		is_daily_challenge_mode = false
		start_new_heat()


func start_daily_challenge_run(attempt_source: String = "free") -> Dictionary:
	if social_client == null:
		return {"ok": false, "error": "Social client unavailable"}
	var check := social_client.consume_daily_attempt(attempt_source)
	if not bool(check.get("ok", false)):
		return check

	is_daily_challenge_mode = true
	active_attempt_source = attempt_source
	var day_seed: int = int(check.get("swell_seed", 20261214))
	var day_spot_id: String = str(check.get("spot_id", "DAWN_REEF"))
	if wave_surface != null:
		wave_surface.set_swell_seed(day_seed)
	apply_surf_spot(day_spot_id, false)
	start_new_heat()
	if tuner_hud != null:
		tuner_hud.show_banner(
			"DAILY WAVE — %s (TRY %d/3)" % [current_spot.display_name.to_upper(), int(check.get("attempt_number", 1))],
			Color(1.0, 0.88, 0.30),
			3.0
		)
	return check


func start_new_heat() -> void:
	_heat_timer = 0.0
	time_remaining = heat_duration_sec
	if wave_surface != null:
		wave_surface.reset_time()
	if hazard_manager != null:
		hazard_manager.reset_hazards()
	if surfer != null:
		surfer.reset_run()
	if ghost_recorder != null:
		var saved_b64 := ghost_recorder.load_local_best()
		if not saved_b64.is_empty():
			var seed_check := wave_surface.swell_seed if wave_surface != null else -1
			ghost_recorder.start_playback_from_base64(saved_b64, seed_check)
		ghost_recorder.start_recording()


func _finish_heat() -> void:
	if ghost_recorder == null or surfer == null:
		return
	surfer.finalize_active_wave()
	var final_score := surfer.total_score
	var b64 := ghost_recorder.stop_recording(final_score)
	if final_score > _best_score:
		_best_score = final_score
		ghost_recorder.save_local_best(b64)
		if tuner_hud != null:
			tuner_hud.show_banner("HEAT COMPLETE! NEW BEST: %d PTS (%.2f/20)" % [final_score, surfer.heat_total], Color(1.0, 0.85, 0.25), 3.2)

	if is_daily_challenge_mode:
		is_daily_challenge_mode = false
		if social_client != null:
			social_client.record_daily_run_score(final_score, surfer.heat_total, b64, active_attempt_source)
		daily_run_completed.emit(final_score, surfer.heat_total, current_spot.spot_id, b64)
