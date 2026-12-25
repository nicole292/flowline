extends RefCounted
## The benchmark guard (tools/bench/view_guard.gd) must stop a run that would not
## measure what it says: unknown options, unknown views, another view on screen.

const Guard := preload("res://tools/bench/view_guard.gd")
var t


func _files(dir: String) -> Array[String]:
	var out: Array[String] = []
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(".gd"):
			out.append(dir + "/" + f)
	for d in DirAccess.get_directories_at(dir):
		out.append_array(_files(dir + "/" + d))
	return out


func _found(text: String, patterns: Array) -> Dictionary:
	var out := {}
	for p in patterns:
		for m in RegEx.create_from_string(p).search_all(text):
			out[m.get_string(1)] = true
	return out


func test_every_game_option_is_known() -> void:
	var text := ""
	for f in _files("res://scripts"):
		text += FileAccess.get_file_as_string(f)
	var known := Guard.GAME_OPTIONS.split(" ")
	var used := _found(text, ['\\b_args\\.(?:has|get|erase)\\("([a-z][\\w-]*)"', '\\b_args\\["([a-z][\\w-]*)"\\]', 'has\\("--([\\w-]+)"\\)'])
	t.check(used.size() > 50, "the options were found (%d)" % used.size())
	for o in used:
		t.check(known.has(o), "the guard does not know --%s" % o)
	for o in known:
		t.check(used.has(o), "the guard allows --%s, which the game ignores" % o)


func test_every_probe_option_is_known() -> void:
	for f in _files("res://tools/bench"):
		var name := f.get_file().get_basename()
		if not name.ends_with("_probe"):
			continue
		t.check(Guard.PROBE_OPTIONS.has(name), "the guard knows %s" % name)
		var known: PackedStringArray = Guard.PROBE_OPTIONS.get(name, "").split(" ")
		for o in _found(FileAccess.get_file_as_string(f), ['\\ba\\.(?:has|get|erase)\\("([a-z]p-[\\w-]+)"', '\\ba\\["([a-z]p-[\\w-]+)"\\]', '--([a-z]p-[\\w-]+)']):
			t.check(known.has(o), "the guard does not know --%s of %s" % [o, name])


func test_wrong_options_are_refused() -> void:
	var drive := {"play": "1", "autopilot": "1"}
	t.check(Guard.check_options(drive.merged({"cam": "cockpit", "seed": "5"}), "glow_probe") == "", "a proper cockpit run")
	t.check(Guard.check_options(drive.merged({"view": "cockpit"}), "glow_probe").contains("--view"), "--view=cockpit, the old mistake")
	t.check(Guard.check_options(drive.merged({"cam": "cabin"}), "").contains("cabin"), "a view that does not exist")
	t.check(Guard.check_options({"cam": "cockpit", "menu": "1"}, "").contains("race"), "a view without a race")
	t.check(Guard.check_options(drive.merged({"rp-look": "1"}), "glow_probe").contains("rp-look"), "another probe's option")
	t.check(Guard.check_options(drive.merged({"rp-look": "1"}), "room_probe") == "", "the same with its own probe")


## Only what the guard looks at.
class FakeCockpit extends Node3D:
	var _model: Node3D
	var _mirror_cam: Camera3D
	var _side_vp = null
	var bike := false
	var side_mirror_live := true
class FakeCar extends Node3D:
	var _body_shown := true
class FakeCam extends Camera3D:
	var hood := false
	var height := 3.3
class FakeGame extends Node3D:
	var camera := FakeCam.new()
	var cockpit := FakeCockpit.new()
	var player_view := FakeCar.new()
	var player_root := Node3D.new()
	var _cockpit_car := ""
	var _loaded_car := "vanta"


func test_the_view_is_read_from_the_screen() -> void:
	var g := FakeGame.new()
	for n in [g.camera, g.player_root]:
		g.add_child(n)
	g.player_root.add_child(g.player_view)
	g.camera.add_child(g.cockpit)
	(Engine.get_main_loop() as SceneTree).root.add_child(g)
	g.camera.make_current()
	g.camera.position = Vector3(0, 3.3, 7.4)
	g.cockpit.visible = false
	t.check(Guard.view_of(g) == "near", "chase: %s" % Guard.view_of(g))
	g.camera.height = 5.5
	t.check(Guard.view_of(g) == "top", "top: %s" % Guard.view_of(g))
	g.camera.hood = true
	t.check(Guard.view_of(g).begins_with("mixed"), "camera inside, no cabin: like the eye position alone")
	g.camera.position = Vector3(-0.37, 1.1, 0)
	g.cockpit.visible = true
	g.player_view._body_shown = false
	t.check(Guard.view_of(g).contains("cabin of"), "cabin not built: %s" % Guard.view_of(g))
	g.cockpit._model = g.player_root
	g._cockpit_car = "vortex"
	t.check(Guard.view_of(g).contains("vortex"), "another car's cabin: %s" % Guard.view_of(g))
	g._cockpit_car = "vanta"
	t.check(Guard.view_of(g).contains("mirrors"), "no mirrors: %s" % Guard.view_of(g))
	g.cockpit._mirror_cam = g.camera
	t.check(Guard.view_of(g) == "cockpit", "complete: %s" % Guard.view_of(g))
	g.camera.position.z = 7.0
	t.check(Guard.view_of(g).contains("from the car"), "cabin shown from outside: %s" % Guard.view_of(g))
	g.free()
