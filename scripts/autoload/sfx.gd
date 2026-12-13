extends Node
## 효과음·배경음 (자동 로드 Sfx). 파일이 없으면 조용히 넘어간다.

const SFX := {
	"cast": "res://assets/audio/sfx/open.wav",
	"bite": "res://assets/audio/sfx/cursor.wav",
	"hook": "res://assets/audio/sfx/confirm.wav",
	"catch": "res://assets/audio/sfx/mail_get.wav",
	"rare": "res://assets/audio/sfx/quest.wav",
	"fail": "res://assets/audio/sfx/cancel.wav",
	"open": "res://assets/audio/sfx/open.wav",
	"close": "res://assets/audio/sfx/close.wav",
	"click": "res://assets/audio/sfx/cursor.wav",
	"coin": "res://assets/audio/sfx/confirm.wav",
	"wrong": "res://assets/audio/sfx/cancel.wav",
}
const BGM_PATH := "res://assets/audio/bgm/fishing_paradise.mp3"
const SETTINGS_PATH := "user://audio.cfg"
# 32%는 기존 배경음의 -10 dB에 해당한다.
const DEFAULTS := {"master": 100, "music": 32, "effects": 100}
const BUSES := {"master": "Master", "music": "Music", "effects": "Effects"}

var levels := DEFAULTS.duplicate()
var muted := false
var _save_timer: Timer

var _players: Array[AudioStreamPlayer] = []
var _bgm: AudioStreamPlayer
var _cache: Dictionary = {}


func _ready() -> void:
	_save_timer = Timer.new()
	_save_timer.one_shot = true
	_save_timer.wait_time = 0.35
	_save_timer.timeout.connect(_save_settings)
	add_child(_save_timer)
	if GameState.persist:
		var config := ConfigFile.new()
		if config.load(SETTINGS_PATH) == OK:
			_read_settings(config)
	_apply_levels()
	for i in 4:
		var p := AudioStreamPlayer.new()
		p.bus = BUSES.effects
		add_child(p)
		_players.append(p)
	_bgm = AudioStreamPlayer.new()
	_bgm.bus = BUSES.music
	add_child(_bgm)


func _read_settings(config: ConfigFile) -> void:
	for channel in DEFAULTS:
		var value: Variant = config.get_value("audio", channel, DEFAULTS[channel])
		levels[channel] = clampi(value, 0, 100) if value is int else DEFAULTS[channel]
	var mute: Variant = config.get_value("audio", "muted", false)
	muted = mute if mute is bool else false


func set_level(channel: String, percent: int) -> void:
	if not DEFAULTS.has(channel):
		return
	levels[channel] = clampi(percent, 0, 100)
	_apply_levels()
	_save_timer.start()


func set_muted(value: bool) -> void:
	muted = value
	_apply_levels()
	_save_timer.start()


func _apply_levels() -> void:
	for channel in BUSES:
		var bus := AudioServer.get_bus_index(BUSES[channel])
		var level: int = levels[channel]
		AudioServer.set_bus_mute(bus, level == 0 or (channel == "master" and muted))
		AudioServer.set_bus_volume_linear(bus, maxi(1, level) / 100.0)


func flush_settings() -> void:
	if not _save_timer.is_stopped():
		_save_settings()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		flush_settings()


func _settings_config() -> ConfigFile:
	var config := ConfigFile.new()
	for channel in levels:
		config.set_value("audio", channel, levels[channel])
	config.set_value("audio", "muted", muted)
	return config


func _save_settings() -> void:
	_save_timer.stop()
	if GameState.persist and _settings_config().save(SETTINGS_PATH) != OK:
		push_warning("소리 설정을 저장하지 못했습니다.")


func play(sfx_name: String) -> void:
	var stream := _load_stream(SFX.get(sfx_name, ""))
	if stream == null:
		return
	for p in _players:
		if not p.playing:
			p.stream = stream
			p.play()
			return
	_players[0].stream = stream
	_players[0].play()


func play_bgm() -> void:
	var stream := _load_stream(BGM_PATH)
	if stream == null or _bgm.playing:
		return
	if stream is AudioStreamMP3:
		(stream as AudioStreamMP3).loop = true
	_bgm.stream = stream
	_bgm.play()


func _load_stream(path: String) -> AudioStream:
	if path == "":
		return null
	if not _cache.has(path):
		_cache[path] = load(path) if ResourceLoader.exists(path) else null
	return _cache[path]
