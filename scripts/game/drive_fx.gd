class_name DriveFx
extends Node3D
## The player's car on the road: black skid marks from the back tyres under
## hard braking (and a smoking launch on nitro from low speed), and engine smoke from the bonnet once the car is
## badly damaged. CPU particles (also run on the Compatibility renderer).
## Cheap: a handful of small particle systems and one MultiMesh for the marks.

const MARKS := 220          ## skid mark segments kept on the road (a ring buffer)
const MARK_W := 0.2         ## tyre print width (m)

var _marks: MultiMesh
var _marks_node: MultiMeshInstance3D
var _mark_i := 0
var _mark_n := 0
var _last: Array = []        ## last mark point per wheel (Vector3 or null)
var _tyre: Array[CPUParticles3D] = []
var _exhaust: Array[CPUParticles3D] = []
var _engine: CPUParticles3D
var _smoke_mesh_cache: QuadMesh


func _ready() -> void:
	_marks = MultiMesh.new()
	_marks.transform_format = MultiMesh.TRANSFORM_3D
	_marks.use_colors = true
	var q := QuadMesh.new()
	q.size = Vector2(1, 1)
	q.orientation = PlaneMesh.FACE_Y
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.vertex_color_use_as_albedo = true
	m.albedo_color = Color(0.02, 0.02, 0.02, 1.0)
	m.render_priority = -1
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	q.material = m
	_marks.mesh = q
	_marks.instance_count = MARKS
	_marks.visible_instance_count = 0
	_marks_node = MultiMeshInstance3D.new()
	_marks_node.multimesh = _marks
	_marks_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_marks_node.extra_cull_margin = 400.0
	add_child(_marks_node)
	_engine = _puffs(24, 2.2, Color(0.32, 0.32, 0.34, 0.32), 1.2)
	_engine.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	_engine.emission_sphere_radius = 0.25


## Particles that are left behind in the world as the car drives on.
func _puffs(amount: int, life: float, col: Color, size: float) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = amount
	p.lifetime = life
	p.emitting = false
	p.local_coords = false
	p.mesh = _smoke_mesh(col, size)
	p.direction = Vector3.UP
	p.spread = 40.0
	p.gravity = Vector3(0, 0.6, 0)
	p.initial_velocity_min = 0.3
	p.initial_velocity_max = 1.0
	p.damping_min = 0.5
	p.damping_max = 1.5
	var grow := Curve.new()
	grow.add_point(Vector2(0, 0.25))
	grow.add_point(Vector2(0.6, 1.0))
	grow.add_point(Vector2(1, 0.0))
	p.scale_amount_curve = grow
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(p)
	return p


func _smoke_mesh(col: Color, size: float) -> QuadMesh:
	var q := QuadMesh.new()
	q.size = Vector2(size, size)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.albedo_color = col
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.5, 1.0])
	g.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, 0.4), Color(1, 1, 1, 0)])
	var tex := GradientTexture2D.new()
	tex.gradient = g
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(0.5, 0.0)
	tex.width = 64
	tex.height = 64
	m.albedo_texture = tex
	q.material = m
	return q


## Call when the player's car (re)spawns: one smoke source per wheel and pipe.
func attach(wheels: int, _pipes: int) -> void:
	for p in _tyre + _exhaust:
		p.queue_free()
	_tyre.clear()
	_exhaust.clear()
	for i in wheels:
		var p := _puffs(14, 1.4, Color(0.86, 0.86, 0.88, 0.45), 1.3)
		p.gravity = Vector3(0, 0.9, 0)
		_tyre.append(p)
	# No exhaust haze (build 61): on screen it read as round grey blobs
	# following the car, not as smoke. Real modern cars show none anyway.
	_last.resize(wheels)
	_last.fill(null)


## Every driving frame. wheel_pts (the back tyres) / pipe_pts in world space;
## skid 0..1 lays black marks (hard braking or a nitro launch); tyre_smoke
## only on a nitro launch; accel 0..1 (throttle effort), damage 0..1.
func update(wheel_pts: Array, pipe_pts: Array, bonnet: Vector3, skid: float, tyre_smoke: bool,
		accel: float, damage: float, speed: float) -> void:
	var smoking := skid > 0.5
	for i in _tyre.size():
		if i >= wheel_pts.size():
			_tyre[i].emitting = false
			_last[i] = null
			continue
		var w: Vector3 = wheel_pts[i]
		_tyre[i].global_position = w + Vector3(0, 0.15, 0)
		_tyre[i].emitting = tyre_smoke and smoking and speed > 4.0
		if _tyre[i].emitting:
			_tyre[i].visible = true
		if smoking and speed > 2.0:
			_mark(i, Vector3(w.x, 0.012, w.z), skid)
		else:
			_last[i] = null
	for i in _exhaust.size():
		if i >= pipe_pts.size():
			_exhaust[i].emitting = false
			continue
		_exhaust[i].global_position = pipe_pts[i]
		_exhaust[i].emitting = accel > 0.5 and speed < 45.0
	_engine.global_position = bonnet
	_engine.emitting = false   # build 61: the bonnet smoke read as a grey disc over the car (user asked to remove it)


func _mark(i: int, p: Vector3, strength: float) -> void:
	if _last[i] == null:
		_last[i] = p
		return
	var a: Vector3 = _last[i]
	var d := p - a
	if d.length() < 0.6:
		return
	var mid := (a + p) * 0.5 - global_position
	var dir := d.normalized()
	var side := Vector3.UP.cross(dir).normalized()
	var b := Basis(side * MARK_W, Vector3.UP, dir * d.length())
	_marks.set_instance_transform(_mark_i, Transform3D(b, mid))
	_marks.set_instance_color(_mark_i, Color(1, 1, 1, 0.55 * clampf(strength, 0.4, 1.0)))
	_mark_i = (_mark_i + 1) % MARKS
	_mark_n = mini(_mark_n + 1, MARKS)
	_marks.visible_instance_count = _mark_n
	_last[i] = p


## World rebase: the marks stay where they were laid.
func shift(dz: float) -> void:
	position.z += dz
	for i in _last.size():
		if _last[i] != null:
			_last[i] = (_last[i] as Vector3) + Vector3(0, 0, dz)


## A new run: clean road, no smoke.
func reset() -> void:
	_marks.visible_instance_count = 0
	_mark_i = 0
	_mark_n = 0
	position = Vector3.ZERO
	_last.fill(null)
	# Hidden, not restart()ed: restarting fired one puff of smoke at the start
	# line (a dark disc by the car as a run began). Shown again when it smokes.
	for p in _tyre + _exhaust + [_engine]:
		p.emitting = false
		p.visible = false
