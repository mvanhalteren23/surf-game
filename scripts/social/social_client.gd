class_name SocialClient
extends Node

## Manages Dawn Patrol Daily Wave Challenge state, 3-try/day economy (1 free, max 1 ad retry,
## retry tokens), Weekly Median & Monthly Top-2 score rollups, cosmetic prize unlocks,
## Surf Crews, and optional Supabase Edge Function sync.

signal daily_loaded(data: Dictionary)
signal daily_state_changed(summary: Dictionary)
signal score_submitted(result: Dictionary)
signal prize_unlocked(prize_id: String, title: String)
signal crew_loaded(data: Dictionary)
signal request_failed(endpoint: String, message: String)
signal friend_challenge_loaded(challenge: Dictionary)
signal cosmetics_changed

const MAX_ATTEMPTS_PER_DAY: int = 3
const PROFILE_PATH: String = "user://player_profile.json"
const DAILY_STATE_PATH: String = "user://daily_challenge_state.json"

const STRANGER_HANDLES: Array[String] = [
	"Koa_9ft", "MaliaSlabs", "BarrelBandit", "PipeDreamer", "ReefFox",
	"SnapHook", "TwinFinTom", "SwellChaser", "DawnGremlin", "TubeHound",
	"CutbackKai", "SlabSurgeon", "KelpKing", "AlohaAir",
]

const PRIZE_MILESTONES: Array[Dictionary] = [
	{"id": "tropical_boardshorts", "title": "Tropical Boardshorts", "min_monthly": 3500},
	{"id": "pro_contest_jersey", "title": "Pro Contest Jersey", "min_monthly": 8000},
	{"id": "bronze_crown", "title": "Bronze Swell Crown", "min_monthly": 10000},
	{"id": "sunset_slab_board", "title": "Sunset Slab Board Skin", "min_monthly": 12000},
	{"id": "silver_crown", "title": "Silver Swell Crown", "min_monthly": 16000},
	{"id": "gold_crown", "title": "Gold Swell Crown", "min_monthly": 22000},
]

@export_group("Supabase Backend (Optional — Works Offline Until Configured)")
@export var supabase_url: String = ""
@export var supabase_publishable_key: String = ""
## Public web build host used in share / friend-challenge links. (Crews now run on Supabase.)
@export var api_base_url: String = "https://dawn-patrol-web.vercel.app"
@export var player_id: String = ""
@export var display_name: String = "Surfer"

var active_crew_code: String = ""
var current_date_key: String = ""

# Persistent Daily Challenge ledger & cosmetics
var retry_tokens: int = 2
var streak_days: int = 0
var last_streak_date: String = ""
var equipped_outfit: int = 0
var equipped_board_type: int = 0
var equipped_board_skin: String = ""
var equipped_crown: String = ""
var daily_records: Dictionary = {} # "YYYY-MM-DD" -> {attempts_used, free_used, ad_used, best_score, best_heat, spot_id}
var unlocked_prizes: Array[String] = []
var imported_friend_challenges: Array[Dictionary] = []

# Supabase session (anonymous sign-in) — lets edge functions know who is submitting.
var _access_token: String = ""
var _refresh_token: String = ""
var _token_expires_at: int = 0
var _session_waiters: Array[Callable] = []
var _session_pending: bool = false
# Real daily leaderboard from the server (replaces the offline practice ladder when present).
var online_daily_date: String = ""
var online_daily_entries: Array[Dictionary] = []
var online_today_best: int = 0
# Server-issued daily waves {date: {"seed": int, "spot_id": String}} and server clock offset.
# When present they win over the local formula, so a secret-seeded server and the app always agree.
var server_days: Dictionary = {}
var clock_offset_sec: int = 0
var seed_mode: String = "public"
# The daily try in progress (its date/seed are submitted with the score, even if it ends after midnight).
var _active_run: Dictionary = {}


func _ready() -> void:
	_load_or_create_profile()
	_load_daily_state()
	current_date_key = get_utc_date_key()
	if is_online_configured():
		fetch_daily_swell()


func is_online_configured() -> bool:
	return not supabase_url.strip_edges().is_empty() and not supabase_publishable_key.strip_edges().is_empty()


## True when today's leaderboard came from the server rather than the offline practice ladder.
func has_online_leaderboard(date_key: String = "") -> bool:
	var dk := date_key if not date_key.is_empty() else get_utc_date_key()
	return online_daily_date == dk and not online_daily_entries.is_empty()


## UTC "today". Once the server has been reached it uses the server's clock, so changing the
## phone's date can't open another day's wave.
func get_utc_date_key(unix_override: int = -1) -> String:
	var t := unix_override if unix_override >= 0 else get_server_unix_now()
	var dt := Time.get_datetime_dict_from_unix_time(t)
	return "%04d-%02d-%02d" % [int(dt["year"]), int(dt["month"]), int(dt["day"])]


func get_server_unix_now() -> int:
	return int(Time.get_unix_time_from_system()) + clock_offset_sec


## The day's wave: server-issued when known, otherwise the public formula (works offline).
func get_daily_seed_info(date_key: String) -> Dictionary:
	var sd = server_days.get(date_key)
	if sd is Dictionary and int(sd.get("seed", -1)) >= 0:
		var spot := SurfSpotConfig.get_spot(str(sd.get("spot_id", "")))
		return {"seed": int(sd["seed"]), "spot": spot, "source": "server"}
	var seed_val := compute_daily_seed(date_key)
	return {"seed": seed_val, "spot": SurfSpotConfig.get_daily_spot_for_seed(seed_val), "source": "local"}


## True when online play is set up but today's wave hasn't been fetched yet.
func needs_server_seed(date_key: String = "") -> bool:
	var dk := date_key if not date_key.is_empty() else get_utc_date_key()
	return is_online_configured() and not server_days.has(dk)


func compute_daily_seed(date_key: String) -> int:
	var clean := date_key.replace("-", "")
	var digits := int(clean)
	return int((digits * 2654435761) & 0x7FFFFFFF)


func set_display_name(new_name: String) -> void:
	var clean := new_name.strip_edges().left(16)
	display_name = clean if not clean.is_empty() else "Surfer"
	_save_profile()
	daily_state_changed.emit(get_daily_challenge_summary())


func set_cosmetics(outfit_id: int, board_id: int, skin_id: String, crown_id: String) -> void:
	equipped_outfit = clampi(outfit_id, 0, 2)
	equipped_board_type = clampi(board_id, 0, 2)
	equipped_board_skin = skin_id
	equipped_crown = crown_id
	_save_profile()
	cosmetics_changed.emit()


func get_daily_challenge_summary(date_key: String = "") -> Dictionary:
	var dk := date_key if not date_key.is_empty() else get_utc_date_key()
	current_date_key = dk
	var day_info := get_daily_seed_info(dk)
	var seed_val: int = day_info["seed"]
	var spot: SurfSpotConfig = day_info["spot"]
	var rec := _get_or_init_day_record(dk, spot.spot_id)

	var used := int(rec["attempts_used"])
	var free_used := bool(rec["free_used"])
	var ad_used := bool(rec["ad_used"])
	var week_key := _iso_week_key(dk)
	var month_key := dk.substr(0, 7)

	return {
		"date": dk,
		"swell_seed": seed_val,
		"spot_id": spot.spot_id,
		"spot_name": spot.display_name,
		"spot_subtitle": spot.subtitle,
		"display_name": display_name,
		"streak_days": streak_days,
		"max_attempts": MAX_ATTEMPTS_PER_DAY,
		"attempts_used": used,
		"attempts_remaining": maxi(0, MAX_ATTEMPTS_PER_DAY - used),
		"free_available": (not free_used) and (used < MAX_ATTEMPTS_PER_DAY),
		"ad_retry_available": (not ad_used) and (used < MAX_ATTEMPTS_PER_DAY),
		"token_retry_available": (retry_tokens > 0) and (used < MAX_ATTEMPTS_PER_DAY),
		"retry_tokens": retry_tokens,
		"today_best_score": int(rec["best_score"]),
		"weekly_median_score": compute_weekly_median(week_key),
		"monthly_top2_score": compute_monthly_top2(month_key),
		"unlocked_prizes": unlocked_prizes.duplicate(),
		"equipped_outfit": equipped_outfit,
		"equipped_board_type": equipped_board_type,
		"equipped_board_skin": equipped_board_skin,
		"equipped_crown": equipped_crown,
	}


func consume_daily_attempt(attempt_source: String = "free", date_key: String = "") -> Dictionary:
	var dk := date_key if not date_key.is_empty() else get_utc_date_key()
	var day_info := get_daily_seed_info(dk)
	var seed_val: int = day_info["seed"]
	var spot: SurfSpotConfig = day_info["spot"]
	var rec := _get_or_init_day_record(dk, spot.spot_id)

	var used := int(rec["attempts_used"])
	if used >= MAX_ATTEMPTS_PER_DAY:
		return {"ok": false, "error": "Daily limit reached (3/3 tries used today)"}

	match attempt_source:
		"free":
			if bool(rec["free_used"]):
				return {"ok": false, "error": "Free daily try already used"}
			rec["free_used"] = true
		"rewarded_ad":
			if bool(rec["ad_used"]):
				return {"ok": false, "error": "Daily rewarded ad retry already used (max 1/day)"}
			rec["ad_used"] = true
		"retry_token":
			if retry_tokens < 1:
				return {"ok": false, "error": "No retry tokens available"}
			retry_tokens -= 1
		_:
			return {"ok": false, "error": "Unknown attempt source"}

	used += 1
	rec["attempts_used"] = used
	daily_records[dk] = rec
	_save_daily_state()
	_active_run = {"date": dk, "seed": seed_val, "source": str(day_info["source"])}

	var summary := get_daily_challenge_summary(dk)
	daily_state_changed.emit(summary)
	return {
		"ok": true,
		"date": dk,
		"swell_seed": seed_val,
		"spot_id": spot.spot_id,
		"attempt_number": used,
		"attempts_remaining": maxi(0, MAX_ATTEMPTS_PER_DAY - used),
		"seed_source": str(day_info["source"]),
	}


func grant_retry_tokens(count: int) -> void:
	if count <= 0:
		return
	retry_tokens += count
	_save_daily_state()
	daily_state_changed.emit(get_daily_challenge_summary())


func record_daily_run_score(
	score: int,
	heat_total: float,
	ghost_b64: String,
	attempt_source: String = "free",
	date_key: String = ""
) -> Dictionary:
	# Score the try against the day it started on, even if the horn sounds after midnight.
	var run := _active_run.duplicate()
	_active_run = {}
	var dk := date_key if not date_key.is_empty() else str(run.get("date", get_utc_date_key()))
	var day_info := get_daily_seed_info(dk)
	var seed_val: int = day_info["seed"]
	var spot: SurfSpotConfig = day_info["spot"]
	var rec := _get_or_init_day_record(dk, spot.spot_id)

	if score > int(rec["best_score"]):
		rec["best_score"] = score
	if heat_total > float(rec["best_heat"]):
		rec["best_heat"] = snappedf(heat_total, 0.01)
	daily_records[dk] = rec

	var streak_reward := false
	if score > 0 and last_streak_date != dk:
		var prev_unix := _date_key_to_unix(dk) - 86400
		var yesterday_dk := get_utc_date_key(prev_unix)
		if last_streak_date == yesterday_dk:
			streak_days += 1
		else:
			streak_days = 1
		last_streak_date = dk
		if streak_days >= 3 and streak_days % 3 == 0:
			retry_tokens += 1
			streak_reward = true

	var month_key := dk.substr(0, 7)
	var monthly_top2 := compute_monthly_top2(month_key)
	var newly_unlocked := _evaluate_prize_unlocks(monthly_top2)
	_save_daily_state()

	var summary := get_daily_challenge_summary(dk)
	summary["newly_unlocked"] = newly_unlocked
	summary["streak_reward_token"] = streak_reward
	daily_state_changed.emit(summary)
	score_submitted.emit(summary)

	if is_online_configured():
		_submit_to_supabase(score, heat_total, ghost_b64, attempt_source, dk, int(run.get("seed", seed_val)))
	return summary


func compute_weekly_median(week_key: String) -> float:
	var scores: Array[float] = []
	for dk in daily_records.keys():
		if _iso_week_key(str(dk)) == week_key:
			var sc := float(daily_records[dk].get("best_score", 0))
			if sc > 0.0:
				scores.append(sc)
	if scores.is_empty():
		return 0.0
	scores.sort()
	var n := scores.size()
	if n % 2 == 1:
		return scores[n / 2]
	return (scores[(n / 2) - 1] + scores[n / 2]) * 0.5


func compute_monthly_top2(month_key: String) -> float:
	# Group daily bests by ISO week inside the calendar month, compute each week's median,
	# then sum the player's TOP 2 weekly medians for that month.
	var weeks: Dictionary = {}
	for dk in daily_records.keys():
		var d_str := str(dk)
		if d_str.begins_with(month_key):
			var wk := _iso_week_key(d_str)
			weeks[wk] = true

	var medians: Array[float] = []
	for wk in weeks.keys():
		var med := compute_weekly_median(str(wk))
		if med > 0.0:
			medians.append(med)

	if medians.is_empty():
		return 0.0
	medians.sort()
	medians.reverse()
	var total := medians[0]
	if medians.size() >= 2:
		total += medians[1]
	return snappedf(total, 0.1)


func _evaluate_prize_unlocks(monthly_top2: float) -> Array[String]:
	var added: Array[String] = []
	var cosmetics_updated := false
	for p in PRIZE_MILESTONES:
		var pid := str(p["id"])
		if pid not in unlocked_prizes and monthly_top2 >= float(p["min_monthly"]):
			unlocked_prizes.append(pid)
			added.append(pid)
			prize_unlocked.emit(pid, str(p["title"]))
			if pid == "gold_crown":
				equipped_crown = "gold_crown"
				cosmetics_updated = true
			elif pid == "silver_crown" and equipped_crown != "gold_crown":
				equipped_crown = "silver_crown"
				cosmetics_updated = true
			elif pid == "bronze_crown" and equipped_crown.is_empty():
				equipped_crown = "bronze_crown"
				cosmetics_updated = true
			elif pid == "sunset_slab_board" and equipped_board_skin.is_empty():
				equipped_board_skin = "sunset_slab_board"
				cosmetics_updated = true
			elif pid == "pro_contest_jersey" and equipped_outfit == 0:
				equipped_outfit = 2
				cosmetics_updated = true
			elif pid == "tropical_boardshorts" and equipped_outfit == 0:
				equipped_outfit = 1
				cosmetics_updated = true
	if cosmetics_updated:
		_save_profile()
		cosmetics_changed.emit()
	return added


func get_daily_leaderboard(date_key: String = "") -> Dictionary:
	var dk := date_key if not date_key.is_empty() else get_utc_date_key()
	var day_info := get_daily_seed_info(dk)
	var seed_val: int = day_info["seed"]
	var spot: SurfSpotConfig = day_info["spot"]
	var rec := _get_or_init_day_record(dk, spot.spot_id)

	var entries: Array[Dictionary] = []
	var is_online := has_online_leaderboard(dk)
	if is_online:
		for e in online_daily_entries:
			if bool(e.get("is_player", false)):
				continue
			entries.append(e.duplicate())

	var rng := RandomNumberGenerator.new()
	rng.seed = int((seed_val ^ 0x4D595DF4) & 0x7FFFFFFF)

	# Offline practice ladder: 14 deterministic seeded scores across competitive tiers
	var tier_floors := [11200, 9600, 8200, 7100, 6200, 5400, 4700, 4050, 3500, 3000, 2600, 2250, 1950, 1650]
	var used_handles: Array[int] = []
	for i in range(STRANGER_HANDLES.size()):
		used_handles.append(i)
	for i in range(used_handles.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp := used_handles[i]
		used_handles[i] = used_handles[j]
		used_handles[j] = tmp

	for i in range(0 if is_online else STRANGER_HANDLES.size()):
		var base_sc: int = tier_floors[i]
		var jitter := rng.randi_range(-180, 420)
		var sc := maxi(1200, base_sc + jitter)
		var ht := snappedf(clampf(8.2 + float(sc) / 1120.0, 8.2, 19.2), 0.01)
		entries.append({
			"name": STRANGER_HANDLES[used_handles[i]],
			"score": sc,
			"heat": ht,
			"is_friend": false,
			"is_player": false,
			"ghost_b64": "",
		})

	# Merge any imported friend challenge entries for this day (or generic challenges)
	for fc in imported_friend_challenges:
		var fc_date := str(fc.get("date", ""))
		if fc_date.is_empty() or fc_date == dk:
			var fc_name := str(fc.get("name", "Friend"))
			var replaced := false
			for idx in range(entries.size()):
				if str(entries[idx]["name"]).to_lower() == fc_name.to_lower() and bool(entries[idx]["is_friend"]):
					entries[idx] = fc.duplicate()
					entries[idx]["is_friend"] = true
					entries[idx]["is_player"] = false
					replaced = true
					break
			if not replaced:
				var fcopy := fc.duplicate()
				fcopy["is_friend"] = true
				fcopy["is_player"] = false
				entries.append(fcopy)

	# Include local player's best score today
	var my_score := maxi(int(rec.get("best_score", 0)), online_today_best if is_online else 0)
	var my_heat := float(rec.get("best_heat", 0.0))
	entries.append({
		"name": display_name,
		"score": my_score,
		"heat": my_heat,
		"is_friend": false,
		"is_player": true,
		"ghost_b64": "",
	})

	entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var sa := int(a["score"])
		var sb := int(b["score"])
		if sa == sb:
			return bool(a.get("is_player", false)) and not bool(b.get("is_player", false))
		return sa > sb
	)

	var player_rank := 0
	for i in range(entries.size()):
		entries[i]["rank"] = i + 1
		if bool(entries[i].get("is_player", false)):
			player_rank = (i + 1) if my_score > 0 else 0

	return {
		"date": dk,
		"spot_id": spot.spot_id,
		"spot_name": spot.display_name,
		"entries": entries,
		"player_rank": player_rank,
		"total_entries": entries.size(),
		"is_online": is_online,
	}


func get_next_rival_target(live_score: int, date_key: String = "") -> Dictionary:
	var lb := get_daily_leaderboard(date_key)
	var entries: Array = lb.get("entries", [])
	var next_any := {}
	var next_friend := {}
	for i in range(entries.size() - 1, -1, -1):
		var e: Dictionary = entries[i]
		if bool(e.get("is_player", false)):
			continue
		var sc := int(e.get("score", 0))
		if sc > live_score:
			if next_any.is_empty():
				next_any = e
			if bool(e.get("is_friend", false)) and next_friend.is_empty():
				next_friend = e
	var chosen := next_any
	if not next_friend.is_empty():
		if chosen.is_empty() or int(next_friend["score"]) <= int(chosen["score"]) + 1200:
			chosen = next_friend
	if chosen.is_empty():
		return {
			"has_target": false,
			"rank": 1,
			"name": display_name,
			"score": live_score,
		}
	var res := chosen.duplicate()
	res["has_target"] = true
	res["delta"] = maxi(1, int(res["score"]) - live_score)
	return res


func build_friend_challenge_url(score: int, heat_total: float = 0.0, ghost_b64: String = "", date_key: String = "") -> String:
	var token := _encode_challenge_token(score, heat_total, ghost_b64, date_key)
	return "%s/?c=%s" % [api_base_url.rstrip("/"), token]


func build_share_url(score: int, wipeout_reason: String = "") -> String:
	var date_part := current_date_key if not current_date_key.is_empty() else get_utc_date_key()
	var base := "%s/d/%s?player=%s&score=%d" % [
		api_base_url.rstrip("/"),
		date_part,
		display_name.uri_encode(),
		score,
	]
	if not active_crew_code.is_empty():
		base += "&crew=%s" % active_crew_code
	if not wipeout_reason.is_empty():
		base += "&wipeout=%s" % wipeout_reason.uri_encode()
	else:
		base += "&c=%s" % _encode_challenge_token(score, 0.0, "", date_part)
	return base


func _encode_challenge_token(score: int, heat_total: float, ghost_b64: String, date_key: String) -> String:
	var dk := date_key if not date_key.is_empty() else (current_date_key if not current_date_key.is_empty() else get_utc_date_key())
	var day_info := get_daily_seed_info(dk)
	var seed_val: int = day_info["seed"]
	var spot: SurfSpotConfig = day_info["spot"]
	var payload := {
		"v": 1,
		"d": dk,
		"n": display_name,
		"s": maxi(0, score),
		"h": snappedf(heat_total, 0.01),
		"p": spot.spot_id,
	}
	if ghost_b64.length() > 0 and ghost_b64.length() <= 1400:
		payload["g"] = ghost_b64
	var raw := JSON.stringify(payload).to_utf8_buffer()
	var gz := raw.compress(FileAccess.COMPRESSION_GZIP)
	var b64 := Marshalls.raw_to_base64(gz)
	return b64.replace("+", "-").replace("/", "_").rstrip("=")


func import_friend_challenge_from_text(input_text: String) -> Dictionary:
	var raw_txt := input_text.strip_edges()
	if raw_txt.is_empty():
		return {"ok": false, "error": "Paste a challenge link or token first"}

	var token := ""
	var c_idx := raw_txt.find("c=")
	if c_idx != -1:
		var rest := raw_txt.substr(c_idx + 2)
		var amp := rest.find("&")
		var sp := rest.find(" ")
		var cut := rest.length()
		if amp != -1:
			cut = mini(cut, amp)
		if sp != -1:
			cut = mini(cut, sp)
		token = rest.substr(0, cut).strip_edges()
	elif "://" not in raw_txt and " " not in raw_txt and raw_txt.length() >= 12:
		token = raw_txt

	var entry := {}
	if not token.is_empty():
		var std_b64 := token.replace("-", "+").replace("_", "/")
		while std_b64.length() % 4 != 0:
			std_b64 += "="
		var raw_bytes := Marshalls.base64_to_raw(std_b64)
		if not raw_bytes.is_empty():
			var dec := raw_bytes.decompress_dynamic(65536, FileAccess.COMPRESSION_GZIP)
			if not dec.is_empty():
				var parsed = JSON.parse_string(dec.get_string_from_utf8())
				if parsed is Dictionary:
					var d := parsed as Dictionary
					entry = {
						"name": str(d.get("n", "Friend")).left(16),
						"score": maxi(0, int(d.get("s", 0))),
						"heat": float(d.get("h", 0.0)),
						"date": str(d.get("d", "")),
						"spot_id": str(d.get("p", "")),
						"ghost_b64": str(d.get("g", "")),
						"is_friend": true,
					}

	if entry.is_empty() and "score=" in raw_txt:
		var p_name := _extract_query_param(raw_txt, "player")
		var p_score := int(_extract_query_param(raw_txt, "score"))
		if p_score > 0:
			entry = {
				"name": (p_name if not p_name.is_empty() else "Friend").left(16),
				"score": p_score,
				"heat": snappedf(float(p_score) / 1000.0, 0.01),
				"date": "",
				"spot_id": "",
				"ghost_b64": "",
				"is_friend": true,
			}

	if entry.is_empty() or int(entry.get("score", 0)) <= 0:
		return {"ok": false, "error": "Invalid challenge link or score"}

	var clean_name := str(entry["name"]).to_lower()
	var clean_date := str(entry["date"])
	var updated := false
	for i in range(imported_friend_challenges.size()):
		var cur := imported_friend_challenges[i]
		if str(cur.get("name", "")).to_lower() == clean_name and str(cur.get("date", "")) == clean_date:
			imported_friend_challenges[i] = entry
			updated = true
			break
	if not updated:
		imported_friend_challenges.push_front(entry)
		while imported_friend_challenges.size() > 12:
			imported_friend_challenges.pop_back()

	_save_daily_state()
	friend_challenge_loaded.emit(entry)
	daily_state_changed.emit(get_daily_challenge_summary())
	return {"ok": true, "challenge": entry}


func check_web_url_challenge() -> Dictionary:
	if not OS.has_feature("web"):
		return {}
	var href := str(JavaScriptBridge.eval("window.location.href", true))
	if "c=" in href or "score=" in href:
		var res := import_friend_challenge_from_text(href)
		if bool(res.get("ok", false)):
			return res.get("challenge", {})
	return {}


func _extract_query_param(url_str: String, key: String) -> String:
	var needle := key + "="
	var idx := url_str.find(needle)
	if idx == -1:
		return ""
	var rest := url_str.substr(idx + needle.length())
	var amp := rest.find("&")
	if amp != -1:
		rest = rest.substr(0, amp)
	return rest.uri_decode().strip_edges()


func _date_key_to_unix(date_key: String) -> int:
	var parts := date_key.split("-")
	if parts.size() != 3:
		return 0
	return Time.get_unix_time_from_datetime_dict({
		"year": int(parts[0]),
		"month": int(parts[1]),
		"day": int(parts[2]),
		"hour": 12,
		"minute": 0,
		"second": 0,
	})


func _iso_week_key(date_key: String) -> String:
	var unix := _date_key_to_unix(date_key)
	if unix == 0:
		return date_key
	var dt := Time.get_datetime_dict_from_unix_time(unix)
	# Godot weekday: 0=Sunday..6=Saturday -> shift so Monday is start of week
	var wday := int(dt["weekday"])
	var days_since_mon := (wday + 6) % 7
	var mon_unix := unix - days_since_mon * 86400
	var mon_dt := Time.get_datetime_dict_from_unix_time(mon_unix)
	return "%04d-%02d-%02d" % [int(mon_dt["year"]), int(mon_dt["month"]), int(mon_dt["day"])]


func _get_or_init_day_record(date_key: String, spot_id: String) -> Dictionary:
	if daily_records.has(date_key) and daily_records[date_key] is Dictionary:
		return daily_records[date_key]
	var rec := {
		"attempts_used": 0,
		"free_used": false,
		"ad_used": false,
		"best_score": 0,
		"best_heat": 0.0,
		"spot_id": spot_id,
	}
	daily_records[date_key] = rec
	return rec


func _load_or_create_profile() -> void:
	if FileAccess.file_exists(PROFILE_PATH):
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(PROFILE_PATH))
		if parsed is Dictionary:
			player_id = str(parsed.get("player_id", ""))
			display_name = str(parsed.get("display_name", "Surfer"))
			_refresh_token = str(parsed.get("sb_refresh_token", ""))
			active_crew_code = str(parsed.get("crew_code", ""))
			equipped_outfit = clampi(int(parsed.get("equipped_outfit", 0)), 0, 2)
			equipped_board_type = clampi(int(parsed.get("equipped_board_type", 0)), 0, 2)
			equipped_board_skin = str(parsed.get("equipped_board_skin", ""))
			equipped_crown = str(parsed.get("equipped_crown", ""))
	if player_id.is_empty():
		var rng := RandomNumberGenerator.new()
		rng.randomize()
		player_id = "p_%08x%08x" % [rng.randi(), rng.randi()]
		_save_profile()


func _save_profile() -> void:
	_write_json_atomic(PROFILE_PATH, {
			"sb_refresh_token": _refresh_token,
			"player_id": player_id,
			"display_name": display_name,
			"crew_code": active_crew_code,
			"equipped_outfit": equipped_outfit,
			"equipped_board_type": equipped_board_type,
			"equipped_board_skin": equipped_board_skin,
			"equipped_crown": equipped_crown,
	})


## Writes to a temp file then renames, so a phone killing the app mid-save can't corrupt progress.
static func _write_json_atomic(path: String, data: Dictionary) -> void:
	var tmp := path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		push_warning("Could not save %s (%s)" % [path, error_string(FileAccess.get_open_error())])
		return
	f.store_string(JSON.stringify(data))
	f.close()
	var err := DirAccess.rename_absolute(ProjectSettings.globalize_path(tmp), ProjectSettings.globalize_path(path))
	if err != OK:
		push_warning("Could not finalize save %s (%s)" % [path, error_string(err)])


func _load_daily_state() -> void:
	if not FileAccess.file_exists(DAILY_STATE_PATH):
		return
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(DAILY_STATE_PATH))
	if parsed is Dictionary:
		retry_tokens = maxi(0, int(parsed.get("retry_tokens", 2)))
		streak_days = maxi(0, int(parsed.get("streak_days", 0)))
		last_streak_date = str(parsed.get("last_streak_date", ""))
		var recs = parsed.get("daily_records", {})
		if recs is Dictionary:
			daily_records = recs
		var prizes = parsed.get("unlocked_prizes", [])
		unlocked_prizes.clear()
		if prizes is Array:
			for p in prizes:
				unlocked_prizes.append(str(p))
		var sdays = parsed.get("server_days", {})
		if sdays is Dictionary:
			for k in sdays:
				if sdays[k] is Dictionary:
					server_days[str(k)] = {"seed": int(sdays[k].get("seed", -1)), "spot_id": str(sdays[k].get("spot_id", ""))}
		# Cap a stale saved offset at +/-2 days; it is refreshed on every online fetch.
		clock_offset_sec = clampi(int(parsed.get("clock_offset_sec", 0)), -172800, 172800)
		seed_mode = str(parsed.get("seed_mode", "public"))
		var friends = parsed.get("imported_friend_challenges", [])
		imported_friend_challenges.clear()
		if friends is Array:
			for fc in friends:
				if fc is Dictionary:
					imported_friend_challenges.append(fc)


func _save_daily_state() -> void:
	_write_json_atomic(DAILY_STATE_PATH, {
			"retry_tokens": retry_tokens,
			"streak_days": streak_days,
			"last_streak_date": last_streak_date,
			"daily_records": daily_records,
			"unlocked_prizes": unlocked_prizes,
			"imported_friend_challenges": imported_friend_challenges,
			"server_days": server_days,
			"clock_offset_sec": clock_offset_sec,
			"seed_mode": seed_mode,
	})


## Fetches today's wave, clock and leaderboard. on_done(ok) is optional.
func fetch_daily_swell(on_done: Callable = Callable()) -> void:
	if not is_online_configured():
		daily_loaded.emit(get_daily_challenge_summary())
		if on_done.is_valid():
			on_done.call(false)
		return
	_send_supabase_edge(HTTPClient.METHOD_GET, "/functions/v1/daily-challenge", {}, func(ok: bool, data: Dictionary) -> void:
		if ok:
			_apply_online_daily(data)
			daily_loaded.emit(data)
			daily_state_changed.emit(get_daily_challenge_summary())
		else:
			daily_loaded.emit(get_daily_challenge_summary())
			request_failed.emit("/functions/v1/daily-challenge", str(data.get("error", "Offline")))
		if on_done.is_valid():
			on_done.call(ok)
	)


func _apply_online_daily(data: Dictionary) -> void:
	var server_now := int(data.get("serverNow", 0))
	if server_now > 1_600_000_000:
		clock_offset_sec = server_now - int(Time.get_unix_time_from_system())
	seed_mode = str(data.get("seedMode", seed_mode))
	var dk := str(data.get("date", ""))
	var server_seed := int(data.get("swellSeed", -1))
	var server_spot := str(data.get("spotId", ""))
	if dk.length() == 10 and server_seed >= 0 and SurfSpotConfig.get_spot(server_spot).spot_id == server_spot:
		server_days[dk] = {"seed": server_seed, "spot_id": server_spot}
		_prune_server_days()
		_save_daily_state()
	var rows = data.get("dailyLeaderboard", [])
	if not (rows is Array):
		return
	online_daily_entries.clear()
	for r in rows:
		if not (r is Dictionary):
			continue
		online_daily_entries.append({
			"name": str(r.get("name", "Surfer")).left(16),
			"score": maxi(0, int(r.get("score", 0))),
			"heat": float(r.get("heat", 0.0)),
			"is_friend": false,
			"is_player": bool(r.get("isPlayer", false)),
			"ghost_b64": str(r.get("ghostB64", "")),
		})
	online_daily_date = dk
	online_today_best = maxi(0, int(data.get("todayBestScore", 0)))


func _prune_server_days() -> void:
	var keys := server_days.keys()
	keys.sort()
	while keys.size() > 7:
		server_days.erase(keys.pop_front())


func _submit_to_supabase(score: int, heat_total: float, ghost_b64: String, attempt_source: String, date_key: String, swell_seed: int) -> void:
	_send_supabase_edge(HTTPClient.METHOD_POST, "/functions/v1/submit-attempt", {
		"score": score,
		"heatTotal": heat_total,
		"ghostB64": ghost_b64,
		"attemptSource": attempt_source,
		"displayName": display_name,
		"challengeDate": date_key,
		"swellSeed": swell_seed,
	}, func(ok: bool, data: Dictionary) -> void:
		if ok:
			fetch_daily_swell()
		else:
			request_failed.emit("/functions/v1/submit-attempt", str(data.get("error", "Sync failed")))
	)


func create_crew(crew_name: String) -> void:
	if not is_online_configured():
		request_failed.emit("crews", "Crews need the online backend — add your Supabase URL & key")
		return
	_send_supabase_edge(HTTPClient.METHOD_POST, "/functions/v1/crews", {
		"name": crew_name,
		"displayName": display_name,
	}, func(ok: bool, data: Dictionary) -> void:
		if ok and not str(data.get("code", "")).is_empty():
			active_crew_code = str(data.get("code", ""))
			_save_profile()
			crew_loaded.emit(data)
		else:
			request_failed.emit("crews", str(data.get("error", "Create failed")))
	)


func join_or_fetch_crew(code: String) -> void:
	var clean := code.strip_edges().to_upper()
	if clean.length() != 6:
		request_failed.emit("crews", "Crew codes are 6 letters/numbers")
		return
	if not is_online_configured():
		request_failed.emit("crews", "Crews need the online backend — add your Supabase URL & key")
		return
	_send_supabase_edge(HTTPClient.METHOD_POST, "/functions/v1/crews/%s" % clean, {
		"displayName": display_name,
	}, func(ok: bool, data: Dictionary) -> void:
		if ok:
			active_crew_code = clean
			_save_profile()
			crew_loaded.emit(data)
		else:
			request_failed.emit("crews", str(data.get("error", "Crew not found")))
	)


# ---------- Supabase session (anonymous auth) ----------

## Calls cb(ok) once a valid access token exists. Signs in anonymously on first use
## (enable "Anonymous sign-ins" in Supabase Auth settings) and refreshes expired tokens.
func _ensure_session(cb: Callable) -> void:
	var now := int(Time.get_unix_time_from_system())
	if not _access_token.is_empty() and _token_expires_at - 60 > now:
		cb.call(true)
		return
	_session_waiters.append(cb)
	if _session_pending:
		return
	_session_pending = true
	var base := supabase_url.strip_edges().rstrip("/")
	var url := base + "/auth/v1/signup"
	var payload := {"data": {"display_name": display_name}}
	if not _refresh_token.is_empty():
		url = base + "/auth/v1/token?grant_type=refresh_token"
		payload = {"refresh_token": _refresh_token}
	_http(HTTPClient.METHOD_POST, url, PackedStringArray([
		"Content-Type: application/json",
		"apikey: " + supabase_publishable_key,
	]), payload, func(ok: bool, data: Dictionary) -> void:
		if ok and not str(data.get("access_token", "")).is_empty():
			_store_session(data)
			_finish_session_wait(true)
		elif not _refresh_token.is_empty():
			# Refresh token revoked/expired: start a fresh anonymous session.
			_refresh_token = ""
			_access_token = ""
			_session_pending = false
			var waiters := _session_waiters.duplicate()
			_session_waiters.clear()
			for w in waiters:
				_ensure_session(w)
		else:
			_finish_session_wait(false)
	)


func _store_session(data: Dictionary) -> void:
	_access_token = str(data.get("access_token", ""))
	_refresh_token = str(data.get("refresh_token", _refresh_token))
	var expires_in := int(data.get("expires_in", 3600))
	_token_expires_at = int(Time.get_unix_time_from_system()) + maxi(120, expires_in)
	_save_profile()


func _finish_session_wait(ok: bool) -> void:
	_session_pending = false
	var waiters := _session_waiters.duplicate()
	_session_waiters.clear()
	for w in waiters:
		w.call(ok)


func _send_supabase_edge(method: int, path: String, payload: Dictionary, cb: Callable) -> void:
	if not is_online_configured():
		cb.call(false, {"error": "Online backend not configured"})
		return
	_ensure_session(func(has_session: bool) -> void:
		var bearer := _access_token if has_session else supabase_publishable_key
		var url := supabase_url.strip_edges().rstrip("/") + path
		_http(method, url, PackedStringArray([
			"Content-Type: application/json",
			"apikey: " + supabase_publishable_key,
			"Authorization: Bearer " + bearer,
		]), payload, func(ok: bool, data: Dictionary) -> void:
			if not ok and has_session and str(data.get("_status", "")) == "401":
				# Token was revoked server-side; drop it so the next call signs in again.
				_access_token = ""
				_token_expires_at = 0
			cb.call(ok, data)
		)
	)


func _http(method: int, url: String, headers: PackedStringArray, payload: Dictionary, cb: Callable) -> void:
	var http := HTTPRequest.new()
	add_child(http)
	http.timeout = 10.0
	http.request_completed.connect(func(res: int, code: int, _hdrs: PackedStringArray, body: PackedByteArray) -> void:
		http.queue_free()
		var txt := body.get_string_from_utf8()
		var json := JSON.new()
		var dict: Dictionary = {}
		if json.parse(txt) == OK and json.data is Dictionary:
			dict = json.data
		else:
			dict = {"raw": txt.left(300)}
		if res != HTTPRequest.RESULT_SUCCESS:
			dict["error"] = "Network error (%d) — check your connection" % res
		elif code < 200 or code >= 300:
			if not dict.has("error"):
				dict["error"] = str(dict.get("msg", dict.get("message", "HTTP %d" % code)))
		dict["_status"] = str(code)
		cb.call(res == HTTPRequest.RESULT_SUCCESS and code >= 200 and code < 300, dict)
	)
	var body_str := "" if method == HTTPClient.METHOD_GET else JSON.stringify(payload)
	var err := http.request(url, headers, method, body_str)
	if err != OK:
		http.queue_free()
		cb.call(false, {"error": "HTTP request error %d" % err})
