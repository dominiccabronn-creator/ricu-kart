class_name KartModel
extends Node3D
## Procedural kart + animal driver with effects (flames, sparks, smoke, shield).

var body: Node3D
var front_wheels: Array[Node3D] = []
var all_wheels: Array[Node3D] = []
var flames: Array[MeshInstance3D] = []
var head: Node3D
var shield: MeshInstance3D
var sparks: Array[CPUParticles3D] = []
var smoke: CPUParticles3D
var fire: CPUParticles3D
var spark_mat: StandardMaterial3D
var paint: StandardMaterial3D
var ghost := false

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

static func m(c: Color, rough := 0.5, metal := 0.0, clear := false) -> StandardMaterial3D:
	var mt := StandardMaterial3D.new()
	mt.albedo_color = c
	mt.roughness = rough
	mt.metallic = metal
	if clear:
		mt.clearcoat_enabled = true
		mt.clearcoat = 1.0
		mt.clearcoat_roughness = 0.08
	return mt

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
	paint = m(kc, 0.25, 0.35, true)
	var dark := m(Color(0.12, 0.12, 0.14), 0.55, 0.2)
	var chrome := m(Color(0.85, 0.87, 0.9), 0.15, 1.0)
	var rubber := m(Color(0.07, 0.07, 0.08), 0.9)
	var gold := m(Color(1.0, 0.78, 0.25), 0.25, 1.0)
	var seat := m(Color(0.18, 0.16, 0.16), 0.6)
	if ghost:
		for mt in [paint, dark, chrome, rubber, gold, seat]:
			mt.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mt.albedo_color = Color(0.5, 0.9, 1.0, 0.35)
			mt.emission_enabled = true
			mt.emission = Color(0.2, 0.6, 1.0)
	# chassis
	part(box(1.3, 0.12, 2.15), dark, Vector3(0, 0.3, 0))
	for s in [-1.0, 1.0]:
		part(cap(0.23, 1.7), paint, Vector3(s * 0.56, 0.47, -0.05), Vector3(PI / 2, 0, 0))
	part(sph(0.5, 18, 10), paint, Vector3(0, 0.46, 0.92), Vector3.ZERO, Vector3(0.95, 0.42, 1.3))
	part(box(1.65, 0.07, 0.34), paint, Vector3(0, 0.3, 1.42))
	for s in [-1.0, 1.0]:
		part(box(0.07, 0.26, 0.4), dark, Vector3(s * 0.82, 0.38, 1.42))
	part(cyl(0.08, 0.08, 1.45, 10), chrome, Vector3(0, 0.3, 1.62), Vector3(0, 0, PI / 2))
	var num := Label3D.new()
	num.text = str(number)
	num.font = Game.title_font
	num.font_size = 64
	num.outline_size = 12
	num.pixel_size = 0.006
	num.position = Vector3(0, 0.67, 1.05)
	num.rotation = Vector3(-1.05, 0, 0)
	num.modulate = Color.WHITE
	num.outline_modulate = Color(0.1, 0.1, 0.1)
	if not ghost:
		body.add_child(num)
	# seat, steering, engine
	part(box(0.72, 0.55, 0.3), seat, Vector3(0, 0.68, -0.5), Vector3(-0.25, 0, 0))
	part(box(0.72, 0.12, 0.5), seat, Vector3(0, 0.45, -0.32))
	var sw := TorusMesh.new()
	sw.inner_radius = 0.12
	sw.outer_radius = 0.17
	part(sw, dark, Vector3(0, 0.88, 0.32), Vector3(-0.9, 0, 0))
	part(cyl(0.025, 0.025, 0.4, 6), dark, Vector3(0, 0.72, 0.45), Vector3(-0.9, 0, 0))
	part(box(0.78, 0.45, 0.55), chrome, Vector3(0, 0.62, -0.98))
	part(cyl(0.16, 0.2, 0.25, 12), dark, Vector3(0, 0.95, -0.95))
	for s in [-1.0, 1.0]:
		part(cyl(0.07, 0.09, 0.6, 10), chrome, Vector3(s * 0.26, 0.68, -1.35), Vector3(PI / 2, 0, 0))
		var fl := part(cyl(0.001, 0.13, 0.7, 10), emissive(Color(1.0, 0.55, 0.1), 5.0), Vector3(s * 0.26, 0.68, -1.85), Vector3(-PI / 2, 0, 0), Vector3.ONE, null, false)
		fl.visible = false
		flames.append(fl)
	# spoiler
	part(box(1.6, 0.07, 0.42), paint, Vector3(0, 1.2, -1.18), Vector3(0.12, 0, 0))
	for s in [-1.0, 1.0]:
		part(box(0.06, 0.38, 0.5), dark, Vector3(s * 0.8, 1.1, -1.18))
		part(box(0.07, 0.4, 0.07), dark, Vector3(s * 0.35, 0.98, -1.1))
	part(cyl(0.07, 0.07, 1.35, 10), chrome, Vector3(0, 0.32, -1.3), Vector3(0, 0, PI / 2))
	# wheels
	for w in [[-1.0, 0.82, true], [1.0, 0.82, true], [-1.0, -0.8, false], [1.0, -0.8, false]]:
		var piv := Node3D.new()
		var front: bool = w[2]
		var r := 0.33 if front else 0.39
		piv.position = Vector3(w[0] * (0.8 if front else 0.83), r, w[1])
		body.add_child(piv)
		var spin := Node3D.new()
		piv.add_child(spin)
		part(cyl(r, r, 0.3 if front else 0.38, 20), rubber, Vector3.ZERO, Vector3(0, 0, PI / 2), Vector3.ONE, spin)
		part(cyl(r * 0.6, r * 0.6, 0.32 if front else 0.4, 12), gold, Vector3.ZERO, Vector3(0, 0, PI / 2), Vector3.ONE, spin)
		for k in 3:
			part(box(0.33 if front else 0.41, 0.05, r * 1.2), dark, Vector3.ZERO, Vector3(k * PI / 3, 0, 0), Vector3.ONE, spin, false)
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
	d.position = Vector3(0, 0.6, -0.3)
	body.add_child(d)
	var suit := m(Color.html(ch["kart"]).darkened(0.15), 0.6)
	var hm := m(Color.html(ch["head"]), 0.65)
	var white := m(Color(0.98, 0.98, 0.98), 0.15)
	var black := m(Color(0.03, 0.03, 0.03), 0.1)
	if ghost:
		for mt in [suit, hm, white, black]:
			mt.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mt.albedo_color = Color(0.5, 0.9, 1.0, 0.35)
	part(cap(0.3, 0.85), suit, Vector3(0, 0.3, 0), Vector3(0.15, 0, 0), Vector3.ONE, d)
	for s in [-1.0, 1.0]:
		part(cap(0.09, 0.6), suit, Vector3(s * 0.25, 0.32, 0.32), Vector3(1.2, 0, s * -0.3), Vector3.ONE, d)
		part(sph(0.09), hm, Vector3(s * 0.15, 0.25, 0.6), Vector3.ZERO, Vector3.ONE, d)
	head = Node3D.new()
	head.position = Vector3(0, 0.92, 0.05)
	d.add_child(head)
	part(sph(0.34, 20, 12), hm, Vector3.ZERO, Vector3.ZERO, Vector3(1, 0.95, 1), head)
	var ears: String = ch["ears"]
	if ch.has("mask"):
		for s in [-1.0, 1.0]:
			part(sph(0.17), m(Color.html(ch["mask"]), 0.6), Vector3(s * 0.13, 0.05, 0.21), Vector3.ZERO, Vector3(1.1, 0.62, 0.6), head)
	if ears == "frog":
		for s in [-1.0, 1.0]:
			part(sph(0.13), hm, Vector3(s * 0.16, 0.25, 0.12), Vector3.ZERO, Vector3.ONE, head)
			part(sph(0.08), white, Vector3(s * 0.16, 0.29, 0.21), Vector3.ZERO, Vector3.ONE, head)
			part(sph(0.04), black, Vector3(s * 0.16, 0.3, 0.28), Vector3.ZERO, Vector3.ONE, head)
		part(sph(0.22), m(Color.html(ch["snout"]), 0.6), Vector3(0, -0.12, 0.17), Vector3.ZERO, Vector3(1.3, 0.5, 0.9), head)
		var mouth := part(box(0.3, 0.02, 0.02), black, Vector3(0, -0.12, 0.36), Vector3.ZERO, Vector3.ONE, head)
		mouth.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	else:
		for s in [-1.0, 1.0]:
			part(sph(0.075), white, Vector3(s * 0.11, 0.07, 0.28), Vector3.ZERO, Vector3(1, 1.15, 1), head)
			part(sph(0.04), black, Vector3(s * 0.11, 0.07, 0.345), Vector3.ZERO, Vector3.ONE, head)
			part(sph(0.012), emissive(Color.WHITE, 2.0), Vector3(s * 0.1 + 0.015, 0.09, 0.38), Vector3.ZERO, Vector3.ONE, head, false)
		if ch.has("beak"):
			part(sph(0.25), m(Color.html(ch["snout"]), 0.6), Vector3(0, -0.06, 0.12), Vector3.ZERO, Vector3(1, 1, 0.8), head)
			part(cyl(0.001, 0.08, 0.24, 8), m(Color.html(ch["beak"]), 0.4), Vector3(0, -0.04, 0.4), Vector3(PI / 2, 0, 0), Vector3.ONE, head)
		else:
			part(sph(0.14), m(Color.html(ch["snout"]), 0.6), Vector3(0, -0.08, 0.26), Vector3.ZERO, Vector3(1.1, 0.8, 1), head)
			part(sph(0.05), black, Vector3(0, -0.04, 0.38), Vector3.ZERO, Vector3.ONE, head)
		if ears == "pointy":
			for s in [-1.0, 1.0]:
				part(cyl(0.001, 0.12, 0.26, 10), hm, Vector3(s * 0.2, 0.3, -0.02), Vector3(0, 0, -s * 0.35), Vector3.ONE, head)
				if ch.has("ear_in"):
					part(cyl(0.001, 0.06, 0.14, 8), m(Color.html(ch["ear_in"]), 0.6), Vector3(s * 0.2, 0.3, 0.04), Vector3(0, 0, -s * 0.35), Vector3.ONE, head, false)
		elif ears == "round":
			for s in [-1.0, 1.0]:
				part(sph(0.11), hm, Vector3(s * 0.23, 0.25, 0), Vector3.ZERO, Vector3(1, 1, 0.6), head)
	if ch["name"] == "Ricu":
		# striped tail peeking out behind the seat
		for k in 4:
			part(sph(0.12 - k * 0.012), m(Color.html("30323b") if k % 2 else Color.html("8d8f9c"), 0.65), Vector3(0.25, 0.25 + k * 0.08, -0.35 - k * 0.1), Vector3.ZERO, Vector3.ONE, d)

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
	qm.size = Vector2(0.9, 0.9)
	var sm := StandardMaterial3D.new()
	sm.albedo_texture = load("res://assets/sprites/smoke.png")
	sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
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
	grad.set_color(0, Color(1, 1, 1, 0.6))
	grad.set_color(1, Color(1, 1, 1, 0.0))
	smoke.color_ramp = grad
	smoke.local_coords = false
	body.add_child(smoke)
	fire = CPUParticles3D.new()
	fire.emitting = false
	fire.amount = 30
	fire.lifetime = 0.3
	var fm := SphereMesh.new()
	fm.radius = 0.1
	fm.height = 0.2
	fm.radial_segments = 6
	fm.rings = 3
	fm.material = emissive(Color(1, 0.5, 0.1), 5.0)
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
	fg.set_color(0, Color(1, 0.9, 0.4, 1))
	fg.set_color(1, Color(1, 0.2, 0.05, 0))
	fire.color_ramp = fg
	fire.local_coords = false
	body.add_child(fire)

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
