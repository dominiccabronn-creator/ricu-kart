extends Node
## Global state: characters, selections, save data, cup progress.

const SAVE_PATH := "user://ricu_kart_save.json"

const CHARS := [
	{"name": "Ricu", "head": "8d8f9c", "kart": "e5392b", "ears": "pointy", "mask": "30323b", "snout": "ece6d6", "top": 1.0, "acc": 1.0, "turn": 1.0, "desc": "Echilibrat"},
	{"name": "Vulpița", "head": "f07a2a", "kart": "2f7de0", "ears": "pointy", "snout": "ffffff", "ear_in": "2a1a10", "top": 0.98, "acc": 1.0, "turn": 1.12, "desc": "Viraje strânse"},
	{"name": "Broscu", "head": "5cc23d", "kart": "ffc21a", "ears": "frog", "snout": "9be07a", "top": 0.97, "acc": 1.18, "turn": 1.02, "desc": "Accelerație"},
	{"name": "Ursu", "head": "8a5a33", "kart": "2f9e44", "ears": "round", "snout": "d9b38c", "top": 1.04, "acc": 0.9, "turn": 0.94, "desc": "Viteză maximă"},
	{"name": "Pingo", "head": "262b38", "kart": "8e44c4", "ears": "none", "snout": "ffffff", "beak": "ffa020", "top": 0.99, "acc": 1.05, "turn": 1.08, "desc": "Agil"},
	{"name": "Pisi", "head": "f4efe6", "kart": "ff6fa8", "ears": "pointy", "snout": "ffffff", "ear_in": "ffa3c4", "top": 1.01, "acc": 1.08, "turn": 0.98, "desc": "Pornire rapidă"},
]

const CUPS := [
	{"name": "Cupa Fructului", "tracks": [0, 1, 2, 3]},
	{"name": "Cupa Aventurii", "tracks": [4, 6, 7, 8]},
	{"name": "Cupa Campionilor", "tracks": [5, 1, 8, 4]},
	{"name": "Cupa Legendelor", "tracks": [9, 10, 11, 6]},
]
const POINTS := [10, 8, 6, 4, 2, 1]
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
	"settings": {"music": true, "sfx": true, "quality": 1, "auto_gas": true, "steer_mode": "tilt", "tilt_invert": false, "tilt_sens": 1},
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
