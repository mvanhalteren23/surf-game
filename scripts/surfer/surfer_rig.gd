class_name SurferRig
extends Node3D

## Manages the 3D surfboard mesh (vertex-colored stringer, rails, stomp pad & underside fins),
## physics-synced Mixamo character + 7-clip animation harvester with drift-free procedural bone layering,
## unlockable 3D Swell Crowns, procedural Two-Bone Leg IK fallback, ankle leash, and 3 Dawn Patrol outfits.

enum OutfitType { DAWN_PATROL_WETSUIT, TROPICAL_BOARDSHORTS, PRO_CONTEST_JERSEY }

const OUTFIT_META: Dictionary = {
	OutfitType.DAWN_PATROL_WETSUIT: {
		"name": "Dawn Patrol Wetsuit",
		"torso": Color(0.08, 0.11, 0.16),
		"accent": Color(0.10, 0.72, 0.74),
		"legs": Color(0.09, 0.12, 0.17),
		"model_tint": Color(0.16, 0.22, 0.29),
		"model_joint": Color(0.10, 0.78, 0.80),
	},
	OutfitType.TROPICAL_BOARDSHORTS: {
		"name": "Tropical Boardshorts",
		"torso": Color(0.84, 0.64, 0.49),
		"accent": Color(0.98, 0.44, 0.22),
		"legs": Color(0.12, 0.66, 0.68),
		"model_tint": Color(0.88, 0.68, 0.52),
		"model_joint": Color(0.98, 0.42, 0.22),
	},
	OutfitType.PRO_CONTEST_JERSEY: {
		"name": "Pro Contest Jersey",
		"torso": Color(0.96, 0.78, 0.16),
		"accent": Color(0.10, 0.14, 0.22),
		"legs": Color(0.12, 0.15, 0.20),
		"model_tint": Color(0.96, 0.78, 0.16),
		"model_joint": Color(0.12, 0.16, 0.22),
	},
}

const BOARD_DECK_Y: float = 0.118

## Overhand crawl paddle cycle (driven by SurferController). 1.0 = one full cycle (left + right stroke).
var paddle_phase: float = 0.0
## 0 = lazy glide, 1 = full sprint. Raises the chest and digs the stroke deeper.
var paddle_intensity: float = 0.0
var _prone_bones: Dictionary = {}

var outfit_type: OutfitType = OutfitType.DAWN_PATROL_WETSUIT
var board_skin_id: String = ""
var equipped_crown_id: String = ""

var visual_root: Node3D
var board_node: MeshInstance3D
var body_root: Node3D
var _pelvis_node: Node3D
var _torso_node: MeshInstance3D
var _head_node: MeshInstance3D
var _front_thigh: MeshInstance3D
var _front_shin: MeshInstance3D
var _back_thigh: MeshInstance3D
var _back_shin: MeshInstance3D
var _leash_mesh: ImmediateMesh
var _leash_instance: MeshInstance3D
var _crown_node: MeshInstance3D

var _torso_mat: StandardMaterial3D
var _legs_mat: StandardMaterial3D
var _board_mat: StandardMaterial3D
var _crown_mat: StandardMaterial3D

var _custom_model_root: Node3D
var _custom_skeleton: Skeleton3D
var _custom_anim_player: AnimationPlayer
var using_custom_rig: bool = false
var is_mixamo_rig: bool = false

var _board_type_id: int = 0
var _pre_override_rot: Dictionary = {}
var _anim_time_accum: float = 0.0

var _bone_hips: int = -1
var _bone_spine: int = -1
var _bone_spine1: int = -1
var _bone_chest: int = -1
var _bone_neck: int = -1
var _bone_head: int = -1
var _bone_head_end: int = -1
var _bone_lup_leg: int = -1
var _bone_lleg: int = -1
var _bone_lfoot: int = -1
var _bone_ltoe: int = -1
var _bone_rup_leg: int = -1
var _bone_rleg: int = -1
var _bone_rfoot: int = -1
var _bone_rtoe: int = -1
var _bone_larm: int = -1
var _bone_lforearm: int = -1
var _bone_rarm: int = -1
var _bone_rforearm: int = -1


func setup(clip_paths: Dictionary) -> void:
	visual_root = Node3D.new()
	visual_root.name = "VisualRoot"
	add_child(visual_root)

	board_node = MeshInstance3D.new()
	board_node.name = "SurfboardMesh"
	_board_mat = StandardMaterial3D.new()
	_board_mat.albedo_color = Color.WHITE
	_board_mat.vertex_color_use_as_albedo = true
	_board_mat.roughness = 0.22
	_board_mat.metallic = 0.05
	board_node.material_override = _board_mat
	board_node.position = Vector3(0.0, 0.05, 0.0)
	visual_root.add_child(board_node)
	update_board_shape(0)

	body_root = Node3D.new()
	body_root.name = "SurferBodyRig"
	visual_root.add_child(body_root)

	_torso_mat = StandardMaterial3D.new()
	_legs_mat = StandardMaterial3D.new()
	var skin_mat := StandardMaterial3D.new()
	skin_mat.albedo_color = Color(0.84, 0.65, 0.51)

	_pelvis_node = Node3D.new()
	_pelvis_node.position = Vector3(0.0, 0.78, 0.0)
	body_root.add_child(_pelvis_node)

	_torso_node = MeshInstance3D.new()
	var torso_mesh := CapsuleMesh.new()
	torso_mesh.radius = 0.17
	torso_mesh.height = 0.62
	_torso_node.mesh = torso_mesh
	_torso_node.material_override = _torso_mat
	_torso_node.position = Vector3(0.0, 0.34, 0.0)
	_pelvis_node.add_child(_torso_node)

	_head_node = MeshInstance3D.new()
	var head_mesh := SphereMesh.new()
	head_mesh.radius = 0.125
	head_mesh.height = 0.25
	_head_node.mesh = head_mesh
	_head_node.material_override = skin_mat
	_head_node.position = Vector3(0.0, 0.72, -0.06)
	_pelvis_node.add_child(_head_node)

	var limb_mesh := CapsuleMesh.new()
	limb_mesh.radius = 0.065
	limb_mesh.height = 0.44

	_front_thigh = _make_limb_mesh(limb_mesh, _legs_mat)
	_front_shin = _make_limb_mesh(limb_mesh, _legs_mat)
	_back_thigh = _make_limb_mesh(limb_mesh, _legs_mat)
	_back_shin = _make_limb_mesh(limb_mesh, _legs_mat)

	_leash_mesh = ImmediateMesh.new()
	_leash_instance = MeshInstance3D.new()
	_leash_instance.name = "AnkleLeash"
	_leash_instance.mesh = _leash_mesh
	var leash_mat := StandardMaterial3D.new()
	leash_mat.vertex_color_use_as_albedo = true
	leash_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_leash_instance.material_override = leash_mat
	visual_root.add_child(_leash_instance)

	_build_crown_node()
	_try_load_custom_surfer(clip_paths)
	set_outfit(outfit_type)
	set_crown(equipped_crown_id)


func update_board_shape(board_type_id: int) -> void:
	_board_type_id = board_type_id
	if board_node == null:
		return
	var length_m := 1.98
	var width_m := 0.50
	var thickness_m := 0.068
	var nose_taper := 0.18
	var tail_taper := 0.56
	var base_col := Color(0.96, 0.95, 0.91)
	var rail_col := Color(0.10, 0.72, 0.78)

	match board_type_id:
		1: # TWIN_FISH
			length_m = 1.78
			width_m = 0.58
			thickness_m = 0.076
			nose_taper = 0.34
			tail_taper = 0.74
			base_col = Color(0.18, 0.72, 0.68)
			rail_col = Color(0.96, 0.86, 0.42)
		2: # BIG_WAVE_GUN
			length_m = 2.55
			width_m = 0.47
			thickness_m = 0.078
			nose_taper = 0.14
			tail_taper = 0.32
			base_col = Color(0.94, 0.38, 0.14)
			rail_col = Color(0.14, 0.14, 0.16)

	var is_gold_skin := (board_skin_id == "sunset_slab_board")
	if is_gold_skin:
		base_col = Color(0.96, 0.74, 0.22)
		rail_col = Color(0.11, 0.12, 0.16)

	board_node.mesh = _build_surfboard_mesh(length_m, width_m, thickness_m, nose_taper, tail_taper, base_col, rail_col)
	if _board_mat != null:
		_board_mat.albedo_color = Color.WHITE
		_board_mat.metallic = 0.42 if is_gold_skin else 0.06
		_board_mat.roughness = 0.18 if is_gold_skin else 0.22


func set_board_skin(skin_id: String) -> void:
	board_skin_id = skin_id
	update_board_shape(_board_type_id)


func set_crown(crown_id: String) -> void:
	equipped_crown_id = crown_id
	if _crown_node == null or _crown_mat == null:
		return
	var show := crown_id in ["bronze_crown", "silver_crown", "gold_crown"]
	_crown_node.visible = show
	if not show:
		return
	match crown_id:
		"gold_crown":
			_crown_mat.albedo_color = Color(1.0, 0.82, 0.22)
			_crown_mat.emission = Color(0.55, 0.42, 0.08)
		"silver_crown":
			_crown_mat.albedo_color = Color(0.86, 0.90, 0.96)
			_crown_mat.emission = Color(0.22, 0.26, 0.34)
		_:
			_crown_mat.albedo_color = Color(0.84, 0.52, 0.28)
			_crown_mat.emission = Color(0.32, 0.16, 0.06)


func set_outfit(new_outfit: OutfitType) -> void:
	outfit_type = new_outfit
	var meta: Dictionary = OUTFIT_META.get(outfit_type, OUTFIT_META[OutfitType.DAWN_PATROL_WETSUIT])
	if _torso_mat != null:
		_torso_mat.albedo_color = meta["torso"]
		_torso_mat.roughness = 0.45
	if _legs_mat != null:
		_legs_mat.albedo_color = meta["legs"]
		_legs_mat.roughness = 0.55

	if _custom_model_root != null:
		_apply_outfit_to_custom_model(_custom_model_root, meta["model_tint"], meta["model_joint"])


func get_outfit_name() -> String:
	var meta: Dictionary = OUTFIT_META.get(outfit_type, OUTFIT_META[OutfitType.DAWN_PATROL_WETSUIT])
	return str(meta["name"])


func reset_pose() -> void:
	_restore_pre_override_rotations()
	_anim_time_accum = 0.0
	if visual_root != null:
		visual_root.rotation = Vector3.ZERO
		visual_root.scale = Vector3.ONE
	if board_node != null:
		board_node.position = Vector3(0.0, 0.05, 0.0)
		board_node.rotation = Vector3.ZERO
	if body_root != null:
		body_root.position = Vector3.ZERO
		body_root.rotation = Vector3.ZERO
	if _leash_mesh != null:
		_leash_mesh.clear_surfaces()


func play_wipeout_anim() -> void:
	_restore_pre_override_rotations()
	if using_custom_rig:
		_play_custom_anim("dawn_patrol/Wipeout", 1.0)


func update_rig_pose(
	state_id: int,
	com_pos: Vector2,
	com_crouch: float,
	duck_dive_active: bool,
	holding_paddle: bool,
	paddle_stamina: float,
	claim_active: bool,
	active_air_trick: String,
	delta: float = 0.0167,
	drop_progress: float = 0.5,
	active_face_trick: String = "",
	face_trick_t: float = 0.0,
	landing_comp: float = 0.0
) -> void:
	# state_id matches SurferController.State enum:
	# 0=INTRO_BEACH, 1=PADDLE, 2=DROP_IN, 3=CARVE, 4=BARREL, 5=AIR, 6=WIPEOUT
	if using_custom_rig and _custom_model_root != null:
		_update_custom_skeleton_rig(
			state_id, com_pos, com_crouch, duck_dive_active,
			holding_paddle, paddle_stamina, claim_active, active_air_trick,
			delta, drop_progress, active_face_trick, face_trick_t, landing_comp
		)
		return
	if state_id == 6 or _pelvis_node == null:
		return

	var prone := (state_id == 0 or state_id == 1)
	if prone:
		_pelvis_node.position = Vector3(0.0, 0.22, 0.12)
		_torso_node.position = Vector3(0.0, 0.04, -0.34)
		_torso_node.rotation_degrees = Vector3(82.0, 0.0, 0.0)
		_head_node.position = Vector3(0.0, 0.20, -0.72)
		_solve_two_bone_leg(_front_thigh, _front_shin, Vector3(-0.11, 0.20, 0.16), Vector3(-0.12, 0.14, 0.88), Vector3(0.0, 1.0, 0.0))
		_solve_two_bone_leg(_back_thigh, _back_shin, Vector3(0.11, 0.20, 0.16), Vector3(0.12, 0.14, 0.88), Vector3(0.0, 1.0, 0.0))
		_update_crown_transform(_pelvis_node.position + _head_node.position + Vector3(0.0, 0.15, 0.0))
		return

	var eff_crouch := clampf(com_crouch + landing_comp * 0.35, 0.0, 1.0)
	var hip_y := lerpf(0.84, 0.44, eff_crouch)
	var hip_z := -com_pos.x * 0.24
	var hip_x := com_pos.y * 0.22
	_pelvis_node.position = Vector3(hip_x, hip_y, hip_z)

	var extra_pitch := 0.0
	if active_air_trick == "CHRIST_AIR":
		extra_pitch = -12.0
	elif active_air_trick == "METHOD_AIR" or active_air_trick == "BENIHANA":
		extra_pitch = 16.0

	_torso_node.position = Vector3(hip_x * 0.35, 0.34, -0.04)
	_torso_node.rotation_degrees = Vector3(
		lerpf(8.0, 32.0, eff_crouch) + com_pos.x * 14.0 + extra_pitch,
		-32.0,
		-com_pos.y * 22.0
	)
	_head_node.position = Vector3(hip_x * 0.45, 0.72 - eff_crouch * 0.14, -0.10 - eff_crouch * 0.10)

	var front_hip := _pelvis_node.position + Vector3(-0.08, -0.04, -0.10)
	var back_hip := _pelvis_node.position + Vector3(0.08, -0.04, 0.12)
	var front_foot := Vector3(-0.04, 0.10, -0.34)
	var back_foot := Vector3(0.04, 0.10, 0.48)
	var knee_pole := Vector3(-0.55, 0.25, -0.65).normalized()

	_solve_two_bone_leg(_front_thigh, _front_shin, front_hip, front_foot, knee_pole)
	_solve_two_bone_leg(_back_thigh, _back_shin, back_hip, back_foot, knee_pole)
	_update_crown_transform(_pelvis_node.position + _head_node.position + Vector3(0.0, 0.15, 0.0))


func draw_ankle_leash() -> void:
	if _leash_mesh == null or board_node == null or body_root == null:
		return
	_leash_mesh.clear_surfaces()
	var tail_anchor := board_node.position + board_node.basis.z * 0.90
	var ankle_anchor := body_root.position + Vector3(0.0, 0.15, 0.25)
	_leash_mesh.surface_begin(Mesh.PRIMITIVE_LINE_STRIP)
	_leash_mesh.surface_set_color(Color(0.12, 0.14, 0.18, 0.9))
	_leash_mesh.surface_add_vertex(tail_anchor)
	_leash_mesh.surface_add_vertex((tail_anchor + ankle_anchor) * 0.5 + Vector3(0.0, -0.22, 0.0))
	_leash_mesh.surface_add_vertex(ankle_anchor)
	_leash_mesh.surface_end()


func _build_crown_node() -> void:
	_crown_node = MeshInstance3D.new()
	_crown_node.name = "SwellCrownMesh"
	_crown_node.visible = false
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var pts := 5
	var r_in := 0.105
	var r_out := 0.128
	var h_band := 0.045
	var h_peak := 0.115
	for i in range(pts):
		var a0 := float(i) * TAU / float(pts)
		var a_mid := (float(i) + 0.5) * TAU / float(pts)
		var a1 := float(i + 1) * TAU / float(pts)
		var b0 := Vector3(cos(a0) * r_in, 0.0, sin(a0) * r_in)
		var b1 := Vector3(cos(a1) * r_in, 0.0, sin(a1) * r_in)
		var m0 := Vector3(cos(a0) * r_in, h_band, sin(a0) * r_in)
		var m1 := Vector3(cos(a1) * r_in, h_band, sin(a1) * r_in)
		var tip := Vector3(cos(a_mid) * r_out, h_peak, sin(a_mid) * r_out)
		st.add_vertex(b0); st.add_vertex(m1); st.add_vertex(b1)
		st.add_vertex(b0); st.add_vertex(m0); st.add_vertex(m1)
		st.add_vertex(m0); st.add_vertex(tip); st.add_vertex(m1)
		# Back face for inside rim
		st.add_vertex(b0); st.add_vertex(b1); st.add_vertex(m1)
		st.add_vertex(b0); st.add_vertex(m1); st.add_vertex(m0)
		st.add_vertex(m0); st.add_vertex(m1); st.add_vertex(tip)

	st.generate_normals()
	_crown_node.mesh = st.commit()
	_crown_mat = StandardMaterial3D.new()
	_crown_mat.albedo_color = Color(1.0, 0.82, 0.22)
	_crown_mat.metallic = 0.86
	_crown_mat.roughness = 0.22
	_crown_mat.emission_enabled = true
	_crown_mat.emission = Color(0.50, 0.38, 0.08)
	_crown_mat.emission_energy_multiplier = 0.65
	_crown_node.material_override = _crown_mat
	body_root.add_child(_crown_node)


func _update_crown_transform(local_head_top: Vector3) -> void:
	if _crown_node == null or not _crown_node.visible:
		return
	_crown_node.position = local_head_top
	_crown_node.rotation_degrees = Vector3(-6.0, fposmod(_anim_time_accum * 38.0, 360.0), 0.0)


func _build_surfboard_mesh(
	length_m: float,
	width_m: float,
	thick_m: float,
	nose_taper: float,
	tail_taper: float,
	base_col: Color = Color(0.96, 0.95, 0.91),
	rail_col: Color = Color(0.10, 0.72, 0.78)
) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var stringer_col := Color(0.28, 0.16, 0.08)
	var pad_col := Color(0.13, 0.14, 0.16)
	var bot_col := base_col.darkened(0.08)

	var sections := 14
	var half_l := length_m * 0.5
	var rings_top: Array[Array] = []
	var rings_top_col: Array[Array] = []
	var rings_bot: Array[Array] = []
	var rings_bot_col: Array[Array] = []

	for i in range(sections + 1):
		var t := float(i) / float(sections) # 0 = nose (-Z), 1 = tail (+Z)
		var z := lerpf(-half_l, half_l, t)
		var w_fac := sin(pow(t, 0.78) * PI)
		w_fac = maxf(w_fac, lerpf(nose_taper * 0.18, tail_taper * 0.35, t))
		if i == 0:
			w_fac = 0.03
		elif i == sections:
			w_fac = tail_taper * 0.42
		var hw := width_m * 0.5 * w_fac
		var nose_rocker := pow(maxf(0.0, 1.0 - t * 2.4), 2.2) * 0.14
		var tail_rocker := pow(maxf(0.0, (t - 0.65) / 0.35), 2.0) * 0.045
		var y_base := nose_rocker + tail_rocker
		var th := thick_m * (0.45 + 0.55 * sin(t * PI))
		var on_pad := (t >= 0.70 and t <= 0.96)

		var top_ring := [
			Vector3(-hw, y_base, z),
			Vector3(-hw * 0.55, y_base + th * 0.78, z),
			Vector3(0.0, y_base + th, z),
			Vector3(hw * 0.55, y_base + th * 0.78, z),
			Vector3(hw, y_base, z),
		]
		var center_c := pad_col if on_pad else stringer_col
		var inner_c := pad_col if on_pad else base_col
		var top_cols := [rail_col, inner_c, center_c, inner_c, rail_col]

		var bot_ring := [
			Vector3(-hw, y_base, z),
			Vector3(0.0, y_base - th * 0.25, z),
			Vector3(hw, y_base, z),
		]
		var bot_cols := [rail_col, bot_col, rail_col]

		rings_top.append(top_ring)
		rings_top_col.append(top_cols)
		rings_bot.append(bot_ring)
		rings_bot_col.append(bot_cols)

	for i in range(sections):
		for j in range(4):
			var a: Vector3 = rings_top[i][j]
			var b: Vector3 = rings_top[i + 1][j]
			var c: Vector3 = rings_top[i + 1][j + 1]
			var d: Vector3 = rings_top[i][j + 1]
			var ca: Color = rings_top_col[i][j]
			var cb: Color = rings_top_col[i + 1][j]
			var cc: Color = rings_top_col[i + 1][j + 1]
			var cd: Color = rings_top_col[i][j + 1]
			st.set_color(ca); st.add_vertex(a)
			st.set_color(cd); st.add_vertex(d)
			st.set_color(cc); st.add_vertex(c)
			st.set_color(ca); st.add_vertex(a)
			st.set_color(cc); st.add_vertex(c)
			st.set_color(cb); st.add_vertex(b)

		for j in range(2):
			var a: Vector3 = rings_bot[i][j]
			var b: Vector3 = rings_bot[i + 1][j]
			var c: Vector3 = rings_bot[i + 1][j + 1]
			var d: Vector3 = rings_bot[i][j + 1]
			var ca: Color = rings_bot_col[i][j]
			var cb: Color = rings_bot_col[i + 1][j]
			var cc: Color = rings_bot_col[i + 1][j + 1]
			var cd: Color = rings_bot_col[i][j + 1]
			st.set_color(ca); st.add_vertex(a)
			st.set_color(cc); st.add_vertex(c)
			st.set_color(cd); st.add_vertex(d)
			st.set_color(ca); st.add_vertex(a)
			st.set_color(cb); st.add_vertex(b)
			st.set_color(cc); st.add_vertex(c)

	# Thruster fin setup strictly on the underside (y <= -0.005 so top-deck normals remain clean)
	var fin_col := Color(0.11, 0.12, 0.15)
	var fin_specs := [
		[0.0, half_l * 0.78, 0.115, 0.14],
		[-width_m * 0.25, half_l * 0.58, 0.105, 0.12],
		[width_m * 0.25, half_l * 0.58, 0.105, 0.12],
	]
	for fs in fin_specs:
		var fx: float = fs[0]
		var fz: float = fs[1]
		var fh: float = fs[2]
		var fl: float = fs[3]
		var f0 := Vector3(fx, -0.005, fz - fl * 0.5)
		var f1 := Vector3(fx, -0.005, fz + fl * 0.5)
		var ftip := Vector3(fx + signf(fx) * 0.025, -fh, fz + fl * 0.72)
		st.set_color(fin_col); st.add_vertex(f0)
		st.set_color(fin_col); st.add_vertex(f1)
		st.set_color(fin_col); st.add_vertex(ftip)
		st.set_color(fin_col); st.add_vertex(f0)
		st.set_color(fin_col); st.add_vertex(ftip)
		st.set_color(fin_col); st.add_vertex(f1)

	st.generate_normals()
	return st.commit()


func _try_load_custom_surfer(clip_paths: Dictionary) -> void:
	var primary: String = str(clip_paths.get("primary", "res://assets/characters/surfer.fbx"))
	var candidates: Array[String] = []
	if primary != "":
		candidates.append(primary)
	for fb in ["res://assets/characters/surfer.glb", "res://assets/characters/surfer.fbx"]:
		if fb not in candidates:
			candidates.append(fb)

	var resolved := ""
	for p in candidates:
		if ResourceLoader.exists(p):
			resolved = p
			break
	if resolved == "":
		return

	var packed := load(resolved) as PackedScene
	if packed == null:
		return
	var inst := packed.instantiate()
	if not (inst is Node3D):
		inst.queue_free()
		return

	_custom_model_root = inst as Node3D
	_custom_model_root.name = "CustomSurferModel"
	body_root.add_child(_custom_model_root)
	_custom_skeleton = _find_node_of_type(_custom_model_root, "Skeleton3D") as Skeleton3D
	_custom_anim_player = _find_node_of_type(_custom_model_root, "AnimationPlayer") as AnimationPlayer
	if _custom_anim_player != null:
		# Manual stepping synced strictly to physics ticks prevents _process overwrite flicker
		_custom_anim_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	is_mixamo_rig = _detect_mixamo_skeleton(_custom_skeleton)
	_cache_skeleton_bones()
	using_custom_rig = true
	_setup_custom_animations(clip_paths)

	for n in [_pelvis_node, _front_thigh, _front_shin, _back_thigh, _back_shin]:
		if n != null:
			n.visible = false


func _cache_skeleton_bones() -> void:
	_bone_hips = -1
	_bone_spine = -1
	_bone_spine1 = -1
	_bone_chest = -1
	_bone_neck = -1
	_bone_head = -1
	_bone_head_end = -1
	_bone_lup_leg = -1
	_bone_lleg = -1
	_bone_lfoot = -1
	_bone_ltoe = -1
	_bone_rup_leg = -1
	_bone_rleg = -1
	_bone_rfoot = -1
	_bone_rtoe = -1
	_bone_larm = -1
	_bone_lforearm = -1
	_bone_rarm = -1
	_bone_rforearm = -1

	if _custom_skeleton == null:
		return
	for i in range(_custom_skeleton.get_bone_count()):
		var bn := _custom_skeleton.get_bone_name(i).to_lower()
		if _bone_hips == -1 and ("hips" in bn or "pelvis" in bn):
			_bone_hips = i
		elif _bone_spine == -1 and bn.ends_with("spine"):
			_bone_spine = i
		elif _bone_spine1 == -1 and bn.ends_with("spine1"):
			_bone_spine1 = i
		elif _bone_chest == -1 and ("spine2" in bn or "chest" in bn):
			_bone_chest = i
		elif _bone_neck == -1 and bn.ends_with("neck"):
			_bone_neck = i
		elif _bone_head == -1 and bn.ends_with("head"):
			_bone_head = i
		elif _bone_head_end == -1 and "headtop_end" in bn:
			_bone_head_end = i
		elif _bone_lup_leg == -1 and bn.ends_with("leftupleg"):
			_bone_lup_leg = i
		elif _bone_lleg == -1 and bn.ends_with("leftleg"):
			_bone_lleg = i
		elif _bone_lfoot == -1 and ("leftfoot" in bn or "foot_l" in bn or "l_foot" in bn):
			_bone_lfoot = i
		elif _bone_ltoe == -1 and ("lefttoebase" in bn or "toe_l" in bn) and not ("end" in bn):
			_bone_ltoe = i
		elif _bone_rup_leg == -1 and bn.ends_with("rightupleg"):
			_bone_rup_leg = i
		elif _bone_rleg == -1 and bn.ends_with("rightleg"):
			_bone_rleg = i
		elif _bone_rfoot == -1 and ("rightfoot" in bn or "foot_r" in bn or "r_foot" in bn):
			_bone_rfoot = i
		elif _bone_rtoe == -1 and ("righttoebase" in bn or "toe_r" in bn) and not ("end" in bn):
			_bone_rtoe = i
		elif _bone_larm == -1 and bn.ends_with("leftarm"):
			_bone_larm = i
		elif _bone_lforearm == -1 and bn.ends_with("leftforearm"):
			_bone_lforearm = i
		elif _bone_rarm == -1 and bn.ends_with("rightarm"):
			_bone_rarm = i
		elif _bone_rforearm == -1 and bn.ends_with("rightforearm"):
			_bone_rforearm = i


## The rider is a sun-bleached blond surfer dude under every outfit: tan skin and shaggy blond hair,
## with the outfit deciding the clothes (boardshorts = shirtless, wetsuit = short spring suit,
## jersey = contest top). Colours are baked into the mesh as vertex colours by region of the T-pose
## (works the same on the Vulkan and web renderers, no textures needed).
const SKIN_TAN := Color(0.80, 0.56, 0.38)
const HAIR_BLOND := Color(0.96, 0.80, 0.42)
const HAIR_BLOND_LIGHT := Color(1.0, 0.90, 0.60)
const OUTFIT_CLOTHES: Dictionary = {
	OutfitType.DAWN_PATROL_WETSUIT: {"torso": Color(0.07, 0.08, 0.10), "sleeve": Color(0.07, 0.08, 0.10), "shorts": Color(0.07, 0.08, 0.10), "band": Color(0.10, 0.72, 0.74)},
	OutfitType.TROPICAL_BOARDSHORTS: {"torso": null, "sleeve": null, "shorts": Color(0.10, 0.55, 0.80), "band": Color(0.98, 0.48, 0.20)},
	OutfitType.PRO_CONTEST_JERSEY: {"torso": Color(0.96, 0.78, 0.16), "sleeve": null, "shorts": Color(0.12, 0.15, 0.22), "band": Color(0.96, 0.78, 0.16)},
}

var _orig_surface_arrays: Dictionary = {}
var _hair_root: Node3D


func _region_color(v: Vector3, clothes: Dictionary) -> Color:
	var ax := absf(v.x)
	# Hair: crown of the head, and the back/sides above the ears (face stays skin).
	if v.y > 1.745 or (v.y > 1.625 and v.z < -0.005) or (v.y > 1.69 and ax > 0.075):
		return HAIR_BLOND_LIGHT if (v.y > 1.79 and v.x > 0.0) else HAIR_BLOND
	var torso = clothes["torso"]
	var sleeve = clothes["sleeve"]
	# Torso (chest, belly, back), up to the collar.
	if v.y >= 1.075 and v.y <= 1.50 and ax <= 0.17:
		return torso if torso != null else SKIN_TAN
	# Short sleeves on the upper arm (T-pose arms point along x).
	if v.y > 1.30 and ax > 0.17 and ax <= 0.31:
		return sleeve if sleeve != null else SKIN_TAN
	# Waistband, then shorts down to just above the knee.
	if v.y >= 1.035 and v.y < 1.075 and ax <= 0.20:
		return clothes["band"]
	if v.y >= 0.585 and v.y < 1.035 and ax <= 0.26:
		return clothes["shorts"]
	return SKIN_TAN


func _apply_outfit_to_custom_model(root: Node, _body_color: Color, _accent_color: Color) -> void:
	var clothes: Dictionary = OUTFIT_CLOTHES.get(outfit_type, OUTFIT_CLOTHES[OutfitType.TROPICAL_BOARDSHORTS])
	for node in root.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if "crown" in mi.name.to_lower() or mi.mesh == null or mi.skin == null:
			continue
		_bake_outfit_colors(mi, clothes)
	_ensure_hair(root)


func _bake_outfit_colors(mi: MeshInstance3D, clothes: Dictionary) -> void:
	var key := mi.get_instance_id()
	if not _orig_surface_arrays.has(key):
		var src := mi.mesh
		var surfaces: Array = []
		for si in range(src.get_surface_count()):
			surfaces.append([src.surface_get_arrays(si), src.surface_get_primitive_type(si) if src is ArrayMesh else Mesh.PRIMITIVE_TRIANGLES])
		_orig_surface_arrays[key] = surfaces
	var new_mesh := ArrayMesh.new()
	for entry in _orig_surface_arrays[key]:
		var arrays: Array = (entry[0] as Array).duplicate()
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var cols := PackedColorArray()
		cols.resize(verts.size())
		for i in range(verts.size()):
			cols[i] = _region_color(verts[i], clothes)
		arrays[Mesh.ARRAY_COLOR] = cols
		new_mesh.add_surface_from_arrays(int(entry[1]), arrays)
	mi.mesh = new_mesh
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.roughness = 0.58
	mat.metallic = 0.0
	mat.rim_enabled = true
	mat.rim = 0.18
	mi.material_override = mat


## Shaggy sun-bleached hair: a few soft primitive clumps riding on the head bone.
func _ensure_hair(root: Node) -> void:
	if _hair_root != null and is_instance_valid(_hair_root):
		return
	var skel := _find_node_of_type(root, "Skeleton3D") as Skeleton3D
	if skel == null:
		return
	var head := skel.find_bone("mixamorig_Head")
	if head == -1:
		for i in range(skel.get_bone_count()):
			if skel.get_bone_name(i).to_lower().ends_with("head"):
				head = i
				break
	if head == -1:
		return
	var attach := BoneAttachment3D.new()
	attach.name = "HairAttachment"
	attach.bone_name = skel.get_bone_name(head)
	skel.add_child(attach)
	_hair_root = Node3D.new()
	_hair_root.name = "BlondHair"
	attach.add_child(_hair_root)
	# Author clumps in T-pose mesh space (metres), then express them relative to the head bone.
	var head_rest_inv := skel.get_bone_global_rest(head).affine_inverse()
	var hair_mat := StandardMaterial3D.new()
	hair_mat.albedo_color = HAIR_BLOND
	hair_mat.roughness = 0.62
	hair_mat.rim_enabled = true
	hair_mat.rim = 0.35
	var light_mat := hair_mat.duplicate() as StandardMaterial3D
	light_mat.albedo_color = HAIR_BLOND_LIGHT
	# [centre, half-size, rotation degrees, light?] — a flattened mop on top, a swept fringe, then a ring
	# of long locks hanging over the ears and the back of the neck for the shaggy beach-blond look.
	var clumps: Array = [
		[Vector3(0.0, 1.795, -0.006), Vector3(0.108, 0.040, 0.112), Vector3(-6, 0, 0), false],
		[Vector3(0.030, 1.776, 0.082), Vector3(0.092, 0.026, 0.046), Vector3(22, 0, -16), true],
		[Vector3(-0.050, 1.812, 0.028), Vector3(0.050, 0.024, 0.062), Vector3(-14, 24, 14), true],
	]
	var hc := Vector3(0.0, 1.712, -0.004)
	var lock_count := 13
	for i in range(lock_count):
		# Fan from one temple, round the back, to the other temple (front of the face stays clear).
		var t := float(i) / float(lock_count - 1)
		var ang := lerpf(deg_to_rad(-118.0), deg_to_rad(118.0), t)   # 0 = straight back
		var dir := Vector3(sin(ang), 0.0, -cos(ang))
		var r := 0.098
		var y := 1.735 - 0.028 * cos(ang * 0.5)
		var centre := hc + dir * r + Vector3(0.0, y - hc.y, 0.0)
		var yaw := rad_to_deg(atan2(dir.x, dir.z))
		var length := 0.070 + 0.020 * cos(ang * 0.5)      # longer at the back
		clumps.append([centre, Vector3(0.030, length, 0.022), Vector3(-18, yaw, 0), i % 3 == 1])
	var sphere := SphereMesh.new()
	sphere.radius = 1.0
	sphere.height = 2.0
	sphere.radial_segments = 10
	sphere.rings = 6
	for c in clumps:
		var mi := MeshInstance3D.new()
		mi.mesh = sphere
		mi.material_override = light_mat if bool(c[3]) else hair_mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var rot: Vector3 = c[2]
		var b := Basis.from_euler(Vector3(deg_to_rad(rot.x), deg_to_rad(rot.y), deg_to_rad(rot.z))) * Basis.from_scale(c[1])
		mi.transform = head_rest_inv * Transform3D(b, c[0])
		_hair_root.add_child(mi)


func _setup_custom_animations(clip_paths: Dictionary) -> void:
	if _custom_anim_player == null:
		return
	for anim_name in _custom_anim_player.get_animation_list():
		if anim_name != "RESET":
			var anim := _custom_anim_player.get_animation(anim_name)
			if anim != null:
				anim.loop_mode = Animation.LOOP_LINEAR

	var clip_specs := [
		[str(clip_paths.get("paddle", "")), "Paddle", true],
		[str(clip_paths.get("duck_dive", "")), "DuckDive", false],
		[str(clip_paths.get("popup", "")), "PopUp", false],
		[str(clip_paths.get("barrel", "")), "Barrel", true],
		[str(clip_paths.get("air", "")), "Air", false],
		[str(clip_paths.get("claim", "")), "Claim", false],
		[str(clip_paths.get("wipeout", "")), "Wipeout", false],
	]
	for spec in clip_specs:
		var path: String = spec[0]
		if path != "" and ResourceLoader.exists(path):
			_harvest_animation_from_scene(path, spec[1], spec[2])


func _harvest_animation_from_scene(scene_path: String, clip_name: String, loop_clip: bool) -> void:
	var packed := load(scene_path) as PackedScene
	if packed == null:
		return
	var temp_inst := packed.instantiate()
	var temp_ap := _find_node_of_type(temp_inst, "AnimationPlayer") as AnimationPlayer
	if temp_ap != null:
		var src_anim: Animation = null
		for a_name in temp_ap.get_animation_list():
			if a_name != "RESET":
				src_anim = temp_ap.get_animation(a_name)
				break
		if src_anim != null:
			var dup := src_anim.duplicate(true) as Animation
			dup.loop_mode = Animation.LOOP_LINEAR if loop_clip else Animation.LOOP_NONE
			var lib: AnimationLibrary
			if _custom_anim_player.has_animation_library("dawn_patrol"):
				lib = _custom_anim_player.get_animation_library("dawn_patrol")
			else:
				lib = AnimationLibrary.new()
				_custom_anim_player.add_animation_library("dawn_patrol", lib)
			lib.add_animation(clip_name, dup)
	temp_inst.free()


func _restore_pre_override_rotations() -> void:
	if _custom_skeleton == null or _pre_override_rot.is_empty():
		_pre_override_rot.clear()
		return
	for b_idx in _pre_override_rot.keys():
		_custom_skeleton.set_bone_pose_rotation(int(b_idx), _pre_override_rot[b_idx])
	_pre_override_rot.clear()


func _apply_additive_bone_euler(bone_idx: int, euler_deg: Vector3) -> void:
	if bone_idx < 0 or _custom_skeleton == null or euler_deg.is_zero_approx():
		return
	if not _pre_override_rot.has(bone_idx):
		_pre_override_rot[bone_idx] = _custom_skeleton.get_bone_pose_rotation(bone_idx)
	var base_rot: Quaternion = _pre_override_rot[bone_idx]
	var offset_q := Quaternion.from_euler(Vector3(
		deg_to_rad(euler_deg.x),
		deg_to_rad(euler_deg.y),
		deg_to_rad(euler_deg.z)
	))
	_custom_skeleton.set_bone_pose_rotation(bone_idx, (base_rot * offset_q).normalized())


func _sample_rotated_bone(bone_idx: int, rot_basis: Basis) -> Vector3:
	var p := (_custom_skeleton.transform * _custom_skeleton.get_bone_global_pose(bone_idx)).origin
	return rot_basis * p


func _update_custom_skeleton_rig(
	state_id: int,
	com_pos: Vector2,
	com_crouch: float,
	duck_dive_active: bool,
	holding_paddle: bool,
	paddle_stamina: float,
	claim_active: bool,
	active_air_trick: String,
	delta: float,
	drop_progress: float,
	active_face_trick: String,
	face_trick_t: float,
	landing_comp: float
) -> void:
	_restore_pre_override_rotations()
	_anim_time_accum += delta

	if state_id == 6:
		if _custom_anim_player != null:
			_custom_anim_player.advance(delta)
		return

	var base_yaw := 180.0 if is_mixamo_rig else 0.0
	var prone := (state_id == 0 or state_id == 1)

	if prone:
		var rot_deg := Vector3(0.0, base_yaw, 0.0)
		if is_mixamo_rig and _custom_skeleton != null:
			# Procedural prone pose + overhand crawl: the imported paddle clip stood the surfer
			# upright off the board, so the whole prone body is posed bone-by-bone instead.
			if _custom_anim_player != null and _custom_anim_player.is_playing():
				_custom_anim_player.stop()
			_pose_prone_procedural(paddle_phase, paddle_intensity, duck_dive_active)
		elif duck_dive_active and _has_custom_anim("dawn_patrol/DuckDive"):
			_play_custom_anim("dawn_patrol/DuckDive", 1.45)
			_custom_anim_player.advance(delta)
		elif _has_custom_anim("dawn_patrol/Paddle"):
			var stroke_speed := (1.55 if holding_paddle else 0.85) * lerpf(0.55, 1.08, paddle_stamina)
			_play_custom_anim("dawn_patrol/Paddle", stroke_speed)
			_custom_anim_player.advance(delta)
		else:
			rot_deg = Vector3(-84.0 if is_mixamo_rig else 84.0, base_yaw, 0.0)
			_play_custom_anim("Paddle_Loop", 1.0)
			if _custom_anim_player != null:
				_custom_anim_player.advance(delta)

		_custom_model_root.rotation_degrees = rot_deg
		if _custom_skeleton != null and _bone_hips != -1:
			var rb := _custom_model_root.basis
			var hips_p := _sample_rotated_bone(_bone_hips, rb)
			var lowest_torso_y := hips_p.y
			if _bone_spine != -1:
				lowest_torso_y = minf(lowest_torso_y, _sample_rotated_bone(_bone_spine, rb).y)
			if _bone_chest != -1:
				lowest_torso_y = minf(lowest_torso_y, _sample_rotated_bone(_bone_chest, rb).y)
			# Lock surfer belly/chest firmly onto the surfboard top deck (zero gap)
			var target_torso_y := BOARD_DECK_Y + 0.055
			var offset_y := target_torso_y - lowest_torso_y
			var offset_x := -hips_p.x
			var offset_z := 0.10 - hips_p.z
			_custom_model_root.position = Vector3(offset_x, offset_y, offset_z)
			if _bone_head != -1:
				var hb := _sample_rotated_bone(_bone_head, rb)
				_update_crown_transform(_custom_model_root.position + hb + Vector3(0.0, 0.16, 0.0))
		else:
			_custom_model_root.position = Vector3(0.0, BOARD_DECK_Y - 0.56, 0.24)
		return

	var total_crouch := clampf(com_crouch + landing_comp * 0.45, 0.0, 1.0)
	var stance_yaw := base_yaw - 34.0
	var pitch := lerpf(2.0, 13.0, total_crouch) + com_pos.x * 8.0
	var extra_roll := 0.0
	if active_air_trick == "METHOD_AIR":
		extra_roll = 18.0
	elif active_air_trick == "CHRIST_AIR":
		pitch = -10.0

	if state_id == 2:
		_play_custom_anim("dawn_patrol/PopUp", 0.0)
		if _custom_anim_player != null and _custom_anim_player.has_animation("dawn_patrol/PopUp"):
			var pop_len := _custom_anim_player.get_animation("dawn_patrol/PopUp").length
			_custom_anim_player.seek(clampf(drop_progress, 0.0, 1.0) * minf(pop_len, 2.35), true)
	elif state_id == 4:
		_play_custom_anim("dawn_patrol/Barrel", 1.0)
		if _custom_anim_player != null:
			_custom_anim_player.advance(delta)
	elif state_id == 5:
		_play_custom_anim("dawn_patrol/Air", 1.1)
		if _custom_anim_player != null:
			_custom_anim_player.advance(delta)
	elif claim_active and _has_custom_anim("dawn_patrol/Claim"):
		_play_custom_anim("dawn_patrol/Claim", 1.2)
		if _custom_anim_player != null:
			_custom_anim_player.advance(delta)
	else:
		_play_custom_anim("Idle_Stance", 1.0)
		if _custom_anim_player != null:
			_custom_anim_player.advance(delta)

	# Layer expressive biomechanical joint poses per state & trick (with zero frame-to-frame drift!)
	if state_id == 3: # CARVE
		var knee_bend := total_crouch * 26.0
		_apply_additive_bone_euler(_bone_lup_leg, Vector3(-knee_bend * 0.55, 0.0, 0.0))
		_apply_additive_bone_euler(_bone_rup_leg, Vector3(-knee_bend * 0.50, 0.0, 0.0))
		_apply_additive_bone_euler(_bone_lleg, Vector3(-knee_bend, 0.0, 0.0))
		_apply_additive_bone_euler(_bone_rleg, Vector3(-knee_bend * 0.92, 0.0, 0.0))
		_apply_additive_bone_euler(_bone_lfoot, Vector3(knee_bend * 0.50, 0.0, 0.0))
		_apply_additive_bone_euler(_bone_rfoot, Vector3(knee_bend * 0.55, 0.0, 0.0))

		var carve_yaw := com_pos.y * 22.0
		var chest_flex := total_crouch * 15.0 + com_pos.x * 8.0
		var face_env := sin(clampf(face_trick_t, 0.0, 1.0) * PI)
		var face_spine_x := 0.0
		var face_spine_y := 0.0
		var face_spine_z := 0.0
		var lead_arm_boost := Vector3.ZERO
		var back_arm_boost := Vector3.ZERO

		if face_env > 0.01 and active_face_trick != "":
			match active_face_trick:
				"LAYBACK_SNAP":
					face_spine_x = -34.0 * face_env
					face_spine_z = -24.0 * face_env
					lead_arm_boost = Vector3(-42.0 * face_env, 0.0, 30.0 * face_env)
					back_arm_boost = Vector3(26.0 * face_env, 0.0, -18.0 * face_env)
				"ROUNDHOUSE_CUTBACK", "POWER_CUTBACK":
					face_spine_y = 36.0 * face_env
					face_spine_x = 16.0 * face_env
					lead_arm_boost = Vector3(18.0 * face_env, 24.0 * face_env, 0.0)
				"VERTICAL_SNAP":
					face_spine_y = -28.0 * face_env
					face_spine_x = 12.0 * face_env
					back_arm_boost = Vector3(-28.0 * face_env, 0.0, 22.0 * face_env)
				"LIP_FLOATER":
					face_spine_x = 18.0 * face_env
					lead_arm_boost = Vector3(0.0, 0.0, -34.0 * face_env)
					back_arm_boost = Vector3(0.0, 0.0, 34.0 * face_env)
				"REVERT":
					face_spine_y = -32.0 * face_env

		_apply_additive_bone_euler(_bone_spine, Vector3(chest_flex * 0.45 + face_spine_x * 0.45, carve_yaw * 0.45 + face_spine_y * 0.45, face_spine_z * 0.45))
		_apply_additive_bone_euler(_bone_spine1, Vector3(chest_flex * 0.55 + face_spine_x * 0.55, carve_yaw * 0.55 + face_spine_y * 0.55, face_spine_z * 0.55))
		_apply_additive_bone_euler(_bone_head, Vector3(-chest_flex * 0.45, -carve_yaw * 0.55 + 18.0, 0.0))
		_apply_additive_bone_euler(_bone_larm, Vector3(com_pos.x * 14.0, 0.0, -18.0 - total_crouch * 12.0) + lead_arm_boost)
		_apply_additive_bone_euler(_bone_rarm, Vector3(-com_pos.x * 14.0, 0.0, 18.0 + total_crouch * 12.0) + back_arm_boost)

	elif state_id == 4: # BARREL
		_apply_additive_bone_euler(_bone_lup_leg, Vector3(-16.0, 0.0, 0.0))
		_apply_additive_bone_euler(_bone_rup_leg, Vector3(-16.0, 0.0, 0.0))
		_apply_additive_bone_euler(_bone_lleg, Vector3(-28.0, 0.0, 0.0))
		_apply_additive_bone_euler(_bone_rleg, Vector3(-26.0, 0.0, 0.0))
		_apply_additive_bone_euler(_bone_lfoot, Vector3(14.0, 0.0, 0.0))
		_apply_additive_bone_euler(_bone_rfoot, Vector3(16.0, 0.0, 0.0))
		_apply_additive_bone_euler(_bone_spine, Vector3(14.0, com_pos.y * 12.0, 0.0))
		_apply_additive_bone_euler(_bone_head, Vector3(-16.0, 14.0, 0.0))
		# Trailing hand brushes the inside barrel wall
		_apply_additive_bone_euler(_bone_rarm, Vector3(18.0, -24.0, 32.0))
		_apply_additive_bone_euler(_bone_larm, Vector3(-12.0, 14.0, -24.0))

	elif state_id == 5: # AIR
		if active_air_trick == "CHRIST_AIR":
			_apply_additive_bone_euler(_bone_spine, Vector3(-14.0, 0.0, 0.0))
			_apply_additive_bone_euler(_bone_chest, Vector3(-14.0, 0.0, 0.0))
			_apply_additive_bone_euler(_bone_larm, Vector3(0.0, 0.0, -56.0))
			_apply_additive_bone_euler(_bone_lforearm, Vector3(0.0, 0.0, -18.0))
			_apply_additive_bone_euler(_bone_rarm, Vector3(0.0, 0.0, 56.0))
			_apply_additive_bone_euler(_bone_rforearm, Vector3(0.0, 0.0, 18.0))
		elif active_air_trick == "BENIHANA":
			_apply_additive_bone_euler(_bone_spine, Vector3(12.0, 18.0, -14.0))
			_apply_additive_bone_euler(_bone_rup_leg, Vector3(44.0, 0.0, 18.0))
			_apply_additive_bone_euler(_bone_rleg, Vector3(-18.0, 0.0, 0.0))
			_apply_additive_bone_euler(_bone_larm, Vector3(42.0, 0.0, -24.0))
			_apply_additive_bone_euler(_bone_rarm, Vector3(-28.0, 0.0, 46.0))
		elif active_air_trick == "METHOD_AIR":
			_apply_additive_bone_euler(_bone_spine, Vector3(-20.0, 16.0, 14.0))
			_apply_additive_bone_euler(_bone_lleg, Vector3(-38.0, 0.0, 0.0))
			_apply_additive_bone_euler(_bone_rleg, Vector3(-38.0, 0.0, 0.0))
			_apply_additive_bone_euler(_bone_larm, Vector3(36.0, 0.0, -28.0))
			_apply_additive_bone_euler(_bone_rarm, Vector3(-22.0, 0.0, 48.0))
		elif active_air_trick in ["INDY_GRAB", "TAIL_GRAB", "STALEFISH", "POP_SHUVIT", "BIG_SPIN"]:
			_apply_additive_bone_euler(_bone_lup_leg, Vector3(-22.0, 0.0, 0.0))
			_apply_additive_bone_euler(_bone_rup_leg, Vector3(-22.0, 0.0, 0.0))
			_apply_additive_bone_euler(_bone_lleg, Vector3(-36.0, 0.0, 0.0))
			_apply_additive_bone_euler(_bone_rleg, Vector3(-36.0, 0.0, 0.0))
			_apply_additive_bone_euler(_bone_spine, Vector3(26.0, 0.0, 0.0))
			_apply_additive_bone_euler(_bone_rarm, Vector3(46.0, 0.0, 18.0))
			_apply_additive_bone_euler(_bone_larm, Vector3(-18.0, 0.0, -40.0))

	_custom_model_root.rotation_degrees = Vector3(
		-pitch if is_mixamo_rig else pitch,
		stance_yaw,
		-com_pos.y * 16.0 + extra_roll
	)

	if _custom_skeleton != null and _bone_lfoot != -1 and _bone_rfoot != -1:
		var rb := _custom_model_root.basis
		var lf := _sample_rotated_bone(_bone_lfoot, rb)
		var rf := _sample_rotated_bone(_bone_rfoot, rb)
		# Foot ankle joint sits ~8cm above sole; toe base sits ~2.2cm above sole
		var sole_y := minf(lf.y, rf.y) - 0.080
		if _bone_ltoe != -1:
			sole_y = minf(sole_y, _sample_rotated_bone(_bone_ltoe, rb).y - 0.022)
		if _bone_rtoe != -1:
			sole_y = minf(sole_y, _sample_rotated_bone(_bone_rtoe, rb).y - 0.022)
		# During early PopUp while still pushing off the deck, also prevent chest from hovering
		if state_id == 2 and _bone_hips != -1:
			var hips_y := _sample_rotated_bone(_bone_hips, rb).y
			if hips_y < 0.42:
				sole_y = minf(sole_y, hips_y - 0.09)

		var foot_mid := (lf + rf) * 0.5
		var tweak_lift := 0.03 if active_air_trick == "BENIHANA" else 0.0
		var target_x := com_pos.y * 0.09
		var target_z := 0.04 - com_pos.x * 0.14
		_custom_model_root.position = Vector3(
			target_x - foot_mid.x,
			BOARD_DECK_Y + tweak_lift - sole_y,
			target_z - foot_mid.z
		)
		var head_idx := _bone_head_end if _bone_head_end != -1 else _bone_head
		if head_idx != -1:
			var hb := _sample_rotated_bone(head_idx, rb)
			_update_crown_transform(_custom_model_root.position + hb + Vector3(0.0, 0.04, 0.0))
	else:
		_custom_model_root.position = Vector3(com_pos.y * 0.12, BOARD_DECK_Y - 0.04, -com_pos.x * 0.16)


# ---------- Procedural prone paddle (Mixamo skeleton, posed in skeleton space) ----------
# Skeleton space: character rest faces +Z, up +Y, its right is -X. Prone = head toward +Z
# (board nose after the model's 180-degree yaw), belly down (-Y).

func _prone_bone(name_suffix: String) -> int:
	if _prone_bones.is_empty() and _custom_skeleton != null:
		for i in range(_custom_skeleton.get_bone_count()):
			var bn := _custom_skeleton.get_bone_name(i).to_lower()
			var short := bn.substr(bn.rfind("_") + 1) if bn.contains("_") else bn
			short = short.replace("mixamorig:", "").replace("mixamorig", "")
			if not _prone_bones.has(short):
				_prone_bones[short] = i
	return int(_prone_bones.get(name_suffix, -1))


## Hand position (relative to the shoulder) for one arm of an overhand crawl stroke.
## u in [0,1): 0 = hand enters the water in front, 0..0.55 = pull under the board rail
## back to the hip, 0.55..1 = elbow-high recovery over the water.
static func crawl_hand_offset(u: float, side: float, depth: float) -> Dictionary:
	var theta := 0.0
	var pull := u < 0.55
	if pull:
		theta = PI * (u / 0.55)
	else:
		theta = PI + PI * ((u - 0.55) / 0.45)
	var r := 0.50 + 0.03 * depth if pull else 0.50 - 0.15 * sin(theta - PI)
	var outward := 0.20 if pull else 0.19
	var off := Vector3(side * outward, -sin(theta) * r * (0.85 + 0.15 * depth if pull else 1.0), cos(theta) * r)
	# Elbow pole: high and out on recovery, out and slightly up through the pull ("high elbow catch").
	var pole := Vector3(side * 0.55, 1.0, -0.15) if not pull else Vector3(side * 1.0, 0.35, 0.0)
	return {"offset": off, "pole": pole.normalized(), "in_water": pull}


func _pose_prone_procedural(phase: float, intensity: float, duck_dive: bool) -> void:
	var sk := _custom_skeleton
	var hips := _prone_bone("hips")
	if sk == null or hips < 0:
		return
	var targets := {} # bone -> target direction (skeleton space)
	var chest_up := deg_to_rad(9.0 + 9.0 * intensity) if not duck_dive else deg_to_rad(-4.0)
	var spine_names := ["spine", "spine1", "spine2"]
	for k in range(spine_names.size()):
		var a := chest_up * float(k + 1) / 3.0
		targets[_prone_bone(spine_names[k])] = Vector3(0.0, sin(a), cos(a))
	var look := deg_to_rad(38.0) if not duck_dive else deg_to_rad(-10.0)
	targets[_prone_bone("neck")] = Vector3(0.0, sin(look), cos(look))
	targets[_prone_bone("head")] = Vector3(0.0, sin(look * 0.8), cos(look * 0.8))

	# Legs: straight back along the board, toes pointed; a light flutter when sprinting.
	for side_name in ["left", "right"]:
		var sx := 1.0 if side_name == "left" else -1.0
		var flutter := sin(TAU * phase * 2.0 + (0.0 if sx > 0.0 else PI)) * 0.07 * intensity
		targets[_prone_bone(side_name + "upleg")] = Vector3(sx * 0.07, 0.02 + flutter, -1.0)
		targets[_prone_bone(side_name + "leg")] = Vector3(sx * 0.03, 0.10 + flutter * 1.6, -1.0)
		targets[_prone_bone(side_name + "foot")] = Vector3(0.0, 0.12, -1.0)
		targets[_prone_bone(side_name + "toebase")] = Vector3(0.0, -0.05, -1.0)

	var body_q := Basis(Vector3.RIGHT, PI * 0.5)
	var global := {}
	var arm_plan := {}
	for i in range(sk.get_bone_count()):
		var rest_local := sk.get_bone_rest(i)
		var parent := sk.get_bone_parent(i)
		var parent_g: Transform3D = global[parent] if parent >= 0 and global.has(parent) else Transform3D.IDENTITY
		var origin_g := parent_g * rest_local.origin
		var desired: Basis
		var rest_g := sk.get_bone_global_rest(i).basis
		if i == hips:
			desired = body_q * rest_g
		else:
			# Arms: two-bone IK toward the crawl hand target, solved when the upper arm is reached.
			var nm := sk.get_bone_name(i).to_lower()
			for side_name in ["left", "right"]:
				if nm.ends_with(side_name + "arm") and not nm.ends_with("forearm"):
					var sx := 1.0 if side_name == "left" else -1.0
					var fore := _prone_bone(side_name + "forearm")
					var hand := _prone_bone(side_name + "hand")
					if fore < 0 or hand < 0:
						continue
					var la := sk.get_bone_rest(fore).origin.length()
					var lb := sk.get_bone_rest(hand).origin.length()
					var target_off: Vector3
					var pole: Vector3
					if duck_dive:
						target_off = Vector3(sx * 0.13, -0.30, 0.16)
						pole = Vector3(sx, 0.3, -0.4).normalized()
					else:
						var u := fposmod(phase + (0.0 if sx < 0.0 else 0.5), 1.0)
						var plan := crawl_hand_offset(u, sx, intensity)
						target_off = plan["offset"]
						pole = plan["pole"]
					var d := clampf(target_off.length(), 0.08, (la + lb) * 0.995)
					var dir := target_off.normalized()
					var cos_a := clampf((la * la + d * d - lb * lb) / (2.0 * la * d), -1.0, 1.0)
					var perp := (pole - dir * pole.dot(dir))
					perp = perp.normalized() if perp.length() > 0.001 else Vector3.UP
					var elbow := dir * (la * cos_a) + perp * (la * sqrt(1.0 - cos_a * cos_a))
					targets[i] = elbow
					targets[fore] = dir * d - elbow
					targets[hand] = dir * d - elbow
			if targets.has(i):
				var from := rest_g.y.normalized()
				var to: Vector3 = (targets[i] as Vector3).normalized()
				if from.dot(to) < -0.9995:
					desired = Basis(rest_g.x.normalized(), PI) * rest_g
				else:
					desired = Basis(Quaternion(from, to)) * rest_g
			else:
				desired = parent_g.basis * rest_local.basis
		desired = desired.orthonormalized()
		var local_b := (parent_g.basis.inverse() * desired).orthonormalized()
		global[i] = Transform3D(desired, origin_g)
		sk.set_bone_pose_position(i, rest_local.origin)
		sk.set_bone_pose_rotation(i, local_b.get_rotation_quaternion())
		sk.set_bone_pose_scale(i, Vector3.ONE)


## True while this arm's hand is under water (used for paddle splash VFX).
func is_hand_in_water(left: bool) -> bool:
	var u := fposmod(paddle_phase + (0.5 if left else 0.0), 1.0)
	return u < 0.55


func _detect_mixamo_skeleton(skel: Skeleton3D) -> bool:
	if skel == null:
		return false
	for i in range(skel.get_bone_count()):
		if "mixamorig" in skel.get_bone_name(i).to_lower():
			return true
	return false


func _find_node_of_type(root: Node, type_name: String) -> Node:
	if root.is_class(type_name):
		return root
	for child in root.get_children():
		var found := _find_node_of_type(child, type_name)
		if found != null:
			return found
	return null


func _has_custom_anim(clip_name: String) -> bool:
	return _custom_anim_player != null and _custom_anim_player.has_animation(clip_name)


func _play_custom_anim(clip_name: String, speed_scale: float = 1.0) -> void:
	if _custom_anim_player == null:
		return
	_custom_anim_player.speed_scale = speed_scale
	var target_clip := ""
	if _custom_anim_player.has_animation(clip_name):
		target_clip = clip_name
	elif _custom_anim_player.has_animation("mixamo_com"):
		target_clip = "mixamo_com"
	else:
		for a in _custom_anim_player.get_animation_list():
			if a != "RESET":
				target_clip = a
				break
	if target_clip != "" and _custom_anim_player.current_animation != target_clip:
		_custom_anim_player.play(target_clip, 0.10)
		_custom_anim_player.advance(0.0)


func _solve_two_bone_leg(thigh: MeshInstance3D, shin: MeshInstance3D, hip: Vector3, foot: Vector3, pole_dir: Vector3) -> void:
	var l1 := 0.44
	var l2 := 0.44
	var diff := foot - hip
	var dist := clampf(diff.length(), 0.12, l1 + l2 - 0.01)
	var dir := diff.normalized()

	var cos_a := clampf((l1 * l1 + dist * dist - l2 * l2) / (2.0 * l1 * dist), -1.0, 1.0)
	var sin_a := sqrt(maxf(0.0, 1.0 - cos_a * cos_a))

	var bend_axis := pole_dir - dir * pole_dir.dot(dir)
	if bend_axis.length_squared() < 0.001:
		bend_axis = Vector3.RIGHT
	bend_axis = bend_axis.normalized()

	var knee := hip + dir * (l1 * cos_a) + bend_axis * (l1 * sin_a)
	_orient_limb(thigh, hip, knee)
	_orient_limb(shin, knee, foot)


func _orient_limb(limb: MeshInstance3D, a: Vector3, b: Vector3) -> void:
	var vec := b - a
	var len_v := vec.length()
	if len_v < 0.001:
		return
	limb.position = (a + b) * 0.5
	var y_axis := vec / len_v
	var ref := Vector3.FORWARD if absf(y_axis.dot(Vector3.FORWARD)) < 0.92 else Vector3.RIGHT
	var x_axis := ref.cross(y_axis).normalized()
	var z_axis := x_axis.cross(y_axis).normalized()
	limb.basis = Basis(x_axis, y_axis, z_axis)


func _make_limb_mesh(mesh_res: Mesh, mat: Material) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.mesh = mesh_res
	m.material_override = mat
	body_root.add_child(m)
	return m
