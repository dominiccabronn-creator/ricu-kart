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
var f_tunnel := PackedByteArray()
var f_bridge := PackedByteArray()
var f_gap := PackedByteArray()
var f_carve := PackedByteArray()
var bridge_style := {}

# ---------------------------------------------------------------- geometry
func build(d: Dictionary) -> void:
	def = d
	theme = TrackData.THEMES[d["theme"]]
	half = d["width"] * 0.5
	grip = d.get("grip", 1.0)
	rng.seed = hash(d["name"])
	_sample(d["pts"])
	_flags()
	_environment()
	_road()
	_terrain()
	_tunnels()
	_bridges()
	_ramps_visual()
	_decor()
	_setpieces()
	_sector_landmarks()
	_start_arch()

func _sector_landmarks() -> void:
	var biome: String = def["theme"]
	var stone := _mat(theme["road"][1], 0.78)
	var enamel := _mat(theme.get("sun", "ffbc59"), 0.38, 0.22)
	for sector in [1, 2]:
		var i := int(N * sector / 3.0)
		for step in range(int(N / 8)):
			if not (f_tunnel[i] or f_gap[i] or f_bridge[i]):
				break
			i = (i + 1) % N
		if f_tunnel[i] or f_gap[i] or f_bridge[i]:
			continue
		for side in [-1, 1]:
			var frame := Node3D.new()
			frame.position = Vector3(px[i] + nx[i] * side * (half + 3.4), py[i], pz[i] + nz[i] * side * (half + 3.4))
			frame.rotation.y = heading_at(i)
			add_child(frame)
			if biome in ["volcano", "ice", "cave"]:
				for shard in 3:
					var height := 4.8 - shard * 0.9
					var x := (shard - 1) * 0.75
					var stem := _landmark_piece(frame, _cyl(0.59, 0.75, height, 5), stone, Vector3(x, height / 2.0 - 0.3, shard * 0.45))
					_landmark_piece(stem, _cyl(0.02, 0.59, 1.7, 5), enamel, Vector3.UP * (height / 2.0 + 0.85))
					stem.rotation.z = x * -0.28
			elif biome in ["beach", "port", "meadow", "autumn"]:
				_landmark_piece(frame, _cyl(0.09, 0.17, 6.4), stone, Vector3.UP * 2.8)
				for flag in 2:
					var pennant := _landmark_piece(frame, _cyl(0.01, 0.75, 1.65, 3), enamel, Vector3(side * 0.76, 5.55 - flag * 1.1, 0))
					pennant.rotation.z = -side * 1.48
					pennant.scale.z = 0.13
			else:
				_landmark_piece(frame, _box(2.2, 1.2, 2.2), stone, Vector3.UP * 0.25)
				_landmark_piece(frame, _cyl(0.65, 0.94, 4.3, 8), stone, Vector3.UP * 2.7)
				for ring in 3:
					_landmark_piece(frame, _cyl(0.88, 0.88, 0.2, 8), enamel, Vector3.UP * (3.9 + ring * 0.44))

func _landmark_piece(parent: Node3D, mesh: Mesh, material: Material, pos: Vector3) -> MeshInstance3D:
	var piece := MeshInstance3D.new()
	piece.mesh = mesh
	piece.material_override = material
	piece.position = pos
	parent.add_child(piece)
	return piece

func _mark(arr: PackedByteArray, ranges: Array) -> void:
	for r in ranges:
		var a := int(round(float(r[0]) * N))
		var b := int(round(float(r[1]) * N))
		for i in range(a, b + 1):
			arr[posmod(i, N)] = 1

func _flags() -> void:
	for a in [f_tunnel, f_bridge, f_gap, f_carve]:
		a.resize(N)
		a.fill(0)
	_mark(f_tunnel, def.get("tunnels", []))
	_mark(f_bridge, def.get("bridges", []))
	_mark(f_gap, def.get("gaps", []))
	for b in def.get("bridges", []):
		var a := int(round(float(b[0]) * N))
		var c := int(round(float(b[1]) * N))
		for i in range(a, c + 1):
			bridge_style[posmod(i, N)] = b[2] if b.size() > 2 else "wood"
			if b.size() > 3 and b[3]:
				f_carve[posmod(i, N)] = 1
	for i in N:
		if f_gap[i]:
			f_carve[i] = 1
			f_bridge[i] = 1

func is_gap(i: int) -> bool:
	return f_gap[posmod(i, N)] == 1

## first solid sample at or after i (used to respawn karts that fell into a gap)
func next_solid(i: int) -> int:
	var k := i
	for n in N:
		if f_gap[posmod(k, N)] == 0 and f_gap[posmod(k - 3, N)] == 0:
			return posmod(k + 2, N)
		k += 1
	return i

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

## lateral distance from the centre line to the inner face of the border (road + kerbs are drivable)
const KERB_W := 1.3
func wall_half() -> float:
	return half + KERB_W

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

func _ptex(n: String, kind: String) -> Texture2D:
	return load("res://assets/tex/%s_%s.jpg" % [n, kind])

func _col(h: String) -> Color:
	return Color.html(h)

func _shader_mat(code: String, params := {}) -> ShaderMaterial:
	var s := Shader.new()
	s.code = code.replace("//#CLOUDS", Nature.CLOUD_FN)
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
uniform float paint = 0.55;
uniform vec4 lamp_col : source_color = vec4(1.0, 0.84, 0.62, 1.0);
uniform sampler2D ntex : repeat_enable, filter_linear_mipmap;
uniform sampler2D rtex : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D rnrm : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform float caustics = 0.0;
//#CLOUDS
varying vec3 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	vec2 tuv = vec2(UV.x * 2.0, UV.y * 1.25);
	vec3 t = texture(rtex, tuv, 0.8).rgb;
	float n = texture(ntex, vec2(UV.x * 1.5, UV.y * 0.35)).r;
	float lum = dot(t, vec3(0.3, 0.59, 0.11));
	vec3 painted = c1.rgb * (0.5 + lum * 1.05);
	vec3 col = mix(t * mix(vec3(1.0), c1.rgb * 1.7, 0.5), painted, paint);
	col *= 0.86 + n * 0.28;
	col = mix(col, c3.rgb * (0.6 + lum), smoothstep(0.62, 0.86, n) * 0.35);
	float worn = exp(-pow((UV.x - 0.5) * 2.6, 2.0));
	col = mix(col, col * 1.12 + c3.rgb * 0.04, worn * paint);
	float wander = sin(UV.y * 0.67) * 0.043 + (n - 0.5) * 0.065;
	float grooves = abs(abs(UV.x - 0.5 - wander) - 0.115);
	float tread = (1.0 - smoothstep(0.016, 0.059, grooves)) * (0.25 + 0.75 * n);
	col *= 1.0 - tread * 0.24;
	float e = smoothstep(0.0, 0.09, UV.x) * smoothstep(1.0, 0.91, UV.x);
	col *= mix(0.62, 1.0, e);
	float tun = COLOR.r;
	float pool = pow(0.5 + 0.5 * cos(UV.y * 6.28318 * 1.25), 5.0);
	col *= mix(1.0, 0.6 + 0.9 * pool, tun);
	EMISSION = lamp_col.rgb * (0.12 + pool) * tun * 0.9 * col;
	float open_sky = 1.0 - tun;
	col *= mix(1.0, cloud_shade(wp), open_sky);
	float cfade = 1.0 - smoothstep(25.0, 75.0, length(wp - CAMERA_POSITION_WORLD));
	EMISSION += vec3(0.55, 0.85, 1.0) * caustic(wp) * caustics * open_sky * 0.35 * cfade;
	ALBEDO = col;
	ROUGHNESS = clamp(rough - tread * 0.16, 0.2, 1.0);
	NORMAL_MAP = texture(rnrm, tuv).rgb;
	NORMAL_MAP_DEPTH = 1.0;
}
"""

const GROUND_SHADER := """
shader_type spatial;
uniform vec4 c1 : source_color;
uniform vec4 c2 : source_color;
uniform vec4 c3 : source_color;
uniform vec4 sand : source_color;
uniform vec4 rock : source_color;
uniform float rough = 0.9;
uniform sampler2D ntex : repeat_enable, filter_linear_mipmap;
uniform sampler2D gtex : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D gnrm : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D rktex : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D rknrm : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D shtex : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform float water_y = -1.6;
uniform float wet = 0.0;
uniform float caustics = 0.0;
//#CLOUDS
varying vec3 wp;
varying vec3 wn;
void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}
void fragment() {
	vec2 uv = wp.xz;
	float n = texture(ntex, uv * 0.006).r;
	float n2 = texture(ntex, uv * 0.045).r;
	vec3 tint = mix(c1.rgb, c2.rgb, smoothstep(0.3, 0.7, n));
	tint = mix(tint, c3.rgb, smoothstep(0.6, 0.85, n2) * 0.5);
	vec3 g = texture(gtex, uv * 0.11, 0.6).rgb;
	float gl = dot(g, vec3(0.3, 0.59, 0.11));
	vec3 col = mix(g * mix(vec3(1.0), tint * 1.9, 0.55), tint * (0.55 + gl * 1.0), 0.5);
	float slope = smoothstep(0.92, 0.72, wn.y);
	vec3 r = texture(rktex, uv * 0.07).rgb * rock.rgb * 1.4;
	col = mix(col, r, slope);
	float shore = smoothstep(0.35, -0.6, wp.y + n2 * 0.4);
	col = mix(col, texture(shtex, uv * 0.14).rgb * mix(vec3(1.0), sand.rgb * 1.5, 0.5), shore);
	// damp, darker and shinier ground just above the waterline
	float wl = wp.y - water_y;
	float damp = wet * (1.0 - smoothstep(0.05, 0.8 + n2 * 0.4, wl)) * step(-0.5, wl);
	col *= 1.0 - damp * 0.32;
	// large-scale light/dark patches so wide fields don't look tiled
	col *= 0.9 + 0.2 * smoothstep(0.25, 0.75, texture(ntex, uv * 0.0025).r);
	col *= cloud_shade(wp);
	float cfade = 1.0 - smoothstep(25.0, 75.0, length(wp - CAMERA_POSITION_WORLD));
	EMISSION = vec3(0.55, 0.85, 1.0) * caustic(wp) * caustics * 0.4 * cfade;
	ALBEDO = col;
	ROUGHNESS = mix(mix(rough, 0.95, slope), 0.35, damp);
	NORMAL_MAP = mix(texture(gnrm, uv * 0.11).rgb, texture(rknrm, uv * 0.07).rgb, slope);
	NORMAL_MAP_DEPTH = 1.0;
}
"""

const SKY_SHADER := """
shader_type sky;
uniform vec4 top : source_color;
uniform vec4 hor : source_color;
uniform vec4 sun_col : source_color;
uniform vec4 cloud_col : source_color;
uniform float cloud_amount = 0.5;
uniform float stars = 0.0;
uniform float aurora = 0.0;
uniform sampler2D cloud_noise : repeat_enable, filter_linear_mipmap;
float hash3(vec3 p) { return fract(sin(dot(p, vec3(12.9898, 78.233, 37.719))) * 43758.5453); }
void sky() {
	vec3 d = EYEDIR;
	float h = clamp(d.y, 0.0, 1.0);
	vec3 col = mix(hor.rgb, top.rgb, pow(h, 0.55));
	if (d.y < 0.0) { col = mix(hor.rgb, hor.rgb * 0.8, clamp(-d.y * 4.0, 0.0, 1.0)); }
	float sd = max(dot(d, LIGHT0_DIRECTION), 0.0);
	col += sun_col.rgb * (pow(sd, 900.0) * 10.0 + pow(sd, 10.0) * 0.35 + pow(sd, 3.0) * 0.08);
	if (stars > 0.0 && d.y > 0.0) {
		vec3 cell = floor(d * 260.0);
		float h1 = hash3(cell);
		col += vec3(0.9, 0.95, 1.0) * step(0.9975, h1) * stars * smoothstep(0.02, 0.3, d.y) * (0.6 + 0.4 * sin(TIME * 2.0 + h1 * 60.0));
	}
	if (aurora > 0.0 && d.y > 0.0) {
		// northern lights over one half of the sky: two thin waving curtains with vertical streaks,
		// green at the bottom fading to violet on top
		vec2 au = d.xz / (d.y + 0.35);
		float hgt = smoothstep(0.04, 0.16, d.y) * (1.0 - smoothstep(0.35, 0.7, d.y));
		float side = smoothstep(-0.85, 0.15, dot(normalize(d.xz + vec2(0.0001)), vec2(0.6, -0.8)));
		float glow = 0.0;
		for (int k = 0; k < 2; k++) {
			float fk = float(k);
			float w = au.y * 0.5 + fk * 0.6 + sin(au.x * 0.9 + TIME * 0.12 + fk * 2.1) * 0.28 + sin(au.x * 2.3 - TIME * 0.09) * 0.08;
			float band = exp(-pow(w + 0.6, 2.0) * 28.0);
			float rays = texture(cloud_noise, vec2(au.x * 0.9 + fk * 0.37 + TIME * 0.004, 0.31 + fk * 0.2)).r;
			glow += band * (0.35 + smoothstep(0.35, 0.8, rays)) * (1.0 - fk * 0.4);
		}
		vec3 ac = mix(vec3(0.15, 1.0, 0.55), vec3(0.55, 0.3, 1.0), smoothstep(0.15, 0.45, d.y));
		col += ac * glow * hgt * side * aurora * 0.75;
	}
	if (d.y > 0.01) {
		vec2 uv = d.xz / (d.y + 0.08) * 0.12 + vec2(TIME * 0.002, TIME * 0.001);
		float n = texture(cloud_noise, uv).r * 0.65 + texture(cloud_noise, uv * 2.6 + 0.3).r * 0.35;
		float c = smoothstep(1.0 - cloud_amount, 1.0 - cloud_amount + 0.22, n) * smoothstep(0.01, 0.22, d.y);
		vec3 cc = cloud_col.rgb * mix(0.78, 1.08, smoothstep(0.4, 0.9, n)) + sun_col.rgb * pow(sd, 6.0) * 0.4;
		col = mix(col, cc, c * 0.92);
	}
	COLOR = col;
}
"""

const WATER_SHADER := """
shader_type spatial;
render_mode specular_schlick_ggx;
uniform vec4 deep : source_color;
uniform vec4 shallow : source_color;
uniform vec4 sand : source_color = vec4(0.85, 0.75, 0.55, 1.0);
uniform sampler2D nrm : hint_normal, repeat_enable, filter_linear_mipmap;
uniform sampler2D hmap : filter_linear, repeat_disable;
uniform vec2 h_origin = vec2(0.0);
uniform float h_size = 1.0;
uniform float h_lo = -8.0;
uniform float h_hi = 6.0;
uniform float foam = 1.0;
uniform float speed = 1.0;
uniform float gloss = 1.0;
varying vec3 wp;
void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	VERTEX.y += sin(wp.x * 0.08 + TIME * 1.3 * speed) * 0.12 + cos(wp.z * 0.07 + TIME * speed) * 0.12;
}
void fragment() {
	vec2 uv = wp.xz * 0.025;
	vec3 a = texture(nrm, uv + vec2(TIME * 0.02, TIME * 0.013) * speed).rgb;
	vec3 b = texture(nrm, uv * 1.7 - vec2(TIME * 0.017, -TIME * 0.011) * speed).rgb;
	vec3 c = texture(nrm, uv * 5.3 + vec2(TIME * 0.05, TIME * 0.03) * speed).rgb;
	NORMAL_MAP = normalize(a + b + c * 0.6 - 1.3) * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = 1.0;
	// water depth from the terrain heightmap baked when the track was built
	vec2 huv = (wp.xz - h_origin) / h_size;
	float inside = step(abs(huv.x - 0.5), 0.499) * step(abs(huv.y - 0.5), 0.499);
	float ground = mix(h_lo, h_hi, texture(hmap, clamp(huv, 0.0, 1.0)).r);
	float d = mix(8.0, wp.y - ground, inside);
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	vec3 col = mix(shallow.rgb * 1.1, deep.rgb, smoothstep(0.2, 4.0, d));
	// the sandy bottom shows through in the shallows
	col = mix(sand.rgb * 0.8, col, smoothstep(0.0, 0.9, d) * 0.85 + 0.15);
	col = mix(col, shallow.rgb, fres * 0.45);
	// shoreline foam: a fringe that laps in and out with a little noise
	float fn = c.g;
	float band = 1.0 - smoothstep(0.0, 0.35 + fn * 0.45, d);
	float lap = 0.5 + 0.5 * sin(d * 10.0 - TIME * 2.4 * speed + fn * 7.0);
	float f = clamp(band * (0.45 + 0.55 * lap) + band * band * 0.4, 0.0, 1.0) * foam * step(-0.4, d);
	ALBEDO = mix(col, vec3(0.97, 0.98, 1.0), f * 0.9);
	ROUGHNESS = mix(mix(0.3, 0.05, gloss), 0.75, f);
	SPECULAR = mix(0.8 * gloss, 0.3, f);
	EMISSION = shallow.rgb * fres * 0.2 * gloss;
}
"""

## sea of clouds below a floating island: billowing white with soft shading, thicker against the cliffs
const CLOUDSEA_SHADER := """
shader_type spatial;
render_mode diffuse_lambert_wrap, specular_disabled;
uniform vec4 shade : source_color;
uniform vec4 lit : source_color;
uniform sampler2D ntex : repeat_enable, filter_linear_mipmap;
uniform sampler2D hmap : filter_linear, repeat_disable;
uniform vec2 h_origin = vec2(0.0);
uniform float h_size = 1.0;
uniform float h_lo = -8.0;
uniform float h_hi = 6.0;
varying vec3 wp;
void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	VERTEX.y += (texture(ntex, wp.xz * 0.004 + vec2(TIME * 0.002, 0.0)).r - 0.5) * 3.0;
}
void fragment() {
	vec2 uv = wp.xz * 0.006;
	float n = texture(ntex, uv + vec2(TIME * 0.004, TIME * 0.002)).r * 0.6 + texture(ntex, uv * 3.1 - vec2(TIME * 0.006, 0.0)).r * 0.4;
	float puff = smoothstep(0.3, 0.8, n);
	vec2 huv = (wp.xz - h_origin) / h_size;
	float inside = step(abs(huv.x - 0.5), 0.499) * step(abs(huv.y - 0.5), 0.499);
	float d = mix(8.0, wp.y - mix(h_lo, h_hi, texture(hmap, clamp(huv, 0.0, 1.0)).r), inside);
	float rim = 1.0 - smoothstep(0.0, 2.5, d);
	ALBEDO = mix(shade.rgb * 0.82, lit.rgb, clamp(puff + rim * 0.5, 0.0, 1.0));
	ROUGHNESS = 1.0;
	EMISSION = lit.rgb * (0.08 + puff * 0.14);
	BACKLIGHT = vec3(0.4);
}
"""

const LAVA_SHADER := """
shader_type spatial;
uniform vec4 hot : source_color;
uniform vec4 crust : source_color;
uniform sampler2D ntex : repeat_enable, filter_linear_mipmap;
uniform sampler2D hmap : filter_linear, repeat_disable;
uniform vec2 h_origin = vec2(0.0);
uniform float h_size = 1.0;
uniform float h_lo = -8.0;
uniform float h_hi = 6.0;
varying vec3 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; VERTEX.y += sin(wp.x * 0.05 + TIME) * 0.15; }
void fragment() {
	vec2 uv = wp.xz * 0.01;
	float n = texture(ntex, uv + vec2(TIME * 0.01, TIME * 0.007)).r;
	float n2 = texture(ntex, uv * 2.3 - vec2(TIME * 0.012, 0.0)).r;
	float n3 = texture(ntex, uv * 7.0 + vec2(0.0, TIME * 0.02)).r;
	float h = smoothstep(0.42, 0.7, n * 0.6 + n2 * 0.5);
	// thin glowing cracks between dark cooled plates
	float crack = 1.0 - smoothstep(0.0, 0.06, abs(n3 - 0.5));
	vec2 huv = (wp.xz - h_origin) / h_size;
	float inside = step(abs(huv.x - 0.5), 0.499) * step(abs(huv.y - 0.5), 0.499);
	float d = mix(8.0, wp.y - mix(h_lo, h_hi, texture(hmap, clamp(huv, 0.0, 1.0)).r), inside);
	float rim = 1.0 - smoothstep(0.0, 0.9, d);
	float hot_amt = clamp(h + crack * 0.7 + rim, 0.0, 1.0);
	ALBEDO = mix(vec3(0.09, 0.04, 0.035), hot.rgb, hot_amt);
	float pulse = 0.65 + 0.35 * sin(TIME * 2.0 + n * 10.0);
	EMISSION = (mix(hot.rgb * 0.35, crust.rgb * 3.0, h) + crust.rgb * crack * 2.0 + vec3(1.0, 0.85, 0.5) * rim * 3.0) * pulse;
	ROUGHNESS = mix(0.85, 0.5, hot_amt);
}
"""

## cloth pennant: tapers to a point, ripples in the wind (more at the free end), colour per instance (sRGB)
const FLAG_SHADER := """
shader_type spatial;
render_mode cull_disabled;
varying vec3 col;
void vertex() {
	vec3 o = MODEL_MATRIX[3].xyz;
	float ph = o.x * 0.37 + o.z * 0.21;
	float u = UV.x;
	VERTEX.z += sin(u * 5.5 - TIME * 7.0 + ph) * 0.13 * u + sin(u * 11.0 - TIME * 11.0 + ph) * 0.03 * u;
	VERTEX.y -= u * u * 0.08;
	col = pow(COLOR.rgb, vec3(2.2));
}
void fragment() {
	if (abs(UV.y - 0.5) > 0.5 * (1.0 - UV.x * 0.9)) { discard; }
	float fold = 0.85 + 0.15 * sin(UV.x * 5.5 - TIME * 7.0);
	ALBEDO = col * fold;
	ROUGHNESS = 0.75;
	BACKLIGHT = col * 0.4;
}
"""

## seaweed fronds waving in the current: the sway grows with height
const KELP_SHADER := """
shader_type spatial;
render_mode cull_disabled;
varying float hgt;
void vertex() {
	hgt = VERTEX.y;
	vec3 o = MODEL_MATRIX[3].xyz;
	float ph = o.x * 0.3 + o.z * 0.17;
	float k = max(VERTEX.y, 0.0);
	VERTEX.x += sin(TIME * 1.1 + ph + VERTEX.y * 0.6) * 0.045 * k * k * 0.25;
	VERTEX.z += cos(TIME * 0.8 + ph + VERTEX.y * 0.4) * 0.03 * k * k * 0.25;
}
void fragment() {
	vec3 c = mix(vec3(0.16, 0.36, 0.1), vec3(0.5, 0.75, 0.25), clamp(hgt / 7.0, 0.0, 1.0));
	ALBEDO = c;
	ROUGHNESS = 0.6;
	BACKLIGHT = c * 0.6;
}
"""

## tunnel lining: rock/concrete lit in pools under the ceiling lamps (same spacing as the road pools),
## dark between them, optional neon strips along the walls
const TUNNEL_SHADER := """
shader_type spatial;
render_mode cull_disabled;
uniform vec4 tint : source_color;
uniform vec4 lamp : source_color;
uniform vec4 strip : source_color;
uniform float strip_amt = 0.0;
uniform sampler2D tex : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D nrm : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
varying vec3 wp;
varying vec3 wn;
void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}
void fragment() {
	vec3 bw = pow(abs(wn), vec3(4.0));
	bw /= (bw.x + bw.y + bw.z);
	vec3 t = texture(tex, wp.zy * 0.12).rgb * bw.x + texture(tex, wp.xz * 0.12).rgb * bw.y + texture(tex, wp.xy * 0.12).rgb * bw.z;
	vec3 col = t * tint.rgb;
	float pool = pow(0.5 + 0.5 * cos(UV.y * 6.28318 * 1.25), 4.0);
	float up = sin(UV.x * 3.14159);
	// lamps hang from the crown: bright pools near the top that fade down the walls
	float lit = pool * (0.45 + 0.55 * up) * 1.6 + 0.3 + 0.25 * up;
	float edge = abs(UV.x - 0.5) * 2.0;
	float st = strip_amt * (1.0 - smoothstep(0.0, 0.015, abs(edge - 0.82)));
	ALBEDO = col * 0.7;
	ROUGHNESS = 0.92;
	NORMAL_MAP = texture(nrm, wp.xz * 0.12 + wp.y * 0.05).rgb;
	// dark rock still catches some lamp light
	EMISSION = max(col, tint.rgb * 0.22) * mix(vec3(1.0), lamp.rgb, 0.6) * lit + strip.rgb * st * 2.5;
}
"""

const PAD_SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled;
uniform vec4 a : source_color = vec4(1.0, 0.85, 0.2, 1.0);
uniform vec4 b : source_color = vec4(1.0, 0.35, 0.05, 1.0);
uniform float gain = 1.35;
void fragment() {
	float y = fract(UV.y * 3.0 + TIME * 2.5);
	float chev = step(abs(UV.x - 0.5) * 1.3, y - 0.2) * step(y, abs(UV.x - 0.5) * 1.3 + 0.55);
	vec3 col = mix(a.rgb, b.rgb, chev);
	float rim = 1.0 - step(0.05, UV.x) * step(UV.x, 0.95) * step(0.03, UV.y) * step(UV.y, 0.97);
	col = mix(col, vec3(0.12, 0.1, 0.08), rim);
	ALBEDO = col * gain;
	float edge = step(0.06, UV.x) * step(UV.x, 0.94);
	ALPHA = 0.92;
}
"""

func _road() -> void:
	var road_mat := _shader_mat(ROAD_SHADER, {
		"c1": _col(theme["road"][0]), "c2": _col(theme["road"][1]), "c3": _col(theme["road"][2]),
		"rough": 0.45 if def["theme"] == "ice" else 0.85,
		"ntex": _noise_tex(0.02), "rtex": _ptex(theme["road_tex"], "diff"), "rnrm": _ptex(theme["road_tex"], "nor"),
		"caustics": float(theme.get("caustics", 0.0))})
	var solid := func(i: int) -> bool: return f_gap[i] == 0 and f_gap[(i + 1) % N] == 0
	var ground_road := func(i: int) -> bool: return solid.call(i) and f_bridge[i] == 0
	var deck_road := func(i: int) -> bool: return solid.call(i) and f_bridge[i] == 1
	_add_mesh(_ribbon(-half, half, 0.03, 10.0, false, ground_road, true), road_mat, false)
	# bridge decks get their own surface (planks / steel / stone)
	var styles := {}
	for i in bridge_style:
		styles[bridge_style[i]] = true
	for st_name in styles:
		var tex: String = {"wood": "brown_planks_03", "metal": "metal_plate", "stone": "cobblestone_floor_01", "candy": "concrete_tiles"}.get(st_name, "brown_planks_03")
		var dc: Color = {"wood": Color(0.78, 0.55, 0.36), "metal": Color(0.62, 0.64, 0.68), "stone": Color(0.76, 0.72, 0.66), "candy": Color(0.93, 0.72, 0.42)}.get(st_name, Color(0.75, 0.7, 0.65))
		var dm := _shader_mat(ROAD_SHADER, {"c1": dc, "c2": dc.darkened(0.1), "c3": dc.lightened(0.1), "paint": 0.3, "rough": 0.6 if st_name == "metal" else 0.8,
			"ntex": _noise_tex(0.02), "rtex": _ptex(tex, "diff"), "rnrm": _ptex(tex, "nor")})
		var this_style := func(i: int) -> bool: return deck_road.call(i) and bridge_style.get(i, "") == st_name
		_add_mesh(_ribbon(-half - 1.3, half + 1.3, 0.03, 10.0, false, this_style, true), dm, false)
		var under := _mat({"wood": "5a3a22", "metal": "3a3f48", "stone": "8a8478", "candy": "e87aa8"}.get(st_name, "5a3a22"), 0.8)
		under.cull_mode = BaseMaterial3D.CULL_DISABLED
		_add_mesh(_ribbon(-half - 1.3, half + 1.3, -0.7, 10.0, false, this_style), under, true)
		for s in [-1.0, 1.0]:
			_add_mesh(_skirt(s * (half + 1.3), -0.7, this_style, true), under, true)
	# stone kerbs (or painted stripes in the city) and themed borders
	var bd: Dictionary = BORDERS.get(def["theme"], BORDERS["beach"])
	var kc: Array = bd["curb"]
	var km := _shader_mat(KERB_SHADER, {"k1": _col(kc[0]), "k2": _col(kc[1]), "grout": 0.0 if bd["kind"] == "barrier" else 1.0,
		"glow": _col(bd.get("glow", "000000")), "rtex": _ptex(theme["rock_tex"], "diff")})
	var kerb_keep := func(i: int) -> bool: return ground_road.call(i)
	for s in [-1.0, 1.0]:
		_add_mesh(_ribbon(s * half, s * (half + 1.3), 0.07, 2.2, true, kerb_keep), km, false)
	var sk := StandardMaterial3D.new()
	sk.albedo_texture = _noise_tex(0.04)
	sk.albedo_color = _col(theme["skirt"][0]).lerp(Color.WHITE, 0.15)
	sk.uv1_triplanar = true
	sk.uv1_scale = Vector3(0.2, 0.2, 0.2)
	sk.normal_enabled = true
	sk.normal_texture = _noise_tex(0.06, true, true)
	sk.roughness = 0.95
	for s in [-1.0, 1.0]:
		_add_mesh(_skirt(s * (half + 1.3), -4.0, ground_road), sk, true)
	var open_ground := func(i: int) -> bool: return ground_road.call(i) and f_tunnel[i] == 0
	var in_tunnel := func(i: int) -> bool: return ground_road.call(i) and f_tunnel[i] == 1
	_border(bd["kind"], open_ground, bd)
	_border("barrier", in_tunnel, bd)
	for st_name in styles:
		var this_style := func(i: int) -> bool: return deck_road.call(i) and bridge_style.get(i, "") == st_name
		var bb: Dictionary = {"wood": {"kind": "fence", "wood": "8a5a32"}, "metal": {"kind": "barrier"}, "stone": {"kind": "stone", "stone": "a8a090", "top": "8aa060"},
			"candy": {"kind": "barrier", "wall": "7ad0ff", "wall2": "ffffff"}}[st_name]
		_border(bb["kind"], this_style, bb, 0.0)

const BORDERS := {
	"beach": {"kind": "fence", "wood": "b98048", "rope": true, "curb": ["eedab0", "cdb48a"]},
	"jungle": {"kind": "stone", "stone": "a49e88", "top": "5d9a34", "curb": ["9a9682", "7a7664"]},
	"volcano": {"kind": "stone", "stone": "3e3432", "glow": "ff5a10", "curb": ["50443f", "342b29"]},
	"ice": {"kind": "ice", "stone": "a8dcff", "top": "ffffff", "curb": ["eef7ff", "b4d8f4"]},
	"desert": {"kind": "stone", "stone": "cc7a48", "top": "eab580", "curb": ["e0a874", "bf7f4e"]},
	"city": {"kind": "barrier", "curb": ["ffcf3a", "1a1a1a"], "wall": "ffcf3a", "wall2": "1a1a1a"},
	"port": {"kind": "fence", "wood": "7a5232", "rope": true, "curb": ["d0c2a2", "aa9a7c"]},
	"autumn": {"kind": "fence", "wood": "6e4a2c", "curb": ["b0a896", "8c8474"]},
	"cave": {"kind": "stone", "stone": "4e4250", "glow": "33e8ff", "curb": ["5e525c", "403640"]},
	"swamp": {"kind": "fence", "wood": "5a4028", "rope": true, "curb": ["8e8a6e", "6e6a52"]},
	"ruins": {"kind": "stone", "stone": "dcbc84", "top": "6aa040", "curb": ["e4d0a8", "c4ac84"]},
	"meadow": {"kind": "fence", "wood": "eadfcc", "curb": ["e0d4b0", "c0b08c"]},
	"castle": {"kind": "stone", "stone": "6a6672", "glow": "9a5aff", "curb": ["8a8494", "666070"]},
	"lab": {"kind": "barrier", "curb": ["5aff3a", "1a1a1a"], "wall": "5aff3a", "wall2": "1a1a1a"},
	"stadium": {"kind": "barrier", "curb": ["e5392b", "ffffff"], "wall": "ffffff", "wall2": "2f7de0"},
	"sunset": {"kind": "fence", "wood": "8a5a32", "rope": true, "curb": ["f4dcb8", "cfae86"]},
	"aurora": {"kind": "ice", "stone": "a8dcff", "top": "ffffff", "curb": ["eef7ff", "9cc4ea"]},
	"candy": {"kind": "barrier", "curb": ["ff5a9a", "ffffff"], "wall": "ff5a9a", "wall2": "ffffff"},
	"reef": {"kind": "stone", "stone": "d8b8a0", "top": "ff8a80", "curb": ["f0e2c4", "d6c4a2"]},
	"skyland": {"kind": "stone", "stone": "f0ece2", "top": "8ac060", "curb": ["fff8ea", "e2dac6"]},
	"sakura": {"kind": "fence", "wood": "c8342a", "curb": ["e4dccb", "c8c0ae"]},
}

const KERB_SHADER := """
shader_type spatial;
uniform vec4 k1 : source_color;
uniform vec4 k2 : source_color;
uniform vec4 glow : source_color;
uniform float grout = 1.0;
uniform sampler2D rtex : source_color, repeat_enable, filter_linear_mipmap;
float h1(float x) { return fract(sin(x * 91.7) * 43758.5); }
void fragment() {
	float u = UV.y * 1.6;
	float id = floor(u);
	float f = fract(u);
	float r = h1(id);
	vec3 base = mix(k1.rgb, k2.rgb, grout > 0.5 ? step(0.5, r) * 0.6 + r * 0.3 : mod(id, 2.0));
	vec3 t = texture(rtex, vec2(UV.x * 0.7, UV.y * 0.6)).rgb;
	float tl = dot(t, vec3(0.3, 0.59, 0.11));
	vec3 col = base * mix(1.0, 0.65 + tl * 0.8, grout);
	float edge = min(min(f, 1.0 - f) * 6.0, min(UV.x, 1.0 - UV.x) * 9.0);
	float bev = smoothstep(0.0, 0.35, edge);
	col *= mix(1.0, mix(0.35, 1.0, bev) * (0.95 + 0.1 * (1.0 - UV.x)), grout);
	ALBEDO = col;
	ROUGHNESS = mix(0.55, 0.9, grout);
	EMISSION = glow.rgb * (1.0 - bev) * grout * 2.0 * (0.7 + 0.3 * sin(TIME * 2.0 + id));
	NORMAL_MAP = vec3(0.5 + (UV.x < 0.5 ? -0.25 : 0.25) * (1.0 - bev) * grout, 0.5, 1.0);
}
"""

const BORDER_SHADER := """
shader_type spatial;
uniform vec4 stone : source_color;
uniform vec4 top : source_color;
uniform vec4 glow : source_color;
uniform float top_amt = 0.0;
uniform float rough = 0.9;
uniform float ice = 0.0;
uniform sampler2D tex : source_color, repeat_enable, filter_linear_mipmap;
uniform sampler2D nrm : hint_normal, repeat_enable, filter_linear_mipmap;
//#CLOUDS
varying vec3 wp;
varying vec3 wn;
varying float ly;
void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	ly = VERTEX.y;
}
void fragment() {
	vec3 bw = pow(abs(wn), vec3(4.0));
	bw /= (bw.x + bw.y + bw.z);
	vec3 t = texture(tex, wp.zy * 0.35).rgb * bw.x + texture(tex, wp.xz * 0.35).rgb * bw.y + texture(tex, wp.xy * 0.35).rgb * bw.z;
	float tl = dot(t, vec3(0.3, 0.59, 0.11));
	vec3 col = stone.rgb * COLOR.rgb * (0.55 + tl * 0.9);
	float tp = smoothstep(0.55, 0.85, wn.y) * top_amt;
	col = mix(col, top.rgb * (0.7 + tl * 0.6), tp);
	col *= mix(0.55, 1.0, smoothstep(-0.3, 0.35, ly));
	ALBEDO = col * cloud_shade(wp);
	ROUGHNESS = mix(rough, 0.95, tp);
	SPECULAR = mix(0.5, 0.9, ice);
	RIM = ice * 0.8;
	RIM_TINT = 0.2;
	EMISSION = glow.rgb * smoothstep(0.15, -0.35, ly) * 2.5 + stone.rgb * ice * 0.25;
}
"""

var _stone_cache: Array = []

func _stone_meshes() -> Array:
	if not _stone_cache.is_empty():
		return _stone_cache
	var r := RandomNumberGenerator.new()
	r.seed = 7
	for v in 3:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		# chamfered block: bottom ring (buried), mid ring, inset top ring, top cap
		var rings := [[1.0, -0.45], [1.0, 0.62], [0.78, 0.95]]
		var cs := [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]
		var pts := []
		for rg in rings:
			var ring := []
			for c in cs:
				ring.append(Vector3(c.x * 0.5 * rg[0] + r.randf_range(-0.05, 0.05), rg[1] + r.randf_range(-0.06, 0.06), c.y * 0.5 * rg[0] + r.randf_range(-0.05, 0.05)))
			pts.append(ring)
		for k in 2:
			for c in 4:
				var a: Vector3 = pts[k][c]
				var b: Vector3 = pts[k][(c + 1) % 4]
				var a2: Vector3 = pts[k + 1][c]
				var b2: Vector3 = pts[k + 1][(c + 1) % 4]
				var out := (a + b) * 0.5
				out.y = 0.0
				_tri(st, a, a2, b, out)
				_tri(st, b, a2, b2, out)
		var tp: Array = pts[2]
		_tri(st, tp[0], tp[1], tp[2], Vector3.UP)
		_tri(st, tp[0], tp[2], tp[3], Vector3.UP)
		st.generate_normals()
		_stone_cache.append(st.commit())
	return _stone_cache

## themed border along the outer edge of the kerbs on the samples where keep(i) holds
func _border(kind: String, keep: Callable, bd: Dictionary, extra := 0.0) -> void:
	var any := false
	for i in N:
		if keep.call(i):
			any = true
			break
	if not any:
		return
	var edge := half + 1.3 + extra
	if kind == "barrier":
		var c1: String = bd.get("wall", theme["wall"])
		var c2: String = bd.get("wall2", theme["wall2"])
		var wall_img := Image.create(2, 16, false, Image.FORMAT_RGB8)
		for y in 16:
			for x in 2:
				wall_img.set_pixel(x, y, _col(c1) if y < 8 else _col(c2))
		var wm := StandardMaterial3D.new()
		wm.albedo_texture = ImageTexture.create_from_image(wall_img)
		wm.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
		wm.roughness = 0.45
		wm.metallic = 0.1
		if theme.get("neon", false):
			wm.emission_enabled = true
			wm.emission = _col(c1) * 0.35
		for s in [-1.0, 1.0]:
			_add_mesh(_wall(s * edge, s, keep), wm, true)
		return
	if kind == "stone" or kind == "ice":
		var meshes := _stone_meshes()
		var tfs := [[], [], []]
		var cols := [[], [], []]
		for s in [-1.0, 1.0]:
			var acc := 0.0
			for i in N:
				acc += seg
				if not keep.call(i) or acc < 2.15:
					continue
				acc = 0.0
				var sc := Vector3(rng.randf_range(1.9, 2.3), rng.randf_range(0.75, 1.1), rng.randf_range(1.0, 1.25))
				var lat: float = s * (edge + 0.1 + sc.x * 0.5)
				var yaw := heading_at(i) + rng.randf_range(-0.06, 0.06)
				if kind == "ice":
					sc.y *= 1.15
				var tf := Transform3D(Basis(Vector3.UP, yaw) * Basis.from_scale(sc), Vector3(px[i] + nx[i] * lat, py[i], pz[i] + nz[i] * lat))
				var v := rng.randi() % 3
				tfs[v].append(tf)
				var g := rng.randf_range(0.82, 1.1)
				cols[v].append(Color(g, g, g))
		var mat := _shader_mat(BORDER_SHADER, {"stone": _col(bd.get("stone", "a0a0a0")), "top": _col(bd.get("top", "ffffff")),
			"top_amt": 1.0 if bd.has("top") else 0.0, "glow": _col(bd.get("glow", "000000")),
			"rough": 0.12 if kind == "ice" else 0.9, "ice": 1.0 if kind == "ice" else 0.0,
			"tex": _ptex("snow_02" if kind == "ice" else theme["rock_tex"], "diff"), "nrm": _ptex(theme["rock_tex"], "nor")})
		for v in 3:
			var m: ArrayMesh = (meshes[v] as ArrayMesh).duplicate()
			m.surface_set_material(0, mat)
			_multi("stone%d" % v, tfs[v], true, cols[v], m)
		return
	# wooden fence: posts + two rails (rope on beach/port)
	var wood := _shader_mat(BORDER_SHADER, {"stone": _col(bd.get("wood", "8a5a32")), "top": Color.WHITE, "top_amt": 0.0, "glow": Color.BLACK,
		"rough": 0.85, "ice": 0.0, "tex": _ptex("brown_planks_03", "diff"), "nrm": _ptex("brown_planks_03", "nor")})
	var post_tf := []
	var post_col := []
	for s in [-1.0, 1.0]:
		var acc := 99.0
		for i in N:
			acc += seg
			if not keep.call(i) or acc < 3.0:
				continue
			acc = 0.0
			var lat: float = s * (edge + 0.35)
			post_tf.append(Transform3D(Basis(Vector3.UP, heading_at(i) + rng.randf_range(-0.1, 0.1)).rotated(Vector3(tx[i], 0, tz[i]).normalized(), rng.randf_range(-0.05, 0.05)), Vector3(px[i] + nx[i] * lat, py[i] + 0.5, pz[i] + nz[i] * lat)))
			var g := rng.randf_range(0.8, 1.1)
			post_col.append(Color(g, g, g))
	var post := _box(0.3, 1.6, 0.3)
	post.material = wood
	_multi("post", post_tf, true, post_col, post)
	var rope: bool = bd.get("rope", false)
	var rail_mat: Material = wood
	if rope:
		rail_mat = _mat("d8c08a", 0.9)
	for s in [-1.0, 1.0]:
		for y in ([0.95] if rope else [0.55, 1.05]):
			_add_mesh(_rail(s * (edge + 0.35), y, 0.08 if rope else 0.16, 0.08 if rope else 0.24, keep), rail_mat, true)

## a thin rectangular rail following the track at a given lateral offset and height
func _rail(lat: float, y: float, w: float, h: float, keep: Callable) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var prof := [[-w, -h], [w, -h], [w, h], [-w, h]]
	var any := false
	for i in N:
		var j := (i + 1) % N
		if not keep.call(i) or not keep.call(j):
			continue
		any = true
		for k in 4:
			var p0: Array = prof[k]
			var p1: Array = prof[(k + 1) % 4]
			var a0 := Vector3(px[i] + nx[i] * (lat + p0[0]), py[i] + y + p0[1], pz[i] + nz[i] * (lat + p0[0]))
			var a1 := Vector3(px[i] + nx[i] * (lat + p1[0]), py[i] + y + p1[1], pz[i] + nz[i] * (lat + p1[0]))
			var b0 := Vector3(px[j] + nx[j] * (lat + p0[0]), py[j] + y + p0[1], pz[j] + nz[j] * (lat + p0[0]))
			var b1 := Vector3(px[j] + nx[j] * (lat + p1[0]), py[j] + y + p1[1], pz[j] + nz[j] * (lat + p1[0]))
			var c := Vector3(px[i] + nx[i] * lat, py[i] + y, pz[i] + nz[i] * lat)
			var out := (a0 + a1) * 0.5 - c
			_tri(st, a0, a1, b0, out)
			_tri(st, b0, a1, b1, out)
	if not any:
		return ArrayMesh.new()
	st.generate_normals()
	return st.commit()

## add a triangle wound so its front face points along `out`
func _tri(st: SurfaceTool, p0: Vector3, p1: Vector3, p2: Vector3, out: Vector3) -> void:
	st.set_color(Color.WHITE)
	if (p2 - p0).cross(p1 - p0).dot(out) >= 0.0:
		st.add_vertex(p0)
		st.add_vertex(p1)
		st.add_vertex(p2)
	else:
		st.add_vertex(p0)
		st.add_vertex(p2)
		st.add_vertex(p1)

func _ribbon(a: float, b: float, dy: float, vs: float, flip := false, keep := Callable(), tunnel_col := false) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var any := false
	for i in N:
		if keep.is_valid() and not keep.call(i):
			continue
		any = true
		var j := (i + 1) % N
		var v0 := i * seg / vs
		var v1 := (i + 1) * seg / vs
		var A := Vector3(px[i] + nx[i] * a, py[i] + dy, pz[i] + nz[i] * a)
		var B := Vector3(px[i] + nx[i] * b, py[i] + dy, pz[i] + nz[i] * b)
		var C := Vector3(px[j] + nx[j] * a, py[j] + dy, pz[j] + nz[j] * a)
		var D := Vector3(px[j] + nx[j] * b, py[j] + dy, pz[j] + nz[j] * b)
		var street := 1.0 if theme.get("neon", false) else 0.0
		var ci := Color(max(float(f_tunnel[i]), street), 0, 0)
		var cj := Color(max(float(f_tunnel[j]), street), 0, 0)
		var tri := [[A, Vector2(0.0, v0), ci], [C, Vector2(0.0, v1), cj], [B, Vector2(1.0, v0), ci], [B, Vector2(1.0, v0), ci], [C, Vector2(0.0, v1), cj], [D, Vector2(1.0, v1), cj]]
		var up_ok := (B - A).cross(C - A).y > 0.0
		if not up_ok:
			tri = [tri[0], tri[2], tri[1], tri[3], tri[5], tri[4]]
		for t in tri:
			if tunnel_col:
				st.set_color(t[2])
			st.set_uv(t[1])
			st.add_vertex(t[0])
	if not any:
		return ArrayMesh.new()
	st.generate_normals()
	st.generate_tangents()
	return st.commit()

func _skirt(lat: float, bottom: float, keep := Callable(), rel := false) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var any := false
	for i in N:
		if keep.is_valid() and not keep.call(i):
			continue
		any = true
		var j := (i + 1) % N
		var A := Vector3(px[i] + nx[i] * lat, py[i] + 0.05, pz[i] + nz[i] * lat)
		var C := Vector3(px[j] + nx[j] * lat, py[j] + 0.05, pz[j] + nz[j] * lat)
		var B := Vector3(A.x, (py[i] + bottom) if rel else bottom, A.z)
		var D := Vector3(C.x, (py[j] + bottom) if rel else bottom, C.z)
		for v in [A, B, C, C, B, D]:
			st.set_uv(Vector2(0, 0))
			st.add_vertex(v)
	if not any:
		return ArrayMesh.new()
	st.generate_normals()
	return st.commit()

func _wall(lat: float, s: float, keep := Callable()) -> ArrayMesh:
	# a rounded barrier: inner face, top, outer face
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var prof := [[0.0, 0.0], [0.0, 0.75], [0.15, 0.95], [0.45, 0.95], [0.6, 0.75], [0.6, -0.3]]
	var any := false
	for i in N:
		if keep.is_valid() and not keep.call(i):
			continue
		any = true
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
	if not any:
		return ArrayMesh.new()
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
var tgrid := PackedFloat32Array()
var tres := 128
var tsize := 1.0
var torigin := Vector2.ZERO
var hill_noise := FastNoiseLite.new()
var hill_amp := 8.0

## distance from the track edge (metres) on a coarse grid, via bucketed track samples
func _distance_grid(only := PackedByteArray()) -> PackedFloat32Array:
	var buckets := {}
	var bs := 16.0
	for i in range(0, N, 2):
		if not only.is_empty() and only[i] == 0:
			continue
		var key := Vector2i(int(floor(px[i] / bs)), int(floor(pz[i] / bs)))
		if not buckets.has(key):
			buckets[key] = []
		buckets[key].append(i)
	var out := PackedFloat32Array()
	out.resize((tres + 1) * (tres + 1))
	for gz in tres + 1:
		for gx in tres + 1:
			var x := torigin.x + gx * tsize
			var z := torigin.y + gz * tsize
			var kx := int(floor(x / bs))
			var kz := int(floor(z / bs))
			var best := 1e9
			for dz in range(-3, 4):
				for dx in range(-3, 4):
					var lst = buckets.get(Vector2i(kx + dx, kz + dz))
					if lst == null:
						continue
					for i in lst:
						var dd := (x - px[i]) * (x - px[i]) + (z - pz[i]) * (z - pz[i])
						if dd < best:
							best = dd
			out[gz * (tres + 1) + gx] = min(sqrt(best), 50.0) - half
	return out

func _height_from(x: float, z: float, dedge: float, dcarve := 99.0) -> float:
	var hn := hill_noise.get_noise_2d(x, z) * 0.5 + 0.5
	var h := hn * hn * hill_amp * smoothstep(4.0, 34.0, dedge) - 0.06
	h = lerp(h, -6.0, 1.0 - smoothstep(2.0, 16.0, dcarve))
	var r := Vector2(x - center.x, z - center.z).length()
	h = lerp(h, -5.0, smoothstep(radius - 30.0, radius + 6.0, r))
	return h

## terrain height at any world point (bilinear on the grid)
func terrain_h(x: float, z: float) -> float:
	var fx: float = clamp((x - torigin.x) / tsize, 0.0, tres - 0.001)
	var fz: float = clamp((z - torigin.y) / tsize, 0.0, tres - 0.001)
	var ix := int(fx)
	var iz := int(fz)
	var ax := fx - ix
	var az := fz - iz
	var w := tres + 1
	var h0: float = lerp(tgrid[iz * w + ix], tgrid[iz * w + ix + 1], ax)
	var h1: float = lerp(tgrid[(iz + 1) * w + ix], tgrid[(iz + 1) * w + ix + 1], ax)
	return lerp(h0, h1, az)

func _terrain() -> void:
	hill_noise.seed = rng.randi()
	hill_noise.frequency = 0.012
	hill_noise.fractal_octaves = 3
	hill_amp = float(theme.get("hill", 10.0))
	var ext := radius + 40.0
	tsize = ext * 2.0 / tres
	torigin = Vector2(center.x - ext, center.z - ext)
	var dist := _distance_grid()
	var has_carve := f_carve.count(1) > 0
	var dcarve := _distance_grid(f_carve) if has_carve else PackedFloat32Array()
	tgrid.resize((tres + 1) * (tres + 1))
	for gz in tres + 1:
		for gx in tres + 1:
			var k := gz * (tres + 1) + gx
			tgrid[k] = _height_from(torigin.x + gx * tsize, torigin.y + gz * tsize, dist[k], dcarve[k] if has_carve else 99.0)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for gz in tres + 1:
		for gx in tres + 1:
			st.set_uv(Vector2(gx, gz) / tres)
			st.add_vertex(Vector3(torigin.x + gx * tsize, tgrid[gz * (tres + 1) + gx], torigin.y + gz * tsize))
	for gz in tres:
		for gx in tres:
			var a := gz * (tres + 1) + gx
			var b := a + 1
			var c := a + tres + 1
			var d := c + 1
			for i in [a, b, c, b, d, c]:
				st.add_index(i)
	st.generate_normals()
	st.generate_tangents()
	var sand_c: String = theme.get("sand_c", "f2dca5")
	var rock_c: String = theme.get("rock_c", "a99a86")
	var gm := _shader_mat(GROUND_SHADER, {
		"c1": _col(theme["ground"][0]), "c2": _col(theme["ground"][1]), "c3": _col(theme["ground"][2]),
		"sand": _col(sand_c), "rock": _col(rock_c),
		"rough": 0.5 if def["theme"] == "ice" else 0.92,
		"ntex": _noise_tex(0.015), "gtex": _ptex(theme["ground_tex"], "diff"), "gnrm": _ptex(theme["ground_tex"], "nor"),
		"rktex": _ptex(theme["rock_tex"], "diff"), "rknrm": _ptex(theme["rock_tex"], "nor"), "shtex": _ptex(theme["shore_tex"], "diff"),
		"caustics": float(theme.get("caustics", 0.0))})
	gm.set_shader_parameter("wet", 1.0 if theme["liquid"] in ["water", "glow"] else 0.0)
	var gi := _add_mesh(st.commit(), gm, false)
	gi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	var liq := PlaneMesh.new()
	liq.size = Vector2(radius * 9.0, radius * 9.0)
	liq.subdivide_width = 60
	liq.subdivide_depth = 60
	var hm := _height_texture()
	var lm: Material
	match theme["liquid"]:
		"lava":
			lm = _shader_mat(LAVA_SHADER, {"hot": _col(theme["liq_col"][0]), "crust": _col(theme["liq_col"][1]), "ntex": _noise_tex(0.02)})
		"ice":
			lm = _shader_mat(WATER_SHADER, {"deep": _col(theme["liq_col"][0]), "shallow": _col(theme["liq_col"][1]), "nrm": _noise_tex(0.03, true, true), "speed": 0.08})
		"cloud":
			lm = _shader_mat(CLOUDSEA_SHADER, {"shade": _col(theme["liq_col"][0]), "lit": _col(theme["liq_col"][1]), "ntex": _noise_tex(0.008, true, false, 256)})
		"glow":
			lm = _shader_mat(WATER_SHADER, {"deep": _col(theme["liq_col"][0]), "shallow": _col(theme["liq_col"][1]) * 2.2, "nrm": _noise_tex(0.03, true, true), "speed": 0.4})
		_:
			lm = _shader_mat(WATER_SHADER, {"deep": _col(theme["liq_col"][0]), "shallow": _col(theme["liq_col"][1]), "nrm": _noise_tex(0.03, true, true), "speed": theme.get("liq_speed", 1.0)})
	if lm is ShaderMaterial:
		for k in hm:
			lm.set_shader_parameter(k, hm[k])
	if lm is ShaderMaterial and theme["liquid"] != "lava":
		lm.set_shader_parameter("sand", _col(sand_c))
		lm.set_shader_parameter("gloss", float(theme.get("liq_gloss", 1.0)))
		lm.set_shader_parameter("foam", float(theme.get("liq_foam", 0.35 if theme["liquid"] == "ice" else (0.6 if theme["liquid"] == "glow" else 1.0))))
	var lq := _add_mesh(liq, lm, false)
	lq.position = center + Vector3(0, -1.6, 0)

## the terrain heights as a small texture so the water shader knows how deep it is everywhere
func _height_texture() -> Dictionary:
	var lo := -8.0
	var hi := 6.0
	var w := tres + 1
	var img := Image.create(w, w, false, Image.FORMAT_L8)
	for gz in w:
		for gx in w:
			var v: float = clampf((tgrid[gz * w + gx] - lo) / (hi - lo), 0.0, 1.0)
			img.set_pixel(gx, gz, Color(v, v, v))
	return {"hmap": ImageTexture.create_from_image(img), "h_origin": torigin - Vector2(tsize, tsize) * 0.5, "h_size": tsize * w, "h_lo": lo, "h_hi": hi}

# ---------------------------------------------------------------- environment
func _environment() -> void:
	var we := WorldEnvironment.new()
	env = Environment.new()
	var sky := Sky.new()
	var cloud_col: String = theme.get("cloud_col", "ffffff")
	var cloud_amt: float = theme.get("cloud_amt", 0.45)
	var sm := _shader_mat(SKY_SHADER, {"top": _col(theme["sky_top"]), "hor": _col(theme["sky_hor"]), "sun_col": _col(theme["sun"]), "cloud_col": _col(cloud_col), "cloud_amount": cloud_amt, "stars": theme.get("stars", 0.0), "aurora": theme.get("aurora", 0.0), "cloud_noise": _noise_tex(0.012, true, false, 512)})
	sky.sky_material = sm
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = theme["amb"] * 1.85
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.12 * float(theme.get("exposure", 1.0))
	env.tonemap_white = 5.0
	env.glow_enabled = true
	env.glow_intensity = 0.9
	env.glow_strength = 1.05
	env.glow_bloom = 0.1
	env.glow_hdr_threshold = 1.0
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	if RenderingServer.get_current_rendering_method() == "gl_compatibility":
		# the OpenGL fallback works in low dynamic range: keep glow for real highlights only
		env.glow_intensity = 0.45
		env.glow_bloom = 0.0
		env.glow_hdr_threshold = 1.4
	env.fog_enabled = true
	env.fog_light_color = _col(theme["fog"])
	env.fog_density = theme.get("fog_d", 0.0011) * 0.6
	env.fog_sky_affect = 0.08
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.32
	env.adjustment_contrast = 1.1
	if RenderingServer.get_current_rendering_method() == "forward_plus" and int(Game.setting("quality")) >= 3:
		env.ssao_enabled = true
		env.ssao_radius = 1.6
		env.ssao_intensity = 2.2
		env.ssil_enabled = true
		env.ssil_intensity = 0.7
		env.ssr_enabled = true
		env.ssr_max_steps = 48
		env.volumetric_fog_enabled = def["theme"] in ["jungle", "volcano", "cave", "autumn", "swamp"]
		env.volumetric_fog_density = 0.006 if def["theme"] in ["jungle", "autumn", "swamp"] else 0.005
		env.volumetric_fog_albedo = _col(theme["fog"])
		env.volumetric_fog_emission = Color(0.5, 0.15, 0.05) if def["theme"] == "volcano" else Color.BLACK
		env.volumetric_fog_emission_energy = 0.4
	we.environment = env
	add_child(we)
	# drifting cloud shadows on sunny daytime tracks (global so plants, ground, road and borders agree)
	var cs: float = float(theme.get("cloud_shadow", -1.0))
	if cs < 0.0:
		var sunny: bool = float(theme.get("stars", 0.0)) == 0.0 and float(theme.get("cloud_amt", 0.45)) >= 0.3
		cs = 0.4 if sunny and not def["theme"] in ["cave", "volcano", "reef", "city", "lab"] else 0.0
	RenderingServer.global_shader_parameter_set("cloud_shadow", cs)
	sun = DirectionalLight3D.new()
	sun.light_color = _col(theme["sun"])
	sun.light_energy = theme["sun_e"] * 1.12
	var sr: Array = theme.get("sun_rot", [-52, -35])
	sun.rotation_degrees = Vector3(sr[0], sr[1], 0)
	sun.shadow_enabled = true
	var q := int(Game.setting("quality"))
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS if q >= 2 else DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = [60.0, 85.0, 110.0, 140.0][clampi(q, 0, 3)]
	sun.directional_shadow_split_1 = 0.08
	sun.directional_shadow_split_2 = 0.22
	sun.directional_shadow_split_3 = 0.5
	sun.directional_shadow_blend_splits = q >= 2
	sun.directional_shadow_fade_start = 0.85
	sun.shadow_bias = 0.04
	sun.shadow_normal_bias = 1.4
	sun.shadow_blur = 1.2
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
		"cactus", "cactus_tall":
			var tall := kind == "cactus_tall"
			var h := 4.5 if tall else 2.6
			var parts := [[_cyl(0.32, 0.36, h, 10), _tr(Vector3(0, h / 2, 0)), 0], [_sph(0.32, 10, 6), _tr(Vector3(0, h, 0)), 0]]
			for a in ([-1.0, 1.0] if tall else [1.0]):
				var ay := h * (0.45 if a > 0 else 0.6)
				parts.append([_cyl(0.2, 0.2, 0.7, 8), _tr(Vector3(a * 0.55, ay, 0), Vector3(0, 0, PI / 2)), 0])
				parts.append([_cyl(0.2, 0.2, 1.3, 8), _tr(Vector3(a * 0.85, ay + 0.6, 0)), 0])
				parts.append([_sph(0.2, 8, 5), _tr(Vector3(a * 0.85, ay + 1.25, 0)), 0])
			parts.append([_sph(0.12, 8, 5), _tr(Vector3(0.1, h + 0.3, 0.05)), 1])
			return merge(parts, [_mat("4f9a3a", 0.7), _mat("ff5a8a", 0.5)])
		"barrels":
			var parts := []
			for k in 3:
				var p := Vector3(cos(k * 2.1) * 0.7, 0.6, sin(k * 2.1) * 0.7)
				parts.append([_cyl(0.48, 0.48, 1.2, 12), _tr(p), 0])
				for r in [-0.35, 0.35]:
					parts.append([_cyl(0.5, 0.5, 0.08, 12), _tr(p + Vector3(0, r, 0)), 1])
			return merge(parts, [_mat("8a5a2a", 0.7), _mat("3a3a3a", 0.4, 0.0, 0.8)])
		"crates":
			var parts := [[_box(1.2, 1.2, 1.2), _tr(Vector3(0, 0.6, 0)), 0], [_box(1.0, 1.0, 1.0), _tr(Vector3(1.15, 0.5, 0.2), Vector3(0, 0.4, 0)), 0], [_box(1.0, 1.0, 1.0), _tr(Vector3(0.3, 1.7, 0.1), Vector3(0, 0.8, 0)), 0]]
			return merge(parts, [_mat("b07a42", 0.8)])
		"mushroom":
			var parts := []
			for k in 3:
				var p := Vector3(cos(k * 2.4) * 0.6, 0, sin(k * 2.4) * 0.6)
				var hh := 0.6 + k * 0.25
				parts.append([_cyl(0.12, 0.16, hh, 8), _tr(p + Vector3(0, hh / 2, 0)), 0])
				parts.append([_sph(0.42 - k * 0.06, 12, 6), _tr(p + Vector3(0, hh, 0), Vector3.ZERO, Vector3(1, 0.55, 1)), 1])
				for d in 4:
					parts.append([_sph(0.06, 6, 4), _tr(p + Vector3(cos(d * 1.6) * 0.2, hh + 0.17, sin(d * 1.6) * 0.2)), 0])
			return merge(parts, [_mat("f4efe0", 0.7), _mat("d8341a", 0.45)])
		"logs":
			var parts := []
			for k in 3:
				parts.append([_cyl(0.35, 0.35, 3.2, 10), _tr(Vector3(0, 0.35 + (0.6 if k == 2 else 0.0), (k - 1) * 0.72 if k < 2 else 0.0), Vector3(0, 0, PI / 2)), 0])
			return merge(parts, [_mat("6b4a2a", 0.85)])
		"tomb":
			var parts := [[_box(1.0, 1.3, 0.25), _tr(Vector3(0, 0.6, 0), Vector3(0.08, 0, 0.05)), 0], [_cyl(0.5, 0.5, 0.25, 12), _tr(Vector3(0, 1.25, 0), Vector3(PI / 2, 0, 0.05)), 0]]
			return merge(parts, [_mat("8a8894", 0.9)])
		"pumpkin":
			var parts := []
			for k in 6:
				parts.append([_sph(0.42, 12, 8), _tr(Vector3(cos(k * 1.05) * 0.16, 0.4, sin(k * 1.05) * 0.16), Vector3.ZERO, Vector3(0.75, 1, 0.75)), 0])
			parts.append([_cyl(0.05, 0.07, 0.25, 6), _tr(Vector3(0, 0.85, 0)), 1])
			parts.append([_box(0.5, 0.12, 0.05), _tr(Vector3(0, 0.3, 0.55)), 2])
			for s2 in [-1.0, 1.0]:
				parts.append([_box(0.12, 0.12, 0.05), _tr(Vector3(s2 * 0.15, 0.52, 0.55), Vector3(0, 0, 0.78)), 2])
			return merge(parts, [_mat("ff7a1a", 0.6), _mat("4a6a2a", 0.8), _mat("ffd23a", 0.4, 5.0)])
		"tank":
			var parts := [[_cyl(1.2, 1.2, 3.0, 14), _tr(Vector3(0, 1.5, 0)), 0], [_cyl(1.25, 1.25, 0.5, 14), _tr(Vector3(0, 1.8, 0)), 1], [_sph(1.2, 14, 7), _tr(Vector3(0, 3.0, 0), Vector3.ZERO, Vector3(1, 0.4, 1)), 0]]
			return merge(parts, [_mat("8a949e", 0.35, 0.0, 0.8), _mat("5aff3a", 0.3, 3.0)])
		"cavecrystal":
			var parts := []
			for k in 6:
				parts.append([_cyl(0.001, 0.3 + k * 0.06, 1.4 + k * 0.5, 6), _tr(Vector3(cos(k * 1.1) * 0.5, 0.7 + k * 0.25, sin(k * 1.1) * 0.5), Vector3(cos(k) * 0.35, 0, sin(k) * 0.35)), k % 2])
			return merge(parts, [_mat("5ad8ff", 0.15, 3.0), _mat("b05aff", 0.15, 3.0)], true)
		"lantern":
			# seaside lamp post with a glowing paper lantern
			var parts := [[_cyl(0.07, 0.1, 3.2, 6), _tr(Vector3(0, 1.6, 0)), 0], [_box(0.9, 0.08, 0.08), _tr(Vector3(0.35, 3.15, 0)), 0],
				[_sph(0.34, 10, 6), _tr(Vector3(0.7, 2.75, 0), Vector3.ZERO, Vector3(1, 1.3, 1)), 1], [_cyl(0.18, 0.18, 0.08, 8), _tr(Vector3(0.7, 3.2, 0)), 0]]
			return merge(parts, [_mat("3a2a20", 0.7), _mat("ffa040", 0.5, 4.0)])
		"cabin":
			# snowed-in log cabin with warm windows and a chimney
			var parts := [[_box(4.0, 2.6, 3.2), _tr(Vector3(0, 1.3, 0)), 0], [_box(0.7, 1.6, 0.7), _tr(Vector3(1.1, 3.6, 0.6)), 3]]
			for sd in [-1.0, 1.0]:
				parts.append([_box(4.6, 0.25, 2.3), _tr(Vector3(0, 3.25, sd * 0.85), Vector3(sd * 0.62, 0, 0)), 1])
				parts.append([_box(0.8, 0.7, 0.1), _tr(Vector3(sd * 1.1, 1.5, 1.62)), 2])
			parts.append([_box(0.9, 1.6, 0.1), _tr(Vector3(0, 0.8, -1.62)), 3])
			return merge(parts, [_mat("7a4a2a", 0.85), _mat("f4f8ff", 0.6), _mat("ffc060", 0.4, 4.0), _mat("4a3a34", 0.9)])
		"lollipop":
			var parts := [[_cyl(0.08, 0.08, 3.0, 6), _tr(Vector3(0, 1.5, 0)), 0]]
			for k in 4:
				var tor := TorusMesh.new()
				tor.inner_radius = 0.12 + k * 0.28
				tor.outer_radius = 0.42 + k * 0.28
				tor.rings = 24
				tor.ring_segments = 6
				parts.append([tor, _tr(Vector3(0, 3.6, 0), Vector3(PI / 2, 0, 0)), 1 + k % 2])
			parts.append([_cyl(0.16, 0.16, 0.5, 10), _tr(Vector3(0, 3.6, 0), Vector3(PI / 2, 0, 0)), 2])
			return merge(parts, [_mat("ffffff", 0.5), _mat("ff4a8a", 0.25), _mat("ffe14a", 0.25)])
		"candycane":
			var parts := []
			for k in 8:
				parts.append([_cyl(0.22, 0.22, 0.5, 10), _tr(Vector3(0, 0.25 + k * 0.5, 0)), k % 2])
			for k in 7:
				var a := PI * (k + 0.5) / 7.0
				parts.append([_cyl(0.22, 0.22, 0.42, 10), _tr(Vector3(0.7 - cos(a) * 0.7, 4.0 + sin(a) * 0.7, 0), Vector3(0, 0, -a)), (k + 1) % 2])
			return merge(parts, [_mat("e8203a", 0.25), _mat("ffffff", 0.3)])
		"gumdrop":
			var parts := []
			for k in 3:
				var p := Vector3(cos(k * 2.1) * 0.9, 0, sin(k * 2.1) * 0.9)
				var sc := 0.8 + k * 0.25
				parts.append([_cyl(0.45, 0.7, 0.8, 12), _tr(p + Vector3(0, 0.4, 0) * sc, Vector3.ZERO, Vector3.ONE * sc), k])
				parts.append([_sph(0.45, 12, 6), _tr(p + Vector3(0, 0.8, 0) * sc, Vector3.ZERO, Vector3(1, 0.55, 1) * sc), k])
			return merge(parts, [_mat("ff5a9a", 0.2), _mat("8af06a", 0.2), _mat("ffd23a", 0.2)])
		"cupcake":
			var parts := [[_cyl(0.95, 0.75, 1.0, 16), _tr(Vector3(0, 0.5, 0)), 0]]
			for k in 3:
				parts.append([_sph(1.0 - k * 0.25, 14, 7), _tr(Vector3(0, 1.15 + k * 0.42, 0), Vector3.ZERO, Vector3(1, 0.55, 1)), 1 + k % 2])
			parts.append([_sph(0.2, 10, 6), _tr(Vector3(0, 2.25, 0)), 3])
			return merge(parts, [_mat("7ad0ff", 0.6), _mat("fff0f6", 0.45), _mat("ff8ac0", 0.45), _mat("e8203a", 0.2)])
		"coral_branch":
			# branching staghorn coral
			var parts := []
			var r := RandomNumberGenerator.new()
			r.seed = 11
			for k in 7:
				var a := k * 0.9
				var tilt := 0.35 + r.randf() * 0.4
				var h := 1.2 + r.randf() * 1.2
				var base := Vector3(cos(a) * 0.25, 0, sin(a) * 0.25)
				var tf := _tr(base, Vector3(cos(a) * tilt, 0, sin(a) * tilt))
				parts.append([_cyl(0.07, 0.13, h, 6), tf.translated_local(Vector3(0, h * 0.5, 0)), 0])
				parts.append([_sph(0.09, 6, 4), tf.translated_local(Vector3(0, h, 0)), 1])
				var tf2 := tf.translated_local(Vector3(0, h * 0.6, 0)) * Transform3D(Basis.from_euler(Vector3(0.6, 0, 0.3)), Vector3.ZERO)
				parts.append([_cyl(0.05, 0.08, h * 0.5, 6), tf2.translated_local(Vector3(0, h * 0.25, 0)), 0])
			return merge(parts, [_mat("ff7a4a", 0.6), _mat("ffd0a0", 0.5)])
		"coral_tube":
			var parts := []
			for k in 6:
				var h := 0.8 + k * 0.28
				var p := Vector3(cos(k * 2.3) * 0.45, 0, sin(k * 2.3) * 0.45)
				parts.append([_cyl(0.2, 0.17, h, 10), _tr(p + Vector3(0, h * 0.5, 0)), 0])
				parts.append([_cyl(0.14, 0.14, 0.04, 10), _tr(p + Vector3(0, h, 0)), 1])
			return merge(parts, [_mat("9a5ad8", 0.6), _mat("3a1a4a", 0.9)])
		"coral_fan":
			var parts := [[_cyl(0.05, 0.08, 0.6, 6), _tr(Vector3(0, 0.3, 0)), 0]]
			for k in 9:
				var a := -1.1 + k * 0.275
				parts.append([_box(0.05, 1.9, 0.03), _tr(Vector3(sin(a) * 0.9, 0.55 + cos(a) * 0.9, 0), Vector3(0, 0, -a)), 1])
			parts.append([_sph(1.0, 12, 6), _tr(Vector3(0, 1.4, 0), Vector3.ZERO, Vector3(1.05, 0.95, 0.04)), 1])
			return merge(parts, [_mat("8a3a2a", 0.7), _mat("e8384a", 0.55)])
		"anemone":
			var parts := [[_cyl(0.32, 0.4, 0.5, 12), _tr(Vector3(0, 0.25, 0)), 0]]
			for k in 14:
				var a := k * TAU / 14.0
				var lean := 0.5 + (k % 3) * 0.2
				parts.append([_cyl(0.03, 0.05, 0.7, 5), _tr(Vector3(cos(a) * 0.22, 0.5, sin(a) * 0.22), Vector3(sin(a) * lean, 0, -cos(a) * lean)).translated_local(Vector3(0, 0.33, 0)), 1])
			return merge(parts, [_mat("d84a6a", 0.6), _mat("ffb0d0", 0.4, 0.6)])
		"kelp":
			# tall swaying seaweed (the sway is in the shader)
			var parts := []
			for k in 7:
				var p := Vector3(cos(k * 1.7) * (0.25 + k * 0.08), 0, sin(k * 1.7) * (0.25 + k * 0.08))
				var h := 3.2 + (k % 4) * 1.1
				# tapered, flattened blades (wide near the root, narrow at the tip)
				parts.append([_cyl(0.03, 0.2, h, 6), _tr(p + Vector3(0, h * 0.5, 0), Vector3(0, k * 0.9, 0), Vector3(1.0, 1.0, 0.18)), 0])
			var km := _shader_mat(KELP_SHADER)
			var m := merge(parts, [km])
			return m
		"stone_lantern":
			# Japanese tōrō: base, shaft, lit fire box, wide roof, finial
			var parts := [[_box(0.9, 0.25, 0.9), _tr(Vector3(0, 0.12, 0)), 0], [_cyl(0.18, 0.22, 1.1, 8), _tr(Vector3(0, 0.8, 0)), 0], [_box(0.75, 0.15, 0.75), _tr(Vector3(0, 1.42, 0)), 0],
				[_box(0.5, 0.45, 0.5), _tr(Vector3(0, 1.72, 0)), 1], [_cyl(0.06, 0.75, 0.35, 4), _tr(Vector3(0, 2.12, 0), Vector3(0, PI / 4, 0)), 0], [_sph(0.11, 8, 5), _tr(Vector3(0, 2.36, 0)), 0]]
			return merge(parts, [_mat("a8a294", 0.9), _mat("ffcf7a", 0.5, 3.0)])
		"bamboo":
			var parts := []
			for k in 7:
				var p := Vector3(cos(k * 2.4) * (0.3 + k * 0.08), 0, sin(k * 2.4) * (0.3 + k * 0.08))
				var h := 5.0 + (k % 3) * 1.6
				var lean := Vector3(sin(k) * 0.06, 0, cos(k * 1.3) * 0.06)
				parts.append([_cyl(0.07, 0.08, h, 7), _tr(p + Vector3(0, h * 0.5, 0), lean), 0])
				for j in int(h / 0.9):
					parts.append([_cyl(0.09, 0.09, 0.05, 7), _tr(p + Vector3(lean.z * (j + 1) * 0.9, (j + 1) * 0.9, -lean.x * (j + 1) * 0.9), lean), 1])
				for j in 3:
					parts.append([_box(0.07, 0.02, 0.55), _tr(p + Vector3(lean.z * h, h - j * 0.7, -lean.x * h), Vector3(0.5, j * 2.1 + k, 0)).translated_local(Vector3(0, 0, 0.28)), 2])
			return merge(parts, [_mat("7ab04a", 0.5), _mat("5a8a34", 0.6), _mat("6abe48", 0.7)])
		"cloud":
			var parts := []
			for k in 5:
				parts.append([_sph(1.0, 10, 6), _tr(Vector3((k - 2) * 1.1, sin(k * 1.3) * 0.3, cos(k * 2.0) * 0.4), Vector3.ZERO, Vector3(1.2, 0.8, 1.0)), 0])
			var cm := _mat("ffffff", 1.0)
			cm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			return merge(parts, [cm])
	return merge([[_box(1, 1, 1), _tr(Vector3(0, 0.5, 0)), 0]], [_mat("ff00ff")])

const CHUNK := 90.0

## instanced decor, split into square chunks so the renderer can skip (and not shadow) the ones
## outside the camera view; vis_end > 0 also hides small things that are far away
func _multi(kind: String, transforms: Array, shadow := true, colors := [], mesh: Mesh = null, vis_end := 0.0) -> void:
	if transforms.is_empty():
		return
	var m: Mesh = mesh if mesh else decor_mesh(kind)
	var cells := {}
	for i in transforms.size():
		var o: Vector3 = (transforms[i] as Transform3D).origin
		var key := Vector2i(int(floor(o.x / CHUNK)), int(floor(o.z / CHUNK))) if transforms.size() > 12 else Vector2i.ZERO
		if not cells.has(key):
			cells[key] = []
		cells[key].append(i)
	for key in cells:
		var ids: Array = cells[key]
		var c := Vector3.ZERO
		for id in ids:
			c += (transforms[id] as Transform3D).origin
		c /= float(ids.size())
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = not colors.is_empty()
		mm.mesh = m
		mm.instance_count = ids.size()
		for j in ids.size():
			mm.set_instance_transform(j, (transforms[ids[j]] as Transform3D).translated(-c))
			if mm.use_colors:
				mm.set_instance_color(j, colors[ids[j]])
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.position = c
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if vis_end > 0.0:
			mmi.visibility_range_end = vis_end
			mmi.visibility_range_end_margin = 10.0
		add_child(mmi)

const EXTRAS := {"beach": [], "jungle": ["pillar"], "volcano": ["crystal"], "ice": ["icecrystal", "snowman"]}

func _decor() -> void:
	var tint := _col(theme["tint"])
	var rtint := _col(theme["rock_tint"])
	var snow: float = theme["snow"]
	var place := {}
	var extras: Array = theme.get("extras", [])
	var trees: Array = theme["trees"]
	var bushes: Array = theme["bushes"]
	var rocks: Array = theme["rocks"]
	var th: Array = theme["tree_h"]
	var add := func(model: String, x: float, z: float, h: float, wide := 1.0):
		if not place.has(model):
			place[model] = []
		var b := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(h * wide, h, h * wide))
		place[model].append(Transform3D(b, Vector3(x, terrain_h(x, z) - 0.15, z)))
	for i in range(0, N, 4):
		for s in [-1.0, 1.0]:
			if rng.randf() < 0.28:
				continue
			var d: float = s * rng.randf_range(half + 5.0, half + 44.0)
			var x := px[i] + nx[i] * d + rng.randf_range(-2.0, 2.0)
			var z := pz[i] + nz[i] * d + rng.randf_range(-2.0, 2.0)
			if not off_track(x, z, half + 4.5):
				continue
			if Vector2(x - center.x, z - center.z).length() > radius - 12.0 or terrain_h(x, z) < -0.6:
				continue
			var r := rng.randf()
			if r < 0.42 and not trees.is_empty():
				add.call(trees[rng.randi() % trees.size()], x, z, rng.randf_range(th[0], th[1]))
			elif r < 0.68 and not bushes.is_empty():
				add.call(bushes[rng.randi() % bushes.size()], x, z, rng.randf_range(1.1, 2.2))
			elif (r < 0.9 or extras.is_empty()) and not rocks.is_empty():
				add.call(rocks[rng.randi() % rocks.size()], x, z, rng.randf_range(1.0, 3.2), rng.randf_range(0.8, 1.5))
			elif not extras.is_empty():
				var k: String = extras[rng.randi() % extras.size()]
				if not place.has("x_" + k):
					place["x_" + k] = []
				var sc := rng.randf_range(0.9, 1.4)
				place["x_" + k].append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * sc), Vector3(x, terrain_h(x, z) - 0.1, z)))
	# a forest belt near the island's edge
	if not trees.is_empty():
		for k in 160:
			var a := rng.randf() * TAU
			var rr := rng.randf_range(radius - 40.0, radius - 14.0)
			var x := center.x + cos(a) * rr
			var z := center.z + sin(a) * rr
			if off_track(x, z, half + 8.0) and terrain_h(x, z) > -0.5:
				add.call(trees[rng.randi() % trees.size()], x, z, rng.randf_range(th[0], th[1] * 1.2))
	for model in place:
		if model.begins_with("x_"):
			_multi(model.substr(2), place[model])
		else:
			var is_rock: bool = model.begins_with("Rock")
			var recolor := 0.0 if is_rock else float(theme.get("autumn", 0.0))
			if theme.get("blossom", 0.0) and model in trees:
				recolor = 2.0
			var m := Nature.mesh(model, rtint if is_rock else tint, snow, recolor)
			if m:
				_multi(model, place[model], true, [], m)
	_grass()
	_trackside()
	# background mountains: huge stylised rocks with snow caps where it fits
	var mts := {}
	var mt_snow: float = theme.get("mtn_snow", 0.0)
	for k in 34:
		var a := k / 34.0 * TAU + rng.randf() * 0.15
		var r := radius + rng.randf_range(60, 150)
		var h := rng.randf_range(45, 115)
		var w := rng.randf_range(0.9, 1.6)
		var model: String = "Rock_%d" % (1 + rng.randi() % 5)
		if not mts.has(model):
			mts[model] = []
		mts[model].append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(h * w, h, h * w * rng.randf_range(0.8, 1.2))), center + Vector3(cos(a) * r, -3.0, sin(a) * r)))
	var mtint: String = theme.get("mtn_tint", "c8d8b8")
	for model in mts:
		var m := Nature.mesh(model, _col(mtint), mt_snow)
		if m:
			_multi(model, mts[model], false, [], m)
	if def["theme"] == "volcano":
		var vol := MeshInstance3D.new()
		vol.mesh = _cyl(30, 140, 110, 32)
		vol.material_override = _mat("2e2422", 0.95)
		vol.position = center + Vector3(radius + 80, 50, -radius * 0.3)
		add_child(vol)
		var cr := MeshInstance3D.new()
		cr.mesh = _cyl(28, 28, 2, 32)
		cr.material_override = _mat("ff5a10", 0.5, 6.0)
		cr.position = vol.position + Vector3(0, 55, 0)
		add_child(cr)
		var smoke := CPUParticles3D.new()
		smoke.amount = 40
		smoke.lifetime = 14.0
		var q := QuadMesh.new()
		q.size = Vector2(40, 40)
		var sm := StandardMaterial3D.new()
		sm.albedo_texture = load("res://assets/sprites/smoke.png")
		sm.albedo_color = Color(0.25, 0.2, 0.2, 0.7)
		sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		sm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		sm.vertex_color_use_as_albedo = true
		q.material = sm
		smoke.mesh = q
		smoke.direction = Vector3(0.3, 1, 0)
		smoke.spread = 15.0
		smoke.initial_velocity_min = 6.0
		smoke.initial_velocity_max = 10.0
		smoke.gravity = Vector3(1.5, 0.5, 0)
		smoke.scale_amount_min = 0.8
		smoke.scale_amount_max = 2.5
		var gr := Gradient.new()
		gr.set_color(0, Color(1, 0.6, 0.4, 0.8))
		gr.set_color(1, Color(0.3, 0.3, 0.3, 0.0))
		smoke.color_ramp = gr
		smoke.position = cr.position + Vector3(0, 4, 0)
		add_child(smoke)

## dense grass, flowers and plants (or snow lumps / embers) close to the track
func _grass() -> void:
	var th: String = def["theme"]
	var cover: Array = theme["cover"]
	if not cover.is_empty():
		var place := {}
		for i in range(0, N, 1):
			for s in [-1.0, 1.0]:
				if rng.randf() < 0.35:
					continue
				var d: float = s * rng.randf_range(half + 2.3, half + 18.0)
				var x := px[i] + nx[i] * d + rng.randf_range(-0.6, 0.6)
				var z := pz[i] + nz[i] * d + rng.randf_range(-0.6, 0.6)
				if not off_track(x, z, half + 1.8):
					continue
				var y := terrain_h(x, z)
				if y < -0.7:
					continue
				var model: String = cover[rng.randi() % cover.size()]
				var h := rng.randf_range(0.5, 0.9) if model.begins_with("Grass") else rng.randf_range(0.45, 0.8)
				if model.begins_with("Plant"):
					h = rng.randf_range(0.8, 1.3)
				if not place.has(model):
					place[model] = []
				place[model].append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * h), Vector3(x, y - 0.03, z)))
		for model in place:
			var m := Nature.mesh(model, _col(theme["tint"]), 0.0, float(theme.get("autumn", 0.0)))
			if m:
				_multi(model, place[model], false, [], m, 115.0)
		return
	var parts := []
	var mats := []
	var sweets: bool = theme.get("sweets", false)
	var cols := []
	if float(theme["snow"]) > 0.5:
		parts = [[_sph(0.5, 8, 4), _tr(Vector3(0, 0, 0), Vector3.ZERO, Vector3(1.4, 0.45, 1.0)), 0]]
		mats = [_mat("ffffff", 0.5)]
	elif theme.get("shells", false):
		var sm := _mat("ffffff", 0.45)
		sm.vertex_color_use_as_albedo = true
		sm.vertex_color_is_srgb = true
		parts = [[_sph(0.22, 8, 4), _tr(Vector3(0, 0.05, 0), Vector3.ZERO, Vector3(1.0, 0.45, 1.3)), 0], [_sph(0.12, 6, 4), _tr(Vector3(0.45, 0.03, -0.2), Vector3.ZERO, Vector3(1, 0.6, 1)), 0]]
		for k in 5:
			parts.append([_box(0.09, 0.05, 0.34), Transform3D(Basis(Vector3.UP, k * TAU / 5.0), Vector3(-0.5, 0.03, 0.35)).translated_local(Vector3(0, 0, 0.16)), 0])
		mats = [sm]
		sweets = true
	elif sweets:
		# scattered sugar sprinkles and round sweets in many colours
		parts = [[_cyl(0.09, 0.09, 0.5, 6), _tr(Vector3(0, 0.09, 0), Vector3(PI / 2, 0, 0)), 0], [_sph(0.16, 8, 5), _tr(Vector3(0.5, 0.14, 0.3)), 0]]
		var sm := _mat("ffffff", 0.35)
		sm.vertex_color_use_as_albedo = true
		sm.vertex_color_is_srgb = true
		mats = [sm]
	else:
		parts = [[_sph(0.25, 6, 3), _tr(Vector3.ZERO, Vector3(0.4, 0.3, 0)), 0]]
		mats = [_mat("ff6a1a", 0.6, 3.0)]
	var mesh := merge(parts, mats)
	var tf := []
	for i in range(0, N, 2):
		for s in [-1.0, 1.0]:
			if rng.randf() < 0.5:
				continue
			var d: float = s * rng.randf_range(half + 2.3, half + 16.0)
			var x := px[i] + nx[i] * d
			var z := pz[i] + nz[i] * d
			if not off_track(x, z, half + 1.8):
				continue
			tf.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * rng.randf_range(0.7, 1.4)), Vector3(x, terrain_h(x, z), z)))
			if sweets:
				var pal: Array = [Color.html("ff8a6a"), Color.html("fff0dc"), Color.html("ffb0c0"), Color.html("ffd27a"), Color.html("e8d8c8"), Color.html("c87aff")] if theme.get("shells", false) else [Color.html("ff5a9a"), Color.html("7ad0ff"), Color.html("ffe14a"), Color.html("8af06a"), Color.html("ffffff"), Color.html("b07aff")]
				cols.append(pal[rng.randi() % 6])
	_multi("lumps", tf, false, cols, mesh, 115.0)

## curve chevrons, tyre stacks, flag poles, torches and extra arches
func _trackside() -> void:
	var urban: bool = theme.get("neon", false) or theme.get("tyres", false)
	var img := Image.create(64, 32, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.85, 0.12, 0.1) if urban else Color(0.55, 0.34, 0.17))
	for x in 64:
		for y in 32:
			var cx := float(x % 21)
			var dy: float = abs(y - 15.5)
			if not urban and (y < 2 or y > 29 or x < 2 or x > 61):
				img.set_pixel(x, y, Color(0.32, 0.19, 0.09))
			elif abs(cx - (5.0 + dy * 0.55)) < 3.2:
				img.set_pixel(x, y, Color(1, 0.95, 0.85) if urban else Color(1.0, 0.82, 0.25))
	var chev_tex := ImageTexture.create_from_image(img)
	var cm := StandardMaterial3D.new()
	cm.albedo_texture = chev_tex
	cm.emission_enabled = true
	cm.emission_texture = chev_tex
	cm.emission_energy_multiplier = 0.25
	cm.roughness = 0.5
	var post_m := _mat("d8d8d8", 0.4, 0.0, 0.6) if urban else _mat("6a4426", 0.85)
	var tyre_tf := []
	var tyre_col := []
	var last_sign := -100
	for i in range(0, N, 3):
		var a := heading_at((i + N - 14) % N)
		var b := heading_at((i + 14) % N)
		var c := wrapf(b - a, -PI, PI)
		if abs(c) < 0.42:
			continue
		# outer side = the side farther from a point further along the curve
		var ahead := (i + 26) % N
		var sgn := 1.0
		var pl := Vector2(px[i] + nx[i] * (half + 3.0), pz[i] + nz[i] * (half + 3.0))
		var pr := Vector2(px[i] - nx[i] * (half + 3.0), pz[i] - nz[i] * (half + 3.0))
		var pa := Vector2(px[ahead], pz[ahead])
		if pr.distance_to(pa) > pl.distance_to(pa):
			sgn = -1.0
		# tyre stacks every ~3 m on the outside of curves (city only; elsewhere the themed border does the job)
		for h in (2 if urban else 0):
			var lat: float = sgn * (half + 2.35)
			tyre_tf.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU), Vector3(px[i] + nx[i] * lat, py[i] + 0.22 + h * 0.42, pz[i] + nz[i] * lat)))
			tyre_col.append(Color(0.12, 0.12, 0.13) if (i / 3 + h) % 3 != 0 else (Color(0.9, 0.15, 0.1) if sgn > 0 else Color(0.95, 0.95, 0.95)))
		if i - last_sign >= 15:
			last_sign = i
			var sign_n := Node3D.new()
			var lat2: float = sgn * (half + 3.6)
			sign_n.position = Vector3(px[i] + nx[i] * lat2, py[i], pz[i] + nz[i] * lat2)
			sign_n.rotation.y = heading_at(i) + PI
			add_child(sign_n)
			var board := MeshInstance3D.new()
			board.mesh = _box(2.4, 1.1, 0.1)
			var bm: StandardMaterial3D = cm.duplicate()
			if c > 0.0:
				bm.uv1_scale = Vector3(-1, 1, 1)
			board.material_override = bm
			board.position = Vector3(0, 1.9, 0)
			sign_n.add_child(board)
			for s2 in [-0.9, 0.9]:
				var post := MeshInstance3D.new()
				post.mesh = _cyl(0.06, 0.06, 1.6, 6)
				post.material_override = post_m
				post.position = Vector3(s2, 0.8, 0)
				sign_n.add_child(post)
	var tyre := TorusMesh.new()
	tyre.inner_radius = 0.22
	tyre.outer_radius = 0.48
	tyre.rings = 14
	tyre.ring_segments = 8
	var tm := StandardMaterial3D.new()
	tm.vertex_color_use_as_albedo = true
	tm.vertex_color_is_srgb = true
	tm.roughness = 0.75
	tyre.material = tm
	_multi("tyre", tyre_tf, true, tyre_col, tyre)
	# flag poles with pennants along straights
	var pole_tf := []
	var flag_tf := []
	var flag_col := []
	var fcols := [Color.html("e5392b"), Color.html("ffcf3a"), Color.html("2f7de0"), Color.html("2f9e44"), Color.html("ff8a1f")]
	for i in range(8, N, 22):
		for s in [-1.0, 1.0]:
			var lat: float = s * (half + 2.9)
			var p := Vector3(px[i] + nx[i] * lat, py[i], pz[i] + nz[i] * lat)
			pole_tf.append(Transform3D(Basis.IDENTITY, p + Vector3(0, 2.2, 0)))
			var f := Transform3D(Basis(Vector3.UP, heading_at(i)), p + Vector3(0, 3.9, 0)).translated_local(Vector3(0.62, 0, 0))
			flag_tf.append(f)
			flag_col.append(fcols[(i / 22 + (1 if s > 0 else 0)) % fcols.size()])
	var pole := _cyl(0.05, 0.07, 4.4, 6) if urban else _cyl(0.07, 0.1, 4.4, 6)
	pole.material = _mat("e8e8e8", 0.35, 0.0, 0.7) if urban else _mat("7a5030", 0.85)
	_multi("pole", pole_tf, true, [], pole)
	var flag := QuadMesh.new()
	flag.size = Vector2(1.25, 0.9)
	flag.subdivide_width = 8
	flag.subdivide_depth = 2
	flag.material = _shader_mat(FLAG_SHADER)
	_multi("flag", flag_tf, true, flag_col, flag)
	# glowing torches for jungle temples and the volcano
	if theme.get("torches", false):
		var tt := []
		var ft := []
		for i in range(12, N, 30):
			for s in [-1.0, 1.0]:
				var lat: float = s * (half + 2.4)
				var p := Vector3(px[i] + nx[i] * lat, py[i], pz[i] + nz[i] * lat)
				tt.append(Transform3D(Basis.IDENTITY, p + Vector3(0, 1.1, 0)))
				ft.append(Transform3D(Basis.IDENTITY.scaled(Vector3(1, 1.4, 1)), p + Vector3(0, 2.45, 0)))
		var tor := _cyl(0.18, 0.1, 2.2, 8)
		tor.material = _mat("4a3424", 0.8)
		_multi("torch", tt, true, [], tor)
		var fl := _sph(0.28, 10, 6)
		fl.material = _mat("ff9a2a", 0.5, 6.0)
		_multi("fire", ft, false, [], fl)
	# two extra themed arches around the lap
	var arch_cols: Array = theme.get("arch", ["2f7de0", "ffcf3a"])
	_arch(int(N * 0.34), arch_cols[0], def["name"].to_upper())
	_arch(int(N * 0.67), arch_cols[1], "RICU KART")

func _arch(i: int, color: String, text: String) -> void:
	var arch := Node3D.new()
	arch.position = Vector3(px[i], py[i], pz[i])
	arch.rotation.y = atan2(tx[i], tz[i])
	add_child(arch)
	var mat := _mat(color, 0.4, 0.0, 0.3)
	var shape := TorusMesh.new()
	shape.inner_radius = half + 1.6
	shape.outer_radius = half + 2.4
	shape.rings = 48
	shape.ring_segments = 10
	var mi := MeshInstance3D.new()
	mi.mesh = shape
	mi.material_override = mat
	mi.rotation.x = PI / 2
	mi.position.y = 0.0
	mi.scale = Vector3(1, 1, 0.75)
	arch.add_child(mi)
	for f in [1.0, -1.0]:
		var lb := Label3D.new()
		lb.text = text
		lb.font = Game.title_font
		lb.font_size = 110
		lb.outline_size = 22
		lb.modulate = Color.WHITE
		lb.outline_modulate = Color.html("2a1404")
		lb.pixel_size = 0.01
		lb.double_sided = false
		lb.position = Vector3(0, (half + 2.0) * 0.75, 0.5 * f)
		if f < 0:
			lb.rotation.y = PI
		arch.add_child(lb)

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
		lb.double_sided = false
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
	return _shader_mat(PAD_SHADER, {"gain": 0.85 if RenderingServer.get_current_rendering_method() == "gl_compatibility" else 1.35})

# ---------------------------------------------------------------- tunnels, bridges, ramps
func _ranges(key: String) -> Array:
	var out := []
	for r in def.get(key, []):
		out.append([posmod(int(round(float(r[0]) * N)), N), posmod(int(round(float(r[1]) * N)), N)])
	return out

func _tunnels() -> void:
	var tr_list := _ranges("tunnels")
	if tr_list.is_empty():
		return
	var neon: bool = theme.get("neon", false)
	var rock := _shader_mat(TUNNEL_SHADER, {"tint": _col(theme["rock_tint"]), "tex": _ptex(theme["rock_tex"], "diff"), "nrm": _ptex(theme["rock_tex"], "nor"),
		"lamp": _col(theme["arch"][1]) if neon else Color(1.0, 0.88, 0.7), "strip": _col(theme["arch"][0]) if neon else Color(1.0, 0.6, 0.25), "strip_amt": 1.0 if neon else 0.0})
	var W := half + 1.9
	var H := 8.5
	var segs := 14
	var lamp_tf := []
	var beam_tf := []
	var crystal_tf := []
	var cover := {}
	for r in tr_list:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var i: int = r[0]
		while i != r[1]:
			var j := (i + 1) % N
			var v0 := i * seg / 10.0
			var v1 := (i + 1) * seg / 10.0
			for k in segs:
				var a0 := PI * k / segs
				var a1 := PI * (k + 1) / segs
				var pa0 := Vector3(px[i] + nx[i] * W * cos(a0), py[i] - 0.3 + H * sin(a0), pz[i] + nz[i] * W * cos(a0))
				var pa1 := Vector3(px[i] + nx[i] * W * cos(a1), py[i] - 0.3 + H * sin(a1), pz[i] + nz[i] * W * cos(a1))
				var pb0 := Vector3(px[j] + nx[j] * W * cos(a0), py[j] - 0.3 + H * sin(a0), pz[j] + nz[j] * W * cos(a0))
				var pb1 := Vector3(px[j] + nx[j] * W * cos(a1), py[j] - 0.3 + H * sin(a1), pz[j] + nz[j] * W * cos(a1))
				var quad := [[pa0, Vector2(a0 / PI, v0)], [pb0, Vector2(a0 / PI, v1)], [pa1, Vector2(a1 / PI, v0)], [pa1, Vector2(a1 / PI, v0)], [pb0, Vector2(a0 / PI, v1)], [pb1, Vector2(a1 / PI, v1)]]
				for q in quad:
					st.set_uv(q[1])
					st.add_vertex(q[0])
			if i % 8 == 0:
				lamp_tf.append(Transform3D(Basis(Vector3.UP, heading_at(i)), Vector3(px[i], py[i] + H - 0.6, pz[i])))
			if def["theme"] == "cave" and i % 10 == 0:
				beam_tf.append(Transform3D(Basis(Vector3.UP, heading_at(i)), Vector3(px[i], py[i], pz[i])))
				if rng.randf() < 0.7:
					var s := -1.0 if rng.randf() < 0.5 else 1.0
					crystal_tf.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).rotated(Vector3(tx[i], 0, tz[i]), s * 0.6).scaled(Vector3.ONE * rng.randf_range(0.7, 1.2)), Vector3(px[i] + nx[i] * s * (W - 0.8), py[i] - 0.2, pz[i] + nz[i] * s * (W - 0.8))))
			if i % 14 == 0:
				var key := "Rock_%d" % (1 + rng.randi() % 5)
				if not cover.has(key):
					cover[key] = []
				var sc := rng.randf_range(11.0, 16.0)
				cover[key].append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(sc * 1.3, sc, sc * 1.3)), Vector3(px[i], py[i] + H - 0.45, pz[i])))
			i = j
		st.generate_normals()
		var mi := _add_mesh(st.commit(), rock, true)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
		# portal frames at both ends
		for e in [r[0], r[1]]:
			var fr := MeshInstance3D.new()
			var tor := TorusMesh.new()
			tor.inner_radius = W
			tor.outer_radius = W + 1.6
			tor.rings = 32
			tor.ring_segments = 8
			fr.mesh = tor
			fr.material_override = _mat(theme["arch"][0], 0.5, 0.6 if theme.get("neon", false) else 0.0)
			fr.position = Vector3(px[e], py[e] - 0.3, pz[e])
			fr.rotation = Vector3(PI / 2, atan2(tx[e], tz[e]), 0)
			fr.scale = Vector3(1, 1, H / W)
			add_child(fr)
	var lamp := _box(0.6, 0.18, 2.4)
	lamp.material = _mat("ffd890", 0.4, 5.0)
	_multi("tlamp", lamp_tf, false, [], lamp)
	if not beam_tf.is_empty():
		var parts := []
		for s in [-1.0, 1.0]:
			parts.append([_box(0.4, 7.4, 0.4), _tr(Vector3(s * (W - 0.9), 3.4, 0)), 0])
		parts.append([_box(W * 2.0 - 1.0, 0.45, 0.45), _tr(Vector3(0, 7.2, 0)), 0])
		_multi("beam", beam_tf, true, [], merge(parts, [_mat("6b4a2a", 0.85)]))
		_multi("cavecrystal", crystal_tf, false)
	if not def["theme"] in ["city", "lab"]:
		for key in cover:
			var m := Nature.mesh(key, _col(theme.get("mtn_tint", "8a8070")), theme.get("mtn_snow", 0.0))
			if m:
				_multi(key, cover[key], true, [], m)

func _bridges() -> void:
	var piers := []
	var style := ""
	for i in range(0, N, 9):
		if f_bridge[i] == 0 or f_gap[i] == 1:
			continue
		style = bridge_style.get(i, "wood")
		for s in [-1.0, 1.0]:
			var lat: float = s * (half - 0.5)
			var x := px[i] + nx[i] * lat
			var z := pz[i] + nz[i] * lat
			var bottom := -6.0
			var top := py[i] - 0.6
			var h := top - bottom
			if h < 0.5:
				continue
			piers.append(Transform3D(Basis(Vector3.UP, heading_at(i)).scaled(Vector3(1, h, 1)), Vector3(x, bottom + h * 0.5, z)))
	if piers.is_empty():
		return
	var pm: Mesh
	match style:
		"metal":
			pm = _box(0.9, 1.0, 0.9)
			pm.material = _mat("4a5260", 0.35, 0.0, 0.8)
		"stone":
			pm = _box(1.6, 1.0, 2.2)
			pm.material = _mat("9a948a", 0.9)
		_:
			pm = _cyl(0.38, 0.42, 1.0, 10)
			pm.material = _mat("6b4a2a", 0.85)
	_multi("pier", piers, true, [], pm)

func _ramps_visual() -> void:
	var img := Image.create(16, 16, false, Image.FORMAT_RGB8)
	for y in 16:
		for x in 16:
			img.set_pixel(x, y, Color(1, 0.8, 0.15) if ((x + y) / 4) % 2 == 0 else Color(0.12, 0.12, 0.12))
	var m := StandardMaterial3D.new()
	m.albedo_texture = ImageTexture.create_from_image(img)
	m.uv1_scale = Vector3(3, 1, 1)
	m.roughness = 0.5
	m.emission_enabled = true
	m.emission = Color(1, 0.7, 0.1)
	m.emission_energy_multiplier = 0.15
	for r in def.get("ramps", []):
		var i := idx_at(r[0])
		var w: float = min(float(r[2]), half * 2.0)
		var mi := MeshInstance3D.new()
		mi.mesh = _box(w, 0.25, 4.6)
		mi.material_override = m
		var p := pos_at(i, r[1], 0.55)
		mi.position = p
		mi.rotation = Vector3(-0.24 - atan(slope(i)), heading_at(i), 0)
		add_child(mi)

# ---------------------------------------------------------------- theme set pieces
func _setpieces() -> void:
	match def["theme"]:
		"city":
			_city()
		"port":
			_port()
		"ruins":
			_ruins()
		"castle":
			_castle()
		"lab":
			_lab()
		"stadium":
			_stadium()
		"sunset":
			_sunset()
		"aurora":
			_aurora()
		"candy":
			_candy()
		"reef":
			_reef()
		"skyland":
			_skyland()
		"sakura":
			_sakura()

func _stone_mat(c: String, top := "4a5a3a", amt := 0.4) -> ShaderMaterial:
	return _shader_mat(BORDER_SHADER, {"stone": _col(c), "top": _col(top), "top_amt": amt, "glow": Color.BLACK,
		"rough": 0.9, "ice": 0.0, "tex": _ptex(theme["rock_tex"], "diff"), "nrm": _ptex(theme["rock_tex"], "nor")})

func _ucyl(r: float, h: float, segs := 14) -> ArrayMesh:
	# cylinder with its base at the origin (for scaled multimesh instances)
	var cm := _cyl(r, r, h, segs)
	var arr := cm.get_mesh_arrays()
	for v in range(arr[Mesh.ARRAY_VERTEX].size()):
		arr[Mesh.ARRAY_VERTEX][v].y += h * 0.5
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m

## spooky castle: towers and curtain walls around the track, a keep in the middle, a big moon
func _castle() -> void:
	var stone := _stone_mat("7a7482", "3e5230", 0.35)
	var roof := _mat("4a2a6a", 0.6)
	var win := _mat("ffb03a", 0.5, 4.0)
	var towers := []
	var i := 10
	var side := 1.0
	while i < N:
		if f_tunnel[i] == 0 and f_bridge[i] == 0:
			var lat := side * (half + 18.0)
			var x := px[i] + nx[i] * lat
			var z := pz[i] + nz[i] * lat
			var k := nearest_global(x, z)
			if absf(lat_of(k, x, z)) > half + 12.0:
				towers.append({"p": Vector3(x, terrain_h(x, z) - 0.5, z), "side": side, "i": i})
		i += 55
		side = -side
	var tcyl := _ucyl(1.0, 1.0, 16)
	var tf := []
	var rf := []
	var wf := []
	var wall_tf := []
	for t in towers:
		var p: Vector3 = t["p"]
		var h := rng.randf_range(14.0, 20.0)
		tf.append(Transform3D(Basis.IDENTITY.scaled(Vector3(3.4, h, 3.4)), p))
		rf.append(Transform3D(Basis.IDENTITY.scaled(Vector3(4.2, 7.0, 4.2)), p + Vector3(0, h, 0)))
		for k in 3:
			var a := rng.randf() * TAU
			wf.append(Transform3D(Basis(Vector3.UP, a), p + Vector3(cos(a) * 3.35, h * (0.45 + k * 0.17), -sin(a) * 3.35)))
	# curtain walls between neighbouring towers on the same side
	for a in towers.size():
		for b in range(a + 1, towers.size()):
			var pa: Vector3 = towers[a]["p"]
			var pb: Vector3 = towers[b]["p"]
			var d := pa.distance_to(pb)
			if d > 25.0 and d < 75.0:
				var mid := (pa + pb) * 0.5
				var k := nearest_global(mid.x, mid.z)
				if absf(lat_of(k, mid.x, mid.z)) > half + 10.0:
					var yaw := atan2(pb.x - pa.x, pb.z - pa.z)
					wall_tf.append(Transform3D(Basis(Vector3.UP, yaw) * Basis.from_scale(Vector3(2.2, 9.0, d)), mid + Vector3(0, 4.0, 0)))
				break
	var tm := tcyl.duplicate()
	tm.surface_set_material(0, stone)
	_multi("ctower", tf, true, [], tm)
	var cone := _cone(1.0, 1.0, 14)
	var cm := ArrayMesh.new()
	var ca := cone.get_mesh_arrays()
	for v in range(ca[Mesh.ARRAY_VERTEX].size()):
		ca[Mesh.ARRAY_VERTEX][v].y += 0.5
	cm.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, ca)
	cm.surface_set_material(0, roof)
	_multi("croof", rf, true, [], cm)
	var wb := _box(0.6, 1.2, 0.3)
	wb.material = win
	_multi("cwin", wf, false, [], wb)
	var wm := _box(1.0, 1.0, 1.0)
	wm.material = stone
	_multi("cwall", wall_tf, true, [], wm)
	# the keep at the centre, if there's room
	var kc := center
	var kk := nearest_global(kc.x, kc.z)
	if Vector2(px[kk] - kc.x, pz[kk] - kc.z).length() > half + 26.0:
		var base := Vector3(kc.x, terrain_h(kc.x, kc.z) - 0.5, kc.z)
		var keep := MeshInstance3D.new()
		keep.mesh = _box(22, 20, 22)
		keep.material_override = stone
		keep.position = base + Vector3(0, 10, 0)
		add_child(keep)
		for s1 in [-1.0, 1.0]:
			for s2 in [-1.0, 1.0]:
				var tw := MeshInstance3D.new()
				tw.mesh = _cyl(3.6, 3.6, 30, 16)
				tw.material_override = stone
				tw.position = base + Vector3(s1 * 11, 15, s2 * 11)
				add_child(tw)
				var rr := MeshInstance3D.new()
				rr.mesh = _cone(4.6, 9.0, 16)
				rr.material_override = roof
				rr.position = base + Vector3(s1 * 11, 34.5, s2 * 11)
				add_child(rr)
				for k in 3:
					var w := MeshInstance3D.new()
					w.mesh = _box(1.0, 1.8, 0.3)
					w.material_override = win
					w.position = base + Vector3(s1 * 5 + k * 2.0 - 2.0, 8 + k * 4, s2 * 11.05)
					add_child(w)
	# a big moon
	var moon := MeshInstance3D.new()
	moon.mesh = _sph(38.0, 24, 14)
	moon.material_override = _mat("e8ecff", 0.9, 2.2)
	moon.position = center + Vector3(-sin(sun.rotation.y) * 600.0, 260.0, -cos(sun.rotation.y) * 600.0)
	moon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(moon)

## mad lab: big tanks of glowing goo, pipes along the track, smoking chimneys
func _lab() -> void:
	var metal := _mat("9aa4ae", 0.35, 0.0, 0.8)
	var dark := _mat("3a4048", 0.5, 0.0, 0.6)
	var goo := _mat("5aff3a", 0.3, 3.0)
	var tank_tf := []
	var band_tf := []
	var dome_tf := []
	var i := 20
	var side := 1.0
	while i < N:
		if f_tunnel[i] == 0:
			var lat := side * (half + 14.0)
			var x := px[i] + nx[i] * lat
			var z := pz[i] + nz[i] * lat
			var k := nearest_global(x, z)
			if absf(lat_of(k, x, z)) > half + 9.0:
				var p := Vector3(x, terrain_h(x, z) - 0.2, z)
				var h := rng.randf_range(8.0, 14.0)
				tank_tf.append(Transform3D(Basis.IDENTITY.scaled(Vector3(3.2, h, 3.2)), p))
				band_tf.append(Transform3D(Basis.IDENTITY.scaled(Vector3(3.3, 1.6, 3.3)), p + Vector3(0, h * 0.55, 0)))
				dome_tf.append(Transform3D(Basis.IDENTITY.scaled(Vector3(3.2, 1.6, 3.2)), p + Vector3(0, h, 0)))
				if rng.randf() < 0.5:
					var sm := CPUParticles3D.new()
					sm.amount = 16
					sm.lifetime = 3.0
					sm.position = p + Vector3(0, h + 1.5, 0)
					sm.direction = Vector3(0, 1, 0)
					sm.spread = 15.0
					sm.initial_velocity_min = 1.5
					sm.initial_velocity_max = 3.0
					sm.gravity = Vector3(0.6, 0.5, 0)
					sm.scale_amount_min = 1.5
					sm.scale_amount_max = 3.5
					var q := SphereMesh.new()
					q.radius = 0.6
					q.height = 1.2
					q.radial_segments = 6
					q.rings = 3
					var qm := StandardMaterial3D.new()
					qm.albedo_color = Color(0.7, 1.0, 0.75, 0.35)
					qm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
					qm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
					q.material = qm
					sm.mesh = q
					add_child(sm)
		i += 38
		side = -side
	var t := _ucyl(1.0, 1.0, 18)
	t.surface_set_material(0, metal)
	_multi("tank", tank_tf, true, [], t)
	var b := _ucyl(1.0, 1.0, 18)
	b.surface_set_material(0, goo)
	_multi("tankband", band_tf, false, [], b)
	var d := _sph(1.0, 16, 8)
	d.material = metal
	_multi("tankdome", dome_tf, true, [], d)
	# overhead pipes beside the road
	var pipe_tf := []
	var post_tf := []
	for s in [-1.0, 1.0]:
		for j in range(0, N, 3):
			if f_tunnel[j] == 1 or f_bridge[j] == 1:
				continue
			if (j / 90) % 2 == (0 if s > 0 else 1):
				continue
			var lat: float = s * (half + 5.0)
			var p := Vector3(px[j] + nx[j] * lat, py[j] + 5.5, pz[j] + nz[j] * lat)
			pipe_tf.append(Transform3D(Basis(Vector3.UP, heading_at(j)) * Basis(Vector3.RIGHT, PI * 0.5), p))
			if j % 15 == 0:
				post_tf.append(Transform3D(Basis.IDENTITY, Vector3(p.x, py[j] + 2.75, p.z)))
	var pm := _cyl(0.45, 0.45, seg * 3.2, 10)
	pm.material = _mat("c86a2a", 0.4, 0.0, 0.6)
	_multi("pipe", pipe_tf, true, [], pm)
	var po := _box(0.3, 5.5, 0.3)
	po.material = dark
	_multi("pipepost", post_tf, true, [], po)

const CROWD_SHADER := """
shader_type spatial;
uniform float rows = 5.0;
float h(vec2 p) { return fract(sin(dot(p, vec2(41.3, 289.1))) * 15731.7); }
void fragment() {
	vec2 g = vec2(UV.x * 60.0, UV.y * rows);
	vec2 id = floor(g);
	vec2 f = fract(g);
	float r = h(id);
	float bob = 0.1 * sin(TIME * (6.0 + r * 5.0) + r * 30.0) * step(0.5, r);
	float head = smoothstep(0.32, 0.26, length(f - vec2(0.5, 0.62 + bob)));
	float bodyp = smoothstep(0.42, 0.36, abs(f.x - 0.5)) * step(f.y, 0.5 + bob);
	vec3 shirt = 0.5 + 0.5 * cos(6.2831 * (r + vec3(0.0, 0.33, 0.67)));
	vec3 col = mix(vec3(0.12, 0.13, 0.16), shirt, bodyp);
	col = mix(col, vec3(0.95, 0.78, 0.6) * (0.7 + 0.4 * h(id + 3.0)), head);
	ALBEDO = col;
	ROUGHNESS = 0.9;
}
"""

## stadium: grandstands full of fans along the straights, floodlight towers
func _stadium() -> void:
	var crowd := _shader_mat(CROWD_SHADER, {"rows": 5.0})
	var conc := _mat("c8c4bc", 0.85)
	var stand_tf := []
	var crowd_tf := []
	for s in [-1.0, 1.0]:
		var j := 0
		while j < N:
			var a := heading_at(j)
			var b := heading_at((j + 24) % N)
			var lat: float = s * (half + 10.0)
			var x := px[j] + nx[j] * lat
			var z := pz[j] + nz[j] * lat
			var k := nearest_global(x, z)
			var clear := absf(lat_of(k, x, z)) > half + 7.0
			var x2 := px[(j + 12) % N] + nx[(j + 12) % N] * lat
			var z2 := pz[(j + 12) % N] + nz[(j + 12) % N] * lat
			clear = clear and absf(lat_of(nearest_global(x2, z2), x2, z2)) > half + 7.0
			if absf(wrapf(b - a, -PI, PI)) < 0.2 and f_bridge[j] == 0 and clear:
				var mid := (j + 6) % N
				var p := Vector3(px[mid] + nx[mid] * lat, terrain_h(px[mid] + nx[mid] * lat, pz[mid] + nz[mid] * lat) - 0.3, pz[mid] + nz[mid] * lat)
				var yaw := heading_at(mid) + (0.0 if s > 0 else PI)
				var basis := Basis(Vector3.UP, yaw + PI * 0.5)
				for tier in 5:
					var off := Vector3(0, 0.8 + tier * 1.3, 0) + basis * Vector3(0, 0, 1.3 * tier)
					stand_tf.append(Transform3D(basis * Basis.from_scale(Vector3(seg * 12.0, 1.3, 1.4)), p + off - Vector3(0, 0.65, 0)))
				# tilted crowd surface across the tiers
				crowd_tf.append(Transform3D(basis * Basis(Vector3.RIGHT, -0.785) * Basis.from_scale(Vector3(seg * 12.0, 1.0, 9.2)), p + Vector3(0, 4.2, 0) + basis * Vector3(0, 0, 2.6)))
				j += 12
			else:
				j += 4
	var bx := _box(1.0, 1.0, 1.0)
	bx.material = conc
	_multi("stand", stand_tf, true, [], bx)
	var cb := PlaneMesh.new()
	cb.size = Vector2(1, 1)
	cb.material = crowd
	_multi("crowd", crowd_tf, false, [], cb)
	# floodlights around the arena
	for k in 6:
		var a := k * TAU / 6.0 + 0.3
		var p := center + Vector3(cos(a), 0, sin(a)) * (radius - 30.0)
		var nk := nearest_global(p.x, p.z)
		if Vector2(px[nk] - p.x, pz[nk] - p.z).length() < half + 8.0:
			continue
		p.y = terrain_h(p.x, p.z)
		var pole := MeshInstance3D.new()
		pole.mesh = _cyl(0.4, 0.6, 26.0, 8)
		pole.material_override = _mat("b8bcc4", 0.4, 0.0, 0.7)
		pole.position = p + Vector3(0, 13, 0)
		add_child(pole)
		var lamp := MeshInstance3D.new()
		lamp.mesh = _box(5.0, 3.0, 0.8)
		lamp.material_override = _mat("fffbe8", 0.3, 4.0)
		lamp.position = p + Vector3(0, 27, 0)
		lamp.rotation.y = -a + PI * 0.5
		add_child(lamp)

## ancient gateways over the road and broken colonnades beside it
func _ruins() -> void:
	var stone := _shader_mat(BORDER_SHADER, {"stone": _col("e0c490"), "top": _col("6aa040"), "top_amt": 0.6, "glow": Color.BLACK,
		"rough": 0.9, "ice": 0.0, "tex": _ptex(theme["rock_tex"], "diff"), "nrm": _ptex(theme["rock_tex"], "nor")})
	var col_tf := []
	var col_c := []
	var blk_tf := []
	var blk_c := []
	var gates := [0.06, 0.29, 0.5, 0.72, 0.88]
	for f in gates:
		var i := idx_at(f)
		if f_tunnel[i] == 1 or f_bridge[i] == 1:
			continue
		var w := half + 3.2
		var yaw := heading_at(i)
		for s in [-1.0, 1.0]:
			var p := Vector3(px[i] + nx[i] * s * w, py[i], pz[i] + nz[i] * s * w)
			col_tf.append(Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3(1.6, 9.5, 1.6)), p))
			col_c.append(Color.WHITE)
			blk_tf.append(Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3(2.6, 1.2, 2.6)), p + Vector3(0, 9.6, 0)))
			blk_c.append(Color(0.95, 0.95, 0.95))
		var lin := Basis(Vector3.UP, yaw) * Basis.from_scale(Vector3(w * 2.0 + 3.0, 1.6, 2.4))
		blk_tf.append(Transform3D(lin, Vector3(px[i], py[i] + 10.6, pz[i])))
		blk_c.append(Color(1.0, 0.97, 0.9))
	# broken colonnades every ~60 m, set back from the road
	for i in range(30, N, 60):
		if f_tunnel[i] == 1 or f_bridge[i] == 1:
			continue
		var s := 1.0 if (i / 60) % 2 == 0 else -1.0
		for k in 4:
			var j := (i + k * 6) % N
			var lat := s * (half + 9.0)
			var h := rng.randf_range(2.5, 8.0)
			var p := Vector3(px[j] + nx[j] * lat, terrain_h(px[j] + nx[j] * lat, pz[j] + nz[j] * lat), pz[j] + nz[j] * lat)
			col_tf.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(1.3, h, 1.3)), p))
			col_c.append(Color.WHITE * rng.randf_range(0.85, 1.05))
			if k % 2 == 0:
				blk_tf.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).rotated(Vector3.RIGHT, rng.randf_range(0.2, 0.5)).scaled(Vector3(1.4, 1.4, 1.4)), p + Vector3(rng.randf_range(-2, 2), 0.3, rng.randf_range(-2, 2))))
				blk_c.append(Color.WHITE * 0.9)
	var cm := _cyl(0.5, 0.56, 1.0, 12)
	var cst := SurfaceTool.new()
	cst.create_from(cm, 0)
	var cmesh := ArrayMesh.new()
	var arr := cm.get_mesh_arrays()
	for v in range(arr[Mesh.ARRAY_VERTEX].size()):
		arr[Mesh.ARRAY_VERTEX][v].y += 0.5
	cmesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	cmesh.surface_set_material(0, stone)
	_multi("rcol", col_tf, true, col_c, cmesh)
	var bm := _box(1.0, 1.0, 1.0)
	bm.material = stone
	_multi("rblk", blk_tf, true, blk_c, bm)

const WINDOW_SHADER := """
shader_type spatial;
uniform vec4 base : source_color;
uniform vec4 lit_a : source_color;
uniform vec4 lit_b : source_color;
varying vec3 wp;
varying vec3 wn;
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz); }
void fragment() {
	float side = 1.0 - step(0.9, abs(wn.y));
	float u = (abs(wn.x) > abs(wn.z)) ? wp.z : wp.x;
	vec2 cell = vec2(floor(u / 2.4), floor(wp.y / 3.0));
	vec2 f = vec2(fract(u / 2.4), fract(wp.y / 3.0));
	float win = step(0.18, f.x) * step(f.x, 0.82) * step(0.25, f.y) * step(f.y, 0.8) * side;
	float h = hash(cell + floor(wp.xz * 0.01) * 17.0);
	float lit = step(0.5, h) * win;
	float bright = 0.45 + 0.85 * hash(cell * 1.7 + 3.1);
	vec3 lc = h > 0.86 ? lit_b.rgb : (h > 0.7 ? lit_a.rgb * vec3(1.0, 0.82, 0.62) : lit_a.rgb);
	// a mullion cross, brighter near the ceiling light, darker at the sill
	float mull = max(step(abs(f.x - 0.5), 0.025), step(abs(f.y - 0.56), 0.02));
	float grad = mix(0.65, 1.15, smoothstep(0.25, 0.8, f.y));
	// facade: faint floor bands so the walls are not flat slabs
	float band = smoothstep(0.0, 0.06, f.y) * (1.0 - smoothstep(0.94, 1.0, f.y));
	ALBEDO = mix(base.rgb * mix(0.7, 1.0, band), vec3(0.04, 0.05, 0.08), win * (1.0 - mull));
	ROUGHNESS = mix(0.8, 0.08, win);
	METALLIC = win * 0.6;
	EMISSION = lc * lit * bright * grad * (1.0 - mull) * 1.35;
}
"""

func _city() -> void:
	var tf := []
	var neon := []
	var used := []
	for i in range(0, N, 7):
		for s in [-1.0, 1.0]:
			var d: float = s * rng.randf_range(half + 9.0, half + 26.0)
			var x := px[i] + nx[i] * d
			var z := pz[i] + nz[i] * d
			var w := rng.randf_range(9.0, 16.0)
			var dd := rng.randf_range(9.0, 16.0)
			if not off_track(x, z, half + 3.0 + max(w, dd) * 0.75):
				continue
			var ok := true
			for u in used:
				if Vector2(x, z).distance_to(u) < 14.0:
					ok = false
					break
			if not ok:
				continue
			used.append(Vector2(x, z))
			var h := rng.randf_range(14.0, 52.0)
			tf.append(Transform3D(Basis(Vector3.UP, heading_at(i)).scaled(Vector3(w, h, dd)), Vector3(x, h * 0.5 - 0.1, z)))
			if rng.randf() < 0.35:
				neon.append([Vector3(x, h + 2.5, z), heading_at(i)])
	var bm := _box(1, 1, 1)
	bm.material = _shader_mat(WINDOW_SHADER, {"base": Color(0.32, 0.34, 0.42), "lit_a": Color(1.0, 0.82, 0.5), "lit_b": Color(0.4, 0.8, 1.0)})
	_multi("building", tf, true, [], bm)
	var words := ["RICU", "TURBO", "FRUCTE", "KART", "NITRO", "VITEZĂ", "NEON"]
	var cols := [Color(3, 0.4, 2.2), Color(0.4, 2.6, 3), Color(3, 2.2, 0.3), Color(0.5, 3, 0.8)]
	for n in neon:
		var lb := Label3D.new()
		lb.text = words[rng.randi() % words.size()]
		lb.font = Game.title_font
		lb.font_size = 200
		lb.pixel_size = 0.02
		lb.outline_size = 0
		lb.modulate = cols[rng.randi() % cols.size()]
		lb.shaded = false
		lb.position = n[0]
		lb.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
		add_child(lb)
	# street lamps and neon arches
	var poles := []
	var heads := []
	for i in range(4, N, 16):
		if f_tunnel[i] or f_bridge[i]:
			continue
		for s in [-1.0, 1.0]:
			var lat: float = s * (half + 2.6)
			var p := Vector3(px[i] + nx[i] * lat, py[i], pz[i] + nz[i] * lat)
			poles.append(Transform3D(Basis.IDENTITY, p + Vector3(0, 3.5, 0)))
			heads.append(Transform3D(Basis(Vector3.UP, heading_at(i)), p + Vector3(-nx[i] * s * 1.1, 7.0, -nz[i] * s * 1.1)))
	var pole := _cyl(0.1, 0.14, 7.0, 8)
	pole.material = _mat("2a2e36", 0.4, 0.0, 0.8)
	_multi("cpole", poles, true, [], pole)
	var head := _box(0.6, 0.25, 2.4)
	head.material = _mat("e8f0ff", 0.3, 6.0)
	_multi("chead", heads, false, [], head)
	for k in 5:
		var i := int(N * (0.1 + k * 0.19)) % N
		if f_tunnel[i] or f_bridge[i]:
			continue
		var ring := MeshInstance3D.new()
		var tor := TorusMesh.new()
		tor.inner_radius = half + 1.8
		tor.outer_radius = half + 2.3
		tor.rings = 48
		ring.mesh = tor
		var c: Color = cols[k % cols.size()]
		var mt := StandardMaterial3D.new()
		mt.albedo_color = c / 3.0
		mt.emission_enabled = true
		mt.emission = c / 3.0
		mt.emission_energy_multiplier = 4.0
		mt.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		ring.material_override = mt
		ring.position = Vector3(px[i], py[i], pz[i])
		ring.rotation = Vector3(PI / 2, atan2(tx[i], tz[i]), 0)
		ring.scale = Vector3(1, 1, 0.7)
		add_child(ring)

## farthest open spot on the island's edge (for a landmark that must not touch the track)
func _far_spot(margin: float) -> Vector3:
	var best := center
	var bd := -1.0
	for k in 40:
		var a := rng.randf() * TAU
		var r := radius - 18.0
		var p := center + Vector3(cos(a) * r, 0, sin(a) * r)
		if off_track(p.x, p.z, half + margin):
			var dmin := 1e9
			for i in range(0, N, 6):
				dmin = min(dmin, Vector2(p.x - px[i], p.z - pz[i]).length())
			if dmin > bd:
				bd = dmin
				best = p
	return Vector3(best.x, terrain_h(best.x, best.z) - 0.2, best.z)

func _lighthouse(p: Vector3) -> void:
	var lh := Node3D.new()
	lh.position = p
	add_child(lh)
	for k in 6:
		var ring := MeshInstance3D.new()
		ring.mesh = _cyl(2.2 - k * 0.18, 2.4 - k * 0.18, 3.0, 20)
		ring.material_override = _mat("e8392b" if k % 2 == 0 else "f4f4f4", 0.6)
		ring.position.y = 1.5 + k * 3.0
		lh.add_child(ring)
	var lamp := MeshInstance3D.new()
	lamp.mesh = _sph(1.3, 16, 10)
	lamp.material_override = _mat("fff2b0", 0.3, 6.0)
	lamp.position.y = 19.6
	lh.add_child(lamp)
	var roof := MeshInstance3D.new()
	roof.mesh = _cone(1.8, 1.8, 16)
	roof.material_override = _mat("2a2a2a", 0.5)
	roof.position.y = 21.6
	lh.add_child(roof)

## points beside the track (outside the border) every `step` samples, alternating sides
func _beside(step: int, dmin: float, dmax: float, clear: float) -> Array:
	var out := []
	var side := 1.0
	for i in range(int(step / 2), N, step):
		side = -side
		if f_tunnel[i] or f_bridge[i]:
			continue
		var lat := side * rng.randf_range(dmin, dmax)
		var x := px[i] + nx[i] * lat
		var z := pz[i] + nz[i] * lat
		if not off_track(x, z, half + clear):
			continue
		out.append(Vector3(x, terrain_h(x, z) - 0.1, z))
	return out

## seaside at dusk: sailing ships on the golden sea, a lighthouse on the far shore
func _sunset() -> void:
	for k in 6:
		var a := k / 6.0 * TAU + rng.randf() * 0.4
		var r := radius + rng.randf_range(4.0, 40.0)
		_ship(center + Vector3(cos(a) * r, -1.9, sin(a) * r), rng.randf() * TAU, rng.randf_range(1.1, 1.7))
	_lighthouse(_far_spot(20.0))
	# warm lantern posts close to the kerbs light the promenade
	var tf := []
	for p in _beside(18, half + 3.2, half + 3.6, 2.6):
		tf.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU), p))
	_multi("lantern", tf)

## alpine pass at night: lit cabins in clearings and tall ice spires (the aurora is in the sky)
func _aurora() -> void:
	var tf := []
	for p in _beside(70, half + 12.0, half + 22.0, 9.0):
		tf.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * rng.randf_range(1.0, 1.3)), p))
	_multi("cabin", tf)
	var sp := []
	for p in _beside(45, half + 20.0, half + 40.0, 16.0):
		sp.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * rng.randf_range(3.0, 5.5)), p))
	_multi("icecrystal", sp, false)

## candy land: giant lollipops and candy canes along the track, a cupcake hill in the distance
func _candy() -> void:
	var lol := []
	var cane := []
	var k := 0
	for p in _beside(26, half + 6.0, half + 14.0, 5.0):
		var tf := Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * rng.randf_range(2.2, 3.2)), p)
		if k % 2 == 0:
			lol.append(tf)
		else:
			cane.append(tf)
		k += 1
	_multi("lollipop", lol)
	_multi("candycane", cane)
	var cake := Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * 14.0), _far_spot(30.0))
	_multi("cupcake", [cake])

## small fish that swim in circles around their school centre (all animation is in the shader)
const FISH_SHADER := """
shader_type spatial;
uniform float radius = 6.0;
uniform float speed = 0.35;
varying vec3 col;
void vertex() {
	vec3 o = MODEL_MATRIX[3].xyz;
	float school = fract(sin(dot(floor(o.xz / 10.0), vec2(12.9898, 78.233))) * 43758.5453);
	float own = fract(sin(dot(o.xz, vec2(39.3, 11.7))) * 1731.7);
	float a = TIME * speed * (0.8 + school * 0.4) + school * 6.2831 + own * 0.5;
	float r = radius * (0.85 + own * 0.3);
	vec3 v = VERTEX;
	v.x += sin(TIME * 9.0 + own * 20.0 + v.z * 4.0) * 0.06 * max(-v.z, 0.0) * 3.0;
	// face along the circle (tangent) and move around it
	float ca = cos(a);
	float sa = sin(a);
	vec3 rv = vec3(v.x * ca + v.z * sa, v.y, -v.x * sa + v.z * ca);
	VERTEX = rv + vec3(cos(a) * r - r, sin(a * 2.0 + own * 3.0) * 0.4, -sin(a) * r);
	col = pow(COLOR.rgb, vec3(2.2));
}
void fragment() {
	ALBEDO = col;
	ROUGHNESS = 0.35;
	METALLIC = 0.2;
}
"""

## shafts of sunlight slanting down through the water, gently swaying
const RAY_SHADER := """
shader_type spatial;
render_mode blend_add, unshaded, depth_draw_never, cull_disabled, shadows_disabled;
void vertex() {
	vec3 o = MODEL_MATRIX[3].xyz;
	VERTEX.x += sin(TIME * 0.4 + o.x * 0.05) * 0.6 * (UV.y);
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(vec4(normalize(cross(vec3(0.0, 1.0, 0.0), INV_VIEW_MATRIX[2].xyz)) * length(MODEL_MATRIX[0].xyz), 0.0), MODEL_MATRIX[1], vec4(normalize(cross(INV_VIEW_MATRIX[0].xyz, vec3(0.0, 1.0, 0.0))), 0.0), MODEL_MATRIX[3]);
}
void fragment() {
	float side = smoothstep(0.0, 0.35, UV.x) * smoothstep(1.0, 0.65, UV.x);
	float fall = smoothstep(1.0, 0.25, UV.y) * smoothstep(0.0, 0.08, UV.y);
	float flick = 0.75 + 0.25 * sin(TIME * 0.9 + UV.x * 5.0);
	ALBEDO = vec3(0.6, 0.9, 1.0);
	ALPHA = side * fall * flick * 0.11;
}
"""

func _fish_school(c0: Vector3, n: int, cols: Array, sc: float) -> Array:
	var out := []
	for k in n:
		var off := Vector3(rng.randf_range(-1.4, 1.4), rng.randf_range(-0.8, 0.8), rng.randf_range(-1.4, 1.4))
		out.append([Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * sc * rng.randf_range(0.8, 1.2)), c0 + off), cols[rng.randi() % cols.size()]])
	return out

func _fish_mesh() -> ArrayMesh:
	return merge([[_sph(0.3, 10, 6), _tr(Vector3.ZERO, Vector3.ZERO, Vector3(0.45, 0.75, 1.0)), 0],
		[_cyl(0.001, 0.26, 0.3, 4), _tr(Vector3(0, 0, -0.38), Vector3(PI / 2, 0, 0), Vector3(0.25, 1, 1)), 0]], [_shader_mat(FISH_SHADER)])

func _fish(schools: Array, swim_r: float, speed: float) -> void:
	var tf := []
	var cl := []
	for sc in schools:
		for f in sc:
			tf.append(f[0])
			cl.append(f[1])
	if tf.is_empty():
		return
	var mesh := _fish_mesh()
	var mat: ShaderMaterial = mesh.surface_get_material(0)
	mat.set_shader_parameter("radius", swim_r)
	mat.set_shader_parameter("speed", speed)
	# fish swim around their own origin, so they are drawn as one block (no chunking)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = tf.size()
	for i in tf.size():
		mm.set_instance_transform(i, tf[i])
		mm.set_instance_color(i, cl[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	# the shader moves fish up to 2 swim radii from where they are placed
	var box := AABB((tf[0] as Transform3D).origin, Vector3.ZERO)
	for x in tf:
		box = box.expand((x as Transform3D).origin)
	mmi.custom_aabb = box.grow(swim_r * 2.0 + 2.0)
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)

## under the sea: light shafts from the surface, schools of fish, big coral heads and a sunken ship
func _reef() -> void:
	var rays := []
	for k in 34:
		var a := rng.randf() * TAU
		var r := rng.randf_range(10.0, radius - 10.0)
		var p := center + Vector3(cos(a) * r, 0, sin(a) * r)
		rays.append(Transform3D(Basis.IDENTITY.scaled(Vector3(rng.randf_range(5.0, 11.0), 46.0, 1.0)) * Basis(Vector3.FORWARD, rng.randf_range(-0.25, 0.25)), Vector3(p.x, terrain_h(p.x, p.z) + 22.0, p.z)))
	var q := QuadMesh.new()
	q.size = Vector2(1.0, 1.0)
	q.material = _shader_mat(RAY_SHADER)
	_multi("ray", rays, false, [], q)
	var cols := [Color.html("ffb02a"), Color.html("2ad0ff"), Color.html("ffffff"), Color.html("ff6a3a"), Color.html("ffe14a"), Color.html("7a5aff")]
	var schools := []
	for p in _beside(40, half + 6.0, half + 26.0, 4.0):
		schools.append(_fish_school(p + Vector3(0, rng.randf_range(2.5, 7.0), 0), rng.randi_range(6, 12), [cols[rng.randi() % cols.size()], cols[rng.randi() % cols.size()]], rng.randf_range(0.9, 1.4)))
	_fish(schools, 6.0, 0.35)
	# a few big coral heads away from the road
	var big := []
	for p in _beside(33, half + 14.0, half + 34.0, 10.0):
		big.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * rng.randf_range(2.5, 4.0)), p))
	_multi("coral_branch", big)
	# the wreck of an old ship lying on the sand
	var w := _far_spot(26.0)
	_ship(w + Vector3(0, -0.4, 0), rng.randf() * TAU, 1.5)
	get_child(get_child_count() - 1).rotation.z = 0.35

## sky islands: floating rocks with grass and trees, hot-air balloons and a rainbow
func _skyland() -> void:
	var rock := _stone_mat("b8a896", "6cc44a", 0.9)
	var grass := _mat("62b843", 0.9)
	var tree := Nature.mesh("BirchTree_1", _col(theme["tint"]))
	for k in 10:
		var a := k / 10.0 * TAU + rng.randf() * 0.3
		var r := radius + rng.randf_range(15.0, 110.0)
		var sc := rng.randf_range(6.0, 16.0)
		var isl := Node3D.new()
		isl.position = center + Vector3(cos(a) * r, rng.randf_range(10.0, 45.0), sin(a) * r)
		isl.rotation.y = rng.randf() * TAU
		add_child(isl)
		var under := MeshInstance3D.new()
		under.mesh = _cyl(1.0, 0.08, 1.6, 9)
		under.material_override = rock
		under.scale = Vector3(sc, sc, sc)
		under.position.y = -0.8 * sc
		isl.add_child(under)
		var top := MeshInstance3D.new()
		top.mesh = _cyl(1.02, 1.0, 0.18, 12)
		top.material_override = grass
		top.scale = Vector3(sc, sc, sc)
		top.position.y = 0.06 * sc
		isl.add_child(top)
		if tree and k % 2 == 0:
			var t := MeshInstance3D.new()
			t.mesh = tree
			t.scale = Vector3.ONE * sc * 0.7
			t.position = Vector3(sc * 0.2, 0.15 * sc, 0)
			isl.add_child(t)
	# hot-air balloons drifting around the island
	var cols := [["e5392b", "ffcf3a"], ["2f7de0", "ffffff"], ["2f9e44", "ffcf3a"], ["8e44c4", "ff8a1f"], ["ff6fa8", "ffffff"]]
	for k in 6:
		var a := rng.randf() * TAU
		var r := rng.randf_range(radius * 0.6, radius + 40.0)
		var b := Node3D.new()
		b.position = center + Vector3(cos(a) * r, rng.randf_range(24.0, 55.0), sin(a) * r)
		add_child(b)
		var c: Array = cols[k % cols.size()]
		var env := MeshInstance3D.new()
		env.mesh = _sph(4.0, 24, 14)
		env.material_override = _shader_mat(BALLOON_SHADER, {"c1": _col(c[0]), "c2": _col(c[1])})
		env.scale = Vector3(1, 1.2, 1)
		b.add_child(env)
		var basket := MeshInstance3D.new()
		basket.mesh = _box(1.4, 1.0, 1.4)
		basket.material_override = _mat("8a5a2a", 0.9)
		basket.position.y = -7.2
		b.add_child(basket)
		for s in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
			var rope := MeshInstance3D.new()
			rope.mesh = _cyl(0.03, 0.03, 3.4, 4)
			rope.material_override = _mat("3a2a1a", 0.9)
			rope.position = Vector3(s.x * 0.8, -5.2, s.y * 0.8)
			rope.rotation = Vector3(s.y * 0.12, 0, -s.x * 0.12)
			b.add_child(rope)
	# a rainbow arching over the far side
	var rb := MeshInstance3D.new()
	var tor := TorusMesh.new()
	tor.inner_radius = 150.0
	tor.outer_radius = 172.0
	tor.rings = 64
	tor.ring_segments = 12
	rb.mesh = tor
	rb.material_override = _shader_mat(RAINBOW_SHADER)
	rb.scale = Vector3(1, 0.04, 1)
	var ra := rng.randf() * TAU
	rb.position = center + Vector3(cos(ra), 0, sin(ra)) * (radius + 160.0) + Vector3(0, -30.0, 0)
	rb.rotation = Vector3(PI / 2, ra + PI / 2, 0)
	rb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(rb)

const BALLOON_SHADER := """
shader_type spatial;
uniform vec4 c1 : source_color;
uniform vec4 c2 : source_color;
varying vec3 lp;
void vertex() {
	lp = VERTEX;
	VERTEX.y += sin(TIME * 0.6 + MODEL_MATRIX[3].x * 0.1) * 0.6;
}
void fragment() {
	float a = atan(lp.z, lp.x);
	float stripe = step(0.5, fract(a / 6.28318 * 12.0));
	ALBEDO = mix(c1.rgb, c2.rgb, stripe);
	ROUGHNESS = 0.55;
	BACKLIGHT = ALBEDO * 0.3;
}
"""

const RAINBOW_SHADER := """
shader_type spatial;
render_mode blend_add, unshaded, depth_draw_never, cull_back, shadows_disabled, fog_disabled;
varying float rr;
void vertex() { rr = (length(VERTEX.xz) - 150.0) / 22.0; }
void fragment() {
	// spread the spectrum across the width of the (flattened) ring: red outside, violet inside
	float t = 1.0 - clamp(rr, 0.0, 1.0);
	vec3 c = clamp(abs(fract(t * 0.85 + vec3(0.0, 0.33, 0.67)) * 6.0 - 3.0) - 1.0, 0.0, 1.0);
	float edge = smoothstep(0.0, 0.2, t) * smoothstep(1.0, 0.8, t);
	ALBEDO = c;
	ALPHA = edge * 0.18;
}
"""

## cherry-blossom garden: torii gates over the road, a pagoda, koi in the pond
func _sakura() -> void:
	var red := _mat("d8322a", 0.55)
	var black := _mat("23201e", 0.6)
	var W := half + 1.9
	var i := 30
	while i < N:
		if f_tunnel[i] == 0 and f_bridge[i] == 0 and f_tunnel[(i + 4) % N] == 0:
			var g := Node3D.new()
			g.position = Vector3(px[i], py[i], pz[i])
			g.rotation.y = heading_at(i)
			add_child(g)
			for s in [-1.0, 1.0]:
				var pil := MeshInstance3D.new()
				pil.mesh = _cyl(0.32, 0.38, 7.6, 12)
				pil.material_override = red
				pil.position = Vector3(s * W, 3.8, 0)
				g.add_child(pil)
				var foot := MeshInstance3D.new()
				foot.mesh = _cyl(0.46, 0.46, 0.5, 12)
				foot.material_override = black
				foot.position = Vector3(s * W, 0.25, 0)
				g.add_child(foot)
			var nuki := MeshInstance3D.new()
			nuki.mesh = _box(W * 2.0 + 1.2, 0.36, 0.3)
			nuki.material_override = red
			nuki.position.y = 6.3
			g.add_child(nuki)
			var kasagi := MeshInstance3D.new()
			kasagi.mesh = _box(W * 2.0 + 3.0, 0.5, 0.6)
			kasagi.material_override = red
			kasagi.position.y = 7.75
			g.add_child(kasagi)
			var cap := MeshInstance3D.new()
			cap.mesh = _box(W * 2.0 + 3.6, 0.26, 0.8)
			cap.material_override = black
			cap.position.y = 8.1
			g.add_child(cap)
			i += 95
		else:
			i += 5
	# pagoda on the far shore
	var pg := Node3D.new()
	pg.position = _far_spot(24.0)
	add_child(pg)
	var wall := _mat("f2e8d8", 0.8)
	for k in 5:
		var w := 7.0 - k * 1.1
		var y := k * 3.2
		var body := MeshInstance3D.new()
		body.mesh = _box(w, 2.4, w)
		body.material_override = wall if k % 2 == 0 else red
		body.position.y = y + 1.2
		pg.add_child(body)
		var roof := MeshInstance3D.new()
		roof.mesh = _cyl(w * 0.35, w * 0.95, 0.9, 4)
		roof.material_override = black
		roof.position.y = y + 2.75
		roof.rotation.y = PI / 4
		pg.add_child(roof)
	var spire := MeshInstance3D.new()
	spire.mesh = _cyl(0.05, 0.25, 4.0, 8)
	spire.material_override = _mat("c8a040", 0.3, 0.0, 0.8)
	spire.position.y = 5 * 3.2 + 1.8
	pg.add_child(spire)

func _ship(p: Vector3, yaw: float, sc: float) -> void:
	var n := Node3D.new()
	n.position = p
	n.rotation.y = yaw
	n.scale = Vector3.ONE * sc
	add_child(n)
	var hull_m := _mat("6b3f1f", 0.7)
	var hull := MeshInstance3D.new()
	hull.mesh = KartModel.loft([[-6.0, 2.0, -1.5, 2.2], [-3.0, 2.6, -2.0, 1.8], [2.0, 2.4, -2.0, 1.8], [5.0, 1.4, -1.2, 2.0], [7.0, 0.2, 0.4, 2.4]], 16, 2.2)
	hull.material_override = hull_m
	n.add_child(hull)
	var deck := MeshInstance3D.new()
	deck.mesh = _box(4.2, 0.2, 10.0)
	deck.material_override = _mat("b08a5a", 0.8)
	deck.position = Vector3(0, 1.8, -0.5)
	n.add_child(deck)
	var sail_m := _mat("f4eee0", 0.9)
	sail_m.cull_mode = BaseMaterial3D.CULL_DISABLED
	for m in [[-2.5, 11.0], [2.0, 13.0]]:
		var mast := MeshInstance3D.new()
		mast.mesh = _cyl(0.18, 0.25, m[1], 8)
		mast.material_override = _mat("5a3a1a", 0.8)
		mast.position = Vector3(0, 1.8 + m[1] * 0.5, m[0])
		n.add_child(mast)
		var sail := MeshInstance3D.new()
		var q := QuadMesh.new()
		q.size = Vector2(5.0, m[1] * 0.55)
		sail.mesh = q
		sail.material_override = sail_m
		sail.position = Vector3(0, 1.8 + m[1] * 0.55, m[0] + 0.3)
		sail.rotation.y = PI / 2
		n.add_child(sail)
	var flag := MeshInstance3D.new()
	flag.mesh = _box(0.05, 0.9, 1.6)
	flag.material_override = _mat("1a1a1a", 0.6)
	flag.position = Vector3(0, 15.2, 2.9)
	n.add_child(flag)

func _port() -> void:
	# ships anchored offshore, a lighthouse and wooden piers
	for k in 5:
		var a := k / 5.0 * TAU + rng.randf() * 0.4
		var r := radius + rng.randf_range(4.0, 30.0)
		_ship(center + Vector3(cos(a) * r, -1.9, sin(a) * r), rng.randf() * TAU, rng.randf_range(1.2, 1.8))
	var best := Vector3.ZERO
	var bd := -1.0
	for k in 40:
		var a := rng.randf() * TAU
		var r := radius - 18.0
		var p := center + Vector3(cos(a) * r, 0, sin(a) * r)
		if off_track(p.x, p.z, half + 20.0):
			var dmin := 1e9
			for i in range(0, N, 6):
				dmin = min(dmin, Vector2(p.x - px[i], p.z - pz[i]).length())
			if dmin > bd:
				bd = dmin
				best = p
	var lh := Node3D.new()
	lh.position = Vector3(best.x, terrain_h(best.x, best.z) - 0.2, best.z)
	add_child(lh)
	for k in 6:
		var ring := MeshInstance3D.new()
		ring.mesh = _cyl(2.2 - k * 0.18, 2.4 - k * 0.18, 3.0, 20)
		ring.material_override = _mat("e8392b" if k % 2 == 0 else "f4f4f4", 0.6)
		ring.position.y = 1.5 + k * 3.0
		lh.add_child(ring)
	var lamp := MeshInstance3D.new()
	lamp.mesh = _sph(1.3, 16, 10)
	lamp.material_override = _mat("fff2b0", 0.3, 6.0)
	lamp.position.y = 19.6
	lh.add_child(lamp)
	var roof := MeshInstance3D.new()
	roof.mesh = _cone(1.8, 1.8, 16)
	roof.material_override = _mat("2a2a2a", 0.5)
	roof.position.y = 21.6
	lh.add_child(roof)
