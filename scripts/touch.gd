class_name TouchControls
extends Control
## Touch controls: steering by stick (left half) or by tilting the phone (accelerometer),
## plus Drift / Item / Brake buttons and a Gas button when auto-acceleration is off.

var steer := 0.0
var drift := false
var brake := false
var gas := false
var item_pressed := false
var turbo := false
var stick_id := -1
var stick_origin := Vector2.ZERO
var stick_pos := Vector2.ZERO
var held := {}  # touch index -> button name
var buttons := {}
var enabled := false
var tilt := false
var tilt_zero := 0.0
var tilt_raw := 0.0
var tilt_ok := false
var tilt_dx := 0.0
var u := 1.0

const SENS := [0.505, 0.358, 0.253]  # full lock at roughly 30°, 21°, 15° of tilt (5% gentler than 0.10)

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	enabled = DisplayServer.is_touchscreen_available() or OS.has_feature("mobile")
	visible = enabled
	tilt = Game.setting("steer_mode") == "tilt"
	get_viewport().size_changed.connect(_layout)
	_layout()
	calibrate()

func release_controls() -> void:
	held.clear()
	stick_id = -1
	drift = false
	brake = false
	gas = false
	turbo = false
	item_pressed = false
	steer = 0.0
	_layout()

func _accel() -> Vector3:
	var g := Input.get_gravity()
	if g.length() < 0.1:
		g = Input.get_accelerometer()
	return g

## Remember the current phone angle as "straight ahead".
func calibrate() -> void:
	var g := _accel()
	tilt_ok = g.length() > 0.1
	tilt_zero = g.x / max(0.001, g.length()) if tilt_ok else 0.0
	tilt_raw = tilt_zero

func _process(dt: float) -> void:
	if not tilt:
		return
	var g := _accel()
	if g.length() < 0.1:
		tilt_ok = false
		steer = 0.0
		return
	if not tilt_ok:
		tilt_ok = true
		calibrate()
	var x := g.x / g.length()
	# adaptive ("one euro") filter: smooths sensor noise while the phone is held still,
	# but follows a deliberate turn of the wrist with almost no lag
	var dx := (x - tilt_raw) / maxf(dt, 0.001)
	tilt_dx = lerp(tilt_dx, dx, _alpha(1.0, dt))
	var cutoff := 3.0 + 6.0 * absf(tilt_dx)
	tilt_raw = lerp(tilt_raw, x, _alpha(cutoff, dt))
	var d := tilt_raw - tilt_zero
	if Game.setting("tilt_invert"):
		d = -d
	var full: float = SENS[clamp(int(Game.setting("tilt_sens")), 0, 2)]
	var n: float = clamp(d / full, -1.0, 1.0)
	# linear response: the kart turns in proportion to the tilt
	steer = 0.0 if abs(n) < 0.05 else sign(n) * (abs(n) - 0.05) / 0.95
	queue_redraw()

func _alpha(cutoff: float, dt: float) -> float:
	var tau := 1.0 / (TAU * cutoff)
	return 1.0 / (1.0 + tau / maxf(dt, 0.001))

func _layout() -> void:
	var s := get_viewport_rect().size
	u = clamp(min(s.x, s.y) / 420.0, 0.8, 1.8)
	var m := 26.0 * u
	buttons = {
		"drift": {"c": Vector2(s.x - m - 56 * u, s.y - m - 56 * u), "r": 56 * u, "label": "DRIFT", "col": Color.html("38a84a")},
		"item": {"c": Vector2(s.x - m - 168 * u, s.y - m - 44 * u), "r": 44 * u, "label": "OBIECT", "col": Color.html("ff8a1f")},
		"brake": {"c": Vector2(s.x - m - 262 * u, s.y - m - 34 * u), "r": 34 * u, "label": "FRÂNĂ", "col": Color.html("6b7380")},
	}
	if not Game.setting("auto_gas"):
		buttons["gas"] = {"c": Vector2(s.x - m - 56 * u, s.y - m - 170 * u), "r": 46 * u, "label": "GAZ", "col": Color.html("2f7de0")}
	if tilt:
		# with tilt steering the left thumb is free: hold DRIFT with the right thumb, tap TURBO with the left
		buttons["turbo"] = {"c": Vector2(m + 66 * u, s.y - m - 66 * u), "r": 60 * u, "label": "TURBO", "col": Color.html("e5392b")}
	else:
		buttons["turbo"] = {"c": Vector2(s.x - m - 56 * u, s.y - m - (170 if Game.setting("auto_gas") else 280) * u), "r": 40 * u, "label": "TURBO", "col": Color.html("e5392b")}
	stick_origin = Vector2(m + 80 * u, s.y - m - 80 * u)
	stick_pos = stick_origin
	queue_redraw()

func _stick_radius() -> float:
	return 62.0 * u

func _input(e: InputEvent) -> void:
	if e is InputEventScreenTouch:
		if not enabled:
			enabled = true
			visible = true
			_layout()
		if e.pressed:
			var b := _hit(e.position)
			if b != "":
				held[e.index] = b
				_press(b, true)
			elif not tilt and e.position.x < get_viewport_rect().size.x * 0.5 and stick_id == -1 and e.position.y > get_viewport_rect().size.y * 0.3:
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
		"drift", "drift2":
			drift = on or _is_down("drift") or _is_down("drift2")
		"turbo": turbo = on
		"brake": brake = on
		"gas": gas = on
		"item":
			if on:
				item_pressed = true

func _is_down(b: String) -> bool:
	return held.values().has(b)

func _draw() -> void:
	if not enabled:
		return
	UiKit.fonts()
	if tilt:
		# small steering-wheel indicator showing the current tilt
		var c := Vector2(get_viewport_rect().size.x * 0.5, get_viewport_rect().size.y - 46 * u)
		var r := 30.0 * u
		draw_arc(c, r, 0, TAU, 40, Color(1, 1, 1, 0.55), 5.0 * u)
		var a := steer * 1.2
		for k in 3:
			var ang := a + PI * 0.5 + k * TAU / 3.0
			draw_line(c, c + Vector2(cos(ang), sin(ang)) * r, Color(1, 1, 1, 0.55), 4.0 * u)
		draw_circle(c + Vector2(sin(a), -cos(a)) * r, 5.0 * u, Color.html("ffcf3a"))
		if not tilt_ok:
			_text(c + Vector2(0, -r - 14 * u), "fără senzor de înclinare", 16.0 * u)
	else:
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
		_text(c + Vector2(0, b["r"] * 0.12), b["label"], b["r"] * 0.36)

func _text(c: Vector2, s: String, size: float) -> void:
	var fs := int(size)
	var w := UiKit.title_font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	draw_string_outline(UiKit.title_font, c + Vector2(-w / 2.0, fs * 0.35), s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 6, Color(0, 0, 0, 0.45))
	draw_string(UiKit.title_font, c + Vector2(-w / 2.0, fs * 0.35), s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE)
