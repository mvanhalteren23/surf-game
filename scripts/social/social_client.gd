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

const MAX_ATTEMPTS_PER_DAY: int = 3
const PROFILE_PATH: String = "user://player_profile.json"
const DAILY_STATE_PATH: String = "user://daily_challenge_state.json"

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
@export var api_base_url: String = "https://dawnpatrol.headabovedigital.com"
@export var player_id: String = ""
@export var display_name: String = "Surfer"

var active_crew_code: String = ""
var current_date_key: String = ""

# Persistent Daily Challenge ledger (mirrored to Supabase when configured)
var retry_tokens: int = 2
var daily_records: Dictionary = {} # "YYYY-MM-DD" -> {attempts_used, free_used, ad_used, best_score, best_heat, spot_id}
var unlocked_prizes: Array[String] = []


func _ready() -> void:
	_load_or_create_profile()
	_load_daily_state()
	current_date_key = get_utc_date_key()


func get_utc_date_key(unix_override: int = -1) -> String:
	var dt := Time.get_datetime_dict_from_unix_time(unix_override) if unix_override >= 0 else Time.get_datetime_dict_from_system(true)
	return "%04d-%02d-%02d" % [int(dt["year"]), int(dt["month"]), int(dt["day"])]


func compute_daily_seed(date_key: String) -> int:
	var clean := date_key.replace("-", "")
	var digits := int(clean)
	return int((digits * 2654435761) & 0x7FFFFFFF)


func get_daily_challenge_summary(date_key: String = "") -> Dictionary:
	var dk := date_key if not date_key.is_empty() else get_utc_date_key()
	current_date_key = dk
	var seed_val := compute_daily_seed(dk)
	var spot := SurfSpotConfig.get_daily_spot_for_seed(seed_val)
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
	}


func consume_daily_attempt(attempt_source: String = "free", date_key: String = "") -> Dictionary:
	var dk := date_key if not date_key.is_empty() else get_utc_date_key()
	var seed_val := compute_daily_seed(dk)
	var spot := SurfSpotConfig.get_daily_spot_for_seed(seed_val)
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

	var summary := get_daily_challenge_summary(dk)
	daily_state_changed.emit(summary)
	return {
		"ok": true,
		"date": dk,
		"swell_seed": seed_val,
		"spot_id": spot.spot_id,
		"attempt_number": used,
		"attempts_remaining": maxi(0, MAX_ATTEMPTS_PER_DAY - used),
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
	var dk := date_key if not date_key.is_empty() else get_utc_date_key()
	var seed_val := compute_daily_seed(dk)
	var spot := SurfSpotConfig.get_daily_spot_for_seed(seed_val)
	var rec := _get_or_init_day_record(dk, spot.spot_id)

	if score > int(rec["best_score"]):
		rec["best_score"] = score
	if heat_total > float(rec["best_heat"]):
		rec["best_heat"] = snappedf(heat_total, 0.01)
	daily_records[dk] = rec

	var month_key := dk.substr(0, 7)
	var monthly_top2 := compute_monthly_top2(month_key)
	var newly_unlocked := _evaluate_prize_unlocks(monthly_top2)
	_save_daily_state()

	var summary := get_daily_challenge_summary(dk)
	summary["newly_unlocked"] = newly_unlocked
	daily_state_changed.emit(summary)
	score_submitted.emit(summary)

	if not supabase_url.is_empty() and not supabase_publishable_key.is_empty():
		_submit_to_supabase(score, heat_total, ghost_b64, attempt_source)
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
	for p in PRIZE_MILESTONES:
		var pid := str(p["id"])
		if pid not in unlocked_prizes and monthly_top2 >= float(p["min_monthly"]):
			unlocked_prizes.append(pid)
			added.append(pid)
			prize_unlocked.emit(pid, str(p["title"]))
	return added


func _iso_week_key(date_key: String) -> String:
	var parts := date_key.split("-")
	if parts.size() != 3:
		return date_key
	var y := int(parts[0])
	var m := int(parts[1])
	var d := int(parts[2])
	var unix := Time.get_unix_time_from_datetime_dict({"year": y, "month": m, "day": d, "hour": 12, "minute": 0, "second": 0})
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
			active_crew_code = str(parsed.get("crew_code", ""))
	if player_id.is_empty():
		var rng := RandomNumberGenerator.new()
		rng.randomize()
		player_id = "p_%08x%08x" % [rng.randi(), rng.randi()]
		_save_profile()


func _save_profile() -> void:
	var f := FileAccess.open(PROFILE_PATH, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({
			"player_id": player_id,
			"display_name": display_name,
			"crew_code": active_crew_code,
		}))


func _load_daily_state() -> void:
	if not FileAccess.file_exists(DAILY_STATE_PATH):
		return
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(DAILY_STATE_PATH))
	if parsed is Dictionary:
		retry_tokens = maxi(0, int(parsed.get("retry_tokens", 2)))
		var recs = parsed.get("daily_records", {})
		if recs is Dictionary:
			daily_records = recs
		var prizes = parsed.get("unlocked_prizes", [])
		unlocked_prizes.clear()
		if prizes is Array:
			for p in prizes:
				unlocked_prizes.append(str(p))


func _save_daily_state() -> void:
	var f := FileAccess.open(DAILY_STATE_PATH, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({
			"retry_tokens": retry_tokens,
			"daily_records": daily_records,
			"unlocked_prizes": unlocked_prizes,
		}))


func fetch_daily_swell() -> void:
	if supabase_url.is_empty() or supabase_publishable_key.is_empty():
		daily_loaded.emit(get_daily_challenge_summary())
		return
	_send_supabase_edge(HTTPClient.METHOD_GET, "/functions/v1/daily-challenge", {}, func(ok: bool, data: Dictionary) -> void:
		if ok:
			daily_loaded.emit(data)
		else:
			daily_loaded.emit(get_daily_challenge_summary())
			request_failed.emit("/functions/v1/daily-challenge", str(data.get("error", "Offline")))
	)


func _submit_to_supabase(score: int, heat_total: float, ghost_b64: String, attempt_source: String) -> void:
	_send_supabase_edge(HTTPClient.METHOD_POST, "/functions/v1/submit-attempt", {
		"score": score,
		"heatTotal": heat_total,
		"ghostB64": ghost_b64,
		"attemptSource": attempt_source,
	}, func(ok: bool, data: Dictionary) -> void:
		if not ok:
			request_failed.emit("/functions/v1/submit-attempt", str(data.get("error", "Sync failed")))
	)


func create_crew(crew_name: String) -> void:
	_send_json(HTTPClient.METHOD_POST, "/api/crews", {
		"name": crew_name,
		"playerId": player_id,
		"displayName": display_name,
	}, func(ok: bool, data: Dictionary) -> void:
		if ok:
			active_crew_code = str(data.get("code", ""))
			_save_profile()
			crew_loaded.emit(data)
		else:
			request_failed.emit("/api/crews", str(data.get("error", "Create failed")))
	)


func join_or_fetch_crew(code: String) -> void:
	var clean := code.strip_edges().to_upper()
	if clean.is_empty():
		return
	_send_json(HTTPClient.METHOD_POST, "/api/crews/%s" % clean, {
		"playerId": player_id,
		"displayName": display_name,
	}, func(ok: bool, data: Dictionary) -> void:
		if ok:
			active_crew_code = clean
			_save_profile()
			crew_loaded.emit(data)
		else:
			request_failed.emit("/api/crews/" + clean, str(data.get("error", "Crew not found")))
	)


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
	return base


func _send_supabase_edge(method: int, path: String, payload: Dictionary, cb: Callable) -> void:
	var http := HTTPRequest.new()
	add_child(http)
	http.timeout = 8.0
	http.request_completed.connect(func(_res: int, code: int, _hdrs: PackedStringArray, body: PackedByteArray) -> void:
		http.queue_free()
		var txt := body.get_string_from_utf8()
		var parsed = JSON.parse_string(txt)
		var dict: Dictionary = parsed if parsed is Dictionary else {"raw": txt}
		cb.call(code >= 200 and code < 300, dict)
	)
	var url := supabase_url.rstrip("/") + path
	var headers := PackedStringArray([
		"Content-Type: application/json",
		"apikey: " + supabase_publishable_key,
		"Authorization: Bearer " + supabase_publishable_key,
	])
	var body_str := "" if method == HTTPClient.METHOD_GET else JSON.stringify(payload)
	var err := http.request(url, headers, method, body_str)
	if err != OK:
		http.queue_free()
		cb.call(false, {"error": "HTTP request error %d" % err})


func _send_json(method: int, path: String, payload: Dictionary, cb: Callable) -> void:
	var http := HTTPRequest.new()
	add_child(http)
	http.timeout = 8.0
	http.request_completed.connect(func(_res: int, code: int, _hdrs: PackedStringArray, body: PackedByteArray) -> void:
		http.queue_free()
		var txt := body.get_string_from_utf8()
		var parsed = JSON.parse_string(txt)
		var dict: Dictionary = parsed if parsed is Dictionary else {"raw": txt}
		cb.call(code >= 200 and code < 300, dict)
	)
	var url := api_base_url.rstrip("/") + path
	var headers := PackedStringArray(["Content-Type: application/json"])
	var body_str := "" if method == HTTPClient.METHOD_GET else JSON.stringify(payload)
	var err := http.request(url, headers, method, body_str)
	if err != OK:
		http.queue_free()
		cb.call(false, {"error": "HTTP request error %d" % err})
