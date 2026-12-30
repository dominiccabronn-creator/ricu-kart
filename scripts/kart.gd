class_name Kart
extends Node3D
## Arcade kart physics: speed along heading, hop-drift with charge boosts, jumps over crests,
## lap tracking along the track samples. Visuals live in KartModel.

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
# kerb and border contact (feedback only for kerbs; borders stop the kart)
const HALF_W := 1.05
var on_kerb := 0.0
var kerb_side := 0
var wall_c := false
var wall_hit := 0.0
var wall_x := 0.0
var wall_z := 0.0
var scrape := 0.0
var skid_d := 0.0
var pad_t := 0.0
var squash := 0.0
var steer_vis := 0.0
# player steering: only a very short ease so digital inputs (keys) don't snap; tilt passes straight through
const PLAYER_TURN := 1.0
var steer_s := 0.0
var yaw_v := 0.0
var last_ctl := {}
# CTR-style power slide: a gauge fills while sliding; tap turbo in the window for up to 3 boosts
const FILL_T := 0.95
const WIN_LO := 0.66
const WIN_PERF := 0.88
const OVER_T := 0.24
const FIRE_MULT := [1.0, 1.2, 1.28, 1.38]
var meter := 0.0
var over_t := 0.0
var slide_n := 0
var slide_perf := 0
var backfire := 0.0
var fire_lvl := 0
var reserve := 0.0
var rel_grace := 0.0
var turbo_prev := false
var slow := 0.0
var cheer := 0.0
var hurt := 0.0
var lean := 0.0
var no_hang := 0.0
var ai_tap := 0.8
var draft_t := 0.0
var draft_cd := 0.0
var trick_t := 0.0
var trick_armed := false
var drift_prev := false
# visual-only chassis dynamics (spring-damper bounce, accel squat / brake dive); never feeds physics
var _vis_prev_s := 0.0
var _vis_prev_vy := 0.0
var _susp_y := 0.0
var _susp_v := 0.0
var _pitch_dyn := 0.0

func setup(c: Dictionary, char_index: int, number: int, ghost := false) -> void:
	ch = c
	ci = char_index
	is_ghost = ghost
	model = KartModel.new()
	model.build(c, number, ghost)
	add_child(model)
	if not ghost:
		model.add_blob()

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
	var t := BASE_TOP * float(ch["top"]) * skill * (1.0 + float(fruit) * 0.0055)
	if draft_t > 0.22:
		t *= 1.065
	if slow > 0.0:
		t *= 0.62
	if not is_player:
		t *= rb
	return t

func _event(ev: String) -> void:
	if race and race.has_method("kart_event"):
		race.kart_event(self, ev)

func step(dt: float, c: Dictionary, tr: Track) -> void:
	last_ctl = c
	var steer: float = c.get("steer", 0.0)
	var tk := 1.0
	if is_player:
		var s_rate := 21.0 if (steer * steer_s <= 0.0 or absf(steer) < absf(steer_s)) else 15.5
		steer_s = move_toward(steer_s, steer, s_rate * dt)
		steer = steer_s
		tk = PLAYER_TURN
	steer_vis = lerpf(steer_vis, steer, 1.0 - exp(-11.0 * dt))
	var yaw_t := 0.0
	if spin > 0.0:
		spin -= dt
		s = max(0.0, s - 42.0 * dt)
		spin_a += dt * 15.0
		yaw_v = 0.0
		dr = 0
		charge = 0.0
	else:
		spin_a = 0.0
		var mx := top_speed()
		if boost > 0.0:
			boost -= dt
			if boost <= 0.0 and reserve > 0.0 and not c.get("brake", false):
				# reserves keep the red fire going after the boost itself runs out
				boost = 0.05
				fire_lvl = 1
		elif reserve > 0.0 and c.get("gas", true) and not c.get("brake", false) and s > mx * 0.85:
			boost = 0.05
			fire_lvl = max(fire_lvl, 1)
		if boost > 0.0:
			if boost <= 0.06 and reserve > 0.0:
				reserve = max(0.0, reserve - dt)
			mx *= FIRE_MULT[clamp(fire_lvl, 1, 3)]
			s = max(s, mx * 0.97)
		else:
			fire_lvl = 0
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
		var drift_on: bool = c.get("drift", false)
		var drift_tap: bool = drift_on and not drift_prev
		drift_prev = drift_on
		var tap: bool = c.get("turbo", false) and not turbo_prev
		turbo_prev = c.get("turbo", false)
		if not grounded and not trick_armed and no_hang <= 0.0 and air_t < 0.38 and vy > 3.0 and (drift_tap or tap):
			trick_armed = true
			trick_t = 0.46
			cheer = 0.85
			vy += 1.6
			_event("trick_air")
		if dr != 0:
			# releasing and re-pressing DRIFT quickly also counts as a turbo tap (one-button play)
			if not drift_on:
				rel_grace += dt
			elif rel_grace > 0.0:
				rel_grace = 0.0
				tap = true
			if rel_grace > 0.2 or s < 9.0 or wall_t > 0.32:
				_release_drift()
			else:
				if grounded and slide_n < 3:
					if backfire > 0.0:
						backfire -= dt
					else:
						meter = min(1.0, meter + dt / FILL_T)
						if meter >= 1.0:
							over_t += dt
							if over_t > OVER_T:
								meter = 0.0
								over_t = 0.0
								backfire = 0.35
								slide_perf = 0
								_event("backfire")
				if tap and slide_n < 3:
					_slide_tap()
				yaw_t = dr * (1.25 + 0.82 * tk * steer * dr) * turn * airk
		else:
			if not drift_on:
				dlock = false
			if drift_on and not dlock and grounded:
				dlock = true
				vy = 4.6
				grounded = false
				no_hang = 0.6
				if abs(steer) > 0.22 and s > 12.0:
					dr = 1 if steer > 0.0 else -1
					meter = 0.0
					over_t = 0.0
					slide_n = 0
					slide_perf = 0
					backfire = 0.0
					rel_grace = 0.0
			elif drift_on and dlock and no_hang > 0.3 and abs(steer) > 0.22 and s > 12.0:
				# Catch drift if the player begins steering during the hop (much smoother with phone tilt)
				dr = 1 if steer > 0.0 else -1
				meter = 0.0
				over_t = 0.0
				slide_n = 0
				slide_perf = 0
				backfire = 0.0
				rel_grace = 0.0
			yaw_t = steer * 1.88 * tk * turn * sf * airk
		yaw_v = yaw_t
		h -= yaw_v * dt
	if c.get("item", false) and item != "" and roll <= 0.0 and spin <= 0.0:
		race.use_item(self)
	# velocity direction lags heading on low grip (ice) and in the air
	var target_dir := h + (dr * 0.3 if dr != 0 else 0.0)
	var g: float = tr.grip
	var rate := (12.0 * g * g) if grounded else 1.5
	vdir += wrapf(target_dir - vdir, -PI, PI) * (1.0 - exp(-rate * dt))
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
	if slow > 0.0:
		slow -= dt
	if cheer > 0.0:
		cheer -= dt
	if hurt > 0.0:
		hurt -= dt
	if no_hang > 0.0:
		no_hang -= dt
	if draft_cd > 0.0:
		draft_cd -= dt
	if trick_t > 0.0:
		trick_t = maxf(0.0, trick_t - dt)

func _slide_tap() -> void:
	if backfire > 0.0 or meter < WIN_LO:
		# too early: this boost of the slide is lost
		meter = 0.0
		over_t = 0.0
		slide_n += 1
		slide_perf = 0
		_event("early")
		return
	var perfect := meter >= WIN_PERF
	if perfect:
		slide_perf += 1
	else:
		slide_perf = 0
	var lvl := 1 if slide_n < 2 else 2
	if slide_perf >= 3:
		lvl = 3
	var dur: float = [0.55, 0.7, 0.9][slide_n] + (0.15 if perfect else 0.0)
	give_boost(dur, lvl)
	reserve = min(6.0, reserve + (0.45 if perfect else 0.3))
	slide_n += 1
	meter = 0.0
	over_t = 0.0
	_event("perfect" if perfect else "boost")

func _release_drift() -> void:
	dr = 0
	charge = 0.0
	meter = 0.0
	over_t = 0.0
	rel_grace = 0.0

func give_boost(t: float, lvl := 1) -> void:
	var fresh := t > boost + 0.08 or lvl > fire_lvl
	if boost <= 0.0:
		fire_lvl = 0
	boost = max(boost, t)
	fire_lvl = max(fire_lvl, lvl)
	if fresh and t >= 0.25 and model:
		model.trigger_boost_ring(fire_lvl)
		_event("boost_jolt")
	if is_player:
		Sfx.play("boost", -3.0, 1.0 + 0.08 * lvl)

func add_reserve(t: float) -> void:
	reserve = min(6.0, reserve + t)

func lose_boost() -> void:
	boost = 0.0
	reserve = 0.0
	fire_lvl = 0
	dr = 0
	meter = 0.0
	draft_t = 0.0
	trick_armed = false
	trick_t = 0.0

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
	# The kerbs beside the road are part of the driving surface: running a wheel (or the whole kart)
	# over them costs no speed, it only rumbles. Only the themed border beyond the kerbs stops the kart.
	var over_kerb: float = absf(lat) + HALF_W - tr.half
	on_kerb = clampf(over_kerb / 0.7, 0.0, 1.0) if (grounded and over_kerb > 0.0 and tr.f_bridge[best] == 0) else 0.0
	kerb_side = int(signf(lat)) if on_kerb > 0.0 else 0
	var lim := tr.wall_half() - HALF_W
	var touching := false
	if absf(lat) > lim:
		touching = true
		var sgn := signf(lat)
		var th := tr.heading_at(best)
		var back := cos(wrapf(th - h, -PI, PI)) < 0.0
		var tgt := th + (PI if back else 0.0)
		# 0 = sliding parallel to the border, 1 = driving straight into it
		var into: float = absf(sin(wrapf(vdir - th, -PI, PI)))
		var push_in := 0.03 * into if not wall_c else 0.0
		var e: float = lat - sgn * (lim - push_in)
		px -= tr.nx[best] * e
		pz -= tr.nz[best] * e
		if not wall_c:
			# fluid wall-sliding: glancing brushes preserve momentum, sharp impacts scrub speed proportionally
			var loss: float = clampf((into - 0.1) * 0.45, 0.015, 0.34)
			s *= 1.0 - loss
			wall_hit = clampf(into * 1.5, 0.0, 1.0) * clampf(absf(s) / 20.0 + 0.28, 0.28, 1.0)
			wall_x = px + tr.nx[best] * sgn * HALF_W
			wall_z = pz + tr.nz[best] * sgn * HALF_W
			if into > 0.52 and wall_t <= 0.0:
				wall_t = 0.36
			_event("wall")
		var slide_align := 1.0 - exp(-(6.5 + 11.0 * into) * dt)
		h += wrapf(tgt - h, -PI, PI) * (0.06 + 0.22 * into + slide_align * 0.35)
		vdir += wrapf(tgt - vdir, -PI, PI) * maxf(0.42, slide_align)
		# gentle rubbing drag so sliding along a barrier feels smooth instead of snagging
		s = move_toward(s, 0.0, (1.4 + 2.2 * into) * dt)
		scrape = 0.2
		lat = sgn * (lim - push_in)
	wall_c = touching
	if scrape > 0.0:
		scrape -= dt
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
					Game.vibrate(int(clampf(-vy * 2.0, 15.0, 45.0)))
			if trick_armed and spin <= 0.0:
				trick_armed = false
				trick_t = 0.0
				var h_bonus := maxf(0.0, air_t - 0.5) * 0.65
				give_boost(0.85 + h_bonus, 2)
				add_reserve(0.55 + air_t * 0.25)
				_event("trick")
			elif air_t > 0.5 and no_hang <= 0.0 and spin <= 0.0:
				# hang-time turbo: the longer the jump, the stronger the landing boost
				give_boost(0.35 + (air_t - 0.5) * 0.9, 2 if air_t > 1.0 else 1)
				add_reserve(air_t * 0.3)
				_event("hang")
			trick_armed = false
			py = gy
			grounded = true
			vy = sl * s

func update_visual(dt: float, t: float, tr: Track) -> void:
	position = Vector3(px, py, pz)
	rotation.y = h - (dr * 0.28 if dr != 0 else 0.0) + spin_a
	# visual-only longitudinal weight transfer: squat on accel/boost, nose-dive when braking
	var sdt: float = maxf(dt, 0.001)
	var braking: bool = last_ctl.get("brake", false) and grounded and s > 3.0
	var accel_p: float = clampf((s - _vis_prev_s) / sdt * 0.0018, -0.04, 0.045) + (0.032 if boost > 0.0 else 0.0) - (0.032 if braking else 0.0)
	_vis_prev_s = s
	_pitch_dyn = lerpf(_pitch_dyn, accel_p if grounded else 0.0, 1.0 - exp(-10.0 * dt))
	var pitch := 0.0
	if grounded:
		pitch = -atan(tr.slope(idx) * cos(wrapf(h - tr.heading_at(idx), -PI, PI))) + _pitch_dyn
	else:
		pitch = clamp(-vy * 0.02, -0.25, 0.25)
	var kp := 1.0 - exp(-9.0 * dt)
	rotation.x = lerp_angle(rotation.x, pitch, kp)
	# visual-only spring-damper suspension: crests, dips and landings compress the chassis briefly
	var dvy: float = vy - _vis_prev_vy
	_vis_prev_vy = vy
	if grounded and absf(dvy) > 1.5:
		_susp_v += clampf(-dvy * 0.045, -0.45, 0.35)
	_susp_v += (-_susp_y * 135.0 - _susp_v * 14.5) * dt
	_susp_y = clampf(_susp_y + _susp_v * dt, -0.085, 0.085)
	var b := model.body
	var curve_lean := clampf(yaw_v * s * 0.0022, -0.09, 0.09)
	if trick_t > 0.0:
		var tp := 1.0 - clampf(trick_t / 0.46, 0.0, 1.0)
		b.rotation.z = tp * TAU
	else:
		b.rotation.z = lerp_angle(b.rotation.z, -dr * 0.11 - curve_lean - steer_vis * 0.04 * minf(1.0, absf(s) / 18.0), 1.0 - exp(-10.0 * dt))
	var sq := squash
	b.scale = Vector3(1.0 + sq * 0.12, 1.0 - sq * 0.18, 1.0 + sq * 0.08)
	# kerb rumble + subtle engine idle purr when stationary + suspension travel
	var chat := on_kerb * clampf(absf(s) / 25.0, 0.0, 1.0)
	b.position.y = (sin(t * 71.0) * 0.5 + sin(t * 43.0) * 0.5) * 0.03 * chat + (sin(t * 42.0) * 0.005 if grounded and absf(s) < 3.0 else 0.0) + _susp_y
	b.rotation.x = sin(t * 57.0) * 0.012 * chat + (sin((1.0 - trick_t / 0.46) * PI) * 0.16 if trick_t > 0.0 else 0.0)
	if model.steering_wheel:
		model.steering_wheel.rotation.y = -steer_vis * 0.95
	if model.blob:
		# stays on the ground under a jumping kart, fading and shrinking with height
		var gy := tr.height_at(idx, px, pz)
		var up := maxf(0.0, py - gy)
		model.blob.visible = tr.f_gap[idx] == 0 and up < 8.0
		model.blob.position.y = 0.072 - up
		model.blob.scale = Vector3.ONE * clampf(1.0 - up * 0.09, 0.35, 1.0)
		model.blob.transparency = clampf(up * 0.12, 0.0, 0.8)
	var wr := s * dt / 0.36
	for w in model.all_wheels:
		w.rotation.x += wr
	for w in model.front_wheels:
		w.rotation.y = steer_vis * 0.45
	if model.tail_light:
		model.tail_light.emission_energy_multiplier = 3.8 if last_ctl.get("brake", false) else 0.45
	var fl := boost > 0.0
	model.set_fire(fire_lvl, fl)
	model.shield.visible = shield > 0.0 or invuln > 0.0
	model.update_cnk_fx(dt, meter, dr, fl, fire_lvl, invuln > 0.0, clampf(draft_t / 1.25, 0.0, 1.0), trick_t > 0.0 or trick_armed)
	_animate_driver(dt, t)
	if not is_ghost and model.smoke:
		# slide sparks: white while charging, yellow in the turbo window, red at "perfect"
		var lv := 0
		if meter >= WIN_PERF:
			lv = 2
		elif meter >= WIN_LO:
			lv = 1
		model.set_spark_level(lv, dr != 0 and grounded)
		var braking_hard: bool = last_ctl.get("brake", false) and grounded and s > 10.0
		model.smoke.emitting = (dr != 0 and grounded) or braking_hard or (spin > 0.0) or (wall_t > 0.2) or backfire > 0.0
		model.fire.emitting = fl
		model.set_scrape(int(signf(lat)) if (scrape > 0.0 and absf(s) > 4.0) else 0)
		model.set_kerb_dust(kerb_side if absf(s) > 8.0 else 0)

func _animate_driver(dt: float, t: float) -> void:
	var k := 1.0 - exp(-9.0 * dt)
	if model.driver:
		var lean_t := -steer_vis * 0.12 - dr * 0.1
		if cheer > 0.0:
			lean_t = sin(t * 9.0) * 0.12
		model.driver.rotation.z = lerpf(model.driver.rotation.z, lean_t, k)
		model.driver.rotation.x = lerpf(model.driver.rotation.x, -0.12 if boost > 0.0 else 0.0, k)
	if model.head:
		if hurt > 0.0 and spin > 0.0:
			model.head.rotation.y += dt * 14.0
		else:
			var look := steer_vis * 0.35 + dr * 0.25
			if cheer > 0.0:
				look = sin(t * 7.0) * 0.4
			model.head.rotation.y = lerp_angle(model.head.rotation.y, look, k)
		model.head.rotation.z = lerpf(model.head.rotation.z, steer_vis * 0.2, k)
	if model.stars:
		model.stars.visible = hurt > 0.0
		if hurt > 0.0:
			model.stars.rotation.y += dt * 6.0
	var celebrate := cheer > 0.0 or (fin and rank <= 3 and is_player)
	for i in model.arms.size():
		var arm: Node3D = model.arms[i]
		var sd := -1.0 if i == 0 else 1.0
		var rx := 0.0
		var rz := 0.0
		if celebrate:
			rx = -2.3 + sin(t * 10.0 + i * 1.7) * 0.35
			rz = sd * 0.35
		elif hurt > 0.0:
			rx = -1.2 + sin(t * 18.0 + i) * 0.5
		else:
			rx = steer_vis * sd * 0.18
		arm.rotation.x = lerpf(arm.rotation.x, rx, k)
		arm.rotation.z = lerpf(arm.rotation.z, rz, k)
