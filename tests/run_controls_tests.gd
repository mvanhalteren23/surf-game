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
	_test_standup_anytime_and_balance_bar()
	_test_power_zone_and_tube_entry()
	_test_sticky_lean_stick()
	_test_slow_motion_and_forgiving_airs()
	_test_fewer_obstacles()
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
	_assert(hud._paddle_btn.visible and hud._stand_up_btn.visible and not hud._stand_up_btn.dimmed and not hud._stand_up_btn.flash, "PADDLE and STAND UP both show from the start of the paddle-in")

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
	# Clear leftovers from the previous ride so runs are comparable.
	surfer.carve_turn_rate_now = 0.0
	surfer._com_pos = Vector2.ZERO
	surfer._com_vel = Vector2.ZERO
	surfer.fin_slip_deg = 0.0
	surfer._reset_turn_tracking()
	surfer._reset_tube_balance()


## Lean to hold the pocket once inside: forward when the curl is catching you, a touch back when ahead.
func _tube_lean(wave: WaveSurface, surfer: SurferController) -> float:
	var rel := surfer.wave_z - wave.get_break_z()
	return clampf((3.5 - rel) * 0.45, -0.5, 1.0)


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
			touch.lean_input = _tube_lean(wave, surfer)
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
			touch.lean_input = _tube_lean(wave, surfer)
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
			touch.lean_input = _tube_lean(wave, surfer)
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


func _col_close(a: Color, b: Color) -> bool:
	return absf(a.r - b.r) < 0.02 and absf(a.g - b.g) < 0.02 and absf(a.b - b.b) < 0.02


func _test_standup_anytime_and_balance_bar() -> void:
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
	touch.steer_input = Vector2.ZERO

	# STAND UP is live (not dimmed) while paddling.
	surfer._enter_paddle(surfer.initial_paddle_lead_z)
	hud._update_action_buttons()
	_assert(hud._stand_up_btn.visible and not hud._stand_up_btn.dimmed, "STAND UP is pressable from the start of the paddle-in")

	# Far from the wave: pressing it costs paddle speed but doesn't break anything.
	surfer.wave_z = wave.get_break_z() + 45.0
	surfer.speed_z = 6.0
	surfer.trigger_stand_up()
	_assert(surfer.state == SurferController.State.PADDLE and surfer.speed_z < 6.0, "Standing up with no wave under you: still paddling, lost speed (%.1f m/s)" % surfer.speed_z)

	# Wave rolling in under you: pressing early forces the take-off.
	surfer._enter_paddle(surfer.initial_paddle_lead_z)
	surfer.wave_z = wave.get_break_z() + 18.0
	surfer.wave_s = 0.4
	surfer.speed_z = wave.peel_speed * 0.6
	surfer.trigger_stand_up()
	_assert(surfer.state == SurferController.State.CARVE and surfer.trick_system.w_stood_up, "Pressing STAND UP early with a wave coming catches it right away (%s)" % SurferController.State.keys()[surfer.state])
	for _i in range(60):
		_tick_all(wave, surfer, cam)
	_assert(surfer.state == SurferController.State.CARVE, "Early take-off is rideable for at least a second (%s)" % SurferController.State.keys()[surfer.state])

	# Tube: big horizontal balance bar, and left/right on the stick balances.
	_setup_open_face(loop, wave, surfer)
	var ok := _stall_into_barrel(wave, surfer, cam, touch)
	_assert(ok, "Stalled into the barrel for the balance bar test")
	if ok:
		touch.lean_input = -0.2
		var survived := 0
		for _i in range(150):
			if surfer.state != SurferController.State.BARREL:
				break
			# Balance with LEFT/RIGHT only this time.
			touch.lean_input = _tube_lean(wave, surfer)
			touch.steer_input = Vector2(clampf(-surfer.tube_balance * 1.6 - surfer.tube_balance_vel * 0.5, -1.0, 1.0), 0.0)
			_tick_all(wave, surfer, cam)
			survived += 1
		_assert(survived >= 100, "Left/right on the stick balances in the tube (%.1fs)" % (survived / 60.0))
		if surfer.state == SurferController.State.BARREL:
			hud._update_action_buttons()
			var m := hud._balance_meter
			var vs := m.get_viewport_rect().size
			var r := m.get_global_rect()
			_assert(m.visible and r.size.x >= 4.0 * 190.0 * 0.9 and r.size.x > r.size.y * 4.0, "Balance bar is big and horizontal (%.0f x %.0f px)" % [r.size.x, r.size.y])
			_assert(r.end.y > vs.y * 0.6 and absf(r.get_center().x - vs.x * 0.5) < 2.0, "Balance bar sits centred along the bottom of the screen")
	touch.lean_input = 0.0
	touch.steer_input = Vector2.ZERO
	inst.queue_free()


func _test_power_zone_and_tube_entry() -> void:
	var packed := load("res://scenes/main_greybox.tscn") as PackedScene
	var inst := packed.instantiate()
	root.add_child(inst)
	var loop := inst as GameLoop
	var wave := inst.get_node("WaveSurface") as WaveSurface
	var surfer := inst.get_node("SurferController") as SurferController
	var cam := inst.get_node("SurfCamera") as SurfCamera
	var touch := inst.get_node("TouchLayer/TouchControls") as TouchControls
	surfer.screen_relative_steering = false

	# Power zone: peaks well ahead of the curl at every break, weak at the curl itself.
	for spot in ["DAWN_REEF", "EMERALD_POINT", "SUNSET_SLAB"]:
		loop.apply_surf_spot(spot, false)
		wave.set_wave_build(1.0)
		wave.reset_time()
		var bz := wave.get_break_z()
		var best_r := 0.0
		var best := -1.0
		for r in range(0, 31):
			var pz := wave.get_power_zone(bz + r, 0.45)
			if pz > best:
				best = pz
				best_r = r
		_assert(best_r >= 9.0 and best_r <= 18.0 and wave.get_power_zone(bz + 2.0, 0.45) < 0.3,
			"%s: optimal area peaks %d m ahead of the curl (at curl: %.2f)" % [spot, best_r, wave.get_power_zone(bz + 2.0, 0.45)])

	# POWER POCKET flag follows the power zone, not the curl.
	_setup_open_face(loop, wave, surfer)
	touch.steer_input = Vector2.ZERO
	touch.lean_input = 0.0
	var bz2 := wave.get_break_z()
	surfer.trick_system.update_flow(wave.get_curl_amount(bz2 + 13.0), 0.45, 0.016, false, wave.get_power_zone(bz2 + 13.0, 0.45))
	var ahead_flag := surfer.trick_system.is_critical_pocket
	surfer.trick_system.update_flow(wave.get_curl_amount(bz2 + 2.0), 0.45, 0.016, false, wave.get_power_zone(bz2 + 2.0, 0.45))
	_assert(ahead_flag and not surfer.trick_system.is_critical_pocket, "POWER POCKET is the zone ~13 m ahead, not hugging the curl")

	# Tube entry needs set-up. Too fast: stays out.
	_setup_open_face(loop, wave, surfer)
	surfer.wave_z = wave.get_break_z() + 4.0
	surfer.wave_s = 0.45
	surfer.speed_z = wave.peel_speed * 1.35
	touch.lean_input = 0.0
	_tick_all(wave, surfer, cam)
	_assert(surfer.state != SurferController.State.BARREL and surfer._tube_entry_problem(0.0).begins_with("TOO FAST"),
		"Too fast near the curl: no tube ('%s')" % surfer._tube_entry_problem(0.0))
	# Mid-turn: stays out.
	_setup_open_face(loop, wave, surfer)
	surfer.wave_z = wave.get_break_z() + 4.0
	surfer.wave_s = 0.45
	surfer.speed_z = wave.peel_speed * 0.95
	surfer.carve_heading = 1.1
	_assert(not surfer._tube_entry_ready(0.0) and surfer._tube_entry_problem(0.0).begins_with("SQUARE UP"), "Mid-turn: not set up for the tube")
	# Set up properly: in.
	surfer.carve_heading = 0.0
	surfer.carve_turn_rate_now = 0.0
	_assert(surfer._tube_entry_ready(0.0), "Mid-face, slowed and trimming straight: ready to pull in")
	# Too high under the falling lip without the set-up: caught inside.
	_setup_open_face(loop, wave, surfer)
	var reason := [""]
	var cb := func(r: String) -> void: reason[0] = r
	surfer.wipeout_occurred.connect(cb)
	surfer.wave_z = wave.get_break_z() + 1.0
	surfer.wave_s = 0.66
	surfer.speed_z = wave.peel_speed
	_tick_all(wave, surfer, cam)
	_assert(reason[0] == "CAUGHT_INSIDE" or reason[0] == "BLOWN_OVER_LIP" or reason[0] == "LIP_CLIP",
		"High under the falling lip without set-up takes you out (%s)" % reason[0])
	surfer.wipeout_occurred.disconnect(cb)
	# The old auto-tube spot (12 m ahead, stalling) is now open riding room.
	_setup_open_face(loop, wave, surfer)
	surfer.wave_z = wave.get_break_z() + 12.0
	surfer.wave_s = 0.45
	touch.lean_input = -1.0
	_tick_all(wave, surfer, cam)
	_assert(surfer.state == SurferController.State.CARVE, "12 m ahead of the curl is open riding room, not an automatic tube")
	touch.lean_input = 0.0
	inst.queue_free()


func _touch(tc: TouchControls, idx: int, pos: Vector2, pressed: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.index = idx
	e.position = pos
	e.pressed = pressed
	tc._input(e)


func _drag(tc: TouchControls, idx: int, pos: Vector2) -> void:
	var e := InputEventScreenDrag.new()
	e.index = idx
	e.position = pos
	tc._input(e)


func _test_sticky_lean_stick() -> void:
	var packed := load("res://scenes/main_greybox.tscn") as PackedScene
	var inst := packed.instantiate()
	root.add_child(inst)
	var tc := inst.get_node("TouchLayer/TouchControls") as TouchControls
	var vs := tc.get_viewport_rect().size
	tc.lean_mode = true

	# A touch just left of centre still grabs the right stick.
	var p0 := Vector2(vs.x * 0.47, vs.y * 0.55)
	_touch(tc, 1, p0, true)
	_assert(tc._right_touch_id == 1, "Right-thumb zone starts left of centre (x=%.0f%%)" % (100.0 * p0.x / vs.x))
	_touch(tc, 1, p0, false)

	# Quick flick up, then keep sliding: lean must keep tracking (it used to freeze after a flick).
	var p := Vector2(vs.x * 0.80, vs.y * 0.60)
	tc._right_hold_time = 0.0
	_touch(tc, 2, p, true)
	_drag(tc, 2, p + Vector2(0, -tc.swipe_threshold - 10.0))
	var after_flick := tc.lean_input
	_drag(tc, 2, p + Vector2(0, tc.lean_radius * 0.6))
	_assert(after_flick > 0.3 and tc.lean_input < -0.3, "Lean keeps tracking after a quick flick (%.2f then %.2f)" % [after_flick, tc.lean_input])
	_touch(tc, 2, p, false)
	_assert(tc.lean_input == 0.0, "Lifting the thumb returns to neutral")

	# Sticky: drag way past full travel, then come back a little = immediate response.
	_touch(tc, 3, p, true)
	_drag(tc, 3, p + Vector2(0, -tc.lean_radius * 3.0))
	var full := tc.lean_input
	_drag(tc, 3, p + Vector2(0, -tc.lean_radius * 3.0 + tc.lean_radius))
	_assert(full > 0.99 and absf(tc.lean_input) < 0.15, "Sticky stick: centre follows the thumb, so reversing is instant (%.2f -> %.2f)" % [full, tc.lean_input])
	# ...and the thumb can wander over the left half without losing the stick.
	_drag(tc, 3, Vector2(vs.x * 0.2, p.y + 400.0))
	_assert(tc._right_touch_id == 3 and tc.lean_input < -0.9, "Thumb can slide anywhere without dropping the stick")
	_touch(tc, 3, p, false)

	# A touch that starts on a visible button is left to the button.
	var btn: Control = null
	for n in inst.get_node("SocialHUD").find_children("*", "BaseButton", true, false):
		var c := n as Control
		if c.is_visible_in_tree() and c.get_global_rect().get_center().x > vs.x * 0.5:
			btn = c
			break
	if btn != null:
		_touch(tc, 4, btn.get_global_rect().get_center(), true)
		_assert(tc._right_touch_id == -1, "Touches that start on a corner button go to the button, not the stick")
		_touch(tc, 4, btn.get_global_rect().get_center(), false)
	else:
		_assert(false, "Found a visible corner button to test against")
	inst.queue_free()


## Steps the ride the way the engine does: 60 real ticks a second, each scaled by Engine.time_scale.
func _tick_scaled(wave: WaveSurface, surfer: SurferController, cam: SurfCamera) -> void:
	var dt := Engine.time_scale / 60.0
	wave._physics_process(dt)
	surfer._physics_process(dt)
	cam._physics_process(dt)


func _test_slow_motion_and_forgiving_airs() -> void:
	var packed := load("res://scenes/main_greybox.tscn") as PackedScene
	var inst := packed.instantiate()
	root.add_child(inst)
	var loop := inst as GameLoop
	var wave := inst.get_node("WaveSurface") as WaveSurface
	var surfer := inst.get_node("SurferController") as SurferController
	var cam := inst.get_node("SurfCamera") as SurfCamera
	var touch := inst.get_node("TouchLayer/TouchControls") as TouchControls
	surfer.screen_relative_steering = false

	# Hands-off air on every break, with the stick still held over from the take-off turn.
	for spot in ["DAWN_REEF", "EMERALD_POINT", "SUNSET_SLAB"]:
		_setup_open_face(loop, wave, surfer, spot)
		Engine.time_scale = 1.0
		surfer.wave_z = wave.get_break_z() + 5.0
		surfer.wave_s = 0.80
		surfer.speed_z = 13.5
		touch.lean_input = 0.0
		touch.steer_input = Vector2(0.7, 0.0)
		surfer._launch_air(wave.sample(surfer.wave_z, surfer.wave_s))
		var slowest := 1.0
		var ticks := 0
		while surfer.state == SurferController.State.AIR and ticks < 400:
			_tick_scaled(wave, surfer, cam)
			slowest = minf(slowest, Engine.time_scale)
			ticks += 1
		_assert(slowest < 0.55, "%s: time slows in the air (%.2fx, %.1f s to react)" % [spot, slowest, ticks / 60.0])
		_assert(surfer.state == SurferController.State.CARVE,
			"%s: a stick held from take-off no longer crashes a simple air (state=%d)" % [spot, surfer.state])
		var just_landed := Engine.time_scale
		touch.steer_input = Vector2(0.4, 0.0)
		for _i in range(45):
			_tick_scaled(wave, surfer, cam)
		_assert(just_landed < 0.9 and Engine.time_scale == 1.0, "%s: time eases back to normal after landing" % spot)

	# Tube.
	_setup_open_face(loop, wave, surfer)
	Engine.time_scale = 1.0
	var inside := _stall_into_barrel(wave, surfer, cam, touch)
	for _i in range(20):
		_tick_scaled(wave, surfer, cam)
	_assert(inside and surfer.state == SurferController.State.BARREL and absf(Engine.time_scale - surfer.tube_time_scale) < 0.05,
		"Time slows in the barrel (%.2fx)" % Engine.time_scale)

	# Thumb timing stays in real seconds.
	Engine.time_scale = 0.5
	touch._right_touch_id = 7
	touch._right_hold_time = 0.0
	for _i in range(30):
		touch._process(0.5 / 60.0)
	_assert(absf(touch._right_hold_time - 0.5) < 0.02, "Flick timing ignores slow motion (%.2f s held)" % touch._right_hold_time)
	touch._right_touch_id = -1

	surfer._enter_wipeout("TEST")
	_assert(Engine.time_scale == 1.0, "A wipeout runs at normal speed")

	# Too slow at the lip: slide back down instead of wiping out.
	_setup_open_face(loop, wave, surfer)
	surfer.wave_z = wave.get_break_z() + 12.0
	surfer.wave_s = surfer.lip_blowout_s + 0.01
	surfer.speed_z = 9.0
	surfer.s_vel = 0.3
	touch.lean_input = 0.0
	touch.steer_input = Vector2(0.3, -0.9)
	for _i in range(24):
		_tick_all(wave, surfer, cam)
	_assert(surfer.state == SurferController.State.CARVE and surfer.wave_s < surfer.lip_blowout_s - 0.03,
		"Reaching the lip too slowly slides you back down the face (s=%.2f)" % surfer.wave_s)
	touch.steer_input = Vector2.ZERO
	Engine.time_scale = 1.0
	inst.queue_free()


func _test_fewer_obstacles() -> void:
	var hz := HazardManager.new()
	hz.wave_surface = WaveSurface.new()
	var bad := 0
	var active := 0
	for spot_id in ["DAWN_REEF", "EMERALD_POINT", "SUNSET_SLAB"]:
		hz._spot = SurfSpotConfig.get_spot(spot_id)
		for slot in range(1, 201):
			var spec := hz._eval_slot_spec(slot, 70.0)
			if not bool(spec["active"]):
				continue
			active += 1
			if int(spec["type"]) in [HazardManager.HazardType.REEF_ROCK, HazardManager.HazardType.DRIFTWOOD]:
				bad += 1
	_assert(bad == 0 and active > 200 and active < 400, "No reef rocks or driftwood; about half the slots are empty (%d of 600 used)" % active)
	hz.wave_surface.free()
	hz.free()
