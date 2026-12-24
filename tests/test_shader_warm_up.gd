extends RefCounted
## The warm-up hides everything and shows it a few objects at a time. Afterwards
## every object must be exactly as it was, however the warm-up ended.

var t


func _scene() -> Node3D:
	var root := Node3D.new()
	(Engine.get_main_loop() as SceneTree).root.add_child(root)
	var shared := BoxMesh.new()
	for i in 40:
		var m := MeshInstance3D.new()
		m.mesh = shared if i % 2 == 0 else SphereMesh.new()
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(i / 40.0, 0, 0)
		if i % 10 == 1:
			mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.material_override = mat
		m.layers = 1 + (i % 3)
		root.add_child(m)
	return root


func _layers(root: Node3D) -> Array:
	return root.get_children().map(func(m): return m.layers)


func test_every_object_is_shown_once_and_restored() -> void:
	var root := _scene()
	var before := _layers(root)
	var w := ShaderWarmUp.new(root)
	t.check(_layers(root).all(func(l): return l == 0), "all hidden at the start")
	var seen := {}
	var steps := 0
	while not w.finished() and steps < 500:
		w.step(16.0)
		steps += 1
		for m in root.get_children():
			if m.layers != 0:
				t.check(not seen.has(m), "no object is shown twice")
				seen[m] = true
	t.check(seen.size() == 40, "every object was shown (%d of 40)" % seen.size())
	t.check(steps < 20, "objects that need nothing new go in groups (%d steps)" % steps)
	w.restore()
	t.check(_layers(root) == before, "render layers are back as they were")
	root.free()


func test_stopping_early_restores_everything() -> void:
	var root := _scene()
	var before := _layers(root)
	var w := ShaderWarmUp.new(root)
	w.step(16.0)
	root.get_child(5).free()   # something disappeared meanwhile
	before.remove_at(5)
	w.step(500.0)
	w.restore()
	w.restore()                # twice is harmless
	t.check(_layers(root) == before, "render layers are back after stopping early")
	t.check(w.finished(), "nothing left to do")
	root.free()


func test_new_materials_come_one_per_frame_until_frames_are_quick() -> void:
	var root := _scene()
	var w := ShaderWarmUp.new(root)
	t.check(w._fresh == 2, "two kinds of object: shaded and unshaded, whatever the mesh or colour (%d)" % w._fresh)
	w._fresh = 12   # pretend: twelve that need something new
	w.step(0.0)
	t.check(w.done == 1, "starts with one")
	w.step(16.0)
	w.step(90.0)
	var before := w.done
	w.step(400.0)
	t.check(w.done == before + 1, "after a long frame: one")
	w.step(16.0)
	before = w.done
	w.step(16.0)
	t.check(w.done == before + 4, "quick frames, nothing to build: four at a time (%d)" % (w.done - before))
	w.restore()
	root.free()


func test_rewind_shows_everything_again() -> void:
	var root := _scene()
	var before := _layers(root)
	var w := ShaderWarmUp.new(root)
	for round in 3:
		var seen := {}
		while not w.finished():
			w.step(16.0)
			for m in root.get_children():
				if m.layers != 0:
					seen[m] = true
		t.check(seen.size() == 40, "round %d shows all" % round)
		w.rewind()
		t.check(_layers(root).all(func(l): return l == 0), "hidden again after a round")
	w.restore()
	t.check(_layers(root) == before, "layers restored after several rounds")
	root.free()
