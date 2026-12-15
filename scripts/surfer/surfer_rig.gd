class_name SurferRig
extends Node3D

## Manages the 3D surfboard mesh, Mixamo custom character + 7-clip animation harvester,
## procedural Two-Bone Leg IK fallback, ankle leash, and 3 switchable Dawn Patrol outfits.

enum OutfitType { DAWN_PATROL_WETSUIT, TROPICAL_BOARDSHORTS, PRO_CONTEST_JERSEY }

const OUTFIT_META: Dictionary = {
	OutfitType.DAWN_PATROL_WETSUIT: {
		"name": "Dawn Patrol Wetsuit",
		"torso": Color(0.08, 0.11, 0.16),
		"accent": Color(0.10, 0.72, 0.74),
		"legs": Color(0.09, 0.12, 0.17),
		"model_tint": Color(0.18, 0.24, 0.30),
		"model_joint": Color(0.10, 0.76, 0.78),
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

var outfit_type: OutfitType = OutfitType.DAWN_PATROL_WETSUIT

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

var _torso_mat: StandardMaterial3D
var _legs_mat: StandardMaterial3D
var _board_mat: StandardMaterial3D

var _custom_model_root: Node3D
var _custom_skeleton: Skeleton3D
var _custom_anim_player: AnimationPlayer
var using_custom_rig: bool = false
var is_mixamo_rig: bool = false

var _bone_hips: int = -1
var _bone_spine: int = -1
var _bone_chest: int = -1
var _bone_lfoot: int = -1
var _bone_rfoot: int = -1
var _bone_ltoe: int = -1
var _bone_rtoe: int = -1

const BOARD_DECK_Y: float = 0.118


func setup(clip_paths: Dictionary) -> void:
	visual_root = Node3D.new()
	visual_root.name = "VisualRoot"
	add_child(visual_root)

	board_node = MeshInstance3D.new()
	board_node.name = "SurfboardMesh"
	_board_mat = StandardMaterial3D.new()
	_board_mat.albedo_color = Color(0.96, 0.95, 0.91)
	_board_mat.roughness = 0.22
	_board_mat.metallic = 0.04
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

	_try_load_custom_surfer(clip_paths)
	set_outfit(outfit_type)


func update_board_shape(board_type_id: int) -> void:
	if board_node == null:
		return
	var length_m := 1.98
	var width_m := 0.50
	var thickness_m := 0.068
	var nose_taper := 0.18
	var tail_taper := 0.56
	var col := Color(0.96, 0.95, 0.91)

	match board_type_id:
		1: # TWIN_FISH
			length_m = 1.78
			width_m = 0.58
			thickness_m = 0.076
			nose_taper = 0.34
			tail_taper = 0.74
			col = Color(0.18, 0.68, 0.66)
		2: # BIG_WAVE_GUN
			length_m = 2.55
			width_m = 0.47
			thickness_m = 0.078
			nose_taper = 0.14
			tail_taper = 0.32
			col = Color(0.92, 0.36, 0.14)

	board_node.mesh = _build_surfboard_mesh(length_m, width_m, thickness_m, nose_taper, tail_taper)
	if _board_mat != null:
		_board_mat.albedo_color = col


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
	active_air_trick: String
) -> void:
	# state_id matches SurferController.State enum:
	# 0=INTRO_BEACH, 1=PADDLE, 2=DROP_IN, 3=CARVE, 4=BARREL, 5=AIR, 6=WIPEOUT
	if state_id == 6:
		return
	if using_custom_rig and _custom_model_root != null:
		_update_custom_skeleton_rig(
			state_id, com_pos, com_crouch, duck_dive_active,
			holding_paddle, paddle_stamina, claim_active, active_air_trick
		)
		return
	if _pelvis_node == null:
		return

	var prone := (state_id == 0 or state_id == 1)
	if prone:
		_pelvis_node.position = Vector3(0.0, 0.22, 0.12)
		_torso_node.position = Vector3(0.0, 0.04, -0.34)
		_torso_node.rotation_degrees = Vector3(82.0, 0.0, 0.0)
		_head_node.position = Vector3(0.0, 0.20, -0.72)
		_solve_two_bone_leg(_front_thigh, _front_shin, Vector3(-0.11, 0.20, 0.16), Vector3(-0.12, 0.14, 0.88), Vector3(0.0, 1.0, 0.0))
		_solve_two_bone_leg(_back_thigh, _back_shin, Vector3(0.11, 0.20, 0.16), Vector3(0.12, 0.14, 0.88), Vector3(0.0, 1.0, 0.0))
		return

	var hip_y := lerpf(0.84, 0.44, com_crouch)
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
		lerpf(8.0, 32.0, com_crouch) + com_pos.x * 14.0 + extra_pitch,
		-32.0,
		-com_pos.y * 22.0
	)
	_head_node.position = Vector3(hip_x * 0.45, 0.72 - com_crouch * 0.14, -0.10 - com_crouch * 0.10)

	var front_hip := _pelvis_node.position + Vector3(-0.08, -0.04, -0.10)
	var back_hip := _pelvis_node.position + Vector3(0.08, -0.04, 0.12)
	var front_foot := Vector3(-0.04, 0.10, -0.34)
	var back_foot := Vector3(0.04, 0.10, 0.48)
	var knee_pole := Vector3(-0.55, 0.25, -0.65).normalized()

	_solve_two_bone_leg(_front_thigh, _front_shin, front_hip, front_foot, knee_pole)
	_solve_two_bone_leg(_back_thigh, _back_shin, back_hip, back_foot, knee_pole)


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


func _build_surfboard_mesh(length_m: float, width_m: float, thick_m: float, nose_taper: float, tail_taper: float) -> ArrayMesh:
	# Shaped surfboard silhouette with nose rocker, rail bevel, and thruster fin skeg.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var sections := 12
	var half_l := length_m * 0.5
	var rings_top: Array[Array] = []
	var rings_bot: Array[Array] = []

	for i in range(sections + 1):
		var t := float(i) / float(sections) # 0 = nose (-Z), 1 = tail (+Z)
		var z := lerpf(-half_l, half_l, t)
		# Planform outline width factor
		var w_fac := sin(pow(t, 0.78) * PI)
		w_fac = maxf(w_fac, lerpf(nose_taper * 0.18, tail_taper * 0.35, t))
		if i == 0:
			w_fac = 0.03
		elif i == sections:
			w_fac = tail_taper * 0.42
		var hw := width_m * 0.5 * w_fac
		# Nose/tail rocker curve
		var nose_rocker := pow(maxf(0.0, 1.0 - t * 2.4), 2.2) * 0.14
		var tail_rocker := pow(maxf(0.0, (t - 0.65) / 0.35), 2.0) * 0.045
		var y_base := nose_rocker + tail_rocker
		var th := thick_m * (0.45 + 0.55 * sin(t * PI))

		var top_ring := [
			Vector3(-hw, y_base, z),
			Vector3(-hw * 0.55, y_base + th * 0.78, z),
			Vector3(0.0, y_base + th, z),
			Vector3(hw * 0.55, y_base + th * 0.78, z),
			Vector3(hw, y_base, z),
		]
		var bot_ring := [
			Vector3(-hw, y_base, z),
			Vector3(0.0, y_base - th * 0.25, z),
			Vector3(hw, y_base, z),
		]
		rings_top.append(top_ring)
		rings_bot.append(bot_ring)

	for i in range(sections):
		for j in range(4):
			var a: Vector3 = rings_top[i][j]
			var b: Vector3 = rings_top[i + 1][j]
			var c: Vector3 = rings_top[i + 1][j + 1]
			var d: Vector3 = rings_top[i][j + 1]
			st.add_vertex(a)
			st.add_vertex(d)
			st.add_vertex(c)
			st.add_vertex(a)
			st.add_vertex(c)
			st.add_vertex(b)

		for j in range(2):
			var a: Vector3 = rings_bot[i][j]
			var b: Vector3 = rings_bot[i + 1][j]
			var c: Vector3 = rings_bot[i + 1][j + 1]
			var d: Vector3 = rings_bot[i][j + 1]
			st.add_vertex(a)
			st.add_vertex(c)
			st.add_vertex(d)
			st.add_vertex(a)
			st.add_vertex(b)
			st.add_vertex(c)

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
	_bone_chest = -1
	_bone_lfoot = -1
	_bone_rfoot = -1
	_bone_ltoe = -1
	_bone_rtoe = -1
	if _custom_skeleton == null:
		return
	for i in range(_custom_skeleton.get_bone_count()):
		var bn := _custom_skeleton.get_bone_name(i).to_lower()
		if _bone_hips == -1 and ("hips" in bn or "pelvis" in bn):
			_bone_hips = i
		elif _bone_spine == -1 and bn.ends_with("spine"):
			_bone_spine = i
		elif _bone_chest == -1 and ("spine2" in bn or "chest" in bn):
			_bone_chest = i
		elif _bone_lfoot == -1 and ("leftfoot" in bn or "foot_l" in bn or "l_foot" in bn):
			_bone_lfoot = i
		elif _bone_rfoot == -1 and ("rightfoot" in bn or "foot_r" in bn or "r_foot" in bn):
			_bone_rfoot = i
		elif _bone_ltoe == -1 and ("lefttoebase" in bn or "toe_l" in bn) and not ("end" in bn):
			_bone_ltoe = i
		elif _bone_rtoe == -1 and ("righttoebase" in bn or "toe_r" in bn) and not ("end" in bn):
			_bone_rtoe = i


func _apply_outfit_to_custom_model(root: Node, body_color: Color, accent_color: Color) -> void:
	if root is MeshInstance3D:
		var mi := root as MeshInstance3D
		var lname := mi.name.to_lower()
		var mat := StandardMaterial3D.new()
		mat.albedo_color = accent_color if ("joint" in lname) else body_color
		mat.roughness = 0.42 if ("joint" in lname) else 0.56
		mat.metallic = 0.08 if ("joint" in lname) else 0.02
		mi.material_override = mat
	for child in root.get_children():
		_apply_outfit_to_custom_model(child, body_color, accent_color)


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
	active_air_trick: String
) -> void:
	var base_yaw := 180.0 if is_mixamo_rig else 0.0
	var prone := (state_id == 0 or state_id == 1)

	if prone:
		var rot_deg := Vector3(0.0, base_yaw, 0.0)
		if duck_dive_active and _has_custom_anim("dawn_patrol/DuckDive"):
			_play_custom_anim("dawn_patrol/DuckDive", 1.4)
		elif _has_custom_anim("dawn_patrol/Paddle"):
			var stroke_speed := (1.45 if holding_paddle else 0.85) * lerpf(0.55, 1.05, paddle_stamina)
			_play_custom_anim("dawn_patrol/Paddle", stroke_speed)
		else:
			rot_deg = Vector3(-84.0 if is_mixamo_rig else 84.0, base_yaw, 0.0)
			_play_custom_anim("Paddle_Loop", 1.0)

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
		else:
			_custom_model_root.position = Vector3(0.0, BOARD_DECK_Y - 0.56, 0.24)
		return

	var stance_yaw := base_yaw - 34.0
	var pitch := lerpf(2.0, 14.0, com_crouch) + com_pos.x * 9.0
	var extra_roll := 0.0
	if active_air_trick == "METHOD_AIR":
		extra_roll = 18.0
	elif active_air_trick == "CHRIST_AIR":
		pitch = -10.0

	if state_id == 2:
		_play_custom_anim("dawn_patrol/PopUp", 1.35)
	elif state_id == 4:
		_play_custom_anim("dawn_patrol/Barrel", 1.0)
	elif state_id == 5:
		_play_custom_anim("dawn_patrol/Air", 1.1)
	elif claim_active and _has_custom_anim("dawn_patrol/Claim"):
		_play_custom_anim("dawn_patrol/Claim", 1.2)
	else:
		_play_custom_anim("Idle_Stance", 1.0)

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
	else:
		_custom_model_root.position = Vector3(com_pos.y * 0.12, BOARD_DECK_Y - 0.04, -com_pos.x * 0.16)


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
