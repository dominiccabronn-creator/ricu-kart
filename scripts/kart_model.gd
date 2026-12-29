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
var shield_mat: ShaderMaterial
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
var nitro_mat: StandardMaterial3D
var exhaust_glow_mat: StandardMaterial3D
var wheel_glow_mat: StandardMaterial3D
var boost_ring: MeshInstance3D
var boost_ring_mat: StandardMaterial3D
var boost_ring_t := 0.0
var paint_shader_mat: ShaderMaterial
var boost_flash_t := 0.0
var steering_wheel: Node3D
var aero_trails: Array[MeshInstance3D] = []
var aero_mat: ShaderMaterial
var aero_amt := 0.0
var _gl_compat := false
static var _shared_shaders := {}

static func _get_shader(key: String, code: String) -> Shader:
	if not _shared_shaders.has(key):
		var sh := Shader.new()
		sh.code = code
		_shared_shaders[key] = sh
	return _shared_shaders[key]

const AERO_SHADER := """
shader_type spatial;
render_mode blend_add, unshaded, depth_draw_never, cull_disabled, shadows_disabled;
uniform vec4 col : source_color = vec4(0.75, 0.94, 1.0, 1.0);
uniform float amt = 0.0;
varying float ly;
void vertex() {
	ly = VERTEX.y;
	float u = clamp(0.5 - VERTEX.y / 3.2, 0.0, 1.0);
	VERTEX.x += sin(TIME * 22.0 + u * 7.0) * 0.045 * u;
	VERTEX.z += cos(TIME * 19.0 + u * 6.0) * 0.03 * u;
}
void fragment() {
	float u = clamp(0.5 - ly / 3.2, 0.0, 1.0);
	float pulse = 0.78 + 0.22 * sin(u * 14.0 - TIME * 28.0);
	ALBEDO = col.rgb * pulse;
	ALPHA = (1.0 - u) * (1.0 - u) * amt * 0.62;
}
"""

const SHIELD_SHADER := """
shader_type spatial;
render_mode blend_add, unshaded, depth_draw_never, cull_back;
uniform vec4 col : source_color = vec4(0.25, 0.95, 0.85, 1.0);
varying vec3 lp;
void vertex() { lp = NORMAL; }
void fragment() {
	float f = pow(1.0 - clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0), 2.1);
	// scrolling Crash Nitro Kart style energy-grid bands
	vec2 gp = vec2(atan(lp.z, lp.x) * 3.5, lp.y * 5.0 + TIME * 1.4);
	float hex_a = abs(sin(gp.x * 2.0 + gp.y * 2.5));
	float hex_b = abs(sin(gp.x * 2.0 - gp.y * 2.5));
	float grid = smoothstep(0.86, 0.98, max(hex_a, hex_b));
	float scan = 0.5 + 0.5 * sin(lp.y * 14.0 - TIME * 6.5);
	float pulse = 0.85 + 0.15 * sin(TIME * 8.0);
	ALBEDO = col.rgb * (0.28 + f * 2.0 + grid * 0.55 + scan * 0.18) * pulse;
	ALPHA = clamp(0.14 + f * 0.78 + grid * 0.22, 0.0, 0.95);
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

## CNK-style roaring nitro exhaust flame: white-hot core, flickering plasma edges, vivid boost tiers
const FLAME_SHADER := """
shader_type spatial;
render_mode blend_add, unshaded, depth_draw_never, cull_disabled, shadows_disabled;
uniform vec4 col : source_color = vec4(1.0, 0.5, 0.1, 1.0);
uniform float gain = 2.1;
varying float ly;
varying vec3 ln;
void vertex() {
	ly = VERTEX.y;
	ln = NORMAL;
	float tip = clamp(VERTEX.y / 0.85 + 0.5, 0.0, 1.0);
	VERTEX.x += sin(TIME * 48.0 + tip * 9.0) * 0.03 * tip;
	VERTEX.z += cos(TIME * 41.0 + tip * 8.0) * 0.03 * tip;
}
void fragment() {
	float t = clamp(ly / 0.85 + 0.5, 0.0, 1.0);
	float edge = pow(clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0), 1.25);
	float flick = 0.78 + 0.22 * sin(TIME * 62.0 + t * 20.0) * sin(TIME * 27.0);
	float bands = 0.85 + 0.15 * sin(t * 24.0 - TIME * 42.0);
	vec3 hot = mix(vec3(1.0, 0.98, 0.88), col.rgb * 1.25, smoothstep(0.0, 0.28, t));
	vec3 c = mix(hot, col.rgb * 0.9, smoothstep(0.35, 0.95, t));
	ALBEDO = c * gain * flick * bands;
	ALPHA = clamp(edge * edge * (1.0 - t) * (1.0 - t * 0.85) * 1.45, 0.0, 1.0);
}
"""

const PAINT_SHADER := """
shader_type spatial;
uniform vec4 base : source_color;
uniform vec4 stripe : source_color;
uniform vec4 accent : source_color;
uniform vec4 trim_hi : source_color = vec4(1.0, 0.86, 0.22, 1.0);
uniform float boost_flash = 0.0;
uniform vec4 flash_col : source_color = vec4(1.0, 0.72, 0.18, 1.0);
varying vec3 lp;
varying float wn_y;
void vertex() {
	lp = VERTEX;
	wn_y = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz).y;
}
void fragment() {
	float ax = abs(lp.x);
	// bold twin CNK hood/chassis stripes with golden pin-stripe edge
	float st = step(0.055, ax) * step(ax, 0.145) * step(0.46, lp.y);
	float pin = step(0.145, ax) * step(ax, 0.175) * step(0.46, lp.y);
	// checkered racing band along the lower flank
	float band = step(0.28, lp.y) * step(lp.y, 0.37) * step(0.35, ax);
	float chk = mod(floor(lp.z * 7.0) + floor(lp.y * 22.0), 2.0);
	float low = smoothstep(0.29, 0.26, lp.y);
	vec3 c = mix(base.rgb, stripe.rgb, st);
	c = mix(c, trim_hi.rgb, pin * 0.9);
	c = mix(c, mix(vec3(0.08, 0.08, 0.1), vec3(0.98, 0.98, 0.98), chk), band * 0.85);
	c = mix(c, accent.rgb, low * 0.9);
	// cool sky hemisphere tint + stylized cartoon Fresnel rim pop against every track
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.6);
	float sky_up = clamp(wn_y * 0.5 + 0.5, 0.0, 1.0);
	c += vec3(0.04, 0.07, 0.12) * sky_up * (0.4 + fres * 0.8);
	ALBEDO = mix(c * (1.0 + fres * 0.20), flash_col.rgb, boost_flash * 0.25);
	EMISSION = flash_col.rgb * boost_flash * (0.35 + fres * 0.95);
	METALLIC = 0.38;
	ROUGHNESS = 0.15;
	CLEARCOAT = 1.0;
	CLEARCOAT_ROUGHNESS = 0.025;
	RIM = 0.58;
	RIM_TINT = 0.42;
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
		mt.clearcoat_roughness = 0.07
	if rim > 0.0:
		mt.rim_enabled = true
		mt.rim = rim
		mt.rim_tint = 0.55
	return mt

static func paint_mat(base: Color) -> ShaderMaterial:
	var mt := ShaderMaterial.new()
	mt.shader = _get_shader("paint", PAINT_SHADER)
	mt.set_shader_parameter("base", base)
	mt.set_shader_parameter("stripe", Color(0.98, 0.98, 0.98) if base.get_luminance() < 0.72 else Color(0.12, 0.13, 0.18))
	mt.set_shader_parameter("accent", base.darkened(0.55))
	mt.set_shader_parameter("trim_hi", Color.html("ffcf3a") if base.h < 0.08 or base.h > 0.22 else Color(0.98, 0.98, 0.98))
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
	_gl_compat = RenderingServer.get_current_rendering_method() == "gl_compatibility"
	body = Node3D.new()
	add_child(body)
	var kc := Color.html(ch["kart"])
	var dark := m(Color(0.09, 0.1, 0.13), 0.4, 0.35)
	var carbon := m(Color(0.06, 0.065, 0.08), 0.28, 0.55, true)
	var chrome := m(Color(0.92, 0.94, 0.98), 0.07, 1.0)
	var rubber := m(Color(0.055, 0.055, 0.065), 0.88)
	var gold := m(Color(1.0, 0.8, 0.24), 0.16, 1.0)
	var seat := m(Color(0.16, 0.14, 0.15), 0.55)
	var paint_m: Material = paint_mat(kc)
	if not ghost and paint_m is ShaderMaterial:
		paint_shader_mat = paint_m as ShaderMaterial
	var trim := m(kc.darkened(0.2), 0.22, 0.42, true, 0.45)
	var side_stripe := m(kc.lightened(0.2), 0.35, 0.15, true, 0.35)
	if ghost:
		var gm := m(Color(0.5, 0.9, 1.0, 0.35), 0.3)
		gm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		gm.emission_enabled = true
		gm.emission = Color(0.2, 0.6, 1.0)
		paint_m = gm
		dark = gm; carbon = gm; chrome = gm; rubber = gm; gold = gm; seat = gm; trim = gm; side_stripe = gm
	paint = trim
	# chunky Crash Nitro Kart sculpted monocoque shell (wider & punchier silhouette)
	var shell := loft([[-1.25, 0.52, 0.3, 0.64], [-0.88, 0.66, 0.24, 0.7], [-0.3, 0.72, 0.22, 0.6], [0.28, 0.68, 0.22, 0.63], [0.8, 0.56, 0.24, 0.63], [1.24, 0.42, 0.26, 0.55], [1.52, 0.28, 0.29, 0.46], [1.68, 0.14, 0.33, 0.4]], 20, 2.4)
	part(shell, paint_m, Vector3.ZERO)
	part(box(1.46, 0.1, 2.3), carbon, Vector3(0, 0.22, 0.06))
	# chunky side pods + iconic CNK tubular wrap-around crash bars + intakes
	for s in [-1.0, 1.0]:
		var pod := loft([[-0.8, 0.18, 0.24, 0.54], [-0.32, 0.23, 0.22, 0.58], [0.32, 0.23, 0.22, 0.55], [0.74, 0.14, 0.25, 0.46]], 14)
		part(pod, paint_m, Vector3(s * 0.67, 0.0, -0.08))
		part(box(0.06, 0.16, 0.34), carbon, Vector3(s * 0.88, 0.39, 0.46))
		# side crash-bar rail (signature arcade kart look)
		part(cyl(0.048, 0.048, 1.18, 10), chrome, Vector3(s * 0.94, 0.28, -0.05), Vector3(PI / 2, 0, 0))
		part(sph(0.052, 8, 6), chrome, Vector3(s * 0.94, 0.28, 0.54))
		part(sph(0.052, 8, 6), chrome, Vector3(s * 0.94, 0.28, -0.64))
		var side := Label3D.new()
		side.text = str(number)
		side.font = Game.title_font
		side.font_size = 52
		side.outline_size = 12
		side.pixel_size = 0.0062
		side.position = Vector3(s * 0.91, 0.44, -0.12)
		side.rotation.y = s * PI / 2
		side.outline_modulate = Color(0.08, 0.08, 0.1)
		if not ghost:
			body.add_child(side)
	# chunky front wing, twin chrome bull-bar bumpers & recessed headlights
	part(box(1.78, 0.08, 0.4), trim, Vector3(0, 0.27, 1.52), Vector3(-0.07, 0, 0))
	for s in [-1.0, 1.0]:
		part(box(0.08, 0.3, 0.46), paint_m, Vector3(s * 0.9, 0.36, 1.52))
		part(cyl(0.095, 0.095, 0.08, 14), chrome, Vector3(s * 0.26, 0.45, 1.43), Vector3(PI / 2, 0, 0), Vector3(1, 1, 0.85))
		part(sph(0.078, 10, 6), emissive(Color(1.0, 0.96, 0.82), 2.8), Vector3(s * 0.26, 0.45, 1.47), Vector3.ZERO, Vector3(1, 0.78, 0.5), null, false)
	part(cyl(0.085, 0.085, 1.58, 12), chrome, Vector3(0, 0.26, 1.76), Vector3(0, 0, PI / 2))
	part(cyl(0.055, 0.055, 1.15, 10), chrome, Vector3(0, 0.4, 1.7), Vector3(0, 0, PI / 2))
	var num := Label3D.new()
	num.text = str(number)
	num.font = Game.title_font
	num.font_size = 68
	num.outline_size = 14
	num.pixel_size = 0.0062
	num.position = Vector3(0, 0.66, 0.95)
	num.rotation = Vector3(-1.2, 0, 0)
	num.outline_modulate = Color(0.08, 0.08, 0.1)
	if not ghost:
		body.add_child(num)
	# heavy axles / suspension wishbones
	for z in [0.84, -0.82]:
		part(cyl(0.05, 0.05, 1.72, 8), chrome, Vector3(0, 0.36, z), Vector3(0, 0, PI / 2))
	# cockpit, bucket seat & rotatable steering wheel pivot
	part(box(0.76, 0.64, 0.2), seat, Vector3(0, 0.76, -0.55), Vector3(-0.28, 0, 0))
	part(box(0.74, 0.14, 0.52), seat, Vector3(0, 0.5, -0.32))
	var sw_col := Node3D.new()
	sw_col.position = Vector3(0, 0.87, 0.34)
	sw_col.rotation = Vector3(-0.9, 0, 0)
	body.add_child(sw_col)
	steering_wheel = Node3D.new()
	sw_col.add_child(steering_wheel)
	var sw := TorusMesh.new()
	sw.inner_radius = 0.13
	sw.outer_radius = 0.19
	sw.rings = 16
	part(sw, dark, Vector3.ZERO, Vector3.ZERO, Vector3.ONE, steering_wheel, false)
	part(box(0.28, 0.025, 0.035), chrome, Vector3.ZERO, Vector3.ZERO, Vector3.ONE, steering_wheel, false)
	part(box(0.045, 0.04, 0.055), trim, Vector3(0, 0, 0.16), Vector3.ZERO, Vector3.ONE, steering_wheel, false)
	part(cyl(0.03, 0.03, 0.42, 6), chrome, Vector3(0, 0.7, 0.46), Vector3(-0.9, 0, 0))
	# CNK turbo engine bay: blower intake, twin glowing nitro canisters & flared angled rocket exhausts
	part(box(0.84, 0.42, 0.56), carbon, Vector3(0, 0.62, -1.02))
	for k in 4:
		part(cyl(0.075, 0.075, 0.4, 10), chrome, Vector3(-0.225 + k * 0.15, 0.84, -1.02), Vector3(0.28, 0, 0))
	# central supercharger scoop
	part(cyl(0.16, 0.22, 0.26, 14), chrome, Vector3(0, 0.92, -0.78))
	part(box(0.28, 0.12, 0.24), trim, Vector3(0, 1.04, -0.76), Vector3(0.15, 0, 0))
	nitro_mat = emissive(Color(0.22, 0.92, 1.0), 1.0 if _gl_compat else 1.8) if not ghost else dark
	exhaust_glow_mat = emissive(Color(1.0, 0.55, 0.15), 0.35) if not ghost else dark
	wheel_glow_mat = emissive(Color(1.0, 0.78, 0.2), 0.2) if not ghost else gold
	# twin glowing nitro vials flanking the engine bay
	for s in [-1.0, 1.0]:
		part(cyl(0.095, 0.095, 0.36, 12), nitro_mat, Vector3(s * 0.42, 0.82, -0.92), Vector3(0.25, 0, -s * 0.18), Vector3.ONE, null, false)
		part(cyl(0.105, 0.105, 0.06, 12), gold, Vector3(s * 0.44, 0.98, -0.87), Vector3(0.25, 0, -s * 0.18))
		part(cyl(0.105, 0.105, 0.06, 12), gold, Vector3(s * 0.4, 0.66, -0.97), Vector3(0.25, 0, -s * 0.18))
	var flame_m := ShaderMaterial.new()
	flame_m.shader = _get_shader("flame", FLAME_SHADER)
	if _gl_compat:
		flame_m.set_shader_parameter("gain", 0.95)
	for s in [-1.0, 1.0]:
		# chunky V-angled megaphone rocket exhausts (signature CNK rear silhouette!)
		var pipe_rot := Vector3(PI / 2 - 0.24, -s * 0.12, 0)
		part(cyl(0.145, 0.09, 0.72, 14), chrome, Vector3(s * 0.34, 0.74, -1.44), pipe_rot)
		# brass collar ring & glowing inner nozzle core
		var lip := TorusMesh.new()
		lip.inner_radius = 0.12
		lip.outer_radius = 0.165
		lip.rings = 16
		lip.ring_segments = 8
		part(lip, gold, Vector3(s * 0.38, 0.82, -1.76), Vector3(PI / 2 - 0.24, -s * 0.12, 0))
		part(cyl(0.115, 0.115, 0.06, 12), exhaust_glow_mat, Vector3(s * 0.38, 0.81, -1.73), pipe_rot, Vector3.ONE, null, false)
		var fl := part(cyl(0.025, 0.21, 0.88, 14), flame_m, Vector3(s * 0.43, 0.9, -2.14), Vector3(-PI / 2 - 0.24, -s * 0.12, 0), Vector3.ONE, null, false)
		fl.visible = false
		flames.append(fl)
		var core := MeshInstance3D.new()
		core.mesh = cyl(0.001, 0.095, 0.52, 8)
		core.material_override = emissive(Color(1.0, 0.97, 0.72), 4.0 if _gl_compat else 7.5)
		core.position = Vector3(0, -0.06, 0)
		fl.add_child(core)
	if not ghost:
		tail_light = emissive(Color.html("ff3828"), 0.55)
		for side in [-1.0, 1.0]:
			part(box(0.38, 0.09, 0.065), tail_light, Vector3(side * 0.56, 1.24, -1.44), Vector3.ZERO, Vector3.ONE, null, false)
		# expanding nitro boost shockwave ring behind exhausts
		var brm := TorusMesh.new()
		brm.inner_radius = 0.42
		brm.outer_radius = 0.54
		brm.rings = 24
		brm.ring_segments = 8
		boost_ring_mat = emissive(Color(1.0, 0.72, 0.2), 2.0 if _gl_compat else 4.0)
		boost_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		boost_ring_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		boost_ring_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		boost_ring = part(brm, boost_ring_mat, Vector3(0, 0.8, -1.9), Vector3(PI / 2, 0, 0), Vector3.ONE, null, false)
		boost_ring.visible = false
	# chunky stylized rear spoiler wing
	part(box(1.74, 0.09, 0.48), trim, Vector3(0, 1.28, -1.2), Vector3(0.16, 0, 0))
	part(box(1.48, 0.06, 0.22), carbon, Vector3(0, 1.12, -1.34), Vector3(0.3, 0, 0))
	if not ghost:
		aero_mat = ShaderMaterial.new()
		aero_mat.shader = _get_shader("aero", AERO_SHADER)
	var trail_mesh := cyl(0.065, 0.006, 3.2, 8)
	for s in [-1.0, 1.0]:
		part(box(0.065, 0.48, 0.62), paint_m, Vector3(s * 0.88, 1.16, -1.2))
		part(box(0.08, 0.46, 0.08), carbon, Vector3(s * 0.34, 1.02, -1.12))
		if not ghost:
			var tr_mi := part(trail_mesh, aero_mat, Vector3(s * 0.88, 1.34, -2.95), Vector3(PI / 2, 0, 0), Vector3.ONE, null, false)
			tr_mi.visible = false
			aero_trails.append(tr_mi)
	part(cyl(0.08, 0.08, 1.5, 12), chrome, Vector3(0, 0.32, -1.38), Vector3(0, 0, PI / 2))
	# chunky CNK wheels: wide treads, kart-colored racing sidewall rings, metallic star rims & glowing hubs
	for w in [[-1.0, 0.84, true], [1.0, 0.84, true], [-1.0, -0.82, false], [1.0, -0.82, false]]:
		var piv := Node3D.new()
		var front: bool = w[2]
		var r := 0.37 if front else 0.44
		var wd := 0.34 if front else 0.46
		piv.position = Vector3(w[0] * (0.87 if front else 0.93), r, w[1])
		body.add_child(piv)
		var spin := Node3D.new()
		piv.add_child(spin)
		var tyre := TorusMesh.new()
		tyre.inner_radius = r * 0.48
		tyre.outer_radius = r
		tyre.rings = 28
		tyre.ring_segments = 12
		part(tyre, rubber, Vector3.ZERO, Vector3(0, 0, PI / 2), Vector3(1.0, wd / (r * 0.52), 1.0), spin)
		# bright CNK colored sidewall trim ring on outer face
		var swr := TorusMesh.new()
		swr.inner_radius = r * 0.56
		swr.outer_radius = r * 0.67
		swr.rings = 24
		swr.ring_segments = 8
		part(swr, side_stripe, Vector3(w[0] * wd * 0.42, 0, 0), Vector3(0, 0, PI / 2), Vector3(1.0, 0.32, 1.0), spin, false)
		part(cyl(r * 0.56, r * 0.56, wd * 0.92, 20), gold, Vector3.ZERO, Vector3(0, 0, PI / 2), Vector3.ONE, spin)
		for k in 5:
			part(box(wd * 0.98, 0.06, r * 1.02), chrome, Vector3.ZERO, Vector3(k * TAU / 5.0, 0, 0), Vector3.ONE, spin, false)
		# outer hubcap: rear hubs glow hot while charging a slide boost
		part(sph(r * 0.22, 10, 6), chrome if front else wheel_glow_mat, Vector3(w[0] * wd * 0.5, 0, 0), Vector3.ZERO, Vector3(0.55, 1, 1), spin, false)
		all_wheels.append(spin)
		if front:
			front_wheels.append(piv)
	_driver(ch)
	# CNK hex-energy shield bubble
	shield_mat = ShaderMaterial.new()
	shield_mat.shader = _get_shader("shield", SHIELD_SHADER)
	shield = MeshInstance3D.new()
	shield.mesh = sph(2.05, 26, 16)
	shield.material_override = shield_mat
	shield.position = Vector3(0, 0.86, 0)
	shield.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	shield.visible = false
	add_child(shield)
	if not ghost:
		_effects()

func _driver(ch: Dictionary) -> void:
	var d := Node3D.new()
	d.position = Vector3(0, 0.64, -0.32)
	body.add_child(d)
	driver = d
	var suit := m(Color.html(ch["kart"]).lightened(0.06), 0.5, 0.0, false, 0.4)
	var suit2 := m(Color(0.97, 0.97, 0.98), 0.45, 0.0, false, 0.3)
	var hm := m(Color.html(ch["head"]), 0.65, 0.0, false, 0.58)
	var snout := m(Color.html(ch["snout"]), 0.65, 0.0, false, 0.5)
	var white := m(Color(0.99, 0.99, 1.0), 0.06)
	var iris := m(Color.html(ch["kart"]).lightened(0.12), 0.08)
	var black := m(Color(0.02, 0.02, 0.03), 0.04)
	var glove := m(Color(0.97, 0.97, 0.97), 0.55, 0.0, false, 0.3)
	if ghost:
		for mt in [suit, suit2, hm, snout, white, iris, black, glove]:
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
	head.position = Vector3(0, 1.12, 0.06)
	head.scale = Vector3.ONE * 1.55
	d.add_child(head)
	# dizzy stars shown after being hit
	stars = Node3D.new()
	stars.position = Vector3(0, 1.8, 0.06)
	stars.visible = false
	d.add_child(stars)
	for k in 4:
		var st := part(sph(0.085, 8, 5), emissive(Color(1.0, 0.88, 0.2), 3.2), Vector3(cos(k * TAU / 4.0) * 0.46, 0, sin(k * TAU / 4.0) * 0.46), Vector3.ZERO, Vector3(1, 1, 0.4), stars, false)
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
			part(sph(0.058), iris, Vector3(s * 0.155, 0.305, 0.265), Vector3.ZERO, Vector3.ONE, head)
			part(sph(0.04), black, Vector3(s * 0.15, 0.31, 0.285), Vector3.ZERO, Vector3.ONE, head)
			part(sph(0.017), emissive(Color.WHITE, 2.2), Vector3(s * 0.14 + 0.02, 0.33, 0.32), Vector3.ZERO, Vector3.ONE, head, false)
		part(sph(0.22), snout, Vector3(0, -0.12, 0.17), Vector3.ZERO, Vector3(1.3, 0.5, 0.9), head)
		part(box(0.3, 0.025, 0.02), black, Vector3(0, -0.11, 0.37), Vector3(0, 0, 0.0), Vector3.ONE, head, false)
	else:
		var es: float = ch.get("eye", 1.0)
		for s in [-1.0, 1.0]:
			part(sph(0.088), white, Vector3(s * 0.115 * es, 0.07, 0.27), Vector3.ZERO, Vector3(1, 1.22, 0.9) * es, head)
			part(sph(0.058), iris, Vector3(s * 0.112 * es, 0.07, 0.27 + 0.055 * es), Vector3.ZERO, Vector3(1, 1.15, 0.95) * es, head)
			part(sph(0.04), black, Vector3(s * 0.11 * es, 0.07, 0.27 + 0.076 * es), Vector3.ZERO, Vector3(1, 1.15, 1) * es, head)
			part(sph(0.016), emissive(Color.WHITE, 2.2), Vector3(s * 0.1 * es + 0.02, 0.105, 0.285 + 0.1 * es), Vector3.ZERO, Vector3.ONE, head, false)
			# determined eyebrows
			part(box(0.125, 0.028, 0.032), m(Color.html(ch.get("mask", "2a1a10")).darkened(0.2), 0.6), Vector3(s * 0.12, 0.185, 0.3), Vector3(0, 0, s * 0.3), Vector3.ONE, head, false)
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
		var helm_u := m(Color(0.2, 0.58, 0.26), 0.18, 0.12, true, 0.35)
		part(sph(0.36, 20, 10), helm_u, Vector3(0, 0.2, -0.02), Vector3(0, 0, 0), Vector3(1.02, 0.55, 1.02), head)
		part(box(0.34, 0.04, 0.26), helm_u, Vector3(0, 0.2, 0.36), Vector3(-0.15, 0, 0), Vector3.ONE, head)
	elif ch["name"] == "Pisi":
		var bow := m(Color(1.0, 0.3, 0.55), 0.24, 0.05, true, 0.3)
		for s in [-1.0, 1.0]:
			part(sph(0.07), bow, Vector3(0.14 + s * 0.08, 0.3, 0.1), Vector3.ZERO, Vector3(1, 0.7, 0.5), head)
	elif ch["name"] == "Lupu":
		var band := TorusMesh.new()
		band.inner_radius = 0.16
		band.outer_radius = 0.24
		part(band, m(Color(0.85, 0.12, 0.12), 0.55), Vector3(0, 0.7, 0.02), Vector3.ZERO, Vector3(1, 0.7, 1), d)
		part(box(0.18, 0.12, 0.04), m(Color(0.85, 0.12, 0.12), 0.55), Vector3(0, 0.62, 0.22), Vector3(0.3, 0, 0), Vector3.ONE, d)
	elif ch["name"] == "Bufnița":
		var rim := TorusMesh.new()
		rim.inner_radius = 0.1
		rim.outer_radius = 0.125
		var rim_mt := m(Color(0.22, 0.16, 0.08), 0.18, 0.75, true)
		for s in [-1.0, 1.0]:
			part(rim, rim_mt, Vector3(s * 0.155, 0.07, 0.37), Vector3(PI / 2, 0, 0), Vector3.ONE, head, false)
	elif ch["name"] == "Crocu":
		var helm_c := m(Color(0.98, 0.86, 0.18), 0.18, 0.12, true, 0.35)
		part(sph(0.35, 18, 10), helm_c, Vector3(0, 0.2, -0.05), Vector3.ZERO, Vector3(1.02, 0.5, 1.02), head)
		part(box(0.3, 0.04, 0.24), helm_c, Vector3(0, 0.2, -0.36), Vector3(0.15, 0, 0), Vector3.ONE, head)
	elif ch["name"] == "Pingo":
		var hat := m(Color(0.92, 0.16, 0.22), 0.38, 0.0, true, 0.3)
		part(cyl(0.001, 0.22, 0.32, 16), hat, Vector3(0, 0.42, -0.03), Vector3(-0.2, 0, 0), Vector3.ONE, head)
		part(sph(0.07), m(Color.WHITE, 0.75), Vector3(0, 0.6, -0.08), Vector3.ZERO, Vector3.ONE, head)

func _effects() -> void:
	spark_mat = emissive(VisualFx.SPARK_TIER_0, 2.2 if _gl_compat else 4.6)
	for s in [-1.0, 1.0]:
		var p := CPUParticles3D.new()
		p.emitting = false
		p.amount = 30
		p.lifetime = 0.38
		var q := BoxMesh.new()
		q.size = Vector3(0.05, 0.05, 0.26)
		q.material = spark_mat
		p.mesh = q
		p.direction = Vector3(0, 0.6, -1)
		p.spread = 35.0
		p.initial_velocity_min = 5.0
		p.initial_velocity_max = 10.0
		p.gravity = Vector3(0, -14, 0)
		p.particle_flag_align_y = true
		p.position = Vector3(s * 0.92, 0.12, -0.88)
		p.local_coords = false
		body.add_child(p)
		sparks.append(p)
	var smoke_tex: Texture2D = load("res://assets/sprites/smoke.png")
	smoke = CPUParticles3D.new()
	smoke.emitting = false
	smoke.amount = 24
	smoke.lifetime = 0.85
	var qm := QuadMesh.new()
	qm.size = Vector2(0.82, 0.82)
	var sm := StandardMaterial3D.new()
	sm.albedo_texture = smoke_tex
	sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	sm.roughness = 1.0
	sm.disable_receive_shadows = true
	sm.vertex_color_use_as_albedo = true
	qm.material = sm
	smoke.mesh = qm
	smoke.position = Vector3(0, 0.22, -0.95)
	smoke.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	smoke.emission_box_extents = Vector3(0.76, 0.06, 0.14)
	smoke.direction = Vector3(0, 0.45, -1)
	smoke.spread = 28.0
	smoke.initial_velocity_min = 1.2
	smoke.initial_velocity_max = 3.2
	smoke.gravity = Vector3(0, 1.1, 0)
	smoke.scale_amount_min = 0.55
	smoke.scale_amount_max = 1.55
	var grad := Gradient.new()
	grad.set_color(0, Color(0.95, 0.95, 0.98, 0.46))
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
	fm.size = Vector2(0.4, 0.4)
	fire_mat = StandardMaterial3D.new()
	fire_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fire_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	fire_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fire_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	fire_mat.albedo_texture = smoke_tex
	fire_mat.vertex_color_use_as_albedo = true
	fire_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	fire_mat.disable_receive_shadows = true
	fm.material = fire_mat
	fire.mesh = fm
	fire.position = Vector3(0, 0.86, -2.02)
	fire.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	fire.emission_box_extents = Vector3(0.42, 0.06, 0.06)
	fire.direction = Vector3(0, 0.24, -1)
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
	var scm := emissive(Color(1.0, 0.75, 0.3), 2.6 if _gl_compat else 5.5)
	for sd in [-1.0, 1.0]:
		var sp := CPUParticles3D.new()
		sp.emitting = false
		sp.amount = 24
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
	# surface-aware grit/dust/spray kicked up by the tyres on kerbs & track edges
	kerb_dust = CPUParticles3D.new()
	kerb_dust.emitting = false
	kerb_dust.amount = 16
	kerb_dust.lifetime = 0.52
	var dq := QuadMesh.new()
	dq.size = Vector2(0.48, 0.48)
	dq.material = sm
	kerb_dust.mesh = dq
	kerb_dust.position = Vector3(0, 0.16, -0.82)
	kerb_dust.direction = Vector3(0, 0.65, -1)
	kerb_dust.spread = 32.0
	kerb_dust.initial_velocity_min = 1.2
	kerb_dust.initial_velocity_max = 2.8
	kerb_dust.gravity = Vector3(0, 0.45, 0)
	kerb_dust.scale_amount_min = 0.55
	kerb_dust.scale_amount_max = 1.3
	var dg := Gradient.new()
	dg.set_color(0, Color(0.95, 0.9, 0.8, 0.5))
	dg.set_color(1, Color(0.95, 0.9, 0.8, 0.0))
	kerb_dust.color_ramp = dg
	kerb_dust.local_coords = false
	body.add_child(kerb_dust)

## Tints tyre dust & slide smoke to match the track surface and scales emitter counts by quality tier
func apply_track_theme(theme_name: String, quality: int) -> void:
	if ghost:
		return
	var psc := VisualFx.particle_scale(quality)
	if kerb_dust and kerb_dust.color_ramp:
		var dc := VisualFx.surface_dust_color(theme_name)
		kerb_dust.color_ramp.set_color(0, dc)
		kerb_dust.color_ramp.set_color(1, Color(dc.r, dc.g, dc.b, 0.0))
		kerb_dust.amount = maxi(6, int(round(16.0 * psc)))
	if smoke and smoke.color_ramp:
		var sc := VisualFx.surface_smoke_color(theme_name)
		smoke.color_ramp.set_color(0, sc)
		smoke.color_ramp.set_color(1, Color(sc.r, sc.g, sc.b, 0.0))
		smoke.amount = maxi(10, int(round(24.0 * psc)))
	if fire:
		fire.amount = maxi(12, int(round(30.0 * psc)))
	var spk_n := maxi(12, int(round(30.0 * psc)))
	for p in sparks:
		p.amount = spk_n
	var scr_n := maxi(10, int(round(24.0 * psc)))
	for sp in scrape_sparks:
		sp.amount = scr_n

const FIRE_COLS := [Color(1.0, 0.42, 0.08), Color(1.0, 0.3, 0.06), Color(1.0, 0.72, 0.12), Color(0.18, 0.86, 1.0)]

## exhaust fire colour by turbo tier: red, orange-gold, electric blue (top tier)
func set_fire(lvl: int, on: bool) -> void:
	var c: Color = FIRE_COLS[clampi(lvl, 0, 3)]
	for f in flames:
		f.visible = on
		if on:
			var mt = f.material_override
			if mt is ShaderMaterial:
				mt.set_shader_parameter("col", c)
			f.scale = Vector3(1.0 + lvl * 0.18, (0.88 + randf() * 0.65) * (1.0 + lvl * 0.30), 1.0 + lvl * 0.18)
	if fire_mat:
		fire_mat.albedo_color = c

## Drift sparks escalate by charge tier: Cyan-Blue (charging) -> Fiery Orange-Gold (window) -> Magenta/Gold (perfect)
func set_spark_level(lv: int, on: bool) -> void:
	var sc_min := 0.85 if lv <= 0 else (1.15 if lv == 1 else 1.38)
	var sc_max := 1.15 if lv <= 0 else (1.55 if lv == 1 else 1.88)
	var vmax := 9.5 if lv <= 0 else (11.5 if lv == 1 else 13.5)
	for p in sparks:
		p.emitting = on
		if on:
			p.scale_amount_min = sc_min
			p.scale_amount_max = sc_max
			p.initial_velocity_max = vmax
	if spark_mat and on:
		var c := VisualFx.spark_color(lv, Time.get_ticks_msec())
		spark_mat.albedo_color = c
		spark_mat.emission = c
		var e_base := 2.2 if _gl_compat else 4.6
		spark_mat.emission_energy_multiplier = e_base * (1.0 + float(clampi(lv, 0, 2)) * 0.22)

func trigger_boost_ring(lvl: int) -> void:
	if ghost:
		return
	var c: Color = FIRE_COLS[clampi(lvl, 0, 3)]
	boost_flash_t = 0.26
	if paint_shader_mat:
		paint_shader_mat.set_shader_parameter("flash_col", c.lightened(0.22))
		paint_shader_mat.set_shader_parameter("boost_flash", 0.7 if _gl_compat else 1.0)
	if boost_ring == null or boost_ring_mat == null:
		return
	boost_ring_t = 0.28
	boost_ring.visible = true
	boost_ring.scale = Vector3.ONE * 0.55
	boost_ring.position = Vector3(0, 0.82, -1.85)
	boost_ring_mat.albedo_color = Color(c.r, c.g, c.b, 0.65 if _gl_compat else 0.9)
	boost_ring_mat.emission = c

func update_cnk_fx(dt: float, meter: float, dr: int, boost_on: bool, fire_lvl: int, invuln_on: bool, draft_amt := 0.0, trick_on := false) -> void:
	if ghost:
		return
	if boost_flash_t > 0.0:
		boost_flash_t = maxf(0.0, boost_flash_t - dt)
		if paint_shader_mat:
			var bf := (boost_flash_t / 0.26) * (0.7 if _gl_compat else 1.0)
			paint_shader_mat.set_shader_parameter("boost_flash", bf)
	if boost_ring and boost_ring_mat and boost_ring_t > 0.0:
		boost_ring_t -= dt
		if boost_ring_t <= 0.0:
			boost_ring.visible = false
		else:
			var prog := 1.0 - clampf(boost_ring_t / 0.28, 0.0, 1.0)
			boost_ring.scale = Vector3.ONE * lerpf(0.55, 2.35, prog)
			boost_ring.position.z = lerpf(-1.85, -2.8, prog)
			boost_ring_mat.albedo_color.a = (1.0 - prog) * (0.65 if _gl_compat else 0.9)
	var fc: Color = FIRE_COLS[clampi(fire_lvl, 1, 3)]
	var aero_tgt := maxf(draft_amt * 0.85, (0.65 + 0.12 * fire_lvl) if boost_on else (0.9 if trick_on else 0.0))
	aero_amt = lerpf(aero_amt, aero_tgt, 1.0 - exp(-10.0 * dt))
	if aero_mat:
		var show_aero := aero_amt > 0.03
		for tr_mi in aero_trails:
			tr_mi.visible = show_aero
		if show_aero:
			var acol := fc.lightened(0.35) if boost_on else (Color(1.0, 0.86, 0.35) if trick_on else Color(0.68, 0.93, 1.0))
			aero_mat.set_shader_parameter("col", acol)
			aero_mat.set_shader_parameter("amt", aero_amt * (0.65 if _gl_compat else 1.0))
	if nitro_mat:
		var nc := fc if boost_on else Color(0.22, 0.92, 1.0)
		nitro_mat.albedo_color = nc
		nitro_mat.emission = nc
		nitro_mat.emission_energy_multiplier = (1.0 if _gl_compat else 1.8) * (1.35 if boost_on else 1.0)
	if exhaust_glow_mat:
		var ec := fc if boost_on else Color(1.0, 0.55, 0.15)
		exhaust_glow_mat.albedo_color = ec
		exhaust_glow_mat.emission = ec
		exhaust_glow_mat.emission_energy_multiplier = (2.2 if _gl_compat else 4.5) if boost_on else 0.35
	if wheel_glow_mat:
		var wc := VisualFx.SPARK_TIER_0.lerp(VisualFx.SPARK_TIER_1, clampf(meter / 0.88, 0.0, 1.0)) if dr != 0 else Color(1.0, 0.78, 0.2)
		if dr != 0 and meter >= 0.88:
			wc = VisualFx.SPARK_TIER_2A
		wheel_glow_mat.albedo_color = wc
		wheel_glow_mat.emission = wc
		wheel_glow_mat.emission_energy_multiplier = (0.25 + meter * (1.7 if _gl_compat else 3.4)) if dr != 0 else 0.2
	if shield and shield.visible:
		shield.rotation.y += dt * 1.4
		if shield_mat:
			shield_mat.set_shader_parameter("col", Color(0.42, 1.0, 0.35, 1.0) if invuln_on else Color(0.22, 0.92, 1.0, 1.0))

## soft dark patch under the kart: grounds it even where sun shadows are off, far away or in tunnels
func add_blob() -> void:
	if _blob_mat == null:
		var g := Gradient.new()
		g.set_color(0, Color(0, 0, 0, 0.66))
		g.set_color(1, Color(0, 0, 0, 0.0))
		g.add_point(0.55, Color(0, 0, 0, 0.36))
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
		_blob_mat.render_priority = 3
	var pm := PlaneMesh.new()
	pm.size = Vector2(2.55, 3.8)
	blob = MeshInstance3D.new()
	blob.mesh = pm
	blob.material_override = _blob_mat
	blob.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	blob.position.y = 0.072
	add_child(blob)

## visible light cones from both headlights (every kart, night tracks only; no real light)
func add_beams() -> void:
	var mt := ShaderMaterial.new()
	mt.shader = _get_shader("beam", BEAM_SHADER)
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
		part(cone, mt, Vector3(s * 0.26, 0.45, 1.47) + Vector3(0, -0.45, 4.48), Vector3(-PI / 2 + 0.1, 0, 0), Vector3.ONE, null, false)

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
