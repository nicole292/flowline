class_name Cockpit
extends Node3D
## Driver's-eye view: what you see from the seat with your hands on the
## controls. The interiors are modelled in Blender (tools/blender/build_cars.py
## COCKPITS) around the eye at the origin and parented to the camera. Cars
## get a dashboard, bonnet, pillars and a leather wheel held at quarter to
## three; bikes the yokes, clip-ons, clocks, tank and screen. The wheel or bars
## turn with the steering and the forearms stretch from the shoulders to the
## wrists (Wrist_L / Wrist_R in the model).

const WHEEL_TURN := 1.6   ## wheel rotation (radians) at full steering lock
const BAR_TURN := 0.22    ## handlebar yaw at full lock
## Skin tones for the driver's bare hands (setting "skin").
const SKIN := {"light": Color(0.87, 0.69, 0.58), "medium": Color(0.76, 0.56, 0.42),
		"tan": Color(0.64, 0.44, 0.3), "brown": Color(0.45, 0.29, 0.19), "dark": Color(0.27, 0.17, 0.11)}

var bike := false

var _model: Node3D
var _wheel: Node3D        # SteerWheel (car) or Bars (bike)
var _wrists: Array[Node3D] = []
var _shoulders: Array[Vector3] = []
var _arms: Array[MeshInstance3D] = []
var _skin := StandardMaterial3D.new()
## Rear-view mirror: a small camera looking backwards renders into a
## viewport shown on the modelled mirror glass (only while this view is on).
const LAYER := 2           ## the cockpit's own render layer; the mirror camera skips it
var _mirror_vp: SubViewport
## Driver's wing mirror (left): its own small camera at the glass, looking
## back and a little outward like real glass. It and the rear-view mirror
## take turns (each refreshes 30 times a second): same cost as before.
var _side_vp: SubViewport
var _side_cam: Camera3D
var _side_glass := Transform3D()   # in cockpit space: where the glass is, facing the driver
var _mirror_cam: Camera3D
var _mirror_mat: StandardMaterial3D
var _mirrors: Array[MeshInstance3D] = []
## The wheel turns like a real one: it eases towards the steering with a
## little momentum instead of snapping (arrow buttons are on/off).
var _wheel_angle := 0.0
var _wheel_vel := 0.0
const WHEEL_SMOOTH := 14.0   ## spring rate (1/s); higher = snappier
## Live instruments: needles on both dials and the gear/speed screen.
var _needle_v := [0.0, 0.0]   # smoothed rev and speed for the dials
var _marker := Color(1.0, 0.35, 0.12)   ## needle colour: the wheel's top marker (material "Caliper")
## Slow device (graphics lowered): the mirror refreshes every other frame.
var low_cost := false
## Safe graphics: the wing mirror shows a slice of the rear-view picture
## instead of rendering its own camera.
var side_mirror_live := true:
	set(v):
		side_mirror_live = v
		_set_left_mirror_source()
var _left_mirror_mat: StandardMaterial3D
var _mirror_tick := 0


## Rebuilds the rig for a car or a bike, painted like the vehicle. Each
## player car has its own interior (cockpit_<id>.glb); others use cockpit_car.
func build(is_bike: bool, paint: Material, id := "") -> void:
	if _model:
		_model.queue_free()
	for a in _arms:
		a.queue_free()
	_arms.clear()
	_wrists.clear()
	bike = is_bike
	var path := "res://assets/vehicles/cockpit_%s.glb" % ("bike" if bike else "car")
	var own := "res://assets/vehicles/cockpit_%s.glb" % id
	if not bike and id != "" and ResourceLoader.exists(own):
		path = own
	StartupLog.mark("  cockpit: loading %s" % path.get_file())
	_model = (load(path) as PackedScene).instantiate()
	add_child(_model)
	StartupLog.mark("  cockpit: model placed, painting")
	# A rider's eye sits low behind the screen: lift the bars into view.
	_model.position = Vector3(0, 0.1, 0.04) if bike else Vector3.ZERO
	_paint(_model, paint)
	_wheel = _model.find_child("Bars" if bike else "SteerWheel", true, false)
	for w in ["Wrist_L", "Wrist_R"]:
		_wrists.append(_model.find_child(w, true, false))
	# Shoulders sit just below and either side of the eye, out of view.
	if bike:
		_shoulders = [Vector3(-0.24, -0.42, 0.12), Vector3(0.24, -0.42, 0.12)]
	else:
		_shoulders = [Vector3(-0.25, -0.56, 0.14), Vector3(0.25, -0.56, 0.14)]
	var sleeve := StandardMaterial3D.new()
	sleeve.albedo_color = Color(0.05, 0.05, 0.06) if bike else Color(0.1, 0.13, 0.2)
	sleeve.roughness = 0.6 if bike else 0.9
	for i in 2:
		var arm := MeshInstance3D.new()
		var c := CapsuleMesh.new()
		c.radius = 0.048 if bike else 0.045
		c.height = 1.0   # stretched by scaling each frame (rebuilding the mesh every frame stuttered)
		c.radial_segments = 16
		c.rings = 6
		arm.mesh = c
		arm.material_override = sleeve
		arm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(arm)
		_arms.append(arm)
	StartupLog.mark("  cockpit: arms made, cabin shade and fill light")
	if not bike:
		_add_cabin_shade()
	_add_fill()
	for a in _arms:
		a.layers = LAYER
	StartupLog.mark("  cockpit: mirrors")
	_build_mirrors()
	StartupLog.mark("  cockpit: display and gauges")
	_build_instruments()
	StartupLog.mark("  cockpit: display done")
	_wheel_angle = 0.0
	_wheel_vel = 0.0
	update(0.0)


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED and _mirror_vp and not is_visible_in_tree():
		_mirror_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
		if _side_vp:
			_side_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED


const WARM_LAYER := 1 << 19   ## render layer of the stand-ins below: only their own lamps light them


## Small stand-ins with every kind of surface the cockpits use, for the shader
## warm-up on OpenGL (game.gd). The rig itself is only loaded when the view is
## first used; without these the first look from the seat built about 50 shader
## versions at once and froze the race for seconds on a fresh install. A shader
## depends on a material's switches, not on its colours or pictures, so no
## model and no texture is needed (tests/test_cockpit_warm_up.gd compares the
## switches with the real cockpits). Keep the materials: with them stay the shaders.
static func warm_up_materials(for_bike: bool) -> Array[Material]:
	var out: Array[Material] = []
	var looks := [
			{},
			{"cull_mode": BaseMaterial3D.CULL_DISABLED},
			{"cull_mode": BaseMaterial3D.CULL_DISABLED, "emission_enabled": true},
			{"rim_enabled": true},   # the driver's skin
			{"cull_mode": BaseMaterial3D.CULL_DISABLED, "normal_enabled": true, "uv1_triplanar": true,   # leather, fabric
				"texture_filter": BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC},
			{"shading_mode": BaseMaterial3D.SHADING_MODE_UNSHADED},
			{"cull_mode": BaseMaterial3D.CULL_DISABLED, "shading_mode": BaseMaterial3D.SHADING_MODE_UNSHADED}]   # mirrors
	if for_bike:   # the screen
		looks.append({"cull_mode": BaseMaterial3D.CULL_DISABLED, "transparency": BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS})
	else:   # carbon
		looks.append({"clearcoat_enabled": true, "normal_enabled": true, "uv1_triplanar": true,
				"texture_filter": BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC})
	for look: Dictionary in looks:
		var m := StandardMaterial3D.new()
		for k in look:
			m.set(k, look[k])
		out.append(m)
	for s in [] if for_bike else [preload("res://shaders/cockpit_cluster.gdshader"), preload("res://shaders/cockpit_nav.gdshader")]:
		var sm := ShaderMaterial.new()
		sm.shader = s
		out.append(sm)
	return out


static func warm_up_stand_ins(materials: Array[Material], with_text: bool) -> Node3D:
	var root := Node3D.new()
	var box := BoxMesh.new()
	box.size = Vector3.ONE * 0.1
	for i in materials.size():
		var mi := MeshInstance3D.new()
		mi.mesh = box
		mi.material_override = materials[i]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF   # like the cabin
		mi.layers = WARM_LAYER
		mi.position.x = 0.15 * (i - materials.size() * 0.5)
		root.add_child(mi)
	if with_text:   # a car's display: 3D text brings its own material
		var text := _screen_text(24, Color.WHITE)
		text.text = "0"
		text.layers = WARM_LAYER
		text.position.y = 0.2
		root.add_child(text)
	for l: Light3D in [OmniLight3D.new(), SpotLight3D.new()]:   # the cabin's fill light, the headlights
		l.light_cull_mask = WARM_LAYER
		l.light_energy = 0.01
		l.shadow_enabled = false
		l.position.y = 1.0
		l.rotation.x = -PI * 0.5
		if l is SpotLight3D:
			(l as SpotLight3D).spot_angle = 80.0
		root.add_child(l)
	return root


## Finds the modelled mirror glass (material "Mirror") and lays the live
## rear view over it. A car has one mirror; a bike two, each showing its side.
func _build_mirrors() -> void:
	for m in _mirrors:
		m.queue_free()
	_mirrors.clear()
	if _mirror_vp == null:
		_mirror_vp = SubViewport.new()
		_mirror_vp.size = Vector2i(384, 96)
		_mirror_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
		add_child(_mirror_vp)
		_mirror_cam = Camera3D.new()
		_mirror_cam.cull_mask = 1 | CarVisual.TRAFFIC_LAYER   # the world and the traffic, not this cabin
		_mirror_cam.fov = 20.0
		_mirror_cam.near = 0.5
		_mirror_cam.far = 200.0   # in a mirror this small, beyond 200 m is a few pixels
		_mirror_vp.add_child(_mirror_cam)
		_mirror_mat = StandardMaterial3D.new()
		_mirror_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_mirror_mat.albedo_texture = _mirror_vp.get_texture()
		_mirror_mat.cull_mode = BaseMaterial3D.CULL_DISABLED   # rounded glass is wound away from the eye
	var boxes: Array[AABB] = []
	var wings: Array[AABB] = []   # car wing mirrors (material "SideMirror")
	for mi in _model.find_children("*", "MeshInstance3D", true, false):
		var mesh: Mesh = (mi as MeshInstance3D).mesh
		var xf := _to_cockpit(mi as Node3D)
		for i in mesh.get_surface_count():
			var src := mesh.surface_get_material(i)
			if src and src.resource_name == "SideMirror":
				for side in [-1.0, 1.0]:  # left and right wing mirror, split at the car's centre line
					var wb := AABB()
					var wfirst := true
					for v in mesh.surface_get_arrays(i)[Mesh.ARRAY_VERTEX]:
						var p: Vector3 = xf * v
						if signf(p.x - 0.37) != side:
							continue
						wb = AABB(p, Vector3.ZERO) if wfirst else wb.expand(p)
						wfirst = false
					if not wfirst:
						wings.append(wb)
				continue
			if src == null or src.resource_name != "Mirror":
				continue
			var sides := [-1.0, 1.0] if bike else [0.0]
			for side in sides:
				var box := AABB()
				var first := true
				for v in mesh.surface_get_arrays(i)[Mesh.ARRAY_VERTEX]:
					var p: Vector3 = xf * v
					if side != 0.0 and signf(p.x) != side:
						continue
					box = AABB(p, Vector3.ZERO) if first else box.expand(p)
					first = false
				if not first:
					boxes.append(box)
	# Wing mirrors show the outer thirds of the same live rear view (no extra
	# rendering): the left mirror the traffic behind on the left, the right
	# mirror behind on the right, each flipped like real glass.
	if _side_vp == null:
		_side_vp = SubViewport.new()
		_side_vp.size = Vector2i(240, 144)
		_side_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
		add_child(_side_vp)
		_side_cam = Camera3D.new()
		_side_cam.cull_mask = 1 | CarVisual.TRAFFIC_LAYER
		_side_cam.fov = 26.0
		_side_cam.near = 0.5
		_side_cam.far = 200.0
		_side_vp.add_child(_side_cam)
	for box in wings:
		var q := MeshInstance3D.new()
		q.mesh = _oval_mesh(0.258, box.size.y * 0.97)
		var mat: StandardMaterial3D = _mirror_mat.duplicate()
		var left := box.get_center().x < 0.37
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED   # the oval is seen from its winding's back
		if left:   # the driver's mirror: its own camera, flipped like glass
			_left_mirror_mat = mat
			_set_left_mirror_source()
		else:      # passenger side (rarely in view): a slice of the rear view
			mat.uv1_scale = Vector3(-1.0 / 3.0, 1, 1)
			mat.uv1_offset = Vector3(1.0 / 3.0, 0, 0)
		q.material_override = mat
		q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		q.layers = LAYER
		# Turned like the glass: halfway between the driver's eye (the origin)
		# and straight back (+z), level.
		var c := box.get_center()
		var to_eye := Vector3(-c.x, 0.0, -c.z).normalized()
		var nrm := (to_eye + Vector3.BACK).normalized()
		q.transform = Transform3D(Basis.looking_at(-nrm, Vector3.UP), c + nrm * 0.009)
		if left:
			# What a real mirror shows: the view reflected about the glass.
			# Seen from the eye (origin), that is a look back and outward.
			# Set like a real driver's mirror: looking back along the car,
			# a little outward (the lane beside and behind) and a little down
			# (road, not sky). Looking straight out of a mirror shows trees.
			var aim := Vector3(-0.2, -0.05, 1.0).normalized()
			_side_glass = Transform3D(Basis.looking_at(aim, Vector3.UP), c)
		add_child(q)
		_mirrors.append(q)
	for box in boxes:
		var q := MeshInstance3D.new()
		if bike:
			q.mesh = _quad_mesh(box.size.x, box.size.y)
		else:
			q.mesh = _oval_mesh(box.size.x, box.size.y, 5.0)
		var mat := _mirror_mat
		if bike:  # each bike mirror shows its own half of the view
			mat = _mirror_mat.duplicate()
			var left := box.get_center().x < 0.0
			mat.uv1_scale = Vector3(-0.5, 1, 1)
			mat.uv1_offset = Vector3(0.5 if left else 1.0, 0, 0)
		else:
			mat.uv1_scale = Vector3(-1, 1, 1)   # mirrored left-right, like real glass
			mat.uv1_offset = Vector3(1, 0, 0)
		q.material_override = mat
		q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		q.layers = LAYER
		# The face nearest the eye (the eye is the origin, looking down -z).
		q.position = Vector3(box.get_center().x, box.get_center().y, box.end.z + 0.0015)
		add_child(q)
		_mirrors.append(q)


## Needles (rev counter, speedometer) and the small screen's text, placed at
## the Dial_L / Dial_R / Cluster_C empties of the car cockpit model.
## Digital screens: the instrument display behind the wheel and the
## infotainment map (shaders/cockpit_cluster / cockpit_nav), placed at the
## Cluster_C / Nav_C empties the Blender build leaves on each blank screen
## (the empty's x / y scale = the screen's width / height). Numbers on the
## cluster are Label3Ds: speed in the left dial, gear in the right.
var _cluster_mat: ShaderMaterial
var _nav_mat: ShaderMaterial
var _speed_label: Label3D
var _unit_label: Label3D
var _gear_label: Label3D
var _dist := 0.0
var _clock_label: Label3D
var _clock_t := 0.0
func _build_instruments() -> void:
	_cluster_mat = null
	_nav_mat = null
	_speed_label = null
	_clock_label = null
	if bike:
		return
	# The screens lean back 20 degrees: their face points up a little, at the driver.
	var n := Vector3(0, sin(deg_to_rad(20.0)), cos(deg_to_rad(20.0)))
	var up := Vector3(0, cos(deg_to_rad(20.0)), -sin(deg_to_rad(20.0)))
	var face := Basis(up.cross(n), up, n)
	var accent := _marker.lightened(0.1)
	# One black face behind the whole long display glass: the bare glass
	# between the screens mirrored the sky as pale frames.
	var pc: Node3D = _model.find_child("Panel_C", true, false)
	if pc:
		var black := StandardMaterial3D.new()
		black.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		black.albedo_color = Color(0.008, 0.009, 0.012)
		_screen_quad(Vector2(absf(pc.scale.x), absf(pc.scale.y)) * 0.995,
				Transform3D(face, _to_cockpit(pc).origin - _model.position), black)
	var c: Node3D = _model.find_child("Cluster_C", true, false)
	if c:
		var sz := Vector2(absf(c.scale.x), absf(c.scale.y))
		if sz.x < 0.05:   # an old cockpit without sizes
			sz = Vector2(0.556, 0.176)
		_cluster_mat = ShaderMaterial.new()
		_cluster_mat.shader = preload("res://shaders/cockpit_cluster.gdshader")
		_cluster_mat.set_shader_parameter("aspect", sz.x / sz.y)
		_cluster_mat.set_shader_parameter("accent", accent)
		var at := _to_cockpit(c).origin - _model.position
		_screen_quad(sz, Transform3D(face, at), _cluster_mat)
		# dial centres, as in the shader (u along the width in heights, v down)
		var asp := sz.x / sz.y
		var to_local := func(u: float, v: float) -> Vector3:
			return Transform3D(face, at) * Vector3((u / asp - 0.5) * sz.x, (0.5 - v) * sz.y, 0.002)
		_speed_label = _screen_label(int(sz.y * 1400.0), Color(0.95, 0.97, 1.0))
		_speed_label.position = to_local.call(0.5 + 0.05 * asp, 0.5)
		_unit_label = _screen_label(int(sz.y * 420.0), Color(0.6, 0.65, 0.72))
		_unit_label.position = to_local.call(0.5 + 0.05 * asp, 0.72)
		_gear_label = _screen_label(int(sz.y * 1500.0), accent.lightened(0.3))
		_gear_label.position = to_local.call(asp - 0.5 - 0.05 * asp, 0.52)
		for l in [_speed_label, _unit_label, _gear_label]:
			l.basis = face
	var nv: Node3D = _model.find_child("Nav_C", true, false)
	if nv:
		var ns := Vector2(absf(nv.scale.x), absf(nv.scale.y))
		_nav_mat = ShaderMaterial.new()
		_nav_mat.shader = preload("res://shaders/cockpit_nav.gdshader")
		_nav_mat.set_shader_parameter("aspect", ns.x / ns.y)
		_nav_mat.set_shader_parameter("accent", accent)
		_screen_quad(ns, Transform3D(face, _to_cockpit(nv).origin - _model.position), _nav_mat)
	# The window end of the long display: the time and the outside
	# temperature, small and quiet, as on a real car's screen.
	var sd: Node3D = _model.find_child("Side_C", true, false)
	if sd:
		var h := absf(sd.scale.y)
		var sxf := Transform3D(face, _to_cockpit(sd).origin - _model.position)
		# the lit screen face (dark, like the gauges' background): without it
		# the bare glass mirrored the sky and read as a blank pale pane
		var bg := StandardMaterial3D.new()
		bg.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		bg.albedo_color = Color(0.018, 0.022, 0.03)
		_screen_quad(Vector2(absf(sd.scale.x), h), sxf, bg)
		_clock_label = _screen_label(int(h * 1500.0), Color(0.93, 0.95, 1.0))
		_clock_label.position = sxf * Vector3(0.0, h * 0.1, 0.002)
		var temp := _screen_label(int(h * 1000.0), Color(0.6, 0.65, 0.72))
		temp.text = "18°C"
		temp.position = sxf * Vector3(0.0, -h * 0.24, 0.002)
		var line := _screen_label(int(h * 600.0), accent)
		line.text = "—"
		line.position = sxf * Vector3(0.0, -h * 0.05, 0.002)
		for l in [_clock_label, temp, line]:
			l.basis = face
		_set_clock()


func _screen_quad(size: Vector2, xf: Transform3D, mat: Material) -> void:
	var q := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = size
	q.mesh = qm
	q.material_override = mat
	q.transform = xf
	q.layers = LAYER
	q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_model.add_child(q)


func _screen_label(px: int, col: Color) -> Label3D:
	var l := _screen_text(px, col)
	_model.add_child(l)
	return l


static func _screen_text(px: int, col: Color) -> Label3D:
	var l := Label3D.new()
	l.font = UiTheme.BOLD
	l.font_size = maxi(px, 8)
	l.pixel_size = 0.0001
	l.modulate = col
	l.outline_size = 0
	l.shaded = false
	l.double_sided = false
	l.layers = LAYER
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return l


func _update_instruments(dt: float, speed_frac: float, rpm: float, gear: int, speed_text: String) -> void:
	if _cluster_mat == null:
		return
	# dials follow with a short lag, like real gauges
	_needle_v[0] = lerpf(_needle_v[0], clampf(rpm, 0.0, 1.0), 1.0 - exp(-12.0 * dt))
	_needle_v[1] = lerpf(_needle_v[1], clampf(speed_frac, 0.0, 1.0), 1.0 - exp(-12.0 * dt))
	_dist += speed_frac * 80.0 * dt
	_cluster_mat.set_shader_parameter("rpm", _needle_v[0])
	_cluster_mat.set_shader_parameter("speed_frac", _needle_v[1])
	_cluster_mat.set_shader_parameter("dist", _dist)
	if _nav_mat:
		_nav_mat.set_shader_parameter("dist", _dist)
	var parts := speed_text.split(" ")
	_speed_label.text = parts[0] if parts.size() > 0 else ""
	_unit_label.text = parts[1] if parts.size() > 1 else ""
	_gear_label.text = str(gear)
	_clock_t += dt
	if _clock_t > 1.0:
		_clock_t = 0.0
		_set_clock()


func _set_clock() -> void:
	if _clock_label:
		var t := Time.get_time_dict_from_system()
		_clock_label.text = "%02d:%02d" % [t["hour"], t["minute"]]


func _set_left_mirror_source() -> void:
	if _left_mirror_mat == null:
		return
	if side_mirror_live:
		_left_mirror_mat.albedo_texture = _side_vp.get_texture()
		_left_mirror_mat.uv1_scale = Vector3(-1, 1, 1)
		_left_mirror_mat.uv1_offset = Vector3(1, 0, 0)
	else:   # left third of the rear view, flipped
		_left_mirror_mat.albedo_texture = _mirror_vp.get_texture()
		_left_mirror_mat.uv1_scale = Vector3(-1.0 / 3.0, 1, 1)
		_left_mirror_mat.uv1_offset = Vector3(1.0, 0, 0)


func _to_cockpit(n: Node3D) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var cur: Node = n
	while cur and cur != self:
		xf = (cur as Node3D).transform * xf
		cur = cur.get_parent()
	return xf


## Soft light through the windscreen onto the dashboard, wheel and hands
## only (cockpit layer, no shadows): the roof shades the cabin from the sun,
## and without it the interior was a black hole. Dimmer and tinted at night.
var _fill: OmniLight3D
var _night := false
func _add_fill() -> void:
	if _fill == null:
		_fill = OmniLight3D.new()
		_fill.shadow_enabled = false
		_fill.light_cull_mask = 1 << (LAYER - 1)
		_fill.omni_range = 3.0
		_fill.omni_attenuation = 0.8
		_fill.light_specular = 0.35
		add_child(_fill)
	_fill.position = Vector3(0.35, -0.12, 0.25)   # over the driver's chest, facing the dash
	_apply_fill()


func set_night(on: bool) -> void:
	_night = on
	_apply_fill()


func _apply_fill() -> void:
	if _fill:
		_fill.light_energy = 0.45 if _night else 1.6
		_fill.light_color = Color(0.55, 0.6, 0.9) if _night else Color(1.0, 0.97, 0.92)


## The rest of the cabin is never seen, but its roof and doors still keep
## the sun off the dashboard, as in a real car: invisible shadow casters.
func _add_cabin_shade() -> void:
	var cx := 0.37  # car centre line, right of the driver's eye
	for b in [[Vector3(cx, 0.36, 0.25), Vector3(2.4, 0.05, 1.9)],       # roof
			[Vector3(cx - 1.2, -0.6, -0.1), Vector3(0.05, 0.6, 2.2)],    # driver's door
			[Vector3(cx + 1.2, -0.6, -0.1), Vector3(0.05, 0.6, 2.2)]]:   # passenger door
		var mi := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = b[1]
		mi.mesh = box
		mi.position = b[0]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		_model.add_child(mi)


func _paint(n: Node, paint: Material) -> void:
	if n is MeshInstance3D:
		var mi := n as MeshInstance3D
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.layers = LAYER
		for i in mi.mesh.get_surface_count():
			var src := mi.mesh.surface_get_material(i)
			if src and src.resource_name == "Paint":
				mi.set_surface_override_material(i, paint)
			elif src and src.resource_name == "SideMirror":
				mi.set_surface_override_material(i, _glass_back())
			elif src and src.resource_name == "Skin":
				mi.set_surface_override_material(i, _skin)
			elif src and _grain_mats().has(src.resource_name):
				mi.set_surface_override_material(i, _grain_mat(src))
			elif src and src.resource_name == "Alu" and src is BaseMaterial3D \
					and (src as BaseMaterial3D).albedo_color.srgb_to_linear().get_luminance() < 0.06:
				mi.set_surface_override_material(i, _carbon())   # dark trim: real carbon weave
			elif src and src.resource_name == "Caliper" and src is BaseMaterial3D:
				_marker = (src as BaseMaterial3D).albedo_color
				if mi.name == "SteerWheel":   # the wheel's top marker: white on every car (playtest)
					mi.set_surface_override_material(i, _white_marker())
	for c in n.get_children():
		_paint(c, paint)


static var _white_mark: StandardMaterial3D
static func _white_marker() -> StandardMaterial3D:
	if _white_mark == null:
		_white_mark = StandardMaterial3D.new()
		_white_mark.albedo_color = Color(0.9, 0.9, 0.88)
		_white_mark.roughness = 0.6
		_white_mark.cull_mode = BaseMaterial3D.CULL_DISABLED   # see the grain note below
	return _white_mark


## Interior surfaces with real material grain instead of flat grey plastic:
## leather (dash, seats, wheel) and a fabric roof lining use photo-scanned
## normal and roughness maps (ambientCG Leather026 / Fabric061, CC0); the
## colour stays each car's own. Mapped triplanar, so the Blender meshes
## need no UVs.
static var _grain: Dictionary = {}
static func _grain_mats() -> Dictionary:
	if not _grain.is_empty():
		return _grain
	var leather_n: Texture2D = load("res://assets/vehicles/interior/leather_normal.jpg")
	var leather_r: Texture2D = load("res://assets/vehicles/interior/leather_rough.jpg")
	var fabric_n: Texture2D = load("res://assets/vehicles/interior/fabric_normal.jpg")
	for spec in [["Dash", Color(0.045, 0.045, 0.05), 0.75, 0.6, 5.0],
			["Leather", Color(0.06, 0.042, 0.034), 0.6, 0.9, 7.0],
			["Cognac", Color(0.30, 0.12, 0.045), 0.6, 0.9, 7.0],
			["Headliner", Color(0.26, 0.25, 0.235), 1.0, 0.8, 9.0]]:
		var m := StandardMaterial3D.new()
		m.resource_name = spec[0]
		m.albedo_color = spec[1]
		m.roughness = spec[2]
		m.normal_enabled = true
		var cloth: bool = spec[0] == "Headliner"
		m.normal_texture = fabric_n if cloth else leather_n
		if not cloth:
			m.roughness_texture = leather_r
			m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
		m.normal_scale = spec[3]
		m.uv1_triplanar = true
		m.uv1_world_triplanar = false
		m.uv1_scale = Vector3.ONE * spec[4]
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		# two-sided, as in the Blender model: some parts (the wheel rim) are
		# wound inward, and one-sided they let you see into them (the red top
		# marker showed as a whole ring through the rim)
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		_grain[spec[0]] = m
	return _grain


## The grained material in this car's own colour (the Blender material's
## colour is the value to show; glTF import turned it to sRGB, so undo that).
static var _grain_tinted: Dictionary = {}
static func _grain_mat(src: Material) -> StandardMaterial3D:
	var base: StandardMaterial3D = _grain_mats()[src.resource_name]
	if not src is BaseMaterial3D:
		return base
	var c := (src as BaseMaterial3D).albedo_color.srgb_to_linear()
	# Lifted: the Blender values are true-to-life near-blacks, which read as
	# a black hole on a phone screen. Game interiors show their materials.
	# The roof lining goes dark (anthracite, as in sports cars): a light grey
	# one framed the view like a box lid.
	var lift := 0.4 if src.resource_name == "Headliner" else 2.2
	c = Color(minf(c.r * lift, 0.8), minf(c.g * lift, 0.8), minf(c.b * lift, 0.8))
	var key := "%s %s" % [src.resource_name, c.to_html(false)]
	if not _grain_tinted.has(key):
		var m: StandardMaterial3D = base.duplicate()
		m.albedo_color = c
		_grain_tinted[key] = m
	return _grain_tinted[key]


## Carbon fibre: a 2x2 twill of glossy tows under clear lacquer, as on
## sports-car trim. A tiny generated texture, mapped triplanar (no UVs).
static var _carbon_mat: StandardMaterial3D
static func _carbon() -> StandardMaterial3D:
	if _carbon_mat:
		return _carbon_mat
	var n := 64
	var tow := 8
	var img := Image.create(n, n, false, Image.FORMAT_RGB8)
	var nrm := Image.create(n, n, false, Image.FORMAT_RGB8)
	for y in n:
		for x in n:
			var u := x / tow
			var v := y / tow
			var across_x := posmod(u + v, 4) < 2   # this tow runs along x
			var t := float((y if across_x else x) % tow) / tow   # 0..1 across the tow
			var bulge := sin(t * PI)
			var b := 0.05 + 0.12 * bulge + (0.04 if across_x else 0.0)
			img.set_pixel(x, y, Color(b, b, b * 1.08))
			var d := cos(t * PI) * 0.45
			var nv := Vector3(0.0 if across_x else d, d if across_x else 0.0, 1.0).normalized()
			nrm.set_pixel(x, y, Color(nv.x * 0.5 + 0.5, nv.y * 0.5 + 0.5, nv.z * 0.5 + 0.5))
	img.generate_mipmaps()
	nrm.generate_mipmaps()
	var m := StandardMaterial3D.new()
	m.albedo_texture = ImageTexture.create_from_image(img)
	m.normal_enabled = true
	m.normal_texture = ImageTexture.create_from_image(nrm)
	m.normal_scale = 0.6
	m.metallic = 0.35
	m.roughness = 0.22
	m.clearcoat_enabled = true
	m.clearcoat = 1.0
	m.clearcoat_roughness = 0.05
	m.uv1_triplanar = true
	m.uv1_scale = Vector3.ONE * 28.0
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_carbon_mat = m
	return m


static var _glass_back_mat: StandardMaterial3D
static func _glass_back() -> StandardMaterial3D:
	if _glass_back_mat == null:
		_glass_back_mat = StandardMaterial3D.new()
		_glass_back_mat.albedo_color = Color(0.03, 0.035, 0.04)
		_glass_back_mat.roughness = 0.3
	return _glass_back_mat


## An oval with UVs 0..1 across its box (the live mirror picture's shape).
static func _quad_mesh(w: float, h: float) -> QuadMesh:
	var qm := QuadMesh.new()
	qm.size = Vector2(w, h)
	return qm


## Mirror glass: a rounded rectangle (superellipse of exponent e; 2 = oval),
## the shape of modern mirror glass.
static func _oval_mesh(w: float, h: float, e := 4.5) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := 48
	var ring: Array[Vector2] = []
	for k in n + 1:
		var a := TAU * k / n
		ring.append(Vector2(signf(cos(a)) * pow(absf(cos(a)), 2.0 / e), signf(sin(a)) * pow(absf(sin(a)), 2.0 / e)))
	for k in n:
		for p in [Vector2.ZERO, ring[k], ring[k + 1]]:
			st.set_normal(Vector3.BACK)
			st.set_uv(Vector2(0.5 + p.x * 0.5, 0.5 - p.y * 0.5))
			st.add_vertex(Vector3(p.x * w * 0.5, p.y * h * 0.5, 0.0))
	st.index()
	return st.commit()


func set_skin(tone: String) -> void:
	_skin.albedo_color = SKIN.get(tone, SKIN["medium"])
	_skin.roughness = 0.55
	# A touch of subsurface-like softness: light passes the edges of real skin.
	_skin.rim_enabled = true
	_skin.rim = 0.25
	_skin.rim_tint = 0.6


## steer: -1 (left) .. 1 (right). speed_frac / rpm 0..1, gear and speed
## text for the instruments (car only).
func update(steer: float, speed_frac := 0.0, rpm := 0.0, gear := 1, speed_text := "") -> void:
	if _wheel == null:
		return
	var dt := clampf(get_process_delta_time(), 0.0, 0.05)
	# Critically damped spring: smooth start and stop, no overshoot.
	var target := -steer * (BAR_TURN if bike else WHEEL_TURN)
	var acc := WHEEL_SMOOTH * WHEEL_SMOOTH * (target - _wheel_angle) - 2.0 * WHEEL_SMOOTH * _wheel_vel
	_wheel_vel += acc * dt
	_wheel_angle += _wheel_vel * dt
	_update_instruments(dt, speed_frac, rpm, gear, speed_text)
	if _mirror_cam:  # from just above the eye, looking straight back
		var b := global_basis.orthonormalized()
		_mirror_cam.global_transform = Transform3D(b * Basis(Vector3.UP, PI), global_position + b.y * 0.12)
		if _side_cam:
			_side_cam.global_transform = global_transform.orthonormalized() * _side_glass
		if is_visible_in_tree():
			# Rear-view and wing mirror take turns, one per frame (each 30 Hz
			# at 60 fps): the cost of one mirror. Slow phones: half that again.
			_mirror_tick += 1
			var slot := _mirror_tick % (4 if low_cost else 2)
			_mirror_vp.render_target_update_mode = SubViewport.UPDATE_ONCE if slot == 0 					else SubViewport.UPDATE_DISABLED
			if _side_vp and not bike and side_mirror_live:
				_side_vp.render_target_update_mode = SubViewport.UPDATE_ONCE if slot == 1 						else SubViewport.UPDATE_DISABLED
	if bike:
		_wheel.rotation.y = _wheel_angle
	else:
		_wheel.rotation.z = _wheel_angle
	# Stretch each forearm from the shoulder to the wrist.
	for i in _arms.size():
		var wrist := to_local(_wrists[i].global_position)
		var from: Vector3 = _shoulders[i]
		var v := wrist - from
		var arm := _arms[i]
		var up := v.normalized()
		var side := up.cross(Vector3.BACK).normalized() if absf(up.z) < 0.99 else Vector3.RIGHT
		arm.transform = Transform3D(Basis(side, up * (v.length() + 0.06), side.cross(up)), from + v * 0.5)
