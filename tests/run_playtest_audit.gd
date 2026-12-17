extends SceneTree

## Automated Dawn Patrol Playtest & Performance Audit Harness
## Simulates realistic player inputs across all 3 surf areas and inspects
## edge cases, camera clipping, barrel survival, air launches, hazards, and CPU timings.

var _ran: bool = false
const DT: float = 1.0 / 60.0


func _process(_delta: float) -> bool:
	if _ran:
		return true
	_ran = true
	print("========================================================")
	print("   DAWN PATROL — AUTOMATED PLAYTEST & PERF AUDIT")
	print("========================================================")
	_run_all_audits()
	quit(0)
	return true


func _run_all_audits() -> void:
	var packed := load("res://scenes/main_greybox.tscn") as PackedScene
	var inst := packed.instantiate()
	root.add_child(inst)

	var loop := inst as GameLoop
	var wave := inst.get_node("WaveSurface") as WaveSurface
	var wmesh := inst.get_node("WaveMesh") as WaveMesh
	var surfer := inst.get_node("SurferController") as SurferController
	surfer.screen_relative_steering = false # scripted inputs use wave axes (x = along line, y = up face)
	var cam := inst.get_node("SurfCamera") as SurfCamera
	var touch := inst.get_node("TouchLayer/TouchControls") as TouchControls
	var hazards := inst.get_node("HazardManager") as HazardManager
	var ghost := inst.get_node("GhostRecorder") as GhostRecorder
	var audio := inst.get_node("AudioController") as AudioController

	# Inspect static mesh geometry stats
	if wmesh.mesh != null:
		var arr := wmesh.mesh.surface_get_arrays(0)
		var vcount: int = (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
		var icount: int = (arr[Mesh.ARRAY_INDEX] as PackedInt32Array).size()
		print("\n[MESH] WaveMesh static verts=%d, tris=%d" % [vcount, icount / 3])

	# ---------------------------------------------------------
	# TEST 1: Paddle -> Drop-In -> Pop-Up across all 3 spots
	# ---------------------------------------------------------
	print("\n--- TEST 1: PADDLE, DROP-IN & CAMERA AUDIT (3 SPOTS) ---")
	for spot_id in ["DAWN_REEF", "EMERALD_POINT", "SUNSET_SLAB"]:
		loop.apply_surf_spot(spot_id, false)
		loop.start_new_heat()
		hazards.enabled = false
		surfer.skip_intro()
		# Step intro skip wasn't allowed before 0.35s; step 0.4s then skip
		for _i in range(25):
			_tick(wave, surfer, cam, hazards, ghost, DT)
		surfer.skip_intro()

		var paddle_ticks := 0
		var caught := false
		var wiped_reason := ""
		var min_cam_y := 999.0
		var cam_below_wave_frames := 0
		var duck_alerts := 0
		var prev_alert := false

		# Simulate realistic player tapping paddle every 0.45s and holding sprint when tail lifts
		for t_i in range(900):
			paddle_ticks += 1
			if surfer.state == SurferController.State.PADDLE:
				if surfer.duck_dive_alert and not prev_alert:
					duck_alerts += 1
					surfer._on_swipe_down()
				prev_alert = surfer.duck_dive_alert
				touch.steer_input = Vector2(0.0, 0.0)
				if t_i % 28 == 0:
					surfer._on_paddle_stroke()
				touch.is_stalling = (surfer.tail_lift_ratio > 0.2 or surfer.paddle_eta_sec < 3.5) and surfer.paddle_stamina > 0.25
			elif surfer.state == SurferController.State.DROP_IN:
				touch.is_stalling = false
				# Actively counter drop wobble
				touch.steer_input = Vector2(-signf(surfer.drop_balance) * 0.65, 0.0)
				if surfer.drop_progress >= 0.65:
					surfer.trigger_stand_up()
			elif surfer.state == SurferController.State.CARVE:
				caught = true
				break
			elif surfer.state == SurferController.State.WIPEOUT:
				wiped_reason = "WIPEOUT_DURING_ENTRY"
				break

			_tick(wave, surfer, cam, hazards, ghost, DT)
			min_cam_y = minf(min_cam_y, cam.global_position.y)
			var cs := wave.sample(cam.global_position.z, 0.4)
			if cam.global_position.y < cs["position"].y - 0.1 and absf(cam.global_position.x - cs["position"].x) < 1.5:
				cam_below_wave_frames += 1

		print("  Spot=%-13s | caught=%-5s | time=%.2fs | stamina=%.0f%% | duck_dives=%d | wiped=%s | min_cam_y=%.2fm | cam_clip_frames=%d" % [
			spot_id, str(caught), float(paddle_ticks) * DT, surfer.paddle_stamina * 100.0, duck_alerts, wiped_reason, min_cam_y, cam_below_wave_frames
		])

	# ---------------------------------------------------------
	# TEST 2: Barrel Stall, Survival, Roof Clearance & Spit Boost
	# ---------------------------------------------------------
	print("\n--- TEST 2: BARREL STALL & TUBE SPIT AUDIT (3 SPOTS) ---")
	for spot_id in ["DAWN_REEF", "EMERALD_POINT", "SUNSET_SLAB"]:
		loop.apply_surf_spot(spot_id, false)
		wave.set_wave_build(1.0)
		wave.reset_time()
		hazards.enabled = false
		surfer.state = SurferController.State.CARVE
		surfer.trick_system.reset_wave()
		surfer.trick_system.w_stood_up = true
		surfer.wave_z = wave.get_break_z() + 10.0
		surfer.wave_s = 0.45
		surfer.speed_z = wave.peel_speed * 0.95
		surfer.s_vel = 0.0

		var entered_barrel := false
		var barrel_ticks := 0
		var max_spit_charge := 0.0
		var exited_clean := false
		var wipe_box: Array[String] = [""]
		var min_roof_clearance := 999.0
		var cam_roof_clips := 0

		var on_wipe := func(r: String): wipe_box[0] = r
		surfer.wipeout_occurred.connect(on_wipe)

		for _i in range(420):
			if surfer.state == SurferController.State.CARVE and not entered_barrel:
				# Set up for the tube: stall (lean back), hold mid-face, trim straight.
				touch.is_stalling = true
				touch.steer_input = Vector2(0.0, clampf((0.45 - surfer.wave_s) * 3.0, -1.0, 1.0))
			elif surfer.state == SurferController.State.BARREL:
				entered_barrel = true
				barrel_ticks += 1
				max_spit_charge = maxf(max_spit_charge, surfer.tube_spit_charge)
				# Hold line around s=0.40; once spit charged >= 0.78, lean forward to blast out!
				# Balance the needle with the stick; manage depth with the right-thumb lean.
				var target_y := clampf(-surfer.tube_balance * 1.6 - surfer.tube_balance_vel * 0.5, -1.0, 1.0)
				touch.is_stalling = false
				touch.steer_input = Vector2(0.0, target_y)
				if surfer.tube_spit_charge >= 0.78:
					touch.lean_input = 1.0
				else:
					touch.lean_input = clampf((3.5 - (surfer.wave_z - wave.get_break_z())) * 0.45, -0.5, 1.0)
				var s_now := wave.sample(surfer.wave_z, surfer.wave_s)
				var head_y := surfer.global_position.y + surfer.barrel_head_height * lerpf(1.0, 0.74, surfer._com_crouch)
				min_roof_clearance = minf(min_roof_clearance, float(s_now["barrel_roof_y"]) - head_y)
				if cam.global_position.y > float(s_now["barrel_roof_y"]) - 0.15:
					cam_roof_clips += 1
			elif surfer.state == SurferController.State.CARVE and entered_barrel:
				exited_clean = true
				break
			elif surfer.state == SurferController.State.WIPEOUT:
				break
			_tick(wave, surfer, cam, hazards, ghost, DT)

		surfer.wipeout_occurred.disconnect(on_wipe)
		print("  Spot=%-13s | entered=%-5s | barrel_t=%.2fs | max_spit=%.0f%% | exited=%-5s | wipeout=%-14s | min_head_clr=%.2fm | cam_roof_clips=%d" % [
			spot_id, str(entered_barrel), float(barrel_ticks) * DT, max_spit_charge * 100.0, str(exited_clean), wipe_box[0], min_roof_clearance, cam_roof_clips
		])
		if not entered_barrel or wipe_box[0] != "":
			print("  [FAIL] %s: a set-up rider (stalled, mid-face, trimming straight) should get barrelled and come out clean" % spot_id)

	# ---------------------------------------------------------
	# TEST 3: Pumping, Swipe-Up Launch Double-Fire Bug Check, Airs
	# ---------------------------------------------------------
	print("\n--- TEST 3: PUMPING, SWIPE-UP LAUNCH & AIR LANDING AUDIT ---")
	loop.apply_surf_spot("EMERALD_POINT", false)
	wave.set_wave_build(1.0)
	wave.reset_time()
	hazards.enabled = false
	surfer.state = SurferController.State.CARVE
	surfer.trick_system.reset_wave()
	surfer.trick_system.w_stood_up = true
	surfer.wave_z = wave.get_break_z() + 12.0
	surfer.wave_s = 0.50
	surfer.speed_z = 11.0
	surfer.s_vel = 0.0
	touch.is_stalling = false

	# Test pumping for 4 seconds
	var start_speed := surfer.speed_z
	var peak_speed := start_speed
	for i in range(240):
		# Oscillate smoothly at 1.2 Hz to simulate rhythmic pumping
		var phase := sin(float(i) * DT * TAU * 0.9)
		touch.steer_input = Vector2(0.4, phase)
		_tick(wave, surfer, cam, hazards, ghost, DT)
		peak_speed = maxf(peak_speed, surfer.speed_z)
	print("  Pump test (4s @ 0.9Hz): start=%.2f m/s -> peak=%.2f m/s (min_air=%.1f m/s)" % [start_speed, peak_speed, surfer.min_air_speed_z])

	# Test swipe-up launch through TouchControls._emit_swipe(Vector2.UP) to detect double-signal issues!
	surfer.state = SurferController.State.CARVE
	surfer.wave_z = wave.get_break_z() + 10.0
	surfer.wave_s = 0.76
	surfer.speed_z = 16.5
	surfer.s_vel = 0.45
	surfer.lip_launch_ready = true
	surfer.bottom_turn_charge = 0.85
	var tricks_fired: Array[String] = []
	var on_trick := func(tname: String, pts: int, _f: float): tricks_fired.append("%s(%d)" % [tname, pts])
	surfer.trick_landed.connect(on_trick)

	touch._emit_swipe(Vector2.UP)
	print("  Swipe-UP launch -> state=%s | immediate_pending_tricks=%s | face_tricks_fired=%s" % [
		SurferController.State.keys()[surfer.state], str(surfer._pending_tricks), str(tricks_fired)
	])

	# Now let the air play out and measure hangtime, landing outcome, and spin alignment
	var air_ticks := 0
	var max_air_ft := 0.0
	var air_wipe := ""
	var on_air_wipe := func(r: String): air_wipe = r
	surfer.wipeout_occurred.connect(on_air_wipe)
	touch.steer_input = Vector2.ZERO
	# Trigger AIR_REVERSE mid-air
	for i in range(180):
		if i == 8:
			touch._emit_swipe(Vector2.RIGHT)
		_tick(wave, surfer, cam, hazards, ghost, DT)
		if surfer.state == SurferController.State.AIR:
			air_ticks += 1
			max_air_ft = maxf(max_air_ft, surfer.current_air_height_above_lip * 3.28084)
		else:
			break
	surfer.wipeout_occurred.disconnect(on_air_wipe)
	surfer.trick_landed.disconnect(on_trick)
	print("  Air + 360 Reverse -> hangtime=%.2fs | apex=%.1fft | end_state=%s | wipe=%s | landed=%s" % [
		float(air_ticks) * DT, max_air_ft, SurferController.State.keys()[surfer.state], air_wipe, str(tricks_fired)
	])

	# ---------------------------------------------------------
	# TEST 4: Open-Shoulder Drift & Natural Pocket Catch-Up
	# ---------------------------------------------------------
	print("\n--- TEST 4: OPEN-SHOULDER SWEET SPOT & POCKET CATCH-UP ---")
	loop.apply_surf_spot("DAWN_REEF", false)
	wave.set_wave_build(1.0)
	wave.reset_time()
	surfer.state = SurferController.State.CARVE
	surfer.wave_z = wave.get_break_z() + 36.0 # far out on flat shoulder
	surfer.wave_s = 0.45
	surfer.speed_z = 16.0
	touch.steer_input = Vector2(0.0, 0.0)
	touch.is_stalling = false
	var init_rel := surfer.wave_z - wave.get_break_z()
	for _i in range(300): # 5 seconds
		_tick(wave, surfer, cam, hazards, ghost, DT)
	var end_rel := surfer.wave_z - wave.get_break_z()
	print("  Drifted 5s neutral on shoulder: rel_z %.1fm -> %.1fm | speed=%.1f m/s | state=%s" % [
		init_rel, end_rel, surfer.speed_z, SurferController.State.keys()[surfer.state]
	])

	# ---------------------------------------------------------
	# TEST 5: Sparse Lineup Hazards Distribution (60s ride)
	# ---------------------------------------------------------
	print("\n--- TEST 5: SPARSE LINEUP HAZARDS AUDIT (60s RIDE) ---")
	loop.apply_surf_spot("DAWN_REEF", false)
	wave.set_wave_build(1.0)
	wave.reset_time()
	hazards.enabled = true
	hazards.reset_hazards()
	surfer.state = SurferController.State.CARVE
	surfer.wave_z = 40.0
	surfer.wave_s = 0.45
	var seen_slots: Dictionary = {}
	var type_counts: Dictionary = {}
	for i in range(360): # 60 seconds stepped at 10Hz positions
		surfer.wave_z = 40.0 + float(i) * 2.0
		hazards._physics_process(DT)
		for h in hazards.get_active_hazard_positions():
			var sl: int = int(h["slot"])
			if not seen_slots.has(sl):
				seen_slots[sl] = h["z"]
				var tn: String = HazardManager.HazardType.keys()[int(h["type"])]
				type_counts[tn] = int(type_counts.get(tn, 0)) + 1
	var span_m := 720.0
	var avg_gap := span_m / maxf(1.0, float(seen_slots.size()))
	print("  720m ride -> %d unique hazards (avg gap %.1fm / ~%.1fs) | types=%s" % [
		seen_slots.size(), avg_gap, avg_gap / 11.8, str(type_counts)
	])

	# ---------------------------------------------------------
	# TEST 6: CPU Micro-Benchmark (1,000 physics frames)
	# ---------------------------------------------------------
	print("\n--- TEST 6: CPU PHYSICS BENCHMARK (1,000 FRAMES @ 60Hz) ---")
	surfer.state = SurferController.State.CARVE
	surfer.wave_z = wave.get_break_z() + 10.0
	surfer.wave_s = 0.50
	touch.steer_input = Vector2(0.2, 0.3)
	var t0 := Time.get_ticks_usec()
	for _i in range(1000):
		_tick(wave, surfer, cam, hazards, ghost, DT)
		wmesh._sync_shader_uniforms()
	var elapsed_us := Time.get_ticks_usec() - t0
	var avg_ms := float(elapsed_us) / 1000.0 / 1000.0
	print("  1,000 frames total = %.1f ms | avg = %.3f ms/frame (budget @ 120Hz = 8.33 ms, @ 60Hz = 16.67 ms)" % [
		float(elapsed_us) / 1000.0, avg_ms
	])

	# Audio check
	print("\n[AUDIO] SFX loaded=%d, Voice roast pools=%d (audio files currently in assets/audio/)" % [
		audio._sfx_streams.size(), audio._roast_pools.size()
	])

	inst.free()


func _tick(wave: WaveSurface, surfer: SurferController, cam: SurfCamera, hazards: HazardManager, ghost: GhostRecorder, dt: float) -> void:
	wave._physics_process(dt)
	surfer._physics_process(dt)
	cam._physics_process(dt)
	hazards._physics_process(dt)
	ghost._physics_process(dt)
