class_name ShaderWarmUp
extends RefCounted
## Shows a scene to the graphics chip a few objects at a time, so the shaders
## are built over many frames behind the loading screen instead of all in one
## (a Galaxy S10 needed 17 s for that single frame, and leaving the app during
## it could leave the screen black). One object is the smallest step, so a
## frame can still be long if that object needs many new shaders.
##
## Everything visible under `root` is hidden through its render layers, not
## through `visible`: nothing in the game reacts to it, and restore() puts back
## exactly what was there.

const GROUP := 24          ## objects per frame that should need nothing new
const SMALL_GROUP := 6     ## ...after a frame that turned out long anyway
const LONG_MS := 250.0     ## (high: slow phones need long for every frame)
const QUICK_MAX := 4       ## new things per frame while they turn out to be built already

var total := 0
var done := 0
var _layers := {}        ## GeometryInstance3D -> its own render layers
var _steps: Array[Array] = []   ## objects that look alike to the renderer go together
var _shown: Array = []
var _count := 1          ## new things per frame at the moment
var _best_ms := 1.0e9    ## the shortest frame so far: one that built nothing
var _fresh := 0          ## this many first steps bring something new: one per frame


func _init(root: Node) -> void:
	var by_look := {}
	var order: Array = []
	for n in root.find_children("*", "GeometryInstance3D", true, false):
		var g := n as GeometryInstance3D
		if not g.is_visible_in_tree() or g.layers == 0:
			continue
		_layers[g] = g.layers
		g.layers = 0
		var key := look_of(g)
		if not by_look.has(key):
			by_look[key] = []
			# Particles first: a burst only lives for half a second.
			if g is CPUParticles3D or g is GPUParticles3D:
				order.push_front(key)
			else:
				order.append(key)
		by_look[key].append(g)
	# Then one object for every kind of material not met yet, and last, in
	# large groups, the rest: they should need nothing new, but if one does it
	# is still built here and not while driving.
	var known := {}
	var kinds := {}
	var fresh: Array = []
	var rest: Array = []
	for key in order:
		var is_new := false
		for k in _kinds_of(by_look[key][0], kinds):
			if not known.has(k):
				known[k] = true
				is_new = true
		(fresh if is_new else rest).append(key)
	_fresh = fresh.size()
	for key in fresh + rest:
		_steps.append(by_look[key])
	total = _steps.size()


## Same mesh, same materials, same shadow setting = the same shaders.
static func look_of(g: GeometryInstance3D) -> String:
	var k := [g.get_class(), g.cast_shadow, g.layers, g.material_override, g.material_overlay]
	if g is MeshInstance3D:
		var m := g as MeshInstance3D
		k.append(m.mesh)
		for i in m.get_surface_override_material_count():
			k.append(m.get_surface_override_material(i))
	elif g is MultiMeshInstance3D and (g as MultiMeshInstance3D).multimesh:
		var mm := (g as MultiMeshInstance3D).multimesh
		k.append_array([mm.mesh, mm.use_colors, mm.use_custom_data])
	else:
		k.append(g)   # text, particles, sprites: each on its own
	var s := ""
	for v in k:
		s += "%s|" % [(v as Object).get_instance_id() if v is Object else v]
	return s


## What decides which shader an object's surfaces need: the material's shader
## or its switches (not its colours), the vertex layout and the kind of object.
static func _kinds_of(g: GeometryInstance3D, cache: Dictionary) -> Array:
	var mesh: Mesh = null
	if g is MeshInstance3D:
		mesh = (g as MeshInstance3D).mesh
	elif g is MultiMeshInstance3D and (g as MultiMeshInstance3D).multimesh:
		mesh = (g as MultiMeshInstance3D).multimesh.mesh
	if mesh == null:
		return [look_of(g)]
	var out := []
	for i in mesh.get_surface_count():
		var m: Material = g.material_override
		if m == null and g is MeshInstance3D:
			m = (g as MeshInstance3D).get_active_material(i)
		elif m == null:
			m = mesh.surface_get_material(i)
		var layout := (mesh as ArrayMesh).surface_get_format(i) if mesh is ArrayMesh else -1
		out.append("%s|%d|%d|%s" % [g.get_class(), g.cast_shadow, layout, _switches(m, cache)])
	return out


static func _switches(m: Material, cache: Dictionary) -> String:
	if m == null:
		return "none"
	if cache.has(m):
		return cache[m]
	var s := ""
	if m is ShaderMaterial:
		s = "shader %d" % ((m as ShaderMaterial).shader.get_instance_id() if (m as ShaderMaterial).shader else 0)
	else:
		for p in m.get_property_list():
			if not p["usage"] & PROPERTY_USAGE_STORAGE:
				continue
			match p["type"]:
				TYPE_BOOL, TYPE_INT:
					s += "%s," % int(m.get(p["name"]))
				TYPE_OBJECT:
					s += "%s," % (m.get(p["name"]) != null)
	cache[m] = s
	return s


func finished() -> bool:
	return done >= total


## Shows the next few objects (and hides the last ones). `last_ms` is how long
## the frame before took.
func step(last_ms: float) -> void:
	_hide_shown()
	# On every launch but the first the shaders come ready-made from the phone's
	# storage: then a few at a time. A frame clearly longer than the shortest one
	# built something: back to one.
	if last_ms > 0.0:
		_best_ms = minf(_best_ms, last_ms)
		_count = mini(_count * 2, QUICK_MAX) if last_ms < _best_ms * 1.5 + 4.0 else 1
	var count := mini(_count, _fresh - done)
	if done >= _fresh:
		count = SMALL_GROUP if last_ms > LONG_MS else GROUP
	for i in count:
		if finished():
			return
		for g in _steps[done]:
			if is_instance_valid(g):
				g.layers = _layers[g]
				_shown.append(g)
		done += 1


## Starts over with the same objects, for another light or shadow setting.
func rewind() -> void:
	_hide_shown()
	done = 0
	_count = 1


func _hide_shown() -> void:
	for g in _shown:
		if is_instance_valid(g):
			g.layers = 0
	_shown.clear()


func restore() -> void:
	for g in _layers:
		if is_instance_valid(g):
			g.layers = _layers[g]
	_layers.clear()
	_steps.clear()
	_shown.clear()
	total = 0
	done = 0
