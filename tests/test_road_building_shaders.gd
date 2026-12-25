extends RefCounted
## Two shortcuts in the road and building shaders that must stay true.

var t


## By day no window is lit: the night lighting may only be worked out behind this test.
func test_night_lighting_only_when_lit() -> void:
	var code := (load("res://shaders/building.gdshader") as Shader).code
	var body := code.substr(code.find("void fragment()"))
	var guard := body.find("if (lights > 0.0) {")
	t.check(guard > 0, "the night lighting stands behind its own test")
	for part in ["float floor_on", "float shop", "vec3 crown_col"]:
		t.check(body.count(part) == 1 and body.find(part) > guard, "%s only when something is lit" % part)


## The two-way road's double line is drawn round x = 0 and the dashed ones a lane beside it.
func test_two_way_lines_need_four_lanes() -> void:
	t.check(HighwayWorld.LANES == 4, "road.gdshader draws the two-way lines for four lanes")
