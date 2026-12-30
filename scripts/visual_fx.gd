class_name VisualFx
## Modular visual helpers: quality tier budgets, pooled 3D particle bursts,
## grounded contact-shadow decals, biome-aware surface dust palettes, and screen post-FX shader.

const QUALITY_NAMES := [
	"GRAFICĂ: SCĂZUTĂ (RAPIDĂ)",
	"GRAFICĂ: MEDIE (ECHILIBRATĂ)",
	"GRAFICĂ: ÎNALTĂ (MAXIMĂ)",
	"GRAFICĂ: ULTRA (FORWARD+)",
]

## Drift spark & HUD tachometer tier palette:
## Tier 0 = Electric Cyan-Blue (charging), Tier 1 = Fiery Orange-Gold (ready), Tier 2 = Super Magenta-Purple / Gold (perfect)
const SPARK_TIER_0 := Color(0.22, 0.86, 1.0)
const SPARK_TIER_1 := Color(1.0, 0.58, 0.10)
const SPARK_TIER_2A := Color(0.96, 0.28, 1.0)
const SPARK_TIER_2B := Color(1.0, 0.88, 0.24)

## Combined peripheral speed-lines + subtle outer-edge optical focus vignette (CanvasItem post-FX)
const SCREEN_FX_SHADER := """
shader_type canvas_item;
uniform float amount = 0.0;
uniform float vignette = 0.12;
uniform vec4 tint : source_color = vec4(1.0, 0.96, 0.86, 1.0);
uniform sampler2D noise : repeat_enable, filter_linear;
void fragment() {
	vec2 p = UV - 0.5;
	float r_norm = length(p * vec2(1.12, 1.28));
	float vig = smoothstep(0.48, 0.92, r_norm) * vignette;
	p.x *= SCREEN_PIXEL_SIZE.y / SCREEN_PIXEL_SIZE.x;
	float a = atan(p.y, p.x) / 6.28318 + 0.5;
	float r = length(p);
	float n = texture(noise, vec2(a * 9.0, 0.37)).r;
	float lane = fract(a * 172.0 + n * 3.0);
	float streak = 1.0 - smoothstep(0.0, 0.17, abs(lane - 0.5));
	float run = texture(noise, vec2(a * 23.0, r * 1.4 - TIME * 3.4)).r;
	float lines = streak * smoothstep(0.54, 0.76, run) * smoothstep(0.34, 0.78, r) * amount * 0.58;
	vec3 vig_col = mix(vec3(0.02, 0.05, 0.11), tint.rgb * 0.22, clamp(amount * 0.65, 0.0, 0.6));
	float alpha = clamp(vig + lines, 0.0, 0.85);
	vec3 col = (alpha > 0.001) ? mix(vig_col, tint.rgb, clamp(lines / max(alpha, 0.001), 0.0, 1.0)) : tint.rgb;
	COLOR = vec4(col, alpha);
}
"""

static var _contact_mat: StandardMaterial3D
static var _burst_mesh: BoxMesh

static func particle_scale(q: int) -> float:
	var idx := clampi(q, 0, 3)
	if idx == 0:
		return 0.5
	if idx == 1:
		return 0.8
	if idx == 2:
		return 1.0
	return 1.2

static func vignette_strength(q: int) -> float:
	return 0.0 if q <= 0 else 0.13

static func spark_color(tier: int, time_ms: int) -> Color:
	if tier >= 2:
		return SPARK_TIER_2A if ((time_ms / 55) % 2 == 0) else SPARK_TIER_2B
	if tier == 1:
		return SPARK_TIER_1
	return SPARK_TIER_0

## Surface-aware kerb/off-line dust tint matched to each track biome
static func surface_dust_color(theme_name: String) -> Color:
	match theme_name:
		"meadow", "jungle":
			return Color(0.52, 0.78, 0.36, 0.52)
		"autumn":
			return Color(0.92, 0.52, 0.18, 0.55)
		"ice", "aurora":
			return Color(0.88, 0.96, 1.0, 0.58)
		"desert", "ruins":
			return Color(0.90, 0.64, 0.40, 0.56)
		"volcano":
			return Color(0.46, 0.38, 0.34, 0.54)
		"beach", "sunset", "port":
			return Color(0.96, 0.86, 0.62, 0.54)
		"swamp":
			return Color(0.56, 0.68, 0.38, 0.52)
		"candy":
			return Color(1.0, 0.76, 0.88, 0.54)
		"cave", "castle":
			return Color(0.62, 0.58, 0.72, 0.48)
		_:
			return Color(0.86, 0.88, 0.92, 0.44)

## Subtle biome tint mixed into tyre slide smoke
static func surface_smoke_color(theme_name: String) -> Color:
	match theme_name:
		"ice", "aurora":
			return Color(0.88, 0.95, 1.0, 0.48)
		"desert":
			return Color(0.96, 0.84, 0.68, 0.48)
		"volcano":
			return Color(0.78, 0.72, 0.70, 0.48)
		"beach", "sunset":
			return Color(0.98, 0.93, 0.82, 0.46)
		_:
			return Color(0.95, 0.96, 0.99, 0.46)

## Shared unshaded radial contact-shadow material (grounds props/pickups even when sun shadows are off)
static func contact_shadow_mat() -> StandardMaterial3D:
	if _contact_mat == null:
		var g := Gradient.new()
		g.set_color(0, Color(0.0, 0.0, 0.02, 0.58))
		g.set_color(1, Color(0.0, 0.0, 0.02, 0.0))
		g.add_point(0.52, Color(0.0, 0.0, 0.02, 0.30))
		var gt := GradientTexture2D.new()
		gt.gradient = g
		gt.fill = GradientTexture2D.FILL_RADIAL
		gt.fill_from = Vector2(0.5, 0.5)
		gt.fill_to = Vector2(1.0, 0.5)
		gt.width = 64
		gt.height = 64
		_contact_mat = StandardMaterial3D.new()
		_contact_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_contact_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_contact_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		_contact_mat.albedo_texture = gt
		_contact_mat.render_priority = 2
	return _contact_mat

## Creates a single grounded contact-shadow quad for dynamic props (mines, hazards)
static func make_contact_disc(w: float, d: float) -> MeshInstance3D:
	var pm := PlaneMesh.new()
	pm.size = Vector2(w, d)
	var mi := MeshInstance3D.new()
	mi.mesh = pm
	mi.material_override = contact_shadow_mat()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi

## Creates a single-draw-call MultiMeshInstance3D of grounded contact shadows for floating pickups
static func make_contact_multimesh(count: int, size := 1.55) -> MultiMeshInstance3D:
	var pm := PlaneMesh.new()
	pm.size = Vector2(size, size)
	pm.material = contact_shadow_mat()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = pm
	mm.instance_count = count
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mmi

## Pre-allocates a fixed ring buffer of reusable CPUParticles3D burst emitters (zero mid-race node churn)
static func create_burst_pool(parent: Node3D, pool_size := 14) -> Array[CPUParticles3D]:
	if _burst_mesh == null:
		_burst_mesh = BoxMesh.new()
		_burst_mesh.size = Vector3(0.14, 0.14, 0.14)
		var mt := StandardMaterial3D.new()
		mt.vertex_color_use_as_albedo = true
		mt.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_burst_mesh.material = mt
	var pool: Array[CPUParticles3D] = []
	for _i in pool_size:
		var cp := CPUParticles3D.new()
		cp.one_shot = true
		cp.emitting = false
		cp.amount = 14
		cp.lifetime = 0.85
		cp.explosiveness = 1.0
		cp.mesh = _burst_mesh
		cp.direction = Vector3.UP
		cp.spread = 80.0
		cp.gravity = Vector3(0, -22, 0)
		cp.angular_velocity_min = -380.0
		cp.angular_velocity_max = 380.0
		var gr := Gradient.new()
		cp.color_initial_ramp = gr
		parent.add_child(cp)
		pool.append(cp)
	return pool

## Fires the next pooled burst emitter in O(1), capping particle count by quality tier
static func emit_burst(pool: Array[CPUParticles3D], cursor: int, pos: Vector3, cols: Array, count: int, spd: float, q: int) -> int:
	if pool.is_empty():
		return 0
	var idx := posmod(cursor, pool.size())
	var cp: CPUParticles3D = pool[idx]
	var scaled_n := clampi(int(round(float(count) * particle_scale(q))), 3, 36)
	if cp.amount != scaled_n:
		cp.amount = scaled_n
	cp.initial_velocity_min = spd * 0.42
	cp.initial_velocity_max = spd
	var gr: Gradient = cp.color_initial_ramp
	if gr == null:
		gr = Gradient.new()
		cp.color_initial_ramp = gr
	gr.colors = PackedColorArray(cols)
	var offs := PackedFloat32Array()
	var csz := cols.size()
	for i in csz:
		offs.append(float(i) / maxf(1.0, float(csz - 1)))
	gr.offsets = offs
	cp.position = pos
	cp.restart()
	return (idx + 1) % pool.size()
