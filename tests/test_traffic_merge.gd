extends RefCounted
## Traffic cars draw their body, details and mirrors as one merged mesh
## (CarVisual._merge_traffic_parts). The baked meshes must match the car
## models, and merging must not change a car's size or its lamps.

var t


func _make(id: String, merge: bool) -> CarVisual:
	CarVisual._no_merge = not merge
	var cv := CarVisual.new()
	(Engine.get_main_loop() as SceneTree).root.add_child(cv)
	cv.setup(id, Color.WHITE, true)
	CarVisual._no_merge = false
	return cv


func test_baked_merged_meshes_are_up_to_date() -> void:
	for e in CarCatalog.TRAFFIC:
		var id: String = e["id"]
		var cv := _make(id, true)
		var body := cv.find_child("Body", true, false) as MeshInstance3D
		if cv.is_bike:
			t.check(body.get_node_or_null("BodyShadow") == null, "%s: bikes are not merged" % id)
		else:
			var path := CarVisual.MERGED_DIR + id + ".res"
			t.check(ResourceLoader.exists(path), "%s: baked mesh exists (run tools/bake_merged_cars.gd)" % id)
			t.check(body.mesh.resource_path == path, "%s: the baked mesh is used, not rebuilt (stale? rebake)" % id)
		cv.free()


func test_merging_keeps_size_lamps_and_shadow() -> void:
	for id in ["tr_aether", "t_bus", "t_police", "tr_vortex_wreck"]:
		var a := _make(id, false)
		var b := _make(id, true)
		t.near(b.length, a.length, 0.0001, "%s: same length" % id)
		t.near(b.width, a.width, 0.0001, "%s: same width (mirrors don't widen the collision box)" % id)
		t.near(b.height, a.height, 0.0001, "%s: same height" % id)
		t.check(b._tail_slots.size() > 0, "%s: tail lamps still switch to brake lights" % id)
		t.check(CarVisual._lamp_cache.has(a._model_id), "%s: lamp glow positions" % id)
		var shadow := b.find_child("BodyShadow", true, false) as MeshInstance3D
		t.check(shadow != null and shadow.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY,
				"%s: the sun shadow still comes from the plain body" % id)
		t.check(b.find_child("Details", true, false) == null and b.find_child("Mirrors", true, false) == null,
				"%s: details and mirrors are merged into the body" % id)
		a.free()
		b.free()
