class_name SocialHUD
extends CanvasLayer

@export var social_client: SocialClient
@export var surfer: SurferController
@export var multi_ghost: MultiGhostManager
@export var tuner_hud: TunerHUD

var _panel: PanelContainer
var _crew_code_input: LineEdit
var _crew_status_label: Label
var _board_label: Label


func _ready() -> void:
	layer = 11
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


func _build_ui() -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	var bar := HBoxContainer.new()
	bar.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	bar.offset_left = -360
	bar.offset_right = -24
	bar.offset_top = -72
	bar.offset_bottom = -20
	bar.add_theme_constant_override("separation", 10)
	root.add_child(bar)

	var share_btn := Button.new()
	share_btn.text = "SHARE RUN"
	share_btn.custom_minimum_size = Vector2(120, 48)
	share_btn.add_theme_font_size_override("font_size", 15)
	share_btn.pressed.connect(_on_share_run)
	bar.add_child(share_btn)

	var wipeout_btn := Button.new()
	wipeout_btn.text = "SHARE WIPEOUT"
	wipeout_btn.custom_minimum_size = Vector2(130, 48)
	wipeout_btn.add_theme_font_size_override("font_size", 14)
	wipeout_btn.pressed.connect(_on_share_wipeout)
	bar.add_child(wipeout_btn)

	var crew_btn := Button.new()
	crew_btn.text = "CREW"
	crew_btn.custom_minimum_size = Vector2(80, 48)
	crew_btn.add_theme_font_size_override("font_size", 15)
	crew_btn.pressed.connect(func() -> void:
		_panel.visible = not _panel.visible
	)
	bar.add_child(crew_btn)

	_panel = PanelContainer.new()
	_panel.visible = false
	_panel.set_anchors_preset(Control.PRESET_CENTER)
	_panel.offset_left = -220
	_panel.offset_right = 220
	_panel.offset_top = -180
	_panel.offset_bottom = 180

	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.07, 0.10, 0.15, 0.92)
	bg.corner_radius_top_left = 14
	bg.corner_radius_top_right = 14
	bg.corner_radius_bottom_left = 14
	bg.corner_radius_bottom_right = 14
	bg.content_margin_left = 18
	bg.content_margin_right = 18
	bg.content_margin_top = 16
	bg.content_margin_bottom = 16
	_panel.add_theme_stylebox_override("panel", bg)
	root.add_child(_panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	_panel.add_child(vbox)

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
	close_btn.pressed.connect(func() -> void: _panel.visible = false)
	vbox.add_child(close_btn)


func _on_share_run() -> void:
	if social_client == null or surfer == null:
		return
	var link := social_client.build_share_url(surfer.total_score)
	DisplayServer.clipboard_set("Beat my %.2f/20.00 Dawn Patrol heat: %s" % [surfer.heat_total, link])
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
	_crew_status_label.text = "Crew: %s  |  Invite Code: %s" % [cname, code]
	var lines: Array[String] = []
	var daily: Array = data.get("dailyLeaderboard", [])
	for i in range(mini(daily.size(), 5)):
		var row: Dictionary = daily[i]
		lines.append("#%d  %s — %.2f / 20" % [i + 1, str(row.get("name", "Surfer")), float(row.get("score", 0)) / 1000.0])
	_board_label.text = "\n".join(lines) if not lines.is_empty() else "No runs posted in this Crew yet today."
	var ghosts: Array = data.get("topGhosts", [])
	if multi_ghost != null and not ghosts.is_empty():
		multi_ghost.play_crew_ghosts(ghosts)


func _on_request_failed(_endpoint: String, msg: String) -> void:
	_crew_status_label.text = "Offline / API not configured yet (%s)" % msg
