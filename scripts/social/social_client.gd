class_name SocialClient
extends Node

signal daily_loaded(data: Dictionary)
signal score_submitted(result: Dictionary)
signal crew_loaded(data: Dictionary)
signal request_failed(endpoint: String, message: String)

@export var api_base_url: String = "https://your-surf-app.vercel.app"
@export var player_id: String = ""
@export var display_name: String = "Surfer"

var active_crew_code: String = ""
var current_date_key: String = ""


func _ready() -> void:
	_load_or_create_profile()


func _load_or_create_profile() -> void:
	var path := "user://player_profile.json"
	if FileAccess.file_exists(path):
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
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
	var f := FileAccess.open("user://player_profile.json", FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({
			"player_id": player_id,
			"display_name": display_name,
			"crew_code": active_crew_code,
		}))


func fetch_daily_swell() -> void:
	_send_json(HTTPClient.METHOD_GET, "/api/daily", {}, func(ok: bool, data: Dictionary) -> void:
		if ok:
			current_date_key = str(data.get("date", ""))
			daily_loaded.emit(data)
		else:
			request_failed.emit("/api/daily", str(data.get("error", "Offline")))
	)


func submit_daily_score(score: int, ghost_b64: String, attempt_type: String = "free") -> void:
	var body := {
		"playerId": player_id,
		"displayName": display_name,
		"score": score,
		"ghostB64": ghost_b64,
		"attemptType": attempt_type,
		"crewCode": active_crew_code,
	}
	_send_json(HTTPClient.METHOD_POST, "/api/daily/score", body, func(ok: bool, data: Dictionary) -> void:
		if ok:
			score_submitted.emit(data)
		else:
			request_failed.emit("/api/daily/score", str(data.get("error", "Submit failed")))
	)


func create_crew(crew_name: String) -> void:
	var body := {
		"name": crew_name,
		"playerId": player_id,
		"displayName": display_name,
	}
	_send_json(HTTPClient.METHOD_POST, "/api/crews", body, func(ok: bool, data: Dictionary) -> void:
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
	var body := {"playerId": player_id, "displayName": display_name}
	_send_json(HTTPClient.METHOD_POST, "/api/crews/%s" % clean, body, func(ok: bool, data: Dictionary) -> void:
		if ok:
			active_crew_code = clean
			_save_profile()
			crew_loaded.emit(data)
		else:
			request_failed.emit("/api/crews/" + clean, str(data.get("error", "Crew not found")))
	)


func send_reaction(target_player_id: String, stamp: String) -> void:
	_send_json(HTTPClient.METHOD_POST, "/api/reactions", {
		"fromPlayerId": player_id,
		"fromName": display_name,
		"toPlayerId": target_player_id,
		"stamp": stamp,
	}, func(_ok: bool, _data: Dictionary) -> void: pass)


func build_share_url(score: int, wipeout_reason: String = "") -> String:
	var date_part := current_date_key if not current_date_key.is_empty() else Time.get_date_string_from_system(true)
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
