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
	_assert(hud._paddle_btn.visible and not hud._stand_up_btn.visible, "PADDLE button shows while paddling")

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
