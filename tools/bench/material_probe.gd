extends Node
## What the road and the building material cost, and whether a cheaper version of one
## shader looks the same. NOT part of the game: added as an autoload to a temporary
## copy only (material_check.sh). The game is frozen; one running program switches
## between versions of ONE shader (res://variants/<material>_<version>.gdshader):
##   base    the game's own shader          <candidates>  see tools/bench/proposals
##   ceil    lit, but without any of the shader's own work: the most that could be saved
##   ctl     control: 12 more small sums per pixel, to show that the timing can see them
## Identical copies of a shader can differ in speed for as long as the program runs, so
## the timing uses three copies of each version, in mixed order (PAIR lines; "same" = a
## second set of three identical copies of base: its difference to base is the noise).
## Always add --no-autopause. Scene: --play --autopilot --district=city|country
## [--cam=cockpit], or --screen=garage
##   --mp-mat=road|building   --mp-set=a,b   the candidates to compare
##   --mp-mat=pair            both shaders at once: --mp-set=pair,night,lines
##   --mp-look        compare pictures instead of timing: lights, cameras, places, a tunnel
##   --mp-move=M      with --mp-look: drive on in steps of M metres and compare the change
##                    from picture to picture (flicker); with --mp-tunnel through its entrance
##   --mp-lights=a,b  with --mp-look: day, sunset, night, fade10, fade50 (lamps at 10 / 50 %)
##   --mp-here        with --mp-look: only the view the game shows (cockpit); add --no-hud to
##                    every --mp-look, or messages still fading out count as differences
##   --mp-env=night   this light              --mp-tunnel   inside the first tunnel
##   --mp-side        look square at the facades            --mp-dense   full traffic
##   --mp-two         two-way road            --mp-mirror=N measure the cockpit's mirror, N times as
##                    wide and high (its real size is too small to time on OpenGL)
##   --mp-after=S     freeze after S seconds (default 8)    --mp-blocks=N (default 9)
##   --mp-own=day,sunset,night,tunnel,mirror-day,mirror-night   time only the shaders this copy
##                    came with, to compare two builds (start them in turn)
##   --mp-out=PREFIX  save the most different pictures      --mp-places=N

var a := {}
var game: Node
var mats := {}   ## "road" / "building" -> its materials
var shaders := {}
var list: Array = []


func _enter_tree() -> void:
	for s in OS.get_cmdline_user_args():
		var kv := s.trim_prefix("--").split("=", true, 1)
		a[kv[0]] = kv[1] if kv.size() > 1 else "1"
	get_tree().node_added.connect(_on_node)


func _on_node(n: Node) -> void:
	if game == null and n.get_parent() == get_tree().root and "sim" in n:
		game = n
		if a.has("mp-dense"):
			game.sim.density_start = game.sim.density_max
		_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await RenderingServer.frame_post_draw


## The version of one shader that belongs to a version name. Pair: both shaders change together.
func _code(kind: String, v: String) -> String:
	if v == "same":
		v = "base"
	if a["mp-mat"] == "pair" and v in ["pair", "night", "lines"]:
		var changed := {"building": "night", "road": "lines"}
		v = changed[kind] if v in ["pair", changed[kind]] else "base"
	return FileAccess.get_file_as_string("res://variants/%s_%s.gdshader" % [kind, v]).replace("\r\n", "\n")


func _make(copies: int) -> void:
	for kind: String in mats:
		assert(_code(kind, "base") == mats[kind][0].shader.code.replace("\r\n", "\n"), "base is not the game's shader")
	var order: Array = []
	for k in copies:   # mixed order: forwards, backwards, from the middle
		var l := list.duplicate()
		if k == 1:
			l.reverse()
		elif k == 2:
			l = l.slice(l.size() / 2) + l.slice(0, l.size() / 2)
		for v in l:
			order.append("%s%d" % [v, k + 1])
	if copies == 1:   # never used: the very first version is drawn in another order than all later ones,
		order.push_front("base0")   # and billboards level with their board then change (see ROOMS report)
	for i in order.size():
		var v: String = order[i]
		shaders[v] = {}
		for kind: String in mats:
			shaders[v][kind] = Shader.new()
			shaders[v][kind].code = _code(kind, v.left(-1)) + "\n// %d\n" % i


func _use(v: String) -> void:
	for kind: String in mats:
		for m in mats[kind]:
			m.shader = shaders[v][kind]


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
	elif cam == "low":   # close over the road: markings, grain, rumble strips
		c.global_position = p + Vector3(3.0, 0.7, 2.0)
		c.look_at(p + Vector3(5.5, -0.5, -9))
	else:   # degrees to the right of the road; +-90 is square to the facades
		var ang := deg_to_rad(float(cam))
		c.look_at(c.global_position + Vector3(sin(ang), 0.12, -cos(ang)) * 20.0)
	game._bend_scene()


## The light of day, sunset or night with the player's headlights to match, as in the game.
## "fade10" / "fade50": night with every lamp at 10 / 50 percent.
func _light(e: String, dark := false) -> void:
	var part := float(e.trim_prefix("fade")) / 100.0 if e.begins_with("fade") else 1.0
	if part < 1.0:
		e = "night"
	game._set_env(e)
	if part < 1.0:
		game.world._bld_mat.set_shader_parameter("night", part)
		for m in game.world._road_mats:
			m.set_shader_parameter("lamps", part)
			m.set_shader_parameter("wetness", part)
	var on := e == "night" or dark
	var v: CarVisual = game.player_view
	v._head_target = 1.0 if on else 0.0
	v._head_k = v._head_target
	v._apply_headlights()
	_beam(on)


func _beam(on: bool) -> void:
	var nose: Vector3 = game.player_root.transform * Vector3(0.0, 0.0, -game.player_view.length * 0.5)
	RenderingServer.global_shader_parameter_set("player_beam", Vector4(nose.x, nose.z, 0.0, 1.0 if on else 0.0))


func _tunnel_z() -> float:
	var u: float = game.world.u_of(game.player_z)
	var tn: Array = game.world.curve.tunnels_between(u, u + 5000.0)[0]
	return -(tn[0] + 60.0) - game.world.shifted_total


func _run() -> void:
	while StartupLog.active:
		await get_tree().process_frame
	if a.has("play"):
		while game.state != game.State.PLAYING or game._run_time < float(a.get("mp-after", "8")):
			await get_tree().process_frame
	else:
		await get_tree().create_timer(3.0).timeout
	game.process_mode = Node.PROCESS_MODE_DISABLED
	if a["mp-mat"] != "building":
		mats["road"] = game.world._road_mats
	if a["mp-mat"] != "road":
		mats["building"] = [game.world._bld_mat]
	for t in ["albedo_rough", "normal_rough"]:   # packed road textures, if this copy has them
		if mats.has("road") and ResourceLoader.exists("res://assets/env/textures/asphalt_%s.png" % t):
			for m in mats["road"]:
				m.set_shader_parameter(t + "_tex", load("res://assets/env/textures/asphalt_%s.png" % t))
	if a.has("mp-own"):
		await _time_own()
		get_tree().quit()
		return
	list = ["base"] + Array(a.get("mp-set", "").split(",", false)) + ["same"]
	if a.has("mp-two"):
		game.world.set_two_way(true)
	if a.has("mp-look"):
		_make(1)
		await _look()
	else:
		list += ["ceil", "ctl"]
		_make(3)
		await _time()
	print("LIGHTS video %.1f MB, engine %.1f MB" % [Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0, Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0])
	get_tree().quit()


# ---------------------------------------------------------------- pictures

## [largest step, mean step, share changed at all, share changed by over 3 steps], of 255 / percent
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


## Difference to the nearer of two identical copies of the game's shader. A few billboard
## pixels depend on the drawing order and flip between copies: they do not count.
func _nearer(refs: Array, img: Image) -> Array:
	var d := _diff(refs[0], img)
	var e := _diff(refs[1], img)
	return d if d[0] <= e[0] else e


func _shot(v: String) -> Image:
	_use(v + "1")
	await _frames(3)
	var img := get_viewport().get_texture().get_image()
	img.convert(Image.FORMAT_RGB8)
	return img


func _look() -> void:
	for v in shaders:   # build everything first
		_use(v)
		await _frames(4)
	var others := list.filter(func(v): return v != "base")
	var start: float = game.player_root.position.z
	if a.has("mp-move"):
		await _move(start, others)
		return
	var saved := {}
	var spots := [["here", 0.0]] if a.has("mp-here") else [["chase", 0.0], ["low", -20.0], ["35", -40.0], ["-90", -60.0], ["90", -80.0], ["tunnel", 0.0]]
	for e in Array(a.get("mp-lights", "day,sunset,night").split(",")):
		for spot in spots:
			var inside: bool = spot[0] == "tunnel"
			if inside and not mats.has("road"):
				continue
			var worst := {}
			for i in int(a.get("mp-places", "3")):
				if spot[0] != "here":
					_place((_tunnel_z() if inside else start) + spot[1] - i * 61.0, "chase" if inside else spot[0])
				_light(e, inside)
				await _frames(60 if i == 0 else 4)   # sky reflections settle after a change of light
				var ref := await _shot("base")
				var ref2 := await _shot("same")
				for v in others:
					var img := await _shot(v)
					var d := _diff(ref, img) if v == "same" else _nearer([ref, ref2], img)
					var w: Array = worst.get(v, [0, 0.0, 0.0, 0.0])
					worst[v] = range(4).map(func(k): return maxf(w[k], d[k]))
					if a.has("mp-out") and d[0] > saved.get(v, 0):
						saved[v] = d[0]
						ref.save_png("%s_%s_base.png" % [a["mp-out"], v])
						img.save_png("%s_%s.png" % [a["mp-out"], v])
			var out := ""
			for v in others:
				out += " | %s max %d mean %.4f any %.2f%% over3 %.3f%%" % ([v] + worst[v])
			print("LOOK %s %s%s" % [e, spot[0], out])


func _move(start: float, others: Array) -> void:
	var entrance := _tunnel_z() + 60.0 if a.has("mp-tunnel") else 0.0
	for e in ["day", "night"]:
		var last := {}
		var jump := {}
		var gap := {}
		for i in 30:
			var z := start if not a.has("mp-tunnel") else entrance + 25.0
			_place(z - i * float(a["mp-move"]), a.get("mp-side", "chase"))
			_light(e, a.has("mp-tunnel"))
			await _frames(60 if i == 0 else 2)
			var now := {}
			for v in ["base", "same"] + others.filter(func(v): return v != "same"):
				now[v] = await _shot(v)
				if v != "base":
					var d := _diff(now["base"], now[v]) if v == "same" else _nearer([now["base"], now["same"]], now[v])
					var w: Array = gap.get(v, [0, 0.0])
					gap[v] = [maxi(w[0], d[0]), snappedf(maxf(w[1], d[3]), 0.0001)]
				if last.has(v):
					jump[v] = jump.get(v, 0.0) + _diff(last[v], now[v])[1] / 29.0
			last = now
		print("LOOK moving %s, 30 pictures %s m apart: mean change from picture to picture %s | largest step against base, percent of pixels over 3 steps: %s" % [e, a["mp-move"], jump, gap])


# ---------------------------------------------------------------- timing

## Only the shaders this copy of the game came with, untouched: for comparing two builds.
## No shader is exchanged here, so nothing depends on which version was made or used first.
func _time_own() -> void:
	for e: String in str(a["mp-own"]).split(","):
		var vp: Viewport = get_viewport()
		if e == "tunnel":
			_place(_tunnel_z(), "chase")
			_light("day", true)
		else:
			_light(e.trim_prefix("mirror-"))
		if e.begins_with("mirror-"):   # the cockpit mirror, six times as large, every frame
			vp = game.cockpit._mirror_vp
			if (vp as SubViewport).render_target_update_mode != SubViewport.UPDATE_ALWAYS:
				(vp as SubViewport).size *= 6
				(vp as SubViewport).render_target_update_mode = SubViewport.UPDATE_ALWAYS
		var rid := vp.get_viewport_rid()
		RenderingServer.viewport_set_measure_render_time(rid, true)
		await _frames(600)
		var t := [[], [], []]
		var last := Time.get_ticks_usec()
		for i in 1500:
			await RenderingServer.frame_post_draw
			var now := Time.get_ticks_usec()
			t[0].append(RenderingServer.viewport_get_measured_render_time_gpu(rid))
			t[1].append(RenderingServer.viewport_get_measured_render_time_cpu(rid))
			t[2].append((now - last) / 1000.0)
			last = now
		var out := ""
		for l: Array in t:
			l.sort()
			out += " %.4f/%.4f/%.4f |" % [l[750], l[1425], l[1485]]
		print("OWN %s | p50/p95/p99 gpu, render cpu, frame:%s %d draws, road z %.3f" % [e, out,
				vp.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME), game.player_root.position.z])


func _time() -> void:
	if a.has("mp-side"):
		_place(game.player_root.position.z, str(a["mp-side"]) if a["mp-side"] != "1" else "90")
	if a.has("mp-tunnel"):
		_place(_tunnel_z(), "chase")
	if a.has("mp-env") or a.has("mp-tunnel"):
		_light(a.get("mp-env", "day"), a.has("mp-tunnel"))
	var vp: Viewport = get_viewport()
	if a.has("mp-mirror"):
		vp = game.cockpit._mirror_vp
		(vp as SubViewport).size *= int(a["mp-mirror"])
		(vp as SubViewport).render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var rid := vp.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(rid, true)
	var names := shaders.keys()
	for r in 3:   # build everything, and bring the graphics card up to speed
		for v in names:
			_use(v)
			await _frames(20)
	var t := {}
	var med := {}
	var draws := {}
	for v in names:
		t[v] = [[], [], []]
		med[v] = []
	for block in int(a.get("mp-blocks", "9")):
		for k in names.size():
			var v: String = names[(k + block * 5) % names.size()]
			_use(v)
			await _frames(12)   # GPU times arrive a few frames late
			var mine := []
			var last := Time.get_ticks_usec()
			for i in 60:
				await RenderingServer.frame_post_draw
				var now := Time.get_ticks_usec()
				mine.append(RenderingServer.viewport_get_measured_render_time_gpu(rid))
				t[v][1].append(RenderingServer.viewport_get_measured_render_time_cpu(rid))
				t[v][2].append((now - last) / 1000.0)
				last = now
			t[v][0].append_array(mine)
			draws[v] = vp.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME)
			mine.sort()
			med[v].append(mine[30])
	_use("base1")
	var mid := func(l: Array, q: float) -> float:
		var s := l.duplicate()
		s.sort()
		return s[int(s.size() * q)]
	var base := []
	for v in list:
		var g := []
		var all := [[], [], []]
		for c in 3:
			g.append(mid.call(t["%s%d" % [v, c + 1]][0], 0.5))
			for l in 3:
				all[l].append_array(t["%s%d" % [v, c + 1]][l])
		var mean: float = (g[0] + g[1] + g[2]) / 3.0
		if v == "base":
			base = g + [mean]
		var wins := 0
		var n := 0
		for c in 3:
			for b in med["%s%d" % [v, c + 1]].size():
				wins += int(med["%s%d" % [v, c + 1]][b] < med["base%d" % (c + 1)][b])
				n += 1
		var out := ""
		for l in all:
			out += " %.3f/%.3f/%.3f |" % [mid.call(l, 0.5), mid.call(l, 0.95), mid.call(l, 0.99)]
		print("PAIR %-6s gpu median ms %.4f (copies %.3f %.3f %.3f), saved %.4f ms = %.1f%%, faster in %d of %d blocks | p50/p95/p99 gpu, render cpu, frame:%s %d draws" % [
				v, mean, g[0], g[1], g[2], base[3] - mean, 100.0 * (base[3] - mean) / base[3], wins, n, out, draws[v + "1"]])
