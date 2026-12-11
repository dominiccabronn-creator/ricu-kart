class_name Hud
extends CanvasLayer
## In-race HUD: position, lap, timer, item slot with roulette, fruit, minimap, messages.

var race
var root: Control
var pos_l: Label
var pos_of: Label
var lap_l: Label
var time_l: Label
var fruit_l: Label
var big_l: Label
var toast_l: Label
var wrong_l: Label
var item_box: Control
var map: Control
var pause_b: Button
var big_tw: Tween
var toast_tw: Tween
var map_pts := PackedVector2Array()
var map_scale := 1.0
var map_off := Vector2.ZERO
var roll_i := 0
var boost_bar: ProgressBar
var speed_fx: ColorRect
var speed_amt := 0.0
var gauge: Control
var gauge_a := 0.0
var pop_l: Label
var pop_tw: Tween
var tint_r: ColorRect
var tint_tw: Tween
var splat_r: ColorRect
var splat_tw: Tween
var item_name_l: Label

const SPLAT_SHADER := """
shader_type canvas_item;
uniform float amount = 0.0;
float h(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
void fragment() {
	vec2 p = UV * vec2(5.0, 3.0);
	vec2 i = floor(p);
	float d = 9.0;
	vec2 hl = vec2(0.0);
	// search two cells around so big blobs are never clipped at cell borders
	for (int y = -2; y <= 2; y++) for (int x = -2; x <= 2; x++) {
		vec2 c = i + vec2(float(x), float(y));
		vec2 o = vec2(h(c), h(c + 7.3));
		vec2 dv = p - c - o;
		float r = 0.35 + 0.3 * h(c + 3.1);
		// wobbly edge
		float wob = 0.06 * sin(atan(dv.y, dv.x) * 7.0 + h(c) * 20.0);
		float dd = length(dv) - r - wob;
		if (dd < d) { d = dd; hl = dv / r; }
	}
	float a = smoothstep(0.06, -0.04, d) * amount;
	// thicker, darker rim and a glossy highlight make it read as a wet splat
	vec3 col = mix(vec3(0.2, 0.62, 0.16), vec3(0.32, 0.85, 0.26), smoothstep(-0.05, -0.35, d));
	col += vec3(0.6) * smoothstep(0.35, 0.0, length(hl - vec2(-0.35, -0.4))) * step(d, 0.0);
	COLOR = vec4(col, a * 0.94);
}
"""

const SPEED_SHADER := """
shader_type canvas_item;
uniform float amount = 0.0;
uniform sampler2D noise : repeat_enable, filter_linear;
void fragment() {
	vec2 p = UV - 0.5;
	p.x *= SCREEN_PIXEL_SIZE.y / SCREEN_PIXEL_SIZE.x;
	float a = atan(p.y, p.x) / 6.28318 + 0.5;
	float r = length(p);
	float n = texture(noise, vec2(a * 9.0, 0.37)).r;
	float lane = fract(a * 180.0 + n * 3.0);
	float streak = 1.0 - smoothstep(0.0, 0.18, abs(lane - 0.5));
	float run = texture(noise, vec2(a * 23.0, r * 1.4 - TIME * 3.2)).r;
	float l = streak * smoothstep(0.55, 0.75, run) * smoothstep(0.3, 0.75, r);
	COLOR = vec4(1.0, 0.98, 0.94, l * amount * 0.5);
}
"""

func build() -> void:
	root = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	move_child(root, 0)
	speed_fx = ColorRect.new()
	speed_fx.set_anchors_preset(Control.PRESET_FULL_RECT)
	speed_fx.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sm := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = SPEED_SHADER
	sm.shader = sh
	var nt := NoiseTexture2D.new()
	nt.width = 256
	nt.height = 256
	nt.seamless = true
	var fn := FastNoiseLite.new()
	fn.frequency = 0.04
	nt.noise = fn
	sm.set_shader_parameter("noise", nt)
	speed_fx.material = sm
	root.add_child(speed_fx)
	var tl := VBoxContainer.new()
	tl.position = Vector2(24, 14)
	tl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(tl)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tl.add_child(row)
	pos_l = UiKit.label("1", 86, Color.html("ffcf3a"), 14)
	row.add_child(pos_l)
	pos_of = UiKit.label("/%d" % race.karts.size(), 40, Color.WHITE, 10)
	pos_of.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	pos_of.size_flags_vertical = Control.SIZE_SHRINK_END
	row.add_child(pos_of)
	if race.mode == "trial":
		pos_l.visible = false
		pos_of.visible = false
	lap_l = UiKit.label("TUR 1/3", 32, Color.WHITE, 9)
	tl.add_child(lap_l)
	map = Control.new()
	map.custom_minimum_size = Vector2(170, 170)
	map.mouse_filter = Control.MOUSE_FILTER_IGNORE
	map.draw.connect(_draw_map)
	tl.add_child(map)
	_prep_map()
	time_l = UiKit.label("0:00.0", 38, Color.WHITE, 9)
	time_l.set_anchors_preset(Control.PRESET_CENTER_TOP)
	time_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	time_l.offset_left = -120
	time_l.offset_top = 12
	time_l.size = Vector2(240, 50)
	root.add_child(time_l)
	var tr := HBoxContainer.new()
	tr.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	tr.offset_left = -330
	tr.offset_top = 14
	tr.size = Vector2(306, 100)
	tr.alignment = BoxContainer.ALIGNMENT_END
	tr.add_theme_constant_override("separation", 14)
	root.add_child(tr)
	var fv := VBoxContainer.new()
	fv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tr.add_child(fv)
	pause_b = UiKit.button("Meniu", Color.html("26404f"), 26, 116)
	pause_b.custom_minimum_size = Vector2(116, 56)
	pause_b.pressed.connect(func(): race.pause_requested.emit())
	fv.add_child(pause_b)
	fruit_l = UiKit.label("0", 40, Color.WHITE, 10)
	fruit_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	fv.add_child(fruit_l)
	item_box = Control.new()
	item_box.custom_minimum_size = Vector2(110, 110)
	item_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	item_box.draw.connect(_draw_item)
	tr.add_child(item_box)
	big_l = UiKit.label("", 120, Color.html("ffcf3a"), 18)
	big_l.set_anchors_preset(Control.PRESET_CENTER)
	big_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	big_l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	big_l.offset_left = -450
	big_l.offset_top = -190
	big_l.size = Vector2(900, 200)
	big_l.pivot_offset = Vector2(450, 100)
	big_l.modulate.a = 0.0
	root.add_child(big_l)
	toast_l = UiKit.label("", 42, Color.WHITE, 10)
	toast_l.set_anchors_preset(Control.PRESET_CENTER_TOP)
	toast_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	toast_l.offset_left = -450
	toast_l.offset_top = 150
	toast_l.size = Vector2(900, 60)
	toast_l.modulate.a = 0.0
	root.add_child(toast_l)
	wrong_l = UiKit.label("DIRECȚIE GREȘITĂ!", 56, Color.html("ff5a3a"), 12)
	wrong_l.set_anchors_preset(Control.PRESET_CENTER)
	wrong_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	wrong_l.offset_left = -450
	wrong_l.offset_top = -40
	wrong_l.size = Vector2(900, 80)
	wrong_l.visible = false
	root.add_child(wrong_l)
	pop_l = UiKit.label("", 54, Color.html("ffcf3a"), 14)
	pop_l.set_anchors_preset(Control.PRESET_CENTER)
	pop_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pop_l.offset_left = -350
	pop_l.offset_top = -80
	pop_l.size = Vector2(700, 80)
	pop_l.pivot_offset = Vector2(350, 40)
	pop_l.modulate.a = 0.0
	root.add_child(pop_l)
	item_name_l = UiKit.label("", 22, Color.WHITE, 7)
	item_name_l.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	item_name_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	item_name_l.offset_left = -330
	item_name_l.offset_top = 124
	item_name_l.size = Vector2(306, 30)
	root.add_child(item_name_l)
	gauge = Control.new()
	gauge.set_anchors_preset(Control.PRESET_FULL_RECT)
	gauge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gauge.draw.connect(_draw_gauge)
	root.add_child(gauge)
	tint_r = ColorRect.new()
	tint_r.set_anchors_preset(Control.PRESET_FULL_RECT)
	tint_r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tint_r.color = Color(0, 0, 0, 0)
	root.add_child(tint_r)
	splat_r = ColorRect.new()
	splat_r.set_anchors_preset(Control.PRESET_FULL_RECT)
	splat_r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var spm := ShaderMaterial.new()
	var sps := Shader.new()
	sps.code = SPLAT_SHADER
	spm.shader = sps
	splat_r.material = spm
	splat_r.visible = false
	root.add_child(splat_r)

## turbo gauge (fills while power sliding), speed and reserve bar, bottom centre
func _draw_gauge() -> void:
	var p: Kart = race.player
	var vs := gauge.get_viewport_rect().size
	var u: float = clamp(min(vs.x, vs.y) / 420.0, 0.8, 1.8)
	var w := 150.0 * u
	var hgt := 15.0 * u
	var c := Vector2(vs.x * 0.5, 34.0 + 46.0 * u)
	var fire_cols := [Color.WHITE, Color.html("ff5a2a"), Color.html("ffae2a"), Color.html("6fd8ff")]
	# speed
	var kmh := int(abs(p.s) * 3.9)
	var fc: Color = fire_cols[clamp(p.fire_lvl, 0, 3)] if p.boost > 0.0 else Color.WHITE
	_txt(gauge, c + Vector2(-w * 0.5 - 52 * u, 6 * u), "%d" % kmh, int(30 * u), fc)
	_txt(gauge, c + Vector2(-w * 0.5 - 52 * u, 24 * u), "km/h", int(13 * u), Color(1, 1, 1, 0.8))
	# reserve bar
	var rr := Rect2(c + Vector2(-w * 0.5, hgt * 0.5 + 8 * u), Vector2(w, 6 * u))
	gauge.draw_rect(rr, Color(0, 0, 0, 0.45))
	gauge.draw_rect(Rect2(rr.position, Vector2(w * clamp(p.reserve / 6.0, 0.0, 1.0), rr.size.y)), Color.html("ffae2a"))
	# slide gauge
	gauge_a = lerp(gauge_a, 1.0 if p.dr != 0 else 0.0, 0.25)
	if gauge_a < 0.03:
		return
	var a := gauge_a
	var r := Rect2(c - Vector2(w * 0.5, hgt * 0.5), Vector2(w, hgt))
	gauge.draw_rect(r.grow(3 * u), Color(0, 0, 0, 0.55 * a))
	gauge.draw_rect(Rect2(r.position + Vector2(w * Kart.WIN_LO, 0), Vector2(w * (Kart.WIN_PERF - Kart.WIN_LO), hgt)), Color(1.0, 0.8, 0.2, 0.35 * a))
	gauge.draw_rect(Rect2(r.position + Vector2(w * Kart.WIN_PERF, 0), Vector2(w * (1.0 - Kart.WIN_PERF), hgt)), Color(1.0, 0.3, 0.15, 0.45 * a))
	var fill := Color.WHITE.lerp(Color.html("ff8a1f"), p.meter)
	if p.backfire > 0.0:
		fill = Color(0.3, 0.3, 0.3)
	elif p.meter >= Kart.WIN_PERF:
		fill = Color.html("ff3a1a") if int(Time.get_ticks_msec() / 60) % 2 == 0 else Color.html("ffe03a")
	gauge.draw_rect(Rect2(r.position, Vector2(w * p.meter, hgt)), Color(fill, a))
	gauge.draw_rect(r, Color(1, 1, 1, 0.8 * a), false, 2.0 * u)
	for k in 3:
		var pc := c + Vector2(w * 0.5 + (16 + k * 16) * u, 0)
		gauge.draw_circle(pc, 6 * u, Color(0, 0, 0, 0.5 * a))
		if k < p.slide_n:
			gauge.draw_circle(pc, 5 * u, Color(fire_cols[min(3, 1 + k)], a))

func _txt(ci: CanvasItem, c: Vector2, t: String, fs: int, col: Color) -> void:
	var f: Font = Game.title_font
	var w := f.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	ci.draw_string_outline(f, c - Vector2(w * 0.5, 0), t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, max(4, fs / 5), Color(0, 0, 0, 0.6))
	ci.draw_string(f, c - Vector2(w * 0.5, 0), t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)

func pop(text: String, col: Color, dur := 0.9) -> void:
	pop_l.text = text
	pop_l.label_settings.font_color = col
	if pop_tw:
		pop_tw.kill()
	pop_l.scale = Vector2(0.4, 0.4)
	pop_l.modulate.a = 1.0
	pop_l.offset_top = -80
	pop_tw = create_tween()
	pop_tw.tween_property(pop_l, "scale", Vector2.ONE, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	pop_tw.tween_interval(dur * 0.5)
	pop_tw.set_parallel(true)
	pop_tw.tween_property(pop_l, "modulate:a", 0.0, dur * 0.5)
	pop_tw.tween_property(pop_l, "offset_top", -120.0, dur * 0.5)

func hint(text: String, dur := 6.0) -> void:
	var l := UiKit.label(text, 26, Color.WHITE, 8)
	l.set_anchors_preset(Control.PRESET_CENTER_TOP)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.offset_left = -380
	l.offset_top = 190
	l.size = Vector2(760, 80)
	root.add_child(l)
	var tw := create_tween()
	tw.tween_interval(dur)
	tw.tween_property(l, "modulate:a", 0.0, 0.5)
	tw.tween_callback(l.queue_free)

func tint(col: Color, dur: float) -> void:
	if tint_tw:
		tint_tw.kill()
	tint_r.color = col
	tint_tw = create_tween()
	tint_tw.tween_interval(max(0.0, dur - 0.6))
	tint_tw.tween_property(tint_r, "color:a", 0.0, 0.6)

func splat(dur: float) -> void:
	if splat_tw:
		splat_tw.kill()
	splat_r.visible = true
	splat_r.material.set_shader_parameter("amount", 1.0)
	splat_tw = create_tween()
	splat_tw.tween_interval(dur * 0.5)
	splat_tw.tween_method(func(v): splat_r.material.set_shader_parameter("amount", v), 1.0, 0.0, dur * 0.5)
	splat_tw.tween_callback(func(): splat_r.visible = false)

func _prep_map() -> void:
	var tr: Track = race.track
	var mn := Vector2(1e9, 1e9)
	var mx := Vector2(-1e9, -1e9)
	for i in range(0, tr.N, 4):
		var p := Vector2(tr.px[i], tr.pz[i])
		mn = mn.min(p)
		mx = mx.max(p)
		map_pts.append(p)
	map_pts.append(map_pts[0])
	map_scale = 150.0 / max(mx.x - mn.x, mx.y - mn.y)
	map_off = (mn + mx) * 0.5

func _mp(x: float, z: float) -> Vector2:
	return Vector2(85, 85) + (Vector2(x, z) - map_off) * map_scale

func _draw_map() -> void:
	var pts := PackedVector2Array()
	for p in map_pts:
		pts.append(_mp(p.x, p.y))
	map.draw_polyline(pts, Color(0, 0, 0, 0.45), 14.0, true)
	map.draw_polyline(pts, Color.html("f6e2b8"), 7.0, true)
	var tr: Track = race.track
	var s := _mp(tr.px[0], tr.pz[0])
	map.draw_rect(Rect2(s - Vector2(6, 2), Vector2(12, 4)), Color.WHITE)
	var list: Array = race.ranked.duplicate()
	list.reverse()
	if race.ghost_kart:
		map.draw_circle(_mp(race.ghost_kart.px, race.ghost_kart.pz), 6.0, Color(0.5, 0.9, 1.0, 0.8))
	for k in list:
		var c := Color.html(k.ch["kart"])
		var p := _mp(k.px, k.pz)
		if k.is_player:
			map.draw_circle(p, 9.0, Color.WHITE)
			map.draw_circle(p, 6.5, c)
		else:
			map.draw_circle(p, 6.0, Color(0.1, 0.1, 0.1))
			map.draw_circle(p, 4.5, c)

func _draw_item() -> void:
	var c := Vector2(55, 55)
	var p: Kart = race.player
	var rolling := p.roll > 0.0
	item_box.draw_rect(Rect2(Vector2(4, 4), Vector2(102, 102)), Color(0.08, 0.18, 0.28, 0.7))
	item_box.draw_rect(Rect2(Vector2(4, 4), Vector2(102, 102)), Color.html("ffcf3a") if rolling else Color(1, 1, 1, 0.85), false, 5.0)
	var it := p.item
	if rolling:
		it = Race.ITEMS[roll_i % Race.ITEMS.size()]
	if it != "":
		UiKit.draw_item(item_box, it, c, 38.0)
	if p.fruit >= 10 and not rolling and p.item != "":
		item_box.draw_rect(Rect2(Vector2(4, 4), Vector2(102, 102)), Color.html("ff8a1f"), false, 3.0)
		item_box.draw_rect(Rect2(Vector2(10, 10), Vector2(90, 90)), Color(1.0, 0.55, 0.1, 0.25 + 0.2 * sin(Time.get_ticks_msec() * 0.01)), false, 4.0)

func refresh() -> void:
	var p: Kart = race.player
	pos_l.text = str(p.rank)
	lap_l.text = "TUR %d/%d" % [clamp(p.lap + 1, 1, race.laps), race.laps]
	time_l.text = Game.fmt_time(p.time if p.fin else race.race_t)
	fruit_l.text = "FRUCTE %d" % p.fruit
	fruit_l.label_settings.font_color = Color.html("ffcf3a") if p.fruit >= 10 else Color.WHITE
	if p.roll > 0.0:
		roll_i += 1
	speed_amt = lerp(speed_amt, (0.6 + 0.2 * p.fire_lvl) if p.boost > 0.0 else 0.0, 0.12)
	item_name_l.text = "" if (p.item == "" or p.roll > 0.0) else (Race.ITEM_NAMES.get(p.item, "") + (" SUPER" if p.fruit >= 10 else ""))
	gauge.queue_redraw()
	speed_fx.material.set_shader_parameter("amount", speed_amt)
	speed_fx.visible = speed_amt > 0.02
	item_box.queue_redraw()
	map.queue_redraw()

func big(text: String, dur := 0.8) -> void:
	big_l.text = text
	if big_tw:
		big_tw.kill()
	big_l.scale = Vector2(0.5, 0.5)
	big_l.modulate.a = 1.0
	big_tw = create_tween()
	big_tw.tween_property(big_l, "scale", Vector2.ONE, 0.2).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	big_tw.tween_interval(dur)
	big_tw.tween_property(big_l, "modulate:a", 0.0, 0.25)

func toast(text: String) -> void:
	toast_l.text = text
	if toast_tw:
		toast_tw.kill()
	toast_l.modulate.a = 1.0
	toast_tw = create_tween()
	toast_tw.tween_interval(1.4)
	toast_tw.tween_property(toast_l, "modulate:a", 0.0, 0.3)

func set_wrong(on: bool) -> void:
	wrong_l.visible = on
