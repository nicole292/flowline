extends RefCounted
## The player's headlight sources cost work in every pixel they could reach,
## even at zero brightness: they must be hidden while fully dark, and there,
## with their full strength, whenever they are needed.

var t


func _player(id: String) -> CarVisual:
	var cv := CarVisual.new()
	cv.persistent_lights = true
	(Engine.get_main_loop() as SceneTree).root.add_child(cv)
	cv.setup(id, Color.WHITE)
	cv.set_headlights(false)
	return cv


func _shown(cv: CarVisual) -> int:
	return cv._lights.filter(func(l): return l.visible).size()


func _energy(cv: CarVisual) -> Array:
	return cv._lights.map(func(l): return snappedf(l.light_energy, 0.001))


func test_dark_headlights_are_hidden_and_come_back() -> void:
	for id in ["vanta", "raptor"]:
		var cv := _player(id)
		var n := cv._lights.size()
		var full: Array = cv._lights.map(func(l): return snappedf(l.get_meta("energy"), 0.001))
		var same: Array = cv._lights.duplicate()
		t.check(n == (4 if id == "vanta" else 3), "%s: the sources exist from the start (%d)" % [id, n])
		t.check(_shown(cv) == 0, "%s: hidden in daylight" % id)
		for round in 3:   # one tunnel after another
			cv.set_headlights(true)
			t.check(_shown(cv) == n, "%s: there from the first moment of the fade" % id)
			cv.animate(0.1, 30.0, 0.0, 0.0, 0.0)
			t.check(_shown(cv) == n and _energy(cv)[0] > 0.0 and _energy(cv)[0] < full[0], "%s: fades on" % id)
			for i in 10:
				cv.animate(0.1, 30.0, 0.0, 0.0, 0.0)
			t.check(_energy(cv) == full, "%s: full strength" % id)
			cv.set_headlights(false)
			cv.animate(0.1, 30.0, 0.0, 0.0, 0.0)
			t.check(_shown(cv) == n and _energy(cv)[0] > 0.0, "%s: still there while fading out" % id)
			for i in 10:
				cv.animate(0.1, 30.0, 0.0, 0.0, 0.0)
			t.check(_shown(cv) == 0, "%s: hidden again once dark" % id)
		t.check(cv._lights == same, "%s: switching makes no new lights" % id)
		cv.free()


func test_headlights_survive_another_car_and_the_cockpit() -> void:
	var cv := _player("vanta")
	cv.set_headlights(true)
	for i in 10:
		cv.animate(0.1, 30.0, 0.0, 0.0, 0.0)
	cv.setup("raptor", Color.WHITE)
	t.check(cv._lights.size() == 3 and _shown(cv) == 3, "lit when the vehicle changes at night")
	cv.set_body_visible(false)
	t.check(_shown(cv) == 3, "the cockpit view keeps them")
	cv.set_headlights(false)
	for i in 10:
		cv.animate(0.1, 30.0, 0.0, 0.0, 0.0)
	cv.setup("vortex", Color.WHITE)
	cv.set_body_visible(true)
	t.check(_shown(cv) == 0, "still hidden when the vehicle changes by day")
	cv.free()


## Braking uses a light of its own: hiding the headlights must not touch it.
func test_brake_lamp_works_by_day() -> void:
	var cv := _player("vanta")
	cv.set_brake(true)
	t.check(cv._brake_lamp.visible and cv._brake_lamp.light_energy > 0.0 and _shown(cv) == 0, "brake lamp on, headlights hidden")
	cv.set_brake(false)
	t.check(not cv._brake_lamp.visible, "brake lamp off")
	cv.free()
