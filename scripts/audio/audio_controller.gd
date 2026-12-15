class_name AudioController
extends Node

## Dynamic surf audio controller for Godot 4.3+ (Mobile/Vulkan).
## Manages 4 continuous ocean/carve/barrel/wind loops, impact one-shots,
## and cooldown-gated ElevenLabs announcer wipeout roasts & hype callouts.
## Safe to run with zero audio assets present: missing files are skipped cleanly.

@export var surfer: SurferController
@export var wave_surface: WaveSurface

@export_group("Mix & Ducking (dB)")
@export var ocean_base_db: float = -10.0
@export var carve_max_db: float = -4.0
@export var barrel_max_db: float = -2.0
@export var air_wind_max_db: float = -8.0
@export var sfx_oneshot_db: float = -3.0
@export var voice_db: float = 0.0
@export var voice_duck_db: float = -4.5
@export var mute_floor_db: float = -60.0

@export_group("Announcer Timing")
@export var announcer_cooldown_sec: float = 4.5
@export var hype_score_threshold: int = 450

@export_group("Optional Inspector Loop Overrides")
@export var ocean_bed_stream: AudioStream
@export var carve_spray_stream: AudioStream
@export var barrel_roar_stream: AudioStream
@export var air_wind_stream: AudioStream

const SFX_DIR := "res://assets/audio/sfx/"
const VOICE_DIR := "res://assets/audio/voice/"

var _ocean_player: AudioStreamPlayer
var _carve_player: AudioStreamPlayer
var _barrel_player: AudioStreamPlayer
var _wind_player: AudioStreamPlayer
var _sfx_pool: Array[AudioStreamPlayer] = []
var _sfx_pool_idx: int = 0
var _voice_player: AudioStreamPlayer

var _sfx_streams: Dictionary = {}
var _roast_pools: Dictionary = {}
var _hype_pools: Dictionary = {}
var _last_voice_path: String = ""

var _announcer_timer: float = 0.0
var _duck_amount_db: float = 0.0
var _prev_state: String = "INTRO_BEACH"
var _rng := RandomNumberGenerator.new()
var muted: bool = false


func _ready() -> void:
	_rng.randomize()

	if surfer == null:
		surfer = get_parent().get_node_or_null("SurferController") as SurferController
	if wave_surface == null:
		wave_surface = get_parent().get_node_or_null("WaveSurface") as WaveSurface

	_setup_players()
	_load_audio_assets()
	_build_all_fallback_audio()
	_start_loops()

	if surfer != null:
		surfer.state_changed.connect(_on_state_changed)
		surfer.trick_landed.connect(_on_trick_landed)
		surfer.wipeout_occurred.connect(_on_wipeout_occurred)
		if surfer.has_signal("special_state_changed"):
			surfer.special_state_changed.connect(_on_special_state_changed)
		if surfer.touch_controls != null and surfer.touch_controls.has_signal("paddle_stroked"):
			surfer.touch_controls.paddle_stroked.connect(_on_paddle_stroked)


func set_muted(value: bool) -> void:
	muted = value
	var master_idx := AudioServer.get_bus_index("Master")
	if master_idx != -1:
		AudioServer.set_bus_mute(master_idx, muted)


func toggle_mute() -> bool:
	set_muted(not muted)
	return muted


func play_rival_pass() -> void:
	_play_oneshot("rival_pass", 0.98, 1.04, 1.0)


func _process(delta: float) -> void:
	if _announcer_timer > 0.0:
		_announcer_timer = maxf(0.0, _announcer_timer - delta)

	var target_duck := voice_duck_db if (_voice_player != null and _voice_player.playing) else 0.0
	_duck_amount_db = lerpf(_duck_amount_db, target_duck, clampf(8.0 * delta, 0.0, 1.0))

	if surfer == null:
		return

	_update_dynamic_loops(delta)


func _setup_players() -> void:
	var sfx_bus := _resolve_bus("SFX")
	var voice_bus := _resolve_bus("Voice")

	_ocean_player = _create_player("OceanBedPlayer", sfx_bus, mute_floor_db)
	_carve_player = _create_player("CarveSprayPlayer", sfx_bus, mute_floor_db)
	_barrel_player = _create_player("BarrelRoarPlayer", sfx_bus, mute_floor_db)
	_wind_player = _create_player("AirWindPlayer", sfx_bus, mute_floor_db)

	for i in range(6):
		_sfx_pool.append(_create_player("OneShotSFX_%d" % i, sfx_bus, sfx_oneshot_db))

	_voice_player = _create_player("AnnouncerVoicePlayer", voice_bus, voice_db)


func _create_player(node_name: String, bus_name: String, initial_db: float) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.name = node_name
	p.bus = bus_name
	p.volume_db = initial_db
	add_child(p)
	return p


func _resolve_bus(preferred: String) -> String:
	if AudioServer.get_bus_index(preferred) != -1:
		return preferred
	return "Master"


func _load_audio_assets() -> void:
	if ocean_bed_stream == null:
		ocean_bed_stream = _try_load_stream(SFX_DIR + "ocean_bed.ogg")
	if carve_spray_stream == null:
		carve_spray_stream = _try_load_stream(SFX_DIR + "carve_spray.ogg")
	if barrel_roar_stream == null:
		barrel_roar_stream = _try_load_stream(SFX_DIR + "barrel_roar.ogg")
	if air_wind_stream == null:
		air_wind_stream = _try_load_stream(SFX_DIR + "air_wind.ogg")

	var oneshot_keys := [
		"lip_launch",
		"land_clean",
		"land_sketchy",
		"lip_snap",
		"barrel_spit",
		"wipeout_heavy",
		"special_activate",
		"paddle_stroke",
		"combo_chime",
		"rival_pass",
	]
	for key in oneshot_keys:
		var stream := _try_load_stream(SFX_DIR + key + ".ogg")
		if stream != null:
			_sfx_streams[key] = stream

	_roast_pools = {
		"PEARLED_NOSEDIVE": _load_voice_variants("roast_pearl", 3),
		"PEARLED_DROP": _load_voice_variants("roast_pearl", 3),
		"LIP_CLIP": _load_voice_variants("roast_lip_clip", 3),
		"FOAM_BALL": _load_voice_variants("roast_foam_ball", 3),
		"FLAT_TROUGH_LANDING": _load_voice_variants("roast_flat_landing", 3),
		"CROOKED_LANDING": _load_voice_variants("roast_crooked", 3),
		"CLOSED_OUT": _load_voice_variants("roast_closed_out", 3),
		"CLAMPED_SHUT": _load_voice_variants("roast_closed_out", 3),
		"GENERIC": _load_voice_variants("roast_generic", 3),
	}

	_hype_pools = {
		"BARREL_EXIT": _load_voice_variants("hype_barrel", 3),
		"BIG_AIR": _load_voice_variants("hype_air", 3),
		"LIP_SNAP": _load_voice_variants("hype_snap", 2),
	}


func _load_voice_variants(prefix: String, max_count: int) -> Array[AudioStream]:
	var list: Array[AudioStream] = []
	for i in range(1, max_count + 1):
		var path := "%s%s_%02d.ogg" % [VOICE_DIR, prefix, i]
		var stream := _try_load_stream(path)
		if stream != null:
			list.append(stream)
	return list


func _try_load_stream(path: String) -> AudioStream:
	if ResourceLoader.exists(path):
		var res := ResourceLoader.load(path)
		if res is AudioStream:
			return res as AudioStream
	var wav_path := path.replace(".ogg", ".wav")
	if ResourceLoader.exists(wav_path):
		var res_wav := ResourceLoader.load(wav_path)
		if res_wav is AudioStream:
			return res_wav as AudioStream
	return null


func _build_all_fallback_audio() -> void:
	var is_headless := DisplayServer.get_name() == "headless"
	var rate := 11025 if is_headless else 22050
	var loop_scale := 0.35 if is_headless else 1.0

	if ocean_bed_stream == null:
		ocean_bed_stream = _synth_surf_loop(rate, 1.8 * loop_scale, 72.0, 0.38, 101)
	if carve_spray_stream == null:
		carve_spray_stream = _synth_surf_loop(rate, 1.2 * loop_scale, 420.0, 0.28, 203)
	if barrel_roar_stream == null:
		barrel_roar_stream = _synth_surf_loop(rate, 1.4 * loop_scale, 118.0, 0.44, 307)
	if air_wind_stream == null:
		air_wind_stream = _synth_surf_loop(rate, 1.2 * loop_scale, 260.0, 0.25, 409)

	if not _sfx_streams.has("paddle_stroke"):
		_sfx_streams["paddle_stroke"] = _synth_splash_sfx(rate, 0.22, 340.0, 140.0, 0.55)
	if not _sfx_streams.has("lip_launch"):
		_sfx_streams["lip_launch"] = _synth_sweep_sfx(rate, 0.25, 190.0, 520.0, 0.32, 0.58)
	if not _sfx_streams.has("land_clean"):
		_sfx_streams["land_clean"] = _synth_splash_sfx(rate, 0.24, 520.0, 115.0, 0.68)
	if not _sfx_streams.has("land_sketchy"):
		_sfx_streams["land_sketchy"] = _synth_splash_sfx(rate, 0.32, 180.0, 68.0, 0.72)
	if not _sfx_streams.has("lip_snap"):
		_sfx_streams["lip_snap"] = _synth_sweep_sfx(rate, 0.22, 640.0, 220.0, 0.48, 0.65)
	if not _sfx_streams.has("barrel_spit"):
		_sfx_streams["barrel_spit"] = _synth_splash_sfx(rate, 0.40, 280.0, 75.0, 0.85)
	if not _sfx_streams.has("wipeout_heavy"):
		_sfx_streams["wipeout_heavy"] = _synth_splash_sfx(rate, 0.52, 220.0, 52.0, 0.90)
	if not _sfx_streams.has("special_activate"):
		_sfx_streams["special_activate"] = _synth_chord_sfx(rate, 0.46, [329.63, 415.30, 493.88, 659.25], 0.62)
	if not _sfx_streams.has("combo_chime"):
		_sfx_streams["combo_chime"] = _synth_chord_sfx(rate, 0.18, [880.0, 1318.5], 0.48)
	if not _sfx_streams.has("rival_pass"):
		_sfx_streams["rival_pass"] = _synth_chord_sfx(rate, 0.30, [587.33, 783.99, 1046.5], 0.56)


func _synth_surf_loop(rate: int, duration: float, center_hz: float, amp: float, seed_val: int) -> AudioStreamWAV:
	var n := maxi(64, int(roundf(duration * float(rate))))
	var buf := PackedFloat32Array()
	buf.resize(n)
	var lp := 0.0
	var hp := 0.0
	var prev_x := 0.0
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val
	var alpha := clampf((center_hz * TAU) / (float(rate) + center_hz * TAU), 0.02, 0.85)
	for i in range(n):
		var noise := rng.randf_range(-1.0, 1.0)
		lp = lp + alpha * (noise - lp)
		hp = 0.96 * (hp + lp - prev_x)
		prev_x = lp
		var phase := float(i) / float(n) * TAU
		var swell := 0.72 + 0.28 * sin(phase)
		var base := sin(phase * 2.0) * 0.15
		buf[i] = clampf((lp * 0.75 + hp * 0.35 + base) * swell * amp, -0.95, 0.95)
	# Crossfade ends for seamless click-free looping
	var fade := mini(n / 8, 512)
	for i in range(fade):
		var t := float(i) / float(maxi(1, fade))
		buf[i] = lerpf(buf[n - fade + i], buf[i], t)
	return _pack_pcm_wav(buf, rate, true)


func _synth_splash_sfx(rate: int, duration: float, noise_hz: float, sub_hz: float, amp: float) -> AudioStreamWAV:
	var n := maxi(32, int(roundf(duration * float(rate))))
	var buf := PackedFloat32Array()
	buf.resize(n)
	var lp := 0.0
	var rng := RandomNumberGenerator.new()
	rng.seed = int(noise_hz * 13.0)
	var alpha := clampf((noise_hz * TAU) / (float(rate) + noise_hz * TAU), 0.04, 0.90)
	for i in range(n):
		var t := float(i) / float(rate)
		var u := float(i) / float(n)
		var env := minf(1.0, u / 0.08) * exp(-4.8 * u)
		lp = lp + alpha * (rng.randf_range(-1.0, 1.0) - lp)
		var sub := sin(TAU * (sub_hz * (1.0 - 0.35 * u)) * t) * 0.45
		buf[i] = clampf((lp * 0.82 + sub) * env * amp, -0.95, 0.95)
	return _pack_pcm_wav(buf, rate, false)


func _synth_sweep_sfx(rate: int, duration: float, f0: float, f1: float, noise_mix: float, amp: float) -> AudioStreamWAV:
	var n := maxi(32, int(roundf(duration * float(rate))))
	var buf := PackedFloat32Array()
	buf.resize(n)
	var phase := 0.0
	var rng := RandomNumberGenerator.new()
	rng.seed = int(f0 + f1)
	for i in range(n):
		var u := float(i) / float(n)
		var env := minf(1.0, u / 0.06) * exp(-5.0 * u)
		var freq := lerpf(f0, f1, u)
		phase += TAU * freq / float(rate)
		var tone := sin(phase)
		var nz := rng.randf_range(-1.0, 1.0) * noise_mix
		buf[i] = clampf((tone * (1.0 - noise_mix * 0.5) + nz) * env * amp, -0.95, 0.95)
	return _pack_pcm_wav(buf, rate, false)


func _synth_chord_sfx(rate: int, duration: float, freqs: Array, amp: float) -> AudioStreamWAV:
	var n := maxi(32, int(roundf(duration * float(rate))))
	var buf := PackedFloat32Array()
	buf.resize(n)
	var fcount := maxf(1.0, float(freqs.size()))
	for i in range(n):
		var t := float(i) / float(rate)
		var u := float(i) / float(n)
		var env := minf(1.0, u / 0.05) * exp(-4.2 * u)
		var s := 0.0
		for idx in range(freqs.size()):
			var gate := smoothstep(float(idx) * 0.14, float(idx) * 0.14 + 0.06, u)
			s += sin(TAU * float(freqs[idx]) * t) * gate
		buf[i] = clampf((s / fcount) * env * amp * 1.4, -0.95, 0.95)
	return _pack_pcm_wav(buf, rate, false)


func _pack_pcm_wav(samples: PackedFloat32Array, rate: int, loop: bool) -> AudioStreamWAV:
	var n := samples.size()
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	for i in range(n):
		var pcm := clampi(int(roundf(samples[i] * 32767.0)), -32768, 32767)
		bytes.encode_s16(i * 2, pcm)
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.stereo = false
	wav.data = bytes
	if loop:
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		wav.loop_end = n
	return wav


func _start_loops() -> void:
	_assign_and_play_loop(_ocean_player, ocean_bed_stream)
	_assign_and_play_loop(_carve_player, carve_spray_stream)
	_assign_and_play_loop(_barrel_player, barrel_roar_stream)
	_assign_and_play_loop(_wind_player, air_wind_stream)


func _assign_and_play_loop(player: AudioStreamPlayer, stream: AudioStream) -> void:
	if player == null or stream == null:
		return
	if stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = true
	elif stream is AudioStreamWAV:
		var wav := stream as AudioStreamWAV
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		wav.loop_end = maxi(1, wav.data.size() / 2)
	player.stream = stream
	player.play()


func _update_dynamic_loops(delta: float) -> void:
	var speed_norm := clampf(
		(surfer.speed_z - surfer.min_speed_z) / maxf(0.1, surfer.max_speed_z - surfer.min_speed_z),
		0.0,
		1.0
	)
	var carve_effort := clampf(absf(surfer.s_vel) / 0.85, 0.0, 1.0)
	var barrel_d := clampf(surfer.barrel_depth, 0.0, 1.0)
	var is_air := surfer.state == SurferController.State.AIR
	var is_wipeout := surfer.state == SurferController.State.WIPEOUT
	var is_riding := surfer.state == SurferController.State.CARVE or surfer.state == SurferController.State.BARREL
	var build_factor := wave_surface.wave_build if wave_surface != null else 1.0

	# 1. Ocean bed swells in energy as the intro wave builds from flat water to breaking peak.
	var build_db := lerpf(-8.0, 0.0, build_factor)
	var ocean_target := ocean_base_db + build_db - barrel_d * 5.0 - (4.0 if is_air else 0.0) + _duck_amount_db
	_smooth_loop(_ocean_player, ocean_target, lerpf(0.92, 1.04, build_factor), delta, 6.0)

	# 2. Carve spray: crisp rail hiss on the face; silent in air/paddle/wipeout.
	var carve_target := mute_floor_db
	var carve_pitch := 0.90 + speed_norm * 0.25 + carve_effort * 0.15
	if is_riding:
		var carve_intensity := clampf(0.25 * speed_norm + 0.75 * carve_effort, 0.0, 1.0)
		var barrel_damp := lerpf(1.0, 0.45, barrel_d)
		carve_target = lerpf(-26.0, carve_max_db, carve_intensity * barrel_damp) + _duck_amount_db
	_smooth_loop(_carve_player, carve_target, carve_pitch, delta, 10.0)

	# 3. Barrel roar: deep hollow tube rumble crossfaded by barrel_depth.
	var barrel_target := mute_floor_db
	if barrel_d > 0.03 and not is_wipeout:
		barrel_target = lerpf(-30.0, barrel_max_db, pow(barrel_d, 0.75)) + _duck_amount_db
	var barrel_pitch := lerpf(0.88, 1.08, speed_norm)
	_smooth_loop(_barrel_player, barrel_target, barrel_pitch, delta, 7.0)

	# 4. Air wind: swells cleanly while airborne.
	var wind_target := (air_wind_max_db + _duck_amount_db) if is_air else mute_floor_db
	var wind_pitch := lerpf(0.95, 1.18, speed_norm)
	_smooth_loop(_wind_player, wind_target, wind_pitch, delta, 9.0)


func _smooth_loop(player: AudioStreamPlayer, target_db: float, target_pitch: float, delta: float, rate: float) -> void:
	if player == null or player.stream == null:
		return
	var t := clampf(rate * delta, 0.0, 1.0)
	player.volume_db = lerpf(player.volume_db, target_db, t)
	player.pitch_scale = lerpf(player.pitch_scale, target_pitch, t)


func _play_oneshot(key: String, pitch_min: float = 0.94, pitch_max: float = 1.06, db_offset: float = 0.0) -> void:
	if not _sfx_streams.has(key) or _sfx_pool.is_empty():
		return
	var p := _sfx_pool[_sfx_pool_idx]
	_sfx_pool_idx = (_sfx_pool_idx + 1) % _sfx_pool.size()
	p.stream = _sfx_streams[key]
	p.pitch_scale = _rng.randf_range(pitch_min, pitch_max)
	p.volume_db = sfx_oneshot_db + db_offset + _duck_amount_db * 0.5
	p.play()


func _play_voice_from_pool(pool: Array, force_interrupt: bool = false) -> void:
	if _voice_player == null or pool.is_empty():
		return
	if not force_interrupt and (_announcer_timer > 0.0 or _voice_player.playing):
		return

	var chosen: AudioStream = pool[_rng.randi_range(0, pool.size() - 1)]
	if pool.size() > 1 and chosen.resource_path == _last_voice_path:
		chosen = pool[(pool.find(chosen) + 1) % pool.size()]

	_last_voice_path = chosen.resource_path
	_voice_player.stream = chosen
	_voice_player.volume_db = voice_db
	_voice_player.play()
	_announcer_timer = announcer_cooldown_sec


func _on_paddle_stroked() -> void:
	if surfer != null and surfer.state == SurferController.State.PADDLE:
		_play_oneshot("paddle_stroke", 0.92, 1.08, -2.5)


func _on_state_changed(new_state: String) -> void:
	if new_state == "AIR" and _prev_state != "AIR":
		_play_oneshot("lip_launch", 0.95, 1.08)
	elif new_state == "CARVE" and _prev_state == "AIR":
		_play_oneshot("land_clean", 0.96, 1.05)
	elif new_state == "CARVE" and _prev_state == "DROP_IN":
		_play_oneshot("paddle_stroke", 1.05, 1.18, -1.0)
	_prev_state = new_state


func _on_special_state_changed(_meter: float, is_active: bool) -> void:
	if is_active:
		_play_oneshot("special_activate", 0.98, 1.04, 1.0)


func _on_trick_landed(trick_name: String, points: int, _freshness: float) -> void:
	var key := trick_name.to_upper().replace(" ", "_")
	if "TUBE" in key or "BARREL" in key or "SPIT" in key:
		_play_oneshot("barrel_spit", 0.95, 1.04, 1.5)
		_play_voice_from_pool(_hype_pools.get("BARREL_EXIT", []))
	elif "SNAP" in key or "CUTBACK" in key or "FLOATER" in key or "REVERT" in key:
		_play_oneshot("lip_snap", 0.94, 1.08)
		if points >= hype_score_threshold:
			_play_voice_from_pool(_hype_pools.get("LIP_SNAP", []))
	elif "SKETCHY" in key:
		_play_oneshot("land_sketchy", 0.92, 1.02)
	else:
		_play_oneshot("land_clean", 0.96, 1.06)
		if points >= hype_score_threshold:
			_play_voice_from_pool(_hype_pools.get("BIG_AIR", []))

	if surfer != null and surfer.trick_system.combo_chain >= 2:
		var step_pitch := minf(1.45, 0.96 + float(surfer.trick_system.combo_chain - 1) * 0.06)
		_play_oneshot("combo_chime", step_pitch, step_pitch + 0.02, -3.5)


func _on_wipeout_occurred(reason: String) -> void:
	_play_oneshot("wipeout_heavy", 0.90, 1.06, 2.0)
	var pool: Array = _roast_pools.get(reason, [])
	if pool.is_empty():
		pool = _roast_pools.get("GENERIC", [])
	_play_voice_from_pool(pool, true)
