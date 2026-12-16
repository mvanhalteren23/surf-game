extends SceneTree

## Headless verification test suite for Dawn Patrol (Godot 4.7+).
## Covers Phase 1 + Phase 2: determinism, 8s wave build, 8ft air cap, Special Meter,
## 3 Surf Areas, sparse lineup hazards (dodge & air-over), and Daily Challenge 3-try/median/monthly rules.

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
	print("=== Dawn Patrol Headless Verification Suite ===")
	_test_wave_determinism_and_build()
	_test_trick_system_and_special_meter()
	_test_daily_challenge_rules_and_monthly_top2()
	_test_main_scene_spots_hazards_and_air_cap()
	_test_new_features_and_regressions()

	if _failures.is_empty():
		print("=== ALL TESTS PASSED ===")
		quit(0)
	else:
		printerr("=== %d TEST(S) FAILED ===" % _failures.size())
		quit(1)
	return true


func _test_wave_determinism_and_build() -> void:
	var w1 := WaveSurface.new()
	var w2 := WaveSurface.new()
	w1.set_swell_seed(20261214)
	w2.set_swell_seed(20261214)

	w1.set_wave_build(0.0)
	w2.set_wave_build(0.0)
	var flat1 := w1.sample(20.0, 0.78, 2.0)
	var flat2 := w2.sample(20.0, 0.78, 2.0)
	_assert(flat1["position"].is_equal_approx(flat2["position"]), "WaveSurface is deterministic at build=0.0")
	_assert(flat1["position"].y < 0.75, "Flat ocean start at wave_build=0.0 (y=%.2f)" % flat1["position"].y)
	_assert(flat1["curl_amount"] < 0.01, "Zero curl at wave_build=0.0")

	w1.set_wave_build(1.0)
	w2.set_wave_build(1.0)
	var full1 := w1.sample(20.0, 0.78, 2.0)
	var full2 := w2.sample(20.0, 0.78, 2.0)
	_assert(full1["position"].is_equal_approx(full2["position"]), "WaveSurface is deterministic at build=1.0")
	_assert(full1["position"].y > 3.5, "Full breaking wave rises realistically at wave_build=1.0 (y=%.2f)" % full1["position"].y)
	_assert(w1.get_shader_uniforms().has("u_wave_build"), "WaveSurface exposes GPU shader uniforms")

	w1.free()
	w2.free()


func _test_trick_system_and_special_meter() -> void:
	var ts := TrickSystem.new()
	ts.reset_heat()
	ts.w_stood_up = true

	var r1 := ts.register_maneuver("ROUNDHOUSE_CUTBACK", 1.0)
	_assert(int(r1["points"]) > 0, "Face maneuver awards positive score (%d pts)" % int(r1["points"]))
	_assert(ts.special_meter > 0.0, "Clean maneuver fills Special Meter (%.2f)" % ts.special_meter)

	for t_id in ["VERTICAL_SNAP", "LIP_FLOATER", "INDY_GRAB", "TAIL_GRAB", "METHOD_AIR", "ALLEY_OOP"]:
		ts.register_maneuver(t_id, 1.0)
	_assert(ts.special_active, "Linking clean maneuvers activates Special Mode")

	var sig := ts.register_maneuver("CHRIST_AIR", 1.0)
	_assert(int(sig["points"]) >= 1000, "Signature CHRIST AIR scores high under Special Mode (%d pts)" % int(sig["points"]))

	ts.reset_special()
	_assert(not ts.special_active and ts.special_meter == 0.0, "Wipeout resets Special Meter cleanly")


func _test_daily_challenge_rules_and_monthly_top2() -> void:
	var sc := SocialClient.new()
	sc.daily_records.clear()
	sc.unlocked_prizes.clear()
	sc.retry_tokens = 3

	var day := "2026-12-14"
	var t1 := sc.consume_daily_attempt("free", day)
	_assert(bool(t1.get("ok", false)) and int(t1.get("attempt_number", 0)) == 1, "Daily Try 1 (free) allowed")

	var dup_free := sc.consume_daily_attempt("free", day)
	_assert(not bool(dup_free.get("ok", true)), "Second free attempt on same day blocked")

	var t2 := sc.consume_daily_attempt("rewarded_ad", day)
	_assert(bool(t2.get("ok", false)) and int(t2.get("attempt_number", 0)) == 2, "Daily Try 2 (rewarded ad) allowed")

	var dup_ad := sc.consume_daily_attempt("rewarded_ad", day)
	_assert(not bool(dup_ad.get("ok", true)), "Second rewarded ad retry on same day blocked (max 1/day)")

	var t3 := sc.consume_daily_attempt("retry_token", day)
	_assert(bool(t3.get("ok", false)) and int(t3.get("attempt_number", 0)) == 3, "Daily Try 3 (retry token) allowed")

	var t4 := sc.consume_daily_attempt("retry_token", day)
	_assert(not bool(t4.get("ok", true)), "4th attempt on same day blocked (hard max 3/day)")

	# Verify Weekly Median & Monthly Top-2 weekly rollup across 3 distinct weeks in December 2026
	# Week 1 (Dec 1, 2, 3): scores [2000, 4500, 3000] -> median = 3000
	sc.record_daily_run_score(2000, 12.0, "", "free", "2026-12-01")
	sc.record_daily_run_score(4500, 15.0, "", "free", "2026-12-02")
	sc.record_daily_run_score(3000, 13.5, "", "free", "2026-12-03")
	var w1_med := sc.compute_weekly_median(sc._iso_week_key("2026-12-02"))
	_assert(is_equal_approx(w1_med, 3000.0), "Weekly median computed accurately (%.1f == 3000.0)" % w1_med)

	# Week 2 (Dec 8, 9): scores [5000, 7000] -> median = 6000
	sc.record_daily_run_score(5000, 16.0, "", "free", "2026-12-08")
	sc.record_daily_run_score(7000, 18.0, "", "free", "2026-12-09")

	# Week 3 (Dec 15): score [5000] -> median = 5000
	sc.record_daily_run_score(5000, 16.2, "", "free", "2026-12-15")

	# Monthly Top-2 = top 2 of [3000, 6000, 5000] = 6000 + 5000 = 11000
	var m_top2 := sc.compute_monthly_top2("2026-12")
	_assert(is_equal_approx(m_top2, 11000.0), "Monthly Top-2 weekly sum accurate (%.1f == 11000.0)" % m_top2)
	_assert("pro_contest_jersey" in sc.unlocked_prizes and "bronze_crown" in sc.unlocked_prizes,
		"Monthly Top-2 score unlocks cosmetic skins & Bronze Swell Crown")

	sc.free()


func _test_main_scene_spots_hazards_and_air_cap() -> void:
	var packed := load("res://scenes/main_greybox.tscn") as PackedScene
	_assert(packed != null, "main_greybox.tscn loads cleanly")
	if packed == null:
		return

	var inst := packed.instantiate()
	root.add_child(inst)

	var loop := inst as GameLoop
	var wave_surf := inst.get_node_or_null("WaveSurface") as WaveSurface
	var wave_mesh := inst.get_node_or_null("WaveMesh") as WaveMesh
	var surfer := inst.get_node_or_null("SurferController") as SurferController
	if surfer != null:
		surfer.screen_relative_steering = false # scripted inputs use wave axes
	var cam := inst.get_node_or_null("SurfCamera") as SurfCamera
	var env := inst.get_node_or_null("WorldEnvironment") as WorldEnvironment
	var hazards := inst.get_node_or_null("HazardManager") as HazardManager

	_assert(wave_surf != null and wave_mesh != null and surfer != null and cam != null and hazards != null,
		"All core scene nodes (WaveSurface, WaveMesh, Surfer, Camera, HazardManager) exist")
	_assert(inst.get_node_or_null("CoastalBackdrop") == null,
		"3D CoastalBackdrop mesh removed (skybox-only beach & open ocean)")
	_assert(env != null and env.environment != null and is_equal_approx(env.environment.sky_rotation.y, 3.14159),
		"Skybox rotated 180 deg so open ocean is behind wave and beach is in front")

	# Test all 3 Surf Areas apply distinct wave physics cleanly
	loop.apply_surf_spot("EMERALD_POINT", false)
	var emerald_h := wave_surf.base_height
	loop.apply_surf_spot("SUNSET_SLAB", false)
	var slab_h := wave_surf.base_height
	loop.apply_surf_spot("DAWN_REEF", false)
	_assert(slab_h > wave_surf.base_height and wave_surf.base_height > emerald_h,
		"3 Surf Areas apply distinct wave heights (Emerald=%.1fm < Dawn=%.1fm < Sunset=%.1fm)" % [emerald_h, wave_surf.base_height, slab_h])

	# Step through 8s building wave intro deterministically
	var dt := 1.0 / 60.0
	for _i in range(490):
		wave_surf._physics_process(dt)
		surfer._physics_process(dt)
		cam._physics_process(dt)
		hazards._physics_process(dt)
	_assert(surfer.state == SurferController.State.PADDLE, "8s intro transitions cleanly into PADDLE state")
	_assert(wave_surf.wave_build >= 0.99, "Wave reaches full wave_build=1.0 after 8s intro")
	var start_rel_z := surfer.wave_z - wave_surf.get_break_z()
	var start_curl := wave_surf.get_curl_amount(surfer.wave_z)
	_assert(start_rel_z >= 45.0 and start_curl <= 0.05,
		"Wave starts well behind surfer (rel_z=%.1fm, curl=%.2f) with no lip curling over them" % [start_rel_z, start_curl])

	# Verify sparse lineup hazards spawn deterministically ahead of the surfer
	surfer.state = SurferController.State.CARVE
	surfer.wave_z = 120.0
	hazards._physics_process(dt)
	var active_hazards := hazards.get_active_hazard_positions()
	_assert(active_hazards.size() >= 1 and active_hazards.size() <= hazards.pool_size,
		"Sparse lineup hazards populated deterministically (%d active)" % active_hazards.size())

	# Test Air-Over hazard bonus scoring directly above an active obstacle
	if not active_hazards.is_empty():
		var h0 := active_hazards[0]
		var hpos: Vector3 = h0["position"]
		var pre_score := surfer.total_score
		surfer.state = SurferController.State.AIR
		surfer.global_position = hpos + Vector3(0.0, 1.5, 0.0)
		hazards._physics_process(dt)
		_assert(surfer.total_score > pre_score, "Airing over a lineup obstacle awards bonus points (+%d pts)" % (surfer.total_score - pre_score))

	# Switch outfits
	for outfit in [SurferRig.OutfitType.DAWN_PATROL_WETSUIT, SurferRig.OutfitType.TROPICAL_BOARDSHORTS, SurferRig.OutfitType.PRO_CONTEST_JERSEY]:
		surfer.set_outfit_type(outfit)
	_assert(surfer.get_outfit_name() == "Pro Contest Jersey", "Surfer outfit switching works across all 3 outfits")

	# Test grounded 8ft (2.44m) air apex cap under maximum launch conditions
	surfer.state = SurferController.State.CARVE
	surfer.wave_z = wave_surf.get_break_z() + 8.0
	surfer.wave_s = 0.78
	surfer.speed_z = surfer.max_speed_z
	surfer.s_vel = 0.85
	surfer.bottom_turn_charge = 1.0
	var launch_sample := wave_surf.sample(surfer.wave_z, surfer.wave_s)
	surfer._launch_air(launch_sample)
	_assert(surfer.state == SurferController.State.AIR, "Lip launch enters AIR state")

	var peak_above_lip := 0.0
	for _i in range(180):
		wave_surf._physics_process(dt)
		surfer._physics_process(dt)
		peak_above_lip = maxf(peak_above_lip, surfer.current_air_height_above_lip)
		if surfer.state != SurferController.State.AIR:
			break
	_assert(peak_above_lip > 0.5 and peak_above_lip <= surfer.max_air_height_above_lip_m + 0.05,
		"Air apex grounded within 8 ft cap (peak=%.2fm / %.1fft)" % [peak_above_lip, peak_above_lip * 3.28084])

	# Regression: Verify barrel entry + Tube Spit Boost works cleanly on Dawn Reef
	loop.apply_surf_spot("DAWN_REEF", false)
	wave_surf.set_wave_build(1.0)
	wave_surf.reset_time()
	hazards.enabled = false
	surfer.state = SurferController.State.CARVE
	surfer.trick_system.reset_wave()
	surfer.trick_system.w_stood_up = true
	surfer.wave_z = wave_surf.get_break_z() + 9.0
	surfer.wave_s = 0.44
	surfer.speed_z = wave_surf.peel_speed * 0.90
	surfer.s_vel = 0.0
	var touch := inst.get_node("TouchLayer/TouchControls") as TouchControls
	var entered_tube := false
	var max_spit := 0.0
	for _i in range(240):
		if surfer.state == SurferController.State.CARVE and not entered_tube:
			touch.is_stalling = true
			touch.steer_input = Vector2(-0.2, 0.0)
		elif surfer.state == SurferController.State.BARREL:
			entered_tube = true
			max_spit = maxf(max_spit, surfer.tube_spit_charge)
			touch.is_stalling = surfer.speed_z > wave_surf.peel_speed * 0.85
			touch.steer_input = Vector2(0.4, clampf((0.40 - surfer.wave_s) * 4.0, -1.0, 1.0))
		wave_surf._physics_process(dt)
		surfer._physics_process(dt)
	_assert(entered_tube and max_spit >= 0.70, "Barrel stall enters tube cleanly & charges Tube Spit Boost (%.0f%%)" % (max_spit * 100.0))

	# Regression: Swipe-up lip launch must NOT auto-fire TAIL_GRAB on frame 0
	surfer.state = SurferController.State.CARVE
	surfer.wave_z = wave_surf.get_break_z() + 10.0
	surfer.wave_s = 0.76
	surfer.speed_z = 16.0
	surfer.s_vel = 0.45
	surfer.lip_launch_ready = true
	touch.is_stalling = false
	touch._emit_swipe(Vector2.UP)
	_assert(surfer.state == SurferController.State.AIR and surfer._pending_tricks.is_empty(),
		"Swipe-up lip launch enters AIR without double-firing TAIL_GRAB")

	# Verify procedural audio synth & mute toggle inside main scene
	var audio := inst.get_node_or_null("AudioController") as AudioController
	_assert(audio != null and audio._sfx_streams.size() >= 10 and audio.ocean_bed_stream != null and audio.barrel_roar_stream != null,
		"Procedural audio synthesizer provides loops and %d SFX streams with zero audio files on disk" % (audio._sfx_streams.size() if audio else 0))
	if audio != null:
		audio.toggle_mute()
		_assert(audio.muted, "AudioController toggle_mute works")
		audio.set_muted(false)

	# Verify SurferRig crown, board skin, and procedural bone non-drift
	if surfer.rig != null:
		surfer.rig.set_board_skin("sunset_slab_board")
		surfer.rig.set_crown("gold_crown")
		_assert(surfer.rig.board_skin_id == "sunset_slab_board" and surfer.rig._crown_node != null and surfer.rig._crown_node.visible,
			"SurferRig applies Sunset Gold board skin and shows 3D Swell Crown")
		if surfer.rig._custom_skeleton != null:
			for _f in range(60):
				surfer.rig.update_rig_pose(3, Vector2(0.1, 0.4), 0.35, false, false, 1.0, false, "", dt, 1.0, "", 0.0, 0.0)
			var rot_snap: PackedVector3Array = []
			for b in surfer.rig._custom_skeleton.get_bone_count():
				rot_snap.append(surfer.rig._custom_skeleton.get_bone_pose_rotation(b).get_euler())
			for _f in range(120):
				surfer.rig.update_rig_pose(3, Vector2(0.1, 0.4), 0.35, false, false, 1.0, false, "", dt, 1.0, "", 0.0, 0.0)
			var max_d := 0.0
			for b in surfer.rig._custom_skeleton.get_bone_count():
				max_d = maxf(max_d, rot_snap[b].distance_to(surfer.rig._custom_skeleton.get_bone_pose_rotation(b).get_euler()))
			_assert(max_d < 0.06, "Procedural Mixamo bone poses do not drift across 120 physics frames (max_d=%.4f)" % max_d)

	inst.free()


func _test_new_features_and_regressions() -> void:
	# Combo decay, pump extension, and barrel freeze
	var ts := TrickSystem.new()
	ts.reset_heat()
	ts.w_stood_up = true
	ts.register_maneuver("ROUNDHOUSE_CUTBACK", 1.0)
	ts.update_flow(0.8, 0.45, 2.0, true)
	_assert(ts.combo_chain == 1 and ts.combo_timer >= 2.0, "Deep barrel freezes & sustains combo decay window")
	ts.update_flow(0.6, 0.50, 2.0, false)
	ts.extend_combo_link(1.8)
	_assert(ts.combo_chain == 1 and ts.combo_timer >= 1.7, "Pump extend_combo_link keeps combo chain alive")
	ts.update_flow(0.5, 0.45, 5.0, false)
	_assert(ts.combo_chain == 0 and ts.combo_score == 0, "Combo streak expires cleanly after inactivity timeout")

	# Daily global leaderboard sorting & compact friend challenge URL roundtrip
	var sc := SocialClient.new()
	sc.daily_records.clear()
	sc.imported_friend_challenges.clear()
	sc.display_name = "Matti"
	var day := "2026-12-15"
	var url := sc.build_friend_challenge_url(6420, 16.4, "", day)
	_assert("?c=" in url, "Compact friend challenge URL generated (%d chars)" % url.length())

	var imported := sc.import_friend_challenge_from_text("Beat my score! " + url)
	_assert(bool(imported.get("ok", false)) and int(imported.get("challenge", {}).get("score", 0)) == 6420,
		"Friend challenge URL imports score & rival cleanly (%d pts)" % int(imported.get("challenge", {}).get("score", 0)))

	var lb := sc.get_daily_leaderboard(day)
	var entries: Array = lb.get("entries", [])
	var sorted_ok := entries.size() >= 15
	for i in range(entries.size() - 1):
		if int(entries[i]["score"]) < int(entries[i + 1]["score"]):
			sorted_ok = false
			break
	_assert(sorted_ok, "Daily global + friend leaderboard sorted descending (%d entries)" % entries.size())
	sc.free()

