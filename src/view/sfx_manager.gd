class_name SfxManager
extends Node

const SFX_DIR: String = "res://assets/sfx/"
const COMBO_WINDOW_SECONDS: float = 1.25
const COMBO_MAX_STEPS: int = 6
const COMBO_PITCH_STEP: float = 0.03
const MUSIC_BASE_DB: float = -8.0
const CROSSFADE_SECONDS: float = 1.8
const SILENT_DB: float = -80.0
const MUSIC_ACT_SINGULARITY: int = 4


class SoundSpec extends RefCounted:
	var key: String = ""
	var file_stem: String = ""
	var max_polyphony: int = 4
	var cooldown: float = 0.05
	var volume_db: float = -6.0
	var is_combo: bool = false
	var fixed_pitch: bool = false

	func _init(
		p_key: String,
		p_polyphony: int,
		p_cooldown: float,
		p_volume_db: float,
		p_is_combo: bool = false,
		p_fixed_pitch: bool = false,
		p_file_stem: String = ""
	) -> void:
		key = p_key
		file_stem = p_key if p_file_stem.is_empty() else p_file_stem
		max_polyphony = p_polyphony
		cooldown = p_cooldown
		volume_db = p_volume_db
		is_combo = p_is_combo
		fixed_pitch = p_fixed_pitch


var _specs: Dictionary = {}
var _players: Dictionary = {}
var _last_play_time: Dictionary = {}
var _music_streams: Dictionary = {}
var _music_active: AudioStreamPlayer = null
var _music_fading: AudioStreamPlayer = null
var _current_act: int = 0
var _target_act: int = 1
var _fade_progress: float = 1.0
var _music_started: bool = false

var _master_muted: bool = false
var _sfx_muted: bool = false
var _music_muted: bool = false
var _sfx_volume: float = 0.80
var _music_volume: float = 0.65

var _combo_count: int = 0
var _last_combo_time: float = -99.0
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	var list: Array[SoundSpec] = [
		SoundSpec.new("packet_deliver", 4, 0.075, -14.0, false, false),
		SoundSpec.new("anomaly_click", 6, 0.045, -6.0, true, false),
		SoundSpec.new("anomaly_magnet", 3, 0.180, -14.0, false, false, "anomaly_click"),
		SoundSpec.new("virus_purge", 6, 0.045, -5.5, true, false),
		SoundSpec.new("virus_purge_auto", 3, 0.280, -15.0, false, false, "virus_purge"),
		SoundSpec.new("virus_hit", 3, 0.150, -4.0, false, false),
		SoundSpec.new("upgrade_buy", 4, 0.040, -5.0, false, false),
		SoundSpec.new("overheat_warn", 2, 0.600, -6.0, false, false),
		SoundSpec.new("singularity", 2, 0.0, -2.0, false, true),
	]

	for spec: SoundSpec in list:
		_specs[spec.key] = spec
		_last_play_time[spec.key] = -99.0
		var path: String = SFX_DIR + spec.file_stem + ".wav"
		if not ResourceLoader.exists(path):
			continue
		var stream: AudioStream = load(path) as AudioStream
		if stream == null:
			continue
		var player: AudioStreamPlayer = AudioStreamPlayer.new()
		player.name = "SFX_" + spec.key
		player.stream = stream
		player.max_polyphony = spec.max_polyphony
		player.volume_db = spec.volume_db
		add_child(player)
		_players[spec.key] = player

	_music_active = AudioStreamPlayer.new()
	_music_active.name = "Music_A"
	_music_active.volume_db = SILENT_DB
	add_child(_music_active)

	_music_fading = AudioStreamPlayer.new()
	_music_fading.name = "Music_B"
	_music_fading.volume_db = SILENT_DB
	add_child(_music_fading)

	for act_idx: int in range(1, 4):
		var m_path: String = SFX_DIR + ("act%d.ogg" % act_idx)
		if not ResourceLoader.exists(m_path):
			continue
		var m_stream: AudioStream = load(m_path) as AudioStream
		if m_stream == null:
			continue
		if m_stream is AudioStreamOggVorbis:
			(m_stream as AudioStreamOggVorbis).loop = true
		_music_streams[act_idx] = m_stream

	var sing_path: String = SFX_DIR + "singularity.ogg"
	if ResourceLoader.exists(sing_path):
		var sing_stream: AudioStream = load(sing_path) as AudioStream
		if sing_stream != null:
			if sing_stream is AudioStreamOggVorbis:
				(sing_stream as AudioStreamOggVorbis).loop = true
			_music_streams[MUSIC_ACT_SINGULARITY] = sing_stream

	_apply_sfx_volumes()
	_apply_music_volumes()


func _process(delta: float) -> void:
	if _music_active == null or _music_fading == null:
		return
	if _fade_progress < 1.0:
		_fade_progress = minf(1.0, _fade_progress + delta / CROSSFADE_SECONDS)
		_apply_music_volumes()
		if _fade_progress >= 1.0 and _music_fading.playing:
			_music_fading.stop()
	if _music_started and not _master_muted and not _music_muted and _music_volume > 0.001:
		if _music_active.stream != null and not _music_active.playing:
			_music_active.play()


func set_music_act(act: int, start_now: bool = true) -> void:
	var clamped: int = clampi(act, 1, MUSIC_ACT_SINGULARITY)
	_target_act = clamped
	if not start_now:
		return
	if not _music_streams.has(clamped):
		return
	if _music_started and _current_act == clamped and _music_active != null and _music_active.playing:
		return

	var next_stream: AudioStream = _music_streams[clamped] as AudioStream
	if next_stream == null or _music_active == null or _music_fading == null:
		return

	if not _music_started or not _music_active.playing:
		_music_active.stream = next_stream
		_current_act = clamped
		_music_started = true
		_fade_progress = 1.0
		_apply_music_volumes()
		if not _master_muted and not _music_muted and _music_volume > 0.001:
			_music_active.play()
		return

	# Crossfade between active and fading players
	var prev_active: AudioStreamPlayer = _music_active
	_music_active = _music_fading
	_music_fading = prev_active
	_music_active.stream = next_stream
	_current_act = clamped
	_music_started = true
	_fade_progress = 0.0
	_apply_music_volumes()
	_music_active.play()


func ensure_music_started() -> void:
	if not _music_started or (_music_active != null and not _music_active.playing):
		set_music_act(_target_act, true)


func get_current_act() -> int:
	return _current_act if _current_act > 0 else _target_act


func get_track_label() -> String:
	var cur: int = get_current_act()
	if cur == MUSIC_ACT_SINGULARITY:
		return "SINGULARITY"
	return "ACT %d" % cur


func play(sfx_name: String) -> void:
	if _master_muted or _sfx_muted or _sfx_volume <= 0.001:
		return
	if not _players.has(sfx_name) or not _specs.has(sfx_name):
		return

	var spec: SoundSpec = _specs[sfx_name] as SoundSpec
	var player: AudioStreamPlayer = _players[sfx_name] as AudioStreamPlayer
	var now: float = float(Time.get_ticks_msec()) * 0.001
	var last_t: float = float(_last_play_time.get(sfx_name, -99.0))
	if spec.cooldown > 0.0 and (now - last_t) < spec.cooldown:
		return
	_last_play_time[sfx_name] = now

	if spec.fixed_pitch:
		player.pitch_scale = 1.0
	elif spec.is_combo:
		if (now - _last_combo_time) <= COMBO_WINDOW_SECONDS:
			_combo_count = mini(COMBO_MAX_STEPS, _combo_count + 1)
		else:
			_combo_count = 0
		_last_combo_time = now
		var pitch: float = 1.0 + float(_combo_count) * COMBO_PITCH_STEP + _rng.randf_range(-0.04, 0.04)
		player.pitch_scale = clampf(pitch, 0.94, 1.22)
	elif sfx_name == "anomaly_magnet":
		player.pitch_scale = _rng.randf_range(0.94, 1.04)
	elif sfx_name == "virus_purge_auto":
		player.pitch_scale = _rng.randf_range(0.92, 1.04)
	else:
		player.pitch_scale = _rng.randf_range(0.92, 1.08)

	player.play()


func set_sfx_volume(value: float) -> void:
	_sfx_volume = clampf(value, 0.0, 1.0)
	_apply_sfx_volumes()


func get_sfx_volume() -> float:
	return _sfx_volume


func set_music_volume(value: float) -> void:
	_music_volume = clampf(value, 0.0, 1.0)
	_apply_music_volumes()
	if _music_started and not _master_muted and not _music_muted and _music_volume > 0.001:
		if _music_active != null and _music_active.stream != null and not _music_active.playing:
			_music_active.play()


func get_music_volume() -> float:
	return _music_volume


func set_sfx_muted(muted: bool) -> void:
	_sfx_muted = muted
	_apply_sfx_volumes()


func is_sfx_muted() -> bool:
	return _sfx_muted


func toggle_sfx_mute() -> bool:
	set_sfx_muted(not _sfx_muted)
	return _sfx_muted


func set_music_muted(muted: bool) -> void:
	_music_muted = muted
	_apply_music_volumes()
	if not _music_muted and _music_started and not _master_muted and _music_volume > 0.001:
		if _music_active != null and _music_active.stream != null and not _music_active.playing:
			_music_active.play()


func is_music_muted() -> bool:
	return _music_muted


func toggle_music_mute() -> bool:
	set_music_muted(not _music_muted)
	return _music_muted


func set_muted(muted: bool) -> void:
	_master_muted = muted
	_apply_sfx_volumes()
	_apply_music_volumes()
	if not _master_muted and _music_started and not _music_muted and _music_volume > 0.001:
		if _music_active != null and _music_active.stream != null and not _music_active.playing:
			_music_active.play()


func is_muted() -> bool:
	return _master_muted


func toggle_mute() -> bool:
	set_muted(not _master_muted)
	return _master_muted


func to_dict() -> Dictionary:
	return {
		"master_muted": _master_muted,
		"sfx_muted": _sfx_muted,
		"music_muted": _music_muted,
		"sfx_volume": _sfx_volume,
		"music_volume": _music_volume,
	}


func from_dict(data: Dictionary) -> void:
	if data.has("audio") and data["audio"] is Dictionary:
		var a: Dictionary = data["audio"] as Dictionary
		_master_muted = bool(a.get("master_muted", false))
		_sfx_muted = bool(a.get("sfx_muted", false))
		_music_muted = bool(a.get("music_muted", false))
		_sfx_volume = clampf(float(a.get("sfx_volume", 0.80)), 0.0, 1.0)
		_music_volume = clampf(float(a.get("music_volume", 0.65)), 0.0, 1.0)
	elif data.has("sfx_muted"):
		_master_muted = bool(data["sfx_muted"])
	_apply_sfx_volumes()
	_apply_music_volumes()


func _apply_sfx_volumes() -> void:
	var gain: float = 0.0 if (_master_muted or _sfx_muted) else _sfx_volume
	for key: Variant in _players.keys():
		var player: AudioStreamPlayer = _players[key] as AudioStreamPlayer
		var spec: SoundSpec = _specs[key] as SoundSpec
		if player == null or spec == null:
			continue
		if gain <= 0.001:
			player.volume_db = SILENT_DB
			if player.playing:
				player.stop()
		else:
			player.volume_db = spec.volume_db + linear_to_db(gain)


func _apply_music_volumes() -> void:
	if _music_active == null or _music_fading == null:
		return
	var gain: float = 0.0 if (_master_muted or _music_muted) else _music_volume
	var w_active: float = gain * _fade_progress
	var w_fading: float = gain * (1.0 - _fade_progress)
	if w_active <= 0.0005:
		_music_active.volume_db = SILENT_DB
		if _music_active.playing and gain <= 0.0005:
			_music_active.stop()
	else:
		_music_active.volume_db = MUSIC_BASE_DB + linear_to_db(w_active)

	if w_fading <= 0.0005:
		_music_fading.volume_db = SILENT_DB
		if _music_fading.playing and (gain <= 0.0005 or _fade_progress >= 1.0):
			_music_fading.stop()
	else:
		_music_fading.volume_db = MUSIC_BASE_DB + linear_to_db(w_fading)
