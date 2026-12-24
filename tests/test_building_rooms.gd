extends RefCounted
## The rooms behind the building windows are the most expensive part of the
## facade shader: they may only be worked out where their glass is. The masks
## fade (a window ends softly under the parapet), so the test must be "more than
## nothing": with "more than half" the top row of windows lost its light.

var t


func test_rooms_only_behind_their_glass() -> void:
	var code := (load("res://shaders/building.gdshader") as Shader).code
	var body := code.substr(code.find("void fragment()"))
	var guards := {"inside = room(": "if (in_win > 0.0) {", "lobby_in = room(": "if (lobby_glass > 0.0) {"}
	t.check(body.count("room(") == guards.size(), "two rooms, no more (%d)" % body.count("room("))
	for call: String in guards:
		var at := body.find(call)
		var guard := body.rfind("if (", at)
		t.check(at > 0 and body.substr(guard).begins_with(guards[call]), "%s...) stands behind %s" % [call, guards[call]])
		t.check(guard > 0 and not body.substr(guard, at - guard).contains("}"), "%s...) is inside the braces" % call)
