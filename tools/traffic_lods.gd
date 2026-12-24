extends RefCounted
## Better distance levels for a merged traffic mesh made of many loose pieces
## (used by tools/bake_merged_cars.gd for the Vanta). The engine's own level
## maker does not move open edges, and the Vanta's body is full of them: it
## stopped at half the triangles and rated even that as 12 cm off.
##
## A level is only another list of triangles over the same points: full detail,
## materials, paint, normals and lamps stay as they are, nothing is drawn extra.
## How: points in nearly the same place are joined (for the calculation only),
## then points are moved onto a neighbour, cheapest first, as long as
##  - the surface stays within the level's error of every original face it covers,
##  - edges of the shape and borders between materials stay in place too. All
##    materials move together, so no gaps open between them,
##  - no triangle turns over and the light on it (normals) changes little,
##  - the paint picture does not jump to another part,
##  - no gap opens in front of a lamp's glow: seen from the car's other end the glow
##    (shaders/lamp_flare.gdshader) is hidden only by the body, and the smallest slit
##    between two panels would show it as a bright dot. Tested with rays; panels
##    whose change opened a slit are put back.
## A level's error is in metres. The engine shows it only where that is less
## than one pixel (rendering/mesh_lod/lod_change/threshold_pixels).

const SAFETY := 2.0          ## a level is built this much more exact than it is rated: lamps lie a
                             ## few millimetres in front of the paint and must not sink into it
const SMALL := 200           ## surfaces under this many triangles (lamps, plate) stay untouched
const LAMPS := ["TailLens", "Taillight", "Headlight", "BrakeLight"]

var _p: Array[Vector3] = []  ## joined points
var _members: Array = []     ## joined point -> {surface: [original points]}
var _planes: Array = []      ## joined point -> faces it stands for: [normal x, y, z, distance]
var _of: Array = []          ## surface -> original point -> joined point
var _arr: Array = []         ## surface -> arrays
var _density: Array = []     ## surface -> paint picture per metre
var _tri_s := PackedInt32Array()   ## triangle -> surface
var _tri_g: Array = []       ## triangle -> 3 joined points
var _tri_v: Array = []       ## triangle -> 3 original points
var _alive := PackedByteArray()
var _around: Array = []      ## joined point -> its triangles
var _still := {}             ## joined points that must not move (panels that hide a lamp's glow)


## `errors`: the allowed error of each level in metres, smallest first. The
## stored surfaces are copied byte for byte; only their list of levels is new.
static func rebuild(mesh: ArrayMesh, errors: Array) -> ArrayMesh:
	var stored: Array = mesh.get("_surfaces").duplicate(true)
	var levels := {}
	var last := {}
	var rays := glow_rays(mesh) + glow_rays(mesh, 0.5)
	var full := []
	for s in mesh.get_surface_count():
		full.append(mesh.surface_get_arrays(s)[Mesh.ARRAY_INDEX])
	var keep := {}   # Vector2i(surface, point) of the panels put back
	for e: float in errors:
		var lists: Array = new()._level(mesh, e / SAFETY, keep)
		for again in 12:
			var slits := opened(mesh, full, lists, rays)
			var before := keep.size()
			keep.merge(slits)
			if keep.size() == before:
				if not slits.is_empty():
					push_error("traffic_lods: slits left at %.3f m" % e)
				break
			lists = new()._level(mesh, e / SAFETY, keep)
		for s in lists.size():
			var idx: PackedInt32Array = lists[s]
			var before: int = last.get(s, mesh.surface_get_array_index_len(s))
			if mesh.surface_get_array_index_len(s) / 3 < SMALL or idx.is_empty() or idx.size() > before * 0.85:
				continue   # not worth a level of its own
			last[s] = idx.size()
			var wide := mesh.surface_get_array_len(s) > 65535
			var bytes := PackedByteArray()
			bytes.resize(idx.size() * (4 if wide else 2))
			for i in idx.size():
				if wide:
					bytes.encode_u32(i * 4, idx[i])
				else:
					bytes.encode_u16(i * 2, idx[i])
			if not levels.has(s):
				levels[s] = []
			levels[s].append_array([e, bytes])
	for s: int in levels:
		stored[s]["lods"] = levels[s]
	var out := ArrayMesh.new()
	out.set("_surfaces", stored)
	for key in mesh.get_meta_list():
		out.set_meta(key, mesh.get_meta(key))
	return out


## {error in metres: triangle list} as stored in a mesh.
static func existing_levels(mesh: ArrayMesh, s: int) -> Dictionary:
	var out := {}
	var wide := mesh.surface_get_array_len(s) > 65535
	for l: Dictionary in RenderingServer.mesh_get_surface(mesh.get_rid(), s).get("lods", []):
		var bytes: PackedByteArray = l["index_data"]
		var idx := PackedInt32Array()
		for i in bytes.size() / (4 if wide else 2):
			idx.append(bytes.decode_u32(i * 4) if wide else bytes.decode_u16(i * 2))
		out[l["edge_length"]] = idx
	return out


## Lines of sight from each lamp's glow to viewers at the car's other end:
## [from, direction, from, direction, ...]. `shift` moves the pattern (for tests).
static func glow_rays(mesh: ArrayMesh, shift := 0.0) -> PackedVector3Array:
	var out := PackedVector3Array()
	for s in mesh.get_surface_count():
		var rear := mesh.surface_get_name(s) == "Taillight"
		if not rear and mesh.surface_get_name(s) != "Headlight":
			continue
		for side in [-1.0, 1.0]:   # lamp centres as in CarVisual._lamp_centres()
			var sum := Vector3.ZERO
			var n := 0
			var edge := -INF
			for v: Vector3 in mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]:
				edge = maxf(edge, v.z if rear else -v.z)
				if v.x * side > 0.0:
					sum += v
					n += 1
			if n == 0:
				continue
			var lamp := Vector3(sum.x / n, sum.y / n, edge if rear else -edge)
			for yaw in range(-60, 61):
				var turn := deg_to_rad(yaw + shift)
				var right := Vector3(cos(turn), 0, sin(turn))
				for up in [0.0, 1.0, 2.0, 3.0, 4.5, 6.0]:   # viewers from bumper height to the chase camera
					var dir := Vector3(sin(turn), tan(deg_to_rad(up + shift)), -cos(turn)).normalized()
					if not rear:
						dir.z = -dir.z
					for i in range(-5, 6):
						for j in range(-5, 6):
							if i * i + j * j <= 30:   # the glow: 22 cm round, drawn 25 cm towards the viewer
								out.append(lamp + dir * 0.25 + right * (i + shift) * 0.04 + Vector3.UP * (j + shift) * 0.04)
								out.append(dir)
	return out


## Points of the full-detail triangles that block a ray which gets through in `lists`.
static func opened(mesh: ArrayMesh, full: Array, lists: Array, rays: PackedVector3Array) -> Dictionary:
	var solid := []
	var owner := PackedInt32Array()   # full-detail triangle -> surface
	var first := {}                   # surface -> its first triangle
	for l: Array in [full, lists]:
		var faces := PackedVector3Array()
		for s in mesh.get_surface_count():
			if mesh.surface_get_name(s) in LAMPS:
				continue
			var verts: PackedVector3Array = mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]
			if l == full:
				first[s] = owner.size()
			for i: int in l[s]:
				faces.append(verts[i])
			if l == full:
				for t in full[s].size() / 3:
					owner.append(s)
		var tm := TriangleMesh.new()
		tm.create_from_faces(faces)
		solid.append(tm)
	var out := {}
	for k in range(0, rays.size(), 2):
		if solid[1].intersect_ray(rays[k], rays[k + 1]).is_empty():
			var hit: Dictionary = solid[0].intersect_ray(rays[k], rays[k + 1])
			if not hit.is_empty():
				var f: int = hit["face_index"]
				var s := owner[f]
				for c in 3:
					out[Vector2i(s, full[s][(f - first[s]) * 3 + c])] = true
	return out


func _level(mesh: ArrayMesh, error: float, keep: Dictionary) -> Array:
	_join(mesh, minf(error * 0.25, 0.01), keep)
	_add_edges()
	var max_turn := cos(deg_to_rad(clampf(6.0 + error * 300.0, 6.0, 30.0)))
	for round in 40:
		if _pass(error, max_turn) == 0:
			break
	var out := []
	for s in mesh.get_surface_count():
		out.append(PackedInt32Array())
	for t in _tri_s.size():
		if _alive[t]:
			out[_tri_s[t]].append_array(PackedInt32Array(_tri_v[t]))
	return out


func _join(mesh: ArrayMesh, dist: float, keep: Dictionary) -> void:
	var cell := {}
	var first: Array[Vector3] = []   # normal of the first point joined
	for s in mesh.get_surface_count():
		var arr := mesh.surface_get_arrays(s)
		_arr.append(arr)
		var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var norms: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		var of := PackedInt32Array()
		for i in verts.size():
			var c := Vector3i((verts[i] / dist).floor())
			var best := -1
			var kept := keep.has(Vector2i(s, i))
			var best_d := 0.0001 if kept else dist   # panels put back join only what truly touches
			for k in 27:
				for g: int in cell.get(c + Vector3i(k % 3 - 1, (k / 3) % 3 - 1, k / 9 - 1), []):
					var d := _p[g].distance_to(verts[i])
					if d < (minf(best_d, 0.0001) if _still.has(g) else best_d) and first[g].dot(norms[i]) > -0.3:   # not through a thin sheet
						best = g
						best_d = d
			if best < 0:
				best = _p.size()
				_p.append(verts[i])
				first.append(norms[i])
				_members.append({})
				_planes.append([])
				_around.append([])
				if not cell.has(c):
					cell[c] = []
				cell[c].append(best)
			if not _members[best].has(s):
				_members[best][s] = []
			_members[best][s].append(i)
			if kept:
				_still[best] = true
			of.append(best)
		_of.append(of)
	for s in _arr.size():
		var idx: PackedInt32Array = _arr[s][Mesh.ARRAY_INDEX]
		var verts: PackedVector3Array = _arr[s][Mesh.ARRAY_VERTEX]
		var uvs = _arr[s][Mesh.ARRAY_TEX_UV]
		var ratio := []
		for t in range(0, idx.size(), 3):
			var v := [idx[t], idx[t + 1], idx[t + 2]]
			var g := [_of[s][v[0]], _of[s][v[1]], _of[s][v[2]]]
			var n := (verts[v[2]] - verts[v[0]]).cross(verts[v[1]] - verts[v[0]])
			var longest := maxf(verts[v[0]].distance_to(verts[v[1]]), maxf(verts[v[1]].distance_to(verts[v[2]]), verts[v[2]].distance_to(verts[v[0]])))
			if uvs != null and longest > 0.01:
				ratio.append(uvs[v[0]].distance_to(uvs[v[1]]) / maxf(verts[v[0]].distance_to(verts[v[1]]), 0.001))
			if n.length() > longest * dist:   # not for slivers: their direction means nothing
				n = n.normalized()
				for q in g:
					_planes[q].append(Vector4(n.x, n.y, n.z, n.dot(verts[v[0]])))
			if g[0] == g[1] or g[1] == g[2] or g[0] == g[2]:
				continue
			for q in g:
				_around[q].append(_tri_s.size())
			_tri_s.append(s)
			_tri_g.append(g)
			_tri_v.append(v)
			_alive.append(1)
		ratio.sort()
		_density.append(ratio[ratio.size() / 2] if ratio.size() > 0 else 0.0)


## Open edges and borders between materials hold their line: a plane standing
## on the edge counts like a face of the shape.
func _add_edges() -> void:
	var uses := {}
	for t in _tri_g.size():
		for k in 3:
			var a: int = _tri_g[t][k]
			var b: int = _tri_g[t][(k + 1) % 3]
			var key := Vector2i(mini(a, b), maxi(a, b))
			if not uses.has(key):
				uses[key] = []
			uses[key].append(t)
	for key: Vector2i in uses:
		var ts: Array = uses[key]
		if ts.size() == 2 and _tri_s[ts[0]] == _tri_s[ts[1]]:
			continue
		var along := (_p[key.y] - _p[key.x]).normalized()
		var side := along.cross(_face(_tri_g[ts[0]])).normalized()
		if side.length() < 0.5:
			continue
		var plane := Vector4(side.x, side.y, side.z, side.dot(_p[key.x]))
		_planes[key.x].append(plane)
		_planes[key.y].append(plane)


func _face(g: Array) -> Vector3:
	return (_p[g[2]] - _p[g[0]]).cross(_p[g[1]] - _p[g[0]]).normalized()


## One round: every possible move, cheapest first, each neighbourhood once.
func _pass(error: float, max_turn: float) -> int:
	var moves := []
	var seen := {}
	for t in _tri_g.size():
		if not _alive[t]:
			continue
		for k in 3:
			for pair in [[_tri_g[t][k], _tri_g[t][(k + 1) % 3]], [_tri_g[t][(k + 1) % 3], _tri_g[t][k]]]:
				var key := Vector2i(pair[0], pair[1])
				if seen.has(key) or _still.has(key.x):
					continue
				seen[key] = true
				var off := 0.0
				var to := _p[key.y]
				for q: Vector4 in _planes[key.x]:
					off = maxf(off, absf(q.x * to.x + q.y * to.y + q.z * to.z - q.w))
					if off > error:
						break
				if off <= error:
					moves.append([off + _p[key.x].distance_to(to) * 0.02, key])
	moves.sort_custom(func(x, y): return x[0] < y[0] if x[0] != y[0] else (x[1].x < y[1].x if x[1].x != y[1].x else x[1].y < y[1].y))
	var touched := {}
	var n := 0
	for m in moves:
		var v: int = m[1].x
		var u: int = m[1].y
		if touched.has(v) or touched.has(u):
			continue
		if _move(v, u, max_turn, touched):
			n += 1
	return n


func _move(v: int, u: int, max_turn: float, touched: Dictionary) -> bool:
	var plan := []   # [triangle, corner, new original point]
	var gone := []
	for t: int in _around[v]:
		if not _alive[t]:
			continue
		var g: Array = _tri_g[t]
		if g.has(u):
			gone.append(t)
			continue
		var k := g.find(v)
		var g2 := g.duplicate()
		g2[k] = u
		var before := _face(g)
		var after := (_p[g2[2]] - _p[g2[0]]).cross(_p[g2[1]] - _p[g2[0]])
		var longest := maxf(_p[g2[0]].distance_to(_p[g2[1]]), maxf(_p[g2[1]].distance_to(_p[g2[2]]), _p[g2[2]].distance_to(_p[g2[0]])))
		if after.length() < longest * longest * 0.01 or (before.length() > 0.5 and after.normalized().dot(before) < max_turn):
			return false
		# the original point there that looks most like the one it replaces
		var s := _tri_s[t]
		var old: int = _tri_v[t][k]
		var norms: PackedVector3Array = _arr[s][Mesh.ARRAY_NORMAL]
		var cols = _arr[s][Mesh.ARRAY_COLOR]
		var uvs = _arr[s][Mesh.ARRAY_TEX_UV]
		var room: float = _density[s] * _p[v].distance_to(_p[u]) * 3.0 + 0.01
		var best := INF
		var pick := -1
		for i: int in _members[u].get(s, []):
			var turn := norms[i].dot(norms[old])
			if turn < max_turn or norms[i].dot(after.normalized()) < 0.1:
				continue
			var cost := 1.0 - turn
			if cols != null:
				var dark := absf(cols[i].get_luminance() - cols[old].get_luminance())
				if dark > 0.35:
					continue
				cost += dark
			if uvs != null:
				var jump: float = uvs[i].distance_to(uvs[old])
				if jump > room:
					continue
				cost += jump
			if cost < best:
				best = cost
				pick = i
		if pick < 0:
			return false
		plan.append([t, k, pick])
	for t in gone:
		_alive[t] = 0
	for x in plan:
		_tri_g[x[0]][x[1]] = u
		_tri_v[x[0]][x[1]] = x[2]
		_around[u].append(x[0])
		for q in _tri_g[x[0]]:
			touched[q] = true
	_planes[u].append_array(_planes[v])
	touched[v] = true
	touched[u] = true
	return true
