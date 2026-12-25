extends Node
## Measuring probe for the separate "FLOWLINE Bench" test app. It is NOT part of
## the game: tools/bench/build_bench.sh adds it as an autoload to a temporary copy.
## tools/bench/phone_bench.py starts the app with --bp-* arguments and reads the
## BENCHWIN / BENCHJSON lines from the device log.
##   --bp-name=ID --bp-secs=S --bp-warm=S   what to measure, for how long, after how long
##   --bp-cap=30|60    the game's own Battery setting    --bp-dense   full traffic at once
##   --bp-loop=S       restart the run every S seconds (drives the same tunnel again)
##   --bp-swap=S       garage: next car every S seconds

const SKIP_AFTER_RESTART := 1.5
var a := {}
var game: Node
var on := false
var done := false
var ready_us := 0
var skip_until := 0
var last_us := 0
var frame_us := 0
var pre_us := 0
var loop_t := 0
var swap_t := 0
var win_t := 0
var last_state := -1
var crashes := 0
var frames := 0
var ft := PackedFloat32Array()
var ft_tunnel := PackedFloat32Array()
var logic := PackedFloat32Array()
var rcpu := PackedFloat32Array()
var rgpu := PackedFloat32Array()
var win := PackedFloat32Array()
var hitches: Array[String] = []
var hitch_n := 0
var draws := 0.0
var prims := 0.0
var speed := 0.0
var cars := 0.0
var samples := 0


func _enter_tree() -> void:
	for s in _launch_args():
		var kv := s.trim_prefix("--").split("=", true, 1)
		a[kv[0]] = kv[1] if kv.size() > 1 else "1"
	if not a.has("bp-name"):
		return
	# Every run starts from the same fresh save (this app's own, never the real game's).
	for f in ["user://save.json", "user://save.json.tmp", "user://driving.marker"]:
		if FileAccess.file_exists(f):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(f))
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().node_added.connect(_on_node)


## PC: after "--". Phone: the "bench" text sent with the launch (release builds of
## the engine ignore command lines sent through adb).
func _launch_args() -> PackedStringArray:
	if OS.get_name() == "Android" and Engine.has_singleton("AndroidRuntime"):
		var intent = Engine.get_singleton("AndroidRuntime").getActivity().getIntent()
		if intent and intent.hasExtra("bench"):
			return str(intent.getStringExtra("bench")).split(" ", false)
	return OS.get_cmdline_user_args()


func _on_node(n: Node) -> void:
	if game or n.get_parent() != get_tree().root or not "sim" in n:
		return
	game = n
	game._args = a.duplicate()   # what the game's own --options would have been
	game.save.settings["fps_cap"] = str(a.get("bp-cap", "30"))
	if a.has("bp-dense"):
		game.sim.density_start = game.sim.density_max
	game.ready.connect(_begin, CONNECT_ONE_SHOT)


func _begin() -> void:
	ready_us = Time.get_ticks_usec()
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	get_tree().process_frame.connect(func(): frame_us = Time.get_ticks_usec())
	RenderingServer.frame_pre_draw.connect(func(): pre_us = Time.get_ticks_usec())
	RenderingServer.frame_post_draw.connect(_frame)
	on = true


func _frame() -> void:
	var now := Time.get_ticks_usec()
	var ms := (now - last_us) / 1000.0
	last_us = now
	if done or not on:
		return
	if StartupLog.active:   # still building shaders: the clock starts when the game is ready
		ready_us = now
		return
	var t := (now - ready_us) / 1e6 - float(a.get("bp-warm", "8"))
	var st: int = game.state
	if st != last_state:
		if st == 3:   # State.CRASHING
			crashes += 1
		if last_state >= 0:
			skip_until = now + int(SKIP_AFTER_RESTART * 1e6)
		last_state = st
	if t < 0.0:
		win_t = now; loop_t = now; swap_t = now
		return
	if t >= float(a.get("bp-secs", "30")):
		_finish()
		return
	var menu: bool = a.has("menu")
	if a.has("bp-loop") and now - loop_t > float(a["bp-loop"]) * 1e6 and st == 1:
		loop_t = now
		skip_until = now + int(SKIP_AFTER_RESTART * 1e6)
		game.restart()
		return
	if a.has("bp-swap") and now - swap_t > float(a["bp-swap"]) * 1e6:
		swap_t = now
		game.menu._browse(1)
	if now < skip_until or (st != 1 and not menu):   # only real driving (or the menu) counts
		return
	ft.append(ms)
	win.append(ms)
	logic.append((pre_us - frame_us) / 1000.0)
	var vp := get_viewport().get_viewport_rid()
	rcpu.append(RenderingServer.viewport_get_measured_render_time_cpu(vp) + RenderingServer.get_frame_setup_time_cpu())
	rgpu.append(RenderingServer.viewport_get_measured_render_time_gpu(vp))
	if game.world.tunnel_t > 0.5 and not menu:
		ft_tunnel.append(ms)
	if ms > 50.0:
		hitch_n += 1
		if hitches.size() < 12:
			hitches.append("%.1fs:%dms" % [t, int(ms)])
	frames += 1
	if frames % 30 == 0:
		samples += 1
		draws += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
		prims += Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
		speed += game.model.speed * 3.6
		cars += game.sim.agents.size()
	if now - win_t >= 10_000_000 and win.size() > 0:
		win_t = now
		var w := _stats(win)
		print("BENCHWIN %d fps=%.1f p95=%.1f p99=%.1f scale=%.2f shadows=%s" % [int(t), w["fps"], w["p95"], w["p99"],
				get_viewport().scaling_3d_scale, "off" if game._shadows_cut else "on"])
		win = PackedFloat32Array()


func _stats(src: PackedFloat32Array) -> Dictionary:
	if src.is_empty():
		return {}
	var s := src.duplicate()
	s.sort()
	var sum := 0.0
	for v in s:
		sum += v
	var n := s.size()
	return {"n": n, "avg": snappedf(sum / n, 0.01), "fps": snappedf(1000.0 * n / maxf(sum, 0.001), 0.1),
			"p50": snappedf(s[n / 2], 0.01), "p95": snappedf(s[int(n * 0.95)], 0.01),
			"p99": snappedf(s[int(n * 0.99)], 0.01), "max": snappedf(s[-1], 0.01)}


func _finish() -> void:
	done = true
	var k := maxi(samples, 1)
	var mb := 1048576.0
	var target := 1000.0 / float(a.get("bp-cap", "30")) if not a.has("menu") else 1000.0 / 30.0
	var late := 0
	for v in ft:
		if v > target * 1.5:
			late += 1
	var out := {
		"name": a["bp-name"], "car": a.get("car", "?"), "build": ProjectSettings.get_setting("application/config/version"),
		"cap": a.get("bp-cap", "30"), "uncapped": a.has("uncapped"),
		"frame": _stats(ft), "tunnel": _stats(ft_tunnel), "logic_cpu": _stats(logic), "render_cpu": _stats(rcpu),
		"gpu": _stats(rgpu), "late_pct": snappedf(100.0 * late / maxi(ft.size(), 1), 0.01),
		"hitches": hitch_n, "hitch_list": hitches, "crashes": crashes,
		"draws": int(draws / k), "prims": int(prims / k), "speed_kmh": int(speed / k), "traffic": snappedf(cars / k, 0.1),
		"mem_static_mb": snappedf(Performance.get_monitor(Performance.MEMORY_STATIC) / mb, 0.1),
		"mem_tex_mb": snappedf(Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / mb, 0.1),
		"mem_video_mb": snappedf(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / mb, 0.1),
		"scale_end": snappedf(get_viewport().scaling_3d_scale, 0.01), "shadows_cut": game._shadows_cut,
		"renderer": RenderingServer.get_current_rendering_method(), "gpu_name": RenderingServer.get_video_adapter_name(),
		"window": "%dx%d" % [get_window().size.x, get_window().size.y], "hz": DisplayServer.screen_get_refresh_rate(),
	}
	var guard := get_node_or_null("/root/ViewGuard")
	if guard:   # the view that was really on screen (view_guard.gd)
		out["view"] = guard.seen.get_slice(" ", 0)
		out["view_detail"] = guard.seen
	print("BENCHJSON " + JSON.stringify(out))
	await get_tree().create_timer(0.5, true).timeout
	get_tree().quit()
