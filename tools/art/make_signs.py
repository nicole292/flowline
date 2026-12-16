"""Draws the city's billboard ads and neon signs (original, made-up brands).

  python tools/art/make_signs.py
writes assets/env/signs/billboards.png (2 x 2 ads, 512 x 256 each) and
assets/env/signs/neon.png (4 x 2 signs, 256 x 128 each; black = off, the
game uses the brightness as the glow and cuts out the black).
"""
import os
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = os.path.join(os.path.dirname(__file__), "..", "..")
FONT = os.path.join(ROOT, "assets", "fonts", "BarlowSemiCondensed-Bold.ttf")
MED = os.path.join(ROOT, "assets", "fonts", "BarlowSemiCondensed-Medium.ttf")
OUT = os.path.join(ROOT, "assets", "env", "signs")


def font(size, f=FONT):
    return ImageFont.truetype(f, size)


def gradient(w, h, top, bottom):
    im = Image.new("RGB", (w, h))
    d = ImageDraw.Draw(im)
    for y in range(h):
        t = y / (h - 1)
        d.line([(0, y), (w, y)], fill=tuple(int(a + (b - a) * t) for a, b in zip(top, bottom)))
    return im


def centered(d, xy, text, f, fill):
    l, t, r, b = d.textbbox((0, 0), text, font=f)
    d.text((xy[0] - (r - l) / 2 - l, xy[1] - (b - t) / 2 - t), text, font=f, fill=fill)


def ad_energy():
    im = gradient(512, 256, (12, 18, 40), (40, 10, 70))
    d = ImageDraw.Draw(im)
    for i in range(0, 512, 18):   # speed stripes
        d.line([(i, 256), (i + 160, 0)], fill=(70, 30, 120), width=3)
    d.rounded_rectangle([360, 40, 440, 220], 18, fill=(0, 220, 255))   # the can
    d.rounded_rectangle([368, 48, 432, 212], 14, fill=(10, 30, 60))
    centered(d, (400, 130), "V", font(90), (0, 230, 255))
    d.text((30, 40), "VOLT", font=font(110), fill=(255, 255, 255))
    d.text((34, 160), "ENERGY  ·  ZERO SUGAR", font=font(30, MED), fill=(0, 220, 255))
    return im


def ad_tyres():
    im = gradient(512, 256, (240, 200, 30), (250, 150, 20))
    d = ImageDraw.Draw(im)
    for r, c in ((110, (25, 25, 28)), (70, (60, 60, 66)), (30, (190, 190, 200))):
        d.ellipse([440 - r, 128 - r, 440 + r, 128 + r], fill=c)
    for k in range(12):   # tread blocks
        import math
        a = k * math.pi / 6
        x, y = 440 + 100 * math.cos(a), 128 + 100 * math.sin(a)
        d.rectangle([x - 6, y - 6, x + 6, y + 6], fill=(45, 45, 50))
    d.text((28, 34), "GRIPLINE", font=font(70), fill=(20, 20, 24))
    d.text((32, 130), "TYRES THAT HOLD", font=font(36, MED), fill=(20, 20, 24))
    d.text((32, 180), "THE LINE", font=font(36, MED), fill=(20, 20, 24))
    return im


def ad_radio():
    im = gradient(512, 256, (230, 30, 80), (120, 10, 60))
    d = ImageDraw.Draw(im)
    for k in range(5):   # sound waves
        d.arc([330 - k * 30, 60 - k * 30, 470 + k * 30, 200 + k * 30], -40, 40, fill=(255, 255, 255), width=6)
    d.text((28, 22), "PULSE", font=font(96), fill=(255, 255, 255))
    d.text((30, 128), "98.4 FM", font=font(64), fill=(255, 220, 90))
    d.text((32, 205), "NON-STOP DRIVE MUSIC", font=font(26, MED), fill=(255, 255, 255))
    return im


def ad_city():
    im = gradient(512, 256, (20, 120, 200), (10, 40, 110))
    d = ImageDraw.Draw(im)
    for k, h in enumerate((90, 140, 70, 170, 120, 100, 150)):   # skyline
        x = 250 + k * 36
        d.rectangle([x, 256 - h, x + 30, 256], fill=(8, 25, 60))
        for wy in range(256 - h + 8, 250, 14):
            d.rectangle([x + 6, wy, x + 12, wy + 6], fill=(255, 210, 120))
            d.rectangle([x + 18, wy, x + 24, wy + 6], fill=(255, 210, 120))
    d.text((26, 30), "NORTHGATE", font=font(64), fill=(255, 255, 255))
    d.text((28, 100), "CITY CENTRE", font=font(44, MED), fill=(170, 230, 255))
    d.text((28, 170), "NEXT 3 EXITS", font=font(34), fill=(255, 210, 90))
    return im


def neon(text, color, sub=None, vertical=False):
    w, h = 256, 128
    im = Image.new("RGB", (w, h), (0, 0, 0))
    d = ImageDraw.Draw(im)
    tube = Image.new("RGB", (w, h), (0, 0, 0))
    td = ImageDraw.Draw(tube)
    if vertical:   # letters stacked, read top to bottom (sign turned 90 deg in the game)
        f = font(30)
        x = 16
        for ch in text:
            centered(td, (x + 6, 64), ch, f, color)
            x += 236 / len(text)
    else:
        f = font(64 if sub is None else 56)
        centered(td, (128, 50 if sub else 64), text, f, color)
        if sub:
            centered(td, (128, 104), sub, font(26, MED), color)
    td.rounded_rectangle([4, 4, w - 5, h - 5], 14, outline=color, width=3)
    glow = tube.filter(ImageFilter.GaussianBlur(7))
    core = tube.point(lambda v: min(255, int(v * 0.6 + 100 * (v > 40))))
    im = Image.blend(glow, core, 0.55)
    return Image.eval(im, lambda v: min(255, int(v * 1.6)))


def main():
    os.makedirs(OUT, exist_ok=True)
    atlas = Image.new("RGB", (1024, 512))
    for i, ad in enumerate((ad_energy(), ad_tyres(), ad_radio(), ad_city())):
        atlas.paste(ad, ((i % 2) * 512, (i // 2) * 256))
    atlas.save(os.path.join(OUT, "billboards.png"))
    signs = [neon("HOTEL", (255, 40, 120), "NOVA"), neon("OPEN", (40, 255, 120)),
             neon("NOODLE", (255, 160, 20), "BAR"), neon("ARCADE", (60, 200, 255)),
             neon("CLUB 9", (190, 70, 255)), neon("PIZZA", (255, 60, 40), "24 H"),
             neon("GARAGE", (255, 220, 40), "TUNING"), neon("SKY", (60, 255, 230), "LOUNGE")]
    sa = Image.new("RGB", (1024, 256))
    for i, s in enumerate(signs):
        sa.paste(s, ((i % 4) * 256, (i // 4) * 128))
    sa.save(os.path.join(OUT, "neon.png"))


if __name__ == "__main__":
    main()
