"""Draws the TURBO GAS button art: a glossy red jerrycan (fuel can).

Run:  python tools/art/make_gas_can.py
Writes assets/ui/gas_can.png (transparent, 160 x 184) and, for the empty
state, assets/ui/gas_can_grey.png. Drawn 4x larger and scaled down, so the
edges are smooth.
"""
import io
import os

from PIL import Image, ImageDraw, ImageFilter

SS = 4                       # supersampling
W, H = 160, 184              # final size
OUT = os.path.join(os.path.dirname(__file__), "..", "..", "assets", "ui")


def lerp(a, b, t):
    return tuple(int(round(a[i] + (b[i] - a[i]) * t)) for i in range(len(a)))


def can(base_light, base_dark, rim, grey=False):
    w, h = W * SS, H * SS
    img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    s = SS

    # body outline: a tall box with a cut top-right corner (where the spout is)
    x0, x1 = 22 * s, 138 * s
    y0, y1 = 44 * s, 172 * s
    cut = 34 * s
    body = [(x0 + 10 * s, y0), (x1 - cut, y0), (x1, y0 + cut), (x1, y1 - 10 * s),
            (x1 - 10 * s, y1), (x0 + 10 * s, y1), (x0, y1 - 10 * s), (x0, y0 + 10 * s)]

    # soft drop shadow
    sh = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    ImageDraw.Draw(sh).polygon([(x + 5 * s, y + 7 * s) for x, y in body], fill=(0, 0, 0, 120))
    sh = sh.filter(ImageFilter.GaussianBlur(6 * s))
    img.alpha_composite(sh)

    # body fill: a left-to-right gradient (lit from the left), clipped to the outline
    grad = Image.new("RGBA", (w, h))
    gd = ImageDraw.Draw(grad)
    for x in range(w):
        t = min(max((x - x0) / (x1 - x0), 0.0), 1.0)
        c = lerp(base_light, base_dark, t ** 1.4)
        gd.line([(x, 0), (x, h)], fill=c + (255,))
    mask = Image.new("L", (w, h), 0)
    ImageDraw.Draw(mask).polygon(body, fill=255)
    img.paste(grad, (0, 0), mask)

    d = ImageDraw.Draw(img)
    # the pressed X on the side, with a raised frame round it
    fx0, fy0, fx1, fy1 = x0 + 16 * s, y0 + 22 * s, x1 - 16 * s, y1 - 16 * s
    d.rounded_rectangle([fx0, fy0, fx1, fy1], radius=8 * s, outline=lerp(base_dark, (0, 0, 0), 0.25) + (255,), width=5 * s)
    d.rounded_rectangle([fx0 + 3 * s, fy0 + 3 * s, fx1 + 3 * s, fy1 + 3 * s], radius=8 * s,
                        outline=lerp(base_light, (255, 255, 255), 0.25) + (110,), width=2 * s)
    for (ax, ay, bx, by) in ((fx0 + 8 * s, fy0 + 8 * s, fx1 - 8 * s, fy1 - 8 * s),
                             (fx1 - 8 * s, fy0 + 8 * s, fx0 + 8 * s, fy1 - 8 * s)):
        d.line([(ax, ay), (bx, by)], fill=lerp(base_dark, (0, 0, 0), 0.3) + (255,), width=7 * s)
        d.line([(ax - 2 * s, ay + 2 * s), (bx - 2 * s, by + 2 * s)], fill=lerp(base_light, (255, 255, 255), 0.3) + (120,), width=2 * s)

    # handle: a three-slot bar on top, left of the spout
    hx0, hx1 = x0 + 8 * s, x1 - cut - 6 * s
    hy0, hy1 = 14 * s, y0 + 4 * s
    d.rounded_rectangle([hx0, hy0, hx1, hy1], radius=10 * s, fill=lerp(base_light, base_dark, 0.35) + (255,),
                        outline=rim + (255,), width=3 * s)
    slot_w = (hx1 - hx0 - 16 * s) / 3
    for i in range(3):
        sx = hx0 + 8 * s + i * slot_w
        d.rounded_rectangle([sx + 3 * s, hy0 + 8 * s, sx + slot_w - 3 * s, hy1 - 10 * s], radius=5 * s,
                            fill=(0, 0, 0, 0))
    # punch the slots out (transparent)
    holes = Image.new("L", (w, h), 0)
    hd = ImageDraw.Draw(holes)
    for i in range(3):
        sx = hx0 + 8 * s + i * slot_w
        hd.rounded_rectangle([sx + 3 * s, hy0 + 8 * s, sx + slot_w - 3 * s, hy1 - 10 * s], radius=5 * s, fill=255)
    clear = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    img.paste(clear, (0, 0), holes)

    # spout: a short angled neck with a dark screw cap, on the cut corner
    nx, ny = x1 - cut * 0.5, y0 + cut * 0.5
    neck = [(nx - 12 * s, ny - 2 * s), (nx + 2 * s, ny - 16 * s), (nx + 16 * s, ny - 2 * s), (nx + 2 * s, ny + 12 * s)]
    d.polygon(neck, fill=lerp(base_light, base_dark, 0.5) + (255,), outline=rim + (255,))
    cx, cy = nx + 10 * s, ny - 10 * s
    cap = [(cx - 10 * s, cy - 2 * s), (cx + 2 * s, cy - 14 * s), (cx + 16 * s, cy), (cx + 4 * s, cy + 12 * s)]
    d.polygon(cap, fill=(48, 48, 52, 255) if not grey else (70, 70, 74, 255), outline=(20, 20, 22, 255))
    d.line([(cx - 6 * s, cy - 3 * s), (cx + 3 * s, cy - 11 * s)], fill=(130, 130, 136, 255), width=2 * s)

    # outline round the body, then a soft gloss streak down the lit side
    d.line(body + [body[0]], fill=rim + (255,), width=3 * s, joint="curve")
    gloss = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    gl = ImageDraw.Draw(gloss)
    gl.rounded_rectangle([x0 + 7 * s, y0 + 8 * s, x0 + 17 * s, y1 - 18 * s], radius=5 * s, fill=(255, 255, 255, 95))
    gl.rounded_rectangle([x0 + 22 * s, y0 + 6 * s, x1 - cut - 4 * s, y0 + 11 * s], radius=3 * s, fill=(255, 255, 255, 60))
    gloss = gloss.filter(ImageFilter.GaussianBlur(2 * s))
    img.alpha_composite(gloss)

    return img.resize((W, H), Image.LANCZOS)


def main():
    os.makedirs(OUT, exist_ok=True)
    red = can((236, 58, 40), (150, 18, 14), (92, 10, 8))
    red.save(os.path.join(OUT, "gas_can.png"))
    grey = can((150, 152, 158), (86, 88, 94), (50, 52, 56), grey=True)
    grey.save(os.path.join(OUT, "gas_can_grey.png"))
    print("wrote", os.path.abspath(OUT))


if __name__ == "__main__":
    main()
