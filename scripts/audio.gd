extends Node
## Autoload: plays synthesized SFX + looping ambient.

var _players := {}
var _ambient: AudioStreamPlayer
var _music: AudioStreamPlayer
var music_on := true
var _headless := false

## Volume options, persisted in user://settings.json. All 0.0–1.0 linear.
const SETTINGS_PATH := "user://settings.json"
var vol_master := 1.0
var vol_music := 1.0
var vol_sfx := 1.0

func _lin_db(v:float) -> float:
	return 0.0 if v <= 0.001 else linear_to_db(v)

func _ready():
	_load_settings()
	_headless = DisplayServer.get_name() == "headless"
	if _headless:
		return
	_apply_master()
	_ambient = AudioStreamPlayer.new()
	_ambient.stream = _load("ambient")
	_ambient.volume_db = -14.0 + _lin_db(vol_sfx)
	add_child(_ambient)
	_ambient.play()
	_music = AudioStreamPlayer.new()
	var ms := _load("music")
	if ms != null and ms is AudioStreamWAV:
		var w:AudioStreamWAV = ms
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_begin = 0
		w.loop_end = w.data.size() / 2
		_music.stream = w
		_music.volume_db = -9.0 + _lin_db(vol_music)
		add_child(_music)
		_music.play()

func _apply_master():
	var bi := AudioServer.get_bus_index("Master")
	if bi < 0: return
	AudioServer.set_bus_volume_db(bi, linear_to_db(maxf(vol_master, 0.0001)))

func _load_settings():
	if not FileAccess.file_exists(SETTINGS_PATH): return
	var f := FileAccess.open(SETTINGS_PATH, FileAccess.READ)
	if f == null: return
	var data = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(data) != TYPE_DICTIONARY: return
	vol_master = clampf(float(data.get("master", 1.0)), 0.0, 1.0)
	vol_music = clampf(float(data.get("music", 1.0)), 0.0, 1.0)
	vol_sfx = clampf(float(data.get("sfx", 1.0)), 0.0, 1.0)

func _save_settings():
	var f := FileAccess.open(SETTINGS_PATH, FileAccess.WRITE)
	if f == null: return
	f.store_string(JSON.stringify({"master": vol_master, "music": vol_music, "sfx": vol_sfx}))
	f.close()

func set_master(v:float):
	vol_master = clampf(v, 0.0, 1.0)
	if not _headless: _apply_master()
	_save_settings()

func set_music_vol(v:float):
	vol_music = clampf(v, 0.0, 1.0)
	if _music != null: _music.volume_db = -9.0 + _lin_db(vol_music)
	_save_settings()

func set_sfx_vol(v:float):
	vol_sfx = clampf(v, 0.0, 1.0)
	if _ambient != null: _ambient.volume_db = -14.0 + _lin_db(vol_sfx)
	_save_settings()

func _load(name:String) -> AudioStream:
	if _players.has(name): return _players[name]
	var path := "res://assets/audio/%s.wav" % name
	if not ResourceLoader.exists(path):
		push_warning("missing sfx " + path); return null
	var s := load(path) as AudioStream
	_players[name] = s
	return s

func play(name:String, vol_db:float = 0.0, pitch:float = 1.0):
	if _headless: return
	var s := _load(name)
	if s == null: return
	var p := AudioStreamPlayer.new()
	p.stream = s
	p.volume_db = vol_db + _lin_db(vol_sfx)
	p.pitch_scale = pitch
	add_child(p)
	p.finished.connect(p.queue_free)
	p.play()

func set_ambient(on:bool):
	if _ambient == null: return
	_ambient.stream_paused = not on

## Toggles the BGM. Returns the new state (works headless as a plain flag).
func toggle_music() -> bool:
	music_on = not music_on
	if _music != null: _music.stream_paused = not music_on
	return music_on