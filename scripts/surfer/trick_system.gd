class_name TrickSystem
extends RefCounted

## Declarative trick catalog, Special Meter, arcade combo scoring, and WSL 0-10 judging.
## Deterministic (zero RNG) so ghost replays and daily challenge scores remain exact.

## Fired for every scored maneuver (used by Progression for daily missions).
signal maneuver_registered(trick_id: String, category: String, points: int, combo_chain: int)
## Fired when a wave is finalized with a judged score.
signal wave_finalized(wave_score: float, wiped_out: bool)

const CATALOG: Dictionary = {
	# Face & Lip Tricks
	"POWER_CUTBACK": {"label": "POWER CUTBACK", "category": "FACE", "points": 320, "commit": 0.48, "maneuver": 0.72, "special_gain": 0.16},
	"ROUNDHOUSE_CUTBACK": {"label": "ROUNDHOUSE CUTBACK", "category": "FACE", "points": 420, "commit": 0.56, "maneuver": 0.85, "special_gain": 0.20},
	"LAYBACK_SNAP": {"label": "LAYBACK SNAP", "category": "FACE", "points": 380, "commit": 0.52, "maneuver": 0.80, "special_gain": 0.18},
	"VERTICAL_SNAP": {"label": "VERTICAL SNAP", "category": "FACE", "points": 440, "commit": 0.60, "maneuver": 0.88, "special_gain": 0.20},
	"LIP_FLOATER": {"label": "LIP FLOATER", "category": "LIP", "points": 460, "commit": 0.62, "maneuver": 0.90, "special_gain": 0.22},
	"REVERT": {"label": "REVERT", "category": "FACE", "points": 280, "commit": 0.36, "maneuver": 0.54, "special_gain": 0.14},

	# Air Tricks (grounded <= 8 ft)
	"STRAIGHT_AIR": {"label": "STRAIGHT AIR", "category": "AIR", "points": 300, "commit": 0.45, "maneuver": 0.65, "special_gain": 0.15},
	"INDY_GRAB": {"label": "INDY GRAB", "category": "AIR", "points": 450, "commit": 0.58, "maneuver": 0.86, "special_gain": 0.20},
	"TAIL_GRAB": {"label": "TAIL GRAB", "category": "AIR", "points": 460, "commit": 0.60, "maneuver": 0.88, "special_gain": 0.20},
	"STALEFISH": {"label": "STALEFISH", "category": "AIR", "points": 500, "commit": 0.66, "maneuver": 0.94, "special_gain": 0.22},
	"METHOD_AIR": {"label": "METHOD AIR", "category": "AIR", "points": 540, "commit": 0.72, "maneuver": 1.00, "special_gain": 0.24},
	"AIR_REVERSE": {"label": "AIR REVERSE", "category": "AIR", "points": 620, "commit": 0.80, "maneuver": 1.12, "special_gain": 0.26},
	"ALLEY_OOP": {"label": "ALLEY-OOP", "category": "AIR", "points": 650, "commit": 0.84, "maneuver": 1.16, "special_gain": 0.28},
	"POP_SHUVIT": {"label": "POP SHUVIT", "category": "AIR", "points": 560, "commit": 0.74, "maneuver": 1.02, "special_gain": 0.24},
	"BIG_SPIN": {"label": "BIG SPIN", "category": "AIR", "points": 680, "commit": 0.86, "maneuver": 1.18, "special_gain": 0.28},

	# Signature Special Tricks (unlocked while Special Meter is active)
	"CHRIST_AIR": {"label": "CHRIST AIR", "category": "SPECIAL", "points": 1150, "commit": 1.15, "maneuver": 1.45, "special_gain": 0.0},
	"BENIHANA": {"label": "BENIHANA", "category": "SPECIAL", "points": 1050, "commit": 1.05, "maneuver": 1.38, "special_gain": 0.0},

	# Barrel, Entry & Section Mastery Milestones
	"CLEAN_TUBE_EXIT": {"label": "CLEAN TUBE EXIT", "category": "BARREL", "points": 750, "commit": 1.05, "maneuver": 0.95, "special_gain": 0.34},
	"TUBE_SPIT_BOOST": {"label": "TUBE SPIT BOOST", "category": "BARREL", "points": 1100, "commit": 1.28, "maneuver": 1.15, "special_gain": 0.45},
	"PERFECT_POPUP": {"label": "PERFECT POP-UP", "category": "ENTRY", "points": 340, "commit": 0.48, "maneuver": 0.45, "special_gain": 0.16},
	"SLAB_TUBE_ENTRY": {"label": "SLAB TUBE ENTRY", "category": "SECTION", "points": 480, "commit": 0.62, "maneuver": 0.65, "special_gain": 0.22},
	"WEDGE_AIR_LAUNCH": {"label": "WEDGE BOOST", "category": "SECTION", "points": 520, "commit": 0.66, "maneuver": 0.72, "special_gain": 0.24},

	# Lineup Hazard Bonuses
	"CLOSE_CALL_DODGE": {"label": "CLOSE CALL DODGE", "category": "HAZARD", "points": 280, "commit": 0.35, "maneuver": 0.45, "special_gain": 0.14},
	"AIR_OVER_HAZARD": {"label": "AIR OVER OBSTACLE", "category": "HAZARD", "points": 550, "commit": 0.65, "maneuver": 0.85, "special_gain": 0.24},
}

const SPECIAL_DURATION_SEC: float = 9.0
const COMBO_WINDOW_SEC: float = 4.5

# Heat & wave scores
var total_score: int = 0
var wave_points: int = 0
var combo_score: int = 0
var combo_chain: int = 0
var combo_timer: float = 0.0
var best_combo_score: int = 0
var best_combo_chain: int = 0
var longest_barrel_sec: float = 0.0
var total_wave_maneuvers: int = 0
var live_wave_score: float = 0.0
var heat_total: float = 0.0
var best_waves: Array[float] = [0.0, 0.0]
var last_judge_note: String = ""

# Special Meter (fills on clean tricks/pocket/barrels; resets on wipeout)
var special_meter: float = 0.0
var special_active: bool = false
var special_timer: float = 0.0

# Per-wave judging accumulators
var w_commitment: float = 0.0
var w_pocket: float = 0.0
var w_maneuvers: float = 0.0
var w_variety: float = 0.0
var w_completion: float = 0.0
var w_ride_time: float = 0.0
var w_pocket_time: float = 0.0
var w_barrel_time: float = 0.0
var w_stood_up: bool = false
var takeoff_commitment: float = 0.5
var takeoff_quality: String = ""
var pocket_ratio: float = 0.0
var flow_multiplier: float = 1.0
var is_critical_pocket: bool = false

var unique_tricks: Dictionary = {}
var trick_counts: Dictionary = {}


func reset_heat() -> void:
	total_score = 0
	wave_points = 0
	combo_score = 0
	best_combo_score = 0
	best_combo_chain = 0
	longest_barrel_sec = 0.0
	heat_total = 0.0
	best_waves = [0.0, 0.0]
	last_judge_note = ""
	reset_special()
	reset_wave()


func reset_wave() -> void:
	wave_points = 0
	combo_score = 0
	combo_chain = 0
	combo_timer = 0.0
	total_wave_maneuvers = 0
	live_wave_score = 0.0
	w_commitment = 0.0
	w_pocket = 0.0
	w_maneuvers = 0.0
	w_variety = 0.0
	w_completion = 0.0
	w_ride_time = 0.0
	w_pocket_time = 0.0
	w_barrel_time = 0.0
	w_stood_up = false
	takeoff_commitment = 0.5
	takeoff_quality = ""
	pocket_ratio = 0.0
	flow_multiplier = 1.0
	is_critical_pocket = false
	unique_tricks.clear()
	trick_counts.clear()


func reset_special() -> void:
	special_meter = 0.0
	special_active = false
	special_timer = 0.0


func tick_special(delta: float) -> bool:
	if not special_active:
		return false
	special_timer = maxf(0.0, special_timer - delta)
	special_meter = clampf(special_timer / SPECIAL_DURATION_SEC, 0.0, 1.0)
	if special_timer <= 0.0:
		special_active = false
		special_meter = 0.0
		return true
	return false


func add_special_charge(amount: float) -> bool:
	if amount <= 0.0:
		return false
	if special_active:
		special_timer = minf(SPECIAL_DURATION_SEC, special_timer + amount * 2.5)
		special_meter = clampf(special_timer / SPECIAL_DURATION_SEC, 0.0, 1.0)
		return false
	special_meter = clampf(special_meter + amount, 0.0, 1.0)
	if special_meter >= 1.0:
		return activate_special()
	return false


func activate_special() -> bool:
	if special_active or special_meter < 0.99:
		return false
	special_active = true
	special_timer = SPECIAL_DURATION_SEC
	special_meter = 1.0
	return true


func get_carve_drive_mult() -> float:
	return 1.18 if special_active else 1.0


func get_spin_speed_mult() -> float:
	return 1.24 if special_active else 1.0


func get_score_mult() -> float:
	return 1.50 if special_active else 1.0


func freshness_factor(prior_count: int) -> float:
	match prior_count:
		0:
			return 1.0
		1:
			return 0.60
		2:
			return 0.30
		_:
			return 0.12


func register_maneuver(trick_id: String, power_scale: float = 1.0) -> Dictionary:
	var spec: Dictionary = CATALOG.get(trick_id, {
		"label": trick_id.replace("_", " "),
		"category": "FACE",
		"points": 320,
		"commit": 0.50,
		"maneuver": 0.72,
		"special_gain": 0.14,
	})
	var prior: int = int(trick_counts.get(trick_id, 0))
	var fresh := freshness_factor(prior)
	unique_tricks[trick_id] = prior + 1
	trick_counts[trick_id] = prior + 1

	combo_chain += 1
	total_wave_maneuvers += 1
	combo_timer = COMBO_WINDOW_SEC
	var special_mult := get_score_mult()
	var chain_mult := minf(4.0, 1.0 + float(combo_chain - 1) * 0.22)
	var earned_pts := int(roundf(float(spec["points"]) * power_scale * fresh * flow_multiplier * chain_mult * special_mult))
	wave_points += earned_pts
	combo_score += earned_pts
	total_score += earned_pts
	best_combo_score = maxi(best_combo_score, combo_score)
	best_combo_chain = maxi(best_combo_chain, combo_chain)

	w_commitment += float(spec["commit"]) * power_scale * fresh
	w_maneuvers += float(spec["maneuver"]) * power_scale * fresh
	w_variety = minf(1.4, float(unique_tricks.size()) * 0.34 + minf(float(best_combo_chain) * 0.08, 0.36))

	var triggered_special := add_special_charge(float(spec["special_gain"]) * fresh)
	recompute_live_wave_score()
	maneuver_registered.emit(trick_id, str(spec["category"]), earned_pts, combo_chain)

	return {
		"id": trick_id,
		"label": str(spec["label"]),
		"points": earned_pts,
		"freshness": fresh,
		"triggered_special": triggered_special,
	}


func extend_combo_link(bonus_sec: float = 1.8) -> void:
	if combo_chain <= 0:
		return
	combo_timer = minf(COMBO_WINDOW_SEC, maxf(combo_timer, bonus_sec))
	flow_multiplier = minf(3.0, flow_multiplier + 0.04)


func update_flow(curl: float, wave_s: float, delta: float, in_barrel: bool, power_zone: float = -1.0) -> bool:
	w_ride_time += delta
	if power_zone >= 0.0:
		# The power pocket is the optimal riding area ahead of the curl (see WaveSurface.get_power_zone).
		is_critical_pocket = power_zone >= 0.40 and wave_s >= 0.26 and wave_s <= 0.78
	else:
		is_critical_pocket = (curl >= 0.55 and curl <= 1.18 and wave_s >= 0.26 and wave_s <= 0.78)
	var triggered_special := false

	if in_barrel or is_critical_pocket:
		w_pocket_time += delta
		flow_multiplier = minf(3.0, flow_multiplier + (0.45 if in_barrel else 0.18) * delta)
		if in_barrel:
			w_barrel_time += delta
			longest_barrel_sec = maxf(longest_barrel_sec, w_barrel_time)
			var barrel_pts := int(roundf(140.0 * delta * flow_multiplier * get_score_mult()))
			wave_points += barrel_pts
			total_score += barrel_pts
			if combo_chain > 0:
				combo_score += barrel_pts
				best_combo_score = maxi(best_combo_score, combo_score)
			triggered_special = add_special_charge(0.11 * delta)
		else:
			triggered_special = add_special_charge(0.025 * delta)
	elif curl < 0.36 or wave_s < 0.18:
		flow_multiplier = maxf(1.0, flow_multiplier - 0.55 * delta)

	if combo_chain > 0:
		if in_barrel:
			# Deep barrels freeze and sustain combo timing until exit
			combo_timer = maxf(combo_timer, 2.5)
		else:
			combo_timer -= delta
			if combo_timer <= 0.0:
				combo_timer = 0.0
				combo_score = 0
				combo_chain = 0

	pocket_ratio = clampf(w_pocket_time / maxf(w_ride_time, 0.25), 0.0, 1.0)
	var sustained_factor := clampf(w_ride_time / 7.0, 0.15, 1.0)
	w_pocket = pocket_ratio * 2.2 * sustained_factor

	if w_stood_up:
		recompute_live_wave_score()
	return triggered_special


func recompute_live_wave_score() -> void:
	var c_score := clampf(w_commitment, 0.0, 2.6)
	var p_score := clampf(w_pocket, 0.0, 2.2)
	var m_score := clampf(w_maneuvers, 0.0, 2.4)
	var v_score := clampf(w_variety, 0.0, 1.4)
	var comp_s := clampf(w_completion, 0.0, 1.4)
	var raw := 0.4 + c_score + p_score + m_score + v_score + comp_s
	live_wave_score = clampf(snappedf(raw, 0.05), 0.4, 10.0)


func finalize_wave(wiped_out: bool, finish_tag: String = "") -> Dictionary:
	if not w_stood_up:
		return {}

	if not wiped_out and finish_tag != "LOST_THE_WAVE" and w_ride_time >= 3.5:
		w_completion = minf(1.4, w_completion + 0.55)

	recompute_live_wave_score()
	var final_base := clampf(live_wave_score * (0.55 if wiped_out else 1.0), 0.2, 10.0)

	var offsets := [-0.30, -0.12, 0.0, 0.14, 0.32]
	var judges: Array[float] = []
	for off in offsets:
		judges.append(clampf(snappedf(final_base + off, 0.1), 0.1, 10.0))
	judges.sort()
	var wave_final := snappedf((judges[1] + judges[2] + judges[3]) / 3.0, 0.01)

	var all_waves := [best_waves[0], best_waves[1], wave_final]
	all_waves.sort()
	best_waves[0] = all_waves[2]
	best_waves[1] = all_waves[1]
	heat_total = snappedf(best_waves[0] + best_waves[1], 0.01)

	var band := "POOR"
	if wave_final >= 8.0:
		band = "EXCELLENT"
	elif wave_final >= 6.5:
		band = "VERY GOOD"
	elif wave_final >= 5.0:
		band = "GOOD"
	elif wave_final >= 2.0:
		band = "FAIR"

	last_judge_note = _build_judge_note(wiped_out, finish_tag)
	wave_finalized.emit(wave_final, wiped_out)
	return {
		"wave_score": wave_final,
		"band": band,
		"judges": [judges[1], judges[2], judges[3]],
		"heat_total": heat_total,
		"wave_points": wave_points,
	}


func _build_judge_note(wiped_out: bool, finish_tag: String) -> String:
	if wiped_out:
		return "Incomplete ride — wipeout cut score"
	if finish_tag == "LOST_THE_WAVE":
		return "Outran the pocket onto flat shoulder"
	if w_barrel_time >= 1.4 and takeoff_commitment >= 0.78:
		return "Critical peak drop + deep tube exit"
	if w_barrel_time >= 1.0:
		return "Clean barrel ride & pocket control"
	if unique_tricks.size() >= 3 and pocket_ratio >= 0.65:
		return "High variety linked tight in the pocket"
	if pocket_ratio < 0.40:
		return "Too much time on the flat shoulder"
	if takeoff_quality != "":
		return "%s + %d committed maneuvers" % [takeoff_quality, maxi(combo_chain, total_wave_maneuvers)]
	return "Clean completion"
