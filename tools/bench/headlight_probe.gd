extends Node
## What the player's headlight sources cost while they are dark (daylight, zero
## brightness). NOT part of the game: added as an autoload to a temporary copy only
## (PROBE=headlight traffic_check.sh). A real scene is frozen and one running program
## switches between the variants in short blocks:
##   dark   sources on at zero brightness      off    sources hidden
##   x3     control: two more dark sets, to show that the timing can see such lights
## Scenes: --play --autopilot [--view=cockpit], or the menu, or --screen=garage
##   --hp-fade      instead compare pictures at a tunnel, at every step of the fade: the
##                  game's own state against all sources forced on (needs --play)
##   --hp-after=S   freeze after S seconds (default 8)     --hp-blocks=N

const NAMES := ["dark", "off", "x3"]
var a := {}
var game: Node
var lights: Array = []
var extra: Array = []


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


func _variant(v: String) -> void:
	for l in lights:
		l.visible = v != "off"
	for l in extra:
		l.visible = v == "x3"


func _run() -> void:
	while StartupLog.active:
		await get_tree().process_frame
	if a.has("play"):
		while game.state != game.State.PLAYING or game._run_time < float(a.get("hp-after", "8")):
			await get_tree().process_frame
	else:
		await get_tree().create_timer(3.0).timeout
	game.process_mode = Node.PROCESS_MODE_DISABLED
	lights = game.player_view._lights
	if a.has("hp-fade"):
		await _fade()
		get_tree().quit()
		return
	print("LIGHTS %d sources, energy %s, visible %s; tunnel %.2f, night %s, sun shadows %s" % [lights.size(), lights.map(func(l): return l.light_energy),
			lights.map(func(l): return l.is_visible_in_tree()), game.world.tunnel_t, game.world.is_night, game.world.sun.shadow_enabled])
	for l: SpotLight3D in lights:
		for i in 2:
			var e: SpotLight3D = l.duplicate()
			l.get_parent().add_child(e)
			e.light_energy = l.light_energy
			extra.append(e)
	var shots := {}
	for v in ["dark", "off", "again"]:
		_variant("dark" if v == "again" else v)
		await _frames(6)
		shots[v] = get_viewport().get_texture().get_image()
	print("LOOK off against dark: largest step %d of 255; dark against dark: %d" % [
			shots["dark"].compute_image_metrics(shots["off"], false)["max"], shots["dark"].compute_image_metrics(shots["again"], false)["max"]])
	var vp := get_viewport()
	var rid := vp.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(rid, true)
	var t := {}
	for v in NAMES:
		t[v] = [[], [], []]
	var info := {}
	var pairs := []
	for block in int(a.get("hp-blocks", "20")):
		var med := {}
		for k in NAMES.size():
			var v: String = NAMES[(k + block) % NAMES.size()]
			_variant(v)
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
			info[v] = vp.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME)
			mine.sort()
			med[v] = mine[30]
		pairs.append(med["dark"] - med["off"])
	for v in NAMES:
		var out := ""
		for l in t[v]:
			l.sort()
			out += " %.3f/%.3f/%.3f |" % [l[l.size() / 2], l[l.size() * 95 / 100], l[l.size() * 99 / 100]]
		print("TIME %-4s p50/p95/p99 ms: gpu, render cpu, frame:%s %d draws" % [v, out, info[v]])
	pairs.sort()
	print("PAIR dark-off gpu: median %.4f ms, quartiles %.4f..%.4f, off faster in %d of %d blocks | video %.1f MB" % [pairs[pairs.size() / 2], pairs[pairs.size() / 4],
			pairs[pairs.size() * 3 / 4], pairs.filter(func(x): return x > 0.0).size(), pairs.size(), Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0])
	get_tree().quit()


func _fade() -> void:
	var view: CarVisual = game.player_view
	var tn: Array = game.world.curve.tunnels_between(game.world.u_of(game.player_z), game.world.u_of(game.player_z) + 5000.0)[0]
	for u: float in [tn[0] - 90.0, tn[0] - 20.0, tn[0] + 10.0, tn[0] + 60.0, tn[1] - 20.0, tn[1] + 10.0, tn[1] + 60.0]:
		var z: float = -u - game.world.shifted_total
		game._unbend()
		game.player_root.position.z = z
		game.world.update(z)
		game.camera.global_position = game.player_root.position + Vector3(0, 2.35, 6.4)
		game.camera.look_at(game.player_root.position + Vector3(0, 0.85, -25))
		game._bend_scene()
		var out := ""
		for step in [[false, 0.0], [true, 0.0], [true, 0.05], [true, 0.5], [true, 1.0], [false, 0.5], [false, 0.05], [false, 0.0]]:
			view._head_target = 1.0 if step[0] else 0.0
			view._head_k = step[1]
			view._apply_headlights()
			var shown := lights.filter(func(l): return l.visible).size()
			await _frames(4)
			var own := get_viewport().get_texture().get_image()
			for l in lights:
				l.visible = true
			await _frames(4)
			var forced := get_viewport().get_texture().get_image()
			out += "  %s %.2f: %d on, step %d" % ["to on" if step[0] else "to off", step[1], shown, own.compute_image_metrics(forced, false)["max"]]
		print("FADE %4d m (tunnel %.2f)%s" % [int(u - tn[0]), game.world.tunnel_t, out])
