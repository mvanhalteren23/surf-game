class_name StartMenu
extends CanvasLayer

## Title screen shown on launch (and from the pause menu). Gameplay stays paused behind it.
## Pick a break to free surf, jump into the Daily Wave, or read how the controls work.

signal surf_pressed(spot_id: String)
signal daily_pressed
signal guided_pressed

const SELECTED_KEY := "start_menu_spot"

var _game_loop: GameLoop
var _root: Control
var _main_box: Control
var _howto_box: Control
var _player_label: Label
var _missions_label: Label
var _spot_buttons: Dictionary = {}
var _spot_pb_labels: Dictionary = {}
var _selected_spot: String = "DAWN_REEF"
var _surf_btn: Button


func _init() -> void:
	layer = 30
	process_mode = Node.PROCESS_MODE_ALWAYS


func setup(game_loop: GameLoop) -> void:
	_game_loop = game_loop


func _ready() -> void:
	_build()
	visible = false


func open() -> void:
	if _game_loop != null and _game_loop.current_spot != null:
		_selected_spot = _game_loop.current_spot.spot_id
	_refresh()
	_show_howto(false)
	visible = true


func close() -> void:
	visible = false


func get_selected_spot() -> String:
	return _selected_spot


func _refresh() -> void:
	var pr: Progression = _game_loop.progression if _game_loop != null else null
	if pr != null:
		_player_label.text = "LV %d  %s   •   %d / %d XP" % [pr.level, pr.get_title().to_upper(), pr.xp, Progression.xp_needed_for(pr.level)]
		var lines: Array[String] = ["TODAY'S MISSIONS  (%d/3)" % pr.get_completed_count()]
		for m in pr.get_missions():
			var mark := "✔" if bool(m.get("done", false)) else "•"
			lines.append("%s %s" % [mark, str(m.get("label", ""))])
		_missions_label.text = "\n".join(lines)
	else:
		_player_label.text = ""
		_missions_label.text = ""
	for id in _spot_buttons.keys():
		var b: Button = _spot_buttons[id]
		b.button_pressed = id == _selected_spot
		var pb := pr.get_pb(id) if pr != null else 0
		(_spot_pb_labels[id] as Label).text = ("PB %d" % pb) if pb > 0 else "NO SCORE YET"
	var spot := SurfSpotConfig.get_spot(_selected_spot)
	_surf_btn.text = "PADDLE OUT  —  %s" % spot.display_name.to_upper()


func _select_spot(id: String) -> void:
	_selected_spot = id
	_refresh()


func _show_howto(on: bool) -> void:
	_main_box.visible = not on
	_howto_box.visible = on


func _build() -> void:
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)

	# Dawn sky wash over the frozen lineup.
	var shade := ColorRect.new()
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mat := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = """shader_type canvas_item;
void fragment() {
	vec3 top = vec3(0.02, 0.07, 0.16);
	vec3 bot = vec3(0.05, 0.22, 0.30);
	vec3 c = mix(top, bot, UV.y);
	float a = mix(0.86, 0.62, smoothstep(0.0, 1.0, UV.x));
	COLOR = vec4(c, a);
}"""
	mat.shader = sh
	shade.material = mat
	_root.add_child(shade)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 64)
	margin.add_theme_constant_override("margin_top", 40)
	margin.add_theme_constant_override("margin_bottom", 36)
	_root.add_child(margin)

	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 14)
	margin.add_child(stack)

	var title := Label.new()
	title.text = "DAWN PATROL"
	title.add_theme_font_size_override("font_size", 64)
	title.add_theme_color_override("font_color", Color(1.0, 0.93, 0.78))
	title.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.45))
	title.add_theme_constant_override("shadow_offset_y", 3)
	stack.add_child(title)

	var tag := Label.new()
	tag.text = "First light. Glassy lines. Go get barrelled."
	tag.add_theme_font_size_override("font_size", 18)
	tag.add_theme_color_override("font_color", Color(0.72, 0.92, 0.98))
	stack.add_child(tag)

	_main_box = HBoxContainer.new()
	_main_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	(_main_box as HBoxContainer).add_theme_constant_override("separation", 36)
	stack.add_child(_main_box)
	_build_main(_main_box as HBoxContainer)

	_howto_box = _build_howto()
	_howto_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stack.add_child(_howto_box)


func _build_main(row: HBoxContainer) -> void:
	# Left: player card + actions.
	var left := VBoxContainer.new()
	left.custom_minimum_size = Vector2(430, 0)
	left.add_theme_constant_override("separation", 12)
	row.add_child(left)

	_player_label = Label.new()
	_player_label.add_theme_font_size_override("font_size", 20)
	_player_label.add_theme_color_override("font_color", Color(0.55, 0.92, 1.0))
	left.add_child(_player_label)

	_missions_label = Label.new()
	_missions_label.add_theme_font_size_override("font_size", 15)
	_missions_label.add_theme_color_override("font_color", Color(0.86, 0.93, 0.96))
	left.add_child(_missions_label)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_child(spacer)

	_surf_btn = _make_button("PADDLE OUT", Color(0.20, 0.78, 0.74), 62, 22)
	_surf_btn.pressed.connect(func() -> void: surf_pressed.emit(_selected_spot))
	left.add_child(_surf_btn)

	var row2 := HBoxContainer.new()
	row2.add_theme_constant_override("separation", 10)
	left.add_child(row2)
	var daily := _make_button("DAILY WAVE", Color(0.95, 0.72, 0.22), 52, 17)
	daily.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	daily.pressed.connect(func() -> void: daily_pressed.emit())
	row2.add_child(daily)
	var howto := _make_button("HOW TO RIDE", Color(0.30, 0.42, 0.55), 52, 17)
	howto.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	howto.pressed.connect(func() -> void: _show_howto(true))
	row2.add_child(howto)

	# Right: pick a break.
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 10)
	row.add_child(right)
	var pick := Label.new()
	pick.text = "PICK A BREAK"
	pick.add_theme_font_size_override("font_size", 15)
	pick.add_theme_color_override("font_color", Color(0.70, 0.86, 0.92))
	right.add_child(pick)

	var group := ButtonGroup.new()
	for spot in SurfSpotConfig.get_all_spots():
		var b := Button.new()
		b.toggle_mode = true
		b.button_group = group
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(0, 86)
		b.add_theme_stylebox_override("normal", _card_style(Color(0.06, 0.14, 0.20, 0.85), Color(0.25, 0.40, 0.48)))
		b.add_theme_stylebox_override("hover", _card_style(Color(0.08, 0.18, 0.25, 0.92), Color(0.40, 0.70, 0.78)))
		b.add_theme_stylebox_override("pressed", _card_style(Color(0.07, 0.27, 0.32, 0.95), Color(0.45, 1.0, 0.92)))
		b.add_theme_stylebox_override("hover_pressed", _card_style(Color(0.07, 0.27, 0.32, 0.95), Color(0.45, 1.0, 0.92)))
		var id := spot.spot_id
		b.pressed.connect(func() -> void: _select_spot(id))
		right.add_child(b)

		var inner := HBoxContainer.new()
		inner.set_anchors_preset(Control.PRESET_FULL_RECT)
		inner.offset_left = 18
		inner.offset_right = -18
		inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(inner)
		var texts := VBoxContainer.new()
		texts.alignment = BoxContainer.ALIGNMENT_CENTER
		texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		texts.mouse_filter = Control.MOUSE_FILTER_IGNORE
		inner.add_child(texts)
		var name_l := Label.new()
		name_l.text = spot.display_name.to_upper()
		name_l.add_theme_font_size_override("font_size", 21)
		name_l.add_theme_color_override("font_color", Color(1.0, 0.96, 0.88))
		texts.add_child(name_l)
		var sub := Label.new()
		sub.text = spot.subtitle
		sub.add_theme_font_size_override("font_size", 14)
		sub.add_theme_color_override("font_color", Color(0.70, 0.86, 0.92))
		texts.add_child(sub)
		var meta := VBoxContainer.new()
		meta.alignment = BoxContainer.ALIGNMENT_CENTER
		meta.mouse_filter = Control.MOUSE_FILTER_IGNORE
		inner.add_child(meta)
		var diff := Label.new()
		diff.text = spot.difficulty_label
		diff.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		diff.add_theme_font_size_override("font_size", 13)
		diff.add_theme_color_override("font_color", Color(1.0, 0.80, 0.42))
		meta.add_child(diff)
		var pb := Label.new()
		pb.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		pb.add_theme_font_size_override("font_size", 13)
		pb.add_theme_color_override("font_color", Color(0.75, 0.95, 0.85))
		meta.add_child(pb)
		_spot_buttons[id] = b
		_spot_pb_labels[id] = pb


func _build_howto() -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	var cols := HBoxContainer.new()
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cols.add_theme_constant_override("separation", 40)
	box.add_child(cols)
	var sections := [
		["LEFT THUMB — POINT THE BOARD", [
			"Push where you want the board to go on screen.",
			"Down the line, up the face, or pull back toward",
			"the curl for a cutback. Full stick = sharp turn.",
			"In the tube it holds the balance needle centred.",
		]],
		["RIGHT THUMB — YOUR WEIGHT", [
			"Slide up to lean forward: more speed.",
			"Slide down to lean back: slow down and stall",
			"so the lip pitches over you. Quick flick up at",
			"the lip = launch an air. Swipes in the air = tricks.",
		]],
		["THE TUBE", [
			"The barrel shoves you toward the lip or the foam.",
			"Keep the needle in the green with the left thumb.",
			"It gets harder the longer you stay — and the",
			"score grows with it. Lean forward to blast out.",
		]],
	]
	for sec in sections:
		var col := VBoxContainer.new()
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.add_theme_constant_override("separation", 6)
		cols.add_child(col)
		var h := Label.new()
		h.text = str(sec[0])
		h.add_theme_font_size_override("font_size", 17)
		h.add_theme_color_override("font_color", Color(0.45, 1.0, 0.88))
		col.add_child(h)
		for line in sec[1]:
			var l := Label.new()
			l.text = str(line)
			l.add_theme_font_size_override("font_size", 15)
			l.add_theme_color_override("font_color", Color(0.88, 0.94, 0.97))
			col.add_child(l)
	var keys := Label.new()
	keys.text = "Keyboard: WASD steer  •  R / F lean forward / back (Space = stall)  •  Enter = launch  •  J L I K tricks"
	keys.add_theme_font_size_override("font_size", 14)
	keys.add_theme_color_override("font_color", Color(0.70, 0.82, 0.88))
	box.add_child(keys)
	var btns := HBoxContainer.new()
	btns.add_theme_constant_override("separation", 12)
	box.add_child(btns)
	var back := _make_button("BACK", Color(0.30, 0.42, 0.55), 50, 17)
	back.custom_minimum_size.x = 220
	back.pressed.connect(func() -> void: _show_howto(false))
	btns.add_child(back)
	var guided := _make_button("PLAY THE GUIDED WAVE", Color(0.20, 0.78, 0.74), 50, 17)
	guided.name = "GuidedWaveButton"
	guided.custom_minimum_size.x = 300
	guided.pressed.connect(func() -> void: guided_pressed.emit())
	btns.add_child(guided)
	return box


func _make_button(text: String, col: Color, h: float, font_size: int) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(0, h)
	b.add_theme_font_size_override("font_size", font_size)
	b.add_theme_stylebox_override("normal", _card_style(col.darkened(0.15), col.lightened(0.25)))
	b.add_theme_stylebox_override("hover", _card_style(col, col.lightened(0.45)))
	b.add_theme_stylebox_override("pressed", _card_style(col.darkened(0.3), col.lightened(0.45)))
	b.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0))
	return b


func _card_style(bg: Color, border: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(12)
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	return sb
