extends Node
## Global state: characters, selections, save data, cup progress.

const SAVE_PATH := "user://ricu_kart_save.json"

const CHARS := [
	{"name": "Ricu", "head": "8d8f9c", "kart": "e5392b", "ears": "pointy", "mask": "30323b", "snout": "ece6d6", "top": 1.0, "acc": 1.0, "turn": 1.0, "cls": "Echilibrat", "desc": "Bun la toate"},
	{"name": "Vulpița", "head": "f07a2a", "kart": "2f7de0", "ears": "pointy", "snout": "ffffff", "ear_in": "2a1a10", "top": 0.98, "acc": 1.0, "turn": 1.12, "cls": "Viraj", "desc": "Viraje strânse"},
	{"name": "Broscu", "head": "5cc23d", "kart": "ffc21a", "ears": "frog", "snout": "9be07a", "top": 0.97, "acc": 1.18, "turn": 1.02, "cls": "Accelerație", "desc": "Pornește ca din pușcă"},
	{"name": "Ursu", "head": "8a5a33", "kart": "2f9e44", "ears": "round", "snout": "d9b38c", "top": 1.04, "acc": 0.9, "turn": 0.94, "cls": "Viteză", "desc": "Viteză maximă"},
	{"name": "Pingo", "head": "262b38", "kart": "8e44c4", "ears": "none", "snout": "ffffff", "beak": "ffa020", "top": 0.99, "acc": 1.05, "turn": 1.08, "cls": "Viraj", "desc": "Agil"},
	{"name": "Pisi", "head": "f4efe6", "kart": "ff6fa8", "ears": "pointy", "snout": "ffffff", "ear_in": "ffa3c4", "top": 1.01, "acc": 1.08, "turn": 0.98, "cls": "Accelerație", "desc": "Pornire rapidă"},
	{"name": "Lupu", "head": "6f7d8e", "kart": "1fb5a8", "ears": "pointy", "snout": "e4e4e8", "ear_in": "3a3f4a", "snout_long": true, "top": 1.05, "acc": 0.88, "turn": 0.93, "cls": "Viteză", "desc": "Cel mai rapid pe linie dreaptă"},
	{"name": "Bufnița", "head": "9a7350", "kart": "b8d82a", "ears": "tufts", "snout": "f2e2c4", "beak": "ffb020", "eye": 1.35, "top": 0.97, "acc": 1.04, "turn": 1.18, "cls": "Viraj", "desc": "Cel mai bun viraj"},
	{"name": "Crocu", "head": "4a9a5a", "kart": "ff8a1f", "ears": "none", "snout": "8fd08a", "snout_long": true, "teeth": true, "top": 1.02, "acc": 1.02, "turn": 0.99, "cls": "Echilibrat", "desc": "Greu de oprit"},
]

const CUPS := [
	{"name": "Cupa Fructului", "tracks": [0, 1, 2, 3]},
	{"name": "Cupa Aventurii", "tracks": [4, 6, 7, 8]},
	{"name": "Cupa Campionilor", "tracks": [5, 1, 8, 4]},
	{"name": "Cupa Legendelor", "tracks": [9, 10, 11, 6]},
	{"name": "Cupa Nopții", "tracks": [12, 13, 14, 5]},
	{"name": "Cupa Stelelor", "tracks": [15, 16, 17, 11]},
	{"name": "Cupa Lumilor", "tracks": [18, 19, 20, 6]},
]
const POINTS := [10, 8, 6, 5, 4, 3, 2, 1]
const DIFF_NAMES := ["Ușor", "Normal", "Greu"]
const AI_SKILL := [0.86, 0.94, 1.0]

var sel := {"char": 0, "track": 0, "diff": 1, "mode": "race", "cup": 0, "laps": 3}
var cup_state := {}
var data := {
	"best": {},          # track index -> best race time (time trial)
	"best_lap": {},      # track index -> best lap
	"ghost": {},         # track index -> PackedFloat32 as Array
	"cups": {},          # cup index -> best place
	"wins": 0,
	"settings": {"music": true, "sfx": true, "quality": 1, "auto_gas": true, "steer_mode": "tilt", "tilt_invert": false, "tilt_sens": 1, "vibrate": true},
}

var title_font: FontVariation

func _ready() -> void:
	load_data()
	title_font = FontVariation.new()
	title_font.base_font = load("res://assets/fonts/Baloo2.ttf")
	title_font.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): 800}

func save_data() -> void:
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(data))

func load_data() -> void:
	if not FileAccess.file_exists(SAVE_PATH):
		return
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(SAVE_PATH))
	if parsed is Dictionary:
		for k in parsed.keys():
			if data.has(k) and data[k] is Dictionary and parsed[k] is Dictionary:
				data[k].merge(parsed[k], true)
			else:
				data[k] = parsed[k]

## short haptic pulse on phones (respects the setting)
func vibrate(ms: int) -> void:
	if setting("vibrate") != false and OS.has_feature("mobile"):
		Input.vibrate_handheld(ms)

func setting(key: String):
	return data["settings"].get(key)

func set_setting(key: String, v) -> void:
	data["settings"][key] = v
	save_data()

static func col(h: String) -> Color:
	return Color.html(h)

static func fmt_time(s: float) -> String:
	if s <= 0.0:
		return "--:--.-"
	var m := int(s / 60.0)
	var sec := int(s) % 60
	var d := int(s * 10.0) % 10
	return "%d:%02d.%d" % [m, sec, d]
