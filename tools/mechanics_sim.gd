extends SceneTree

## Simulated casual player: reacts late (~0.2 s), has imprecise thumbs, and tries a mix of trimming,
## carving, cutbacks, airs and tubes. Prints what ends rides, so mechanics changes can be compared
## with numbers instead of guesses. Runs in REAL time steps: slow motion gives the player more real
## reaction time per game second, exactly as on a phone.
##   godot --headless --script tools/mechanics_sim.gd -- [rides_per_spot]
## (Uses a seeded RNG for the player only; the game's physics stays deterministic.)

const DT := 1.0 / 60.0
const REACTION_TICKS := 12
const MAX_RIDE_TICKS := 60 * 45

var _ran := false


func _process(_d: float) -> bool:
	if _ran:
		return true
	_ran = true
	var args := OS.get_cmdline_user_args()
	var rides := int(args[0]) if args.size() > 0 else 40
	var inst := (load("res://scenes/main_greybox.tscn") as PackedScene).instantiate()
	root.add_child(inst)
	var tot := _blank()
	for spot in ["DAWN_REEF", "EMERALD_POINT", "SUNSET_SLAB"]:
		var st := _blank()
		for i in range(rides):
			_ride(inst, spot, 1000 + i * 77, st)
		_report(spot, st, rides)
		for k in st:
			if k == "ends":
				for r in st["ends"]:
					tot["ends"][r] = int(tot["ends"].get(r, 0)) + int(st["ends"][r])
			else:
				tot[k] += st[k]
	_report("ALL", tot, rides * 3)
	quit()
	return true


func _blank() -> Dictionary:
	return {"ends": {}, "game_t": 0.0, "airs": 0, "landed": 0, "sketchy": 0, "air_real": 0.0, "tubes": 0,
		"tube_try": 0, "tube_clean": 0, "tube_real": 0.0, "score": 0.0, "hazards": 0}


func _report(tag: String, st: Dictionary, n: int) -> void:
	print("== %s: %d rides | avg ride %.1fs | avg score %.0f" % [tag, n, st["game_t"] / n, st["score"] / n])
	print("   airs %d, landed %.0f%%, avg %.2fs real | tube tries %d, got in %d, clean out %d, avg %.2fs real | hazards met %.1f/ride" % [
		st["airs"], 100.0 * st["landed"] / maxf(1, st["airs"]), st["air_real"] / maxf(1, st["airs"]),
		st["tube_try"], st["tubes"], st["tube_clean"], st["tube_real"] / maxf(1, st["tubes"]), float(st["hazards"]) / n])
	var keys: Array = st["ends"].keys()
	keys.sort_custom(func(a, b): return st["ends"][a] > st["ends"][b])
	var parts: Array[String] = []
	for k in keys:
		parts.append("%s %.0f%%" % [k, 100.0 * st["ends"][k] / n])
	print("   ends: " + ", ".join(parts))


func _ride(inst: Node, spot: String, seed_v: int, st: Dictionary) -> void:
	var loop := inst as GameLoop
	var wave := inst.get_node("WaveSurface") as WaveSurface
	var surfer := inst.get_node("SurferController") as SurferController
	var cam := inst.get_node("SurfCamera") as SurfCamera
	var hz := inst.get_node("HazardManager") as HazardManager
	var touch := inst.get_node("TouchLayer/TouchControls") as TouchControls
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	Engine.time_scale = 1.0
	surfer.screen_relative_steering = false
	loop.apply_surf_spot(spot, false)
	surfer.reset_run()
	wave.set_swell_seed(seed_v)
	wave.set_wave_build(1.0)
	wave.reset_time()
	hz.reset_hazards()
	touch.is_stalling = false
	touch.lean_input = 0.0
	touch.steer_input = Vector2.ZERO
	surfer.state = SurferController.State.CARVE
	surfer.trick_system.reset_wave()
	surfer.trick_system.w_stood_up = true
	surfer.wave_z = wave.get_break_z() + 13.0
	surfer.wave_s = 0.45
	surfer.speed_z = 12.5
	surfer.s_vel = 0.0
	surfer.carve_heading = 0.0
	surfer.carve_turn_rate_now = 0.0

	var end := ["TIME_UP"]
	var on_wipe := func(r: String) -> void: end[0] = r
	surfer.wipeout_occurred.connect(on_wipe)
	var start_score: float = surfer.trick_system.total_score
	var hist: Array = []
	var goal := "TRIM"
	var goal_t := 1.0
	var goal_len := 1.0
	var err := Vector2.ZERO
	var prev_state: int = surfer.state
	var air_real := 0.0
	var swiped := false
	var will_trick := false
	var game_t := 0.0
	var seen_haz := {}

	for _i in range(MAX_RIDE_TICKS):
		var dt := DT * Engine.time_scale
		hist.append([surfer.wave_z - wave.get_break_z(), surfer.wave_s, surfer.tube_balance, surfer.lip_launch_ready, surfer.state])
		var seen: Array = hist[maxi(0, hist.size() - 1 - REACTION_TICKS)]
		var rel: float = seen[0]
		var s: float = seen[1]
		match surfer.state:
			SurferController.State.CARVE:
				goal_t -= DT
				if goal_t <= 0.0:
					err = Vector2(rng.randfn(0.0, 0.14), rng.randfn(0.0, 0.14))
					var u := rng.randf()
					if rel < 5.0 and goal != "TUBE":
						goal = "RUN"
					elif rel > 21.0:
						goal = "CUTBACK"
					elif u < 0.30:
						goal = "AIR"
					elif u < 0.55:
						goal = "SNAP"
					elif u < 0.72:
						goal = "CUTBACK"
					elif u < 0.86:
						goal = "TUBE"
						st["tube_try"] += 1
					else:
						goal = "TRIM"
					goal_len = {"AIR": 2.2, "SNAP": 1.3, "CUTBACK": 1.3, "TUBE": 3.5, "TRIM": 1.0, "RUN": 0.9}[goal]
					goal_t = goal_len
				var prog := 1.0 - goal_t / goal_len
				var steer := Vector2.ZERO
				var lean := 0.0
				match goal:
					"TRIM":
						steer = Vector2(0.7, clampf((0.48 - s) * 2.5, -0.7, 0.7))
					"RUN":
						steer = Vector2(0.8, clampf((0.45 - s) * 2.5, -0.7, 0.7))
						lean = 1.0
					"SNAP":
						steer = Vector2(0.5, -0.8) if prog < 0.35 else (Vector2(0.35, 0.9) if prog < 0.75 else Vector2(0.4, -0.9))
						lean = 0.3
					"CUTBACK":
						steer = Vector2(-0.9, 0.35) if prog < 0.55 else Vector2(0.9, 0.0)
					"AIR":
						steer = Vector2(0.6, -0.7) if prog < 0.22 else Vector2(0.45, 0.85)
						lean = 0.6
						if bool(seen[3]):
							surfer._on_swipe_up()
					"TUBE":
						steer = Vector2(0.4, clampf((0.45 - s) * 2.5, -0.7, 0.7))
						lean = -1.0 if rel > 6.0 else -0.4
				touch.steer_input = (steer + err).limit_length(1.0)
				touch.lean_input = lean
			SurferController.State.BARREL:
				var see_b: float = seen[2] if int(seen[4]) == SurferController.State.BARREL else 0.0
				touch.steer_input = Vector2(clampf(-see_b * 1.5 + err.x * 0.6, -1.0, 1.0), 0.0)
				touch.lean_input = clampf((3.5 - rel) * 0.45, -0.5, 1.0)
				st["tube_real"] += DT
			SurferController.State.AIR:
				air_real += DT
				# The thumb stays where it was for a moment, then does its own imprecise thing.
				if air_real > 0.25 and not swiped:
					swiped = true
					touch.steer_input = Vector2(err.x, 0.0)
					if will_trick:
						surfer._on_trick_swiped(Vector2.RIGHT, ["SPIN_360", "INDY_GRAB", "TAIL_GRAB", "ALLEY_OOP"][rng.randi() % 4])
			_:
				break
		wave._physics_process(dt)
		surfer._physics_process(dt)
		cam._physics_process(dt)
		hz._physics_process(dt)
		game_t += dt
		for h in hz.get_active_hazard_positions():
			if absf(float(h["z"]) - surfer.wave_z) < 6.0:
				seen_haz[h["slot"]] = true
		if surfer.state != prev_state:
			if surfer.state == SurferController.State.AIR:
				st["airs"] += 1
				air_real = 0.0
				swiped = false
				will_trick = rng.randf() < 0.65
			elif prev_state == SurferController.State.AIR:
				st["air_real"] += air_real
				if surfer.state == SurferController.State.CARVE:
					st["landed"] += 1
				goal_t = 0.0
			if surfer.state == SurferController.State.BARREL:
				st["tubes"] += 1
			elif prev_state == SurferController.State.BARREL and surfer.state == SurferController.State.CARVE:
				st["tube_clean"] += 1
				goal_t = 0.0
			prev_state = surfer.state
		if surfer.state == SurferController.State.WIPEOUT:
			break
		if surfer.state == SurferController.State.PADDLE:
			end[0] = "RODE_IT_IN"
			break
	surfer.wipeout_occurred.disconnect(on_wipe)
	st["ends"][end[0]] = int(st["ends"].get(end[0], 0)) + 1
	st["game_t"] += game_t
	st["score"] += maxf(0.0, float(surfer.trick_system.total_score) - start_score)
	st["hazards"] += seen_haz.size()
	Engine.time_scale = 1.0
