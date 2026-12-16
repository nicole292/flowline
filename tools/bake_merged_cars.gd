extends SceneTree
## Bakes the traffic cars' merged body meshes (CarVisual._merge_traffic_parts)
## into assets/vehicles/merged/<model>.res, so phones don't spend ~10 ms per
## model making distance LODs at start-up. Run after changing any car model:
##   godot --headless --path . -s res://tools/bake_merged_cars.gd
## (A stale file is never used: the game checks its fingerprint and rebuilds,
## and tests/test_traffic_merge.gd fails until it is baked again.)


func _process(_d: float) -> bool:
	CarVisual.rebuild_merged = true
	var ids: Array[String] = []
	for t in CarCatalog.TRAFFIC:
		ids.append(t["id"])
	var game: GDScript = load("res://scripts/game/game.gd")
	for w in game.get_script_constant_map()["WRECK_MODELS"].values():
		ids.append(w)
	DirAccess.make_dir_recursive_absolute(CarVisual.MERGED_DIR)
	for id in ids:
		var cv := CarVisual.new()
		root.add_child(cv)
		cv.setup(id, Color.WHITE, true)
		var entry: Dictionary = CarVisual._merged.get(id, {})
		if entry.is_empty():
			print("bake: %s is not merged (bike or no details)" % id)
		else:
			var path := CarVisual.MERGED_DIR + id + ".res"
			var err := ResourceSaver.save(entry["mesh"], path, ResourceSaver.FLAG_COMPRESS)
			print("bake: %s -> %s (%s)" % [id, path, error_string(err)])
		cv.free()
	quit()
	return true
