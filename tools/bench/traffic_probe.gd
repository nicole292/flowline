extends Node
## Counts what single traffic cars cost, in a fixed scene. NOT part of the game:
## added as an autoload to a temporary copy only (traffic_check.sh).
## The menu's road, camera frozen, one car at a time in front of it. The numbers
## are the difference to the same picture without the car, visible picture and
## shadow pass apart. PARTS lists every mesh that is drawn or casts a shadow.
##   --tp-out=PREFIX   save a picture of every car, distance and light
##   --tp-cars=a,b  --tp-dist=8,20  --tp-yaw=0,50,180   only these (yaw: car turned, degrees)
##   --tp-fov=DEG      camera angle (default: the menu's)
##   --tp-env=day     only this light     --tp-full   full detail at every distance
##   --tp-time         also time 24 cars of each kind (use with --uncapped)

const CARS := ["tr_vanta", "tr_vortex", "tr_solstice", "t_bus", "vanta"]
const FAR := [8.0, 20.0, 45.0, 70.0, 130.0]
var a := {}
var game: Node


func _enter_tree() -> void:
	seed(1)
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


## [visible draws, visible triangles, shadow draws, shadow triangles]
func _info() -> Array:
	var v := get_viewport()
	return [v.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME),
			v.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME),
			v.get_render_info(Viewport.RENDER_INFO_TYPE_SHADOW, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME),
			v.get_render_info(Viewport.RENDER_INFO_TYPE_SHADOW, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME)]


func _car(id: String) -> CarVisual:
	var c := CarVisual.new()
	game.add_child(c)
	c.setup(id, Color(0.55, 0.12, 0.1), id.begins_with("t"))
	c.set_finish(0.3, 0.5)
	return c


func _run() -> void:
	while StartupLog.active:
		await get_tree().process_frame
	game.process_mode = Node.PROCESS_MODE_DISABLED
	game.menu.visible = false
	game.player_root.visible = false
	var cam: Camera3D = game.camera
	cam.h_offset = 0.0
	cam.global_position = Vector3(1.6, 2.2, 0)
	cam.look_at(Vector3(0, 0.6, -14))
	cam.fov = float(a.get("tp-fov", cam.fov))
	CarVisual.view_z = 0.0
	if a.has("tp-full"):
		get_viewport().mesh_lod_threshold = 0.0
	var far: Array = Array(str(a["tp-dist"]).split(",")).map(func(x): return float(x)) if a.has("tp-dist") else FAR
	var yaws: Array = Array(str(a.get("tp-yaw", "0")).split(",")).map(func(x): return float(x))
	for id: String in (str(a["tp-cars"]).split(",") if a.has("tp-cars") else CARS):
		var c := _car(id)
		var parts := []
		for g: GeometryInstance3D in c.find_children("*", "GeometryInstance3D", true, false):
			if g is MeshInstance3D and g.mesh and g.is_visible_in_tree():
				var tris := 0
				for i in g.mesh.get_surface_count():
					tris += (g.mesh.surface_get_array_index_len(i) if g.mesh is ArrayMesh else g.mesh.surface_get_arrays(i)[Mesh.ARRAY_INDEX].size()) / 3
				if tris > 500 or g.cast_shadow != 0:
					parts.append("%s(%s, %d surfaces, %d tris)" % [g.name, ["visible, no shadow", "visible+shadow", "visible+shadow 2-sided", "shadow only"][g.cast_shadow],
							g.mesh.get_surface_count(), tris])
		print("PARTS %s nodes=%d: %s" % [id, c.find_children("*", "", true, false).size(), "; ".join(parts)])
		for env: String in str(a.get("tp-env", "day,night")).split(","):
			game._set_env(env)
			c.set_headlights(env == "night")
			c.set_brake(env == "night")
			for shadows in ([true, false] if env == "day" and not a.has("tp-env") else [true]):
				game.world.sun.shadow_enabled = shadows
				for k in far.size() * yaws.size():
					var d: float = far[k % far.size()]
					var yaw: float = yaws[k / far.size()]
					c.position = Vector3(0, 0, -d)
					c.rotation.y = deg_to_rad(yaw)
					c.visible = false
					await _frames(3)
					var before := _info()
					c.visible = true
					await _frames(3)
					var now := _info()
					print("COST %s %s shadows=%s %dm%s visible: %d draws %d tris, shadow pass: %d draws %d tris" % [id, env, shadows, d, " yaw %d" % yaw if yaws.size() > 1 else "",
							now[0] - before[0], now[1] - before[1], now[2] - before[2], now[3] - before[3]])
					if a.has("tp-out"):
						get_viewport().get_texture().get_image().save_png("%s_%s_%s%s_%d%s.png" % [a["tp-out"], id, env, "" if shadows else "_noshadow", d, "_y%d" % yaw if yaws.size() > 1 else ""])
		c.free()
	game._set_env("day")
	game.world.sun.shadow_enabled = true
	if a.has("tp-time"):
		RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
		for id in ["tr_vanta", "tr_vortex"]:
			var row := []
			for i in 24:
				var c := _car(id)
				c.position = Vector3((i % 4) * 3.6 - 5.4, 0, -9.0 - 7.0 * (i / 4))
				row.append(c)
			await _frames(60)
			var gpu := []
			var full := []
			var last := Time.get_ticks_usec()
			for i in 900:
				await RenderingServer.frame_post_draw
				gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(get_viewport().get_viewport_rid()))
				full.append((Time.get_ticks_usec() - last) / 1000.0)
				last = Time.get_ticks_usec()
			gpu.sort()
			full.sort()
			print("TIME 24 x %s gpu ms: p50 %.3f p95 %.3f | frame ms: p50 %.3f p95 %.3f p99 %.3f | %s | static %.1f MB video %.1f MB" % [id, gpu[450], gpu[855],
					full[450], full[855], full[891], _info(), Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0,
					Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0])
			for c in row:
				c.free()
	get_tree().quit()
