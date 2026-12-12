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

var _players: Array[AudioStreamPlayer] = []
var _bgm: AudioStreamPlayer
var _cache: Dictionary = {}


func _ready() -> void:
	for i in 4:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_players.append(p)
	_bgm = AudioStreamPlayer.new()
	_bgm.volume_db = -10.0
	add_child(_bgm)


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
