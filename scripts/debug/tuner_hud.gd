class_name TunerHUD
extends CanvasLayer

signal reset_heat_requested

@export var surfer: SurferController
@export var wave_surface: WaveSurface

var _game_loop: GameLoop
var _social_client: SocialClient
var _audio_controller: AudioController
var _multi_ghost: MultiGhostManager
var _heat_label: Label
var _timer_label: Label
var _waves_label: Label
var _pocket_label: Label
var _rival_label: Label
var _special_bar: ProgressBar
var _special_label: Label
var _telemetry_label: Label
var _banner_label: Label
var _prompt_label: Label
var _gauge_label: Label
var _gauge_bar: ProgressBar
var _stand_up_btn: ActionButton
var _paddle_btn: ActionButton
var _duck_btn: ActionButton
var _balance_meter: BalanceMeter
var _skip_intro_btn: Button
var _special_btn: Button
var _guides_btn: Button
var _mute_btn: Button
var _ghosts_btn: Button
var _combo_pill: PanelContainer
var _combo_label: Label
var _combo_timer_bar: ProgressBar
var _mist_edges: Array[ColorRect] = []
var _banner_timer: float = 0.0
var _mission_label: Label
var _mission_refresh: float = 0.0
var _last_chase_target_name: String = ""
var _last_chase_target_score: int = 0
var _passed_all_announced: bool = false

var _tuner_panel: PanelContainer
var _tune_btn: Button


func _ready() -> void:
	layer = 10
	_game_loop = get_parent() as GameLoop
	if surfer == null:
		surfer = get_parent().get_node_or_null("SurferController") as SurferController
	if wave_surface == null:
		wave_surface = get_parent().get_node_or_null("WaveSurface") as WaveSurface
	_social_client = get_parent().get_node_or_null("SocialClient") as SocialClient
	_audio_controller = get_parent().get_node_or_null("AudioController") as AudioController
	_multi_ghost = get_parent().get_node_or_null("MultiGhostManager") as MultiGhostManager

	_build_ui()
	_connect_signals()


func _process(delta: float) -> void:
	if _banner_timer > 0.0:
		_banner_timer -= delta
		if _banner_timer <= 0.0:
			_banner_label.text = ""

	if _game_loop != null and _mission_label != null:
		_mission_refresh -= delta
		if _mission_refresh <= 0.0:
			_mission_refresh = 0.25
			_mission_label.text = _game_loop.progression.get_hud_line() if _game_loop.progression != null else ""

	if _game_loop != null:
		var rem := int(ceilf(_game_loop.time_remaining))
		var mins := rem / 60
		var secs := rem % 60
		_timer_label.text = "TIME: %02d:%02d" % [mins, secs]

	if surfer != null:
		var state_name: String = SurferController.State.keys()[surfer.state]
		var board_name: String = SurferController.BoardType.keys()[surfer.board_type]
		var pb := 0
		if _game_loop != null and _game_loop.progression != null:
			pb = _game_loop.progression.get_pb(_game_loop.current_spot.spot_id)
		if pb > 0 and surfer.total_score > pb:
			_heat_label.text = "SCORE: %d  ★ PB PACE  |  HEAT: %.2f/20" % [surfer.total_score, surfer.heat_total]
		elif pb > 0:
			_heat_label.text = "SCORE: %d / PB %d  |  HEAT: %.2f/20" % [surfer.total_score, pb, surfer.heat_total]
		else:
			_heat_label.text = "SCORE: %d  |  HEAT: %.2f/20" % [surfer.total_score, surfer.heat_total]
		_waves_label.text = "TOP 2: %.2f + %.2f  |  LIVE: %.1f  |  FLOW: %.1fx" % [
			surfer.best_waves[0],
			surfer.best_waves[1],
			surfer.live_wave_score,
			surfer.flow_multiplier,
		]
		var pocket_pct := int(roundf(surfer.pocket_ratio * 100.0))
		var fin_tag := "DRIFT %.0f°" % surfer.fin_slip_deg if surfer.is_fin_drifting else "GRIP %.0f°" % surfer.fin_slip_deg
		var set_tag := wave_surface.set_label if wave_surface != null else "SET"
		_telemetry_label.text = "%s (%s) | %.1f m/s | POCKET %d%% | %s | %s (%s)" % [
			state_name,
			board_name,
			surfer.speed_z,
			pocket_pct,
			fin_tag,
			surfer.upcoming_section_name,
			set_tag,
		]
		_update_rival_chase()
		_update_special_ui()
		_update_phase_gauge()
		_update_action_buttons()
		_update_combo_and_mist_fx()


func _update_rival_chase() -> void:
	if _rival_label == null or _social_client == null or surfer == null:
		return
	var sc := surfer.total_score
	if sc == 0:
		_passed_all_announced = false
	if _last_chase_target_score > 0 and sc > _last_chase_target_score:
		show_banner("PASSED %s ON DAILY LADDER!" % _last_chase_target_name.to_upper(), Color(0.42, 1.0, 0.78), 2.2)
		if _audio_controller != null:
			_audio_controller.play_rival_pass()
		_last_chase_target_score = 0

	var target := _social_client.get_next_rival_target(sc)
	if bool(target.get("has_target", false)):
		var r_name := str(target.get("name", "Rival"))
		var r_score := int(target.get("score", 0))
		var r_rank := int(target.get("rank", 1))
		var delta_pts := maxi(0, int(target.get("delta", r_score - sc)))
		var prefix := "FRIEND" if bool(target.get("is_friend", false)) else "#%d" % r_rank
		_rival_label.text = "CHASING %s %s: %d (+%d)" % [prefix, r_name, r_score, delta_pts]
		_rival_label.add_theme_color_override("font_color", Color(0.45, 0.98, 0.80) if bool(target.get("is_friend", false)) else Color(1.0, 0.86, 0.45))
		_last_chase_target_name = r_name
		_last_chase_target_score = r_score
		_passed_all_announced = false
	else:
		_rival_label.text = "#1 DAILY LEADER! (%d PTS)" % sc
		_rival_label.add_theme_color_override("font_color", Color(1.0, 0.88, 0.25))
		if sc > 0 and not _passed_all_announced:
			_passed_all_announced = true
			if _audio_controller != null:
				_audio_controller.play_rival_pass()


func _update_combo_and_mist_fx() -> void:
	if surfer == null:
		return
	if _combo_pill != null and _combo_label != null:
		var chain := surfer.trick_system.combo_chain
		var cscore := surfer.trick_system.combo_score
		var show_combo := chain > 0 and cscore > 0 and surfer.state != SurferController.State.INTRO_BEACH
		_combo_pill.visible = show_combo
		if show_combo:
			_combo_label.text = "%dx COMBO  •  %d PTS" % [chain, cscore]
			_combo_pill.modulate = Color(1.0, 0.88, 0.30) if surfer.special_active else Color(0.55, 0.96, 0.94)
			if _combo_timer_bar != null:
				_combo_timer_bar.value = clampf((surfer.trick_system.combo_timer / TrickSystem.COMBO_WINDOW_SEC) * 100.0, 0.0, 100.0)

	var b_depth := clampf(surfer.barrel_depth, 0.0, 1.0)
	var spit_t := clampf(surfer.tube_spit_boost_timer / 1.4, 0.0, 1.0)
	var mist_alpha := clampf(b_depth * (0.16 + surfer.tube_spit_charge * 0.16) + spit_t * 0.28, 0.0, 0.42)
	var mist_col := Color(0.86, 0.98, 1.0, mist_alpha) if spit_t > 0.05 else Color(0.52, 0.90, 0.94, mist_alpha)
	for rect in _mist_edges:
		rect.visible = mist_alpha > 0.01
		rect.color = mist_col


func _update_special_ui() -> void:
	if _special_bar == null or surfer == null:
		return
	_special_bar.value = surfer.special_meter * 100.0
	if surfer.special_active:
		_special_label.text = "SPECIAL ACTIVE! (CHRIST AIR / BENIHANA)"
		_special_label.add_theme_color_override("font_color", Color(1.0, 0.86, 0.25))
		_special_bar.modulate = Color(1.0, 0.84, 0.22)
	elif surfer.special_meter >= 0.99:
		_special_label.text = "SPECIAL READY! TAP ⚡ OR DOUBLE-TAP RIGHT"
		_special_label.add_theme_color_override("font_color", Color(1.0, 0.90, 0.32))
		_special_bar.modulate = Color(1.0, 0.88, 0.28)
	else:
		_special_label.text = "SPECIAL METER: %d%%" % int(roundf(surfer.special_meter * 100.0))
		_special_label.add_theme_color_override("font_color", Color(0.75, 0.90, 0.98))
		_special_bar.modulate = Color(0.32, 0.88, 0.96)


func _make_action_button(kind: ActionButton.Kind, caption: String, accent: Color, r: float, ins: Vector4, extra_right: float) -> ActionButton:
	var b := ActionButton.new()
	b.kind = kind
	b.caption = caption
	b.accent = accent
	b.radius = r
	b.visible = false
	var w := r * 2.0 + 40.0
	var h := r * 2.0 + 64.0
	b.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	b.offset_right = -(ins.z + 28.0 + extra_right)
	b.offset_left = b.offset_right - w
	b.offset_bottom = -(ins.w + 64.0)
	b.offset_top = b.offset_bottom - h
	return b


func _update_action_buttons() -> void:
	if _balance_meter != null and surfer != null:
		var in_tube := surfer.state == SurferController.State.BARREL
		_balance_meter.visible = in_tube
		if in_tube:
			_balance_meter.set_state(surfer.tube_balance, surfer.tube_balance_difficulty, surfer.get_tube_balance_fail_ratio())

	if _stand_up_btn != null and surfer != null:
		var paddling_in := surfer.state == SurferController.State.PADDLE
		var dropping := surfer.state == SurferController.State.DROP_IN
		_stand_up_btn.visible = paddling_in or dropping
		if dropping:
			# Optimal pop-up window: the button flashes.
			var in_sweet := surfer.is_optimal_stand_up_time()
			_stand_up_btn.dimmed = false
			_stand_up_btn.needle = surfer.drop_progress
			_stand_up_btn.ready_glow = in_sweet
			_stand_up_btn.flash = in_sweet
			_stand_up_btn.hint = "NOW!" if in_sweet else ("WAIT..." if surfer.drop_progress < surfer.popup_sweet_from else "LATE!")
		elif paddling_in:
			var wave_close := surfer.tail_lift_ratio > 0.05 or surfer.paddle_eta_sec < 2.0
			# Always pressable; it just flashes when the timing is perfect.
			_stand_up_btn.dimmed = false
			_stand_up_btn.needle = -1.0
			_stand_up_btn.ready_glow = false
			_stand_up_btn.flash = false
			_stand_up_btn.hint = "GET READY..." if wave_close else "WAIT FOR THE WAVE"
		else:
			_stand_up_btn.flash = false

	if _paddle_btn != null and surfer != null:
		var paddling := surfer.state == SurferController.State.PADDLE
		_paddle_btn.visible = paddling
		if paddling:
			var st := surfer.paddle_stamina
			_paddle_btn.ring_value = st
			_paddle_btn.ring_color = Color(0.45, 1.0, 0.70) if st > 0.45 else (Color(1.0, 0.80, 0.30) if st > 0.2 else Color(1.0, 0.40, 0.30))
			_paddle_btn.icon_phase = surfer.paddle_anim_phase
			var sprint_zone := surfer.tail_lift_ratio > 0.05 or surfer.paddle_eta_sec < 3.0
			_paddle_btn.ready_glow = sprint_zone and st > 0.2
			if st < 0.22:
				_paddle_btn.hint = "REST YOUR ARMS"
			elif sprint_zone:
				_paddle_btn.hint = "HOLD = SPRINT!"
			else:
				_paddle_btn.hint = "TAP • HOLD = SPRINT"
		elif _paddle_btn.is_held():
			var tc := get_tree().get_first_node_in_group("touch_controls") as TouchControls
			if tc != null:
				tc.paddle_button_held = false

	if _duck_btn != null and surfer != null:
		_duck_btn.visible = surfer.state == SurferController.State.PADDLE and surfer.duck_dive_alert
		_duck_btn.ready_glow = true

	if _skip_intro_btn != null and surfer != null:
		_skip_intro_btn.visible = surfer.state == SurferController.State.INTRO_BEACH and surfer._intro_timer > 0.35

	if _special_btn != null and surfer != null:
		var can_activate := (not surfer.special_active and surfer.special_meter >= 0.99 and surfer.state in [SurferController.State.CARVE, SurferController.State.BARREL, SurferController.State.AIR])
		var can_sig_air := (surfer.special_active and surfer.state == SurferController.State.AIR)
		_special_btn.visible = can_activate or can_sig_air
		if can_sig_air:
			_special_btn.text = "⚡ SIGNATURE AIR!"
		elif can_activate:
			_special_btn.text = "⚡ ACTIVATE SPECIAL!"


func _update_phase_gauge() -> void:
	match surfer.state:
		SurferController.State.INTRO_BEACH:
			_gauge_label.text = "BUILDING WAVE INTRO (%.0f%%) — DOUBLE-TAP TO SKIP" % (surfer.intro_progress * 100.0)
			_gauge_bar.value = surfer.intro_progress * 100.0
		SurferController.State.PADDLE:
			if surfer.duck_dive_alert:
				_gauge_label.text = "WHITEWATER CHOP — SWIPE DOWN (K) TO DUCK DIVE"
				_gauge_bar.value = 100.0
			else:
				_gauge_label.text = "ARM STAMINA: %.0f%%   |   SWELL ETA: %.0fs" % [
					surfer.paddle_stamina * 100.0,
					surfer.paddle_eta_sec,
				]
				_gauge_bar.value = surfer.paddle_stamina * 100.0
		SurferController.State.DROP_IN:
			_gauge_label.text = "DROP BALANCE: %.0f%%" % [clampf((1.0 - absf(surfer.drop_balance)) * 100.0, 0.0, 100.0)]
			_gauge_bar.value = surfer.drop_progress * 100.0
		SurferController.State.CARVE:
			if surfer.rail_catch_risk > 0.15:
				_gauge_label.text = "RAIL BOGGING"
				_gauge_bar.value = surfer.rail_catch_risk * 100.0
			else:
				_gauge_label.text = "BOTTOM TURN DRIVE"
				_gauge_bar.value = surfer.bottom_turn_charge * 100.0
		SurferController.State.BARREL:
			_gauge_label.text = "TUBE SPIT CHARGE: %.0f%%" % (surfer.tube_spit_charge * 100.0)
			_gauge_bar.value = surfer.tube_spit_charge * 100.0
		SurferController.State.AIR:
			var air_ft := surfer.current_air_height_above_lip * 3.28084
			_gauge_label.text = "AIR HEIGHT: %.1f FT (8 FT MAX) — ALIGN LANDING" % air_ft
			_gauge_bar.value = clampf((air_ft / 8.0) * 100.0, 0.0, 100.0)
		_:
			_gauge_label.text = "WIPEOUT — TAP RIGHT OR ↻ WAVE TO RETRY"
			_gauge_bar.value = 0.0


func show_banner(msg: String, color: Color, duration: float = 2.2) -> void:
	_banner_label.text = msg
	_banner_label.add_theme_color_override("font_color", color)
	_banner_timer = duration


func _connect_signals() -> void:
	if surfer == null:
		return
	surfer.flow_updated.connect(_on_flow_updated)
	surfer.trick_landed.connect(_on_trick_landed)
	surfer.wipeout_occurred.connect(_on_wipeout)
	surfer.wave_scored.connect(_on_wave_scored)
	surfer.prompt_updated.connect(_on_prompt_updated)
	surfer.special_state_changed.connect(_on_special_changed)


func _on_special_changed(_meter: float, is_active: bool) -> void:
	if is_active:
		show_banner("SPECIAL MODE! CHRIST AIR & BENIHANA UNLOCKED", Color(1.0, 0.86, 0.25), 2.4)


func _on_flow_updated(_mult: float, is_critical: bool) -> void:
	if is_critical:
		_pocket_label.text = "POSITION: POWER POCKET"
		_pocket_label.add_theme_color_override("font_color", Color(0.45, 0.96, 0.85))
	else:
		_pocket_label.text = "POSITION: OPEN FACE"
		_pocket_label.add_theme_color_override("font_color", Color(0.78, 0.84, 0.90))


func _on_trick_landed(trick_name: String, points: int, freshness: float) -> void:
	var stale := " (REPEAT)" if freshness < 0.55 else ""
	var pts_txt := ("  +%d" % points) if points > 0 else ""
	var col := Color(0.95, 0.78, 0.35) if "SKETCHY" in trick_name else Color(0.88, 0.98, 0.92)
	if "CHRIST" in trick_name or "BENIHANA" in trick_name or "SPIT" in trick_name or "PERFECT" in trick_name or "WEDGE" in trick_name or "SLAB" in trick_name:
		col = Color(1.0, 0.86, 0.28)
	show_banner("%s%s%s" % [trick_name, pts_txt, stale], col, 1.7)


func _on_wipeout(reason: String) -> void:
	show_banner("WIPEOUT — %s" % reason.replace("_", " "), Color(1.0, 0.38, 0.34), 2.2)


func _on_wave_scored(wave_score: float, band: String, judges: Array, _heat_total: float) -> void:
	var j_txt := "%.1f | %.1f | %.1f" % [judges[0], judges[1], judges[2]] if judges.size() >= 3 else ""
	var note := ("  —  %s" % surfer.last_judge_note) if (surfer != null and surfer.last_judge_note != "") else ""
	var col := Color(1.0, 0.88, 0.32) if wave_score >= 8.0 else Color(0.85, 0.96, 0.92)
	show_banner("%.2f %s  [%s]%s" % [wave_score, band, j_txt, note], col, 3.6)


func _on_prompt_updated(msg: String, color: Color) -> void:
	_prompt_label.text = msg
	_prompt_label.add_theme_color_override("font_color", color)


func _apply_break_preset(preset: String) -> void:
	var spot_id := "DAWN_REEF"
	match preset:
		"DAWN REEF", "PIPELINE", "DAWN_REEF":
			spot_id = "DAWN_REEF"
		"EMERALD PT", "TRESTLES", "EMERALD_POINT":
			spot_id = "EMERALD_POINT"
		"SUNSET SLAB", "TEAHUPOO", "SUNSET_SLAB":
			spot_id = "SUNSET_SLAB"

	var spot := SurfSpotConfig.get_spot(spot_id)
	if _game_loop != null:
		_game_loop.apply_surf_spot(spot_id, false)
	elif wave_surface != null:
		wave_surface.apply_spot(spot)
	show_banner("%s — %s" % [spot.display_name.to_upper(), spot.subtitle.to_upper()], Color(0.70, 0.96, 1.0), 2.2)


func _get_safe_insets() -> Vector4:
	# Returns Vector4(left, top, right, bottom) safe-area padding for punch-hole / rounded phone displays
	var win_sz := DisplayServer.window_get_size()
	var safe := DisplayServer.get_display_safe_area()
	if win_sz.x <= 0 or win_sz.y <= 0 or safe.size.x <= 0 or safe.size.y <= 0:
		return Vector4(24.0, 16.0, 24.0, 20.0)
	var vp := get_viewport().get_visible_rect().size
	var sx := vp.x / float(win_sz.x)
	var sy := vp.y / float(win_sz.y)
	var l := maxf(24.0, float(safe.position.x) * sx + 12.0)
	var t := maxf(16.0, float(safe.position.y) * sy + 8.0)
	var r := maxf(24.0, float(win_sz.x - (safe.position.x + safe.size.x)) * sx + 12.0)
	var b := maxf(20.0, float(win_sz.y - (safe.position.y + safe.size.y)) * sy + 10.0)
	return Vector4(l, t, r, b)


func _build_ui() -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	# Lightweight 4-edge barrel mist & Tube Spit Boost vignette
	_mist_edges.clear()
	for spec in [
		[Control.PRESET_TOP_WIDE, 0.0, 0.0, 0.0, 38.0],
		[Control.PRESET_BOTTOM_WIDE, 0.0, -38.0, 0.0, 0.0],
		[Control.PRESET_LEFT_WIDE, 0.0, 0.0, 44.0, 0.0],
		[Control.PRESET_RIGHT_WIDE, -44.0, 0.0, 0.0, 0.0],
	]:
		var edge := ColorRect.new()
		edge.set_anchors_preset(spec[0])
		edge.offset_left = spec[1]
		edge.offset_top = spec[2]
		edge.offset_right = spec[3]
		edge.offset_bottom = spec[4]
		edge.color = Color(0.55, 0.92, 0.96, 0.0)
		edge.visible = false
		edge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		root.add_child(edge)
		_mist_edges.append(edge)

	var ins := _get_safe_insets()

	var left_box := VBoxContainer.new()
	left_box.position = Vector2(ins.x, ins.y)
	left_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(left_box)

	var top_row := HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 18)
	top_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_heat_label = _make_label("SCORE: 0  |  HEAT: 0.00/20", 22, Color.WHITE)
	_timer_label = _make_label("TIME: 01:30", 20, Color(0.86, 0.94, 0.98))
	top_row.add_child(_heat_label)
	top_row.add_child(_timer_label)
	left_box.add_child(top_row)

	_waves_label = _make_label("TOP 2: 0.00 + 0.00  |  LIVE: 0.0  |  FLOW: 1.0x", 15, Color(0.98, 0.90, 0.55))
	_pocket_label = _make_label("POSITION: LINEUP", 14, Color(0.78, 0.84, 0.90))
	_rival_label = _make_label("CHASING DAILY LADDER...", 14, Color(1.0, 0.86, 0.45))
	_special_label = _make_label("SPECIAL METER: 0%", 13, Color(0.75, 0.90, 0.98))
	_special_bar = ProgressBar.new()
	_special_bar.min_value = 0.0
	_special_bar.max_value = 100.0
	_special_bar.value = 0.0
	_special_bar.show_percentage = false
	_special_bar.custom_minimum_size = Vector2(260, 10)
	_special_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE

	left_box.add_child(_waves_label)
	left_box.add_child(_pocket_label)
	left_box.add_child(_rival_label)
	left_box.add_child(_special_label)
	left_box.add_child(_special_bar)
	_mission_label = _make_label("", 13, Color(0.62, 1.0, 0.70))
	left_box.add_child(_mission_label)

	_banner_label = _make_label("", 24, Color.WHITE)
	_banner_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_label.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_banner_label.offset_top = ins.y + 8.0
	_banner_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_banner_label)

	# Expressive Combo Chain Pill (THPS/KSPS style live combo readout + timer bar)
	_combo_pill = PanelContainer.new()
	_combo_pill.visible = false
	_combo_pill.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_combo_pill.offset_left = -155
	_combo_pill.offset_right = 155
	_combo_pill.offset_top = ins.y + 42.0
	_combo_pill.offset_bottom = ins.y + 86.0
	_combo_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var cp_bg := StyleBoxFlat.new()
	cp_bg.bg_color = Color(0.06, 0.10, 0.16, 0.84)
	cp_bg.corner_radius_top_left = 14
	cp_bg.corner_radius_top_right = 14
	cp_bg.corner_radius_bottom_left = 14
	cp_bg.corner_radius_bottom_right = 14
	cp_bg.content_margin_left = 14
	cp_bg.content_margin_right = 14
	cp_bg.content_margin_top = 4
	cp_bg.content_margin_bottom = 5
	_combo_pill.add_theme_stylebox_override("panel", cp_bg)

	var cp_vb := VBoxContainer.new()
	cp_vb.add_theme_constant_override("separation", 3)
	cp_vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_combo_label = _make_label("1x COMBO • 0 PTS", 15, Color.WHITE)
	_combo_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cp_vb.add_child(_combo_label)

	_combo_timer_bar = ProgressBar.new()
	_combo_timer_bar.min_value = 0.0
	_combo_timer_bar.max_value = 100.0
	_combo_timer_bar.value = 100.0
	_combo_timer_bar.show_percentage = false
	_combo_timer_bar.custom_minimum_size = Vector2(240, 6)
	_combo_timer_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cp_vb.add_child(_combo_timer_bar)
	_combo_pill.add_child(cp_vb)
	root.add_child(_combo_pill)

	# Context action buttons, bottom-right above the social bar (thumb zone).
	_paddle_btn = _make_action_button(ActionButton.Kind.PADDLE, "PADDLE", Color(0.36, 0.90, 1.0), 64.0, ins, 0.0)
	_paddle_btn.tapped.connect(func() -> void:
		if surfer != null:
			surfer.paddle_stroke()
	)
	_paddle_btn.held_changed.connect(func(held: bool) -> void:
		var tc := get_tree().get_first_node_in_group("touch_controls") as TouchControls
		if tc != null:
			tc.paddle_button_held = held
	)
	root.add_child(_paddle_btn)

	# STAND UP sits left of PADDLE from the start of the paddle-in, so both are under the right thumb.
	_stand_up_btn = _make_action_button(ActionButton.Kind.STAND_UP, "STAND UP", Color(0.42, 1.0, 0.66), 72.0, ins, 184.0)
	_stand_up_btn.tapped.connect(func() -> void:
		if surfer != null:
			surfer.trigger_stand_up()
	)
	root.add_child(_stand_up_btn)

	# Tube balance needle, next to the left thumb that controls it. Only shown while barrelled.
	_balance_meter = BalanceMeter.new()
	_balance_meter.visible = false
	# Big horizontal bar along the bottom of the screen: FOAM on the left, LIP on the right
	# (the wall is on the right in the behind-the-rider tube view).
	_balance_meter.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_balance_meter.offset_left = -450.0
	_balance_meter.offset_right = 450.0
	_balance_meter.offset_top = -ins.w - 222.0
	_balance_meter.offset_bottom = -ins.w - 98.0
	root.add_child(_balance_meter)

	_duck_btn = _make_action_button(ActionButton.Kind.DUCK_DIVE, "DUCK DIVE", Color(1.0, 0.76, 0.32), 44.0, ins, 20.0)
	# Above PADDLE (STAND UP now occupies the slot to its left).
	_duck_btn.offset_bottom -= 200.0
	_duck_btn.offset_top -= 200.0
	_duck_btn.tapped.connect(func() -> void:
		if surfer != null:
			surfer.duck_dive()
	)
	root.add_child(_duck_btn)

	_skip_intro_btn = Button.new()
	_skip_intro_btn.text = "SKIP INTRO ▶"
	_skip_intro_btn.visible = false
	_skip_intro_btn.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	_skip_intro_btn.offset_left = -(ins.z + 216.0)
	_skip_intro_btn.offset_right = -(ins.z + 12.0)
	_skip_intro_btn.offset_top = 20
	_skip_intro_btn.offset_bottom = 96
	_skip_intro_btn.modulate = Color(0.68, 0.96, 1.0)
	_skip_intro_btn.add_theme_font_size_override("font_size", 20)
	_skip_intro_btn.pressed.connect(func() -> void:
		if surfer != null:
			surfer.skip_intro()
	)
	root.add_child(_skip_intro_btn)

	_special_btn = Button.new()
	_special_btn.text = "⚡ SPECIAL!"
	_special_btn.visible = false
	_special_btn.modulate = Color(1.0, 0.86, 0.28)
	_special_btn.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	_special_btn.offset_left = -(ins.z + 224.0)
	_special_btn.offset_right = -(ins.z + 12.0)
	_special_btn.offset_top = -90
	_special_btn.offset_bottom = -10
	_special_btn.add_theme_font_size_override("font_size", 18)
	_special_btn.pressed.connect(func() -> void:
		if surfer != null:
			surfer.trigger_special_action()
	)
	root.add_child(_special_btn)

	var bottom_box := VBoxContainer.new()
	bottom_box.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bottom_box.offset_top = -(ins.w + 78.0)
	bottom_box.offset_bottom = -ins.w
	bottom_box.offset_left = ins.x
	bottom_box.offset_right = -(ins.z + 498.0)
	bottom_box.alignment = BoxContainer.ALIGNMENT_CENTER
	bottom_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(bottom_box)

	_prompt_label = _make_label("", 16, Color(0.88, 0.94, 0.98))
	_prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bottom_box.add_child(_prompt_label)

	_gauge_label = _make_label("BUILDING WAVE INTRO...", 13, Color(0.84, 0.88, 0.92))
	_gauge_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bottom_box.add_child(_gauge_label)

	_gauge_bar = ProgressBar.new()
	_gauge_bar.min_value = 0.0
	_gauge_bar.max_value = 100.0
	_gauge_bar.value = 0.0
	_gauge_bar.show_percentage = false
	_gauge_bar.custom_minimum_size = Vector2(300, 14)
	_gauge_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bottom_box.add_child(_gauge_bar)

	var btn_row := HBoxContainer.new()
	btn_row.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	btn_row.offset_left = -(ins.z + 340.0)
	btn_row.offset_right = -ins.z
	btn_row.offset_top = ins.y + 4.0
	btn_row.offset_bottom = ins.y + 52.0
	btn_row.add_theme_constant_override("separation", 8)
	root.add_child(btn_row)

	var wave_retry_btn := Button.new()
	wave_retry_btn.text = "↻ WAVE"
	wave_retry_btn.custom_minimum_size = Vector2(82, 46)
	wave_retry_btn.add_theme_font_size_override("font_size", 14)
	wave_retry_btn.pressed.connect(func() -> void:
		if surfer != null:
			surfer.quick_restart_wave()
	)
	btn_row.add_child(wave_retry_btn)

	var reset_btn := Button.new()
	reset_btn.text = "NEW HEAT"
	reset_btn.custom_minimum_size = Vector2(96, 46)
	reset_btn.add_theme_font_size_override("font_size", 14)
	reset_btn.pressed.connect(func() -> void:
		reset_heat_requested.emit()
	)
	btn_row.add_child(reset_btn)

	_mute_btn = Button.new()
	_mute_btn.text = "🔊"
	_mute_btn.custom_minimum_size = Vector2(46, 46)
	_mute_btn.add_theme_font_size_override("font_size", 16)
	_mute_btn.pressed.connect(func() -> void:
		if _audio_controller != null:
			var is_m := _audio_controller.toggle_mute()
			_mute_btn.text = "🔇" if is_m else "🔊"
	)
	btn_row.add_child(_mute_btn)

	_tune_btn = Button.new()
	_tune_btn.text = "TUNE"
	_tune_btn.custom_minimum_size = Vector2(78, 46)
	_tune_btn.add_theme_font_size_override("font_size", 14)
	_tune_btn.pressed.connect(func() -> void:
		_tuner_panel.visible = not _tuner_panel.visible
		if _tuner_panel.visible:
			_sync_sliders_from_state()
	)
	btn_row.add_child(_tune_btn)

	_tuner_panel = PanelContainer.new()
	_tuner_panel.visible = false
	_tuner_panel.anchor_left = 1.0
	_tuner_panel.anchor_right = 1.0
	_tuner_panel.anchor_top = 0.0
	_tuner_panel.anchor_bottom = 1.0
	_tuner_panel.offset_left = -(ins.z + 366.0)
	_tuner_panel.offset_right = -ins.z
	_tuner_panel.offset_top = ins.y + 62.0
	_tuner_panel.offset_bottom = -(ins.w + 68.0)

	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.08, 0.10, 0.14, 0.92)
	bg.corner_radius_top_left = 12
	bg.corner_radius_top_right = 12
	bg.corner_radius_bottom_left = 12
	bg.corner_radius_bottom_right = 12
	bg.content_margin_left = 16
	bg.content_margin_right = 16
	bg.content_margin_top = 12
	bg.content_margin_bottom = 12
	_tuner_panel.add_theme_stylebox_override("panel", bg)
	root.add_child(_tuner_panel)

	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_tuner_panel.add_child(scroll)

	var vbox := VBoxContainer.new()
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", 8)
	scroll.add_child(vbox)

	_telemetry_label = _make_label("INTRO_BEACH | 7.2 m/s", 12, Color(0.72, 0.84, 0.92))
	_telemetry_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(_telemetry_label)

	# Switchable Surfer Outfits
	vbox.add_child(_make_label("SURFER OUTFIT", 14, Color(0.85, 0.96, 0.82)))
	var outfit_row := HBoxContainer.new()
	outfit_row.add_theme_constant_override("separation", 6)
	for entry in [
		["WETSUIT", SurferRig.OutfitType.DAWN_PATROL_WETSUIT],
		["SHORTS", SurferRig.OutfitType.TROPICAL_BOARDSHORTS],
		["JERSEY", SurferRig.OutfitType.PRO_CONTEST_JERSEY],
	]:
		var ob := Button.new()
		ob.text = entry[0]
		ob.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ob.pressed.connect(func() -> void:
			if surfer != null:
				surfer.set_outfit_type(entry[1])
				if _social_client != null:
					_social_client.set_cosmetics(int(entry[1]), int(surfer.board_type), _social_client.equipped_board_skin, _social_client.equipped_crown)
				show_banner("OUTFIT: %s" % surfer.get_outfit_name(), Color(0.82, 0.96, 0.92), 1.6)
		)
		outfit_row.add_child(ob)
	vbox.add_child(outfit_row)

	# Board Quiver Selector
	vbox.add_child(_make_label("BOARD QUIVER", 14, Color(0.75, 0.92, 0.98)))
	var board_row := HBoxContainer.new()
	board_row.add_theme_constant_override("separation", 6)
	for entry in [
		["SHORT", SurferController.BoardType.SHORTBOARD],
		["FISH", SurferController.BoardType.TWIN_FISH],
		["GUN", SurferController.BoardType.BIG_WAVE_GUN],
	]:
		var b := Button.new()
		b.text = entry[0]
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(func() -> void:
			if surfer != null:
				surfer.set_board_type(entry[1])
				if _social_client != null:
					_social_client.set_cosmetics(_social_client.equipped_outfit, int(entry[1]), _social_client.equipped_board_skin, _social_client.equipped_crown)
				show_banner("BOARD: %s" % SurferController.BoardType.keys()[entry[1]], Color(0.82, 0.94, 0.98), 1.6)
		)
		board_row.add_child(b)
	vbox.add_child(board_row)

	# 3 Iconic Surf Areas
	vbox.add_child(_make_label("SURF AREA (3 ZONES)", 14, Color(0.98, 0.88, 0.55)))
	var break_row := HBoxContainer.new()
	break_row.add_theme_constant_override("separation", 6)
	for br in ["DAWN REEF", "EMERALD PT", "SUNSET SLAB"]:
		var br_btn := Button.new()
		br_btn.text = br
		br_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		br_btn.pressed.connect(func() -> void:
			_apply_break_preset(br)
			_sync_sliders_from_state()
		)
		break_row.add_child(br_btn)
	vbox.add_child(break_row)

	_guides_btn = Button.new()
	_guides_btn.text = "TRAINING GUIDES: OFF (PURE SIM)"
	_guides_btn.pressed.connect(func() -> void:
		if surfer != null:
			surfer.show_training_guides = not surfer.show_training_guides
			_guides_btn.text = "TRAINING GUIDES: ON" if surfer.show_training_guides else "TRAINING GUIDES: OFF (PURE SIM)"
	)
	vbox.add_child(_guides_btn)

	_ghosts_btn = Button.new()
	_ghosts_btn.text = "RIVAL GHOSTS: ON"
	_ghosts_btn.pressed.connect(func() -> void:
		if _multi_ghost != null:
			_multi_ghost.set_ghosts_enabled(not _multi_ghost.ghosts_enabled)
			_ghosts_btn.text = "RIVAL GHOSTS: ON" if _multi_ghost.ghosts_enabled else "RIVAL GHOSTS: OFF"
	)
	vbox.add_child(_ghosts_btn)

	var hazards_btn := Button.new()
	hazards_btn.text = "LINEUP HAZARDS: ON"
	hazards_btn.pressed.connect(func() -> void:
		if _game_loop != null and _game_loop.hazard_manager != null:
			var hm := _game_loop.hazard_manager
			hm.enabled = not hm.enabled
			if not hm.enabled:
				hm.reset_hazards()
			hazards_btn.text = "LINEUP HAZARDS: ON" if hm.enabled else "LINEUP HAZARDS: OFF"
	)
	vbox.add_child(hazards_btn)

	if wave_surface != null:
		_add_slider(vbox, "Peel Speed", 7.0, 18.0, 0.4, wave_surface.peel_speed,
			func(v: float) -> void: wave_surface.peel_speed = v,
			func() -> float: return wave_surface.peel_speed)
		_add_slider(vbox, "Wave Height (m)", 3.0, 8.5, 0.2, wave_surface.base_height,
			func(v: float) -> void: wave_surface.base_height = v,
			func() -> float: return wave_surface.base_height)
		_add_slider(vbox, "Swell Chop", 0.0, 0.30, 0.02, wave_surface.chop_amplitude,
			func(v: float) -> void: wave_surface.chop_amplitude = v,
			func() -> float: return wave_surface.chop_amplitude)
		_add_slider(vbox, "Wave Complexity", 0.4, 1.6, 0.1, wave_surface.wave_complexity,
			func(v: float) -> void: wave_surface.wave_complexity = v,
			func() -> float: return wave_surface.wave_complexity)
		_add_slider(vbox, "Backwash Bumps", 0.0, 0.8, 0.05, wave_surface.backwash_amplitude,
			func(v: float) -> void: wave_surface.backwash_amplitude = v,
			func() -> float: return wave_surface.backwash_amplitude)
		_add_slider(vbox, "Wind (-Off/+Cross)", -0.8, 0.8, 0.1, wave_surface.wind_strength,
			func(v: float) -> void: wave_surface.wind_strength = v,
			func() -> float: return wave_surface.wind_strength)

	if surfer != null:
		_add_slider(vbox, "Air Cap (m, 2.44=8ft)", 1.5, 2.44, 0.08, surfer.max_air_height_above_lip_m,
			func(v: float) -> void: surfer.max_air_height_above_lip_m = v,
			func() -> float: return surfer.max_air_height_above_lip_m)
		_add_slider(vbox, "Rail Grip", 2.0, 8.5, 0.2, surfer.rail_grip,
			func(v: float) -> void: surfer.rail_grip = v,
			func() -> float: return surfer.rail_grip)
		_add_slider(vbox, "Pump Boost", 1.0, 6.0, 0.2, surfer.pump_speed_boost,
			func(v: float) -> void: surfer.pump_speed_boost = v,
			func() -> float: return surfer.pump_speed_boost)


var _slider_sync_hooks: Array[Callable] = []


func _sync_sliders_from_state() -> void:
	for hook in _slider_sync_hooks:
		hook.call()


func _add_slider(
	parent: VBoxContainer,
	title: String,
	min_v: float,
	max_v: float,
	step_v: float,
	init_v: float,
	on_change: Callable,
	getter: Callable = Callable()
) -> void:
	var row := VBoxContainer.new()
	row.add_theme_constant_override("separation", 2)

	var lbl := _make_label("%s: %.2f" % [title, init_v], 13, Color(0.92, 0.94, 0.98))
	var slider := HSlider.new()
	slider.min_value = min_v
	slider.max_value = max_v
	slider.step = step_v
	slider.value = init_v
	slider.custom_minimum_size = Vector2(280, 22)
	slider.value_changed.connect(func(v: float) -> void:
		lbl.text = "%s: %.2f" % [title, v]
		on_change.call(v)
	)
	if getter.is_valid():
		_slider_sync_hooks.append(func() -> void:
			var cur: float = float(getter.call())
			slider.set_value_no_signal(cur)
			lbl.text = "%s: %.2f" % [title, cur]
		)

	row.add_child(lbl)
	row.add_child(slider)
	parent.add_child(row)


func _make_label(txt: String, size: int, color: Color) -> Label:
	var lbl := Label.new()
	lbl.text = txt
	lbl.add_theme_font_size_override("font_size", size)
	lbl.add_theme_color_override("font_color", color)
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return lbl
