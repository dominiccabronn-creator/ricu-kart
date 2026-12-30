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
var map_draw_pts := PackedVector2Array()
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
var wumpa_icon: Control
var _last_rank := 0
var _rank_tw: Tween
var _last_lap := -99
var _lap_tw: Tween
var map_pad_pts := PackedVector2Array()

const FIRE_COLS := [Color.WHITE, Color(1.0, 0.29, 0.125), Color(1.0, 0.682, 0.165), Color(0.227, 0.847, 1.0)]
const RANK_COLS := [Color(1.0, 0.812, 0.227), Color(0.886, 0.925, 0.98), Color(0.941, 0.565, 0.282)]

## translucent, high-contrast HUD backing pill: deep navy glass, gold rim, inner top highlight, soft drop shadow
static func _hud_pill(px := 14, py := 6, sk := 0.06) -> PanelContainer:
	var pc := PanelContainer.new()
	pc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.025, 0.055, 0.12, 0.78)
	sb.skew = Vector2(sk, 0.0)
	sb.set_corner_radius_all(14)
	sb.set_border_width_all(2)
	sb.border_width_top = 1
	sb.border_width_bottom = 4
	sb.border_color = Color(1.0, 0.84, 0.32, 0.82)
	sb.border_blend = false
	sb.shadow_color = Color(0, 0, 0.03, 0.45)
	sb.shadow_size = 6
	sb.shadow_offset = Vector2(0, 3)
	sb.anti_aliasing = true
	sb.content_margin_left = px
	sb.content_margin_right = px
	sb.content_margin_top = py
	sb.content_margin_bottom = py
	pc.add_theme_stylebox_override("panel", sb)
	return pc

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

# speed lines + focus vignette live in VisualFx.SCREEN_FX_SHADER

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
	sh.code = VisualFx.SCREEN_FX_SHADER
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
	tl.position = Vector2(20, 12)
	tl.add_theme_constant_override("separation", 8)
	tl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(tl)
	var info_pill := _hud_pill(14, 4, 0.07)
	tl.add_child(info_pill)
	var info_v := VBoxContainer.new()
	info_v.add_theme_constant_override("separation", -4)
	info_v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info_pill.add_child(info_v)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info_v.add_child(row)
	pos_l = UiKit.label("1", 78, Color.html("ffcf3a"), 14)
	row.add_child(pos_l)
	pos_of = UiKit.label("/%d" % race.karts.size(), 36, Color.WHITE, 10)
	pos_of.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	pos_of.size_flags_vertical = Control.SIZE_SHRINK_END
	row.add_child(pos_of)
	if race.mode == "trial":
		pos_l.visible = false
		pos_of.visible = false
	lap_l = UiKit.label("TUR 1/3", 30, Color.WHITE, 9)
	info_v.add_child(lap_l)
	map = Control.new()
	map.custom_minimum_size = Vector2(170, 170)
	map.mouse_filter = Control.MOUSE_FILTER_IGNORE
	map.draw.connect(_draw_map)
	tl.add_child(map)
	_prep_map()
	var time_pill := _hud_pill(18, 4, 0.06)
	time_pill.set_anchors_preset(Control.PRESET_CENTER_TOP)
	time_pill.offset_left = -96
	time_pill.offset_right = 96
	time_pill.offset_top = 10
	time_pill.offset_bottom = 62
	root.add_child(time_pill)
	time_l = UiKit.label("0:00.0", 36, Color.WHITE, 9)
	time_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	time_pill.add_child(time_l)
	var tr := HBoxContainer.new()
	tr.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	tr.offset_left = -336
	tr.offset_top = 12
	tr.size = Vector2(314, 112)
	tr.alignment = BoxContainer.ALIGNMENT_END
	tr.add_theme_constant_override("separation", 14)
	root.add_child(tr)
	var fv := VBoxContainer.new()
	fv.add_theme_constant_override("separation", 6)
	fv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tr.add_child(fv)
	pause_b = UiKit.button("MENIU", Color.html("26404f"), 26, 128)
	pause_b.custom_minimum_size = Vector2(128, 54)
	pause_b.pressed.connect(func(): race.pause_requested.emit())
	fv.add_child(pause_b)
	var fpill := _hud_pill(10, 2, 0.06)
	fv.add_child(fpill)
	var frow := HBoxContainer.new()
	frow.alignment = BoxContainer.ALIGNMENT_END
	frow.add_theme_constant_override("separation", 6)
	frow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fpill.add_child(frow)
	wumpa_icon = Control.new()
	wumpa_icon.custom_minimum_size = Vector2(34, 34)
	wumpa_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wumpa_icon.draw.connect(func():
		if race and race.player and race.player.fruit >= 10:
			wumpa_icon.draw_circle(Vector2(17, 18), 16.0, Color(1.0, 0.72, 0.12, 0.35 + 0.25 * sin(Time.get_ticks_msec() * 0.01)))
		UiKit.draw_wumpa(wumpa_icon, Vector2(17, 19), 12.5))
	frow.add_child(wumpa_icon)
	fruit_l = UiKit.label("0", 34, Color.WHITE, 10)
	fruit_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	frow.add_child(fruit_l)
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
	item_name_l.offset_left = -336
	item_name_l.offset_top = 128
	item_name_l.size = Vector2(314, 30)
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
	apply_quality()

## quality-dependent screen post-FX: subtle edge focus vignette (off on Low to save fill-rate)
func apply_quality() -> void:
	if speed_fx and speed_fx.material:
		speed_fx.material.set_shader_parameter("vignette", VisualFx.vignette_strength(int(Game.setting("quality"))))

## turbo gauge (CNK curved nitro tachometer), angled speedometer, reserve bar and countdown lights
func _draw_gauge() -> void:
	var p: Kart = race.player
	var vs := gauge.get_viewport_rect().size
	var u: float = clamp(min(vs.x, vs.y) / 420.0, 0.8, 1.8)
	# podium emblem: a gold / silver / bronze star tucked beside the rank number while in the top 3
	if pos_l.visible and p.rank >= 1 and p.rank <= 3:
		var pr := pos_l.get_global_rect()
		var rc: Color = RANK_COLS[p.rank - 1]
		var pulse := 1.0 + 0.08 * sin(Time.get_ticks_msec() * 0.006)
		_star(gauge, pr.position + Vector2(pr.size.x + 2.0, 16.0), 11.0 * pulse, rc)
	var w := 150.0 * u
	var hgt := 15.0 * u
	var c := Vector2(vs.x * 0.5, 42.0 + 46.0 * u)
	# CNK starting lights during countdown (and brief green flash on GO)
	var light_a := 1.0 if race.state == "count" else (clampf(1.0 - (race.race_t - 0.35) / 0.5, 0.0, 1.0) if race.state != "podium" and race.race_t < 0.85 else 0.0)
	if light_a > 0.02:
		var lc := Vector2(vs.x * 0.5, 96.0 + 34.0 * u)
		var lr := Rect2(lc - Vector2(77 * u, 20 * u), Vector2(154 * u, 40 * u))
		gauge.draw_rect(lr, Color(0.04, 0.06, 0.11, 0.86 * light_a))
		gauge.draw_rect(lr, Color(1.0, 0.82, 0.25, 0.85 * light_a), false, 2.5 * u)
		var go_on: bool = race.state != "count"
		for lk in 4:
			var lp := lc + Vector2((-48.0 + lk * 32.0) * u, 0)
			gauge.draw_circle(lp, 13 * u, Color(0.12, 0.14, 0.18, light_a))
			var on := false
			var lcol := Color.html("ff3a2a")
			if go_on:
				on = lk == 3
				lcol = Color.html("3aff5a")
			elif lk == 0 and race.count_t <= 3.0:
				on = true
			elif lk == 1 and race.count_t <= 2.0:
				on = true
				lcol = Color.html("ff9a1a")
			elif lk == 2 and race.count_t <= 1.0:
				on = true
				lcol = Color.html("ffe03a")
			if on:
				gauge.draw_circle(lp, 16 * u, Color(lcol.r, lcol.g, lcol.b, 0.32 * light_a))
				gauge.draw_circle(lp, 10.5 * u, Color(lcol.r, lcol.g, lcol.b, light_a))
				gauge.draw_circle(lp - Vector2(3 * u, 3 * u), 3.2 * u, Color(1, 1, 1, 0.75 * light_a))
			else:
				gauge.draw_circle(lp, 9.5 * u, Color(0.2, 0.22, 0.28, 0.85 * light_a))
		if race.state == "count" and race.rev_charge > 0.02:
			var rev_r := Rect2(lc + Vector2(-72 * u, 24 * u), Vector2(144 * u, 7 * u))
			gauge.draw_rect(rev_r.grow(1.5 * u), Color(0.03, 0.06, 0.12, 0.82))
			gauge.draw_rect(Rect2(rev_r.position + Vector2(rev_r.size.x * 0.65, 0), Vector2(rev_r.size.x * 0.31, rev_r.size.y)), Color(0.25, 0.88, 1.0, 0.38))
			var rc := Color(0.32, 0.94, 1.0) if (race.rev_charge >= 0.65 and race.rev_charge <= 0.96) else (Color(1.0, 0.38, 0.22) if race.rev_charge > 0.96 else Color(1.0, 0.8, 0.22))
			gauge.draw_rect(Rect2(rev_r.position, Vector2(rev_r.size.x * race.rev_charge, rev_r.size.y)), rc)
			gauge.draw_rect(rev_r, Color(1, 1, 1, 0.65), false, 1.2 * u)
	# angled CNK speedometer badge (5-point closed outline avoids per-frame array concatenation)
	var kmh := int(abs(p.s) * 3.9)
	var fc: Color = FIRE_COLS[clampi(p.fire_lvl, 0, 3)] if p.boost > 0.0 else Color.WHITE
	var spd_c := c + Vector2(-w * 0.5 - 52 * u, 4 * u)
	var p0 := spd_c + Vector2(-38 * u, -18 * u)
	var p1 := spd_c + Vector2(44 * u, -18 * u)
	var p2 := spd_c + Vector2(34 * u, 28 * u)
	var p3 := spd_c + Vector2(-46 * u, 28 * u)
	gauge.draw_colored_polygon(PackedVector2Array([p0, p1, p2, p3]), Color(0.03, 0.07, 0.14, 0.78))
	var draft_f := clampf(p.draft_t / 1.25, 0.0, 1.0)
	var bdr_col := Color(0.38, 0.92, 1.0, 0.92) if draft_f > 0.12 else (fc if p.boost > 0.0 else Color(1.0, 0.82, 0.28, 0.65))
	gauge.draw_polyline(PackedVector2Array([p0, p1, p2, p3, p0]), bdr_col, 2.0 * u, true)
	var sp_frac := clampf(absf(p.s) / 42.0, 0.0, 1.0)
	var arc_c := spd_c + Vector2(-2 * u, 6 * u)
	# faint full-range track + 6 tick marks so the needle sweep reads instantly
	gauge.draw_arc(arc_c, 33 * u, PI * 0.88, PI * 1.73, 16, Color(1, 1, 1, 0.16), 3.0 * u, true)
	for ti in 6:
		var ta := PI * 0.88 + PI * 0.85 * (float(ti) / 5.0)
		var td := Vector2(cos(ta), sin(ta))
		gauge.draw_line(arc_c + td * 29.0 * u, arc_c + td * 36.5 * u, Color(1, 1, 1, 0.5 if ti < 5 else 0.75), 1.3 * u, true)
	if sp_frac > 0.02:
		gauge.draw_arc(arc_c, 33 * u, PI * 0.88, PI * 0.88 + PI * 0.85 * sp_frac, 16, fc, 3.0 * u, true)
	if draft_f > 0.08:
		gauge.draw_arc(spd_c + Vector2(-2 * u, 6 * u), 37.5 * u, PI * 0.88, PI * 0.88 + PI * 0.85 * draft_f, 16, Color(0.4, 0.94, 1.0, 0.9), 2.6 * u, true)
	_txt(gauge, spd_c + Vector2(0, 4 * u), "%d" % kmh, int(29 * u), fc)
	_txt(gauge, spd_c + Vector2(0, 21 * u), "KM/H", int(12 * u), Color(1, 1, 1, 0.85))
	# CNK turbo reserve flame bar with tick divisions
	var rr := Rect2(c + Vector2(-w * 0.5, hgt * 0.5 + 10 * u), Vector2(w, 9 * u))
	gauge.draw_rect(rr.grow(2.0 * u), Color(0.03, 0.07, 0.14, 0.72))
	var res_col: Color = FIRE_COLS[clampi(p.fire_lvl, 1, 3)] if p.boost > 0.0 else Color.html("ffae2a")
	var res_w := w * clampf(p.reserve / 6.0, 0.0, 1.0)
	if res_w > 0.5:
		gauge.draw_rect(Rect2(rr.position, Vector2(res_w, rr.size.y)), res_col)
		gauge.draw_rect(Rect2(rr.position, Vector2(res_w, rr.size.y * 0.38)), Color(1, 1, 1, 0.28))
	for tk_i in range(1, 4):
		var tx_p := rr.position.x + w * 0.25 * tk_i
		gauge.draw_line(Vector2(tx_p, rr.position.y), Vector2(tx_p, rr.end.y), Color(0, 0, 0, 0.45), 1.2 * u)
	gauge.draw_rect(rr, Color(1.0, 0.85, 0.35, 0.65) if p.boost > 0.0 else Color(1, 1, 1, 0.48), false, 1.5 * u)
	# curved CNK power-slide boost tachometer
	if gauge_a < 0.03:
		return
	var a := gauge_a
	var ac := c + Vector2(0, 42.0 * u)
	var ar := 68.0 * u
	var th := 13.0 * u
	var a0 := -PI * 0.82
	var a1 := -PI * 0.18
	var span := a1 - a0
	var a_lo := a0 + span * Kart.WIN_LO
	var a_perf := a0 + span * Kart.WIN_PERF
	var a_cur := a0 + span * clampf(p.meter, 0.0, 1.0)
	gauge.draw_arc(ac, ar, a0 - 0.04, a1 + 0.04, 32, Color(0.04, 0.06, 0.1, 0.78 * a), th + 6.0 * u, true)
	gauge.draw_arc(ac, ar, a0, a_lo, 16, Color(VisualFx.SPARK_TIER_0.darkened(0.45), 0.5 * a), th, true)
	gauge.draw_arc(ac, ar, a_lo, a_perf, 10, Color(VisualFx.SPARK_TIER_1, 0.58 * a), th, true)
	gauge.draw_arc(ac, ar, a_perf, a1, 8, Color(VisualFx.SPARK_TIER_2A, 0.72 * a), th, true)
	# fill colour mirrors the drift sparks on the kart: cyan charging, orange-gold window, magenta/gold PERFECT strobe
	var fill: Color = VisualFx.SPARK_TIER_0.lerp(Color.WHITE, 0.15 * clampf(p.meter / Kart.WIN_LO, 0.0, 1.0))
	if p.backfire > 0.0:
		fill = Color(0.32, 0.34, 0.38)
	elif p.meter >= Kart.WIN_PERF:
		fill = VisualFx.spark_color(2, Time.get_ticks_msec())
	elif p.meter >= Kart.WIN_LO:
		fill = VisualFx.SPARK_TIER_1
	if p.meter > 0.01:
		gauge.draw_arc(ac, ar, a0, a_cur, 28, Color(fill, a), th, true)
	gauge.draw_arc(ac, ar + th * 0.52, a0 - 0.03, a1 + 0.03, 32, Color(1, 1, 1, 0.75 * a), 2.0 * u, true)
	gauge.draw_arc(ac, ar - th * 0.52, a0 - 0.03, a1 + 0.03, 32, Color(1, 1, 1, 0.55 * a), 1.5 * u, true)
	var nd := Vector2(cos(a_cur), sin(a_cur))
	gauge.draw_line(ac + nd * (ar - th * 0.72), ac + nd * (ar + th * 0.72), Color(1, 1, 1, a), 3.0 * u, true)
	gauge.draw_circle(ac + nd * (ar + th * 0.72), 3.5 * u, Color(fill, a))
	for k in 3:
		var pc := c + Vector2(w * 0.5 + (18 + k * 18) * u, 2 * u)
		gauge.draw_circle(pc, 7.5 * u, Color(0.05, 0.08, 0.14, 0.8 * a))
		gauge.draw_arc(pc, 7.5 * u, 0, TAU, 18, Color(1.0, 0.85, 0.3, 0.75 * a), 1.5 * u)
		if k < p.slide_n:
			gauge.draw_circle(pc, 5.5 * u, Color(FIRE_COLS[min(3, 1 + k)], a))

## crisp 5-point star with dark outline (podium emblem)
func _star(ci: CanvasItem, c: Vector2, r: float, col: Color) -> void:
	var pts := PackedVector2Array()
	for i in 10:
		var ang := -PI * 0.5 + float(i) * PI / 5.0
		var rr := r if i % 2 == 0 else r * 0.45
		pts.append(c + Vector2(cos(ang), sin(ang)) * rr)
	ci.draw_colored_polygon(pts, col)
	pts.append(pts[0])
	ci.draw_polyline(pts, Color(0.1, 0.06, 0.02, 0.85), 1.6, true)

func _txt(ci: CanvasItem, c: Vector2, t: String, fs: int, col: Color) -> void:
	var ut := UiKit.up(t)
	var f: Font = Game.title_font
	var w := f.get_string_size(ut, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	ci.draw_string_outline(f, c - Vector2(w * 0.5, 0), ut, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, max(4, fs / 5), Color(0, 0, 0, 0.6))
	ci.draw_string(f, c - Vector2(w * 0.5, 0), ut, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)

func pop(text: String, col: Color, dur := 0.9) -> void:
	pop_l.text = UiKit.up(text)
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
	map_pts.clear()
	map_draw_pts.clear()
	var tr: Track = race.track
	var mn := Vector2(1e9, 1e9)
	var mx := Vector2(-1e9, -1e9)
	for i in range(0, tr.N, 4):
		var p := Vector2(tr.px[i], tr.pz[i])
		mn = mn.min(p)
		mx = mx.max(p)
		map_pts.append(p)
	map_pts.append(map_pts[0])
	map_scale = 146.0 / max(mx.x - mn.x, mx.y - mn.y)
	map_off = (mn + mx) * 0.5
	for p in map_pts:
		map_draw_pts.append(_mp(p.x, p.y))
	map_pad_pts.clear()
	for pd in race.pads:
		var pi_: int = int(pd["i"])
		var pl: float = float(pd["lat"])
		map_pad_pts.append(_mp(tr.px[pi_] + tr.nx[pi_] * pl, tr.pz[pi_] + tr.nz[pi_] * pl))

func _mp(x: float, z: float) -> Vector2:
	return Vector2(85, 85) + (Vector2(x, z) - map_off) * map_scale

func _draw_map() -> void:
	map.draw_circle(Vector2(85, 85), 81.0, Color(0.02, 0.06, 0.13, 0.52))
	map.draw_arc(Vector2(85, 85), 81.0, 0, TAU, 48, Color(1.0, 0.85, 0.3, 0.48), 2.5, true)
	if map_draw_pts.size() >= 2:
		map.draw_polyline(map_draw_pts, Color(0, 0, 0, 0.72), 14.0, true)
		map.draw_polyline(map_draw_pts, Color.html("f6e2b8"), 7.0, true)
	var tr: Track = race.track
	var s := _mp(tr.px[0], tr.pz[0])
	map.draw_rect(Rect2(s - Vector2(7, 3), Vector2(14, 6)), Color.html("222222"))
	map.draw_rect(Rect2(s - Vector2(6, 2), Vector2(12, 4)), Color.WHITE)
	# boost pads: small pulsing green dots so upcoming turbo lines read on the minimap too
	var pad_a := 0.72 + 0.28 * sin(Time.get_ticks_msec() * 0.008)
	for pp in map_pad_pts:
		map.draw_circle(pp, 4.6, Color(0.02, 0.1, 0.05, 0.85))
		map.draw_circle(pp, 3.2, Color(0.35, 1.0, 0.45, pad_a))
	if race.ghost_kart:
		map.draw_circle(_mp(race.ghost_kart.px, race.ghost_kart.pz), 6.0, Color(0.5, 0.9, 1.0, 0.8))
	for ri in range(race.ranked.size() - 1, -1, -1):
		var k: Kart = race.ranked[ri]
		var c := Color.html(k.ch["kart"])
		var p := _mp(k.px, k.pz)
		if k.is_player:
			var fwd := Vector2(sin(k.h), cos(k.h))
			var side := Vector2(fwd.y, -fwd.x)
			var tri := PackedVector2Array([p + fwd * 12.5, p - fwd * 4.5 + side * 6.5, p - fwd * 4.5 - side * 6.5])
			map.draw_circle(p, 9.5, Color.WHITE)
			map.draw_colored_polygon(tri, Color.html("ffcf3a"))
			map.draw_circle(p, 6.5, c)
		else:
			map.draw_circle(p, 6.0, Color(0.08, 0.08, 0.1))
			map.draw_circle(p, 4.5, c)

func _draw_item() -> void:
	var c := Vector2(55, 55)
	var p: Kart = race.player
	var rolling := p.roll > 0.0
	var juiced := p.fruit >= 10
	item_box.draw_rect(Rect2(Vector2(2, 2), Vector2(106, 106)), Color(0.03, 0.07, 0.13, 0.86))
	item_box.draw_rect(Rect2(Vector2(8, 8), Vector2(94, 94)), Color(0.08, 0.16, 0.28, 0.85))
	var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.012)
	if juiced and not rolling and p.item != "":
		item_box.draw_rect(Rect2(Vector2(0, 0), Vector2(110, 110)), Color(1.0, 0.55, 0.1, 0.35 + pulse * 0.35), false, 6.0)
	var frame_col := Color.html("ffe04a") if rolling else (Color.html("ff9a2a") if juiced and p.item != "" else Color.html("9ab4d4"))
	item_box.draw_rect(Rect2(Vector2(3, 3), Vector2(104, 104)), frame_col, false, 5.0)
	for rp in [Vector2(10, 10), Vector2(100, 10), Vector2(10, 100), Vector2(100, 100)]:
		item_box.draw_circle(rp, 3.5, Color.html("ffcf3a"))
	var it := p.item
	if rolling:
		it = Race.ITEMS[roll_i % Race.ITEMS.size()]
	if it != "":
		UiKit.draw_item(item_box, it, c, 38.0)
	if juiced and not rolling and p.item != "":
		item_box.draw_rect(Rect2(Vector2(10, 10), Vector2(90, 90)), Color(1.0, 0.72, 0.18, 0.35 + 0.25 * pulse), false, 3.0)

func refresh(dt := 0.016) -> void:
	var p: Kart = race.player
	if p.rank != _last_rank:
		if _last_rank > 0 and race.state == "race":
			pos_l.pivot_offset = pos_l.size * 0.5
			if _rank_tw:
				_rank_tw.kill()
			_rank_tw = create_tween()
			if p.rank < _last_rank:
				# gained a place: springy bounce
				pos_l.scale = Vector2(1.34, 1.34)
				pos_l.modulate = Color.WHITE
				_rank_tw.tween_property(pos_l, "scale", Vector2.ONE, 0.24).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			else:
				# lost a place: quick squash + red tint fade so it is noticed but not punishing
				pos_l.scale = Vector2(0.86, 0.86)
				pos_l.modulate = Color(1.0, 0.55, 0.5)
				_rank_tw.set_parallel(true)
				_rank_tw.tween_property(pos_l, "scale", Vector2.ONE, 0.22).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
				_rank_tw.tween_property(pos_l, "modulate", Color.WHITE, 0.4)
		_last_rank = p.rank
	pos_l.text = str(p.rank)
	pos_l.label_settings.font_color = RANK_COLS[p.rank - 1] if p.rank >= 1 and p.rank <= 3 else Color.WHITE
	var cur_lap: int = clampi(p.lap + 1, 1, race.laps)
	if cur_lap != _last_lap:
		if _last_lap > 0 and race.state == "race":
			# new lap: crisp scale pop with a warm gold flash
			lap_l.pivot_offset = lap_l.size * 0.5
			lap_l.scale = Vector2(1.3, 1.3)
			lap_l.modulate = Color(1.6, 1.3, 0.45)
			if _lap_tw:
				_lap_tw.kill()
			_lap_tw = create_tween().set_parallel(true)
			_lap_tw.tween_property(lap_l, "scale", Vector2.ONE, 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			_lap_tw.tween_property(lap_l, "modulate", Color.WHITE, 0.6)
		_last_lap = cur_lap
	lap_l.text = "TUR %d/%d" % [cur_lap, race.laps]
	time_l.text = Game.fmt_time(p.time if p.fin else race.race_t)
	fruit_l.text = "%d" % p.fruit
	fruit_l.label_settings.font_color = Color.html("ffcf3a") if p.fruit >= 10 else Color.WHITE
	if wumpa_icon:
		wumpa_icon.queue_redraw()
	if p.roll > 0.0:
		roll_i += 1
	gauge_a = lerpf(gauge_a, 1.0 if p.dr != 0 else 0.0, 1.0 - exp(-16.0 * dt))
	var draft_fx := clampf((p.draft_t - 0.15) / 1.1, 0.0, 1.0) * 0.42
	# barely-there peripheral streaks only in the last ~8% of top speed, full streaks on boost
	var top_fx := clampf((absf(p.s) / maxf(p.top_speed(), 1.0) - 0.92) / 0.12, 0.0, 1.0) * 0.18
	var spd_tgt := maxf(maxf(draft_fx, top_fx), (0.62 + 0.22 * p.fire_lvl) if p.boost > 0.0 else 0.0)
	speed_amt = lerpf(speed_amt, spd_tgt, 1.0 - exp(-7.5 * dt))
	item_name_l.text = "" if (p.item == "" or p.roll > 0.0) else UiKit.up(String(Race.ITEM_NAMES.get(p.item, "")) + (" SUPER!" if p.fruit >= 10 else ""))
	gauge.queue_redraw()
	var st := Color(0.55, 0.92, 1.0) if (p.fire_lvl >= 3 or (p.boost <= 0.0 and draft_fx > 0.05)) else (Color(1.0, 0.88, 0.55) if p.fire_lvl == 2 else Color(1.0, 0.97, 0.9))
	speed_fx.material.set_shader_parameter("tint", st)
	speed_fx.material.set_shader_parameter("amount", speed_amt)
	speed_fx.visible = speed_amt > 0.02 or int(Game.setting("quality")) > 0
	item_box.queue_redraw()
	map.queue_redraw()

func big(text: String, dur := 0.8) -> void:
	big_l.text = UiKit.up(text)
	if big_tw:
		big_tw.kill()
	big_l.scale = Vector2(0.5, 0.5)
	big_l.modulate.a = 1.0
	big_tw = create_tween()
	big_tw.tween_property(big_l, "scale", Vector2.ONE, 0.2).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	big_tw.tween_interval(dur)
	big_tw.tween_property(big_l, "modulate:a", 0.0, 0.25)

func toast(text: String) -> void:
	toast_l.text = UiKit.up(text)
	if toast_tw:
		toast_tw.kill()
	toast_l.modulate.a = 1.0
	toast_tw = create_tween()
	toast_tw.tween_interval(1.4)
	toast_tw.tween_property(toast_l, "modulate:a", 0.0, 0.3)

func set_wrong(on: bool) -> void:
	wrong_l.visible = on
