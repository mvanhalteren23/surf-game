class_name Progression
extends Node

## Daily missions, surfer XP / levels, and per-break personal bests.
## Saved locally in user://progression.json so it works offline on the Pixel.
## Missions are picked deterministically from the UTC date, so every player
## gets the same three missions on the same day.

signal mission_progress(mission: Dictionary)
signal mission_completed(mission: Dictionary)
signal missions_swept(reward_tokens: int)
signal leveled_up(new_level: int, title: String, reward_tokens: int)

const SAVE_PATH: String = "user://progression.json"
const SAVE_VERSION: int = 1
const MISSION_XP: int = 150
const SWEEP_TOKEN_REWARD: int = 1
const LEVEL_TOKEN_EVERY: int = 5
const MAX_SAVED_DAYS: int = 14

## kind: how progress is counted.
##   "count"   : sum of matching maneuvers across the day
##   "heat_max": best single-heat value of a stat (score, barrel time, chain, variety)
##   "once"    : any single event meeting the target
const MISSION_POOL: Array[Dictionary] = [
	{"id": "airs_3", "text": "Land %d air tricks", "kind": "count", "stat": "AIR", "target": 3},
	{"id": "airs_6", "text": "Land %d air tricks", "kind": "count", "stat": "AIR", "target": 6},
	{"id": "face_6", "text": "Land %d turns or snaps", "kind": "count", "stat": "FACE", "target": 6},
	{"id": "hazard_2", "text": "Dodge or air %d lineup hazards", "kind": "count", "stat": "HAZARD", "target": 2},
	{"id": "spit_1", "text": "Get spat out of the tube %d time", "kind": "count", "stat": "TUBE_SPIT_BOOST", "target": 1},
	{"id": "special_1", "text": "Land %d Christ Air or Benihana", "kind": "count", "stat": "SPECIAL", "target": 1},
	{"id": "tube_25", "text": "Ride a %.1fs barrel", "kind": "heat_max", "stat": "barrel_sec", "target": 2.5},
	{"id": "tube_4", "text": "Ride a %.1fs barrel", "kind": "heat_max", "stat": "barrel_sec", "target": 4.0},
	{"id": "chain_4", "text": "Link a %dx combo", "kind": "heat_max", "stat": "combo_chain", "target": 4},
	{"id": "chain_6", "text": "Link a %dx combo", "kind": "heat_max", "stat": "combo_chain", "target": 6},
	{"id": "score_6k", "text": "Score %d pts in one heat", "kind": "heat_max", "stat": "heat_score", "target": 6000},
	{"id": "score_10k", "text": "Score %d pts in one heat", "kind": "heat_max", "stat": "heat_score", "target": 10000},
	{"id": "variety_5", "text": "Land %d different tricks in a heat", "kind": "heat_max", "stat": "variety", "target": 5},
	{"id": "wave_65", "text": "Score a %.1f+ wave", "kind": "once", "stat": "wave_score", "target": 6.5},
	{"id": "wave_8", "text": "Score an %.1f+ wave", "kind": "once", "stat": "wave_score", "target": 8.0},
]

const LEVEL_TITLES: Array[String] = ["GROM", "LOCAL", "CHARGER", "SLAB HUNTER", "PRO", "LEGEND"]

var xp: int = 0
var level: int = 1
var personal_bests: Dictionary = {} # spot_id -> {"score": int, "heat": float, "date": String}
var lifetime: Dictionary = {"heats": 0, "tricks": 0, "best_combo": 0, "longest_tube": 0.0}
## True once the guided first wave has been finished or skipped. Saves made before the guide
## existed count as done, so returning players never get it forced on them.
var guided_wave_done: bool = false
var day_states: Dictionary = {} # date_key -> {"progress": {id: float}, "done": [ids], "swept": bool}

var _social_client: SocialClient
var _trick_system: TrickSystem
var _date_key: String = ""
var _missions: Array[Dictionary] = []
# Per-heat live stats (reset at each heat start)
var _heat_variety: Dictionary = {}
var _heat_best_chain: int = 0


func _ready() -> void:
	load_state()
	refresh_day()


## Hooks this tracker up to the live surfer and social client. Safe to call again on re-bind.
func bind(trick_system: TrickSystem, social_client: SocialClient) -> void:
	_social_client = social_client
	if _trick_system != null:
		if _trick_system.maneuver_registered.is_connected(_on_maneuver):
			_trick_system.maneuver_registered.disconnect(_on_maneuver)
		if _trick_system.wave_finalized.is_connected(_on_wave_finalized):
			_trick_system.wave_finalized.disconnect(_on_wave_finalized)
	_trick_system = trick_system
	if _trick_system != null:
		_trick_system.maneuver_registered.connect(_on_maneuver)
		_trick_system.wave_finalized.connect(_on_wave_finalized)


# ---------- Days & missions ----------

func get_date_key() -> String:
	if _social_client != null:
		return _social_client.get_utc_date_key()
	var dt := Time.get_datetime_dict_from_system(true)
	return "%04d-%02d-%02d" % [int(dt["year"]), int(dt["month"]), int(dt["day"])]


## Re-picks today's missions when the UTC day rolls over. Returns true when the day changed.
func refresh_day(date_key: String = "") -> bool:
	var dk := date_key if not date_key.is_empty() else get_date_key()
	if dk == _date_key and not _missions.is_empty():
		return false
	_date_key = dk
	_missions = pick_missions_for_date(dk)
	if not day_states.has(dk):
		day_states[dk] = {"progress": {}, "done": [], "swept": false}
	_prune_old_days()
	return true


## Deterministic: three missions from different stat families, chosen from the date.
static func pick_missions_for_date(date_key: String) -> Array[Dictionary]:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(hash("missions:" + date_key)) & 0x7FFFFFFF
	var order: Array[int] = []
	for i in range(MISSION_POOL.size()):
		order.append(i)
	for i in range(order.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp := order[i]
		order[i] = order[j]
		order[j] = tmp
	var picked: Array[Dictionary] = []
	var used_stats: Array[String] = []
	for idx in order:
		var m: Dictionary = MISSION_POOL[idx]
		if str(m["stat"]) in used_stats:
			continue
		used_stats.append(str(m["stat"]))
		picked.append(m.duplicate())
		if picked.size() == 3:
			break
	return picked


static func describe(m: Dictionary) -> String:
	var t = m["target"]
	return str(m["text"]) % (t if t is float else int(t))


## Today's missions with live progress, for HUDs and the scorecard.
func get_missions() -> Array[Dictionary]:
	refresh_day()
	var st: Dictionary = day_states[_date_key]
	var out: Array[Dictionary] = []
	for m in _missions:
		var row := m.duplicate()
		var target := float(m["target"])
		var prog := float(st["progress"].get(m["id"], 0.0))
		row["label"] = describe(m)
		row["progress"] = minf(prog, target)
		row["target"] = target
		row["done"] = str(m["id"]) in st["done"]
		out.append(row)
	return out


func get_completed_count() -> int:
	var n := 0
	for m in get_missions():
		if bool(m["done"]):
			n += 1
	return n


## One-line HUD text for the next unfinished mission.
func get_hud_line() -> String:
	var ms := get_missions()
	var done := 0
	var next_row := {}
	for m in ms:
		if bool(m["done"]):
			done += 1
		elif next_row.is_empty():
			next_row = m
	if next_row.is_empty():
		return "MISSIONS %d/3 • ALL DONE — NICE SESSION" % done
	var prog_txt := ""
	if float(next_row["target"]) >= 2.0 and str(next_row["kind"]) == "count":
		prog_txt = " (%d/%d)" % [int(next_row["progress"]), int(next_row["target"])]
	elif str(next_row["stat"]) == "barrel_sec":
		prog_txt = " (best %.1fs)" % float(next_row["progress"])
	return "MISSIONS %d/3 • %s%s" % [done, str(next_row["label"]).to_upper(), prog_txt]


func start_heat() -> void:
	refresh_day()
	_heat_variety.clear()
	_heat_best_chain = 0


func _set_progress(m: Dictionary, value: float, as_max: bool) -> void:
	var st: Dictionary = day_states[_date_key]
	var mid := str(m["id"])
	if mid in st["done"]:
		return
	var prev := float(st["progress"].get(mid, 0.0))
	var nv := maxf(prev, value) if as_max else value
	if is_equal_approx(nv, prev):
		return
	st["progress"][mid] = nv
	var row := m.duplicate()
	row["label"] = describe(m)
	row["progress"] = nv
	if nv + 0.0001 >= float(m["target"]):
		st["done"].append(mid)
		row["done"] = true
		add_xp(MISSION_XP)
		mission_completed.emit(row)
		_check_sweep()
	else:
		row["done"] = false
		mission_progress.emit(row)
	save_state()


func _check_sweep() -> void:
	var st: Dictionary = day_states[_date_key]
	if bool(st["swept"]):
		return
	for m in _missions:
		if not (str(m["id"]) in st["done"]):
			return
	st["swept"] = true
	if _social_client != null:
		_social_client.grant_retry_tokens(SWEEP_TOKEN_REWARD)
	missions_swept.emit(SWEEP_TOKEN_REWARD)


func _on_maneuver(trick_id: String, category: String, _points: int, chain: int) -> void:
	refresh_day()
	lifetime["tricks"] = int(lifetime.get("tricks", 0)) + 1
	_heat_variety[trick_id] = true
	_heat_best_chain = maxi(_heat_best_chain, chain)
	for m in _missions:
		var stat := str(m["stat"])
		match str(m["kind"]):
			"count":
				var hit := stat == trick_id or stat == category or (stat == "AIR" and category == "SPECIAL")
				if hit:
					var st: Dictionary = day_states[_date_key]
					_set_progress(m, float(st["progress"].get(m["id"], 0.0)) + 1.0, false)
			"heat_max":
				if stat == "combo_chain":
					_set_progress(m, float(_heat_best_chain), true)
				elif stat == "variety":
					_set_progress(m, float(_heat_variety.size()), true)
				elif stat == "heat_score" and _trick_system != null:
					_set_progress(m, float(_trick_system.total_score), true)


func _on_wave_finalized(wave_score: float, _wiped_out: bool) -> void:
	refresh_day()
	for m in _missions:
		if str(m["stat"]) == "wave_score":
			_set_progress(m, wave_score, true)
		elif str(m["stat"]) == "barrel_sec" and _trick_system != null:
			_set_progress(m, _trick_system.longest_barrel_sec, true)


## Polled from GameLoop so long barrels count the moment the target is passed.
func tick_live(trick_system: TrickSystem) -> void:
	if trick_system == null or _missions.is_empty():
		return
	for m in _missions:
		if str(m["stat"]) == "barrel_sec":
			var st: Dictionary = day_states.get(_date_key, {})
			if st.is_empty() or str(m["id"]) in st["done"]:
				continue
			if trick_system.longest_barrel_sec >= float(m["target"]):
				_set_progress(m, trick_system.longest_barrel_sec, true)


# ---------- Heat results, XP & personal bests ----------

## Records a finished heat. Returns a report used by the scorecard.
func record_heat(spot_id: String, score: int, heat_total: float, trick_system: TrickSystem) -> Dictionary:
	refresh_day()
	lifetime["heats"] = int(lifetime.get("heats", 0)) + 1
	if trick_system != null:
		lifetime["best_combo"] = maxi(int(lifetime.get("best_combo", 0)), trick_system.best_combo_chain)
		lifetime["longest_tube"] = maxf(float(lifetime.get("longest_tube", 0.0)), trick_system.longest_barrel_sec)
		for m in _missions:
			match str(m["stat"]):
				"heat_score":
					_set_progress(m, float(score), true)
				"barrel_sec":
					_set_progress(m, trick_system.longest_barrel_sec, true)

	var prev: Dictionary = personal_bests.get(spot_id, {"score": 0, "heat": 0.0})
	var prev_score := int(prev.get("score", 0))
	var is_pb := score > prev_score
	if is_pb:
		personal_bests[spot_id] = {"score": score, "heat": snappedf(heat_total, 0.01), "date": _date_key}

	var level_before := level
	var earned := xp_for_heat(score, heat_total, is_pb)
	add_xp(earned)
	save_state()
	return {
		"xp_earned": earned + 0,
		"level": level,
		"leveled_up": level > level_before,
		"title": get_title(),
		"xp_into_level": xp,
		"xp_for_next": xp_needed_for(level),
		"is_pb": is_pb,
		"prev_pb": prev_score,
		"pb": maxi(score, prev_score),
		"missions": get_missions(),
	}


static func xp_for_heat(score: int, heat_total: float, is_pb: bool) -> int:
	var base := 25 + int(float(score) / 40.0) + int(heat_total * 6.0)
	return mini(base + (100 if is_pb and score > 0 else 0), 900)


static func xp_needed_for(lvl: int) -> int:
	return 250 + (lvl - 1) * 150


func add_xp(amount: int) -> void:
	if amount <= 0:
		return
	xp += amount
	while xp >= xp_needed_for(level):
		xp -= xp_needed_for(level)
		level += 1
		var tokens := 1 if level % LEVEL_TOKEN_EVERY == 0 else 0
		if tokens > 0 and _social_client != null:
			_social_client.grant_retry_tokens(tokens)
		leveled_up.emit(level, get_title(), tokens)


func get_title() -> String:
	var idx := clampi(int(float(level - 1) / 5.0), 0, LEVEL_TITLES.size() - 1)
	return LEVEL_TITLES[idx]


func get_pb(spot_id: String) -> int:
	return int(personal_bests.get(spot_id, {}).get("score", 0))


# ---------- Persistence ----------

func save_state() -> void:
	SocialClient._write_json_atomic(SAVE_PATH, {
		"version": SAVE_VERSION,
		"xp": xp,
		"level": level,
		"personal_bests": personal_bests,
		"lifetime": lifetime,
		"day_states": day_states,
		"guided_wave_done": guided_wave_done,
	})


func load_state() -> void:
	if not FileAccess.file_exists(SAVE_PATH):
		return
	var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if f == null:
		return
	var json := JSON.new()
	var parsed = json.data if json.parse(f.get_as_text()) == OK else null
	if not (parsed is Dictionary):
		push_warning("Progression: save file unreadable, starting fresh")
		return
	guided_wave_done = bool(parsed.get("guided_wave_done", true))
	xp = maxi(0, int(parsed.get("xp", 0)))
	level = maxi(1, int(parsed.get("level", 1)))
	if parsed.get("personal_bests") is Dictionary:
		personal_bests = parsed["personal_bests"]
	if parsed.get("lifetime") is Dictionary:
		for k in parsed["lifetime"]:
			lifetime[k] = parsed["lifetime"][k]
	if parsed.get("day_states") is Dictionary:
		for dk in parsed["day_states"]:
			var st = parsed["day_states"][dk]
			if st is Dictionary:
				day_states[dk] = {
					"progress": st.get("progress", {}) if st.get("progress") is Dictionary else {},
					"done": Array(st.get("done", [])) if st.get("done") is Array else [],
					"swept": bool(st.get("swept", false)),
				}


## First launch (no save) or a player who left the guide unfinished: show the guided wave.
func needs_guided_wave() -> bool:
	return not guided_wave_done


func mark_guided_wave_done() -> void:
	guided_wave_done = true
	save_state()


func _prune_old_days() -> void:
	var keys := day_states.keys()
	keys.sort()
	while keys.size() > MAX_SAVED_DAYS:
		day_states.erase(keys.pop_front())


## Test helper: wipe all progress in memory (does not touch disk).
func reset_for_tests() -> void:
	xp = 0
	level = 1
	guided_wave_done = false
	personal_bests = {}
	lifetime = {"heats": 0, "tricks": 0, "best_combo": 0, "longest_tube": 0.0}
	day_states = {}
	_date_key = ""
	_missions.clear()
	refresh_day()
