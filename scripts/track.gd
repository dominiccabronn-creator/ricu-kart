class_name Track
extends Node3D
## Builds a closed race track (road, curbs, walls, terrain, liquid, decor, sky) from a TrackData entry
## and answers spatial queries (nearest sample, lateral offset, ground height).

var def: Dictionary
var theme: Dictionary
var N := 0
var seg := 1.0
var length := 0.0
var half := 8.0
var px := PackedFloat32Array()
var py := PackedFloat32Array()
var pz := PackedFloat32Array()
var tx := PackedFloat32Array()
var tz := PackedFloat32Array()
var nx := PackedFloat32Array()
var nz := PackedFloat32Array()
var center := Vector3.ZERO
var radius := 100.0
var env: Environment
var sun: DirectionalLight3D
var rng := RandomNumberGenerator.new()
var grip := 1.0

# ---------------------------------------------------------------- geometry
func build(d: Dictionary) -> void:
	def = d
	theme = TrackData.THEMES[d["theme"]]
	half = d["width"] * 0.5
	grip = d.get("grip", 1.0)
	rng.seed = hash(d["name"])
	_sample(d["pts"])
	_environment()
	_road()
	_terrain()
	_decor()
	_start_arch()

func _cr(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, t: float) -> Vector3:
	var t2 := t * t
	var t3 := t2 * t
	return 0.5 * ((2.0 * p1) + (-p0 + p2) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3)

func _sample(pts: Array) -> void:
	var cp: Array[Vector3] = []
	for p in pts:
		cp.append(Vector3(p[0], p[1], p[2]))
	var m := cp.size()
	var dense: Array[Vector3] = []
	for i in m:
		var p0 := cp[(i - 1 + m) % m]
		var p1 := cp[i]
		var p2 := cp[(i + 1) % m]
		var p3 := cp[(i + 2) % m]
		for k in 60:
			dense.append(_cr(p0, p1, p2, p3, k / 60.0))
	var cum := PackedFloat32Array()
	cum.resize(dense.size() + 1)
	cum[0] = 0.0
	for i in dense.size():
		cum[i + 1] = cum[i] + Vector2(dense[(i + 1) % dense.size()].x - dense[i].x, dense[(i + 1) % dense.size()].z - dense[i].z).length()
	length = cum[dense.size()]
	N = int(length / 1.0)
	seg = length / N
	px.resize(N); py.resize(N); pz.resize(N); tx.resize(N); tz.resize(N); nx.resize(N); nz.resize(N)
	var j := 0
	for i in N:
		var dist := i * seg
		while j < dense.size() - 1 and cum[j + 1] < dist:
			j += 1
		var a := dense[j]
		var b := dense[(j + 1) % dense.size()]
		var f := 0.0
		var sl := cum[j + 1] - cum[j]
		if sl > 0.0001:
			f = (dist - cum[j]) / sl
		var p := a.lerp(b, f)
		px[i] = p.x; py[i] = p.y; pz[i] = p.z
	var mn := Vector3(1e9, 0, 1e9)
	var mx := Vector3(-1e9, 0, -1e9)
	for i in N:
		var a := (i + 1) % N
		var b := (i - 1 + N) % N
		var v := Vector2(px[a] - px[b], pz[a] - pz[b]).normalized()
		tx[i] = v.x; tz[i] = v.y
		nx[i] = v.y; nz[i] = -v.x
		mn.x = min(mn.x, px[i]); mn.z = min(mn.z, pz[i]); mx.x = max(mx.x, px[i]); mx.z = max(mx.z, pz[i])
	center = Vector3((mn.x + mx.x) * 0.5, 0, (mn.z + mx.z) * 0.5)
	radius = max(mx.x - mn.x, mx.z - mn.z) * 0.5 + 70.0

# ---------------------------------------------------------------- queries
func nearest(x: float, z: float, from: int, a := -16, b := 26) -> int:
	var best := from
	var bd := 1e18
	for k in range(a, b + 1):
		var i := (from + k + N) % N
		var dx := x - px[i]
		var dz := z - pz[i]
		var dd := dx * dx + dz * dz
		if dd < bd:
			bd = dd
			best = i
	return best

func nearest_global(x: float, z: float) -> int:
	var best := 0
	var bd := 1e18
	for i in N:
		var dd := (x - px[i]) * (x - px[i]) + (z - pz[i]) * (z - pz[i])
		if dd < bd:
			bd = dd
			best = i
	return best

func lat_of(i: int, x: float, z: float) -> float:
	return (x - px[i]) * nx[i] + (z - pz[i]) * nz[i]

func height_at(i: int, x: float, z: float) -> float:
	var along := (x - px[i]) * tx[i] + (z - pz[i]) * tz[i]
	if along >= 0.0:
		return lerp(py[i], py[(i + 1) % N], clamp(along / seg, 0.0, 1.0))
	return lerp(py[i], py[(i - 1 + N) % N], clamp(-along / seg, 0.0, 1.0))

func slope(i: int) -> float:
	return (py[(i + 2) % N] - py[(i - 2 + N) % N]) / (4.0 * seg)

func heading_at(i: int) -> float:
	return atan2(tx[i], tz[i])

func idx_at(f: float) -> int:
	return posmod(int(round(f * N)), N)

func pos_at(i: int, lat: float, up := 0.0) -> Vector3:
	return Vector3(px[i] + nx[i] * lat, py[i] + up, pz[i] + nz[i] * lat)

func off_track(x: float, z: float, margin: float) -> bool:
	var m2 := margin * margin
	for i in range(0, N, 3):
		if (x - px[i]) * (x - px[i]) + (z - pz[i]) * (z - pz[i]) < m2:
			return false
	return true

# ---------------------------------------------------------------- materials
func _noise_tex(freq: float, seamless := true, normal := false, size := 256, ntype := FastNoiseLite.TYPE_SIMPLEX_SMOOTH) -> NoiseTexture2D:
	var n := FastNoiseLite.new()
	n.noise_type = ntype
	n.frequency = freq
	n.seed = rng.randi()
	n.fractal_octaves = 4
	var t := NoiseTexture2D.new()
	t.width = size
	t.height = size
	t.seamless = seamless
	t.noise = n
	if normal:
		t.as_normal_map = true
		t.bump_strength = 6.0
	return t

func _col(h: String) -> Color:
	return Color.html(h)

func _shader_mat(code: String, params := {}) -> ShaderMaterial:
	var s := Shader.new()
	s.code = code
	var m := ShaderMaterial.new()
	m.shader = s
	for k in params:
		m.set_shader_parameter(k, params[k])
	return m

const ROAD_SHADER := """
shader_type spatial;
uniform vec4 c1 : source_color;
uniform vec4 c2 : source_color;
uniform vec4 c3 : source_color;
uniform float rough = 0.85;
uniform sampler2D ntex : repeat_enable, filter_linear_mipmap;
uniform sampler2D nrm : hint_normal, repeat_enable, filter_linear_mipmap;
void fragment() {
	float n = texture(ntex, vec2(UV.x * 1.5, UV.y * 0.35)).r;
	float n2 = texture(ntex, vec2(UV.x * 6.0, UV.y * 1.9)).r;
	vec3 col = mix(c1.rgb, c2.rgb, smoothstep(0.35, 0.65, n));
	col = mix(col, c3.rgb, smoothstep(0.55, 0.85, n2) * 0.6);
	float lane = exp(-pow((UV.x - 0.36) * 10.0, 2.0)) + exp(-pow((UV.x - 0.64) * 10.0, 2.0));
	col *= 1.0 - lane * 0.14;
	float e = smoothstep(0.0, 0.05, UV.x) * smoothstep(1.0, 0.95, UV.x);
	col *= mix(0.72, 1.0, e);
	ALBEDO = col;
	ROUGHNESS = rough - lane * 0.08;
	NORMAL_MAP = texture(nrm, vec2(UV.x * 2.0, UV.y * 0.6)).rgb;
	NORMAL_MAP_DEPTH = 0.7;
}
"""

const GROUND_SHADER := """
shader_type spatial;
uniform vec4 c1 : source_color;
uniform vec4 c2 : source_color;
uniform vec4 c3 : source_color;
uniform float rough = 0.9;
uniform sampler2D ntex : repeat_enable, filter_linear_mipmap;
uniform sampler2D nrm : hint_normal, repeat_enable, filter_linear_mipmap;
varying vec3 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	vec2 uv = wp.xz;
	float n = texture(ntex, uv * 0.006).r;
	float n2 = texture(ntex, uv * 0.045).r;
	vec3 col = mix(c1.rgb, c2.rgb, smoothstep(0.3, 0.7, n));
	col = mix(col, c3.rgb, smoothstep(0.6, 0.85, n2) * 0.55);
	ALBEDO = col;
	ROUGHNESS = rough;
	NORMAL_MAP = texture(nrm, uv * 0.08).rgb;
	NORMAL_MAP_DEPTH = 0.5;
}
"""

const WATER_SHADER := """
shader_type spatial;
render_mode specular_schlick_ggx;
uniform vec4 deep : source_color;
uniform vec4 shallow : source_color;
uniform sampler2D nrm : hint_normal, repeat_enable, filter_linear_mipmap;
uniform float speed = 1.0;
varying vec3 wp;
void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	VERTEX.y += sin(wp.x * 0.08 + TIME * 1.3 * speed) * 0.12 + cos(wp.z * 0.07 + TIME * speed) * 0.12;
}
void fragment() {
	vec2 uv = wp.xz * 0.025;
	vec3 a = texture(nrm, uv + vec2(TIME * 0.02, TIME * 0.013) * speed).rgb;
	vec3 b = texture(nrm, uv * 1.7 - vec2(TIME * 0.017, -TIME * 0.011) * speed).rgb;
	NORMAL_MAP = normalize(a + b - 1.0) * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = 1.0;
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	ALBEDO = mix(deep.rgb, shallow.rgb, 0.35 + fres * 0.5);
	ROUGHNESS = 0.06;
	SPECULAR = 0.8;
	EMISSION = shallow.rgb * fres * 0.25;
}
"""

const LAVA_SHADER := """
shader_type spatial;
uniform vec4 hot : source_color;
uniform vec4 crust : source_color;
uniform sampler2D ntex : repeat_enable, filter_linear_mipmap;
varying vec3 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; VERTEX.y += sin(wp.x * 0.05 + TIME) * 0.15; }
void fragment() {
	vec2 uv = wp.xz * 0.01;
	float n = texture(ntex, uv + vec2(TIME * 0.01, TIME * 0.007)).r;
	float n2 = texture(ntex, uv * 2.3 - vec2(TIME * 0.012, 0.0)).r;
	float h = smoothstep(0.42, 0.7, n * 0.6 + n2 * 0.5);
	vec3 c = mix(vec3(0.12, 0.05, 0.04), crust.rgb, 0.0);
	ALBEDO = mix(vec3(0.15, 0.06, 0.04), hot.rgb, h);
	EMISSION = mix(hot.rgb * 0.6, crust.rgb * 3.0, h) * (0.6 + 0.4 * sin(TIME * 2.0 + n * 10.0));
	ROUGHNESS = 0.6;
}
"""

const PAD_SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled;
uniform vec4 a : source_color = vec4(1.0, 0.85, 0.2, 1.0);
uniform vec4 b : source_color = vec4(1.0, 0.35, 0.05, 1.0);
void fragment() {
	float y = fract(UV.y * 3.0 + TIME * 2.5);
	float chev = step(abs(UV.x - 0.5) * 1.3, y - 0.2) * step(y, abs(UV.x - 0.5) * 1.3 + 0.55);
	vec3 col = mix(a.rgb, b.rgb, chev);
	ALBEDO = col * 2.2;
	float edge = step(0.06, UV.x) * step(UV.x, 0.94);
	ALPHA = 0.92;
}
"""

func _road() -> void:
	var road_mat := _shader_mat(ROAD_SHADER, {
		"c1": _col(theme["road"][0]), "c2": _col(theme["road"][1]), "c3": _col(theme["road"][2]),
		"rough": 0.3 if def["theme"] == "ice" else 0.85,
		"ntex": _noise_tex(0.02), "nrm": _noise_tex(0.05, true, true)})
	_add_mesh(_ribbon(-half, half, 0.03, 10.0), road_mat, false)
	# curbs
	var img := Image.create(4, 16, false, Image.FORMAT_RGB8)
	for y in 16:
		for x in 4:
			img.set_pixel(x, y, Color(0.9, 0.12, 0.1) if y < 8 else Color(0.97, 0.97, 0.97))
	var ct := ImageTexture.create_from_image(img)
	var cm := StandardMaterial3D.new()
	cm.albedo_texture = ct
	cm.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
	cm.roughness = 0.6
	for s in [-1.0, 1.0]:
		_add_mesh(_ribbon(s * half, s * (half + 1.3), 0.06, 3.0, true), cm, false)
	# skirts (track sides down to the ground) and walls
	var sk := StandardMaterial3D.new()
	sk.albedo_texture = _noise_tex(0.04)
	sk.albedo_color = _col(theme["skirt"][0]).lerp(Color.WHITE, 0.15)
	sk.uv1_triplanar = true
	sk.uv1_scale = Vector3(0.2, 0.2, 0.2)
	sk.normal_enabled = true
	sk.normal_texture = _noise_tex(0.06, true, true)
	sk.roughness = 0.95
	var wall_img := Image.create(2, 16, false, Image.FORMAT_RGB8)
	for y in 16:
		for x in 2:
			wall_img.set_pixel(x, y, _col(theme["wall"]) if y < 8 else _col(theme["wall2"]))
	var wm := StandardMaterial3D.new()
	wm.albedo_texture = ImageTexture.create_from_image(wall_img)
	wm.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
	wm.roughness = 0.45
	wm.metallic = 0.1
	for s in [-1.0, 1.0]:
		var edge: float = s * (half + 1.3)
		_add_mesh(_skirt(edge, -4.0), sk, true)
		_add_mesh(_wall(edge, s), wm, true)

func _ribbon(a: float, b: float, dy: float, vs: float, flip := false) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in N:
		var j := (i + 1) % N
		var v0 := i * seg / vs
		var v1 := (i + 1) * seg / vs
		var A := Vector3(px[i] + nx[i] * a, py[i] + dy, pz[i] + nz[i] * a)
		var B := Vector3(px[i] + nx[i] * b, py[i] + dy, pz[i] + nz[i] * b)
		var C := Vector3(px[j] + nx[j] * a, py[j] + dy, pz[j] + nz[j] * a)
		var D := Vector3(px[j] + nx[j] * b, py[j] + dy, pz[j] + nz[j] * b)
		var ua := 0.0
		var ub := 1.0
		var tri := [[A, Vector2(ua, v0)], [C, Vector2(ua, v1)], [B, Vector2(ub, v0)], [B, Vector2(ub, v0)], [C, Vector2(ua, v1)], [D, Vector2(ub, v1)]]
		var up_ok := (B - A).cross(C - A).y > 0.0
		if not up_ok:
			tri = [tri[0], tri[2], tri[1], tri[3], tri[5], tri[4]]
		for t in tri:
			st.set_uv(t[1])
			st.add_vertex(t[0])
	st.generate_normals()
	st.generate_tangents()
	return st.commit()

func _skirt(lat: float, bottom: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in N:
		var j := (i + 1) % N
		var A := Vector3(px[i] + nx[i] * lat, py[i] + 0.05, pz[i] + nz[i] * lat)
		var C := Vector3(px[j] + nx[j] * lat, py[j] + 0.05, pz[j] + nz[j] * lat)
		var B := Vector3(A.x, bottom, A.z)
		var D := Vector3(C.x, bottom, C.z)
		for v in [A, B, C, C, B, D]:
			st.set_uv(Vector2(0, 0))
			st.add_vertex(v)
	st.generate_normals()
	return st.commit()

func _wall(lat: float, s: float) -> ArrayMesh:
	# a rounded barrier: inner face, top, outer face
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var prof := [[0.0, 0.0], [0.0, 0.75], [0.15, 0.95], [0.45, 0.95], [0.6, 0.75], [0.6, -0.3]]
	for i in N:
		var j := (i + 1) % N
		var v0 := i * seg / 8.0
		var v1 := (i + 1) * seg / 8.0
		for k in prof.size() - 1:
			var p0: Array = prof[k]
			var p1: Array = prof[k + 1]
			var a0 := Vector3(px[i] + nx[i] * (lat + s * p0[0]), py[i] + p0[1], pz[i] + nz[i] * (lat + s * p0[0]))
			var a1 := Vector3(px[i] + nx[i] * (lat + s * p1[0]), py[i] + p1[1], pz[i] + nz[i] * (lat + s * p1[0]))
			var b0 := Vector3(px[j] + nx[j] * (lat + s * p0[0]), py[j] + p0[1], pz[j] + nz[j] * (lat + s * p0[0]))
			var b1 := Vector3(px[j] + nx[j] * (lat + s * p1[0]), py[j] + p1[1], pz[j] + nz[j] * (lat + s * p1[0]))
			var quad := [[a0, v0], [b0, v1], [a1, v0], [a1, v0], [b0, v1], [b1, v1]]
			if s < 0.0:
				quad = [quad[0], quad[2], quad[1], quad[3], quad[5], quad[4]]
			for q in quad:
				st.set_uv(Vector2(0.5, q[1]))
				st.add_vertex(q[0])
	st.generate_normals()
	return st.commit()

func _add_mesh(m: Mesh, mat: Material, shadow: bool) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi

# ---------------------------------------------------------------- terrain & liquid
func _terrain() -> void:
	var gm := _shader_mat(GROUND_SHADER, {
		"c1": _col(theme["ground"][0]), "c2": _col(theme["ground"][1]), "c3": _col(theme["ground"][2]),
		"rough": 0.35 if def["theme"] == "ice" else 0.92,
		"ntex": _noise_tex(0.015), "nrm": _noise_tex(0.08, true, true)})
	var island := CylinderMesh.new()
	island.top_radius = radius
	island.bottom_radius = radius + 6.0
	island.height = 2.0
	island.radial_segments = 72
	island.rings = 1
	var im := _add_mesh(island, gm, false)
	im.position = center + Vector3(0, -1.02, 0)
	var shore := CylinderMesh.new()
	shore.top_radius = radius + 14.0
	shore.bottom_radius = radius + 22.0
	shore.height = 2.0
	shore.radial_segments = 72
	var sm := StandardMaterial3D.new()
	match def["theme"]:
		"beach": sm.albedo_color = Color.html("f2dca5")
		"jungle": sm.albedo_color = Color.html("b9a37a")
		"volcano": sm.albedo_color = Color.html("2b2222")
		_: sm.albedo_color = Color.html("dfe9f5")
	sm.roughness = 0.95
	var shm := _add_mesh(shore, sm, false)
	shm.position = center + Vector3(0, -1.45, 0)
	var liq := PlaneMesh.new()
	liq.size = Vector2(radius * 9.0, radius * 9.0)
	liq.subdivide_width = 60
	liq.subdivide_depth = 60
	var lm: Material
	match theme["liquid"]:
		"lava":
			lm = _shader_mat(LAVA_SHADER, {"hot": _col(theme["liq_col"][0]), "crust": _col(theme["liq_col"][1]), "ntex": _noise_tex(0.02)})
		"ice":
			lm = _shader_mat(WATER_SHADER, {"deep": _col(theme["liq_col"][0]), "shallow": _col(theme["liq_col"][1]), "nrm": _noise_tex(0.03, true, true), "speed": 0.08})
		_:
			lm = _shader_mat(WATER_SHADER, {"deep": _col(theme["liq_col"][0]), "shallow": _col(theme["liq_col"][1]), "nrm": _noise_tex(0.03, true, true), "speed": 1.0})
	var lq := _add_mesh(liq, lm, false)
	lq.position = center + Vector3(0, -1.6, 0)

# ---------------------------------------------------------------- environment
func _environment() -> void:
	var we := WorldEnvironment.new()
	env = Environment.new()
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = _col(theme["sky_top"])
	sm.sky_horizon_color = _col(theme["sky_hor"])
	sm.ground_horizon_color = _col(theme["sky_hor"])
	sm.ground_bottom_color = _col(theme["fog"]).darkened(0.3)
	sm.sky_curve = 0.12
	sm.sun_angle_max = 30.0
	sky.sky_material = sm
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = theme["amb"] * 1.6
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.05
	env.tonemap_white = 6.0
	env.glow_enabled = true
	env.glow_intensity = 0.75
	env.glow_strength = 1.0
	env.glow_bloom = 0.06
	env.glow_hdr_threshold = 1.0
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	env.fog_enabled = true
	env.fog_light_color = _col(theme["fog"])
	env.fog_density = 0.0011 if def["theme"] != "volcano" else 0.0025
	env.fog_sky_affect = 0.08
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.18
	env.adjustment_contrast = 1.06
	we.environment = env
	add_child(we)
	sun = DirectionalLight3D.new()
	sun.light_color = _col(theme["sun"])
	sun.light_energy = theme["sun_e"]
	sun.rotation_degrees = Vector3(-52, -35, 0) if def["theme"] != "volcano" else Vector3(-22, 60, 0)
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = 70.0
	sun.shadow_blur = 1.5
	add_child(sun)

# ---------------------------------------------------------------- decor
func _mat(c: String, rough := 0.85, emis := 0.0, metal := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = _col(c)
	m.roughness = rough
	m.metallic = metal
	if emis > 0.0:
		m.emission_enabled = true
		m.emission = _col(c)
		m.emission_energy_multiplier = emis
	return m

## parts: [mesh, Transform3D, material_index]; returns one ArrayMesh with a surface per material
func merge(parts: Array, mats: Array, flat := false) -> ArrayMesh:
	var out := ArrayMesh.new()
	for mi in mats.size():
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var any := false
		for p in parts:
			if p[2] == mi:
				st.append_from(p[0], 0, p[1])
				any = true
		if not any:
			continue
		if flat:
			st.deindex()
			st.generate_normals()
		var arr := st.commit_to_arrays()
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		out.surface_set_material(out.get_surface_count() - 1, mats[mi])
	return out

func _tr(pos: Vector3, rot := Vector3.ZERO, sc := Vector3.ONE) -> Transform3D:
	var b := Basis.from_euler(rot).scaled(sc)
	return Transform3D(b, pos)

func _cyl(r1: float, r2: float, h: float, seg_n := 8) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = r1
	c.bottom_radius = r2
	c.height = h
	c.radial_segments = seg_n
	c.rings = 1
	return c

func _sph(r: float, seg_n := 10, rings := 6) -> SphereMesh:
	var s := SphereMesh.new()
	s.radius = r
	s.height = r * 2.0
	s.radial_segments = seg_n
	s.rings = rings
	return s

func _box(x: float, y: float, z: float) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = Vector3(x, y, z)
	return b

func _cone(r: float, h: float, seg_n := 8) -> CylinderMesh:
	return _cyl(0.001, r, h, seg_n)

func decor_mesh(kind: String) -> ArrayMesh:
	match kind:
		"palm":
			var parts := []
			var p := Vector3.ZERO
			var lean := 0.0
			for k in 6:
				lean += 0.05
				parts.append([_cyl(0.2 - k * 0.015, 0.24 - k * 0.015, 1.0, 8), _tr(p + Vector3(0, 0.5, 0), Vector3(0, 0, -lean)), 0])
				p += Vector3(sin(lean), cos(lean), 0)
			for k in 8:
				var a := k * TAU / 8.0
				var leaf := _box(0.55, 0.05, 2.8)
				var tf := Transform3D(Basis.from_euler(Vector3(0.45, a, 0)), p).translated_local(Vector3(0, 0, 1.25))
				parts.append([leaf, tf, 1])
			for k in 3:
				parts.append([_sph(0.18, 8, 5), _tr(p + Vector3(cos(k * 2.1) * 0.25, -0.2, sin(k * 2.1) * 0.25)), 2])
			return merge(parts, [_mat("8a6038", 0.9), _mat("3aa03a", 0.7), _mat("6b4a22", 0.6)])
		"jtree":
			var parts := [[_cyl(0.35, 0.55, 6.0, 8), _tr(Vector3(0, 3, 0)), 0]]
			for k in 4:
				parts.append([_sph(2.2 + k * 0.2, 10, 6), _tr(Vector3(cos(k * 1.7) * 1.4, 6.0 + k * 0.6, sin(k * 1.7) * 1.4), Vector3.ZERO, Vector3(1, 0.75, 1)), 1])
			return merge(parts, [_mat("6b4a2a", 0.9), _mat("2f8a32", 0.75)], true)
		"bush":
			var parts := []
			for k in 4:
				parts.append([_sph(0.9 + k * 0.1, 8, 5), _tr(Vector3(cos(k * 1.9) * 0.7, 0.6, sin(k * 1.9) * 0.7)), 0])
			return merge(parts, [_mat("3d9a3a", 0.8)], true)
		"fern":
			var parts := []
			for k in 9:
				parts.append([_box(0.35, 0.04, 1.8), Transform3D(Basis.from_euler(Vector3(-0.6, k * TAU / 9.0, 0)), Vector3.ZERO).translated_local(Vector3(0, 0.5, 0.8)), 0])
			return merge(parts, [_mat("4caf3f", 0.7)])
		"rock", "vrock", "snowrock":
			var c: String = {"rock": "9a948a", "vrock": "3a302e", "snowrock": "e8eef6"}[kind]
			var parts := [[_sph(1.0, 7, 4), _tr(Vector3(0, 0.3, 0), Vector3(0.3, 0.5, 0), Vector3(1.3, 0.8, 1.0)), 0], [_sph(0.6, 6, 4), _tr(Vector3(0.9, 0.1, 0.3), Vector3(0.2, 1.0, 0)), 0]]
			return merge(parts, [_mat(c, 0.8)], true)
		"pillar":
			var parts := [[_cyl(0.6, 0.7, 5.0, 10), _tr(Vector3(0, 2.5, 0)), 0], [_box(1.7, 0.5, 1.7), _tr(Vector3(0, 5.2, 0)), 0], [_box(1.9, 0.4, 1.9), _tr(Vector3(0, 0.2, 0)), 0]]
			parts.append([_sph(0.7, 8, 5), _tr(Vector3(0.4, 5.5, 0.3), Vector3.ZERO, Vector3(1.2, 0.5, 1.2)), 1])
			return merge(parts, [_mat("a8a393", 0.9), _mat("4f8f2f", 0.8)], true)
		"crystal", "icecrystal":
			var c: String = "ff7a1a" if kind == "crystal" else "7fe8ff"
			var parts := []
			for k in 5:
				parts.append([_cyl(0.001, 0.35 + k * 0.05, 1.6 + k * 0.4, 5), _tr(Vector3(cos(k * 1.3) * 0.5, 0.8 + k * 0.2, sin(k * 1.3) * 0.5), Vector3(cos(k) * 0.3, 0, sin(k) * 0.3)), 0])
			return merge(parts, [_mat(c, 0.2, 2.5)], true)
		"deadtree":
			var parts := [[_cyl(0.18, 0.3, 4.0, 6), _tr(Vector3(0, 2, 0)), 0]]
			for k in 4:
				parts.append([_cyl(0.05, 0.12, 2.0, 5), _tr(Vector3(0, 2.5 + k * 0.4, 0), Vector3(0.9, k * 1.6, 0)).translated_local(Vector3(0, 1, 0)), 0])
			return merge(parts, [_mat("2b211e", 0.95)])
		"pine":
			var parts := [[_cyl(0.2, 0.3, 1.6, 6), _tr(Vector3(0, 0.8, 0)), 0]]
			for k in 3:
				parts.append([_cone(2.2 - k * 0.55, 2.4, 9), _tr(Vector3(0, 2.0 + k * 1.3, 0)), 1])
				parts.append([_cone(1.2 - k * 0.3, 0.8, 9), _tr(Vector3(0, 2.9 + k * 1.3, 0)), 2])
			return merge(parts, [_mat("6b4a2a", 0.9), _mat("2c6e4a", 0.8), _mat("ffffff", 0.6)], true)
		"snowman":
			var parts := [[_sph(0.9, 12, 8), _tr(Vector3(0, 0.8, 0)), 0], [_sph(0.65, 12, 8), _tr(Vector3(0, 2.0, 0)), 0], [_sph(0.45, 12, 8), _tr(Vector3(0, 2.9, 0)), 0], [_cone(0.08, 0.5, 6), _tr(Vector3(0, 2.9, 0.6), Vector3(PI / 2, 0, 0)), 1]]
			parts.append([_cyl(0.35, 0.35, 0.5, 10), _tr(Vector3(0, 3.4, 0)), 2])
			return merge(parts, [_mat("ffffff", 0.6), _mat("ff8a1f", 0.6), _mat("222222", 0.5)])
		"mountain":
			return merge([[_cone(1.0, 1.0, 8), _tr(Vector3(0, 0.5, 0)), 0]], [_mat(theme["ground"][1], 0.95)], true)
		"cloud":
			var parts := []
			for k in 5:
				parts.append([_sph(1.0, 10, 6), _tr(Vector3((k - 2) * 1.1, sin(k * 1.3) * 0.3, cos(k * 2.0) * 0.4), Vector3.ZERO, Vector3(1.2, 0.8, 1.0)), 0])
			var cm := _mat("ffffff", 1.0)
			cm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			return merge(parts, [cm])
	return merge([[_box(1, 1, 1), _tr(Vector3(0, 0.5, 0)), 0]], [_mat("ff00ff")])

func _multi(kind: String, transforms: Array, shadow := true) -> void:
	if transforms.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = decor_mesh(kind)
	mm.instance_count = transforms.size()
	for i in transforms.size():
		mm.set_instance_transform(i, transforms[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)

func _decor() -> void:
	var kinds: Array = theme["decor"]
	var buckets := {}
	for k in kinds:
		buckets[k] = []
	var glb_spots := []
	for i in range(0, N, 5):
		for s in [-1.0, 1.0]:
			if rng.randf() < 0.35:
				continue
			var d: float = s * rng.randf_range(half + 5.0, half + 34.0)
			var x := px[i] + nx[i] * d
			var z := pz[i] + nz[i] * d
			if not off_track(x, z, half + 4.0):
				continue
			if Vector2(x - center.x, z - center.z).length() > radius - 4.0:
				continue
			var k: String = kinds[rng.randi() % kinds.size()]
			var sc := rng.randf_range(0.8, 1.4)
			var t := Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(sc, sc, sc)), Vector3(x, 0, z))
			if k == "tents" or k == "forest":
				if glb_spots.size() < 14 and abs(d) > half + 10.0:
					glb_spots.append([k, t])
				continue
			buckets[k].append(t)
	for k in buckets:
		_multi(k, buckets[k])
	for g in glb_spots:
		var ps = load("res://assets/models/decoration-%s.glb" % g[0])
		if ps is PackedScene:
			var n: Node3D = ps.instantiate()
			n.transform = g[1].scaled_local(Vector3(2.2, 2.2, 2.2))
			add_child(n)
	# background mountains and clouds
	var mts := []
	for k in 26:
		var a := k / 26.0 * TAU + rng.randf() * 0.2
		var r := radius + rng.randf_range(60, 140)
		var h := rng.randf_range(35, 90)
		var w := rng.randf_range(35, 70)
		mts.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(w, h, w)), center + Vector3(cos(a) * r, -1.5, sin(a) * r)))
	_multi("mountain", mts, false)
	if def["theme"] != "volcano":
		var cl := []
		for k in 18:
			var a := rng.randf() * TAU
			var r := rng.randf_range(radius * 0.6, radius + 160)
			var sc := rng.randf_range(5, 11)
			cl.append(Transform3D(Basis.IDENTITY.scaled(Vector3(sc, sc * 0.6, sc)), center + Vector3(cos(a) * r, rng.randf_range(45, 80), sin(a) * r)))
		_multi("cloud", cl, false)
	else:
		# the volcano itself with a glowing crater
		var vol := MeshInstance3D.new()
		vol.mesh = _cyl(30, 140, 110, 24)
		var vm := _mat("2e2422", 0.95)
		vol.material_override = vm
		vol.position = center + Vector3(radius + 80, 50, -radius * 0.3)
		add_child(vol)
		var cr := MeshInstance3D.new()
		cr.mesh = _cyl(28, 28, 2, 24)
		cr.material_override = _mat("ff5a10", 0.5, 4.0)
		cr.position = vol.position + Vector3(0, 55, 0)
		add_child(cr)

func _start_arch() -> void:
	var i := 0
	var arch := Node3D.new()
	arch.position = Vector3(px[i], py[i], pz[i])
	arch.rotation.y = atan2(tx[i], tz[i])
	add_child(arch)
	var pole_mat := _mat("e5392b", 0.4, 0.0, 0.3)
	for s in [-1.0, 1.0]:
		var p := MeshInstance3D.new()
		p.mesh = _cyl(0.35, 0.4, 7.0, 12)
		p.material_override = pole_mat
		p.position = Vector3(s * (half + 1.8), 3.5, 0)
		arch.add_child(p)
	var ban := MeshInstance3D.new()
	ban.mesh = _box(half * 2.0 + 4.6, 1.6, 0.4)
	ban.material_override = _mat("ffcf3a", 0.5)
	ban.position = Vector3(0, 7.0, 0)
	arch.add_child(ban)
	for f in [1.0, -1.0]:
		var lb := Label3D.new()
		lb.text = "RICU KART"
		lb.font = Game.title_font
		lb.font_size = 160
		lb.outline_size = 24
		lb.modulate = Color.html("2a1404")
		lb.outline_modulate = Color.html("ffcf3a")
		lb.pixel_size = 0.01
		lb.position = Vector3(0, 7.0, 0.22 * f)
		if f < 0:
			lb.rotation.y = PI
		arch.add_child(lb)
	# checkered line
	var img := Image.create(16, 4, false, Image.FORMAT_RGB8)
	for y in 4:
		for x in 16:
			img.set_pixel(x, y, Color.WHITE if (x + y) % 2 == 0 else Color(0.08, 0.08, 0.08))
	var cm := StandardMaterial3D.new()
	cm.albedo_texture = ImageTexture.create_from_image(img)
	cm.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
	var line := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(half * 2.0, 2.4)
	line.mesh = pm
	line.material_override = cm
	line.position = Vector3(0, 0.07, 0)
	arch.add_child(line)

func pad_material() -> ShaderMaterial:
	return _shader_mat(PAD_SHADER)
