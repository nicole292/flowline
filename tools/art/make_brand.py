"""App icon and Google Play feature graphic from the Blender renders
(tools/blender/render_brand.py -> docs/store/src/brand_icon.png, brand_wide.png).

  python tools/art/make_brand.py

Writes:
  assets/brand/icon_1024.png      iOS app icon (in the build)
  assets/brand/icon.png           192 px launcher icon (Android legacy, Godot)
  assets/brand/adaptive_background.png / adaptive_foreground.png (432 px, Android)
  docs/store/v65/icon-512.png     Google Play listing icon
  docs/store/v65/feature-graphic.png   1024 x 500
  assets/brand/splash.png         2400 x 1080 opening screen (boot splash and the
                                  first frame of the loading screen, scripts/ui/splash.gd)
"""
import io
import os

from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
SRC = os.path.join(ROOT, "docs", "store", "src")
OUT = os.path.join(ROOT, "docs", "store", "v65")
BRAND = os.path.join(ROOT, "assets", "brand")
BOLD = os.path.join(ROOT, "assets", "fonts", "BarlowSemiCondensed-Bold.ttf")
ORANGE = (255, 128, 32)


def font(size):
    return ImageFont.truetype(BOLD, size)


def shade(im, top=0.0, bottom=0.55, start=0.62):
    """Darken towards the bottom (road glare) and a little at the top."""
    w, h = im.size
    g = Image.new("L", (1, h))
    for y in range(h):
        t = y / (h - 1)
        a = 0.0
        if t > start:
            a = bottom * ((t - start) / (1.0 - start)) ** 1.4
        if t < 0.25:
            a = max(a, top * (1.0 - t / 0.25))
        g.putpixel((0, y), int(255 * a))
    mask = g.resize((w, h))
    return Image.composite(Image.new("RGB", (w, h), (4, 6, 12)), im, mask)


def flow_line(size, pts, width, glow):
    """A thin orange light line with a soft glow: the brand's 'flow line'."""
    layer = Image.new("RGBA", size, (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    d.line(pts, fill=ORANGE + (255,), width=width, joint="curve")
    blur = layer.filter(ImageFilter.GaussianBlur(glow))
    core = Image.new("RGBA", size, (0, 0, 0, 0))
    ImageDraw.Draw(core).line(pts, fill=(255, 220, 170, 255), width=max(2, width // 3), joint="curve")
    out = Image.alpha_composite(blur, layer)
    return Image.alpha_composite(out, core)


def curve(p0, p1, p2, n=40):
    pts = []
    for i in range(n + 1):
        t = i / n
        x = (1 - t) ** 2 * p0[0] + 2 * (1 - t) * t * p1[0] + t * t * p2[0]
        y = (1 - t) ** 2 * p0[1] + 2 * (1 - t) * t * p1[1] + t * t * p2[1]
        pts.append((x, y))
    return pts


def text_center(d, xy, s, f, fill, shadow=True):
    if shadow:
        d.text((xy[0] + 3, xy[1] + 4), s, font=f, fill=(0, 0, 0, 150), anchor="mm")
    d.text(xy, s, font=f, fill=fill, anchor="mm")


def vignette(im, strength=0.55):
    """Darken the corners a little, like a camera lens."""
    w, h = im.size
    small = Image.new("L", (64, 64))
    for y in range(64):
        for x in range(64):
            dx, dy = (x - 31.5) / 31.5, (y - 31.5) / 31.5
            small.putpixel((x, y), int(255 * strength * min(1.0, max(0.0, (dx * dx + dy * dy) ** 0.5 - 0.55) / 0.75)))
    mask = small.resize((w, h), Image.BICUBIC)
    return Image.composite(Image.new(im.mode, (w, h), (4, 6, 12) + ((255,) if im.mode == "RGBA" else ())), im, mask)


def icon_picture(src, box, line):
    im = src.crop(box).resize((1024, 1024), Image.LANCZOS)
    im = shade(im, top=0.0, bottom=0.55, start=0.72)
    im = vignette(im).convert("RGBA")
    return Image.alpha_composite(im, flow_line(im.size, curve(*line), 16, 12)).convert("RGB")


def make_icon():
    # No word on the icon: the red Vortex on a wet night highway (blurred city,
    # street lamps and tail lights ahead), and the flow line sweeping under it.
    src = Image.open(os.path.join(SRC, "icon_night_1.png")).convert("RGB")
    # a little closer than the render, so the car still reads on the home screen
    icon = icon_picture(src, (80, 130, 960, 1010), ((-40, 900), (520, 700), (1080, 610)))
    icon.save(os.path.join(BRAND, "icon_1024.png"))
    icon.resize((192, 192), Image.LANCZOS).save(os.path.join(BRAND, "icon.png"))
    icon.resize((512, 512), Image.LANCZOS).save(os.path.join(OUT, "icon-512.png"))
    # Android adaptive icon: the launcher masks it (circle, squircle...) and
    # only about the middle 66% is always seen. With no word on the icon the
    # whole render fills the layer: the car sits in that middle part, the
    # city and road run out to the edges. The front layer stays empty.
    full = icon_picture(src, (0, 0, 1024, 1024), ((-40, 860), (520, 690), (1080, 610)))
    # 12% smaller so the round mask clears the lamps and wheels; a blurred copy
    # fills the outer edge, which the launcher only shows when it animates
    layer = full.filter(ImageFilter.GaussianBlur(30))
    layer.paste(full.resize((900, 900), Image.LANCZOS), (62, 62))
    layer.resize((432, 432), Image.LANCZOS).save(os.path.join(BRAND, "adaptive_background.png"))
    Image.new("RGBA", (432, 432), (0, 0, 0, 0)).save(os.path.join(BRAND, "adaptive_foreground.png"))
    return icon


def make_feature():
    src = Image.open(os.path.join(SRC, "brand_wide.png")).convert("RGB")
    im = src.resize((1024, 500), Image.LANCZOS)
    im = shade(im, top=0.2, bottom=0.7, start=0.7).convert("RGBA")
    # darker on the left, under the words
    g = Image.new("L", (1024, 1))
    for x in range(1024):
        g.putpixel((x, 0), int(200 * max(0.0, 1.0 - x / 560.0) ** 1.2))
    im = Image.composite(Image.new("RGBA", im.size, (4, 6, 12, 255)), im, g.resize(im.size))
    im = Image.alpha_composite(im, flow_line(im.size, curve((-20, 470), (380, 380), (1040, 430)), 6, 5))
    d = ImageDraw.Draw(im)
    d.text((52, 140), "FLOWLINE", font=font(92), fill=(255, 255, 255, 255), anchor="lm")
    d.text((56, 205), "PASS CLOSE. SCORE DOUBLE.", font=font(29), fill=ORANGE + (255,), anchor="lm")
    im.convert("RGB").save(os.path.join(OUT, "feature-graphic.png"))


def make_splash():
    """The opening screen: the night render filling a wide phone (2400 x 1080,
    shown 'cover', so a 16:9 screen loses ~240 px each side: the words stay
    inside that), the title and tagline on the left, the flow line under the
    car. The bottom strip stays calm for the loading bar drawn by the game."""
    W, H = 2400, 1080
    src = Image.open(os.path.join(SRC, "brand_wide.png")).convert("RGB")
    k = max(W / src.width, H / src.height)
    big = src.resize((round(src.width * k), round(src.height * k)), Image.LANCZOS)
    x0 = (big.width - W) // 2
    y0 = int((big.height - H) * 0.55)
    im = big.crop((x0, y0, x0 + W, y0 + H))
    im = shade(im, top=0.3, bottom=0.8, start=0.68).convert("RGBA")
    g = Image.new("L", (W, 1))
    for x in range(W):
        g.putpixel((x, 0), int(150 * max(0.0, 1.0 - x / 1100.0) ** 1.5))
    im = Image.composite(Image.new("RGBA", im.size, (4, 6, 12, 255)), im, g.resize(im.size))
    im = Image.alpha_composite(im, flow_line(im.size, curve((-40, 1010), (900, 820), (2440, 900)), 12, 11))
    d = ImageDraw.Draw(im)
    tx = 330
    d.text((tx + 5, 200 + 7), "FLOWLINE", font=font(210), fill=(0, 0, 0, 140), anchor="lm")
    d.text((tx, 200), "FLOWLINE", font=font(210), fill=(255, 255, 255, 255), anchor="lm")
    d.text((tx + 8, 330), "PASS CLOSE. SCORE DOUBLE.", font=font(60), fill=ORANGE + (255,), anchor="lm")
    im.convert("RGB").save(os.path.join(BRAND, "splash.png"))


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    make_icon()
    make_feature()
    make_splash()
    print("ok")
