class_name MultiGhostManager
extends Node3D

@export var surfer: SurferController
@export var wave_surface: WaveSurface
@export var wipeout_buffer_seconds: float = 4.0

const CREW_COLORS: Array[Color] = [
	Color(1.0, 0.85, 0.25, 0.56), # #1 Gold Crown Ghost
	Color(0.24, 0.94, 0.98, 0.50), # #2 Cyan Rival / Friend Ghost
	Color(1.0, 0.48, 0.34, 0.48), # #3 Coral Challenger Ghost
]

var ghosts_enabled: bool = true
var _ghost_recorders: Array[GhostRecorder] = []
var _pacer_rivals: Array[Dictionary] = []
var _pacer_nodes: Array[Node3D] = []
var _pacer_time: float = 0.0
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

		var pnode := GhostRecorder.build_stylized_surfer_visual(CREW_COLORS[i])
		pnode.name = "PacerRival_%d" % (i + 1)
		pnode.visible = false
		add_child(pnode)
		_pacer_nodes.append(pnode)


func set_ghosts_enabled(enabled: bool) -> void:
	ghosts_enabled = enabled
	if not ghosts_enabled:
		for n in _pacer_nodes:
			n.visible = false
		for rec in _ghost_recorders:
			if rec._ghost_mesh_root != null:
				rec._ghost_mesh_root.visible = false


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

	_step_pacer_rivals(delta)


func spawn_pacer_rivals(rivals: Array, default_seed: int = -1) -> void:
	stop_all_ghosts()
	_pacer_rivals.clear()
	_pacer_time = 0.0
	var count := mini(rivals.size(), 3)
	for i in range(count):
		var rv: Dictionary = rivals[i]
		var col := Color(0.28, 1.0, 0.72, 0.56) if bool(rv.get("is_friend", false)) else CREW_COLORS[i]
		var lbl_txt := "%s • %d" % [str(rv.get("name", "Rival")), int(rv.get("score", 0))]
		if int(rv.get("rank", 0)) > 0:
			lbl_txt = "#%d %s" % [int(rv.get("rank", 0)), lbl_txt]

		var b64 := str(rv.get("ghost_b64", ""))
		if not b64.is_empty() and _ghost_recorders[i].start_playback_from_base64(b64, default_seed):
			_ghost_recorders[i].set_ghost_color(col)
			_ghost_recorders[i].set_ghost_label(lbl_txt)
			continue

		if wave_surface != null:
			var pnode := _pacer_nodes[i]
			var mat := pnode.get_meta("ghost_mat") as StandardMaterial3D
			var lbl := pnode.get_meta("label_3d") as Label3D
			if mat != null:
				mat.albedo_color = col
				mat.emission = Color(col.r, col.g, col.b)
			if lbl != null:
				lbl.text = lbl_txt
				lbl.visible = true
				lbl.modulate = Color(col.r, col.g, col.b, 0.96)
			var base_z := wave_surface.get_break_z() + 7.0 + float(i) * 5.2
			_pacer_rivals.append({
				"slot": i,
				"z": base_z,
				"s": clampf(0.42 + float(i) * 0.11, 0.25, 0.72),
				"speed_mult": 0.96 + float(2 - i) * 0.04,
				"freq": 1.35 + float(i) * 0.28,
				"phase": float(i) * 1.9,
			})


func _step_pacer_rivals(delta: float) -> void:
	if _pacer_rivals.is_empty() or wave_surface == null or surfer == null:
		return
	var show_rivals := ghosts_enabled and surfer.state != SurferController.State.INTRO_BEACH
	_pacer_time += delta
	var break_z := wave_surface.get_break_z()
	for p in _pacer_rivals:
		var slot := int(p["slot"])
		var node := _pacer_nodes[slot]
		node.visible = show_rivals
		if not show_rivals:
			continue
		var freq: float = float(p["freq"])
		var phase: float = float(p["phase"])
		var s := clampf(0.46 + sin(_pacer_time * freq + phase) * 0.20, 0.18, 0.74)
		var s_slope := cos(_pacer_time * freq + phase) * 0.20 * freq
		var speed := wave_surface.peel_speed * float(p["speed_mult"])
		var z := maxf(break_z + 3.5 + float(slot) * 3.0, float(p["z"]) + speed * delta)
		if z - break_z > wave_surface.open_shoulder_length * 0.78:
			z = break_z + 5.0 + float(slot) * 3.5
		p["z"] = z
		p["s"] = s

		var smp := wave_surface.sample(z, s)
		var up: Vector3 = smp["normal"]
		var fwd: Vector3 = (smp["tangent_z"] - up * smp["tangent_z"].dot(up)).normalized()
		var right: Vector3 = fwd.cross(up).normalized()
		var surf_basis := Basis(right, up, -fwd)
		var yaw := clampf(s_slope * 0.65, -0.65, 0.65)
		var roll := clampf(-s_slope * 0.45, -0.52, 0.52)
		node.global_position = smp["position"] + up * 0.08
		node.global_basis = surf_basis.rotated(up, yaw).rotated(fwd, roll)


func play_crew_ghosts(base64_list: Array) -> void:
	stop_all_ghosts()
	var count := mini(base64_list.size(), _ghost_recorders.size())
	for i in range(count):
		var b64 := str(base64_list[i])
		if not b64.is_empty():
			_ghost_recorders[i].start_playback_from_base64(b64)


func stop_all_ghosts() -> void:
	_pacer_rivals.clear()
	for rec in _ghost_recorders:
		rec.stop_playback()
	for pnode in _pacer_nodes:
		pnode.visible = false


func _on_wipeout_occurred(reason: String) -> void:
	last_wipeout_reason = reason
	if _ghost_recorders.is_empty() or _wipeout_ring.is_empty():
		return
	var seed_val := wave_surface.swell_seed if wave_surface != null else 0
	var compressed := _ghost_recorders[0]._encode_frames(_wipeout_ring, seed_val, 0)
	last_wipeout_b64 = Marshalls.raw_to_base64(compressed)
