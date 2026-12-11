class_name Nature
## Loads the CC0 Quaternius nature models, bakes them into normalised meshes (base at origin, height 1)
## and gives them a shared foliage shader with wind sway, theme tint and optional snow cover.

static var _cache := {}
static var _mats := {}

## shared by the ground, road, borders and plants: soft cloud shadows drifting over the land
## (global uniform cloud_shadow = strength for the current track) and underwater caustics
const CLOUD_FN := """
global uniform float cloud_shadow;
float cs_hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float cs_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(cs_hash(i), cs_hash(i + vec2(1.0, 0.0)), f.x), mix(cs_hash(i + vec2(0.0, 1.0)), cs_hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
float cloud_shade(vec3 p) {
	if (cloud_shadow <= 0.0) { return 1.0; }
	vec2 q = p.xz * 0.02 + vec2(TIME * 0.05, TIME * 0.03);
	float n = cs_noise(q) * 0.55 + cs_noise(q * 2.1 + 5.1) * 0.3 + cs_noise(q * 4.7 + 1.3) * 0.15;
	return 1.0 - smoothstep(0.5, 0.62, n) * cloud_shadow;
}
float caustic(vec3 p) {
	// moving cellular pattern: bright where two cells meet, broken up by a slow large-scale noise
	vec2 q = p.xz * 0.33;
	q += vec2(cs_noise(q * 0.6 + TIME * 0.15), cs_noise(q * 0.6 + 7.7 - TIME * 0.12)) * 0.9;
	vec2 i = floor(q);
	vec2 f = fract(q);
	float f1 = 8.0;
	float f2 = 8.0;
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 g = vec2(float(x), float(y));
			vec2 o = vec2(cs_hash(i + g), cs_hash(i + g + 17.31));
			o = 0.5 + 0.42 * sin(TIME * 0.8 + 6.2831 * o);
			float d = length(g + o - f);
			if (d < f1) { f2 = f1; f1 = d; } else if (d < f2) { f2 = d; }
		}
	}
	float web = 1.0 - smoothstep(0.0, 0.11 + 0.08 * cs_noise(q * 2.0), f2 - f1);
	return web * web * (0.3 + 0.9 * cs_noise(p.xz * 0.03 + TIME * 0.05));
}
"""

const OPAQUE_SHADER := """
shader_type spatial;
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool use_normal = false;
uniform vec4 tint : source_color = vec4(1.0);
uniform float snow = 0.0;
//#CLOUDS
varying vec3 wn;
varying vec3 wpos;
varying float ly;
void vertex() { wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz); ly = VERTEX.y; wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	vec3 c = texture(albedo_tex, UV).rgb * tint.rgb;
	// soft contact shade where trunks and rocks meet the ground
	c *= mix(0.6, 1.0, smoothstep(0.0, 0.1, ly));
	float s = smoothstep(0.35, 0.7, wn.y) * snow;
	ALBEDO = mix(c, vec3(0.93, 0.96, 1.0), s) * cloud_shade(wpos);
	ROUGHNESS = mix(0.88, 0.55, s);
	if (use_normal) { NORMAL_MAP = texture(normal_tex, UV).rgb; }
}
"""

const LEAF_SHADER := """
shader_type spatial;
render_mode cull_disabled;
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 tint : source_color = vec4(1.0);
uniform float snow = 0.0;
uniform float wind = 1.0;
uniform float autumn = 0.0;
//#CLOUDS
varying vec3 wn;
varying float ly;
varying vec3 vary;
varying vec3 wpos;
void vertex() {
	ly = VERTEX.y;
	// every plant gets a slightly different shade (hash of its position)
	vec3 o = MODEL_MATRIX[3].xyz;
	float hv = fract(sin(dot(floor(o.xz * 0.7), vec2(41.3, 289.1))) * 15731.7);
	vary = mix(vec3(0.86, 0.9, 0.8), vec3(1.12, 1.08, 0.92), hv);
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wpos = wp;
	float h = max(wp.y - MODEL_MATRIX[3].y, 0.0);
	vec3 off = vec3(sin(TIME * 1.6 + wp.x * 0.35 + wp.z * 0.2), 0.0, cos(TIME * 1.25 + wp.z * 0.3)) * wind * h * 0.018;
	VERTEX = (inverse(MODEL_MATRIX) * vec4(wp + off, 1.0)).xyz;
	wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}
void fragment() {
	vec4 a = texture(albedo_tex, UV);
	vec3 c = a.rgb * tint.rgb * vary;
	// leaves and blades are darker deep inside / near the ground (cheap ambient occlusion)
	c *= mix(0.55, 1.0, smoothstep(0.0, 0.55, ly));
	// recolour: 1 = autumn leaves, 2 = cherry blossom (pink to white per tree)
	if (autumn > 0.0) {
		vec3 o = MODEL_MATRIX[3].xyz;
		float hh = fract(sin(dot(floor(o.xz), vec2(12.9898, 78.233))) * 43758.5453);
		float lum = dot(a.rgb, vec3(0.3, 0.59, 0.11));
		vec3 pal = hh < 0.33 ? vec3(0.95, 0.36, 0.08) : (hh < 0.7 ? vec3(1.0, 0.64, 0.12) : vec3(0.82, 0.16, 0.07));
		float k = autumn;
		if (autumn > 1.5) {
			pal = mix(vec3(1.0, 0.62, 0.78), vec3(1.0, 0.9, 0.94), hh);
			k = 0.92;
		}
		c = mix(c, pal * (0.5 + lum * 1.3), k);
	}
	float s = smoothstep(0.2, 0.6, abs(wn.y)) * snow;
	ALBEDO = mix(c, vec3(0.93, 0.96, 1.0), s);
	ROUGHNESS = 0.8;
	ALBEDO *= cloud_shade(wpos);
	BACKLIGHT = vec3(0.25) * c;
	// keep leaf cards from thinning out in the distance (mipmaps average their alpha down),
	// then let MSAA alpha-to-coverage smooth the cut-out edges instead of hard jaggies
	vec2 tsz = vec2(textureSize(albedo_tex, 0));
	vec2 dx = dFdx(UV * tsz);
	vec2 dy = dFdy(UV * tsz);
	float lod = 0.5 * log2(max(max(dot(dx, dx), dot(dy, dy)), 1e-6));
	ALPHA = clamp(a.a * (1.0 + max(lod, 0.0) * 0.28), 0.0, 1.0);
	ALPHA_SCISSOR_THRESHOLD = 0.5;
	ALPHA_ANTIALIASING_EDGE = 0.25;
	ALPHA_TEXTURE_COORDINATE = UV * vec2(textureSize(albedo_tex, 0));
}
"""

static var _shaders := {}

static func _shader(leaf: bool) -> Shader:
	var k := "leaf" if leaf else "opaque"
	if not _shaders.has(k):
		var s := Shader.new()
		s.code = (LEAF_SHADER if leaf else OPAQUE_SHADER).replace("//#CLOUDS", CLOUD_FN)
		_shaders[k] = s
	return _shaders[k]

static func _tex(n: String) -> Texture2D:
	for ext in [".png", ".jpg"]:
		var p: String = "res://assets/nature/" + n + ext
		if ResourceLoader.exists(p):
			return load(p)
	return null

static func material(mat_name: String, tint: Color, snow: float, autumn := 0.0) -> ShaderMaterial:
	var key := "%s|%s|%.2f|%.1f" % [mat_name, tint.to_html(), snow, autumn]
	if _mats.has(key):
		return _mats[key]
	var base := mat_name
	if base == "Rock":
		base = "Rocks"
	var leaf := base.contains("Leaves") or base in ["Flowers", "Grass"]
	var m := ShaderMaterial.new()
	m.shader = _shader(leaf)
	var t := _tex(base)
	if t:
		m.set_shader_parameter("albedo_tex", t)
	if not leaf:
		var nt := _tex(base + "_Normal")
		if nt:
			m.set_shader_parameter("normal_tex", nt)
			m.set_shader_parameter("use_normal", true)
	else:
		m.set_shader_parameter("wind", 0.4 if base in ["Flowers", "Grass"] else 1.0)
	m.set_shader_parameter("tint", tint)
	m.set_shader_parameter("snow", snow)
	if leaf:
		m.set_shader_parameter("autumn", autumn)
	_mats[key] = m
	return m

static func _collect(n: Node, xf: Transform3D, out: Array) -> void:
	var t := xf
	if n is Node3D:
		t = xf * (n as Node3D).transform
	if n is MeshInstance3D and (n as MeshInstance3D).mesh:
		out.append([(n as MeshInstance3D).mesh, t])
	for c in n.get_children():
		_collect(c, t, out)

## Normalised mesh for a model file (without extension), materials themed by tint/snow.
static func mesh(model: String, tint := Color.WHITE, snow := 0.0, autumn := 0.0) -> ArrayMesh:
	var key := "%s|%s|%.2f|%.1f" % [model, tint.to_html(), snow, autumn]
	if _cache.has(key):
		return _cache[key]
	var path := "res://assets/nature/%s.gltf" % model
	if not ResourceLoader.exists(path):
		path = "res://assets/nature/%s.fbx" % model
	var ps = load(path)
	if ps == null:
		return null
	var root: Node = ps.instantiate()
	var parts := []
	_collect(root, Transform3D.IDENTITY, parts)
	root.free()
	# group surfaces by material name, baking node transforms
	var groups := {}
	var aabb := AABB()
	var first := true
	for p in parts:
		var m: Mesh = p[0]
		var xf: Transform3D = p[1]
		for s in m.get_surface_count():
			var mt := m.surface_get_material(s)
			var mn: String = mt.resource_name if mt else "Rock"
			if mn == "":
				mn = "Rock"
			if not groups.has(mn):
				groups[mn] = []
			groups[mn].append([m, s, xf])
			var arr := m.surface_get_arrays(s)
			for v in arr[Mesh.ARRAY_VERTEX]:
				var w: Vector3 = xf * v
				if first:
					aabb = AABB(w, Vector3.ZERO)
					first = false
				else:
					aabb = aabb.expand(w)
	var sc: float = 1.0 / maxf(aabb.size.y, 0.0001)
	var norm := Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * sc), Vector3.ZERO) * Transform3D(Basis.IDENTITY, -Vector3(aabb.get_center().x, aabb.position.y, aabb.get_center().z))
	var out := ArrayMesh.new()
	for mn in groups:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for g in groups[mn]:
			st.append_from(g[0], g[1], norm * (g[2] as Transform3D))
		var arr := st.commit_to_arrays()
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		out.surface_set_material(out.get_surface_count() - 1, material(mn, tint, snow, autumn))
	_cache[key] = out
	return out
