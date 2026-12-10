class_name TouchControls
extends Control
## Multi-touch steering stick (left half) and Drift / Item / Brake buttons (right).

var steer := 0.0
var drift := false
var brake := false
var gas := false
var item_pressed := false
var stick_id := -1
var stick_origin := Vector2.ZERO
var stick_pos := Vector2.ZERO
var held := {}  # touch index -> button name
var buttons := {}
var enabled := false

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	enabled = DisplayServer.is_touchscreen_available() or OS.has_feature("mobile")
	visible = enabled
	get_viewport().size_changed.connect(_layout)
	_layout()

func _layout() -> void:
	var s := get_viewport_rect().size
	var u: float = clamp(min(s.x, s.y) / 420.0, 0.8, 1.8)
	var m := 26.0 * u
	buttons = {
		"drift": {"c": Vector2(s.x - m - 56 * u, s.y - m - 56 * u), "r": 56 * u, "label": "DRIFT", "col": Color.html("38a84a")},
		"item": {"c": Vector2(s.x - m - 168 * u, s.y - m - 44 * u), "r": 44 * u, "label": "OBIECT", "col": Color.html("ff8a1f")},
		"brake": {"c": Vector2(s.x - m - 262 * u, s.y - m - 34 * u), "r": 34 * u, "label": "FRÂNĂ", "col": Color.html("6b7380")},
	}
	stick_origin = Vector2(m + 80 * u, s.y - m - 80 * u)
	stick_pos = stick_origin
	queue_redraw()

func _stick_radius() -> float:
	return 62.0 * clamp(min(get_viewport_rect().size.x, get_viewport_rect().size.y) / 420.0, 0.8, 1.8)

func _input(e: InputEvent) -> void:
	if not is_visible_in_tree() and not (e is InputEventScreenTouch):
		return
	if e is InputEventScreenTouch:
		if not enabled:
			enabled = true
			visible = true
		if e.pressed:
			var b := _hit(e.position)
			if b != "":
				held[e.index] = b
				_press(b, true)
			elif e.position.x < get_viewport_rect().size.x * 0.5 and stick_id == -1 and e.position.y > get_viewport_rect().size.y * 0.3:
				stick_id = e.index
				stick_origin = e.position
				stick_pos = e.position
		else:
			if held.has(e.index):
				_press(held[e.index], false)
				held.erase(e.index)
			if e.index == stick_id:
				stick_id = -1
				steer = 0.0
				_layout()
		queue_redraw()
	elif e is InputEventScreenDrag:
		if e.index == stick_id:
			var d: Vector2 = e.position - stick_origin
			var r := _stick_radius()
			if d.length() > r:
				d = d.normalized() * r
			stick_pos = stick_origin + d
			var n: float = d.x / r
			steer = 0.0 if abs(n) < 0.12 else sign(n) * (abs(n) - 0.12) / 0.88
			queue_redraw()
		elif held.has(e.index):
			var b := _hit(e.position)
			if b != held[e.index]:
				_press(held[e.index], false)
				held.erase(e.index)
				if b != "":
					held[e.index] = b
					_press(b, true)
				queue_redraw()

func _hit(p: Vector2) -> String:
	for k in buttons:
		if p.distance_to(buttons[k]["c"]) < buttons[k]["r"] * 1.15:
			return k
	return ""

func _press(b: String, on: bool) -> void:
	match b:
		"drift": drift = on
		"brake": brake = on
		"item":
			if on:
				item_pressed = true

func _is_down(b: String) -> bool:
	return held.values().has(b)

func _draw() -> void:
	if not enabled:
		return
	UiKit.fonts()
	var r := _stick_radius()
	draw_circle(stick_origin, r, Color(1, 1, 1, 0.12))
	draw_arc(stick_origin, r, 0, TAU, 48, Color(1, 1, 1, 0.4), 3.0)
	draw_circle(stick_pos, r * 0.45, Color(1, 1, 1, 0.8))
	for k in buttons:
		var b: Dictionary = buttons[k]
		var down := _is_down(k)
		var c: Vector2 = b["c"] + (Vector2(0, 4) if down else Vector2.ZERO)
		draw_circle(b["c"] + Vector2(0, 6), b["r"], Color(0, 0, 0, 0.35))
		draw_circle(c, b["r"], (b["col"] as Color).lightened(0.15) if down else b["col"])
		draw_arc(c, b["r"], 0, TAU, 40, Color(0, 0, 0, 0.3), 4.0)
		var fs := int(b["r"] * 0.36)
		var w := UiKit.title_font.get_string_size(b["label"], HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		draw_string_outline(UiKit.title_font, c + Vector2(-w / 2.0, fs * 0.35), b["label"], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 6, Color(0, 0, 0, 0.45))
		draw_string(UiKit.title_font, c + Vector2(-w / 2.0, fs * 0.35), b["label"], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE)
