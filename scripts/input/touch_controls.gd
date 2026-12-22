class_name TouchControls
extends Control

signal trick_swiped(direction: Vector2, trick_name: String)
signal swipe_up_triggered
signal swipe_down_triggered
signal paddle_stroked
signal special_triggered
signal intro_skip_requested
signal right_tapped

## Thumb travel for full deflection (px). Smaller = more sensitive.
@export var stick_radius: float = 72.0
@export var deadzone_ratio: float = 0.06
## < 1 makes small thumb movements count for more (fine carving control).
@export var stick_response_exponent: float = 0.72
@export var swipe_threshold: float = 42.0
@export var stall_hold_delay: float = 0.12
@export var double_tap_window_sec: float = 0.28
@export var show_debug_stick: bool = true
## Faint idle thumbstick on the left so players see where to steer.
@export var show_steer_hint: bool = true
## Right-thumb lean: vertical travel (px) for full forward / back weight while riding.
@export var lean_radius: float = 96.0
## Where the right-thumb zone starts, as a fraction of screen width (it overlaps the centre a little
## so a thumb landing just left of middle still grabs it).
@export var right_zone_start: float = 0.46
## Sticky stick: drag past full travel and the stick's centre follows your thumb, so reversing is
## instant and the thumb can never slide "off" the control.
@export var sticky_lean: bool = true
@export var lean_deadzone_ratio: float = 0.08
## While riding, a right-side swipe only counts as a trick/launch flick if it is this quick.
@export var lean_flick_max_sec: float = 0.16

var steer_input: Vector2 = Vector2.ZERO
var is_stalling: bool = false
## Right thumb weight shift while riding: +1 = lean forward (speed), -1 = lean back (slow / stall).
var lean_input: float = 0.0
## Set by the surfer each tick: true while riding the face or the tube, when the right thumb leans.
var lean_mode: bool = false:
	set(v):
		if v != lean_mode:
			lean_mode = v
			queue_redraw()
## Set by the on-screen PADDLE button while it is held (sprint paddle).
var paddle_button_held: bool = false

var _left_touch_id: int = -1
var _left_origin: Vector2 = Vector2.ZERO
var _left_current: Vector2 = Vector2.ZERO

var _right_touch_id: int = -1
var _right_origin: Vector2 = Vector2.ZERO
var _right_current: Vector2 = Vector2.ZERO
var _right_swiped: bool = false
var _right_hold_time: float = 0.0
var _last_right_tap_msec: int = 0
var _was_space_pressed: bool = false
var _key_lean_prev: float = 0.0

var _tap_ripple_pos: Vector2 = Vector2.ZERO
var _tap_ripple_timer: float = 0.0
var _swipe_trail_from: Vector2 = Vector2.ZERO
var _swipe_trail_to: Vector2 = Vector2.ZERO
var _swipe_trail_timer: float = 0.0


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_to_group("touch_controls")


## Read touches before the GUI so the corner buttons near the right thumb can't swallow them.
## A touch that STARTS on a visible button or panel is left to that button.
func _input(event: InputEvent) -> void:
	var right_x := get_viewport_rect().size.x * right_zone_start
	if event is InputEventScreenTouch and (event as InputEventScreenTouch).pressed:
		if _touch_starts_on_gui((event as InputEventScreenTouch).position):
			return

	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.pressed:
			if touch.position.x < right_x and _left_touch_id == -1:
				_left_touch_id = touch.index
				_left_origin = touch.position
				_left_current = touch.position
				queue_redraw()
			elif touch.position.x >= right_x and _right_touch_id == -1:
				_right_touch_id = touch.index
				_right_origin = touch.position
				_right_current = touch.position
				_right_swiped = false
				_right_hold_time = 0.0
				_tap_ripple_pos = touch.position
				_tap_ripple_timer = 0.34
				paddle_stroked.emit()
				queue_redraw()

				var now_msec := Time.get_ticks_msec()
				if _last_right_tap_msec > 0 and float(now_msec - _last_right_tap_msec) / 1000.0 <= double_tap_window_sec:
					special_triggered.emit()
					intro_skip_requested.emit()
					_last_right_tap_msec = 0
				else:
					_last_right_tap_msec = now_msec
		else:
			if touch.index == _left_touch_id:
				_left_touch_id = -1
				steer_input = Vector2.ZERO
				queue_redraw()
			elif touch.index == _right_touch_id:
				if not _right_swiped and _right_hold_time < 0.28:
					right_tapped.emit()
				_right_touch_id = -1
				is_stalling = false
				lean_input = 0.0
				_right_swiped = false
				_right_hold_time = 0.0
				queue_redraw()

	elif event is InputEventScreenDrag:
		var drag := event as InputEventScreenDrag
		if drag.index == _left_touch_id:
			_left_current = drag.position
			var delta := _left_current - _left_origin
			# Floating origin gently follows extreme drags without lagging behind quick counter-steers
			if delta.length() > stick_radius * 1.15:
				_left_origin = _left_current - delta.normalized() * (stick_radius * 1.08)
				delta = _left_current - _left_origin
			var clamped := delta.limit_length(stick_radius)
			var norm_len := clamped.length() / stick_radius
			if norm_len <= deadzone_ratio:
				steer_input = Vector2.ZERO
			else:
				var scaled := pow((norm_len - deadzone_ratio) / maxf(0.01, 1.0 - deadzone_ratio), stick_response_exponent)
				var dir := clamped.normalized()
				steer_input = Vector2(dir.x * scaled, -dir.y * scaled)
			queue_redraw()
		elif drag.index == _right_touch_id:
			_right_current = drag.position
			if lean_mode:
				if sticky_lean:
					var dy := _right_origin.y - _right_current.y
					if absf(dy) > lean_radius:
						_right_origin.y = _right_current.y + signf(dy) * lean_radius
				# Lean keeps tracking for the whole touch, even after a flick fired a trick.
				_update_lean_from_drag()
			if not _right_swiped:
				var swipe := drag.position - _right_origin
				# While riding, slow drags are weight shifts; only a quick flick is a swipe.
				var flick_ok := not lean_mode or _right_hold_time <= lean_flick_max_sec
				if swipe.length() >= swipe_threshold and flick_ok:
					_right_swiped = true
					is_stalling = false
					_swipe_trail_from = _right_origin
					_swipe_trail_to = drag.position
					_swipe_trail_timer = 0.42
					_emit_swipe(swipe.normalized())
					queue_redraw()


func _process(scaled_delta: float) -> void:
	# Thumbs live in real time: hold/flick timing must not stretch in slow motion.
	var delta := scaled_delta / maxf(Engine.time_scale, 0.1)
	var needs_redraw := false
	if _tap_ripple_timer > 0.0:
		_tap_ripple_timer = maxf(0.0, _tap_ripple_timer - delta)
		needs_redraw = true
	if _swipe_trail_timer > 0.0:
		_swipe_trail_timer = maxf(0.0, _swipe_trail_timer - delta)
		needs_redraw = true

	if _left_touch_id == -1:
		var kx := Input.get_axis("ui_left", "ui_right")
		var ky := Input.get_axis("ui_down", "ui_up")
		if Input.is_key_pressed(KEY_A):
			kx = -1.0
		elif Input.is_key_pressed(KEY_D):
			kx = 1.0
		if Input.is_key_pressed(KEY_S):
			ky = -1.0
		elif Input.is_key_pressed(KEY_W):
			ky = 1.0
		steer_input = Vector2(kx, ky).limit_length(1.0)

	if _right_touch_id != -1:
		_right_hold_time += delta
		if lean_mode:
			# Riding: holding still is neutral weight; pull back to stall (see lean_input).
			if is_stalling:
				is_stalling = false
				needs_redraw = true
		elif not _right_swiped and not is_stalling and _right_hold_time >= stall_hold_delay:
			is_stalling = true
			needs_redraw = true
	else:
		# Keyboard lean: R = forward, F = back (written only when the keys change).
		var key_lean := 0.0
		if Input.is_key_pressed(KEY_R):
			key_lean = 1.0
		elif Input.is_key_pressed(KEY_F):
			key_lean = -1.0
		if key_lean != _key_lean_prev:
			lean_input = key_lean
			_key_lean_prev = key_lean
			needs_redraw = true
		var space_now := Input.is_key_pressed(KEY_SPACE)
		if space_now and not _was_space_pressed:
			is_stalling = true
		elif not space_now and _was_space_pressed:
			is_stalling = false
		_was_space_pressed = space_now

	if needs_redraw:
		queue_redraw()


func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_J:
				_emit_swipe(Vector2.LEFT)
			KEY_L:
				_emit_swipe(Vector2.RIGHT)
			KEY_I:
				_emit_swipe(Vector2.UP)
			KEY_K:
				_emit_swipe(Vector2.DOWN)
			KEY_U:
				_emit_swipe(Vector2(-0.707, -0.707))
			KEY_O:
				_emit_swipe(Vector2(0.707, -0.707))
			KEY_N:
				_emit_swipe(Vector2(-0.707, 0.707))
			KEY_M:
				_emit_swipe(Vector2(0.707, 0.707))
			KEY_E, KEY_SHIFT:
				special_triggered.emit()
			KEY_SPACE:
				paddle_stroked.emit()
			KEY_ENTER:
				swipe_up_triggered.emit()
				right_tapped.emit()
				intro_skip_requested.emit()


func _touch_starts_on_gui(pos: Vector2) -> bool:
	for n in get_tree().root.find_children("*", "Control", true, false):
		var c := n as Control
		if c == self or not c.is_visible_in_tree() or c.mouse_filter != Control.MOUSE_FILTER_STOP:
			continue
		if not (c is BaseButton or c is ActionButton or c is Panel or c is PanelContainer):
			continue
		if c.get_global_rect().has_point(pos):
			return true
	return false


func _update_lean_from_drag() -> void:
	var dy := _right_origin.y - _right_current.y
	var n := clampf(dy / maxf(1.0, lean_radius), -1.0, 1.0)
	if absf(n) <= lean_deadzone_ratio:
		lean_input = 0.0
	else:
		lean_input = signf(n) * (absf(n) - lean_deadzone_ratio) / (1.0 - lean_deadzone_ratio)
	queue_redraw()


func _emit_swipe(dir: Vector2) -> void:
	var ax := absf(dir.x)
	var ay := absf(dir.y)
	var is_diag := ax > 0.38 and ay > 0.38

	if not is_diag and dir.y < -0.55 and ay >= ax:
		swipe_up_triggered.emit()
	elif not is_diag and dir.y > 0.55 and ay >= ax:
		swipe_down_triggered.emit()

	var trick := "INDY_GRAB"
	if is_diag:
		if dir.y < 0.0:
			trick = "METHOD_AIR" if dir.x > 0.0 else "STALEFISH"
		else:
			trick = "BIG_SPIN" if dir.x > 0.0 else "POP_SHUVIT"
	elif ax >= ay:
		trick = "SPIN_360" if dir.x > 0.0 else "ALLEY_OOP"
	else:
		trick = "TAIL_GRAB" if dir.y < 0.0 else "INDY_GRAB"

	trick_swiped.emit(dir, trick)


func _draw() -> void:
	if not show_debug_stick:
		return
	if _left_touch_id == -1 and show_steer_hint:
		# Faint resting thumbstick so new players know where to steer.
		var vs := get_viewport_rect().size
		var hc := Vector2(minf(170.0, vs.x * 0.16), vs.y - 210.0)
		draw_arc(hc, stick_radius, 0.0, TAU, 32, Color(0.72, 0.96, 1.0, 0.16), 2.0, true)
		draw_circle(hc, 18.0, Color(0.95, 0.99, 1.0, 0.14))
		for d in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
			var tip: Vector2 = hc + d * stick_radius * 0.72
			var side: Vector2 = Vector2(-d.y, d.x) * 7.0
			draw_colored_polygon(PackedVector2Array([tip + d * 9.0, tip + side, tip - side]), Color(0.85, 0.97, 1.0, 0.22))
		draw_string(get_theme_default_font(), hc + Vector2(-60, stick_radius + 22.0), "STEER", HORIZONTAL_ALIGNMENT_CENTER, 120, 13, Color(0.85, 0.97, 1.0, 0.32))
	if _left_touch_id != -1:
		var knob := _left_origin + (_left_current - _left_origin).limit_length(stick_radius)
		draw_arc(_left_origin, stick_radius, 0.0, TAU, 32, Color(0.72, 0.96, 1.0, 0.34), 2.5)
		draw_arc(_left_origin, stick_radius * deadzone_ratio, 0.0, TAU, 16, Color(1.0, 1.0, 1.0, 0.22), 1.5)
		draw_line(_left_origin, knob, Color(0.32, 0.92, 0.98, 0.55), 3.0)
		draw_circle(knob, 24.0, Color(0.95, 0.99, 1.0, 0.62))
	if lean_mode:
		_draw_lean_gauge()
	elif _right_touch_id != -1 and is_stalling:
		draw_arc(_right_origin, 42.0, 0.0, TAU, 28, Color(0.24, 0.92, 0.96, 0.58), 3.5)
	if _tap_ripple_timer > 0.0:
		var t := 1.0 - (_tap_ripple_timer / 0.34)
		draw_arc(_tap_ripple_pos, lerpf(16.0, 56.0, t), 0.0, TAU, 24, Color(0.55, 0.96, 1.0, 0.52 * (1.0 - t)), 2.5)
	if _swipe_trail_timer > 0.0:
		var st := _swipe_trail_timer / 0.42
		draw_line(_swipe_trail_from, _swipe_trail_to, Color(1.0, 0.86, 0.28, 0.78 * st), 4.0)
		draw_circle(_swipe_trail_to, 10.0 * st, Color(1.0, 0.92, 0.45, 0.85 * st))



## Right-thumb weight gauge: up = lean forward (speed), down = lean back (stall).
func _draw_lean_gauge() -> void:
	var font := get_theme_default_font()
	var active := _right_touch_id != -1
	var vs := get_viewport_rect().size
	var c := _right_origin if active else Vector2(vs.x - maxf(150.0, vs.x * 0.13), vs.y - 250.0)
	var a := 0.62 if active else 0.20
	var top := c + Vector2(0.0, -lean_radius)
	var bot := c + Vector2(0.0, lean_radius)
	draw_line(top, bot, Color(0.85, 0.97, 1.0, a * 0.7), 6.0, true)
	draw_line(c + Vector2(-12.0, 0.0), c + Vector2(12.0, 0.0), Color(1.0, 1.0, 1.0, a * 0.6), 2.0)
	var knob := c + Vector2(0.0, -lean_input * lean_radius)
	var col := Color(0.45, 1.0, 0.62, a + 0.2) if lean_input > 0.05 else (Color(1.0, 0.72, 0.35, a + 0.2) if lean_input < -0.05 else Color(0.95, 0.99, 1.0, a + 0.1))
	draw_circle(knob, 20.0 if active else 15.0, col)
	draw_string(font, top + Vector2(-60.0, -12.0), "SPEED", HORIZONTAL_ALIGNMENT_CENTER, 120, 13, Color(0.55, 1.0, 0.65, a + 0.1))
	draw_string(font, bot + Vector2(-60.0, 24.0), "SLOW / STALL", HORIZONTAL_ALIGNMENT_CENTER, 120, 13, Color(1.0, 0.80, 0.45, a + 0.1))
	if not active:
		draw_string(font, c + Vector2(18.0, 5.0), "LEAN", HORIZONTAL_ALIGNMENT_LEFT, 80, 13, Color(0.85, 0.97, 1.0, a + 0.12))
