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

import bpy
from mathutils import Vector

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
    place_car()
    # The game sets these at run time; here each part gets its real look.
    look = {   # name: (colour, metallic, roughness)
        "Paint": (PAINT.get(COLOUR, (0.62, 0.02, 0.015)), 0.35, 0.22),
        "Gloss": ((0.012, 0.012, 0.014), 0.0, 0.08),
        "Glass": ((0.01, 0.012, 0.015), 0.0, 0.03),
        "GlassTint": ((0.01, 0.012, 0.015), 0.0, 0.03),
        "Trim": ((0.03, 0.03, 0.032), 0.0, 0.5),
        "Interior": ((0.02, 0.02, 0.02), 0.0, 0.8),
        "Chrome": ((0.9, 0.9, 0.9), 1.0, 0.08),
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


def main():
    scene = setup()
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
