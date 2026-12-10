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
var drift_gauge: Control
var speed_fx: ColorRect
var speed_amt := 0.0

const SPEED_SHADER := """
shader_type canvas_item;
uniform float amount = 0.0;
uniform sampler2D noise : repeat_enable, filter_linear;
void fragment() {
	vec2 p = UV - 0.5;
	p.x *= SCREEN_PIXEL_SIZE.y / SCREEN_PIXEL_SIZE.x;
	float a = atan(p.y, p.x) / 6.28318 + 0.5;
	float r = length(p);
	float n = texture(noise, vec2(a * 4.0, TIME * 1.7 + r * 0.6)).r;
	float l = smoothstep(0.62, 0.82, n) * smoothstep(0.22, 0.62, r);
	COLOR = vec4(1.0, 0.97, 0.9, l * amount * 0.55);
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
	drift_gauge = Control.new()
	drift_gauge.custom_minimum_size = Vector2(170, 45)
	drift_gauge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	drift_gauge.draw.connect(_draw_drift)
	tl.add_child(drift_gauge)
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
	pause_b = UiKit.button("II", Color.html("26404f"), 26, 64)
	pause_b.custom_minimum_size = Vector2(64, 56)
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
	big_l.size = Vector2(900, 200)
	big_l.offset_left = -450
	big_l.offset_top = -190
	big_l.pivot_offset = Vector2(450, 100)
	big_l.modulate.a = 0.0
	root.add_child(big_l)
	toast_l = UiKit.label("", 42, Color.WHITE, 10)
	toast_l.set_anchors_preset(Control.PRESET_CENTER_TOP)
	toast_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	toast_l.size = Vector2(900, 60)
	toast_l.offset_left = -450
	toast_l.offset_top = 120
	toast_l.modulate.a = 0.0
	root.add_child(toast_l)
	wrong_l = UiKit.label("DIRECȚIE GREȘITĂ!", 56, Color.html("ff5a3a"), 12)
	wrong_l.set_anchors_preset(Control.PRESET_CENTER)
	wrong_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	wrong_l.size = Vector2(900, 80)
	wrong_l.offset_left = -450
	wrong_l.offset_top = -40
	wrong_l.visible = false
	root.add_child(wrong_l)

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

func _draw_drift() -> void:
	var charge: float = race.player.charge
	var perfect := charge >= Kart.PERFECT_START and charge <= Kart.PERFECT_END
	var ink := Color.html("72ffe0") if perfect else Color.html("ffcd60")
	var caption := "ELIBEREAZĂ!" if perfect else "DERAPAJ"
	var width := 160.0
	drift_gauge.draw_string_outline(UiKit.title_font, Vector2(2, 20), caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 21, 5, Color.BLACK)
	drift_gauge.draw_string(UiKit.title_font, Vector2(2, 20), caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 21, ink)
	drift_gauge.draw_rect(Rect2(0, 27, width + 4, 16), Color.html("172330"))
	drift_gauge.draw_rect(Rect2(2, 29, width * minf(charge / Kart.PERFECT_END, 1.0), 12), ink)
	for threshold: float in [Kart.DRIFT_FIRST, Kart.DRIFT_SECOND, Kart.PERFECT_START]:
		var x := 2.0 + width * threshold / Kart.PERFECT_END
		drift_gauge.draw_line(Vector2(x, 27), Vector2(x, 43), Color.WHITE, 2.0)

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

func refresh() -> void:
	var p: Kart = race.player
	pos_l.text = str(p.rank)
	lap_l.text = "TUR %d/%d" % [clamp(p.lap + 1, 1, race.laps), race.laps]
	time_l.text = Game.fmt_time(p.time if p.fin else race.race_t)
	fruit_l.text = "FRUCTE %d" % p.fruit
	fruit_l.label_settings.font_color = Color.html("ffcf3a") if p.fruit >= 10 else Color.WHITE
	if p.roll > 0.0:
		roll_i += 1
	speed_amt = lerp(speed_amt, 1.0 if p.boost > 0.0 else 0.0, 0.12)
	speed_fx.material.set_shader_parameter("amount", speed_amt)
	speed_fx.visible = speed_amt > 0.02
	drift_gauge.visible = p.dr != 0 and not p.fin
	if drift_gauge.visible:
		drift_gauge.queue_redraw()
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
