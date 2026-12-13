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
    "vanta": dict(src="red-sports-car.glb", L=4.48, W=2.12, spokes=5, twin_spokes=True, pipes=[-0.55, 0.55], tail="pair"),
    "kestrel": dict(src="red-hot-hatchback.glb", L=4.06, W=2.02, spokes=6, pipes=[0.55], tail="pair", tail_h=0.09, tail_wrap=0.34),
    "meridian": dict(src="drift-sedan.glb", L=4.86, wheel_slack=0.07, W=2.09, spokes=10, pipes=[-0.62, -0.5, 0.5, 0.62]),
    "brute": dict(src="muscle-car-convertible.glb", L=4.78, W=2.16, spokes=5, pipes=[-0.6, 0.6], tail="pair", tail_h=0.08),
    "ronin": dict(src="1990s-tuner-coupe.glb", L=4.45, W=2.15, paint=(0.40, 0.56, 0.80), spokes=6, twin_spokes=True,
                  pipes=[-0.08, 0.08], tail_band=(0.72, 0.95)),
    "halcyon": dict(src="grand-tourer-coupe.glb", L=4.76, glass_zone=[(0.18, 0.67, 1.06), (0.04, 0.2, 0.97, 0.52)], W=2.17, paint=(0.40, 0.33, 0.34), tol=0.24, spokes=10, twin_spokes=True, pipes=[-0.6, -0.48, 0.48, 0.6], tail="bar", plate_z=0.6),
    "solstice": dict(src="purple-sports-car.glb", L=4.56, W=2.22, spokes=10, pipes=[-0.5, 0.5]),
    "vortex": dict(src="green-sports-car.glb", L=4.72, W=2.28, spokes=6, twin_spokes=True, pipes=[-0.1, 0.1]),
    "zenith": dict(src="blue-sports-car.glb", L=4.92, glass_zone=(0.33, 0.73, 1.05), W=2.26, paint=(0.21, 0.28, 0.54), spokes=10, pipes=[]),
}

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
HUB, TYRE, UPPER, REAR, FRONT, BODY, ZONE, TAILBAND = 1, 2, 4, 8, 16, 32, 64, 128


def clear():
    bpy.ops.wm.read_factory_settings(use_empty=True)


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
    me.transform(Matrix.Rotation(math.pi, 4, "Z") @ Matrix.Diagonal((s * sx, s, s, 1.0)) @ Matrix.Translation(-centre))
    print("width scale %.2f" % sx)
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


def face_labels(me, wheels, slack=0.0, zone=None, band=None):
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
        paint = np.clip((0.07 - dh) / 0.03, 0, 1) * np.clip((sat - 0.45 * ref_sat) / (0.15 * ref_sat), 0, 1) \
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
    paint = paint * ~window   # a window triangle is all glass
    glass = np.maximum((upper & glassy & ~wheel).astype(np.float32) * (1 - paint), window.astype(np.float32))
    if cfg.get("bike"):
        glass = window.astype(np.float32)
    rim = (((lab & HUB) > 0) & (lum > 0.25)).astype(np.float32)
    red = (rgb[:, :, 0] > 0.07) & (rgb[:, :, 0] > 1.5 * rgb[:, :, 1]) & (rgb[:, :, 0] > 1.5 * rgb[:, :, 2])   # dark red lenses too
    white = (mn > 0.72) & (dist > tol)
    lamp = ((((lab & REAR) > 0) & red) | (((lab & FRONT) > 0) & white)).astype(np.float32) * (paint < 0.05)
    lamp = np.maximum(lamp, (((lab & TAILBAND) > 0) & (paint < 0.05) & ~window).astype(np.float32))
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
    rgb = rgb * (1 - paint[:, :, None]) + shade * paint[:, :, None]
    rgb = pad(np.where(valid[:, :, None], rgb, 0).astype(np.float32), valid)
    print("mask cover: paint %.2f glass %.2f rim %.3f lamp %.3f" % (
        paint.mean(), glass.mean(), rim.mean(), lamp.mean()))
    base = bpy.data.images.new(name + "_base", TEX, TEX, alpha=False)
    base.pixels.foreach_set(np.dstack([rgb, np.ones((TEX, TEX))]).astype(np.float32).ravel())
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


def smooth_body(body, passes, normal_passes=10):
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


def game_wheels(wheels, cfg):
    """Replaces the model's flat wheels with the game's: same hub and size."""
    mats = bc.materials_for((0.6, 0.6, 0.6))
    objs = {}
    for n, w in wheels.items():
        width = float(np.clip((w["x_out"] - w["x_in"] - 0.06) * 0.92, 0.22, 0.34))
        sp = bc.spec(wr=w["r"] / 1.06, tw=width, rim=cfg.get("rim", 0.74), spokes=cfg.get("spokes", 10),
                     twin_spokes=cfg.get("twin_spokes", False), kit=True)
        objs[n] = bc.build_wheel(sp, n, w["c"], mats)
    return objs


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


def build(name, cfg):
    clear()
    body = import_car(cfg)
    me = body.data
    src_img = base_image(me.materials[0])
    wheels = find_wheels(me)
    labels, owner = face_labels(me, wheels, cfg.get("wheel_slack", 0.0), cfg.get("glass_zone"), cfg.get("tail_band"))
    lab, fid = rasterise(me, labels)
    base, mask = make_textures(name, src_img, lab, fid, cfg)
    mat = paint_tex_material(base)
    split_wheels(body, owner, wheels, mat)
    for o in [o for o in bpy.context.scene.objects if o.name.startswith("Wheel_")]:
        bpy.data.objects.remove(o, do_unlink=True)   # the model's own (flat) wheels
    smooth_body(body, cfg.get("smooth", 3), cfg.get("normal_smooth", 6))
    wobjs = game_wheels(wheels, cfg)
    add_extras(body, cfg)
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
        build(name, cfg)
    for name, cfg in BIKES.items():
        if not only or name not in only:   # bikes only when asked for by name
            continue
        build_bike(name, cfg)


main()
