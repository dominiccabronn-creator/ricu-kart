class_name UiKit
## Shared UI helpers: fonts, outlined labels, chunky buttons, item icons.

static var title_font: Font
static var body_font: Font

static func fonts() -> void:
	if title_font == null:
		title_font = Game.title_font
		body_font = load("res://assets/fonts/Nunito.ttf")

## Converts any UI string to uppercase including Romanian diacritics (Ă, Â, Î, Ș, Ț).
static func up(text: String) -> String:
	return text.to_upper().replace("ă", "Ă").replace("â", "Â").replace("î", "Î").replace("ș", "Ș").replace("ț", "Ț").replace("ş", "Ş").replace("ţ", "Ţ")

static func label(text: String, size: int, color := Color.WHITE, outline := 10, title := true) -> Label:
	fonts()
	var l := Label.new()
	l.uppercase = true
	l.text = up(text)
	var ls := LabelSettings.new()
	ls.font = title_font if title else body_font
	ls.font_size = size
	ls.font_color = color
	ls.outline_size = outline
	ls.outline_color = Color.html("2a1404")
	if outline > 0:
		ls.shadow_size = max(2, outline / 3)
		ls.shadow_color = Color(0, 0, 0, 0.55)
		ls.shadow_offset = Vector2(0, 4)
	l.label_settings = ls
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

static func button(text: String, color := Color.html("ff8a1f"), size := 30, min_w := 240.0) -> Button:
	fonts()
	var b := Button.new()
	b.text = up(text)
	b.custom_minimum_size = Vector2(min_w, 64)
	b.add_theme_font_override("font", title_font)
	b.add_theme_font_size_override("font_size", size)
	b.add_theme_color_override("font_color", Color.WHITE)
	b.add_theme_color_override("font_outline_color", color.darkened(0.55))
	b.add_theme_constant_override("outline_size", 8)
	for st in ["normal", "hover", "pressed", "focus", "disabled"]:
		var sb := StyleBoxFlat.new()
		var c := color
		if st == "hover" or st == "focus":
			c = color.lightened(0.12)
		elif st == "pressed":
			c = color.darkened(0.1)
		elif st == "disabled":
			c = Color(0.4, 0.4, 0.45)
		sb.bg_color = c
		sb.skew = Vector2(0.08, 0.0)
		sb.set_corner_radius_all(18)
		sb.border_width_top = 2
		sb.border_width_left = 2
		sb.border_width_right = 2
		sb.border_width_bottom = 2 if st == "pressed" else 8
		sb.border_color = c.darkened(0.42)
		sb.shadow_color = Color(0, 0, 0, 0.32)
		sb.shadow_size = 4
		sb.shadow_offset = Vector2(0, 3)
		sb.content_margin_left = 22
		sb.content_margin_right = 22
		sb.content_margin_top = 6
		sb.content_margin_bottom = 6
		if st == "focus":
			sb.border_width_left = 3
			sb.border_width_right = 3
			sb.border_width_top = 3
			sb.border_width_bottom = 8
			sb.border_color = Color.html("ffe04a")
		b.add_theme_stylebox_override(st, sb)
	b.pressed.connect(func(): Sfx.play("click", -4.0))
	return b

static func panel(color := Color(0.03, 0.1, 0.16, 0.78), radius := 20) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = color
	sb.set_corner_radius_all(radius)
	sb.border_width_left = 2
	sb.border_width_right = 2
	sb.border_width_top = 2
	sb.border_width_bottom = 5
	sb.border_color = Color(1.0, 0.82, 0.25, 0.55)
	sb.shadow_color = Color(0, 0, 0, 0.4)
	sb.shadow_size = 8
	sb.shadow_offset = Vector2(0, 4)
	sb.content_margin_left = 22
	sb.content_margin_right = 22
	sb.content_margin_top = 16
	sb.content_margin_bottom = 16
	p.add_theme_stylebox_override("panel", sb)
	return p

## Styles a ScrollContainer's vertical scrollbar to be wide, high-contrast, and easy to drag on touchscreens.
static func style_scrollbar(sc: ScrollContainer, bar_w := 30.0) -> void:
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_ALWAYS
	sc.scroll_deadzone = 12
	sc.follow_focus = true
	var vbar := sc.get_v_scroll_bar()
	vbar.custom_minimum_size = Vector2(bar_w, 0)
	vbar.mouse_filter = Control.MOUSE_FILTER_STOP
	var rail := StyleBoxFlat.new()
	rail.bg_color = Color(0.03, 0.08, 0.16, 0.88)
	rail.set_corner_radius_all(14)
	rail.set_border_width_all(2)
	rail.border_color = Color(1.0, 0.84, 0.32, 0.55)
	rail.content_margin_left = 4
	rail.content_margin_right = 4
	rail.content_margin_top = 4
	rail.content_margin_bottom = 4
	vbar.add_theme_stylebox_override("scroll", rail)
	vbar.add_theme_stylebox_override("scroll_focus", rail)
	var states := {
		"grabber": [Color.html("ffae24"), Color.html("5a2a04")],
		"grabber_highlight": [Color.html("ffd24a"), Color.html("5a2a04")],
		"grabber_pressed": [Color.html("ff8a1f"), Color.html("fff0a0")],
	}
	for st in states:
		var gb := StyleBoxFlat.new()
		gb.bg_color = states[st][0]
		gb.set_corner_radius_all(11)
		gb.set_border_width_all(2)
		gb.border_color = states[st][1]
		gb.content_margin_left = 10
		gb.content_margin_right = 10
		gb.content_margin_top = 18
		gb.content_margin_bottom = 18
		vbar.add_theme_stylebox_override(st, gb)

## draws a vibrant 2D CNK Wumpa fruit icon centred at c with radius r
static func draw_wumpa(ci: CanvasItem, c: Vector2, r: float) -> void:
	ci.draw_circle(c, r * 1.08, Color.html("3a1204"))
	ci.draw_circle(c, r, Color.html("e5392b"))
	ci.draw_circle(c + Vector2(0, -r * 0.08), r * 0.78, Color.html("ff7a18"))
	ci.draw_circle(c + Vector2(-r * 0.22, -r * 0.34), r * 0.28, Color.html("ffd83a"))
	var leaf := PackedVector2Array([
		c + Vector2(r * 0.05, -r * 0.85),
		c + Vector2(r * 0.65, -r * 1.2),
		c + Vector2(r * 0.85, -r * 0.65),
		c + Vector2(r * 0.25, -r * 0.62),
	])
	ci.draw_colored_polygon(leaf, Color.html("3ad042"))
	ci.draw_polyline(leaf + PackedVector2Array([leaf[0]]), Color.html("1a4a12"), maxf(1.5, r * 0.12))

## draws an item icon centred at c with radius r on canvas item ci
static func draw_item(ci: CanvasItem, item: String, c: Vector2, r: float) -> void:
	fonts()
	match item:
		"racheta":
			var body := PackedVector2Array([c + Vector2(0, -r), c + Vector2(r * 0.38, -r * 0.35), c + Vector2(r * 0.38, r * 0.5), c + Vector2(-r * 0.38, r * 0.5), c + Vector2(-r * 0.38, -r * 0.35)])
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-r * 0.38, r * 0.1), c + Vector2(-r * 0.75, r * 0.7), c + Vector2(-r * 0.38, r * 0.55)]), Color.html("ffcf3a"))
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(r * 0.38, r * 0.1), c + Vector2(r * 0.75, r * 0.7), c + Vector2(r * 0.38, r * 0.55)]), Color.html("ffcf3a"))
			ci.draw_colored_polygon(body, Color.html("e8392b"))
			ci.draw_polyline(body + PackedVector2Array([body[0]]), Color.WHITE, 3.0)
			ci.draw_circle(c + Vector2(0, -r * 0.2), r * 0.15, Color.html("bfe8ff"))
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-r * 0.25, r * 0.55), c + Vector2(r * 0.25, r * 0.55), c + Vector2(0, r)]), Color.html("ff8a1f"))
		"bomba":
			ci.draw_circle(c + Vector2(-r * 0.1, r * 0.15), r * 0.7, Color.html("2a2d36"))
			ci.draw_arc(c + Vector2(-r * 0.1, r * 0.15), r * 0.7, 0, TAU, 32, Color.WHITE, 3.0)
			ci.draw_circle(c + Vector2(-r * 0.35, -r * 0.1), r * 0.16, Color.html("5a5f6e"))
			ci.draw_line(c + Vector2(r * 0.3, -r * 0.35), c + Vector2(r * 0.6, -r * 0.7), Color.html("c9a45a"), 5.0)
			ci.draw_circle(c + Vector2(r * 0.65, -r * 0.78), r * 0.16, Color.html("ffcf3a"))
		"tnt":
			var rect := Rect2(c - Vector2(r * 0.8, r * 0.8), Vector2(r * 1.6, r * 1.6))
			ci.draw_rect(rect, Color.html("d9452b"))
			ci.draw_rect(rect, Color.html("7a1d0e"), false, 5.0)
			ci.draw_rect(Rect2(c - Vector2(r * 0.72, r * 0.3), Vector2(r * 1.44, r * 0.6)), Color.html("ffd23a"))
			ci.draw_string(title_font, c + Vector2(-r * 0.62, r * 0.2), "TNT", HORIZONTAL_ALIGNMENT_CENTER, r * 1.24, int(r * 0.55), Color.html("1b1b1b"))
		"turbo":
			for k in 2:
				var o := Vector2(-r * 0.45 + k * r * 0.6, 0)
				ci.draw_colored_polygon(PackedVector2Array([c + o + Vector2(-r * 0.3, -r * 0.7), c + o + Vector2(r * 0.3, 0), c + o + Vector2(-r * 0.3, r * 0.7), c + o + Vector2(-r * 0.05, 0)]), Color.html("ffcf3a"))
		"scut":
			ci.draw_circle(c, r * 0.85, Color(0.5, 0.9, 1.0, 0.45))
			ci.draw_arc(c, r * 0.85, 0, TAU, 40, Color.html("bff4ff"), 4.0)
			ci.draw_arc(c, r * 0.55, PI * 1.05, PI * 1.5, 12, Color.WHITE, 4.0)
		"ceas":
			ci.draw_circle(c, r * 0.85, Color.html("ffcf3a"))
			ci.draw_circle(c, r * 0.68, Color.html("fff6dc"))
			ci.draw_arc(c, r * 0.85, 0, TAU, 40, Color.html("7a4a10"), 4.0)
			for k in 12:
				var ang := k / 12.0 * TAU
				ci.draw_line(c + Vector2(cos(ang), sin(ang)) * r * 0.55, c + Vector2(cos(ang), sin(ang)) * r * 0.65, Color.html("3a2a10"), 2.0)
			ci.draw_line(c, c + Vector2(0, -r * 0.5), Color.html("2a1a08"), 4.0)
			ci.draw_line(c, c + Vector2(r * 0.35, r * 0.1), Color.html("2a1a08"), 4.0)
			ci.draw_circle(c + Vector2(0, -r * 0.95), r * 0.14, Color.html("ffcf3a"))
		"sfera":
			ci.draw_circle(c, r * 0.95, Color(0.4, 0.8, 1.0, 0.3))
			ci.draw_circle(c, r * 0.62, Color.html("4ab8ff"))
			ci.draw_circle(c + Vector2(-r * 0.2, -r * 0.2), r * 0.22, Color(1, 1, 1, 0.8))
			ci.draw_arc(c, r * 0.8, 0.3, 2.6, 16, Color.WHITE, 3.0)
			ci.draw_arc(c, r * 0.8, 3.4, 5.7, 16, Color.WHITE, 3.0)
		"potiune":
			ci.draw_circle(c + Vector2(0, r * 0.25), r * 0.6, Color.html("5ae04a"))
			ci.draw_arc(c + Vector2(0, r * 0.25), r * 0.6, 0, TAU, 32, Color.WHITE, 3.0)
			ci.draw_rect(Rect2(c + Vector2(-r * 0.18, -r * 0.75), Vector2(r * 0.36, r * 0.5)), Color.html("e8f4ee"))
			ci.draw_rect(Rect2(c + Vector2(-r * 0.22, -r * 0.92), Vector2(r * 0.44, r * 0.2)), Color.html("9a6a3a"))
			ci.draw_circle(c + Vector2(-r * 0.2, r * 0.1), r * 0.12, Color(1, 1, 1, 0.7))
		"spirit":
			var pts := PackedVector2Array()
			for k in 24:
				var a := k / 24.0 * TAU
				pts.append(c + Vector2(cos(a) * r * 0.45, sin(a) * r * 0.85).rotated(0.6))
			ci.draw_circle(c, r * 0.95, Color(0.5, 1.0, 0.4, 0.25))
			ci.draw_colored_polygon(pts, Color.html("6ee35f"))
			ci.draw_line(c + Vector2(-r * 0.4, r * 0.6), c + Vector2(r * 0.4, -r * 0.6), Color.html("2c8a2a"), 3.0)
