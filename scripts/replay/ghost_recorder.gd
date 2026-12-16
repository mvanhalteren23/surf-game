class_name GhostRecorder
extends Node3D

signal recording_finished(compressed_bytes: int, base64_payload: String)
signal playback_finished

const MAGIC_HEADER: int = 0x53555246
const FORMAT_VERSION: int = 1
const SAMPLE_HZ: int = 15
const SAMPLE_DT: float = 1.0 / float(SAMPLE_HZ)
const MAX_FRAMES: int = 1800

@export var surfer: SurferController
@export var wave_surface: WaveSurface
@export var ghost_color: Color = Color(1.0, 0.85, 0.25, 0.48)
@export var ghost_label: String = ""

var is_recording: bool = false
var is_playing: bool = false

var _rec_accum: float = 0.0
var _rec_frames: Array[Dictionary] = []

var _play_frames: Array[Dictionary] = []
var _play_time: float = 0.0
var _ghost_mesh_root: Node3D
var _body_mat: StandardMaterial3D
var _label_3d: Label3D


func _ready() -> void:
	if surfer == null:
		surfer = get_parent().get_node_or_null("SurferController") as SurferController
	if wave_surface == null:
		wave_surface = get_parent().get_node_or_null("WaveSurface") as WaveSurface
	_build_ghost_visual()
	set_ghost_label(ghost_label)
	_ghost_mesh_root.visible = false


func set_ghost_color(col: Color) -> void:
	ghost_color = col
	if _body_mat != null:
		_body_mat.albedo_color = col
		_body_mat.emission = Color(col.r, col.g, col.b)
	if _label_3d != null:
		_label_3d.modulate = Color(col.r, col.g, col.b, 0.95)


func set_ghost_label(txt: String) -> void:
	ghost_label = txt
	if _label_3d != null:
		_label_3d.text = txt
		_label_3d.visible = not txt.is_empty()


func _physics_process(delta: float) -> void:
	if is_recording and surfer != null:
		_rec_accum += delta
		while _rec_accum >= SAMPLE_DT:
			_rec_accum -= SAMPLE_DT
			_capture_frame()

	if is_playing and _play_frames.size() >= 2:
		_step_playback(delta)


func start_recording() -> void:
	_rec_frames.clear()
	_rec_accum = 0.0
	is_recording = true
	_capture_frame()


func stop_recording(final_score: int) -> String:
	is_recording = false
	var seed_val := wave_surface.swell_seed if wave_surface != null else 0
	var compressed := _encode_frames(_rec_frames, seed_val, final_score)
	var b64 := Marshalls.raw_to_base64(compressed)
	recording_finished.emit(compressed.size(), b64)
	return b64


func start_playback_from_base64(b64_payload: String, expected_seed: int = -1) -> bool:
	var raw := Marshalls.base64_to_raw(b64_payload)
	var decoded := _decode_frames(raw)
	if decoded.is_empty():
		return false
	if expected_seed >= 0 and int(decoded.get("seed", -1)) != expected_seed:
		stop_playback()
		return false
	_play_frames = decoded["frames"]
	_play_time = 0.0
	is_playing = true
	_ghost_mesh_root.visible = true
	return true


func stop_playback() -> void:
	is_playing = false
	if _ghost_mesh_root != null:
		_ghost_mesh_root.visible = false


func save_local_best(b64_payload: String, path: String = "user://daily_best_ghost.b64") -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string(b64_payload)


func load_local_best(path: String = "user://daily_best_ghost.b64") -> String:
	if not FileAccess.file_exists(path):
		return ""
	return FileAccess.get_file_as_string(path)


func _capture_frame() -> void:
	if _rec_frames.size() >= MAX_FRAMES or surfer == null:
		return
	var rot := surfer.global_basis.get_euler()
	_rec_frames.append({
		"pos": surfer.global_position,
		"rot": rot,
		"state": int(surfer.state),
	})


func _step_playback(delta: float) -> void:
	_play_time += delta
	var float_idx := _play_time * float(SAMPLE_HZ)
	var idx_a := int(floorf(float_idx))
	var idx_b := idx_a + 1

	if idx_b >= _play_frames.size():
		stop_playback()
		playback_finished.emit()
		return

	var alpha := float_idx - float(idx_a)
	var fa := _play_frames[idx_a]
	var fb := _play_frames[idx_b]

	var pos_a: Vector3 = fa["pos"]
	var pos_b: Vector3 = fb["pos"]
	var qa := Quaternion.from_euler(fa["rot"])
	var qb := Quaternion.from_euler(fb["rot"])

	_ghost_mesh_root.global_position = pos_a.lerp(pos_b, alpha)
	_ghost_mesh_root.global_basis = Basis(qa.slerp(qb, alpha))

	var in_barrel: bool = int(fa["state"]) == int(SurferController.State.BARREL)
	var target_sy := 0.72 if in_barrel else 1.0
	_ghost_mesh_root.scale.y = lerpf(_ghost_mesh_root.scale.y, target_sy, 0.25)


func _encode_frames(frames: Array[Dictionary], swell_seed: int, score: int) -> PackedByteArray:
	var buf := StreamPeerBuffer.new()
	buf.put_u32(MAGIC_HEADER)
	buf.put_u8(FORMAT_VERSION)
	buf.put_u8(SAMPLE_HZ)
	buf.put_u16(frames.size())
	buf.put_u32(swell_seed)
	buf.put_u32(maxi(score, 0))

	for f in frames:
		var p: Vector3 = f["pos"]
		var r: Vector3 = f["rot"]
		buf.put_16(clampi(int(roundf(p.x * 100.0)), -32767, 32767))
		buf.put_16(clampi(int(roundf(p.y * 100.0)), -32767, 32767))
		buf.put_float(p.z)
		buf.put_16(clampi(int(roundf(r.x * 1000.0)), -32767, 32767))
		buf.put_16(clampi(int(roundf(r.y * 1000.0)), -32767, 32767))
		buf.put_16(clampi(int(roundf(r.z * 1000.0)), -32767, 32767))
		buf.put_u8(clampi(int(f["state"]), 0, 255))

	return buf.data_array.compress(FileAccess.COMPRESSION_GZIP)


func _decode_frames(compressed: PackedByteArray) -> Dictionary:
	if compressed.is_empty():
		return {}
	var raw := compressed.decompress_dynamic(-1, FileAccess.COMPRESSION_GZIP)
	if raw.size() < 16:
		return {}

	var buf := StreamPeerBuffer.new()
	buf.data_array = raw
	if buf.get_u32() != MAGIC_HEADER:
		return {}

	var _ver := buf.get_u8()
	var _hz := buf.get_u8()
	var count := buf.get_u16()
	var swell_seed := buf.get_u32()
	var score := buf.get_u32()

	var frames: Array[Dictionary] = []
	frames.resize(count)
	for i in range(count):
		var px := float(buf.get_16()) / 100.0
		var py := float(buf.get_16()) / 100.0
		var pz := buf.get_float()
		var rx := float(buf.get_16()) / 1000.0
		var ry := float(buf.get_16()) / 1000.0
		var rz := float(buf.get_16()) / 1000.0
		var st := buf.get_u8()
		frames[i] = {
			"pos": Vector3(px, py, pz),
			"rot": Vector3(rx, ry, rz),
			"state": st,
		}

	return {"seed": swell_seed, "score": score, "frames": frames}


func _build_ghost_visual() -> void:
	_ghost_mesh_root = build_stylized_surfer_visual(ghost_color)
	add_child(_ghost_mesh_root)
	_body_mat = _ghost_mesh_root.get_meta("ghost_mat") as StandardMaterial3D
	_label_3d = _ghost_mesh_root.get_meta("label_3d") as Label3D


static func build_stylized_surfer_visual(col: Color, label_txt: String = "") -> Node3D:
	var root_n := Node3D.new()
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.emission_enabled = true
	mat.emission = Color(col.r, col.g, col.b)
	mat.emission_energy_multiplier = 0.78

	# Tapered translucent surfboard
	var board := MeshInstance3D.new()
	var b_prism := PrismMesh.new()
	b_prism.size = Vector3(0.54, 1.96, 0.06)
	board.mesh = b_prism
	board.material_override = mat
	board.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	board.position = Vector3(0.0, 0.04, 0.0)
	root_n.add_child(board)

	# Crouched athletic surfer silhouette
	var torso := MeshInstance3D.new()
	var cap := CapsuleMesh.new()
	cap.radius = 0.17
	cap.height = 0.72
	torso.mesh = cap
	torso.material_override = mat
	torso.position = Vector3(0.0, 0.78, -0.04)
	torso.rotation_degrees = Vector3(16.0, -28.0, 0.0)
	root_n.add_child(torso)

	var legs := MeshInstance3D.new()
	var lcap := CapsuleMesh.new()
	lcap.radius = 0.14
	lcap.height = 0.56
	legs.mesh = lcap
	legs.material_override = mat
	legs.position = Vector3(0.0, 0.40, 0.06)
	legs.rotation_degrees = Vector3(-18.0, -28.0, 0.0)
	root_n.add_child(legs)

	var head := MeshInstance3D.new()
	var sph := SphereMesh.new()
	sph.radius = 0.13
	sph.height = 0.26
	head.mesh = sph
	head.material_override = mat
	head.position = Vector3(0.0, 1.24, -0.10)
	root_n.add_child(head)

	var lbl := Label3D.new()
	lbl.text = label_txt
	lbl.visible = not label_txt.is_empty()
	lbl.position = Vector3(0.0, 1.72, 0.0)
	# Constant on-screen size: a rival passing right by the camera no longer fills the screen.
	lbl.fixed_size = true
	lbl.pixel_size = 0.0011
	lbl.font_size = 30
	lbl.visibility_range_begin = 2.5
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.no_depth_test = true
	lbl.modulate = Color(col.r, col.g, col.b, 0.96)
	lbl.outline_modulate = Color(0.04, 0.06, 0.10, 0.92)
	lbl.outline_size = 6
	root_n.add_child(lbl)

	# Fade ghost bodies out when they pass right in front of the camera so they never block the view.
	for child in root_n.get_children():
		if child is MeshInstance3D:
			var mi := child as MeshInstance3D
			mi.visibility_range_begin = 2.2
			mi.visibility_range_begin_margin = 1.2
			mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF

	root_n.set_meta("ghost_mat", mat)
	root_n.set_meta("label_3d", lbl)
	return root_n
