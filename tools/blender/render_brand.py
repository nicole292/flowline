"""Renders the store art from the Havoc: the square app-icon picture and a
wide shot for the Google Play feature graphic. Night studio: dark sky, a
wet road that reflects the car, warm rim light, the halo headlights lit.
The text and light streaks are added afterwards by tools/art/make_store_art.py.

  blender -b --factory-startup -P tools/blender/render_brand.py -- [samples]
"""
import math
import os
import sys

import bpy
from mathutils import Vector

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
CAR = os.path.join(ROOT, "assets", "vehicles", "havoc.glb")
OUT = os.path.join(ROOT, "docs", "store", "src")
ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
SAMPLES = int(ARGS[0]) if ARGS else 128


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
    # The game sets these at run time; here each part gets its real look.
    look = {   # name: (colour, metallic, roughness)
        "Paint": ((0.62, 0.02, 0.015), 0.35, 0.22),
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


def main():
    os.makedirs(OUT, exist_ok=True)
    scene = setup()
    # Low front three-quarter: the halo headlights and the long bonnet.
    shoot(scene, os.path.join(OUT, "brand_icon.png"), (1024, 1024), (-2.3, 5.6, 0.75), (0.05, 0.2, 0.55), 34)
    shoot(scene, os.path.join(OUT, "brand_icon_b.png"), (1024, 1024), (-3.9, 4.2, 1.1), (0.1, -0.4, 0.45), 30)
    # Wide: the car on the right third for the feature graphic.
    shoot(scene, os.path.join(OUT, "brand_wide.png"), (2048, 1000), (-4.4, 6.2, 0.8), (3.4, -2.4, 0.55), 30)


main()
