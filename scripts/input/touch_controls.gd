class_name TouchControls
extends Control

signal trick_swiped(direction: Vector2, trick_name: String)
signal swipe_up_triggered
signal swipe_down_triggered
signal paddle_stroked
signal special_triggered
signal intro_skip_requested

@export var stick_radius: float = 110.0
@export var swipe_threshold: float = 48.0
@export var double_tap_window_sec: float = 0.28
@export var show_debug_stick: bool = true

var steer_input: Vector2 = Vector2.ZERO
var is_stalling: bool = false

var _left_touch_id: int = -1
var _left_origin: Vector2 = Vector2.ZERO
var _left_current: Vector2 = Vector2.ZERO

var _right_touch_id: int = -1
var _right_origin: Vector2 = Vector2.ZERO
var _right_swiped: bool = false
var _last_right_tap_msec: int = 0


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_to_group("touch_controls")


func _unhandled_input(event: InputEvent) -> void:
	var half_w := get_viewport_rect().size.x * 0.5

	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.pressed:
			if touch.position.x < half_w and _left_touch_id == -1:
				_left_touch_id = touch.index
				_left_origin = touch.position
				_left_current = touch.position
				queue_redraw()
			elif touch.position.x >= half_w and _right_touch_id == -1:
				_right_touch_id = touch.index
				_right_origin = touch.position
				_right_swiped = false
				is_stalling = true
				paddle_stroked.emit()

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
				_right_touch_id = -1
				is_stalling = false
				_right_swiped = false

	elif event is InputEventScreenDrag:
		var drag := event as InputEventScreenDrag
		if drag.index == _left_touch_id:
			_left_current = drag.position
			var delta := _left_current - _left_origin
			var clamped := delta.limit_length(stick_radius)
			steer_input = Vector2(clamped.x / stick_radius, -clamped.y / stick_radius)
			queue_redraw()
		elif drag.index == _right_touch_id and not _right_swiped:
			var swipe := drag.position - _right_origin
			if swipe.length() >= swipe_threshold:
				_right_swiped = true
				is_stalling = false
				_emit_swipe(swipe.normalized())


func _process(_delta: float) -> void:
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

	if _right_touch_id == -1:
		is_stalling = Input.is_key_pressed(KEY_SPACE)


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
				intro_skip_requested.emit()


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
	if not show_debug_stick or _left_touch_id == -1:
		return
	var knob := _left_origin + (_left_current - _left_origin).limit_length(stick_radius)
	draw_arc(_left_origin, stick_radius, 0.0, TAU, 32, Color(1.0, 1.0, 1.0, 0.32), 2.5)
	draw_circle(knob, 24.0, Color(1.0, 1.0, 1.0, 0.52))
