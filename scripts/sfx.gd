extends Node
## Sound effects pool, music and engine/skid loops.

const NAMES := ["beep", "go", "fruit", "box", "boost", "boom", "hit", "shoot", "drop", "shield", "spark", "lap", "win", "click", "land"]
var streams := {}
var pool: Array[AudioStreamPlayer] = []
var music: AudioStreamPlayer
var engine: AudioStreamPlayer
var skid: AudioStreamPlayer
var rumble: AudioStreamPlayer
var scrape: AudioStreamPlayer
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
	music.volume_db = -6.0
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
	rumble = _loop("res://assets/audio/rumble.wav", -9.0)
	scrape = _loop("res://assets/audio/scrape.wav", -8.0)

func _loop(path: String, vol: float) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	# looping is set in the .import file (edit/loop_mode=2)
	p.stream = load(path)
	p.volume_db = vol
	add_child(p)
	return p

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
	music.pitch_scale = 1.0
	if n == _music_name and music.playing:
		return
	var path := "res://assets/audio/music_%s.wav" % n
	if not streams.has("music_" + n):
		if not ResourceLoader.exists(path):
			return
		var loaded = load(path)
		if loaded is AudioStreamWAV:
			loaded.loop_mode = AudioStreamWAV.LOOP_FORWARD
			loaded.loop_begin = 0
			if loaded.loop_end <= 0:
				var ch_div := 2 if loaded.stereo else 1
				if loaded.format == AudioStreamWAV.FORMAT_IMA_ADPCM:
					loaded.loop_end = (loaded.data.size() * 2) / ch_div
				elif loaded.format == AudioStreamWAV.FORMAT_8_BITS:
					loaded.loop_end = loaded.data.size() / ch_div
				else:
					loaded.loop_end = loaded.data.size() / (2 * ch_div)
		streams["music_" + n] = loaded
	_music_name = n
	music.stream = streams["music_" + n]
	if Game.setting("music") and music.stream != null:
		music.play()

func set_music_pitch(p: float) -> void:
	if music:
		music.pitch_scale = clampf(p, 0.85, 1.2)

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

## tyres drumming over the kerb: louder and faster with speed (0 = off)
func set_rumble(speed01: float) -> void:
	_set_loop(rumble, speed01, -16.0, -6.0, 0.75, 1.3)

## body scraping along a wall or barrier (0 = off)
func set_scrape(amount01: float) -> void:
	_set_loop(scrape, amount01, -18.0, -5.0, 0.8, 1.15)

func _set_loop(p: AudioStreamPlayer, k: float, lo_db: float, hi_db: float, lo_pitch: float, hi_pitch: float) -> void:
	if p == null:
		return
	if k > 0.02 and Game.setting("sfx"):
		k = clampf(k, 0.0, 1.0)
		p.volume_db = lerpf(lo_db, hi_db, k)
		p.pitch_scale = lerpf(lo_pitch, hi_pitch, k)
		if not p.playing:
			p.play()
	elif p.playing:
		p.stop()
