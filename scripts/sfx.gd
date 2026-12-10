extends Node
## Sound effects pool, music and engine/skid loops.

const NAMES := ["beep", "go", "fruit", "box", "boost", "boom", "hit", "shoot", "drop", "shield", "spark", "lap", "win", "click", "land"]
var streams := {}
var pool: Array[AudioStreamPlayer] = []
var music: AudioStreamPlayer
var engine: AudioStreamPlayer
var skid: AudioStreamPlayer
var impact: AudioStream
var _music_name := ""

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for n in NAMES:
		streams[n] = load("res://assets/audio/%s.wav" % n)
	impact = load("res://assets/audio/impact.ogg")
	for i in 10:
		var p := AudioStreamPlayer.new()
		add_child(p)
		pool.append(p)
	music = AudioStreamPlayer.new()
	music.volume_db = -7.0
	add_child(music)
	engine = AudioStreamPlayer.new()
	var es = load("res://assets/audio/engine.ogg")
	if es is AudioStreamOggVorbis:
		es.loop = true
	engine.stream = es
	engine.volume_db = -14.0
	add_child(engine)
	skid = AudioStreamPlayer.new()
	var ss = load("res://assets/audio/skid.ogg")
	if ss is AudioStreamOggVorbis:
		ss.loop = true
	skid.stream = ss
	skid.volume_db = -12.0
	add_child(skid)

func play(n: String, vol_db := 0.0, pitch := 1.0) -> void:
	if not Game.setting("sfx"):
		return
	var s = impact if n == "impact" else streams.get(n)
	if s == null:
		return
	for p in pool:
		if not p.playing:
			p.stream = s
			p.volume_db = vol_db
			p.pitch_scale = pitch
			p.play()
			return

func play_music(n: String) -> void:
	if n == _music_name and music.playing:
		return
	_music_name = n
	var s = load("res://assets/audio/music_%s.wav" % n)
	if s is AudioStreamWAV:
		s.loop_mode = AudioStreamWAV.LOOP_FORWARD
		s.loop_begin = 0
		s.loop_end = s.data.size() / 2
	music.stream = s
	if Game.setting("music"):
		music.play()

func refresh_music() -> void:
	if Game.setting("music"):
		if not music.playing and music.stream:
			music.play()
	else:
		music.stop()

func set_engine(on: bool, speed01 := 0.0) -> void:
	if not Game.setting("sfx"):
		on = false
	if on:
		if not engine.playing:
			engine.play()
		engine.pitch_scale = 0.7 + speed01 * 1.3
	elif engine.playing:
		engine.stop()

func set_skid(on: bool) -> void:
	if on and Game.setting("sfx"):
		if not skid.playing:
			skid.play()
	elif skid.playing:
		skid.stop()
