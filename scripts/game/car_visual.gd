class_name CarVisual
extends Node3D
## Visual representation of any vehicle built by tools/blender/build_cars.py:
## swaps in shared runtime materials, spins/steers wheels, drives body
## roll/pitch (suspension feel), brake lights, blinkers and a contact shadow.
## Motorcycles (two wheels, Wheel_F / Wheel_R) lean into turns instead of rolling.

static var _shared := {}
static var _wet_on := false   ## night drive: tail lamps reflect in the wet road (_add_wet_glow)
static var _scenes := {}
## The camera's z, set by game.gd every frame: traffic beyond the wheels'
## draw distance (_optimise_parts) skips turning wheels nobody can see.
static var view_z := 0.0
static var view_z_set := false

var length := 4.5
var width := 1.9
var height := 1.4
var wheel_radius := 0.34
var is_bike := false
## Current bike lean in radians (positive = leaning right).
var lean := 0.0
const PARKED_LEAN := -0.14  ## onto the side stand (left)

var _parked := false
var _stand: Node3D
var _riders: Array[Node3D] = []

var _model: Node3D
var _body: Node3D
var _body_base := Transform3D.IDENTITY
## Render layer of traffic (layer 3, bit value 4). Full headlight beams skip it: lit at
## full strength a white car ahead blazed like a lamp (playtest); a softer
## beam (TRAFFIC_BEAM) lights the cars on their own.
const TRAFFIC_LAYER := 4   ## layer 3 (layer 2 is the cockpit cabin)
const BEAM_MASK := 0xFFFFF & ~TRAFFIC_LAYER
## Everything that sways with the body (glass, interior, mirrors), each with
## its rest transform: [[node, Transform3D], ...]. The wheels stay put.
var _sway: Array = []
var _wheels: Array[Dictionary] = []   # {node, base, steer, sign}
var _paint: ShaderMaterial
static var _roof_cache := {}   # model id -> black-roof line height
const PAINT_SHADER := preload("res://shaders/car_paint.gdshader")
const FLAME_SHADER := preload("res://shaders/exhaust_flame.gdshader")
## models with classic round lamps: no LED running-light outline
const NO_DRL := []
# Cars whose paint ignores the generated texture's smudgy shading and its derived
# detail normal map: flat, clean paint with only the real panel gaps kept.
const CLEAN_PAINT := ["vanta"]
# Cars whose lower sides are tucked in under the body: a wider, car-shaped
# ground shade, so they sit on the road like the rest.
const WIDE_SHADE := ["vanta"]
var _flames: Array[ShaderMaterial] = []
var _flame_k := 0.0
var _flame_nodes: Array[MeshInstance3D] = []
var _flame_base: Array[Transform3D] = []
var _rim: StandardMaterial3D
var _model_id := ""
var _textured := false   # a converted, textured model (tools/blender/import_mint.py)
var _lights: Array[SpotLight3D] = []
## Player car: its headlights always exist, fade on and off, and are hidden
## while fully dark: the renderer works through a light in every pixel it could
## reach even at zero brightness. On OpenGL (Android) a surface lit by a spot
## light uses another shader version; both versions are built behind the loading
## screen (game._warm_up), so switching does not freeze the first tunnel.
var persistent_lights := false
var _head_k := 0.0       ## headlight brightness 0..1, glides
var _head_target := 0.0
var _fill: OmniLight3D
var _plates: Array[Label3D] = []
var _tail_slots: Array = []           # [MeshInstance3D, surface]
var _brake3_slots: Array = []         # third brake light: [MeshInstance3D, surface], lit only when braking
var _blinkers: Array[MeshInstance3D] = []
var _siren: OmniLight3D               # police light bar glow, only on the patrol car
## Road quads this vehicle added to itself (contact shadow, tail-lamp streak,
## headlight pool). Freed when the node is set up as another vehicle: they
## used to pile up (garage browsing left car-sized dark shadows under the
## bike; recycled traffic cars gathered more quads every reuse).
var _extras: Array[Node] = []
var _relight := false
var _braking := false
var _spin := 0.0
var _blink_clock := 0.0


static func shared_material(key: String) -> Material:
	if _shared.has(key):
		return _shared[key]
	if key == "Glass":
		# Tinted glass mirroring the sky, through the paint shader.
		var g := ShaderMaterial.new()
		g.shader = PAINT_SHADER
		g.set_shader_parameter("paint", Color(0.02, 0.025, 0.03))
		g.set_shader_parameter("metallic", 0.1)
		g.set_shader_parameter("roughness", 0.06)
		g.set_shader_parameter("fresnel_min", 0.18)
		g.set_shader_parameter("reflect_mul", 1.2)
		_shared[key] = g
		return g
	if key == "GlassTint":
		# The player cars' see-through windows (their own part): tinted, the sky
		# mirrored in them, the cabin faintly behind.
		var t := ShaderMaterial.new()
		t.shader = preload("res://shaders/car_glass.gdshader")
		_shared[key] = t
		return t
	var m := StandardMaterial3D.new()
	match key:
		"Interior":   # the cabin behind the tinted glass: dark, matte
			m.albedo_color = Color(0.045, 0.045, 0.05)
			m.roughness = 0.85
		"Trim":
			m.albedo_color = Color(0.025, 0.025, 0.028)
			m.roughness = 0.55
		"Grille":   # honeycomb mesh in grilles and vents (tools/textures/make_grille.py)
			m.albedo_texture = load("res://assets/vehicles/grille_hex.png")
			m.normal_enabled = true
			m.normal_texture = load("res://assets/vehicles/grille_hex_n.png")
			m.normal_scale = 1.2
			m.roughness = 0.45
			m.uv1_triplanar = true   # in the car's own space: hexes about 2 cm across
			m.uv1_scale = Vector3(23.0, 23.0, 23.0)
			m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		"Reflector":   # the bowl behind a headlamp's clear lens: brushed, not a mirror
			m.albedo_color = Color(0.42, 0.43, 0.45)
			m.metallic = 1.0
			m.roughness = 0.32
		"Chrome":
			m.albedo_color = Color(0.78, 0.78, 0.8)
			m.metallic = 1.0
			m.roughness = 0.24
		"Tire":
			m.albedo_color = Color(0.03, 0.03, 0.032)
			m.roughness = 0.9
		"TireTex":   # the player cars' real tyres (tools/blender/import_mint.py): tread and sidewall
			m.albedo_texture = load("res://assets/vehicles/tyre_albedo.png")
			m.normal_enabled = true
			m.normal_texture = load("res://assets/vehicles/tyre_normal.png")
			m.normal_scale = 1.0
			m.roughness = 0.82
		"Rim":
			m.albedo_color = Color(0.66, 0.67, 0.7)
			m.metallic = 1.0
			m.roughness = 0.3
		"Headlight":
			m.albedo_color = Color(0.85, 0.88, 0.95)
			m.emission_enabled = true
			m.emission = Color(1.0, 0.97, 0.9)
			m.emission_energy_multiplier = 2.6
			m.roughness = 0.1
		"TailLens":
			m.albedo_color = Color(0.18, 0.01, 0.01)
			m.roughness = 0.05
			m.metallic_specular = 0.9
			m.emission_enabled = true
			m.emission = Color(1.0, 0.03, 0.02)
			m.emission_energy_multiplier = 0.25
		"Gloss":
			m.albedo_color = Color(0.012, 0.012, 0.014)
			m.metallic = 0.3
			m.roughness = 0.22
			m.clearcoat_enabled = true
			m.clearcoat = 1.0
		"Caliper":
			m.albedo_color = Color(0.75, 0.04, 0.03)
			m.roughness = 0.3
		"Plate":
			m.albedo_color = Color(0.86, 0.86, 0.83)
			m.roughness = 0.35
		"TailOff":
			m.albedo_color = Color(0.32, 0.02, 0.02)
			m.emission_enabled = true
			m.emission = Color(1.0, 0.05, 0.03)
			m.emission_energy_multiplier = 2.6
			m.roughness = 0.15
		"Brake3Off":   # unlit third brake light: dark red lens
			m.albedo_color = Color(0.16, 0.01, 0.01)
			m.roughness = 0.08
			m.metallic_specular = 0.8
		"Brake3On":   # lit third brake light: small, so less energy keeps it red, not blown white
			m.albedo_color = Color(0.9, 0.03, 0.02)
			m.emission_enabled = true
			m.emission = Color(1.0, 0.02, 0.01)
			m.emission_energy_multiplier = 3.5
			m.roughness = 0.15
		"TailOn":
			m.albedo_color = Color(0.9, 0.04, 0.02)
			m.emission_enabled = true
			m.emission = Color(1.0, 0.06, 0.03)
			m.emission_energy_multiplier = 12.0
			m.roughness = 0.15
		"SirenRed", "SirenBlue":
			var blue := key == "SirenBlue"
			m.albedo_color = Color(0.1, 0.25, 1.0) if blue else Color(1.0, 0.08, 0.05)
			m.emission_enabled = true
			m.emission = m.albedo_color
			m.emission_energy_multiplier = 1.0
			m.roughness = 0.2
		"Cracked":  # crazed safety glass: pale and frosted
			m.albedo_color = Color(0.5, 0.54, 0.56)
			m.roughness = 0.4
			m.metallic = 0.1
		"Blinker":
			m.albedo_color = Color(1.0, 0.55, 0.05)
			m.emission_enabled = true
			m.emission = Color(1.0, 0.5, 0.05)
			m.emission_energy_multiplier = 5.0
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		"Shadow":
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
			m.albedo_color = Color(0, 0, 0, 0.5)
			var g := Gradient.new()
			g.set_color(0, Color(1, 1, 1, 1))
			g.set_color(1, Color(1, 1, 1, 0))
			var tex := GradientTexture2D.new()
			tex.gradient = g
			tex.fill = GradientTexture2D.FILL_RADIAL
			tex.fill_from = Vector2(0.5, 0.5)
			tex.fill_to = Vector2(0.5, 0.0)
			tex.width = 64
			tex.height = 64
			m.albedo_texture = tex
			m.disable_receive_shadows = true
		_:
			m.albedo_color = Color.MAGENTA
	# Baked ambient occlusion lives in the vertex colours of every car mesh.
	if key != "Shadow" and key != "Blinker":
		m.vertex_color_use_as_albedo = true
	_shared[key] = m
	return m


## Start-up log line for the player's car only (traffic would bury it).
func _mark(what: String) -> void:
	if persistent_lights:
		StartupLog.mark(what)


static func load_scene(id: String) -> PackedScene:
	if not _scenes.has(id):
		_scenes[id] = load(CarCatalog.model_path(id))
	return _scenes[id]


func setup(id: String, paint: Color, with_blinkers := false) -> void:
	if _model:
		_model.queue_free()
		for n in _extras:
			if is_instance_valid(n):
				n.queue_free()
		_extras.clear()
		# headlights are placed for one vehicle's lamps: rebuild them for the new one
		var lit := not _lights.is_empty()
		for l in _lights:
			l.queue_free()
		_lights.clear()
		if lit:
			_relight = true
		_wheels.clear()
		_tail_slots.clear()
		_brake3_slots.clear()
		for b in _blinkers:
			b.queue_free()
		_blinkers.clear()
		_plates.clear()
	_tail_mat_on = false
	_mark("  car: loading model %s" % id)
	var scene := load_scene(id)
	_mark("  car: model loaded (%s), placing it" % ("ok" if scene else "FAILED"))
	_model = scene.instantiate()
	add_child(_model)
	_model_id = id
	_textured = false
	_mark("  car: paint material")
	_paint = ShaderMaterial.new()
	_paint.shader = PAINT_SHADER
	_paint.set_shader_parameter("roof_y", 99.0)
	set_paint(paint)
	_rim = (shared_material("Rim") as StandardMaterial3D).duplicate()
	_body = _model.find_child("Body", true, false)
	# Measured before merging: the mirrors must not widen the collision box.
	var aabb := _mesh_aabb(_body)
	if with_blinkers and not _no_merge:   # traffic (not the player's car): fewer draws, same picture
		_merge_traffic_parts()
	_mark("  car: materials")
	_apply_materials(_model)
	_mark("  car: materials done")
	_body_base = _body.transform
	length = aabb.size.z
	width = aabb.size.x
	height = aabb.end.y
	_paint.set_shader_parameter("roof_y", _roof_line(id) if persistent_lights else 99.0)  # liveries: player car only
	is_bike = _model.find_child("Wheel_F", true, false) != null
	if is_bike:  # mirrors and bar ends stick out: collide like the slim bike it is
		width = minf(width, 0.8)
	lean = 0.0
	_stand = _model.find_child("Stand", true, false)
	_riders.clear()
	for n in ["Rider", "RiderGear"]:
		var r: Node3D = _model.find_child(n, true, false)
		if r:
			_riders.append(r)
	set_parked(_parked)
	for wname in ["Wheel_FL", "Wheel_FR", "Wheel_RL", "Wheel_RR", "Wheel_F", "Wheel_R"]:
		var w: Node3D = _model.find_child(wname, true, false)
		if w == null:
			continue
		var waabb := _mesh_aabb(w)
		wheel_radius = waabb.size.y * 0.5
		_wheels.append({"node": w, "base": w.transform, "steer": wname.begins_with("Wheel_F"),
				"sign": 1.0 if w.position.x < 0.0 else -1.0})
	_mark("  car: shadow, glow, lamp flares")
	_add_shadow()   # bikes get a small, light one (playtest: the big black patch was too much)
	_add_wet_glow()
	_add_flares()
	_mark("  car: optimise parts")
	_optimise_parts()
	_mark("  car: exhaust")
	_add_flames()
	if with_blinkers:
		_add_blinkers(aabb)
	if _siren:
		_siren.queue_free()
		_siren = null
	if id == "t_police":
		_dress_police(aabb)
	elif id == "t_bus":   # the bus keeps its own blue-and-white livery
		_paint.set_shader_parameter("keep_texture", true)
	if _paint and id in NO_DRL:   # classic cars: plain round lamps, no LED running-light outline
		_paint.set_shader_parameter("drl_strength", 0.0)
	if with_blinkers:   # traffic: on its own layer (see TRAFFIC_LAYER)
		for vi in find_children("*", "VisualInstance3D", true, false):
			(vi as VisualInstance3D).layers = TRAFFIC_LAYER
	# Glass, interior, mirrors, lamp glows: all of it sways with the body.
	_sway.clear()
	for c in _body.get_parent().get_children():
		if c != _body and c is Node3D and not String(c.name).begins_with("Wheel") \
				and not (c as Node).is_queued_for_deletion():
			_sway.append([c, (c as Node3D).transform])
	if _relight:   # lights were on for the previous vehicle: same state, new lamp positions
		_relight = false
		set_headlights(_head_target > 0.0)
	_mark("  car: done")


## Phone CPU: every surface of every car is a separate draw, and the GPU
## driver's per-draw cost is the largest CPU cost in a run. A traffic car's
## body, its details (lamps, trim, plate) and its mirrors are merged into one
## mesh with one surface per material (Paint, Gloss and Trim appear in
## several): about 5 fewer draws per car, the same triangles and materials.
## The sun shadow still comes from the plain body (a shadow-only copy), so
## shadows are unchanged. Built once per model, with fresh distance LODs.
static var _no_merge := OS.get_cmdline_user_args().has("--no-merge")   ## harness: A/B screenshots
static var _merged := {}   # model id -> {"mesh": ArrayMesh}, or {} if not mergeable
const MERGED_DIR := "res://assets/vehicles/merged/"
static var rebuild_merged := false   ## the bake tool: ignore the baked meshes


## What a merged mesh was made from: every part's surfaces (material,
## vertex and index counts) and the parts' bounds.
static func merge_fingerprint(body: MeshInstance3D, details: MeshInstance3D, mirrors: MeshInstance3D) -> String:
	var parts := []
	for mi in [body, details, mirrors]:
		if mi == null:
			parts.append("-")
			continue
		var m: Mesh = (mi as MeshInstance3D).mesh
		var surf := []
		for i in m.get_surface_count():
			var mat: Material = m.surface_get_material(i)
			surf.append("%s:%d:%d" % [mat.resource_name if mat else "", m.surface_get_array_len(i), m.surface_get_array_index_len(i)])
		parts.append("%s|%s|%s" % [",".join(surf), m.get_aabb(), mi.transform])
	return str(";".join(parts).hash())


func _merge_traffic_parts() -> void:
	var body := _body as MeshInstance3D
	if body == null or _model.find_child("Wheel_F", true, false) != null:   # bikes: as built
		return
	var details := body.get_node_or_null("Details") as MeshInstance3D
	var mirrors := _model.find_child("Mirrors", true, false) as MeshInstance3D
	if details == null:
		return
	if not _merged.has(_model_id):
		# Lamp glow positions come from the original lamp surfaces.
		if not _lamp_cache.has(_model_id):
			_lamp_cache[_model_id] = {"tail": _lamp_centres(["Taillight"], true), "head": _lamp_centres(["Headlight"], false)}
		# Baked by tools/bake_merged_cars.gd (making the distance LODs takes
		# ~10 ms a model); used only if made from exactly these parts.
		var fp := merge_fingerprint(body, details, mirrors)
		var path := MERGED_DIR + _model_id + ".res"
		var baked: ArrayMesh = load(path) if not rebuild_merged and ResourceLoader.exists(path) else null
		if baked and baked.get_meta("fingerprint", "") == fp:
			_merged[_model_id] = {"mesh": baked}
		else:
			_merged[_model_id] = _build_merged(body, details, mirrors)
			if not _merged[_model_id].is_empty():
				(_merged[_model_id]["mesh"] as ArrayMesh).set_meta("fingerprint", fp)
	var entry: Dictionary = _merged[_model_id]
	if entry.is_empty():
		return
	# A car with a solid sun shadow needs no copy: _add_solid_sun_shadow() turned
	# its shadow casting off, which made it a second, visible body (18,000
	# triangles more for every traffic Vanta).
	if not _has_solid_sun_shadow():
		var shadow := MeshInstance3D.new()
		shadow.name = "BodyShadow"
		shadow.mesh = body.mesh
		shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		body.add_child(shadow)
	body.mesh = entry["mesh"]
	body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	details.get_parent().remove_child(details)
	details.free()
	if mirrors:
		mirrors.get_parent().remove_child(mirrors)
		mirrors.free()


## One surface per material from the body, details and mirrors (in the
## body's space). Returns {} when the parts can't be merged safely.
func _build_merged(body: MeshInstance3D, details: MeshInstance3D, mirrors: MeshInstance3D) -> Dictionary:
	var to_body := _relative_xform(body).affine_inverse()
	var groups := {}   # material name -> {"mat": Material, "parts": [[arrays, xform]]}
	var order: Array[String] = []
	for mi: MeshInstance3D in [body, details, mirrors]:
		if mi == null:
			continue
		var xf := to_body * _relative_xform(mi)
		for i in mi.mesh.get_surface_count():
			if mi.mesh.surface_get_primitive_type(i) != Mesh.PRIMITIVE_TRIANGLES:
				return {}
			var arr := mi.mesh.surface_get_arrays(i)
			for k in [Mesh.ARRAY_BONES, Mesh.ARRAY_WEIGHTS, Mesh.ARRAY_CUSTOM0, Mesh.ARRAY_CUSTOM1,
					Mesh.ARRAY_CUSTOM2, Mesh.ARRAY_CUSTOM3]:
				if arr[k] != null:
					return {}
			if (mi.mesh as ArrayMesh).get_blend_shape_count() > 0:
				return {}
			var mat := mi.mesh.surface_get_material(i)
			var key := mat.resource_name if mat else ""
			if key == "":
				return {}
			if not groups.has(key):
				groups[key] = {"mat": mat, "parts": []}
				order.append(key)
			groups[key]["parts"].append([arr, xf])
	var im := ImporterMesh.new()
	for key in order:
		var g: Dictionary = groups[key]
		im.add_surface(Mesh.PRIMITIVE_TRIANGLES, _concat_arrays(g["parts"]), [], {}, g["mat"], key)
	im.generate_lods(60.0, 25.0, [])
	return {"mesh": im.get_mesh()}


static func _concat_arrays(parts: Array) -> Array:
	var has := {}
	for p in parts:
		for k in [Mesh.ARRAY_NORMAL, Mesh.ARRAY_TANGENT, Mesh.ARRAY_COLOR, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_TEX_UV2]:
			if p[0][k] != null:
				has[k] = true
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var tans := PackedFloat32Array()
	var cols := PackedColorArray()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var idx := PackedInt32Array()
	for p in parts:
		var a: Array = p[0]
		var xf: Transform3D = p[1]
		var ident := xf.is_equal_approx(Transform3D.IDENTITY)
		var base := verts.size()
		var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var n := v.size()
		if ident:
			verts.append_array(v)
		else:
			for q in v:
				verts.append(xf * q)
		if has.has(Mesh.ARRAY_NORMAL):
			if a[Mesh.ARRAY_NORMAL] == null:
				for i in n:
					norms.append(Vector3.UP)
			elif ident:
				norms.append_array(a[Mesh.ARRAY_NORMAL])
			else:
				for q: Vector3 in a[Mesh.ARRAY_NORMAL]:
					norms.append((xf.basis * q).normalized())
		if has.has(Mesh.ARRAY_TANGENT):
			var t = a[Mesh.ARRAY_TANGENT]
			if t == null:
				for i in n:
					tans.append_array([1.0, 0.0, 0.0, 1.0])
			elif ident:
				tans.append_array(t)
			else:
				for i in n:
					var tv: Vector3 = (xf.basis * Vector3(t[i * 4], t[i * 4 + 1], t[i * 4 + 2])).normalized()
					tans.append_array([tv.x, tv.y, tv.z, t[i * 4 + 3]])
		if has.has(Mesh.ARRAY_COLOR):
			if a[Mesh.ARRAY_COLOR] == null:
				for i in n:
					cols.append(Color.WHITE)
			else:
				cols.append_array(a[Mesh.ARRAY_COLOR])
		if has.has(Mesh.ARRAY_TEX_UV):
			if a[Mesh.ARRAY_TEX_UV] == null:
				uv.resize(uv.size() + n)
			else:
				uv.append_array(a[Mesh.ARRAY_TEX_UV])
		if has.has(Mesh.ARRAY_TEX_UV2):
			if a[Mesh.ARRAY_TEX_UV2] == null:
				uv2.resize(uv2.size() + n)
			else:
				uv2.append_array(a[Mesh.ARRAY_TEX_UV2])
		if a[Mesh.ARRAY_INDEX] == null:
			for i in n:
				idx.append(base + i)
		else:
			for i: int in a[Mesh.ARRAY_INDEX]:
				idx.append(base + i)
	var out := []
	out.resize(Mesh.ARRAY_MAX)
	out[Mesh.ARRAY_VERTEX] = verts
	if has.has(Mesh.ARRAY_NORMAL):
		out[Mesh.ARRAY_NORMAL] = norms
	if has.has(Mesh.ARRAY_TANGENT):
		out[Mesh.ARRAY_TANGENT] = tans
	if has.has(Mesh.ARRAY_COLOR):
		out[Mesh.ARRAY_COLOR] = cols
	if has.has(Mesh.ARRAY_TEX_UV):
		out[Mesh.ARRAY_TEX_UV] = uv
	if has.has(Mesh.ARRAY_TEX_UV2):
		out[Mesh.ARRAY_TEX_UV2] = uv2
	out[Mesh.ARRAY_INDEX] = idx
	return out


## Where the tyres touch the road, in world space (skid marks, tyre smoke).
func wheel_points() -> Array:
	var out := []
	for w in _wheels:
		var n := w["node"] as Node3D
		var p := n.global_position
		out.append(Vector3(p.x, 0.0, p.z))
	return out


## The back tyres only (skid marks under braking): where they touch the road.
func rear_wheel_points() -> Array:
	var out := []
	for w in _wheels:
		if w["steer"]:
			continue
		var p := (w["node"] as Node3D).global_position
		out.append(Vector3(p.x, 0.0, p.z))
	return out


## Exhaust pipe tips in world space (exhaust haze); the rear centre if none.
func pipe_points() -> Array:
	var out := []
	for i in range(0, _flame_nodes.size(), 2):
		out.append(_flame_nodes[i].global_position)
	if out.is_empty() and _model:
		out.append(to_global(Vector3(0.0, 0.35, length * 0.5)))
	return out


## Over the engine (damage smoke): the front of the car, or the middle of a bike.
func bonnet_point() -> Vector3:
	return to_global(Vector3(0.0, 0.9, -length * (0.12 if is_bike else 0.32)))


## Exhaust flames (player car): crossed quads at each pipe, lit by
## exhaust_pop() and fading out in animate().
func _add_flames() -> void:
	_flames.clear()
	_flame_nodes.clear()
	_flame_base.clear()
	_flame_k = 0.0
	if not persistent_lights:   # the player's car only
		return
	var k := 0
	for mi in _model.find_children("Exhaust*", "MeshInstance3D", true, false):
		var box: AABB = _relative_xform(mi) * (mi as MeshInstance3D).get_aabb()
		var tip := Vector3(box.get_center().x, box.get_center().y, box.end.z)
		var m := ShaderMaterial.new()
		m.shader = FLAME_SHADER
		m.set_shader_parameter("seed", float(k))
		_flames.append(m)
		k += 1
		for roll in [0.0, PI / 2]:
			var q := MeshInstance3D.new()
			var mesh := QuadMesh.new()
			mesh.size = Vector2(0.26, 0.62)
			q.mesh = mesh
			q.material_override = m
			q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			# The quad's top edge (UV.y 0) at the pipe, the tip further back (+Z).
			q.transform = Transform3D(Basis(Vector3.BACK, roll) * Basis(Vector3.RIGHT, -PI / 2), tip + Vector3(0, 0, 0.3))
			_model.add_child(q)
			_flame_nodes.append(q)
			_flame_base.append(q.transform)


## Boost burning: a long orange-red exhaust flame stays lit.
func set_nitro(on: bool) -> void:
	for m in _flames:
		m.set_shader_parameter("nitro", 1.0 if on else 0.0)
	# Twice as long and a bit wider, still starting at the pipe.
	for i in _flame_nodes.size():
		var xf := _flame_base[i]
		if on:
			var half := 0.31   # half the quad's length (mesh 0.62)
			xf = Transform3D(xf.basis.scaled_local(Vector3(1.35, 2.0, 1.0)), xf.origin + Vector3(0, 0, half))
		_flame_nodes[i].transform = xf
	if on:
		_flame_k = maxf(_flame_k, 0.85 + 0.15 * randf())


## A pop (1.0) or a crackle (~0.4) from the exhaust.
## Real cars don't spit flames at every shift (playtest: the red flashes
## behind the car looked fake), so pops are heard, not seen; only nitro shows a flame.
func exhaust_pop(_strength: float) -> void:
	pass


## Patrol car: POLICE on both doors and a light that washes the road in
## red and blue as the bar flashes.
func _dress_police(aabb: AABB) -> void:
	_paint.set_shader_parameter("keep_texture", true)   # its own black-and-white livery
	for side in [-1.0, 1.0]:
		var l := Label3D.new()
		l.text = "POLICE"
		l.font = UiTheme.BOLD
		l.font_size = 64
		l.pixel_size = 0.0045
		l.outline_size = 0
		l.modulate = Color(0.03, 0.1, 0.4)
		l.position = Vector3(side * (aabb.end.x + 0.012), aabb.size.y * 0.5, 0.1)
		l.rotation.y = side * PI / 2
		_model.add_child(l)
	_siren = OmniLight3D.new()
	_siren.omni_range = 11.0
	_siren.light_energy = 2.5
	_siren.shadow_enabled = false
	_siren.position = Vector3(0, aabb.end.y + 0.4, 0)
	add_child(_siren)


## Flashes the light bars (shared by every patrol car): red, red, blue, blue.
func update_siren(t: float) -> void:
	if _siren == null:
		return
	var phase := fmod(t, 0.8)
	var red_on := phase < 0.4 and fmod(phase, 0.2) < 0.11
	var blue_on := phase >= 0.4 and fmod(phase, 0.2) < 0.11
	(shared_material("SirenRed") as StandardMaterial3D).emission_energy_multiplier = 9.0 if red_on else 0.6
	(shared_material("SirenBlue") as StandardMaterial3D).emission_energy_multiplier = 9.0 if blue_on else 0.6
	# Flashes by brightness, never by showing/hiding: a light that keeps
	# appearing makes OpenGL build shader versions on first sight (stalls).
	_siren.light_energy = 2.5 if (red_on or blue_on) else 0.0
	_siren.light_color = Color(1.0, 0.1, 0.05) if red_on else Color(0.15, 0.3, 1.0)


## A bike parked in the garage: rider off, side stand down, leaning on it.
func set_parked(on: bool) -> void:
	_parked = on
	if _stand:
		_stand.visible = on
	for r in _riders:
		r.visible = not on
	if on and is_bike:
		lean = PARKED_LEAN
		_model.transform = Transform3D(Basis(Vector3.BACK, -lean), Vector3.ZERO)


func paint_material() -> Material:
	return _paint


func set_paint(c: Color) -> void:
	_paint.set_shader_parameter("paint", c)
	# Stripes: white on darker paint, black on light paint.
	var lum := c.r * 0.3 + c.g * 0.59 + c.b * 0.11
	_paint.set_shader_parameter("stripe_color", Color(0.03, 0.03, 0.035) if lum > 0.55 else Color(0.95, 0.95, 0.94))


## Where a black-roof livery starts: just above the lowest window edge
## (mesh space, as the paint shader sees it). Once per model.
func _roof_line(id: String) -> float:
	if _roof_cache.has(id):
		return _roof_cache[id]
	var low := INF
	for mi in _model.find_children("*", "MeshInstance3D", true, false):
		var g := mi as MeshInstance3D
		for i in g.mesh.get_surface_count():
			var src := g.mesh.surface_get_material(i)
			if src == null or not (src.resource_name == "Glass" or src.resource_name == "GlassTint"):
				continue
			for v in g.mesh.surface_get_arrays(i)[Mesh.ARRAY_VERTEX]:
				low = minf(low, (v as Vector3).y)
	var y := low + 0.03 if low < INF else height * 0.74
	_roof_cache[id] = y
	return y


## Black roof / racing stripes (CarCatalog.LIVERIES); bikes have none.
func set_livery(index: int) -> void:
	var l: Array = CarCatalog.LIVERIES[clampi(index, 0, CarCatalog.LIVERIES.size() - 1)]
	_paint.set_shader_parameter("livery_roof", 0.0 if is_bike else l[1])
	_paint.set_shader_parameter("livery_stripes", 0.0 if is_bike else l[2])


## A garage finish (CarCatalog.FINISHES): gloss, metallic, matte, pearl.
func set_paint_finish(index: int) -> void:
	var f: Array = CarCatalog.FINISHES[clampi(index, 0, CarCatalog.FINISHES.size() - 1)]
	_paint.set_shader_parameter("metallic", f[1])
	_paint.set_shader_parameter("roughness", f[2])
	_paint.set_shader_parameter("reflect_mul", f[3])
	_paint.set_shader_parameter("pearl", f[4])


## Road dust on the paint and glass: 0 clean .. 1 dusty.
func set_dirt(amount: float) -> void:
	_paint.set_shader_parameter("dirt", clampf(amount, 0.0, 1.0))


## Solid (low metallic, a bit rougher) to metallic paint.
func set_finish(metal: float, rough: float) -> void:
	_paint.set_shader_parameter("metallic", metal)
	_paint.set_shader_parameter("roughness", rough)


func set_rim(index: int) -> void:
	var r: Array = CarCatalog.RIMS[clampi(index, 0, CarCatalog.RIMS.size() - 1)]
	_rim.albedo_color = r[1]
	_rim.metallic = r[2]
	_rim.roughness = r[3]
	_paint.set_shader_parameter("rim_color", r[1])
	_paint.set_shader_parameter("rim_metallic", r[2])
	_paint.set_shader_parameter("rim_roughness", r[3])


## Headlights for the player's car at night and in tunnels: two long main
## beams that light the road far ahead (playtest: "make sure I can see the
## road"), plus one wide low beam that floods the lanes just in front.
func set_headlights(on: bool) -> void:
	_head_target = 1.0 if on else 0.0
	if (on or persistent_lights) and _lights.is_empty():
		var y := 0.95 if is_bike else 0.68
		var z := -length * 0.5 + 0.1
		for side in ([0.0] if is_bike else [-1.0, 1.0]):
			var l := SpotLight3D.new()
			l.light_color = Color(1.0, 0.96, 0.88)
			# playtest: "at night I want the front lights on": on the dark wet
			# road the old 18 barely showed, so the beam is clearly lit now
			l.set_meta("energy", 44.0 if is_bike else 36.0)
			l.spot_range = 120.0
			l.spot_angle = 22.0
			l.spot_attenuation = 0.6
			l.shadow_enabled = false
			l.position = Vector3(side * width * 0.32, y, z)
			l.rotation.x = deg_to_rad(-2.2)
			l.light_cull_mask = BEAM_MASK
			add_child(l)
			_lights.append(l)
		var low := SpotLight3D.new()
		low.light_color = Color(1.0, 0.95, 0.86)
		low.set_meta("energy", 34.0)
		low.spot_range = 40.0
		low.spot_angle = 40.0
		low.spot_attenuation = 0.8
		low.shadow_enabled = false
		low.position = Vector3(0, y, z)
		low.rotation.x = deg_to_rad(-7.0)
		low.light_cull_mask = BEAM_MASK
		add_child(low)
		_lights.append(low)
		if persistent_lights:   # the player's car: a soft share of the beam for the cars ahead
			var tb := SpotLight3D.new()
			tb.light_color = Color(1.0, 0.96, 0.88)
			tb.set_meta("energy", 3.2)
			tb.spot_range = 90.0
			tb.spot_angle = 40.0
			tb.spot_attenuation = 1.2
			tb.shadow_enabled = false
			tb.position = Vector3(0, y, z)
			tb.rotation.x = deg_to_rad(-1.5)
			tb.light_cull_mask = TRAFFIC_LAYER
			add_child(tb)
			_lights.append(tb)
	if not persistent_lights:
		_head_k = _head_target   # traffic: no fade needed
	_apply_headlights()


func _apply_headlights() -> void:
	for l in _lights:
		l.visible = _head_k > 0.0 or _head_target > 0.0   # on from the first moment of the fade to its last
		l.light_energy = float(l.get_meta("energy", 1.0)) * _head_k
	if _textured:
		_paint.set_shader_parameter("head_glow", 0.1 + 3.9 * _head_k)


## Hides the car itself (cockpit view) but keeps its lights shining.
func set_body_visible(on: bool) -> void:
	if on == _body_shown:   # called every frame: only act on a change
		return
	_body_shown = on
	for c in get_children():
		if c is Light3D or (c is MeshInstance3D and _blinkers.has(c)):   # signals keep their own blink
			continue
		if c.has_meta("keep_in_cockpit"):   # the headlight pool still lights the road ahead
			continue
		if c is Node3D:
			(c as Node3D).visible = on and (_wet_on or not (c as Node).is_in_group("wet_glow"))
var _body_shown := true


## Night: a soft warm light above and behind the car, like passing under
## street lamps, so the player's car doesn't vanish into the dark.
func set_fill_light(on: bool) -> void:
	if on and _fill == null:
		_fill = OmniLight3D.new()
		_fill.light_color = Color(1.0, 0.82, 0.62)
		_fill.light_energy = 1.6
		_fill.omni_range = 9.0
		_fill.omni_attenuation = 1.2
		_fill.shadow_enabled = false
		_fill.light_specular = 0.15   # a soft wash, not a white spot on the tail
		add_child(_fill)
	if _fill:
		_fill.position = Vector3(0, height + 2.6, length * 0.5 + 2.0)
		_fill.visible = on


## Writes the player's own text on both number plates: a clean plate face
## goes over the modelled one (which carries fake characters) with the
## text on top. The plates ride on their mesh, so they follow body roll.
func set_plate(text: String) -> void:
	if _plates.is_empty():
		_build_plates()
	for l in _plates:
		l.text = text
		var px := l.font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, l.font_size).x
		var w: float = l.get_meta("w")
		var h: float = l.get_meta("h")
		l.pixel_size = minf(h * 0.8 / l.font_size, w * 0.9 / maxf(px, 1.0))


func _build_plates() -> void:
	for mi in _model.find_children("*", "MeshInstance3D", true, false):
		var mesh: Mesh = (mi as MeshInstance3D).mesh
		for i in mesh.get_surface_count():
			var m := mesh.surface_get_material(i)
			if m == null or m.resource_name != "Plate":
				continue
			var verts: PackedVector3Array = mesh.surface_get_arrays(i)[Mesh.ARRAY_VERTEX]
			for rear in [true, false]:  # rear plate sits at +z, front at -z
				var box := AABB()
				var first := true
				for v in verts:
					if (v.z > 0.0) != rear:
						continue
					box = AABB(v, Vector3.ZERO) if first else box.expand(v)
					first = false
				if not first:
					_add_plate(mi, box, rear)


func _add_plate(parent: Node3D, box: AABB, rear: bool) -> void:
	var c := box.get_center()
	var out := 1.0 if rear else -1.0
	var face := (box.end.z if rear else box.position.z) + out * 0.006
	var q := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(box.size.x, box.size.y)
	q.mesh = qm
	q.material_override = shared_material("Plate")
	q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	q.position = Vector3(c.x, c.y, face)
	q.rotation.y = 0.0 if rear else PI
	parent.add_child(q)
	# Blue band on the left, like a European plate.
	var bw := box.size.x * 0.09
	var side := 1.0 if rear else -1.0  # the viewer's left is -x behind the car, +x in front
	var band := MeshInstance3D.new()
	var bm := QuadMesh.new()
	bm.size = Vector2(bw, box.size.y)
	band.mesh = bm
	band.material_override = _band_material()
	band.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	band.position = Vector3(c.x - side * (box.size.x - bw) * 0.5, c.y, face + out * 0.0015)
	band.rotation.y = q.rotation.y
	parent.add_child(band)
	var l := Label3D.new()
	l.font = UiTheme.BOLD
	l.font_size = 96
	l.outline_size = 0
	l.modulate = Color(0.05, 0.06, 0.09)
	l.alpha_cut = Label3D.ALPHA_CUT_DISCARD
	l.position = Vector3(c.x + side * bw * 0.5, c.y, face + out * 0.003)
	l.rotation.y = 0.0 if rear else PI
	l.set_meta("w", box.size.x - bw)
	l.set_meta("h", box.size.y)
	parent.add_child(l)
	_plates.append(l)


static func _band_material() -> Material:
	if not _shared.has("PlateBand"):
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.0, 0.2, 0.6)
		m.roughness = 0.4
		_shared["PlateBand"] = m
	return _shared["PlateBand"]


## Lamp flares on traffic (shaders/lamp_flare.gdshader): tail lamps always
## (running lights, so cars far ahead show as red dots), headlamps at night.
## One mesh per car; lamp centres come from the model's lamp surfaces.
static var _lamp_cache: Dictionary = {}
var _flare: MeshInstance3D
var _head_flare: MeshInstance3D
func _add_flares() -> void:
	_flare = null
	_head_flare = null
	if persistent_lights or _model_id.ends_with("_wreck"):
		return
	if not _lamp_cache.has(_model_id):
		_lamp_cache[_model_id] = {"tail": _lamp_centres(["Taillight"], true), "head": _lamp_centres(["Headlight"], false)}
	var lamps: Dictionary = _lamp_cache[_model_id]
	if not _shared.has("FlareTail"):
		for k in ["FlareTail", "FlareBrake", "FlareHead"]:
			var m := ShaderMaterial.new()
			m.shader = preload("res://shaders/lamp_flare.gdshader")
			_shared[k] = m
		(_shared["FlareHead"] as ShaderMaterial).set_shader_parameter("color", Color(1.0, 0.95, 0.85))
		(_shared["FlareBrake"] as ShaderMaterial).set_shader_parameter("size", 0.22)
		_apply_flare_light()
	_flare = _flare_mesh(lamps["tail"], "FlareTail")
	_head_flare = _flare_mesh(lamps["head"], "FlareHead")
	if _head_flare:
		_head_flare.add_to_group("head_flare")
		_head_flare.visible = _night_on


func _flare_mesh(centres: PackedVector3Array, mat: String) -> MeshInstance3D:
	if centres.is_empty():
		return null
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for c in centres:
		for uv in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, -1), Vector2(1, 1), Vector2(-1, 1)]:
			st.set_uv(uv)
			st.add_vertex(c)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = _shared[mat]
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.extra_cull_margin = 2.0   # the quads are built in the shader, around points
	_model.add_child(mi)
	return mi


## Left and right lamp centres (bikes: one) from the surfaces with these
## materials, at the rear-most (tail) or front-most (head) face.
func _lamp_centres(mats: Array, rear: bool) -> PackedVector3Array:
	var sums := {-1: Vector3.ZERO, 1: Vector3.ZERO}
	var counts := {-1: 0, 1: 0}
	var edge := -1e9 if rear else 1e9
	for mi in _model.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		var xf := _relative_xform(m)
		for i in m.mesh.get_surface_count():
			var src := m.mesh.surface_get_material(i)
			if src == null or not mats.has(src.resource_name):
				continue
			var verts: PackedVector3Array = m.mesh.surface_get_arrays(i)[Mesh.ARRAY_VERTEX]
			for v0 in verts:
				var v: Vector3 = xf * v0
				var sd := 1 if v.x >= 0.0 else -1
				sums[sd] += v
				counts[sd] += 1
				edge = maxf(edge, v.z) if rear else minf(edge, v.z)
	var out := PackedVector3Array()
	if is_bike:
		var n: int = counts[-1] + counts[1]
		if n > 0:
			var c: Vector3 = (sums[-1] + sums[1]) / float(n)
			out.append(Vector3(c.x, c.y, edge))
		return out
	for sd in [-1, 1]:
		if counts[sd] > 0:
			var c: Vector3 = sums[sd] / float(counts[sd])
			out.append(Vector3(c.x, c.y, edge))
	return out


static var _night_on := false
static func _apply_flare_light() -> void:
	if not _shared.has("FlareTail"):
		return
	(_shared["FlareTail"] as ShaderMaterial).set_shader_parameter("energy", 1.6 if _night_on else 0.9)
	(_shared["FlareBrake"] as ShaderMaterial).set_shader_parameter("energy", 4.0 if _night_on else 2.6)
	(_shared["FlareHead"] as ShaderMaterial).set_shader_parameter("energy", 1.4)
	# At night a dark car close ahead is just its lamps: keep their glow on nearer.
	for k in ["FlareTail", "FlareBrake"]:
		(_shared[k] as ShaderMaterial).set_shader_parameter("near_from", 4.0 if _night_on else 14.0)


## Night makes every car's lamps glow brighter (shared materials).
static func set_night(on: bool) -> void:
	_night_on = on
	_apply_flare_light()
	var tree := Engine.get_main_loop() as SceneTree
	if tree:
		tree.call_group("head_flare", "set_visible", on)
	(shared_material("Headlight") as StandardMaterial3D).emission_energy_multiplier = 5.0 if on else 2.6
	# Lit in daylight too (running lights): red points that pick out the cars ahead.
	(shared_material("TailOff") as StandardMaterial3D).emission_energy_multiplier = 1.6 if on else 2.6   # dim at night: the brake lamps stand out
	(shared_material("TailOn") as StandardMaterial3D).emission_energy_multiplier = 14.0 if on else 12.0
	(shared_material("TailLens") as StandardMaterial3D).emission_energy_multiplier = 0.8 if on else 0.25


## Performance (each car is ~36 separate draws, plus its shadow pass):
## - only the body and its rounded panels cast sun shadows; wheels, trim,
##   lights and plates sit inside that shadow anyway;
## - wheels stop drawing beyond 45 m on cars (hidden under the body from
##   behind; bikes keep them to 140 m), exhausts beyond 30 m.
## Engine-side visibility ranges: no per-frame script cost.
func _optimise_parts() -> void:
	for mi in _model.find_children("*", "MeshInstance3D", true, false):
		var g := mi as MeshInstance3D
		var n := str(g.name)
		# bikes cast no sun shadow at all: the thin bike and rider made a
		# ragged black blob beside it (playtest); the contact shade stays
		if is_bike or not (n.begins_with("Body") or n.begins_with("Rounded")):
			g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if n.begins_with("Wheel"):
			g.visibility_range_end = 140.0 if is_bike else 45.0
			g.visibility_range_end_margin = 5.0
		elif n.begins_with("Exhaust"):
			g.visibility_range_end = 30.0
		elif n.begins_with("Interior"):   # only seen up close, through the tinted glass
			g.visibility_range_end = 40.0
			g.visibility_range_end_margin = 4.0


func _apply_materials(n: Node) -> void:
	if n is MeshInstance3D:
		var mi := n as MeshInstance3D
		for i in mi.mesh.get_surface_count():
			var src := mi.mesh.surface_get_material(i)
			var key := src.resource_name if src else ""
			match key:
				"Paint":
					mi.set_surface_override_material(i, _paint)
				"PaintTex":   # textured model: one material for body and wheels
					if not _textured:
						_textured = true
						_paint.set_shader_parameter("textured", true)
						_paint.set_shader_parameter("base_tex", (src as BaseMaterial3D).albedo_texture)
						_paint.set_shader_parameter("mask_tex", load("res://assets/vehicles/%s_mask.png" % _model_id))
						var nmap := "res://assets/vehicles/%s_normal.png" % _model_id
						if _model_id in CLEAN_PAINT:
							_paint.set_shader_parameter("clean_paint", true)
						elif ResourceLoader.exists(nmap):   # surface detail (player cars)
							_paint.set_shader_parameter("normal_tex", load(nmap))
							_paint.set_shader_parameter("has_normal_tex", true)
						_paint.set_shader_parameter("tail_glow", 0.6)
						_paint.set_shader_parameter("head_glow", 0.1)   # lights off: a lens, not a lamp
					mi.set_surface_override_material(i, _paint)
				"Taillight":
					mi.set_surface_override_material(i, shared_material("TailOff"))
					_tail_slots.append([mi, i])
				"BrakeLight":   # third brake light: a dark red lens until the brakes go on
					mi.set_surface_override_material(i, shared_material("Brake3Off"))
					_brake3_slots.append([mi, i])
				"Rim":
					mi.set_surface_override_material(i, _rim)
				"Glass", "GlassTint", "Interior", "Trim", "Grille", "Reflector", "Chrome", "Tire", "TireTex", "Headlight", "TailLens", "Plate", "Gloss", "Caliper", "SirenRed", \
						"SirenBlue", "Cracked":
					mi.set_surface_override_material(i, shared_material(key))
	for c in n.get_children():
		_apply_materials(c)


func _mesh_aabb(n: Node3D) -> AABB:
	var out := AABB()
	var first := true
	for mi in [n] + n.find_children("*", "MeshInstance3D", true, false):
		if not (mi is MeshInstance3D):
			continue
		var box: AABB = _relative_xform(mi) * (mi as MeshInstance3D).get_aabb()
		out = box if first else out.merge(box)
		first = false
	return out


func _relative_xform(n: Node3D) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var cur: Node = n
	while cur and cur != _model:
		xf = (cur as Node3D).transform * xf
		cur = cur.get_parent()
	return xf


## A car-shaped soft shade (white, alpha = shade): even under the body,
## fading over the outer part to nothing at the edge.
static func _box_shadow_texture() -> ImageTexture:
	var w := 64
	var h := 128
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for y in h:
		var v := absf((y + 0.5) / h * 2.0 - 1.0)
		for x in w:
			var u := absf((x + 0.5) / w * 2.0 - 1.0)
			var a := (1.0 - smoothstep(0.62, 1.0, u)) * (1.0 - smoothstep(0.8, 1.0, v))
			img.set_pixel(x, y, Color(1, 1, 1, a))
	return ImageTexture.create_from_image(img)


## The bike contact shadow (white, alpha = shade): across u, along v.
static func _bike_shadow_texture() -> ImageTexture:
	var w := 32
	var h := 128
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for y in h:
		var v := (y + 0.5) / h * 2.0 - 1.0
		for x in w:
			var u := (x + 0.5) / w * 2.0 - 1.0
			# the body between the wheels: a narrow strip, thinning to the ends
			var strip := (1.0 - smoothstep(0.25, 0.9, absf(u) * (1.0 + 0.6 * absf(v)))) \
					* (1.0 - smoothstep(0.7, 0.98, absf(v))) * 0.5
			# the tyres' contact patches (wheels about two thirds of the way out)
			var patch := 0.0
			for c in [-0.66, 0.66]:
				patch = maxf(patch, exp(-pow((v - c) / 0.16, 2.0) - pow(u / 0.32, 2.0)))
			img.set_pixel(x, y, Color(1, 1, 1, clampf(strip + patch * 0.75, 0.0, 1.0)))
	return ImageTexture.create_from_image(img)


func _has_solid_sun_shadow() -> bool:
	return _model_id.trim_prefix("tr_") in WIDE_SHADE


## Vanta's own sun shadow was full of gaps and thin streaks (curved-in sides,
## the rear wing on two posts). Its body casts none; an invisible solid block
## the size of the body casts a filled one instead. The wheels still cast theirs.
func _add_solid_sun_shadow() -> void:
	for mi in _model.find_children("*", "MeshInstance3D", true, false):
		if not String(mi.name).begins_with("Wheel") and not String(mi.get_parent().name).begins_with("Wheel"):
			(mi as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var block := MeshInstance3D.new()
	block.name = "SolidShadow"
	var box := BoxMesh.new()
	# narrower and lower than the body, so it never shades the paint itself
	var h := height * 0.36
	box.size = Vector3(width * 0.82, h, length * 0.9)
	block.mesh = box
	block.position.y = 0.18 + h * 0.5
	block.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	add_child(block)
	_extras.append(block)


func _add_shadow() -> void:
	var q := MeshInstance3D.new()
	var mesh := QuadMesh.new()
	# contact shadow: the dark under the body itself (the sun shadow does the rest),
	# not a halo round the car
	mesh.size = Vector2(width + 0.12, length + 0.25)
	q.material_override = shared_material("Shadow")
	if _has_solid_sun_shadow():
		# Tucked-in lower sides: the sun shadow falls under the car, so it
		# looked to float beside the others. A car-shaped soft shade that
		# reaches just past the sills, as theirs does.
		mesh.size = Vector2(width + 0.7, length + 0.35)
		if not _shared.has("ShadowWide"):
			var mw := (shared_material("Shadow") as BaseMaterial3D).duplicate() as BaseMaterial3D
			mw.albedo_color = Color(0, 0, 0, 0.66)
			mw.albedo_texture = _box_shadow_texture()
			_shared["ShadowWide"] = mw
		q.material_override = _shared["ShadowWide"]
		_add_solid_sun_shadow()
	if is_bike:
		# A bike's own shape, not a round blob: a slim strip along the bike,
		# darkest where the two tyres meet the road, soft tapered ends.
		mesh.size = Vector2(0.72, length * 1.05)
		if not _shared.has("ShadowBike"):
			var mb := (shared_material("Shadow") as BaseMaterial3D).duplicate() as BaseMaterial3D
			mb.albedo_color = Color(0, 0, 0, 0.85)
			mb.albedo_texture = _bike_shadow_texture()
			_shared["ShadowBike"] = mb
		q.material_override = _shared["ShadowBike"]
	q.mesh = mesh
	q.rotation.x = -PI / 2
	q.position.y = 0.06  # high enough not to flicker against the road far away
	q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Far away it is a few pixels wide and the closest thing to z-fighting in
	# the scene (6 cm over the road): fade it out instead.
	q.visibility_range_end = 150.0
	q.visibility_range_end_margin = 30.0
	q.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	add_child(q)
	_extras.append(q)


## Night, wet road: the tail lamps' red reflection, a quad on the road behind
## the car (shaders/wet_glow.gdshader). Hidden by day and in the garage.
func _add_wet_glow() -> void:
	if not _shared.has("WetGlow"):
		var m := ShaderMaterial.new()
		m.shader = preload("res://shaders/wet_glow.gdshader")
		_shared["WetGlow"] = m
		var mb := m.duplicate() as ShaderMaterial   # bikes: one lamp in the middle
		mb.set_shader_parameter("lamp_u", 0.0)
		mb.set_shader_parameter("lamp_w", 0.12)
		_shared["WetGlowBike"] = mb
	# Not behind the player's own car: right under the camera the flat
	# streak read as a red glow painted on the road (playtest).
	if not persistent_lights:
		_add_tail_streak()
	# ...and the pool of light the headlights throw on the road ahead. The
	# player's low beams are lit in the road shader instead (player_beam:
	# real light on the surface; the flat patch looked like fog).
	if not persistent_lights:
		_add_head_pool()


func _add_tail_streak() -> void:
	var q := MeshInstance3D.new()
	var mesh := QuadMesh.new()
	var reach := 4.0
	mesh.size = Vector2(maxf(width, 0.9) * 1.25, reach)
	q.mesh = mesh
	q.material_override = _shared["WetGlowBike" if is_bike else "WetGlow"]
	q.rotation.x = -PI / 2
	# QuadMesh UV.y runs from -z to +z once laid flat: bumper end first.
	q.position = Vector3(0.0, 0.065, length * 0.5 - 0.3 + reach * 0.5)
	q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	q.visibility_range_end = 160.0
	q.visible = _wet_on
	q.add_to_group("wet_glow")
	add_child(q)
	_extras.append(q)


func _add_head_pool() -> void:
	if not _shared.has("HeadPool"):
		var hp := ShaderMaterial.new()
		hp.shader = preload("res://shaders/head_pool.gdshader")
		_shared["HeadPool"] = hp
		var hb := hp.duplicate() as ShaderMaterial
		hb.set_shader_parameter("lamp_u", 0.0)
		hb.set_shader_parameter("energy", 0.4)
		_shared["HeadPoolBike"] = hb
	var f := MeshInstance3D.new()
	var fm := QuadMesh.new()
	var throw := 14.0
	fm.size = Vector2(maxf(width, 0.9) * 3.0, throw)
	f.mesh = fm
	f.material_override = _shared["HeadPoolBike" if is_bike else "HeadPool"]
	f.rotation.x = PI / 2   # flat, UV.y = 0 at the bumper end (+z side of the quad)
	f.position = Vector3(0.0, 0.07, -length * 0.5 + 0.2 - throw * 0.5)
	f.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	f.visibility_range_end = 160.0
	f.visible = _wet_on
	f.add_to_group("wet_glow")
	add_child(f)
	_extras.append(f)


## Turns the wet-road tail-lamp reflections on (night drive) or off.
static func set_wet(tree: SceneTree, on: bool) -> void:
	_wet_on = on
	tree.call_group("wet_glow", "set_visible", on)


func _add_blinkers(aabb: AABB) -> void:
	var box := BoxMesh.new()
	box.size = Vector3(0.12, 0.07, 0.05)
	var y := aabb.position.y + aabb.size.y * (0.42 if height > 2.2 else 0.56)
	var half := width * 0.5 - 0.1
	if is_bike:  # small stalks either side of the lamp and the tail
		y = 0.85
		half = 0.15
	for side in [-1.0, 1.0]:
		for end in [-1.0, 1.0]:  # -1 front (-z), +1 rear (+z)
			var b := MeshInstance3D.new()
			b.mesh = box
			b.material_override = shared_material("Blinker")
			b.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			b.position = Vector3(side * half, y,
					(aabb.end.z - 0.02) if end > 0 else (aabb.position.z + 0.06))
			b.set_meta("side", side)
			b.visible = false
			add_child(b)
			_blinkers.append(b)


var _brake_lamp: Light3D
func set_brake(on: bool) -> void:
	if on == _braking:
		return
	_braking = on
	var m: Material = _tail_mat if (persistent_lights and _tail_mat) else shared_material("TailOn" if on else "TailOff")
	if _textured:
		_paint.set_shader_parameter("tail_glow", 2.4 if on else 0.6)   # stronger washes out to white
	for slot in _tail_slots:
		(slot[0] as MeshInstance3D).set_surface_override_material(slot[1], m)
	var m3 := shared_material("Brake3On" if on else "Brake3Off")
	for slot in _brake3_slots:
		(slot[0] as MeshInstance3D).set_surface_override_material(slot[1], m3)
	if _flare:
		_flare.material_override = _shared["FlareBrake" if on else "FlareTail"]
	if persistent_lights:
		# The player's brake lamps really light the road and bumper behind
		# them red (a light, not a painted glow); strongest in the dark.
		# A spot at the bumper aimed back and down: it reddens the road behind,
		# never the car's own tail (an omni there left a pink spot on the bumper).
		if _brake_lamp == null:
			var sl := SpotLight3D.new()
			sl.light_color = Color(1.0, 0.08, 0.04)
			sl.spot_range = 6.0
			sl.spot_angle = 55.0
			sl.spot_attenuation = 1.2
			sl.shadow_enabled = false
			sl.light_specular = 0.0
			_brake_lamp = sl
			add_child(_brake_lamp)
		_brake_lamp.transform = Transform3D(Basis.looking_at(Vector3(0.0, -0.8, 1.0)),
				Vector3(0.0, 0.55, length * 0.5 + 0.15))
		_brake_lamp.light_energy = (1.3 if _night_on else 0.3) if on else 0.0
		_brake_lamp.visible = on


## dir: -1 left, 1 right, 0 off, 2 hazard lights (both sides).
## Traffic: small indicator lamps. The player's car blinks its own tail
## lamp on that side amber (playtest: no separate yellow boxes).
func set_blinker(dir: int, dt: float) -> void:
	if dir != 0 and _blink_dir == 0:
		_blink_clock = 0.0   # a fresh signal starts lit
	_blink_dir = dir
	_blink_clock += dt
	var lit := dir != 0 and fmod(_blink_clock, 0.7) < 0.38
	for b in _blinkers:
		b.visible = lit and (dir == 2 or signf(b.get_meta("side")) == float(dir))
	if persistent_lights:
		_update_tail_lamps(((3.0 if is_bike else float(dir)) if lit else 0.0))   # a bike has one lamp


var _blink_dir := 0
var _tail_mat: ShaderMaterial
var _lens_mat: ShaderMaterial
var _tail_mat_on := false
func _update_tail_lamps(blink: float) -> void:
	if _tail_mat == null:
		_tail_mat = ShaderMaterial.new()
		_tail_mat.shader = preload("res://shaders/tail_lamp.gdshader")
		_lens_mat = ShaderMaterial.new()   # the lamp's inner lens: the part you mostly see
		_lens_mat.shader = _tail_mat.shader
		_lens_mat.set_shader_parameter("off_albedo", Color(0.18, 0.01, 0.01))
		_lens_mat.set_shader_parameter("amber", 2.0)
	if not _tail_mat_on:
		_tail_mat_on = true
		for slot in _tail_slots:
			(slot[0] as MeshInstance3D).set_surface_override_material(slot[1], _tail_mat)
		for mi in _model.find_children("*", "MeshInstance3D", true, false):
			var g := mi as MeshInstance3D
			for i in g.mesh.get_surface_count():
				var src := g.mesh.surface_get_material(i)
				if src and src.resource_name == "TailLens":
					g.set_surface_override_material(i, _lens_mat)
	_tail_mat.set_shader_parameter("glow", (2.4 if _night_on else 3.0) if _braking else (1.6 if _night_on else 2.6))
	_lens_mat.set_shader_parameter("glow", 1.05 if _braking else (0.45 if _night_on else 0.2))   # brighter red goes peach on screen
	_tail_mat.set_shader_parameter("blink_side", blink)
	_lens_mat.set_shader_parameter("blink_side", blink)
	if _textured:
		_paint.set_shader_parameter("blink_side", blink)


## speed m/s, steer radians for front wheels, roll/pitch radians for body.
func animate(dt: float, speed: float, steer: float, roll: float, pitch: float) -> void:
	if persistent_lights and _head_k != _head_target:   # headlights fade on and off
		_head_k = move_toward(_head_k, _head_target, dt * 4.0)
		_apply_headlights()
	_spin = fmod(_spin + speed * dt / wheel_radius, TAU)
	if not _flames.is_empty() and _flame_k > 0.0:
		_flame_k = maxf(0.0, _flame_k - dt * 9.0)
		for m in _flames:
			m.set_shader_parameter("flame", _flame_k)
	# Wheels stop drawing at 45-50 m (bikes 140-145 m): beyond that, turning
	# them only costs CPU. The spin angle keeps counting, so they are right
	# again the moment they come into view.
	var wheels_seen := not view_z_set or absf(global_position.z - view_z) < (150.0 if is_bike else 55.0)
	for w in (_wheels if wheels_seen else []):
		var base: Transform3D = w["base"]
		var yaw := steer if w["steer"] else 0.0
		var b := Basis(Vector3.UP, yaw) * base.basis * Basis(Vector3.RIGHT, _spin * float(w["sign"]))
		(w["node"] as Node3D).transform = Transform3D(b, base.origin)
	if is_bike:
		# The whole bike leans about the tyre contact line: into the turn,
		# much further than a car's body rolls out of it.
		# a gentle lean, eased in (playtest: the bike swung too much)
		var want := PARKED_LEAN if _parked else clampf(roll * 2.5, -0.1, 0.1)
		lean = lerpf(lean, want, 1.0 - exp((4.0 if _parked else 3.5) * -dt))
		_model.transform = Transform3D(Basis(Vector3.BACK, -lean) * Basis(Vector3.RIGHT, pitch * 0.4), Vector3.ZERO)
		return
	if _body:
		var pivot := Vector3(0, 0.55, 0)
		var rot := Basis.from_euler(Vector3(pitch, 0, roll))
		var t := Transform3D(Basis.IDENTITY, pivot) * Transform3D(rot, Vector3.ZERO) \
				* Transform3D(Basis.IDENTITY, -pivot)
		_body.transform = t * _body_base
		for sw in _sway:   # the windows and mirrors move with the body, as one car
			if is_instance_valid(sw[0]):
				(sw[0] as Node3D).transform = t * (sw[1] as Transform3D)
