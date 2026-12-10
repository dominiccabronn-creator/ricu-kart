class_name Kart
extends Node3D
## Arcade kart physics: speed along heading, hop-drift with charge boosts, jumps over crests,
## lap tracking along the track samples. Visuals live in KartModel.

const DRIFT_FIRST := 0.8
const DRIFT_SECOND := 1.7
const PERFECT_START := 2.35
const PERFECT_END := 2.9

const G := 34.0
const BASE_TOP := 30.0

var ch: Dictionary
var ci := 0
var is_player := false
var is_ghost := false
var model: KartModel
var race  # Race (untyped to avoid cyclic class refs)

var px := 0.0
var py := 0.0
var pz := 0.0
var vy := 0.0
var h := 0.0
var vdir := 0.0
var s := 0.0
var grounded := true
var air_t := 0.0
var idx := 0
var lap := -1
var half := true
var prog := 0
var lat := 0.0
var dr := 0
var charge := 0.0
var dlock := false
var boost := 0.0
var spin := 0.0
var spin_a := 0.0
var shield := 0.0
var invuln := 0.0
var item := ""
var roll := 0.0
var it_t := 0.0
var fruit := 0
var fin := false
var time := 0.0
var lap_start := 0.0
var best_lap := 0.0
var rank := 1
var skill := 1.0
var rb := 1.0
var off := 0.0
var off_t := 0.0
var wall_t := 0.0
var pad_t := 0.0
var squash := 0.0
var steer_vis := 0.0
var last_ctl := {}

func setup(c: Dictionary, char_index: int, number: int, ghost := false) -> void:
	ch = c
	ci = char_index
	is_ghost = ghost
	model = KartModel.new()
	model.build(c, number, ghost)
	add_child(model)

func place(tr: Track, i: int, lateral: float) -> void:
	idx = i
	px = tr.px[i] + tr.nx[i] * lateral
	pz = tr.pz[i] + tr.nz[i] * lateral
	py = tr.py[i]
	h = tr.heading_at(i)
	vdir = h
	s = 0.0
	vy = 0.0
	grounded = true
	off = lateral
	idx = tr.nearest(px, pz, i)
	prog = lap * tr.N + idx

func top_speed() -> float:
	var t := BASE_TOP * float(ch["top"]) * skill
	if fruit >= 10:
		t *= 1.06
	if not is_player:
		t *= rb
	return t

func step(dt: float, c: Dictionary, tr: Track) -> void:
	last_ctl = c
	var steer: float = c.get("steer", 0.0)
	steer_vis = lerp(steer_vis, steer, min(1.0, dt * 10.0))
	if spin > 0.0:
		spin -= dt
		s = max(0.0, s - 42.0 * dt)
		spin_a += dt * 15.0
		dr = 0
		charge = 0.0
	else:
		spin_a = 0.0
		var mx := top_speed()
		if boost > 0.0:
			boost -= dt
			mx *= 1.3
			s = max(s, mx * 0.97)
		var acc := float(ch["acc"])
		if c.get("brake", false):
			s -= (36.0 if s > 0.0 else 9.0) * dt
		elif c.get("gas", true):
			if s < mx:
				s += (24.0 if s < 12.0 else 13.0) * acc * dt * (1.0 - s / mx * 0.45)
			else:
				s -= 15.0 * dt
		else:
			s -= 8.0 * dt
		s = max(-9.0, s)
		var sf: float = min(1.0, abs(s) / 8.0) * (-1.0 if s < 0.0 else 1.0)
		var turn := float(ch["turn"])
		var airk := 1.0 if grounded else 0.45
		if dr != 0:
			if not c.get("drift", false) or s < 9.0 or wall_t > 0.3:
				_release_drift(not c.get("drift", false) and wall_t <= 0.3 and s >= 9.0)
			else:
				if grounded:
					var previous_charge := charge
					charge += dt
					if is_player and charge >= PERFECT_START and previous_charge < PERFECT_START:
						Sfx.play("spark", -2.0, 1.45)
				h -= dr * (1.25 + 0.8 * steer * dr) * turn * dt * airk
				if is_player and ((charge > DRIFT_FIRST and charge - dt <= DRIFT_FIRST) or (charge > DRIFT_SECOND and charge - dt <= DRIFT_SECOND)):
					Sfx.play("spark", -4.0)
		else:
			if not c.get("drift", false):
				dlock = false
			if c.get("drift", false) and not dlock and grounded:
				dlock = true
				vy = 4.6
				grounded = false
				if abs(steer) > 0.25 and s > 12.0:
					dr = 1 if steer > 0.0 else -1
					charge = 0.0
			h -= steer * 1.85 * turn * sf * dt * airk
	if c.get("item", false) and item != "" and roll <= 0.0 and spin <= 0.0:
		race.use_item(self)
	# velocity direction lags heading on low grip (ice) and in the air
	var target_dir := h + (dr * 0.3 if dr != 0 else 0.0)
	var g: float = tr.grip
	var rate := (12.0 * g * g) if grounded else 1.5
	vdir += wrapf(target_dir - vdir, -PI, PI) * min(1.0, rate * dt)
	px += sin(vdir) * s * dt
	pz += cos(vdir) * s * dt
	_track(dt, tr)
	_vertical(dt, tr)
	if boost <= 0.0 and s > top_speed() + 1.0:
		s -= 16.0 * dt
	if shield > 0.0:
		shield -= dt
	if invuln > 0.0:
		invuln -= dt
	if roll > 0.0:
		roll -= dt
		if roll <= 0.0 and is_player:
			Sfx.play("box", -2.0, 1.3)
	if pad_t > 0.0:
		pad_t -= dt
	if wall_t > 0.0:
		wall_t -= dt
	if squash > 0.0:
		squash = max(0.0, squash - dt * 5.0)

func _release_drift(deliberate: bool) -> void:
	if deliberate and charge >= PERFECT_START and charge <= PERFECT_END:
		give_boost(1.65)
		if is_player:
			race.hud.toast("DERAPAJ PERFECT!")
	elif charge > DRIFT_SECOND:
		give_boost(1.15)
	elif charge > DRIFT_FIRST:
		give_boost(0.65)
	dr = 0
	charge = 0.0

func give_boost(t: float) -> void:
	boost = max(boost, t)
	if is_player:
		Sfx.play("boost", -3.0)

func _track(dt: float, tr: Track) -> void:
	var old := idx
	var best := tr.nearest(px, pz, old)
	idx = best
	var n := tr.N
	if old > n * 3 / 4 and best < n / 4:
		if half:
			lap += 1
			half = false
			race.on_lap(self)
	elif old < n / 4 and best > n * 3 / 4:
		lap -= 1
		half = true
	if best > n * 2 / 5 and best < n * 3 / 5:
		half = true
	lat = tr.lat_of(best, px, pz)
	var lim := tr.half - 0.95
	if abs(lat) > lim:
		var e: float = lat - signf(lat) * lim
		px -= tr.nx[best] * e
		pz -= tr.nz[best] * e
		var th := tr.heading_at(best)
		var back := cos(wrapf(th - h, -PI, PI)) < 0.0
		var tgt := th + (PI if back else 0.0)
		h += wrapf(tgt - h, -PI, PI) * 0.12
		vdir += wrapf(tgt - vdir, -PI, PI) * 0.3
		if wall_t <= 0.0:
			s *= 0.72
			wall_t = 0.35
			if is_player:
				Sfx.play("impact", -6.0)
				race.shake = max(race.shake, 0.15)
		lat = sign(lat) * lim
	prog = lap * n + best

func _vertical(dt: float, tr: Track) -> void:
	var gy := tr.height_at(idx, px, pz)
	if tr.f_gap[idx] == 1:
		gy = -60.0
		if grounded:
			grounded = false
			air_t = 0.0
	var sl := tr.slope(idx) * cos(wrapf(vdir - tr.heading_at(idx), -PI, PI))
	if grounded:
		var ny := py + vy * dt
		if ny > gy + 0.08 and vy > 2.0:
			grounded = false
			py = ny
			air_t = 0.0
		else:
			py = gy
			vy = sl * s
	else:
		air_t += dt
		vy -= G * dt
		py += vy * dt
		if py <= gy:
			if vy < -7.0:
				squash = 1.0
				if is_player:
					Sfx.play("land", -4.0)
			py = gy
			grounded = true
			vy = sl * s

func update_visual(dt: float, t: float, tr: Track) -> void:
	position = Vector3(px, py, pz)
	rotation.y = h - (dr * 0.28 if dr != 0 else 0.0) + spin_a
	var pitch := 0.0
	if grounded:
		pitch = -atan(tr.slope(idx) * cos(wrapf(h - tr.heading_at(idx), -PI, PI)))
	else:
		pitch = clamp(-vy * 0.02, -0.25, 0.25)
	rotation.x = lerp_angle(rotation.x, pitch, min(1.0, dt * 8.0))
	var b := model.body
	b.rotation.z = lerp(b.rotation.z, -dr * 0.08 - steer_vis * 0.05 * min(1.0, s / 20.0), min(1.0, dt * 8.0))
	var sq := squash
	b.scale = Vector3(1.0 + sq * 0.12, 1.0 - sq * 0.18, 1.0 + sq * 0.08)
	var wr := s * dt / 0.36
	for w in model.all_wheels:
		w.rotation.x += wr
	for w in model.front_wheels:
		w.rotation.y = steer_vis * 0.45
	if model.tail_light:
		var lamp_energy := 3.8 if last_ctl.get("brake", false) else 0.45
		model.tail_light.emission_energy_multiplier = lamp_energy
	var fl := boost > 0.0
	for f in model.flames:
		f.visible = fl
		if fl:
			f.scale = Vector3(1.0, 0.8 + randf() * 0.7, 1.0)
	model.shield.visible = shield > 0.0 or invuln > 0.0
	if model.head:
		model.head.rotation.z = lerp(model.head.rotation.z, steer_vis * 0.25, min(1.0, dt * 6.0))
		model.head.rotation.y = sin(t * 1.7 + ci) * 0.08
	if not is_ghost and model.smoke:
		var lv := 2 if charge > DRIFT_SECOND else (1 if charge > DRIFT_FIRST else 0)
		model.set_spark_level(lv, dr != 0 and grounded)
		model.smoke.emitting = (dr != 0 and grounded) or (spin > 0.0) or (wall_t > 0.2)
		model.fire.emitting = fl
