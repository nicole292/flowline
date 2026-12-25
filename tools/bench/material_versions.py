"""Prepares a temporary copy of the game for material_probe.gd (used by material_check.sh):
writes every version of the road and building shader to COPY/variants. The candidates are
the patches in tools/bench/proposals; "ceil" (lit, none of the shader's own work) and
"ctl" (12 more sums per pixel) are controls and never meant for the game.
With --pack TEXTURES it only writes the packed road texture: colour, with the roughness
in the alpha channel, and its import settings.

    python tools/bench/material_versions.py COPY
    python tools/bench/material_versions.py --pack assets/env/textures   (for road_rough_packed.patch)
"""
import os, re, shutil, subprocess, sys

HERE = os.path.dirname(os.path.abspath(__file__))
VERSIONS = {
    "building": {"night": ["building_night"], "full": ["building_full"]},
    "road": {"lines": ["road_lines"], "packed": ["road_rough_packed"], "both": ["road_lines", "road_rough_packed"]},
}
CEIL = {
    "road": "\tALBEDO = vec3(0.1);\n\tROUGHNESS = 0.8;\n\tSPECULAR = 0.35;\n}\n",
    "building": "\tALBEDO = vec3(0.3) + 0.0001 * (lpos + lnrm + size + cam_l + wup + cust.rgb);\n\tROUGHNESS = 0.8;\n"
                "\tSPECULAR = 0.35;\n\tNORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);\n}\n",
}
CTL = ("\tfloat ctl = 0.0;\n\tfor (int i = 0; i < 12; i++) {\n"
       "\t\tctl += fract(sin(dot(%s, vec2(127.1, 311.7)) + float(i)) * 43758.5453);\n\t}\n\tALBEDO += ctl * 0.0000001;\n}\n")


def pack(folder):
    from PIL import Image
    src = os.path.join(folder, "asphalt_%s.jpg")
    out = os.path.join(folder, "asphalt_albedo_rough.png")
    colour, rough = Image.open(src % "albedo").convert("RGB"), Image.open(src % "rough").convert("L")
    Image.merge("RGBA", (*colour.split(), rough)).save(out, optimize=True)
    params = open((src % "albedo") + ".import", encoding="utf8").read().split("[params]")[1]
    params = params.replace("process/fix_alpha_border=true", "process/fix_alpha_border=false")   # keep every colour as it is
    with open(out + ".import", "w", encoding="utf8", newline="\n") as f:
        f.write('[remap]\n\nimporter="texture"\ntype="CompressedTexture2D"\n\n[params]' + params)


def versions(copy):
    out = os.path.join(copy, "variants")
    os.makedirs(out, exist_ok=True)
    for name, list_ in VERSIONS.items():
        shader = "shaders/%s.gdshader" % name
        base = open(os.path.join(copy, shader), encoding="utf8").read()
        write = lambda v, s: open(os.path.join(out, "%s_%s.gdshader" % (name, v)), "w", encoding="utf8", newline="\n").write(s)
        write("base", base)
        head, body = base.split("void fragment() {\n")
        write("ceil", head + "void fragment() {\n" + CEIL[name])
        write("ctl", base[:base.rstrip().rindex("}")] + CTL % ("wpos.xz" if name == "road" else "lpos.xy"))
        for v, patches in list_.items():
            tmp = os.path.join(copy, "variants_tmp")
            shutil.rmtree(tmp, ignore_errors=True)
            os.makedirs(os.path.join(tmp, "shaders"))
            write_to = os.path.join(tmp, shader)
            open(write_to, "w", encoding="utf8", newline="\n").write(base)
            for p in patches:
                subprocess.run(["git", "init", "-q", tmp], check=True)
                subprocess.run(["git", "-C", tmp, "apply", "--include=shaders/*", os.path.join(HERE, "proposals", p + ".patch")], check=True)
            write(v, open(write_to, encoding="utf8").read())
            shutil.rmtree(tmp, onerror=lambda f, path, e: (os.chmod(path, 0o700), f(path)))


if __name__ == "__main__":
    if sys.argv[1] == "--pack":
        pack(sys.argv[2])
    else:
        versions(sys.argv[1])
