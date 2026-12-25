extends Node
## What the glow costs and what cheaper settings do to the picture.
## NOT part of the game: added as an autoload to a temporary copy only
## (PROBE=glow traffic_check.sh). The game is frozen; one running program switches
## between settings of the one environment, no shader is exchanged:
##   base / base2   the game's glow, twice: the difference between them is the noise
##   off            no glow at all: the most that could be saved; looks different
##   zero           glow worked out, but added at strength 0: what the glow adds
##   n3             the widest, faintest level left out      (iPhone type only: OpenGL
##   n3c            the same, its light given to the next     has four fixed levels)
##   deep           control: three more, invisibly weak levels (iPhone type only)
##   mirror         no glow in the cockpit mirrors
## Always add --no-autopause (a window without focus would pause the game).
## Scene: --play --autopilot --district=city|country [--cam=cockpit], or --screen=garage
##   --gp-look       compare pictures instead of timing: lights, cameras, places, a tunnel
##   --gp-move=M     with --gp-look: drive on in steps of M metres and compare the change
##                   from picture to picture (flicker)
##   --gp-mirror     time and compare the two mirrors themselves (with --cam=cockpit)
##   --gp-env=night  time in this light       --gp-tunnel   time inside the first tunnel
##   --gp-brake      brake lamps on           --gp-after=S  freeze after S seconds (default 8)
##   --gp-blocks=N   --gp-out=PREFIX          save the most different pictures
var a := {}
var game: Node
var env: Environment
var mirror_env: Environment
var own := {}
var vps: Array = []
var variants: Array = ["base", "off", "base2", "mirror"]


func _enter_tree() -> void:
	for s in OS.get_cmdline_user_args():
		var kv := s.trim_prefix("--").split("=", true, 1)
		a[kv[0]] = kv[1] if kv.size() > 1 else "1"
	get_tree().node_added.connect(_on_node)


func _on_node(n: Node) -> void:
	if game == null and n.get_parent() == get_tree().root and "sim" in n:
		game = n
		_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await RenderingServer.frame_post_draw


func _remember() -> void:
	own = {"i": env.glow_intensity, "l3": env.get("glow_levels/3"), "l4": env.get("glow_levels/4"), "l7": env.get("glow_levels/7")}
	mirror_env = env.duplicate()
	mirror_env.glow_enabled = false


func _use(v: String) -> void:
	env.glow_enabled = v != "off"
	env.glow_intensity = 0.0 if v == "zero" else own["i"]
	env.set("glow_levels/3", own["l3"] + (own["l4"] if v == "n3c" else 0.0))
	env.set("glow_levels/4", 0.0 if v in ["n3", "n3c"] else own["l4"])
	env.set("glow_levels/7", 0.011 if v == "deep" else own["l7"])
	for c in _mirror_cams():
		c.environment = mirror_env if v == "mirror" else null


func _mirror_cams() -> Array:
	return [game.cockpit._mirror_cam, game.cockpit._side_cam].filter(func(c): return c != null)


func _set_env(e: String) -> void:
	_use("base")
	game._set_env(e)
	_remember()


func _place(z: float, cam: String) -> void:
	game._unbend()
	game.player_root.position.z = z
	game.world.update(z)
	var c: Camera3D = game.camera
	var p: Vector3 = game.player_root.position
	c.h_offset = 0.0
	c.fov = 58.0
	c.global_position = p + Vector3(0, 2.35, 6.4)
	if cam == "chase":
		c.look_at(p + Vector3(0, 0.85, -25))
	else:   # degrees to the right of the road
		var ang := deg_to_rad(float(cam))
		c.look_at(c.global_position + Vector3(sin(ang), 0.12, -cos(ang)) * 20.0)
	game._bend_scene()


func _lamps(on: bool, brake: bool) -> void:
	var v: CarVisual = game.player_view
	v._head_target = 1.0 if on else 0.0
	v._head_k = v._head_target
	v._apply_headlights()
	v.set_brake(brake)


func _tunnel_z() -> float:
	var u: float = game.world.u_of(game.player_z)
	var tn: Array = game.world.curve.tunnels_between(u, u + 5000.0)[0]
	return -(tn[0] + 60.0) - game.world.shifted_total


func _run() -> void:
	while StartupLog.active:
		await get_tree().process_frame
	if a.has("play"):
		while game.state != game.State.PLAYING or game._run_time < float(a.get("gp-after", "8")):
			await get_tree().process_frame
	else:
		await get_tree().create_timer(3.0).timeout
	game.process_mode = Node.PROCESS_MODE_DISABLED
	env = game.world.environment
	_remember()
	if RenderingServer.get_current_rendering_method() != "gl_compatibility":
		variants += ["n3", "n3c", "deep"]
	print("LIGHTS glow: intensity %.2f, threshold %.2f, levels %s | 3D picture %s at scale %.2f, mode %d" % [env.glow_intensity, env.glow_hdr_threshold,
			range(1, 8).map(func(i): return snappedf(env.get("glow_levels/%d" % i), 0.01)), get_viewport().size, get_viewport().scaling_3d_scale, get_viewport().scaling_3d_mode])
	if a.has("gp-mirror"):
		for p in [game.cockpit._mirror_vp, game.cockpit._side_vp]:
			p.render_target_update_mode = SubViewport.UPDATE_ALWAYS
			vps.append(p)
		variants.erase("deep")   # these small pictures do not have that many levels
		if a.has("gp-env"):
			_set_env(a["gp-env"])
		await _frames(60)
		for p in vps:
			await _compare("mirror %s" % p.size, p, ["base2", "zero", "mirror"], "mirror%d" % p.size.x)
	else:
		vps = [get_viewport()]
	if a.has("gp-look"):
		await _look()
	else:
		await _time()
	get_tree().quit()


var worst := {}


## Largest step, mean step and share of the picture changed by 1 / over 3 steps.
func _compare(name: String, vp: Viewport, list: Array, file := "") -> void:
	_use("base")
	await _frames(4)
	var ref := vp.get_texture().get_image()
	ref.convert(Image.FORMAT_RGB8)
	var out := ""
	for v in list:
		_use(v)
		await _frames(4)
		var img := vp.get_texture().get_image()
		img.convert(Image.FORMAT_RGB8)
		var d := _diff(ref, img)
		out += " | %s max %d mean %.3f, any %.1f%%, over 3: %.2f%%" % [v, d[0], d[1], d[2], d[3]]
		if a.has("gp-out") and file != "" and d[0] > worst.get(v, 0):
			worst[v] = d[0]
			ref.save_png("%s_%s_base.png" % [a["gp-out"], v])
			img.save_png("%s_%s.png" % [a["gp-out"], v])
	_use("base")
	print("LOOK %s%s" % [name, out])


func _diff(x: Image, y: Image) -> Array:
	var p := x.get_data()
	var q := y.get_data()
	if p == q:
		return [0, 0.0, 0.0, 0.0]
	var most := int(x.compute_image_metrics(y, false)["max"])
	var sum := 0
	var some := 0
	var many := 0
	var n := 0
	for k in range(0, p.size() - 2, 21):   # every 7th pixel is enough to count
		var s := maxi(absi(p[k] - q[k]), maxi(absi(p[k + 1] - q[k + 1]), absi(p[k + 2] - q[k + 2])))
		sum += s
		some += int(s > 0)
		many += int(s > 3)
		n += 1
	return [most, float(sum) / n, 100.0 * some / n, 100.0 * many / n]


func _look() -> void:
	var list: Array = variants.filter(func(v): return v not in ["base", "mirror", "deep"])
	list.append("zero")
	if not a.has("play"):
		await _compare("menu or garage", get_viewport(), list, "g")
		return
	var start: float = game.player_root.position.z
	if a.has("gp-move"):
		await _move(start, list)
		return
	for e in ["day", "sunset", "night"]:
		_set_env(e)
		for spot in [["city", start, "chase"], ["city 90 m on", start - 90.0, "chase"], ["side", start - 40.0, "40"], ["tunnel", _tunnel_z(), "chase"]]:
			_place(spot[1], spot[2])
			for brake in [false, true]:
				_lamps(e == "night" or spot[0] == "tunnel", brake)
				await _frames(60 if not brake else 4)   # sky reflections settle after a change of light
				await _compare("%s %s%s" % [e, spot[0], " braking" if brake else ""], get_viewport(), list, "g")


func _move(start: float, list: Array) -> void:
	for e in ["day", "night"]:
		_set_env(e)
		_lamps(e == "night", true)
		var last := {}
		var jump := {}
		var gap := {}
		for i in 24:
			_place(start - i * float(a["gp-move"]), "chase")
			await _frames(30 if i == 0 else 2)
			var now := {}
			for v in ["base"] + list:
				_use(v)
				await _frames(3)
				now[v] = get_viewport().get_texture().get_image()
				now[v].convert(Image.FORMAT_RGB8)
				if v != "base":
					gap[v] = maxf(gap.get(v, 0.0), _diff(now["base"], now[v])[0])
				if last.has(v):
					jump[v] = jump.get(v, 0.0) + _diff(last[v], now[v])[1] / 23.0
			last = now
		print("LOOK moving %s, 24 pictures %s m apart: mean change from picture to picture %s | largest step against base %s" % [e, a["gp-move"], jump, gap])


func _time() -> void:
	if a.has("gp-env") and not a.has("gp-mirror"):
		_set_env(a["gp-env"])
	if a.has("gp-tunnel"):
		_place(_tunnel_z(), "chase")
	if a.has("gp-tunnel") or a.has("gp-brake"):
		_lamps(a.has("gp-tunnel") or game.world.is_night, a.has("gp-brake"))
	await _frames(30)
	for p in vps:
		RenderingServer.viewport_set_measure_render_time(p.get_viewport_rid(), true)
	if not a.has("gp-mirror"):
		variants.erase("mirror")
	for v in variants:
		_use(v)
		await _frames(6)
	var t := {}
	var meds := {}
	var draws := {}
	for v in variants:
		t[v] = [[], [], []]
		meds[v] = []
	for block in int(a.get("gp-blocks", "14")):
		for k in variants.size():
			var v: String = variants[(k + block) % variants.size()]
			_use(v)
			await _frames(12)   # GPU times arrive a few frames late
			var mine := []
			var last := Time.get_ticks_usec()
			for i in 60:
				await RenderingServer.frame_post_draw
				var now := Time.get_ticks_usec()
				var g := 0.0
				var c := 0.0
				for p in vps:
					g += RenderingServer.viewport_get_measured_render_time_gpu(p.get_viewport_rid())
					c += RenderingServer.viewport_get_measured_render_time_cpu(p.get_viewport_rid())
				mine.append(g)
				t[v][1].append(c)
				t[v][2].append((now - last) / 1000.0)
				last = now
			t[v][0].append_array(mine)
			draws[v] = vps[0].get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME)
			mine.sort()
			meds[v].append(mine[30])
	for v in variants:
		var out := ""
		for l in t[v]:
			l.sort()
			out += " %.4f/%.4f/%.4f |" % [l[l.size() / 2], l[l.size() * 95 / 100], l[l.size() * 99 / 100]]
		var diff := []
		for i in meds[v].size():
			diff.append(meds["base"][i] - meds[v][i])
		var faster := diff.filter(func(x): return x > 0.0).size()
		diff.sort()
		print("TIME %-6s p50/p95/p99 ms: gpu, render cpu, frame:%s %d draws | saved gpu %.4f ms (%.4f..%.4f), faster in %d of %d blocks" % [v, out, draws[v],
				diff[diff.size() / 2], diff[diff.size() / 4], diff[diff.size() * 3 / 4], faster, diff.size()])
	print("LIGHTS video %.1f MB" % (Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0))
