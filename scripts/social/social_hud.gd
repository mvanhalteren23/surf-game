class_name SocialHUD
extends CanvasLayer

## Bottom-right Daily Wave Challenge, Share, and Surf Crew HUD.
## Displays today's rotating surf spot, remaining tries out of 3 (1 free / 1 ad / retry tokens),
## Weekly Median score, Monthly Top-2 weekly total, and unlocked crowns/skins.

@export var social_client: SocialClient
@export var surfer: SurferController
@export var multi_ghost: MultiGhostManager
@export var tuner_hud: TunerHUD

var _game_loop: GameLoop
var _crew_panel: PanelContainer
var _daily_panel: PanelContainer
var _scorecard_panel: PanelContainer
var _crew_code_input: LineEdit
var _crew_status_label: Label
var _board_label: Label
var _end_run_btn: Button

# Daily Challenge modal widgets
var _handle_input: LineEdit
var _challenge_input: LineEdit
var _daily_header_label: Label
var _daily_stats_label: Label
var _daily_lb_label: Label
var _daily_prizes_label: Label
var _daily_status_label: Label
var _btn_free_try: Button
var _btn_ad_try: Button
var _btn_token_try: Button
var _btn_gold_board: Button
var _btn_crown: Button

# Scorecard widgets
var _scorecard_title: Label
var _scorecard_body: Label
var _scorecard_progress: Label
var _scorecard_xp_bar: ProgressBar

# Pause overlay
var _pause_btn: Button
var _pause_panel: PanelContainer
var _pause_info: Label


func _ready() -> void:
	layer = 11
	_game_loop = get_parent() as GameLoop
	if social_client == null:
		social_client = get_parent().get_node_or_null("SocialClient") as SocialClient
	if surfer == null:
		surfer = get_parent().get_node_or_null("SurferController") as SurferController
	if multi_ghost == null:
		multi_ghost = get_parent().get_node_or_null("MultiGhostManager") as MultiGhostManager
	if tuner_hud == null:
		tuner_hud = get_parent().get_node_or_null("TunerHUD") as TunerHUD

	_build_ui()
	if social_client != null:
		social_client.crew_loaded.connect(_on_crew_loaded)
		social_client.request_failed.connect(_on_request_failed)
		social_client.daily_state_changed.connect(_refresh_daily_panel)
		social_client.prize_unlocked.connect(_on_prize_unlocked)
		if social_client.has_signal("friend_challenge_loaded"):
			social_client.friend_challenge_loaded.connect(func(_ch: Dictionary) -> void:
				_refresh_daily_panel(social_client.get_daily_challenge_summary())
			)
		_refresh_daily_panel(social_client.get_daily_challenge_summary())
	if _game_loop != null and _game_loop.has_signal("daily_scorecard_ready"):
		_game_loop.daily_scorecard_ready.connect(show_post_run_scorecard)
	if _game_loop != null and _game_loop.has_signal("pause_changed"):
		_game_loop.pause_changed.connect(_on_pause_changed)


func _process(_delta: float) -> void:
	if _game_loop == null:
		return
	if _game_loop.in_start_menu:
		return
	if _end_run_btn != null:
		_end_run_btn.visible = _game_loop.is_daily_challenge_mode and not _game_loop.awaiting_restart
	var any_open := _any_panel_open()
	if _game_loop.awaiting_restart:
		# Leaving the results screen by any route (Surf Again, Close, starting a daily try) starts the next heat.
		if not any_open:
			_game_loop.continue_after_results()
		return
	# Any open menu freezes the heat clock; closing the last menu resumes surfing.
	if _game_loop.is_paused() != any_open:
		_game_loop.set_paused(any_open)


func _any_panel_open() -> bool:
	for p in [_scorecard_panel, _daily_panel, _crew_panel, _pause_panel]:
		if p != null and p.visible:
			return true
	return false


func _on_pause_changed(is_paused: bool) -> void:
	# Paused from outside the HUD (phone backgrounded): show the pause menu so it's obvious.
	if is_paused and not _any_panel_open() and _game_loop != null and not _game_loop.awaiting_restart and not _game_loop.in_start_menu:
		_show_pause_menu()


## Opens the Daily Wave panel (used by the start menu).
func open_daily_panel() -> void:
	_pause_panel.visible = false
	_crew_panel.visible = false
	_scorecard_panel.visible = false
	_daily_panel.visible = true
	if social_client != null:
		_refresh_daily_panel(social_client.get_daily_challenge_summary())


func _show_pause_menu() -> void:
	if _pause_panel == null:
		return
	_daily_panel.visible = false
	_crew_panel.visible = false
	var lines: Array[String] = []
	if _game_loop != null and _game_loop.progression != null:
		var pr := _game_loop.progression
		lines.append("LV %d %s  •  %d / %d XP" % [pr.level, pr.get_title(), pr.xp, Progression.xp_needed_for(pr.level)])
		lines.append("")
		lines.append("TODAY'S MISSIONS")
		for m in pr.get_missions():
			lines.append(_mission_row(m))
		lines.append("")
		lines.append("Personal best here: %d pts" % pr.get_pb(_game_loop.current_spot.spot_id))
	_pause_info.text = "\n".join(lines)
	_pause_panel.visible = true


func _mission_row(m: Dictionary) -> String:
	var mark := "✔" if bool(m.get("done", false)) else "•"
	var prog := ""
	if not bool(m.get("done", false)):
		if str(m.get("stat", "")) == "barrel_sec" or str(m.get("stat", "")) == "wave_score":
			prog = "  (best %.1f)" % float(m.get("progress", 0.0))
		elif float(m.get("target", 1.0)) > 1.0:
			prog = "  (%d/%d)" % [int(m.get("progress", 0.0)), int(m.get("target", 1.0))]
	return "%s %s%s" % [mark, str(m.get("label", "")), prog]


func _build_ui() -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	var win_sz := DisplayServer.window_get_size()
	var safe := DisplayServer.get_display_safe_area()
	var right_pad := 24.0
	var bot_pad := 20.0
	if win_sz.x > 0 and win_sz.y > 0 and safe.size.x > 0 and safe.size.y > 0:
		var vp := get_viewport().get_visible_rect().size
		right_pad = maxf(24.0, float(win_sz.x - (safe.position.x + safe.size.x)) * (vp.x / float(win_sz.x)) + 12.0)
		bot_pad = maxf(20.0, float(win_sz.y - (safe.position.y + safe.size.y)) * (vp.y / float(win_sz.y)) + 10.0)

	var bar := HBoxContainer.new()
	bar.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	bar.offset_left = -(right_pad + 492.0)
	bar.offset_right = -right_pad
	bar.offset_top = -(bot_pad + 52.0)
	bar.offset_bottom = -bot_pad
	bar.alignment = BoxContainer.ALIGNMENT_END
	bar.add_theme_constant_override("separation", 6)
	root.add_child(bar)

	_pause_btn = Button.new()
	_pause_btn.text = "II"
	_pause_btn.tooltip_text = "Pause"
	_pause_btn.custom_minimum_size = Vector2(52, 48)
	_pause_btn.add_theme_font_size_override("font_size", 16)
	_pause_btn.pressed.connect(func() -> void:
		if _pause_panel.visible:
			_pause_panel.visible = false
		elif _game_loop != null and not _game_loop.awaiting_restart:
			_show_pause_menu()
	)
	bar.add_child(_pause_btn)

	var daily_btn := Button.new()
	daily_btn.text = "DAILY"
	daily_btn.modulate = Color(1.0, 0.90, 0.42)
	daily_btn.custom_minimum_size = Vector2(88, 48)
	daily_btn.add_theme_font_size_override("font_size", 14)
	daily_btn.pressed.connect(func() -> void:
		_pause_panel.visible = false
		_crew_panel.visible = false
		_scorecard_panel.visible = false
		_daily_panel.visible = not _daily_panel.visible
		if _daily_panel.visible and social_client != null:
			_refresh_daily_panel(social_client.get_daily_challenge_summary())
	)
	bar.add_child(daily_btn)

	_end_run_btn = Button.new()
	_end_run_btn.text = "FINISH"
	_end_run_btn.visible = false
	_end_run_btn.modulate = Color(0.45, 0.98, 0.72)
	_end_run_btn.custom_minimum_size = Vector2(78, 48)
	_end_run_btn.add_theme_font_size_override("font_size", 14)
	_end_run_btn.pressed.connect(func() -> void:
		if _game_loop != null:
			_game_loop.finish_heat_early()
	)
	bar.add_child(_end_run_btn)

	var share_btn := Button.new()
	share_btn.text = "SHARE"
	share_btn.custom_minimum_size = Vector2(76, 48)
	share_btn.add_theme_font_size_override("font_size", 14)
	share_btn.pressed.connect(_on_share_run)
	bar.add_child(share_btn)

	var wipeout_btn := Button.new()
	wipeout_btn.text = "WIPEOUT"
	wipeout_btn.custom_minimum_size = Vector2(76, 48)
	wipeout_btn.add_theme_font_size_override("font_size", 14)
	wipeout_btn.pressed.connect(_on_share_wipeout)
	bar.add_child(wipeout_btn)

	var crew_btn := Button.new()
	crew_btn.text = "CREW"
	crew_btn.custom_minimum_size = Vector2(68, 48)
	crew_btn.add_theme_font_size_override("font_size", 14)
	crew_btn.pressed.connect(func() -> void:
		_pause_panel.visible = false
		_daily_panel.visible = false
		_scorecard_panel.visible = false
		_crew_panel.visible = not _crew_panel.visible
	)
	bar.add_child(crew_btn)

	_build_daily_panel(root)
	_build_crew_panel(root)
	_build_scorecard_panel(root)
	_build_pause_panel(root)


func _build_pause_panel(root: Control) -> void:
	_pause_panel = PanelContainer.new()
	_pause_panel.visible = false
	_pause_panel.set_anchors_preset(Control.PRESET_CENTER)
	_pause_panel.offset_left = -230
	_pause_panel.offset_right = 230
	_pause_panel.offset_top = -190
	_pause_panel.offset_bottom = 190
	_pause_panel.add_theme_stylebox_override("panel", _make_panel_bg())
	root.add_child(_pause_panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	_pause_panel.add_child(vbox)

	var title := Label.new()
	title.text = "PAUSED"
	title.add_theme_font_size_override("font_size", 20)
	title.add_theme_color_override("font_color", Color(0.70, 0.94, 1.0))
	vbox.add_child(title)

	_pause_info = Label.new()
	_pause_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_pause_info.add_theme_font_size_override("font_size", 14)
	_pause_info.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(_pause_info)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var resume := Button.new()
	resume.text = "RESUME"
	resume.custom_minimum_size = Vector2(0, 46)
	resume.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	resume.pressed.connect(func() -> void: _pause_panel.visible = false)
	row.add_child(resume)

	var restart := Button.new()
	restart.text = "RESTART HEAT"
	restart.custom_minimum_size = Vector2(0, 46)
	restart.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	restart.pressed.connect(func() -> void:
		_pause_panel.visible = false
		if _game_loop != null:
			# A daily try can't be restarted for free; finish it so it is scored instead.
			if _game_loop.is_daily_challenge_mode:
				_game_loop.finish_heat_early()
			else:
				_game_loop.start_new_heat()
	)
	row.add_child(restart)
	vbox.add_child(row)

	var menu := Button.new()
	menu.text = "MAIN MENU"
	menu.custom_minimum_size = Vector2(0, 42)
	menu.pressed.connect(func() -> void:
		_pause_panel.visible = false
		if _game_loop != null:
			# A daily try is scored, not abandoned: finish it (scorecard) instead of quitting out.
			if _game_loop.is_daily_challenge_mode:
				_game_loop.finish_heat_early()
			else:
				_game_loop.show_start_menu()
	)
	vbox.add_child(menu)


func _build_daily_panel(root: Control) -> void:
	_daily_panel = PanelContainer.new()
	_daily_panel.visible = false
	_daily_panel.set_anchors_preset(Control.PRESET_CENTER)
	_daily_panel.offset_left = -290
	_daily_panel.offset_right = 290
	_daily_panel.offset_top = -275
	_daily_panel.offset_bottom = 275
	_daily_panel.add_theme_stylebox_override("panel", _make_panel_bg())
	root.add_child(_daily_panel)

	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_daily_panel.add_child(scroll)

	var vbox := VBoxContainer.new()
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", 8)
	scroll.add_child(vbox)

	var title := Label.new()
	title.text = "DAILY WAVE CHALLENGE & LADDER"
	title.add_theme_font_size_override("font_size", 17)
	title.add_theme_color_override("font_color", Color(1.0, 0.88, 0.35))
	vbox.add_child(title)

	# Player handle + Save row
	var handle_row := HBoxContainer.new()
	handle_row.add_theme_constant_override("separation", 6)
	_handle_input = LineEdit.new()
	_handle_input.placeholder_text = "Surfer Handle"
	_handle_input.max_length = 16
	_handle_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	handle_row.add_child(_handle_input)

	var save_handle := Button.new()
	save_handle.text = "SAVE NAME"
	save_handle.pressed.connect(func() -> void:
		if social_client != null:
			social_client.set_display_name(_handle_input.text)
			_daily_status_label.text = "Saved surfer handle: %s" % social_client.display_name
	)
	handle_row.add_child(save_handle)
	vbox.add_child(handle_row)

	_daily_header_label = Label.new()
	_daily_header_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_daily_header_label.add_theme_font_size_override("font_size", 14)
	vbox.add_child(_daily_header_label)

	_daily_stats_label = Label.new()
	_daily_stats_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_daily_stats_label.add_theme_font_size_override("font_size", 13)
	_daily_stats_label.add_theme_color_override("font_color", Color(0.76, 0.94, 0.98))
	vbox.add_child(_daily_stats_label)

	_daily_lb_label = Label.new()
	_daily_lb_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_daily_lb_label.add_theme_font_size_override("font_size", 13)
	_daily_lb_label.add_theme_color_override("font_color", Color(0.92, 0.96, 1.0))
	vbox.add_child(_daily_lb_label)

	# Friend Challenge Copy / Import
	var ch_row := HBoxContainer.new()
	ch_row.add_theme_constant_override("separation", 6)
	var copy_ch_btn := Button.new()
	copy_ch_btn.text = "COPY FRIEND CHALLENGE"
	copy_ch_btn.pressed.connect(_on_copy_friend_challenge)
	ch_row.add_child(copy_ch_btn)

	_challenge_input = LineEdit.new()
	_challenge_input.placeholder_text = "Paste ?c=... link"
	_challenge_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ch_row.add_child(_challenge_input)

	var race_btn := Button.new()
	race_btn.text = "RACE LINK"
	race_btn.pressed.connect(func() -> void:
		if social_client != null:
			var res := social_client.import_friend_challenge_from_text(_challenge_input.text)
			if bool(res.get("ok", false)):
				var ch: Dictionary = res.get("challenge", {})
				_daily_status_label.text = "Loaded Friend Rival: %s (%d pts)!" % [str(ch.get("name", "Friend")), int(ch.get("score", 0))]
				_challenge_input.text = ""
			else:
				_daily_status_label.text = str(res.get("error", "Invalid challenge link"))
	)
	ch_row.add_child(race_btn)
	vbox.add_child(ch_row)

	# Cosmetic Locker
	_daily_prizes_label = Label.new()
	_daily_prizes_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_daily_prizes_label.add_theme_font_size_override("font_size", 13)
	_daily_prizes_label.add_theme_color_override("font_color", Color(0.95, 0.86, 0.62))
	vbox.add_child(_daily_prizes_label)

	var lock_row := HBoxContainer.new()
	lock_row.add_theme_constant_override("separation", 6)
	_btn_gold_board = Button.new()
	_btn_gold_board.text = "EQUIP GOLD BOARD"
	_btn_gold_board.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_gold_board.pressed.connect(func() -> void:
		if social_client == null:
			return
		var next_skin := "" if social_client.equipped_board_skin == "sunset_slab_board" else "sunset_slab_board"
		social_client.set_cosmetics(social_client.equipped_outfit, social_client.equipped_board_type, next_skin, social_client.equipped_crown)
		_refresh_daily_panel(social_client.get_daily_challenge_summary())
	)
	lock_row.add_child(_btn_gold_board)

	_btn_crown = Button.new()
	_btn_crown.text = "CYCLE CROWN"
	_btn_crown.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_crown.pressed.connect(_on_cycle_crown)
	lock_row.add_child(_btn_crown)
	vbox.add_child(lock_row)

	_btn_free_try = Button.new()
	_btn_free_try.text = "START FREE DAILY TRY (1/1)"
	_btn_free_try.custom_minimum_size = Vector2(0, 40)
	_btn_free_try.pressed.connect(func() -> void: _launch_daily("free"))
	vbox.add_child(_btn_free_try)

	_btn_ad_try = Button.new()
	_btn_ad_try.text = "BONUS RETRY (MAX 1/DAY)"
	_btn_ad_try.tooltip_text = "Will be a rewarded ad once an ad SDK is added."
	_btn_ad_try.custom_minimum_size = Vector2(0, 38)
	_btn_ad_try.pressed.connect(func() -> void: _launch_daily("rewarded_ad"))
	vbox.add_child(_btn_ad_try)

	var tok_row := HBoxContainer.new()
	tok_row.add_theme_constant_override("separation", 8)
	_btn_token_try = Button.new()
	_btn_token_try.text = "USE RETRY TOKEN"
	_btn_token_try.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_token_try.custom_minimum_size = Vector2(0, 38)
	_btn_token_try.pressed.connect(func() -> void: _launch_daily("retry_token"))
	tok_row.add_child(_btn_token_try)

	var buy_tok := Button.new()
	buy_tok.text = "+3 TOKENS"
	buy_tok.custom_minimum_size = Vector2(105, 38)
	buy_tok.pressed.connect(func() -> void:
		if social_client != null:
			social_client.grant_retry_tokens(3)
			_daily_status_label.text = "Added 3 retry tokens (prototype IAP grant)."
	)
	# Prototype-only: there is no store yet, so free tokens are limited to debug builds.
	buy_tok.visible = OS.is_debug_build()
	tok_row.add_child(buy_tok)
	vbox.add_child(tok_row)

	_daily_status_label = Label.new()
	_daily_status_label.text = "Top 2 weekly medians each month earn Crowns & Skins. Every 3-day streak grants +1 token!"
	_daily_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_daily_status_label.add_theme_font_size_override("font_size", 12)
	vbox.add_child(_daily_status_label)

	var close_btn := Button.new()
	close_btn.text = "CLOSE"
	close_btn.pressed.connect(func() -> void: _daily_panel.visible = false)
	vbox.add_child(close_btn)


func _build_scorecard_panel(root: Control) -> void:
	_scorecard_panel = PanelContainer.new()
	_scorecard_panel.visible = false
	_scorecard_panel.set_anchors_preset(Control.PRESET_CENTER)
	_scorecard_panel.offset_left = -255
	_scorecard_panel.offset_right = 255
	_scorecard_panel.offset_top = -255
	_scorecard_panel.offset_bottom = 255
	_scorecard_panel.add_theme_stylebox_override("panel", _make_panel_bg())
	root.add_child(_scorecard_panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	_scorecard_panel.add_child(vbox)

	_scorecard_title = Label.new()
	_scorecard_title.text = "HEAT SCORECARD"
	_scorecard_title.add_theme_font_size_override("font_size", 19)
	_scorecard_title.add_theme_color_override("font_color", Color(1.0, 0.88, 0.35))
	vbox.add_child(_scorecard_title)

	_scorecard_body = Label.new()
	_scorecard_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_scorecard_body.add_theme_font_size_override("font_size", 14)
	vbox.add_child(_scorecard_body)

	_scorecard_xp_bar = ProgressBar.new()
	_scorecard_xp_bar.min_value = 0.0
	_scorecard_xp_bar.max_value = 100.0
	_scorecard_xp_bar.show_percentage = false
	_scorecard_xp_bar.custom_minimum_size = Vector2(0, 10)
	vbox.add_child(_scorecard_xp_bar)

	_scorecard_progress = Label.new()
	_scorecard_progress.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_scorecard_progress.add_theme_font_size_override("font_size", 13)
	_scorecard_progress.add_theme_color_override("font_color", Color(0.78, 0.96, 0.84))
	vbox.add_child(_scorecard_progress)

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 8)
	var challenge_btn := Button.new()
	challenge_btn.text = "CHALLENGE A FRIEND"
	challenge_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	challenge_btn.pressed.connect(_on_copy_friend_challenge)
	btn_row.add_child(challenge_btn)

	var open_daily_btn := Button.new()
	open_daily_btn.text = "DAILY / RETRY"
	open_daily_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	open_daily_btn.pressed.connect(func() -> void:
		_scorecard_panel.visible = false
		_daily_panel.visible = true
		if social_client != null:
			_refresh_daily_panel(social_client.get_daily_challenge_summary())
	)
	btn_row.add_child(open_daily_btn)
	vbox.add_child(btn_row)

	var close_btn := Button.new()
	close_btn.text = "SURF AGAIN"
	close_btn.custom_minimum_size = Vector2(0, 50)
	close_btn.add_theme_font_size_override("font_size", 18)
	close_btn.modulate = Color(0.55, 1.0, 0.72)
	close_btn.pressed.connect(func() -> void:
		_scorecard_panel.visible = false
		if _game_loop != null:
			_game_loop.continue_after_results()
	)
	vbox.add_child(close_btn)


func show_post_run_scorecard(report: Dictionary) -> void:
	if _scorecard_panel == null:
		return
	var is_daily := bool(report.get("is_daily", false))
	var sc := int(report.get("score", 0))
	var ht := float(report.get("heat_total", 0.0))
	var spot_name := str(report.get("spot_name", "Dawn Reef"))
	var combo_s := int(report.get("best_combo_score", 0))
	var combo_c := int(report.get("best_combo_chain", 0))
	var barrel_s := float(report.get("longest_barrel_sec", 0.0))
	var rank := int(report.get("rank", 0))
	var prev_rank := int(report.get("prev_rank", 0))
	var total_e := int(report.get("total_entries", 0))
	var nr: Dictionary = report.get("next_rival", {})

	_scorecard_title.text = "DAILY CHALLENGE SCORECARD" if is_daily else "FREE SURF SCORECARD"
	var rank_txt := "#%d of %d" % [rank, total_e] if rank > 0 else "Unranked"
	if rank > 0 and prev_rank > 0 and rank < prev_rank:
		rank_txt += " (▲ UP %d!)" % (prev_rank - rank)
	var target_txt := "Target: Beat #1!"
	if bool(nr.get("has_target", false)):
		target_txt = "Next Rival: #%d %s (+%d pts)" % [int(nr.get("rank", 1)), str(nr.get("name", "Rival")), int(nr.get("delta", 0))]
	elif rank == 1:
		target_txt = "DAILY LEADER! Defend your #1 spot!"

	var pr: Dictionary = report.get("progression", {})
	var pb_txt := ""
	if not pr.is_empty():
		if bool(pr.get("is_pb", false)) and sc > 0:
			pb_txt = "  NEW PERSONAL BEST!" + ((" (+%d)" % (sc - int(pr.get("prev_pb", 0)))) if int(pr.get("prev_pb", 0)) > 0 else "")
		else:
			pb_txt = "  (PB %d, %d to go)" % [int(pr.get("pb", 0)), maxi(0, int(pr.get("pb", 0)) - sc)]
	if pb_txt.begins_with("  NEW"):
		_scorecard_title.text += "  ★ PB"

	_scorecard_body.text = "Area: %s\nScore: %d pts%s\nWSL Heat: %.2f / 20  |  Daily Rank: %s\nBest Combo: %dx (%d pts)  |  Longest Tube: %.1fs\n%s" % [
		spot_name, sc, pb_txt, ht, rank_txt, combo_c, combo_s, barrel_s, target_txt
	]

	if not pr.is_empty():
		var need := maxi(1, int(pr.get("xp_for_next", 1)))
		_scorecard_xp_bar.visible = true
		_scorecard_xp_bar.value = 100.0 * float(pr.get("xp_into_level", 0)) / float(need)
		var lines: Array[String] = []
		var lvl_line := "+%d XP  •  LV %d %s  (%d / %d)" % [int(pr.get("xp_earned", 0)), int(pr.get("level", 1)), str(pr.get("title", "")), int(pr.get("xp_into_level", 0)), need]
		if bool(pr.get("leveled_up", false)):
			lvl_line = "LEVEL UP!  " + lvl_line
		lines.append(lvl_line)
		var missions: Array = pr.get("missions", [])
		var done := 0
		for m in missions:
			if bool(m.get("done", false)):
				done += 1
		lines.append("DAILY MISSIONS %d/3%s" % [done, "  — +1 retry token earned!" if done == 3 else "  — finish all 3 for a retry token"])
		for m in missions:
			lines.append("  " + _mission_row(m))
		_scorecard_progress.text = "\n".join(lines)
	else:
		_scorecard_xp_bar.visible = false
		_scorecard_progress.text = ""

	_daily_panel.visible = false
	_crew_panel.visible = false
	if _pause_panel != null:
		_pause_panel.visible = false
	_scorecard_panel.visible = is_daily or sc > 0


func _build_crew_panel(root: Control) -> void:
	_crew_panel = PanelContainer.new()
	_crew_panel.visible = false
	_crew_panel.set_anchors_preset(Control.PRESET_CENTER)
	_crew_panel.offset_left = -220
	_crew_panel.offset_right = 220
	_crew_panel.offset_top = -180
	_crew_panel.offset_bottom = 180
	_crew_panel.add_theme_stylebox_override("panel", _make_panel_bg())
	root.add_child(_crew_panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	_crew_panel.add_child(vbox)

	var title := Label.new()
	title.text = "SURF CREW & MONTHLY CROWN"
	title.add_theme_font_size_override("font_size", 18)
	vbox.add_child(title)

	var join_row := HBoxContainer.new()
	join_row.add_theme_constant_override("separation", 8)
	_crew_code_input = LineEdit.new()
	_crew_code_input.placeholder_text = "6-CHAR CODE"
	_crew_code_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	join_row.add_child(_crew_code_input)

	var join_btn := Button.new()
	join_btn.text = "JOIN"
	join_btn.pressed.connect(func() -> void:
		if social_client != null:
			social_client.join_or_fetch_crew(_crew_code_input.text)
	)
	join_row.add_child(join_btn)

	var create_btn := Button.new()
	create_btn.text = "NEW"
	create_btn.pressed.connect(func() -> void:
		if social_client != null:
			social_client.create_crew("Dawn Patrol")
	)
	join_row.add_child(create_btn)
	vbox.add_child(join_row)

	_crew_status_label = Label.new()
	_crew_status_label.text = "Create or join a 6-character Crew code to race friend ghosts."
	_crew_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_crew_status_label.add_theme_font_size_override("font_size", 14)
	vbox.add_child(_crew_status_label)

	_board_label = Label.new()
	_board_label.text = ""
	_board_label.add_theme_font_size_override("font_size", 14)
	vbox.add_child(_board_label)

	var close_btn := Button.new()
	close_btn.text = "CLOSE"
	close_btn.pressed.connect(func() -> void: _crew_panel.visible = false)
	vbox.add_child(close_btn)


func _make_panel_bg() -> StyleBoxFlat:
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.07, 0.10, 0.15, 0.95)
	bg.corner_radius_top_left = 14
	bg.corner_radius_top_right = 14
	bg.corner_radius_bottom_left = 14
	bg.corner_radius_bottom_right = 14
	bg.content_margin_left = 18
	bg.content_margin_right = 18
	bg.content_margin_top = 16
	bg.content_margin_bottom = 16
	return bg


func _launch_daily(source: String) -> void:
	if _game_loop == null or social_client == null:
		return
	# Online play: get today's wave from the server first (one small request, cached for the day).
	if social_client.needs_server_seed():
		_set_daily_buttons_busy(true)
		_daily_status_label.text = "Getting today's wave..."
		social_client.fetch_daily_swell(func(ok: bool) -> void:
			_set_daily_buttons_busy(false)
			if not ok:
				_daily_status_label.text = "Offline — this try is scored on your phone only."
				if tuner_hud != null:
					tuner_hud.show_banner("OFFLINE DAILY — SCORE SAVED ON THIS PHONE", Color(1.0, 0.78, 0.40), 2.6)
			_start_daily_now(source)
		)
		return
	_start_daily_now(source)


func _set_daily_buttons_busy(busy: bool) -> void:
	for b in [_btn_free_try, _btn_ad_try, _btn_token_try]:
		if b != null:
			b.disabled = busy
	if not busy and social_client != null:
		_refresh_daily_panel(social_client.get_daily_challenge_summary())


func _start_daily_now(source: String) -> void:
	var res := _game_loop.start_daily_challenge_run(source)
	if bool(res.get("ok", false)):
		_daily_panel.visible = false
	else:
		_daily_status_label.text = str(res.get("error", "Cannot start attempt"))


func _refresh_daily_panel(s: Dictionary) -> void:
	if _daily_header_label == null or social_client == null:
		return
	if _handle_input != null and _handle_input.text.is_empty():
		_handle_input.text = str(s.get("display_name", "Surfer"))
	var streak := int(s.get("streak_days", 0))
	var streak_tag := ("  |  %d-Day Streak" % streak) if streak > 0 else ""
	_daily_header_label.text = "%s  |  %s (%s)\nTries Today: %d / %d  (%d left)%s" % [
		str(s.get("date", "")),
		str(s.get("spot_name", "Dawn Reef")),
		str(s.get("spot_subtitle", "")),
		int(s.get("attempts_used", 0)),
		int(s.get("max_attempts", 3)),
		int(s.get("attempts_remaining", 3)),
		streak_tag,
	]
	_daily_stats_label.text = "Today Best: %d pts  |  Weekly Median: %.1f  |  Monthly Top-2: %.1f" % [
		int(s.get("today_best_score", 0)),
		float(s.get("weekly_median_score", 0.0)),
		float(s.get("monthly_top2_score", 0.0)),
	]

	if _daily_lb_label != null:
		var lb := social_client.get_daily_leaderboard(str(s.get("date", "")))
		var entries: Array = lb.get("entries", [])
		var board_name := "TODAY'S LEADERBOARD" if bool(lb.get("is_online", false)) else "PRACTICE LADDER (OFFLINE)"
		var rows: Array[String] = ["%s (RANK %s):" % [board_name, ("#%d" % int(lb.get("player_rank", 0))) if int(lb.get("player_rank", 0)) > 0 else "UNRANKED"]]
		var max_rows := mini(entries.size(), 6)
		var included_player := false
		for i in range(max_rows):
			var e: Dictionary = entries[i]
			var tag := " (YOU)" if bool(e.get("is_player", false)) else (" [FRIEND]" if bool(e.get("is_friend", false)) else "")
			if bool(e.get("is_player", false)):
				included_player = true
			rows.append("  #%d %s%s — %d pts (%.1f)" % [int(e["rank"]), str(e["name"]), tag, int(e["score"]), float(e["heat"])])
		if not included_player:
			for e in entries:
				if bool(e.get("is_player", false)):
					rows.append("  #%d %s (YOU) — %d pts (%.1f)" % [int(e["rank"]), str(e["name"]), int(e["score"]), float(e["heat"])])
					break
		_daily_lb_label.text = "\n".join(rows)

	var unlocks: Array = s.get("unlocked_prizes", [])
	_daily_prizes_label.text = "Unlocked Crowns & Skins: " + (", ".join(unlocks) if not unlocks.is_empty() else "None yet — compete to unlock!")

	if _btn_gold_board != null:
		var has_gold := "sunset_slab_board" in unlocks
		_btn_gold_board.disabled = not has_gold
		_btn_gold_board.text = ("GOLD BOARD: ON" if social_client.equipped_board_skin == "sunset_slab_board" else "GOLD BOARD: OFF") if has_gold else "GOLD BOARD (12k)"
	if _btn_crown != null:
		var cur_c := social_client.equipped_crown
		_btn_crown.text = ("CROWN: " + cur_c.replace("_crown", "").to_upper()) if not cur_c.is_empty() else "CROWN: NONE"

	_btn_free_try.disabled = not bool(s.get("free_available", false))
	_btn_ad_try.disabled = not bool(s.get("ad_retry_available", false))
	_btn_token_try.disabled = not bool(s.get("token_retry_available", false))
	_btn_token_try.text = "USE RETRY TOKEN (%d left)" % int(s.get("retry_tokens", 0))


func _on_cycle_crown() -> void:
	if social_client == null:
		return
	var opts: Array[String] = [""]
	for cid in ["bronze_crown", "silver_crown", "gold_crown"]:
		if cid in social_client.unlocked_prizes:
			opts.append(cid)
	var idx := opts.find(social_client.equipped_crown)
	var next_c := opts[(idx + 1) % opts.size()]
	social_client.set_cosmetics(social_client.equipped_outfit, social_client.equipped_board_type, social_client.equipped_board_skin, next_c)
	_refresh_daily_panel(social_client.get_daily_challenge_summary())


func _on_copy_friend_challenge() -> void:
	if social_client == null:
		return
	var summary := social_client.get_daily_challenge_summary()
	var sc := maxi(surfer.total_score if surfer != null else 0, int(summary.get("today_best_score", 0)))
	var ht := surfer.heat_total if surfer != null else 0.0
	var ghost_b64 := ""
	if _game_loop != null and _game_loop.ghost_recorder != null:
		ghost_b64 = _game_loop.ghost_recorder.load_local_best(_game_loop.get_best_ghost_path())
	var url := social_client.build_friend_challenge_url(sc, ht, ghost_b64, str(summary.get("date", "")))
	DisplayServer.clipboard_set("Beat my %d pts on %s in Dawn Patrol! %s" % [sc, str(summary.get("spot_name", "Today's Swell")), url])
	if tuner_hud != null:
		tuner_hud.show_banner("FRIEND CHALLENGE LINK COPIED!", Color(0.45, 0.98, 0.82), 2.2)
	if _daily_status_label != null:
		_daily_status_label.text = "Challenge link copied! Send to friends so they can race your score."


func _on_prize_unlocked(_prize_id: String, title: String) -> void:
	if tuner_hud != null:
		tuner_hud.show_banner("PRIZE UNLOCKED: %s!" % title.to_upper(), Color(1.0, 0.88, 0.25), 3.4)


func _on_share_run() -> void:
	if social_client == null or surfer == null:
		return
	var link := social_client.build_share_url(surfer.total_score)
	DisplayServer.clipboard_set("Beat my %d pts (%.2f/20) Dawn Patrol wave: %s" % [surfer.total_score, surfer.heat_total, link])
	if tuner_hud != null:
		tuner_hud.show_banner("SHARE LINK COPIED TO CLIPBOARD", Color(0.25, 0.95, 0.85), 2.0)


func _on_share_wipeout() -> void:
	if social_client == null or multi_ghost == null:
		return
	var reason := multi_ghost.last_wipeout_reason if not multi_ghost.last_wipeout_reason.is_empty() else "YARD_SALE"
	var link := social_client.build_share_url(surfer.total_score if surfer else 0, reason)
	DisplayServer.clipboard_set("Watch my %s wipeout on today's Daily Swell: %s" % [reason, link])
	if tuner_hud != null:
		tuner_hud.show_banner("WIPEOUT LINK COPIED (%s)" % reason, Color(1.0, 0.55, 0.35), 2.0)


func _on_crew_loaded(data: Dictionary) -> void:
	var code := str(data.get("code", ""))
	var cname := str(data.get("name", "Surf Crew"))
	_crew_status_label.text = "Crew: %s  |  Invite Code: %s  |  %d surfer(s)" % [cname, code, int(data.get("members", 1))]
	var lines: Array[String] = []
	var daily: Array = data.get("dailyLeaderboard", [])
	for i in range(mini(daily.size(), 5)):
		var row: Dictionary = daily[i]
		lines.append("#%d  %s — %d pts (%.2f / 20)" % [i + 1, str(row.get("name", "Surfer")), int(row.get("score", 0)), float(row.get("heat", 0.0))])
	_board_label.text = "\n".join(lines) if not lines.is_empty() else "No runs posted in this Crew yet today."
	var ghosts: Array = data.get("topGhosts", [])
	if multi_ghost != null and not ghosts.is_empty():
		multi_ghost.play_crew_ghosts(ghosts)


func _on_request_failed(endpoint: String, msg: String) -> void:
	if endpoint == "crews":
		_crew_status_label.text = msg
	elif _daily_status_label != null and _daily_panel.visible:
		_daily_status_label.text = "Offline — scores saved on this phone (%s)" % msg
