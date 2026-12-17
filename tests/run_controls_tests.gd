extends SceneTree

## Headless tests for the on-screen action buttons, the overhand paddle stroke and the wave sampler.
## Run: godot --headless --script tests/run_controls_tests.gd

var _failures: Array[String] = []
var _ran: bool = false


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		_failures.append(msg)
		printerr("[FAIL] " + msg)
	else:
		print("[PASS] " + msg)


func _process(_delta: float) -> bool:
	if _ran:
		return true
	_ran = true
	print("=== Dawn Patrol Controls, Paddle & Wave Tests ===")
	_test_action_button()
	_test_crawl_path()
	_test_scene_buttons_and_stroke()
	_test_wave_sampler()
	_test_carving_and_tube_cam()
	_test_lean_tube_balance_and_menu()
	_test_flats_whitewash_popup_skin()
	_test_guided_first_wave()
	if _failures.is_empty():
		print("=== ALL TESTS PASSED ===")
		quit(0)
	else:
		printerr("=== %d TEST(S) FAILED ===" % _failures.size())
		quit(1)
	return true


func _test_action_button() -> void:
	var b := ActionButton.new()
	root.add_child(b)
	b.visible = true
	var taps := [0]
	var holds: Array[bool] = []
	b.tapped.connect(func() -> void: taps[0] += 1)
	b.held_changed.connect(func(h: bool) -> void: holds.append(h))
	b.simulate_tap()
	_assert(taps[0] == 1 and holds.is_empty(), "Quick tap fires once and never counts as a hold")
	b._press()
	b._process(0.30)
	_assert(holds == [true] and b.is_held(), "Holding past the delay starts a hold")
	b.visible = false
	_assert(holds == [true, false] and not b.is_held(), "Hiding the button mid-hold releases it (no stuck sprint)")
	var emu := InputEventMouseButton.new()
	emu.device = InputEvent.DEVICE_ID_EMULATION
	emu.button_index = MOUSE_BUTTON_LEFT
	emu.pressed = true
	emu.position = b._center()
	b.visible = true
	var before: int = taps[0]
	b._gui_input(emu)
	_assert(taps[0] == before, "Mouse events emulated from touch are ignored (no double strokes on Android)")
	b.queue_free()


func _test_crawl_path() -> void:
	# The hand must be in the water (below the shoulder) during the pull and above it on recovery.
	var pull := SurferRig.crawl_hand_offset(0.27, 1.0, 1.0)
	var rec := SurferRig.crawl_hand_offset(0.77, 1.0, 1.0)
	_assert(bool(pull["in_water"]) and (pull["offset"] as Vector3).y < -0.3, "Pull phase sweeps the hand deep under the board")
	_assert(not bool(rec["in_water"]) and (rec["offset"] as Vector3).y > 0.2 and (rec["pole"] as Vector3).y > 0.5,
		"Recovery is overhand: hand and elbow come up over the water")
	var entry := SurferRig.crawl_hand_offset(0.0, -1.0, 0.0)
	_assert((entry["offset"] as Vector3).z > 0.45, "Hand enters the water in front of the shoulder")
	var max_jump := 0.0
	var prev := (SurferRig.crawl_hand_offset(0.0, 1.0, 0.5)["offset"] as Vector3)
	for i in range(1, 201):
		var o := SurferRig.crawl_hand_offset(float(i) / 200.0, 1.0, 0.5)["offset"] as Vector3
		max_jump = maxf(max_jump, o.distance_to(prev))
		prev = o
	_assert(max_jump < 0.06, "Stroke path is smooth (no hand teleport between frames)")
	var reach := 0.0
	for i in range(100):
		reach = maxf(reach, (SurferRig.crawl_hand_offset(float(i) / 100.0, 1.0, 1.0)["offset"] as Vector3).length())
	_assert(reach <= 0.56 * 1.05, "Hand targets stay within arm's reach")


func _test_scene_buttons_and_stroke() -> void:
	var packed := load("res://scenes/main_greybox.tscn") as PackedScene
	var inst := packed.instantiate()
	root.add_child(inst)
	var surfer := inst.get_node("SurferController") as SurferController
	var hud := inst.get_node("TunerHUD") as TunerHUD
	var tc := inst.get_node("TouchLayer/TouchControls") as TouchControls
	surfer._enter_paddle(surfer.initial_paddle_lead_z)
	surfer._physics_process(1.0 / 60.0)
	hud._update_action_buttons()
	_assert(hud._paddle_btn.visible and hud._stand_up_btn.visible and hud._stand_up_btn.dimmed and not hud._stand_up_btn.flash, "PADDLE and (dimmed) STAND UP both show from the start of the paddle-in")

	var p0 := surfer.paddle_anim_phase
	surfer.paddle_stroke()
	for i in range(10):
		surfer._physics_process(1.0 / 60.0)
	var tap_adv := surfer.paddle_anim_phase - p0
	_assert(tap_adv > 0.45, "One tap plays a full arm stroke within ~0.17s (advanced %.2f cycles)" % tap_adv)

	var spd := surfer.speed_z
	hud._paddle_btn.simulate_tap()
	_assert(surfer.speed_z > spd or surfer.paddle_stamina < 1.0, "PADDLE button tap is a real paddle stroke")

	hud._paddle_btn._press()
	hud._paddle_btn._process(0.3)
	_assert(tc.paddle_button_held and surfer._is_holding_paddle(), "Holding the PADDLE button sprints")
	var p1 := surfer.paddle_anim_phase
	for i in range(30):
		surfer._physics_process(1.0 / 60.0)
	var sprint_rate := (surfer.paddle_anim_phase - p1) / 0.5
	_assert(sprint_rate >= 1.1, "Sprint arm turnover is quick (%.2f stroke cycles/s)" % sprint_rate)
	hud._paddle_btn._release()
	_assert(not tc.paddle_button_held, "Releasing the button stops sprinting")

	# Prone pose: hips rotated so the body lies along the board, head toward the nose.
	var rig := surfer.rig
	if rig.using_custom_rig and rig._custom_skeleton != null:
		var sk := rig._custom_skeleton
		var hips := rig._prone_bone("hips")
		var head := rig._prone_bone("head")
		var hp := sk.get_bone_global_pose(hips).origin
		var hd := sk.get_bone_global_pose(head).origin
		var along := hd - hp
		_assert(along.z > 0.35 and absf(along.y) < 0.35, "Surfer lies prone with the head toward the nose (dz=%.2f dy=%.2f)" % [along.z, along.y])

	surfer._set_state(SurferController.State.DROP_IN)
	surfer.drop_progress = 0.6
	hud._update_action_buttons()
	_assert(hud._stand_up_btn.visible and hud._stand_up_btn.ready_glow and not hud._paddle_btn.visible,
		"STAND UP button glows inside the pop-up window")
	surfer.drop_progress = 0.2
	hud._update_action_buttons()
	_assert(not hud._stand_up_btn.ready_glow and hud._stand_up_btn.hint == "WAIT...", "STAND UP says wait before the window")
	inst.queue_free()


func _test_wave_sampler() -> void:
	var ws := WaveSurface.new()
	root.add_child(ws)
	ws.set_swell_seed(2075689391)
	ws.elapsed_time = 10.0
	var bz := ws.get_break_z()
	var a := ws.sample(bz + 6.0, 0.5)
	var b := ws.sample(bz + 6.0, 0.5)
	_assert(a["position"] == b["position"] and a["normal"] == b["normal"], "Sampling is deterministic")
	_assert(is_equal_approx((a["normal"] as Vector3).length(), 1.0), "Surface normal is unit length")
	var prof := ws.get_section_profile(bz + 6.0)
	_assert(prof["name"] == a["section_name"] and prof["type"] == a["section_type"], "Section profile API matches sample()")
	# Board sits on the drawn water near the trough (shader seam fade): no chop at s=0.
	var t := ws.sample(bz + 6.0, 0.0)
	_assert(absf(float(t["chop_offset"])) < 0.0001, "No chop offset at the trough seam (matches the water shader)")
	ws.elapsed_time = 11.0
	_assert(ws.get_break_z() > bz, "Break-point cache refreshes when time moves on")
	var t0 := Time.get_ticks_usec()
	for i in range(5000):
		ws.sample(bz + float(i % 50), 0.1 + float(i % 80) / 100.0)
	var us := float(Time.get_ticks_usec() - t0) / 5000.0
	print("[INFO] wave sample cost %.2f us" % us)
	ws.queue_free()


const DT := 1.0 / 60.0


func _tick_all(wave: WaveSurface, surfer: SurferController, cam: SurfCamera) -> void:
	wave._physics_process(DT)
	surfer._physics_process(DT)
	cam._physics_process(DT)


func _get_to_carve(loop: GameLoop, wave: WaveSurface, surfer: SurferController, cam: SurfCamera, touch: TouchControls) -> bool:
	loop.apply_surf_spot("DAWN_REEF", false)
	loop.start_new_heat()
	(loop.get_node("HazardManager") as HazardManager).enabled = false
	for _i in range(25):
		_tick_all(wave, surfer, cam)
	surfer.skip_intro()
	for t_i in range(900):
		match surfer.state:
			SurferController.State.PADDLE:
				touch.steer_input = Vector2.ZERO
				if surfer.duck_dive_alert:
					surfer._on_swipe_down()
				if t_i % 28 == 0:
					surfer._on_paddle_stroke()
				touch.is_stalling = (surfer.tail_lift_ratio > 0.2 or surfer.paddle_eta_sec < 3.5) and surfer.paddle_stamina > 0.25
			SurferController.State.DROP_IN:
				touch.is_stalling = false
				touch.steer_input = Vector2(-signf(surfer.drop_balance) * 0.65, 0.0)
				if surfer.drop_progress >= 0.65:
					surfer.trigger_stand_up()
			SurferController.State.CARVE:
				return true
			SurferController.State.WIPEOUT:
				return false
		_tick_all(wave, surfer, cam)
	return surfer.state == SurferController.State.CARVE


func _test_carving_and_tube_cam() -> void:
	# Stick response: a small push already gives real steer.
	var tc0 := TouchControls.new()
	_assert(tc0.stick_radius <= 80.0, "Thumbstick throw is short (%.0f px) for quick, sensitive steering" % tc0.stick_radius)
	_assert(pow(0.3, tc0.stick_response_exponent) > 0.38, "30%% stick push gives >38%% steer (response curve)")
	tc0.free()

	var packed := load("res://scenes/main_greybox.tscn") as PackedScene
	var inst := packed.instantiate()
	root.add_child(inst)
	var loop := inst as GameLoop
	var wave := inst.get_node("WaveSurface") as WaveSurface
	var surfer := inst.get_node("SurferController") as SurferController
	var cam := inst.get_node("SurfCamera") as SurfCamera
	var touch := inst.get_node("TouchLayer/TouchControls") as TouchControls
	surfer.screen_relative_steering = false
	var ok := _get_to_carve(loop, wave, surfer, cam, touch)
	_assert(ok, "Scripted rider reaches CARVE")
	if not ok:
		inst.queue_free()
		return

	# Settle down the line.
	touch.steer_input = Vector2.ZERO
	for _i in range(30):
		_tick_all(wave, surfer, cam)

	# Screen-relative mapping returns a unit-bounded wave-axis vector.
	surfer.screen_relative_steering = true
	var smp := wave.sample(surfer.wave_z, surfer.wave_s)
	var m := surfer._map_steer_to_wave(Vector2(1.0, 0.0), smp)
	_assert(m.length() <= 1.001 and m.length() > 0.5, "Stick maps onto wave axes (|v|=%.2f)" % m.length())
	surfer.screen_relative_steering = false

	# Sharp turn: full stick up the face turns the board quickly.
	var h0 := surfer.carve_heading
	touch.steer_input = Vector2(0.0, 1.0)
	for _i in range(15):
		_tick_all(wave, surfer, cam)
	var turned := surfer.carve_heading - h0
	_assert(turned > 0.7, "Full stick snaps the board up the face fast (%.2f rad in 0.25s)" % turned)

	# Cutback: pull back toward the curl and come round.
	var got := {"id": ""}
	var cb := func(trick_id: String, _c: String, _p: int, _ch: int) -> void:
		if got["id"] == "":
			got["id"] = trick_id
	surfer.trick_system.maneuver_registered.connect(cb)
	surfer._turn_score_cooldown = 0.0
	touch.steer_input = Vector2(-1.0, 0.15)
	var max_h := 0.0
	for _i in range(70):
		_tick_all(wave, surfer, cam)
		max_h = maxf(max_h, absf(surfer.carve_heading))
		if OS.has_environment("CARVE_DEBUG") and _i % 5 == 0:
			print("  t=%d h=%.2f rate=%.2f spd=%.2f s=%.2f state=%s arc=%.2f" % [_i, surfer.carve_heading, surfer.carve_turn_rate_now, surfer.speed_z, surfer.wave_s, SurferController.State.keys()[surfer.state], surfer._turn_arc])
		if surfer.state != SurferController.State.CARVE:
			if OS.has_environment("CARVE_DEBUG"):
				print("  left carve at t=%d -> %s" % [_i, SurferController.State.keys()[surfer.state]])
			break
	touch.steer_input = Vector2(1.0, 0.0)
	for _i in range(40):
		_tick_all(wave, surfer, cam)
		if surfer.state != SurferController.State.CARVE:
			break
	touch.steer_input = Vector2.ZERO
	_assert(max_h > 2.0, "Pulling back swings the board toward the curl (max heading %.2f rad)" % max_h)
	_assert(String(got["id"]).contains("CUTBACK"), "A pulled-back carve scores as a cutback (got '%s')" % got["id"])

	_assert(cam.get_tube_cam_blend() < 0.05 or surfer.state == SurferController.State.BARREL,
		"Tube cam stays off outside the barrel")
	inst.queue_free()


func _setup_open_face(loop: GameLoop, wave: WaveSurface, surfer: SurferController, spot_id: String = "DAWN_REEF") -> void:
	loop.apply_surf_spot(spot_id, false)
	wave.set_wave_build(1.0)
	wave.reset_time()
	(loop.get_node("HazardManager") as HazardManager).enabled = false
	surfer.state = SurferController.State.CARVE
	surfer.trick_system.reset_wave()
	surfer.trick_system.w_stood_up = true
	surfer.wave_z = wave.get_break_z() + 10.0
	surfer.wave_s = 0.45
	surfer.speed_z = wave.peel_speed * 0.95
	surfer.s_vel = 0.0
	surfer.carve_heading = 0.0


## Stall into the barrel (lean back on the right thumb). Returns true once inside.
func _stall_into_barrel(wave: WaveSurface, surfer: SurferController, cam: SurfCamera, touch: TouchControls) -> bool:
	for _i in range(300):
		if surfer.state == SurferController.State.BARREL:
			return true
		if surfer.state != SurferController.State.CARVE:
			return false
		touch.is_stalling = false
		touch.lean_input = -1.0
		touch.steer_input = Vector2(0.0, 0.0)
		_tick_all(wave, surfer, cam)
	return surfer.state == SurferController.State.BARREL


func _test_lean_tube_balance_and_menu() -> void:
	var packed := load("res://scenes/main_greybox.tscn") as PackedScene
	var inst := packed.instantiate()
	root.add_child(inst)
	var loop := inst as GameLoop
	var wave := inst.get_node("WaveSurface") as WaveSurface
	var surfer := inst.get_node("SurferController") as SurferController
	var cam := inst.get_node("SurfCamera") as SurfCamera
	var touch := inst.get_node("TouchLayer/TouchControls") as TouchControls
	surfer.screen_relative_steering = false
	touch.steer_input = Vector2.ZERO

	# --- Right thumb lean: forward = faster, back = slower --------------------------------
	var speeds := {}
	for lean in [1.0, 0.0, -1.0]:
		_setup_open_face(loop, wave, surfer)
		touch.is_stalling = false
		touch.lean_input = lean
		for _i in range(90):
			_tick_all(wave, surfer, cam)
		speeds[lean] = surfer.speed_z
	touch.lean_input = 0.0
	_assert(touch.lean_mode, "Right thumb is in lean mode while riding")
	_assert(speeds[1.0] > speeds[0.0] + 0.4, "Leaning forward builds speed (%.1f vs %.1f m/s)" % [speeds[1.0], speeds[0.0]])
	_assert(speeds[-1.0] < speeds[0.0] - 1.0, "Leaning back slows / stalls (%.1f vs %.1f m/s)" % [speeds[-1.0], speeds[0.0]])

	# Touch input: a slow vertical drag on the right half sets lean, not a trick swipe.
	var tc := TouchControls.new()
	tc.lean_mode = true
	tc._right_touch_id = 0
	tc._right_origin = Vector2(1000, 400)
	tc._right_current = Vector2(1000, 400 - tc.lean_radius)
	tc._update_lean_from_drag()
	var up_lean := tc.lean_input
	tc._right_current = Vector2(1000, 400 + tc.lean_radius * 0.5)
	tc._update_lean_from_drag()
	_assert(up_lean > 0.95 and tc.lean_input < -0.4, "Right-thumb drag maps up = forward (%.2f), down = back (%.2f)" % [up_lean, tc.lean_input])
	tc.free()

	# --- Tube: camera locked behind on the tube centre line -------------------------------
	_setup_open_face(loop, wave, surfer)
	var in_tube := _stall_into_barrel(wave, surfer, cam, touch)
	_assert(in_tube, "Leaning back stalls the rider into the barrel")
	if in_tube:
		touch.lean_input = 0.0
		var expect := cam.get_tube_center(surfer.wave_z - cam.tube_cam_back_z)
		var s_before := surfer.wave_s
		surfer.wave_s = clampf(s_before + 0.12, 0.14, 0.72)
		var expect_moved := cam.get_tube_center(surfer.wave_z - cam.tube_cam_back_z)
		surfer.wave_s = s_before
		_assert(expect.distance_to(expect_moved) < 0.001, "Tube cam target ignores where the rider sits on the wall (locked to tube centre)")
		for _i in range(40):
			touch.steer_input = Vector2(0.0, clampf(-surfer.tube_balance * 1.6 - surfer.tube_balance_vel * 0.5, -1.0, 1.0))
			_tick_all(wave, surfer, cam)
		if surfer.state == SurferController.State.BARREL:
			var dz := surfer.global_position.z - cam.global_position.z
			_assert(dz > 1.5, "Tube cam sits behind the rider (%.1f m back)" % dz)
			var center_now := cam.get_tube_center(surfer.wave_z - cam.tube_cam_back_z)
			_assert(cam.global_position.distance_to(center_now) < 1.2, "Tube cam is on the tube centre line (%.2f m off)" % cam.global_position.distance_to(center_now))

	# --- Tube balance: hands-off loses it; balancing survives; it gets harder ------------
	var hands_off_reason := [""]
	var cb := func(r: String) -> void: hands_off_reason[0] = r
	surfer.wipeout_occurred.connect(cb)
	_setup_open_face(loop, wave, surfer)
	var ok := _stall_into_barrel(wave, surfer, cam, touch)
	var survived_hands_off := 0
	if ok:
		touch.lean_input = 0.0
		touch.steer_input = Vector2.ZERO
		for _i in range(600):
			if surfer.state != SurferController.State.BARREL:
				break
			survived_hands_off += 1
			_tick_all(wave, surfer, cam)
	_assert(ok and hands_off_reason[0] != "" and survived_hands_off < 600,
		"Ignoring the balance needle gets you bucked (%s after %.1fs)" % [hands_off_reason[0], survived_hands_off / 60.0])

	_setup_open_face(loop, wave, surfer)
	ok = _stall_into_barrel(wave, surfer, cam, touch)
	var balanced_ticks := 0
	var diff_early := 0.0
	var diff_late := 0.0
	var trace_a: Array[float] = []
	if ok:
		touch.lean_input = -0.2
		for i in range(240):
			if surfer.state != SurferController.State.BARREL:
				break
			touch.steer_input = Vector2(0.0, clampf(-surfer.tube_balance * 1.6 - surfer.tube_balance_vel * 0.5, -1.0, 1.0))
			_tick_all(wave, surfer, cam)
			balanced_ticks += 1
			trace_a.append(surfer.tube_balance)
			if i == 30:
				diff_early = surfer.tube_balance_difficulty
			diff_late = surfer.tube_balance_difficulty
	touch.lean_input = 0.0
	_assert(balanced_ticks > survived_hands_off + 30, "Countering the needle keeps you in much longer (%.1fs vs %.1fs)" % [balanced_ticks / 60.0, survived_hands_off / 60.0])
	_assert(diff_late > diff_early + 0.2, "Tube gets harder the longer you stay (%.2f -> %.2f)" % [diff_early, diff_late])

	# Determinism: same swell, same inputs -> identical balance trace (ghost-safe, no randf).
	_setup_open_face(loop, wave, surfer)
	ok = _stall_into_barrel(wave, surfer, cam, touch)
	var same := ok
	if ok:
		touch.lean_input = -0.2
		for i in range(mini(120, trace_a.size())):
			if surfer.state != SurferController.State.BARREL:
				same = false
				break
			touch.steer_input = Vector2(0.0, clampf(-surfer.tube_balance * 1.6 - surfer.tube_balance_vel * 0.5, -1.0, 1.0))
			_tick_all(wave, surfer, cam)
			if absf(surfer.tube_balance - trace_a[i]) > 1e-5:
				same = false
				break
	touch.lean_input = 0.0
	_assert(same, "Tube balance is deterministic for the same swell and inputs")
	surfer.wipeout_occurred.disconnect(cb)

	# --- Start menu ------------------------------------------------------------------
	loop.show_start_menu()
	_assert(loop.in_start_menu and loop.start_menu != null and loop.start_menu.visible and paused, "Start menu opens and pauses gameplay")
	loop.start_menu.surf_pressed.emit("EMERALD_POINT")
	_assert(not loop.in_start_menu and not loop.start_menu.visible and not paused, "PADDLE OUT closes the menu and resumes")
	_assert(loop.current_spot.spot_id == "EMERALD_POINT", "Picked break is loaded (%s)" % loop.current_spot.spot_id)
	inst.queue_free()


func _test_flats_whitewash_popup_skin() -> void:
	var packed := load("res://scenes/main_greybox.tscn") as PackedScene
	var inst := packed.instantiate()
	root.add_child(inst)
	var loop := inst as GameLoop
	var wave := inst.get_node("WaveSurface") as WaveSurface
	var surfer := inst.get_node("SurferController") as SurferController
	var cam := inst.get_node("SurfCamera") as SurfCamera
	var touch := inst.get_node("TouchLayer/TouchControls") as TouchControls
	var hud := inst.get_node("TunerHUD") as TunerHUD
	surfer.screen_relative_steering = false
	touch.lean_input = 0.0

	# --- Flats geometry: continuous with the trough, flat-ish, normal up -------------------
	var z0 := wave.get_break_z() + 15.0
	var trough := wave.sample(z0, 0.0)["position"] as Vector3
	var just_in := wave.sample(z0, -0.01)["position"] as Vector3
	var flats := wave.sample(z0, -2.0)
	_assert(trough.distance_to(just_in) < 0.3, "Flats join the trough without a step (%.2f m)" % trough.distance_to(just_in))
	_assert((flats["position"] as Vector3).x > trough.x + 15.0 and absf((flats["position"] as Vector3).y) < 0.5, "s = -2 is ~20 m inshore on flat water")
	_assert((flats["normal"] as Vector3).y > 0.9 and float(flats["steepness"]) < 0.1, "Flats are flat (normal up)")

	# --- Ride down onto the flats: speed bleeds off, then a clean finish ------------------
	_setup_open_face(loop, wave, surfer, "EMERALD_POINT")
	surfer.wave_z = wave.get_break_z() + 24.0
	surfer.wave_s = 0.05
	var finished := [""]
	var cb_fin := func(_score: float, _band: String, _j: Array, _tot: float) -> void: finished[0] = "scored"
	surfer.wave_scored.connect(cb_fin)
	var wiped := [""]
	var cb_wipe := func(r: String) -> void: wiped[0] = r
	surfer.wipeout_occurred.connect(cb_wipe)
	var reached_flats := false
	var speed_on_entry := 0.0
	var min_s := 1.0
	var ticks := 0
	for _i in range(900):
		ticks += 1
		# Angle in toward the beach but keep running down the line (stay ahead of the whitewash).
		touch.steer_input = Vector2(1.0, -0.55)
		_tick_all(wave, surfer, cam)
		if surfer.on_flats and not reached_flats:
			reached_flats = true
			speed_on_entry = surfer.speed_z
		min_s = minf(min_s, surfer.wave_s)
		if surfer.state != SurferController.State.CARVE:
			break
	touch.steer_input = Vector2.ZERO
	_assert(reached_flats, "Rider can carve off the bottom onto the inside flats (min s %.2f)" % min_s)
	_assert(finished[0] == "scored" and wiped[0] == "" and surfer.state == SurferController.State.PADDLE,
		"Flats ride ends cleanly: wave scored, no wipeout, back to paddling (%s, wipe '%s', %.1fs)" % [SurferController.State.keys()[surfer.state], wiped[0], ticks / 60.0])
	_assert(speed_on_entry > surfer.flats_finish_speed + 2.0, "Entered the flats with speed (%.1f m/s) and it bled off" % speed_on_entry)
	surfer.wave_scored.disconnect(cb_fin)

	# --- Whitewash: fall behind the curl and it gets you --------------------------------
	_assert(wave.get_whitewash_intensity(wave.get_break_z() + 3.0, 0.2) == 0.0, "No whitewash ahead of the curl")
	_assert(wave.get_whitewash_intensity(wave.get_break_z() - 3.0, 0.2) > 0.3, "Whitewash builds behind the curl")
	_assert(wave.get_whitewash_intensity(wave.get_break_z() - 3.0, -3.0) < 0.05, "Whitewash has no power far across the flats")
	_setup_open_face(loop, wave, surfer)
	surfer.wave_z = wave.get_break_z() + 1.0
	surfer.wave_s = 0.10
	surfer.speed_z = wave.peel_speed * 0.55
	wiped[0] = ""
	var max_ww := 0.0
	for _i in range(400):
		touch.lean_input = -1.0
		touch.steer_input = Vector2.ZERO
		_tick_all(wave, surfer, cam)
		max_ww = maxf(max_ww, surfer.whitewash_now)
		if surfer.state != SurferController.State.CARVE:
			break
	touch.lean_input = 0.0
	_assert(wiped[0] == "WHITEWASHED", "Stalling behind the curl gets you WHITEWASHED (got '%s', max %.2f)" % [wiped[0], max_ww])
	surfer.wipeout_occurred.disconnect(cb_wipe)

	# --- STAND UP flashes only in the optimal window ------------------------------------
	surfer._enter_paddle(surfer.initial_paddle_lead_z)
	surfer._set_state(SurferController.State.DROP_IN)
	surfer.drop_progress = 0.2
	hud._update_action_buttons()
	var early_flash := hud._stand_up_btn.flash
	surfer.drop_progress = (surfer.popup_sweet_from + surfer.popup_sweet_to) * 0.5
	hud._update_action_buttons()
	_assert(not early_flash and hud._stand_up_btn.flash and hud._stand_up_btn.visible and not hud._stand_up_btn.dimmed,
		"STAND UP flashes in the optimal pop-up window, not before")

	# --- Skin: blond hair + tan skin + outfit clothes -------------------------------------
	var hair := surfer.find_children("BlondHair", "Node3D", true, false)
	_assert(hair.size() == 1 and hair[0].get_child_count() >= 10, "Rider has shaggy blond hair")
	var body: MeshInstance3D = null
	for n in surfer.find_children("Beta_Surface", "MeshInstance3D", true, false):
		body = n
	if body != null:
		var cols: PackedColorArray = body.mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
		var verts: PackedVector3Array = body.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		var hair_c := 0
		var skin_c := 0
		for i in range(verts.size()):
			if _col_close(cols[i], SurferRig.HAIR_BLOND) or _col_close(cols[i], SurferRig.HAIR_BLOND_LIGHT):
				hair_c += 1
			elif _col_close(cols[i], SurferRig.SKIN_TAN):
				skin_c += 1
		_assert(hair_c > 200 and skin_c > verts.size() / 4, "Body mesh is painted: blond scalp (%d) and tan skin (%d)" % [hair_c, skin_c])
	else:
		_assert(false, "Found the rider body mesh")
	inst.queue_free()


## One tick of everything the guided wave depends on, including the heat clock and the guide.
func _tick_guided(loop: GameLoop, wave: WaveSurface, surfer: SurferController, cam: SurfCamera) -> void:
	_tick_all(wave, surfer, cam)
	loop._physics_process(DT)
	loop.guided_wave.tick(DT)


func _test_guided_first_wave() -> void:
	var packed := load("res://scenes/main_greybox.tscn") as PackedScene
	var inst := packed.instantiate()
	root.add_child(inst)
	var loop := inst as GameLoop
	var wave := inst.get_node("WaveSurface") as WaveSurface
	var surfer := inst.get_node("SurferController") as SurferController
	var cam := inst.get_node("SurfCamera") as SurfCamera
	var touch := inst.get_node("TouchLayer/TouchControls") as TouchControls
	surfer.screen_relative_steering = false
	touch.lean_input = 0.0
	touch.steer_input = Vector2.ZERO
	var prog := loop.progression
	var saved_done := prog.guided_wave_done

	# --- First launch (no save) opens the guided wave, not the menu ----------------------
	prog.guided_wave_done = false
	loop.open_first_screen()
	(loop.get_node("HazardManager") as HazardManager).enabled = false
	var g := loop.guided_wave
	_assert(g != null and g.active and not loop.in_start_menu and g.step == GuidedWave.Step.PADDLE,
		"First launch (no save) starts the guided wave at step 1 (PADDLE), not the title screen")
	_assert(loop.current_spot.spot_id == "DAWN_REEF", "Guided wave runs at Dawn Reef")
	_assert(not (loop.tuner_hud._prompt_label as Label).visible, "Only the guide's prompt shows (rider prompt line hidden)")

	var order: Array[int] = []
	g.step_changed.connect(func(st: int) -> void: order.append(st))
	var fin := {"n": 0, "skipped": true}
	g.finished.connect(func(sk: bool) -> void:
		fin["n"] += 1
		fin["skipped"] = sk
	)

	# --- Step 1: nothing advances until the rider paddles into the wave -----------------
	for _i in range(25):
		_tick_guided(loop, wave, surfer, cam)
	surfer.skip_intro()
	for _i in range(240):
		_tick_guided(loop, wave, surfer, cam)
	_assert(g.step == GuidedWave.Step.PADDLE and surfer.state == SurferController.State.PADDLE,
		"Without paddling the guide stays on PADDLE (state %s)" % SurferController.State.keys()[surfer.state])
	_assert(loop.time_remaining == loop.heat_duration_sec, "Heat clock is held while the guide runs (%.1fs left)" % loop.time_remaining)

	# Scripted rider: paddle in, pop up in the window.
	var popped := false
	for t_i in range(1200):
		match surfer.state:
			SurferController.State.PADDLE:
				if surfer.duck_dive_alert:
					surfer._on_swipe_down()
				if t_i % 28 == 0:
					surfer._on_paddle_stroke()
				touch.is_stalling = (surfer.tail_lift_ratio > 0.2 or surfer.paddle_eta_sec < 3.5) and surfer.paddle_stamina > 0.25
			SurferController.State.DROP_IN:
				touch.is_stalling = false
				touch.steer_input = Vector2(-signf(surfer.drop_balance) * 0.65, 0.0)
				if g.step == GuidedWave.Step.POP_UP and surfer.is_optimal_stand_up_time():
					surfer.trigger_stand_up()
		_tick_guided(loop, wave, surfer, cam)
		if surfer.state == SurferController.State.CARVE:
			popped = true
			break
	touch.is_stalling = false
	touch.steer_input = Vector2.ZERO
	_assert(popped and order.slice(0, 2) == [GuidedWave.Step.POP_UP, GuidedWave.Step.CARVE],
		"Paddling in completes PADDLE, standing up completes POP UP (steps %s)" % str(order))

	# --- Step 3: riding straight does not count as a carve ------------------------------
	for _i in range(20):
		_tick_guided(loop, wave, surfer, cam)
	_assert(g.step == GuidedWave.Step.CARVE, "Riding straight does not complete CARVE")
	var carve_ticks := 0
	touch.steer_input = Vector2(0.0, 1.0)
	for _i in range(120):
		_tick_guided(loop, wave, surfer, cam)
		carve_ticks += 1
		if g.carve_went_up:
			break
	_assert(g.carve_went_up and g.step == GuidedWave.Step.CARVE, "Going up the face is only half the carve")
	touch.steer_input = Vector2(0.0, -1.0)
	for _i in range(120):
		_tick_guided(loop, wave, surfer, cam)
		carve_ticks += 1
		if g.step != GuidedWave.Step.CARVE:
			break
	touch.steer_input = Vector2.ZERO
	_assert(g.step == GuidedWave.Step.STALL, "Up the face then back down completes CARVE in %.2fs (state %s)" % [carve_ticks * DT, SurferController.State.keys()[surfer.state]])

	# --- Step 4: lean back and hold -----------------------------------------------------
	for _i in range(20):
		_tick_guided(loop, wave, surfer, cam)
	_assert(g.step == GuidedWave.Step.STALL, "Riding without leaning back does not complete STALL")
	var stall_ticks := 0
	touch.lean_input = -1.0
	for _i in range(180):
		_tick_guided(loop, wave, surfer, cam)
		stall_ticks += 1
		if g.step == GuidedWave.Step.DONE:
			break
	touch.lean_input = 0.0
	_assert(g.step == GuidedWave.Step.DONE, "Leaning back completes STALL in %.2fs" % (stall_ticks * DT))
	_assert(order == [GuidedWave.Step.POP_UP, GuidedWave.Step.CARVE, GuidedWave.Step.STALL, GuidedWave.Step.DONE],
		"Steps run strictly in order: paddle, pop-up, carve, stall (%s)" % str(order))

	# --- Finish: saved, never shown again, heat clock starts ----------------------------
	for _i in range(int(g.done_card_sec / DT) + 5):
		_tick_guided(loop, wave, surfer, cam)
	_assert(fin["n"] == 1 and not fin["skipped"] and not g.active, "Guide finishes once after the done card")
	_assert(prog.guided_wave_done and not prog.needs_guided_wave(), "Finishing is saved in progression")
	_assert((loop.tuner_hud._prompt_label as Label).visible, "Rider prompts come back after the guide")
	for _i in range(60):
		_tick_guided(loop, wave, surfer, cam)
	_assert(loop.time_remaining < loop.heat_duration_sec - 0.9, "The 90s heat clock runs once the guide is done (%.1fs left)" % loop.time_remaining)
	loop.open_first_screen()
	_assert(loop.in_start_menu and not g.active, "Next launch opens the title screen, not the guide")

	# --- HOW TO RIDE replays it; SKIP ends it ---------------------------------------------
	var btn := loop.start_menu.find_child("GuidedWaveButton", true, false) as Button
	_assert(btn != null, "HOW TO RIDE has a PLAY THE GUIDED WAVE button")
	if btn != null:
		btn.pressed.emit()
	_assert(g.active and g.step == GuidedWave.Step.PADDLE and not loop.in_start_menu and not loop.is_paused(),
		"PLAY THE GUIDED WAVE replays the guide from step 1")
	g.skip()
	_assert(fin["n"] == 2 and fin["skipped"] and not g.active and prog.guided_wave_done, "SKIP ends the guide and counts as done")

	# --- Saves from before the guide existed count as done ----------------------------------
	var had_file := FileAccess.file_exists(Progression.SAVE_PATH)
	var backup := FileAccess.get_file_as_string(Progression.SAVE_PATH) if had_file else ""
	SocialClient._write_json_atomic(Progression.SAVE_PATH, {"version": 1, "xp": 300, "level": 2})
	var p2 := Progression.new()
	p2.load_state()
	_assert(not p2.needs_guided_wave(), "Existing players (old save, no guide flag) are not forced through the guide")
	p2.guided_wave_done = false
	p2.save_state()
	var p3 := Progression.new()
	p3.load_state()
	_assert(p3.needs_guided_wave(), "An unfinished guide is saved and offered again next launch")
	p2.free()
	p3.free()
	if had_file:
		var f := FileAccess.open(Progression.SAVE_PATH, FileAccess.WRITE)
		f.store_string(backup)
		f.close()
	else:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(Progression.SAVE_PATH))
	prog.guided_wave_done = saved_done
	inst.queue_free()


func _col_close(a: Color, b: Color) -> bool:
	return absf(a.r - b.r) < 0.02 and absf(a.g - b.g) < 0.02 and absf(a.b - b.b) < 0.02
