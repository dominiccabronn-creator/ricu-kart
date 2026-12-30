class_name Race
extends Node3D
## One race: track, karts, AI, pickups, weapons, laps, ranking, camera, ghost.

signal finished(result: Dictionary)
signal pause_requested

const ITEMS := ["racheta", "bomba", "tnt", "turbo", "scut", "spirit", "ceas", "sfera", "potiune"]
const IW := [[1, 2, 3, 1, 3, 0, 0, 0, 3], [3, 3, 2, 2, 1, 0, 1, 1, 2], [4, 2, 0, 3, 1, 1, 1, 2, 0]]
const ITEM_NAMES := {"racheta": "RACHETĂ", "bomba": "BOMBĂ", "tnt": "LADĂ TNT", "turbo": "TURBO", "scut": "SCUT", "spirit": "SPIRITUL FRUNZEI", "ceas": "CEASUL", "sfera": "SFERA", "potiune": "POȚIUNE"}

const FRUIT_SHADER := """
shader_type spatial;
varying float ly;
void vertex() { ly = VERTEX.y; }
void fragment() {
	float t = clamp((ly + 0.36) / 0.72, 0.0, 1.0);
	vec3 bot = vec3(0.88, 0.12, 0.08);
	vec3 mid = vec3(1.0, 0.46, 0.06);
	vec3 top = vec3(1.0, 0.86, 0.14);
	vec3 c = t < 0.5 ? mix(bot, mid, t * 2.0) : mix(mid, top, (t - 0.5) * 2.0);
	ALBEDO = c;
	ROUGHNESS = 0.24;
	CLEARCOAT = 0.8;
	CLEARCOAT_ROUGHNESS = 0.08;
	RIM = 0.45;
	RIM_TINT = 0.4;
	EMISSION = c * 0.22;
}
"""

var mode := "race"
var track_index := 0
var track: Track
var karts: Array = []
var ranked: Array = []
var player: Kart
var state := "count"
var race_t := 0.0
var count_t := 3.8
var laps := 3
var diff := 1
var cam: Camera3D
var cam_yaw := 0.0
var cam_pos := Vector3.ZERO
var cam_y := 0.0
var cam_roll := 0.0
var shake := 0.0
var hud: Hud
var touch: TouchControls
var boxes := []
var pads := []
var fruits := []
var fruit_mm: MultiMesh
var proj := []
var mines := []
var fx := []
var fin_t := 0.0
var wrong_t := 0.0
var ghost_rec := PackedFloat32Array()
var ghost_play := PackedFloat32Array()
var ghost_kart: Kart
var rec_t := 0.0
var t := 0.0
var box_mat: StandardMaterial3D
var lap_times := []
var started := false
var autopilot := false
var ramps := []
var hazards := []
var podium_t := 0.0
var podium_c := Vector3.ZERO
var podium_f := Vector3.FORWARD
var emitted := false
# tyre marks left on the road by sliding karts (ring buffer of flat quads)
const SKID_N := 900
var skid_mm: MultiMesh
var skid_mat: ShaderMaterial
var skid_i := 0
var kerb_buzz := 0.0
var rev_charge := 0.0
# visual-only helpers (VisualFx): pooled particle bursts, grounded pickup shadows, camera apex framing
var burst_pool: Array[CPUParticles3D] = []
var burst_i := 0
var pickup_shadow_mm: MultiMesh
var cam_lat := 0.0
# test hook: fixed camera [track fraction, lateral offset, height, look-ahead fraction]
var test_view := []

func setup(m: String, ti: int, char_index: int, difficulty: int, nlaps := 3, grid_order := []) -> void:
	mode = m
	track_index = ti
	diff = difficulty
	laps = nlaps
	track = Track.new()
	add_child(track)
	track.build(TrackData.TRACKS[ti])
	_pickups()
	_hazards()
	_skid_setup()
	burst_pool = VisualFx.create_burst_pool(self, 14)
	var order := []
	if mode == "trial":
		order = [char_index]
	elif grid_order.size() >= 2:
		order = grid_order
	else:
		# eight racers: the player plus seven random rivals, player starting sixth
		var others := []
		for i in Game.CHARS.size():
			if i != char_index:
				others.append(i)
		others.shuffle()
		order = others.slice(0, 7)
		order.insert(5, char_index)
	for g in order.size():
		var k := Kart.new()
		k.race = self
		var ci: int = order[g]
		k.setup(Game.CHARS[ci], ci, g + 1)
		k.is_player = ci == char_index
		k.skill = 1.0 if k.is_player else Game.AI_SKILL[diff] * (1.0 - g * 0.004)
		var row := g / 2
		var lateral := (3.4 if g % 2 == 0 else -3.4) if mode != "trial" else 0.0
		k.place(track, posmod(track.N - 8 - row * 7, track.N), lateral)
		k.off_t = randf_range(1.0, 3.0)
		add_child(k)
		karts.append(k)
		k.model.apply_track_theme(String(track.def["theme"]), int(Game.setting("quality")))
		var night: bool = float(track.theme.get("stars", 0.0)) > 0.0 or track.def["theme"] == "cave"
		if night:
			k.model.add_beams()
		if k.is_player:
			player = k
			if night:
				k.model.add_headlights()
	ranked = karts.duplicate()
	_rank()
	if mode == "trial":
		var gd = Game.data["ghost"].get(str(ti))
		if gd is Array and gd.size() > 8:
			ghost_play = PackedFloat32Array(gd)
			ghost_kart = Kart.new()
			ghost_kart.race = self
			ghost_kart.setup(Game.CHARS[int(Game.data["ghost"].get(str(ti) + "_c", 0))], 0, 0, true)
			ghost_kart.is_ghost = true
			add_child(ghost_kart)
	cam = Camera3D.new()
	cam.fov = 70.0
	cam.far = 1400.0
	add_child(cam)
	cam.make_current()
	cam_yaw = player.h
	cam_y = player.py
	_snap_cam()
	hud = Hud.new()
	hud.race = self
	add_child(hud)
	touch = TouchControls.new()
	hud.add_child(touch)
	hud.build()
	_weather()
	Sfx.play_music(TrackData.TRACKS[ti]["music"])
	started = true

# ---------------------------------------------------------------- pickups
func _pickups() -> void:
	box_mat = StandardMaterial3D.new()
	box_mat.albedo_texture = load("res://assets/tex/brown_planks_03_diff.jpg")
	box_mat.albedo_color = Color(1.32, 0.9, 0.46)
	box_mat.normal_enabled = true
	box_mat.normal_texture = load("res://assets/tex/brown_planks_03_nor.jpg")
	box_mat.uv1_scale = Vector3(1.4, 1.4, 1.4)
	box_mat.emission_enabled = true
	box_mat.emission = Color(1.0, 0.55, 0.1)
	box_mat.emission_energy_multiplier = 0.22
	box_mat.roughness = 0.72
	var frame_mat := KartModel.m(Color(0.42, 0.25, 0.12), 0.8, 0.0)
	var stud_mat := KartModel.m(Color(0.95, 0.76, 0.25), 0.25, 0.85)
	var box_mesh := KartModel.box(1.3, 1.3, 1.3)
	var edge_x := KartModel.box(1.4, 0.16, 0.16)
	var edge_z := KartModel.box(0.16, 0.16, 1.4)
	var edge_y := KartModel.box(0.16, 1.4, 0.16)
	var stud_mesh := KartModel.box(0.22, 0.22, 0.22)
	var crate_parts := [[box_mesh, Transform3D.IDENTITY, 0]]
	for e in 4:
		var sy := 0.65 if e < 2 else -0.65
		var sz := 0.65 if e % 2 == 0 else -0.65
		crate_parts.append([edge_x, Transform3D(Basis.IDENTITY, Vector3(0, sy, sz)), 1])
		crate_parts.append([edge_z, Transform3D(Basis.IDENTITY, Vector3(sz, sy, 0)), 1])
	for sx in [-0.65, 0.65]:
		for sz2 in [-0.65, 0.65]:
			crate_parts.append([edge_y, Transform3D(Basis.IDENTITY, Vector3(sx, 0, sz2)), 1])
			for sy2 in [-0.65, 0.65]:
				crate_parts.append([stud_mesh, Transform3D(Basis.IDENTITY, Vector3(sx, sy2, sz2)), 2])
	var halo_tor := TorusMesh.new()
	halo_tor.inner_radius = 0.94
	halo_tor.outer_radius = 1.03
	halo_tor.rings = 24
	halo_tor.ring_segments = 6
	var halo_e := 0.7 if RenderingServer.get_current_rendering_method() == "gl_compatibility" else 1.45
	var halo_mat := KartModel.emissive(Color(1.0, 0.82, 0.25), halo_e)
	crate_parts.append([halo_tor, Transform3D(Basis.from_euler(Vector3(0.32, 0.0, 0.32)), Vector3.ZERO), 3])
	var crate_mesh := track.merge(crate_parts, [box_mat, frame_mat, stud_mat, halo_mat])
	var font = Game.title_font
	var w: float = TrackData.TRACKS[track_index]["width"]
	for f in TrackData.TRACKS[track_index]["boxes"]:
		var i := track.idx_at(f)
		for l in [-0.33, -0.11, 0.11, 0.33]:
			var p := track.pos_at(i, l * w, 1.2)
			var n := Node3D.new()
			n.position = p
			add_child(n)
			var mi := MeshInstance3D.new()
			mi.mesh = crate_mesh
			n.add_child(mi)
			for face in 4:
				var q := Label3D.new()
				q.text = "?"
				q.font = font
				q.font_size = 124
				q.outline_size = 24
				q.pixel_size = 0.0075
				q.double_sided = false
				q.modulate = Color(1.75, 1.4, 0.35)
				q.outline_modulate = Color(0.35, 0.14, 0.0)
				q.rotation.y = face * PI * 0.5
				q.position = Vector3(sin(face * PI * 0.5), 0, cos(face * PI * 0.5)) * 0.67
				n.add_child(q)
			boxes.append({"n": n, "x": p.x, "y": p.y, "z": p.z, "t": 0.0, "gy": track.pos_at(i, l * w, 0.058).y})
	var pm := track.pad_material()
	pm.render_priority = 2
	for pd in TrackData.TRACKS[track_index]["pads"]:
		var i := track.idx_at(pd[0])
		var mi := MeshInstance3D.new()
		var plane := PlaneMesh.new()
		plane.size = Vector2(3.8, 7.0)
		mi.mesh = plane
		mi.material_override = pm
		mi.position = track.pos_at(i, pd[1], 0.064)
		mi.rotation = Vector3(-atan(track.slope(i)), track.heading_at(i) + PI, 0)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		pads.append({"i": i, "lat": pd[1]})
	for fg in TrackData.TRACKS[track_index]["fruit"]:
		for k in 6:
			var i := track.idx_at(fg[0] + k * 0.006)
			var l: float = lerp(float(fg[1]), float(fg[2]), k / 5.0)
			var p := track.pos_at(i, l, 0.95)
			fruits.append({"x": p.x, "y": p.y, "z": p.z, "ox": p.x, "oz": p.z, "a": true, "t": 0.0, "ph": randf() * TAU, "gy": track.pos_at(i, l, 0.058).y})
	var fmesh := track.merge([
		[KartModel.sph(0.35, 14, 8), Transform3D(Basis.IDENTITY.scaled(Vector3(1.0, 1.12, 1.0)), Vector3.ZERO), 0],
		[KartModel.cyl(0.001, 0.11, 0.3, 6), Transform3D(Basis.from_euler(Vector3(0, 0, 0.42)), Vector3(0.05, 0.42, 0)), 1],
		[KartModel.cyl(0.001, 0.08, 0.22, 6), Transform3D(Basis.from_euler(Vector3(0.25, 0, -0.55)), Vector3(-0.07, 0.39, 0.03)), 1]],
		[_fruit_mat(), KartModel.m(Color(0.22, 0.78, 0.24), 0.45)])
	fruit_mm = MultiMesh.new()
	fruit_mm.transform_format = MultiMesh.TRANSFORM_3D
	fruit_mm.mesh = fmesh
	fruit_mm.instance_count = fruits.size()
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = fruit_mm
	add_child(mmi)
	# grounded soft contact shadows for every floating pickup (boxes first, then fruit) in one draw call
	var psh := VisualFx.make_contact_multimesh(boxes.size() + fruits.size(), 1.65)
	pickup_shadow_mm = psh.multimesh
	add_child(psh)

func _fruit_mat() -> Material:
	var sh := Shader.new()
	sh.code = FRUIT_SHADER
	var m := ShaderMaterial.new()
	m.shader = sh
	return m

# ---------------------------------------------------------------- loop
func _physics_process(dt: float) -> void:
	if not started:
		return
	dt = minf(dt, 0.05)
	t += dt
	if state == "count":
		var prev := ceili(count_t)
		count_t -= dt
		var rev_in: bool = touch.drift or touch.turbo or Input.is_action_pressed("drift") or Input.is_physical_key_pressed(KEY_C) or (not Game.setting("auto_gas") and (touch.gas or Input.is_action_pressed("gas")))
		if count_t < 2.8:
			rev_charge = clampf(rev_charge + (0.68 if rev_in else -0.85) * dt, 0.0, 1.0)
			if rev_charge > 0.15:
				player.on_kerb = rev_charge * 0.35
		var n := ceili(count_t)
		if n != prev and n >= 1 and n <= 3:
			hud.big(str(n))
			Sfx.play("beep")
		if count_t <= 0.0:
			player.on_kerb = 0.0
			state = "race"
			touch.calibrate()
			hud.big("START!")
			Sfx.play("go")
			var hn: int = int(Game.data.get("hint_n", 0))
			if hn < 4 and mode != "trial":
				Game.data["hint_n"] = hn + 1
				Game.save_data()
				hud.hint("ȚINE DRIFT ÎN VIRAJ ȘI APASĂ TURBO CÂND BARA SE UMPLE (ZONA MOV = PERFECT). ÎN AER APASĂ DRIFT PENTRU ACROBAȚIE!" if hn % 2 == 0 else "STAI ÎN SPATELE UNUI RIVAL PENTRU TURBO ASPIRAȚIE! FRUCTELE CRESC VITEZA ȘI LA 10 FAC ARMELE SUPER.")
			# turbo start: progressive rev sweet-spot gives SUPER START, holding drift gives START TURBO
			if rev_charge >= 0.65 and rev_charge <= 0.96:
				player.give_boost(1.2, 3)
				player.add_reserve(0.85)
				hud.pop("SUPER START!", Color(0.35, 0.9, 1.0))
				Game.vibrate(55)
			elif rev_charge >= 0.38 or rev_in:
				player.give_boost(0.9, 2)
				player.add_reserve(0.5)
				hud.pop("START TURBO!", Color.html("ffcf3a"))
				Game.vibrate(40)
			rev_charge = 0.0
	elif state == "podium":
		podium_t -= dt
		if podium_t <= 0.0 and not emitted:
			_emit_finish()
	elif state == "race" or state == "done":
		race_t += dt
		for k in karts:
			if not k.is_player:
				k.rb = 1.0 + clamp((player.prog - k.prog) / 500.0, -0.12, 0.07)
			var c: Dictionary = _player_ctl() if (k.is_player and not k.fin and not autopilot) else _ai_ctl(k, dt)
			k.step(dt, c, track)
			_skidmark(k, c, dt)
			if k.py < track.py[k.idx] - 5.0:
				_respawn(k)
			_pickup_checks(k, dt)
		_update_draft(dt)
		_collide()
		_update_hazards(dt)
		_update_weapons(dt)
		_rank()
		if fin_t > 0.0:
			fin_t -= dt
			if fin_t <= 0.0:
				if mode == "trial":
					_emit_finish()
				else:
					_start_podium()
		_ghost(dt)
		_wrong_way(dt)
	for b in boxes:
		if b["t"] > 0.0:
			b["t"] -= dt
			if b["t"] <= 0.0:
				b["n"].visible = true
				b["n"].scale = Vector3.ONE * 0.2
	for f in fruits:
		if not f["a"]:
			f["t"] -= dt
			if f["t"] <= 0.0:
				f["x"] = f["ox"]
				f["z"] = f["oz"]
				f["a"] = true

func _process(dt: float) -> void:
	if not started:
		return
	dt = minf(dt, 0.05)
	for k in karts:
		k.update_visual(dt, t, track)
	if ghost_kart:
		ghost_kart.update_visual(dt, t, track)
	var nb := boxes.size()
	for bi in nb:
		var b: Dictionary = boxes[bi]
		var n: Node3D = b["n"]
		n.rotation.y += dt * 1.4
		n.rotation.x = sin(t * 1.3 + b["x"]) * 0.2
		var bob: float = sin(t * 2.0 + b["z"])
		n.position.y = b["y"] + bob * 0.15
		if n.scale.x < 1.0:
			n.scale = n.scale.lerp(Vector3.ONE, 1.0 - exp(-6.5 * dt))
		if pickup_shadow_mm:
			var bs: float = n.scale.x * (0.92 - bob * 0.08) if n.visible else 0.0
			pickup_shadow_mm.set_instance_transform(bi, Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * bs), Vector3(b["x"], b["gy"], b["z"])))
	for i in fruits.size():
		var f: Dictionary = fruits[i]
		var sc := 1.0 if f["a"] else 0.0
		fruit_mm.set_instance_transform(i, Transform3D(Basis(Vector3.UP, t * 2.0 + f["ph"]).scaled(Vector3.ONE * sc), Vector3(f["x"], f["y"] + sin(t * 3.0 + f["ph"]) * 0.12, f["z"])))
		if pickup_shadow_mm:
			pickup_shadow_mm.set_instance_transform(nb + i, Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * (0.5 * sc)), Vector3(f["x"], f["gy"], f["z"])))
	_update_fx(dt)
	if state == "podium":
		_podium_cam(dt)
	elif not test_view.is_empty():
		var i := track.idx_at(test_view[0])
		cam.position = track.pos_at(i, test_view[1], test_view[2])
		cam.look_at(track.pos_at(track.idx_at(test_view[0] + test_view[3]), 0.0, 1.0), Vector3.UP)
		cam.fov = 70.0
	else:
		_camera(dt)
	var eng_spd := clampf(rev_charge * 0.88, 0.05, 0.95) if state == "count" else clampf(player.s / 40.0, 0.0, 1.2)
	Sfx.set_engine(state != "done" or not player.fin, eng_spd)
	Sfx.set_skid(player.dr != 0 and player.grounded)
	_drive_feedback(dt)
	if skid_mat:
		skid_mat.set_shader_parameter("now", t)
	hud.refresh(dt)

# ---------------------------------------------------------------- control
func _player_ctl() -> Dictionary:
	var st := touch.steer + Input.get_axis("left", "right")
	st = clamp(st, -1.0, 1.0)
	var auto_gas: bool = Game.setting("auto_gas")
	var c := {
		"steer": st,
		"gas": auto_gas or Input.is_action_pressed("gas") or touch.gas,
		"brake": touch.brake or Input.is_action_pressed("brake"),
		"drift": touch.drift or Input.is_action_pressed("drift"),
		"turbo": touch.turbo or Input.is_physical_key_pressed(KEY_C) or Input.is_physical_key_pressed(KEY_SHIFT),
		"item": touch.item_pressed or Input.is_action_just_pressed("item"),
	}
	touch.item_pressed = false
	return c

func _ai_ctl(k: Kart, dt: float) -> Dictionary:
	var c := {"steer": 0.0, "gas": true, "brake": false, "drift": false, "item": false}
	k.off_t -= dt
	if k.off_t <= 0.0:
		k.off_t = randf_range(2.0, 5.0)
		k.off = randf_range(-1.0, 1.0) * (track.half - 3.0)
	var look := 10 + int(k.s * 0.35)
	var ti := (k.idx + look) % track.N
	var tx := track.px[ti] + track.nx[ti] * k.off
	var tz := track.pz[ti] + track.nz[ti] * k.off
	var d := wrapf(atan2(tx - k.px, tz - k.pz) - k.h, -PI, PI)
	c["steer"] = clamp(-d * 2.8, -1.0, 1.0)
	var ahead := (k.idx + 28) % track.N
	var curv: float = abs(wrapf(track.heading_at(ahead) - track.heading_at(k.idx), -PI, PI))
	if curv > 1.1 and k.s > k.top_speed() * 0.8:
		c["gas"] = false
	# AI power slides with real turbo taps; harder AI times them better
	if diff >= 1 or k.is_player:
		var mid := (k.idx + 14) % track.N
		var curv2: float = abs(wrapf(track.heading_at(mid) - track.heading_at(k.idx), -PI, PI))
		if k.dr != 0:
			c["drift"] = curv2 > 0.18 or curv > 0.3
			if k.meter < 0.05:
				k.ai_tap = randf_range(Kart.WIN_LO + 0.04, 1.0) if diff == 1 else randf_range(Kart.WIN_PERF - 0.02, 1.0)
			c["turbo"] = k.meter >= k.ai_tap
		elif curv2 > 0.42 and abs(c["steer"]) > 0.3 and k.s > 15.0 and k.grounded and k.spin <= 0.0:
			c["drift"] = true
	if k.item != "" and k.roll <= 0.0:
		k.it_t -= dt
		if k.it_t <= 0.0:
			var tgt = ranked[k.rank - 2] if k.rank >= 2 else null
			var behind = ranked[k.rank] if k.rank < ranked.size() else null
			match k.item:
				"tnt":
					c["item"] = (behind != null and k.prog - behind.prog < 40) or k.it_t < -6.0
				"bomba":
					c["item"] = (tgt != null and tgt.prog - k.prog < 45 and abs(wrapf(atan2(tgt.px - k.px, tgt.pz - k.pz) - k.h, -PI, PI)) < 0.25) or k.it_t < -8.0
				_:
					c["item"] = true
	return c

func _pickup_checks(k: Kart, dt := 0.016) -> void:
	for r in ramps:
		var dr_: int = posmod(k.idx - r["i"] + track.N / 2, track.N) - track.N / 2
		if dr_ >= 0 and dr_ <= 3 and k.grounded and abs(k.lat - r["lat"]) < r["w"] * 0.5 + 0.3 and k.s > 4.0 and k.spin <= 0.0:
			k.vy = 13.5 if r["w"] >= 10.0 else 11.0
			k.grounded = false
			k.no_hang = 0.0
			k.give_boost(0.3, 1)
	for pd in pads:
		var di: int = posmod(k.idx - pd["i"] + track.N / 2, track.N) - track.N / 2
		if abs(di) < 4 and abs(k.lat - pd["lat"]) < 2.1 and k.pad_t <= 0.0 and k.grounded:
			k.give_boost(0.9, 2)
			k.add_reserve(0.4)
			k.pad_t = 0.8
			if k.is_player:
				Game.vibrate(25)
	for b in boxes:
		if b["t"] <= 0.0 and abs(k.px - b["x"]) < 1.7 and abs(k.pz - b["z"]) < 1.7 and abs(k.py + 0.6 - b["y"]) < 2.2:
			b["t"] = 3.0
			b["n"].visible = false
			_burst(Vector3(b["x"], b["y"], b["z"]), [Color(0.85, 0.52, 0.2), Color(1.0, 0.85, 0.25), Color(1.0, 0.55, 0.1)], 14, 5.5)
			if k.item == "" and k.roll <= 0.0:
				_rank()
				k.item = _pick(k.rank)
				k.roll = 1.1 if k.is_player else 0.3
				k.it_t = randf_range(1.0, 4.0)
				if k.is_player:
					Sfx.play("box")
					Game.vibrate(20)
	var mag_r := 3.9 if (k.shield > 0.0 or k.invuln > 0.0) else 2.45
	var pull := 1.0 - exp(-12.5 * dt)
	for f in fruits:
		if not f["a"] or absf(k.py + 0.9 - float(f["y"])) >= 2.2:
			continue
		var fdx := k.px - float(f["x"])
		var fdz := k.pz - float(f["z"])
		if absf(fdx) < mag_r and absf(fdz) < mag_r:
			var d2 := fdx * fdx + fdz * fdz
			if d2 < 2.4:
				f["a"] = false
				f["t"] = 8.0
				if k.fruit < 10:
					k.fruit += 1
					if k.fruit == 10 and k.is_player:
						hud.pop("10 FRUCTE: ARME SUPER!", Color.html("ff8a1f"))
						_burst(Vector3(k.px, k.py + 1.1, k.pz), [Color(1.0, 0.86, 0.2), Color(1.0, 0.48, 0.1)], 12, 5.0)
				if k.is_player:
					Sfx.play("fruit", -3.0, 1.0 + k.fruit * 0.03)
			elif d2 < mag_r * mag_r and k.s > 6.0:
				f["x"] = lerpf(float(f["x"]), k.px, pull)
				f["z"] = lerpf(float(f["z"]), k.pz, pull)

func _update_draft(dt: float) -> void:
	if karts.size() < 2:
		return
	for kv in karts:
		var k: Kart = kv
		if k.fin or k.spin > 0.0 or k.s < 16.0 or k.draft_cd > 0.0:
			k.draft_t = maxf(0.0, k.draft_t - dt * 1.5)
			continue
		var fx_: float = sin(k.h)
		var fz: float = cos(k.h)
		var in_wake := false
		for ov in karts:
			var o: Kart = ov
			if o == k or absf(k.py - o.py) > 2.4:
				continue
			var dx: float = o.px - k.px
			var dz: float = o.pz - k.pz
			var along: float = dx * fx_ + dz * fz
			if along > 2.2 and along < 17.0:
				var perp: float = absf(dx * fz - dz * fx_)
				if perp < 2.05 and cos(k.h - o.h) > 0.68:
					in_wake = true
					break
		if in_wake:
			k.draft_t += dt
			if k.draft_t >= 1.25:
				k.draft_t = 0.0
				k.draft_cd = 2.6
				k.give_boost(0.9, 2)
				k.add_reserve(0.5)
				kart_event(k, "draft")
		else:
			k.draft_t = maxf(0.0, k.draft_t - dt * 1.35)

func _respawn(k: Kart) -> void:
	var i := track.next_solid(k.idx)
	k.idx = i
	k.px = track.px[i]
	k.pz = track.pz[i]
	k.py = track.py[i] + 0.5
	k.h = track.heading_at(i)
	k.vdir = k.h
	k.s = 14.0
	k.vy = 0.0
	k.grounded = false
	k.dr = 0
	k.charge = 0.0
	k.no_hang = 1.5
	k.invuln = 1.5
	k.prog = k.lap * track.N + i
	if k.is_player:
		hud.toast("HOPA! ÎNAPOI PE PISTĂ")
		Sfx.play("drop")
		shake = 0.3
		_snap_cam()

func _hazards() -> void:
	for r in TrackData.TRACKS[track_index].get("ramps", []):
		ramps.append({"i": track.idx_at(r[0]), "lat": float(r[1]), "w": float(r[2])})
	for hz in TrackData.TRACKS[track_index].get("hazards", []):
		var i := track.idx_at(hz["f"])
		var base := track.pos_at(i, 0.0)
		var th := track.heading_at(i)
		var right := Vector3(cos(th), 0, -sin(th))
		var root := Node3D.new()
		root.position = base
		root.rotation.y = th
		add_child(root)
		var d := {"t": hz["t"], "root": root, "base": base, "right": right, "ph": randf() * TAU, "i": i}
		match hz["t"]:
			"pendulum":
				var H := 11.0
				var post_m := KartModel.m(Color(0.25, 0.27, 0.32), 0.4, 0.7)
				for s in [-1.0, 1.0]:
					var post := MeshInstance3D.new()
					post.mesh = KartModel.box(0.6, H, 0.6)
					post.material_override = post_m
					post.position = Vector3(s * (track.half + 1.9), H * 0.5, 0)
					root.add_child(post)
				var bar := MeshInstance3D.new()
				bar.mesh = KartModel.box((track.half + 1.9) * 2.0 + 0.6, 0.7, 0.7)
				bar.material_override = KartModel.m(Color(1.0, 0.75, 0.1), 0.4, 0.3)
				bar.position.y = H
				root.add_child(bar)
				var piv := Node3D.new()
				piv.position.y = H
				root.add_child(piv)
				var L := 8.0
				var arm := MeshInstance3D.new()
				arm.mesh = KartModel.cyl(0.09, 0.09, L, 8)
				arm.material_override = post_m
				arm.position.y = -L * 0.5
				piv.add_child(arm)
				var ball := MeshInstance3D.new()
				if hz.get("log", false):
					ball.mesh = KartModel.cyl(0.75, 0.75, 3.4, 14)
					ball.material_override = KartModel.m(Color(0.45, 0.3, 0.17), 0.85)
					ball.rotation.x = PI / 2
				else:
					ball.mesh = KartModel.sph(1.15, 20, 12)
					ball.material_override = KartModel.m(Color(0.15, 0.15, 0.17), 0.3, 0.9)
					for k2 in 8:
						var sp := MeshInstance3D.new()
						sp.mesh = KartModel.cyl(0.001, 0.22, 0.7, 8)
						sp.material_override = KartModel.m(Color(0.8, 0.8, 0.85), 0.2, 1.0)
						var dir := Vector3(cos(k2 * 0.8), sin(k2 * 2.3) * 0.6, sin(k2 * 0.8)).normalized()
						sp.position = dir * 1.15
						sp.look_at_from_position(dir * 1.15, dir * 3.0, Vector3.UP if abs(dir.y) < 0.9 else Vector3.RIGHT)
						sp.rotate_object_local(Vector3.RIGHT, -PI / 2)
						ball.add_child(sp)
				ball.position.y = -L
				piv.add_child(ball)
				d["piv"] = piv
				d["L"] = L
				d["H"] = H
			"geyser":
				var lat: float = hz.get("lat", 0.0)
				var p := track.pos_at(i, lat)
				d["p"] = p
				var hot: bool = track.def["theme"] in ["desert", "volcano"]
				var c := Color(1.0, 0.5, 0.15) if hot else Color(0.5, 0.9, 1.0)
				var vent := MeshInstance3D.new()
				var tor := TorusMesh.new()
				tor.inner_radius = 1.2
				tor.outer_radius = 1.7
				vent.mesh = tor
				vent.material_override = KartModel.m(Color(0.25, 0.22, 0.22), 0.8)
				vent.position = p + Vector3(0, 0.05, 0)
				add_child(vent)
				var glow := MeshInstance3D.new()
				var disc := CylinderMesh.new()
				disc.top_radius = 1.2
				disc.bottom_radius = 1.2
				disc.height = 0.05
				glow.mesh = disc
				glow.material_override = KartModel.emissive(c, 3.0)
				glow.position = p + Vector3(0, 0.06, 0)
				add_child(glow)
				var col := MeshInstance3D.new()
				col.mesh = KartModel.cyl(0.9, 1.3, 1.0, 16)
				var cm := KartModel.emissive(c, 2.5)
				cm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				cm.albedo_color = Color(c.r, c.g, c.b, 0.55)
				col.material_override = cm
				col.position = p
				col.visible = false
				add_child(col)
				var parts := CPUParticles3D.new()
				parts.amount = 40
				parts.lifetime = 1.2
				parts.emitting = false
				var q := QuadMesh.new()
				q.size = Vector2(1.6, 1.6)
				var sm := StandardMaterial3D.new()
				sm.albedo_texture = load("res://assets/sprites/smoke.png")
				sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				sm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
				sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
				sm.vertex_color_use_as_albedo = true
				q.material = sm
				parts.mesh = q
				parts.direction = Vector3.UP
				parts.spread = 12.0
				parts.initial_velocity_min = 8.0
				parts.initial_velocity_max = 13.0
				parts.gravity = Vector3(0, -3, 0)
				parts.scale_amount_min = 1.0
				parts.scale_amount_max = 2.5
				var gr := Gradient.new()
				gr.set_color(0, Color(c.r, c.g, c.b, 0.9).lightened(0.4))
				gr.set_color(1, Color(1, 1, 1, 0.0))
				parts.color_ramp = gr
				parts.position = p
				add_child(parts)
				d["col"] = col
				d["parts"] = parts
				d["glow"] = cm
			"roller":
				var m: MeshInstance3D = MeshInstance3D.new()
				if track.def["theme"] in ["desert", "ruins", "stadium"]:
					m.mesh = Nature.mesh("Rock_%d" % (1 + randi() % 5), Color.html({"desert": "d08050", "ruins": "d8c098", "stadium": "e8e0d0"}[track.def["theme"]]))
					m.scale = Vector3.ONE * 2.2
					d["r"] = 1.1
				elif track.def["theme"] == "candy":
					# a giant wrapped sweet rolling across the road
					var wrap_m := KartModel.m(Color.html("ff5a9a"), 0.2, 0.0, true)
					m.mesh = track.merge([[KartModel.sph(0.95, 20, 12), Transform3D.IDENTITY, 0],
						[KartModel.cyl(0.001, 0.75, 0.9, 12), Transform3D(Basis.from_euler(Vector3(-PI / 2, 0, 0)), Vector3(0, 0, 1.25)), 1],
						[KartModel.cyl(0.001, 0.75, 0.9, 12), Transform3D(Basis.from_euler(Vector3(PI / 2, 0, 0)), Vector3(0, 0, -1.25)), 1]],
						[wrap_m, KartModel.m(Color.html("ffe14a"), 0.3)])
					d["r"] = 0.95
				elif track.def["theme"] in ["aurora", "ice"]:
					# a big snowball
					m.mesh = KartModel.sph(1.1, 18, 12)
					m.material_override = KartModel.m(Color(0.95, 0.97, 1.0), 0.6)
					d["r"] = 1.1
				else:
					var parts2 := []
					var bm := track.merge([[KartModel.cyl(0.85, 0.85, 1.9, 16), Transform3D(Basis.from_euler(Vector3(PI / 2, 0, 0)), Vector3.ZERO), 0],
						[KartModel.cyl(0.9, 0.9, 0.12, 16), Transform3D(Basis.from_euler(Vector3(PI / 2, 0, 0)), Vector3(0, 0, 0.6)), 1],
						[KartModel.cyl(0.9, 0.9, 0.12, 16), Transform3D(Basis.from_euler(Vector3(PI / 2, 0, 0)), Vector3(0, 0, -0.6)), 1]],
						[KartModel.m(Color(0.55, 0.33, 0.15), 0.75), KartModel.m(Color(0.3, 0.3, 0.32), 0.35, 0.9)])
					m.mesh = bm
					d["r"] = 0.85
				root.add_child(m)
				d["m"] = m
				var r_sh := VisualFx.make_contact_disc(float(d["r"]) * 2.1, float(d["r"]) * 2.1)
				r_sh.position = Vector3(0, 0.05, 0)
				root.add_child(r_sh)
				d["sh"] = r_sh
		hazards.append(d)

func _update_hazards(dt: float) -> void:
	for d in hazards:
		var hit_pos := Vector3.ZERO
		var hit_r := 0.0
		match d["t"]:
			"pendulum":
				var a: float = sin(t * 1.6 + d["ph"]) * 1.05
				d["piv"].rotation.z = a
				hit_pos = d["base"] + d["right"] * (d["L"] * sin(a)) + Vector3(0, d["H"] - d["L"] * cos(a), 0)
				hit_r = 2.1
			"geyser":
				var cyc: float = fmod(t + d["ph"], 4.6)
				var erupt := cyc > 1.3 and cyc < 2.8
				var warn := cyc <= 1.3
				var col: MeshInstance3D = d["col"]
				col.visible = erupt or warn
				var hgt: float = (0.8 + sin(t * 20.0) * 0.15) if warn else 9.0 * minf(1.0, (cyc - 1.3) * 4.0)
				col.scale = Vector3(0.6 if warn else 1.0, hgt, 0.6 if warn else 1.0)
				col.position = d["p"] + Vector3(0, hgt * 0.5, 0)
				d["parts"].emitting = erupt
				d["glow"].emission_energy_multiplier = 2.5 + (sin(t * 12.0) * 1.5 if warn else 0.0)
				if erupt:
					hit_pos = d["p"] + Vector3(0, 1.0, 0)
					hit_r = 2.3
			"roller":
				var amp: float = track.half - 1.6
				var x: float = sin(t * 0.85 + d["ph"]) * amp
				var m: MeshInstance3D = d["m"]
				m.position = Vector3(x, d["r"], 0)
				m.rotation.z = -x / d["r"]
				if d.has("sh"):
					var r_sh: MeshInstance3D = d["sh"]
					r_sh.position.x = x
				hit_pos = d["base"] + d["right"] * x + Vector3(0, d["r"], 0)
				hit_r = d["r"] + 1.0
		if hit_r <= 0.0:
			continue
		for k in karts:
			var kp := Vector3(k.px, k.py + 0.8, k.pz)
			if kp.distance_to(hit_pos) < hit_r and k.spin <= 0.0:
				hit_kart(k, null)
				if d["t"] == "geyser":
					k.vy = 10.0
					k.grounded = false

func _weather() -> void:
	if int(Game.setting("quality")) <= 0:
		return
	var th: String = track.def["theme"]
	var falling := th in ["autumn", "meadow", "aurora", "ice", "candy", "stadium"]
	var gl_c := RenderingServer.get_current_rendering_method() == "gl_compatibility"
	var p := CPUParticles3D.new()
	p.amount = 140 if th == "aurora" else (75 if th == "ice" else (65 if falling else 46))
	p.amount = maxi(16, int(round(float(p.amount) * VisualFx.particle_scale(int(Game.setting("quality"))))))
	p.lifetime = 5.6
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.emission_box_extents = Vector3(22, 6, 22)
	p.position = Vector3(0, 6, -10)
	p.local_coords = false
	var q := QuadMesh.new()
	q.size = Vector2(0.28, 0.2) if th == "autumn" else (Vector2(0.18, 0.15) if th in ["meadow", "candy", "stadium"] else Vector2(0.09, 0.09))
	if th in ["aurora", "ice"]:
		q.size = Vector2(0.11, 0.11)
	var m := StandardMaterial3D.new()
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.vertex_color_use_as_albedo = true
	m.roughness = 0.8
	if not falling or th in ["aurora", "ice"]:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		if not falling:
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.emission_enabled = true
			m.emission = Color(1.0, 0.45, 0.12) if th in ["volcano", "desert"] else (Color(0.4, 0.9, 1.0) if th in ["cave", "city"] else (Color(0.7, 0.45, 1.0) if th == "castle" else (Color(0.45, 1.0, 0.4) if th == "lab" else Color(1.0, 0.9, 0.55))))
			m.emission_energy_multiplier = 1.2 if gl_c else 2.6
	q.material = m
	p.mesh = q
	p.gravity = Vector3(0.6, -1.1, 0.2) if falling else (Vector3(0.35, 0.65, 0.15) if th == "volcano" else Vector3(0.15, 0.14, 0.05))
	if th in ["aurora", "ice"]:
		p.gravity = Vector3(0.5, -2.3, 0.3)
	p.initial_velocity_min = 0.2
	p.initial_velocity_max = 0.85
	p.angular_velocity_min = -180
	p.angular_velocity_max = 180
	p.particle_flag_rotate_y = true
	var gr := Gradient.new()
	match th:
		"autumn":
			gr.colors = PackedColorArray([Color(0.95, 0.4, 0.08), Color(1.0, 0.7, 0.15), Color(0.8, 0.2, 0.06)])
			gr.offsets = PackedFloat32Array([0.0, 0.5, 1.0])
		"meadow":
			gr.colors = PackedColorArray([Color(1.0, 0.7, 0.82), Color(1.0, 0.92, 0.95), Color(0.98, 0.55, 0.72)])
			gr.offsets = PackedFloat32Array([0.0, 0.5, 1.0])
		"aurora", "ice":
			gr.colors = PackedColorArray([Color(0.88, 0.95, 1.0), Color(1, 1, 1)])
		"volcano", "desert":
			gr.colors = PackedColorArray([Color(1.0, 0.52, 0.14, 0.85), Color(1.0, 0.84, 0.32, 0.75)])
		"candy", "stadium":
			gr.colors = PackedColorArray([Color(1.0, 0.48, 0.72), Color(1.0, 0.86, 0.25), Color(0.38, 0.85, 1.0)])
			gr.offsets = PackedFloat32Array([0.0, 0.5, 1.0])
		"swamp", "jungle", "ruins":
			gr.colors = PackedColorArray([Color(0.88, 1.0, 0.38, 0.8), Color(1.0, 0.88, 0.35, 0.75)])
		"castle":
			gr.colors = PackedColorArray([Color(0.7, 0.45, 1.0, 0.85), Color(0.5, 0.8, 1.0, 0.85)])
		"cave", "city", "lab":
			gr.colors = PackedColorArray([Color(0.35, 0.92, 1.0, 0.8), Color(0.55, 1.0, 0.55, 0.8)])
		_:
			gr.colors = PackedColorArray([Color(1.0, 0.94, 0.72, 0.65), Color(1.0, 0.84, 0.52, 0.55)])
	p.color_initial_ramp = gr
	cam.add_child(p)

func _pick(r: int) -> String:
	var w: Array = IW[0 if r <= 2 else (1 if r <= 4 else 2)]
	if mode == "trial":
		return "turbo"
	var sum := 0
	for v in w:
		sum += v
	var x := randi() % sum
	for i in w.size():
		x -= w[i]
		if x < 0:
			return ITEMS[i]
	return "turbo"

func _collide() -> void:
	for i in karts.size():
		for j in range(i + 1, karts.size()):
			var a: Kart = karts[i]
			var b: Kart = karts[j]
			var dx := b.px - a.px
			var dz := b.pz - a.pz
			var d := sqrt(dx * dx + dz * dz)
			if d < 1.85 and d > 0.001 and abs(a.py - b.py) < 1.5:
				var overlap := 1.85 - d
				var nx := dx / d
				var nz := dz / d
				# Heavyweights (higher top speed, lower acc) push lighter karts slightly more
				var wa := clampf(1.0 + (float(a.ch["top"]) - float(b.ch["top"])) * 1.4, 0.35, 0.65)
				var wb := 1.0 - wa
				a.px -= nx * overlap * wb; a.pz -= nz * overlap * wb
				b.px += nx * overlap * wa; b.pz += nz * overlap * wa
				var rvx := sin(a.vdir) * a.s - sin(b.vdir) * b.s
				var rvz := cos(a.vdir) * a.s - cos(b.vdir) * b.s
				var closing := rvx * nx + rvz * nz
				if closing > 2.5:
					var bump := minf(closing * 0.22, 3.2)
					a.s = maxf(4.0, a.s - bump * wb * 0.55)
					b.s = minf(b.top_speed() * 1.15, b.s + bump * wa * 0.35)
					if a.is_player or b.is_player:
						shake = maxf(shake, clampf(closing * 0.018, 0.06, 0.22))
						Sfx.play("impact", lerpf(-14.0, -5.0, clampf(closing / 16.0, 0.0, 1.0)))
						Game.vibrate(18)
						_burst(Vector3((a.px + b.px) * 0.5, (a.py + b.py) * 0.5 + 0.55, (a.pz + b.pz) * 0.5), [Color(1.0, 0.88, 0.45), Color(1.0, 0.58, 0.18)], 5, 4.2)
				if (a.shield > 0.0 or a.invuln > 0.0) and b.invuln <= 0.0:
					hit_kart(b, a)
				elif (b.shield > 0.0 or b.invuln > 0.0) and a.invuln <= 0.0:
					hit_kart(a, b)
				elif (a.is_player or b.is_player) and randf() < 0.16:
					Sfx.play("impact", -10.0)

func _rank() -> void:
	ranked = karts.duplicate()
	ranked.sort_custom(_cmp_rank)
	for i in ranked.size():
		ranked[i].rank = i + 1

func _cmp_rank(a, b) -> bool:
	if a.fin != b.fin:
		return a.fin
	if a.fin:
		return a.time < b.time
	return a.prog > b.prog

func on_lap(k: Kart) -> void:
	if k.lap >= 1 and k.lap <= laps:
		var lt := race_t - k.lap_start
		k.lap_start = race_t
		if k.best_lap <= 0.0 or lt < k.best_lap:
			k.best_lap = lt
		if k.is_player:
			lap_times.append(lt)
	elif k.lap == 0:
		k.lap_start = race_t
	if k.lap >= laps and not k.fin:
		k.fin = true
		k.time = race_t
		if k.is_player:
			_rank()
			fin_t = 3.0
			state = "done"
			Sfx.set_music_pitch(1.0)
			hud.big("LOCUL %d!" % k.rank if mode != "trial" else Game.fmt_time(k.time), 2.5)
			Sfx.play("win")
		return
	if k.is_player and k.lap >= 1:
		Sfx.play("lap", 0.0, 1.12 if k.lap == laps - 1 else 1.0)
		if k.lap == laps - 1:
			Sfx.set_music_pitch(1.06)
			hud.pop("ULTIMUL TUR!", Color(1.0, 0.82, 0.24), 1.2)
		else:
			hud.toast("TUR %d/%d" % [k.lap + 1, laps])

## final order: finished karts by time, the rest by an estimate from their remaining distance
func _final_rows() -> Array:
	var rows := []
	var avg := Kart.BASE_TOP * 0.88
	for k in ranked:
		var tm: float = k.time if k.fin else race_t + max(0, laps * track.N - k.prog) * track.seg / avg
		rows.append({"ci": k.ci, "name": k.ch["name"], "time": tm, "fin": k.fin, "player": k.is_player, "k": k})
	rows.sort_custom(func(a, b): return a["time"] < b["time"])
	return rows

## podium ceremony with the top three before the results screen
func _start_podium() -> void:
	state = "podium"
	podium_t = 5.0
	var rows := _final_rows()
	var i0 := posmod(-6, track.N)
	podium_f = Vector3(track.tx[i0], 0, track.tz[i0]).normalized()
	var side := Vector3(track.nx[i0], 0, track.nz[i0])
	podium_c = Vector3(track.px[i0], track.py[i0], track.pz[i0])
	for k in karts:
		k.visible = false
	for p in proj:
		p["n"].visible = false
	var hs := [1.7, 1.15, 0.75]
	var off := [0.0, -3.4, 3.4]
	var cols := [Color.html("ffcf3a"), Color.html("d8dde6"), Color.html("d0844a")]
	for r in min(3, rows.size()):
		var hh: float = hs[r]
		var base: Vector3 = podium_c + side * float(off[r])
		var blk := MeshInstance3D.new()
		blk.mesh = KartModel.box(3.2, hh, 3.2)
		blk.material_override = KartModel.m(cols[r], 0.35, 0.3, true)
		blk.position = base + Vector3(0, hh * 0.5, 0)
		add_child(blk)
		var num := Label3D.new()
		num.text = str(r + 1)
		num.font = Game.title_font
		num.font_size = 140
		num.pixel_size = 0.008
		num.outline_size = 20
		num.modulate = Color.WHITE
		num.outline_modulate = Color(0.25, 0.15, 0.05)
		num.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		num.position = base + Vector3(0, hh * 0.45, 0) + podium_f * 1.75
		add_child(num)
		var k: Kart = rows[r]["k"]
		k.visible = true
		k.px = base.x
		k.pz = base.z
		k.py = base.y + hh
		k.h = atan2(podium_f.x, podium_f.z)
		k.s = 0.0
		k.dr = 0
		k.spin = 0.0
		k.boost = 0.0
		k.hurt = 0.0
		k.grounded = true
		k.cheer = 99.0 if r == 0 else 3.0
		_burst(base + Vector3(0, hh + 2.5, 0), [Color.html("ffcf3a"), Color.html("ff5a8a"), Color.html("5ad0ff"), Color.html("7aea5a")], 40, 9.0)
	for ch_ in hud.root.get_children():
		if ch_ != hud.big_l:
			ch_.visible = false
	touch.visible = false
	var me: int = 0
	for r in rows.size():
		if rows[r]["player"]:
			me = r
	hud.big("PODIUM!" if me < 3 else "LOCUL %d" % (me + 1), 1.6)
	hud.big_l.visible = true
	Sfx.play("win")

func _podium_cam(dt: float) -> void:
	var a := sin(t * 0.35) * 0.45
	var fwd := podium_f.rotated(Vector3.UP, a)
	cam.position = podium_c + fwd * 11.0 + Vector3(0, 4.2, 0)
	cam.look_at(podium_c + Vector3(0, 2.0, 0), Vector3.UP)
	cam.fov = lerp(cam.fov, 55.0, min(1.0, dt * 3.0))

func _emit_finish() -> void:
	emitted = true
	var rows := _final_rows()
	for r in rows:
		r.erase("k")
	var res := {"mode": mode, "track": track_index, "rows": rows, "place": 1, "time": player.time, "best_lap": player.best_lap, "laps": lap_times}
	for i in rows.size():
		if rows[i]["player"]:
			res["place"] = i + 1
	if mode == "trial":
		var key := str(track_index)
		var prev: float = Game.data["best"].get(key, 0.0)
		res["new_best"] = prev <= 0.0 or player.time < prev
		if res["new_best"]:
			Game.data["best"][key] = player.time
			Game.data["ghost"][key] = Array(ghost_rec)
			Game.data["ghost"][key + "_c"] = player.ci
		var pl: float = Game.data["best_lap"].get(key, 0.0)
		if player.best_lap > 0.0 and (pl <= 0.0 or player.best_lap < pl):
			Game.data["best_lap"][key] = player.best_lap
		Game.save_data()
	finished.emit(res)

# ---------------------------------------------------------------- ghost
func _ghost(dt: float) -> void:
	if mode != "trial":
		return
	rec_t += dt
	if not player.fin and rec_t >= 0.05:
		rec_t = 0.0
		ghost_rec.append_array(PackedFloat32Array([race_t, player.px, player.py, player.pz, player.h]))
	if ghost_kart and ghost_play.size() >= 10:
		var n := ghost_play.size() / 5
		var lo := 0
		var hi := n - 1
		while lo < hi - 1:
			var mid := (lo + hi) / 2
			if ghost_play[mid * 5] <= race_t:
				lo = mid
			else:
				hi = mid
		var ta := ghost_play[lo * 5]
		var tb := ghost_play[hi * 5]
		var f: float = clamp((race_t - ta) / max(0.0001, tb - ta), 0.0, 1.0)
		ghost_kart.px = lerp(ghost_play[lo * 5 + 1], ghost_play[hi * 5 + 1], f)
		ghost_kart.py = lerp(ghost_play[lo * 5 + 2], ghost_play[hi * 5 + 2], f)
		ghost_kart.pz = lerp(ghost_play[lo * 5 + 3], ghost_play[hi * 5 + 3], f)
		ghost_kart.h = lerp_angle(ghost_play[lo * 5 + 4], ghost_play[hi * 5 + 4], f)
		ghost_kart.s = 25.0 if race_t < ghost_play[(n - 1) * 5] else 0.0
		ghost_kart.idx = track.nearest(ghost_kart.px, ghost_kart.pz, ghost_kart.idx)

func _wrong_way(dt: float) -> void:
	if player.fin:
		return
	var d: float = abs(wrapf(player.h - track.heading_at(player.idx), -PI, PI))
	if d > 2.2 and player.s > 2.0:
		wrong_t += dt
	else:
		wrong_t = 0.0
	hud.set_wrong(wrong_t > 1.2)

# ---------------------------------------------------------------- weapons
func use_item(k: Kart) -> void:
	var it := k.item
	k.item = ""
	var fx_ := sin(k.h)
	var fz := cos(k.h)
	var juiced := k.fruit >= 10
	if k.is_player:
		Game.vibrate(15)
	match it:
		"turbo":
			k.give_boost(1.6 if juiced else 1.3, 3 if juiced else 2)
			k.add_reserve(2.0 if juiced else 1.0)
		"scut":
			k.shield = 16.0 if juiced else 8.0
			if k.is_player:
				Sfx.play("shield")
		"ceas":
			for o in karts:
				if o != k and o.invuln <= 0.0 and not o.fin:
					o.slow = 6.0 if juiced else 4.0
					o.lose_boost()
					if o.is_player:
						hud.toast("%s A OPRIT TIMPUL!" % k.ch["name"])
						hud.tint(Color(0.3, 0.5, 1.0, 0.22), o.slow)
						Game.vibrate(80)
			Sfx.play("shield", -2.0, 0.5)
			if k.is_player:
				hud.toast("CEASUL ÎNCETINEȘTE PE TOATĂ LUMEA!")
		"sfera":
			var n := Node3D.new()
			var orb := MeshInstance3D.new()
			orb.mesh = KartModel.sph(0.55, 20, 12)
			orb.material_override = KartModel.emissive(Color(0.35, 0.75, 1.0), 4.0)
			n.add_child(orb)
			var ring := MeshInstance3D.new()
			var tm := TorusMesh.new()
			tm.inner_radius = 0.7
			tm.outer_radius = 0.82
			ring.mesh = tm
			ring.material_override = KartModel.emissive(Color(0.8, 0.95, 1.0), 3.0)
			n.add_child(ring)
			var ring2 := MeshInstance3D.new()
			var tm2 := TorusMesh.new()
			tm2.inner_radius = 0.78
			tm2.outer_radius = 0.89
			ring2.mesh = tm2
			ring2.material_override = KartModel.emissive(Color(0.35, 0.85, 1.0), 2.8)
			ring2.rotation = Vector3(0.45, 0.0, PI * 0.5)
			n.add_child(ring2)
			var ol := OmniLight3D.new()
			ol.light_color = Color(0.4, 0.8, 1.0)
			ol.light_energy = 2.5
			ol.omni_range = 7.0
			n.add_child(ol)
			add_child(n)
			var lead = ranked[0] if ranked[0] != k else null
			proj.append({"ty": "orb", "n": n, "x": k.px + fx_ * 2.4, "y": k.py + 0.9, "z": k.pz + fz * 2.4, "h": k.h, "sp": 50.0, "t": 14.0, "owner": k, "target": lead, "idx": k.idx})
			_snd_near(k, "shoot")
		"potiune":
			var n := Node3D.new()
			var puddle := MeshInstance3D.new()
			var pt := TorusMesh.new()
			pt.inner_radius = 0.42
			pt.outer_radius = 0.62
			pt.rings = 16
			pt.ring_segments = 6
			puddle.mesh = pt
			puddle.material_override = KartModel.emissive(Color(0.25, 0.95, 0.25), 1.4)
			puddle.position.y = 0.06
			puddle.scale = Vector3(1.0, 0.2, 1.0)
			n.add_child(puddle)
			var fl := MeshInstance3D.new()
			fl.mesh = KartModel.sph(0.45, 14, 10)
			fl.material_override = KartModel.emissive(Color(0.35, 1.0, 0.3), 1.6)
			fl.position.y = 0.45
			n.add_child(fl)
			var neck := MeshInstance3D.new()
			neck.mesh = KartModel.cyl(0.13, 0.15, 0.4, 10)
			neck.material_override = KartModel.m(Color(0.85, 0.95, 0.9), 0.1)
			neck.position.y = 0.95
			n.add_child(neck)
			var cork := MeshInstance3D.new()
			cork.mesh = KartModel.cyl(0.14, 0.12, 0.14, 10)
			cork.material_override = KartModel.m(Color(0.6, 0.4, 0.2), 0.8)
			cork.position.y = 1.2
			n.add_child(cork)
			var m_sh := VisualFx.make_contact_disc(1.65, 1.65)
			m_sh.position.y = 0.045
			n.add_child(m_sh)
			var p := Vector3(k.px - fx_ * 2.6, k.py, k.pz - fz * 2.6)
			n.position = p
			add_child(n)
			mines.append({"n": n, "p": p, "t": 25.0, "owner": k, "imm": 1.0, "ty": "potion", "juiced": juiced})
			_snd_near(k, "drop")
		"spirit":
			k.invuln = 7.0 if juiced else 5.0
			k.give_boost(2.5, 3)
			if k.is_player:
				Sfx.play("shield", 0.0, 0.8)
				hud.toast("SPIRITUL FRUNZEI!")
		"tnt":
			var n := _crate_tnt()
			var p := Vector3(k.px - fx_ * 2.6, k.py, k.pz - fz * 2.6)
			n.position = p
			add_child(n)
			mines.append({"n": n, "p": p, "t": 25.0, "owner": k, "imm": 1.0, "ty": "tnt", "juiced": juiced})
			_snd_near(k, "drop")
		"bomba":
			var n := MeshInstance3D.new()
			n.mesh = KartModel.sph(0.45)
			n.material_override = KartModel.m(Color(0.12, 0.13, 0.16), 0.3, 0.4)
			var fuse := MeshInstance3D.new()
			fuse.mesh = KartModel.sph(0.12)
			fuse.material_override = KartModel.emissive(Color(1, 0.8, 0.2), 6.0)
			fuse.position = Vector3(0, 0.5, 0)
			n.add_child(fuse)
			add_child(n)
			proj.append({"juiced": juiced, "ty": "bomb", "n": n, "x": k.px + fx_ * 2.4, "y": k.py + 0.5, "z": k.pz + fz * 2.4, "h": k.h, "sp": max(36.0, k.s + 10.0), "t": 2.4, "owner": k, "idx": k.idx})
			_snd_near(k, "shoot")
		"racheta":
			var n := Node3D.new()
			var b := MeshInstance3D.new()
			b.mesh = KartModel.cyl(0.18, 0.18, 1.0, 12)
			b.material_override = KartModel.m(Color(0.9, 0.15, 0.1), 0.3, 0.3, true)
			b.rotation.x = PI / 2
			n.add_child(b)
			var stripe := MeshInstance3D.new()
			stripe.mesh = KartModel.cyl(0.19, 0.19, 0.14, 12)
			stripe.material_override = KartModel.m(Color(0.97, 0.97, 0.98), 0.25, 0.4, true)
			stripe.rotation.x = PI / 2
			stripe.position.z = 0.35
			n.add_child(stripe)
			var tip := MeshInstance3D.new()
			tip.mesh = KartModel.cyl(0.001, 0.18, 0.4, 12)
			tip.material_override = KartModel.m(Color(0.95, 0.95, 0.95), 0.3, 0.6)
			tip.rotation.x = PI / 2
			tip.position.z = 0.7
			n.add_child(tip)
			var fin_mat := KartModel.m(Color(1.0, 0.74, 0.12), 0.3, 0.3, true)
			var fin_mesh := KartModel.box(0.04, 0.34, 0.3)
			for fk in 3:
				var fa := fk * TAU / 3.0
				var fin := MeshInstance3D.new()
				fin.mesh = fin_mesh
				fin.material_override = fin_mat
				fin.position = Vector3(-sin(fa) * 0.22, cos(fa) * 0.22, -0.35)
				fin.rotation.z = fa
				n.add_child(fin)
			var fl := MeshInstance3D.new()
			fl.mesh = KartModel.cyl(0.001, 0.16, 0.8, 10)
			fl.material_override = KartModel.emissive(Color(1, 0.55, 0.1), 6.0)
			fl.rotation.x = -PI / 2
			fl.position.z = -0.9
			n.add_child(fl)
			var light := OmniLight3D.new()
			light.light_color = Color(1, 0.6, 0.2)
			light.light_energy = 2.0
			light.omni_range = 5.0
			n.add_child(light)
			add_child(n)
			var tgt = ranked[k.rank - 2] if k.rank >= 2 else null
			proj.append({"juiced": juiced, "ty": "rocket", "n": n, "x": k.px + fx_ * 2.4, "y": k.py + 0.8, "z": k.pz + fz * 2.4, "h": k.h, "sp": 46.0, "t": 5.0, "owner": k, "target": tgt, "idx": k.idx})
			_snd_near(k, "shoot")

## feedback for the player's own slide boosts, jumps and mistakes
func kart_event(k: Kart, ev: String) -> void:
	if ev == "wall":
		_wall_hit(k)
		return
	if ev == "trick_air":
		if Vector2(k.px - player.px, k.pz - player.pz).length() < 55.0:
			_burst(Vector3(k.px, k.py + 0.9, k.pz), [Color(1.0, 0.88, 0.25), Color(0.45, 0.92, 1.0), Color.WHITE], 12, 5.5)
		if k.is_player:
			Sfx.play("spark", -1.0, 1.25)
			Game.vibrate(20)
		return
	if not k.is_player or hud == null:
		return
	if ev == "boost_jolt":
		# brief, restrained camera kick on turbo ignition (zeroed in _camera when screen shake is off)
		shake = maxf(shake, 0.11)
		return
	match ev:
		"perfect":
			hud.pop("PERFECT!" if k.slide_perf < 3 else "PERFECT X3!", Color.html("ffcf3a") if k.slide_perf < 3 else Color.html("6fd8ff"))
			Game.vibrate(35)
		"boost":
			hud.pop(["TURBO", "TURBO X2", "TURBO X3"][clamp(k.slide_n - 1, 0, 2)], Color.html("ff8a1f"), 0.7)
			Game.vibrate(20)
		"early":
			hud.pop("PREA DEVREME", Color(0.8, 0.8, 0.85), 0.8)
			Sfx.play("impact", -10.0, 0.7)
		"backfire":
			hud.pop("RATEU!", Color.html("ff5a3a"), 0.9)
			Sfx.play("boom", -16.0, 1.7)
			Game.vibrate(60)
		"hang":
			hud.pop("SALT TURBO!", Color.html("6fe0ff"))
			Game.vibrate(30)
		"trick":
			hud.pop("ACROBAȚIE TURBO!", Color(1.0, 0.84, 0.24))
			Game.vibrate(35)
		"draft":
			hud.pop("TURBO ASPIRAȚIE!", Color(0.45, 0.92, 1.0))
			Game.vibrate(30)

func _snd_near(k: Kart, n: String) -> void:
	var d := Vector2(k.px - player.px, k.pz - player.pz).length()
	if d < 40.0:
		Sfx.play(n, -2.0 - d * 0.3)

func _crate_tnt() -> Node3D:
	var n := Node3D.new()
	var mi := MeshInstance3D.new()
	mi.mesh = KartModel.box(1.1, 1.1, 1.1)
	mi.material_override = KartModel.m(Color(0.9, 0.18, 0.12), 0.55)
	mi.position.y = 0.55
	n.add_child(mi)
	var trim_m := KartModel.m(Color(0.48, 0.08, 0.06), 0.7)
	var post_mesh := KartModel.box(0.14, 1.14, 0.14)
	for sx in [-0.5, 0.5]:
		for sz in [-0.5, 0.5]:
			var pm := MeshInstance3D.new()
			pm.mesh = post_mesh
			pm.material_override = trim_m
			pm.position = Vector3(sx, 0.55, sz)
			n.add_child(pm)
	var band := MeshInstance3D.new()
	band.mesh = KartModel.box(1.14, 0.36, 1.14)
	band.material_override = KartModel.m(Color(1.0, 0.84, 0.18), 0.45)
	band.position.y = 0.55
	n.add_child(band)
	for face in 4:
		var lb := Label3D.new()
		lb.text = "TNT"
		lb.font = Game.title_font
		lb.font_size = 64
		lb.pixel_size = 0.0055
		lb.double_sided = false
		lb.modulate = Color(0.12, 0.05, 0.03)
		lb.outline_size = 10
		lb.outline_modulate = Color(1.0, 0.84, 0.18)
		lb.rotation.y = face * PI * 0.5
		lb.position = Vector3(sin(face * PI * 0.5), 0, cos(face * PI * 0.5)) * 0.58 + Vector3(0, 0.55, 0)
		lb.no_depth_test = false
		n.add_child(lb)
	var m_sh := VisualFx.make_contact_disc(1.9, 1.9)
	m_sh.position.y = 0.045
	n.add_child(m_sh)
	return n

func hit_kart(k: Kart, src) -> void:
	if (k.fin and not k.is_player) or k.invuln > 0.0:
		return
	if k.shield > 0.0:
		k.shield = 0.0
		_burst(Vector3(k.px, k.py + 1.0, k.pz), [Color(0.5, 0.9, 1.0), Color.WHITE], 12, 6.0)
		if k.is_player:
			Sfx.play("shield")
		return
	k.spin = 1.3
	k.s *= 0.25
	k.lose_boost()
	k.hurt = 1.6
	if src is Kart and src != k:
		src.cheer = 1.4
	k.vy = 6.0
	k.grounded = false
	var lost: int = min(3, k.fruit)
	k.fruit -= lost
	if k.is_player:
		Sfx.play("hit")
		shake = 0.5
		Game.vibrate(180)
		if src is Kart and not src.is_player:
			hud.toast("%s TE-A LOVIT!" % src.ch["name"])
	elif src is Kart and src.is_player:
		hud.toast("L-AI LOVIT PE %s!" % k.ch["name"])

func _explode(p: Vector3, r: float, owner) -> void:
	_flash(p)
	_burst(p, [Color(0.25, 0.25, 0.25), Color(0.5, 0.5, 0.5), Color(1, 0.5, 0.1), Color(1, 0.85, 0.3)], 22, 9.0)
	var d := Vector2(player.px - p.x, player.pz - p.z).length()
	Sfx.play("boom", -max(0.0, d * 0.25))
	if d < 14.0:
		shake = max(shake, 0.45)
	for k in karts:
		if Vector2(k.px - p.x, k.pz - p.z).length() < r and abs(k.py - p.y) < 3.0:
			hit_kart(k, owner)

func _update_weapons(dt: float) -> void:
	for i in range(proj.size() - 1, -1, -1):
		var p: Dictionary = proj[i]
		p["t"] -= dt
		var boom := false
		var tg = p.get("target")
		if p["ty"] == "orb":
			# the orb follows the track towards the leader and homes in when close
			var close: bool = tg != null and not tg.fin and Vector2(tg.px - p["x"], tg.pz - p["z"]).length() < 22.0
			if close:
				var d := wrapf(atan2(tg.px - p["x"], tg.pz - p["z"]) - p["h"], -PI, PI)
				p["h"] += clamp(d, -6.0 * dt, 6.0 * dt)
			else:
				var ti := (int(p["idx"]) + 10) % track.N
				p["h"] += wrapf(atan2(track.px[ti] - p["x"], track.pz[ti] - p["z"]) - p["h"], -PI, PI) * min(1.0, dt * 6.0)
			p["n"].get_child(1).rotation.x += dt * 6.5
			p["n"].get_child(2).rotation.y += dt * 5.2
		elif p["ty"] == "rocket":
			var tr_: float = 5.5 if p.get("juiced", false) else 3.5
			if tg != null and not tg.fin:
				var d := wrapf(atan2(tg.px - p["x"], tg.pz - p["z"]) - p["h"], -PI, PI)
				p["h"] += clamp(d, -tr_ * dt, tr_ * dt)
			else:
				var ti := (int(p["idx"]) + 12) % track.N
				p["h"] += wrapf(atan2(track.px[ti] - p["x"], track.pz[ti] - p["z"]) - p["h"], -PI, PI) * min(1.0, dt * 4.0)
		p["x"] += sin(p["h"]) * p["sp"] * dt
		p["z"] += cos(p["h"]) * p["sp"] * dt
		p["idx"] = track.nearest(p["x"], p["z"], p["idx"])
		var gy := track.height_at(p["idx"], p["x"], p["z"])
		p["y"] = lerp(float(p["y"]), gy + (0.5 if p["ty"] == "bomb" else 0.9), min(1.0, dt * 10.0))
		if p["ty"] == "bomb" and abs(track.lat_of(p["idx"], p["x"], p["z"])) > track.wall_half() - 0.4:
			boom = true
		var n: Node3D = p["n"]
		n.position = Vector3(p["x"], p["y"], p["z"])
		n.rotation.y = p["h"]
		if p["ty"] == "bomb":
			n.rotation.x += dt * 10.0
		for k in karts:
			if k == p["owner"] and (p["ty"] == "orb" or p["t"] > (2.2 if p["ty"] == "bomb" else 4.8)):
				continue
			if Vector2(k.px - p["x"], k.pz - p["z"]).length() < 1.7 and abs(k.py - p["y"]) < 2.5:
				boom = true
				break
		if p["t"] <= 0.0:
			boom = true
		if boom:
			var rad := 2.3
			if p["ty"] == "bomb":
				rad = 6.0 if p.get("juiced", false) else 4.0
			_explode(n.position, rad, p["owner"])
			n.queue_free()
			proj.remove_at(i)
	for i in range(mines.size() - 1, -1, -1):
		var m: Dictionary = mines[i]
		m["t"] -= dt
		m["imm"] -= dt
		var n: Node3D = m["n"]
		n.rotation.y += dt
		var boom: bool = m["t"] <= 0.0
		for k in karts:
			if k == m["owner"] and m["imm"] > 0.0:
				continue
			if Vector2(k.px - m["p"].x, k.pz - m["p"].z).length() < 1.5 and abs(k.py - m["p"].y) < 2.0:
				boom = true
				break
		if boom:
			if m.get("ty", "tnt") == "potion":
				_burst(m["p"] + Vector3(0, 0.8, 0), [Color(0.3, 1.0, 0.3), Color(0.6, 1.0, 0.4), Color(0.2, 0.6, 0.2)], 18, 6.0)
				Sfx.play("drop", -4.0, 0.7)
				for k in karts:
					if Vector2(k.px - m["p"].x, k.pz - m["p"].z).length() < 2.2 and abs(k.py - m["p"].y) < 2.0:
						hit_kart(k, m["owner"])
						k.spin = 0.8
						if k.is_player:
							hud.splat(2.2 if m.get("juiced", false) else 1.4)
			else:
				_explode(m["p"] + Vector3(0, 0.6, 0), 3.4 if m.get("juiced", false) else 2.4, m["owner"])
			n.queue_free()
			mines.remove_at(i)

# ---------------------------------------------------------------- effects
## pooled one-shot particle burst (VisualFx ring buffer; count capped by the quality preset)
func _burst(p: Vector3, cols: Array, n: int, spd: float) -> void:
	burst_i = VisualFx.emit_burst(burst_pool, burst_i, p, cols, n, spd, int(Game.setting("quality")))

func _flash(p: Vector3) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = KartModel.sph(1.0, 16, 10)
	var mt := KartModel.emissive(Color(1, 0.6, 0.15), 6.0)
	mt.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mi.material_override = mt
	mi.position = p
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	var l := OmniLight3D.new()
	l.light_color = Color(1, 0.6, 0.2)
	l.light_energy = 6.0
	l.omni_range = 14.0
	mi.add_child(l)
	var ring_mi := MeshInstance3D.new()
	var rt := TorusMesh.new()
	rt.inner_radius = 0.7
	rt.outer_radius = 1.0
	rt.rings = 24
	rt.ring_segments = 8
	ring_mi.mesh = rt
	var rmt := KartModel.emissive(Color(1.0, 0.72, 0.18), 4.0)
	rmt.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rmt.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	rmt.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	ring_mi.material_override = rmt
	ring_mi.position = p + Vector3(0, 0.15, 0)
	ring_mi.scale = Vector3(0.5, 0.25, 0.5)
	ring_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ring_mi)
	fx.append({"n": mi, "t": 0.45, "flash": true, "mat": mt, "light": l, "ring": ring_mi, "rmat": rmt})

func _update_fx(dt: float) -> void:
	for i in range(fx.size() - 1, -1, -1):
		var f: Dictionary = fx[i]
		f["t"] -= dt
		if f.get("flash", false):
			var k: float = 1.0 - f["t"] / 0.45
			f["n"].scale = Vector3.ONE * (0.4 + k * 4.0)
			f["mat"].albedo_color.a = max(0.0, 1.0 - k)
			f["light"].light_energy = max(0.0, 6.0 * (1.0 - k))
			if f.has("ring"):
				var rs := 0.5 + k * 6.5
				f["ring"].scale = Vector3(rs, 0.25, rs)
				f["rmat"].albedo_color.a = max(0.0, 1.0 - k)
		if f["t"] <= 0.0:
			f["n"].queue_free()
			if f.has("ring"):
				f["ring"].queue_free()
			fx.remove_at(i)

# ---------------------------------------------------------------- camera
func _snap_cam() -> void:
	var dist := 5.8
	cam_pos = Vector3(player.px - sin(cam_yaw) * dist, player.py + 2.65, player.pz - cos(cam_yaw) * dist)
	cam.position = cam_pos
	cam.look_at(Vector3(player.px + sin(cam_yaw) * 6.0, player.py + 2.1, player.pz + cos(cam_yaw) * 6.0), Vector3.UP)

func _camera(dt: float) -> void:
	var vp := get_viewport().get_visible_rect().size
	var por := vp.x < vp.y
	var target_yaw := player.h - (player.dr * 0.075 if player.dr != 0 else 0.0) if player.spin <= 0.0 else cam_yaw
	cam_yaw += wrapf(target_yaw - cam_yaw, -PI, PI) * (1.0 - exp(-5.4 * dt))
	cam_y = lerpf(cam_y, player.py, 1.0 - exp(-(6.0 if player.grounded else 2.4) * dt))
	var boost_pull := (0.35 + 0.14 * player.fire_lvl) if player.boost > 0.0 else 0.0
	var dist := (7.4 if por else 5.8) + boost_pull
	var hh := 3.3 if por else 2.65
	if state == "count":
		var k: float = clamp((count_t - 1.0) / 2.8, 0.0, 1.0)
		dist += k * 6.0
		hh += k * 3.0
	var tgt := Vector3(player.px - sin(cam_yaw) * dist, cam_y + hh, player.pz - cos(cam_yaw) * dist)
	# cornering apex framing: drift the camera slightly to the outside of the bend so the inside line opens up
	var turn_bias: float = 0.0
	if player.spin <= 0.0:
		turn_bias = (float(player.dr) * 0.42 + player.steer_vis * 0.24) * clampf(player.s / Kart.BASE_TOP, 0.0, 1.0)
	cam_lat = lerpf(cam_lat, turn_bias, 1.0 - exp(-4.5 * dt))
	tgt += Vector3(cos(cam_yaw), 0.0, -sin(cam_yaw)) * (cam_lat * 0.55)
	cam_pos = cam_pos.lerp(tgt, 1.0 - exp(-9.5 * dt))
	# comfort option: "Tremur cameră" off removes every impact / kerb / boost shake
	if Game.setting("screen_shake") == false:
		shake = 0.0
	var sh := shake * shake * 0.42
	shake = maxf(0.0, shake - dt * 1.45)
	var shake_off := Vector3(
		sin(t * 53.0) * 0.65 + cos(t * 89.0) * 0.35,
		cos(t * 67.0) * 0.65 + sin(t * 97.0) * 0.35,
		0.0
	) * sh
	cam.position = cam_pos + shake_off
	var look := Vector3(player.px + sin(cam_yaw) * 6.0, cam_y + 2.1, player.pz + cos(cam_yaw) * 6.0)
	# Bias the sightline toward the upcoming bend while retaining manual steering.
	if player.s > 0.0 and player.spin <= 0.0:
		var ahead := (player.idx + 8) % track.N
		var bend := Vector2(track.px[ahead] - track.px[player.idx], track.pz[ahead] - track.pz[player.idx]).normalized()
		var lateral := bend.dot(Vector2(cos(cam_yaw), -sin(cam_yaw)))
		var lead := clampf(player.s / Kart.BASE_TOP, 0.0, 1.0) * lateral * 2.8
		look += Vector3(cos(cam_yaw), 0.0, -sin(cam_yaw)) * lead
	cam.look_at(look, Vector3.UP)
	cam_roll = lerpf(cam_roll, -player.dr * 0.048 - player.steer_vis * 0.024, 1.0 - exp(-5.0 * dt))
	cam.rotate_object_local(Vector3(0, 0, 1), cam_roll)
	var boost_fov := (6.5 + 2.2 * player.fire_lvl) if player.boost > 0.0 else 0.0
	var fov: float = (76.0 if por else 66.0) + boost_fov + maxf(0.0, player.s - Kart.BASE_TOP) * 0.25
	cam.fov = lerpf(cam.fov, fov, 1.0 - exp(-5.8 * dt))

func cleanup() -> void:
	Sfx.set_engine(false)
	Sfx.set_skid(false)
	Sfx.set_rumble(0.0)
	Sfx.set_scrape(0.0)

## re-applies quality-dependent visual budgets (particle counts, vignette) after a live settings change
func refresh_quality() -> void:
	var q := int(Game.setting("quality"))
	var th := String(track.def["theme"])
	for kv in karts:
		var k: Kart = kv
		k.model.apply_track_theme(th, q)
	if hud:
		hud.apply_quality()

# ---------------------------------------------------------------- driving feedback
## continuous cues for the player: kerb rumble (sound, haptic ticks, chassis chatter) and border scraping
func _drive_feedback(dt: float) -> void:
	var racing := state == "race" and not player.fin
	var spd := clampf(absf(player.s) / 30.0, 0.0, 1.0)
	var kerb := player.on_kerb * spd if racing and absf(player.s) > 4.0 else 0.0
	Sfx.set_rumble(kerb)
	Sfx.set_scrape(clampf(absf(player.s) / 22.0, 0.25, 1.0) if racing and player.scrape > 0.0 and absf(player.s) > 3.0 else 0.0)
	if kerb > 0.05:
		shake = maxf(shake, 0.04 + kerb * 0.06)
		kerb_buzz -= dt
		if kerb_buzz <= 0.0:
			# short haptic ticks, quicker the faster you cross the kerb blocks
			kerb_buzz = lerpf(0.18, 0.1, kerb)
			Game.vibrate(12)
	else:
		kerb_buzz = 0.0

## a kart met the border: sparks for everyone nearby, a jolt for the player scaled by how hard it hit
func _wall_hit(k: Kart) -> void:
	var hit: float = k.wall_hit
	var d := Vector2(k.px - player.px, k.pz - player.pz).length()
	if d < 60.0 and hit > 0.15:
		_burst(Vector3(k.wall_x, k.py + 0.4, k.wall_z), [Color(1.0, 0.85, 0.4), Color(1.0, 0.55, 0.15)], int(4 + hit * 10.0), 4.0 + hit * 5.0)
	if k.is_player:
		Sfx.play("impact", lerpf(-16.0, -4.0, hit), lerpf(1.15, 0.9, hit))
		shake = maxf(shake, 0.08 + hit * 0.36)
		Game.vibrate(int(12 + hit * 50.0))
	elif d < 30.0 and hit > 0.4:
		Sfx.play("impact", -12.0 - d * 0.3)

## tyre marks: soft-edged, darkest in the middle of the tread, fading with age (custom data = time laid)
const SKID_SHADER := """
shader_type spatial;
render_mode depth_draw_never, cull_disabled, shadows_disabled;
uniform vec4 col : source_color;
uniform float now = 0.0;
varying float age;
void vertex() { age = now - INSTANCE_CUSTOM.r; }
void fragment() {
	float edge = smoothstep(0.0, 0.24, UV.x) * smoothstep(1.0, 0.76, UV.x);
	float groove = 0.88 + 0.12 * cos((UV.x - 0.5) * 18.0);
	float fade = 1.0 - smoothstep(14.0, 26.0, age);
	ALBEDO = col.rgb * groove;
	ROUGHNESS = 0.92;
	ALPHA = col.a * edge * fade;
}
"""

func _skid_setup() -> void:
	var pm := PlaneMesh.new()
	pm.size = Vector2(0.32, 1.0)
	var sh := Shader.new()
	sh.code = SKID_SHADER
	skid_mat = ShaderMaterial.new()
	skid_mat.shader = sh
	skid_mat.render_priority = 1
	var col := Color(0.03, 0.03, 0.035, 0.46)
	if track.def["theme"] in ["ice", "aurora"]:
		col = Color(0.55, 0.72, 0.9, 0.38)
	elif track.def["theme"] in ["beach", "desert", "sunset"]:
		col = Color(0.4, 0.28, 0.16, 0.38)
	skid_mat.set_shader_parameter("col", col)
	pm.material = skid_mat
	skid_mm = MultiMesh.new()
	skid_mm.transform_format = MultiMesh.TRANSFORM_3D
	skid_mm.use_custom_data = true
	skid_mm.mesh = pm
	skid_mm.instance_count = SKID_N
	var hidden := Transform3D(Basis.IDENTITY.scaled(Vector3.ZERO), Vector3(0, -500, 0))
	for i in SKID_N:
		skid_mm.set_instance_transform(i, hidden)
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = skid_mm
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)

## drop a pair of rear-tyre marks every ~0.5 m while a kart slides, spins or brakes hard
func _skidmark(k: Kart, c: Dictionary, dt: float) -> void:
	var sliding: bool = k.dr != 0 or k.spin > 0.0 or (c.get("brake", false) and k.s > 10.0)
	if not sliding or not k.grounded or track.f_gap[k.idx] == 1:
		k.skid_d = 0.45
		return
	if absf(k.px - player.px) + absf(k.pz - player.pz) > 90.0:
		return
	k.skid_d += absf(k.s) * dt
	if k.skid_d < 0.5:
		return
	var len_ := k.skid_d + 0.08
	k.skid_d = 0.0
	var yaw := k.h - (k.dr * 0.28 if k.dr != 0 else 0.0) + k.spin_a
	var fwd := Vector3(sin(yaw), 0, cos(yaw))
	var right := Vector3(cos(yaw), 0, -sin(yaw))
	var pitch := -atan(track.slope(k.idx) * cos(wrapf(k.vdir - track.heading_at(k.idx), -PI, PI)))
	var b := Basis(Vector3.UP, k.vdir) * Basis(Vector3.RIGHT, pitch)
	b = b * Basis.from_scale(Vector3(1, 1, len_))
	for sd in [-1.0, 1.0]:
		var p: Vector3 = Vector3(k.px, k.py + 0.056, k.pz) + right * (sd * 0.86) - fwd * 0.8 - Vector3(sin(k.vdir), 0, cos(k.vdir)) * (len_ * 0.5)
		skid_mm.set_instance_transform(skid_i, Transform3D(b, p))
		skid_mm.set_instance_custom_data(skid_i, Color(t, 0, 0, 0))
		skid_i = (skid_i + 1) % SKID_N
