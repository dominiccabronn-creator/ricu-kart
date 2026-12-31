extends Node
## App flow: menus (title, character, track, cup, settings), race lifecycle, results, cup standings.

var ui: CanvasLayer
var screen: Control
var race: Race
var bg: Node3D
var bg_cam: Camera3D
var bg_kart: Kart
var bg_track: Track
var t := 0.0
var pending_mode := "race"
var test := {}

const OVERRIDE := "user://override.cfg"
const GUARD := "user://boot_guard"

func _ready() -> void:
	_boot_guard()
	_inputs()
	get_tree().root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	get_tree().root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	get_viewport().size_changed.connect(func():
		var active_tr: Track = race.track if is_instance_valid(race) else (bg_track if is_instance_valid(bg_track) else null)
		_apply_quality(active_tr))
	ui = CanvasLayer.new()
	ui.layer = 10
	ui.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(ui)
	_build_bg()
	show_title()
	Sfx.play_music("menu")
	for a in OS.get_cmdline_user_args():
		var kv: PackedStringArray = a.trim_prefix("--").split("=")
		test[kv[0]] = kv[1] if kv.size() > 1 else "1"
	if test.has("char"):
		_set_bg_kart(int(test["char"]))
	if test.has("closeup"):
		screen.visible = false
	if test.get("screen", "") == "tracks":
		pending_mode = "race"
		show_tracks()
	elif test.get("screen", "") == "cups":
		show_cups()
	elif test.get("screen", "") == "chars":
		Game.sel["char"] = 7
		show_chars()
		if bg:
			_set_bg_kart(7)
	if test.has("race"):
		start_race(test.get("mode", "race"), int(test["race"]))
		race.autopilot = test.has("auto")
		if test.has("at"):
			var tr: Track = race.track
			var i := tr.idx_at(float(test["at"]))
			race.player.place(tr, i, float(test.get("lat", "0")))
			race.cam_yaw = race.player.h
			race._snap_cam()
	if test.has("view") and race:
		var v: PackedFloat64Array = PackedFloat64Array(Array(test["view"].split(",")).map(func(x): return float(x)))
		race.test_view = Array(v)
	if test.has("scale"):
		Engine.time_scale = float(test["scale"])
	if test.has("secs"):
		_run_test()
	if test.has("ci-flow"):
		_run_ci_flow()

func _find_button(node: Node, prefix: String) -> Button:
	var up_pref := UiKit.up(prefix)
	if node is Button:
		var b := node as Button
		if b.text == up_pref or b.text.begins_with(up_pref + "\n") or b.text.begins_with(up_pref + " "):
			return b
	for c in node.get_children():
		var found := _find_button(c, prefix)
		if found:
			return found
	return null

func _find_lowercase_ui(node: Node) -> String:
	if node is Button:
		var bt: String = (node as Button).text
		if bt != UiKit.up(bt):
			return "Button: " + bt
	elif node is Label:
		var lt: String = (node as Label).text
		if lt != UiKit.up(lt):
			return "Label: " + lt
	for c in node.get_children():
		var bad := _find_lowercase_ui(c)
		if bad != "":
			return bad
	return ""

func _ci_assert(cond: bool, msg: String) -> bool:
	if not cond:
		push_error("CI_FLOW_FAILED: " + msg)
		print("CI_FLOW_FAILED: " + msg)
		get_tree().quit(1)
		return false
	return true

func _run_ci_flow() -> void:
	await get_tree().process_frame
	# 1. Verify title screen (all uppercase UI) and enter quick race -> character select
	var bad_ui := _find_lowercase_ui(screen)
	if not _ci_assert(bad_ui == "", "Non-uppercase UI on title screen: " + bad_ui):
		return
	var b_quick := _find_button(screen, "CURSĂ RAPIDĂ")
	if not _ci_assert(b_quick != null, "Title button 'CURSĂ RAPIDĂ' missing"):
		return
	b_quick.pressed.emit()
	await get_tree().process_frame
	bad_ui = _find_lowercase_ui(screen)
	if not _ci_assert(bad_ui == "", "Non-uppercase UI on chars screen: " + bad_ui):
		return
	var b_char_next := _find_button(screen, "ÎNAINTE")
	if not _ci_assert(b_char_next != null, "Character screen 'ÎNAINTE' button missing"):
		return
	b_char_next.pressed.emit()
	await get_tree().process_frame
	bad_ui = _find_lowercase_ui(screen)
	if not _ci_assert(bad_ui == "", "Non-uppercase UI on tracks screen: " + bad_ui):
		return
	# 2. Track screen: verify scroll bar, touch-pass track buttons, scrolling down, and 'ÎNAINTE' button
	var track_scroll: ScrollContainer = screen.find_child("TrackScroll", true, false) as ScrollContainer
	var b_scroll_dn: Button = screen.find_child("ScrollDown", true, false) as Button
	var b_track := _find_button(screen, TrackData.TRACKS[4]["name"])
	var b_track_next := _find_button(screen, "ÎNAINTE")
	if not _ci_assert(track_scroll != null and b_scroll_dn != null and b_track != null and b_track_next != null, "Track scroll, scroll buttons, track button, or 'ÎNAINTE' button missing"):
		return
	if not _ci_assert(track_scroll.vertical_scroll_mode == ScrollContainer.SCROLL_MODE_SHOW_ALWAYS and track_scroll.get_v_scroll_bar().custom_minimum_size.x >= 28.0 and b_track.mouse_filter == Control.MOUSE_FILTER_PASS, "Track scroll container or button mouse_filter not touch-scrollable"):
		return
	b_scroll_dn.pressed.emit()
	await get_tree().create_timer(0.24).timeout
	if not _ci_assert(track_scroll.scroll_vertical > 0, "Track list did not scroll down when pressing ScrollDown (scroll_vertical=%d)" % track_scroll.scroll_vertical):
		return
	b_track.pressed.emit()
	await get_tree().process_frame
	if not _ci_assert(int(Game.sel["track"]) == 4 and race == null, "Selecting track should select without immediately starting"):
		return
	# 3. Click 'ÎNAINTE' -> race must launch cleanly without freezing
	b_track_next.pressed.emit()
	await get_tree().process_frame
	if not _ci_assert(race != null and race.started and race.track_index == 4 and race.hud != null and race.player != null and race.karts.size() == 8, "Quick race failed to start from track 'ÎNAINTE' button"):
		return
	race.autopilot = true
	Engine.time_scale = 3.0
	for _f in 140:
		await get_tree().physics_frame
	Engine.time_scale = 1.0
	if not _ci_assert(race.state == "race" and race.race_t > 1.0 and race.player.s > 5.0, "Race did not progress past countdown or player did not move (state=%s t=%.2f s=%.2f)" % [race.state, race.race_t, race.player.s]):
		return
	# Verify touch DRIFT button releases cleanly and works repeatedly across multiple drifts
	race.autopilot = false
	var tc: TouchControls = race.touch
	tc._layout()
	var drift_pos: Vector2 = tc.buttons["drift"]["c"]
	for attempt in 3:
		race.player.grounded = true
		race.player.s = 26.0
		race.player.dr = 0
		race.player.spin = 0.0
		tc.steer = 0.85
		var ev_dn := InputEventScreenTouch.new()
		ev_dn.index = 0
		ev_dn.pressed = true
		ev_dn.position = drift_pos
		tc._input(ev_dn)
		if not _ci_assert(tc.drift == true, "Touch DRIFT press #%d did not set drift=true" % (attempt + 1)):
			return
		race.player.step(0.016, race._player_ctl(), race.track)
		if not _ci_assert(race.player.dr == 1 and race.player.dlock == true, "Kart failed to enter drift on touch press #%d (dr=%d dlock=%s)" % [attempt + 1, race.player.dr, str(race.player.dlock)]):
			return
		# Slight finger wiggle inside hysteresis radius must keep DRIFT active
		var ev_drag := InputEventScreenDrag.new()
		ev_drag.index = 0
		ev_drag.position = drift_pos + Vector2(18.0, -14.0)
		tc._input(ev_drag)
		if not _ci_assert(tc.drift == true, "Small thumb drag inside hysteresis dropped DRIFT on attempt #%d" % (attempt + 1)):
			return
		var ev_up := InputEventScreenTouch.new()
		ev_up.index = 0
		ev_up.pressed = false
		ev_up.position = drift_pos
		tc._input(ev_up)
		if not _ci_assert(tc.drift == false, "Touch DRIFT release #%d left drift stuck true!" % (attempt + 1)):
			return
		# Advance past release grace (0.2s) and confirm drift ends and dlock resets for the next drift
		for _rf in 18:
			race.player.step(0.02, race._player_ctl(), race.track)
		if not _ci_assert(race.player.dr == 0 and race.player.dlock == false, "Kart did not unlock drift after release #%d (dr=%d dlock=%s)" % [attempt + 1, race.player.dr, str(race.player.dlock)]):
			return
	race.autopilot = true
	# Trigger boost, slipstream drafting, aerial trick, and item use to exercise FX & HUD refresh
	race.player.give_boost(0.8, 2)
	race.player.draft_t = 0.95
	race.player.trick_t = 0.35
	race.kart_event(race.player, "trick_air")
	race.kart_event(race.player, "draft")
	race.player.fruit = 10
	race.player.item = "racheta"
	race.use_item(race.player)
	# Visual upgrade checks: pooled bursts (ring buffer wraps without allocating), pickup contact shadows,
	# live quality switching and the camera-shake comfort toggle
	if not _ci_assert(race.burst_pool.size() == 14 and race.pickup_shadow_mm != null and race.pickup_shadow_mm.instance_count == race.boxes.size() + race.fruits.size(), "VisualFx burst pool or pickup contact shadows missing"):
		return
	var b0 := race.burst_i
	for _bi in 20:
		race._burst(Vector3(race.player.px, race.player.py + 1.0, race.player.pz), [Color(1, 0.8, 0.2), Color(0.3, 0.9, 1.0)], 12, 6.0)
	if not _ci_assert(race.burst_i == (b0 + 20) % 14 and race.get_child_count() > 0, "Burst pool ring buffer did not wrap correctly"):
		return
	var q_prev := int(Game.setting("quality"))
	for qi in [0, 1, 2]:
		Game.data["settings"]["quality"] = qi
		_apply_quality(race.track)
		race.refresh_quality()
		await get_tree().process_frame
	Game.data["settings"]["quality"] = q_prev
	_apply_quality(race.track)
	race.refresh_quality()
	Game.data["settings"]["screen_shake"] = false
	race.shake = 0.5
	race._camera(0.016)
	if not _ci_assert(race.shake == 0.0, "Screen shake toggle did not suppress camera shake"):
		return
	Game.data["settings"]["screen_shake"] = true
	race.kart_event(race.player, "boost_jolt")
	if not _ci_assert(race.shake >= 0.11, "Boost jolt did not trigger camera micro-shake"):
		return
	Sfx.set_music_pitch(1.06)
	for mname in ["beach", "jungle", "volcano", "ice", "menu"]:
		Sfx.play_music(mname)
		var ms = Sfx.streams.get("music_" + mname)
		if not _ci_assert(ms is AudioStreamWAV and ms.loop_mode == AudioStreamWAV.LOOP_FORWARD and ms.get_length() > 20.0, "Music '%s' failed to load or loop cleanly" % mname):
			return
	for _f2 in 15:
		await get_tree().process_frame
	_pause()
	await get_tree().process_frame
	bad_ui = _find_lowercase_ui(screen)
	if not _ci_assert(bad_ui == "", "Non-uppercase UI on pause screen: " + bad_ui):
		return
	bad_ui = _find_lowercase_ui(race.hud)
	if not _ci_assert(bad_ui == "", "Non-uppercase UI on HUD: " + bad_ui):
		return
	_end_race()
	await get_tree().process_frame
	show_settings()
	await get_tree().process_frame
	bad_ui = _find_lowercase_ui(screen)
	if not _ci_assert(bad_ui == "", "Non-uppercase UI on settings screen: " + bad_ui):
		return
	# 4. Time trial flow with track selection + 'ÎNAINTE'
	pending_mode = "trial"
	show_tracks()
	await get_tree().process_frame
	var b_t17 := _find_button(screen, TrackData.TRACKS[17]["name"])
	var b_tn := _find_button(screen, "ÎNAINTE")
	if not _ci_assert(b_t17 != null and b_tn != null, "Trial track or 'ÎNAINTE' button missing"):
		return
	b_t17.pressed.emit()
	b_tn.pressed.emit()
	await get_tree().process_frame
	if not _ci_assert(race != null and race.started and race.mode == "trial" and race.track_index == 17 and race.karts.size() == 1, "Trial race failed to start"):
		return
	_end_race()
	await get_tree().process_frame
	# 5. Cup flow with cup selection + 'ÎNAINTE'
	pending_mode = "cup"
	show_cups()
	await get_tree().process_frame
	bad_ui = _find_lowercase_ui(screen)
	if not _ci_assert(bad_ui == "", "Non-uppercase UI on cups screen: " + bad_ui):
		return
	var b_cup := _find_button(screen, Game.CUPS[2]["name"])
	var b_cn := _find_button(screen, "ÎNAINTE")
	if not _ci_assert(b_cup != null and b_cn != null, "Cup button or cup 'Înainte' button missing"):
		return
	b_cup.pressed.emit()
	if not _ci_assert(int(Game.sel["cup"]) == 2 and race == null, "Selecting cup should select without immediately starting"):
		return
	b_cn.pressed.emit()
	await get_tree().process_frame
	if not _ci_assert(race != null and race.started and race.mode == "cup" and race.karts.size() == 8, "Cup race failed to start"):
		return
	_end_race()
	await get_tree().process_frame
	# 6. Verify all 18 tracks build cleanly with zero bridge-pier/arch road intrusions
	for ti in TrackData.TRACKS.size():
		var tr := Track.new()
		add_child(tr)
		tr.build(TrackData.TRACKS[ti])
		if not _ci_assert(tr.N > 100 and tr.sun != null and tr.env != null, "Track %d failed to build" % ti):
			return
		for pp in tr.pier_points:
			var pi_i: int = pp[0]
			var px_p: float = pp[1]
			var pz_p: float = pp[2]
			if not _ci_assert(not tr._hits_other_road(px_p, pz_p, pi_i, tr.half + Track.KERB_W + 1.1, 20), "Track %d (%s) bridge pier at i=%d intrudes into another road!" % [ti, TrackData.TRACKS[ti]["name"], pi_i]):
				return
		for ai in tr.arch_indices:
			if not _ci_assert(tr.f_tunnel[ai] == 0 and tr.f_bridge[ai] == 0 and tr.f_gap[ai] == 0, "Track %d (%s) arch at i=%d lands on tunnel/bridge/gap!" % [ti, TrackData.TRACKS[ti]["name"], ai]):
				return
		tr.queue_free()
	await get_tree().process_frame
	print("CI_FLOW_PASSED: menu, pilot, track+Inainte, race, boost/item/pause, VisualFx pool+shadows+quality+shake, trial, cup, and all 18 tracks OK")
	get_tree().quit(0)

func _run_test() -> void:
	var secs := float(test["secs"])
	var shots := int(test.get("shots", "1"))
	if test.has("podium") and race:
		await get_tree().create_timer(3.0).timeout
		race._rank()
		race._start_podium()
	for i in shots:
		await get_tree().create_timer(secs / shots).timeout
		if test.has("gauge") and race:
			for f in 8:
				race.player.dr = 1
				race.player.rel_grace = 0.0
				race.player.meter = 0.93
				race.player.slide_n = 1
				race.player.reserve = 3.0
				await get_tree().process_frame
		if race:
			var ks := []
			for k in race.karts:
				ks.append("%s L%d i%d %s" % [k.ch["name"], k.lap, k.idx, "F" if k.fin else ""])
			print("T=%.1f state=%s %s" % [race.race_t, race.state, ", ".join(ks)])
			if test.has("probe"):
				var p := race.player
				print("  player speed %.1f lat %.2f kerb %.2f wall %s scrape %.2f" % [p.s, p.lat, p.on_kerb, p.wall_c, p.scrape])
				print("  frame: %d draw calls, %d objects, %d primitives" % [RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME), RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME), RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)])
		if test.has("shot"):
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("%s_%d.png" % [test["shot"], i])
	get_tree().quit()

## If the previous launch with the Ultra (Forward+) renderer never got past startup, fall back.
func _boot_guard() -> void:
	if FileAccess.file_exists(OVERRIDE) and FileAccess.file_exists(GUARD):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(OVERRIDE))
		DirAccess.remove_absolute(ProjectSettings.globalize_path(GUARD))
		Game.set_setting("quality", 2)
		return
	if FileAccess.file_exists(OVERRIDE):
		var f := FileAccess.open(GUARD, FileAccess.WRITE)
		f.store_string("1")
		f.close()
		get_tree().create_timer(12.0).timeout.connect(func(): DirAccess.remove_absolute(ProjectSettings.globalize_path(GUARD)))
	elif int(Game.setting("quality")) >= 3 and RenderingServer.get_current_rendering_method() != "forward_plus":
		_write_override(true)

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_APPLICATION_PAUSED:
		if FileAccess.file_exists(GUARD):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(GUARD))

func _write_override(ultra: bool) -> void:
	if ultra:
		var f := FileAccess.open(OVERRIDE, FileAccess.WRITE)
		f.store_string('[rendering]\nrenderer/rendering_method="forward_plus"\nrenderer/rendering_method.mobile="forward_plus"\n')
		f.close()
	elif FileAccess.file_exists(OVERRIDE):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(OVERRIDE))

func _inputs() -> void:
	var map := {
		"left": [KEY_LEFT, KEY_A], "right": [KEY_RIGHT, KEY_D], "gas": [KEY_UP, KEY_W],
		"brake": [KEY_DOWN, KEY_S], "drift": [KEY_SPACE, KEY_SHIFT], "item": [KEY_E, KEY_CTRL, KEY_X], "pause": [KEY_ESCAPE, KEY_P],
	}
	var pad := {"drift": [JOY_BUTTON_RIGHT_SHOULDER, JOY_BUTTON_B], "item": [JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_X], "gas": [JOY_BUTTON_A], "brake": [JOY_BUTTON_Y], "pause": [JOY_BUTTON_START]}
	for a in map:
		if not InputMap.has_action(a):
			InputMap.add_action(a, 0.25)
		for k in map[a]:
			var e := InputEventKey.new()
			e.physical_keycode = k
			InputMap.action_add_event(a, e)
		for b in pad.get(a, []):
			var j := InputEventJoypadButton.new()
			j.button_index = b
			InputMap.action_add_event(a, j)
	for pair in [["left", -1.0], ["right", 1.0]]:
		var m := InputEventJoypadMotion.new()
		m.axis = JOY_AXIS_LEFT_X
		m.axis_value = pair[1]
		InputMap.action_add_event(pair[0], m)

func _unhandled_input(e: InputEvent) -> void:
	if e.is_action_pressed("pause") and race and not get_tree().paused:
		_pause()

# ---------------------------------------------------------------- 3D menu background
func _build_bg() -> void:
	bg = Node3D.new()
	add_child(bg)
	bg_track = Track.new()
	bg.add_child(bg_track)
	bg_track.build(TrackData.TRACKS[0])
	var tp := bg_track.pos_at(14, 0.0)
	var disc := MeshInstance3D.new()
	disc.mesh = KartModel.cyl(2.65, 2.9, 0.14, 36)
	disc.material_override = KartModel.m(Color(0.09, 0.11, 0.16), 0.25, 0.65, true)
	disc.position = tp + Vector3(0, -0.02, 0)
	bg.add_child(disc)
	var pad := MeshInstance3D.new()
	pad.mesh = KartModel.cyl(2.35, 2.35, 0.02, 36)
	pad.material_override = KartModel.m(Color(0.15, 0.19, 0.28), 0.18, 0.5, true)
	pad.position = tp + Vector3(0, 0.045, 0)
	bg.add_child(pad)
	var rim := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 2.48
	tm.outer_radius = 2.68
	tm.rings = 40
	tm.ring_segments = 10
	rim.mesh = tm
	var rim_e := 1.0 if RenderingServer.get_current_rendering_method() == "gl_compatibility" else 2.2
	rim.material_override = KartModel.emissive(Color(1.0, 0.78, 0.2), rim_e)
	rim.position = tp + Vector3(0, 0.05, 0)
	rim.scale = Vector3(1.0, 0.35, 1.0)
	rim.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	bg.add_child(rim)
	var key_light := OmniLight3D.new()
	key_light.position = tp + Vector3(3.2, 3.4, 4.0)
	key_light.light_color = Color(1.0, 0.94, 0.82)
	key_light.light_energy = 2.8
	key_light.omni_range = 14.0
	bg.add_child(key_light)
	bg_cam = Camera3D.new()
	bg_cam.fov = 50
	bg.add_child(bg_cam)
	bg_cam.make_current()
	_set_bg_kart(Game.sel["char"])
	_apply_quality(bg_track)

func _set_bg_kart(ci: int) -> void:
	if bg_kart:
		bg_kart.queue_free()
	bg_kart = Kart.new()
	bg_kart.setup(Game.CHARS[ci], ci, ci + 1)
	bg.add_child(bg_kart)
	bg_kart.place(bg_track, 14, 0.0)
	bg_kart.py += 0.05
	bg_kart.update_visual(0.016, 0.0, bg_track)

func _process(dt: float) -> void:
	dt = minf(dt, 0.05)
	t += dt
	if bg and bg.visible and bg_kart:
		var p := Vector3(bg_kart.px, bg_kart.py, bg_kart.pz)
		bg_kart.rotation.y = t * 0.5
		var a := t * 0.12
		var dist := 7.5
		if test.has("closeup"):
			a = float(test["closeup"])
			dist = 4.2
			bg_kart.rotation.y = 0.0
		bg_cam.position = p + Vector3(sin(a) * dist, 2.0 if test.has("closeup") else 2.6, cos(a) * dist)
		bg_cam.look_at(p + Vector3(0, 0.9, 0), Vector3.UP)
		bg_kart.model.head.rotation.y = sin(t) * 0.3

func _apply_quality(tr: Track) -> void:
	var q: int = clampi(int(Game.setting("quality")), 0, 3)
	var vp := get_viewport()
	# Cap effective 3D render pixel density at 2x reference 720p (1440p max vertical) to hold 60 FPS on HiDPI screens
	var px_h := maxf(float(DisplayServer.window_get_size().y), 720.0)
	var dpr_cap := clampf(1440.0 / px_h, 0.65, 1.0)
	var base_scale: float = [0.75, 0.9, 1.0, 1.0][q]
	vp.scaling_3d_scale = minf(base_scale, dpr_cap if q < 3 else maxf(dpr_cap, 0.85))
	var fsr_ok := RenderingServer.get_current_rendering_method() == "forward_plus" and vp.scaling_3d_scale < 1.0
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR if fsr_ok else Viewport.SCALING_3D_MODE_BILINEAR
	vp.fsr_sharpness = 0.25
	vp.texture_mipmap_bias = [-0.1, -0.3, -0.45, -0.55][q]
	vp.msaa_2d = Viewport.MSAA_2X
	vp.msaa_3d = [Viewport.MSAA_2X, Viewport.MSAA_4X, Viewport.MSAA_4X, Viewport.MSAA_4X][q]
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if q >= 1 else Viewport.SCREEN_SPACE_AA_DISABLED
	vp.mesh_lod_threshold = [2.0, 1.0, 0.6, 0.4][q]
	RenderingServer.directional_shadow_atlas_set_size([1024, 2048, 4096, 4096][q], true)
	if tr and tr.sun:
		tr.sun.shadow_enabled = q > 0
		tr.env.glow_enabled = q > 0

## cycles Low → Medium → High → Ultra, applies it live (viewport, shadows, bloom, particles, vignette)
## and returns a note when the renderer switch (Ultra / Forward+) needs a restart
func _cycle_quality() -> String:
	var nq := (int(Game.setting("quality")) + 1) % 4
	Game.set_setting("quality", nq)
	var want_fp := nq == 3
	_write_override(want_fp)
	var is_fp := RenderingServer.get_current_rendering_method() == "forward_plus"
	var active_tr: Track = race.track if is_instance_valid(race) else (bg_track if is_instance_valid(bg_track) else null)
	_apply_quality(active_tr)
	if is_instance_valid(race):
		race.refresh_quality()
	return "REPORNEȘTE JOCUL CA SĂ SE APLICE." if want_fp != is_fp else ""

# ---------------------------------------------------------------- screens
func _clear() -> void:
	if screen:
		screen.queue_free()
	screen = Control.new()
	screen.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen.set_anchors_preset(Control.PRESET_FULL_RECT)
	ui.add_child(screen)

func _center_box(sep := 14) -> VBoxContainer:
	var cc := CenterContainer.new()
	cc.set_anchors_preset(Control.PRESET_FULL_RECT)
	screen.add_child(cc)
	var v := VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", sep)
	cc.add_child(v)
	return v

func _shade(a := 0.35) -> void:
	var c := ColorRect.new()
	c.color = Color(0.02, 0.06, 0.1, a)
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen.add_child(c)

func show_title() -> void:
	_clear()
	_shade(0.15)
	var top := VBoxContainer.new()
	top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top.position.y = 10
	top.add_theme_constant_override("separation", -18)
	screen.add_child(top)
	var title := UiKit.label("RICU KART", 118, Color.html("ffcf3a"), 24)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	top.add_child(title)
	var sub := UiKit.label("MARELE PREMIU AL INSULELOR", 34, Color.WHITE, 10)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	top.add_child(sub)
	var cc := CenterContainer.new()
	cc.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	cc.position.y = -200
	cc.size.y = 190
	screen.add_child(cc)
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 12)
	cc.add_child(grid)
	var b1 := UiKit.button("CURSĂ RAPIDĂ", Color.html("ff8a1f"), 26, 300)
	b1.pressed.connect(func(): pending_mode = "race"; show_chars())
	grid.add_child(b1)
	var b2 := UiKit.button("CUPĂ", Color.html("e5392b"), 26, 300)
	b2.pressed.connect(func(): pending_mode = "cup"; show_chars())
	grid.add_child(b2)
	var b3 := UiKit.button("CONTRA CRONOMETRU", Color.html("2f7de0"), 23, 300)
	b3.pressed.connect(func(): pending_mode = "trial"; show_chars())
	grid.add_child(b3)
	var b5 := UiKit.button("AVENTURĂ · ÎN CURÂND", Color.html("8e44c4"), 20, 300)
	b5.disabled = true
	grid.add_child(b5)
	var b6 := UiKit.button("BĂTĂLIE · ÎN CURÂND", Color.html("8e44c4"), 20, 300)
	b6.disabled = true
	grid.add_child(b6)
	var b4 := UiKit.button("SETĂRI", Color.html("2f9e44"), 26, 300)
	b4.pressed.connect(show_settings)
	grid.add_child(b4)
	b1.grab_focus()

func show_chars() -> void:
	_clear()
	var top := VBoxContainer.new()
	top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top.position = Vector2(0, 18)
	screen.add_child(top)
	var h := UiKit.label("ALEGE PILOTUL", 56, Color.html("ffcf3a"), 14)
	h.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	top.add_child(h)
	var bottom := VBoxContainer.new()
	bottom.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bottom.position.y = -320
	bottom.size.y = 310
	bottom.alignment = BoxContainer.ALIGNMENT_END
	bottom.add_theme_constant_override("separation", 12)
	screen.add_child(bottom)
	var info := UiKit.label("", 30, Color.WHITE, 9)
	info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bottom.add_child(info)
	var stats := Control.new()
	stats.custom_minimum_size = Vector2(600, 74)
	stats.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	stats.draw.connect(func():
		var c: Dictionary = Game.CHARS[Game.sel["char"]]
		var rows := [["VITEZĂ", (float(c["top"]) - 0.94) / 0.12], ["ACCELERAȚIE", (float(c["acc"]) - 0.84) / 0.36], ["VIRAJ", (float(c["turn"]) - 0.9) / 0.3]]
		for k in 3:
			var y := 6.0 + k * 23.0
			stats.draw_string_outline(UiKit.title_font, Vector2(20, y + 17), rows[k][0], HORIZONTAL_ALIGNMENT_RIGHT, 170, 22, 6, Color(0, 0, 0, 0.6))
			stats.draw_string(UiKit.title_font, Vector2(20, y + 17), rows[k][0], HORIZONTAL_ALIGNMENT_RIGHT, 170, 22, Color.WHITE)
			stats.draw_rect(Rect2(Vector2(204, y + 2), Vector2(340, 16)), Color(0, 0, 0, 0.45))
			var v: float = clamp(float(rows[k][1]), 0.08, 1.0)
			for seg in 10:
				if seg < int(round(v * 10.0)):
					stats.draw_rect(Rect2(Vector2(206 + seg * 34, y + 4), Vector2(30, 12)), Color.html("ffcf3a").lerp(Color.html("ff6a1a"), seg / 10.0)))
	bottom.add_child(stats)
	var row := GridContainer.new()
	row.columns = 9
	row.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	row.add_theme_constant_override("h_separation", 8)
	bottom.add_child(row)
	var upd := func():
		var c: Dictionary = Game.CHARS[Game.sel["char"]]
		info.text = UiKit.up("%s · %s · %s" % [c["name"], c["cls"], c["desc"]])
		stats.queue_redraw()
	for i in Game.CHARS.size():
		var c: Dictionary = Game.CHARS[i]
		var b := UiKit.button(c["name"], Color.html(c["kart"]), 18, 118)
		b.custom_minimum_size = Vector2(126, 54)
		b.pressed.connect(func():
			Game.sel["char"] = i
			if bg:
				_set_bg_kart(i)
			upd.call())
		row.add_child(b)
	upd.call()
	var nav := HBoxContainer.new()
	nav.alignment = BoxContainer.ALIGNMENT_CENTER
	nav.add_theme_constant_override("separation", 16)
	bottom.add_child(nav)
	var back := UiKit.button("ÎNAPOI", Color.html("4a5a6a"), 26, 180)
	back.pressed.connect(show_title)
	nav.add_child(back)
	var nxt := UiKit.button("ÎNAINTE", Color.html("ff8a1f"), 30, 240)
	nxt.pressed.connect(func():
		if pending_mode == "cup":
			show_cups()
		else:
			show_tracks())
	nav.add_child(nxt)
	nxt.grab_focus()

func _diff_row(parent: Control) -> void:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 10)
	parent.add_child(row)
	var btns := []
	for i in 3:
		var b := UiKit.button(Game.DIFF_NAMES[i], Color.html("ffcf3a") if Game.sel["diff"] == i else Color.html("3a4a5a"), 24, 140)
		b.custom_minimum_size = Vector2(150, 54)
		row.add_child(b)
		btns.append(b)
	for i in 3:
		btns[i].pressed.connect(func():
			Game.sel["diff"] = i
			for j in 3:
				var nb: Button = btns[j]
				var col := Color.html("ffcf3a") if j == i else Color.html("3a4a5a")
				for st in ["normal", "hover", "focus", "pressed"]:
					var sb: StyleBoxFlat = nb.get_theme_stylebox(st).duplicate()
					sb.bg_color = col.lightened(0.1 if st == "hover" else 0.0)
					sb.border_color = Color.html("ffe04a") if st == "focus" else col.darkened(0.42)
					nb.add_theme_stylebox_override(st, sb))

func _style_select(b: Button, col: Color, selected: bool) -> void:
	for st in ["normal", "hover", "focus", "pressed"]:
		var sb: StyleBoxFlat = b.get_theme_stylebox(st).duplicate()
		var c := col.lightened(0.16 if selected else (0.08 if st == "hover" else 0.0))
		if st == "pressed":
			c = col.darkened(0.1)
		sb.bg_color = c
		if selected or st == "focus":
			sb.border_width_left = 4
			sb.border_width_right = 4
			sb.border_width_top = 4
			sb.border_width_bottom = 8
			sb.border_color = Color.html("ffe04a")
		else:
			sb.border_width_left = 2
			sb.border_width_right = 2
			sb.border_width_top = 2
			sb.border_width_bottom = 2 if st == "pressed" else 8
			sb.border_color = col.darkened(0.42)
		b.add_theme_stylebox_override(st, sb)

func show_tracks() -> void:
	_clear()
	_shade(0.45)
	var vp := get_viewport().get_visible_rect().size
	var v := _center_box(10)
	var h := UiKit.label("CONTRA CRONOMETRU" if pending_mode == "trial" else "ALEGE PISTA", 48, Color.html("ffcf3a"), 14)
	h.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(h)
	var sel_idx: int = clampi(int(Game.sel.get("track", 0)), 0, TrackData.TRACKS.size() - 1)
	Game.sel["track"] = sel_idx
	var sel_l := UiKit.label("", 25, Color.WHITE, 8)
	sel_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(sel_l)
	var list_w := clampf(vp.x - 130.0, 820.0, 1140.0)
	var list_h := clampf(vp.y - (360.0 if pending_mode != "trial" else 300.0), 260.0, 380.0)
	var list_row := HBoxContainer.new()
	list_row.alignment = BoxContainer.ALIGNMENT_CENTER
	list_row.add_theme_constant_override("separation", 10)
	v.add_child(list_row)
	var scroll := ScrollContainer.new()
	scroll.name = "TrackScroll"
	scroll.custom_minimum_size = Vector2(list_w, list_h)
	UiKit.style_scrollbar(scroll, 30.0)
	list_row.add_child(scroll)
	var pad := MarginContainer.new()
	pad.mouse_filter = Control.MOUSE_FILTER_PASS
	pad.add_theme_constant_override("margin_left", 4)
	pad.add_theme_constant_override("margin_right", 14)
	pad.add_theme_constant_override("margin_top", 4)
	pad.add_theme_constant_override("margin_bottom", 10)
	scroll.add_child(pad)
	var grid := GridContainer.new()
	grid.columns = 3
	grid.mouse_filter = Control.MOUSE_FILTER_PASS
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 10)
	pad.add_child(grid)
	# Reserve room for padding + 30px vertical scrollbar so buttons never crowd or cover the scrollbar.
	var btn_w := floorf((list_w - 78.0) / 3.0)
	var cols := ["ff8a1f", "2f9e44", "e5392b", "2f7de0", "c8643c", "8e44c4", "1f8ab8", "c8541a", "4a5ad0", "4a7a2a", "b8903a", "e05a9a", "6a3aa0", "2a9a5a", "e5392b", "e8742a", "2a8ab0", "e04a8a"]
	var tbtns: Array[Button] = []
	var upd_sel := func():
		var ti: int = clampi(int(Game.sel["track"]), 0, TrackData.TRACKS.size() - 1)
		var td_sel: Dictionary = TrackData.TRACKS[ti]
		var best_t: float = Game.data["best"].get(str(ti), 0.0)
		sel_l.text = UiKit.up("PISTĂ SELECTATĂ (%d/%d): %s%s" % [ti + 1, TrackData.TRACKS.size(), td_sel["name"], (" · RECORD " + Game.fmt_time(best_t)) if pending_mode == "trial" else ""])
		for j in tbtns.size():
			_style_select(tbtns[j], Color.html(cols[j % cols.size()]), j == ti)
	for i in TrackData.TRACKS.size():
		var td: Dictionary = TrackData.TRACKS[i]
		var best: float = Game.data["best"].get(str(i), 0.0)
		var txt: String = UiKit.up(String(td["name"]))
		if pending_mode == "trial":
			txt += "\nRECORD " + Game.fmt_time(best)
		var b := UiKit.button(txt, Color.html(cols[i % cols.size()]), 19, btn_w)
		b.custom_minimum_size = Vector2(btn_w, 76 if pending_mode == "trial" else 62)
		# MOUSE_FILTER_PASS lets touch-drag swipe gestures pass up to ScrollContainer instead of being blocked by buttons.
		b.mouse_filter = Control.MOUSE_FILTER_PASS
		b.action_mode = BaseButton.ACTION_MODE_BUTTON_RELEASE
		b.pressed.connect(func():
			Game.sel["track"] = i
			upd_sel.call())
		grid.add_child(b)
		tbtns.append(b)
	# Dedicated touch-friendly up/down quick-scroll buttons alongside the scrollbar
	var sctrl := VBoxContainer.new()
	sctrl.alignment = BoxContainer.ALIGNMENT_CENTER
	sctrl.add_theme_constant_override("separation", 14)
	list_row.add_child(sctrl)
	var btn_up := UiKit.button("▲", Color.html("367088"), 30, 66)
	btn_up.name = "ScrollUp"
	btn_up.custom_minimum_size = Vector2(66, 92)
	var btn_dn := UiKit.button("▼", Color.html("ff8a1f"), 30, 66)
	btn_dn.name = "ScrollDown"
	btn_dn.custom_minimum_size = Vector2(66, 92)
	var vbar := scroll.get_v_scroll_bar()
	var sync_scroll_btns := func():
		var max_v: float = maxf(0.0, vbar.max_value - vbar.page)
		btn_up.disabled = scroll.scroll_vertical <= 2
		btn_dn.disabled = max_v > 0.0 and float(scroll.scroll_vertical) >= max_v - 2.0
	var step_scroll := func(delta: int):
		var max_v: int = maxi(0, int(vbar.max_value - vbar.page))
		var target := clampi(scroll.scroll_vertical + delta, 0, max_v)
		var tw := create_tween()
		tw.tween_property(scroll, "scroll_vertical", target, 0.18).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_callback(sync_scroll_btns)
	btn_up.pressed.connect(func(): step_scroll.call(-160))
	btn_dn.pressed.connect(func(): step_scroll.call(160))
	vbar.value_changed.connect(func(_val: float): sync_scroll_btns.call())
	vbar.changed.connect(sync_scroll_btns)
	sctrl.add_child(btn_up)
	sctrl.add_child(btn_dn)
	upd_sel.call()
	call_deferred("_sync_track_scroll", scroll, tbtns[sel_idx], sync_scroll_btns)
	if pending_mode != "trial":
		_diff_row(v)
	var nav := HBoxContainer.new()
	nav.alignment = BoxContainer.ALIGNMENT_CENTER
	nav.add_theme_constant_override("separation", 16)
	v.add_child(nav)
	var back := UiKit.button("ÎNAPOI", Color.html("4a5a6a"), 26, 180)
	back.pressed.connect(show_chars)
	nav.add_child(back)
	var nxt := UiKit.button("ÎNAINTE", Color.html("ff8a1f"), 30, 240)
	nxt.pressed.connect(func(): start_race(pending_mode, clampi(int(Game.sel["track"]), 0, TrackData.TRACKS.size() - 1)))
	nav.add_child(nxt)
	nxt.grab_focus()

func _sync_track_scroll(scroll: ScrollContainer, target_btn: Control, sync_cb: Callable) -> void:
	if is_instance_valid(scroll) and is_instance_valid(target_btn):
		scroll.ensure_control_visible(target_btn)
		sync_cb.call()

func show_cups() -> void:
	_clear()
	_shade(0.45)
	var v := _center_box(12)
	var h := UiKit.label("CUPE", 52, Color.html("ffcf3a"), 14)
	h.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(h)
	var sel_cup: int = clampi(int(Game.sel.get("cup", 0)), 0, Game.CUPS.size() - 1)
	Game.sel["cup"] = sel_cup
	var sel_l := UiKit.label("", 26, Color.WHITE, 8)
	sel_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(sel_l)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 24)
	grid.add_theme_constant_override("v_separation", 10)
	v.add_child(grid)
	var ccols := ["e5392b", "c8643c", "8e44c4", "2f9e44", "4a3a9a", "e8742a"]
	var cbtns: Array[Button] = []
	var upd_cup := func():
		var ci_sel: int = clampi(int(Game.sel["cup"]), 0, Game.CUPS.size() - 1)
		sel_l.text = UiKit.up("CUPĂ SELECTATĂ: %s" % Game.CUPS[ci_sel]["name"])
		for j in cbtns.size():
			_style_select(cbtns[j], Color.html(ccols[j % ccols.size()]), j == ci_sel)
	for ci in Game.CUPS.size():
		var cup: Dictionary = Game.CUPS[ci]
		var names := []
		for ti in cup["tracks"]:
			names.append(UiKit.up(String(TrackData.TRACKS[ti]["name"])))
		var best = Game.data["cups"].get(str(ci))
		var cell := VBoxContainer.new()
		cell.add_theme_constant_override("separation", 4)
		grid.add_child(cell)
		var b := UiKit.button("%s%s" % [cup["name"], ("  · LOCUL %s" % best) if best else ""], Color.html(ccols[ci % ccols.size()]), 24, 540)
		b.pressed.connect(func():
			Game.sel["cup"] = ci
			upd_cup.call())
		cell.add_child(b)
		cbtns.append(b)
		var l := UiKit.label(" · ".join(names), 17, Color.WHITE, 9, false)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.custom_minimum_size = Vector2(540, 0)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		cell.add_child(l)
	upd_cup.call()
	_diff_row(v)
	var nav := HBoxContainer.new()
	nav.alignment = BoxContainer.ALIGNMENT_CENTER
	nav.add_theme_constant_override("separation", 16)
	v.add_child(nav)
	var back := UiKit.button("ÎNAPOI", Color.html("4a5a6a"), 26, 180)
	back.pressed.connect(show_chars)
	nav.add_child(back)
	var nxt := UiKit.button("ÎNAINTE", Color.html("ff8a1f"), 30, 240)
	nxt.pressed.connect(func():
		var ci_go: int = clampi(int(Game.sel["cup"]), 0, Game.CUPS.size() - 1)
		var cup_go: Dictionary = Game.CUPS[ci_go]
		Game.cup_state = {"cup": ci_go, "race": 0, "points": {}}
		start_race("cup", cup_go["tracks"][0]))
	nav.add_child(nxt)
	nxt.grab_focus()

func show_settings() -> void:
	_clear()
	_shade(0.5)
	var v := _center_box(8)
	var h := UiKit.label("SETĂRI", 48, Color.html("ffcf3a"), 14)
	h.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(h)
	var opts := [["music", "MUZICĂ"], ["sfx", "EFECTE SONORE"], ["auto_gas", "ACCELERARE AUTOMATĂ"], ["vibrate", "VIBRAȚII"], ["screen_shake", "TREMUR CAMERĂ"]]
	for o in opts:
		var b := UiKit.button("", Color.html("2f7de0"), 22, 460)
		b.custom_minimum_size = Vector2(460, 50)
		var upd := func(): b.text = UiKit.up("%s: %s" % [o[1], "DA" if Game.setting(o[0]) else "NU"])
		upd.call()
		b.pressed.connect(func():
			Game.set_setting(o[0], not Game.setting(o[0]))
			upd.call()
			Sfx.refresh_music())
		v.add_child(b)
	var sm := UiKit.button("", Color.html("ff8a1f"), 22, 460)
	sm.custom_minimum_size = Vector2(460, 50)
	var sm_upd := func(): sm.text = UiKit.up("DIRECȚIE: %s" % ("ÎNCLINARE TELEFON" if Game.setting("steer_mode") == "tilt" else "JOYSTICK"))
	sm_upd.call()
	sm.pressed.connect(func():
		Game.set_setting("steer_mode", "joystick" if Game.setting("steer_mode") == "tilt" else "tilt")
		sm_upd.call())
	v.add_child(sm)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 10)
	v.add_child(row)
	var sens_n := ["MICĂ", "MEDIE", "MARE"]
	var sb := UiKit.button("", Color.html("ff8a1f"), 19, 225)
	sb.custom_minimum_size = Vector2(225, 50)
	var sb_upd := func(): sb.text = UiKit.up("SENSIBILITATE: %s" % sens_n[int(Game.setting("tilt_sens"))])
	sb_upd.call()
	sb.pressed.connect(func():
		Game.set_setting("tilt_sens", (int(Game.setting("tilt_sens")) + 1) % 3)
		sb_upd.call())
	row.add_child(sb)
	var ib := UiKit.button("", Color.html("ff8a1f"), 19, 225)
	ib.custom_minimum_size = Vector2(225, 50)
	var ib_upd := func(): ib.text = UiKit.up("INVERSAT: %s" % ("DA" if Game.setting("tilt_invert") else "NU"))
	ib_upd.call()
	ib.pressed.connect(func():
		Game.set_setting("tilt_invert", not Game.setting("tilt_invert"))
		ib_upd.call())
	row.add_child(ib)
	var qn: Array = VisualFx.QUALITY_NAMES
	var qb := UiKit.button(qn[clampi(int(Game.setting("quality")), 0, 3)], Color.html("8e44c4"), 21, 460)
	qb.custom_minimum_size = Vector2(460, 50)
	var note := UiKit.label("", 18, Color.html("ffcf3a"), 6, false)
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	qb.pressed.connect(func():
		note.text = UiKit.up(_cycle_quality())
		qb.text = UiKit.up(String(qn[clampi(int(Game.setting("quality")), 0, 3)])))
	v.add_child(qb)
	v.add_child(note)
	var back := UiKit.button("ÎNAPOI", Color.html("4a5a6a"), 24, 180)
	back.custom_minimum_size = Vector2(180, 52)
	back.pressed.connect(show_title)
	v.add_child(back)
	back.grab_focus()

# ---------------------------------------------------------------- race lifecycle
func start_race(mode: String, ti: int) -> void:
	_clear()
	if race:
		race.cleanup()
		race.queue_free()
	if bg:
		bg.queue_free()
		bg = null
		bg_kart = null
		bg_track = null
	race = Race.new()
	race.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(race)
	var grid := []
	if mode == "cup":
		if not Game.cup_state.has("roster"):
			var others := []
			for i in Game.CHARS.size():
				if i != Game.sel["char"]:
					others.append(i)
			others.shuffle()
			var ro: Array = others.slice(0, 7)
			ro.insert(5, Game.sel["char"])
			Game.cup_state["roster"] = ro
		grid = Game.cup_state["roster"].duplicate()
		if Game.cup_state.get("race", 0) > 0:
			# worst-placed start at the front, like a real grand prix
			var pts: Dictionary = Game.cup_state["points"]
			grid.sort_custom(func(a, b): return pts.get(str(a), 0) < pts.get(str(b), 0))
	race.setup(mode, ti, Game.sel["char"], Game.sel["diff"], Game.sel["laps"], grid)
	_apply_quality(race.track)
	race.finished.connect(_on_finished)
	race.pause_requested.connect(_pause)

func _end_race() -> void:
	if race:
		race.cleanup()
		race.queue_free()
		race = null
	get_tree().paused = false
	if not bg:
		_build_bg()
	Sfx.play_music("menu")

func _pause() -> void:
	if not race or get_tree().paused:
		return
	race.touch.release_controls()
	get_tree().paused = true
	Sfx.set_engine(false)
	Sfx.set_skid(false)
	_clear()
	_shade(0.55)
	var v := _center_box(14)
	var h := UiKit.label("PAUZĂ", 64, Color.html("ffcf3a"), 14)
	h.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(h)
	var c := UiKit.button("CONTINUĂ", Color.html("ff8a1f"), 28, 360)
	c.pressed.connect(func():
		_clear()
		get_tree().paused = false)
	v.add_child(c)
	if race.touch.tilt and race.touch.enabled:
		var calibrate_button := UiKit.button("CENTREAZĂ DIRECȚIA", Color.html("367088"), 24, 360)
		calibrate_button.pressed.connect(func():
			race.touch.calibrate()
			calibrate_button.text = "DIRECȚIE CENTRATĂ" if race.touch.tilt_ok else "SENZOR INDISPONIBIL")
		v.add_child(calibrate_button)
	var r := UiKit.button("REPORNEȘTE CURSA", Color.html("2f9e44"), 24, 360)
	r.pressed.connect(func():
		get_tree().paused = false
		start_race(race.mode, race.track_index))
	v.add_child(r)
	# live visual comfort / performance toggles (apply instantly, no restart except Ultra renderer switch)
	var qn: Array = VisualFx.QUALITY_NAMES
	var qb := UiKit.button(qn[clampi(int(Game.setting("quality")), 0, 3)], Color.html("8e44c4"), 20, 360)
	qb.pressed.connect(func():
		var note := _cycle_quality()
		qb.text = UiKit.up(String(qn[clampi(int(Game.setting("quality")), 0, 3)]) + ("\n" + note if note != "" else "")))
	v.add_child(qb)
	var shb := UiKit.button("", Color.html("367088"), 21, 360)
	var shb_upd := func(): shb.text = UiKit.up("TREMUR CAMERĂ: %s" % ("DA" if Game.setting("screen_shake") != false else "NU"))
	shb_upd.call()
	shb.pressed.connect(func():
		Game.set_setting("screen_shake", Game.setting("screen_shake") == false)
		shb_upd.call())
	v.add_child(shb)
	var q := UiKit.button("MENIU PRINCIPAL", Color.html("4a5a6a"), 24, 360)
	q.pressed.connect(func():
		_end_race()
		show_title())
	v.add_child(q)
	c.grab_focus()

func _on_finished(res: Dictionary) -> void:
	_clear()
	_shade(0.5)
	var v := _center_box(10)
	var place: int = res["place"]
	var title := ""
	if res["mode"] == "trial":
		title = "RECORD NOU!" if res.get("new_best", false) else "TIMP: " + Game.fmt_time(res["time"])
	else:
		title = "VICTORIE!" if place == 1 else "LOCUL %d" % place
	var h := UiKit.label(title, 64, Color.html("ffcf3a"), 14)
	h.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(h)
	var panel := UiKit.panel()
	v.add_child(panel)
	var g := GridContainer.new()
	g.columns = 4 if res["mode"] == "cup" else 3
	g.add_theme_constant_override("h_separation", 28)
	g.add_theme_constant_override("v_separation", 4)
	panel.add_child(g)
	if res["mode"] == "trial":
		var lines := [["TIMP TOTAL", Game.fmt_time(res["time"]), ""], ["CEL MAI BUN TUR", Game.fmt_time(res["best_lap"]), ""], ["RECORD PISTĂ", Game.fmt_time(Game.data["best"].get(str(res["track"]), 0.0)), ""]]
		for i in res["laps"].size():
			lines.append(["TUR %d" % (i + 1), Game.fmt_time(res["laps"][i]), ""])
		for ln in lines:
			for cell in ln:
				g.add_child(UiKit.label(cell, 26, Color.WHITE, 6, false))
	else:
		if res["mode"] == "cup":
			var pts: Dictionary = Game.cup_state["points"]
			for i in res["rows"].size():
				var ci: int = res["rows"][i]["ci"]
				pts[str(ci)] = pts.get(str(ci), 0) + Game.POINTS[i]
		for i in res["rows"].size():
			var r: Dictionary = res["rows"][i]
			var col := Color.html("ffcf3a") if r["player"] else Color.WHITE
			g.add_child(UiKit.label("%d." % (i + 1), 28, col, 6))
			g.add_child(UiKit.label(r["name"], 28, col, 6, false))
			g.add_child(UiKit.label(("" if r["fin"] else "~") + Game.fmt_time(r["time"]), 26, col, 6, false))
			if res["mode"] == "cup":
				g.add_child(UiKit.label("+%d  (%d)" % [Game.POINTS[i], Game.cup_state["points"][str(r["ci"])]], 26, col, 6, false))
	if res["mode"] != "trial" and place == 1:
		Game.data["wins"] = int(Game.data["wins"]) + 1
		Game.save_data()
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 14)
	v.add_child(row)
	if res["mode"] == "cup":
		var cs: Dictionary = Game.cup_state
		cs["race"] = int(cs["race"]) + 1
		var cup: Dictionary = Game.CUPS[cs["cup"]]
		if cs["race"] < cup["tracks"].size():
			var nb := UiKit.button("URMĂTOAREA CURSĂ", Color.html("ff8a1f"), 26, 340)
			nb.pressed.connect(func(): start_race("cup", cup["tracks"][cs["race"]]))
			row.add_child(nb)
			nb.grab_focus()
		else:
			var fb := UiKit.button("CLASAMENT FINAL", Color.html("ff8a1f"), 26, 340)
			fb.pressed.connect(_cup_final)
			row.add_child(fb)
			fb.grab_focus()
	else:
		var again := UiKit.button("ÎNCĂ O DATĂ", Color.html("ff8a1f"), 26, 280)
		again.pressed.connect(func(): start_race(res["mode"], res["track"]))
		row.add_child(again)
		again.grab_focus()
		var menu := UiKit.button("MENIU", Color.html("4a5a6a"), 26, 200)
		menu.pressed.connect(func():
			_end_race()
			show_title())
		row.add_child(menu)

func _cup_final() -> void:
	var pts: Dictionary = Game.cup_state["points"]
	var order: Array = Game.cup_state.get("roster", range(Game.CHARS.size())).duplicate()
	order.sort_custom(func(a, b): return pts.get(str(a), 0) > pts.get(str(b), 0))
	var my_place := maxi(1, order.find(Game.sel["char"]) + 1)
	var key := str(Game.cup_state["cup"])
	var prev = Game.data["cups"].get(key)
	if prev == null or my_place < int(prev):
		Game.data["cups"][key] = my_place
		Game.save_data()
	_end_race()
	_clear()
	_shade(0.4)
	var v := _center_box(10)
	var h := UiKit.label("AI CÂȘTIGAT CUPA!" if my_place == 1 else "LOCUL %d ÎN CUPĂ" % my_place, 60, Color.html("ffcf3a"), 14)
	h.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(h)
	var panel := UiKit.panel()
	v.add_child(panel)
	var g := GridContainer.new()
	g.columns = 3
	g.add_theme_constant_override("h_separation", 30)
	panel.add_child(g)
	for i in order.size():
		var ci: int = order[i]
		var col := Color.html("ffcf3a") if ci == Game.sel["char"] else Color.WHITE
		g.add_child(UiKit.label("%d." % (i + 1), 30, col, 6))
		g.add_child(UiKit.label(Game.CHARS[ci]["name"], 30, col, 6, false))
		g.add_child(UiKit.label("%d PUNCTE" % pts.get(str(ci), 0), 28, col, 6, false))
	var b := UiKit.button("MENIU", Color.html("ff8a1f"), 28, 240)
	b.pressed.connect(show_title)
	v.add_child(b)
	b.grab_focus()
	if my_place <= 3:
		Sfx.play("win")
