"""Original motorcycles, built from smooth parametric shapes (no source model).

Like tools/blender/build_body.py for the cars: every panel is a loft of rounded
sections (superellipses) through a few keyframes, so the surfaces are clean and
the reflections run smoothly. Tubes (frame, fork, bars, pipes) are swept circles;
the wheels are revolved (tyre with a round crown, rim with split spokes, discs).
The rider is the game's own posed MakeHuman body (tools/blender/build_cars.py),
placed on these bikes' grips, seat and pegs.

Output: assets/vehicles/<id>.glb with the parts car_visual.gd expects: Body (with
Details = plate, Rider, RiderGear, Stand), Glass (screen), Wheel_F, Wheel_R. Front is +Y.

Run:  blender -b -P tools/blender/build_bike.py -- [--only raptor,nomad,t_moto] [--out DIR]
"""
import bpy, bmesh, sys, os, math
from mathutils import Vector, Matrix

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_cars as bc   # rider, materials, scene helpers

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
def arg(name, default=None):
    return ARGS[ARGS.index(name) + 1] if name in ARGS else default

OUT_DIR = arg("--out", "assets/vehicles")
Q = 1.0   # mesh density: 1 for player bikes, less for traffic (set per bike)

# Rider points (grip x/y/z of the right hand, pelvis on the seat, right ankle on the
# peg) are the poses build_cars.py was made for; each bike is drawn round them.
BIKES = {
    # supersport: full fairing, screen, twin lamps, clip-ons, short side can
    "raptor": dict(style="sport", paint=(0.75, 0.06, 0.05), fy=0.72, ry=-0.70,
                   wf=(0.300, 0.120, 0.215), wr=(0.315, 0.180, 0.215),
                   grip=(0.31, 0.43, 0.93), pelvis=(0, -0.29, 0.93), ankle=(0.17, -0.22, 0.47), lean=1.0,
                   spokes=5, single_sided=True),
    # naked streetfighter: big tank, exposed four, trellis frame, wide bar
    "nomad": dict(style="naked", paint=(0.10, 0.22, 0.70), fy=0.70, ry=-0.70,
                  wf=(0.300, 0.120, 0.215), wr=(0.315, 0.180, 0.215),
                  grip=(0.34, 0.40, 1.08), pelvis=(0, -0.22, 0.94), ankle=(0.16, -0.02, 0.46), lean=0.65,   # was 0.4: sat bolt upright (playtest)
                  spokes=5, single_sided=True),
    # commuter: round chrome lamp, wire wheels, single cylinder, twin shocks, flat seat
    "t_moto": dict(style="naked", classic=True, detail=0.6, paint=(0.70, 0.12, 0.10), fy=0.70, ry=-0.68,
                   wf=(0.295, 0.095, 0.230), wr=(0.300, 0.120, 0.230),
                   grip=(0.34, 0.40, 1.08), pelvis=(0, -0.22, 0.94), ankle=(0.16, -0.02, 0.46), lean=0.35,   # was 0.15
                   spokes=36),
}

# ------------------------------------------------------------------ mesh helpers

class MB:
    """Vertices and faces with material names (any names, kept in first-use order)."""
    def __init__(self):
        self.verts, self.faces = [], []

    def v(self, co):
        self.verts.append(Vector(co))
        return len(self.verts) - 1

    def f(self, idx, mat):
        self.faces.append((tuple(idx), mat))

    def build(self, name, mats):
        me = bpy.data.meshes.new(name)
        used = []
        for _, m in self.faces:
            if m not in used:
                used.append(m)
        me.from_pydata([tuple(v) for v in self.verts], [], [f for f, _ in self.faces])
        for m in used:
            me.materials.append(mats[m])
        for p, (_, m) in zip(me.polygons, self.faces):
            p.material_index = used.index(m)
            p.use_smooth = True
        me.validate()
        me.update()
        o = bpy.data.objects.new(name, me)
        bpy.context.scene.collection.objects.link(o)
        bm = bmesh.new()
        bm.from_mesh(me)
        bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        bm.to_mesh(me)
        bm.free()
        me.set_sharp_from_angle(angle=math.radians(50))
        return o


def catmull(ts, vs, t):
    if t <= ts[0]:
        return vs[0]
    if t >= ts[-1]:
        return vs[-1]
    i = max(j for j in range(len(ts) - 1) if ts[j] <= t)
    p0 = vs[max(i - 1, 0)]; p1 = vs[i]; p2 = vs[i + 1]; p3 = vs[min(i + 2, len(vs) - 1)]
    # centripetal-free uniform Catmull-Rom on a non-uniform knot: rescale tangents
    h = ts[i + 1] - ts[i]
    h0 = ts[i] - ts[max(i - 1, 0)] or h
    h1 = ts[min(i + 2, len(ts) - 1)] - ts[i + 1] or h
    m1 = (p2 - p0) / (h + h0) * h
    m2 = (p3 - p1) / (h + h1) * h
    s = (t - ts[i]) / h
    return ((2 * s ** 3 - 3 * s ** 2 + 1) * p1 + (s ** 3 - 2 * s ** 2 + s) * m1
            + (-2 * s ** 3 + 3 * s ** 2) * p2 + (s ** 3 - s ** 2) * m2)


def se(c, e):
    return math.copysign(abs(c) ** (2.0 / e), c)


def loft(mb, keys, mat, na=32, step=0.022, ex=(2.6, 3.0), vertical=False, mat_fn=None, cap=True, taper=(0.0, 0.0)):
    """A closed rounded shell through keyframe sections.
    keys: (x, y, z, hw, h_up, h_down): section centre, half width (along X), height above
    and below the centre. Sections are perpendicular to the path (or upright with
    vertical=True). ex: superellipse exponents of the top and bottom halves."""
    na = max(8, int(na * Q) // 4 * 4)
    step = step / Q
    P = [Vector(k[:3]) for k in keys]
    ts = [0.0]
    for a, b in zip(P, P[1:]):
        ts.append(ts[-1] + max((b - a).length, 1e-4))
    comps = [[k[i] for k in keys] for i in range(6)]
    n = max(8, int(ts[-1] / step))
    # ends finer than the middle (the caps are round)
    ss = [ts[-1] * (0.5 - 0.5 * math.cos(math.pi * i / n)) for i in range(n + 1)]
    rows = []
    X = Vector((1, 0, 0))
    for si, s in enumerate(ss):
        c = Vector([catmull(ts, comps[i], s) for i in range(3)])
        hw, hu, hd = (max(catmull(ts, comps[i], s), 0.001) for i in (3, 4, 5))
        if vertical:
            up = Vector((0, 0, 1))
        else:
            s0, s1 = max(s - 0.004, 0), min(s + 0.004, ts[-1])
            t = Vector([catmull(ts, comps[i], s1) - catmull(ts, comps[i], s0) for i in range(3)])
            t.x = 0.0
            up = X.cross(t.normalized()) if t.length > 1e-6 else Vector((0, 0, 1))
        row = []
        for j in range(na):
            th = 2 * math.pi * j / na
            cs, sn = math.cos(th), math.sin(th)
            h = hu if sn >= 0 else hd
            e = ex[0] if sn >= 0 else ex[1]
            tp = taper[0] if sn >= 0 else taper[1]
            row.append(mb.v(c + X * (hw * se(cs, e) * (1.0 - tp * sn * sn)) + up * (h * se(sn, e))))
        rows.append((row, c))
    for i in range(len(rows) - 1):
        for j in range(na):
            k = (j + 1) % na
            q = [rows[i][0][j], rows[i][0][k], rows[i + 1][0][k], rows[i + 1][0][j]]
            # mat_fn(face centre, sine of the section angle): split along grid lines = clean edges
            m = mat_fn(sum((mb.verts[v] for v in q), Vector()) / 4, math.sin(2 * math.pi * (j + 0.5) / na)) if mat_fn else mat
            mb.f(q, m or mat)
    if cap:
        for row, c in (rows[0], rows[-1]):
            ci = mb.v(c)
            for j in range(na):
                mb.f([ci, row[(j + 1) % na], row[j]], mat)


def sweep(mb, pts, r, mat, segs=12, r_end=None, cap=True, step=0.03):
    """A round tube along a smooth curve through pts (radius r, tapering to r_end)."""
    segs = max(5, int(segs * Q))
    step = step / Q
    P = [Vector(p) for p in pts]
    ts = [0.0]
    for a, b in zip(P, P[1:]):
        ts.append(ts[-1] + (b - a).length)
    n = max(2, int(ts[-1] / step)) if len(P) > 2 else 1
    C = [Vector([catmull(ts, [p[i] for p in P], ts[-1] * k / n) for i in range(3)]) for k in range(n + 1)]
    ref = Vector((0, 0, 1)) if abs((C[-1] - C[0]).normalized().z) < 0.9 else Vector((1, 0, 0))
    rows = []
    u_prev = None
    for k, c in enumerate(C):
        t = (C[min(k + 1, n)] - C[max(k - 1, 0)]).normalized()
        # first frame from a reference axis, then parallel transport (no twisting seam)
        u = t.cross(ref) if u_prev is None else u_prev - t * u_prev.dot(t)
        u.normalize()
        u_prev = u
        w = t.cross(u)
        rad = r + ((r_end if r_end is not None else r) - r) * k / n
        rows.append([mb.v(c + (u * math.cos(2 * math.pi * j / segs) + w * math.sin(2 * math.pi * j / segs)) * rad)
                     for j in range(segs)])
    for i in range(len(rows) - 1):
        for j in range(segs):
            m = (j + 1) % segs
            mb.f([rows[i][j], rows[i][m], rows[i + 1][m], rows[i + 1][j]], mat)
    if cap:
        for row, c in ((rows[0], C[0]), (rows[-1], C[-1])):
            ci = mb.v(c)
            for j in range(segs):
                mb.f([ci, row[(j + 1) % segs], row[j]], mat)


def revolve(mb, prof, mat, segs=48, c=(0, 0, 0), closed=False):
    """Revolve (radius, x) points round the X axis through c (a wheel's axle)."""
    c = Vector(c)
    segs = max(12, int(segs * Q))
    rings = [[mb.v(c + Vector((x, r * math.cos(2 * math.pi * s / segs), r * math.sin(2 * math.pi * s / segs))))
              for s in range(segs)] for r, x in prof]
    for i in range(len(rings) - (0 if closed else 1)):
        a, b = rings[i], rings[(i + 1) % len(rings)]
        for s in range(segs):
            n = (s + 1) % segs
            mb.f([a[s], a[n], b[n], b[s]], mat)


def ring(mb, x, r0, r1, th, mat, segs=48, c=(0, 0, 0)):
    """A flat annulus (disc, sprocket) th thick at axle offset x."""
    revolve(mb, [(r0, x - th / 2), (r1, x - th / 2), (r1, x + th / 2), (r0, x + th / 2)], mat, segs, c, closed=True)


def box(mb, c, size, mat, rot=None):
    c = Vector(c)
    rot = rot or Matrix.Identity(3)
    sx, sy, sz = (s / 2 for s in size)
    v = [mb.v(c + rot @ Vector((dx * sx, dy * sy, dz * sz))) for dz in (-1, 1) for dy in (-1, 1) for dx in (-1, 1)]
    for q in ((0, 2, 3, 1), (4, 5, 7, 6), (0, 1, 5, 4), (2, 6, 7, 3), (0, 4, 6, 2), (1, 3, 7, 5)):
        mb.f([v[i] for i in q], mat)


def blob(mb, c, radii, mat, ex=2.6, na=20, nr=10, rot=None):
    """Rounded box / ellipsoid (lamps, lenses, covers, mirror heads)."""
    c = Vector(c)
    rot = rot or Matrix.Identity(3)
    na, nr = max(8, int(na * Q)), max(4, int(nr * Q))
    rx, ry, rz = radii
    top, bot = mb.v(c + rot @ Vector((0, 0, rz))), mb.v(c + rot @ Vector((0, 0, -rz)))
    loops = []
    for i in range(1, nr):
        ph = math.pi * i / nr - math.pi / 2
        cp, sp = se(math.cos(ph), ex), se(math.sin(ph), ex)
        loops.append([mb.v(c + rot @ Vector((rx * cp * se(math.cos(2 * math.pi * k / na), ex),
                                             ry * cp * se(math.sin(2 * math.pi * k / na), ex), rz * sp)))
                      for k in range(na)])
    for k in range(na):
        m = (k + 1) % na
        mb.f([bot, loops[0][m], loops[0][k]], mat)
        mb.f([top, loops[-1][k], loops[-1][m]], mat)
    for i in range(len(loops) - 1):
        for k in range(na):
            m = (k + 1) % na
            mb.f([loops[i][k], loops[i][m], loops[i + 1][m], loops[i + 1][k]], mat)


def guard(mb, cy, cz, R, a0, a1, hw, th, mat, n=24):
    """Mudguard: a thin curved strip round a wheel (angles from +Y towards +Z)."""
    keys = []
    for i in range(n + 1):
        a = math.radians(a0 + (a1 - a0) * i / n)
        taper = min(1.0, 0.35 + 3.0 * min(i, n - i) / n)
        keys.append((0, cy + R * math.cos(a), cz + R * math.sin(a), hw * taper, th, th))
    loft(mb, keys, mat, na=20, step=0.02, ex=(3.0, 3.0))


def sym(f):
    for s in (1, -1):
        f(s)


def shell(mb, s, y0, y1, top, bot, xf, th, mat, mat_fn=None, nu=None, nv=12, inner="Gloss"):
    """A body panel on one side (s = +1 right, -1 left): a curved sheet th thick
    between y0 (front) and y1 (back), from bot(y) up to top(y), its outer face at
    x = s * xf(y, z). Crisp edges all round, like a real fairing panel's."""
    nu = nu or max(8, int(abs(y0 - y1) / 0.012 * Q))
    nv = max(4, int(nv * Q))
    out, inn = [], []
    for i in range(nu + 1):
        y = y0 + (y1 - y0) * i / nu
        zt, zb = top(y), bot(y)
        if zt < zb:
            zt = zb = (zt + zb) / 2
        ro, ri = [], []
        for j in range(nv + 1):
            z = zb + (zt - zb) * j / nv
            x = xf(y, z)
            ro.append(mb.v((s * x, y, z)))
            ri.append(mb.v((s * (x - th), y, z)))
        out.append(ro)
        inn.append(ri)
    for i in range(nu):
        for j in range(nv):
            q = [out[i][j], out[i + 1][j], out[i + 1][j + 1], out[i][j + 1]]
            c = sum((mb.verts[v] for v in q), Vector()) / 4
            mb.f(q if s > 0 else q[::-1], (mat_fn(c) if mat_fn else None) or mat)
            qi = [inn[i][j], inn[i][j + 1], inn[i + 1][j + 1], inn[i + 1][j]]
            mb.f(qi if s > 0 else qi[::-1], inner)
    # the panel's edges (its thickness), all round
    rim = ([(out[i][0], inn[i][0], out[i + 1][0], inn[i + 1][0]) for i in range(nu)]
           + [(out[i][nv], inn[i][nv], out[i + 1][nv], inn[i + 1][nv]) for i in range(nu)]
           + [(out[0][j], inn[0][j], out[0][j + 1], inn[0][j + 1]) for j in range(nv)]
           + [(out[nu][j], inn[nu][j], out[nu][j + 1], inn[nu][j + 1]) for j in range(nv)])
    for a, ai, b, bi in rim:
        mb.f([a, b, bi, ai], mat)


def lerp_keys(keys, y):
    """Piecewise-smooth value through (y, v) keys (any order)."""
    ks = sorted(keys)
    return catmull([k[0] for k in ks], [k[1] for k in ks], y)

# ------------------------------------------------------------------ wheels

def build_wheel(name, c, wd, front, mats):
    R, tw, rr = wd
    spokes = c["spokes"]
    mb = MB()
    cr = tw / 2
    prof = [(rr + 0.012, -tw * 0.40)]
    for k in range(17):   # round crown
        ph = math.radians(-105 + 210 * k / 16)
        prof.append((R - cr + cr * math.cos(ph) * 1.0, cr * 0.98 * math.sin(ph)))
    prof.append((rr + 0.012, tw * 0.40))
    prof.sort(key=lambda p: p[1])
    revolve(mb, prof, "Tire", 56)
    ring(mb, 0.0, rr + 0.004, rr + 0.013, tw * 0.80, "Tire", 56)   # bead, closes the tyre inside
    wr_ = tw * 0.36
    revolve(mb, [(rr + 0.014, -wr_), (rr + 0.006, -wr_ - 0.004), (rr - 0.012, -wr_ + 0.004),
                 (rr - 0.022, -wr_ * 0.5), (rr - 0.022, wr_ * 0.5), (rr - 0.012, wr_ - 0.004),
                 (rr + 0.006, wr_ + 0.004), (rr + 0.014, wr_)], "Rim", 56)
    if spokes <= 12:   # a fine painted pinstripe round each side of the rim
        for x in (-1, 1):
            ring(mb, x * (wr_ + 0.0012), rr - 0.006, rr + 0.004, 0.0016, "Paint", 56)
    hub_w = 0.07 if front else 0.09
    revolve(mb, [(0.012, -hub_w), (0.045, -hub_w), (0.055, -hub_w * 0.6), (0.055, hub_w * 0.6),
                 (0.045, hub_w), (0.012, hub_w)], "Rim", 24)
    if spokes > 12:   # wire wheel: crossed thin spokes from the hub flanges
        for k in range(spokes):
            a = 2 * math.pi * k / spokes
            side = 1 if k % 2 else -1
            a_h = a + side * 0.25
            p0 = Vector((side * hub_w * 0.8, 0.05 * math.cos(a_h), 0.05 * math.sin(a_h)))
            p1 = Vector((side * 0.01, (rr - 0.02) * math.cos(a), (rr - 0.02) * math.sin(a)))
            sweep(mb, [p0, p1], 0.0022, "Chrome", segs=5, cap=False)
    else:
        # forged-style split spokes: a slim stem from the hub that forks in two
        # just before the rim, so the wheel reads light and fast
        def polar(r, a, x=0.0):
            return Vector((x, r * math.cos(a), r * math.sin(a)))
        r_mid = 0.05 + (rr - 0.07) * 0.55
        for k in range(spokes):
            a = 2 * math.pi * k / spokes
            sweep(mb, [polar(0.05, a), polar(r_mid, a)], 0.0105, "Rim", 10, r_end=0.0085)
            for d in (-0.16, 0.16):
                sweep(mb, [polar(r_mid - 0.01, a), polar(r_mid + (rr - 0.015 - r_mid) * 0.5, a + d * 0.55),
                           polar(rr - 0.012, a + d)], 0.0075, "Rim", 8)
        if c.get("single_sided") and not front:   # centre-lock nut, seen on the open side
            revolve(mb, [(0.001, hub_w + 0.03), (0.035, hub_w + 0.03), (0.04, hub_w + 0.015), (0.06, hub_w),
                         (0.062, hub_w - 0.01)], "Chrome", 6)
    if front:
        for x in (-1, 1):
            ring(mb, x * (cr + 0.018), 0.115, 0.155, 0.005, "Chrome")
            for k in range(6):   # floating-disc bobbins
                a = 2 * math.pi * k / 6
                blob(mb, (x * (cr + 0.018), 0.115 * math.cos(a), 0.115 * math.sin(a)), (0.006, 0.009, 0.009), "Rim", na=8, nr=4)
    else:
        ring(mb, cr * 0.8 + 0.012, 0.075, 0.11, 0.005, "Chrome")
        ring(mb, -(cr * 0.8 + 0.010), 0.055, 0.105, 0.008, "Trim")    # sprocket
    o = mb.build(name, mats)
    return o

# ------------------------------------------------------------------ the bikes

def common(mb, c, head_top, axle_f, fork_x, bar_pts):
    """Fork, yokes, bars, chain, swingarm, pegs, calipers: shared by every style."""
    Rf, twf, _ = c["wf"]
    Rr, twr, _ = c["wr"]
    fy, ry = c["fy"], c["ry"]
    A = Vector(axle_f)
    T = Vector(head_top)
    d = (T - A).normalized()
    classic = c.get("classic")
    sport = c["style"] == "sport"
    for s in (1, -1):
        foot = A + Vector((s * fork_x, 0, 0))
        top = T + Vector((s * fork_x, 0, 0))
        mid = foot + d * 0.34
        if not classic:   # upside-down fork: thin chrome slider below, fat dark tube above
            sweep(mb, [foot - d * 0.03, mid], 0.023, "Gold", 16)      # gold-anodised slider
            sweep(mb, [mid - d * 0.02, top + d * 0.03], 0.034, "Gloss", 16)
            ring(mb, 0.0, 0.0, 0.036, 0.012, "Chrome", 16, c=mid - d * 0.005)   # dust seal band
        else:
            sweep(mb, [foot - d * 0.03, mid], 0.030, "Trim" if not classic else "Rim", 16)
            sweep(mb, [mid - d * 0.02, top + d * 0.02], 0.022, "Chrome", 16)
        blob(mb, foot, (0.022, 0.04, 0.035), "Trim", rot=Matrix.Rotation(-0.35, 3, "X"))
        # calliper behind the leg, over the disc
        cal = A + Vector((s * (twf / 2 + 0.018), -0.11, 0.07))
        if not classic or s == 1:
            blob(mb, cal, (0.018, 0.045, 0.06), "Caliper", ex=3.0, rot=Matrix.Rotation(0.6, 3, "X"))
    # yokes
    for z_off, th in ((0.0, 0.025), (-0.15, 0.035)):
        p = T + d * z_off
        blob(mb, p, (fork_x + 0.04, 0.045, th / 2 + 0.006), "Trim", ex=4.0)
    sweep(mb, [T - d * 0.17, T + d * 0.01], 0.035, "Trim", 16)   # steering head
    # bars
    for s in (1, -1):
        pts = [Vector((s * p[0], p[1], p[2])) for p in bar_pts]
        sweep(mb, pts, 0.011, "Chrome" if classic else "Trim", 10)
        g = pts[-1]
        dg = (pts[-1] - pts[-2]).normalized()
        sweep(mb, [g - dg * 0.11, g + dg * 0.005], 0.017, "Trim", 12)           # grip rubber
        sweep(mb, [g + dg * 0.005, g + dg * 0.02], 0.014, "Chrome", 12)          # bar end
        lev = g - dg * 0.13 + Vector((0, 0.02, 0))
        sweep(mb, [lev, lev + dg * 0.12 + Vector((0, 0.05, -0.01))], 0.005, "Chrome", 6)  # lever
        box(mb, g - dg * 0.14, (0.04, 0.045, 0.04), "Trim")                        # switch block
    # swingarm (twin tapered beams), chain, rear calliper, pegs
    piv = Vector((0, -0.08, 0.40))
    for s in ((1,) if c.get("single_sided") else (1, -1)):
        x = s * (twr / 2 + 0.035)
        if c.get("single_sided"):   # one deep cast-alloy arm, the wheel open on the right
            x = twr / 2 + 0.05
            loft(mb, [(0.06, piv.y + 0.02, piv.z, 0.03, 0.065, 0.065), (x * 0.8, piv.y - 0.12, piv.z - 0.005, 0.034, 0.072, 0.06),
                      (x, (piv.y + ry) / 2, (piv.z + Rr) / 2, 0.034, 0.06, 0.05), (x, ry + 0.06, Rr, 0.032, 0.05, 0.045),
                      (x, ry, Rr, 0.03, 0.075, 0.075), (x, ry - 0.06, Rr, 0.02, 0.05, 0.05)],
                 "Alu", na=24, ex=(3.4, 3.4))
            ring(mb, 0.0, 0.03, 0.082, 0.05, "Alu", 32, c=(x, ry, Rr))   # eccentric hub carrier
            continue
        loft(mb, [(x * 0.9, piv.y, piv.z, 0.022, 0.050, 0.050), (x, (piv.y + ry) / 2, (piv.z + Rr) / 2, 0.02, 0.042, 0.042),
                  (x, ry - 0.02, Rr, 0.018, 0.030, 0.030), (x, ry - 0.05, Rr, 0.012, 0.020, 0.020)],
             "Gloss" if sport else "Trim", na=16, ex=(3.0, 3.0))
        if classic:   # twin shocks
            lo, hi = Vector((x + s * 0.02, ry + 0.05, Rr + 0.02)), Vector((x + s * 0.03, ry + 0.17, 0.83))
            sweep(mb, [lo, hi], 0.012, "Chrome", 10)                              # damper rod
            for k in range(7):                                                    # spring coils
                p = lo + (hi - lo) * (0.25 + 0.09 * k)
                ring(mb, 0.0, 0.020, 0.030, 0.008, "Chrome", 12, c=p)
            sweep(mb, [lo + (hi - lo) * 0.78, hi], 0.026, "Trim", 12)             # top cap
    xs = -(twr * 0.4 + 0.012)
    fs = Vector((xs, 0.02, 0.36))
    rs = Vector((xs, ry, Rr))
    for dz_f, dz_r in ((0.045, 0.105), (-0.045, -0.105)):
        sweep(mb, [fs + Vector((0, 0, dz_f)), rs + Vector((0, 0, dz_r))], 0.007, "Trim", 6)
    ring(mb, 0.0, 0.0, 0.048, 0.012, "Trim", 20, c=fs)
    rx = twr * 0.4 + 0.012
    blob(mb, (rx + 0.012, ry + 0.07, Rr - 0.09), (0.016, 0.05, 0.035), "Caliper", ex=3.0)
    px, py, pz = c["ankle"]
    for s in (1, -1):
        sweep(mb, [(s * 0.11, py - 0.03, pz - 0.05), (s * (px + 0.05), py - 0.03, pz - 0.05)], 0.011, "Chrome", 10)
        box(mb, (s * 0.12, py - 0.06, pz), (0.016, 0.14, 0.10), "Trim", Matrix.Rotation(0.5, 3, "X"))


def stubby_exhaust(mb):
    """A short angular silencer tucked low on the right, under the swingarm
    pivot (where modern sports bikes hide it), brushed metal with two
    dark-bored outlets."""
    loft(mb, [(0.06, 0.07, 0.135, 0.035, 0.04, 0.04), (0.10, -0.01, 0.155, 0.072, 0.068, 0.058),
              (0.13, -0.13, 0.195, 0.07, 0.064, 0.055), (0.145, -0.19, 0.22, 0.054, 0.052, 0.046),
              (0.148, -0.2, 0.224, 0.044, 0.044, 0.04)], "Trim", na=28, ex=(3.6, 3.6),
         mat_fn=lambda p, sn: "Alu" if p.y > -0.06 else None)
    for dz in (0.022, -0.018):
        a, b = Vector((0.146, -0.19, 0.226 + dz)), Vector((0.152, -0.232, 0.244 + dz))
        sweep(mb, [a, b], 0.016, "Chrome", 14)
        blob(mb, b + (b - a).normalized() * 0.001, (0.013, 0.004, 0.013), "Gloss", ex=2.0,
             rot=Matrix.Rotation(-0.4, 3, "X"))


def led_tail(mb, c, tilt):
    """Slim LED tail light: two thin strips meeting at the tail's tip, set in a
    dark lens (the strips are the brake light the game switches)."""
    c = Vector(c)
    blob(mb, c, (0.05, 0.022, 0.011), "TailLens", ex=4.0, rot=Matrix.Rotation(tilt, 3, "X"))
    for s in (1, -1):
        blob(mb, c + Vector((s * 0.026, -0.006, 0.002)), (0.026, 0.006, 0.0045), "Taillight", ex=4.0,
             rot=Matrix.Rotation(tilt, 3, "X") @ Matrix.Rotation(s * 0.3, 3, "Z"))


def mirror(mb, s, base, head, mat_house):
    sweep(mb, [base, head], 0.007, "Trim", 8)
    h = Vector(head) + Vector((s * 0.03, 0.0, 0.0))
    blob(mb, h, (0.055, 0.022, 0.032), mat_house, ex=2.6, rot=Matrix.Rotation(s * 0.15, 3, "Z"))
    blob(mb, h + Vector((0, -0.016, 0)), (0.048, 0.010, 0.027), "Chrome", ex=2.6, rot=Matrix.Rotation(s * 0.15, 3, "Z"))


def build_sport(c, mats):
    """A modern superbike: a sharp beaked nose with a black face and slim LED
    eyes, layered side panels (two-tone, a gill vent between them), a polished
    aluminium twin-spar frame, a knife-edge tail kicked up high."""
    mb = MB()
    fy, ry = c["fy"], c["ry"]
    Rf, Rr = c["wf"][0], c["wr"][0]
    head_top = (0, 0.47, 0.92)
    common(mb, c, head_top, (0, fy, Rf), 0.10,
           [(0.10, 0.475, 0.885), (0.20, 0.455, 0.905), (0.30, 0.43, 0.93)])

    # --- the nose: a pointed beak, its face black round the lamps and the ram-air slot
    nose = [(0.985, 0.700, 0.722, 0.008), (0.965, 0.672, 0.760, 0.040), (0.92, 0.655, 0.818, 0.082),
            (0.84, 0.648, 0.872, 0.118), (0.74, 0.645, 0.915, 0.142), (0.64, 0.645, 0.935, 0.156),
            (0.55, 0.650, 0.930, 0.160), (0.47, 0.680, 0.880, 0.140)]
    n0 = len(mb.verts)
    loft(mb, [(0, y, (zb + zt) / 2, hw, (zt - zb) / 2, (zt - zb) / 2) for y, zb, zt, hw in nose], "Paint",
         na=56, step=0.012, ex=(4.2, 3.4), vertical=True, taper=(0.62, 0.2),
         mat_fn=lambda p, sn: "Gloss" if sn < -0.45 else None)
    nose_v = mb.verts[n0:]

    def front_y(x, z, r=0.012):
        """The nose's front surface at (x, z)."""
        near = [v.y for v in nose_v if abs(v.x - x) < r and abs(v.z - z) < r]
        return max(near) if near else 0.9
    # inner fairing: the dark body behind the panels (shows through the vent and gaps)
    loft(mb, [(0, 0.60, 0.62, 0.05, 0.10, 0.10), (0, 0.48, 0.56, 0.14, 0.20, 0.20), (0, 0.25, 0.53, 0.15, 0.20, 0.20),
              (0, 0.05, 0.50, 0.13, 0.16, 0.16), (0, -0.08, 0.50, 0.06, 0.10, 0.10)], "Gloss", na=32, ex=(3.0, 3.0),
         vertical=True)

    # --- side panels: the front one wraps behind the wheel; a gill gap; the rear one
    arc = lambda y: 0.30 + math.sqrt(max(0.0, (Rf + 0.035) ** 2 - (fy - y) ** 2)) if fy - y < Rf + 0.035 else 0.30
    W = [(0.92, 0.07), (0.84, 0.125), (0.72, 0.152), (0.58, 0.168), (0.42, 0.175), (0.26, 0.172), (0.10, 0.160),
         (-0.02, 0.140), (-0.10, 0.12)]
    def side_x(y, z):   # fullest at knee height, tucking in above and below
        k = (z - 0.62) / 0.30
        return lerp_keys(W, y) * (1.0 - 0.30 * k * k) + 0.004
    split = lambda y: 0.505 + (y - 0.25) * 0.36          # the two-tone line, rising to the nose
    top_f = lambda y: lerp_keys([(0.90, 0.70), (0.82, 0.80), (0.66, 0.845), (0.50, 0.815), (0.36, 0.765), (0.26, 0.73)], y)
    bot_f = lambda y: max(arc(y), lerp_keys([(0.90, 0.69), (0.40, 0.34), (0.26, 0.30)], y))
    top_r = lambda y: lerp_keys([(0.215, 0.715), (0.10, 0.68), (0.0, 0.62), (-0.07, 0.56), (-0.10, 0.52)], y)
    bot_r = lambda y: lerp_keys([(0.215, 0.30), (0.10, 0.31), (0.0, 0.36), (-0.07, 0.44), (-0.10, 0.51)], y)

    def two_tone(s, y0, y1, top, bot, nv):
        """One panel as three: black below the line, a thin light stripe, paint above."""
        cl = lambda f, lo, hi: (lambda y: min(max(f(y), lo(y)), hi(y)))
        line, line2 = split, (lambda y: split(y) + 0.014)
        shell(mb, s, y0, y1, cl(line, bot, top), bot, side_x, 0.008, "Gloss", nv=max(3, nv // 2))
        shell(mb, s, y0, y1, cl(line2, bot, top), cl(line, bot, top), side_x, 0.008, "Accent", nv=1)
        shell(mb, s, y0, y1, top, cl(line2, bot, top), side_x, 0.008, "Paint", nv=nv)

    for s in (1, -1):
        two_tone(s, 0.90, 0.255, top_f, bot_f, 14)
        two_tone(s, 0.215, -0.10, top_r, bot_r, 10)
        # three gill blades across the gap, dark
        for k in range(3):
            y = 0.245 - 0.012 * k
            z0, z1 = 0.40 + 0.02 * k, 0.69 - 0.03 * k
            sweep(mb, [(s * (side_x(y, z0) - 0.012), y - 0.006, z0), (s * (side_x(y, z1) - 0.012), y - 0.012, z1)],
                  0.004, "Gloss", 6)
    # belly pan (black), closing the bottom under the engine
    belly = [(0.40, 0.33, 0.40, 0.03), (0.34, 0.22, 0.40, 0.13), (0.15, 0.17, 0.36, 0.152), (-0.02, 0.19, 0.36, 0.13),
             (-0.10, 0.25, 0.36, 0.05)]
    loft(mb, [(0, y, (zb + zt) / 2, hw, (zt - zb) / 2, (zt - zb) / 2) for y, zb, zt, hw in belly], "Gloss",
         na=32, ex=(3.0, 3.4), vertical=True, taper=(0.0, 0.35))

    # --- the face: slim slanted LED eyes in the black, a ram-air slot between them
    def nose_hw(y):
        return lerp_keys([(n[0], n[3]) for n in nose], y)
    for s in (1, -1):
        # each eye: a slim LED slash in a black pocket on the nose, slanting up and out
        eye = []
        for k in range(7):
            u = k / 6
            x, z = s * (0.026 + 0.062 * u), 0.698 + 0.030 * u * u
            eye.append(Vector((x, front_y(x, z), z)))
        sweep(mb, [p_ + Vector((0, -0.006, 0)) for p_ in eye], 0.013, "Gloss", 10, r_end=0.008)
        sweep(mb, [p_ + Vector((0, 0.0005, 0.001)) for p_ in eye[:-1]], 0.0062, "Headlight", 10, r_end=0.004)
        sweep(mb, [p_ + Vector((0, -0.001, 0.011)) for p_ in eye[2:]], 0.0026, "Headlight", 6)   # DRL brow
        mirror(mb, s, (s * 0.15, 0.66, 0.90), (s * 0.235, 0.645, 0.96), "Paint")
    blob(mb, (0, 0.952, 0.695), (0.030, 0.026, 0.012), "Trim", ex=4.0)    # ram-air mouth
    blob(mb, (0, 0.56, 0.955), (0.075, 0.035, 0.03), "Gloss", rot=Matrix.Rotation(-0.6, 3, "X"))   # clocks

    # --- polished aluminium twin-spar frame (shows between the panels and the tank)
    for s in (1, -1):
        loft(mb, [(s * 0.07, 0.50, 0.82, 0.03, 0.04, 0.04), (s * 0.135, 0.36, 0.75, 0.022, 0.04, 0.04),
                  (s * 0.15, 0.18, 0.69, 0.02, 0.04, 0.04), (s * 0.145, 0.02, 0.64, 0.02, 0.04, 0.04),
                  (s * 0.13, -0.08, 0.52, 0.022, 0.08, 0.08), (s * 0.12, -0.08, 0.42, 0.022, 0.05, 0.05)],
             "Alu", na=20, ex=(4.0, 4.0))
        ring(mb, 0.0, 0.0, 0.03, 0.012, "Chrome", 16, c=(s * 0.135, -0.08, 0.42))   # swingarm pivot bolt
    # engine, headers, exhaust
    loft(mb, [(0, -0.09, 0.33, 0.05, 0.10, 0.10), (0, 0.0, 0.33, 0.15, 0.14, 0.13), (0, 0.24, 0.36, 0.15, 0.14, 0.13),
              (0, 0.33, 0.40, 0.06, 0.08, 0.08)], "Trim", na=24, vertical=True)
    blob(mb, (0.15, 0.06, 0.30), (0.02, 0.09, 0.08), "Alu")               # clutch cover
    for k in range(4):
        x = -0.09 + 0.06 * k
        sweep(mb, [(x, 0.38, 0.40), (x * 0.8, 0.44, 0.26), (x * 0.5, 0.30, 0.14), (0.02, 0.05, 0.13)], 0.016, "Chrome", 8)
    stubby_exhaust(mb)

    # --- tank: sharp-edged, a black airbox cover at its front
    loft(mb, [(0, -0.13, 0.80, 0.08, 0.05, 0.05), (0, -0.03, 0.80, 0.14, 0.10, 0.10), (0, 0.12, 0.815, 0.165, 0.135, 0.11),
              (0, 0.27, 0.825, 0.16, 0.135, 0.11), (0, 0.38, 0.845, 0.12, 0.10, 0.09), (0, 0.46, 0.865, 0.06, 0.05, 0.05),
              (0, 0.49, 0.875, 0.015, 0.02, 0.02)], "Paint", na=48, ex=(3.6, 3.0), vertical=True, taper=(0.5, 0.0),
         mat_fn=lambda p, sn: "Gloss" if p.y > 0.34 and sn > 0.3 else None)
    # rider's seat, then the tail
    loft(mb, [(0, -0.08, 0.83, 0.03, 0.03, 0.03), (0, -0.11, 0.835, 0.11, 0.035, 0.04), (0, -0.28, 0.835, 0.125, 0.032, 0.04),
              (0, -0.40, 0.85, 0.10, 0.03, 0.04), (0, -0.46, 0.862, 0.05, 0.03, 0.03), (0, -0.475, 0.866, 0.01, 0.02, 0.02)],
         "Trim", na=32, ex=(2.6, 3.0), vertical=True)
    # knife-edge tail: kicked up high, sharp at the top, open under (black undertray)
    tail = [(-0.10, 0.66, 0.80, 0.13), (-0.30, 0.71, 0.835, 0.128), (-0.50, 0.77, 0.89, 0.105), (-0.66, 0.83, 0.945, 0.078),
            (-0.80, 0.885, 0.985, 0.05), (-0.90, 0.925, 1.0, 0.026), (-0.95, 0.948, 0.998, 0.008)]
    loft(mb, [(0, y, (zb + zt) / 2, hw, (zt - zb) / 2, (zt - zb) / 2) for y, zb, zt, hw in tail], "Paint",
         na=48, ex=(4.6, 3.2), vertical=True, taper=(0.55, 0.05),
         mat_fn=lambda p, sn: "Gloss" if sn < -0.55 else None)
    # passenger cowl hump over the pillion seat, black, with a paint stripe
    loft(mb, [(0, -0.47, 0.875, 0.02, 0.01, 0.01), (0, -0.50, 0.89, 0.085, 0.03, 0.02), (0, -0.62, 0.925, 0.07, 0.035, 0.02),
              (0, -0.72, 0.955, 0.045, 0.03, 0.02), (0, -0.76, 0.965, 0.01, 0.01, 0.01)], "Gloss", na=24, ex=(3.4, 3.0),
         vertical=True)
    # undertray
    loft(mb, [(0, -0.30, 0.715, 0.10, 0.02, 0.02), (0, -0.55, 0.79, 0.08, 0.02, 0.02), (0, -0.80, 0.885, 0.04, 0.015, 0.015)],
         "Gloss", na=20, ex=(3.0, 3.0))
    # LED tail: a slim strip under the tip, two blades along the tail's underside edges
    led_tail(mb, (0, -0.905, 0.928), 0.55)
    for s in (1, -1):
        sweep(mb, [(s * 0.072, -0.64, 0.832), (s * 0.05, -0.76, 0.875), (s * 0.03, -0.86, 0.912)], 0.0045, "Taillight", 6)
    # tail tidy: a slim black bracket down from the undertray to the plate, indicators on it
    loft(mb, [(0, -0.74, 0.845, 0.05, 0.006, 0.006), (0, -0.84, 0.80, 0.06, 0.006, 0.006),
              (0, -0.895, 0.73, 0.075, 0.006, 0.006), (0, -0.905, 0.695, 0.09, 0.006, 0.006)], "Trim", na=16, ex=(4.0, 4.0))
    for s_ in (1, -1):
        sweep(mb, [(s_ * 0.07, -0.85, 0.79), (s_ * 0.12, -0.865, 0.795)], 0.005, "Trim", 6)
        blob(mb, (s_ * 0.13, -0.868, 0.796), (0.018, 0.012, 0.009), "TailLens", ex=4.0)
    guard(mb, ry, Rr, Rr + 0.025, 60, 120, 0.075, 0.006, "Trim")
    guard(mb, fy, Rf, Rf + 0.028, 35, 125, 0.068, 0.007, "Paint")
    return mb, (-0.91, 0.62), dict(scr=[(0.84, 0.872, 0.01, 0.10), (0.74, 0.915, 0.06, 0.125), (0.64, 0.935, 0.10, 0.12),
                                        (0.57, 0.935, 0.12, 0.08)])


def build_naked(c, mats):
    mb = MB()
    classic = c.get("classic")
    fy, ry = c["fy"], c["ry"]
    Rf, Rr = c["wf"][0], c["wr"][0]
    head_top = (0, 0.47, 0.96)
    common(mb, c, head_top, (0, fy, Rf), 0.095,
           [(0.04, 0.47, 0.98), (0.045, 0.465, 1.03), (0.15, 0.45, 1.05), (0.25, 0.425, 1.07), (0.33, 0.40, 1.08)])
    for s in (1, -1):
        if classic:
            mirror(mb, s, (s * 0.24, 0.43, 1.07), (s * 0.29, 0.41, 1.22), "Chrome")
        else:   # bar-end mirrors: a short arm out and down from each bar end, a sharp housing
            g = Vector((s * 0.355, 0.395, 1.08))
            sweep(mb, [g, g + Vector((s * 0.05, -0.005, -0.03)), g + Vector((s * 0.085, 0.0, -0.035))], 0.007, "Trim", 8)
            h = g + Vector((s * 0.12, 0.0, -0.03))
            blob(mb, h, (0.048, 0.02, 0.028), "Gloss", ex=3.4, rot=Matrix.Rotation(s * 0.2, 3, "Y"))
            blob(mb, h + Vector((0, -0.014, 0)), (0.042, 0.008, 0.023), "Chrome", ex=3.4, rot=Matrix.Rotation(s * 0.2, 3, "Y"))
    # head lamp on brackets, clocks
    lamp = Vector((0, 0.60, 0.86))
    r = 0.085 if classic else 0.075
    if classic:
        loft(mb, [(0, lamp.y - 0.09, lamp.z, 0.02, 0.02, 0.02), (0, lamp.y - 0.06, lamp.z, r * 0.8, r * 0.8, r * 0.8),
                  (0, lamp.y, lamp.z, r, r, r), (0, lamp.y + 0.012, lamp.z, r * 0.98, r * 0.98, r * 0.98)],
             "Chrome", na=32, ex=(2.0, 2.0))
        loft(mb, [(0, lamp.y + 0.008, lamp.z, r * 0.9, r * 0.9, r * 0.9), (0, lamp.y + 0.03, lamp.z, r * 0.7, r * 0.7, r * 0.7),
                  (0, lamp.y + 0.036, lamp.z, 0.01, 0.01, 0.01)], "Headlight", na=32, ex=(2.0, 2.0))
    else:   # LED headlamp: an angular dark unit, a projector in the middle, two LED blades either side
        loft(mb, [(0, lamp.y - 0.08, lamp.z, 0.03, 0.03, 0.03), (0, lamp.y - 0.04, lamp.z + 0.005, 0.085, 0.07, 0.06),
                  (0, lamp.y, lamp.z + 0.008, 0.095, 0.078, 0.066), (0, lamp.y + 0.012, lamp.z + 0.008, 0.092, 0.075, 0.063)],
             "Gloss", na=32, ex=(4.0, 3.2), taper=(0.35, 0.1))
        revolve(mb, [(0.001, lamp.y + 0.03), (0.026, lamp.y + 0.026), (0.03, lamp.y + 0.016)], "Headlight", 24)
        revolve(mb, [(0.03, lamp.y + 0.016), (0.036, lamp.y + 0.014), (0.036, lamp.y + 0.004)], "Chrome", 24)
        for s in (1, -1):
            blob(mb, (s * 0.062, lamp.y + 0.016, lamp.z + 0.008), (0.007, 0.006, 0.055), "Headlight", ex=4.0,
                 rot=Matrix.Rotation(s * 0.22, 3, "Y"))
    sym(lambda s: sweep(mb, [(s * 0.095, 0.53, 0.86), (s * 0.075, lamp.y - 0.03, lamp.z)], 0.01, "Trim", 8))
    if classic:
        for s in (1, -1):
            blob(mb, (s * 0.06, 0.47, 1.03), (0.035, 0.035, 0.012), "Chrome", ex=2.0)
            blob(mb, (s * 0.06, 0.475, 1.042), (0.028, 0.028, 0.004), "Gloss", ex=2.0)
    else:
        blob(mb, (0, 0.49, 1.03), (0.07, 0.03, 0.04), "Gloss", rot=Matrix.Rotation(-0.7, 3, "X"))
        # small fly screen over the lamp
        loft(mb, [(0, 0.64, 0.95, 0.05, 0.005, 0.005), (0, 0.60, 0.97, 0.085, 0.006, 0.006), (0, 0.55, 1.0, 0.07, 0.005, 0.005)],
             "Paint", na=16, ex=(3.0, 3.0))
    # frame
    for s in (1, -1):
        if classic:   # steel cradle
            sweep(mb, [(s * 0.03, 0.48, 0.82), (s * 0.06, 0.25, 0.80), (s * 0.10, -0.05, 0.78), (s * 0.12, -0.20, 0.76)],
                  0.018, "Trim", 10)
            sweep(mb, [(s * 0.03, 0.50, 0.78), (s * 0.08, 0.38, 0.40), (s * 0.09, 0.30, 0.16), (s * 0.10, -0.05, 0.16),
                       (s * 0.12, -0.10, 0.40), (s * 0.12, -0.15, 0.70)], 0.017, "Trim", 10)
        else:         # polished aluminium twin spar, its pivot plate down to the swingarm
            loft(mb, [(s * 0.06, 0.50, 0.86, 0.03, 0.04, 0.04), (s * 0.135, 0.36, 0.78, 0.022, 0.045, 0.045),
                      (s * 0.15, 0.18, 0.72, 0.02, 0.045, 0.045), (s * 0.145, 0.02, 0.67, 0.02, 0.045, 0.045),
                      (s * 0.13, -0.08, 0.54, 0.022, 0.08, 0.08), (s * 0.12, -0.08, 0.42, 0.022, 0.05, 0.05)],
                 "Alu", na=20, ex=(4.0, 4.0))
            ring(mb, 0.0, 0.0, 0.03, 0.012, "Chrome", 16, c=(s * 0.135, -0.08, 0.42))
    # engine
    if classic:   # single cylinder, finned
        loft(mb, [(0, -0.08, 0.30, 0.05, 0.08, 0.08), (0, 0.0, 0.30, 0.13, 0.12, 0.11), (0, 0.22, 0.30, 0.12, 0.11, 0.10),
                  (0, 0.28, 0.30, 0.05, 0.07, 0.07)], "Trim", na=24, vertical=True)
        sym(lambda s: blob(mb, (s * 0.13, 0.06, 0.30), (0.025, 0.08, 0.08), "Chrome", ex=2.0))
        cyl_a, cyl_b = Vector((0, 0.17, 0.40)), Vector((0, 0.25, 0.66))
        dd = (cyl_b - cyl_a)
        for k in range(9):
            p = cyl_a + dd * (k / 8)
            w = 0.085 - 0.01 * abs(k - 4) / 4
            blob(mb, p, (w, w * 0.9, 0.006), "Rim", ex=3.0, rot=Matrix.Rotation(-0.30, 3, "X"))
        sweep(mb, [cyl_a, cyl_b], 0.055, "Trim", 16)
        blob(mb, cyl_b + Vector((0, 0.01, 0.03)), (0.07, 0.065, 0.04), "Chrome", ex=3.0, rot=Matrix.Rotation(-0.30, 3, "X"))
        # upswept pipe on the right
        sweep(mb, [(0.03, 0.30, 0.55), (0.05, 0.38, 0.40), (0.07, 0.30, 0.22), (0.13, 0.05, 0.25),
                   (0.16, -0.20, 0.36)], 0.022, "Chrome", 12)
        loft(mb, [(0.16, -0.18, 0.35, 0.02, 0.025, 0.025), (0.165, -0.24, 0.38, 0.045, 0.045, 0.045),
                  (0.17, -0.52, 0.50, 0.04, 0.04, 0.04), (0.17, -0.56, 0.52, 0.03, 0.03, 0.03), (0.17, -0.565, 0.522, 0.018, 0.018, 0.018)],
             "Chrome", na=24, ex=(2.0, 2.0))
    else:         # inline four, exposed
        loft(mb, [(0, -0.09, 0.31, 0.05, 0.10, 0.10), (0, 0.0, 0.31, 0.16, 0.13, 0.12), (0, 0.24, 0.33, 0.16, 0.13, 0.12),
                  (0, 0.32, 0.36, 0.06, 0.08, 0.08)], "Trim", na=24, vertical=True)
        loft(mb, [(0, 0.12, 0.45, 0.15, 0.04, 0.04), (0, 0.24, 0.66, 0.155, 0.055, 0.055),
                  (0, 0.27, 0.72, 0.14, 0.035, 0.035)], "Trim", na=24, ex=(4.0, 4.0))
        loft(mb, [(0, 0.24, 0.70, 0.14, 0.03, 0.03), (0, 0.29, 0.77, 0.15, 0.035, 0.035), (0, 0.31, 0.80, 0.12, 0.02, 0.02)],
             "Rim", na=24, ex=(4.0, 4.0))   # cam cover takes the rim colour
        sym(lambda s: blob(mb, (s * 0.16, 0.05, 0.30), (0.022, 0.095, 0.085), "Rim", ex=2.2))
        box(mb, (0, 0.42, 0.56), (0.30, 0.035, 0.22), "Gloss", Matrix.Rotation(-0.25, 3, "X"))   # radiator
        for k in range(4):
            x = -0.09 + 0.06 * k
            sweep(mb, [(x, 0.33, 0.58), (x, 0.43, 0.42), (x * 0.7, 0.36, 0.20), (x * 0.3, 0.18, 0.13), (0.02, 0.0, 0.13)],
                  0.017, "Chrome", 8)
        stubby_exhaust(mb)
    # tank
    if classic:
        tank = [(-0.08, 0.80, 0.86, 0.06), (0.0, 0.74, 0.93, 0.13), (0.16, 0.74, 0.98, 0.155), (0.32, 0.76, 0.98, 0.14),
                (0.43, 0.80, 0.95, 0.09), (0.48, 0.84, 0.93, 0.02)]
    else:
        tank = [(-0.10, 0.78, 0.88, 0.08), (0.0, 0.72, 0.97, 0.16), (0.16, 0.70, 1.03, 0.20), (0.32, 0.72, 1.03, 0.19),
                (0.43, 0.76, 0.99, 0.14), (0.49, 0.83, 0.96, 0.06), (0.51, 0.87, 0.95, 0.01)]
    loft(mb, [(0, y, (zb + zt) / 2, hw, (zt - zb) / 2, (zt - zb) / 2) for y, zb, zt, hw in tank], "Paint",
         na=48, ex=(2.4, 3.2) if classic else (3.8, 3.0), vertical=True, taper=(0.0, 0.0) if classic else (0.45, 0.0),
         mat_fn=None if classic else (lambda p, sn: "Gloss" if p.y > 0.40 and sn > 0.2 else None))
    if not classic:
        # sharp side scoops off the tank over the radiator: paint over a black
        # lower blade, a fine light stripe between (crisp separate panels)
        sc_top = lambda y: lerp_keys([(0.56, 0.73), (0.48, 0.795), (0.34, 0.815), (0.20, 0.80), (0.10, 0.775)], y)
        sc_mid = lambda y: lerp_keys([(0.56, 0.725), (0.48, 0.71), (0.34, 0.685), (0.20, 0.69), (0.10, 0.735)], y)
        sc_bot = lambda y: sc_mid(y) - 0.032 * math.sin(math.pi * min(1.0, max(0.0, (0.56 - y) / 0.46)))
        sx = lambda y, z: lerp_keys([(0.56, 0.12), (0.46, 0.185), (0.30, 0.205), (0.16, 0.195), (0.10, 0.18)], y) \
            * (1.0 - 0.25 * ((z - 0.70) / 0.2) ** 2)
        for s in (1, -1):
            shell(mb, s, 0.56, 0.10, sc_mid, sc_bot, sx, 0.008, "Gloss", nv=6)
            shell(mb, s, 0.56, 0.10, lambda y: sc_mid(y) + 0.012, sc_mid, sx, 0.008, "Accent", nv=1)
            shell(mb, s, 0.56, 0.10, sc_top, lambda y: sc_mid(y) + 0.012, sx, 0.008, "Paint", nv=8)
        # black chin spoiler under the engine
        loft(mb, [(0, 0.40, 0.30, 0.04, 0.05, 0.05), (0, 0.32, 0.22, 0.13, 0.07, 0.06), (0, 0.12, 0.17, 0.15, 0.06, 0.05),
                  (0, -0.04, 0.19, 0.12, 0.05, 0.04), (0, -0.10, 0.23, 0.04, 0.03, 0.03)], "Gloss",
             na=28, ex=(3.0, 3.4), vertical=True, taper=(0.0, 0.35))
    # seat and tail
    if classic:
        seat = [(-0.06, 0.83, 0.86, 0.05), (-0.10, 0.82, 0.90, 0.12), (-0.40, 0.82, 0.91, 0.125), (-0.66, 0.83, 0.91, 0.11),
                (-0.72, 0.84, 0.90, 0.05)]
        tail = [(-0.18, 0.70, 0.84, 0.10), (-0.45, 0.72, 0.84, 0.11), (-0.70, 0.74, 0.85, 0.10), (-0.80, 0.76, 0.85, 0.06),
                (-0.83, 0.78, 0.84, 0.01)]
        tl, plate = (0, -0.84, 0.80), (-0.88, 0.62)
    else:
        seat = [(-0.07, 0.84, 0.87, 0.04), (-0.10, 0.83, 0.89, 0.13), (-0.28, 0.82, 0.885, 0.14), (-0.42, 0.85, 0.91, 0.11),
                (-0.56, 0.88, 0.94, 0.07), (-0.60, 0.90, 0.94, 0.02)]
        tail = [(-0.12, 0.66, 0.85, 0.13), (-0.34, 0.71, 0.865, 0.125), (-0.54, 0.79, 0.93, 0.09), (-0.70, 0.86, 0.985, 0.055),
                (-0.80, 0.905, 1.0, 0.025), (-0.84, 0.925, 0.998, 0.006)]
        tl, plate = (0, -0.80, 0.918), (-0.90, 0.60)
    loft(mb, [(0, y, (zb + zt) / 2, hw, (zt - zb) / 2, (zt - zb) / 2) for y, zb, zt, hw in seat], "Trim",
         na=32, ex=(2.6, 3.0), vertical=True)
    loft(mb, [(0, y, (zb + zt) / 2, hw, (zt - zb) / 2, (zt - zb) / 2) for y, zb, zt, hw in tail], "Paint",
         na=40 if classic else 48, ex=(2.4, 3.0) if classic else (4.6, 3.2), vertical=True,
         taper=(0.0, 0.0) if classic else (0.55, 0.05),
         mat_fn=None if classic else (lambda p, sn: "Gloss" if sn < -0.55 else None))
    if not classic:   # undertray, LED blades under the tail's edges, a black tail tidy with indicators
        loft(mb, [(0, -0.30, 0.715, 0.10, 0.02, 0.02), (0, -0.52, 0.80, 0.08, 0.02, 0.02), (0, -0.74, 0.885, 0.04, 0.015, 0.015)],
             "Gloss", na=20, ex=(3.0, 3.0))
        for s in (1, -1):
            sweep(mb, [(s * 0.068, -0.60, 0.835), (s * 0.045, -0.70, 0.875), (s * 0.026, -0.78, 0.905)], 0.0045, "Taillight", 6)
        loft(mb, [(0, -0.70, 0.85, 0.05, 0.006, 0.006), (0, -0.80, 0.80, 0.06, 0.006, 0.006),
                  (0, -0.88, 0.72, 0.075, 0.006, 0.006), (0, -0.895, 0.675, 0.09, 0.006, 0.006)], "Trim", na=16, ex=(4.0, 4.0))
        for s in (1, -1):
            sweep(mb, [(s * 0.07, -0.82, 0.78), (s * 0.12, -0.835, 0.785)], 0.005, "Trim", 6)
            blob(mb, (s * 0.13, -0.838, 0.786), (0.018, 0.012, 0.009), "TailLens", ex=4.0)
    if classic:
        blob(mb, tl, (0.055, 0.03, 0.02), "Taillight", ex=2.6)
    else:
        led_tail(mb, tl, 0.3)
    if classic:
        sweep(mb, [(0, tl[1] + 0.03, tl[2] - 0.05), (0, plate[0] + 0.02, plate[1] + 0.10)], 0.014, "Trim", 10)
    guard(mb, fy, Rf, Rf + 0.028, 30, 130 if classic else 120, 0.06 if classic else 0.065, 0.006,
          "Chrome" if classic else "Paint")
    guard(mb, ry, Rr, Rr + 0.03, 40 if classic else 60, 150 if classic else 120, 0.07, 0.006,
          "Chrome" if classic else "Trim")
    return mb, plate, None


def build(name, c):
    global Q
    Q = c.get("detail", 1.0)
    bc.clear_scene()
    mats = bc.materials_for(c["paint"])
    mats["GlassTint"] = bc.make_material("GlassTint", (0.05, 0.06, 0.07), 0.0, 0.05)
    mb, plate, extra = (build_sport if c["style"] == "sport" else build_naked)(c, mats)
    body = mb.build("Body", mats)
    root = bpy.data.objects.new(name, None)
    bpy.context.scene.collection.objects.link(root)
    body.parent = root
    if extra and extra.get("scr"):   # sport screen: a thin curved sheet over the clocks
        g = MB()
        keys = extra["scr"]
        rows = []
        for i in range(25):
            y = keys[0][0] + (keys[-1][0] - keys[0][0]) * i / 24
            ys = [k[0] for k in keys][::-1]
            zb, h, hw = (catmull(ys, [k[j] for k in keys][::-1], y) for j in (1, 2, 3))
            row = []
            for j in range(17):
                th = math.pi * j / 16
                row.append(g.v((hw * se(math.cos(th), 2.4), y, zb + h * se(math.sin(th), 2.4))))
            rows.append(row)
        for i in range(24):
            for j in range(16):
                g.f([rows[i][j], rows[i][j + 1], rows[i + 1][j + 1], rows[i + 1][j]], "GlassTint")
        glass = g.build("Glass", mats)
        mod = glass.modifiers.new("t", "SOLIDIFY")
        mod.thickness = 0.004
        glass.parent = root
    for wname, y, wd, front in (("Wheel_F", c["fy"], c["wf"], True), ("Wheel_R", c["ry"], c["wr"], False)):
        w = build_wheel(wname, c, wd, front, mats)
        w.location = (0, y, wd[0])
        w.parent = root
    sp = dict(style=c["style"], grip=c["grip"], pelvis=c["pelvis"], ankle=c["ankle"], lean=c["lean"])
    for part in bc.build_rider_real(sp, mats):
        part.parent = body
    # side stand (shown when parked), plate under the tail
    px, pz = c["pelvis"][1], c["ankle"][2]
    st = MB()
    sweep(st, [(-0.11, px + 0.25, pz - 0.05), (-0.30, px + 0.21, 0.05)], 0.015, "Trim", 10)
    box(st, (-0.30, px + 0.21, 0.04), (0.06, 0.05, 0.012), "Trim")
    st.build("Stand", mats).parent = body
    py, pz = plate
    d = MB()
    box(d, (0, py, pz), (0.21, 0.012, 0.14), "Trim")
    box(d, (0, py - 0.007, pz), (0.19, 0.008, 0.12), "Plate")
    dobj = d.build("Details", mats)
    for p in dobj.data.polygons:
        p.use_smooth = False
    dobj.parent = body
    tot = 0
    for o in [o for o in bpy.context.scene.objects if o.type == "MESH"]:
        t = sum(len(p.vertices) - 2 for p in o.data.polygons)
        tot += t
        print("part %-10s %6d tris %s" % (o.name, t, [s.material.name for s in o.material_slots]))
    print("%s: total %d triangles" % (name, tot))
    bpy.ops.object.select_all(action="SELECT")
    out = "%s/%s.glb" % (OUT_DIR, name)
    bpy.ops.export_scene.gltf(filepath=out, export_format="GLB", export_yup=True, export_apply=True,
                              export_materials="EXPORT", export_image_format="NONE")
    print("%s: wrote %s" % (name, out))


def main():
    only = arg("--only")
    for name, c in BIKES.items():
        if only and name not in only.split(","):
            continue
        build(name, c)


main()
