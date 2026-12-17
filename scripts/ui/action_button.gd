class_name ActionButton
extends Control

## Round, icon-driven touch button for the surfer's context actions (paddle, stand up, duck dive).
## Draws its own icon, a progress ring (stamina or pop-up timing) and press / ready pulses.
## Tap fires `tapped`; holding past `hold_delay` fires `held_changed(true)` until release.

signal tapped
signal held_changed(is_held: bool)

enum Kind { PADDLE, STAND_UP, DUCK_DIVE }

@export var kind: Kind = Kind.PADDLE
@export var radius: float = 66.0
@export var hold_delay: float = 0.16
@export var caption: String = "PADDLE"
@export var accent: Color = Color(0.36, 0.90, 1.0)

## Ring fill 0..1 (paddle = arm stamina). Negative hides the ring.
var ring_value: float = -1.0
var ring_color: Color = Color(0.45, 1.0, 0.70)
## STAND_UP timing: needle position and the sweet window on the ring (0..1 around the circle).
var needle: float = -1.0
var sweet_from: float = 0.42
var sweet_to: float = 0.86
## When true the button breathes and glows (e.g. inside the pop-up window).
var ready_glow: bool = false
## Blink hard to say "do it now" (STAND UP in the optimal pop-up window).
var flash: bool = false
## Shown but not usable yet (e.g. STAND UP while still paddling into the wave).
var dimmed: bool = false
## Small text under the caption ("HOLD = SPRINT", "NOW!").
var hint: String = ""
## Animation phase for the icon (the paddle arm follows the surfer's stroke).
var icon_phase: float = 0.0

var _pressed: bool = false
var _held: bool = false
var _press_time: float = 0.0
var _touch_index: int = -1
var _pulse: float = 0.0
var _time: float = 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	custom_minimum_size = Vector2(radius * 2.0 + 12.0, radius * 2.0 + 34.0)
	focus_mode = Control.FOCUS_NONE


func _process(delta: float) -> void:
	if not visible:
		if _pressed:
			_release()
		return
	_time += delta
	_pulse = maxf(0.0, _pulse - delta * 3.2)
	if _pressed and not _held:
		_press_time += delta
		if _press_time >= hold_delay:
			_held = true
			held_changed.emit(true)
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var t := event as InputEventScreenTouch
		if t.pressed and _touch_index == -1 and _is_inside(t.position):
			_touch_index = t.index
			_press()
			accept_event()
		elif not t.pressed and t.index == _touch_index:
			_release()
			accept_event()
	elif event is InputEventMouseButton:
		var m := event as InputEventMouseButton
		# Touch is already handled above; ignore the mouse events Android emulates from it.
		if m.device == InputEvent.DEVICE_ID_EMULATION or m.button_index != MOUSE_BUTTON_LEFT:
			return
		if m.pressed and _is_inside(m.position):
			_press()
			accept_event()
		elif not m.pressed and _pressed:
			_release()
			accept_event()


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED and not is_visible_in_tree() and _pressed:
		_release()


## Test / keyboard helper: behaves exactly like a finger tap.
func simulate_tap() -> void:
	_press()
	_release()


func _press() -> void:
	_pressed = true
	_held = false
	_press_time = 0.0
	_pulse = 1.0
	tapped.emit()


func _release() -> void:
	if _held:
		held_changed.emit(false)
	_pressed = false
	_held = false
	_touch_index = -1


func is_held() -> bool:
	return _held


func _center() -> Vector2:
	return Vector2(size.x * 0.5, radius + 6.0)


func _is_inside(p: Vector2) -> bool:
	# Generous hit area: a little larger than the drawn circle for thumbs.
	return p.distance_to(_center()) <= radius * 1.18


func _draw() -> void:
	var c := _center()
	var press_scale := 0.94 if _pressed else 1.0
	var breathe := (0.5 + 0.5 * sin(_time * 9.0)) if ready_glow else 0.0
	var blink := 0.0
	if flash:
		blink = 1.0 if fmod(_time, 0.24) < 0.13 else 0.25
	var r := radius * press_scale * (1.0 + 0.05 * breathe + 0.07 * blink)
	var col := accent
	if dimmed:
		col = Color(accent.r * 0.55 + 0.2, accent.g * 0.55 + 0.2, accent.b * 0.55 + 0.2, 0.55)
	if flash:
		# Bright pulsing fill + white halo so it reads instantly in a thumb's peripheral vision.
		draw_circle(c, r + 22.0 * blink + 6.0, Color(1.0, 1.0, 0.85, 0.30 * blink))
		draw_circle(c, r, Color(col.r, col.g, col.b, 0.55 + 0.4 * blink))

	# Glow + body
	if ready_glow or _pulse > 0.0:
		var g := maxf(breathe * 0.55, _pulse * 0.7)
		draw_circle(c, r + 16.0 * g + 4.0, Color(col.r, col.g, col.b, 0.22 * g))
	draw_circle(c, r, Color(0.04, 0.10, 0.14, 0.62))
	draw_circle(c, r - 4.0, Color(col.r * 0.25, col.g * 0.30, col.b * 0.32, 0.55))
	draw_arc(c, r, 0.0, TAU, 48, Color(col.r, col.g, col.b, 0.85), 2.5, true)

	# Ring: stamina or pop-up timing window
	var ring_r := r + 7.0
	if kind == Kind.STAND_UP and needle >= 0.0:
		var start := -PI * 0.5
		draw_arc(c, ring_r, 0.0, TAU, 56, Color(1, 1, 1, 0.16), 6.0, true)
		draw_arc(c, ring_r, start + TAU * sweet_from, start + TAU * sweet_to, 32, Color(0.40, 1.0, 0.62, 0.85), 6.0, true)
		draw_arc(c, ring_r, start, start + TAU * clampf(needle, 0.0, 1.0), 48, Color(1, 1, 1, 0.55), 2.0, true)
		var a := start + TAU * clampf(needle, 0.0, 1.0)
		draw_circle(c + Vector2(cos(a), sin(a)) * ring_r, 7.5, Color(1, 1, 1, 0.95))
	elif ring_value >= 0.0:
		draw_arc(c, ring_r, 0.0, TAU, 48, Color(1, 1, 1, 0.14), 5.0, true)
		draw_arc(c, ring_r, -PI * 0.5, -PI * 0.5 + TAU * clampf(ring_value, 0.0, 1.0), 48, ring_color, 5.0, true)

	# Icon
	var icon_col := Color(0.95, 0.99, 1.0, 0.45 if dimmed else 0.96)
	match kind:
		Kind.PADDLE:
			_draw_paddle_icon(c + Vector2(-r * 0.04, r * 0.02), r * 0.80, icon_col)
		Kind.STAND_UP:
			_draw_stand_icon(c, r * 0.72, icon_col)
		Kind.DUCK_DIVE:
			_draw_duck_icon(c, r * 0.74, icon_col)

	# Caption + hint under the button
	var font := get_theme_default_font()
	var fs := 15 if radius >= 50.0 else 12
	var cap_y := c.y + r + 22.0
	draw_string_outline(font, Vector2(0, cap_y), caption, HORIZONTAL_ALIGNMENT_CENTER, size.x, fs, 4, Color(0, 0, 0, 0.75))
	draw_string(font, Vector2(0, cap_y), caption, HORIZONTAL_ALIGNMENT_CENTER, size.x, fs, Color(col.r, col.g, col.b, 1.0))
	if not hint.is_empty():
		var hy := c.y - r - 12.0
		var hint_col := Color(1.0, 0.95, 0.55) if ready_glow else Color(0.88, 0.95, 1.0, 0.85)
		draw_string_outline(font, Vector2(0, hy), hint, HORIZONTAL_ALIGNMENT_CENTER, size.x, 13, 4, Color(0, 0, 0, 0.7))
		draw_string(font, Vector2(0, hy), hint, HORIZONTAL_ALIGNMENT_CENTER, size.x, 13, hint_col)


## Prone surfer on a board with one arm windmilling overhand; follows `icon_phase`.
func _draw_paddle_icon(c: Vector2, s: float, col: Color) -> void:
	var water_y := c.y + s * 0.42
	_draw_wave_line(Vector2(c.x - s, water_y), s * 2.0, s * 0.07, Color(0.55, 0.92, 1.0, 0.9))
	var board_l := Vector2(c.x - s * 0.82, water_y - s * 0.12)
	var board_r := Vector2(c.x + s * 0.86, water_y - s * 0.20)
	draw_line(board_l, board_r, col, 4.0, true)
	var hip := Vector2(c.x - s * 0.35, water_y - s * 0.24)
	var shoulder := Vector2(c.x + s * 0.30, water_y - s * 0.34)
	draw_line(hip, shoulder, col, 5.0, true)
	draw_line(hip, board_l + Vector2(s * 0.05, -s * 0.04), col, 4.0, true)
	draw_circle(shoulder + Vector2(s * 0.24, -s * 0.10), s * 0.15, col)
	# Overhand arm: sweeps over the top (recovery) then down through the water (pull).
	var a := -PI * 0.5 + TAU * fposmod(icon_phase, 1.0)
	var hand := shoulder + Vector2(cos(a) * s * 0.62, sin(a) * s * 0.62)
	var elbow := shoulder.lerp(hand, 0.5) + Vector2(0, -s * 0.22)
	draw_polyline(PackedVector2Array([shoulder, elbow, hand]), col, 4.0, true)
	draw_circle(hand, s * 0.07, col)
	# Motion arc
	draw_arc(shoulder, s * 0.74, a - 1.1, a - 0.15, 12, Color(col.r, col.g, col.b, 0.35), 2.0, true)


## Surfer popping to their feet on a board dropping down the face, with an up arrow.
func _draw_stand_icon(c: Vector2, s: float, col: Color) -> void:
	var face := PackedVector2Array()
	for i in range(13):
		var t := float(i) / 12.0
		face.append(Vector2(c.x - s + t * s * 2.0, c.y + s * 0.62 - sin(t * PI * 0.9) * s * 0.42))
	draw_polyline(face, Color(0.55, 0.92, 1.0, 0.9), 3.0, true)
	var bl := Vector2(c.x - s * 0.68, c.y + s * 0.28)
	var br := Vector2(c.x + s * 0.50, c.y + s * 0.50)
	draw_line(bl, br, col, 4.5, true)
	var ff := bl.lerp(br, 0.30)
	var bf := bl.lerp(br, 0.72)
	var hip := Vector2(c.x - s * 0.02, c.y - s * 0.08)
	draw_polyline(PackedVector2Array([ff, Vector2(c.x - s * 0.26, c.y + s * 0.04), hip]), col, 4.0, true)
	draw_polyline(PackedVector2Array([bf, Vector2(c.x + s * 0.24, c.y + s * 0.10), hip]), col, 4.0, true)
	var chest := hip + Vector2(-s * 0.06, -s * 0.40)
	draw_line(hip, chest, col, 5.0, true)
	draw_line(chest, chest + Vector2(-s * 0.42, s * 0.06), col, 3.5, true)
	draw_line(chest, chest + Vector2(s * 0.36, s * 0.14), col, 3.5, true)
	draw_circle(chest + Vector2(0, -s * 0.18), s * 0.14, col)
	# Up arrow
	var ax := c.x + s * 0.78
	var bob := sin(_time * 7.0) * s * 0.06
	draw_line(Vector2(ax, c.y + s * 0.05 + bob), Vector2(ax, c.y - s * 0.62 + bob), col, 4.0, true)
	draw_colored_polygon(PackedVector2Array([
		Vector2(ax - s * 0.17, c.y - s * 0.46 + bob), Vector2(ax + s * 0.17, c.y - s * 0.46 + bob), Vector2(ax, c.y - s * 0.78 + bob)
	]), col)


## Board pushing under a breaking lip, with a down arrow.
func _draw_duck_icon(c: Vector2, s: float, col: Color) -> void:
	var lip := PackedVector2Array()
	for i in range(14):
		var t := float(i) / 13.0
		lip.append(c + Vector2(-s + t * s * 1.7, -s * 0.35 - sin(t * PI) * s * 0.35))
	draw_polyline(lip, Color(0.55, 0.92, 1.0, 0.9), 3.0, true)
	draw_line(c + Vector2(-s * 0.6, s * 0.35), c + Vector2(s * 0.5, s * 0.55), col, 4.0, true)
	var bob := sin(_time * 7.0) * s * 0.06
	draw_line(c + Vector2(s * 0.1, -s * 0.15 + bob), c + Vector2(s * 0.1, s * 0.22 + bob), col, 4.0, true)
	draw_colored_polygon(PackedVector2Array([
		c + Vector2(-s * 0.08, s * 0.12 + bob), c + Vector2(s * 0.28, s * 0.12 + bob), c + Vector2(s * 0.1, s * 0.36 + bob)
	]), col)


func _draw_wave_line(start: Vector2, width: float, amp: float, col: Color) -> void:
	var pts := PackedVector2Array()
	for i in range(17):
		var t := float(i) / 16.0
		pts.append(start + Vector2(t * width, sin(t * TAU * 2.0 + _time * 3.0) * amp))
	draw_polyline(pts, col, 2.5, true)
