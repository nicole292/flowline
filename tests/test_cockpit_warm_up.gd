extends RefCounted
## The start-up warm-up stands in for the cockpits (Cockpit.warm_up_materials).
## Every kind of surface a real cockpit uses must be covered, or the first look
## from the driver's seat freezes the race on a fresh install.

var t


## What decides the shader: a material's switches, not its colours or pictures.
static func _look(m: Material) -> String:
	if m is ShaderMaterial:
		return (m as ShaderMaterial).shader.resource_path
	var s := ""
	for p in m.get_property_list():
		if p["usage"] & PROPERTY_USAGE_STORAGE and p["type"] in [TYPE_BOOL, TYPE_INT] \
				and p["name"] not in ["render_priority", "resource_local_to_scene"]:
			var v := int(m.get(p["name"]))
			if v != 0:
				s += "%s=%d " % [p["name"], v]
	return s


func test_every_cockpit_surface_is_warmed_up() -> void:
	var root: Node = (Engine.get_main_loop() as SceneTree).root
	for c in CarCatalog.PLAYER_CARS:
		var v := CarVisual.new()
		root.add_child(v)
		v.setup(c["id"], Color.RED)
		var known := {"res://shaders/car_paint.gdshader": true}   # the player's paint is added in game.gd
		for m in Cockpit.warm_up_materials(v.is_bike):
			known[_look(m)] = true
		var pit := Cockpit.new()
		root.add_child(pit)
		pit.build(v.is_bike, v.paint_material(), c["id"])
		pit.set_skin("medium")   # as the game does
		pit.set_night(true)
		pit.visible = true
		pit.update(0.3, 0.5, 0.5, 3, "120")
		var n := 0
		t.check(pit.find_children("*", "Label3D", true, false).is_empty() == v.is_bike, "%s: only a car's display has 3D text" % c["id"])
		for g in pit.find_children("*", "MeshInstance3D", true, false):
			for i in g.mesh.get_surface_count():
				var m: Material = g.get_active_material(i)
				if m == null:
					continue
				n += 1
				t.check(known.has(_look(m)), "%s, %s: a surface the warm-up does not know: %s" % [c["id"], g.name, _look(m)])
		t.check(n > 8, "%s: the cockpit was really built (%d surfaces)" % [c["id"], n])
		pit.free()
		v.free()


func test_stand_ins_stay_apart_from_the_game() -> void:
	var looks := Cockpit.warm_up_materials(false)
	var root := Cockpit.warm_up_stand_ins(looks, true)
	var lamps := 0
	var things := 0
	for n in root.get_children():
		if n is Light3D:
			lamps += 1
			t.check(n.light_cull_mask == Cockpit.WARM_LAYER, "its lamps light nothing else")
			t.check(not n.shadow_enabled, "its lamps cast no shadows")
		else:
			things += 1
			t.check(n.layers == Cockpit.WARM_LAYER, "own render layer")
			t.check(n.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "no shadow, like the cabin")
	t.check(things == looks.size() + 1 and lamps == 2, "one thing per look, a text and both kinds of lamp")
	root.free()
