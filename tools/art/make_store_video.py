"""Store preview video: gameplay clips (recorded by the game itself with
Godot's movie writer, --write-movie, 30 fps with sound) cut together and
ended on a logo card. One video per size.

  python tools/art/make_store_video.py CLIPS_DIR OUT.mp4 WIDTH HEIGHT

Needs: pip install imageio-ffmpeg (bundles ffmpeg). Apple: 15-30 s,
H.264 + AAC stereo, 30 fps. Google Play: a YouTube link.
"""
import os
import subprocess
import sys

import imageio_ffmpeg
from PIL import Image, ImageDraw, ImageFont

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
BOLD = os.path.join(ROOT, "assets", "fonts", "BarlowSemiCondensed-Bold.ttf")
WIDE = os.path.join(ROOT, "docs", "store", "src", "brand_wide.png")
ORANGE = (255, 128, 32)

# (clip, start s, length s): the order tells the story
CUTS = [("flow", 5.0, 6.5), ("night", 3.5, 5.0), ("cockpit", 3.5, 5.0), ("tunnel", 2.0, 5.5), ("bike", 2.0, 4.0)]
CARD = 3.0


def end_card(w, h, path):
    src = Image.open(WIDE).convert("RGB")
    k = max(w / src.width, h / src.height)
    im = src.resize((round(src.width * k), round(src.height * k)), Image.LANCZOS)
    x0 = (im.width - w) // 2
    im = im.crop((x0 + int(w * 0.08), (im.height - h) // 2, x0 + int(w * 0.08) + w, (im.height - h) // 2 + h))
    im = Image.blend(im, Image.new("RGB", (w, h), (4, 6, 12)), 0.45)
    d = ImageDraw.Draw(im)
    s = min(w, h * 1.9)
    d.text((w / 2, h * 0.42), "FLOWLINE", font=ImageFont.truetype(BOLD, int(s * 0.12)), fill=(255, 255, 255), anchor="mm")
    d.text((w / 2, h * 0.58), "PASS CLOSE. SCORE DOUBLE.", font=ImageFont.truetype(BOLD, int(s * 0.04)), fill=ORANGE, anchor="mm")
    im.save(path)


def main(clips, out, w, h):
    ff = imageio_ffmpeg.get_ffmpeg_exe()
    card = os.path.splitext(out)[0] + "_card.png"
    end_card(w, h, card)
    args = [ff, "-y", "-loglevel", "error"]
    for name, start, length in CUTS:
        args += ["-ss", str(start), "-t", str(length), "-i", os.path.join(clips, name + ".avi")]
    args += ["-loop", "1", "-t", str(CARD), "-framerate", "30", "-i", card]
    args += ["-f", "lavfi", "-t", str(CARD), "-i", "anullsrc=r=48000:cl=stereo"]
    f = []
    n = len(CUTS)
    for i, (_, _, length) in enumerate(CUTS):
        fi = "fade=t=in:st=0:d=0.25," if i == 0 else ""
        f.append("[%d:v]%sscale=%d:%d:out_range=tv:out_color_matrix=bt709,setsar=1,fps=30,format=yuv420p[v%d]" % (i, fi, w, h, i))
        f.append("[%d:a]aresample=48000,afade=t=in:st=0:d=0.12,afade=t=out:st=%.2f:d=0.12[a%d]" % (i, length - 0.12, i))
    f.append("[%d:v]scale=%d:%d:out_range=tv:out_color_matrix=bt709,setsar=1,fps=30,format=yuv420p,fade=t=in:st=0:d=0.4[v%d]" % (n, w, h, n))
    f.append("[%d:a]anull[a%d]" % (n + 1, n))
    f.append("".join("[v%d][a%d]" % (i, i) for i in range(n + 1)) + "concat=n=%d:v=1:a=1[v][a]" % (n + 1))
    args += ["-filter_complex", ";".join(f), "-map", "[v]", "-map", "[a]",
             "-c:v", "libx264", "-profile:v", "high", "-level", "4.2", "-preset", "slow", "-crf", "19",
             "-maxrate", "12M", "-bufsize", "24M", "-pix_fmt", "yuv420p", "-color_range", "tv",
             "-colorspace", "bt709", "-color_primaries", "bt709", "-color_trc", "bt709",
             "-r", "30", "-c:a", "aac", "-b:a", "256k", "-ar", "48000", "-ac", "2", "-movflags", "+faststart", out]
    subprocess.run(args, check=True)
    os.remove(card)
    print("ok", out)


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2], int(sys.argv[3]), int(sys.argv[4]))
