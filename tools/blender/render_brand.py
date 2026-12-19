"""Renders the store art from one garage car (the red Vortex): the square
app-icon picture and a wide shot for the Google Play feature graphic. Night
studio: dark sky, a wet road with lane lines that reflects the car, rim
lights, the headlights lit. Text and the flow line are added afterwards by
tools/art/make_brand.py.

  blender -b --factory-startup -P tools/blender/render_brand.py -- [samples] [car] [preview dir] [colour]
  (final art: -- 128 vortex "" vortex_red)
"""
import math
import os
import sys

import bmesh
import bpy
from mathutils import Matrix, Vector

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
SAMPLES = int(ARGS[0]) if ARGS else 128
CAR_ID = ARGS[1] if len(ARGS) > 1 else "vortex"
COLOUR = ARGS[3] if len(ARGS) > 3 else CAR_ID   # e.g. kairos_red
PREVIEW = ARGS[2] if len(ARGS) > 2 else ""   # a folder: one quick front shot only
CAR = os.path.join(ROOT, "assets", "vehicles", CAR_ID + ".glb")
OUT = os.path.join(ROOT, "docs", "store", "src")
PAINT = {   # a colour that suits each car
    "havoc": (0.62, 0.02, 0.015), "vortex": (0.9, 0.32, 0.0), "kairos": (0.02, 0.05, 0.3),
    "tempesta": (0.62, 0.02, 0.015), "zenith": (0.75, 0.78, 0.82), "nyx": (0.02, 0.02, 0.025),
    "aether": (0.9, 0.32, 0.0), "kairos_red": (0.7, 0.015, 0.01), "vortex_red": (0.7, 0.015, 0.01), "solstice": (0.85, 0.55, 0.0), "vanta": (0.02, 0.15, 0.55),
}


def principled(m):
    if not m.use_nodes:
        m.use_nodes = True
    return m.node_tree.nodes.get("Principled BSDF")


def emissive(m, color, strength):
    b = principled(m)
    if b is None:
        return
    b.inputs["Base Color"].default_value = (*color, 1)
    b.inputs["Emission Color"].default_value = (*color, 1)
    b.inputs["Emission Strength"].default_value = strength


def clean_intake():
    """The Vortex's lower intake: inside its chrome frame sat a ragged dark trim
    piece with red paint showing in the gaps. In the picture the piece goes and
    intake_mask() makes the whole mouth one even gloss black (render only: the
    game model is unchanged)."""
    det = bpy.data.objects.get("Details")
    if CAR_ID != "vortex" or det is None:
        return
    bpy.context.view_layer.update()
    mats = [m.name.split(".")[0] if m else "" for m in det.data.materials]
    bm = bmesh.new()
    bm.from_mesh(det.data)
    drop = []
    for f in bm.faces:
        v = det.matrix_world @ f.calc_center_median()
        if mats[f.material_index] == "Trim" and v.y > 2.05 and v.z < 0.4:
            drop.append(f)
    bmesh.ops.delete(bm, geom=drop, context="FACES_ONLY")
    bm.to_mesh(det.data)
    bm.free()


def intake_mask(m):
    """Paint turns gloss black inside the intake (car space before centring:
    nose past y 2.05, below z 0.34, |x| under 0.72)."""
    nt = m.node_tree
    paint = principled(m)
    out = nt.nodes["Material Output"]
    black = nt.nodes.new("ShaderNodeBsdfPrincipled")
    black.inputs["Base Color"].default_value = (0.012, 0.012, 0.014, 1)
    black.inputs["Roughness"].default_value = 0.08
    coord = nt.nodes.new("ShaderNodeTexCoord")
    sep = nt.nodes.new("ShaderNodeSeparateXYZ")
    nt.links.new(coord.outputs["Object"], sep.inputs["Vector"])
    lo = Vector((0.0, 2.05, 0.34))

    def cmp(sock, op, val):
        n = nt.nodes.new("ShaderNodeMath")
        n.operation = op
        nt.links.new(sock, n.inputs[0])
        n.inputs[1].default_value = val
        return n.outputs[0]

    ax = nt.nodes.new("ShaderNodeMath")
    ax.operation = "ABSOLUTE"
    nt.links.new(sep.outputs["X"], ax.inputs[0])
    f = cmp(sep.outputs["Y"], "GREATER_THAN", lo.y)
    for extra in (cmp(sep.outputs["Z"], "LESS_THAN", lo.z), cmp(ax.outputs[0], "LESS_THAN", 0.72)):
        mul = nt.nodes.new("ShaderNodeMath")
        mul.operation = "MULTIPLY"
        nt.links.new(f, mul.inputs[0])
        nt.links.new(extra, mul.inputs[1])
        f = mul.outputs[0]
    mix = nt.nodes.new("ShaderNodeMixShader")
    nt.links.new(f, mix.inputs[0])
    nt.links.new(paint.outputs[0], mix.inputs[1])
    nt.links.new(black.outputs[0], mix.inputs[2])
    nt.links.new(mix.outputs[0], out.inputs["Surface"])


def place_car():
    """Centre the car on the origin, wheels on the ground, nose to +Y."""
    meshes = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    roots = [o for o in bpy.context.scene.objects if o.parent is None]
    bpy.context.view_layer.update()
    pts, lamp = [], []
    for o in meshes:
        mw = o.matrix_world
        names = [m.name.split(".")[0] if m else "" for m in o.data.materials]
        for p in o.data.polygons:
            v = mw @ p.center
            pts.append(v)
            if p.material_index < len(names) and names[p.material_index] == "Headlight":
                lamp.append(v)
    lo = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
    hi = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
    mid = (lo + hi) * 0.5
    flip = bool(lamp) and sum(v.y for v in lamp) / len(lamp) < mid.y
    pivot = bpy.data.objects.new("Pivot", None)
    bpy.context.scene.collection.objects.link(pivot)
    for o in roots:
        o.parent = pivot
    pivot.location = (-mid.x, -mid.y, -lo.z)
    if flip:
        pivot.rotation_euler = (0, 0, math.pi)
        pivot.location = (mid.x, mid.y, -lo.z)
    print("CAR", CAR_ID, "size", tuple(round(c, 2) for c in hi - lo), "flip", flip)


REAR_LAMP_REACH = 1.2   # metres: far enough for the wheel, too short for the road


def rear_wheel_light(scene):
    """The bright headlights sit just ahead of the front wheel and shine silver
    in its insides; the rear wheel had nothing there and looked dark red inside.
    An unseen copy of the headlights the same distance ahead of the rear wheel,
    shining only on that wheel, so both wheels look the same."""
    fw = bpy.data.objects.get("Wheel_FL")
    rw = bpy.data.objects.get("Wheel_RL")
    det = bpy.data.objects.get("Details")
    if fw is None or rw is None or det is None:
        return
    bpy.context.view_layer.update()
    mats = [m.name.split(".")[0] if m else "" for m in det.data.materials]
    if "Headlight" not in mats:
        return
    bm = bmesh.new()
    bm.from_mesh(det.data)
    bm.transform(det.matrix_world)
    keep = mats.index("Headlight")
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.material_index != keep or
                               f.calc_center_median().x > 0], context="FACES")   # the near side's lamps
    bm.transform(Matrix.Translation(rw.matrix_world.translation - fw.matrix_world.translation))
    # cut off what now lands behind the car: the wet road would show it as a pale blob
    tail = rw.matrix_world.translation.y - 0.75
    geom = bm.verts[:] + bm.edges[:] + bm.faces[:]
    bmesh.ops.bisect_plane(bm, geom=geom, plane_co=(0, tail, 0), plane_no=(0, -1, 0), clear_outer=True)
    me = bpy.data.meshes.new("RearWheelLamp")
    bm.to_mesh(me)
    bm.free()
    for m in det.data.materials:
        if m and m.name.split(".")[0] == "Headlight":   # glows only up close (the wheel), not in the road
            m = m.copy()
            nt = m.node_tree
            b = principled(m)
            path = nt.nodes.new("ShaderNodeLightPath")
            near = nt.nodes.new("ShaderNodeMath")
            near.operation = "LESS_THAN"
            near.inputs[1].default_value = REAR_LAMP_REACH
            nt.links.new(path.outputs["Ray Length"], near.inputs[0])
            k = nt.nodes.new("ShaderNodeMath")
            k.operation = "MULTIPLY"
            k.inputs[1].default_value = b.inputs["Emission Strength"].default_value
            nt.links.new(near.outputs[0], k.inputs[0])
            nt.links.new(k.outputs[0], b.inputs["Emission Strength"])
        me.materials.append(m)
    o = bpy.data.objects.new("RearWheelLamp", me)
    scene.collection.objects.link(o)
    o.visible_camera = False
    o.visible_shadow = False
    o.visible_transmission = False
    only = bpy.data.collections.new("RearWheel")   # its metal only, never the tyre
    bpy.ops.object.select_all(action="DESELECT")
    rw.select_set(True)
    bpy.context.view_layer.objects.active = rw
    bpy.ops.mesh.separate(type="MATERIAL")
    for w in [w for w in scene.objects if w.type == "MESH" and w.name.startswith("Wheel_RL")]:
        if w.data.polygons and w.data.materials[w.data.polygons[0].material_index].name.split(".")[0] != "Tire":
            only.objects.link(w)
    o.light_linking.receiver_collection = only


def setup():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.samples = SAMPLES
    scene.cycles.use_denoising = True
    scene.cycles.device = "CPU"
    scene.view_settings.view_transform = "AgX"
    scene.view_settings.look = "AgX - Punchy"
    # Night sky: deep blue, a little lighter low down.
    world = bpy.data.worlds.new("W")
    world.use_nodes = True
    nt = world.node_tree
    bg = nt.nodes["Background"]
    grad = nt.nodes.new("ShaderNodeTexGradient")
    ramp = nt.nodes.new("ShaderNodeValToRGB")
    coord = nt.nodes.new("ShaderNodeTexCoord")
    sep = nt.nodes.new("ShaderNodeSeparateXYZ")
    nt.links.new(coord.outputs["Generated"], sep.inputs["Vector"])
    nt.links.new(sep.outputs["Z"], ramp.inputs["Fac"])
    ramp.color_ramp.elements[0].position = 0.48
    ramp.color_ramp.elements[0].color = (0.03, 0.05, 0.11, 1)
    ramp.color_ramp.elements[1].position = 0.62
    ramp.color_ramp.elements[1].color = (0.004, 0.006, 0.016, 1)
    nt.links.new(ramp.outputs["Color"], bg.inputs["Color"])
    bg.inputs["Strength"].default_value = 1.0
    del grad
    scene.world = world

    bpy.ops.import_scene.gltf(filepath=CAR)
    clean_intake()
    place_car()
    # The game sets these at run time; here each part gets its real look.
    look = {   # name: (colour, metallic, roughness)
        "Paint": (PAINT.get(COLOUR, (0.62, 0.02, 0.015)), 0.35, 0.22),
        "Gloss": ((0.012, 0.012, 0.014), 0.0, 0.08),
        "Glass": ((0.01, 0.012, 0.015), 0.0, 0.03),
        "GlassTint": ((0.01, 0.012, 0.015), 0.0, 0.03),
        "Trim": ((0.03, 0.03, 0.032), 0.0, 0.5),
        "Interior": ((0.02, 0.02, 0.02), 0.0, 0.8),
        "Chrome": ((0.78, 0.78, 0.8), 1.0, 0.24),   # as in the game: brake discs, exhaust tips
        "Reflector": ((0.9, 0.9, 0.9), 1.0, 0.1),
        "Rim": ((0.5, 0.52, 0.55), 1.0, 0.22),
        "Tire": ((0.02, 0.02, 0.022), 0.0, 0.85),
        "Caliper": ((0.6, 0.03, 0.02), 0.2, 0.4),
        "Plate": ((0.85, 0.85, 0.82), 0.0, 0.35),
        "BrakeLight": ((0.16, 0.01, 0.01), 0.0, 0.08),
    }
    for m in bpy.data.materials:
        b = principled(m)
        if b is None:
            continue
        n = m.name.split(".")[0]
        if n in look:
            c, met, rough = look[n]
            b.inputs["Base Color"].default_value = (*c, 1)
            b.inputs["Metallic"].default_value = met
            b.inputs["Roughness"].default_value = rough
            b.inputs["Transmission Weight"].default_value = 0.0
            b.inputs["Alpha"].default_value = 1.0
            if n == "Paint":
                b.inputs["Coat Weight"].default_value = 1.0
                b.inputs["Coat Roughness"].default_value = 0.03
        elif n == "Headlight":
            emissive(m, (0.85, 0.92, 1.0), 40.0)
        elif n in ("Taillight", "TailLens"):
            emissive(m, (1.0, 0.02, 0.01), 6.0)

    if CAR_ID == "vortex":   # the intake mouth: gloss black up to a straight edge
        for m in bpy.data.objects["Body"].data.materials:
            if m and m.name.split(".")[0] == "Paint":
                intake_mask(m)

    # Wet asphalt: dark and glossy, so the car and its lamps reflect.
    bpy.ops.mesh.primitive_plane_add(size=600)
    g = bpy.context.active_object
    gm = bpy.data.materials.new("Road")
    gm.use_nodes = True
    gb = gm.node_tree.nodes["Principled BSDF"]
    gb.inputs["Base Color"].default_value = (0.012, 0.013, 0.016, 1)
    gb.inputs["Roughness"].default_value = 0.14
    g.data.materials.append(gm)

    def area(name, loc, rot, size, color, energy):
        light = bpy.data.lights.new(name, "AREA")
        light.size = size
        light.color = color
        light.energy = energy
        o = bpy.data.objects.new(name, light)
        o.location = loc
        o.rotation_euler = [math.radians(a) for a in rot]
        scene.collection.objects.link(o)

    # glTF import: the car's nose points to Blender +Y.
    # a long strip overhead: the shine line running along the paint
    strip = bpy.data.lights.new("Strip", "AREA")
    strip.shape = "RECTANGLE"
    strip.size, strip.size_y = 0.6, 5.0
    strip.color = (0.8, 0.86, 1.0)
    strip.energy = 2600
    so = bpy.data.objects.new("Strip", strip)
    so.location = (0.4, -2.6, 4.6)   # its reflection in the road falls behind the car
    scene.collection.objects.link(so)
    area("Top", (0, 0, 6), (0, 0, 0), 5.0, (0.75, 0.82, 1.0), 500)          # soft cool roof light
    area("RimL", (-5.0, -3.5, 1.6), (70, 0, -55), 3.0, (1.0, 0.55, 0.2), 1800)   # warm rim, behind left
    area("RimR", (5.0, -3.0, 1.4), (70, 0, 55), 3.0, (0.35, 0.55, 1.0), 1000)    # cool rim, behind right
    area("Front", (-2.5, 6.0, 1.2), (80, 0, -160), 2.0, (1.0, 0.9, 0.8), 300)    # a little on the nose
    rear_wheel_light(scene)
    # Lane dashes sliding past fast: the camera's motion blur turns them into
    # speed streaks while the car stays sharp.
    dm = bpy.data.materials.new("Dash")
    dm.use_nodes = True
    db = dm.node_tree.nodes["Principled BSDF"]
    db.inputs["Base Color"].default_value = (0.75, 0.75, 0.72, 1)
    db.inputs["Roughness"].default_value = 0.4
    lanes = bpy.data.objects.new("Lanes", None)
    scene.collection.objects.link(lanes)
    for lx in (-2.0, 2.0):
        for k in range(-12, 13):
            bpy.ops.mesh.primitive_plane_add(size=1, location=(lx, k * 9.0, 0.004))
            d = bpy.context.active_object
            d.scale = (0.14, 3.0, 1)
            d.data.materials.append(dm)
            d.parent = lanes
    scene.frame_set(1)
    lanes.location = (0, 0, 0)
    lanes.keyframe_insert("location", frame=0)
    lanes.location = (0, -6.0, 0)   # 6 m in one frame: the road rushing by
    lanes.keyframe_insert("location", frame=2)
    for fc in lanes.animation_data.action.fcurves:
        for kp in fc.keyframe_points:
            kp.interpolation = "LINEAR"
    scene.render.use_motion_blur = True
    scene.render.motion_blur_shutter = 1.0

    # the overhead strip lights only the car, so it never makes a white blob in the road
    carset = bpy.data.collections.new("CarOnly")
    for o in scene.objects:
        if o.type == "MESH" and o != g and not o.name.startswith("Plane"):
            carset.objects.link(o)
    so.light_linking.receiver_collection = carset
    for o in scene.objects:   # the lamps themselves never show in the wet road
        if o.type == "LIGHT" and o.name != "Strip":
            o.visible_glossy = False
    return scene


def shoot(scene, path, res, loc, target, lens):
    scene.render.resolution_x, scene.render.resolution_y = res
    cam = bpy.data.objects.new("Cam", bpy.data.cameras.new("Cam"))
    cam.data.lens = lens
    scene.collection.objects.link(cam)
    scene.camera = cam
    cam.location = loc
    d = Vector(target) - Vector(loc)
    cam.rotation_euler = d.to_track_quat("-Z", "Y").to_euler()
    scene.render.filepath = path
    bpy.ops.render.render(write_still=True)
    bpy.data.objects.remove(cam)


SHOTS = [   # icon candidates: (camera, look-at, lens)
    ((-2.9, 4.4, 0.42), (0.25, -0.1, 0.62), 24),   # low and close, nose leading
    ((-1.4, 5.2, 0.55), (0.35, 0.0, 0.55), 30),    # nearly head-on, slight angle
    ((-3.6, 2.6, 0.7), (0.0, -0.3, 0.5), 26),      # side three-quarter, full profile
    ((-3.3, 5.6, 0.75), (0.15, -0.3, 0.85), 44),   # front three-quarter, low: the icon
    ((-3.0, 5.2, 0.55), (0.2, -0.3, 0.85), 40),
    ((-3.8, 5.0, 0.9), (0.2, -0.2, 0.85), 44),
]
ICON_SHOT = 4


def night_scenery(scene):
    """The icon's world: a night highway behind the car. Street lamps, the
    tail lights of the traffic ahead and the city far off, all far enough to
    blur into soft lights behind the sharp car (camera depth of field)."""
    def glow(name, color, strength):
        m = bpy.data.materials.new(name)
        emissive(m, color, strength)
        return m
    lamp = glow("LampGlow", (1.0, 0.62, 0.3), 60.0)
    tail = glow("TailGlow", (1.0, 0.03, 0.01), 40.0)
    head = glow("HeadGlow", (0.9, 0.93, 1.0), 40.0)
    def ball(loc, r, m):
        bpy.ops.mesh.primitive_uv_sphere_add(radius=r, location=loc, segments=12, ring_count=8)
        o = bpy.context.active_object
        o.data.materials.append(m)
        return o
    for k in range(1, 14):   # street lamps both sides, every 22 m
        y = -6.0 - k * 22.0
        for x in (-9.0, 9.0):
            ball((x, y, 7.0), 0.35, lamp)
    import random
    rnd = random.Random(7)
    for k in range(9):   # cars ahead: pairs of tail lights, some oncoming headlights
        y = -18.0 - k * 14.0 - rnd.random() * 8.0
        lane = rnd.choice((-4.0, 0.0, 4.0))
        for dx in (-0.7, 0.7):
            ball((lane + dx, y, 0.8), 0.09, tail)
    for k in range(5):
        y = -30.0 - k * 26.0
        for dx in (-0.7, 0.7):
            ball((-12.0 + dx, y, 0.75), 0.1, head)
    wins = [glow("Win%d" % i, c, e) for i, (c, e) in enumerate((
        ((1.0, 0.78, 0.5), 5.0), ((1.0, 0.85, 0.65), 3.0), ((0.75, 0.85, 1.0), 4.0), ((1.0, 0.7, 0.4), 2.0)))]
    for t in range(9):   # city towers behind the road: a grid of windows, some lit
        tx = -20.0 + t * 19.0 + rnd.uniform(-5, 5)
        ty = rnd.uniform(-175.0, -135.0)
        top = rnd.uniform(16, 44)
        for col in range(4):
            for row in range(int(top / 3.2)):
                if rnd.random() > 0.38:
                    continue
                bpy.ops.mesh.primitive_plane_add(size=1.0, location=(tx + col * 2.6, ty, 3 + row * 3.2), rotation=(math.pi / 2, 0, 0))
                o = bpy.context.active_object
                o.scale = (1.4, 1.0, 1)
                o.data.materials.append(rnd.choice(wins))


def shoot_dof(scene, path, res, loc, target, lens, fstop):
    scene.render.resolution_x, scene.render.resolution_y = res
    cam = bpy.data.objects.new("Cam", bpy.data.cameras.new("Cam"))
    cam.data.lens = lens
    cam.data.dof.use_dof = True
    cam.data.dof.focus_distance = (Vector(target) - Vector(loc)).length
    cam.data.dof.aperture_fstop = fstop
    scene.collection.objects.link(cam)
    scene.camera = cam
    cam.location = loc
    d = Vector(target) - Vector(loc)
    cam.rotation_euler = d.to_track_quat("-Z", "Y").to_euler()
    scene.render.filepath = path
    bpy.ops.render.render(write_still=True)
    bpy.data.objects.remove(cam)


ICON_NIGHT = [   # (camera, look-at, lens): a long lens from further back, like a car photo
    ((-4.6, 7.6, 0.85), (0.3, -0.5, 0.55), 50),   # front three-quarter
    ((-3.2, 8.6, 0.6), (0.4, -0.3, 0.55), 62),     # lower, more head-on: the halo lamps
    ((-6.0, 6.4, 0.75), (0.5, -0.6, 0.5), 50),    # more side, the long body
]


def main():
    scene = setup()
    # The app icon: FL_ICON_DIR=docs/store/src FL_ICON_RES=1024 FL_ICON_ONLY=1 (-> icon_night_1.png)
    if os.environ.get("FL_ICON_DIR"):   # icon candidates on a night highway
        night_scenery(scene)
        res = int(os.environ.get("FL_ICON_RES", "640"))
        only = os.environ.get("FL_ICON_ONLY")
        for i, (loc, tgt, lens) in enumerate(ICON_NIGHT):
            if only is not None and str(i) != only:
                continue
            shoot_dof(scene, os.path.join(os.environ["FL_ICON_DIR"], "icon_night_%d.png" % i), (res, res), loc, tgt, lens, 0.6)
        return
    if PREVIEW:
        rear = len(ARGS) > 4 and ARGS[4] == "rear"   # a look at the wing
        todo = [(9, ((-3.4, -5.4, 1.6), (0.0, -0.8, 0.7), 34))] if rear else list(enumerate(SHOTS))[3:]
        for i, (loc, tgt, lens) in todo:
            shoot(scene, os.path.join(PREVIEW, "%s_%d.png" % (COLOUR, i)), (640, 640), loc, tgt, lens)
        return
    os.makedirs(OUT, exist_ok=True)
    # Low front three-quarter: the halo headlights and the long bonnet.
    loc, tgt, lens = SHOTS[ICON_SHOT]
    shoot(scene, os.path.join(OUT, "brand_icon.png"), (1024, 1024), loc, tgt, lens)
    # Wide: the car on the right third for the feature graphic.
    shoot(scene, os.path.join(OUT, "brand_wide.png"), (2048, 1000), (-4.4, 6.2, 0.8), (3.4, -2.4, 0.55), 30)


main()
