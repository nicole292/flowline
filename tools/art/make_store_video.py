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

# (clip, start s, length s): the order tells the story. Recorded with the
# camera's --smooth-cam (no shake or kicks); each clip crossfades into the next.
CUTS = [("flow", 5.0, 7.0), ("night", 3.5, 5.5), ("cockpit", 3.5, 5.5), ("tunnel", 2.0, 5.5), ("bike", 2.0, 4.5)]
CARD = 3.0
XF = 0.5   # crossfade between clips (s)


def end_card(w, h, path):
    src = Image.open(WIDE).convert("RGB")
    k = max(w / src.width, h / src.height)
    im = src.resize((round(src.width * k), round(src.height * k)), Image.LANCZOS)
    x0 = (im.width - w) // 2
    im = im.crop((x0 + int(w * 0.08), (im.height - h) // 2, x0 + int(w * 0.08) + w, (im.height - h) // 2 + h))
    im = Image.blend(im, Image.new("RGB", (w, h), (4, 6, 12)), 0.25)
    d = ImageDraw.Draw(im)
    s = min(w, h * 1.9)
    # the words in the dark sky above the car, never across it
    d.text((w / 2, h * 0.17), "FLOWLINE", font=ImageFont.truetype(BOLD, int(s * 0.11)), fill=(255, 255, 255), anchor="mm")
    d.text((w / 2, h * 0.17 + s * 0.085), "PASS CLOSE. SCORE DOUBLE.", font=ImageFont.truetype(BOLD, int(s * 0.036)), fill=ORANGE, anchor="mm")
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
        f.append("[%d:v]%sscale=%d:%d:out_range=tv:out_color_matrix=bt709,setsar=1,fps=30,format=yuv420p,settb=AVTB[v%d]"
                 % (i, fi, w, h, i))
        f.append("[%d:a]aresample=48000[a%d]" % (i, i))
    f.append("[%d:v]scale=%d:%d:out_range=tv:out_color_matrix=bt709,setsar=1,fps=30,format=yuv420p,settb=AVTB[v%d]"
             % (n, w, h, n))
    f.append("[%d:a]anull[a%d]" % (n + 1, n))
    # Each clip melts into the next (no hard cuts: a smooth drive, playtest
    # "the video glitches too much").
    lengths = [c[2] for c in CUTS] + [CARD]
    vin, ain, t = "v0", "a0", lengths[0]
    for i in range(1, n + 1):
        f.append("[%s][v%d]xfade=transition=fade:duration=%.2f:offset=%.3f[xv%d]" % (vin, i, XF, t - XF, i))
        f.append("[%s][a%d]acrossfade=d=%.2f[xa%d]" % (ain, i, XF, i))
        vin, ain, t = "xv%d" % i, "xa%d" % i, t - XF + lengths[i]
    f.append("[%s]null[v]" % vin)
    f.append("[%s]anull[a]" % ain)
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
