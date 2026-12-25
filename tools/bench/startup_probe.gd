extends Node
## Measuring probe for start-up and shadow switching. NOT part of the game: it is
## added as an autoload to a temporary copy only (see startup_check.sh).
## It prints one PROBE line for every long frame and for every frame in which the
## engine built new shader versions (OpenGL: read from the engine's own shader
## cache, which is rewritten each time a version is built).
##   --sp-toggle=8,12,16   switch the sun shadows at these seconds after loading ended
##   --sp-night=S          night at S seconds     --sp-quit=S   leave after S seconds
##   --sp-cap=30|60        Battery setting        --sp-again=S  menu and a new run at S seconds
##   --sp-view=cockpit@6,near@12   the camera button, until this view, at these seconds
##   --sp-car=vortex@10    menu, another vehicle and a new run at 10 seconds
##   --sp-keys             name every late shader version (OpenGL)
##   --sp-interrupt        leave and return to the app in every frame of loading
##   --sp-early            start a run in the middle of the shader warm-up
##   --sp-shot=PREFIX      save a picture 2 s after loading (menu clock fixed, for comparisons)

const LONG_MS := 40.0
var a := {}
var game: Node
var last := 0
var n := 0
var ready_ms := 0
var visible_ms := 0
var longest_loading := 0.0
var longest_after := 0.0
var built_loading := 0
var built_after := 0
var sizes := {}
var events: Array = []
var peak := 0.0
var heads := -1
var after: Array[float] = []   ## every frame after the first one of the run (ms)
var ready_ms_frame := 0.0      ## that first frame: the run and its view appear at once
var fresh_keys: Array[String] = []
var pipes := 0
var pipes_after := 0


func _enter_tree() -> void:
	for s in OS.get_cmdline_user_args():
		var kv := s.trim_prefix("--").split("=", true, 1)
		a[kv[0]] = kv[1] if kv.size() > 1 else "1"
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = -1000
	get_tree().node_added.connect(_on_node)
	for t in str(a.get("sp-toggle", "")).split(",", false):
		events.append([float(t), "toggle"])
	for k in ["night", "again", "quit"]:
		if a.has("sp-" + k):
			events.append([float(a["sp-" + k]), k])
	for k in ["view", "car"]:
		for t in str(a.get("sp-" + k, "")).split(",", false):
			events.append([float(t.get_slice("@", 1)), k + " " + t.get_slice("@", 0)])
	events.sort_custom(func(x, y): return x[0] < y[0])
	_built()
	last = Time.get_ticks_usec()
	RenderingServer.frame_post_draw.connect(_frame)


func _on_node(node: Node) -> void:
	if game == null and node.get_parent() == get_tree().root and "sim" in node:
		game = node
		if a.has("sp-cap"):
			game.save.settings["fps_cap"] = a["sp-cap"]


## How many shader versions were built since the last call (0 without a cache).
func _built() -> Array:
	var out := 0
	fresh_keys.clear()
	var names := {}
	if RenderingServer.get_current_rendering_method() != "gl_compatibility":
		return [0, {}]   # another cache format, and slow to read
	var root := "user://shader_cache"
	for d in DirAccess.get_directories_at(root):
		for f in _files(root + "/" + d):
			var h := FileAccess.open(f, FileAccess.READ)
			if h == null:
				continue
			var size := h.get_length()
			if size == sizes.get(f, [0, 0])[0]:
				continue
			var keys := _versions(h)
			var c := keys.size()
			var more: int = c - int(sizes.get(f, [0, 0])[1])
			if a.has("sp-keys") and ready_ms > 0:
				for k in keys:
					if not sizes.get(f, [0, 0, []])[2].has(k):
						fresh_keys.append("%s %s" % [f.get_file().left(6), k])
			sizes[f] = [size, c, keys]
			out += more
			names[d] = names.get(d, 0) + more
	return [out, names]


func _files(dir: String) -> Array[String]:
	var r: Array[String] = []
	for f in DirAccess.get_files_at(dir):
		r.append(dir + "/" + f)
	for d in DirAccess.get_directories_at(dir):
		r.append_array(_files(dir + "/" + d))
	return r


## Engine cache file: "GLSC", format, variant count, then per variant the number
## of versions, each: key (8 bytes), size, format, data. The key is the set of
## switches of the version, in the order of the engine's scene.glsl.
const SWITCHES := ["no_lightmap", "no_sun", "no_omni", "no_spot", "no_area", "no_probe", "no_fog", "depth_fog", "scatter",
		"radiance", "lightmap", "sh", "capture", "multiview", "shadow_pass", "shadow_linear", "pcf5", "pcf13", "pssm2", "pssm4",
		"blend", "base", "additive", "tonemap", "add_omni", "add_spot", "material", "probe2", "bicubic", "motion"]


func _versions(h: FileAccess) -> Array:
	var out := []
	if h.get_buffer(4).get_string_from_ascii() != "GLSC":
		return out
	h.get_32()
	for v in h.get_32():
		for s in h.get_32():
			var key := h.get_64()
			var size := h.get_32()
			h.get_32()
			h.seek(h.get_position() + size)
			var name := "variant%d" % v
			for b in SWITCHES.size():
				if key & (1 << b):
					name += "+" + SWITCHES[b]
			out.append(name)
			if h.get_position() >= h.get_length():
				return out
	return out


## Pipelines the renderer has made so far (Vulkan / Metal).
func _pipelines() -> int:
	var c := 0
	for m in [Performance.PIPELINE_COMPILATIONS_CANVAS, Performance.PIPELINE_COMPILATIONS_MESH, Performance.PIPELINE_COMPILATIONS_SURFACE,
			Performance.PIPELINE_COMPILATIONS_DRAW, Performance.PIPELINE_COMPILATIONS_SPECIALIZATION]:
		c += int(Performance.get_monitor(m))
	return c


func _frame() -> void:
	var now := Time.get_ticks_usec()
	var ms := (now - last) / 1000.0
	n += 1
	var loading := StartupLog.active
	var b := _built()
	var made := _pipelines() - pipes
	pipes += made
	if visible_ms == 0:
		visible_ms = now / 1000
	if loading:
		longest_loading = maxf(longest_loading, ms)
		built_loading += b[0]
	else:
		if ready_ms == 0:
			ready_ms = now / 1000
			ready_ms_frame = ms
			print("PROBE ready at %d ms, first frame of the run %.0f ms, built %d%s" % [ready_ms, ms, b[0], ", pipelines %d" % made if made else ""])
			longest_loading = maxf(longest_loading, ms)
			built_loading += b[0]
		else:
			longest_after = maxf(longest_after, ms)
			built_after += b[0]
			pipes_after += made
			after.append(ms)
	if loading and game and a.has("sp-interrupt"):
		for what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED,
				NOTIFICATION_APPLICATION_RESUMED, NOTIFICATION_APPLICATION_FOCUS_IN, NOTIFICATION_WM_GO_BACK_REQUEST]:
			game.notification(what)
	if a.has("sp-early") and loading and game and game.get("_warm") and game._warm.done > 20:
		a.erase("sp-early")
		game.start_run("endless", "day")
		print("PROBE run started during the warm-up")
	if ready_ms > 0 and a.has("sp-shot") and now / 1000 - ready_ms > 2000:
		_shot(a["sp-shot"])
		a.erase("sp-shot")
	if ready_ms > 0 and is_instance_valid(game):
		var on: int = game.player_view._lights.filter(func(l): return l.visible).size()
		if on != heads:
			heads = on
			print("PROBE %d headlight sources on at %d ms (tunnel %.2f), this frame %.1f ms" % [on, now / 1000, game.world.tunnel_t, ms])
	if ms > LONG_MS or b[0] > 0:
		print("PROBE frame %d at %d ms: %.1f ms, built %d %s%s%s" % [n, now / 1000, ms, b[0], b[1], ", pipelines %d" % made if made else "", " (loading)" if loading else ""])
		for k in fresh_keys:
			print("PROBE   key " + k)
	peak = maxf(peak, Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0)
	if ready_ms > 0 and not events.is_empty() and now / 1000 - ready_ms > float(events[0][0]) * 1000.0:
		_do(events.pop_front()[1])
	last = Time.get_ticks_usec()   # the probe's own file reading does not count


func _shot(prefix: String) -> void:
	if game.state == 0:   # menu: the same camera position every time
		game._menu_t = 3.0
		game.camera.global_position = Vector3.ZERO
		game._menu_t = 0.0
		game._menu_camera(0.0)
		game._menu_camera(0.0)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(prefix + ".png")


func _do(what: String) -> void:
	var guard := get_node_or_null("/root/ViewGuard")
	if what.begins_with("view "):
		var view := what.get_slice(" ", 1)
		for i in 3:
			if game.save.settings.get("camera", "near") != view or game._args.has("cam"):
				game._cycle_camera()
		if guard:
			guard.expect(view)
		print("PROBE camera button: %s" % view)
	if what.begins_with("car "):
		var id := what.get_slice(" ", 1)
		game._quit_to_menu()
		if not game.save.owned_cars.has(id):
			game.save.owned_cars.append(id)
		game.save.selected_car = id
		game.start_run("endless", a.get("env", "day"))
		print("PROBE vehicle %s and new run" % id)
	match what:
		"toggle":
			game._shadows_cut = not game._shadows_cut
			game._apply_quality()
			print("PROBE sun shadows %s" % ("off" if game._shadows_cut else "on"))
		"night":
			game._set_env("night")
			game.player_view.set_headlights(true)
			game._lights_on = true
			print("PROBE night")
		"again":
			game._quit_to_menu()
			game.start_run("endless", a.get("env", "day"))
			print("PROBE menu and new run")
		"quit":
			after.sort()
			var at := func(q: float) -> float: return after[int((after.size() - 1) * q)] if after.size() else 0.0
			print("PROBE AFTER run_start_ms=%.0f frames=%d p50=%.1f p95=%.1f p99=%.1f over33=%d over50=%d over100=%d sum_over33_ms=%.0f pipelines=%d" % [ready_ms_frame, after.size(),
					at.call(0.5), at.call(0.95), at.call(0.99), after.filter(func(x): return x > 33.4).size(), after.filter(func(x): return x > 50.0).size(),
					after.filter(func(x): return x > 100.0).size(), after.filter(func(x): return x > 33.4).reduce(func(x, y): return x + y, 0.0), pipes_after])
			print("PROBE RESULT first_frame_ms=%d ready_ms=%d longest_loading_ms=%.0f built_loading=%d longest_after_ms=%.0f built_after=%d static_mb=%.0f peak_static_mb=%.0f video_mb=%.0f nodes=%d" % [
					visible_ms, ready_ms, longest_loading, built_loading, longest_after, built_after,
					Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0, peak,
					Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0,
					int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))])
			if game._built if "_built" in game else false:
				var hidden := 0
				for g in game.find_children("*", "GeometryInstance3D", true, false):
					hidden += int((g as GeometryInstance3D).layers == 0)
				print("PROBE state=%d warming=%s hidden_objects=%d 3d_off=%s cash=%d car=%s" % [game.state, game._warming,
						hidden, get_viewport().disable_3d, game.save.cash, game.save.selected_car])
			get_tree().quit()
