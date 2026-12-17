class_name BalanceMeter
extends Control

## Tube balance bar, drawn big and horizontal along the bottom of the screen.
## Left = sucked down into the FOAM ball, right = shoved up the wall into the LIP (the wall is on the
## right in the behind-the-rider tube view, so pushing the stick toward the safe side feels natural).
## The green safe band shrinks as the tube gets harder; the needle turns red near the ends.

var value: float = 0.0
var difficulty: float = 0.0
var danger: float = 0.0
var _time: float = 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(delta: float) -> void:
	if visible:
		_time += delta
		queue_redraw()


func set_state(v: float, diff: float, fail_ratio: float) -> void:
	value = clampf(v, -1.0, 1.0)
	difficulty = diff
	danger = clampf(fail_ratio, 0.0, 1.0)
	queue_redraw()


## Same shrinking rule the HUD has always used; exposed for tests.
func safe_half_width() -> float:
	return lerpf(0.55, 0.22, clampf(difficulty, 0.0, 1.0)) - maxf(0.0, difficulty - 1.0) * 0.12


func _draw() -> void:
	var font := get_theme_default_font()
	var w := size.x
	var h := size.y
	var side_pad := 70.0
	var left := side_pad
	var right := w - side_pad
	var mid := (left + right) * 0.5
	var half := (right - left) * 0.5
	var bar_h := 36.0
	var cy := h * 0.5 + 6.0
	var track := Rect2(left, cy - bar_h * 0.5, right - left, bar_h)

	draw_rect(Rect2(track.position - Vector2(6, 6), track.size + Vector2(12, 12)), Color(0.0, 0.05, 0.09, 0.45))
	draw_rect(track, Color(0.02, 0.10, 0.16, 0.62))
	var end_w := half * 0.18
	draw_rect(Rect2(left, track.position.y, end_w, bar_h), Color(1.0, 0.30, 0.25, 0.60))
	draw_rect(Rect2(right - end_w, track.position.y, end_w, bar_h), Color(1.0, 0.30, 0.25, 0.60))
	var safe := safe_half_width()
	draw_rect(Rect2(mid - half * safe, track.position.y, half * safe * 2.0, bar_h), Color(0.30, 1.0, 0.55, 0.42))
	draw_line(Vector2(mid, track.position.y - 4.0), Vector2(mid, track.end.y + 4.0), Color(1, 1, 1, 0.55), 2.0)
	draw_rect(track, Color(0.85, 0.97, 1.0, 0.70), false, 3.0)

	# Needle.
	var x := mid + value * half
	var near_edge := absf(value) > safe
	var col := Color(1.0, 0.35, 0.30) if (near_edge or danger > 0.0) else Color(0.97, 1.0, 0.98)
	draw_colored_polygon(PackedVector2Array([
		Vector2(x - 16.0, track.position.y - 24.0), Vector2(x + 16.0, track.position.y - 24.0), Vector2(x, track.position.y - 2.0)]), col)
	draw_colored_polygon(PackedVector2Array([
		Vector2(x - 16.0, track.end.y + 24.0), Vector2(x + 16.0, track.end.y + 24.0), Vector2(x, track.end.y + 2.0)]), col)
	draw_line(Vector2(x, track.position.y), Vector2(x, track.end.y), col, 6.0)

	draw_string(font, Vector2(0.0, cy + 8.0), "FOAM", HORIZONTAL_ALIGNMENT_CENTER, side_pad - 6.0, 18, Color(1.0, 0.80, 0.70, 0.95))
	draw_string(font, Vector2(right + 6.0, cy + 8.0), "LIP", HORIZONTAL_ALIGNMENT_CENTER, side_pad - 6.0, 18, Color(1.0, 0.80, 0.70, 0.95))
	draw_string(font, Vector2(left, track.position.y - 30.0), "TUBE BALANCE", HORIZONTAL_ALIGNMENT_CENTER, right - left, 16, Color(0.85, 0.97, 1.0, 0.85))

	# Push-this-way hint when drifting out of the green: a pulsing arrow on the safe side.
	if absf(value) > safe * 0.8:
		var dir := -1.0 if value > 0.0 else 1.0
		var pulse := 0.6 + 0.4 * sin(_time * 12.0)
		var ax := mid + dir * half * 0.32
		var ay := track.end.y + 40.0
		draw_colored_polygon(PackedVector2Array([
			Vector2(ax + dir * 22.0, ay), Vector2(ax - dir * 10.0, ay - 14.0), Vector2(ax - dir * 10.0, ay + 14.0)]),
			Color(1.0, 0.86, 0.35, pulse))
		draw_string(font, Vector2(ax - 90.0 + dir * 70.0, ay + 6.0), "PUSH", HORIZONTAL_ALIGNMENT_CENTER, 180.0, 15, Color(1.0, 0.90, 0.55, pulse))
