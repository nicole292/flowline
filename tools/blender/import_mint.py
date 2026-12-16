"""Turns a downloaded CC0 car model (mint.gg: one textured mesh) into a FLOWLINE car.

    blender -b -P tools/blender/import_mint.py -- --only zenith

Source GLBs live outside the repo in ../flowline_raw/mint/ (CC0 1.0 Universal,
https://mint.gg/free-3d-models/<slug>). For each car this:
  * turns it to face +Y (the game's forward) and scales it to the car's real length;
  * cuts the four wheels out by geometry (Wheel_FL/FR/RL/RR, origin at the hub) so
    the game can spin and steer them;
  * shrinks the texture to 1024 px and writes a mask texture beside the model,
    assets/vehicles/<id>_mask.png, per texel: R paint, G glass, B rim, A lamp.
    The car paint shader (shaders/car_paint.gdshader, textured mode) paints the
    R texels in the garage colour with clear coat, turns G texels into glossy
    glass, tints B texels with the rim colour and lights A texels with the brake
    lights / headlights. Everything else keeps the original texture (grilles,
    vents, badges, lamp detail).
Body and wheels share one material, "PaintTex", so a car is one material.
"""
import bpy
import bmesh
import math
import os
import sys

import numpy as np
from mathutils import Vector, Matrix

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_cars as bc   # the game's own wheels: spoked rims (garage rim colours), tyres, brakes

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
RAW = os.path.join(ROOT, "..", "flowline_raw", "mint")
OUT_DIR = os.path.join(ROOT, "assets", "vehicles")
PREVIEW_DIR = os.path.join(ROOT, "previews")
TEX = 1024

# id: source file, real length (m), the body colour as it is in the texture
# (display values 0..1; found automatically unless "paint" is given), how far a
# texel may be from it and still be paint.
CARS = {
    # pipes: exhaust tips as fractions of the half width (flames come out of them),
    # pipe_z / plate_z: their heights (m); spokes / twin_spokes: the game wheels' style.
    # vanta now comes from the Khronos Car Concept (tools/blender/import_concept.py);
    # its old settings stay here for reference.
    "vanta": dict(replaced="tools/blender/import_concept.py", cabin=True, two_seater=True, src="red-sports-car.glb", L=4.48, W=2.12, head_box=(0.5, 0.92, 0.08, 0.68, 0.42, 0.8), spokes=5, twin_spokes=True, pipes=[-0.55, 0.55], tail="pair", hue_tol=0.12),
    "kestrel": dict(src="red-hot-hatchback.glb", L=4.06, W=2.02, spokes=6, pipes=[0.55], tail="pair", tail_h=0.09, tail_wrap=0.34),
    "meridian": dict(wheel="mesh", src="drift-sedan.glb", head_box=(0.3, 1.0, 0.0, 0.8, 0.4, 0.95), head_pink=True, head_pale=0.4, L=4.86, wheel_slack=0.07, W=2.09, spokes=10, pipes=[-0.62, -0.5, 0.5, 0.62]),
    "brute": dict(head_zmin=0.55, src="muscle-car-convertible.glb", L=4.78, W=2.16, spokes=5, pipes=[-0.6, 0.6], tail="pair", tail_h=0.08,
                  side_paint=True, side_z=0.12),
    "ronin": dict(wheel="mesh", src="1990s-tuner-coupe.glb", L=4.45, W=2.15, paint=(0.40, 0.56, 0.80), spokes=6, twin_spokes=True,
                  pipes=[-0.08, 0.08], tail_band=(0.72, 0.95)),
    "halcyon": dict(wheel="mesh", src="grand-tourer-coupe.glb", L=4.76, glass_zone=[(0.18, 0.67, 0.99), (0.04, 0.2, 0.97, 0.52)], W=2.17, paint=(0.40, 0.33, 0.34), tol=0.24, spokes=10, twin_spokes=True, pipes=[-0.6, -0.48, 0.48, 0.6], tail="bar", plate_z=0.6),
    "solstice": dict(src="purple-sports-car.glb", L=4.56, W=2.22, spokes=10, pipes=[-0.5, 0.5]),
    "vortex": dict(detail_min=(0.11, 0.24), glass_zone=(0.3, 0.74, 0.97), src="green-sports-car.glb", L=4.72, W=2.28, spokes=6, twin_spokes=True, pipes=[-0.1, 0.1]),
    "zenith": dict(src="blue-sports-car.glb", L=4.92, glass_zone=(0.33, 0.73, 1.05), W=2.26, paint=(0.21, 0.28, 0.54), spokes=10, pipes=[]),
}

# Traffic (the game repaints them at random): lighter hulls, no exhausts.
# Wrecks are the same models crumpled at one end (crush: end, side, seed);
# the patrol car keeps its own livery and gets a flashing light bar.
T = "../mint_traffic/"
TRAFFIC = {
    "t_sedan": dict(src=T + "silver-sedan-car.glb", L=4.65, W=1.80, spokes=5, paint=(0.70, 0.715, 0.73), tol=0.24),
    "t_hatch": dict(src=T + "blue-hatchback-car.glb", L=3.95, W=1.74, spokes=5),
    "t_suv": dict(src=T + "white-suv.glb", L=4.75, W=1.93, spokes=6, H=1.80, H_from=0.9, side_paint=True, side_z=0.2),
    "t_van": dict(src=T + "white-delivery-van.glb", L=5.25, W=2.00, spokes=5),
    "t_pickup": dict(src=T + "single-cab-pickup-truck.glb", L=5.35, W=1.96, spokes=6),
    "t_truck": dict(src=T + "white-box-truck.glb", L=7.6, W=2.30, spokes=10, hull_res=(110, 64), plate_z=0.72, tail="pair", tail_z=0.8, tail_h=0.1, H=3.45, glass_from=0.7,
                    flip=True),
    "t_bus": dict(src=T + "city-transit-bus.glb", L=12.0, W=2.50, spokes=10, hull_res=(150, 64), plate_z=0.6,
                  H=3.2, keep_livery=True),
    "t_police": dict(src="../mint_police/black-and-white-police-car.glb", L=4.65, W=1.80, spokes=5,
                     keep_livery=True, siren=True),
}
for _id, _c in TRAFFIC.items():
    _c.setdefault("hull_res", (80, 64))
    _c.setdefault("pipes", [])
    _c["traffic"] = True
for _w, (_b, _end, _side, _seed) in {"t_sedan_wreck": ("t_sedan", "front", 1.0, 11),
                                    "t_hatch_wreck": ("t_hatch", "rear", -1.0, 12),
                                    "t_suv_wreck": ("t_suv", "front", -1.0, 13)}.items():
    TRAFFIC[_w] = dict(TRAFFIC[_b], crush=(_end, _side, _seed))
CARS.update(TRAFFIC)
# These are now original bodies built by tools/blender/build_body.py (the Mint
# sources were AI-generated and lumpy); their settings stay here for reference.
for _n in ("meridian", "kestrel", "brute", "ronin", "halcyon", "solstice", "vortex", "zenith",
           "t_sedan", "t_police", "t_hatch", "t_suv", "t_van", "t_pickup", "t_truck", "t_bus",
           "t_sedan_wreck", "t_hatch_wreck", "t_suv_wreck"):
    CARS[_n]["replaced"] = "tools/blender/build_body.py"

# Motorcycles: rider placement measured on each model (at L=2.05): grip (x, y, z)
# of the right grip, pelvis on the seat, right ankle on the peg; plate (y, z).
BIKES = {
    "raptor": dict(src="red-sport-bike-motorcycle.glb", L=2.05, style="sport", grip=(0.40, 0.43, 1.11),
                   pelvis=(0, -0.33, 1.06), ankle=(0.17, -0.27, 0.62), lean=1.0, plate=(-0.93, 0.84)),
    "nomad": dict(src="blue-street-motorbike.glb", L=2.05, style="naked", grip=(0.39, 0.32, 1.24),
                  pelvis=(0, -0.28, 1.0), ankle=(0.18, -0.18, 0.42), lean=0.4, plate=(-0.84, 0.79),
                  paint=(0.12, 0.28, 0.78)),
    "t_moto": dict(src="red-commuter-motorcycle.glb", L=2.05, style="naked", grip=(0.38, 0.29, 1.29),
                   pelvis=(0, -0.28, 1.05), ankle=(0.17, -0.10, 0.46), lean=0.15, plate=(-0.99, 0.68),
                   paint=(0.80, 0.16, 0.14), wheel_r={"Wheel_R": 0.305}),
}

# face label bits, rasterised into texture space
HUB, TYRE, UPPER, REAR, FRONT, BODY, ZONE, TAILBAND, FILL, TOP, NOGLASS, SIDE = 1, 2, 4, 8, 16, 32, 64, 128, 256, 512, 1024, 2048


def clear():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    _WHEEL_TEMPLATES.clear()


def base_image(mat):
    for n in mat.node_tree.nodes:
        if n.type == "TEX_IMAGE" and n.image:
            if any(l.to_socket.name == "Base Color" for l in mat.node_tree.links if l.from_node == n):
                return n.image
    return None


def import_car(cfg):
    bpy.ops.import_scene.gltf(filepath=os.path.join(RAW, cfg["src"]))
    meshes = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    bpy.ops.object.select_all(action="DESELECT")
    for o in meshes:
        o.select_set(True)
    bpy.context.view_layer.objects.active = meshes[0]
    if len(meshes) > 1:
        bpy.ops.object.join()
    body = bpy.context.view_layer.objects.active
    bpy.ops.object.parent_clear(type="CLEAR_KEEP_TRANSFORM")
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    for o in list(bpy.context.scene.objects):
        if o != body:
            bpy.data.objects.remove(o, do_unlink=True)
    me = body.data
    co = np.empty(len(me.vertices) * 3)
    me.vertices.foreach_get("co", co)
    co = co.reshape(-1, 3)
    mn, mx = co.min(0), co.max(0)
    s = cfg["L"] / (mx[1] - mn[1])
    # match the car's width in the game (collisions use the model's width, mirrors and all)
    sx = cfg["W"] / ((mx[0] - mn[0]) * s) if cfg.get("W") else 1.0
    # Mint models point their nose down -Y; the game's cars point +Y.
    centre = Vector(((mn[0] + mx[0]) / 2, (mn[1] + mx[1]) / 2, mn[2]))
    me.transform(Matrix.Rotation(0.0 if cfg.get("flip") else math.pi, 4, "Z") @ Matrix.Diagonal((s * sx, s, s, 1.0)) @ Matrix.Translation(-centre))
    print("width scale %.2f" % sx)
    if cfg.get("H"):   # generated trucks run tall: lower everything above the wheels (they stay round)
        z0 = cfg.get("H_from", 1.2)
        top = (mx[2] - mn[2]) * s
        k = (cfg["H"] - z0) / (top - z0)
        for v in me.vertices:
            if v.co.z > z0:
                v.co.z = z0 + (v.co.z - z0) * k
        print("height %.2f -> %.2f" % (top, cfg["H"]))
    me.update()
    body.name = "Body"
    cut = cfg.get("cut_tail")   # (metres from the tail, below this height): e.g. a drag car's wheelie bar
    if cut:
        bm = bmesh.new()
        bm.from_mesh(me)
        y_min = min(v.co.y for v in bm.verts)
        gone = [f for f in bm.faces if f.calc_center_median().y < y_min + cut[0]
                and f.calc_center_median().z < cut[1]]
        bmesh.ops.delete(bm, geom=gone, context="FACES")
        loose = [v for v in bm.verts if not v.link_faces]
        bmesh.ops.delete(bm, geom=loose, context="VERTS")
        bm.to_mesh(me)
        bm.free()
        me.update()
        print("cut %d tail faces" % len(gone))
    return body


def find_wheels(me):
    """Hubs from the four ground-contact patches; radius from the tread normals:
    a tread point at height z whose normal tips down by nz lies on a circle of
    radius z / (1 + nz) whose centre is r above the ground."""
    co = np.empty(len(me.vertices) * 3)
    me.vertices.foreach_get("co", co)
    co = co.reshape(-1, 3)
    nr = np.empty(len(me.vertices) * 3)
    me.vertices.foreach_get("normal", nr)
    nr = nr.reshape(-1, 3)
    hw = np.abs(co[:, 0]).max()
    low = (co[:, 2] < 0.05) & (np.abs(co[:, 0]) > 0.55 * hw)   # tyres are outboard; skirts and diffusers are not
    wheels = {}
    for name, sy, sx in (("Wheel_FL", 1, -1), ("Wheel_FR", 1, 1), ("Wheel_RL", -1, -1), ("Wheel_RR", -1, 1)):
        q = low & (co[:, 0] * sx > 0) & (co[:, 1] * sy > 0)
        if q.sum() < 10:
            raise RuntimeError("no ground contact at " + name)
        y0, y1 = co[q, 1].min(), co[q, 1].max()
        x_in, x_out = np.abs(co[q, 0]).min(), np.abs(co[q, 0]).max()
        yc = (y0 + y1) / 2
        band = (np.abs(co[:, 0]) > x_in) & (np.abs(co[:, 0]) < x_out) & (co[:, 0] * sx > 0) \
            & (np.abs(co[:, 1] - yc) < 0.6) & (co[:, 2] > 0.05) & (co[:, 2] < 0.32) \
            & (np.abs(nr[:, 0]) < 0.3) & (nr[:, 2] > -0.92) & (nr[:, 2] < -0.25)
        est = co[band, 2] / (1.0 + nr[band, 2])
        est = est[(est > 0.22) & (est < 0.5)]
        r = float(np.median(est)) if len(est) > 5 else (y1 - y0) * 0.9
        wheels[name] = dict(c=Vector((sx * (x_in + x_out) / 2, yc, r)), r=r, sx=sx,
                            x_in=x_in - 0.03, x_out=x_out + 0.03)
        print("%s centre=(%.2f %.2f %.2f) r=%.3f" % (name, sx * (x_in + x_out) / 2, yc, r, r))
    for a, b in (("Wheel_FL", "Wheel_FR"), ("Wheel_RL", "Wheel_RR")):   # one size per axle, mirrored
        r = (wheels[a]["r"] + wheels[b]["r"]) / 2
        y = (wheels[a]["c"].y + wheels[b]["c"].y) / 2
        x = (abs(wheels[a]["c"].x) + abs(wheels[b]["c"].x)) / 2
        for n in (a, b):
            w = wheels[n]
            w["r"] = r
            w["c"] = Vector((w["sx"] * x, y, r))
    return wheels


def wheel_of(face_verts, centre, wheels, slack=0.0):
    """Which wheel a face belongs to (all its corners inside the wheel's drum);
    slack widens the drum for cambered / poked-out wheels."""
    for n, w in wheels.items():
        if w.get("bike"):   # one wheel on the centre line, as wide as its tyre
            if all(math.hypot(v.y - w["c"].y, v.z - w["c"].z) <= w["r"] * 1.03 + 0.01 + slack
                   and abs(v.x) < w["x_out"] + slack for v in face_verts):
                return n
            continue
        if centre.x * w["sx"] <= 0:
            continue
        if all(math.hypot(v.y - w["c"].y, v.z - w["c"].z) <= w["r"] * 1.03 + 0.01 + slack
               and w["x_in"] - slack < abs(v.x) < w["x_out"] + slack for v in face_verts):
            return n
    return None


def face_labels(me, wheels, slack=0.0, zone=None, band=None, fill=None, glass_from=None, side_z=0.3):
    zones = [] if not zone else ([zone] if isinstance(zone[0], (int, float)) else list(zone))
    H = max(v.co.z for v in me.vertices)
    ys = [v.co.y for v in me.vertices]
    y_min, y_max = min(ys), max(ys)
    hw = max(abs(v.co.x) for v in me.vertices)
    labels = np.zeros(len(me.polygons), dtype=np.int32)
    owner = [None] * len(me.polygons)
    for p in me.polygons:
        vs = [me.vertices[i].co for i in p.vertices]
        c = p.center
        w = wheel_of(vs, c, wheels, slack)
        if w:
            owner[p.index] = w
            d = math.hypot(c.y - wheels[w]["c"].y, c.z - wheels[w]["c"].z)
            labels[p.index] = HUB if d < wheels[w]["r"] * 0.72 else TYRE
            continue
        b = BODY
        if c.z > 0.55 * H:
            b |= UPPER
        if c.y < y_min + 0.55 and p.normal.y < 0.2:
            b |= REAR
        if c.y > y_max - 0.65 and p.normal.y > -0.2:
            b |= FRONT
        if band and c.y < y_min + 0.35 and p.normal.y < -0.3 and band[0] < c.z < band[1]:
            b |= TAILBAND   # where the tail lights are, for models whose lenses aren't red
        # glass zones (from, to as fractions of the length from the tail, window line z):
        # the greenhouse, for windows the texture can't tell from paint
        t = (c.y - y_min) / (y_max - y_min)
        for zn in zones:
            narrow = len(zn) > 3   # 4th value: only within this fraction of the half width (flat glass allowed)
            if zn[0] < t < zn[1] and c.z > zn[2] and (abs(c.x) < zn[3] * hw if narrow else p.normal.z < 0.92):
                b |= ZONE
        if glass_from is not None and t < glass_from:
            b |= NOGLASS   # e.g. a truck's box: windows only in the cab
        if p.normal.z > 0.55:
            b |= TOP
        if abs(p.normal.x) > 0.75 and not b & (FRONT | REAR) and c.z > side_z:
            b |= SIDE   # door and flank panels
        if fill is not None and fill[p.index]:
            b |= FILL   # rebuilt surface away from the original: nothing reliable to project
        labels[p.index] = b
    return labels, owner


def rasterise(me, labels):
    """Each face's label bits painted over its UV triangle(s), TEX x TEX, and
    which face each texel belongs to (-1: none)."""
    out = np.zeros((TEX, TEX), dtype=np.int32)
    fid = np.full((TEX, TEX), -1, dtype=np.int32)
    uv = me.uv_layers.active.data
    for p in me.polygons:
        pts = [uv[li].uv for li in p.loop_indices]
        lab = labels[p.index]
        for k in range(1, len(pts) - 1):
            tri = np.array([[pts[0].x, pts[0].y], [pts[k].x, pts[k].y], [pts[k + 1].x, pts[k + 1].y]]) % 1.0
            tri *= TEX
            x0, y0 = np.floor(tri.min(0)).astype(int)
            x1, y1 = np.ceil(tri.max(0)).astype(int)
            x0, y0 = max(x0, 0), max(y0, 0)
            x1, y1 = min(x1, TEX - 1), min(y1, TEX - 1)
            if x1 < x0 or y1 < y0:
                continue
            gx, gy = np.meshgrid(np.arange(x0, x1 + 1) + 0.5, np.arange(y0, y1 + 1) + 0.5)
            (ax, ay), (bx, by), (cx, cy) = tri
            den = (by - cy) * (ax - cx) + (cx - bx) * (ay - cy)
            if abs(den) < 1e-9:
                continue
            l1 = ((by - cy) * (gx - cx) + (cx - bx) * (gy - cy)) / den
            l2 = ((cy - ay) * (gx - cx) + (ax - cx) * (gy - cy)) / den
            inside = (l1 >= -0.02) & (l2 >= -0.02) & (1 - l1 - l2 >= -0.02)
            block = out[y0:y1 + 1, x0:x1 + 1]
            block[inside] |= lab
            fid[y0:y1 + 1, x0:x1 + 1][inside] = p.index
    # grow labels into empty texels (UV seams, mip bleeding), never over others
    for _ in range(3):
        empty = out == 0
        grown = out.copy()
        for dy, dx in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            grown = np.where(empty & (grown == 0), np.roll(np.roll(out, dy, 0), dx, 1), grown)
        out = grown
    return out, fid


def shrink(px):
    h, w = px.shape[:2]
    f = h // TEX
    return px.reshape(TEX, f, TEX, f, -1).mean((1, 3)) if f > 1 else px


def grow(b):
    """Boolean 3x3 dilation."""
    out = b.copy()
    for dy, dx in ((1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (1, -1), (-1, 1), (-1, -1)):
        out |= np.roll(np.roll(b, dy, 0), dx, 1)
    return out


def smooth(m):
    """3x3 box blur: soft mask edges, no stair steps."""
    acc = np.zeros_like(m)
    for dy in (-1, 0, 1):
        for dx in (-1, 0, 1):
            acc += np.roll(np.roll(m, dy, 0), dx, 1)
    return acc / 9.0


def blur(m, passes):
    for _ in range(passes):
        m = smooth(m)
    return m


def pad(a, used, n=24):
    """Edge padding: copies each used texel's value outwards into the unused texels
    around it, so mipmaps and filtering never mix in the unrelated texture there
    (which shows up on the car as dark grime along every UV seam)."""
    a = a.copy()
    filled = used.copy()
    one = a.ndim == 2
    if one:
        a = a[:, :, None]
    for _ in range(n):
        acc = np.zeros_like(a)
        cnt = np.zeros(filled.shape, dtype=np.float32)
        for dy in (-1, 0, 1):
            for dx in (-1, 0, 1):
                if dy or dx:
                    f = np.roll(np.roll(filled, dy, 0), dx, 1)
                    acc += np.roll(np.roll(a, dy, 0), dx, 1) * f[:, :, None]
                    cnt += f
        new = ~filled & (cnt > 0)
        a[new] = acc[new] / cnt[new][:, None]
        filled |= new
    return a[:, :, 0] if one else a


def make_textures(name, img, lab, fid, cfg):
    w, h = img.size
    px = np.empty(w * h * 4, dtype=np.float32)
    img.pixels.foreach_get(px)   # 8-bit image: display (sRGB) values 0..1
    rgb = shrink(px.reshape(h, w, 4))[:, :, :3]
    mx, mn = rgb.max(2), rgb.min(2)
    sat = (mx - mn) / np.maximum(mx, 1e-3)
    lum = rgb @ np.array([0.3, 0.59, 0.11])
    # the body colour: the most common colour on the lower body (not wheels, not glass)
    body = ((lab & BODY) > 0) & ((lab & UPPER) == 0) & (lum > 0.15)
    q = np.floor(rgb[body] * 12).astype(int)
    keys = q[:, 0] * 144 + q[:, 1] * 12 + q[:, 2]
    mode = np.bincount(keys).argmax()
    ref = rgb[body][keys == mode].mean(0)
    colourful = body & (sat > 0.35) & (mx > 0.18)
    if colourful.sum() > 0.15 * body.sum():   # a coloured car: its most common clear colour
        qc = np.floor(rgb[colourful] * 12).astype(int)
        kc = qc[:, 0] * 144 + qc[:, 1] * 12 + qc[:, 2]
        ref = rgb[colourful][kc == np.bincount(kc).argmax()].mean(0)
    if cfg.get("paint"):
        ref = np.array(cfg["paint"])
    print("paint ref", np.round(ref, 3), "share of lower body %.2f" % ((keys == mode).mean()))
    allb = ((lab & BODY) > 0)
    qa = np.floor(rgb[allb] * 12).astype(int)
    ka = qa[:, 0] * 144 + qa[:, 1] * 12 + qa[:, 2]
    cnt = np.bincount(ka)
    for k in np.argsort(cnt)[::-1][:6]:
        print("  cluster", np.round(rgb[allb][ka == k].mean(0), 3), "share %.2f" % (cnt[k] / len(ka)))
    if "--debug" in sys.argv:
        up = ((lab & UPPER) > 0)
        qu = np.floor(rgb[up] * 12).astype(int)
        ku = qu[:, 0] * 144 + qu[:, 1] * 12 + qu[:, 2]
        cu = np.bincount(ku)
        for k in np.argsort(cu)[::-1][:8]:
            print("  upper", np.round(rgb[up][ku == k].mean(0), 3), "share %.2f" % (cu[k] / len(ku)))
    dist = np.linalg.norm(rgb - ref, axis=2)
    ref_max, ref_min = ref.max(), ref.min()
    ref_sat = (ref_max - ref_min) / max(ref_max, 1e-3)

    def hue(c):
        r, g, b = c[..., 0], c[..., 1], c[..., 2]
        m, n = c.max(-1), c.min(-1)
        d = np.maximum(m - n, 1e-5)
        h = np.where(m == r, ((g - b) / d) % 6, np.where(m == g, (b - r) / d + 2, (r - g) / d + 4))
        return h / 6.0
    wheel = (lab & (HUB | TYRE)) > 0
    tol = cfg.get("tol", 0.2)
    if ref_sat > 0.3:   # a coloured car: paint is "this hue, clearly coloured" (smudges, shade and all)
        dh = np.abs(hue(rgb) - float(hue(ref)))
        dh = np.minimum(dh, 1 - dh)
        ht = cfg.get("hue_tol", 0.07)
        paint = np.clip((ht - dh) / 0.03, 0, 1) * np.clip((sat - 0.45 * ref_sat) / (0.15 * ref_sat), 0, 1) \
            * (mx > 0.08) * ~wheel
    else:   # white / grey / black car: close to the colour itself
        paint = np.clip((tol - dist) / (0.35 * tol), 0, 1) * ~wheel
    glassy = ((sat < 0.45) & (mx > 0.04) & (mx < 0.6)) | ((sat < 0.15) & (mx < 0.85))
    # Windows, decided per triangle: high on the car and mostly window-coloured.
    # (Per texel they look just like the light smudges in the paint.)
    valid = fid >= 0
    nf = int(fid.max()) + 1
    upper = (lab & UPPER) > 0
    # window texels: window-coloured and not paint, or (tinted glass) much darker than the paint
    winlike = upper & ((glassy & (paint < 0.5)) | ((mx < 0.5 * ref.max()) & (sat < 0.9 * max(ref_sat, 0.2))))
    hits = np.bincount(fid[valid], weights=winlike[valid].astype(np.float64), minlength=nf)
    total = np.bincount(fid[valid], minlength=nf).astype(np.float64)
    glass_face = (hits / np.maximum(total, 1)) > 0.5
    window = np.zeros_like(valid)
    window[valid] = glass_face[fid[valid]]
    # no lone window specks (a single misjudged tile reads as a hole in the paint)
    opened = window.copy()
    for _ in range(3):
        opened = ~grow(~opened)
    for _ in range(3):
        opened = grow(opened)
    window &= opened
    window |= (lab & ZONE) > 0
    if cfg.get("bike"):   # dark seats, tanks and engines are not windows
        window = (lab & ZONE) > 0
    if ref_sat > 0.3:
        # light, greyish smudges (baked highlights) inside painted panels: paint them too
        closed = paint > 0.5
        for _ in range(8):
            closed = grow(closed)
        for _ in range(8):
            closed = ~grow(~closed)
        smudge = closed & (sat < 0.35) & (mx > 0.25) & ~wheel & ~window
        paint = np.maximum(paint, smudge.astype(np.float32))
    # Specks: dark / off-colour flecks inside painted panels (the generated texture is
    # noisy) read as grime. Fill small holes in the paint, and paint every triangle
    # that is mostly paint already, keeping lamps, windows and wheels.
    lampish = (((lab & REAR) > 0) & (rgb[:, :, 0] > 0.07) & (rgb[:, :, 0] > 1.5 * rgb[:, :, 1])
               & (rgb[:, :, 0] > 1.5 * rgb[:, :, 2])) | (((lab & FRONT) > 0) & (mn > 0.72))
    lampish &= paint < 0.5
    true_paint = paint > 0.5   # (shade is taken from these only, not from the filled flecks)
    fillable = ~wheel & ~window & ~lampish & valid
    closed = paint > 0.5
    for _ in range(5):
        closed = grow(closed)
    for _ in range(5):
        closed = ~grow(~closed)
    pf = np.bincount(fid[valid], weights=(paint[valid] > 0.5).astype(np.float64), minlength=nf) / np.maximum(total, 1)
    face_paint = np.zeros_like(valid)
    face_paint[valid] = pf[fid[valid]] > 0.55
    paint = np.maximum(paint, ((closed | face_paint) & fillable).astype(np.float32))
    paint = np.maximum(paint, (((lab & FILL) > 0) & ~window).astype(np.float32))
    paint = paint * ~window   # a window triangle is all glass
    glass = np.maximum((upper & glassy & ~wheel).astype(np.float32) * (1 - paint), window.astype(np.float32))
    if cfg.get("bike"):
        glass = window.astype(np.float32)
    if cfg.get("clean_edges"):
        # clean outlines: blur (only over texels the car uses), then re-sharpen,
        # so window and paint edges are smooth curves and small flecks vanish
        vf = valid.astype(np.float32)

        def nblur(m, k):
            return blur(m * vf, k) / np.maximum(blur(vf, k), 1e-3)

        def sstep(a, b, x):
            t = np.clip((x - a) / (b - a), 0.0, 1.0)
            return t * t * (3 - 2 * t)
        # windows by majority of window-like texels high on the car (not tile by tile)
        wl = ((winlike & upper) | ((lab & ZONE) > 0)).astype(np.float32)
        win_f = sstep(0.42, 0.58, nblur(wl, cfg.get("win_blur", 36))) * ((lab & NOGLASS) == 0)
        # bonnet, roof and boot lid: paint unless glass or a dark accent
        top = ((lab & TOP) > 0) & (lum > 0.22) & ~wheel & ((lab & UPPER) > 0)
        paint = np.maximum(paint, top.astype(np.float32))
        if cfg.get("side_paint", not cfg.get("traffic")):   # vents and decals on the doors read as smudges
            paint = np.maximum(paint, (((lab & SIDE) > 0) & ~wheel).astype(np.float32))
        paint = sstep(0.4, 0.6, nblur(np.maximum(paint, window.astype(np.float32) * 0), 14)) * (1 - win_f)
        glass = win_f
        window = win_f > 0.5
    if cfg.get("side_paint") and not cfg.get("clean_edges"):
        paint = np.maximum(paint, (((lab & SIDE) > 0) & ~wheel & ~window).astype(np.float32))
    rim = (((lab & HUB) > 0) & (lum > 0.25)).astype(np.float32)
    red = (rgb[:, :, 0] > 0.07) & (rgb[:, :, 0] > 1.5 * rgb[:, :, 1]) & (rgb[:, :, 0] > 1.5 * rgb[:, :, 2])   # dark red lenses too
    white = (mn > 0.72) & (dist > tol)
    if cfg.get("head_zmin") and cfg.get("_me") is not None:   # chrome bumpers below the lamps are not lamps
        fz = np.array([p.center.z for p in cfg["_me"].polygons])
        tz = np.where(fid >= 0, fz[np.maximum(fid, 0)], 0.0)
        white &= tz > cfg["head_zmin"]
    lamp = ((((lab & REAR) > 0) & red) | (((lab & FRONT) > 0) & white)).astype(np.float32) * (paint < 0.05)
    hb = cfg.get("head_box")
    if hb and cfg.get("_me") is not None:
        # Headlamps the texture paints pale grey (they pass for smudges in the
        # paint): faces in the lamp zone (|x| from..to, metres back from the nose,
        # height) that are pale, or whose mirror image is, are lamps: both sides alike.
        me_ = cfg["_me"]
        nfc = len(me_.polygons)
        vf = fid >= 0
        cnt = np.bincount(fid[vf], minlength=nfc).astype(np.float64)
        if cfg.get("head_pink"):   # lenses the generator tinted pink
            look = (rgb[:, :, 0] - rgb[:, :, 1] > 0.07) & (rgb[:, :, 2] - rgb[:, :, 1] > 0.02) & (mx > 0.3)
        else:
            look = (mn > 0.46) & (sat < 0.3)
        pale = np.bincount(fid[vf], weights=look[vf].astype(np.float64),
                           minlength=nfc) / np.maximum(cnt, 1)
        cen = np.array([tuple(p.center) for p in me_.polygons])
        nose = cen[:, 1].max()
        inbox = ((np.abs(cen[:, 0]) > hb[0]) & (np.abs(cen[:, 0]) < hb[1]) & (nose - cen[:, 1] > hb[2])
                 & (nose - cen[:, 1] < hb[3]) & (cen[:, 2] > hb[4]) & (cen[:, 2] < hb[5]))
        idx = np.flatnonzero(inbox)
        mir = cen[idx] * np.array([-1, 1, 1])
        near = idx[np.argmin(((mir[:, None, :] - cen[idx][None, :, :]) ** 2).sum(2), axis=1)]
        is_lamp = np.zeros(nfc, dtype=bool)
        is_lamp[idx] = np.maximum(pale[idx], pale[near]) > cfg.get("head_pale", 0.62)
        hl = np.zeros(valid.shape, dtype=np.float32)
        hl[vf] = is_lamp[fid[vf]]
        # a clean outline: blurred within the used texels, re-thresholded a little inside
        # (the faces' own edges zigzag)
        vfl = vf.astype(np.float32)
        hl = blur(hl * vfl, 5) / np.maximum(blur(vfl, 5), 1e-3)
        hl = np.clip((hl - 0.5) / 0.12, 0, 1) * vf
        lamp = np.maximum(lamp, hl)
        paint = paint * (1 - hl)
        print("head_box: %d lamp faces" % int(is_lamp.sum()))
    lamp = np.maximum(lamp, (((lab & TAILBAND) > 0) & (paint < 0.05) & ~window).astype(np.float32))
    if cfg.get("keep_livery"):   # every body panel is "paint" (glossy), its colours kept
        paint = (valid & ~wheel).astype(np.float32) * (1 - glass) * (1 - lamp)
    paint, glass, rim, lamp = (pad(m.astype(np.float32), valid) for m in (paint, glass, rim, lamp))
    paint, glass, rim, lamp = smooth(paint), smooth(glass), smooth(rim), smooth(lamp)
    # painted texels keep only their light/shade (as grey) for the shader to tint
    ref_l = float(ref @ np.array([0.3, 0.59, 0.11]))
    # only the broad light and shade: blurred within the paint, so smudges vanish
    pm = (true_paint & (paint > 0.5)).astype(np.float32)
    soft = blur(lum * pm, 6) / np.maximum(blur(pm, 6), 1e-3)
    soft = np.where(pm > 0, soft, lum)
    soft = np.where(pm > 0, soft, blur(lum * pm, 12) / np.maximum(blur(pm, 12), 1e-3))   # flecks: nearby paint
    shade = np.clip(soft / max(ref_l, 0.05), 0.8, 1.08)[:, :, None] * 0.5
    size = TEX
    if cfg.get("hires") and h > TEX:
        # Player cars: the model's own texture at full resolution (lamps, grilles,
        # badges and vents stay sharp), and the paint flat. The generated texture has
        # reflections painted into it (light streaks, dark blotches); real paint is
        # one colour, and its light and shade come from the lighting, so the paint
        # texels hold plain 0.5 grey (the shader tints it). Masks stay at TEX: their
        # edges are smooth curves anyway.
        f = h // TEX
        size = h

        def upn(m):
            return np.repeat(np.repeat(m, f, 0), f, 1)
        P = smooth(upn(paint.astype(np.float32)))
        V = upn(valid)
        rgb = px.reshape(h, w, 4)[:, :, :3]
        if not cfg.get("keep_livery"):
            rgb = rgb * (1 - P[:, :, None]) + 0.5 * P[:, :, None]
        rgb = pad(np.where(V[:, :, None], rgb, 0).astype(np.float32), V, 32)
    else:
        if not cfg.get("keep_livery"):
            rgb = rgb * (1 - paint[:, :, None]) + shade * paint[:, :, None]
        rgb = pad(np.where(valid[:, :, None], rgb, 0).astype(np.float32), valid)
    print("mask cover: paint %.2f glass %.2f rim %.3f lamp %.3f" % (
        paint.mean(), glass.mean(), rim.mean(), lamp.mean()))
    base = bpy.data.images.new(name + "_base", size, size, alpha=False)
    base.pixels.foreach_set(np.dstack([rgb, np.ones((size, size))]).astype(np.float32).ravel())
    mask = bpy.data.images.new(name + "_mask", TEX, TEX, alpha=True)
    mask.colorspace_settings.name = "Non-Color"
    mask.pixels.foreach_set(np.dstack([paint, glass, rim, lamp]).astype(np.float32).ravel())
    mask.filepath_raw = os.path.join(OUT_DIR, name + "_mask.png")
    mask.file_format = "PNG"
    mask.save()
    base.filepath_raw = os.path.join(bpy.app.tempdir, name + "_base.png")
    base.file_format = "PNG"
    base.save()
    return base, mask


def paint_tex_material(base):
    m = bpy.data.materials.new("PaintTex")
    m.use_nodes = True
    nt = m.node_tree
    b = nt.nodes["Principled BSDF"]
    t = nt.nodes.new("ShaderNodeTexImage")
    t.image = base
    nt.links.new(t.outputs["Color"], b.inputs["Base Color"])
    b.inputs["Roughness"].default_value = 0.5
    return m


def fair(me, iters):
    """Taubin fairing (alternating shrink / inflate Laplacian steps): irons out the
    dents and ripples of a generated surface without shrinking it, so the panels
    reflect like pressed metal. Open edges stay where they are."""
    if iters <= 0:
        return
    n = len(me.vertices)
    co = np.empty(n * 3)
    me.vertices.foreach_get("co", co)
    co = co.reshape(n, 3)
    ed = np.empty(len(me.edges) * 2, dtype=np.int64)
    me.edges.foreach_get("vertices", ed)
    a, b = ed[0::2], ed[1::2]
    deg = (np.bincount(a, minlength=n) + np.bincount(b, minlength=n)).astype(np.float64)
    # boundary vertices: on an edge used by just one face
    ef = np.zeros(len(me.edges), dtype=np.int64)
    for p in me.polygons:
        for k in p.edge_keys:
            pass
    keymap = {tuple(sorted(e.vertices)): e.index for e in me.edges}
    for p in me.polygons:
        for k in p.edge_keys:
            ef[keymap[k]] += 1
    fixed = np.zeros(n, dtype=bool)
    fixed[a[ef == 1]] = True
    fixed[b[ef == 1]] = True
    move = (~fixed & (deg > 0))[:, None]

    def lap(x):
        acc = np.zeros_like(x)
        np.add.at(acc, a, x[b])
        np.add.at(acc, b, x[a])
        return acc / np.maximum(deg, 1)[:, None] - x

    for _ in range(iters):
        co = co + 0.5 * lap(co) * move
        co = co - 0.53 * lap(co) * move
    me.vertices.foreach_set("co", co.ravel())
    me.update()


def smooth_body(body, passes, normal_passes=10, fair_iters=0):
    """The generated surfaces are lumpy (crumpled-foil reflections). Weld the seams,
    even the shape out with volume-preserving Laplacian passes, then give the body
    soft averaged shading normals so the paint reflects in clean, flowing bands."""
    bm = bmesh.new()
    bm.from_mesh(body.data)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=0.0015)
    for _ in range(passes):
        bmesh.ops.smooth_laplacian_vert(bm, verts=bm.verts, lambda_factor=0.4, lambda_border=0.0,
                                        use_x=True, use_y=True, use_z=True, preserve_volume=True)
    bm.to_mesh(body.data)
    bm.free()
    me = body.data
    me.update()
    fair(me, fair_iters)
    for p in me.polygons:
        p.use_smooth = True
    n = len(me.vertices)
    nrm = np.empty(n * 3, dtype=np.float64)
    me.vertices.foreach_get("normal", nrm)
    nrm = nrm.reshape(n, 3)
    ed = np.empty(len(me.edges) * 2, dtype=np.int64)
    me.edges.foreach_get("vertices", ed)
    a, b = ed[0::2], ed[1::2]
    deg = np.bincount(a, minlength=n) + np.bincount(b, minlength=n)
    for _ in range(normal_passes):   # each pass: average with the neighbours
        acc = nrm.copy()
        np.add.at(acc, a, nrm[b])
        np.add.at(acc, b, nrm[a])
        nrm = acc / (deg + 1)[:, None]
        nrm /= np.maximum(np.linalg.norm(nrm, axis=1), 1e-9)[:, None]
    me.normals_split_custom_set_from_vertices([tuple(v) for v in nrm])
    me.update()


def add_extras(body, cfg):
    """A number plate on the tail (the game writes the player's text on it) and
    exhaust tips (the player car's flames come out of them)."""
    mats = bc.materials_for((0.6, 0.6, 0.6))
    surf = bc.Surface(body)
    me = body.data
    hw = max(abs(v.co.x) for v in me.vertices)
    mb = bc.MeshBuilder()
    z = cfg.get("plate_z", 0.45)
    y = surf.y_extent(0.0, z, False)
    if y is not None:
        mb.box((0, y - 0.004, z), (0.53, 0.012, 0.125), "Trim")
        mb.box((0, y - 0.009, z), (0.50, 0.008, 0.105), "Plate")
    tail = cfg.get("tail")   # "pair" / "bar": light strips for cars whose own lamps are lost in the paint
    if tail:
        y_back = surf.y_extent(0.0, z, False)
        ztop = z
        for i in range(100):   # top of the tail panel: highest point still close to the back
            zz = z + i * 0.01
            yy = surf.y_extent(0.0, zz, False)
            if yy is None or yy > y_back + 0.12:
                break
            ztop = zz
        tz = cfg.get("tail_z", ztop - 0.07)
        print("tail panel top %.2f, lights at %.2f" % (ztop, tz))
        hgt = cfg.get("tail_h", 0.06)
        spans = [(-0.9, 0.9)] if tail == "bar" else [(-0.9, -0.45), (0.45, 0.9)]
        for a, b in spans:
            xs = [hw * (a + (b - a) * i / 16) for i in range(17)]
            xs = [x for x in xs if (surf.y_extent(x, tz, False) or 9) < y_back + cfg.get("tail_wrap", 0.22)]   # not round the sides
            bc.ribbon(mb, surf, xs, tz, hgt + 0.02, False, "TailLens", out=0.008)
            bc.ribbon(mb, surf, xs, tz, hgt * 0.45, False, "Taillight", out=0.013)
    if mb.faces:
        d = mb.build("Details", mats, smooth=False)
        d.parent = body
    pz = cfg.get("pipe_z", 0.26)
    for e, fx in enumerate(cfg.get("pipes", [])):
        x = fx * hw
        y = surf.y_extent(x, pz, False)
        if y is None:
            continue
        rad = 0.045
        prof = [(rad - 0.007, 0.0), (rad, 0.0), (rad, -0.12), (rad - 0.007, -0.12)]
        sub = bc.MeshBuilder()
        sub.revolve(prof, 16, "Chrome")
        pipe = sub.build("Exhaust%d" % e, mats)
        pipe.rotation_euler = (0, 0, math.pi / 2)
        pipe.location = (x, y + 0.03, pz)
        pipe.parent = body


def roof_bar(me):
    """The light bar of a patrol car: the box of everything near the very top."""
    co = np.empty(len(me.vertices) * 3)
    me.vertices.foreach_get("co", co)
    co = co.reshape(-1, 3)
    top = co[:, 2].max()
    bar = co[co[:, 2] > top - 0.09]
    return bar.min(0), bar.max(0)


def add_siren(body, bar):
    """Flashing halves over the model's own light bar (SirenRed / SirenBlue: the
    game pulses them), on a dark base that hides how the hull rebuilt it."""
    mn, mx = bar
    mats = bc.materials_for((0.6, 0.6, 0.6))
    mb = bc.MeshBuilder()
    cx, cy = (mn[0] + mx[0]) / 2, (mn[1] + mx[1]) / 2
    w, d = max(mx[0] - mn[0], 0.9) + 0.06, max(mx[1] - mn[1], 0.2) + 0.06
    z0 = mn[2] - 0.03
    mb.box((cx, cy, z0 + 0.025), (w, d, 0.05), "Trim")
    mb.box((cx - w / 4, cy, z0 + 0.08), (w / 2 - 0.03, d - 0.04, 0.07), "SirenBlue")
    mb.box((cx + w / 4, cy, z0 + 0.08), (w / 2 - 0.03, d - 0.04, 0.07), "SirenRed")
    o = mb.build("LightBar", mats, smooth=False)
    o.parent = body


def crush(objs, wheels, crush_cfg, W):
    """A crash-site wreck: one end pushed in and buckled (the hard-hit side
    furthest), dented, and the wheel on that corner knocked in and leaning."""
    import random
    end, side, seed = crush_cfg
    rng = random.Random(seed)
    sgn = 1.0 if end == "front" else -1.0
    parts = [o for o in objs if o.type == "MESH"]
    tip = max((o.matrix_world @ v.co).y * sgn for o in parts for v in o.data.vertices)
    zone, hw = 1.15, W / 2
    noise = {}
    for o in parts:
        mw = o.matrix_world
        inv = mw.inverted()
        for v in o.data.vertices:
            p = mw @ v.co
            d = (p.y * sgn - (tip - zone)) / zone
            if d <= 0:
                continue
            key = (round(p.x, 2), round(p.y, 2), round(p.z, 2))   # neighbours share their dent
            if key not in noise:
                noise[key] = Vector((rng.uniform(-1, 1), rng.uniform(-1, 1), rng.uniform(-1, 1))) * 0.014
            bias = 1.0 + 0.55 * side * (p.x / hw)
            p.y -= sgn * 0.55 * d ** 1.4 * max(bias, 0.3)
            p.x *= 1.0 - 0.07 * d
            if p.z > 0.6:
                p.z += 0.06 * math.sin(d * math.pi * 2.2) * d   # buckled bonnet / boot lid
            p += noise[key] * d
            v.co = inv @ p
        o.data.update()
    want = ("Wheel_F" if end == "front" else "Wheel_R") + ("R" if side > 0 else "L")
    for n, o in wheels.items():
        if n.startswith(want):
            o.rotation_euler.z += 0.38 * -side
            o.rotation_euler.y += 0.22 * side
            o.location.z -= 0.07
            o.location.y -= sgn * 0.2


def game_wheels(wheels, cfg):
    """Replaces the model's flat wheels with the game's: same hub and size.
    Player cars get real wheels (mint_wheel); traffic keeps the light procedural ones."""
    mats = bc.materials_for((0.6, 0.6, 0.6))
    objs = {}
    for n, w in wheels.items():
        width = float(np.clip((w["x_out"] - w["x_in"] - 0.06) * 0.92, 0.22, 0.34))
        sp = bc.spec(wr=w["r"] / 1.06, tw=width, rim=cfg.get("rim", 0.74), spokes=cfg.get("spokes", 10),
                     twin_spokes=cfg.get("twin_spokes", False), kit=True)
        if cfg.get("traffic"):
            objs[n] = bc.build_wheel(sp, n, w["c"], mats)
        else:
            objs[n] = mint_wheel(sp, n, w["c"], mats, cfg.get("wheel", "ten"))
    return objs


# Real wheels from two CC0 Mint models: the tyre (tread and sidewall, its texture
# shared by every car as assets/vehicles/tyre_albedo.png / tyre_normal.png) and
# either that model's own ten-spoke rim ("ten") or the multi-spoke alloy ("mesh").
# Rim faces take the garage rim colour (material "Rim"), dark rim parts "Trim".
PARTS = os.path.join(ROOT, "..", "flowline_raw", "mint_parts")
TYRE_SRC, ALLOY_SRC = "car-wheel-and-tire.glb", "alloy-wheel-rim.glb"
TYRE_IN = 0.655   # the source tyre's inner edge, as a fraction of its outer radius
_WHEEL_TEMPLATES = {}


def _import_part(fname):
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=os.path.join(PARTS, fname))
    new = [o for o in bpy.data.objects if o not in before and o.type == "MESH"]
    o = new[0]
    for x in [x for x in bpy.data.objects if x not in before and x != o]:
        bpy.data.objects.remove(x, do_unlink=True)
    o.parent = None
    o.data.transform(o.matrix_world)
    o.matrix_world = Matrix.Identity(4)
    return o


def _face_lum(o, img):
    """Albedo luminance under each face (its UV centre)."""
    w, h = img.size
    px = np.empty(w * h * 4, dtype=np.float32)
    img.pixels.foreach_get(px)
    px = px.reshape(h, w, 4)
    uv = o.data.uv_layers.active.data
    out = []
    for p in o.data.polygons:
        u = sum((uv[i].uv for i in p.loop_indices), Vector((0, 0))) / p.loop_total
        c = px[int(min(max(u.y, 0), 0.999) * h), int((u.x % 1) * w), :3]
        out.append(float(c @ np.array([0.3, 0.59, 0.11])))
    return out


def _save_tyre_textures(mat):
    """The tyre model's colour and normal maps, once, at 1024 px."""
    nt = mat.node_tree
    for l in nt.links:
        if l.from_node.type != "TEX_IMAGE":
            continue
        kind = "albedo" if l.to_socket.name == "Base Color" else (
            "normal" if l.to_node.type == "NORMAL_MAP" else None)
        if kind is None:
            continue
        img = l.from_node.image.copy()
        img.scale(1024, 1024)
        img.filepath_raw = os.path.join(OUT_DIR, "tyre_%s.png" % kind)
        img.file_format = "PNG"
        img.save()


def wheel_template(style, mats):
    """A unit wheel: axis X, outer face +X, outer radius 1, width 1 (x in -0.5..0.5),
    materials TireTex / Rim / Trim, decimated to a few thousand triangles."""
    if style in _WHEEL_TEMPLATES:
        return _WHEEL_TEMPLATES[style]
    tex_mat = bpy.data.materials.get("TireTex") or bpy.data.materials.new("TireTex")
    tex_mat.use_nodes = True
    o = _import_part(TYRE_SRC)   # axis X already, spokes on +X
    src_mat = o.data.materials[0]
    if not os.path.exists(os.path.join(OUT_DIR, "tyre_albedo.png")) or "--tyre-tex" in sys.argv:
        _save_tyre_textures(src_mat)
    img = base_image(src_mat)
    me = o.data
    co = np.array([v.co[:] for v in me.vertices])
    mn, mx = co.min(0), co.max(0)
    c = (mn + mx) / 2
    R = (mx[1] - mn[1]) / 2
    half = (mx[0] - mn[0]) / 2
    me.transform(Matrix.Diagonal((0.5 / half, 1 / R, 1 / R, 1)) @ Matrix.Translation(-Vector(c)))
    lum = _face_lum(o, img)
    me.materials.clear()
    for m in (tex_mat, mats["Rim"], mats["Trim"]):
        me.materials.append(m)
    bm = bmesh.new()
    bm.from_mesh(me)
    bm.faces.ensure_lookup_table()
    drop = []
    for f in bm.faces:
        cc = f.calc_center_median()
        r = math.hypot(cc.y, cc.z)
        if r >= TYRE_IN:
            f.material_index = 0
        elif style == "mesh":
            drop.append(f)   # the alloy goes here instead
        else:
            f.material_index = 1 if lum[f.index] > 0.27 else 2
    bmesh.ops.delete(bm, geom=drop, context="FACES")
    bm.to_mesh(me)
    bm.free()
    # the tyre: rebuilt below as an exact solid of revolution (a decimated generated
    # tyre is a polygon: it hovers between its corners and wobbles); this copy only
    # lends it its cross-section and, by nearest-surface transfer, its UVs (tread texture)
    tsrc = o.copy()
    tsrc.data = me.copy()
    bpy.context.scene.collection.objects.link(tsrc)
    for obj_, keep_tyre in ((tsrc, True), (o, False)):
        bm = bmesh.new()
        bm.from_mesh(obj_.data)
        gone = [f for f in bm.faces if (f.material_index == 0) != keep_tyre]
        bmesh.ops.delete(bm, geom=gone, context="FACES")
        loose = [v for v in bm.verts if not v.link_faces]
        bmesh.ops.delete(bm, geom=loose, context="VERTS")
        bm.to_mesh(obj_.data)
        bm.free()
    if style == "mesh":
        a = _import_part(ALLOY_SRC)   # axis Y: turn it to X, the face to +X
        a.data.transform(Matrix.Rotation(-math.pi / 2, 4, "Z"))
        ac = np.array([v.co[:] for v in a.data.vertices])
        amn, amx = ac.min(0), ac.max(0)
        acen = (amn + amx) / 2
        ar = (amx[1] - amn[1]) / 2
        k = (TYRE_IN + 0.01) / ar
        # face just inside the tyre's outer wall; depth like a real dished rim
        a.data.transform(Matrix.Translation((0.18, 0, 0)) @ Matrix.Diagonal((k * 1.6, k, k, 1))
                         @ Matrix.Translation(-Vector(acen)))
        alum = _face_lum(a, base_image(a.data.materials[0]))
        a.data.materials.clear()
        a.data.materials.append(mats["Rim"])
        a.data.materials.append(mats["Trim"])
        for p, lv in zip(a.data.polygons, alum):
            p.material_index = 0 if lv > 0.25 else 1
        a.data.uv_layers.new(name="UVMap") if not a.data.uv_layers else None
        # a dark barrel behind it, so no daylight shows through the spokes
        mb = bc.MeshBuilder()
        mb.revolve([(TYRE_IN, 0.42), (TYRE_IN - 0.02, 0.3), (TYRE_IN - 0.02, -0.42), (0.001, -0.3)], 32, "Trim")
        barrel = mb.build("Barrel", mats)
        bpy.ops.object.select_all(action="DESELECT")
        for x in (o, a, barrel):
            x.select_set(True)
        bpy.context.view_layer.objects.active = o
        bpy.ops.object.join()
    dec = o.modifiers.new("dec", "DECIMATE")
    dec.ratio = 0.3 if style == "ten" else 0.12   # (rim only now)
    bpy.context.view_layer.objects.active = o
    bpy.ops.object.modifier_apply(modifier=dec.name)
    tyre = round_tyre(tsrc, mats)
    bpy.data.objects.remove(tsrc, do_unlink=True)
    bpy.ops.object.select_all(action="DESELECT")
    tyre.select_set(True)
    o.select_set(True)
    bpy.context.view_layer.objects.active = o
    bpy.ops.object.join()
    o.data.shade_smooth() if hasattr(o.data, "shade_smooth") else None
    o.data.set_sharp_from_angle(angle=math.radians(40))
    o.name = "WheelTemplate_" + style
    o.hide_render = True
    o.hide_set(True)
    print("wheel template %s: %d tris" % (style, sum(len(p.vertices) - 2 for p in o.data.polygons)))
    _WHEEL_TEMPLATES[style] = o
    return o


def drop_wheel_templates():
    """The templates are not part of the car: gone before the AO bake and export."""
    for o in _WHEEL_TEMPLATES.values():
        bpy.data.objects.remove(o, do_unlink=True)
    _WHEEL_TEMPLATES.clear()


def round_tyre(tsrc, mats, segs=56):
    """An exactly round tyre with the source tyre's cross-section (sidewalls
    and tread, outer radius exactly 1), its UVs taken from the source so the
    tread and sidewall texture carry over."""
    co = np.array([v.co[:] for v in tsrc.data.vertices])
    x, rr = co[:, 0], np.hypot(co[:, 1], co[:, 2])
    # tread: the outermost radius across the width
    xb = np.linspace(-0.46, 0.46, 13)
    tread = []
    for xi in xb:
        m = np.abs(x - xi) < 0.04
        tread.append(rr[m].max() if m.any() else 1.0)
    tread = np.array(tread) / max(tread)   # outer radius exactly 1
    # sidewalls: the outermost x at each radius, inner (-x) and outer (+x) side
    rl = np.linspace(TYRE_IN + 0.01, 0.95, 6)
    side_out, side_in = [], []
    for ri in rl:
        m = np.abs(rr - ri) < 0.025
        side_out.append(x[m].max() if m.any() else 0.5)
        side_in.append(x[m].min() if m.any() else -0.5)
    prof = [(float(ri), float(xi)) for ri, xi in zip(rl, side_in)]
    prof += [(float(t), float(xi)) for xi, t in zip(xb, tread)]
    prof += [(float(ri), float(xi)) for ri, xi in reversed(list(zip(rl, side_out)))]
    mb = bc.MeshBuilder()
    mb.revolve(prof, segs, "Tire")
    t = mb.build("Tyre", mats)
    t.data.materials[0] = bpy.data.materials["TireTex"]
    if not t.data.uv_layers:
        t.data.uv_layers.new(name="UVMap")
    dt = t.modifiers.new("uv", "DATA_TRANSFER")
    dt.object = tsrc
    dt.use_loop_data = True
    dt.data_types_loops = {"UV"}
    dt.loop_mapping = "POLYINTERP_NEAREST"
    bpy.context.view_layer.objects.active = t
    bpy.ops.object.modifier_apply(modifier=dt.name)
    for p in t.data.polygons:
        p.use_smooth = True
    return t


def mint_wheel(sp, name, pos, mats, style):
    t = wheel_template(style, mats)
    me = t.data.copy()
    rim = sp["rim"]
    # rim to the car's rim size, the tyre wall from there out (tread and all)
    for v in me.vertices:
        r = math.hypot(v.co.y, v.co.z)
        if r < 1e-6:
            continue
        r2 = r * rim / TYRE_IN if r < TYRE_IN else rim + (r - TYRE_IN) * (1 - rim) / (1 - TYRE_IN)
        v.co.y *= r2 / r
        v.co.z *= r2 / r
    # the tyre resting on the road: its outermost point (the generated tyre is not
    # perfectly round) at exactly the hub height
    rmax = max(math.hypot(v.co.y, v.co.z) for v in me.vertices)
    wr = pos.z + 0.002
    me.transform(Matrix.Diagonal((sp["tw"], wr / rmax, wr / rmax, 1)))
    obj = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(obj)
    # brake disc and caliper behind the spokes
    rr = wr * rim
    mb = bc.MeshBuilder()
    mb.revolve([(rr * 0.78, -0.01), (rr * 0.78, 0.01)], 36, "Chrome", cap_end=True)
    mb.box((0.0, 0.0, rr * 0.62), (0.07, 0.16, 0.09), "Caliper")
    brake = mb.build(name + "_brake", mats)
    bpy.ops.object.select_all(action="DESELECT")
    brake.select_set(True)
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.join()
    obj.location = pos
    if pos.x < 0:
        obj.rotation_euler = (0, 0, math.pi)
    return obj


def split_wheels(body, owner, wheels, mat):
    """Moves each wheel's faces into its own object with the origin at the hub."""
    me = body.data
    bm = bmesh.new()
    bm.from_mesh(me)
    bm.faces.ensure_lookup_table()
    uv_src = bm.loops.layers.uv.active
    objs = {}
    gone = []
    for n, w in wheels.items():
        faces = [bm.faces[i] for i, o in enumerate(owner) if o == n]
        gone += faces
        nm = bmesh.new()
        uvl = nm.loops.layers.uv.new("UVMap")
        vmap = {}
        for f in faces:
            vs = []
            for v in f.verts:
                if v not in vmap:
                    vmap[v] = nm.verts.new(v.co - w["c"])
                vs.append(vmap[v])
            try:
                nf = nm.faces.new(vs)
            except ValueError:
                continue
            for a, b in zip(f.loops, nf.loops):
                b[uvl].uv = a[uv_src].uv
            nf.smooth = f.smooth
        wm = bpy.data.meshes.new(n)
        nm.to_mesh(wm)
        nm.free()
        wm.materials.append(mat)
        o = bpy.data.objects.new(n, wm)
        o.location = w["c"]
        bpy.context.scene.collection.objects.link(o)
        objs[n] = o
    bmesh.ops.delete(bm, geom=gone, context="FACES")
    bm.to_mesh(me)
    bm.free()
    me.materials.clear()
    me.materials.append(mat)
    for p in me.polygons:
        p.material_index = 0
    me.update()
    return objs


def preview_material(mat, mask, paint):
    """Blender-only look of the game shader: tint the R texels with a paint colour."""
    nt = mat.node_tree
    b = nt.nodes["Principled BSDF"]
    t = [n for n in nt.nodes if n.type == "TEX_IMAGE"][0]
    mt = nt.nodes.new("ShaderNodeTexImage")
    mt.image = mask
    sep = nt.nodes.new("ShaderNodeSeparateColor")
    nt.links.new(mt.outputs["Color"], sep.inputs["Color"])
    mix = nt.nodes.new("ShaderNodeMix")
    mix.data_type = "RGBA"
    mix.inputs["B"].default_value = (*paint, 1)
    nt.links.new(sep.outputs["Red"], mix.inputs["Factor"])
    nt.links.new(t.outputs["Color"], mix.inputs["A"])
    mix2 = nt.nodes.new("ShaderNodeMix")
    mix2.data_type = "RGBA"
    mix2.inputs["B"].default_value = (0.01, 0.012, 0.015, 1)
    nt.links.new(sep.outputs["Green"], mix2.inputs["Factor"])
    nt.links.new(mix.outputs["Result"], mix2.inputs["A"])
    nt.links.new(mix2.outputs["Result"], b.inputs["Base Color"])
    b.inputs["Roughness"].default_value = 0.25
    b.inputs["Metallic"].default_value = 0.3


def render_previews(name, L):
    sc = bpy.context.scene
    sc.render.engine = "BLENDER_EEVEE_NEXT"
    sc.render.resolution_x, sc.render.resolution_y = 960, 540
    world = bpy.data.worlds.new("W")
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs[0].default_value = (0.55, 0.62, 0.75, 1)
    sc.world = world
    bpy.ops.mesh.primitive_plane_add(size=60)
    g = bpy.data.materials.new("Ground")
    g.use_nodes = True
    g.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.12, 0.12, 0.13, 1)
    bpy.context.active_object.data.materials.append(g)
    sun = bpy.data.objects.new("Sun", bpy.data.lights.new("Sun", "SUN"))
    sun.data.energy = 3.0
    sun.rotation_euler = (math.radians(50), 0, math.radians(35))
    sc.collection.objects.link(sun)
    cam = bpy.data.objects.new("Cam", bpy.data.cameras.new("Cam"))
    cam.data.lens = 50
    sc.collection.objects.link(cam)
    sc.camera = cam
    d = L * 1.45
    shots = [("front", 35, 1.6), ("rear", 200, 1.6)]
    if "--side" in sys.argv:
        shots += [("side", 90, 0.8), ("high", 30, 2.9)]
    for shot, ang, z in shots:
        a = math.radians(ang)
        cam.location = (d * math.sin(a), d * math.cos(a), z)
        cam.rotation_euler = (Vector((0, 0, 0.55)) - cam.location).to_track_quat("-Z", "Y").to_euler()
        sc.render.filepath = os.path.join(PREVIEW_DIR, "%s_%s.png" % (name, shot))
        bpy.ops.render.render(write_still=True)
    cam.location = (0, -L * 1.6, 2.3)
    cam.rotation_euler = (Vector((0, 0, 0.5)) - cam.location).to_track_quat("-Z", "Y").to_euler()
    sc.render.filepath = os.path.join(PREVIEW_DIR, "%s_chase.png" % name)
    bpy.ops.render.render(write_still=True)


def gauss_kernel(sigma):
    if sigma <= 0:
        return np.array([1.0])
    k = int(math.ceil(sigma * 3))
    x = np.arange(-k, k + 1)
    w = np.exp(-0.5 * (x / sigma) ** 2)
    return w / w.sum()


def remesh_hull(body, wheels, cfg):
    """Rebuilds the body as a clean surface: the generated mesh is sampled on a
    regular grid (rays out from the car's long axis, station by station), the
    wheel wells bridged, the grid smoothed and made exactly symmetric, wheel
    arches cut back in. Mirrors, wings and other parts that stand off the hull
    are kept from the original. Returns the new object (no UVs yet)."""
    from mathutils.bvhtree import BVHTree
    me = body.data
    bm = bmesh.new()
    bm.from_mesh(me)
    bvh = BVHTree.FromBMesh(bm)
    n = len(me.vertices)
    co = np.empty(n * 3)
    me.vertices.foreach_get("co", co)
    co = co.reshape(n, 3)
    y_min, y_max = co[:, 1].min(), co[:, 1].max()
    Ny, Na = cfg.get("hull_res", (120, 112))
    s = np.linspace(0, 1, Ny)
    ys = y_min + 0.012 + (y_max - y_min - 0.024) * (1 - np.cos(np.pi * s)) / 2
    zc = np.full(Ny, np.nan)
    for i, y in enumerate(ys):
        q = np.abs(co[:, 1] - y) < 0.04
        if q.sum() > 3:
            zc[i] = (co[q, 2].min() + co[q, 2].max()) / 2
    good = ~np.isnan(zc)
    zc = np.interp(np.arange(Ny), np.nonzero(good)[0], zc[good])
    ang = np.linspace(0, 2 * math.pi, Na, endpoint=False)   # 0 = straight up, then toward +x
    P = np.zeros((Ny, Na, 3))
    ok = np.zeros((Ny, Na), dtype=bool)
    for i in range(Ny):
        o = Vector((0.0, ys[i], zc[i]))
        for j, a in enumerate(ang):
            hit = bvh.ray_cast(o, Vector((math.sin(a), 0.0, math.cos(a))), 4.0)
            if hit[0] is None:
                continue
            p = hit[0]
            well = any(abs(p.x) > 0.2 and p.x * w["sx"] > 0
                       and math.hypot(p.y - w["c"].y, p.z - w["c"].z) < w["r"] * 1.2 + 0.05
                       for w in wheels.values())
            if not well:
                P[i, j] = p[:]
                ok[i, j] = True
    for j in range(Na):   # bridge the wheel wells (and any misses) along the car
        v = ok[:, j]
        if v.sum() < 2:
            continue
        for c in range(3):
            P[:, j, c] = np.interp(np.arange(Ny), np.nonzero(v)[0], P[v, j, c])
    # exactly symmetric: average each ray with its mirror image
    mj = (Na - np.arange(Na)) % Na
    M = P[:, mj].copy()
    M[:, :, 0] *= -1
    P = (P + M) / 2
    # smooth on the grid (around the section: wraps; along the car: clamps)
    sa, sy = cfg.get("hull_smooth", (1.0, 1.0))
    ka, ky = gauss_kernel(sa), gauss_kernel(sy)
    ra, ry = len(ka) // 2, len(ky) // 2
    Q = np.concatenate([P[:, -ra:], P, P[:, :ra]], axis=1) if ra else P
    P = sum(ka[k] * Q[:, k:k + Na] for k in range(len(ka)))
    Q = np.concatenate([np.repeat(P[:1], ry, 0), P, np.repeat(P[-1:], ry, 0)], axis=0) if ry else P
    P = sum(ky[k] * Q[k:k + Ny] for k in range(len(ky)))
    nb = bmesh.new()
    V = [[nb.verts.new(P[i, j]) for j in range(Na)] for i in range(Ny)]
    for i in range(Ny - 1):
        for j in range(Na):
            k = (j + 1) % Na
            nb.faces.new((V[i][j], V[i][k], V[i + 1][k], V[i + 1][j]))
    # nose and tail: rings shrinking to the centre, each point pushed out along
    # the car onto the generated surface (a blunt nose is a face, not a point)
    K = 7
    for i, sgn in ((Ny - 1, 1), (0, -1)):
        ring = V[i]
        c = Vector(P[i].mean(0))
        c.x = 0.0
        for kk in range(1, K + 1):
            f = 1.0 - kk / K
            new = []
            for j in range(Na):
                q = c + (Vector(P[i, j]) - c) * f
                hit = bvh.ray_cast(Vector((q.x, ys[i] - sgn * 0.25, q.z)), Vector((0, sgn, 0)), 0.6)
                y = hit[0].y if hit[0] is not None and (hit[0].y - ys[i]) * sgn > -0.02 else ys[i] + sgn * 0.005
                new.append(Vector((q.x, max(y, ys[i]) if sgn > 0 else min(y, ys[i]), q.z)))
            # symmetric, gently smoothed
            arr = np.array([v[:] for v in new])
            m = arr[mj].copy()
            m[:, 0] *= -1
            arr = (arr + m) / 2
            if kk < K:
                nv = [nb.verts.new(a) for a in arr]
                for j in range(Na):
                    k2 = (j + 1) % Na
                    q4 = (ring[j], ring[k2], nv[k2], nv[j]) if sgn > 0 else (ring[k2], ring[j], nv[j], nv[k2])
                    nb.faces.new(q4)
                ring = nv
            else:
                tip = nb.verts.new(Vector(arr.mean(0)))
                for j in range(Na):
                    k2 = (j + 1) % Na
                    nb.faces.new((ring[j], ring[k2], tip) if sgn > 0 else (ring[k2], ring[j], tip))
    bmesh.ops.recalc_face_normals(nb, faces=nb.faces)
    hm = bpy.data.meshes.new("Hull")
    nb.to_mesh(hm)
    nb.free()
    hull = bpy.data.objects.new("Hull", hm)
    bpy.context.scene.collection.objects.link(hull)
    # wheel arches: cut each side with a short cylinder
    for w in wheels.values():
        ra_ = w["r"] * 1.12 + 0.03
        bpy.ops.mesh.primitive_cylinder_add(vertices=64, radius=ra_, depth=0.7,
                                            location=(w["sx"] * (w["x_out"] + 0.05), w["c"].y, w["c"].z),
                                            rotation=(0, math.pi / 2, 0))
        cyl = bpy.context.active_object
        mod = hull.modifiers.new("arch", "BOOLEAN")
        mod.operation = "DIFFERENCE"
        mod.solver = "EXACT"
        mod.object = cyl
        bpy.context.view_layer.objects.active = hull
        bpy.ops.object.modifier_apply(modifier=mod.name)
        bpy.data.objects.remove(cyl, do_unlink=True)
    # parts standing off the new hull (mirrors, wings, spoilers): keep the original faces
    hb = bmesh.new()
    hb.from_mesh(hull.data)
    hb.normal_update()
    hbvh = BVHTree.FromBMesh(hb)
    out = {}
    for f in bm.faces:
        c = f.calc_center_median()
        loc, nrm, idx, dist = hbvh.find_nearest(c)
        if loc is not None and dist > cfg.get("standoff", 0.03) and (c - loc).dot(nrm) > 0:
            out[f] = dist
    hb.free()
    # only whole parts that clearly stand off (a mirror, a wing), not the slivers
    # left along edges the smoothing rounded
    keep, seen = [], set()
    for f0 in out:
        if f0 in seen:
            continue
        comp, stack = [], [f0]
        seen.add(f0)
        while stack:
            f = stack.pop()
            comp.append(f)
            for e in f.edges:
                for g in e.link_faces:
                    if g in out and g not in seen:
                        seen.add(g)
                        stack.append(g)
        far = max(out[f] for f in comp)
        cc = sum((f.calc_center_median() for f in comp), Vector()) / len(comp)
        # right-hand and centre parts only: they are mirrored to the left below,
        # so both sides match (the generated models are lopsided)
        near_wheel = any(math.hypot(cc.y - w["c"].y, cc.z - w["c"].z) < w["r"] * 1.8 for w in wheels.values())
        high = cc.z > cfg.get("part_min_z", 0.6)   # mirrors, wings; low lips and flares stay in the hull
        if len(comp) >= cfg.get("part_faces", 10) and far > cfg.get("part_far", 0.06) and cc.x > -0.12 \
                and high and not near_wheel:
            keep += [(f, cc.x > 0.12) for f in comp]
    if keep:
        eb = bmesh.new()
        for side in (1, -1):
            vm = {}
            for f, mirror in keep:
                if side < 0 and not mirror:
                    continue
                vs = []
                for v in f.verts:
                    if v not in vm:
                        vm[v] = eb.verts.new((side * v.co.x, v.co.y, v.co.z))
                    vs.append(vm[v])
                try:
                    eb.faces.new(vs if side > 0 else list(reversed(vs)))
                except ValueError:
                    pass
        em = bpy.data.meshes.new("Extra")
        eb.to_mesh(em)
        eb.free()
        ex = bpy.data.objects.new("Extra", em)
        bpy.context.scene.collection.objects.link(ex)
        bpy.ops.object.select_all(action="DESELECT")
        ex.select_set(True)
        hull.select_set(True)
        bpy.context.view_layer.objects.active = hull
        bpy.ops.object.join()
    print("hull: %d x %d grid, %d stand-off faces kept" % (Ny, Na, len(keep)))
    bm.free()
    return hull


def arch_liners(body, wheels):
    """Dark wheel-well liners behind the cut arches."""
    mats = bc.materials_for((0.6, 0.6, 0.6))
    mb = bc.MeshBuilder()
    surf = bc.Surface(body)
    for w in wheels.values():
        ra_ = w["r"] * 1.12 + 0.025
        side = surf.x_extent(w["c"].y, w["c"].z + ra_ + 0.03, w["sx"])   # the body's flank above the arch
        x0 = w["x_in"] - 0.02
        x1 = min(w["x_out"] + 0.02, abs(side) - 0.02) if side is not None else w["x_out"]
        segs = 28
        ring = []
        for k in range(segs + 1):   # upper arc, a little past horizontal
            a = math.radians(-20 + 220 * k / segs)
            ring.append((math.cos(a) * ra_, math.sin(a) * ra_))
        for k in range(segs):
            (y0, z0), (y1, z1) = ring[k], ring[k + 1]
            q = [mb.v((w["sx"] * x0, w["c"].y + y0, w["c"].z + z0)), mb.v((w["sx"] * x1, w["c"].y + y0, w["c"].z + z0)),
                 mb.v((w["sx"] * x1, w["c"].y + y1, w["c"].z + z1)), mb.v((w["sx"] * x0, w["c"].y + y1, w["c"].z + z1))]
            mb.f(q if w["sx"] > 0 else list(reversed(q)), "Trim")
    liner = mb.build("Liners", mats, smooth=True)
    liner.parent = body


def clean_copy(body):
    """The original body, cleaned: welded seams, no loose bits or degenerate faces,
    consistent outward normals. (The ray-cast hull, remesh_hull, rebuilt bodies
    from rays out of the centre line: it could not follow anything recessed or
    overhanging, so bumpers, intakes, window recesses and spoilers melted.)"""
    dup = body.copy()
    dup.data = body.data.copy()
    bpy.context.scene.collection.objects.link(dup)
    bm = bmesh.new()
    bm.from_mesh(dup.data)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=0.001)
    bmesh.ops.dissolve_degenerate(bm, edges=bm.edges, dist=0.0005)
    loose = [v for v in bm.verts if not v.link_faces]
    bmesh.ops.delete(bm, geom=loose, context="VERTS")
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(dup.data)
    bm.free()
    dup.data.update()
    return dup


def denoise(me, n_iter=30, v_iter=20, sigma_r=0.3):
    """Feature-preserving smoothing (bilateral normal filtering, then vertices moved to
    fit the filtered face normals). The generated models' panels are lumpy: low dents
    and bulges a few degrees off, which make reflections wobble (the "melted" look).
    Each face normal is averaged with its neighbours', weighted by how alike they are,
    so a 5 degree ripple is ironed flat while a 40 degree crease (bumper lip, window
    edge, intake) keeps its edge. Open edges stay where they are."""
    if n_iter <= 0:
        return
    nv, npl = len(me.vertices), len(me.polygons)
    co = np.empty(nv * 3)
    me.vertices.foreach_get("co", co)
    co = co.reshape(nv, 3)
    lv = np.empty(len(me.loops), dtype=np.int64)
    me.loops.foreach_get("vertex_index", lv)
    ls = np.empty(npl, dtype=np.int64)
    lt = np.empty(npl, dtype=np.int64)
    me.polygons.foreach_get("loop_start", ls)
    me.polygons.foreach_get("loop_total", lt)
    lp = np.repeat(np.arange(npl), lt)                       # polygon of each loop
    nxt = np.arange(len(lv)) + 1
    last = ls + lt - 1
    nxt[last] = ls                                           # next loop round the polygon
    lv2 = lv[nxt]

    def faces(c):
        cr = np.cross(c[lv], c[lv2])
        nrm = np.zeros((npl, 3))
        np.add.at(nrm, lp, cr)                               # Newell: 2 x area x normal
        area = np.linalg.norm(nrm, axis=1) * 0.5
        nrm /= np.maximum(area * 2, 1e-12)[:, None]
        cen = np.zeros((npl, 3))
        np.add.at(cen, lp, c[lv])
        return nrm, cen / lt[:, None], area

    # face pairs sharing a vertex
    order = np.argsort(lv, kind="stable")
    sv, sp = lv[order], lp[order]
    bounds = np.flatnonzero(np.diff(sv)) + 1
    pi, pj = [], []
    for grp in np.split(sp, bounds):
        g = np.unique(grp)
        if len(g) > 1:
            a, b = np.meshgrid(g, g)
            k = a != b
            pi.append(a[k])
            pj.append(b[k])
    pi, pj = np.concatenate(pi), np.concatenate(pj)
    key = np.unique(pi * npl + pj)
    pi, pj = key // npl, key % npl
    # fixed vertices: on an open edge (edge used by one face)
    e = np.sort(np.stack([lv, lv2], 1), 1)
    ek, ecount = np.unique(e[:, 0] * nv + e[:, 1], return_counts=True)
    open_e = ek[ecount == 1]
    fixed = np.zeros(nv, dtype=bool)
    fixed[open_e // nv] = True
    fixed[open_e % nv] = True
    move = ~fixed
    nrm, cen, area = faces(co)
    d = np.linalg.norm(cen[pi] - cen[pj], axis=1)
    sig_s = max(float(d.mean()), 1e-4)
    w_s = np.exp(-d * d / (2 * sig_s * sig_s)) * area[pj]
    n0 = nrm.copy()
    for _ in range(n_iter):
        dn = nrm[pi] - nrm[pj]
        w = w_s * np.exp(-np.einsum("ij,ij->i", dn, dn) / (2 * sigma_r * sigma_r))
        acc = nrm * area[:, None]
        np.add.at(acc, pi, nrm[pj] * w[:, None])
        nrm = acc / np.maximum(np.linalg.norm(acc, axis=1), 1e-12)[:, None]
    vdeg = np.bincount(lv, minlength=nv).astype(np.float64)
    for _ in range(v_iter):
        _, cen, _ = faces(co)
        off = np.einsum("ij,ij->i", nrm[lp], cen[lp] - co[lv])
        acc = np.zeros((nv, 3))
        np.add.at(acc, lv, nrm[lp] * off[:, None])
        co = co + (acc / np.maximum(vdeg, 1)[:, None]) * move[:, None]
    me.vertices.foreach_set("co", co.ravel())
    me.update()
    turn = np.degrees(np.arccos(np.clip(np.einsum("ij,ij->i", n0, nrm), -1, 1)))
    print("denoise: face normals turned median %.1f, 90%% %.1f deg; sigma_s %.3f m" % (
        float(np.median(turn)), float(np.percentile(turn, 90)), sig_s))


def fair_shading(me, n_iter=6, sigma_r=0.25, angle=40.0):
    """Shading normals that ignore the generated surface's small bumps but keep its
    creases. The face normals are filtered (each averaged with its neighbours',
    weighted by how alike they are: a 5-10 degree ripple is averaged out, a crease
    is not), a few passes only, so the broad curvature of bonnet and wings stays.
    Each face corner then takes the area-weighted mean of the filtered normals of
    the faces round its vertex on the same side of any crease. The shape is not
    moved (moving vertices to fit filtered normals flattens the curves into planes)."""
    nv, npl = len(me.vertices), len(me.polygons)
    co = np.empty(nv * 3)
    me.vertices.foreach_get("co", co)
    co = co.reshape(nv, 3)
    lv = np.empty(len(me.loops), dtype=np.int64)
    me.loops.foreach_get("vertex_index", lv)
    ls = np.empty(npl, dtype=np.int64)
    lt = np.empty(npl, dtype=np.int64)
    me.polygons.foreach_get("loop_start", ls)
    me.polygons.foreach_get("loop_total", lt)
    lp = np.repeat(np.arange(npl), lt)
    nxt = np.arange(len(lv)) + 1
    nxt[ls + lt - 1] = ls
    cr = np.cross(co[lv], co[lv[nxt]])
    nrm = np.zeros((npl, 3))
    np.add.at(nrm, lp, cr)
    area = np.linalg.norm(nrm, axis=1) * 0.5
    nrm /= np.maximum(area * 2, 1e-12)[:, None]
    cen = np.zeros((npl, 3))
    np.add.at(cen, lp, co[lv])
    cen /= lt[:, None]
    order = np.argsort(lv, kind="stable")
    sv, sl = lv[order], order
    groups = np.split(sl, np.flatnonzero(np.diff(sv)) + 1)   # loops round each vertex
    pi, pj = [], []
    for g in groups:
        f = np.unique(lp[g])
        if len(f) > 1:
            a, b = np.meshgrid(f, f)
            k = a != b
            pi.append(a[k])
            pj.append(b[k])
    pi, pj = np.concatenate(pi), np.concatenate(pj)
    key = np.unique(pi * npl + pj)
    pi, pj = key // npl, key % npl
    d = np.linalg.norm(cen[pi] - cen[pj], axis=1)
    sig_s = max(float(d.mean()), 1e-4)
    w_s = np.exp(-d * d / (2 * sig_s * sig_s)) * area[pj]
    n0 = nrm.copy()
    for _ in range(n_iter):
        dn = nrm[pi] - nrm[pj]
        w = w_s * np.exp(-np.einsum("ij,ij->i", dn, dn) / (2 * sigma_r * sigma_r))
        acc = nrm * area[:, None]
        np.add.at(acc, pi, nrm[pj] * w[:, None])
        nrm = acc / np.maximum(np.linalg.norm(acc, axis=1), 1e-12)[:, None]
    cos_a = math.cos(math.radians(angle))
    out = np.zeros((len(lv), 3))
    for g in groups:
        f = lp[g]
        fn = nrm[f]
        same = (fn @ fn.T) > cos_a                     # corners on the same side of a crease
        out[g] = same @ (fn * area[f][:, None])
    out /= np.maximum(np.linalg.norm(out, axis=1), 1e-12)[:, None]
    for p in me.polygons:
        p.use_smooth = True
    me.normals_split_custom_set([tuple(v) for v in out])
    me.update()
    turn = np.degrees(np.arccos(np.clip(np.einsum("ij,ij->i", n0, nrm), -1, 1)))
    print("fair shading: face normals turned median %.1f, 90%% %.1f deg" % (
        float(np.median(turn)), float(np.percentile(turn, 90))))


def crisp_shading(body, angle=42.0):
    """Smooth panels, sharp creases: edges sharper than the angle keep their edge,
    and the normals are weighted by face area (a generated mesh's slivers no
    longer bend the reflections)."""
    me = body.data
    for p in me.polygons:
        p.use_smooth = True
    me.set_sharp_from_angle(angle=math.radians(angle))
    bpy.context.view_layer.objects.active = body
    m = body.modifiers.new("wn", "WEIGHTED_NORMAL")
    m.mode = "FACE_AREA"
    m.keep_sharp = True
    m.weight = 50
    bpy.ops.object.modifier_apply(modifier=m.name)


def bake_from(src, dst, size=2048):
    """Projects src's base-colour texture onto dst's own UVs (Cycles, selected to active)."""
    bpy.ops.object.select_all(action="DESELECT")
    bpy.context.view_layer.objects.active = dst
    dst.select_set(True)
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(66), island_margin=0.004)
    bpy.ops.object.mode_set(mode="OBJECT")
    img = bpy.data.images.new(dst.name + "_bake", size, size, alpha=False)
    tm = bpy.data.materials.new("BakeTarget")
    tm.use_nodes = True
    tn = tm.node_tree.nodes.new("ShaderNodeTexImage")
    tn.image = img
    tm.node_tree.nodes.active = tn
    dst.data.materials.clear()
    dst.data.materials.append(tm)
    sm = src.data.materials[0]
    nt = sm.node_tree
    bimg = base_image(sm)
    tex = [nd for nd in nt.nodes if nd.type == "TEX_IMAGE" and nd.image == bimg][0]
    em = nt.nodes.new("ShaderNodeEmission")
    nt.links.new(tex.outputs["Color"], em.inputs["Color"])
    out = [nd for nd in nt.nodes if nd.type == "OUTPUT_MATERIAL"][0]
    nt.links.new(em.outputs["Emission"], out.inputs["Surface"])
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.device = "CPU"
    sc.cycles.samples = 1
    src.select_set(True)
    dst.select_set(True)
    bpy.context.view_layer.objects.active = dst
    bpy.ops.object.bake(type="EMIT", use_selected_to_active=True, cage_extrusion=0.04,
                        max_ray_distance=0.3, margin=12)
    return img


def bake_normals(name, src, dst, glass, size=2048, cfg=None, base=None, paint=None):
    """The original model's surface detail (panel gaps, creases, vents, handles)
    as a tangent-space normal map on the clean hull: assets/vehicles/<id>_normal.png.
    High-passed, so the generated model's broad lumps stay out (only fine detail),
    and calmer on the glass."""
    sm = src.data.materials[0]
    nt = sm.node_tree
    bsdf = [nd for nd in nt.nodes if nd.type == "BSDF_PRINCIPLED"][0]
    out = [nd for nd in nt.nodes if nd.type == "OUTPUT_MATERIAL"][0]
    nt.links.new(bsdf.outputs[0], out.inputs["Surface"])   # (bake_from left an emission there)
    img = bpy.data.images.new(name + "_nbake", size, size, alpha=False, float_buffer=True)
    img.colorspace_settings.name = "Non-Color"
    tm = bpy.data.materials.new("NormalTarget")
    tm.use_nodes = True
    tn = tm.node_tree.nodes.new("ShaderNodeTexImage")
    tn.image = img
    tm.node_tree.nodes.active = tn
    keep = list(dst.data.materials)
    dst.data.materials.clear()
    dst.data.materials.append(tm)
    bpy.ops.object.select_all(action="DESELECT")
    src.hide_set(False)
    src.select_set(True)
    dst.select_set(True)
    bpy.context.view_layer.objects.active = dst
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.samples = 1
    bpy.ops.object.bake(type="NORMAL", normal_space="TANGENT", use_selected_to_active=True,
                        cage_extrusion=0.04, max_ray_distance=0.3, margin=12)
    dst.data.materials.clear()
    for m in keep:
        dst.data.materials.append(m)
    px = np.empty(size * size * 4, dtype=np.float32)
    img.pixels.foreach_get(px)
    n = shrink(px.reshape(size, size, 4))[:, :, :3] * 2 - 1    # 1024 px
    _, fid = rasterise(dst.data, np.zeros(len(dst.data.polygons), dtype=np.int32))
    used = (fid >= 0) & (np.linalg.norm(n, axis=2) > 0.5)   # texels the hull really uses
    flat = np.zeros_like(n)
    flat[:, :, 2] = 1
    n = np.where(used[:, :, None], n, flat)
    vf = used.astype(np.float32)
    low = np.dstack([blur(n[:, :, i] * vf, cfg.get("detail_blur", 10)) for i in range(3)]) \
        / np.maximum(blur(vf, cfg.get("detail_blur", 10)), 1e-3)[:, :, None]
    d = n - low
    tilt = np.hypot(d[:, :, 0], d[:, :, 1])
    print("detail tilt percentiles 50/80/90/95/99:", np.round(np.percentile(tilt[used], [50, 80, 90, 95, 99]), 3))
    # only the strong, sharp features (panel gaps, creases, vents): the generated
    # surface's faint ripples would read as dents
    t0, t1 = cfg.get("detail_min", (0.07, 0.16))
    keep = np.clip((tilt - t0) / (t1 - t0), 0, 1)
    keep = keep * keep * (3 - 2 * keep)
    d = d * keep[:, :, None]
    k = cfg.get("detail", 1.3) * (1 - 0.75 * glass)[:, :, None]   # crisp seams, quiet windows
    det = np.dstack([d[:, :, 0] * k[:, :, 0], d[:, :, 1] * k[:, :, 0], np.ones(d.shape[:2])])
    det /= np.linalg.norm(det, axis=2, keepdims=True)
    inner = used.copy()
    for _ in range(2):   # no detail on the last texels of each UV island (seams would show as lines)
        inner = ~grow(~inner)
    det = np.where(inner[:, :, None], det, flat)
    h, w = det.shape[:2]
    if base is not None:
        # shut lines: grooves (normals leaning in from both sides) darken the paint,
        # like the gaps round real doors, bonnet and bumpers
        div = np.gradient(det[:, :, 0], axis=1) + np.gradient(det[:, :, 1], axis=0)
        cav = smooth(np.clip(-div * cfg.get("gap_dark", 3.5), 0, 1)) * inner
        bp = np.empty(w * h * 4, dtype=np.float32)
        base.pixels.foreach_get(bp)
        bp = bp.reshape(h, w, 4)
        k = 1 - cav * (0.5 + 0.35 * (paint > 0.5))
        bp[:, :, :3] *= k[:, :, None]
        base.pixels.foreach_set(bp.ravel())
        base.save()
        print("shut lines: %.3f of the body" % float((cav > 0.3).mean()))
    outimg = bpy.data.images.new(name + "_normal", w, h, alpha=False)
    outimg.colorspace_settings.name = "Non-Color"
    outimg.pixels.foreach_set(np.dstack([det * 0.5 + 0.5, np.ones((h, w))]).astype(np.float32).ravel())
    outimg.filepath_raw = os.path.join(OUT_DIR, name + "_normal.png")
    outimg.file_format = "PNG"
    outimg.save()
    print("normal detail: mean tilt %.3f" % float(np.mean(np.hypot(det[:, :, 0], det[:, :, 1])[used])))


def split_glass(body, glass, fid, thr=0.93):
    """The windows as their own part, "Glass" (material GlassTint: the game draws it
    tinted and see-through). A face goes if nearly all its texels are glass; faces
    on the window's edge stay on the body, where the mask draws them as opaque dark
    glass: the black frit band real windows have round their edge (and it hides
    the faces' zigzag)."""
    me = body.data
    n = len(me.polygons)
    vf = fid >= 0
    cnt = np.bincount(fid[vf], minlength=n).astype(np.float64)
    g = np.bincount(fid[vf], weights=glass[vf].astype(np.float64), minlength=n) / np.maximum(cnt, 1)
    cz = np.array([p.center.z for p in me.polygons])
    sel = (g > thr) & (cnt >= 2) & (cz > 0.5 * cz.max())   # windows are on the upper half
    # no stray patches: only connected pieces of 25+ faces (a window, not a fleck)
    bm0 = bmesh.new()
    bm0.from_mesh(me)
    bm0.faces.ensure_lookup_table()
    seen = np.zeros(n, dtype=bool)
    for f0 in bm0.faces:
        if not sel[f0.index] or seen[f0.index]:
            continue
        stack, island = [f0], []
        seen[f0.index] = True
        while stack:
            f = stack.pop()
            island.append(f.index)
            for e in f.edges:
                for f2 in e.link_faces:
                    if sel[f2.index] and not seen[f2.index]:
                        seen[f2.index] = True
                        stack.append(f2)
        if len(island) < 25:
            sel[island] = False
    bm0.free()
    if sel.sum() < 8:
        print("split_glass: no clear windows")
        return None
    bpy.ops.object.select_all(action="DESELECT")
    body.select_set(True)
    bpy.context.view_layer.objects.active = body
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_mode(type="FACE")
    bpy.ops.mesh.select_all(action="DESELECT")
    ebm = bmesh.from_edit_mesh(me)
    ebm.faces.ensure_lookup_table()
    for f in ebm.faces:
        f.select_set(bool(sel[f.index]))
    ebm.select_flush_mode()
    bmesh.update_edit_mesh(me)
    bpy.ops.mesh.separate(type="SELECTED")
    bpy.ops.object.mode_set(mode="OBJECT")
    gl = [o for o in bpy.context.selected_objects if o != body][0]
    gl.name = "Glass"
    gm = bpy.data.materials.new("GlassTint")
    gm.diffuse_color = (0.02, 0.025, 0.03, 0.5)
    gl.data.materials.clear()
    gl.data.materials.append(gm)
    print("split_glass: %d faces see-through (of %d)" % (int(sel.sum()), n))
    return gl


def _box(bm, centre, size, rot_x=0.0, bevel=0.0):
    """A box into bm (optionally tilted about X, edges rounded)."""
    r = bmesh.ops.create_cube(bm, size=1.0)
    vs = r["verts"]
    bmesh.ops.scale(bm, vec=Vector(size), verts=vs)
    if rot_x:
        bmesh.ops.rotate(bm, cent=Vector((0, 0, 0)), matrix=Matrix.Rotation(rot_x, 3, "X"), verts=vs)
    bmesh.ops.translate(bm, vec=Vector(centre), verts=vs)
    if bevel > 0:
        edges = list({e for v in vs for e in v.link_edges})
        bmesh.ops.bevel(bm, geom=edges, offset=bevel, segments=2, affect="EDGES", profile=0.5)


def _hull2d(pts):
    """Convex hull of 2D points (monotone chain), counter-clockwise."""
    p = sorted(set((round(float(x), 4), round(float(y), 4)) for x, y in pts))
    if len(p) < 3:
        return np.array(p)

    def cross(o, a, b):
        return (a[0] - o[0]) * (b[1] - o[1]) - (a[1] - o[1]) * (b[0] - o[0])
    lo, hi = [], []
    for q in p:
        while len(lo) >= 2 and cross(lo[-2], lo[-1], q) <= 0:
            lo.pop()
        lo.append(q)
    for q in reversed(p):
        while len(hi) >= 2 and cross(hi[-2], hi[-1], q) <= 0:
            hi.pop()
        hi.append(q)
    return np.array(lo[:-1] + hi[:-1])


def add_interior(body, glass, cfg):
    """A simple cabin behind the tinted glass, so it doesn't show an empty shell or
    the road through the far side: the body's own inner skin (its faces round the
    cabin, turned inward: door cards, headliner), a floor, a dashboard, two seats
    (a bench behind them in four-seaters) and a steering wheel (left-hand drive).
    One dark material, "Interior"; the game hides it beyond 40 m."""
    gco = np.array([tuple(glass.matrix_world @ v.co) for v in glass.data.vertices])
    # the side windows bound the cabin lengthwise (a glass engine cover behind it does not)
    side = np.array([tuple(p.center) for p in glass.data.polygons if abs(p.normal.x) > 0.55])
    bco = np.array([tuple(v.co) for v in body.data.vertices])
    hw = float(np.abs(bco[:, 0]).max())
    belt = float(np.percentile(gco[:, 2], 4))         # lowest window line
    roof = float(gco[:, 2].max())
    y0, y1 = (float(x) for x in np.percentile((side if len(side) > 20 else gco)[:, 1], [2, 98]))
    g0, g1 = (float(x) for x in np.percentile(gco[:, 1], [1, 99]))   # under all the glass
    floor = max(float(bco[:, 2].min()) + 0.18, belt - 0.62)
    inner = hw * 0.86
    bm = bmesh.new()
    # inner skin: body faces round the cabin, copied, turned inward, 12 mm in
    src = bmesh.new()
    src.from_mesh(body.data)
    keep = [f for f in src.faces if (floor - 0.05 < f.calc_center_median().z < roof + 0.05
                                     and min(y0, g0) - 0.1 < f.calc_center_median().y < max(y1, g1) + 0.1)]
    gone = [f for f in src.faces if f not in set(keep)]
    bmesh.ops.delete(src, geom=gone, context="FACES")
    for v in src.verts:
        v.co -= v.normal * 0.012
    bmesh.ops.reverse_faces(src, faces=src.faces)
    tmp = bpy.data.meshes.new("skin")
    src.to_mesh(tmp)
    src.free()
    bm.from_mesh(tmp)
    bpy.data.meshes.remove(tmp)
    cy = (y0 + y1) / 2
    L = y1 - y0
    # floor and dashboard
    _box(bm, (0, cy, floor), (2 * inner, L, 0.04))
    # bulkheads closing the cabin at both ends (else the open shell, and the backs
    # of the lamps, show through the glass)
    ya, yb = min(y0, g0) - 0.12, max(y1, g1) + 0.12
    for yy in (ya, yb):   # each the body's own cross-section there, shrunk 12% inward
        sl = bco[(np.abs(bco[:, 1] - yy) < 0.05) & (bco[:, 2] > floor)][:, [0, 2]]
        if len(sl) < 8:
            continue
        sl = np.vstack([sl, sl * np.array([-1, 1])])   # symmetric
        hull = _hull2d(sl)
        c = np.array([0.0, (sl[:, 1].min() + sl[:, 1].max()) / 2])
        ring = [bm.verts.new((float(x), yy, float(z))) for x, z in c + (hull - c) * 0.88]
        bm.faces.new(ring)
        bm.faces.new([bm.verts.new(tuple(v.co)) for v in reversed(ring)])
    if g0 < y0 - 0.1:   # glass behind the seats (a mid-engined car): a dark engine cover under it
        _box(bm, (0, (ya + y0) / 2, belt - 0.1), (2 * inner * 0.9, y0 - ya, 0.25), bevel=0.04)
    dash_y = y1 - 0.18 * L
    _box(bm, (0, dash_y, belt - 0.08), (2 * inner * 0.98, 0.32, 0.2), bevel=0.03)
    # seats: cushion, back (leaning back), headrest
    sx = inner * 0.47
    k = min(1.0, (roof - floor) / 1.08)   # low sports cars: lower seats
    seat_y = cy - 0.12 * L
    four = L > 2.2 and not cfg.get("two_seater")
    for x in (-sx, sx):
        _box(bm, (x, seat_y, floor + 0.2 * k), (0.5, 0.52, 0.13), bevel=0.04)
        _box(bm, (x, seat_y - 0.3, floor + 0.5 * k), (0.5, 0.13, 0.6 * k), rot_x=-0.3, bevel=0.04)
        _box(bm, (x, seat_y - 0.3 - 0.36 * k * 0.3, floor + 0.86 * k), (0.26, 0.1, 0.15), rot_x=-0.3, bevel=0.03)
    if four:   # rear bench
        _box(bm, (0, seat_y - 0.85, floor + 0.2 * k), (2 * inner * 0.8, 0.45, 0.13), bevel=0.04)
        _box(bm, (0, seat_y - 1.08, floor + 0.46 * k), (2 * inner * 0.8, 0.12, 0.5 * k), rot_x=-0.3, bevel=0.04)
    # steering wheel on the driver's (left, -x) side, facing the seat
    r = bmesh.ops.create_circle(bm, cap_ends=False, radius=0.18, segments=20)
    ring = r["verts"]
    ext = bmesh.ops.extrude_edge_only(bm, edges=list({e for v in ring for e in v.link_edges}))
    newv = [e for e in ext["geom"] if isinstance(e, bmesh.types.BMVert)]
    bmesh.ops.scale(bm, vec=Vector((0.78, 0.78, 1.0)), verts=newv)
    wheel = ring + newv
    bmesh.ops.rotate(bm, cent=Vector((0, 0, 0)), matrix=Matrix.Rotation(math.radians(90 - 24), 3, "X"), verts=wheel)
    bmesh.ops.translate(bm, vec=Vector((-sx, dash_y - 0.3, belt - 0.02)), verts=wheel)
    me = bpy.data.meshes.new("Interior")
    bm.to_mesh(me)
    bm.free()
    for p in me.polygons:
        p.use_smooth = False
    ob = bpy.data.objects.new("Interior", me)
    bpy.context.scene.collection.objects.link(ob)
    im = bpy.data.materials.new("Interior")
    im.diffuse_color = (0.05, 0.05, 0.055, 1)
    me.materials.append(im)
    print("glass y %.2f..%.2f" % (g0, g1))
    print("interior: %d faces, cabin y %.2f..%.2f, floor %.2f, belt %.2f, roof %.2f, %s" % (
        len(me.polygons), y0, y1, floor, belt, roof, "four seats" if four else "two seats"))
    return ob


def normal_image(mat):
    """The image wired into the material's normal map, if any."""
    nt = mat.node_tree
    for l in nt.links:
        if l.to_node.type == "NORMAL_MAP" and l.from_node.type == "TEX_IMAGE":
            return l.from_node.image
    return None


def source_detail(name, nimg, me, glass, paint, base, cfg):
    """The source model's own normal map (same UVs: the body keeps them) as
    assets/vehicles/<id>_normal.png: panel gaps, door and bonnet shut lines, vents,
    lamp outlines and handles, crisp. High-passed and thresholded, so only sharp
    features stay (the generated map also carries faint ripples, which read as
    dents). Grooves also darken the base texture, like real shut lines."""
    w0 = nimg.size[0]
    px = np.empty(w0 * w0 * 4, dtype=np.float32)
    nimg.pixels.foreach_get(px)
    n = shrink(px.reshape(w0, w0, 4))[:, :, :3] * 2 - 1
    _, fid = rasterise(me, np.zeros(len(me.polygons), dtype=np.int32))
    used = fid >= 0
    flat = np.zeros_like(n)
    flat[:, :, 2] = 1
    n = np.where(used[:, :, None], n, flat)
    n /= np.maximum(np.linalg.norm(n, axis=2, keepdims=True), 1e-6)
    vf = used.astype(np.float32)
    nb = cfg.get("detail_blur", 8)
    low = np.dstack([blur(n[:, :, i] * vf, nb) for i in range(3)]) / np.maximum(blur(vf, nb), 1e-3)[:, :, None]
    d = n - low
    tilt = np.hypot(d[:, :, 0], d[:, :, 1])
    print("source detail tilt percentiles 50/80/90/95/99:", np.round(np.percentile(tilt[used], [50, 80, 90, 95, 99]), 3))
    t0, t1 = cfg.get("detail_min", (0.1, 0.2))
    keep = np.clip((tilt - t0) / (t1 - t0), 0, 1)
    keep = keep * keep * (3 - 2 * keep)
    d = d * keep[:, :, None]
    k = cfg.get("detail", 1.2) * (1 - 0.8 * glass)
    det = np.dstack([d[:, :, 0] * k, d[:, :, 1] * k, np.ones(d.shape[:2])])
    det /= np.linalg.norm(det, axis=2, keepdims=True)
    inner = used.copy()
    for _ in range(2):   # nothing on the last texels of a UV island (seams would show)
        inner = ~grow(~inner)
    det = np.where(inner[:, :, None], det, flat)
    h, w = det.shape[:2]
    # grooves: normals leaning in from both sides
    div = np.gradient(det[:, :, 0], axis=1) + np.gradient(det[:, :, 1], axis=0)
    cav = smooth(np.clip(-div * cfg.get("gap_dark", 1.2), 0, 1)) * inner
    bw = base.size[0]
    f = bw // w
    bp = np.empty(bw * bw * 4, dtype=np.float32)
    base.pixels.foreach_get(bp)
    bp = bp.reshape(bw, bw, 4)
    kk = 1 - cav * (0.45 + 0.35 * (paint > 0.5))
    if f > 1:
        kk = smooth(np.repeat(np.repeat(kk, f, 0), f, 1))
    bp[:, :, :3] *= kk[:, :, None]
    base.pixels.foreach_set(bp.ravel())
    base.save()
    print("shut lines: %.3f of the body" % float((cav > 0.3).mean()))
    out = bpy.data.images.new(name + "_normal", w, h, alpha=False)
    out.colorspace_settings.name = "Non-Color"
    out.pixels.foreach_set(np.dstack([det * 0.5 + 0.5, np.ones((h, w))]).astype(np.float32).ravel())
    out.filepath_raw = os.path.join(OUT_DIR, name + "_normal.png")
    out.file_format = "PNG"
    out.save()
    print("normal detail: mean tilt %.3f" % float(np.mean(np.hypot(det[:, :, 0], det[:, :, 1])[used])))


def build(name, cfg):
    clear()
    cabin = []
    body = import_car(cfg)
    me = body.data
    src_img = base_image(me.materials[0])
    wheels = find_wheels(me)
    bar = roof_bar(me) if cfg.get("siren") else None
    if cfg.get("remesh", True):
        # a clean, symmetric body rebuilt over the generated one, its texture projected on
        _, owner = face_labels(me, wheels, cfg.get("wheel_slack", 0.0))
        split_wheels(body, owner, wheels, me.materials[0])
        for o in [o for o in bpy.context.scene.objects if o.name.startswith("Wheel_")]:
            bpy.data.objects.remove(o, do_unlink=True)
        if cfg.get("hull"):
            hull = remesh_hull(body, wheels, cfg)
            src_img = bake_from(body, hull)
        else:
            # the original surface, cleaned (its UVs kept, so the model's
            # own texture and normal map fit it as they are: no re-projection, which
            # halved the resolution and blurred lamps and grilles)
            hull = clean_copy(body)
            denoise(hull.data, cfg.get("denoise", 0), cfg.get("denoise_v", 20), cfg.get("denoise_r", 0.3))
        from mathutils.bvhtree import BVHTree
        obm = bmesh.new()
        obm.from_mesh(body.data)
        obvh = BVHTree.FromBMesh(obm)
        fill = [obvh.find_nearest(hull.matrix_world @ p.center)[3] > cfg.get("fill_dist", 0.025)
                for p in hull.data.polygons]
        obm.free()
        print("faces off the original surface: %d of %d" % (sum(fill), len(fill)))
        orig = body
        orig.name = "Original"
        orig.hide_set(True)
        body = hull
        body.name = "Body"
        me = body.data
        labels, _ = face_labels(me, {}, 0.0, cfg.get("glass_zone"), cfg.get("tail_band"), fill, cfg.get("glass_from"),
                                cfg.get("side_z", 0.3))
        lab, fid = rasterise(me, labels)
        hires = not cfg.get("hull") and not cfg.get("traffic")
        base, mask = make_textures(name, src_img, lab, fid, dict(cfg, clean_edges=True, hires=hires, _me=me))
        nimg = normal_image(orig.data.materials[0])
        mat = paint_tex_material(base)
        me.materials.clear()
        me.materials.append(mat)
        if cfg.get("hull"):
            smooth_body(body, 0, cfg.get("normal_smooth", 1), 0)
        elif cfg.get("fair_shading", 6):
            fair_shading(me, cfg.get("fair_shading", 6), cfg.get("fair_r", 0.25), cfg.get("sharp_angle", 40.0))
        else:
            crisp_shading(body, cfg.get("sharp_angle", 42.0))
        if hires and nimg is not None:
            mpx = np.empty(TEX * TEX * 4, dtype=np.float32)
            mask.pixels.foreach_get(mpx)
            mpx = mpx.reshape(TEX, TEX, 4)
            source_detail(name, nimg, me, mpx[:, :, 1], mpx[:, :, 0], base, cfg)
            if cfg.get("cabin"):   # see-through windows and something behind them
                gobj = split_glass(body, mpx[:, :, 1], fid)
                if gobj is not None:
                    cabin.append(gobj)
                    if cfg.get("interior", True):
                        cabin.append(add_interior(body, gobj, cfg))
        if cfg.get("hull") and not cfg.get("traffic"):   # (the original keeps its own detail)
            mpx = np.empty(TEX * TEX * 4, dtype=np.float32)
            mask.pixels.foreach_get(mpx)
            mpx = mpx.reshape(TEX, TEX, 4)
            bake_normals(name, orig, body, mpx[:, :, 1], cfg=cfg, base=base, paint=mpx[:, :, 0])
        bpy.data.objects.remove(orig, do_unlink=True)
        if cfg.get("hull"):
            arch_liners(body, wheels)
    else:
        labels, owner = face_labels(me, wheels, cfg.get("wheel_slack", 0.0), cfg.get("glass_zone"), cfg.get("tail_band"),
                                    side_z=cfg.get("side_z", 0.3))
        lab, fid = rasterise(me, labels)
        base, mask = make_textures(name, src_img, lab, fid, cfg)
        mat = paint_tex_material(base)
        split_wheels(body, owner, wheels, mat)
        for o in [o for o in bpy.context.scene.objects if o.name.startswith("Wheel_")]:
            bpy.data.objects.remove(o, do_unlink=True)   # the model's own (flat) wheels
        smooth_body(body, cfg.get("smooth", 0), cfg.get("normal_smooth", 4), cfg.get("fair", 40))
    wobjs = game_wheels(wheels, cfg)
    drop_wheel_templates()
    add_extras(body, cfg)
    if bar is not None:
        add_siren(body, bar)
    root = bpy.data.objects.new(name, None)
    bpy.context.scene.collection.objects.link(root)
    body.parent = root
    for o in wobjs.values():
        o.parent = root
    for o in cabin:
        o.parent = root
    if cfg.get("crush"):
        bpy.context.view_layer.update()
        crush([body] + list(body.children), wobjs, cfg["crush"], cfg["W"])
    # contact shadows (gaps, arches, sills, under the body) as a colour attribute:
    # the paint shader darkens the albedo and the reflections with it
    bc.bake_ao(dict(L=cfg["L"]))
    soften_ao()
    bc.export(root, os.path.join(OUT_DIR, name + ".glb"))
    tris = sum(len(p.vertices) - 2 for o in bpy.context.scene.objects if o.type == "MESH" for p in o.data.polygons)
    hw = max(abs(v.co.x) for v in body.data.vertices)
    print("BUILT %s tris=%d width=%.2f height=%.2f" % (name, tris, 2 * hw, max(v.co.z for v in body.data.vertices)))
    preview_material(mat, mask, (0.45, 0.08, 0.75))
    render_previews(name, cfg["L"])


def soften_ao(passes=6):
    """The per-vertex AO bake is noisy on these dense, lumpy meshes (mottled
    panels): average it over the neighbours, then use only part of it, and
    less still on the wheels (dark rims look dirty)."""
    for o in bpy.context.scene.objects:
        if o.type != "MESH" or "AO" not in o.data.color_attributes:
            continue
        me = o.data
        n = len(me.vertices)
        attr = me.color_attributes["AO"]
        c = np.empty(n * 4, dtype=np.float32)
        attr.data.foreach_get("color", c)
        ao = c.reshape(n, 4)[:, 0].astype(np.float64)
        ed = np.empty(len(me.edges) * 2, dtype=np.int64)
        me.edges.foreach_get("vertices", ed)
        a, b = ed[0::2], ed[1::2]
        deg = np.bincount(a, minlength=n) + np.bincount(b, minlength=n) + 1
        for _ in range(passes):
            acc = ao.copy()
            np.add.at(acc, a, ao[b])
            np.add.at(acc, b, ao[a])
            ao = acc / deg
        k = 0.35 if o.name.startswith("Wheel") else 0.75
        ao = 1.0 - k * (1.0 - ao)
        out = np.repeat(ao[:, None], 4, axis=1).astype(np.float32)
        out[:, 3] = 1.0
        attr.data.foreach_set("color", out.ravel())
        me.update()


def find_bike_wheels(me, fixed=None):
    """The two wheels of a motorcycle: contact point on the centre line, radius from
    the tread normals (as for cars), width from the tyre's own vertices."""
    co = np.empty(len(me.vertices) * 3)
    me.vertices.foreach_get("co", co)
    co = co.reshape(-1, 3)
    nr = np.empty(len(me.vertices) * 3)
    me.vertices.foreach_get("normal", nr)
    nr = nr.reshape(-1, 3)
    wheels = {}
    for name, s in (("Wheel_F", 1), ("Wheel_R", -1)):
        q = (co[:, 2] < 0.03) & (co[:, 1] * s > 0.3) & (np.abs(co[:, 0]) < 0.15)
        if q.sum() < 4:
            raise RuntimeError("no ground contact at " + name)
        y0 = float(np.median(co[q, 1]))
        # circle fit on the lower half of the tyre (only the tyre is down there)
        near = (np.abs(co[:, 0]) < 0.05) & (np.abs(co[:, 1] - y0) < 0.45) & (co[:, 2] < 0.24)
        best, r = -1.0, 0.3
        for rr in np.arange(0.24, 0.40, 0.002):
            d = np.hypot(co[near, 1] - y0, co[near, 2] - rr)
            sc = np.count_nonzero(np.abs(d - rr) < 0.008) / rr
            if sc > best:
                best, r = sc, float(rr)
        r = (fixed or {}).get(name, r)   # (where the fit is fooled by a sprocket, exhaust...)
        d = np.hypot(co[:, 1] - y0, co[:, 2] - r)
        tyre = (np.abs(d - r) < 0.025) & (co[:, 2] < 0.5 * r) & (np.abs(co[:, 0]) < 0.2)
        xw = float(np.percentile(np.abs(co[tyre, 0]), 97)) + 0.012 if tyre.sum() > 10 else 0.08
        wheels[name] = dict(c=Vector((0.0, y0, r)), r=r, sx=0, x_in=0.0, x_out=xw, bike=True)
        print("%s y=%.3f r=%.3f half width %.3f" % (name, y0, r, xw))
    return wheels


def paint_uv(mask):
    """A texture point deep inside a painted panel: faces mapped there wear the paint."""
    w, h = mask.size
    px = np.empty(w * h * 4, dtype=np.float32)
    mask.pixels.foreach_get(px)
    m = px.reshape(h, w, 4)[:, :, 0]
    inner = blur((m > 0.98).astype(np.float32), 8)
    r, c = np.unravel_index(int(np.argmax(inner)), inner.shape)
    print("rider paint texel", r, c, "inner %.3f" % inner[r, c])
    return ((c + 0.5) / w, (r + 0.5) / h)


def build_bike(name, cfg):
    clear()
    cfg = dict(cfg, bike=True)
    body = import_car(cfg)
    me = body.data
    src_img = base_image(me.materials[0])
    wheels = find_bike_wheels(me, cfg.get("wheel_r"))
    labels, owner = face_labels(me, wheels, 0.0, cfg.get("glass_zone"))
    lab, fid = rasterise(me, labels)
    base, mask = make_textures(name, src_img, lab, fid, cfg)
    mat = paint_tex_material(base)
    wobjs = split_wheels(body, owner, wheels, mat)
    smooth_body(body, cfg.get("smooth", 1), cfg.get("normal_smooth", 2))
    mats = bc.materials_for((0.6, 0.6, 0.6))
    sp = dict(style=cfg["style"], grip=cfg["grip"], pelvis=cfg["pelvis"], ankle=cfg["ankle"], lean=cfg["lean"])
    uv = paint_uv(mask)
    for part in bc.build_rider_real(sp, mats):
        part.parent = body
        pm = part.data
        if not pm.uv_layers:
            pm.uv_layers.new(name="UVMap")
        names = [m.name for m in pm.materials]
        lay = pm.uv_layers[0].data
        for poly in pm.polygons:   # the suit's painted panels take the bike's paint
            for li in poly.loop_indices:
                lay[li].uv = uv
    # side stand (shown when parked), plate under the tail
    px, pz = cfg["pelvis"][1], cfg["ankle"][2]
    st = bc.MeshBuilder()
    bc.tube(st, (-0.11, px + 0.25, pz - 0.05), (-0.30, px + 0.21, 0.05), 0.015, "Trim")
    st.box((-0.30, px + 0.21, 0.04), (0.06, 0.05, 0.012), "Trim")
    stand = st.build("Stand", mats)
    stand.parent = body
    py, pz = cfg["plate"]
    mb = bc.MeshBuilder()
    mb.box((0, py, pz), (0.21, 0.012, 0.14), "Trim")
    mb.box((0, py - 0.007, pz), (0.19, 0.008, 0.12), "Plate")
    d = mb.build("Details", mats, smooth=False)
    d.parent = body
    root = bpy.data.objects.new(name, None)
    bpy.context.scene.collection.objects.link(root)
    body.parent = root
    for o in wobjs.values():
        o.parent = root
    # contact shadows (gaps, arches, sills, under the body) as a colour attribute:
    # the paint shader darkens the albedo and the reflections with it
    bc.bake_ao(dict(L=cfg["L"]))
    soften_ao()
    bc.export(root, os.path.join(OUT_DIR, name + ".glb"))
    tris = sum(len(p.vertices) - 2 for o in bpy.context.scene.objects if o.type == "MESH" for p in o.data.polygons)
    print("BUILT %s tris=%d" % (name, tris))
    preview_material(mat, mask, (0.45, 0.08, 0.75))
    render_previews(name, 3.2)


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    only = argv[argv.index("--only") + 1].split(",") if "--only" in argv else None
    for name, cfg in CARS.items():
        if only and name not in only:
            continue
        if cfg.get("replaced"):   # now built from another source (see the note in CARS)
            print("%s: skipped, built by %s" % (name, cfg["replaced"]))
            continue
        if "--set" in argv:   # e.g. --set denoise=10,denoise_r=0.2 (tuning)
            for kv in argv[argv.index("--set") + 1].split(","):
                k, v = kv.split("=")
                cfg = dict(cfg, **{k: float(v) if "." in v else int(v)})
        build(name, cfg)
    for name, cfg in BIKES.items():
        if not only or name not in only:   # bikes only when asked for by name
            continue
        if "--force" not in argv:   # the bikes are now built by tools/blender/build_bike.py
            print("%s: skipped, built by tools/blender/build_bike.py (--force to convert the Mint model)" % name)
            continue
        build_bike(name, cfg)


main()
