class_name MultiGhostManager
extends Node3D

@export var surfer: SurferController
@export var wave_surface: WaveSurface
@export var wipeout_buffer_seconds: float = 4.0

const CREW_COLORS: Array[Color] = [
	Color(1.0, 0.85, 0.25, 0.50), # #1 Gold Crown Ghost
	Color(0.20, 0.90, 0.95, 0.42), # #2 Cyan Crew Ghost
	Color(1.0, 0.45, 0.35, 0.42), # #3 Coral Crew Ghost
]

var _ghost_recorders: Array[GhostRecorder] = []
var _wipeout_ring: Array[Dictionary] = []
var _wipeout_accum: float = 0.0
var last_wipeout_b64: String = ""
var last_wipeout_reason: String = ""


func _ready() -> void:
	if surfer == null:
		surfer = get_parent().get_node_or_null("SurferController") as SurferController
	if wave_surface == null:
		wave_surface = get_parent().get_node_or_null("WaveSurface") as WaveSurface
	if surfer != null:
		surfer.wipeout_occurred.connect(_on_wipeout_occurred)

	for i in range(3):
		var rec := GhostRecorder.new()
		rec.name = "CrewGhost_%d" % (i + 1)
		rec.surfer = surfer
		rec.wave_surface = wave_surface
		rec.ghost_color = CREW_COLORS[i]
		add_child(rec)
		_ghost_recorders.append(rec)


func _physics_process(delta: float) -> void:
	if surfer == null:
		return
	_wipeout_accum += delta
	while _wipeout_accum >= GhostRecorder.SAMPLE_DT:
		_wipeout_accum -= GhostRecorder.SAMPLE_DT
		_wipeout_ring.append({
			"pos": surfer.global_position,
			"rot": surfer.global_basis.get_euler(),
			"state": int(surfer.state),
		})
		var max_buf := int(wipeout_buffer_seconds * float(GhostRecorder.SAMPLE_HZ))
		while _wipeout_ring.size() > max_buf:
			_wipeout_ring.pop_front()


func play_crew_ghosts(base64_list: Array) -> void:
	stop_all_ghosts()
	var count := mini(base64_list.size(), _ghost_recorders.size())
	for i in range(count):
		var b64 := str(base64_list[i])
		if not b64.is_empty():
			_ghost_recorders[i].start_playback_from_base64(b64)


func stop_all_ghosts() -> void:
	for rec in _ghost_recorders:
		rec.stop_playback()


func _on_wipeout_occurred(reason: String) -> void:
	last_wipeout_reason = reason
	if _ghost_recorders.is_empty() or _wipeout_ring.is_empty():
		return
	var seed_val := wave_surface.swell_seed if wave_surface != null else 0
	var compressed := _ghost_recorders[0]._encode_frames(_wipeout_ring, seed_val, 0)
	last_wipeout_b64 = Marshalls.raw_to_base64(compressed)
