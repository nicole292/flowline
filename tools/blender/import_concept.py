"""Converts the Khronos "Car Concept" glTF sample into the player car "vanta".

Source: Car Concept by Eric Chadwick, Darmstadt Graphics Group GmbH, 2024, CC BY 4.0,
from KhronosGroup/glTF-Sample-Assets (Models/CarConcept/glTF-Binary/CarConcept.glb),
itself based on "Free Concept Car 004" by Unity Fan (CC0). Credited in-game and in
assets/vehicles/CREDITS.md.

What it does:
  - straightens the steered front wheels, turns the car to face +Y (the game's front),
    scales it to the Vanta's length and stands the tyres on z = 0;
  - drops parts nobody sees (engine bay, pedals, axles) and every logo: the steering
    wheel emblem and the textures (the tyre sidewalls carry the Khronos logo), so all
    materials become the game's own plain ones by name;
  - thins the mesh for phones (213k -> about 45k triangles): decimated, then the
    original smooth shading copied back onto the lighter panels;
  - splits it into the parts car_visual.gd expects: Body (+ Details, Exhaust0/1),
    Mirrors, Glass, Interior, Wheel_FL/FR/RL/RR (origin at the hub).

Run:  blender -b -P tools/blender/import_concept.py -- <CarConcept.glb> [out.glb]
"""
import bpy, bmesh, sys, math
from mathutils import Vector, Matrix
from mathutils.bvhtree import BVHTree

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
SRC = ARGS[0]
OUT = ARGS[1] if len(ARGS) > 1 else "assets/vehicles/vanta.glb"
LENGTH = 4.48          # the Vanta's length in the game (m)
PIPES_X = 0.42         # exhaust tips either side of the centre line (m)

DROP = ("BodyHoodInterior", "BodyHoodUnder", "Engine", "Axles", "InteriorPedal",
        "InteriorSteeringEmblem")
# decimate ratio by part (name prefix), largest saving first; the rest keep all faces
RATIO = [("BodyWindshieldWipers", 0.06), ("WheelFrontLRim", 0.2), ("WheelFrontRRim", 0.2),
         ("WheelRearLRim", 0.2), ("WheelRearRRim", 0.2), ("Wheel", 0.25), ("BodyDoor", 1.0), ("BodyPillars", 1.0),
         ("Interior", 0.15), ("Body", 0.4)]
MIN_TRIS = 600         # small parts are left alone


def game_material(src_name, part):
    """The game's shared material (car_visual.gd, by name) for a source material."""
    n = src_name or ""
    if part == "Interior":
        return "Interior"
    if n.startswith("Paint 1"):
        return "Paint"
    if n.startswith("Paint 2"):
        return "Gloss"
    return {"Glass": "GlassTint", "Headlight": "Headlight", "Brakelight": "Taillight",
            "Signallight": "TailLens", "License": "Plate", "Mirror": "Chrome",
            "Rim1": "Rim", "Rim2": "Chrome", "Tireside": "Tire", "Tiretread": "Tire",
            "Brake": "Caliper", "Disc": "Chrome"}.get(n, "Trim")


def mat(name):
    m = bpy.data.materials.get("G_" + name)
    if m is None:
        m = bpy.data.materials.new("G_" + name)
    return m


def tris(o):
    return sum(len(p.vertices) - 2 for p in o.data.polygons)


bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=SRC)
sc = bpy.context.scene

# 1. straight wheels (the sample is posed with the fronts steered and the wheels spun)
for n in ("WheelFrontL", "WheelFrontR", "WheelRearL", "WheelRearR"):
    e = bpy.data.objects[n]
    loc = e.matrix_world.translation.copy()
    e.matrix_world = Matrix.Translation(loc)
bpy.context.view_layer.update()

# 2. which wheel each part belongs to (before the hierarchy is flattened)
def wheel_of(o):
    p = o
    while p:
        if p.name in ("WheelFrontL", "WheelFrontR", "WheelRearL", "WheelRearR"):
            return p.name
        p = p.parent
    return None

hubs = {n: bpy.data.objects[n].matrix_world.translation.copy()
        for n in ("WheelFrontL", "WheelFrontR", "WheelRearL", "WheelRearR")}
parts = []
for o in list(sc.objects):
    if o.type != "MESH":
        continue
    if o.name.startswith(DROP):
        bpy.data.objects.remove(o, do_unlink=True)
        continue
    parts.append((o, wheel_of(o)))

# 3. bake transforms into the meshes, flatten the hierarchy
for o, _ in parts:
    o.data = o.data.copy()
    mw = o.matrix_world.copy()
    o.parent = None
    o.data.transform(mw)
    o.matrix_world = Matrix.Identity(4)
for o in [o for o in sc.objects if o.type != "MESH"]:
    bpy.data.objects.remove(o, do_unlink=True)

# 4. lighter meshes, keeping the original smooth shading
before = sum(tris(o) for o, _ in parts)
for o, _ in parts:
    r = next((r for pre, r in RATIO if o.name.startswith(pre)), 1.0)
    if r >= 1.0 or tris(o) < MIN_TRIS:
        continue
    ref = o.copy()
    ref.data = o.data.copy()
    sc.collection.objects.link(ref)
    bpy.context.view_layer.objects.active = o
    if o.name.startswith("Body"):
        # panel edges and creases keep every vertex (thinning them shows as streaks
        # along the door shut lines); only the smooth middle of a panel is thinned
        bm = bmesh.new()
        bm.from_mesh(o.data)
        keep = set()
        for e in bm.edges:
            if e.is_boundary or (len(e.link_faces) == 2 and e.calc_face_angle(0) > math.radians(25)):
                keep.update(v.index for v in e.verts)
        for _ in range(2):   # and two rings round them
            bm.verts.ensure_lookup_table()
            ring = {n.index for i in keep for e in bm.verts[i].link_edges for n in e.verts}
            keep |= ring
        bm.free()
        vg = o.vertex_groups.new(name="thin")
        vg.add([v.index for v in o.data.vertices if v.index not in keep], 1.0, "REPLACE")
    m = o.modifiers.new("dec", "DECIMATE")
    m.ratio = r
    if o.name.startswith("Body"):
        m.vertex_group = "thin"
    m.use_collapse_triangulate = True
    bpy.ops.object.select_all(action="DESELECT")
    o.select_set(True)
    bpy.ops.object.modifier_apply(modifier="dec")
    t = o.modifiers.new("nrm", "DATA_TRANSFER")
    t.object = ref
    t.use_loop_data = True
    t.data_types_loops = {"CUSTOM_NORMAL"}
    t.loop_mapping = "POLYINTERP_NEAREST"
    bpy.ops.object.modifier_apply(modifier="nrm")
    bpy.data.objects.remove(ref, do_unlink=True)
after = sum(tris(o) for o, _ in parts)
print("concept: %d -> %d triangles" % (before, after))

# 5. the game's materials (plain, by name: no textures, so no logos)
for o, w in parts:
    part = "Interior" if o.name.startswith("Interior") else "Other"
    for s in o.material_slots:
        s.material = mat(game_material(s.material.name if s.material else "", part))
    if "Handle01" in o.name:   # the flush door handles: a black recess read as a smudge
        for s in o.material_slots:
            s.material = mat("Chrome")


def join(objs, name):
    objs = [o for o in objs if o.name in bpy.data.objects]
    if not objs:
        return None
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    if len(objs) > 1:
        bpy.ops.object.join()
    j = bpy.context.view_layer.objects.active
    j.name = name
    j.data.name = name
    return j


def has_mat(o, names):
    return any(s.material and s.material.name[2:] in names for s in o.material_slots)


names_of = {}
for o, w in parts:
    names_of.setdefault(w, []).append(o.name)
live = lambda ns: [bpy.data.objects[n] for n in ns if n in bpy.data.objects]
wheels = {w: join(live(names_of[w]), w) for w in hubs}
rest = names_of[None]
interior = join(live([n for n in rest if n.startswith("Interior")]), "Interior")
rest = [n for n in rest if not n.startswith("Interior")]
mirrors = join(live([n for n in rest if "Mirror" in n]), "Mirrors")
rest = [n for n in rest if "Mirror" not in n]
pick = lambda ms: [n for n in rest if n in bpy.data.objects and has_mat(bpy.data.objects[n], ms)]
gl = pick(("GlassTint",))
glass = join(live(gl), "Glass")
rest = [n for n in rest if n not in gl]
dt = pick(("Headlight", "Taillight", "TailLens", "Plate"))
details = join(live(dt), "Details")
rest = [n for n in rest if n not in dt]
# The concept's own slim tail lamps along the deck edge go (playtest: "the
# Vanta has 4 back lights, I only want one: remove the top ones"); the
# lamps are the new ones on the tail panel, built further down.
if details:
    _bm = bmesh.new(); _bm.from_mesh(details.data)
    _names = [m.name if m else "" for m in details.data.materials]
    _gone = [f for f in _bm.faces if f.material_index < len(_names)
             and _names[f.material_index].split(".")[0] in ("G_Taillight", "G_TailLens", "Taillight", "TailLens")]
    bmesh.ops.delete(_bm, geom=_gone, context="FACES")
    _bm.to_mesh(details.data); _bm.free()
    print("concept: removed %d top tail-lamp faces" % len(_gone))
body = join(live(rest), "Body")

# 6. face +Y, scale to the Vanta's length, tyres on the ground, centred
objs = [o for o in (body, details, mirrors, glass, interior, *wheels.values()) if o]
pts = [v.co for v in body.data.vertices]
ln = max(p.y for p in pts) - min(p.y for p in pts)
s = LENGTH / ln
low = min(v.co.z for w in wheels.values() for v in w.data.vertices)
cy = (max(p.y for p in pts) + min(p.y for p in pts)) / 2
cx = (max(p.x for p in pts) + min(p.x for p in pts)) / 2
xf = Matrix.Scale(s, 4) @ Matrix.Rotation(math.pi, 4, "Z") @ Matrix.Translation((-cx, -cy, -low))
for o in objs:
    o.data.transform(xf)
    o.data.update()
hubs = {n: xf @ h for n, h in hubs.items()}
print("concept: scale %.3f, length %.2f m" % (s, LENGTH))

# 7. wheel names by where they ended up (the game: front +Y, left -X) and hub origins
names = {src: "Wheel_%s%s" % ("F" if h.y > 0 else "R", "L" if h.x < 0 else "R") for src, h in hubs.items()}
for src, w in wheels.items():
    h = hubs[src]
    w.data.transform(Matrix.Translation(-h))
    w.location = h
    w.name = names[src]
    w.data.name = names[src]
    zs = [v.co.z for v in w.data.vertices]
    print("%s hub %s radius %.3f" % (w.name, tuple(round(c, 3) for c in h), (max(zs) - min(zs)) / 2))

# 8. exhaust tips under the rear bumper (the flames need them), placed on the real surface
bm = bmesh.new()
bm.from_mesh(body.data)
bvh = BVHTree.FromBMesh(bm)
rear = min(v.co.y for v in body.data.vertices)
for i, x in enumerate((-PIPES_X, PIPES_X)):
    z = 0.3
    hit = bvh.ray_cast(Vector((x, rear - 1.0, z)), Vector((0, 1, 0)))
    y = hit[0].y if hit[0] else rear
    bpy.ops.mesh.primitive_cylinder_add(vertices=16, radius=0.045, depth=0.16,
                                        location=(x, y + 0.04, z), rotation=(math.pi / 2, 0, 0))
    p = bpy.context.active_object
    p.name = "Exhaust%d" % i
    p.data.materials.append(mat("Chrome"))
    bpy.ops.object.shade_smooth()
    p.parent = body
bm.free()


# 8b. the third brake light across the top of the rear glass, and a thin
# bright trim round the side windows (where the glass's open edges meet the body)
def mesh_from(name, verts, faces, mat_name):
    me = bpy.data.meshes.new(name)
    me.from_pydata(verts, [], faces)
    me.materials.append(mat(mat_name))
    me.update()
    o = bpy.data.objects.new(name, me)
    sc.collection.objects.link(o)
    return o


gbm = bmesh.new()
gbm.from_mesh(glass.data)
gbm.normal_update()
gvh = BVHTree.FromBMesh(gbm)


def strip_on_glass(name, hw, y0, y1, off, mat_name, nx=18, nv=5):
    """A thin rounded-end strip lying on the glass (ray-cast down onto it)."""
    rows = []
    for j in range(nv):
        v = j / (nv - 1)
        w = hw - 0.012 + 0.012 * math.sqrt(max(0.0, 1 - (2 * v - 1) ** 2))
        row = []
        for i in range(nx):
            x = -w + 2 * w * i / (nx - 1)
            hit = gvh.ray_cast(Vector((x, y0 + (y1 - y0) * v, 4.0)), Vector((0, 0, -1)))
            row.append(tuple(hit[0] + hit[1].normalized() * off) if hit[0] else None)
        rows.append(row)
    verts, faces, idx = [], [], {}
    for j, row in enumerate(rows):
        for i, p in enumerate(row):
            if p:
                idx[j, i] = len(verts)
                verts.append(p)
    for j in range(nv - 1):
        for i in range(nx - 1):
            q = [(j, i), (j, i + 1), (j + 1, i + 1), (j + 1, i)]
            if all(k in idx for k in q):
                faces.append([idx[k] for k in q])
    o = mesh_from(name, verts, faces, mat_name)
    for poly in o.data.polygons:      # face up, out of the glass
        if poly.normal.z < 0:
            poly.flip()
    return o


bbm = bmesh.new()
bbm.from_mesh(body.data)
bvh = BVHTree.FromBMesh(bbm)
bbm.free()


def surf_z(x, y):
    """The car's top surface (roof panel or glass) at x, y."""
    zs = [h[0].z for h in (bvh.ray_cast(Vector((x, y, 4.0)), Vector((0, 0, -1))),
                           gvh.ray_cast(Vector((x, y, 4.0)), Vector((0, 0, -1)))) if h[0] is not None]
    return max(zs) if zs else None


def brake_lip(hw=0.19, y_front=-0.57, y_back=-0.665, h=0.026, n=17):
    """The third brake light: a slim black lip on the back edge of the roof,
    its red lens facing back over the glass."""
    hv, lv, hf, lf = [], [], [], []
    for i in range(n):
        x = -hw + 2 * hw * i / (n - 1)
        e = 1 - (abs(x) / hw) ** 6            # the lip thins out at its ends
        zf, zb = surf_z(x, y_front), surf_z(x, y_back)
        if zf is None or zb is None:
            return []
        top = max(zf, zb) + h * (0.35 + 0.65 * e)
        hv += [(x, y_front, zf - 0.004), (x, y_front - 0.02, top), (x, y_back, top - 0.003), (x, y_back, zb - 0.004)]
        lv += [(x * 0.9, y_back - 0.002, top - 0.006), (x * 0.9, y_back - 0.002, zb + (top - zb) * 0.45)]
    for i in range(n - 1):
        a, b = 4 * i, 4 * (i + 1)
        hf += [(a, b, b + 1, a + 1), (a + 1, b + 1, b + 2, a + 2), (a + 2, b + 2, b + 3, a + 3)]
        c, d = 2 * i, 2 * (i + 1)
        lf.append((c, d, d + 1, c + 1))
    k = 4 * (n - 1)
    hf += [(3, 2, 1, 0), (k, k + 1, k + 2, k + 3)]
    hsg = mesh_from("Brake3Housing", hv, hf, "Gloss")
    lens = mesh_from("Brake3", lv, lf, "BrakeLight")
    for o, want in ((hsg, None), (lens, Vector((0, -1, 0)))):
        me = o.data
        bm2 = bmesh.new(); bm2.from_mesh(me)
        bmesh.ops.recalc_face_normals(bm2, faces=bm2.faces)
        if want is not None:
            for f in bm2.faces:
                f.normal_update()
                if f.normal.dot(want) < 0:
                    f.normal_flip()
        bm2.to_mesh(me); bm2.free()
    return [hsg, lens]


extra = brake_lip()


def _closed(name, verts, faces, mat_name="Gloss"):
    o = mesh_from(name, verts, faces, mat_name)
    bm4 = bmesh.new(); bm4.from_mesh(o.data)
    bmesh.ops.recalc_face_normals(bm4, faces=bm4.faces)
    bm4.to_mesh(o.data); bm4.free()
    return o


def _loft(rings):
    """Faces joining equal-length closed rings, capped at both ends."""
    m = len(rings[0])
    verts = [v for r in rings for v in r]
    faces = []
    for i in range(len(rings) - 1):
        for q in range(m):
            a0, a1 = i * m + q, i * m + (q + 1) % m
            faces.append((a0, a1, a1 + m, a0 + m))
    faces.append(tuple(range(m))[::-1])
    faces.append(tuple((len(rings) - 1) * m + q for q in range(m)))
    return verts, faces


def rear_wing(hw=0.62, yl=-1.83, chord=0.24, lift=0.15, post_x=0.40):
    """A black rear spoiler: a thin wing blade on two slim stands, with small
    end plates, sitting where the old ducktail lip was."""
    def deck(x, y):
        h = bvh.ray_cast(Vector((x, y, 4.0)), Vector((0, 0, -1)))
        return h[0].z if h[0] is not None else None

    base = max(deck(0.0, yl - chord * u) or 0.95 for u in (0.0, 0.5, 1.0))
    zb = base + lift
    # blade cross-section (u along the chord, dz), trailing edge tipped up
    prof = [(0.0, 0.0), (0.06, 0.011), (0.3, 0.017), (0.7, 0.012), (1.0, 0.005),
            (1.0, -0.004), (0.65, -0.006), (0.25, -0.006), (0.04, -0.004)]
    aoa = 0.12

    def sect(x, dz_off=0.0):
        return [(x, yl - u * chord, zb + dz + u * chord * aoa + dz_off) for u, dz in prof]

    xs = [-hw + 2 * hw * i / 12 for i in range(13)]
    # the blade bows down a little at its tips, like a real wing
    v, f = _loft([sect(x, -0.012 * (abs(x) / hw) ** 2) for x in xs])
    parts = [_closed("RearWing", v, f)]
    # end plates
    for sg in (1, -1):
        x0, x1 = sg * hw, sg * (hw + 0.012)
        tip = zb - 0.012
        ring = [(yl + 0.01, tip - 0.035), (yl - chord - 0.012, tip - 0.02 + chord * aoa),
                (yl - chord - 0.012, tip + 0.045 + chord * aoa), (yl + 0.01, tip + 0.022)]
        v, f = _loft([[(x, y, z) for y, z in ring] for x in (x0, x1)])
        parts.append(_closed("RearWingPlate", v, f))
    # stands: slim tapered plates from the deck up under the blade
    for sg in (1, -1):
        rings = []
        for x in (sg * post_x - 0.008, sg * post_x + 0.008):
            yb0, yb1 = yl - chord * 0.3, yl - chord * 0.85
            yt0, yt1 = yl - chord * 0.42, yl - chord * 0.72
            zb0 = (deck(x, yb0) or base) - 0.01
            zb1 = (deck(x, yb1) or base) - 0.01
            rings.append([(x, yb0, zb0), (x, yb1, zb1),
                          (x, yt1, zb + 0.72 * chord * aoa - 0.002), (x, yt0, zb + 0.42 * chord * aoa - 0.002)])
        v, f = _loft(rings)
        parts.append(_closed("RearWingStand", v, f))
    return join(parts, "RearWing") if len(parts) > 1 else parts[0]


# playtest: "make the spoiler wider and higher" (was hw 0.62, lift 0.15, chord 0.24)
extra.append(rear_wing(hw=0.82, chord=0.30, lift=0.27, post_x=0.50))


def rear_patch(name, x0, x1, z0, z1, mat_name, nx=16, nz=3, off=0.005, slant=0.0):
    """A thin panel laid on the back of the car: every corner is found by a
    ray from behind, so it follows the curved tail. slant lifts the top edge
    towards the outer end (|x| = x1), for lamps that sweep up at the corners."""
    verts, faces = [], []
    for i in range(nx + 1):
        x = x0 + (x1 - x0) * i / nx
        k = (abs(x) - min(abs(x0), abs(x1))) / max(1e-6, abs(abs(x1) - abs(x0)))
        for j in range(nz + 1):
            z = z0 + (z1 + slant * k - z0) * j / nz
            h = bvh.ray_cast(Vector((x, -4.0, z)), Vector((0, 1, 0)))
            y = h[0].y if h[0] is not None else -2.0
            verts.append((x, y - off, z))
    for i in range(nx):
        for j in range(nz):
            a0 = i * (nz + 1) + j
            faces.append((a0, a0 + nz + 1, a0 + nz + 2, a0 + 1))
    o = mesh_from(name, verts, faces, mat_name)
    for poly in o.data.polygons:   # face out of the back of the car
        if poly.normal.y > 0:
            poly.flip()
    return o


# The tail (playtest: "fix the back of the Vanta, fix the lights"): proper
# lamp clusters at both corners, sweeping up at the outer ends, joined by a
# slim light bar across the back, like a modern coupe. Both use the red lens
# material (the bright tail-lamp one washed out to peach over a big area).
for sg in (1, -1):
    extra.append(rear_patch("TailCorner", sg * 0.46, sg * 0.84, 0.765, 0.845, "TailLens", nx=12, nz=4, slant=0.03))
    extra.append(rear_patch("TailCornerTrim", sg * 0.44, sg * 0.86, 0.75, 0.86, "Gloss", nx=12, nz=4, off=0.003, slant=0.03))
    # a thin bright LED line along the top of each lamp and down its outer
    # end, like a modern light signature (the night flares sit on these)
    extra.append(rear_patch("TailLED", sg * 0.49, sg * 0.82, 0.828, 0.838, "Taillight", nx=12, nz=1, off=0.008, slant=0.028))
    extra.append(rear_patch("TailLEDEnd", sg * 0.80, sg * 0.82, 0.775, 0.862, "Taillight", nx=1, nz=4, off=0.008))
extra.append(rear_patch("TailBar", -0.46, 0.46, 0.795, 0.818, "TailLens", nx=24, nz=1))
extra.append(rear_patch("TailBarTrim", -0.46, 0.46, 0.785, 0.828, "Gloss", nx=24, nz=1, off=0.003))

# window trim: trace the side windows as seen from the side (where the side
# glass shows next to the body), and lay a 2 cm bright strip along that outline
sbm = bmesh.new()
sbm.from_mesh(glass.data)
bmesh.ops.delete(sbm, geom=[f for f in sbm.faces if abs(f.normal.x) < 0.45], context="FACES")
side_gvh = BVHTree.FromBMesh(sbm)
sbm.free()
STEP = 0.008


def on_side(q, sgn):
    """A point on the outermost surface (body or side glass) seen from that side."""
    o, d = Vector((3.0 * sgn, q.y, q.z)), Vector((-sgn, 0, 0))
    xs = [h[0].x for h in (bvh.ray_cast(o, d), side_gvh.ray_cast(o, d)) if h[0] is not None]
    x = (max(x * sgn for x in xs) * sgn) if xs else 0.9 * sgn
    return (x + 0.003 * sgn, q.y, q.z)

ys = [-2.0 + STEP * i for i in range(int(3.6 / STEP))]
zs = [0.78 + STEP * j for j in range(int(0.45 / STEP))]
verts, faces = [], []
for sgn in (1, -1):
    org_x, d = 3.0 * sgn, Vector((-sgn, 0, 0))
    grid = {}
    segs = []
    for i, y in enumerate(ys):
        for j, z in enumerate(zs):
            o = Vector((org_x, y, z))
            hg, hb = side_gvh.ray_cast(o, d), bvh.ray_cast(o, d)
            if hg[0] is not None and (hb[0] is None or hg[3] < hb[3] - 0.004):
                grid[i, j] = (1, hg[0].x)
            elif hb[0] is not None:
                grid[i, j] = (0, hb[0].x)
    # marching squares on "side glass shows here"; only where body borders glass
    def mid(p, q):
        (i0, j0), (i1, j1) = p, q
        return ((ys[i0] + ys[i1]) / 2, (zs[j0] + zs[j1]) / 2)
    for i in range(len(ys) - 1):
        for j in range(len(zs) - 1):
            cs = [(i, j), (i + 1, j), (i + 1, j + 1), (i, j + 1)]
            if not all(c in grid for c in cs):
                continue
            g = [grid[c][0] for c in cs]
            if all(g) or not any(g):
                continue
            outer = max(grid[c][1] * sgn for c in cs) * sgn
            pts = [mid(cs[k], cs[(k + 1) % 4]) for k in range(4) if g[k] != g[(k + 1) % 4]]
            for k in range(0, len(pts) - 1, 2):
                segs.append((pts[k], pts[k + 1], outer))
    # join the little segments into smooth outlines, then lay one strip along each
    key = lambda q: (round(q[0] / STEP * 2), round(q[1] / STEP * 2))
    ends = {}
    for n_, (p0, p1, ox) in enumerate(segs):
        ends.setdefault(key(p0), []).append(n_)
        ends.setdefault(key(p1), []).append(n_)
    used = set()
    for start in range(len(segs)):
        if start in used:
            continue
        used.add(start)
        p0, p1, ox = segs[start]
        chain = [(p0, ox), (p1, ox)]
        for forward in (True, False):
            while True:
                tip = chain[-1][0] if forward else chain[0][0]
                nxt = [m for m in ends.get(key(tip), []) if m not in used]
                if not nxt:
                    break
                m = nxt[0]
                used.add(m)
                q0, q1, qx = segs[m]
                far = q1 if key(q0) == key(tip) else q0
                if forward:
                    chain.append((far, qx))
                else:
                    chain.insert(0, (far, qx))
        if len(chain) < 20:
            continue
        P = [Vector((ox, y, z)) for (y, z), ox in chain]
        closed = (P[0] - P[-1]).length < STEP * 1.5
        for _ in range(30):                 # take the stairs out
            Q = P[:]
            for i in range(len(P)):
                if not closed and i in (0, len(P) - 1):
                    continue
                Q[i] = (P[i - 1] + P[i] * 2 + P[(i + 1) % len(P)]) / 4
            P = Q
        P = P[::3] + ([P[-1]] if (len(P) - 1) % 3 else [])
        for i in range(len(P) - 1):
            a0, a1 = P[i], P[i + 1]
            t = Vector((0, a1.y - a0.y, a1.z - a0.z))
            if t.length < 1e-6:
                continue
            t.normalize()
            pp = Vector((0, -t.z, t.y)) * 0.009
            b0, b1 = Vector((0, a0.y, a0.z)) - t * 0.001, Vector((0, a1.y, a1.z)) + t * 0.001
            base = len(verts)
            verts += [on_side(q, sgn) for q in (b0 + pp, b0 - pp, b1 - pp, b1 + pp)]
            faces.append((base, base + 1, base + 2, base + 3))
gbm.free()
if faces:
    trim = mesh_from("WindowTrim", verts, faces, "Chrome")
    for poly in trim.data.polygons:
        if poly.normal.x * poly.center.x < 0:
            poly.flip()
    extra.append(trim)
details = join([details] + extra if details else extra, "Details")

# 9. hierarchy and names the game reads (material names without the G_ prefix)
root = bpy.data.objects.new("vanta", None)
sc.collection.objects.link(root)
for o in (body, mirrors, glass, interior, *wheels.values()):
    if o:
        o.parent = root
if details:
    details.parent = body
for m in [m for m in bpy.data.materials if not m.name.startswith("G_")]:
    bpy.data.materials.remove(m)   # the source's own (their names would clash)
for m in list(bpy.data.materials):
    if m.name.startswith("G_"):
        m.name = m.name[2:]
for o in [o for o in sc.objects if o.type == "MESH"]:
    print("part %-10s %6d tris %s" % (o.name, tris(o), [s.material.name for s in o.material_slots if s.material]))
print("concept: total %d triangles" % sum(tris(o) for o in sc.objects if o.type == "MESH"))

bpy.ops.object.select_all(action="SELECT")
bpy.ops.export_scene.gltf(filepath=OUT, export_format="GLB", export_yup=True,
                          export_apply=True, export_materials="EXPORT", export_image_format="NONE")
print("concept: wrote", OUT)
