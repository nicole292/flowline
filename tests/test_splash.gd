extends RefCounted
## The opening screen must always give way to the game, even when loading
## never reports in (playtest: a fresh iPhone install stayed on the picture).

var t


func test_splash_leaves_without_progress() -> void:
	var sp := Splash.new()
	(Engine.get_main_loop() as SceneTree).root.add_child(sp)
	var dt := 1.0 / 30.0
	var frames := int((Splash.MAX_WAIT + 3.0) / dt)
	for i in frames:
		sp._process(dt)
	t.check(sp._leaving, "the splash starts fading out after MAX_WAIT with no progress reported")
	sp.free()


func test_splash_runs_while_paused() -> void:
	var sp := Splash.new()
	(Engine.get_main_loop() as SceneTree).root.add_child(sp)
	t.check(sp.process_mode == Node.PROCESS_MODE_ALWAYS, "the splash keeps animating if the game is paused")
	sp.free()


func test_splash_leaves_after_loading() -> void:
	var sp := Splash.new()
	(Engine.get_main_loop() as SceneTree).root.add_child(sp)
	sp.progress(1.0)
	for i in int((Splash.MIN_TIME + 1.5) * 30.0):
		sp._process(1.0 / 30.0)
	t.check(sp._leaving, "with loading done the splash leaves after its minimum time")
	sp.free()
