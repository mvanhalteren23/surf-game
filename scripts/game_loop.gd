class_name GameLoop
extends Node3D

@export var heat_duration_sec: float = 90.0

@onready var wave_surface: WaveSurface = $WaveSurface
@onready var surfer: SurferController = $SurferController
@onready var ghost_recorder: GhostRecorder = $GhostRecorder
@onready var tuner_hud: TunerHUD = $TunerHUD

var time_remaining: float = 90.0
var _heat_timer: float = 0.0
var _best_score: int = 0


func _ready() -> void:
	if tuner_hud != null:
		tuner_hud.reset_heat_requested.connect(start_new_heat)
	start_new_heat()


func _physics_process(delta: float) -> void:
	_heat_timer += delta
	time_remaining = maxf(0.0, heat_duration_sec - _heat_timer)
	if _heat_timer >= heat_duration_sec:
		_finish_heat()
		start_new_heat()


func start_new_heat() -> void:
	_heat_timer = 0.0
	time_remaining = heat_duration_sec
	if wave_surface != null:
		wave_surface.reset_time()
	if surfer != null:
		surfer.reset_run()
	if ghost_recorder != null:
		var saved_b64 := ghost_recorder.load_local_best()
		if not saved_b64.is_empty():
			ghost_recorder.start_playback_from_base64(saved_b64)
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
			tuner_hud.show_banner("HEAT COMPLETE! NEW BEST: %.2f / 20.00" % surfer.heat_total, Color(1.0, 0.85, 0.25), 3.0)
