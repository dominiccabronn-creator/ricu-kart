class_name KartModel
extends Node3D
## Procedural kart + animal driver with effects (flames, sparks, smoke, shield).

var body: Node3D
var front_wheels: Array[Node3D] = []
var all_wheels: Array[Node3D] = []
var tail_light: StandardMaterial3D
var flames: Array[MeshInstance3D] = []
var head: Node3D
var shield: MeshInstance3D
var sparks: Array[CPUParticles3D] = []
var smoke: CPUParticles3D
var fire: CPUParticles3D
var spark_mat: StandardMaterial3D
var paint: StandardMaterial3D
var ghost := false
var driver: Node3D
var arms: Array[Node3D] = []
var stars: Node3D
var fire_mat: StandardMaterial3D
var scrape_sparks: Array[CPUParticles3D] = []
var blob: MeshInstance3D
var headlight: SpotLight3D
static var _blob_mat: StandardMaterial3D
var kerb_dust: CPUParticles3D

const SHIELD_SHADER := """
shader_type spatial;
render_mode blend_add, unshaded, depth_draw_never, cull_back;
uniform vec4 col : source_color = vec4(0.4, 0.9, 1.0, 1.0);
void fragment() {
	float f = pow(1.0 - abs(dot(NORMAL, VIEW)), 2.2);
	ALBEDO = col.rgb * (0.25 + f * 1.8);
	ALPHA = 0.15 + f * 0.8;
}
"""

## faint headlight beams for night tracks: additive cones, brightest at the lamp, soft at the rim
const BEAM_SHADER := """
shader_type spatial;
render_mode blend_add, unshaded, depth_draw_never, cull_disabled, shadows_disabled;
varying float ly;
void vertex() { ly = VERTEX.y; }
void fragment() {
	float t = clamp(0.5 - ly / 9.0, 0.0, 1.0);
	float edge = pow(clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0), 2.0);
	ALBEDO = vec3(1.0, 0.92, 0.75);
	ALPHA = edge * (1.0 - t) * (1.0 - t) * 0.26;
}
"""

## exhaust flame: additive, white-hot at the nozzle fading to the turbo colour, soft at the silhouette
const FLAME_SHADER := """
shader_type spatial;
render_mode blend_add, unshaded, depth_draw_never, cull_disabled, shadows_disabled;
uniform vec4 col : source_color = vec4(1.0, 0.5, 0.1, 1.0);
uniform float gain = 1.9;
varying float ly;
void vertex() { ly = VERTEX.y; }
void fragment() {
	float t = clamp(ly / 0.75 + 0.5, 0.0, 1.0);
	float edge = pow(clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0), 1.4);
	float flick = 0.75 + 0.25 * sin(TIME * 55.0 + t * 18.0) * sin(TIME * 23.0);
	vec3 c = mix(vec3(1.0, 0.95, 0.82), col.rgb, smoothstep(0.0, 0.22, t));
	ALBEDO = c * gain * flick;
	ALPHA = clamp(edge * edge * (1.0 - t) * (1.0 - t) * 1.3, 0.0, 1.0);
}
"""

const PAINT_SHADER := """
shader_type spatial;
uniform vec4 base : source_color;
uniform vec4 stripe : source_color;
uniform vec4 accent : source_color;
varying vec3 lp;
void vertex() { lp = VERTEX; }
void fragment() {
	float ax = abs(lp.x);
	float st = step(0.05, ax) * step(ax, 0.13) * step(0.5, lp.y);
	float low = smoothstep(0.31, 0.29, lp.y);
	vec3 c = mix(base.rgb, stripe.rgb, st);
	c = mix(c, accent.rgb, low * 0.85);
	ALBEDO = c;
	METALLIC = 0.4;
	ROUGHNESS = 0.2;
	CLEARCOAT = 1.0;
	CLEARCOAT_ROUGHNESS = 0.04;
	RIM = 0.3;
	RIM_TINT = 0.6;
}
"""

static func m(c: Color, rough := 0.5, metal := 0.0, clear := false, rim := 0.0) -> StandardMaterial3D:
	var mt := StandardMaterial3D.new()
	mt.albedo_color = c
	mt.roughness = rough
	mt.metallic = metal
	if clear:
		mt.clearcoat_enabled = true
		mt.clearcoat = 1.0
		mt.clearcoat_roughness = 0.08
	if rim > 0.0:
		mt.rim_enabled = true
		mt.rim = rim
		mt.rim_tint = 0.7
	return mt

static func paint_mat(base: Color) -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = PAINT_SHADER
	var mt := ShaderMaterial.new()
	mt.shader = sh
	mt.set_shader_parameter("base", base)
	mt.set_shader_parameter("stripe", Color(0.97, 0.97, 0.97) if base.get_luminance() < 0.75 else Color(0.15, 0.15, 0.2))
	mt.set_shader_parameter("accent", base.darkened(0.55))
	return mt

## Smooth body shell lofted through rounded-rectangle sections [z, half_width, y_bottom, y_top].
static func loft(sections: Array, ring := 18, power := 2.6) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings := []
	for sec in sections:
		var pts := []
		var cy: float = (sec[2] + sec[3]) * 0.5
		var hy: float = (sec[3] - sec[2]) * 0.5
		for k in ring:
			var a := k * TAU / ring
			var ca := cos(a)
			var sa := sin(a)
			var x: float = sign(ca) * pow(abs(ca), 2.0 / power) * sec[1]
			var y: float = cy + sign(sa) * pow(abs(sa), 2.0 / power) * hy
			pts.append(Vector3(x, y, sec[0]))
		rings.append(pts)
	for r in rings.size() - 1:
		for k in ring:
			var a: Vector3 = rings[r][k]
			var b: Vector3 = rings[r][(k + 1) % ring]
			var c: Vector3 = rings[r + 1][k]
			var d: Vector3 = rings[r + 1][(k + 1) % ring]
			for v in [a, c, b, b, c, d]:
				st.add_vertex(v)
	for e in [0, rings.size() - 1]:
		var ctr := Vector3.ZERO
		for p in rings[e]:
			ctr += p
		ctr /= ring
		for k in ring:
			var a: Vector3 = rings[e][k]
			var b: Vector3 = rings[e][(k + 1) % ring]
			if e == 0:
				for v in [ctr, a, b]:
					st.add_vertex(v)
			else:
				for v in [ctr, b, a]:
					st.add_vertex(v)
	st.index()
	st.generate_normals()
	return st.commit()

static func emissive(c: Color, e := 3.0) -> StandardMaterial3D:
	var mt := StandardMaterial3D.new()
	mt.albedo_color = c
	mt.emission_enabled = true
	mt.emission = c
	mt.emission_energy_multiplier = e
	mt.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return mt

func part(mesh: Mesh, mat: Material, pos: Vector3, rot := Vector3.ZERO, sc := Vector3.ONE, parent: Node3D = null, shadow := true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	mi.scale = sc
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	(parent if parent else body).add_child(mi)
	return mi

static func sph(r: float, seg := 16, rings := 10) -> SphereMesh:
	var s := SphereMesh.new()
	s.radius = r
	s.height = r * 2.0
	s.radial_segments = seg
	s.rings = rings
	return s

static func cyl(r1: float, r2: float, h: float, seg := 16) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = r1
	c.bottom_radius = r2
	c.height = h
	c.radial_segments = seg
	c.rings = 1
	return c

static func box(x: float, y: float, z: float) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = Vector3(x, y, z)
	return b

static func cap(r: float, h: float) -> CapsuleMesh:
	var c := CapsuleMesh.new()
	c.radius = r
	c.height = h
	c.radial_segments = 14
	c.rings = 6
	return c

func build(ch: Dictionary, number: int, is_ghost := false) -> void:
	ghost = is_ghost
	body = Node3D.new()
	add_child(body)
	var kc := Color.html(ch["kart"])
	var dark := m(Color(0.1, 0.1, 0.12), 0.45, 0.3)
	var carbon := m(Color(0.06, 0.06, 0.07), 0.3, 0.5, true)
	var chrome := m(Color(0.9, 0.92, 0.95), 0.08, 1.0)
	var rubber := m(Color(0.06, 0.06, 0.065), 0.85)
	var gold := m(Color(1.0, 0.78, 0.25), 0.18, 1.0)
	var seat := m(Color(0.16, 0.14, 0.14), 0.55)
	var paint_m: Material = paint_mat(kc)
	var trim := m(kc.darkened(0.25), 0.25, 0.4, true, 0.3)
	if ghost:
		var gm := m(Color(0.5, 0.9, 1.0, 0.35), 0.3)
		gm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		gm.emission_enabled = true
		gm.emission = Color(0.2, 0.6, 1.0)
		paint_m = gm
		dark = gm; carbon = gm; chrome = gm; rubber = gm; gold = gm; seat = gm; trim = gm
	paint = trim
	# monocoque shell
	var shell := loft([[-1.2, 0.46, 0.3, 0.6], [-0.85, 0.6, 0.24, 0.66], [-0.3, 0.66, 0.22, 0.58], [0.25, 0.62, 0.22, 0.6], [0.75, 0.5, 0.24, 0.6], [1.2, 0.34, 0.26, 0.52], [1.5, 0.2, 0.29, 0.44], [1.62, 0.08, 0.33, 0.38]])
	part(shell, paint_m, Vector3.ZERO)
	part(box(1.36, 0.08, 2.2), carbon, Vector3(0, 0.22, 0.05))
	# side pods with air intakes
	for s in [-1.0, 1.0]:
		var pod := loft([[-0.75, 0.16, 0.24, 0.5], [-0.3, 0.2, 0.22, 0.54], [0.3, 0.2, 0.22, 0.52], [0.7, 0.12, 0.25, 0.44]], 14)
		part(pod, paint_m, Vector3(s * 0.62, 0.0, -0.1))
		part(box(0.05, 0.14, 0.32), carbon, Vector3(s * 0.8, 0.38, 0.45))
		var side := Label3D.new()
		side.text = str(number)
		side.font = Game.title_font
		side.font_size = 48
		side.outline_size = 10
		side.pixel_size = 0.006
		side.position = Vector3(s * 0.83, 0.4, -0.15)
		side.rotation.y = s * PI / 2
		side.outline_modulate = Color(0.1, 0.1, 0.1)
		if not ghost:
			body.add_child(side)
	# front wing + bumper + headlights
	part(box(1.7, 0.06, 0.36), trim, Vector3(0, 0.27, 1.5), Vector3(-0.06, 0, 0))
	for s in [-1.0, 1.0]:
		part(box(0.06, 0.26, 0.42), carbon, Vector3(s * 0.86, 0.35, 1.5))
		part(sph(0.07, 10, 6), emissive(Color(1.0, 0.95, 0.8), 2.5), Vector3(s * 0.22, 0.43, 1.42), Vector3.ZERO, Vector3(1, 0.7, 0.5), null, false)
	part(cyl(0.07, 0.07, 1.5, 12), chrome, Vector3(0, 0.25, 1.72), Vector3(0, 0, PI / 2))
	var num := Label3D.new()
	num.text = str(number)
	num.font = Game.title_font
	num.font_size = 64
	num.outline_size = 12
	num.pixel_size = 0.006
	num.position = Vector3(0, 0.62, 0.95)
	num.rotation = Vector3(-1.2, 0, 0)
	num.outline_modulate = Color(0.1, 0.1, 0.1)
	if not ghost:
		body.add_child(num)
	# axles / suspension arms
	for z in [0.82, -0.8]:
		part(cyl(0.04, 0.04, 1.6, 8), chrome, Vector3(0, 0.34, z), Vector3(0, 0, PI / 2))
	# cockpit
	part(box(0.7, 0.6, 0.18), seat, Vector3(0, 0.75, -0.55), Vector3(-0.28, 0, 0))
	part(box(0.7, 0.12, 0.5), seat, Vector3(0, 0.5, -0.32))
	var sw := TorusMesh.new()
	sw.inner_radius = 0.12
	sw.outer_radius = 0.17
	sw.rings = 16
	part(sw, dark, Vector3(0, 0.86, 0.32), Vector3(-0.9, 0, 0))
	part(cyl(0.025, 0.025, 0.4, 6), chrome, Vector3(0, 0.7, 0.45), Vector3(-0.9, 0, 0))
	# engine bay
	part(box(0.74, 0.36, 0.5), carbon, Vector3(0, 0.6, -1.0))
	for k in 4:
		part(cyl(0.07, 0.07, 0.38, 10), chrome, Vector3(-0.21 + k * 0.14, 0.82, -1.0), Vector3(0.3, 0, 0))
	part(cyl(0.15, 0.19, 0.22, 14), chrome, Vector3(0, 0.88, -0.78))
	var flame_m := ShaderMaterial.new()
	var flame_sh := Shader.new()
	flame_sh.code = FLAME_SHADER
	flame_m.shader = flame_sh
	# the OpenGL fallback has no HDR: additive flames would clip to white there
	if RenderingServer.get_current_rendering_method() == "gl_compatibility":
		flame_m.set_shader_parameter("gain", 0.9)
	for s in [-1.0, 1.0]:
		part(cyl(0.08, 0.1, 0.62, 12), chrome, Vector3(s * 0.27, 0.66, -1.38), Vector3(PI / 2 - 0.12, 0, 0))
		var fl := part(cyl(0.02, 0.16, 0.75, 14), flame_m, Vector3(s * 0.27, 0.72, -1.88), Vector3(-PI / 2 - 0.12, 0, 0), Vector3.ONE, null, false)
		fl.visible = false
		flames.append(fl)
		var core := MeshInstance3D.new()
		core.mesh = cyl(0.001, 0.07, 0.45, 8)
		core.material_override = emissive(Color(1.0, 0.95, 0.6), 8.0)
		core.position = Vector3(0, -0.05, 0)
		fl.add_child(core)
	if not ghost:
		tail_light = emissive(Color.html("ff4438"), 0.45)
		for side in [-1.0, 1.0]:
			part(box(0.35, 0.075, 0.055), tail_light, Vector3(side * 0.53, 1.18, -1.43), Vector3.ZERO, Vector3.ONE, null, false)
	# rear wing
	part(box(1.62, 0.07, 0.44), trim, Vector3(0, 1.22, -1.2), Vector3(0.14, 0, 0))
	part(box(1.4, 0.05, 0.2), carbon, Vector3(0, 1.08, -1.32), Vector3(0.3, 0, 0))
	for s in [-1.0, 1.0]:
		part(box(0.05, 0.42, 0.56), paint_m, Vector3(s * 0.82, 1.12, -1.2))
		part(box(0.07, 0.42, 0.07), carbon, Vector3(s * 0.32, 0.98, -1.12))
	part(cyl(0.07, 0.07, 1.4, 12), chrome, Vector3(0, 0.3, -1.36), Vector3(0, 0, PI / 2))
	# wheels: rounded tyres, rims with spokes and hub caps
	for w in [[-1.0, 0.82, true], [1.0, 0.82, true], [-1.0, -0.8, false], [1.0, -0.8, false]]:
		var piv := Node3D.new()
		var front: bool = w[2]
		var r := 0.34 if front else 0.4
		var wd := 0.3 if front else 0.4
		piv.position = Vector3(w[0] * (0.82 if front else 0.86), r, w[1])
		body.add_child(piv)
		var spin := Node3D.new()
		piv.add_child(spin)
		var tyre := TorusMesh.new()
		tyre.inner_radius = r * 0.5
		tyre.outer_radius = r
		tyre.rings = 28
		tyre.ring_segments = 12
		part(tyre, rubber, Vector3.ZERO, Vector3(0, 0, PI / 2), Vector3(1.0, wd / (r * 0.5), 1.0), spin)
		part(cyl(r * 0.56, r * 0.56, wd * 0.9, 20), gold, Vector3.ZERO, Vector3(0, 0, PI / 2), Vector3.ONE, spin)
		for k in 5:
			part(box(wd * 0.95, 0.05, r * 1.0), chrome, Vector3.ZERO, Vector3(k * TAU / 5.0, 0, 0), Vector3.ONE, spin, false)
		part(sph(r * 0.2, 10, 6), chrome, Vector3(w[0] * wd * 0.48, 0, 0), Vector3.ZERO, Vector3(0.5, 1, 1), spin, false)
		all_wheels.append(spin)
		if front:
			front_wheels.append(piv)
	_driver(ch)
	# shield bubble
	var sm := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = SHIELD_SHADER
	sm.shader = sh
	shield = MeshInstance3D.new()
	shield.mesh = sph(1.9, 24, 14)
	shield.material_override = sm
	shield.position = Vector3(0, 0.8, 0)
	shield.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	shield.visible = false
	add_child(shield)
	if not ghost:
		_effects()

func _driver(ch: Dictionary) -> void:
	var d := Node3D.new()
	d.position = Vector3(0, 0.62, -0.32)
	body.add_child(d)
	driver = d
	var suit := m(Color.html(ch["kart"]).lightened(0.05), 0.55, 0.0, false, 0.25)
	var suit2 := m(Color(0.96, 0.96, 0.96), 0.5, 0.0, false, 0.2)
	var hm := m(Color.html(ch["head"]), 0.7, 0.0, false, 0.45)
	var snout := m(Color.html(ch["snout"]), 0.7, 0.0, false, 0.4)
	var white := m(Color(0.98, 0.98, 0.98), 0.08)
	var black := m(Color(0.02, 0.02, 0.02), 0.05)
	var glove := m(Color(0.95, 0.95, 0.95), 0.6)
	if ghost:
		for mt in [suit, suit2, hm, snout, white, black, glove]:
			mt.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mt.albedo_color = Color(0.5, 0.9, 1.0, 0.35)
	# racing suit torso with white collar and chest stripe
	part(cap(0.3, 0.8), suit, Vector3(0, 0.3, 0), Vector3(0.18, 0, 0), Vector3.ONE, d)
	part(box(0.14, 0.5, 0.04), suit2, Vector3(0, 0.32, 0.29), Vector3(0.18, 0, 0), Vector3.ONE, d)
	var collar := TorusMesh.new()
	collar.inner_radius = 0.14
	collar.outer_radius = 0.22
	part(collar, suit2, Vector3(0, 0.66, 0.03), Vector3.ZERO, Vector3(1, 0.6, 1), d)
	for s in [-1.0, 1.0]:
		# arms hang from a shoulder pivot so they can steer, wave and cheer
		var sh := Node3D.new()
		sh.position = Vector3(s * 0.27, 0.6, 0.08)
		d.add_child(sh)
		arms.append(sh)
		part(cap(0.1, 0.55), suit, Vector3(s * 0.27, 0.38, 0.3) - sh.position, Vector3(1.25, 0, s * -0.35), Vector3.ONE, sh)
		part(sph(0.1), glove, Vector3(s * 0.15, 0.25, 0.62) - sh.position, Vector3.ZERO, Vector3.ONE, sh)
	head = Node3D.new()
	head.position = Vector3(0, 1.1, 0.06)
	head.scale = Vector3.ONE * 1.5
	d.add_child(head)
	# dizzy stars shown after being hit
	stars = Node3D.new()
	stars.position = Vector3(0, 1.75, 0.06)
	stars.visible = false
	d.add_child(stars)
	for k in 4:
		var st := part(sph(0.08, 8, 5), emissive(Color(1.0, 0.85, 0.2), 3.0), Vector3(cos(k * TAU / 4.0) * 0.45, 0, sin(k * TAU / 4.0) * 0.45), Vector3.ZERO, Vector3(1, 1, 0.4), stars, false)
		st.rotation.y = k
	part(sph(0.34, 24, 16), hm, Vector3.ZERO, Vector3.ZERO, Vector3(1, 0.95, 1), head)
	var ears: String = ch["ears"]
	if ch.has("mask"):
		for s in [-1.0, 1.0]:
			part(sph(0.17), m(Color.html(ch["mask"]), 0.6), Vector3(s * 0.13, 0.05, 0.21), Vector3.ZERO, Vector3(1.15, 0.62, 0.6), head)
	if ears == "frog":
		for s in [-1.0, 1.0]:
			part(sph(0.14), hm, Vector3(s * 0.16, 0.26, 0.1), Vector3.ZERO, Vector3.ONE, head)
			part(sph(0.09), white, Vector3(s * 0.16, 0.3, 0.2), Vector3.ZERO, Vector3.ONE, head)
			part(sph(0.045), black, Vector3(s * 0.15, 0.31, 0.28), Vector3.ZERO, Vector3.ONE, head)
			part(sph(0.015), emissive(Color.WHITE, 2.0), Vector3(s * 0.14 + 0.02, 0.33, 0.315), Vector3.ZERO, Vector3.ONE, head, false)
		part(sph(0.22), snout, Vector3(0, -0.12, 0.17), Vector3.ZERO, Vector3(1.3, 0.5, 0.9), head)
		part(box(0.3, 0.025, 0.02), black, Vector3(0, -0.11, 0.37), Vector3(0, 0, 0.0), Vector3.ONE, head, false)
	else:
		var es: float = ch.get("eye", 1.0)
		for s in [-1.0, 1.0]:
			part(sph(0.085), white, Vector3(s * 0.115 * es, 0.07, 0.27), Vector3.ZERO, Vector3(1, 1.2, 0.9) * es, head)
			part(sph(0.045), black, Vector3(s * 0.11 * es, 0.07, 0.27 + 0.07 * es), Vector3.ZERO, Vector3(1, 1.15, 1) * es, head)
			part(sph(0.014), emissive(Color.WHITE, 2.0), Vector3(s * 0.1 * es + 0.02, 0.1, 0.28 + 0.1 * es), Vector3.ZERO, Vector3.ONE, head, false)
			# determined eyebrows
			part(box(0.12, 0.025, 0.03), m(Color.html(ch.get("mask", "2a1a10")).darkened(0.2), 0.6), Vector3(s * 0.12, 0.18, 0.3), Vector3(0, 0, s * 0.3), Vector3.ONE, head, false)
		if ch.has("beak"):
			part(sph(0.26), snout, Vector3(0, -0.06, 0.12), Vector3.ZERO, Vector3(1, 1, 0.8), head)
			part(cyl(0.001, 0.08, 0.24, 10), m(Color.html(ch["beak"]), 0.35), Vector3(0, -0.04, 0.42), Vector3(PI / 2, 0, 0), Vector3.ONE, head)
		elif ch.get("snout_long", false):
			# long muzzle (wolf, crocodile)
			part(sph(0.17), snout, Vector3(0, -0.1, 0.34), Vector3.ZERO, Vector3(1.0, 0.72, 1.9), head)
			part(sph(0.06), black, Vector3(0, -0.04, 0.64), Vector3.ZERO, Vector3(1.3, 0.8, 1), head)
			part(box(0.2, 0.02, 0.3), black, Vector3(0, -0.18, 0.42), Vector3.ZERO, Vector3.ONE, head, false)
			if ch.get("teeth", false):
				for k in 5:
					for s2 in [-1.0, 1.0]:
						part(cyl(0.022, 0.001, 0.06, 4), white, Vector3(s2 * 0.13, -0.17, 0.26 + k * 0.07), Vector3(PI, 0, 0), Vector3.ONE, head, false)
				for k in 4:
					part(cyl(0.001, 0.07, 0.12, 6), hm, Vector3(0, 0.12 - k * 0.07, -0.3 - k * 0.04), Vector3(-0.9, 0, 0), Vector3.ONE, head)
		else:
			part(sph(0.15), snout, Vector3(0, -0.09, 0.25), Vector3.ZERO, Vector3(1.15, 0.8, 1), head)
			part(sph(0.055), black, Vector3(0, -0.04, 0.38), Vector3.ZERO, Vector3(1.2, 0.85, 1), head)
			part(box(0.12, 0.022, 0.02), black, Vector3(0, -0.16, 0.37), Vector3(0, 0, 0), Vector3.ONE, head, false)
		if ears == "pointy":
			for s in [-1.0, 1.0]:
				part(cyl(0.001, 0.12, 0.28, 12), hm, Vector3(s * 0.2, 0.31, -0.02), Vector3(0, 0, -s * 0.35), Vector3.ONE, head)
				if ch.has("ear_in"):
					part(cyl(0.001, 0.06, 0.15, 8), m(Color.html(ch["ear_in"]), 0.6), Vector3(s * 0.2, 0.3, 0.04), Vector3(0, 0, -s * 0.35), Vector3.ONE, head, false)
		elif ears == "tufts":
			for s in [-1.0, 1.0]:
				part(cyl(0.001, 0.08, 0.22, 8), hm, Vector3(s * 0.2, 0.3, 0.05), Vector3(0, 0, -s * 0.7), Vector3(1, 1, 0.6), head)
		elif ears == "round":
			for s in [-1.0, 1.0]:
				part(sph(0.115), hm, Vector3(s * 0.23, 0.25, 0), Vector3.ZERO, Vector3(1, 1, 0.6), head)
				part(sph(0.06), snout, Vector3(s * 0.23, 0.25, 0.04), Vector3.ZERO, Vector3(1, 1, 0.4), head, false)
	# Distinct outlines read from both the garage and the chase camera.
	match ch["name"]:
		"Crocu":
			for ridge in 4:
				part(cyl(0.007, 0.075, 0.14, 5), snout, Vector3(0, 0.24 - ridge * 0.08, -0.18 - ridge * 0.043), Vector3(-0.65, 0, 0), Vector3.ONE, head)
		"Bufnița":
			for side in [-1, 1]:
				part(sph(0.17), snout, Vector3(side * 0.23, -0.02, -0.18), Vector3(0.42, 0, side * 0.4), Vector3(0.55, 1.15, 0.63), head)
		"Lupu":
			head.scale *= Vector3(0.98, 1.08, 1.13)
			for side in [-1, 1]:
				part(cyl(0.01, 0.12, 0.26, 7), snout, Vector3(side * 0.25, -0.12, -0.06), Vector3(0, 0, -side * 2.45), Vector3.ONE, head)
		"Ricu":
			head.scale *= Vector3(1.09, 0.96, 1.0)
			for side in [-1, 1]:
				part(cyl(0.008, 0.095, 0.22, 10), snout, Vector3(side * 0.28, -0.07, 0.02), Vector3(0, 0, -side * 1.9), Vector3.ONE, head)
		"Vulpița":
			head.scale *= Vector3(0.95, 1.07, 1.05)
			part(sph(0.23), hm, Vector3(0.22, 0.34, -0.47), Vector3(0.65, 0.2, -0.3), Vector3(0.74, 1.6, 0.85), d)
			part(sph(0.14), snout, Vector3(0.28, 0.55, -0.34), Vector3(0.65, 0, -0.3), Vector3(0.8, 1.28, 0.9), d)
		"Broscu":
			head.scale *= Vector3(1.17, 0.87, 1.02)
			for spot in [Vector3(-0.15, 0.14, -0.24), Vector3(0.12, 0.19, -0.22), Vector3(0.04, 0.04, -0.32)]:
				part(sph(0.065), snout, spot, Vector3.ZERO, Vector3(1, 0.8, 0.52), head, false)
		"Ursu":
			d.scale = Vector3(1.18, 1.05, 1.04)
			for side in [-1, 1]:
				part(sph(0.13), suit2, Vector3(side * 0.28, 0.5, 0.09), Vector3.ZERO, Vector3(1, 0.65, 1.2), d)
		"Pingo":
			head.scale *= Vector3(0.91, 1.12, 0.96)
			for side in [-1, 1]:
				part(sph(0.16), hm, Vector3(side * 0.32, 0.39, 0.13), Vector3(0.6, 0, side * 0.24), Vector3(0.48, 1.6, 0.75), d)
		"Pisi":
			for side in [-1, 1]:
				for row in 2:
					part(cyl(0.004, 0.012, 0.21, 6), hm, Vector3(side * 0.26, -0.09 + row * 0.045, 0.21), Vector3(0, 0, side * (1.42 + row * 0.32)), Vector3.ONE, head, false)
	if ch["name"] == "Ricu":
		# aviator goggles pushed up on the forehead
		var strap := TorusMesh.new()
		strap.inner_radius = 0.33
		strap.outer_radius = 0.36
		part(strap, m(Color(0.35, 0.22, 0.12), 0.6), Vector3(0, 0.17, 0), Vector3(-0.35, 0, 0), Vector3(1, 1, 1.02), head, false)
		for s in [-1.0, 1.0]:
			part(cyl(0.08, 0.08, 0.06, 16), m(Color(0.75, 0.6, 0.3), 0.2, 1.0), Vector3(s * 0.11, 0.25, 0.27), Vector3(1.1, 0, 0), Vector3.ONE, head, false)
			var lens := part(cyl(0.065, 0.065, 0.065, 16), m(Color(1.0, 0.65, 0.2), 0.05, 0.2), Vector3(s * 0.11, 0.255, 0.275), Vector3(1.1, 0, 0), Vector3.ONE, head, false)
			lens.material_override.emission_enabled = true
			lens.material_override.emission = Color(1.0, 0.5, 0.1)
			lens.material_override.emission_energy_multiplier = 0.4
		for k in 4:
			part(sph(0.12 - k * 0.012), m(Color.html("30323b") if k % 2 else Color.html("8d8f9c"), 0.7, 0.0, false, 0.4), Vector3(0.28, 0.2 + k * 0.08, -0.38 - k * 0.1), Vector3.ZERO, Vector3.ONE, d)
	elif ch["name"] == "Vulpița":
		var scarf := TorusMesh.new()
		scarf.inner_radius = 0.16
		scarf.outer_radius = 0.24
		part(scarf, m(Color(1.0, 0.85, 0.2), 0.6), Vector3(0, 0.7, 0.02), Vector3.ZERO, Vector3(1, 0.7, 1), d)
		part(box(0.12, 0.04, 0.5), m(Color(1.0, 0.85, 0.2), 0.6), Vector3(0.12, 0.68, -0.3), Vector3(0.4, 0.3, 0), Vector3.ONE, d)
	elif ch["name"] == "Ursu":
		part(sph(0.36, 20, 10), m(Color(0.2, 0.55, 0.25), 0.5), Vector3(0, 0.2, -0.02), Vector3(0, 0, 0), Vector3(1.02, 0.55, 1.02), head)
		part(box(0.34, 0.04, 0.26), m(Color(0.2, 0.55, 0.25), 0.5), Vector3(0, 0.2, 0.36), Vector3(-0.15, 0, 0), Vector3.ONE, head)
	elif ch["name"] == "Pisi":
		var bow := m(Color(1.0, 0.3, 0.55), 0.4)
		for s in [-1.0, 1.0]:
			part(sph(0.07), bow, Vector3(0.14 + s * 0.08, 0.3, 0.1), Vector3.ZERO, Vector3(1, 0.7, 0.5), head)
	elif ch["name"] == "Lupu":
		var band := TorusMesh.new()
		band.inner_radius = 0.16
		band.outer_radius = 0.24
		part(band, m(Color(0.85, 0.12, 0.12), 0.6), Vector3(0, 0.7, 0.02), Vector3.ZERO, Vector3(1, 0.7, 1), d)
		part(box(0.18, 0.12, 0.04), m(Color(0.85, 0.12, 0.12), 0.6), Vector3(0, 0.62, 0.22), Vector3(0.3, 0, 0), Vector3.ONE, d)
	elif ch["name"] == "Bufnița":
		var rim := TorusMesh.new()
		rim.inner_radius = 0.1
		rim.outer_radius = 0.125
		for s in [-1.0, 1.0]:
			part(rim, m(Color(0.15, 0.1, 0.05), 0.3, 0.5), Vector3(s * 0.155, 0.07, 0.37), Vector3(PI / 2, 0, 0), Vector3.ONE, head, false)
	elif ch["name"] == "Crocu":
		part(sph(0.35, 18, 10), m(Color(0.95, 0.85, 0.2), 0.5), Vector3(0, 0.2, -0.05), Vector3.ZERO, Vector3(1.02, 0.5, 1.02), head)
		part(box(0.3, 0.04, 0.24), m(Color(0.95, 0.85, 0.2), 0.5), Vector3(0, 0.2, -0.36), Vector3(0.15, 0, 0), Vector3.ONE, head)
	elif ch["name"] == "Pingo":
		var hat := m(Color(0.9, 0.15, 0.2), 0.6)
		part(cyl(0.001, 0.22, 0.32, 16), hat, Vector3(0, 0.42, -0.03), Vector3(-0.2, 0, 0), Vector3.ONE, head)
		part(sph(0.07), m(Color.WHITE, 0.8), Vector3(0, 0.6, -0.08), Vector3.ZERO, Vector3.ONE, head)

func _effects() -> void:
	spark_mat = emissive(Color(1, 0.95, 0.7), 4.0)
	for s in [-1.0, 1.0]:
		var p := CPUParticles3D.new()
		p.emitting = false
		p.amount = 24
		p.lifetime = 0.35
		var q := BoxMesh.new()
		q.size = Vector3(0.06, 0.06, 0.18)
		q.material = spark_mat
		p.mesh = q
		p.direction = Vector3(0, 0.6, -1)
		p.spread = 35.0
		p.initial_velocity_min = 4.0
		p.initial_velocity_max = 8.0
		p.gravity = Vector3(0, -14, 0)
		p.position = Vector3(s * 0.85, 0.1, -0.9)
		p.local_coords = false
		body.add_child(p)
		sparks.append(p)
	smoke = CPUParticles3D.new()
	smoke.emitting = false
	smoke.amount = 20
	smoke.lifetime = 0.9
	var qm := QuadMesh.new()
	qm.size = Vector2(0.75, 0.75)
	var sm := StandardMaterial3D.new()
	sm.albedo_texture = load("res://assets/sprites/smoke.png")
	sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	sm.roughness = 1.0
	sm.disable_receive_shadows = true
	sm.vertex_color_use_as_albedo = true
	qm.material = sm
	smoke.mesh = qm
	smoke.position = Vector3(0, 0.25, -1.1)
	smoke.direction = Vector3(0, 0.5, -1)
	smoke.spread = 25.0
	smoke.initial_velocity_min = 1.0
	smoke.initial_velocity_max = 3.0
	smoke.gravity = Vector3(0, 1.0, 0)
	smoke.scale_amount_min = 0.6
	smoke.scale_amount_max = 1.6
	var grad := Gradient.new()
	grad.set_color(0, Color(0.92, 0.92, 0.95, 0.38))
	grad.set_color(1, Color(1, 1, 1, 0.0))
	smoke.color_ramp = grad
	smoke.local_coords = false
	body.add_child(smoke)
	fire = CPUParticles3D.new()
	fire.emitting = false
	fire.amount = 30
	fire.lifetime = 0.3
	# soft additive puffs instead of solid balls
	var fm := QuadMesh.new()
	fm.size = Vector2(0.34, 0.34)
	fire_mat = StandardMaterial3D.new()
	fire_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fire_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	fire_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fire_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	fire_mat.albedo_texture = load("res://assets/sprites/smoke.png")
	fire_mat.vertex_color_use_as_albedo = true
	fire_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	fire_mat.disable_receive_shadows = true
	fm.material = fire_mat
	fire.mesh = fm
	fire.position = Vector3(0, 0.68, -1.75)
	fire.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	fire.emission_box_extents = Vector3(0.3, 0.05, 0.05)
	fire.direction = Vector3(0, 0.2, -1)
	fire.spread = 15.0
	fire.initial_velocity_min = 3.0
	fire.initial_velocity_max = 6.0
	fire.gravity = Vector3(0, 2, 0)
	fire.scale_amount_min = 0.5
	fire.scale_amount_max = 1.4
	var fg := Gradient.new()
	fg.set_color(0, Color(1, 0.85, 0.45, 0.55))
	fg.set_color(1, Color(1, 0.25, 0.05, 0))
	fire.color_ramp = fg
	fire.local_coords = false
	body.add_child(fire)
	# bright sparks where the kart's side rubs a wall or barrier
	var scm := emissive(Color(1.0, 0.75, 0.3), 6.0)
	for sd in [-1.0, 1.0]:
		var sp := CPUParticles3D.new()
		sp.emitting = false
		sp.amount = 28
		sp.lifetime = 0.4
		var bm := BoxMesh.new()
		bm.size = Vector3(0.04, 0.04, 0.22)
		bm.material = scm
		sp.mesh = bm
		sp.position = Vector3(sd * 1.0, 0.35, 0.3)
		sp.direction = Vector3(sd * 0.4, 0.7, -1.0)
		sp.spread = 40.0
		sp.initial_velocity_min = 4.0
		sp.initial_velocity_max = 9.0
		sp.gravity = Vector3(0, -16, 0)
		sp.particle_flag_align_y = true
		sp.local_coords = false
		body.add_child(sp)
		scrape_sparks.append(sp)
	# light grit kicked up by the tyres when they run over the kerb
	kerb_dust = CPUParticles3D.new()
	kerb_dust.emitting = false
	kerb_dust.amount = 14
	kerb_dust.lifetime = 0.5
	var dq := QuadMesh.new()
	dq.size = Vector2(0.45, 0.45)
	dq.material = sm
	kerb_dust.mesh = dq
	kerb_dust.position = Vector3(0, 0.15, -0.8)
	kerb_dust.direction = Vector3(0, 0.6, -1)
	kerb_dust.spread = 30.0
	kerb_dust.initial_velocity_min = 1.0
	kerb_dust.initial_velocity_max = 2.5
	kerb_dust.gravity = Vector3(0, 0.5, 0)
	kerb_dust.scale_amount_min = 0.5
	kerb_dust.scale_amount_max = 1.2
	var dg := Gradient.new()
	dg.set_color(0, Color(0.95, 0.9, 0.8, 0.45))
	dg.set_color(1, Color(0.95, 0.9, 0.8, 0.0))
	kerb_dust.color_ramp = dg
	kerb_dust.local_coords = false
	body.add_child(kerb_dust)

const FIRE_COLS := [Color(1.0, 0.55, 0.1), Color(1.0, 0.28, 0.08), Color(1.0, 0.62, 0.12), Color(0.35, 0.8, 1.0)]

## exhaust fire colour by turbo tier: red, orange, blue (top tier)
func set_fire(lvl: int, on: bool) -> void:
	var c: Color = FIRE_COLS[clamp(lvl, 0, 3)]
	for f in flames:
		f.visible = on
		if on:
			var mt = f.material_override
			if mt is ShaderMaterial:
				mt.set_shader_parameter("col", c)
			f.scale = Vector3(1.0 + lvl * 0.15, (0.8 + randf() * 0.7) * (1.0 + lvl * 0.25), 1.0 + lvl * 0.15)
	if fire_mat:
		fire_mat.albedo_color = c

func set_spark_level(lv: int, on: bool) -> void:
	for p in sparks:
		p.emitting = on
	if spark_mat:
		var c := Color(1, 0.95, 0.7)
		if lv == 1:
			c = Color(0.3, 0.7, 1.0)
		elif lv >= 2:
			c = Color(1.0, 0.5, 0.1)
		spark_mat.albedo_color = c
		spark_mat.emission = c

## soft dark patch under the kart: grounds it even where sun shadows are off, far away or in tunnels
func add_blob() -> void:
	if _blob_mat == null:
		var g := Gradient.new()
		g.set_color(0, Color(0, 0, 0, 0.62))
		g.set_color(1, Color(0, 0, 0, 0.0))
		g.add_point(0.55, Color(0, 0, 0, 0.32))
		var gt := GradientTexture2D.new()
		gt.gradient = g
		gt.fill = GradientTexture2D.FILL_RADIAL
		gt.fill_from = Vector2(0.5, 0.5)
		gt.fill_to = Vector2(1.0, 0.5)
		gt.width = 64
		gt.height = 64
		_blob_mat = StandardMaterial3D.new()
		_blob_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_blob_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_blob_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		_blob_mat.albedo_texture = gt
		_blob_mat.render_priority = -1
	var pm := PlaneMesh.new()
	pm.size = Vector2(2.5, 3.7)
	blob = MeshInstance3D.new()
	blob.mesh = pm
	blob.material_override = _blob_mat
	blob.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	blob.position.y = 0.06
	add_child(blob)

## visible light cones from both headlights (every kart, night tracks only; no real light)
func add_beams() -> void:
	var mt := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = BEAM_SHADER
	mt.shader = sh
	for s in [-1.0, 1.0]:
		var cone := CylinderMesh.new()
		cone.top_radius = 0.08
		cone.bottom_radius = 1.6
		cone.height = 9.0
		cone.radial_segments = 14
		cone.rings = 1
		cone.cap_top = false
		cone.cap_bottom = false
		# the cone's narrow end sits at the lamp and it opens forward, tipped slightly down
		part(cone, mt, Vector3(s * 0.22, 0.43, 1.42) + Vector3(0, -0.45, 4.48), Vector3(-PI / 2 + 0.1, 0, 0), Vector3.ONE, null, false)

## a warm spotlight from the nose for night tracks (player only: one real light is cheap)
func add_headlights() -> void:
	headlight = SpotLight3D.new()
	headlight.position = Vector3(0, 0.75, 1.6)
	headlight.rotation = Vector3(-0.12, PI, 0)
	headlight.light_color = Color(1.0, 0.93, 0.8)
	headlight.light_energy = 5.0
	headlight.spot_range = 34.0
	headlight.spot_angle = 34.0
	headlight.spot_angle_attenuation = 0.8
	headlight.spot_attenuation = 0.6
	headlight.shadow_enabled = false
	headlight.light_specular = 0.4
	body.add_child(headlight)

## sparks on the side touching a border (side: -1 left, 1 right, 0 none)
func set_scrape(side: int) -> void:
	for i in scrape_sparks.size():
		scrape_sparks[i].emitting = side != 0 and (i == 0) == (side < 0)

func set_kerb_dust(side: int) -> void:
	if kerb_dust:
		kerb_dust.emitting = side != 0
		if side != 0:
			kerb_dust.position.x = side * 0.85
