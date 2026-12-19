extends RefCounted
## A CarVisual set up again as another vehicle (the garage browsing cars,
## recycled traffic) must drop what the old one added to itself: the bike
## once kept every car's dark contact shadow under it (playtest: "the
## motorbike's shadow is dark and huge, and only sometimes").

var t


func _live(cv: CarVisual) -> Array:
	return cv.get_children().filter(func(c): return not (c as Node).is_queued_for_deletion())


func _quads(cv: CarVisual) -> int:
	return _live(cv).filter(func(c): return c is GeometryInstance3D).size()


func _lights(cv: CarVisual) -> int:
	return _live(cv).filter(func(c): return c is SpotLight3D and c != cv._brake_lamp).size()


func test_player_view_reuse_keeps_one_set() -> void:
	var cv := CarVisual.new()
	cv.persistent_lights = true
	(Engine.get_main_loop() as SceneTree).root.add_child(cv)
	cv.setup("raptor", Color.WHITE)
	cv.set_headlights(true)
	var bike_quads := _quads(cv)
	var bike_lights := _lights(cv)
	for id in ["vortex", "kairos", "raptor", "vanta", "solstice", "raptor"]:
		cv.setup(id, Color.WHITE)
	t.check(_quads(cv) == bike_quads, "bike after browsing: one set of road quads (%d, fresh %d)" % [_quads(cv), bike_quads])
	t.check(_lights(cv) == bike_lights, "bike after browsing: its own headlights (%d, fresh %d)" % [_lights(cv), bike_lights])
	t.check(bike_lights == 3, "a bike has one main beam, a low beam and the soft beam for cars ahead")
	cv.setup("vortex", Color.WHITE)
	t.check(_lights(cv) == 4, "a car has two main beams, a low beam and the soft beam")
	cv.free()


func test_recycled_traffic_does_not_gather_quads() -> void:
	var cv := CarVisual.new()
	(Engine.get_main_loop() as SceneTree).root.add_child(cv)
	cv.setup("tr_vortex", Color.WHITE, true)
	var fresh := _quads(cv)
	for id in ["t_bus", "tr_aether", "t_police", "tr_vortex", "tr_kairos", "tr_vortex"]:
		cv.setup(id, Color.WHITE, true)
	t.check(_quads(cv) == fresh, "traffic reused 6 times: same road quads (%d, fresh %d)" % [_quads(cv), fresh])
	cv.free()
