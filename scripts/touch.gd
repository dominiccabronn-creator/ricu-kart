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
	dt = minf(dt, 0.05)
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
	var mag := 0.0 if absf(n) < 0.045 else (absf(n) - 0.045) / 0.955
	steer = signf(n) * pow(mag, 1.12)
	queue_redraw()

func _alpha(cutoff: float, dt: float) -> float:
	var tau := 1.0 / (TAU * cutoff)
	return 1.0 / (1.0 + tau / maxf(dt, 0.001))

func _layout() -> void:
	var s := get_viewport_rect().size
	u = clamp(min(s.x, s.y) / 420.0, 0.8, 1.8)
	var m := 26.0 * u
	buttons = {
		"drift": {"c": Vector2(s.x - m - 56 * u, s.y - m - 56 * u), "r": 56 * u, "label": "DRIFT", "col": Color.html("2fb64a")},
		"item": {"c": Vector2(s.x - m - 168 * u, s.y - m - 44 * u), "r": 44 * u, "label": "OBIECT", "col": Color.html("ff8a1f")},
		"brake": {"c": Vector2(s.x - m - 262 * u, s.y - m - 34 * u), "r": 34 * u, "label": "FRÂNĂ", "col": Color.html("5e6a7c")},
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

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		release_controls()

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
				_sync_held()
				if b == "item":
					item_pressed = true
			elif not tilt and e.position.x < get_viewport_rect().size.x * 0.5 and stick_id == -1 and e.position.y > get_viewport_rect().size.y * 0.3:
				stick_id = e.index
				stick_origin = e.position
				stick_pos = e.position
		else:
			if held.has(e.index):
				held.erase(e.index)
				_sync_held()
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
			var mag := 0.0 if absf(n) < 0.09 else (absf(n) - 0.09) / 0.91
			steer = signf(n) * pow(mag, 1.15)
			queue_redraw()
		elif held.has(e.index):
			var cur: String = held[e.index]
			# Release hysteresis (1.55x radius) so slight thumb wobble while drifting/tilting does not drop the button.
			if buttons.has(cur) and e.position.distance_to(buttons[cur]["c"]) < float(buttons[cur]["r"]) * 1.55:
				return
			var b := _hit(e.position)
			if b != cur:
				held.erase(e.index)
				if b != "":
					held[e.index] = b
				_sync_held()
				if b == "item":
					item_pressed = true
				queue_redraw()

func _hit(p: Vector2) -> String:
	for k in buttons:
		if p.distance_to(buttons[k]["c"]) < float(buttons[k]["r"]) * 1.2:
			return k
	return ""

## Recomputes all held button flags from the active touch dictionary (always called AFTER mutating `held`).
func _sync_held() -> void:
	drift = _is_down("drift") or _is_down("drift2")
	turbo = _is_down("turbo")
	brake = _is_down("brake")
	gas = _is_down("gas")

func _is_down(b: String) -> bool:
	return held.values().has(b)

func _draw() -> void:
	if not enabled:
		return
	UiKit.fonts()
	if tilt:
		var c := Vector2(get_viewport_rect().size.x * 0.5, get_viewport_rect().size.y - 46 * u)
		var r := 30.0 * u
		draw_circle(c, r + 4.0 * u, Color(0.03, 0.06, 0.12, 0.5))
		draw_arc(c, r, 0, TAU, 40, Color(1, 1, 1, 0.65), 5.0 * u, true)
		var a := steer * 1.2
		for k in 3:
			var ang := a + PI * 0.5 + k * TAU / 3.0
			draw_line(c, c + Vector2(cos(ang), sin(ang)) * r, Color(1, 1, 1, 0.6), 4.0 * u, true)
		draw_circle(c + Vector2(sin(a), -cos(a)) * r, 5.5 * u, Color.html("ffcf3a"))
		if not tilt_ok:
			_text(c + Vector2(0, -r - 14 * u), "FĂRĂ SENZOR DE ÎNCLINARE", 16.0 * u)
	else:
		var r := _stick_radius()
		draw_circle(stick_origin, r + 4.0 * u, Color(0.03, 0.06, 0.12, 0.36))
		draw_circle(stick_origin, r, Color(1, 1, 1, 0.1))
		draw_arc(stick_origin, r, 0, TAU, 48, Color(1.0, 0.85, 0.35, 0.5), 3.0 * u, true)
		for sgn in [-1.0, 1.0]:
			var tip := stick_origin + Vector2(sgn * r * 0.76, 0)
			var chev := PackedVector2Array([tip, tip + Vector2(-sgn * 10 * u, -8 * u), tip + Vector2(-sgn * 10 * u, 8 * u)])
			draw_colored_polygon(chev, Color(1, 1, 1, 0.42 if signf(steer) != sgn else 0.9))
		draw_circle(stick_pos + Vector2(0, 3 * u), r * 0.44, Color(0, 0, 0, 0.32))
		draw_circle(stick_pos, r * 0.44, Color(0.95, 0.97, 1.0, 0.88))
		draw_arc(stick_pos, r * 0.44, 0, TAU, 32, Color.html("ffcf3a"), 2.5 * u, true)
		draw_circle(stick_pos - Vector2(r * 0.1, r * 0.12), r * 0.14, Color(1, 1, 1, 0.55))
	for k in buttons:
		var b: Dictionary = buttons[k]
		var down := _is_down(k)
		var rad: float = b["r"]
		var base_c: Color = b["col"]
		var c: Vector2 = b["c"] + (Vector2(0, 3.5 * u) if down else Vector2.ZERO)
		if down:
			draw_circle(c, rad + 9.0 * u, Color(base_c.r, base_c.g, base_c.b, 0.32))
		draw_circle(b["c"] + Vector2(0, 6.5 * u), rad + 2.0 * u, Color(0, 0, 0, 0.42))
		draw_circle(b["c"] + Vector2(0, 3.5 * u), rad, base_c.darkened(0.42))
		var face := base_c.lightened(0.18) if down else base_c
		draw_circle(c, rad, face)
		draw_arc(c, rad * 0.84, PI * 1.08, PI * 1.92, 24, Color(1, 1, 1, 0.32), 4.0 * u, true)
		draw_arc(c, rad, 0, TAU, 40, Color.html("ffe066") if down else Color(1, 1, 1, 0.55), 3.0 * u, true)
		_text(c + Vector2(0, rad * 0.1), b["label"], rad * 0.35)

func _text(c: Vector2, s: String, size: float) -> void:
	var ut := UiKit.up(s)
	var fs := int(size)
	var w := UiKit.title_font.get_string_size(ut, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	draw_string_outline(UiKit.title_font, c + Vector2(-w / 2.0, fs * 0.35), ut, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 6, Color(0, 0, 0, 0.55))
	draw_string(UiKit.title_font, c + Vector2(-w / 2.0, fs * 0.35), ut, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE)
