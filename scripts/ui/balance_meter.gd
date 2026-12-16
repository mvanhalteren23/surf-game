class_name BalanceMeter
extends Control

## Tube balance needle. Top = shoved up toward the lip, bottom = sucked down into the foam ball.
## The green "safe" band shrinks as the tube gets harder; the needle turns red near the edges.

var value: float = 0.0
var difficulty: float = 0.0
var danger: float = 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func set_state(v: float, diff: float, fail_ratio: float) -> void:
	value = clampf(v, -1.0, 1.0)
	difficulty = diff
	danger = clampf(fail_ratio, 0.0, 1.0)
	queue_redraw()


func _draw() -> void:
	var font := get_theme_default_font()
	var w := size.x
	var h := size.y
	var cx := w * 0.5
	var top := 26.0
	var bot := h - 26.0
	var mid := (top + bot) * 0.5
	var half := (bot - top) * 0.5
	var track := Rect2(cx - 9.0, top, 18.0, bot - top)
	draw_rect(track, Color(0.02, 0.10, 0.16, 0.55))
	# Red ends, green safe band that narrows with difficulty.
	var safe := lerpf(0.55, 0.22, clampf(difficulty, 0.0, 1.0)) - maxf(0.0, difficulty - 1.0) * 0.12
	draw_rect(Rect2(cx - 9.0, top, 18.0, half * 0.18), Color(1.0, 0.30, 0.25, 0.55))
	draw_rect(Rect2(cx - 9.0, bot - half * 0.18, 18.0, half * 0.18), Color(1.0, 0.30, 0.25, 0.55))
	draw_rect(Rect2(cx - 9.0, mid - half * safe, 18.0, half * safe * 2.0), Color(0.30, 1.0, 0.55, 0.38))
	draw_rect(track, Color(0.85, 0.97, 1.0, 0.55), false, 2.0)
	var y := mid - value * half
	var near_edge := absf(value) > safe
	var col := Color(1.0, 0.35, 0.30) if (near_edge or danger > 0.0) else Color(0.95, 1.0, 0.98)
	draw_colored_polygon(PackedVector2Array([
		Vector2(cx - 22.0, y - 8.0), Vector2(cx - 22.0, y + 8.0), Vector2(cx - 8.0, y)]), col)
	draw_colored_polygon(PackedVector2Array([
		Vector2(cx + 22.0, y - 8.0), Vector2(cx + 22.0, y + 8.0), Vector2(cx + 8.0, y)]), col)
	draw_line(Vector2(cx - 9.0, y), Vector2(cx + 9.0, y), col, 3.0)
	draw_string(font, Vector2(0.0, 18.0), "LIP", HORIZONTAL_ALIGNMENT_CENTER, w, 13, Color(1.0, 0.78, 0.70, 0.9))
	draw_string(font, Vector2(0.0, h - 6.0), "FOAM", HORIZONTAL_ALIGNMENT_CENTER, w, 13, Color(1.0, 0.78, 0.70, 0.9))
	# Counter-steer hint arrow on the side the needle needs to go.
	if absf(value) > safe * 0.8:
		var dir := 1.0 if value < 0.0 else -1.0
		var ay := mid + (-dir) * (half * 0.45)
		var tip := Vector2(w - 8.0, ay - dir * 12.0)
		draw_colored_polygon(PackedVector2Array([tip, Vector2(w - 18.0, ay), Vector2(w + 2.0, ay)]), Color(1.0, 0.86, 0.35, 0.9))
