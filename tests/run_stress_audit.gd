extends SceneTree

## Adversarial Stress Test & Geometry/UX Audit for Dawn Patrol
## Actively tries to break tricks, mesh normals/winding, paddle tapping, ghosts, hazards, and HUD bounds.

var _ran: bool = false
const DT: float = 1.0 / 60.0


func _process(_delta: float) -> bool:
	if _ran:
		return true
	_ran = true
	print("========================================================")
	print("   DAWN PATROL — ADVERSARIAL STRESS & BUG AUDIT")
	print("========================================================")
	_run_stress_tests()
	quit(0)
	return true


func _avg_mesh_normal_y(mesh: Mesh) -> float:
	if mesh == null or mesh.get_surface_count() == 0:
		return 0.0
	var arr := mesh.surface_get_arrays(0)
	var nrms: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	if nrms.is_empty():
		return 0.0
	var sum_y := 0.0
	for n in nrms:
		sum_y += n.y
	return sum_y / float(nrms.size())


func _run_stress_tests() -> void:
	var packed := load("res://scenes/main_greybox.tscn") as PackedScene
	var inst := packed.instantiate()
	root.add_child(inst)

	var loop := inst as GameLoop
	var wave := inst.get_node("WaveSurface") as WaveSurface
	var coast := inst.get_node("CoastalBackdrop") as CoastalBackdrop
	var surfer := inst.get_node("SurferController") as SurferController
	var touch := inst.get_node("TouchLayer/TouchControls") as TouchControls
	var hazards := inst.get_node("HazardManager") as HazardManager
	var ghost := inst.get_node("GhostRecorder") as GhostRecorder
	var hud := inst.get_node("TunerHUD") as TunerHUD
	var shud := inst.get_node("SocialHUD") as SocialHUD

	# 1. Mesh Winding & Normal Orientation Audit (catch inverted/invisible meshes!)
	print("\n--- 1. MESH WINDING & NORMAL ORIENTATION ---")
	var beach := coast.get_node_or_null("GoldenBeach") as MeshInstance3D
	var ridge := coast.get_node_or_null("CoastalHeadlands") as MeshInstance3D
	print("  GoldenBeach avg normal.y      = %.3f (MUST be > 0, else backface culled!)" % _avg_mesh_normal_y(beach.mesh))
	print("  CoastalHeadlands avg normal.y = %.3f (MUST be > 0, else backface culled!)" % _avg_mesh_normal_y(ridge.mesh))
	print("  SurfboardMesh avg normal.y    = %.3f (top+bottom mixed; checking top verts)" % _avg_mesh_normal_y(surfer.rig.board_node.mesh))

	# Check surfboard top deck normals specifically (first half of triangles)
	var sb_arr := surfer.rig.board_node.mesh.surface_get_arrays(0)
	var sb_v: PackedVector3Array = sb_arr[Mesh.ARRAY_VERTEX]
	var sb_n: PackedVector3Array = sb_arr[Mesh.ARRAY_NORMAL]
	var top_ny := 0.0
	var top_cnt := 0
	for i in range(sb_v.size()):
		if sb_v[i].y > 0.03:
			top_ny += sb_n[i].y
			top_cnt += 1
	print("  Surfboard top-deck avg normal.y = %.3f (MUST be > 0)" % (top_ny / maxf(1.0, float(top_cnt))))

	# 2. Every Air & Special Trick Landing Audit
	print("\n--- 2. ALL AIR & SPECIAL TRICKS LANDING AUDIT ---")
	loop.apply_surf_spot("DAWN_REEF", false)
	wave.set_wave_build(1.0)
	hazards.enabled = false
	var air_tests := [
		["INDY_GRAB", Vector2.DOWN, false],
		["TAIL_GRAB", Vector2.UP, false],
		["STALEFISH", Vector2(-0.707, -0.707), false],
		["METHOD_AIR", Vector2(0.707, -0.707), false],
		["AIR_REVERSE", Vector2.RIGHT, false],
		["ALLEY_OOP", Vector2.LEFT, false],
		["POP_SHUVIT", Vector2(-0.707, 0.707), false],
		["BIG_SPIN", Vector2(0.707, 0.707), false],
		["CHRIST_AIR", Vector2.ZERO, true],
		["BENIHANA", Vector2(-1.0, 0.0), true],
	]
	for spec in air_tests:
		var tname: String = spec[0]
		var sdir: Vector2 = spec[1]
		var is_special: bool = spec[2]
		wave.reset_time()
		surfer.state = SurferController.State.CARVE
		surfer.trick_system.reset_wave()
		surfer.trick_system.w_stood_up = true
		if is_special:
			surfer.trick_system.special_meter = 1.0
			surfer.trick_system.activate_special()
		surfer.wave_z = wave.get_break_z() + 10.0
		surfer.wave_s = 0.76
		surfer.speed_z = 16.5
		surfer.s_vel = 0.45
		surfer.bottom_turn_charge = 0.9
		var samp := wave.sample(surfer.wave_z, surfer.wave_s)
		surfer._launch_air(samp)

		var wipe_box: Array[String] = [""]
		var landed_box: Array[String] = [""]
		var cb_w := func(r: String): wipe_box[0] = r
		var cb_t := func(l: String, p: int, _f: float): landed_box[0] = "%s(%d)" % [l, p]
		surfer.wipeout_occurred.connect(cb_w)
		surfer.trick_landed.connect(cb_t)
		touch.steer_input = Vector2.ZERO
		touch.is_stalling = false

		for i in range(180):
			if i == 8:
				if is_special:
					touch.steer_input = sdir
					surfer.trigger_special_action()
					touch.steer_input = Vector2.ZERO
				else:
					touch._emit_swipe(sdir)
			wave._physics_process(DT)
			surfer._physics_process(DT)
			if surfer.state != SurferController.State.AIR:
				break
		surfer.wipeout_occurred.disconnect(cb_w)
		surfer.trick_landed.disconnect(cb_t)
		print("  %-12s -> end=%-7s | landed=%-26s | wipeout=%s" % [
			tname, SurferController.State.keys()[surfer.state], landed_box[0], wipe_box[0]
		])

	# 3. Frantic Rapid Paddle Tapping Stress Test (3 spots)
	print("\n--- 3. FRANTIC RAPID PADDLE TAPPING TEST (3 SPOTS) ---")
	for spot_id in ["DAWN_REEF", "EMERALD_POINT", "SUNSET_SLAB"]:
		loop.apply_surf_spot(spot_id, false)
		loop.start_new_heat()
		hazards.enabled = false
		for _i in range(25):
			wave._physics_process(DT)
			surfer._physics_process(DT)
		surfer.skip_intro()
		var caught := false
		var ticks := 0
		for t_i in range(600): # 10s max
			ticks += 1
			if surfer.state == SurferController.State.PADDLE:
				# Frantic tapping every 10 frames (6 taps/sec!)
				if t_i % 10 == 0:
					surfer._on_paddle_stroke()
			elif surfer.state == SurferController.State.DROP_IN:
				touch.steer_input = Vector2(-signf(surfer.drop_balance) * 0.7, 0.0)
				if surfer.drop_progress >= 0.65:
					surfer.trigger_stand_up()
			elif surfer.state == SurferController.State.CARVE:
				caught = true
				break
			elif surfer.state == SurferController.State.WIPEOUT:
				break
			wave._physics_process(DT)
			surfer._physics_process(DT)
		print("  Frantic tap %-13s -> caught=%-5s | time=%.2fs | end=%s" % [
			spot_id, str(caught), float(ticks) * DT, SurferController.State.keys()[surfer.state]
		])

	# 4. Face Trick Spam Check (5 rapid swipes in 0.5s)
	print("\n--- 4. FACE TRICK SPAM CHECK ---")
	loop.apply_surf_spot("DAWN_REEF", false)
	wave.set_wave_build(1.0)
	wave.reset_time()
	surfer.state = SurferController.State.CARVE
	surfer.trick_system.reset_wave()
	surfer.trick_system.w_stood_up = true
	surfer.wave_z = wave.get_break_z() + 12.0
	surfer.wave_s = 0.60
	var count_box := [0]
	var cb_spam := func(_l: String, _p: int, _f: float): count_box[0] += 1
	surfer.trick_landed.connect(cb_spam)
	for i in range(30): # 0.5s
		if i % 6 == 0:
			touch._emit_swipe(Vector2.LEFT)
		wave._physics_process(DT)
		surfer._physics_process(DT)
	surfer.trick_landed.disconnect(cb_spam)
	print("  5 rapid face swipes in 0.5s -> tricks_fired=%d (ideal: 1-2 with cooldown)" % count_box[0])

	# 5. Ghost Replay Roundtrip & Seed Mismatch Safety
	print("\n--- 5. GHOST REPLAY ROUNDTRIP & SEED SAFETY ---")
	ghost.start_recording()
	for _i in range(90): # 1.5s
		wave._physics_process(DT)
		surfer._physics_process(DT)
		ghost._physics_process(DT)
	var b64 := ghost.stop_recording(4200)
	var ok_play := ghost.start_playback_from_base64(b64)
	print("  Ghost 1.5s payload=%d chars | playback_ok=%s | active_frames=%d" % [
		b64.length(), str(ok_play), ghost._play_frames.size()
	])
	# Check if GhostRecorder rejects mismatched swell_seed when switching spots
	var decoded := ghost._decode_frames(Marshalls.base64_to_raw(b64))
	print("  Ghost recorded seed=%d | current wave seed=%d" % [int(decoded.get("seed", -1)), wave.swell_seed])

	# 6. Hazard Direct Hit + Close Call Dodge Verification
	print("\n--- 6. HAZARD COLLISION & CLOSE-CALL DODGE ---")
	loop.apply_surf_spot("DAWN_REEF", false)
	wave.set_wave_build(1.0)
	wave.reset_time()
	hazards.enabled = true
	hazards.reset_hazards()
	surfer.state = SurferController.State.CARVE
	surfer.trick_system.reset_wave()
	surfer.trick_system.w_stood_up = true
	surfer.wave_z = 120.0
	surfer.wave_s = 0.45
	hazards._physics_process(DT)
	var hlist := hazards.get_active_hazard_positions()
	if hlist.size() >= 2:
		var h0 := hlist[0]
		var hp0: Vector3 = h0["position"]
		# Close call dodge: pass +1.0m past Z, 1.8m laterally away
		var pre_pts := surfer.total_score
		surfer.global_position = hp0 + Vector3(2.0, 0.0, 1.0)
		hazards._physics_process(DT)
		print("  Close-call dodge -> pts_gained=%d (expected > 0)" % (surfer.total_score - pre_pts))

		var h1 := hlist[1]
		var hp1: Vector3 = h1["position"]
		var hit_box: Array[String] = [""]
		var cb_h := func(r: String): hit_box[0] = r
		surfer.wipeout_occurred.connect(cb_h)
		surfer.global_position = hp1
		hazards._physics_process(DT)
		surfer.wipeout_occurred.disconnect(cb_h)
		print("  Direct hazard hit -> state=%s | reason=%s" % [SurferController.State.keys()[surfer.state], hit_box[0]])

	# 7. HUD Overlap Check at 1280x720
	print("\n--- 7. HUD LAYOUT OVERLAP CHECK (1280x720) ---")
	var hud_root := hud.get_child(0) as Control
	var shud_root := shud.get_child(0) as Control
	var bottom_gauge_rect := Rect2()
	var social_bar_rect := Rect2()
	for c in hud_root.get_children():
		if c is VBoxContainer and c.anchor_top > 0.5:
			bottom_gauge_rect = c.get_global_rect()
	for c in shud_root.get_children():
		if c is HBoxContainer:
			social_bar_rect = c.get_global_rect()
	print("  TunerHUD bottom_box rect = %s" % str(bottom_gauge_rect))
	print("  SocialHUD bottom bar rect = %s" % str(social_bar_rect))
	print("  Rects overlap? %s" % str(bottom_gauge_rect.intersects(social_bar_rect)))

	inst.free()
