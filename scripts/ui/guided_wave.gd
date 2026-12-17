class_name GuidedWave
extends CanvasLayer

## Guided first wave: teaches paddle -> pop-up -> carve -> lean back to stall, one prompt at a time.
## Each step only completes when the rider actually does it (read from the live SurferController),
## so the guide never touches physics: ghosts and determinism are unaffected.
## Shown automatically on first launch (no save) and replayable from HOW TO RIDE on the title screen.

signal step_changed(step: int)
signal finished(skipped: bool)

enum Step { PADDLE, POP_UP, CARVE, STALL, DONE }

const STEP_COUNT := 4

## Board heading (rad, + = up the face) the rider must reach to count the "up" half of the carve.
@export var carve_up_heading: float = 0.6
## Board heading (rad, - = down the face) that completes the carve after going up.
@export var carve_down_heading: float = -0.35
## Seconds of leaning back (stall amount >= 0.5) while riding that completes the stall step.
@export var stall_hold_sec: float = 0.7
## Seconds the "you're surfing" card stays up after the last step.
@export var done_card_sec: float = 3.5

var step: Step = Step.PADDLE
var active: bool = false
var carve_went_up: bool = false
var stall_time: float = 0.0

var _surfer: SurferController
var _done_timer: float = 0.0
var _flash: float = 0.0
## Phones (native or mobile web) get no keyboard hints.
var _touch_device: bool = OS.has_feature("mobile") or OS.has_feature("web_android") or OS.has_feature("web_ios")

var _card: PanelContainer
var _step_label: Label
var _title_label: Label
var _body_label: Label
var _hint_label: Label
var _dots: Array[ColorRect] = []
var _skip_btn: Button

const _COPY := {
	Step.PADDLE: ["PADDLE IN", "Tap PADDLE in rhythm (hold it to sprint) until the wave picks you up.", "Keyboard: Space"],
	Step.POP_UP: ["POP UP", "Hit STAND UP when it flashes green.", "Keyboard: Enter"],
	Step.CARVE: ["CARVE", "Left thumb: push the board UP the face, then back DOWN.", "Keyboard: W up the face, S back down"],
	Step.STALL: ["LEAN BACK TO STALL", "Right thumb: slide DOWN and hold to lean back. You slow down and the curl catches up.", "Keyboard: hold F or Space"],
	Step.DONE: ["YOU'RE SURFING!", "Lean back under the curl to get barrelled. The 90-second heat starts now.", ""],
}


func _init() -> void:
	layer = 12
	name = "GuidedWave"
	process_mode = Node.PROCESS_MODE_PAUSABLE


func _ready() -> void:
	_build()
	visible = active


## Starts the guide from step 1 for this rider. Call after the heat has been (re)started.
func begin(surfer: SurferController) -> void:
	_surfer = surfer
	active = true
	_done_timer = 0.0
	_set_step(Step.PADDLE)
	visible = true


## Stops the guide without completing it (e.g. the player picked another break from the menu).
func cancel() -> void:
	active = false
	visible = false


func skip() -> void:
	if not active:
		return
	active = false
	visible = false
	finished.emit(true)


func step_name() -> String:
	return Step.keys()[step]


func _physics_process(delta: float) -> void:
	tick(delta)


## Advances the guide from the rider's live state. Public so headless tests can drive it.
func tick(delta: float) -> void:
	if not active or _surfer == null:
		return
	_flash = maxf(0.0, _flash - delta)
	var st := _surfer.state
	var riding := st == SurferController.State.CARVE or st == SurferController.State.BARREL
	match step:
		Step.PADDLE:
			# Catching the wave needs real paddle speed, so reaching the drop means they paddled.
			if st == SurferController.State.DROP_IN:
				_set_step(Step.POP_UP)
		Step.POP_UP:
			if riding and _surfer.trick_system.w_stood_up:
				_set_step(Step.CARVE)
		Step.CARVE:
			if st == SurferController.State.CARVE:
				if _surfer.carve_heading >= carve_up_heading:
					carve_went_up = true
				elif carve_went_up and _surfer.carve_heading <= carve_down_heading:
					_set_step(Step.STALL)
		Step.STALL:
			if st == SurferController.State.BARREL:
				_set_step(Step.DONE)
			elif st == SurferController.State.CARVE and _surfer.get_stall_amount() >= 0.5:
				stall_time += delta
				if stall_time >= stall_hold_sec:
					_set_step(Step.DONE)
		Step.DONE:
			_done_timer += delta
			if _done_timer >= done_card_sec:
				active = false
				visible = false
				finished.emit(false)
				return
	_refresh_hint(st, riding)
	if _card != null:
		_card.modulate = Color(1, 1, 1, 1).lerp(Color(1.35, 1.35, 1.35, 1), _flash)


func _set_step(s: Step) -> void:
	step = s
	carve_went_up = false
	stall_time = 0.0
	_flash = 0.6 if s != Step.PADDLE else 0.0
	if _title_label != null:
		var copy: Array = _COPY[s]
		_title_label.text = str(copy[0])
		_body_label.text = str(copy[1])
		_hint_label.text = "" if _touch_device else str(copy[2])
		_hint_label.visible = not _hint_label.text.is_empty()
		if s == Step.DONE:
			_step_label.text = "GUIDED WAVE COMPLETE"
		else:
			_step_label.text = "GUIDED WAVE  •  STEP %d OF %d" % [int(s) + 1, STEP_COUNT]
		for i in range(_dots.size()):
			_dots[i].color = Color(0.42, 1.0, 0.66) if i < int(s) else (Color(0.95, 0.97, 1.0) if i == int(s) else Color(1, 1, 1, 0.25))
		_skip_btn.visible = s != Step.DONE
	step_changed.emit(int(s))


## When the rider is between waves mid-guide, say how to get back to the step instead of
## leaving an instruction they can't do yet.
func _refresh_hint(st: SurferController.State, riding: bool) -> void:
	if _hint_label == null:
		return
	var copy: Array = _COPY[step]
	# Keyboard fallbacks are noise on a phone.
	var hint := "" if _touch_device else str(copy[2])
	if step == Step.PADDLE and st == SurferController.State.INTRO_BEACH:
		hint = "A wave is building behind you. Get ready."
	elif step == Step.POP_UP and not riding and st != SurferController.State.DROP_IN:
		hint = "Catch the next one: PADDLE in, then STAND UP when it flashes."
	elif (step == Step.CARVE or step == Step.STALL) and not riding:
		hint = "Catch another wave first: PADDLE, then STAND UP."
	elif step == Step.STALL and stall_time > 0.0:
		hint = "Hold it... %d%%" % int(100.0 * stall_time / stall_hold_sec)
	_hint_label.text = hint
	_hint_label.visible = not hint.is_empty()


func _build() -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	_card = PanelContainer.new()
	_card.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_card.offset_left = -270
	_card.offset_right = 270
	# Below the score/missions block on the left so nothing overlaps; above the rider.
	_card.offset_top = 192
	# Thumbs sliding across the card still steer and lean; only SKIP takes the touch.
	_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.03, 0.10, 0.16, 0.86)
	sb.border_color = Color(0.45, 1.0, 0.88, 0.9)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(14)
	sb.content_margin_left = 18
	sb.content_margin_right = 18
	sb.content_margin_top = 10
	sb.content_margin_bottom = 12
	_card.add_theme_stylebox_override("panel", sb)
	root.add_child(_card)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 4)
	_card.add_child(vb)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 8)
	vb.add_child(top)
	_step_label = _label("", 13, Color(0.45, 1.0, 0.88))
	_step_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(_step_label)
	for i in range(STEP_COUNT):
		var d := ColorRect.new()
		d.custom_minimum_size = Vector2(22, 6)
		d.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		d.mouse_filter = Control.MOUSE_FILTER_IGNORE
		top.add_child(d)
		_dots.append(d)
	_skip_btn = Button.new()
	_skip_btn.text = "SKIP"
	_skip_btn.focus_mode = Control.FOCUS_NONE
	_skip_btn.custom_minimum_size = Vector2(72, 34)
	_skip_btn.add_theme_font_size_override("font_size", 14)
	var skip_sb := StyleBoxFlat.new()
	skip_sb.bg_color = Color(0.25, 0.34, 0.44, 0.9)
	skip_sb.set_corner_radius_all(8)
	_skip_btn.add_theme_stylebox_override("normal", skip_sb)
	_skip_btn.add_theme_stylebox_override("hover", skip_sb)
	_skip_btn.add_theme_stylebox_override("pressed", skip_sb)
	_skip_btn.pressed.connect(skip)
	top.add_child(_skip_btn)

	_title_label = _label("", 26, Color(1.0, 0.95, 0.82))
	vb.add_child(_title_label)
	_body_label = _label("", 17, Color(0.90, 0.95, 0.98))
	_body_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(_body_label)
	_hint_label = _label("", 14, Color(0.68, 0.82, 0.90))
	vb.add_child(_hint_label)
	_set_step(step)


func _label(text: String, size: int, col: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
	l.add_theme_constant_override("outline_size", 4)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l
