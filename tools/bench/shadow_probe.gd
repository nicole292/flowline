extends Node
## What the sun shadows of the guardrail posts and lamp columns cost, and whether
## leaving out the far ones can be seen. NOT part of the game: added as an autoload
## to a temporary copy only (PROBE=shadow traffic_check.sh). The game is frozen; one running
## program switches between the variants, so nothing else can differ:
##   all    every post and column casts (as before B1)
##   near   only those from `reach` metres ahead of the car on back (B1)
##   none   none of them: the most that could be saved
## and two controls for the timing, to show that it can see shadow work at all:
##   x20    `all` twenty times over          off    no sun shadows
##   --sp-look         compare pictures: many places, lights and cameras
##   --sp-time         time the variants in short alternating blocks (use with --uncapped)
##   --sp-reach=M      how far ahead `near` goes (default: the game's own, else 180)
##   --sp-out=PREFIX   save the pictures with the largest difference

var a := {}
var game: Node
var world: Node3D
var casters: Array = []   # [colour node, near-only shadow node]
var extra: Array = []     # 19 more shadow-only copies of every batch (x20)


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


func _info() -> Array:
	var v := get_viewport()
	var out := []
	for type in [Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_TYPE_SHADOW]:
		for what in [Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME]:
			out.append(v.get_render_info(type, what))
	return out


## Pairs of colour and shadow batches: the game's own, or made here for older versions.
func _find_casters() -> void:
	for s: Array in world._snapped.duplicate():
		var n: MultiMeshInstance3D = s[0]
		if n.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY or n.has_meta("no_shadow"):
			continue
		if n.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
			var own: Array = world._snapped.filter(func(o): return o[0] != n and o[0].multimesh.mesh == n.multimesh.mesh)
			if not own.is_empty() and not a.has("sp-reach"):
				casters.append([n, own[0][0]])
			continue
		var reach := float(a.get("sp-reach", "180"))
		var keep := []
		for i in n.multimesh.instance_count:
			var t := n.multimesh.get_instance_transform(i)
			if t.origin.z >= -reach:
				keep.append(t)
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = n.multimesh.mesh
		mm.instance_count = keep.size()
		for i in keep.size():
			mm.set_instance_transform(i, keep[i])
		var c := MultiMeshInstance3D.new()
		c.multimesh = mm
		c.extra_cull_margin = n.extra_cull_margin
		c.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		world.add_child(c)
		world._snapped.append([c, s[1]])
		c.position = n.position
		casters.append([n, c])
	for c in casters:
		print("CASTER %d of %d instances, %d triangles each" % [c[1].multimesh.instance_count, c[0].multimesh.instance_count,
				c[0].multimesh.mesh.get_faces().size() / 3])


func _variant(v: String) -> void:
	for c in casters:
		c[0].cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if v in ["all", "x20", "off"] else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		c[1].visible = v == "near"
	if v == "x20" and extra.is_empty():
		for c in casters:
			for i in 19:
				var e := MultiMeshInstance3D.new()
				e.multimesh = c[0].multimesh
				e.extra_cull_margin = c[0].extra_cull_margin
				e.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
				world.add_child(e)
				e.position = c[0].position
				extra.append(e)
	for e in extra:
		e.visible = v == "x20"
	world.sun.shadow_enabled = v != "off"


## The frozen game moved to another place on the road, seen by one of its kinds of camera.
func _place(z: float, cam_kind: String) -> void:
	game._unbend()
	game.player_root.position.z = z
	world.update(z)
	var c: Camera3D = game.camera
	var p: Vector3 = game.player_root.position
	c.h_offset = 0.0
	if cam_kind == "chase":
		c.global_position = p + Vector3(0, 2.35, 6.4)
		c.look_at(p + Vector3(0, 0.85, -25))
		c.fov = 58.0
	elif cam_kind == "eye":   # the driver's eye position only: no cabin and no mirrors are drawn
		c.global_position = p + Vector3(-0.37, 1.12, 0.3)
		c.look_at(c.global_position + Vector3(0, -0.55, -30))
		c.fov = 78.0
	elif cam_kind == "mirror":
		c.global_position = p + Vector3(0, 1.3, 1.5)
		c.look_at(c.global_position + Vector3(0, -0.4, 30))
		c.fov = 26.0
	else:   # orbitN: menu, garage and crash views, N degrees round the car
		var ang := deg_to_rad(float(cam_kind.trim_prefix("orbit")))
		c.global_position = p + Vector3(sin(ang) * 9.0, 2.8, cos(ang) * 9.0)
		c.look_at(p + Vector3(0, 0.6, 0))
		c.fov = 55.0
	game._bend_scene()


func _run() -> void:
	while StartupLog.active:
		await get_tree().process_frame
	world = game.world
	if a.has("play"):   # freeze a real run with its traffic
		while game.state != game.State.PLAYING or game._run_time < float(a.get("sp-after", "8")):
			await get_tree().process_frame
	game.process_mode = Node.PROCESS_MODE_DISABLED
	game.menu.visible = false
	_find_casters()
	if a.has("sp-look"):
		await _look()
	if a.has("sp-time"):
		await _time()
	get_tree().quit()


func _picture() -> Image:
	await _frames(2)
	return get_viewport().get_texture().get_image()


func _look() -> void:
	var step := float(a.get("sp-step", "173"))
	var worst := {}
	for env: String in str(a.get("sp-env", "day,sunset,night")).split(","):
		game._set_env(env)
		for cam: String in str(a.get("sp-cam", "chase,eye,mirror,orbit0,orbit50,orbit110,orbit180,orbit250,orbit310")).split(","):
			var n := 0
			var other := 0
			var effect := 0
			var noise := 0
			var most := 0.0
			var tunnels := 0
			for i in int(a.get("sp-places", "24")):
				var z := -100.0 - i * step
				_place(z, cam)
				tunnels += int(world.tunnel_t > 0.0)
				_variant("all")
				if i == 0:
					await _frames(60)   # sky reflections settle after a change of light
				var full: Image = await _picture()
				var again: Image = await _picture()
				_variant("near")
				var near: Image = await _picture()
				_variant("none")
				var none: Image = await _picture()
				n += 1
				noise += int(full.get_data() != again.get_data())
				effect += int(full.get_data() != none.get_data())
				if full.get_data() != near.get_data():
					other += 1
					var m: float = full.compute_image_metrics(near, false)["max"]
					if m > most:
						most = m
						worst[env + cam] = [full, near]
			print("LOOK %s %s: %d places (%d in tunnels), near differs from all in %d (largest step %d of 255) | check: all twice differs in %d, none differs in %d" % [
					env, cam, n, tunnels, other, most, noise, effect])
	if a.has("sp-out"):
		for k in worst:
			worst[k][0].save_png("%s_%s_all.png" % [a["sp-out"], k])
			worst[k][1].save_png("%s_%s_near.png" % [a["sp-out"], k])


func _time() -> void:
	var rid := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(rid, true)
	var names := ["all", "near", "none", "x20", "off"]
	for env: String in str(a.get("sp-env", "day,night")).split(","):
		game._set_env(env)
		for cam: String in str(a.get("sp-cam", "chase,eye")).split(","):
			_place(game.player_root.position.z, cam)
			var gpu := {}
			var cpu := {}
			var frame := {}
			var info := {}
			var pairs := []   # GPU median of `all` minus `near`, block by block
			for v in names:
				gpu[v] = []
				cpu[v] = []
				frame[v] = []
			for block in int(a.get("sp-blocks", "24")):
				var med := {}
				for k in names.size():
					var v: String = names[(k + block) % names.size()]
					_variant(v)
					await _frames(12)   # GPU times arrive a few frames late
					var mine := []
					var last := Time.get_ticks_usec()
					for i in 60:
						await RenderingServer.frame_post_draw
						var now := Time.get_ticks_usec()
						mine.append(RenderingServer.viewport_get_measured_render_time_gpu(rid))
						cpu[v].append(RenderingServer.viewport_get_measured_render_time_cpu(rid))
						frame[v].append((now - last) / 1000.0)
						last = now
					info[v] = _info()
					gpu[v].append_array(mine)
					mine.sort()
					med[v] = mine[30]
				pairs.append(med["all"] - med["near"])
			pairs.sort()
			for v in names:
				var out := ""
				for l in [gpu[v], cpu[v], frame[v]]:
					l.sort()
					out += " %.3f/%.3f/%.3f |" % [l[l.size() / 2], l[l.size() * 95 / 100], l[l.size() * 99 / 100]]
				print("TIME %s %s %-4s p50/p95/p99 ms: gpu, render cpu, frame:%s visible %d draws %d tris, shadow %d draws %d tris" % ([env, cam, v, out] + info[v]))
			print("PAIR %s %s all-near gpu: median %.4f ms, quartiles %.4f..%.4f, near faster in %d of %d blocks" % [env, cam, pairs[pairs.size() / 2],
					pairs[pairs.size() / 4], pairs[pairs.size() * 3 / 4], pairs.filter(func(x): return x > 0.0).size(), pairs.size()])
