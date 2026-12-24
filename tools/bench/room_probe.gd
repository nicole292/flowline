extends Node
## What the rooms behind the building windows cost (shaders/building.gdshader).
## NOT part of the game: added as an autoload to a temporary copy only
## (PROBE=room traffic_check.sh). The game is frozen; one running program switches
## between versions of the shader, so nothing else can differ:
##   old     two rooms worked out for every pixel of a facade (before B3)
##   new     each room only where its glass is (B3)
##   none    no rooms at all: the most that could be saved; looks different
##   x9      control: eight more rooms per pixel, to show that the timing can see rooms
## Identical copies of a shader can differ in speed for as long as the program runs,
## so the timing uses three copies of each version, in mixed order (PAIR lines).
## Always add --no-autopause (a window without focus would pause the game).
## Scene: --play --autopilot --district=city|country [--view=cockpit], or --screen=garage
##   --rp-look       compare pictures: many places, lights and cameras
##   --rp-after=S    freeze after S seconds (default 8)     --rp-blocks=N
##   --rp-side       time a view straight at the facades    --rp-env=night   time in this light
##   --rp-out=PREFIX save the game's own pictures (with --rp-look; without --play they
##                   can be compared between two versions of the game)

const ROOM_OLD := """	float depth;
	vec3 inside = room(wp, rr, rnd, depth);
	// blinds: down to a random height in some windows
	float blind = step(0.55, hash(cell * 1.3 + seed)) * hash(cell * 2.1 + seed) * 0.85;
	float blind_on = step(1.0 - blind, wp.y);
	inside = mix(inside, vec3(0.75, 0.72, 0.66) * (0.9 + 0.1 * step(0.5, fract(wp.y * 30.0))), blind_on);
"""
const LOBBY_OLD := """	float ld;
	vec3 lobby_in = room(lf, lr, hash(vec2(floor(across / 4.0), seed)), ld) * 1.1;
	float lobby_glass = lobby * step(0.06, lf.x) * step(lf.x, 0.94) * step(0.04, lf.y) * step(lf.y, 0.82);
"""
const ROOM_NEW := """	// Rooms are only worked out where their glass is (> 0: the windows fade out
	// under the parapet); everywhere else they would be multiplied by zero.
	vec3 inside = vec3(0.0);
	float blind_on = 0.0;
	if (in_win > 0.0) {
		float depth;
		inside = room(wp, rr, rnd, depth);
		// blinds: down to a random height in some windows
		float blind = step(0.55, hash(cell * 1.3 + seed)) * hash(cell * 2.1 + seed) * 0.85;
		blind_on = step(1.0 - blind, wp.y);
		inside = mix(inside, vec3(0.75, 0.72, 0.66) * (0.9 + 0.1 * step(0.5, fract(wp.y * 30.0))), blind_on);
	}
"""
const LOBBY_NEW := """	float lobby_glass = lobby * step(0.06, lf.x) * step(lf.x, 0.94) * step(0.04, lf.y) * step(lf.y, 0.82);
	vec3 lobby_in = vec3(0.0);
	if (lobby_glass > 0.0) {
		float ld;
		lobby_in = room(lf, lr, hash(vec2(floor(across / 4.0), seed)), ld) * 1.1;
	}
"""
var a := {}
var game: Node
var codes := {}
var shaders := {}
var own: Shader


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


func _make_versions() -> void:
	var now: String = game.world._bld_mat.shader.code.replace("\r\n", "\n")
	var old := now.replace(ROOM_NEW, ROOM_OLD).replace(LOBBY_NEW, LOBBY_OLD)   # works before and after B3
	assert(old.count(ROOM_OLD) == 1 and old.count(LOBBY_OLD) == 1)
	codes["old"] = old
	codes["same"] = old
	codes["new"] = old.replace(ROOM_OLD, ROOM_NEW).replace(LOBBY_OLD, LOBBY_NEW)
	codes["none"] = old.replace(ROOM_OLD, "	vec3 inside = vec3(0.0);\n	float blind_on = 0.0;\n") \
			.replace(LOBBY_OLD, LOBBY_NEW.get_slice("\n", 0) + "\n	vec3 lobby_in = vec3(0.0);\n")
	codes["x9"] = old.replace(ROOM_OLD, ROOM_OLD + """	for (int i = 0; i < 8; i++) {
		float d2;
		inside += room(fract(wp + float(i) * 0.13), rr, fract(rnd + float(i) * 0.1), d2) * 0.00001;
	}
""")
	var order := codes.keys()
	if not a.has("rp-look"):
		codes.erase("same")
		order = ["new", "old", "none", "x9", "old", "new", "x9", "none", "x9", "none", "new", "old"]
	for i in order.size():
		var name: String = order[i] if a.has("rp-look") else "%s%d" % [order[i], order.slice(0, i).count(order[i]) + 1]
		shaders[name] = Shader.new()
		shaders[name].code = codes[order[i]] + "\n// %d\n" % i


func _use(v: String) -> void:
	game.world._bld_mat.shader = shaders[v]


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
	else:   # degrees to the right of the road; +-90 is square to the facades
		var ang := deg_to_rad(float(cam))
		c.look_at(c.global_position + Vector3(sin(ang), 0.12, -cos(ang)) * 20.0)
	game._bend_scene()


func _run() -> void:
	while StartupLog.active:
		await get_tree().process_frame
	if a.has("play"):
		while game.state != game.State.PLAYING or game._run_time < float(a.get("rp-after", "8")):
			await get_tree().process_frame
	else:
		await get_tree().create_timer(3.0).timeout
	game.process_mode = Node.PROCESS_MODE_DISABLED
	own = game.world._bld_mat.shader
	_make_versions()
	for v in shaders:
		_use(v)
		await _frames(6)
	if a.has("rp-look"):
		await _look()
	else:
		await _time()
	get_tree().quit()


func _shot(v: String) -> Image:
	_use(v)
	await _frames(3)
	return get_viewport().get_texture().get_image()


func _look() -> void:
	var start: float = game.player_root.position.z
	for env in ["day", "sunset", "night"]:
		game._set_env(env)
		for cam in ["chase", "35", "-35", "90", "-90"]:
			_place(start, cam)
			await _frames(60)   # sky reflections settle after a change of light
			var most := {}
			var many := {}
			for i in int(a.get("rp-places", "10")):
				_place(start - i * 61.0, cam)
				# The reference is a copy too: exchanging the game's own shader changes the
				# drawing order, and a billboard level with its board then shows stripes.
				if a.has("rp-out"):
					game.world._bld_mat.shader = own
					await _frames(3)
					get_viewport().get_texture().get_image().save_png("%s_%s_%s_%d_game.png" % [a["rp-out"], env, cam, i])
				var old: Image = await _shot("old")
				var data := old.get_data()
				for v in ["again", "x9", "new", "none"]:
					var img: Image = await _shot("same" if v == "again" else v)
					most[v] = maxf(most.get(v, 0.0), old.compute_image_metrics(img, false)["max"])
					var other := img.get_data()
					var n := 0
					if other != data:
						var step := 4 if img.get_format() == Image.FORMAT_RGBA8 else 3
						for k in range(0, data.size(), step * 7):   # every 7th pixel is enough to count
							n += int(absi(data[k] - other[k]) > 3 or absi(data[k + 1] - other[k + 1]) > 3 or absi(data[k + 2] - other[k + 2]) > 3)
						n = n * 700 * step / data.size()
					many[v] = maxi(many.get(v, 0), n)
			print("LOOK %s %s: largest step of 255 against old %s | most picture changed by over 3 steps, percent: %s" % [env, cam, most, many])


func _time() -> void:
	if a.has("rp-env"):
		game._set_env(a["rp-env"])
	if a.has("rp-side"):
		_place(game.player_root.position.z, str(a["rp-side"]) if a["rp-side"] != "1" else "50")
	await _frames(30)
	var vp := get_viewport()
	var rid := vp.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(rid, true)
	var names := shaders.keys()
	var t := {}
	var meds := {}
	for v in names:
		t[v] = [[], [], []]
		meds[v] = []
	var draws := {}
	for block in int(a.get("rp-blocks", "16")):
		for k in names.size():
			var v: String = names[(k + block) % names.size()]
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
			meds[v].append(mine[30])
	for v in names:
		var out := ""
		for l in t[v]:
			l.sort()
			out += " %.3f/%.3f/%.3f |" % [l[l.size() / 2], l[l.size() * 95 / 100], l[l.size() * 99 / 100]]
		var diff := []
		for i in meds[v].size():
			diff.append(meds["old1"][i] - meds[v][i])
		var faster := diff.filter(func(x): return x > 0.0).size()
		diff.sort()
		print("TIME %-4s p50/p95/p99 ms: gpu, render cpu, frame:%s %d draws | saved gpu %.4f ms (%.4f..%.4f), faster in %d of %d blocks" % [v, out, draws[v],
				diff[diff.size() / 2], diff[diff.size() / 4], diff[diff.size() * 3 / 4], faster, diff.size()])
	for v in ["old", "new", "none", "x9"]:
		var g := []
		for i in 3:
			g.append(t["%s%d" % [v, i + 1]][0][t["%s%d" % [v, i + 1]][0].size() / 2])
		g.sort()
		print("PAIR %-4s three copies, gpu median ms: %.3f %.3f %.3f, mean %.4f" % [v, g[0], g[1], g[2], (g[0] + g[1] + g[2]) / 3.0])
	print("LIGHTS video %.1f MB" % (Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0))
