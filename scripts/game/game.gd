extends Node3D
## Main game controller: owns the simulation objects, maps them to visuals,
## handles input, menus, game modes, crashes, rewards and the test harness.
##
## Dev flags (after `--` on the command line):
##   --play            start driving immediately
##   --autopilot       a simple bot drives (for screenshots and soak tests)
##   --mode=M          endless | twoway | time
##   --env=E           day | sunset | night
##   --screen=S        open a menu screen (garage, modes, missions, settings)
##   --cash=N          give cash (testing the garage)
##   --shots=a,b,c     save screenshots at these times (seconds)
##   --shot-prefix=P   path prefix for screenshots
##   --quit-at=S       quit after S seconds
##   --bench           print frame time stats on quit
##   --uncapped        with --bench: V-Sync off, and the renderer's own GPU / CPU times reported
##   --seed=N          fixed traffic seed
##   --car=id          player car
##   --menu            count time (for shots) while in the menu
##   --cam=VIEW        near | top | cockpit for this session (not saved)
##   --paint=N         garage: preview paint swatch N (with --screen=garage)
##   --livery=N        garage: PAINT tab, preview livery N (none roof stripes both)
##   --finish=N        garage: PAINT tab, preview finish N (gloss metallic matte pearl)
##   --brake-at=S      brake hard for 4 s from S seconds
##   --menu-at=S       press pause > MENU at S seconds (the race still pays out)
##   --wreck-at=M      first crash site after M metres (default 900)
##   --steer=MODE      buttons (arrows) | wheel | tilt (GYRO) steering
##   --no-hud          hide all 2D UI (clean shots for store graphics)
##   --no-merge        traffic cars keep body, details and mirrors apart (A/B screenshots)
##   --district=D      city | country: every stretch of road the same kind (A/B screenshots)
##   --road-at=M       start M metres into the road plan (bends, tunnels: first tunnel ~2040 m)
##   --supersample=K   render 3D at K x the window resolution (store screenshots)
##   --no-autopause    keep driving when the window loses focus (recordings)
##   --slow=MS         add MS to every frame (tests the automatic quality step-down)
##   --slow-gpu=MS     add MS x (3D scale)^2 to every frame (a GPU-bound phone)
##   --crash-at=S,...  force a crash into the nearest car ahead at S seconds (dents, the last one wrecks)
##   --restart         with --autopilot: start a new run as soon as the results show (--bench also reports a tilted car)
##   --flow-at=S       start Flow Drive at S seconds (store screenshots)
##   --fps             show the FPS counter
##   --safe-gfx=on|off safe graphics (what a crash switches on automatically)
##   --popup=SIZE      NEAR MISS text size: s m l xl
##   --census=S        at S seconds print draw calls per object group (performance work)
##   --memlog          with --bench: print memory every ~10 s (leak hunting)
##   --pause-at=S      open the pause menu at S seconds (screenshots)
##   --pop-at=S        show the exhaust flame from S seconds on (screenshots)
##   --nitro-at=S      fill the nitro charge at S seconds (the autopilot fires it)
##   --skin=TONE       hand skin tone in the cockpit view (light medium tan brown dark)

enum State { MENU, PLAYING, PAUSED, CRASHING, RESULTS }

const UI_PHONE_SCALE := 1.3
## Menus need about this many layout units of width. Squarer screens
## (iPads 4:3, Android tablets 16:10, older 16:9 phones) get less than the
## full phone enlargement, so nothing is pushed off the right edge.
const UI_MIN_WIDTH := 1180.0
var _phone_ui := false
const CRASH_TIME := 3.0     ## real seconds from impact to the results (tap skips)
const CHECKPOINT_M := 2000.0
## Camera views, in the order the in-game camera button cycles them.
## Crushed versions of traffic cars, for crash sites (tools/blender/build_cars.py WRECKS).
const WRECK_MODELS := {"tr_solstice": "tr_solstice_wreck", "tr_vortex": "tr_vortex_wreck"}
const CAMERA_VIEWS := ["near", "top", "cockpit"]
const CAMERA_NAMES := {"near": "CHASE", "top": "TOP", "cockpit": "COCKPIT"}

var world: HighwayWorld
var camera: ChaseCamera
var cockpit: Cockpit
var hud: Hud
var menu: MenuUI
var audio: AudioDirector
var crash_fx: CrashFx
var drive_fx: DriveFx   ## skid marks, tyre/exhaust/engine smoke of the player's car
var player_root: Node3D
var player_view: CarVisual
var model := VehicleModel.new()
var score := ScoreModel.new()
var sim := TrafficSim.new()
var save := SaveData.new()
var car_data: Dictionary
var state := State.MENU
var player_z := 0.0
var mode := "endless"
var env := "day"

var _views := {}      # agent id -> CarVisual
var _sites := {}      # wreck agent id -> CrashSite (cones, smoke) and whether it was announced
var _pools := {}      # type index -> Array of free CarVisual
var _prev_x := {}     # agent id -> x last frame
var _oncoming: Array[Dictionary] = []  # visual-only traffic on the other carriageway
var _crash := {}
var _menu_t := 0.0
var _menu_drag := 0.0
var _flash: ColorRect
var _fx: ColorRect
var _fx_flow := 0.0
var _paint_refl := -1.0
var _street_city := 0.0
## Nitro: charge 0..1 filled by near misses; _nitro_t > 0 while a boost burns.
var _nitro := 0.0
var _nitro_t := 0.0
const NITRO_TIME := 3.2
var _turbo_t := 0.0         ## turbo gas left burning (s)
const TURBO_TIME := 4.0
var _showroom: MeshInstance3D
var _fx_time := 0.0
var _scraping := false
var _loaded_car := ""
## The car the cockpit rig was last built for. The rig is built only when the
## cockpit view is first used, not at start-up: fresh iPhone installs of 1.1
## froze at launch while loading it (build 18 startup log).
var _cockpit_car := ""
var _cockpit_on := false
var _cabin_looks: Array[Material] = []   ## keeps the cockpit's shaders ready (_warm_up)
var _warm_cabin: Node3D
var _time_left := 0.0
var _next_cp := CHECKPOINT_M
var _checkpoints := 0
var _tilt := TiltSteer.new()
var _last_gravity := Vector2.ZERO
var _no_motion_t := 0.0     ## seconds of GYRO steering with no sensor data
var _horn_on := false
var _horn_cool := 0.0
var _invuln := 0.0                       # ghost time after a crash you drive through
var _wrecks: Array[Dictionary] = []      # cars knocked aside, animated, no collisions

# dev harness
var _args := {}
var _splash: Splash   ## the opening loading screen (normal launches; harness runs skip it unless --splash)
## Start-up runs over many frames behind the loading screen.
var _built := false              ## everything below exists; until then the game does not run or save
var _warming := false            ## shaders are being built
var _warm: ShaderWarmUp
var _warm_temp: Array[Node] = [] ## objects that exist only for the warm-up
var _warm_lamps: Array = []      ## lamps switched off for a moment during the warm-up
var _warm_was_wet := false
var _shots: Array[float] = []
var _frame_times: PackedFloat32Array = []
var _gpu_ms: PackedFloat32Array = []   ## --uncapped: the renderer's GPU and CPU time per frame
var _cpu_ms: PackedFloat32Array = []
## Automatic 3D resolution: slower phones drop render resolution until the
## game holds its frame rate (the HUD stays sharp). 1.0 = native.
var _auto_scale := 1.0
var _perf_t := 0.0
var _perf_frames := 0
var _perf_slow := 0
var _shadows_cut := false
var _scale_done := false      ## lowering resolution did not help on this device
var _perf_done := false       ## stopped adapting
var _perf_last := ""          ## the step taken after the last window: "scale" | "shadows" | ""
var _perf_prev_fps := 0.0     ## frame rate before that step
const AUTO_SCALE_MIN := 0.75  ## below this the picture looks soft even with FSR
const MAX_STEP_DT := 0.05     ## longer frames (hitches) are simulated as 50 ms
var _run_dt := 0.0            ## unclamped frame time (the bench measures real frames)
var _dt_avg := 0.0            ## smoothed frame time for steady frames
var _fps_label: Label
var _fps_t := 0.0
var _fps_frames := 0
var _fps_worst := 0.0
## Bends: in a curve the car is pushed gently to the outside, so you steer a
## little to hold your lane (m/s sideways per m/s^2 of cornering).
const CURVE_PUSH := 0.25
var _bent: Array = []         ## [node, its straight transform] bent onto the curve this frame
var _lights_on := false
var _recent_paints: Array = []
var _run_time := 0.0
var _cap_t := 0.0
## --profile (with --bench): CPU time per game system, summed over the run.
var _last_events: PackedStringArray = []
var _prof := {}
var _prof_t := 0
var _prof_on := false


func _pmark(key: String) -> void:
	if not _prof_on:
		return
	var now := Time.get_ticks_usec()
	_prof[key] = _prof.get(key, 0) + now - _prof_t
	_prof_t = now


## Start-up log: one line per stage, with milliseconds since launch, to the
## device log (Xcode / Android logcat) and to user://logs/godot.log, which
## the iPhone Files app can open (Files > On My iPhone > FLOWLINE > logs).
## Playtest: fresh iPhone installs of 1.1 stayed on the launch picture; this
## shows how far start-up gets.
func _stage(what: String) -> void:
	StartupLog.mark(what)


func _ready() -> void:
	_stage("game script running: %s %s, %s, %s" % [OS.get_name(), OS.get_version(), OS.get_model_name(),
			RenderingServer.get_video_adapter_name()])
	RenderingServer.frame_post_draw.connect(func(): _stage("first frame drawn"), CONNECT_ONE_SHOT)
	# The game is English-only. On a phone set to Hebrew or Arabic, Godot would
	# take the phone's language and flip every screen right-to-left (buttons
	# swapped, HUD pushed off the edge). Keep English, left-to-right, always
	# (project.godot root_node_layout_direction = Left-to-Right).
	_stage("phone language %s, game uses en" % OS.get_locale())
	TranslationServer.set_locale("en")
	_parse_args()
	if _args.is_empty() or _args.has("splash"):
		_splash = Splash.new()
		add_child(_splash)
		if _args.has("splash-shots"):   # harness: --splash-shots=0.5,1.5,... real seconds after launch
			for s in str(_args["splash-shots"]).split(","):
				get_tree().create_timer(float(s)).timeout.connect(
						_screenshot.bind("%s_splash_%04.1f.png" % [_args.get("shot-prefix", "user://shot"), float(s)]))
	set_process(false)
	set_process_input(false)
	set_process_unhandled_input(false)
	_setup_input()
	# No software frame cap anywhere: V-Sync paces frames to the screen.
	# (Android used to be capped at 60 by a timer; on 90/120 Hz phones that
	# delivered frames unevenly, 8 ms then 25 ms, which read as stutter and
	# fooled the quality watchdog into lowering the resolution mid-run.)
	Engine.max_fps = 0
	# Phone heat: a 90/120 Hz screen let V-Sync run the game at 120 fps, twice
	# the GPU work of 60. Android is asked to run the panel itself at 60 Hz
	# (even V-Sync pacing, panel draws less too); iOS has high refresh off in
	# the project settings. Menus and pause drop to 30 fps (_update_frame_cap).
	if OS.get_name() == "Android" and Engine.has_singleton("FlowlineDisplay"):
		Engine.get_singleton("FlowlineDisplay").setRefreshRate(60.0)
	if _args.has("uncapped"):   # harness: no V-Sync, so frame times are the real work (cost comparisons)
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	# Google Play Age Signals (age assurance laws, e.g. California and Brazil
	# from January 2027): asks Play once per launch; only where sharing is
	# mandatory does it request the age signal. Nothing is stored or used -
	# the game is the same for every age. See addons/flowline_age_signals.
	if OS.get_name() == "Android" and Engine.has_singleton("FlowlineAgeSignals"):
		var age := Engine.get_singleton("FlowlineAgeSignals")
		age.age_signals_done.connect(func(status: String) -> void: print("age signals: ", status))
		age.check()
	# Phones get a gas pedal; a mouse can't hold gas and steer at once.
	var phone := OS.has_feature("mobile") or OS.has_feature("web_android") or OS.has_feature("web_ios")
	save.settings["gas"] = "pedal" if phone else "auto"
	# A phone screen is small in the hand: draw all menus and the HUD 1.3x
	# larger there (the layouts then see about 985 x 554 units).
	_phone_ui = phone or _args.has("phone")
	if _args.get("safe", "") == "iphone":   # harness: an iPhone's notch + home bar, landscape (874 x 402 pt, insets 62/62/21)
		Hud.fake_insets = Vector4(62.0 / 874.0, 0.0, 62.0 / 874.0, 21.0 / 402.0)
		MenuUI.fake_insets = Hud.fake_insets
	_update_ui_scale()
	get_tree().root.size_changed.connect(_update_ui_scale)
	_stage("loading save (%s)" % ("found" if FileAccess.file_exists(save.path) else "none: fresh install"))
	var had_save := save.load_from_disk()
	_stage("save ready (%s), car %s" % ["loaded" if had_save else "new defaults", save.selected_car])
	_check_last_drive()
	if _args.has("steer"):  # harness: buttons | wheel | tilt (GYRO)
		save.settings["controls"] = _args["steer"]
	if _args.has("theme"):  # harness: light | dark
		save.settings["theme"] = _args["theme"]
	if _args.has("safe-gfx"):  # harness: on | off
		save.settings["safe_gfx"] = _args["safe-gfx"]
	if _args.has("popup"):  # harness: s | m | l | xl popup text size
		save.settings["popup"] = _args["popup"]
	if _args.has("fps"):  # harness: show the FPS counter
		save.settings["fps"] = "on"
	if _args.has("skin"):  # harness: light | medium | tan | brown | dark (cockpit hands)
		save.settings["skin"] = _args["skin"]
	if _args.has("cash"):
		save.cash = int(_args["cash"])
	if _args.has("car") and CarCatalog.has_player_car(_args["car"]):
		if not save.owned_cars.has(_args["car"]):
			save.owned_cars.append(_args["car"])
		save.selected_car = _args["car"]
	# From here on it is slow: let the loading screen appear first, with a bar
	# that moves, and draw no half-built road behind it.
	get_viewport().disable_3d = true
	await _load_step(0.05)
	await _load_step(0.05)
	world = HighwayWorld.new()
	if _args.has("district"):   # harness: city | country everywhere (A/B screenshots)
		HighwayWorld.district_override = 1 if _args["district"] == "city" else 0
	if _args.has("road-at"):
		world.curve.offset = float(_args["road-at"])
	add_child(world)
	_stage("building the world")
	world.build()
	_stage("world built")
	await _load_step(0.15)
	camera = ChaseCamera.new()
	add_child(camera)
	camera.current = true
	_stage("camera added")
	cockpit = Cockpit.new()
	cockpit.visible = false
	camera.add_child(cockpit)
	_stage("cockpit node added")

	player_root = Node3D.new()
	add_child(player_root)
	player_view = CarVisual.new()
	player_view.persistent_lights = true
	player_root.add_child(player_view)
	_stage("player car node added")
	# Showroom turntable under the car on the home and garage screens.
	_showroom = MeshInstance3D.new()
	var disc := PlaneMesh.new()
	disc.size = Vector2(6.8, 6.8)
	_showroom.mesh = disc
	var sm := ShaderMaterial.new()
	sm.shader = preload("res://shaders/showroom.gdshader")
	_showroom.material_override = sm
	_showroom.position.y = 0.015
	_showroom.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	player_root.add_child(_showroom)
	_stage("turntable added, showing the car")
	_show_car(save.selected_car, CarCatalog.paint_for(save.selected_car, save.paint_index(save.selected_car)),
			save.rim_index(save.selected_car))

	sim.lanes = HighwayWorld.LANES
	sim.lane_width = HighwayWorld.LANE_W
	sim.types.clear()
	for t in CarCatalog.TRAFFIC:
		sim.types.append(t)
		if WRECK_MODELS.has(t["id"]):
			sim.wreck_types.append(sim.types.size() - 1)
		if t["id"] == "t_police":
			sim.police_type = sim.types.size() - 1
	if _args.has("seed"):
		sim.rng.seed = int(_args["seed"])
	if _args.has("wreck-at"):
		sim.crash_first = float(_args["wreck-at"])
	_stage("car shown, preparing traffic")
	await _load_step(0.2)
	await _prewarm_pools()
	_stage("traffic ready")

	audio = AudioDirector.new()
	add_child(audio)
	audio.exhaust_pop.connect(func(k: float): player_view.exhaust_pop(k))
	crash_fx = CrashFx.new()
	add_child(crash_fx)
	drive_fx = DriveFx.new()
	add_child(drive_fx)

	var layer := CanvasLayer.new()
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	layer.visible = not _args.has("no-hud")
	camera.smooth = _args.has("smooth-cam")
	add_child(layer)
	_fx = ColorRect.new()
	_fx.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fx.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var fx_mat := ShaderMaterial.new()
	fx_mat.shader = load("res://shaders/speed_fx.gdshader")
	_fx.material = fx_mat
	_fx.visible = false
	layer.add_child(_fx)
	_flash = ColorRect.new()
	_flash.color = Color(1, 1, 1, 0)
	_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_flash)
	hud = Hud.new()
	hud.process_mode = Node.PROCESS_MODE_ALWAYS
	layer.add_child(hud)
	# FPS counter (Settings > FPS counter): frames per second and the worst
	# frame of the last second, so testers can report what their phone does.
	_fps_label = Label.new()
	_fps_label.add_theme_font_size_override("font_size", 22)
	_fps_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_fps_label.add_theme_constant_override("outline_size", 6)
	_fps_label.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_fps_label.offset_top = 64
	_fps_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_fps_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fps_label.visible = false
	hud.add_child(_fps_label)
	hud.pause_pressed.connect(func(): audio.click(); set_paused(true))
	hud.camera_pressed.connect(func(): audio.click(); _cycle_camera())
	hud.turbo_pressed.connect(_fire_turbo)
	hud.resume_pressed.connect(func(): audio.click(); set_paused(false))
	hud.popup_size_step.connect(_step_popup_size)
	hud.restart_pressed.connect(func(): audio.click(); restart())
	hud.menu_pressed.connect(func(): audio.click(); _quit_to_menu())
	hud.end_pressed.connect(func():
		audio.click()
		set_paused(false)
		_finish_run("RUN ENDED"))
	_stage("audio and HUD ready")
	await _load_step(0.33)
	menu = MenuUI.new()
	menu.skip_daily = _args.has("no-daily")
	layer.add_child(menu)
	menu.setup(save)
	menu.clicked.connect(func(): audio.click())
	menu.play_requested.connect(func(m: String, e: String): start_run(m, e))
	menu.preview_changed.connect(_show_car)
	menu.settings_changed.connect(_apply_settings)
	_apply_settings()

	_reset_player()
	_enter_menu()
	_built = true
	set_process(true)
	set_process_input(true)
	set_process_unhandled_input(true)
	_stage("menu ready")
	if _args.has("screen"):
		menu._g_tab = _args.get("tab", menu._g_tab)  # harness: upgrade | paint | rims | plate
		menu.show_screen(_args["screen"])
		if _args.has("paint"):  # harness: preview a paint swatch in the garage
			menu._pending_paint = int(_args["paint"])
			menu._preview()
		if _args.has("livery"):  # harness: preview a livery on the garage's PAINT tab
			menu._g_tab = "paint"
			menu._pending_livery = int(_args["livery"])
			menu._refresh_garage()
		if _args.has("finish"):  # harness: preview a paint finish on the garage's PAINT tab
			menu._g_tab = "paint"
			menu._pending_finish = int(_args["finish"])
			menu._refresh_garage()
	_menu_camera(0.0)
	await _load_step(0.35)
	await _warm_up()
	if _args.has("play") or _args.has("autopilot"):
		start_run(_args.get("mode", save.last_mode), _args.get("env", "day"))


## One part of loading is done: draw a frame, so the bar moves and the phone
## sees a game that answers. Test drives without the screen load in one go.
func _load_step(p: float) -> void:
	if is_instance_valid(_splash):
		_splash.progress(p)
		await get_tree().process_frame


func _parse_args() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		_args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	if _args.has("shots"):
		for s in str(_args["shots"]).split(","):
			_shots.append(float(s))


func _setup_input() -> void:
	var binds := {
		"steer_left": [KEY_LEFT, KEY_A], "steer_right": [KEY_RIGHT, KEY_D],
		"brake": [KEY_DOWN, KEY_S, KEY_SPACE], "turbo": [KEY_T], "pause": [KEY_ESCAPE, KEY_P],
		"gas": [KEY_UP, KEY_W], "horn": [KEY_H], "camera": [KEY_C], "nitro": [KEY_SHIFT, KEY_N],
	}
	for action in binds:
		if InputMap.has_action(action):
			continue
		InputMap.add_action(action)
		for k in binds[action]:
			var ev := InputEventKey.new()
			ev.physical_keycode = k
			InputMap.action_add_event(action, ev)


## NEAR MISS / CLOSE CALL text sizes (setting "popup").
const POPUP_ORDER := ["s", "m", "l", "xl"]
const POPUP_SIZES := {"s": 0.75, "m": 1.0, "l": 1.25, "xl": 1.5}
const POPUP_NAMES := {"s": "SMALL", "m": "MEDIUM", "l": "LARGE", "xl": "X-LARGE"}


## Pause menu A- / A+: one size step, saved, with a sample so you see it.
func _step_popup_size(dir: int) -> void:
	audio.click()
	var i := clampi(POPUP_ORDER.find(save.settings.get("popup", "m")) + dir, 0, POPUP_ORDER.size() - 1)
	save.settings["popup"] = POPUP_ORDER[i]
	save.save_to_disk()
	_apply_settings()
	hud.popup("CLOSE CALL", "+180", Hud.ACCENT)


func _apply_settings() -> void:
	audio.apply_settings(save.settings)
	hud.mph = save.settings.get("units", "kmh") == "mph"
	hud.set_controls(save.steer_for(save.selected_car), save.settings.get("gas", "pedal") == "auto")
	cockpit.set_skin(save.settings.get("skin", "medium"))
	_fps_label.visible = save.settings.get("fps", "off") == "on"
	var ps: String = save.settings.get("popup", "m")
	hud.popup_scale = POPUP_SIZES.get(ps, 1.0)
	hud.set_popup_size_text(POPUP_NAMES.get(ps, "MEDIUM"))
	# iPhones report the tilt mirrored compared with Android and browsers
	# (playtest: turning right steered left), so iOS starts flipped. The
	# Gyro setting flips it again for any phone that still gets it wrong.
	_tilt.invert = (save.settings.get("gyro", "normal") == "invert") != (OS.get_name() == "iOS")
	_apply_camera()
	if OS.has_feature("web") and save.settings.get("controls", "buttons") == "tilt":
		JavaScriptBridge.eval("window.__wantMotion = true")  # lets the page ask iOS for motion access
	_apply_quality()
	if state == State.MENU:
		_show_car(save.selected_car, CarCatalog.paint_for(save.selected_car, save.paint_index(save.selected_car)),
				save.rim_index(save.selected_car))


func _apply_quality() -> void:
	var safe: bool = save.settings.get("safe_gfx", "off") == "on"
	var high: bool = save.settings.get("quality", "high") == "high" and not safe
	world.set_quality(high and not _shadows_cut)
	get_viewport().scaling_3d_scale = (1.0 if high else 0.75) * _auto_scale * _phone_res_scale()
	# Below native resolution, FSR upscales with edge-aware sharpening instead
	# of a plain bilinear stretch (Vulkan/Metal only; the web build keeps bilinear).
	var vp := get_viewport()
	var fsr_ok := RenderingServer.get_current_rendering_method() != "gl_compatibility"
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR if fsr_ok and vp.scaling_3d_scale < 0.999 			else Viewport.SCALING_3D_MODE_BILINEAR
	vp.fsr_sharpness = 0.35
	if _args.has("supersample"):  # store screenshots: render 3D at this multiple, sharper when upscaled
		get_viewport().scaling_3d_scale = float(_args["supersample"])
	cockpit.low_cost = not high or _shadows_cut or _auto_scale < 0.999
	cockpit.side_mirror_live = not safe


## Phone heat: phone screens have 1080-1440 pixel short sides, far more than
## a 6-inch picture needs while moving fast. The 3D image is drawn at most
## 1000 pixels tall (iPhone: FSR-sharpened upscale), the HUD stays sharp.
## 1080p phones draw 7% fewer pixels (no visible softening), 1440p ones about half.
func _phone_res_scale() -> float:
	if not (_phone_ui or _args.has("cap")) or _args.has("supersample"):
		return 1.0
	var sz := get_window().size
	var short_side := float(mini(sz.x, sz.y))
	return clampf(1000.0 / short_side, 0.55, 1.0) if short_side > 0.0 else 1.0


## Watches the frame rate while driving. If over 3 s more than a quarter of
## frames miss the target (60 fps, or the screen's rate if lower), the 3D
## image is rendered 10% smaller, down to 75% (FSR-upscaled); after that the sun shadows go.
## Every step must buy at least 5% more frames, or it is undone: a phone
## held back by its CPU (or an emulator) would only get blurrier.
## Fast phones (and the iPhone) never trigger it.
func _watch_performance(real_dt: float) -> void:
	if _run_time < 3.0 or _perf_done or _args.has("bench"):
		return
	# Judged on the AVERAGE frame rate over 3 s: uneven single frames (frame
	# pacing on 90/120 Hz screens) must never trigger a quality drop.
	var hz := DisplayServer.screen_get_refresh_rate()
	var want := clampf(hz if hz > 0.0 else 60.0, 30.0, float(_drive_cap()))
	_perf_t += real_dt
	_perf_frames += 1
	if _perf_t < 3.0:
		return
	var fps := _perf_frames / _perf_t
	var slow := fps < want * 0.8
	if slow and _perf_last != "" and fps < _perf_prev_fps * 1.05:
		if _perf_last == "scale":  # resolution is not the bottleneck: back up, try shadows
			_auto_scale = minf(1.0, _auto_scale + 0.1)
			_scale_done = true
		else:  # nothing helps: put everything back and stop watching
			_shadows_cut = false
			_perf_done = true
		_perf_last = ""
		_apply_quality()
		print("auto quality: no gain (%.0f fps), undone: 3D scale %.2f, sun shadows %s" % [
				fps, _auto_scale, not _shadows_cut])
	elif slow:
		if not _scale_done and _auto_scale > AUTO_SCALE_MIN + 0.001:
			_auto_scale = maxf(AUTO_SCALE_MIN, _auto_scale - 0.1)
			_perf_last = "scale"
		elif not _shadows_cut:
			_shadows_cut = true
			_perf_last = "shadows"
		else:
			_perf_done = true
		_perf_prev_fps = fps
		_apply_quality()
		print("auto quality: %.0f fps -> 3D scale %.2f, sun shadows %s" % [fps, _auto_scale, not _shadows_cut])
	else:
		_perf_last = ""
	_perf_t = 0.0
	_perf_frames = 0
	_perf_slow = 0


## Phone UI enlargement, as large as the screen's shape allows (see UI_MIN_WIDTH).
## Also runs when the window changes (rotation, split screen, resizing).
func _update_ui_scale() -> void:
	var root := get_tree().root
	var k := 1.0
	if _phone_ui:
		var win := Vector2(DisplayServer.window_get_size())
		if win.x > 0.0 and win.y > 0.0:
			k = clampf(ui_width_units(win) / UI_MIN_WIDTH, 1.0, UI_PHONE_SCALE)
	if not is_equal_approx(root.content_scale_factor, k):
		root.content_scale_factor = k


## Layout width at scale 1 for a window (1280 x 720 base, stretch "expand").
static func ui_width_units(win: Vector2) -> float:
	return 720.0 * win.x / win.y if win.x / win.y >= 1280.0 / 720.0 else 1280.0


## Loads (or recolours) the car shown in the menu and driven in a run.
func _show_car(id: String, paint: Color, rim: int, finish := -1, livery := -1) -> void:
	if _args.has("model"):   # harness: any model on the turntable (traffic, wrecks)
		id = _args["model"]
	if _loaded_car != id:
		StartupLog.mark("car setup %s" % id)
		player_view.setup(id, paint)
		_loaded_car = id
		if _cockpit_on:   # already driving from the seat: swap the rig now
			_ensure_cockpit()
	player_view.set_paint(paint)
	player_view.set_rim(rim)
	player_view.set_paint_finish(finish if finish >= 0 else save.finish_index(id))
	player_view.set_livery(livery if livery >= 0 else save.livery_index(id))
	StartupLog.mark("car plate")
	player_view.set_plate(save.plate)
	# Bikes are shown closer (_menu_camera): a smaller turntable.
	var ts := 0.72 if player_view.is_bike else 1.0
	_showroom.scale = Vector3(ts, 1.0, ts)
	(_showroom.material_override as ShaderMaterial).set_shader_parameter("car_size",
			Vector2(player_view.width, player_view.length) / ts)


# ------------------------------------------------------------------ states

func _reset_player() -> void:
	# Put bent objects back first: otherwise the next frame's _unbend()
	# restores the pose saved before this reset (a wrecked car on a bend
	# started the next run on its side or roof).
	_unbend()
	car_data = CarCatalog.player_car(save.selected_car)
	model.configure(Progression.stats_for(car_data, save.car_levels(car_data["id"])))
	model.speed = 0.0 if state == State.MENU else 22.0
	model.x = sim.lane_x(2)
	model.lat_vel = 0.0
	model.steer_input = 0.0
	player_z = 0.0
	player_root.position = Vector3(model.x, 0, player_z)
	player_root.rotation = Vector3.ZERO
	world.update(player_z)


func _enter_menu() -> void:
	state = State.MENU
	RenderingServer.global_shader_parameter_set("car_street", Vector4.ZERO)   # the garage: no street to mirror
	RenderingServer.global_shader_parameter_set("player_beam", Vector4.ZERO)
	_mark_driving(false)
	get_tree().paused = false
	Engine.time_scale = 1.0
	_clear_traffic()
	audio.stop_engine()
	_fx.visible = false
	_flash.color.a = 0.0
	hud.hide_all()
	_cockpit_on = false
	cockpit.visible = false
	_set_env(save.last_env if save.level() >= menu._env_need(save.last_env) else "day")
	player_view.set_headlights(world.is_night)
	_lights_on = world.is_night
	player_view.set_fill_light(world.is_night)
	_reset_player()
	_show_car(save.selected_car, CarCatalog.paint_for(save.selected_car, save.paint_index(save.selected_car)),
			save.rim_index(save.selected_car))
	player_view.set_parked(true)
	_showroom.visible = false  # no turntable disc under the menu car (removed build 58)
	menu.visible = true
	menu.show_screen("home")


func _set_env(e: String) -> void:
	env = e
	world.apply_env(e)
	CarVisual.set_night(world.is_night)
	CarVisual.set_wet(get_tree(), world.is_night and state != State.MENU)
	cockpit.set_night(world.is_night)


func start_run(m := "endless", e := "day") -> void:
	if state == State.PLAYING:
		return
	_end_warm_up()
	mode = m if SaveData.MODES.has(m) else "endless"
	get_tree().paused = false
	Engine.time_scale = 1.0
	_clear_traffic()
	_set_env(e)
	menu.visible = false
	_showroom.visible = false
	score = ScoreModel.new()
	_reset_nitro()
	state = State.PLAYING
	_mark_driving(true)
	CarVisual.set_wet(get_tree(), world.is_night)
	_show_car(save.selected_car, CarCatalog.paint_for(save.selected_car, save.paint_index(save.selected_car)),
			save.rim_index(save.selected_car))
	_reset_player()
	model.speed = 22.0
	# Two-way: the two left lanes carry oncoming traffic.
	if mode == "twoway":
		sim.lane_dir = [1, 1, -1, -1]
		sim.lane_speeds = [23.0, 19.5, 25.0, 21.0]
	else:
		sim.lane_dir = [-1, -1, -1, -1]
		sim.lane_speeds = [31.0, 27.0, 23.5, 20.0]
	world.set_two_way(mode == "twoway")
	for a in sim.populate(player_z, 0.0):
		_on_spawn(a)
	_time_left = 60.0 if mode == "time" else -1.0
	_next_cp = CHECKPOINT_M
	_checkpoints = 0
	player_view.set_headlights(world.is_night)
	_lights_on = world.is_night
	player_view.set_fill_light(world.is_night)
	camera.h_offset = 0.0
	_apply_camera()
	_tilt.calibrate = true
	if save.settings.get("controls", "buttons") == "tilt":
		hud.popup("GYRO STEERING", "Turn the phone like a wheel. How you hold it now is straight", Color.WHITE)
	_no_motion_t = 0.0
	camera.snap(player_root.position)
	hud.show_playing()
	if _safe_notice:
		_safe_notice = false
		hud.popup("SAFE GRAPHICS ON", "The game closed unexpectedly last time  ·  turn it off in Settings", Color.WHITE)
	hud.set_timer(_time_left, _next_cp / 1000.0)
	hud.set_bonus("")
	audio.bike = player_view.is_bike
	audio.electric = CarCatalog.player_car(save.selected_car).get("ev", false)
	player_view.set_parked(false)
	drive_fx.reset()
	drive_fx.attach(player_view.rear_wheel_points().size(), player_view.pipe_points().size())
	hud.set_controls(save.steer_for(save.selected_car), save.settings.get("gas", "pedal") == "auto")
	audio.start_engine()
	_horn_on = false
	_fx.visible = true
	_fx_flow = 0.0
	_run_time = 0.0


func restart() -> void:
	_bank_unfinished_run()
	state = State.RESULTS
	start_run(mode, env)


func _quit_to_menu() -> void:
	_bank_unfinished_run()
	_enter_menu()


## Leaving a race through the pause menu (MENU or RESTART) keeps what it
## earned: cash, XP, distance, missions (playtest: "make sure the game saves
## old data"). Races that ended already (results screen) were paid then.
func _bank_unfinished_run() -> void:
	if (state == State.PLAYING or state == State.PAUSED) and score != null and score.distance > 1.0:
		_bank_run()


## Safe graphics: a marker file exists only while a run is actively being
## driven. If the game starts and finds it, the last drive ended without the
## game getting to clean up - it crashed (on phones usually the graphics
## driver: e.g. Redmi Note 13 Pro / Adreno 710 on build 24). Then that device
## switches to safe graphics: no sun shadows, lighter 3D, mirrors refresh
## less, the wing mirror shows a slice of the rear view instead of its own
## camera. The player can turn it off again in Settings.
const DRIVE_MARKER := "user://driving.marker"
var _safe_notice := false


func _mark_driving(on: bool) -> void:
	if on and _args.has("autopilot"):   # test drives end by timeout, not crashes
		return
	if on:
		var f := FileAccess.open(DRIVE_MARKER, FileAccess.WRITE)
		if f:
			f.store_string(Time.get_datetime_string_from_system())
	elif FileAccess.file_exists(DRIVE_MARKER):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(DRIVE_MARKER))


func _check_last_drive() -> void:
	if not FileAccess.file_exists(DRIVE_MARKER):
		return
	_mark_driving(false)
	if _args.has("play"):   # harness runs are killed by timeouts, not crashes
		return
	if save.settings.get("safe_gfx", "off") != "on":
		save.settings["safe_gfx"] = "on"
		save.save_to_disk()
		_safe_notice = true
		print("previous drive ended unexpectedly: safe graphics on")


func set_paused(on: bool) -> void:
	if on and state != State.PLAYING:
		return
	if not on and state != State.PAUSED:
		return
	state = State.PAUSED if on else State.PLAYING
	_mark_driving(not on)
	_tilt.calibrate = not on  # re-centre tilt when play resumes
	get_tree().paused = on
	hud.show_pause(on)
	audio.set_paused(on)


func _notification(what: int) -> void:
	# Still loading: there is nothing to pause or save yet, and the menu and the
	# sound may not exist (Back would call into nothing).
	if not _built:
		return
	# Phones: pause when the app is backgrounded or interrupted.
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED:
		if state == State.PLAYING and not _args.has("no-autopause"):
			set_paused(true)
		_mark_driving(false)   # the phone may close a backgrounded app: not a crash
		save.save_to_disk()
	elif what == NOTIFICATION_WM_CLOSE_REQUEST:
		_mark_driving(false)
		save.save_to_disk()
	elif what == NOTIFICATION_WM_GO_BACK_REQUEST:
		# Android Back is an edge swipe, right where the steering wheel and
		# pedals are. Godot used to QUIT on it, so a thumb slipping off the
		# wheel closed the game ("it turns off all of a sudden"). Now:
		# driving - ignored; menus - one screen back; home - nothing.
		if state == State.MENU:
			menu.back_pressed()


## Any tap, click or key during a wreck skips straight to the results.
func _input(event: InputEvent) -> void:
	if state != State.CRASHING or float(_crash.get("t", 0.0)) < 0.5:
		return
	var tap: bool = (event is InputEventScreenTouch and event.pressed) \
			or (event is InputEventMouseButton and event.pressed) \
			or (event is InputEventKey and event.pressed and not event.echo)
	if tap:
		get_viewport().set_input_as_handled()
		_finish_run("WRECKED")


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("camera"):
		_cycle_camera()
	if event.is_action_pressed("pause"):
		if state == State.PLAYING:
			set_paused(true)
		elif state == State.PAUSED:
			set_paused(false)
	# Drag on the 3D view in the garage to turn the car.
	if state == State.MENU and menu.current_screen() == "garage":
		if event is InputEventScreenDrag:
			_menu_drag += (event as InputEventScreenDrag).relative.x * 0.008
		elif event is InputEventMouseMotion and (event as InputEventMouseMotion).button_mask & MOUSE_BUTTON_MASK_LEFT:
			_menu_drag += (event as InputEventMouseMotion).relative.x * 0.008


# ------------------------------------------------------------------ traffic views

func _on_spawn(a: TrafficSim.Agent) -> void:
	if a.wreck:
		_spawn_wreck_view(a)
		return
	var pool: Array = _pools.get(a.type_index, [])
	var v: CarVisual
	if pool.is_empty():
		HighwayWorld.debug_events.append("new traffic car %s" % CarCatalog.TRAFFIC[a.type_index]["id"])
		v = CarVisual.new()
		add_child(v)
		v.setup(CarCatalog.TRAFFIC[a.type_index]["id"], Color.WHITE, true)
	else:
		v = pool.pop_back()
		v.visible = true
	_paint_traffic(v)
	v.position = Vector3(a.x, 0, a.z)
	v.rotation = Vector3(0, PI if a.dir > 0 else 0.0, 0)
	_views[a.id] = v
	_prev_x[a.id] = a.x


## Traffic colour, never one of the last three handed out.
## A traffic colour plus a finish: some solid, some metallic.
func _paint_traffic(v: CarVisual) -> void:
	v.set_paint(_next_paint())
	v.set_finish(randf_range(0.0, 0.55), randf_range(0.44, 0.58))  # not sim.rng: keeps seeded traffic the same


func _next_paint() -> Color:
	var c := CarCatalog.random_paint(sim.rng, _recent_paints)
	_recent_paints.append(c)
	if _recent_paints.size() > 3:
		_recent_paints.pop_front()
	return c


## A crash-site car: its own crushed model (or the patrol car), parked
## across the lane with the hazards on, plus cones, debris and smoke.
func _spawn_wreck_view(a: TrafficSim.Agent) -> void:
	var id: String = CarCatalog.TRAFFIC[a.type_index]["id"]
	HighwayWorld.debug_events.append("crash site %s police=%s" % [id, a.police])
	var v := CarVisual.new()
	add_child(v)
	v.setup(id if a.police else WRECK_MODELS.get(id, id), Color(0.92, 0.92, 0.93), true)
	if not a.police:
		_paint_traffic(v)
	# Police cars glow (lamps, light bar) but cast no headlight beams: three
	# new spot lights per patrol car at night made OpenGL stall on first sight.
	v.set_headlights(false)
	v.position = Vector3(a.x, 0, a.z)
	v.rotation = Vector3(0, a.yaw, 0.0 if a.police else sim.rng.randf_range(-0.035, 0.035))
	_views[a.id] = v
	_prev_x[a.id] = a.x
	if not a.police:
		var site := CrashSite.new()
		add_child(site)
		site.position = v.position
		site.build(a.length, sim.rng)
		_sites[a.id] = {"node": site, "warned": false}


func _on_despawn(a: TrafficSim.Agent) -> void:
	var v: CarVisual = _views.get(a.id)
	if v == null:
		return
	_views.erase(a.id)
	_prev_x.erase(a.id)
	if a.wreck:
		v.queue_free()
	else:
		_release_view(a.type_index, v)
	_free_site(a.id)


func _free_site(id: int) -> void:
	if _sites.has(id):
		(_sites[id]["node"] as Node).queue_free()
		_sites.erase(id)


## Loads every traffic model up front so spawning never hitches mid-run.
func _prewarm_pools() -> void:
	for id in WRECK_MODELS.values():
		CarVisual.load_scene(id)
	for i in CarCatalog.TRAFFIC.size():
		for n in 2:
			var v := CarVisual.new()
			add_child(v)
			v.setup(CarCatalog.TRAFFIC[i]["id"], Color.WHITE, true)
			_release_view(i, v)
		await _load_step(0.2 + 0.12 * (i + 1) / CarCatalog.TRAFFIC.size())


## Every material is compiled the first time it is drawn, and in a phone
## browser that stalls the game for a moment: the first camera switch,
## crash, crash site or new traffic model would hitch. So draw them all once
## at start-up, below the road surface where nobody can see them, a few per
## frame behind the loading screen (ShaderWarmUp). If a run starts before it is
## finished (loading screen timed out), _end_warm_up() stops it cleanly and the
## rest is built when first seen.
func _warm_up() -> void:
	if _warming:
		return
	_warming = true
	Engine.max_fps = 0   # the menu's 30 fps cap would only make loading longer
	_stage("warm-up started")
	var cam := camera.global_transform
	var fwd := -cam.basis.z
	fwd.y = 0.0
	# Far ahead and well under the road: in view (so it is drawn), never seen.
	var hide_at := cam.origin + fwd.normalized() * 150.0 + Vector3(0, -12.0 - cam.origin.y, 0)
	for ti in _pools:
		for v: CarVisual in _pools[ti]:
			v.position = hide_at
			v.visible = true
	var temp := _warm_temp
	for id in WRECK_MODELS.values() + ["t_police"]:   # wrecks and the patrol car at crash sites
		var w := CarVisual.new()
		add_child(w)
		w.setup(id, Color.WHITE, true)
		w.position = hide_at
		w.update_siren(0.0)
		temp.append(w)
	var site := CrashSite.new()
	add_child(site)
	site.position = hide_at
	site.build(4.5, RandomNumberGenerator.new())
	temp.append(site)
	cockpit.position = cam.basis.inverse() * (hide_at - cam.origin)
	cockpit.visible = true
	crash_fx.impact(hide_at, Color.WHITE, 0.5)
	# A short tunnel (its hill is 16 m tall, so deeper still), and the lights
	# a run switches on later (headlights in tunnels): the first
	# draw of each costs a shader build, a visible stall on some devices.
	var tunnel := world._build_tunnel(20.0)
	tunnel.position = hide_at + Vector3(0, -30.0, 0)
	temp.append(tunnel)
	# City buildings (a run may start in the countryside and reach the first
	# city later: a ~130 ms stall there) and the night's wet-road reflections.
	# Drawn as MultiMeshes, like in the city: on OpenGL a multimesh uses its
	# own shader version, so a plain mesh here would not build the right one.
	var warm_meshes: Array[Mesh] = [world._building_mesh(), world._sign_mesh(0), world._sign_mesh(1)]
	for k in warm_meshes.size():
		var wm := MultiMesh.new()
		wm.transform_format = MultiMesh.TRANSFORM_3D
		wm.use_custom_data = true
		wm.mesh = warm_meshes[k]
		wm.instance_count = 1
		wm.set_instance_transform(0, Transform3D.IDENTITY)
		wm.set_instance_custom_data(0, Color(0.5, 0.0, 0.5, 0.0))
		var wmi := MultiMeshInstance3D.new()
		wmi.multimesh = wm
		add_child(wmi)
		wmi.position = hide_at + Vector3(0, 0, 2.0 * k)
		temp.append(wmi)
	# Buildings cast sun shadows: their shadow-pass shader version is only
	# built for a caster inside the shadow range (60 m), so put a small one
	# just ahead of the camera, under the road where nobody sees it.
	var sm := MultiMesh.new()
	sm.transform_format = MultiMesh.TRANSFORM_3D
	sm.use_custom_data = true
	sm.mesh = world._building_mesh()
	sm.instance_count = 1
	sm.set_instance_transform(0, Transform3D(Basis.IDENTITY.scaled(Vector3(2, 2, 2)), Vector3.ZERO))
	sm.set_instance_custom_data(0, Color(0.5, 0.0, 0.5, 0.0))
	var smi := MultiMeshInstance3D.new()
	smi.multimesh = sm
	add_child(smi)
	smi.position = cam.origin + fwd.normalized() * 14.0 + Vector3(0, -5.0 - cam.origin.y, 0)
	temp.append(smi)
	# The surfaces of the driver's view, without loading a cockpit (see
	# _cockpit_car). Vulkan/Metal builds its versions another way: not there.
	if RenderingServer.get_current_rendering_method() == "gl_compatibility":
		_cabin_looks = Cockpit.warm_up_materials(player_view.is_bike)
		_warm_cabin = Cockpit.warm_up_stand_ins(_cabin_looks + ([player_view.paint_material()] as Array[Material]), not player_view.is_bike)
		add_child(_warm_cabin)
		_warm_cabin.position = smi.position + Vector3(0, 1.0, 0)
	_warm_was_wet = CarVisual._wet_on
	CarVisual.set_wet(get_tree(), true)
	player_view.set_brake(true)
	player_view.set_headlights(true)
	# The player's headlights shine forward from the car, nowhere near these
	# hidden objects, so on OpenGL (Android) the "lit by a spot / omni light"
	# version of every shader was still built on first use: 130-140 ms stalls
	# when the first tunnel switched the headlights on. Temporary lights of
	# both kinds right here light every warm-up object, the road and verges
	# above them, so all those versions are built now, before driving.
	# Spot lights only light what is inside their cone: one points up (road,
	# verges), one down (the hidden cars, cockpit and tunnel piece), so every
	# object gets its "lit by a spot light" shader built. (With only the
	# upward spot, entering the first tunnel still froze ~130 ms on a fresh
	# install: the headlights lit tunnel walls and the cockpit for the first time.)
	for kind in ["spot_up", "spot_down", "omni"]:
		var l: Light3D = OmniLight3D.new() if kind == "omni" else SpotLight3D.new()
		if l is SpotLight3D:
			(l as SpotLight3D).spot_range = 80.0
			(l as SpotLight3D).spot_angle = 89.0
		else:
			(l as OmniLight3D).omni_range = 80.0
		l.light_energy = 0.01
		l.shadow_enabled = false
		add_child(l)
		l.global_position = hide_at + Vector3(0, 2.0, 0)
		l.rotation.x = deg_to_rad(90.0 if kind == "spot_up" else -90.0)
		temp.append(l)
	# The NEAR MISS popup: its outlined text at popup size was drawn for the
	# first time at the first near miss and could stall ~100 ms on OpenGL
	# (outline shader + every letter rasterised). Draw it now, invisibly,
	# with every character the popups use, in both sizes.
	var glyphs := "ABCDEFGHIJKLMNOPQRSTUVWXYZ abcdefghijklmnopqrstuvwxyz 0123456789 +-%·!,."
	# First an empty scene (sky, glow, picture finish), then the objects.
	# The loading screen covers them, so a small 3D picture is enough.
	_warm = ShaderWarmUp.new(self)
	get_viewport().scaling_3d_scale = 0.25
	get_viewport().disable_3d = false
	await get_tree().process_frame
	hud._popup_root.modulate.a = 0.004
	for big in [true, false]:
		if not _warming:
			return
		hud.popup(glyphs, glyphs, Color.WHITE, big)
		temp.append(hud._popup_root.get_child(-1))
		await get_tree().process_frame
	# Automatic quality can switch the sun shadows off in the middle of a run
	# (_watch_performance). On OpenGL the sun then goes through other versions
	# of nearly every shader: 36-56 of them were built in that one frame, a
	# freeze of 2.3 s on a Galaxy S10, which also spoiled the frame rate the
	# decision is judged by. So everything is shown without sun shadows too, in
	# the light it can meet then: every kind of lamp, headlights only, sun only.
	# Vulkan/Metal (iPhone) builds its versions another way: no extra rounds there.
	if world.sun.shadow_enabled and RenderingServer.get_current_rendering_method() == "gl_compatibility":
		world.sun.shadow_enabled = false
		for i in 3:
			if i > 0:
				_lamps_warm_up(["", "OmniLight3D", "SpotLight3D"][i])
				_warm.rewind()
			if not await _warm_all(0.4 + 0.1 * i, 0.5 + 0.1 * i):
				return
		_lamps_back()
		world.sun.shadow_enabled = true
		_warm.rewind()
	if not await _warm_all(0.7, 0.92):
		return
	_clear_warm_up()
	# The menu as the player will see it, without the warm-up lights. First with
	# the headlights: sun plus spot light is also what the player's brake lamp
	# makes (without this the first braking by day froze for 450 ms). Then
	# without any spot light, as in daylight.
	player_view.set_headlights(true)
	_warm = ShaderWarmUp.new(self)
	if not await _warm_all(0.92, 0.95):
		return
	if RenderingServer.get_current_rendering_method() == "gl_compatibility":
		_lamps_warm_up("SpotLight3D")
		_warm.rewind()
		if not await _warm_all(0.95, 0.97):
			return
		_lamps_back()
	player_view.set_headlights(_lights_on)
	_warm.restore()
	_apply_quality()
	for i in 2:
		await get_tree().process_frame
		if not _warming:
			return
	_end_warm_up()


## Shows everything in _warm to the renderer, a few objects per frame, moving
## the loading bar from p0 to p1. False if the warm-up was stopped meanwhile.
func _warm_all(p0: float, p1: float) -> bool:
	var ms := 0.0
	_stage("warming %d objects, %d with something new" % [_warm.total, _warm._fresh])
	while not _warm.finished():
		var t0 := Time.get_ticks_usec()
		_warm.step(ms)
		if is_instance_valid(_splash):
			_splash.progress(lerpf(p0, p1, float(_warm.done) / _warm.total))
		await get_tree().process_frame
		if not _warming:
			return false
		ms = (Time.get_ticks_usec() - t0) / 1000.0
	return true


## Switches all lamps of one kind off (warm-up lights, headlights, tunnel and
## police lamps); _lamps_back() puts exactly those back on.
func _lamps_warm_up(kind: String) -> void:
	for l in find_children("*", kind, true, false):
		if l is OmniLight3D and l.get_parent() == _warm_cabin:
			continue   # a cabin is never without its own light
		if (l as Light3D).visible:
			(l as Light3D).visible = false
			_warm_lamps.append(l)


func _lamps_back() -> void:
	for l in _warm_lamps:
		if is_instance_valid(l):
			l.visible = true
	_warm_lamps.clear()


## Removes the temporary objects and puts everything back as it was.
func _clear_warm_up() -> void:
	if _warm:
		_warm.restore()
	_lamps_back()
	for n in _warm_temp:
		if is_instance_valid(n):
			n.queue_free()
			if n is Node3D:
				(n as Node3D).visible = false
	_warm_temp.clear()
	hud._popup_root.modulate.a = 1.0
	player_view.set_brake(false)
	player_view.set_headlights(_lights_on)
	for ti in _pools:
		for v: CarVisual in _pools[ti]:
			v.visible = false
	CarVisual.set_wet(get_tree(), _warm_was_wet)
	cockpit.position = Vector3.ZERO
	cockpit.visible = _cockpit_on
	crash_fx.stop()


## Ends the warm-up, finished or not. Safe to call at any time.
func _end_warm_up() -> void:
	if not _warming:
		return
	_warming = false
	_clear_warm_up()
	if is_instance_valid(_warm_cabin):
		_warm_cabin.queue_free()
		_warm_cabin.visible = false
	_warm = null
	get_viewport().disable_3d = false
	_apply_quality()   # full resolution again
	_stage("warm-up done")
	StartupLog.active = false
	if is_instance_valid(_splash):
		_splash.progress(1.0)


func _release_view(type_index: int, v: CarVisual) -> void:
	v.visible = false
	v.set_brake(false)
	v.rotation = Vector3.ZERO
	if not _pools.has(type_index):
		_pools[type_index] = []
	_pools[type_index].append(v)


func _clear_traffic() -> void:
	for w in _wrecks:
		_release_view(w["type"], w["view"])
	_wrecks.clear()
	_invuln = 0.0
	player_view.set_body_visible(true)
	for o in _oncoming:
		_release_view(o["type"], o["view"])
	_oncoming.clear()
	for a in sim.agents:
		_on_despawn(a)
	for id in _sites.keys():
		_free_site(id)
	sim.clear()
	if _crash.has("view") and _crash["view"] != null:
		_release_view(_crash["type"], _crash["view"])
	_crash = {}
	crash_fx.stop()


## Oncoming cars behind the median: no collisions, they just make the road live.
func _update_oncoming(dt: float) -> void:
	for i in range(_oncoming.size() - 1, -1, -1):
		var o := _oncoming[i]
		o["z"] += float(o["speed"]) * dt
		var v: CarVisual = o["view"]
		v.position.z = o["z"]
		v.animate(dt, o["speed"], 0.0, 0.0, 0.0)
		if float(o["z"]) > player_z + HighwayWorld.BEHIND:
			_release_view(o["type"], v)
			_oncoming.remove_at(i)
	var want := 4 + int(clampf(score.distance / 3000.0, 0.0, 1.0) * 5.0)
	if _oncoming.size() < want and sim.rng.randf() < dt * 3.0:
		var lane := sim.rng.randi_range(0, 3)
		var z := player_z - sim.rng.randf_range(380.0, 620.0)
		for o in _oncoming:
			if o["lane"] == lane and absf(float(o["z"]) - z) < 45.0:
				return
		var ti := sim.pick_type()
		var pool: Array = _pools.get(ti, [])
		var v: CarVisual
		if pool.is_empty():
			HighwayWorld.debug_events.append("new oncoming car %s" % CarCatalog.TRAFFIC[ti]["id"])
			v = CarVisual.new()
			add_child(v)
			v.setup(CarCatalog.TRAFFIC[ti]["id"], Color.WHITE, true)
		else:
			v = pool.pop_back()
			v.visible = true
		_paint_traffic(v)
		var x := HighwayWorld.OPP_CENTER + (lane - 1.5) * HighwayWorld.LANE_W
		v.position = Vector3(x, 0, z)
		v.rotation = Vector3(0, PI, 0)
		_oncoming.append({"view": v, "type": ti, "lane": lane, "z": z,
				"speed": [21.0, 24.5, 28.0, 31.0][lane] * sim.rng.randf_range(0.95, 1.05)})


func _sync_traffic(dt: float) -> void:
	for a in sim.agents:
		var v: CarVisual = _views.get(a.id)
		if v == null:
			continue
		if a.wreck:
			v.position.z = a.z
			v.set_blinker(2, dt)
			v.update_siren(_fx_time)
			if not _sites.has(a.id):
				continue
			(_sites[a.id]["node"] as Node3D).position = v.position
			if not _sites[a.id]["warned"] and player_z - a.z < 300.0:
				_sites[a.id]["warned"] = true
				var side := "RIGHT" if a.x > model.x + 1.0 else ("LEFT" if a.x < model.x - 1.0 else "YOUR LANE")
				hud.popup("CRASH AHEAD", "Wreck " + ("in your lane" if side == "YOUR LANE" else "on the " + side.to_lower()),
						Color(1.0, 0.7, 0.2), true)
			continue
		var lat := (a.x - float(_prev_x[a.id])) / maxf(dt, 0.0001)
		_prev_x[a.id] = a.x
		v.position = Vector3(a.x, 0, a.z)
		var base := PI if a.dir > 0 else 0.0
		v.rotation.y = base - a.dir * -atan2(lat, maxf(a.speed, 1.0))
		v.set_brake(a.braking)
		v.set_blinker(a.blinker() * -a.dir, dt)
		v.animate(dt, a.speed, 0.0, 0.0, clampf(a.accel * 0.004, -0.03, 0.02))


## Frames per second while driving: 60, or 30 with the "Frame rate: 30" setting.
func _drive_cap() -> int:
	return 30 if save.settings.get("fps_cap", "60") == "30" else 60


## Phones only (heat and battery): driving at most 60 fps (or 30), menus,
## garage, pause and results at 30 - they barely move. A cap equal to the
## screen's own rate is left to V-Sync (no timer, even pacing). PC and the
## harness are never capped. Rechecked twice a second.
func _update_frame_cap(dt: float) -> void:
	_cap_t -= dt
	if _cap_t > 0.0 or _warming or _args.has("uncapped") or not (_phone_ui or _args.has("cap")):
		return
	_cap_t = 0.5
	# Pause and the results screen barely change: 15 fps there.
	var cap := _drive_cap() if state == State.PLAYING or state == State.CRASHING else (30 if state == State.MENU else 15)
	var hz := DisplayServer.screen_get_refresh_rate()
	var want := 0 if hz > 0.0 and cap >= hz - 1.0 else cap
	if Engine.max_fps != want:
		Engine.max_fps = want


# ------------------------------------------------------------------ main loop

func _process(dt: float) -> void:
	_run_dt = dt
	_last_events = HighwayWorld.debug_events.duplicate()   # made last frame: what a long frame did
	HighwayWorld.debug_events.clear()
	_prof_on = _args.has("profile") and state == State.PLAYING and _run_time > 2.0
	_prof_t = Time.get_ticks_usec()
	_update_frame_cap(dt)
	if _fps_label.visible:
		_fps_t += dt
		_fps_frames += 1
		_fps_worst = maxf(_fps_worst, dt)
		if _fps_t >= 1.0:
			_fps_label.text = "%d FPS   worst %d ms   %s   3D %d%%%s" % [_fps_frames, int(_fps_worst * 1000.0),
					RenderingServer.get_current_rendering_method(), int(round(get_viewport().scaling_3d_scale * 100.0)),
					"" if not _shadows_cut else "   no shadows"]
			_fps_t = 0.0
			_fps_frames = 0
			_fps_worst = 0.0
	# Frame-time smoothing: V-Synced frames are shown at an even rhythm, but
	# the measured dt wobbles by a few ms (OS scheduling). Moving the world by
	# the wobbly value makes cars jitter, so steady frames use a running
	# average; a real hitch (much longer than usual) still passes through.
	if _dt_avg <= 0.0 or dt > _dt_avg * 2.5 or dt < _dt_avg * 0.4:
		_dt_avg = dt if _dt_avg <= 0.0 or dt < _dt_avg * 0.4 else _dt_avg
	else:
		_dt_avg = lerpf(_dt_avg, dt, 0.15)
		dt = _dt_avg
	# A hitch (shader compile, OS hiccup) must not teleport the traffic or
	# skip the car through another one: long frames are simulated as 50 ms.
	dt = minf(dt, MAX_STEP_DT)
	_unbend()
	_pmark("unbend")
	CarVisual.view_z = camera.global_position.z
	CarVisual.view_z_set = true
	match state:
		State.MENU:
			if not _warming:   # the hidden warm-up objects must stay in view
				_menu_camera(dt)
		State.PLAYING:
			_drive(dt)
			_watch_performance(_run_dt)
		State.CRASHING:
			_update_crash(dt)
	_pmark("other")
	_bend_scene()
	_pmark("bend_scene")
	_dev_harness(dt)


## The game runs on a straight road; the bends are drawn. After everything
## has moved, every separate object is shifted and turned onto the curve
## (long meshes bend in their shaders). Next frame starts by putting them
## back, so game logic only ever sees straight positions.
func _bend_scene() -> void:
	world.update_curve(camera.global_position.z)
	var cam_z := camera.global_position.z
	var nodes: Array[Node3D] = world.rigid_nodes()
	nodes.append(player_root)
	for v in _views.values():
		nodes.append(v)
	for o in _oncoming:
		nodes.append(o["view"])
	for w in _wrecks:
		nodes.append(w["view"])
	for id in _sites:
		nodes.append(_sites[id]["node"])
	_pmark("bend_collect")
	for n in nodes:
		if not is_instance_valid(n) or not n.visible:
			continue
		var d := cam_z - n.position.z
		var b := world.bend_at(d)
		if absf(b) < 0.001 and absf(world.bend_slope(d)) < 0.0001:
			continue
		_bent.append([n, n.transform])
		n.transform = Transform3D(Basis(Vector3.UP, -atan(world.bend_slope(d))) * n.basis,
				n.position + Vector3(b, 0, 0))


func _unbend() -> void:
	for e in _bent:
		if is_instance_valid(e[0]):
			(e[0] as Node3D).transform = e[1]
	_bent.clear()


## Slow orbit on the home screen; a closer, draggable showroom view in the garage.
func _menu_camera(dt: float) -> void:
	if _args.has("lineup"):
		_lineup_shot()
		return
	if _args.has("showcase"):
		_showcase_shot()
		return
	player_view.animate(dt, 0.0, 0.0, 0.0, 0.0)
	var target := player_root.position
	var garage: bool = menu.current_screen() == "garage"
	_menu_t += dt
	var ang := _menu_t * (0.08 if garage else 0.12) + 0.6 + _menu_drag
	var k := 0.72 if player_view.is_bike else 1.0  # a bike is half a car long: come closer
	var dist := (7.4 if garage else 7.5) * k
	var vp := get_viewport().get_visible_rect().size
	var aspect := vp.x / maxf(vp.y, 1.0)
	var space := menu.garage_space() if garage else Vector2(0.5, 1.0)
	var fov := 44.0 if garage else 48.0
	if garage:
		# Narrow space beside the panel (iPads): widen the view until the car,
		# about 5.2 m across at its widest turn, fits in it (stepping back put
		# the roadside barrier between the camera and the car).
		var need := 5.2 * k / (2.0 * dist * space.y * aspect * 0.92)
		fov = maxf(fov, rad_to_deg(2.0 * atan(need)))
	if _args.has("menu-dist"):   # harness: close-up screenshots
		dist = float(_args["menu-dist"])
	var want := target + Vector3(sin(ang) * dist, 1.45 if garage else 1.6, cos(ang) * dist)
	camera.global_position = camera.global_position.lerp(want, 1.0 - exp(-6.0 * dt)) \
			if _menu_t > 0.2 else want
	camera.look_at(target + Vector3(0, 0.75 if player_view.is_bike else 0.55, 0))
	camera.fov = fov
	var off := -2.4 * k
	if garage:
		# The car in the open space left of the info panel on every screen
		# shape (a fixed offset left it half under the panel on wide phones).
		off = (0.5 - space.x) * 2.0 * aspect * dist * tan(deg_to_rad(camera.fov * 0.5))
	camera.h_offset = lerpf(camera.h_offset, off, 1.0 - exp(-5.0 * dt))


## Harness (--lineup): every player car in its own colour, two staggered rows
## on the road, menu hidden: a group photo for the store and for checking looks.
var _lineup: Array[CarVisual] = []

## --showcase=ID [--angles=35,150,90] [--cam-dist=M] [--finish=N] [--dirt=0..1]: one player car parked on the
## road, no UI, the camera at fixed angles round it (degrees from the nose, toward its
## left side), a new angle every 2 s from t=1: same views before and after a change.
func _showcase_shot() -> void:
	if _lineup.is_empty():
		menu.visible = false
		player_view.visible = false
		_showroom.visible = false
		var sid := str(_args["showcase"])
		var car := CarVisual.new()
		player_root.add_child(car)
		if (sid.begins_with("t_") or sid.begins_with("tr_")):   # traffic models too, as traffic draws them
			car.setup(sid, Color(0.55, 0.12, 0.1), true)
		else:
			var c := CarCatalog.player_car(sid)
			car.setup(c["id"], c["paint"])
			car.set_paint_finish(int(_args.get("finish", save.finish_index(c["id"]))))
		car.set_dirt(float(_args.get("dirt", "0")))
		car.set_rim(0)
		car.set_plate("FLOWLINE")
		car.position = Vector3(-player_root.position.x - 1.8, 0.0, -3.0)   # mid-lane
		_lineup.append(car)
	var angles: PackedStringArray = str(_args.get("angles", "35,150,90")).split(",")
	var k := clampi(int((_run_time - 1.0) / 2.0), 0, angles.size() - 1)
	var a := deg_to_rad(float(angles[k]))
	var d := float(_args.get("cam-dist", "6.2"))
	var centre: Vector3 = _lineup[0].global_position + Vector3(0.0, 0.55, 0.0)
	var dir := Vector3(-sin(a), 0.0, -cos(a))   # 0: straight ahead of the nose (-Z)
	camera.global_position = centre + dir * d + Vector3(0.0, d * 0.22, 0.0)
	camera.look_at(centre)
	camera.fov = 40.0
	camera.h_offset = 0.0


func _lineup_shot() -> void:
	if _lineup.is_empty():
		menu.visible = false
		player_view.visible = false
		_showroom.visible = false
		var ids: Array = []
		for c in CarCatalog.PLAYER_CARS:
			if not CarCatalog.is_bike(c["id"]):
				ids.append(c)
		# Parked like angled bays: three rows of three, every car parallel, each
		# row straight behind the one in front along the cars' own axis, spaced
		# from the real footprints (mirrors included) plus a walking gap.
		var yaw := -0.42
		var fwd := Vector3(-sin(yaw), 0.0, -cos(yaw))     # a car's nose direction (-Z local)
		var side := Vector3(cos(yaw), 0.0, -sin(yaw))
		for i in ids.size():
			var v := CarVisual.new()
			player_root.add_child(v)
			v.setup(ids[i]["id"], ids[i]["paint"])
			v.set_paint_finish(save.finish_index(ids[i]["id"]))
			v.set_rim(0)
			v.set_plate("FLOWLINE")
			v.rotation.y = yaw
			_lineup.append(v)
		var max_w := 0.0
		var max_l := 0.0
		for v in _lineup:
			max_w = maxf(max_w, v.width)
			max_l = maxf(max_l, v.length)
		# Three staggered rows of three across the four lanes, parked at an angle:
		# each row shifted half a bay from the one in front, so every car is seen
		# whole between and above the cars ahead (the camera stands a little high).
		# Bays from the real footprints (mirrors included) plus a door-opening gap.
		var lateral := (max_w + 1.6) / cos(yaw)   # across the road; along the cars' side axis: max_w + 1.6
		var depth := max_l + 2.6                  # an aisle between the rows
		var centre := Vector3(-player_root.position.x - 0.6, 0.0, -3.0)   # the middle of the road
		# Rows of three, then two, two...: the cheaper cars in front, Vanta in the middle.
		var rows := []
		var order := [1, 0, 2] + range(3, _lineup.size())
		while not order.is_empty():
			var n := 3 if rows.is_empty() else 2
			rows.append(order.slice(0, n))
			order = order.slice(n)
		for r in rows.size():
			for k in rows[r].size():
				var i: int = rows[r][k]
				var x: float = (k - (rows[r].size() - 1) * 0.5 + (0.25 if r % 2 == 1 else -0.25 if r > 0 else 0.0)) * lateral
				_lineup[i].position = centre + Vector3(x, 0.0, r * depth)
		# no two footprints may touch (separating-axis test on the parked rectangles)
		for i in _lineup.size():
			for j in range(i + 1, _lineup.size()):
				var d := _lineup[j].position - _lineup[i].position
				var gap_side := absf(d.dot(side)) - (_lineup[i].width + _lineup[j].width) * 0.5
				var gap_len := absf(d.dot(fwd)) - (_lineup[i].length + _lineup[j].length) * 0.5
				if maxf(gap_side, gap_len) < 0.3:
					push_error("lineup: %s and %s too close" % [ids[i]["id"], ids[j]["id"]])
		print("LINEUP %d cars, %.1f m between neighbours, %.1f m between rows" % [_lineup.size(), lateral, depth])
	var c := Vector3(-0.6, 0.0, player_root.position.z - 3.0)
	camera.global_position = c + Vector3(-2.4, 4.3, -11.0)
	camera.look_at(c + Vector3(0.4, 0.2, 6.6))
	camera.fov = 42.0
	camera.h_offset = 0.0


## [steer -1..1, brake 0..1, throttle 0..1]
func _input_state() -> Array:
	var ext := Input.get_axis("steer_left", "steer_right")
	if save.settings.get("controls", "buttons") == "tilt":
		ext += _tilt_steer()
	hud.external_steer = clampf(ext, -1.0, 1.0)
	var steer := ext + hud.steer_axis
	var brake := 1.0 if (Input.is_action_pressed("brake") or hud.brake_held) else 0.0
	var gas := 1.0 if (hud.auto_gas or hud.gas_held or Input.is_action_pressed("gas")) else 0.0
	if _args.has("autopilot"):
		var ap := _autopilot()
		steer = ap[0]
		brake = ap[1]
		gas = 1.0
		hud.external_steer = steer
	if _args.has("brake-at") and _run_time >= float(_args["brake-at"]) and _run_time < float(_args["brake-at"]) + 4.0:
		brake = 1.0   # harness: a hard stop (skid marks, smoke, nose dive)
	steer *= float(save.settings.get("steer_sensitivity", 1.0))
	return [clampf(steer, -1.0, 1.0), brake, 0.0 if brake > 0.0 else gas]


## Builds the cockpit rig for the car on show, if it is not built for it yet.
func _ensure_cockpit() -> void:
	if _cockpit_car == _loaded_car or _loaded_car == "":
		return
	StartupLog.mark("cockpit build")
	cockpit.build(player_view.is_bike, player_view.paint_material(), _loaded_car)
	cockpit.set_night(world.is_night)
	_cockpit_car = _loaded_car
	StartupLog.mark("cockpit built")


## Sets the camera up for the chosen view (--cam=VIEW overrides it for the harness).
func _apply_camera() -> void:
	var cam: String = _args.get("cam", save.settings.get("camera", "near"))
	if not CAMERA_VIEWS.has(cam):
		cam = "near"
	_cockpit_on = cam == "cockpit" and state != State.MENU
	if _cockpit_on:
		_ensure_cockpit()
	cockpit.visible = _cockpit_on
	player_view.set_body_visible(not _cockpit_on)
	camera.hood = cam == "cockpit"
	# Depth precision: phones keep less of it than PCs, and with the near
	# plane at 0.15 m surfaces a few cm apart flickered far away (car shadow
	# blobs on the road). Only the cockpit needs the close near plane.
	camera.near = 0.12 if _cockpit_on else 0.5
	camera.lean = 0.0
	# Bikes are short and low, so the chase view sits a little closer.
	# High enough to see over the car's roof into the lane ahead (the car
	# hid the next car in your own lane), looking well down the road.
	camera.distance = 5.0 if player_view.is_bike else 7.4   # a little further back: the car sits higher on screen
	camera.height = 2.3 if player_view.is_bike else 3.3   # a bit higher: see over the car ahead
	camera.look_ahead = 16.0   # aimed nearer: the car is not stuck at the very bottom (playtest)
	camera.speed_look = 8.0
	if cam == "top":  # high and steep, the car big in the lower third
		camera.distance = 5.2 if player_view.is_bike else 6.5
		camera.height = 4.6 if player_view.is_bike else 5.5
		camera.look_ahead = 2.0
		camera.speed_look = 1.5
	camera.hood_side = 0.0
	camera.hood_drop = 0.55
	camera.hood_fov = 64.0
	if cam == "cockpit":  # from the driver's seat (left-hand drive) or the rider's helmet
		camera.hood_forward = -0.3 if player_view.is_bike else player_view.length * 0.02
		camera.hood_height = 1.4 if player_view.is_bike else player_view.height * 0.8
		camera.hood_side = 0.0 if player_view.is_bike else -0.37
		# On a bike you look down over the clocks to the bars and your hands.
		camera.hood_drop = 7.5 if player_view.is_bike else 2.2
		camera.hood_fov = 72.0 if player_view.is_bike else 68.0


func _cycle_camera() -> void:
	if state != State.PLAYING:
		return
	_args.erase("cam")
	var cur: String = save.settings.get("camera", "near")
	var next: String = CAMERA_VIEWS[(CAMERA_VIEWS.find(cur) + 1) % CAMERA_VIEWS.size()]
	save.settings["camera"] = next
	save.save_to_disk()
	_apply_camera()
	camera.snap(player_root.position)
	hud.popup(CAMERA_NAMES[next] + " VIEW", "", Color.WHITE)


## Gravity in screen coordinates (x right, y up). In a browser it comes
## from the page's devicemotion listener (Godot has no sensor there).
func _gravity_on_screen() -> Vector2:
	if OS.has_feature("web"):
		var parts := str(JavaScriptBridge.eval("window.__grav || ''")).split(",")
		return Vector2(float(parts[0]), float(parts[1])) if parts.size() == 2 else Vector2.ZERO
	# The fused gravity sensor ignores bumps and hand shake; fall back to the
	# raw accelerometer on phones without one.
	var g := Input.get_gravity()
	if g.length() < 0.01:
		g = Input.get_accelerometer()
	return Vector2(g.x, g.y)


## GYRO steering: turn the phone like a steering wheel (see TiltSteer).
func _tilt_steer() -> float:
	_last_gravity = _gravity_on_screen()
	return _tilt.update(_last_gravity)


## Some views get no motion data at all (a page embedded in another site, a
## desktop). Rather than leave the car unsteerable, go back to the arrows.
func _check_motion(dt: float) -> void:
	if save.settings.get("controls", "buttons") != "tilt" or _args.has("autopilot"):
		return
	_no_motion_t = 0.0 if _last_gravity.length() >= 0.05 else _no_motion_t + dt  # m/s² or g
	if _no_motion_t > 3.0:
		save.settings["controls"] = "buttons"
		save.save_to_disk()
		_apply_settings()
		hud.popup("GYRO NOT AVAILABLE HERE", "Switched to the arrow buttons", Color(1.0, 0.75, 0.3), true)


## Clears every boost for a new run (nitro: harness only since build 57; turbo gas).
func _reset_nitro() -> void:
	_nitro = 0.0
	_nitro_t = 0.0
	model.boost = 0.0
	camera.boost = 0.0
	player_view.set_nitro(false)
	_turbo_t = 0.0
	model.turbo = 0.0
	hud.turbo_cans = save.turbo_cans   # the round BOOST button (playtest: "add a boost button")
	hud.turbo_price = SaveData.TURBO_PRICE
	hud.turbo_can_buy = save.cash >= SaveData.TURBO_PRICE
	hud.turbo_active = false


## TURBO GAS (GAS button or T): a few seconds of big speed. Uses a can
## bought earlier if there is one, otherwise buys one right there for
## TURBO_PRICE from the player's cash.
func _fire_turbo() -> void:
	if state != State.PLAYING or get_tree().paused or _turbo_t > 0.0:
		return
	var sub := ""
	if save.turbo_cans > 0:
		save.turbo_cans -= 1
		sub = "%d left" % save.turbo_cans if save.turbo_cans > 0 else ""
	elif save.cash >= SaveData.TURBO_PRICE:
		save.cash -= SaveData.TURBO_PRICE
		sub = "-$" + UiTheme.money(SaveData.TURBO_PRICE)
	else:
		hud.popup("NOT ENOUGH CASH", "Gas costs $" + UiTheme.money(SaveData.TURBO_PRICE), Color(1.0, 0.45, 0.4))
		return
	save.save_to_disk()
	_turbo_t = TURBO_TIME
	hud.turbo_cans = save.turbo_cans
	hud.turbo_can_buy = save.cash >= SaveData.TURBO_PRICE
	audio.flow_started()
	camera.kick(0.5, 0.0)
	_vibrate(60)
	hud.popup("TURBO GAS", sub, Color(1.0, 0.65, 0.25), true)


func _update_turbo(dt: float) -> void:
	if _args.has("menu-at") and _run_time >= float(_args["menu-at"]):
		_args.erase("menu-at")
		set_paused(true)
		_quit_to_menu()
		print("MENU-AT cash=%d xp=%d runs=%d" % [save.cash, save.xp, save.runs])
		return
	if _args.has("turbo-at") and _run_time >= float(_args["turbo-at"]):
		_args.erase("turbo-at")   # harness: a free can, burnt at S seconds
		save.turbo_cans += 1
		_fire_turbo()
	if Input.is_action_just_pressed("turbo"):
		_fire_turbo()
	if _turbo_t > 0.0:
		_turbo_t = maxf(0.0, _turbo_t - dt)
	var target := minf(1.0, _turbo_t / 0.6) if _turbo_t > 0.0 else 0.0
	model.turbo = move_toward(model.turbo, target, dt * 4.0)
	camera.boost = maxf(model.boost, model.turbo)
	if _turbo_t > 0.0:
		player_view.set_nitro(true)
	elif _nitro_t <= 0.0 and model.turbo <= 0.0 and hud.turbo_active:
		player_view.set_nitro(false)
	hud.turbo_active = _turbo_t > 0.0
	hud.turbo_left = _turbo_t / TURBO_TIME


func _fire_nitro() -> void:
	if state != State.PLAYING or get_tree().paused or _nitro < 1.0 or _nitro_t > 0.0:
		return
	_nitro = 0.0
	_nitro_t = NITRO_TIME
	audio.flow_started()
	camera.kick(0.35, 0.0)
	_vibrate(40)
	hud.popup("NITRO", "", Color(0.45, 0.78, 1.0), true)


## Burns the boost down (braking cancels it) and drives every nitro effect.
func _update_nitro(dt: float, brake: float) -> void:
	if _args.has("nitro-at") and _run_time >= float(_args["nitro-at"]):
		_args.erase("nitro-at")   # harness: full charge at S seconds (the autopilot fires it)
		_nitro = 1.0
	if Input.is_action_just_pressed("nitro") or (_args.has("autopilot") and _nitro >= 1.0):
		_fire_nitro()
	if _nitro_t > 0.0:
		_nitro_t = 0.0 if brake > 0.0 else maxf(0.0, _nitro_t - dt)
		if _nitro_t <= 0.0:
			player_view.set_nitro(false)
	var burning := _nitro_t > 0.0
	# Ramp in fast, out over the last half second.
	var target := minf(1.0, _nitro_t / 0.5) if burning else 0.0
	model.boost = move_toward(model.boost, target, dt * 4.0)
	camera.boost = model.boost
	if burning:
		player_view.set_nitro(true)


func _drive(dt: float) -> void:
	# Rebase first, before anything is placed this frame: rebasing after the
	# car was placed but before the camera followed it left the camera 1.2 km
	# away for one frame (a flash of empty sky every ~20 s, worst at 60 Hz).
	_maybe_rebase()
	_pmark("rebase")
	var inp := _input_state()
	var throttle: float = inp[2]
	_update_nitro(dt, inp[1])
	_update_turbo(dt)
	model.step(dt, throttle, inp[1], inp[0])
	_check_motion(dt)
	_update_horn(dt)
	var limit := HighwayWorld.BARRIER_X - 0.45 - player_view.width * 0.5
	var impact := model.constrain(limit)
	_scraping = absf(model.x) >= limit - 0.02 and absf(model.lat_vel) > 0.05 or impact > 0.0
	# Any barrier contact (even a slide) wears the car and stops Flow; a
	# hard hit costs a chunk of health and shakes the camera.
	if absf(model.x) >= limit - 0.02:
		var hard := impact > 0.6
		var had_flow := score.flow > 0.0
		score.on_scrape(dt, hard)
		if hard:
			_vibrate(25)
			camera.kick(clampf(impact * 0.15, 0.1, 0.8), -signf(model.x))
		if hard or had_flow:
			hud.popup("SCRAPE", "Flow lost   ·   CAR %d%%" % int(round((1.0 - score.damage) * 100.0)),
					Color(1, 0.4, 0.3))
	player_z -= model.speed * dt
	model.x -= world.curve.curvature(world.u_of(player_z)) * model.speed * model.speed * CURVE_PUSH * dt
	# The street the car paint mirrors (shaders/street_refl.gdshaderinc):
	# buildings in the city, a tree line in the country, fading between.
	var city_now := 1.0 if HighwayWorld.is_city(int(floor(world.u_of(player_z) / HighwayWorld.CHUNK))) else 0.0
	_street_city = move_toward(_street_city, city_now, dt * 0.5)
	RenderingServer.global_shader_parameter_set("car_street", Vector4(HighwayWorld.BARRIER_X + 10.0,
			HighwayWorld.OPP_CENTER - HighwayWorld.BARRIER_X - 9.0, _street_city, 1.0 if world.is_night else 0.0))
	# The player's low beams light the road in the road shader (real light on
	# the surface, not a patch drawn on top).
	var nose := player_root.transform * Vector3(0.0, 0.0, -player_view.length * 0.5)
	RenderingServer.global_shader_parameter_set("player_beam", Vector4(nose.x, nose.z,
			player_root.rotation.y, (0.0 if not _lights_on else (-0.85 if player_view.is_bike else 1.0))))
	# Paint stops mirroring the sky inside tunnels.
	var refl := world.car_reflect * (1.0 - 0.75 * world.tunnel_t)
	if absf(refl - _paint_refl) > 0.01:
		_paint_refl = refl
		RenderingServer.global_shader_parameter_set("car_reflect", refl)
	# Lights on at night and in tunnels.
	var lights := world.is_night or world.tunnel_t > 0.2
	if lights != _lights_on:
		_lights_on = lights
		player_view.set_headlights(lights)
	# Two-way: driving in the oncoming lanes doubles every point.
	if mode == "twoway":
		var against := model.x < -0.4 and model.speed > 20.0
		score.lane_bonus = 2.0 if against else 1.0
		hud.set_bonus("ONCOMING  x2" if against else "")
	score.tick(dt, model.speed)
	if mode == "time":
		_time_left -= dt
		if score.distance >= _next_cp:
			_checkpoints += 1
			var bonus := maxf(18.0, 40.0 - _checkpoints * 3.0)
			_time_left += bonus
			_next_cp += CHECKPOINT_M
			hud.popup("CHECKPOINT", "+%d s" % int(bonus), Color(0.45, 0.95, 0.6), true)
			audio.flow_started()
		hud.set_timer(maxf(_time_left, 0.0), (_next_cp - score.distance) / 1000.0)
		if _time_left <= 0.0:
			_finish_run("TIME'S UP")
			return
	_pmark("player_model")
	var res := sim.update(dt, player_z, model.x, model.speed, player_view.length,
			player_view.width, score.distance)
	_pmark("traffic_sim")
	for a in res["despawned"]:
		_on_despawn(a)
	for a in res["spawned"]:
		_on_spawn(a)
	for p in res["passes"]:
		var ag: TrafficSim.Agent = p["agent"]
		var r := score.on_pass(p["gap"], model.speed + (ag.speed if ag.dir > 0 else 0.0) * 0.5)
		if not r.is_empty():
			var sub := "+%d" % r["points"]
			if r["streak"] > 1:
				sub += "   x%d" % r["streak"]
			var col: Color = [Color(0.85, 0.95, 1.0), Hud.ACCENT, Color(1.0, 0.85, 0.2)][r["tier"]]
			hud.popup(r["name"], sub, col)
			camera.kick(0.15 + 0.12 * r["tier"], signf(model.x - ag.x))
			audio.near_miss(r["tier"], Vector3(ag.x, 0.8, ag.z))
			_vibrate(12 + 10 * int(r["tier"]))
			if r["flow_started"]:
				hud.popup("FLOW DRIVE", "All points x2" + ("   ·   car repaired" if r["repaired"] > 0.0 else ""),
						Hud.FLOW_COL, true)
				audio.flow_started()
				_vibrate(60)

	var hit: TrafficSim.Agent = null
	_invuln = maxf(0.0, _invuln - dt)
	if _invuln <= 0.0:
		hit = sim.collide(model.x, player_z, player_view.length, player_view.width)
	_pmark("spawn_score_collide")
	_update_player_view(dt, inp[1])
	_pmark("player_view")
	# Hard braking at speed: black skid marks behind the two back tyres, no
	# smoke (playtest 2026-12-16: "just the two back wheels"). A nitro shot
	# from low speed spins the back tyres up: marks and a puff of tyre smoke.
	var skid := 0.0
	var tyre_smoke := false
	if inp[1] > 0.0 and model.speed > 6.0:
		skid = 1.0
	elif model.boost > 0.3 and model.speed < 30.0:
		skid = 0.7
		tyre_smoke = true
	drive_fx.update(player_view.rear_wheel_points(), player_view.pipe_points(), player_view.bonnet_point(),
			skid, tyre_smoke, inp[2] * (1.0 - model.speed / maxf(model.top_speed, 1.0)) * 2.0, score.damage, model.speed)
	player_view.set_body_visible(not _cockpit_on)
	_pmark("drive_fx")
	_sync_traffic(dt)
	_pmark("traffic_views")
	_update_oncoming(dt)
	_update_wrecks(dt)
	if hit:  # a crash dents the car; the one that wrecks it ends the run
		if not hit.wreck and score.would_wreck(absf(model.speed - hit.speed * -hit.dir)):
			_begin_crash(hit)
		else:
			_bump(hit)
	_pmark("oncoming_wrecks")
	world.update(player_z)
	_pmark("world")
	camera.follow(dt, player_root.position, model.speed, model.top_speed, model.long_accel, model.lat_vel)
	_pmark("camera")
	audio.update_engine(dt, model.speed, model.top_speed, throttle, _scraping)
	_pmark("audio")
	_update_fx(dt)
	hud.set_values(score.score, score.distance, model.speed, score.flow, score.flow_active, score.streak,
			audio.gear(), audio.engine_rpm())
	hud.set_damage(score.damage)
	_pmark("fx_hud")


## Horn: hold the wheel hub (or H). The car ahead in your lane moves over
## if the next lane is clear.
func _update_horn(dt: float) -> void:
	var on := hud.horn_held or Input.is_action_pressed("horn")
	_horn_cool = maxf(0.0, _horn_cool - dt)
	if on != _horn_on:
		_horn_on = on
		audio.horn(on)
		if on and _horn_cool <= 0.0:
			_horn_cool = 0.6
			sim.honk(model.x, player_z)


func _update_fx(dt: float) -> void:
	_fx_time += dt
	_fx_flow = lerpf(_fx_flow, 1.0 if score.flow_active else 0.0, 1.0 - exp(-4.0 * dt))
	# Streaks from 55% of top speed or from 180 km/h, whichever comes first.
	var sf := maxf(smoothstep(0.55, 1.0, model.speed / model.top_speed), smoothstep(50.0, 84.0, model.speed))
	var m := _fx.material as ShaderMaterial
	var streaks := sf + 0.6 * maxf(model.boost, model.turbo)   # nitro / turbo: streaks past full
	# Phone heat: this overlay is a blended pass over every screen pixel. When
	# both effects are zero it draws fully transparent pixels, so skip it then
	# (the picture is identical; flow < 0.002 is under 1/255 of opacity).
	_fx.visible = streaks > 0.0 or _fx_flow > 0.002
	m.set_shader_parameter("speed", streaks)
	m.set_shader_parameter("flow", _fx_flow)
	m.set_shader_parameter("time_s", _fx_time)
	world.environment.adjustment_saturation = world.base_saturation + 0.06 * _fx_flow


func _vibrate(ms: int) -> void:
	if OS.has_feature("mobile") or OS.has_feature("web_android") or OS.has_feature("web_ios"):
		Input.vibrate_handheld(ms)


const VIEW_YAW := 0.3    ## how far the car visibly turns into a lane change (was 0.55: "the car swings too much")


func _update_player_view(dt: float, brake: float) -> void:
	# Whole transform, never just the yaw, so no leftover roll can stick.
	# The car only points about half as far into a lane change as it really
	# slides (calmer to watch); the driving itself is unchanged.
	player_root.transform = Transform3D(Basis(Vector3.UP, -model.heading() * (VIEW_YAW * 0.5 if player_view.is_bike else VIEW_YAW)), Vector3(model.x, 0, player_z))
	var roll := clampf(model.lat_accel * 0.0012, -0.02, 0.02)   # half the old body roll: a stiller car
	var pitch := clampf(model.long_accel * 0.0045, -0.065, 0.035)   # nose dives harder under braking
	player_view.animate(dt, model.speed, -model.steer_input * 0.22, roll, pitch)
	player_view.set_brake(brake > 0.0)
	# No turn signals on the player's car (playtest: "remove the lights when
	# turning left or right"); the brake lamps still work.
	if _cockpit_on:
		var kmh := model.speed * 3.6
		cockpit.update(model.steer_input, model.speed / model.top_speed, audio.engine_rpm(), audio.gear_number(),
				"%d %s" % [int(round(kmh / 1.609 if hud.mph else kmh)), "MPH" if hud.mph else "KM/H"])
		camera.lean = -player_view.lean * 0.5


func _maybe_rebase() -> void:
	if player_z > -HighwayWorld.REBASE:
		return
	var dz := HighwayWorld.REBASE
	player_z += dz
	sim.shift(dz)
	world.rebase(dz)
	drive_fx.shift(dz)
	camera.global_position.z += dz
	player_root.position.z += dz
	audio.shift(dz)
	for id in _sites:
		(_sites[id]["node"] as Node3D).position.z += dz
	for o in _oncoming:
		o["z"] += dz
		(o["view"] as CarVisual).position.z = o["z"]
	for w in _wrecks:
		w["z"] += dz
		(w["view"] as CarVisual).position.z = w["z"]
	for a in sim.agents:
		var v: CarVisual = _views.get(a.id)
		if v:
			v.position.z = a.z


# ------------------------------------------------------------------ crash

## A crash you drive through: the other car is knocked aside, you bounce
## off and lose speed, Flow and some points, then get a short ghost window.
func _bump(a: TrafficSim.Agent) -> void:
	var v: CarVisual = null
	if not a.wreck:  # a parked wreck stays put; you bounce off it
		v = _views.get(a.id)
		_views.erase(a.id)
		_prev_x.erase(a.id)
		sim.agents.erase(a)
	var closing := absf(model.speed - a.speed * -a.dir)
	var dx := model.x - a.x
	var side := signf(dx) if dx != 0.0 else 1.0
	if v:
		_wrecks.append({"view": v, "type": a.type_index, "x": a.x, "z": a.z, "dir": a.dir,
				"speed": a.speed if a.dir > 0 else a.speed + minf(closing, 15.0) * 0.4,
				"lat": -side * clampf(closing * 0.25, 2.0, 6.0), "yaw": PI if a.dir > 0 else 0.0,
				"spin": -side * clampf(closing * 0.05, 0.6, 2.0), "t": 0.0})
	if a.dir > 0:
		model.speed = maxf(model.min_speed, model.speed * 0.3)
	else:
		model.speed = maxf(model.min_speed, minf(model.speed, a.speed * 0.75))
	model.lat_vel = side * clampf(closing * 0.25, 2.5, 6.0)
	var penalty := score.on_crash(closing)
	hud.popup("CRASH", "-%d   ·   CAR %d%%" % [penalty, int(round((1.0 - score.damage) * 100.0))],
			Color(1.0, 0.4, 0.32), true)
	hud.set_bonus("")
	camera.kick(clampf(closing * 0.06, 0.6, 1.4), side)
	audio.impact()
	_vibrate(110)
	_flash.color = Color(1, 1, 1, 0.12)
	_invuln = 1.6


func _update_wrecks(dt: float) -> void:
	_flash.color.a = maxf(0.0, _flash.color.a - dt * 2.0)
	for i in range(_wrecks.size() - 1, -1, -1):
		var w := _wrecks[i]
		w["t"] += dt
		w["speed"] = maxf(0.0, float(w["speed"]) - 8.0 * dt)
		w["z"] += float(w["dir"]) * float(w["speed"]) * dt
		w["lat"] = float(w["lat"]) * exp(-1.5 * dt)
		w["x"] = clampf(float(w["x"]) + float(w["lat"]) * dt, -HighwayWorld.BARRIER_X + 1.1,
				HighwayWorld.BARRIER_X - 1.1)
		w["spin"] = float(w["spin"]) * exp(-1.6 * dt)
		w["yaw"] += float(w["spin"]) * dt
		var v: CarVisual = w["view"]
		v.position = Vector3(w["x"], 0, w["z"])
		v.rotation.y = w["yaw"]
		v.set_brake(true)
		v.animate(dt, w["speed"], 0.0, 0.0, 0.0)
		if float(w["z"]) > player_z + HighwayWorld.BEHIND or float(w["t"]) > 12.0:
			_release_view(w["type"], v)
			_wrecks.remove_at(i)

## A run-ending crash: slow motion, the car is thrown (hard hits flip and
## tumble it), sparks, glass and panels fly, the wreck smokes, and the
## camera circles it before the results.
func _begin_crash(a: TrafficSim.Agent) -> void:
	state = State.CRASHING
	drive_fx.update([], [], Vector3.ZERO, 0.0, false, 0.0, 0.0, 0.0)
	_reset_nitro()
	_cockpit_on = false  # the crash camera circles the car, so show it
	cockpit.visible = false
	player_view.set_body_visible(true)
	var v: CarVisual = _views.get(a.id)
	_views.erase(a.id)
	_prev_x.erase(a.id)
	sim.agents.erase(a)
	# Closing speed: head-on crashes in two-way are much harder.
	var rel := model.speed - a.speed * -a.dir
	var dx := model.x - a.x
	var side := signf(dx) if dx != 0.0 else 1.0
	var side_hit := absf(dx) > (a.width + player_view.width) * 0.5 - 0.5
	var sev := clampf(absf(rel) / 22.0, 0.25, 1.0)
	var flips := sev > 0.4
	_crash = {
		"t": 0.0, "view": v, "type": a.type_index, "o_dir": a.dir,
		"p_speed": model.speed, "p_spin": side * clampf(absf(rel) * 0.06, 0.6, 2.6),
		"p_lat": side * (2.5 if side_hit else 1.0), "p_yaw": player_root.rotation.y,
		"o_x": a.x, "o_z": a.z, "o_speed": maxf(a.speed * 0.3, a.speed - absf(rel) * 0.3) if a.dir > 0 				else a.speed + maxf(rel, 0.0) * 0.55,
		"o_spin": -side * clampf(absf(rel) * 0.03, 0.2, 1.4), "o_yaw": PI if a.dir > 0 else 0.0,
		# Tumble: height above resting, roll (barrel roll) and pitch.
		"y": 0.0, "vy": 1.5 + 3.2 * sev if flips else 0.8, "roll": 0.0, "pitch": 0.0,
		"roll_v": side * (2.5 + 6.0 * sev) if flips else side * 0.8,
		"pitch_v": randf_range(-1.2, 1.2) * sev, "spark_t": 0.0,
		"orbit": side, "slowmo": 0.9 + 0.5 * sev,
	}
	model.speed = (a.speed * 0.6 + model.speed * 0.15) if a.dir < 0 else model.speed * 0.2
	var paint := CarCatalog.paint_for(save.selected_car, save.paint_index(save.selected_car))
	crash_fx.impact(Vector3((model.x + a.x) * 0.5, 0.7, (player_z + a.z) * 0.5), paint, sev)
	camera.kick(1.6, side)
	audio.crash()
	audio.duck_music(true)
	_vibrate(180)
	_flash.color = Color(1, 1, 1, 0.3)
	Engine.time_scale = 0.25
	score.on_bump()
	score.crashes += 1
	score.damage = 1.0
	hud.set_bonus("")
	hud.show_crash()
	hud.popup("WRECKED", "", Color(1.0, 0.36, 0.28), true)


func _update_crash(dt: float) -> void:
	var c := _crash
	var real_dt := dt / maxf(Engine.time_scale, 0.01)
	c["t"] += real_dt
	_flash.color.a = maxf(0.0, _flash.color.a - real_dt * 1.2)
	if c["t"] > c["slowmo"]:
		Engine.time_scale = lerpf(Engine.time_scale, 1.0, 1.0 - exp(-2.5 * real_dt))
	# Player: thrown sideways, skids to a stop while spinning.
	model.speed = maxf(0.0, model.speed - 11.0 * dt)
	player_z -= model.speed * dt
	c["p_spin"] *= exp(-1.2 * dt)
	c["p_yaw"] += c["p_spin"] * dt
	c["p_lat"] *= exp(-2.0 * dt)
	model.x = clampf(model.x + c["p_lat"] * dt, -HighwayWorld.BARRIER_X + 1.2, HighwayWorld.BARRIER_X - 1.2)
	_tumble(c, dt)
	player_view.animate(dt, model.speed, 0.0, 0.0, 0.0)
	player_view.set_brake(true)
	crash_fx.follow(player_root.position + Vector3(0, 0.9, 0))
	# Hit car: shoved along its direction, spins, brakes.
	var v: CarVisual = c.get("view")
	if v:
		c["o_speed"] = maxf(0.0, c["o_speed"] - 9.0 * dt)
		c["o_z"] += float(c["o_dir"]) * c["o_speed"] * dt
		c["o_spin"] *= exp(-1.5 * dt)
		c["o_yaw"] += c["o_spin"] * dt
		v.position = Vector3(c["o_x"], 0, c["o_z"])
		v.rotation.y = c["o_yaw"]
		v.set_brake(true)
		v.animate(dt, c["o_speed"], 0.0, 0.0, 0.0)
	var res := sim.update(dt, player_z, model.x, model.speed, player_view.length,
			player_view.width, score.distance)
	for a in res["despawned"]:
		_on_despawn(a)
	for a in res["spawned"]:
		_on_spawn(a)
	_sync_traffic(dt)
	_update_oncoming(dt)
	world.update(player_z)
	# Cinematic camera: swings round the wreck, rising and pulling back
	# (high enough to look over traffic stopped behind it).
	var target := Vector3(model.x, 0.6, player_z)
	var ang: float = c["orbit"] * 1.1 * smoothstep(0.0, CRASH_TIME, c["t"])
	var d: float = 7.0 + c["t"] * 0.8
	var want := target + Vector3(sin(ang) * d, 3.0 + c["t"] * 0.5, cos(ang) * d)
	camera.h_offset = 0.0
	camera.global_position = camera.global_position.lerp(want, 1.0 - exp(-3.0 * real_dt))
	camera.look_at(target)
	camera.fov = lerpf(camera.fov, 55.0, 1.0 - exp(-2.0 * real_dt))
	if c["t"] >= CRASH_TIME:
		_finish_run("WRECKED")


## Rigid-body-ish tumble of the player car: gravity, bounces that throw
## sparks, roof scraping, then it settles on its wheels or its roof.
func _tumble(c: Dictionary, dt: float) -> void:
	c["vy"] -= 9.8 * dt
	c["y"] += c["vy"] * dt
	c["roll"] += c["roll_v"] * dt
	c["pitch"] += c["pitch_v"] * dt
	var grounded := false
	if c["y"] <= 0.0:
		c["y"] = 0.0
		grounded = true
		var hit_v: float = -c["vy"]
		if hit_v > 1.6:
			c["vy"] = hit_v * 0.38
			c["roll_v"] *= 0.6
			c["pitch_v"] *= 0.4
			crash_fx.scrape(player_root.position + Vector3(0, 0.3, 0), hit_v / 8.0)
			audio.impact()
			_vibrate(50)
		else:
			c["vy"] = 0.0
	if grounded and c["vy"] == 0.0:
		var rest := roundf(c["roll"] / PI) * PI  # back on its wheels, or on its roof
		c["roll"] = lerpf(c["roll"], rest, 1.0 - exp(-5.0 * dt))
		c["roll_v"] *= exp(-5.0 * dt)
		c["pitch"] = lerpf(c["pitch"], 0.0, 1.0 - exp(-5.0 * dt))
		c["pitch_v"] = 0.0
		# Metal on asphalt while it slides on its roof or side.
		c["spark_t"] -= dt
		if cos(c["roll"]) < 0.6 and model.speed > 4.0 and c["spark_t"] <= 0.0:
			c["spark_t"] = 0.1
			crash_fx.scrape(player_root.position + Vector3(0, 0.2, 0), 0.5)
	var b := Basis.from_euler(Vector3(c["pitch"], c["p_yaw"], c["roll"]))
	var cm := Vector3(0, player_view.height * 0.45, 0)
	# Lift so the lowest corner of the body rests on the road.
	var low := INF
	for sx in [-0.5, 0.5]:
		for sy in [0.0, 1.0]:
			for sz in [-0.5, 0.5]:
				var p := b * (Vector3(sx * player_view.width, sy * player_view.height, sz * player_view.length) - cm)
				low = minf(low, p.y)
	var pivot := Vector3(model.x, c["y"] - low, player_z)  # the body rotates about its centre of mass
	player_root.transform = Transform3D(b, pivot - b * cm)


func _finish_run(reason: String) -> void:
	_mark_driving(false)
	Engine.time_scale = 1.0
	audio.duck_music(false)
	player_view.set_body_visible(true)
	audio.stop_engine()
	_fx.visible = false
	state = State.RESULTS
	hud.set_timer(-1.0, 0.0)
	hud.set_bonus("")
	var prev_best := int(save.best_by_mode.get(mode, 0))
	var bank := _bank_run()
	var rw: Dictionary = bank["rw"]
	var rec: Dictionary = bank["rec"]
	var done: Array = bank["done"]
	var mph := hud.mph
	var stats := [
		["Score", UiTheme.money(int(score.score))],
		["Distance", "%.2f %s" % [score.distance / (1609.0 if mph else 1000.0), "mi" if mph else "km"]],
		["Near misses", "%d   (best streak x%d)" % [score.near_misses, score.best_streak]],
		["Crashes", str(score.crashes)],
		["Top speed", "%d %s" % [int(score.top_speed * (2.237 if mph else 3.6)), "mph" if mph else "km/h"]],
		["Cash earned", "+ $ %s" % UiTheme.money(int(rw["cash"]))],
		["XP", "+ %s" % UiTheme.money(int(rw["xp"]))],
	]
	if mode == "time":
		stats.insert(2, ["Checkpoints", str(_checkpoints)])
	var extras := []
	if int(rw["clean_bonus"]) > 0:
		extras.append(["CLEAN RUN, NO CRASHES   + $ %s" % UiTheme.money(int(rw["clean_bonus"])), Color(0.45, 0.95, 0.6)])
	if rec["level_after"] > rec["level_before"]:
		extras.append(["LEVEL UP!  LV %d   + $ %s" % [rec["level_after"], UiTheme.money(rec["level_bonus"])], Hud.ACCENT])
	for m in done:
		extras.append(["MISSION COMPLETE: %s   + $ %s" % [m["text"], UiTheme.money(int(m["reward"]))],
				Color(0.45, 0.95, 0.6)])
	var head := "NEW BEST!" if rec["best"] and prev_best > 0 else reason
	hud.show_results(stats, head, extras)


## Pays the race into the save (cash, XP, records, missions) and writes it.
func _bank_run() -> Dictionary:
	var rw := Progression.run_rewards(score.score, score.distance, score.near_misses, mode, score.crashes)
	var rec := save.record_run(mode, int(score.score), score.distance, score.near_misses,
			int(rw["cash"]), int(rw["xp"]), score.overtakes)
	var done := save.apply_missions({
		"near_misses": score.near_misses, "distance_km": int(score.distance / 1000.0),
		"top_kmh": int(score.top_speed * 3.6), "flow_drives": score.flow_activations,
		"overtakes_total": score.overtakes, "twoway_m": int(score.oncoming_distance),
		"checkpoints": _checkpoints, "best_streak": score.best_streak,
	})
	save.save_to_disk()
	return {"rw": rw, "rec": rec, "done": done}


# ------------------------------------------------------------------ autopilot

## Picks the lane with the most free road ahead and steers into it.
func _autopilot() -> Array:
	var best_lane := sim.lane_of_x(model.x)
	var best_free := -1.0
	var cur := best_lane
	var frees := []
	for l in sim.lanes:
		var free := 400.0
		for a in sim.agents:
			if a.occupies(l) and a.z < player_z + 3.0:
				free = minf(free, (player_z - a.z) * (0.35 if a.dir > 0 else 1.0))
		frees.append(free)
	for l in sim.lanes:
		var f: float = frees[l]
		# Only consider adjacent lanes whose side is clear right now.
		if absi(l - cur) > 1:
			continue
		if l != cur:
			var blocked := false
			for a in sim.agents:
				if a.occupies(l) and absf(a.z - player_z) < (a.length + player_view.length) * 0.5 + 2.0:
					blocked = true
			if blocked:
				continue
		var bonus := 15.0 if l == cur else 0.0
		if f + bonus > best_free:
			best_free = f + bonus
			best_lane = l
	var tx := sim.lane_x(best_lane)
	# Skilled driving: drift towards a car being passed in the next lane.
	for a in sim.agents:
		if absi(a.lane - best_lane) == 1 and not a.changing() and a.dir < 0 \
				and a.z < player_z + 2.0 and a.z > player_z - 12.0:
			tx += signf(a.x - tx) * 0.75
			break
	var steer := clampf((tx - model.x) * 0.9 - model.lat_vel * 0.3, -1.0, 1.0)
	var need := 18.0 + model.speed * 0.9
	var brake := 1.0 if frees[cur] < need and best_lane == cur else 0.0
	return [steer, brake]


# ------------------------------------------------------------------ harness

func _dev_harness(dt: float) -> void:
	if _args.has("census") and _run_time >= float(_args["census"]):  # draw calls per object group
		_args.erase("census")
		_census()
	if _args.has("slow"):  # pretend to be a weak phone: every frame takes N ms longer
		OS.delay_msec(int(_args["slow"]))
	if _args.has("slow-gpu"):  # ...or one whose GPU is the limit (cost scales with pixels)
		var sc := get_viewport().scaling_3d_scale
		OS.delay_msec(int(float(_args["slow-gpu"]) * sc * sc))
	if state == State.PLAYING or state == State.CRASHING or _args.has("menu"):
		_run_time += dt
		if _args.has("bench") and _run_time > 2.0:
			_frame_times.append(_run_dt)
			if _args.has("uncapped"):
				var vp := get_viewport().get_viewport_rid()
				_gpu_ms.append(RenderingServer.viewport_get_measured_render_time_gpu(vp))
				_cpu_ms.append(RenderingServer.viewport_get_measured_render_time_cpu(vp)
						+ RenderingServer.get_frame_setup_time_cpu())
			if _args.has("nodelog") and Engine.get_process_frames() % 3000 == 0:
				_node_census()
			if _args.has("memlog") and Engine.get_process_frames() % 600 == 0:  # every ~10 s
				print("MEM t=%.0f static=%.1fMB tex=%.1fMB video=%.1fMB objects=%d nodes=%d" % [_run_time,
						Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0,
						Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / 1048576.0,
						Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0,
						Performance.get_monitor(Performance.OBJECT_COUNT), Performance.get_monitor(Performance.OBJECT_NODE_COUNT)])
			if _run_dt > float(_args.get("hitch-ms", "50")) / 1000.0:
				print("HITCH %.1f ms at t=%.2f dist=%d traffic=%d (script %.1f ms, physics %.1f ms)" % [_run_dt * 1000.0,
						_run_time, int(score.distance), sim.agents.size(),
						Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
						Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0])
				print("HITCH   last frame: %s" % ", ".join(_last_events))
	# Every rendered frame the camera must be near the car (catches world-rebase slips).
	if _args.has("bench") and state == State.PLAYING and not _cockpit_on \
			and absf(camera.global_position.z - player_z) > 40.0:
		print("CAMERA OFF CAR by %.0f m at dist=%d" % [camera.global_position.z - player_z, int(score.distance)])
	if state == State.PLAYING and _args.has("crash-at") and _run_time >= float(_args["crash-at"].split(",")[0]):
		var rest: PackedStringArray = _args["crash-at"].split(",").slice(1)
		if rest.is_empty():
			_args.erase("crash-at")
		else:
			_args["crash-at"] = ",".join(rest)
		var near: TrafficSim.Agent = null
		for a in sim.agents:
			if a.dir < 0 and a.z < player_z and (near == null or a.z > near.z):
				near = a
		if near:  # put it right in front, slightly offset, and hit it
			near.x = model.x + 0.7
			near.z = player_z - (near.length + player_view.length) * 0.5 + 0.4
			if score.would_wreck(absf(model.speed - near.speed * -near.dir)):
				_begin_crash(near)
			else:
				_bump(near)
	if state == State.PLAYING and _args.has("pause-at") and _run_time >= float(_args["pause-at"]):
		_args.erase("pause-at")
		set_paused(true)
		if _args.has("shot-prefix"):  # the run clock stops while paused: shoot on a real timer
			get_tree().create_timer(0.6, true).timeout.connect(
					func(): _screenshot("%s_pause.png" % _args["shot-prefix"]))
	if state == State.PLAYING and _args.has("pop-at") and _run_time >= float(_args["pop-at"]):
		player_view.exhaust_pop(1.0)   # harness: hold the exhaust flame on from S seconds
	if state == State.PLAYING and _args.has("flow-at") and _run_time >= float(_args["flow-at"]):
		_args.erase("flow-at")
		score.flow = 1.0
		score.flow_active = true
		hud.popup("FLOW DRIVE", "All points x2", Hud.FLOW_COL, true)
		audio.flow_started()
	if state == State.RESULTS and _args.has("autopilot") and _args.has("restart"):
		start_run(mode, env)
	# The bend only yaws the car, so while driving it must stay upright.
	if state == State.PLAYING and _args.has("bench") and player_root.basis.y.y < 0.995:
		print("PLAYER TILTED at %.1f s: up=%s" % [_run_time, player_root.basis.y])
	if not _shots.is_empty() and _run_time >= _shots[0] and (state != State.MENU or _args.has("menu")):
		var t: float = _shots.pop_front()
		_screenshot("%s_%05.1f.png" % [_args.get("shot-prefix", "user://shot"), t])
	if _args.has("quit-at") and (_run_time >= float(_args["quit-at"]) \
			or Time.get_ticks_msec() > float(_args["quit-at"]) * 1000.0 + 15000.0):
		_quit()
	if state == State.RESULTS and _args.has("shot-results") and not _args.has("_res_done"):
		_args["_res_done"] = "1"
		await get_tree().create_timer(0.6).timeout
		_screenshot("%s_results.png" % _args.get("shot-prefix", "user://shot"))


func _screenshot(path: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(path)
	print("SHOT ", path, " state=", State.keys()[state], " score=", int(score.score),
			" dist=", int(score.distance), " speed=", int(model.speed * 3.6), " traffic=", sim.agents.size())


func _quit() -> void:
	if _args.has("bench") and _frame_times.size() > 0:
		var arr := _frame_times.duplicate()
		arr.sort()
		var total := 0.0
		for f in arr:
			total += f
		var avg := total / arr.size()
		print("BENCH frames=%d avg_ms=%.2f p95_ms=%.2f max_ms=%.2f draw_calls=%d prims=%d" % [
			arr.size(), avg * 1000.0, arr[int(arr.size() * 0.95)] * 1000.0, arr[-1] * 1000.0,
			Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
			Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)])
		if _gpu_ms.size() > 0:
			var g := 0.0
			var c := 0.0
			for k in _gpu_ms.size():
				g += _gpu_ms[k]
				c += _cpu_ms[k]
			print("BENCH render gpu_ms=%.2f cpu_ms=%.2f (measured by the renderer)" % [g / _gpu_ms.size(), c / _cpu_ms.size()])
	if not _prof.is_empty() and _frame_times.size() > 0:
		var keys := _prof.keys()
		keys.sort_custom(func(x, y): return _prof[x] > _prof[y])
		var tot := 0
		for k in keys:
			tot += _prof[k]
		print("PROFILE script total %.3f ms/frame" % (tot / 1000.0 / _frame_times.size()))
		for k in keys:
			print("PROFILE %-22s %.3f ms/frame" % [k, _prof[k] / 1000.0 / _frame_times.size()])
	print("RUN mode=%s score=%d dist=%d near=%d overtakes=%d flow=%d state=%s" % [
		mode, int(score.score), int(score.distance), score.near_misses, score.overtakes,
		score.flow_activations, State.keys()[state]])
	get_tree().quit()


## --nodelog: which kinds of node there are, and under which parent (leak hunting).
func _node_census() -> void:
	var counts := {}
	var stack: Array[Node] = [get_tree().root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children():
			stack.append(c)
		var par := n.get_parent()
		var key := "%s <- %s" % [n.get_class(), par.name if par else "-"]
		counts[key] = counts.get(key, 0) + 1
	var keys := counts.keys()
	keys.sort_custom(func(x, y): return counts[x] > counts[y])
	var pooled := 0
	for k in _pools:
		pooled += (_pools[k] as Array).size()
	var cars := 0
	for c in get_children():
		if c is CarVisual:
			cars += 1
	print("NODES t=%.0f views=%d oncoming=%d wrecks=%d sites=%d pooled=%d carvisuals=%d agents=%d" % [_run_time,
			_views.size(), _oncoming.size(), _wrecks.size(), _sites.size(), pooled, cars, sim.agents.size()])
	for k in keys.slice(0, 12):
		print("NODES   %5d  %s" % [counts[k], k])


## --census=S: prints the frame's draw calls, then how many each group of
## objects costs (hidden for two frames each). For performance work.
func _census() -> void:
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var base := Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
	print("CENSUS total draw calls: ", base)
	var groups := {"traffic+player": _views.values() + [player_root]}
	for c in world.get_children():
		if c is Node3D:
			var key: String = c.name if not str(c.name).begins_with("@") else c.get_class()
			if not groups.has(key):
				groups[key] = []
			groups[key].append(c)
	for k in groups:
		var nodes: Array = groups[k]
		var was := []
		for n in nodes:
			was.append(n.visible)
			n.visible = false
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		var dc := Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
		for i in nodes.size():
			nodes[i].visible = was[i]
		if base - dc > 8:
			print("CENSUS %-28s %4d nodes  -%d draw calls" % [k, nodes.size(), base - dc])
	await RenderingServer.frame_post_draw
