class_name GameLoop
extends Node3D

signal spot_changed(spot: SurfSpotConfig)
signal daily_run_completed(score: int, heat_total: float, spot_id: String, ghost_b64: String)
signal daily_scorecard_ready(report: Dictionary)
signal pause_changed(is_paused: bool)
signal heat_started

@export var heat_duration_sec: float = 90.0
## Title screen on launch. Skipped automatically in headless runs (tests, CI).
@export var show_start_menu_on_launch: bool = true

@onready var world_env: WorldEnvironment = $WorldEnvironment
@onready var sun_light: DirectionalLight3D = $DirectionalLight3D
@onready var wave_surface: WaveSurface = $WaveSurface
@onready var wave_mesh: WaveMesh = $WaveMesh
@onready var coastal_backdrop: CoastalBackdrop = get_node_or_null("CoastalBackdrop") as CoastalBackdrop
@onready var hazard_manager: HazardManager = $HazardManager
@onready var surfer: SurferController = $SurferController
@onready var ghost_recorder: GhostRecorder = $GhostRecorder
@onready var multi_ghost: MultiGhostManager = get_node_or_null("MultiGhostManager") as MultiGhostManager
@onready var social_client: SocialClient = $SocialClient
@onready var tuner_hud: TunerHUD = $TunerHUD

var current_spot: SurfSpotConfig = SurfSpotConfig.get_spot("DAWN_REEF")
var is_daily_challenge_mode: bool = false
var active_attempt_source: String = "free"
var time_remaining: float = 90.0
var _heat_timer: float = 0.0
var _best_score: int = 0
var _heat_start_rank: int = 0
## True after the horn while the scorecard is up; the next heat waits for the player.
var awaiting_restart: bool = false
## Daily missions, XP and personal bests.
var progression: Progression
## True while the title screen is up (gameplay paused behind it).
var in_start_menu: bool = false
var start_menu: StartMenu
## Guided first wave (paddle -> pop-up -> carve -> stall). The heat clock waits while it runs.
var guided_wave: GuidedWave

# Gameplay nodes frozen while paused or showing results. HUD layers keep running.
const _GAMEPLAY_NODES: Array[String] = [
	"WaveSurface", "WaveMesh", "HazardManager", "SurferController", "SurfCamera",
	"GhostRecorder", "MultiGhostManager", "AudioController", "TouchLayer", "GuidedWave",
]
const _ALWAYS_NODES: Array[String] = ["TunerHUD", "SocialHUD", "SocialClient"]


func _ready() -> void:
	# The root keeps processing while paused so menus, banners and the pause button work;
	# gameplay children are explicitly pausable.
	process_mode = Node.PROCESS_MODE_ALWAYS
	for n in _GAMEPLAY_NODES:
		var node := get_node_or_null(n)
		if node != null:
			node.process_mode = Node.PROCESS_MODE_PAUSABLE
	for n in _ALWAYS_NODES:
		var node := get_node_or_null(n)
		if node != null:
			node.process_mode = Node.PROCESS_MODE_ALWAYS

	progression = get_node_or_null("Progression") as Progression
	if progression == null:
		progression = Progression.new()
		progression.name = "Progression"
		progression.process_mode = Node.PROCESS_MODE_ALWAYS
		add_child(progression)
	if surfer != null:
		progression.bind(surfer.trick_system, social_client)
	if tuner_hud != null:
		progression.mission_completed.connect(func(m: Dictionary) -> void:
			tuner_hud.show_banner("MISSION COMPLETE: %s  +%d XP" % [str(m.get("label", "")).to_upper(), Progression.MISSION_XP], Color(0.55, 1.0, 0.62), 2.8)
		)
		progression.missions_swept.connect(func(tokens: int) -> void:
			tuner_hud.show_banner("ALL 3 MISSIONS DONE! +%d RETRY TOKEN" % tokens, Color(1.0, 0.86, 0.30), 3.2)
		)
		progression.leveled_up.connect(func(lvl: int, title: String, tokens: int) -> void:
			var extra := ("  +%d RETRY TOKEN" % tokens) if tokens > 0 else ""
			tuner_hud.show_banner("LEVEL UP! LV %d %s%s" % [lvl, title, extra], Color(0.60, 0.90, 1.0), 3.0)
		)

	if OS.has_feature("web") and sun_light != null:
		sun_light.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
		sun_light.directional_shadow_max_distance = 55.0
	if tuner_hud != null:
		tuner_hud.reset_heat_requested.connect(start_new_heat)
	if social_client != null:
		if social_client.has_signal("cosmetics_changed"):
			social_client.cosmetics_changed.connect(_apply_saved_cosmetics)
		if social_client.has_signal("friend_challenge_loaded"):
			social_client.friend_challenge_loaded.connect(_on_friend_challenge_loaded)
		_apply_saved_cosmetics()
		var web_ch := social_client.check_web_url_challenge()
		if not web_ch.is_empty() and tuner_hud != null:
			tuner_hud.show_banner("FRIEND CHALLENGE: BEAT %s'S %d PTS!" % [str(web_ch.get("name", "FRIEND")).to_upper(), int(web_ch.get("score", 0))], Color(0.45, 0.98, 0.82), 3.6)

	apply_surf_spot("DAWN_REEF", false)
	start_new_heat()
	if show_start_menu_on_launch and DisplayServer.get_name() != "headless":
		open_first_screen()


## What the player sees on launch. A first launch (no save) goes straight into the guided wave,
## paddling within seconds; everyone else gets the title screen.
func open_first_screen() -> void:
	if progression != null and progression.needs_guided_wave():
		start_guided_wave()
	else:
		show_start_menu()


## Pauses gameplay and shows the title screen.
func show_start_menu() -> void:
	if start_menu == null:
		start_menu = StartMenu.new()
		start_menu.name = "StartMenu"
		start_menu.setup(self)
		add_child(start_menu)
		start_menu.surf_pressed.connect(_on_menu_surf)
		start_menu.daily_pressed.connect(_on_menu_daily)
		start_menu.guided_pressed.connect(start_guided_wave)
	in_start_menu = true
	awaiting_restart = false
	start_menu.open()
	_set_hud_visible(false)
	if is_inside_tree():
		get_tree().paused = true
	Engine.time_scale = 1.0


func hide_start_menu() -> void:
	in_start_menu = false
	if start_menu != null:
		start_menu.close()
	_set_hud_visible(true)


func _set_hud_visible(v: bool) -> void:
	for n in ["TunerHUD", "SocialHUD", "TouchLayer"]:
		var layer := get_node_or_null(n) as CanvasLayer
		if layer != null:
			layer.visible = v
	if guided_wave != null:
		guided_wave.visible = v and guided_wave.active


## Starts (or replays) the guided first wave at Dawn Reef. One prompt at a time; the heat
## clock is held until it is finished or skipped.
func start_guided_wave() -> void:
	is_daily_challenge_mode = false
	apply_surf_spot("DAWN_REEF", false)
	start_new_heat()
	if guided_wave == null:
		guided_wave = GuidedWave.new()
		add_child(guided_wave)
		guided_wave.finished.connect(_on_guided_wave_finished)
	guided_wave.begin(surfer)
	if tuner_hud != null:
		tuner_hud.set_prompt_suppressed(true)


func is_guided_wave_active() -> bool:
	return guided_wave != null and guided_wave.active


func _cancel_guided_wave() -> void:
	if is_guided_wave_active():
		guided_wave.cancel()
	if tuner_hud != null:
		tuner_hud.set_prompt_suppressed(false)


func _on_guided_wave_finished(skipped: bool) -> void:
	if progression != null:
		progression.mark_guided_wave_done()
	if tuner_hud != null:
		tuner_hud.set_prompt_suppressed(false)
		tuner_hud.show_banner("GUIDED WAVE SKIPPED — HEAT ON!" if skipped else "NICE! YOU'RE A SURFER NOW — HEAT ON!", Color(0.55, 1.0, 0.72), 2.8)
	# The full 90 seconds start now.
	_heat_timer = 0.0
	time_remaining = heat_duration_sec


func _on_menu_surf(spot_id: String) -> void:
	_cancel_guided_wave()
	hide_start_menu()
	is_daily_challenge_mode = false
	apply_surf_spot(spot_id, true)


func _on_menu_daily() -> void:
	_cancel_guided_wave()
	hide_start_menu()
	var social_hud := get_node_or_null("SocialHUD")
	if social_hud != null and social_hud.has_method("open_daily_panel"):
		social_hud.open_daily_panel()
	else:
		start_new_heat()


func _physics_process(delta: float) -> void:
	if awaiting_restart or get_tree().paused:
		return
	# Engine.time_scale slow-mo also slows the heat clock, matching what the player sees.
	_heat_timer += delta
	time_remaining = maxf(0.0, heat_duration_sec - _heat_timer)
	if progression != null and surfer != null:
		progression.tick_live(surfer.trick_system)
	if is_guided_wave_active():
		# No clock pressure while learning: the heat starts when the guide ends.
		_heat_timer = 0.0
		time_remaining = heat_duration_sec
		return
	if _heat_timer >= heat_duration_sec:
		_end_heat_and_wait()


func _notification(what: int) -> void:
	# Phone backgrounded / app switched: stop the clock so a daily try isn't burned.
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED:
		if is_inside_tree() and not awaiting_restart:
			set_paused(true)


## Pauses or resumes gameplay (wave, surfer, hazards, ghosts, audio). Menus keep working.
func set_paused(p: bool) -> void:
	if not is_inside_tree():
		return
	if get_tree().paused == p:
		return
	get_tree().paused = p
	if p:
		Engine.time_scale = 1.0
	pause_changed.emit(p)


func is_paused() -> bool:
	return is_inside_tree() and get_tree().paused


func _end_heat_and_wait() -> void:
	var shown := _finish_heat()
	if shown:
		awaiting_restart = true
		if is_inside_tree():
			get_tree().paused = true
	else:
		start_new_heat()


## Called by the scorecard's SURF AGAIN (and any menu that leaves the results screen).
func continue_after_results() -> void:
	if awaiting_restart:
		start_new_heat()


func _apply_saved_cosmetics() -> void:
	if social_client == null or surfer == null:
		return
	surfer.set_outfit_type(social_client.equipped_outfit as SurferRig.OutfitType)
	surfer.set_board_type(social_client.equipped_board_type as SurferController.BoardType)
	if surfer.rig != null:
		surfer.rig.set_board_skin(social_client.equipped_board_skin)
		surfer.rig.set_crown(social_client.equipped_crown)


func _on_friend_challenge_loaded(ch: Dictionary) -> void:
	if is_daily_challenge_mode:
		_spawn_rivals_for_heat()
	if tuner_hud != null and not ch.is_empty():
		tuner_hud.show_banner("CHALLENGE READY: %s (%d PTS)" % [str(ch.get("name", "FRIEND")).to_upper(), int(ch.get("score", 0))], Color(0.45, 0.98, 0.82), 3.0)


func apply_surf_spot(spot_id: String, restart_heat: bool = true) -> void:
	current_spot = SurfSpotConfig.get_spot(spot_id)
	if wave_surface != null:
		wave_surface.apply_spot(current_spot)
	if wave_mesh != null:
		wave_mesh.apply_spot_palette(current_spot)
	if coastal_backdrop != null:
		coastal_backdrop.apply_spot_theme(current_spot)
	if hazard_manager != null:
		hazard_manager.apply_spot(current_spot)
	if sun_light != null:
		sun_light.light_color = current_spot.sun_color
		sun_light.light_energy = current_spot.sun_energy
		sun_light.rotation_degrees = Vector3(current_spot.sun_pitch_deg, -105.0, 0.0)
	if world_env != null and world_env.environment != null:
		world_env.environment.fog_light_color = current_spot.fog_color
		world_env.environment.fog_density = current_spot.fog_density
		if world_env.environment.sky != null and world_env.environment.sky.sky_material is PanoramaSkyMaterial:
			(world_env.environment.sky.sky_material as PanoramaSkyMaterial).energy_multiplier = current_spot.sky_energy

	spot_changed.emit(current_spot)
	if restart_heat:
		is_daily_challenge_mode = false
		start_new_heat()


func start_daily_challenge_run(attempt_source: String = "free") -> Dictionary:
	if social_client == null:
		return {"ok": false, "error": "Social client unavailable"}
	var check := social_client.consume_daily_attempt(attempt_source)
	if not bool(check.get("ok", false)):
		return check

	_cancel_guided_wave()
	is_daily_challenge_mode = true
	active_attempt_source = attempt_source
	var day_seed: int = int(check.get("swell_seed", 20261214))
	var day_spot_id: String = str(check.get("spot_id", "DAWN_REEF"))
	if wave_surface != null:
		wave_surface.set_swell_seed(day_seed)
	apply_surf_spot(day_spot_id, false)
	var pre_lb := social_client.get_daily_leaderboard()
	_heat_start_rank = int(pre_lb.get("player_rank", 0))
	start_new_heat()
	if tuner_hud != null:
		tuner_hud.show_banner(
			"DAILY WAVE — %s (TRY %d/3)" % [current_spot.display_name.to_upper(), int(check.get("attempt_number", 1))],
			Color(1.0, 0.88, 0.30),
			3.0
		)
	return check


func finish_heat_early() -> void:
	if _heat_timer < 1.0 or awaiting_restart:
		return
	_end_heat_and_wait()


func start_new_heat() -> void:
	if in_start_menu:
		hide_start_menu()
	awaiting_restart = false
	if is_inside_tree() and get_tree().paused:
		get_tree().paused = false
		pause_changed.emit(false)
	_heat_timer = 0.0
	time_remaining = heat_duration_sec
	if wave_surface != null:
		wave_surface.reset_time()
	if hazard_manager != null:
		hazard_manager.reset_hazards()
	if surfer != null:
		surfer.reset_run()
	_best_score = progression.get_pb(current_spot.spot_id) if progression != null else 0
	if progression != null:
		progression.start_heat()
	if ghost_recorder != null:
		var saved_b64 := ghost_recorder.load_local_best(_ghost_path())
		if not saved_b64.is_empty():
			var seed_check := wave_surface.swell_seed if wave_surface != null else -1
			ghost_recorder.start_playback_from_base64(saved_b64, seed_check)
		ghost_recorder.start_recording()
	_spawn_rivals_for_heat()
	heat_started.emit()


## Best-ghost file per break + swell, so a daily wave never replays a ghost from a different wave.
func get_best_ghost_path() -> String:
	return _ghost_path()


func _ghost_path() -> String:
	var seed_val := wave_surface.swell_seed if wave_surface != null else 0
	return "user://best_ghost_%s_%d.b64" % [current_spot.spot_id.to_lower(), seed_val]


func _spawn_rivals_for_heat() -> void:
	if multi_ghost == null or social_client == null:
		return
	var lb := social_client.get_daily_leaderboard()
	var entries: Array = lb.get("entries", [])
	var chosen: Array[Dictionary] = []
	for e in entries:
		if bool(e.get("is_friend", false)) and chosen.size() < 2:
			chosen.append(e)
	var target := social_client.get_next_rival_target(0)
	if bool(target.get("has_target", false)):
		var already := false
		for c in chosen:
			if str(c.get("name", "")) == str(target.get("name", "")):
				already = true
				break
		if not already:
			chosen.append(target)
	for e in entries:
		if chosen.size() >= 3:
			break
		if bool(e.get("is_player", false)):
			continue
		var dup := false
		for c in chosen:
			if str(c.get("name", "")) == str(e.get("name", "")):
				dup = true
				break
		if not dup:
			chosen.append(e)
	var seed_check := wave_surface.swell_seed if wave_surface != null else -1
	multi_ghost.spawn_pacer_rivals(chosen, seed_check)


## Ends the heat and emits the scorecard. Returns true when the scorecard should be shown.
func _finish_heat() -> bool:
	if ghost_recorder == null or surfer == null:
		return false
	surfer.finalize_active_wave()
	var final_score := surfer.total_score
	var b64 := ghost_recorder.stop_recording(final_score)
	if final_score > _best_score and not b64.is_empty():
		_best_score = final_score
		ghost_recorder.save_local_best(b64, _ghost_path())
		if tuner_hud != null:
			tuner_hud.show_banner("HEAT COMPLETE! NEW BEST: %d PTS (%.2f/20)" % [final_score, surfer.heat_total], Color(1.0, 0.85, 0.25), 3.2)
	var prog_report := {}
	if progression != null:
		prog_report = progression.record_heat(current_spot.spot_id, final_score, surfer.heat_total, surfer.trick_system)

	var was_daily := is_daily_challenge_mode
	var summary := {}
	var lb := {}
	if was_daily:
		is_daily_challenge_mode = false
		if social_client != null:
			summary = social_client.record_daily_run_score(final_score, surfer.heat_total, b64, active_attempt_source)
			lb = social_client.get_daily_leaderboard()
		daily_run_completed.emit(final_score, surfer.heat_total, current_spot.spot_id, b64)
	elif social_client != null:
		summary = social_client.get_daily_challenge_summary()
		lb = social_client.get_daily_leaderboard()

	var report := {
		"is_daily": was_daily,
		"score": final_score,
		"heat_total": surfer.heat_total,
		"spot_id": current_spot.spot_id,
		"spot_name": current_spot.display_name,
		"best_combo_score": surfer.trick_system.best_combo_score,
		"best_combo_chain": surfer.trick_system.best_combo_chain,
		"longest_barrel_sec": surfer.trick_system.longest_barrel_sec,
		"prev_rank": _heat_start_rank,
		"rank": int(lb.get("player_rank", 0)),
		"total_entries": int(lb.get("total_entries", 0)),
		"next_rival": social_client.get_next_rival_target(final_score) if social_client != null else {},
		"summary": summary,
		"progression": prog_report,
	}
	daily_scorecard_ready.emit(report)
	return was_daily or final_score > 0
