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


const SHADOW_ONLY := GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY


## Triangles of the car's visible model meshes, and what casts its shadow. A
## car set up again keeps the old model until the end of the frame: skipped.
func _count(cv: CarVisual) -> Dictionary:
	var out := {"visible": 0, "shadow": []}
	var todo: Array[Node] = [cv]
	while not todo.is_empty():
		var n: Node = todo.pop_back()
		if n.is_queued_for_deletion():
			continue
		todo.append_array(n.get_children())
		var mi := n as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		if mi.cast_shadow == SHADOW_ONLY:
			out["shadow"].append("SolidShadow" if mi.mesh is BoxMesh else "BodyShadow")
		elif mi.mesh is ArrayMesh:
			for i in mi.mesh.get_surface_count():
				out["visible"] += (mi.mesh as ArrayMesh).surface_get_array_index_len(i) / 3
	return out


func _traffic_ids() -> Array:
	var ids := CarCatalog.TRAFFIC.map(func(e): return e["id"])
	ids.append_array((load("res://scripts/game/game.gd") as GDScript).get_script_constant_map()["WRECK_MODELS"].values())
	return ids


## The traffic Vanta once drew its body twice: the shadow-only copy had become
## visible. Merging may never add visible triangles, on any car, and every
## merged car has exactly one thing that casts its body's sun shadow.
func test_merging_never_draws_a_body_twice() -> void:
	for id in _traffic_ids():
		var a := _make(id, false)
		var b := _make(id, true)
		var plain := _count(a)
		var merged := _count(b)
		t.check(merged["visible"] == plain["visible"], "%s: merged car draws the same triangles (%d, unmerged %d)" % [id, merged["visible"], plain["visible"]])
		if not b.is_bike:
			var want := ["SolidShadow"] if id == "tr_vanta" else ["BodyShadow"]
			t.check(merged["shadow"] == want, "%s: one shadow caster %s, has %s" % [id, want, merged["shadow"]])
		a.free()
		b.free()


func test_shadow_casters_survive_reuse_and_hiding() -> void:
	var cv := _make("tr_vanta", true)
	var fresh := _count(cv)
	for id in ["tr_vortex", "tr_vanta", "t_bus", "tr_vanta", "tr_vanta"]:
		cv.setup(id, Color.RED, true)
		var now := _count(cv)
		t.check(now["shadow"] == (["SolidShadow"] if id == "tr_vanta" else ["BodyShadow"]), "reused as %s: %s" % [id, now["shadow"]])
		if id == "tr_vanta":
			t.check(now["visible"] == fresh["visible"], "reused Vanta: same triangles (%d, fresh %d)" % [now["visible"], fresh["visible"]])
		cv.set_body_visible(false)
		cv.set_body_visible(true)
		cv.set_brake(true)
		cv.set_headlights(true)
		cv.animate(0.03, 20.0, 0.1, 0.0, 0.0)
		t.check(_count(cv)["shadow"] == now["shadow"], "%s: hiding, lamps and driving leave the shadow alone" % id)
	cv.free()
	var player := CarVisual.new()
	(Engine.get_main_loop() as SceneTree).root.add_child(player)
	player.setup("vanta", Color.WHITE)
	t.check(_count(player)["shadow"] == ["SolidShadow"], "the player's Vanta keeps its solid shadow")
	player.free()


## The traffic Vanta's distance levels are made by tools/traffic_lods.gd: near
## it must stay exactly the merged car, far away it must get about as light as
## the other cars.
func test_vanta_distance_levels() -> void:
	var levels: GDScript = load("res://tools/traffic_lods.gd")
	var own: Dictionary = (load("res://tools/bake_merged_cars.gd") as GDScript).get_script_constant_map()["OWN_LEVELS"]
	for id: String in own:
		var baked: ArrayMesh = load(CarVisual.MERGED_DIR + id + ".res")
		CarVisual._merged.erase(id)
		CarVisual.rebuild_merged = true
		var cv := _make(id, true)
		CarVisual.rebuild_merged = false
		var fresh: ArrayMesh = CarVisual._merged[id]["mesh"]
		CarVisual._merged.erase(id)
		cv.free()
		t.check(baked.get_surface_count() == fresh.get_surface_count(), "%s: same surfaces" % id)
		var far := 0
		for s in baked.get_surface_count():
			var what := "%s %s" % [id, baked.surface_get_name(s)]
			t.check(baked.surface_get_arrays(s) == fresh.surface_get_arrays(s), "%s: full detail is untouched" % what)
			var full := baked.surface_get_array_index_len(s)
			var l: Dictionary = levels.existing_levels(baked, s)
			var last_n := full
			var last_e := 0.0
			var far_n := full
			for e: float in l:
				var idx: PackedInt32Array = l[e]
				t.check(e > last_e and idx.size() < last_n and idx.size() % 3 == 0, "%s: each level is coarser and lighter" % what)
				t.check(Array(idx).max() < baked.surface_get_array_len(s), "%s: only existing points" % what)
				last_n = idx.size()
				last_e = e
				if e < 0.04:   # under a pixel from about 45 m on
					far_n = last_n
			if full / 3 >= levels.SMALL:
				t.check(l.size() >= 1, "%s: has its own levels, not the engine's (rebake with tools/bake_merged_cars.gd)" % what)
				t.check(l.keys()[0] >= 0.015, "%s: full detail as long as 1.5 cm is a pixel or more" % what)
			far += far_n / 3
		t.check(far < 8000, "%s: light from about 45 m on (%d triangles)" % [id, far])


## Seen from the front, a tail lamp's glow must stay behind the body at every
## distance level: one slit between two panels shows as a red dot at night.
func test_vanta_levels_hide_the_lamp_glow() -> void:
	var levels: GDScript = load("res://tools/traffic_lods.gd")
	var baked: ArrayMesh = load(CarVisual.MERGED_DIR + "tr_vanta.res")
	var full := []
	var lists := []
	for s in baked.get_surface_count():
		full.append(baked.surface_get_arrays(s)[Mesh.ARRAY_INDEX])
		var l: Dictionary = levels.existing_levels(baked, s)
		lists.append(l.values().back() if not l.is_empty() else full[s])
	var baked_with: int = levels.opened(baked, full, lists, levels.glow_rays(baked)).size()
	t.check(baked_with == 0, "no slit on the rays used for baking (%d points)" % baked_with)
	# other rays than the baker's: near-grazing ones may pass, a gap may not
	var other: int = levels.opened(baked, full, lists, levels.glow_rays(baked, 0.37)).size() / 3
	t.check(other < 120, "hardly any slit on other rays (%d panels)" % other)
