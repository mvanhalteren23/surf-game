extends SceneTree

## Headless tests for daily missions, XP/levels, personal bests, pause and the results screen.
## Run: godot --headless --script tests/run_progression_tests.gd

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
	print("=== Dawn Patrol Progression & Flow Tests ===")
	# Never touch the player's real save while testing.
	if FileAccess.file_exists(Progression.SAVE_PATH):
		DirAccess.rename_absolute(ProjectSettings.globalize_path(Progression.SAVE_PATH), ProjectSettings.globalize_path(Progression.SAVE_PATH + ".bak"))
	_test_mission_selection()
	_test_mission_progress_and_sweep()
	_test_xp_levels_and_pbs()
	_test_save_roundtrip()
	_test_pause_and_results_flow()
	_test_online_leaderboard_and_offline_crews()
	_test_server_seed_and_clock()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Progression.SAVE_PATH))
	if FileAccess.file_exists(Progression.SAVE_PATH + ".bak"):
		DirAccess.rename_absolute(ProjectSettings.globalize_path(Progression.SAVE_PATH + ".bak"), ProjectSettings.globalize_path(Progression.SAVE_PATH))

	if _failures.is_empty():
		print("=== ALL TESTS PASSED ===")
		quit(0)
	else:
		printerr("=== %d TEST(S) FAILED ===" % _failures.size())
		quit(1)
	return true


func _new_progression() -> Progression:
	var p := Progression.new()
	root.add_child(p)
	p.reset_for_tests()
	return p


func _test_mission_selection() -> void:
	var a := Progression.pick_missions_for_date("2026-12-15")
	var b := Progression.pick_missions_for_date("2026-12-15")
	var same := a.size() == b.size()
	for i in range(mini(a.size(), b.size())):
		same = same and a[i]["id"] == b[i]["id"]
	_assert(a.size() == 3 and same, "Same 3 missions for everyone on the same day")
	var stats := {}
	for m in a:
		stats[m["stat"]] = true
	_assert(stats.size() == 3, "Daily missions cover 3 different goals")
	var differs := false
	for d in ["2026-12-16", "2026-12-17", "2026-12-18", "2026-12-19"]:
		var c := Progression.pick_missions_for_date(d)
		if c[0]["id"] != a[0]["id"] or c[1]["id"] != a[1]["id"] or c[2]["id"] != a[2]["id"]:
			differs = true
	_assert(differs, "Missions rotate across days")
	for m in Progression.MISSION_POOL:
		var label := Progression.describe(m)
		_assert(not label.contains("%"), "Mission text formats cleanly: " + label)


func _test_mission_progress_and_sweep() -> void:
	var p := _new_progression()
	var social := SocialClient.new()
	root.add_child(social)
	var tokens_before := social.retry_tokens
	var ts := TrickSystem.new()
	ts.reset_heat()
	ts.w_stood_up = true
	p.bind(ts, social)
	# Force a known mission set so the test doesn't depend on today's date.
	p._missions = [
		{"id": "airs_3", "text": "Land %d air tricks", "kind": "count", "stat": "AIR", "target": 3},
		{"id": "chain_4", "text": "Link a %dx combo", "kind": "heat_max", "stat": "combo_chain", "target": 4},
		{"id": "wave_65", "text": "Score a %.1f+ wave", "kind": "once", "stat": "wave_score", "target": 6.5},
	]
	p.start_heat()
	var completed: Array[String] = []
	var swept := [false]
	p.mission_completed.connect(func(m: Dictionary) -> void: completed.append(str(m["id"])))
	p.missions_swept.connect(func(_t: int) -> void: swept[0] = true)

	ts.register_maneuver("INDY_GRAB")
	ts.register_maneuver("POWER_CUTBACK")
	_assert(completed.is_empty(), "Missions don't complete early")
	ts.register_maneuver("CHRIST_AIR") # special counts as an air
	ts.register_maneuver("METHOD_AIR")
	_assert("airs_3" in completed, "Air mission completes after 3 airs (special counts)")
	_assert("chain_4" in completed, "Combo mission completes on a 4x chain")
	ts.wave_finalized.emit(5.0, false)
	_assert(not ("wave_65" in completed), "Low wave score does not complete the wave mission")
	ts.wave_finalized.emit(7.1, false)
	_assert("wave_65" in completed and swept[0], "All 3 missions done triggers the sweep")
	_assert(social.retry_tokens == tokens_before + Progression.SWEEP_TOKEN_REWARD, "Sweep grants a retry token")
	ts.register_maneuver("BIG_SPIN")
	_assert(completed.size() == 3, "Completed missions never fire twice")
	_assert(p.get_hud_line().contains("ALL DONE"), "HUD line shows the sweep")
	social.queue_free()
	p.queue_free()


func _test_xp_levels_and_pbs() -> void:
	var p := _new_progression()
	var ts := TrickSystem.new()
	ts.reset_heat()
	var r1 := p.record_heat("DAWN_REEF", 4200, 11.5, ts)
	_assert(bool(r1["is_pb"]) and p.get_pb("DAWN_REEF") == 4200, "First heat sets a personal best")
	var r2 := p.record_heat("DAWN_REEF", 3000, 9.0, ts)
	_assert(not bool(r2["is_pb"]) and int(r2["pb"]) == 4200, "Lower score keeps the old PB")
	var r3 := p.record_heat("DAWN_REEF", 5000, 13.0, ts)
	_assert(bool(r3["is_pb"]) and int(r3["prev_pb"]) == 4200, "Beating the PB reports the old one")
	_assert(p.get_pb("SUNSET_SLAB") == 0, "PBs are tracked per break")
	var levels := [0]
	p.leveled_up.connect(func(_l: int, _t: String, _k: int) -> void: levels[0] += 1)
	var lvl := p.level
	p.add_xp(5000)
	_assert(p.level > lvl and levels[0] == p.level - lvl, "XP levels up and fires once per level")
	_assert(p.xp < Progression.xp_needed_for(p.level), "Leftover XP stays below the next threshold")
	_assert(Progression.xp_for_heat(0, 0.0, false) > 0, "Every heat earns some XP")
	p.queue_free()


func _test_save_roundtrip() -> void:
	var p := _new_progression()
	var ts := TrickSystem.new()
	ts.reset_heat()
	p.record_heat("EMERALD_POINT", 7777, 14.2, ts)
	p.add_xp(400)
	p.save_state()
	var q := Progression.new()
	root.add_child(q)
	_assert(q.get_pb("EMERALD_POINT") == 7777 and q.level == p.level and q.xp == p.xp, "Progress survives an app restart")
	# Corrupt file must not crash or wipe defaults.
	var f := FileAccess.open(Progression.SAVE_PATH, FileAccess.WRITE)
	f.store_string("{not json")
	f.close()
	var z := Progression.new()
	root.add_child(z)
	_assert(z.level == 1 and z.get_pb("EMERALD_POINT") == 0, "Corrupt save falls back to a fresh profile")
	p.queue_free()
	q.queue_free()
	z.queue_free()


func _test_pause_and_results_flow() -> void:
	var packed := load("res://scenes/main_greybox.tscn") as PackedScene
	var inst := packed.instantiate()
	root.add_child(inst)
	var loop := inst as GameLoop
	var surfer := inst.get_node("SurferController") as SurferController
	var hud := inst.get_node("SocialHUD") as SocialHUD
	_assert(loop.progression != null, "GameLoop creates the Progression tracker")
	_assert(hud.process_mode == Node.PROCESS_MODE_ALWAYS and surfer.process_mode == Node.PROCESS_MODE_PAUSABLE,
		"HUD keeps running while gameplay pauses")

	loop.set_paused(true)
	var t0 := loop.time_remaining
	loop._physics_process(1.0)
	_assert(is_equal_approx(loop.time_remaining, t0), "Heat clock stops while paused")
	loop.set_paused(false)
	loop._physics_process(1.0)
	_assert(loop.time_remaining < t0, "Heat clock resumes after unpause")

	loop.heat_duration_sec = 3.0
	loop.start_new_heat()
	surfer.trick_system.w_stood_up = true
	surfer.trick_system.register_maneuver("POWER_CUTBACK")
	for i in range(4):
		loop._physics_process(1.0)
	_assert(loop.awaiting_restart and paused, "Heat end holds on the scorecard instead of starting a new heat underneath")
	_assert(hud._scorecard_panel.visible, "Scorecard is shown after the horn")
	_assert(hud._scorecard_progress.text.contains("XP"), "Scorecard shows XP and missions")
	var t_hold := loop.time_remaining
	loop._physics_process(1.0)
	_assert(is_equal_approx(loop.time_remaining, t_hold), "No clock ticking on the results screen")

	hud._scorecard_panel.visible = false
	hud._process(0.016)
	_assert(not loop.awaiting_restart and not paused and is_equal_approx(loop.time_remaining, 3.0),
		"Closing the scorecard starts a fresh heat")

	hud._daily_panel.visible = true
	hud._process(0.016)
	_assert(paused, "Opening a menu mid-heat pauses play")
	hud._daily_panel.visible = false
	hud._process(0.016)
	_assert(not paused, "Closing the menu resumes play")

	loop.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	_assert(paused and hud._pause_panel.visible, "Backgrounding the app pauses and shows the pause menu")
	hud._pause_panel.visible = false
	hud._process(0.016)
	_assert(not paused, "Resume from the pause menu")

	loop.start_new_heat()
	loop._physics_process(1.0)
	for i in range(4):
		loop._physics_process(1.0)
	_assert(not loop.awaiting_restart, "Zero-score free surf rolls straight into the next heat")
	inst.queue_free()


func _test_online_leaderboard_and_offline_crews() -> void:
	var social := SocialClient.new()
	root.add_child(social)
	var dk := social.get_utc_date_key()
	var offline := social.get_daily_leaderboard(dk)
	_assert(not bool(offline["is_online"]) and int(offline["total_entries"]) >= 15, "Offline shows the practice ladder")
	social._apply_online_daily({
		"date": dk,
		"swellSeed": social.compute_daily_seed(dk),
		"todayBestScore": 5100,
		"dailyLeaderboard": [
			{"name": "RealKai", "score": 9100, "heat": 15.2, "isPlayer": false, "ghostB64": ""},
			{"name": "Me", "score": 5100, "heat": 11.0, "isPlayer": true, "ghostB64": ""},
			{"name": "RealMoana", "score": 3000, "heat": 8.0, "isPlayer": false, "ghostB64": ""},
		],
	})
	var online := social.get_daily_leaderboard(dk)
	var names: Array[String] = []
	for e in online["entries"]:
		names.append(str(e["name"]))
	_assert(bool(online["is_online"]) and "RealKai" in names and not ("Koa_9ft" in names and "MaliaSlabs" in names and "BarrelBandit" in names),
		"Online leaderboard replaces the fake practice ladder")
	_assert(int(online["player_rank"]) == 2, "Player ranked from server best score (#2 of 3)")
	var fails: Array[String] = []
	social.request_failed.connect(func(ep: String, msg: String) -> void: fails.append(ep + ":" + msg))
	social.create_crew("Test")
	social.join_or_fetch_crew("abc")
	_assert(fails.size() == 2 and fails[0].contains("online backend") and fails[1].contains("6 letters"),
		"Crews explain clearly when offline or the code is wrong")
	print("[INFO] seed %s = %d" % ["2026-12-15", social.compute_daily_seed("2026-12-15")])
	social.queue_free()


func _test_server_seed_and_clock() -> void:
	var social := SocialClient.new()
	root.add_child(social)
	social.supabase_url = ""
	var dk := social.get_utc_date_key()
	var local := social.get_daily_seed_info(dk)
	_assert(str(local["source"]) == "local" and int(local["seed"]) == social.compute_daily_seed(dk), "Offline uses the public seed formula")

	# Server says a different (secret) seed and spot for today, and its clock is 3 days ahead.
	var real_now := int(Time.get_unix_time_from_system())
	var server_now := real_now + 3 * 86400
	var server_day := social.get_utc_date_key(server_now)
	social._apply_online_daily({"date": server_day, "serverNow": server_now, "seedMode": "secret", "swellSeed": 123456789, "spotId": "EMERALD_POINT", "dailyLeaderboard": []})
	_assert(social.get_utc_date_key() == server_day, "Today follows the server clock, not the phone's date")
	var info := social.get_daily_seed_info(server_day)
	_assert(str(info["source"]) == "server" and int(info["seed"]) == 123456789 and (info["spot"] as SurfSpotConfig).spot_id == "EMERALD_POINT",
		"Server-issued seed and spot win over the local formula")
	_assert(not social.needs_server_seed(), "No re-fetch needed once today's wave is cached")

	var bad := social.server_days.size()
	social._apply_online_daily({"date": "2099-01-01", "swellSeed": 5, "spotId": "NOT_A_SPOT"})
	_assert(social.server_days.size() == bad, "Unknown spot from the server is ignored")

	var check := social.consume_daily_attempt("free", server_day)
	_assert(bool(check["ok"]) and int(check["swell_seed"]) == 123456789 and str(check["spot_id"]) == "EMERALD_POINT"
		and str(check["seed_source"]) == "server", "Daily try starts on the server's wave")

	# Horn sounds after midnight: the score still lands on the day the try started.
	social.clock_offset_sec += 86400
	social.record_daily_run_score(4321, 10.5, "", "free")
	_assert(int(social.daily_records[server_day]["best_score"]) == 4321, "Run that crosses midnight is scored on its start day")
	social.clock_offset_sec = 0
	social.server_days.clear()
	social._save_daily_state()
	social.queue_free()
