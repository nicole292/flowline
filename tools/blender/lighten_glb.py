"""Makes a lighter traffic copy of a player car .glb: same parts and materials,
fewer triangles (the Vanta comes from import_concept.py, not build_body.py).

Run:  blender -b -P tools/blender/lighten_glb.py -- assets/vehicles/vanta.glb assets/vehicles/tr_vanta.glb 0.3
"""
import bpy, sys

ARGS = sys.argv[sys.argv.index("--") + 1:]
SRC, OUT = ARGS[0], ARGS[1]
RATIO = float(ARGS[2]) if len(ARGS) > 2 else 0.3

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=SRC)
total = 0
for o in bpy.data.objects:
    if o.type != "MESH":
        continue
    n = sum(len(p.vertices) - 2 for p in o.data.polygons)
    if n > 600:
        r = RATIO * (0.6 if o.name.startswith("Interior") else 1.4 if o.name == "Body" else 1.0)   # interior: barely seen; body: keep the shape
        m = o.modifiers.new("lighten", "DECIMATE")
        m.ratio = r
        m.use_collapse_triangulate = True
        bpy.context.view_layer.objects.active = o
        bpy.ops.object.select_all(action="DESELECT")
        o.select_set(True)
        bpy.ops.object.modifier_apply(modifier=m.name)
    n2 = sum(len(p.vertices) - 2 for p in o.data.polygons)
    total += n2
    print("part %-14s %6d -> %6d tris" % (o.name, n, n2))
print("total", total)
bpy.ops.export_scene.gltf(filepath=OUT, export_format="GLB", export_apply=True, export_yup=True)
print("wrote", OUT)
