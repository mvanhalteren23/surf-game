class_name HazardManager
extends Node3D

## Deterministic sparse lineup hazards (reef rocks, other surfers, boogie boarders,
## channel buoys, driftwood). Recycled via a lightweight 8-node pool for zero mobile GC churn.
## Rewards close-call dodges and airing over obstacles with bonus points & Special Meter.

signal hazard_dodged(hazard_name: String, points: int)
signal hazard_aired_over(hazard_name: String, points: int)
signal hazard_hit(reason: String)

enum HazardType { REEF_ROCK, OTHER_SURFER, BOOGIE_BOARDER, CHANNEL_BUOY, DRIFTWOOD }

const HAZARD_META: Dictionary = {
	HazardType.REEF_ROCK: {"label": "REEF ROCK", "wipeout": "HIT_REEF_ROCK", "radius": 1.25, "s_min": 0.16, "s_max": 0.36},
	HazardType.OTHER_SURFER: {"label": "SURFER", "wipeout": "HIT_SURFER", "radius": 1.05, "s_min": 0.24, "s_max": 0.56},
	HazardType.BOOGIE_BOARDER: {"label": "BOOGIE BOARDER", "wipeout": "HIT_BOOGIE_BOARDER", "radius": 0.95, "s_min": 0.22, "s_max": 0.52},
	HazardType.CHANNEL_BUOY: {"label": "CHANNEL BUOY", "wipeout": "HIT_BUOY", "radius": 1.05, "s_min": 0.14, "s_max": 0.32},
	HazardType.DRIFTWOOD: {"label": "DRIFTWOOD", "wipeout": "HIT_DRIFTWOOD", "radius": 1.15, "s_min": 0.18, "s_max": 0.48},
}

@export var wave_surface: WaveSurface
@export var surfer: SurferController
@export var enabled: bool = true
@export var pool_size: int = 8
## Obstacles that appear. Reef rocks and driftwood are out: they sat right in the riding line.
@export var allowed_types: Array[int] = [HazardType.OTHER_SURFER, HazardType.BOOGIE_BOARDER, HazardType.CHANNEL_BUOY]
## Share of slots that hold an obstacle, and how much further apart slots are than the spot's spacing.
@export var slot_fill: float = 0.50
@export var spacing_mult: float = 1.6
@export var near_miss_margin: float = 2.4
@export var air_over_horizontal_radius: float = 3.2
@export var air_over_min_clearance_y: float = 0.60

var _spot: SurfSpotConfig = SurfSpotConfig.get_spot("DAWN_REEF")
var _pool: Array[Dictionary] = []
var _resolved_slots: Dictionary = {} # slot_idx -> true once dodged/aired/hit
var _last_seed: int = -1


func _ready() -> void:
	if wave_surface == null:
		wave_surface = get_parent().get_node_or_null("WaveSurface") as WaveSurface
	if surfer == null:
		surfer = get_parent().get_node_or_null("SurferController") as SurferController
	_build_pool()


func apply_spot(spot: SurfSpotConfig) -> void:
	if spot == null:
		return
	_spot = spot
	reset_hazards()


func reset_hazards() -> void:
	_resolved_slots.clear()
	_last_seed = wave_surface.swell_seed if wave_surface != null else 0
	for entry in _pool:
		entry["slot"] = -1
		(entry["root"] as Node3D).visible = false


func get_active_hazard_positions() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for entry in _pool:
		var root_node := entry["root"] as Node3D
		if root_node.visible:
			out.append({
				"slot": entry["slot"],
				"type": entry["type"],
				"position": root_node.global_position,
				"z": entry["z"],
				"s": entry["s"],
			})
	return out


func _physics_process(_delta: float) -> void:
	if not enabled or wave_surface == null or surfer == null:
		return
	if wave_surface.wave_build < 0.85:
		for entry in _pool:
			(entry["root"] as Node3D).visible = false
		return

	if _last_seed != wave_surface.swell_seed:
		reset_hazards()

	var spacing := maxf(28.0, _spot.hazard_spacing_m * spacing_mult)
	var surfer_z := surfer.wave_z
	var min_slot := maxi(2, int(floorf((surfer_z - 20.0) / spacing)))
	var max_slot := min_slot + pool_size - 1

	for i in range(pool_size):
		var slot := min_slot + i
		var entry := _pool[i]
		var spec := _eval_slot_spec(slot, spacing)
		var root_node := entry["root"] as Node3D

		if not bool(spec["active"]):
			root_node.visible = false
			continue

		entry["slot"] = slot
		entry["type"] = spec["type"]
		entry["z"] = spec["z"]
		entry["s"] = spec["s"]
		_show_variant(entry, int(spec["type"]))

		var sample := wave_surface.sample(float(spec["z"]), float(spec["s"]))
		var pos: Vector3 = sample["position"]
		var up: Vector3 = sample["normal"]
		var bob := sin(wave_surface.elapsed_time * 2.6 + float(slot) * 1.7) * 0.08
		root_node.global_position = pos + up * (0.14 + bob)

		var fwd: Vector3 = (sample["tangent_z"] - up * sample["tangent_z"].dot(up)).normalized()
		if fwd.length_squared() > 0.01:
			var right := fwd.cross(up).normalized()
			root_node.global_basis = Basis(right, up, -fwd).rotated(up, float(spec["yaw"]))
		root_node.visible = true

		_check_surfer_interaction(entry, root_node.global_position)


func _eval_slot_spec(slot: int, spacing: float) -> Dictionary:
	# Deterministic hash from swell_seed + spot_id + slot index (zero global RNG)
	var h := _hash_u32(wave_surface.swell_seed ^ _spot.spot_id.hash() ^ (slot * 2654435761))
	var f0 := float(h & 0xFFFF) / 65535.0
	var f1 := float((h >> 16) & 0xFFFF) / 65535.0
	var h2 := _hash_u32(h ^ 0x9E3779B9)
	var f2 := float(h2 & 0xFFFF) / 65535.0
	var f3 := float((h2 >> 16) & 0xFFFF) / 65535.0

	# Keep the lineup open so there is room to ride and do tricks.
	if f0 > slot_fill:
		return {"active": false}

	var htype := _pick_hazard_type(f1)
	var meta: Dictionary = HAZARD_META[htype]
	var z_pos := float(slot) * spacing + (f2 - 0.5) * (spacing * 0.42)
	var s_pos := lerpf(float(meta["s_min"]), float(meta["s_max"]), f3)
	var yaw := (f2 - 0.5) * 1.4

	return {
		"active": true,
		"type": htype,
		"z": z_pos,
		"s": s_pos,
		"yaw": yaw,
	}


func _pick_hazard_type(u: float) -> HazardType:
	var weights := _spot.hazard_weights
	if weights.size() < 5:
		return HazardType.REEF_ROCK
	var total := 0.0
	for i in range(5):
		if i in allowed_types:
			total += maxf(0.0, weights[i])
	var target := u * maxf(0.001, total)
	var accum := 0.0
	for i in range(5):
		if i not in allowed_types:
			continue
		accum += maxf(0.0, weights[i])
		if target <= accum:
			return i as HazardType
	return HazardType.CHANNEL_BUOY


func _check_surfer_interaction(entry: Dictionary, hazard_pos: Vector3) -> void:
	var slot: int = int(entry["slot"])
	if _resolved_slots.has(slot):
		return
	var st := surfer.state
	if st != SurferController.State.CARVE and st != SurferController.State.AIR: # no collisions in the tube: you can't steer around things in there
		return

	var htype: HazardType = entry["type"] as HazardType
	var meta: Dictionary = HAZARD_META[htype]
	var hit_r: float = float(meta["radius"])
	var sp := surfer.global_position
	var horiz_dist := Vector2(sp.x - hazard_pos.x, sp.z - hazard_pos.z).length()
	var dy := sp.y - hazard_pos.y

	# 1. Airing cleanly over an obstacle rewards big Air-Over bonus
	if st == SurferController.State.AIR and horiz_dist <= air_over_horizontal_radius and dy >= air_over_min_clearance_y:
		_resolved_slots[slot] = true
		var label := "AIR OVER %s" % str(meta["label"])
		surfer.award_hazard_bonus("AIR_OVER_HAZARD", label, 550, 0.24)
		hazard_aired_over.emit(label, 550)
		return

	# 2. Direct collision while riding on the water -> Wipeout
	if horiz_dist <= hit_r and absf(dy) <= 1.25:
		_resolved_slots[slot] = true
		var reason := str(meta["wipeout"])
		hazard_hit.emit(reason)
		surfer.trigger_hazard_wipeout(reason)
		return

	# 3. Close-call dodge after cleanly passing past the obstacle's Z within near-miss range
	if st == SurferController.State.CARVE:
		var passed_z := sp.z - hazard_pos.z
		if passed_z >= 0.4 and passed_z <= 2.2 and horiz_dist > hit_r and horiz_dist <= hit_r + near_miss_margin:
			_resolved_slots[slot] = true
			var label := "CLOSE CALL — %s" % str(meta["label"])
			surfer.award_hazard_bonus("CLOSE_CALL_DODGE", label, 280, 0.14)
			hazard_dodged.emit(label, 280)


func _hash_u32(x: int) -> int:
	var v := x & 0xFFFFFFFF
	v = ((v >> 16) ^ v) * 0x45d9f3b & 0xFFFFFFFF
	v = ((v >> 16) ^ v) * 0x45d9f3b & 0xFFFFFFFF
	v = ((v >> 16) ^ v) & 0xFFFFFFFF
	return v


func _build_pool() -> void:
	for i in range(pool_size):
		var root_node := Node3D.new()
		root_node.name = "HazardSlot_%d" % i
		root_node.visible = false
		add_child(root_node)

		var variants := {
			HazardType.REEF_ROCK: _make_reef_rock(),
			HazardType.OTHER_SURFER: _make_other_surfer(),
			HazardType.BOOGIE_BOARDER: _make_boogie_boarder(),
			HazardType.CHANNEL_BUOY: _make_channel_buoy(),
			HazardType.DRIFTWOOD: _make_driftwood(),
		}
		for v in variants.values():
			v.visible = false
			root_node.add_child(v)

		_pool.append({
			"slot": -1,
			"type": HazardType.REEF_ROCK,
			"z": 0.0,
			"s": 0.3,
			"root": root_node,
			"variants": variants,
		})


func _show_variant(entry: Dictionary, active_type: int) -> void:
	var variants: Dictionary = entry["variants"]
	for k in variants.keys():
		(variants[k] as Node3D).visible = (int(k) == active_type)


func _make_reef_rock() -> Node3D:
	var n := Node3D.new()
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.16, 0.18, 0.19)
	mat.roughness = 0.88
	var main := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.95
	sm.height = 1.15
	sm.radial_segments = 8
	sm.rings = 5
	main.mesh = sm
	main.scale = Vector3(1.25, 0.72, 1.05)
	main.material_override = mat
	n.add_child(main)

	var side := MeshInstance3D.new()
	side.mesh = sm
	side.scale = Vector3(0.62, 0.50, 0.70)
	side.position = Vector3(0.68, -0.10, 0.35)
	side.material_override = mat
	n.add_child(side)
	return n


func _make_other_surfer() -> Node3D:
	var n := Node3D.new()
	var board := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.55, 0.08, 2.15)
	board.mesh = bm
	var bmat := StandardMaterial3D.new()
	bmat.albedo_color = Color(0.98, 0.82, 0.20)
	board.material_override = bmat
	n.add_child(board)

	var body := MeshInstance3D.new()
	var cm := CapsuleMesh.new()
	cm.radius = 0.18
	cm.height = 0.75
	body.mesh = cm
	body.position = Vector3(0.0, 0.42, 0.05)
	var wmat := StandardMaterial3D.new()
	wmat.albedo_color = Color(0.14, 0.22, 0.32)
	body.material_override = wmat
	n.add_child(body)
	return n


func _make_boogie_boarder() -> Node3D:
	var n := Node3D.new()
	var board := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.58, 0.07, 1.12)
	board.mesh = bm
	var bmat := StandardMaterial3D.new()
	bmat.albedo_color = Color(0.96, 0.32, 0.24)
	board.material_override = bmat
	n.add_child(board)

	var body := MeshInstance3D.new()
	var cm := CapsuleMesh.new()
	cm.radius = 0.16
	cm.height = 0.90
	body.mesh = cm
	body.rotation_degrees = Vector3(84.0, 0.0, 0.0)
	body.position = Vector3(0.0, 0.18, 0.08)
	var wmat := StandardMaterial3D.new()
	wmat.albedo_color = Color(0.10, 0.12, 0.15)
	body.material_override = wmat
	n.add_child(body)
	return n


func _make_channel_buoy() -> Node3D:
	var n := Node3D.new()
	var base := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.42
	cyl.bottom_radius = 0.56
	cyl.height = 1.45
	cyl.radial_segments = 10
	base.mesh = cyl
	base.position = Vector3(0.0, 0.52, 0.0)
	var rmat := StandardMaterial3D.new()
	rmat.albedo_color = Color(0.92, 0.22, 0.16)
	rmat.roughness = 0.40
	base.material_override = rmat
	n.add_child(base)

	var stripe := MeshInstance3D.new()
	var scyl := CylinderMesh.new()
	scyl.top_radius = 0.46
	scyl.bottom_radius = 0.48
	scyl.height = 0.30
	scyl.radial_segments = 10
	stripe.mesh = scyl
	stripe.position = Vector3(0.0, 0.65, 0.0)
	var wmat := StandardMaterial3D.new()
	wmat.albedo_color = Color(0.98, 0.98, 0.98)
	stripe.material_override = wmat
	n.add_child(stripe)
	return n


func _make_driftwood() -> Node3D:
	var n := Node3D.new()
	var log_m := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.17
	cyl.bottom_radius = 0.23
	cyl.height = 2.45
	cyl.radial_segments = 8
	log_m.mesh = cyl
	log_m.rotation_degrees = Vector3(0.0, 0.0, 90.0)
	log_m.position = Vector3(0.0, 0.10, 0.0)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.46, 0.36, 0.26)
	mat.roughness = 0.92
	log_m.material_override = mat
	n.add_child(log_m)
	return n
