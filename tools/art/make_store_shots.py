"""Store screenshots: a game frame under a caption band, at every size the
stores ask for. Frames come from the game's own harness (real gameplay).

  python tools/art/make_store_shots.py RAW_GOOGLE RAW_APPLE RAW_IPAD

Each RAW dir holds <scene>_<t>.png frames rendered at:
  google 1920x930, apple 2540x974, ipad 2000x1282 (see docs/store/v65/README.md)
Writes docs/store/v65/{google,apple}/...
"""
import glob
import os
import sys

from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
OUT = os.path.join(ROOT, "docs", "store", "v65")
BOLD = os.path.join(ROOT, "assets", "fonts", "BarlowSemiCondensed-Bold.ttf")
MED = os.path.join(ROOT, "assets", "fonts", "BarlowSemiCondensed-Medium.ttf")
ORANGE = (255, 128, 32)

# order on the store page: the strongest (and most our own) first
SCENES = [
    ("flow", "PASS CLOSE. SCORE DOUBLE.", "Near misses fill your Flow. Fill it and every point counts x2"),
    ("night", "DRIVE INTO THE NIGHT", "City lights, real headlights and wet roads"),
    ("cockpit", "SIT BEHIND THE WHEEL", "A full-width digital display and a working rear-view mirror"),
    ("tunnel", "TUNNELS, BENDS AND CITIES", "A highway that keeps changing"),
    ("bike", "SIX CARS AND A MOTORBIKE", "Each one drives its own way"),
    ("garage", "BUILD YOUR GARAGE", "Upgrades, paint, rims and your own number plate"),
]

# name: (final size, band height, raw dir index)
SIZES = {
    "google/phone": ((1920, 1080), 150, 0),
    "apple/iphone-69": ((2868, 1320), 220, 1),
    "apple/iphone-65": ((2778, 1284), 214, 1),
    "apple/iphone-63": ((2622, 1206), 201, 1),   # iPhone 6.1" / 6.3" box
    "apple/ipad-13": ((2752, 2064), 300, 2),
}


def band(w, h):
    b = Image.new("RGB", (w, h))
    d = ImageDraw.Draw(b)
    for y in range(h):
        t = y / max(1, h - 1)
        d.line([(0, y), (w, y)], fill=(int(8 + 8 * t), int(12 + 10 * t), int(24 + 16 * t)))
    return b


def compose(frame, size, bh, title, sub):
    w, h = size
    out = Image.new("RGB", size)
    gh = h - bh
    # the frame fills the lower part (cover, centred)
    fr = frame.convert("RGB")
    k = max(w / fr.width, gh / fr.height)
    fr = fr.resize((round(fr.width * k), round(fr.height * k)), Image.LANCZOS)
    x0 = (fr.width - w) // 2
    y0 = (fr.height - gh) // 2
    out.paste(fr.crop((x0, y0, x0 + w, y0 + gh)), (0, bh))
    out.paste(band(w, bh), (0, 0))
    # the orange flow line along the band's edge, with a soft glow
    glow = Image.new("RGBA", size, (0, 0, 0, 0))
    lw = max(3, bh // 45)
    ImageDraw.Draw(glow).line([(0, bh), (w, bh)], fill=ORANGE + (255,), width=lw)
    glow = Image.alpha_composite(glow.filter(ImageFilter.GaussianBlur(lw * 2)), glow)
    out = Image.alpha_composite(out.convert("RGBA"), glow).convert("RGB")
    d = ImageDraw.Draw(out)
    tf = ImageFont.truetype(BOLD, int(bh * 0.42))
    sf = ImageFont.truetype(MED, int(bh * 0.2))
    d.text((w / 2, bh * 0.4), title, font=tf, fill=(255, 255, 255), anchor="mm")
    d.text((w / 2, bh * 0.78), sub, font=sf, fill=(205, 212, 226), anchor="mm")
    return out


def main(raw_dirs):
    for name, (size, bh, ri) in SIZES.items():
        os.makedirs(os.path.dirname(os.path.join(OUT, name)), exist_ok=True)
        for i, (scene, title, sub) in enumerate(SCENES, 1):
            files = sorted(glob.glob(os.path.join(raw_dirs[ri], scene + "_*.png")))
            if not files:
                print("missing", scene, "in", raw_dirs[ri])
                continue
            compose(Image.open(files[0]), size, bh, title, sub).save(os.path.join(OUT, "%s-%d.png" % (name, i)))
    print("ok")


if __name__ == "__main__":
    main(sys.argv[1:4])
