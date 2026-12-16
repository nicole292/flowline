"""Writes the honeycomb grille mesh textures (assets/vehicles/grille_hex*.png):
a seamless tile of pointy-top hexagonal holes in a thin black lattice, as
on real front grilles and vents. Albedo (dark lattice, near-black holes)
and a normal map (the lattice bars rounded). Pure Python + Pillow.
Run: python tools/textures/make_grille.py"""
import math
from PIL import Image

A = 1.0                                     # hex circumradius
W, H = 2 * math.sqrt(3) * A, 3 * A          # two columns, one row pair: seamless
PX = 256
PY = int(round(PX * H / W))
APO = A * math.sqrt(3) / 2                  # apothem
BAR = 0.17                                  # half the lattice bar width
S3 = math.sqrt(3) / 2
centres = [(i * math.sqrt(3) * A + (j % 2) * math.sqrt(3) * A / 2, j * 1.5 * A)
           for i in range(-1, 4) for j in range(-1, 3)]


def height(x, y):
    best = 1e9
    for cx, cy in centres:
        dx, dy = x - cx, y - cy
        d = max(abs(dx), abs(dx * 0.5 + dy * S3), abs(dx * 0.5 - dy * S3))
        best = min(best, d)
    edge = APO - best                        # distance into the hole from the lattice edge
    return math.sqrt(max(0.0, 1 - (edge / BAR) ** 2)) if edge < BAR else 0.0


hs = [[height((i + 0.5) / PX * W, (j + 0.5) / PY * H) for i in range(PX)] for j in range(PY)]
alb = Image.new("RGB", (PX, PY))
nrm = Image.new("RGB", (PX, PY))
for j in range(PY):
    for i in range(PX):
        h = hs[j][i]
        a = 0.004 + (0.07 * (0.55 + 0.45 * h) if h > 0 else 0.0)
        v = int(round(255 * a ** (1 / 2.2)))
        alb.putpixel((i, j), (v, v, v))
        gx = (hs[j][(i + 1) % PX] - hs[j][(i - 1) % PX]) * 1.5
        gy = (hs[(j + 1) % PY][i] - hs[(j - 1) % PY][i]) * 1.5
        ln = math.sqrt(gx * gx + gy * gy + 1)
        nrm.putpixel((i, j), tuple(int(round(255 * (c * 0.5 + 0.5))) for c in (-gx / ln, gy / ln, 1 / ln)))
alb.save("assets/vehicles/grille_hex.png")
nrm.save("assets/vehicles/grille_hex_n.png")
print("grille textures", PX, PY)
