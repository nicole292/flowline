"""Original car bodies, built from smooth parametric curves (no source model).

Each car is described by a handful of numbers (CARS below): length, width, the
side profile (bottom, bonnet/belt line, roof), where the windscreen and rear window
start and end, how far the cabin leans in, lamp shapes. From them the script lofts:

  - the lower body: one cross-section per station along the car (a rounded box
    whose width follows the plan view and whose height follows the side profile),
    cosine-spaced so the nose and tail are finely rounded; wheel arches cut out;
  - the cabin ("greenhouse"): its own loft on top, with a fixed grid so the glass,
    pillars and roof rails fall exactly on grid lines (clean window edges);
  - lamps, grille, plate: outlines projected onto the finished surface.

Wheels (rim, tyre, disc, calliper), mirrors and the cabin interior are taken from
the Khronos "Car Concept" (CC BY 4.0, credited in the game), straightened, refitted
and recoloured with the game's materials, like tools/blender/import_concept.py.

Output: assets/vehicles/<id>.glb with the parts car_visual.gd expects (Body with
Details and Exhaust0/1, Mirrors, Glass, Interior, Wheel_FL/FR/RL/RR). Front is +Y.

Run:  blender -b -P tools/blender/build_body.py -- --only meridian [--concept PATH] [--out DIR]
"""
import bpy, bmesh, sys, math
import numpy as np
from mathutils import Vector, Matrix
from mathutils.bvhtree import BVHTree

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
def arg(name, default=None):
    return ARGS[ARGS.index(name) + 1] if name in ARGS else default

CONCEPT = arg("--concept", "C:/dev/flowline_sources/CarConcept.glb")
OUT_DIR = arg("--out", "assets/vehicles")

# Profiles are keypoint lists over t = 2y/L (-1 tail .. +1 nose).
CARS = {
    # sporty four-door saloon
    # meridian and kestrel left the garage (2026-12): they now drive only in traffic
    "meridian": dict(
        light=True,   # traffic only now: the lighter build
        L=4.80, W=1.90, wheel_r=0.345, wheelbase=2.86, axle_y=0.06, track_in=0.13,
        bottom=0.16, nose_lift=0.14, tail_lift=0.10,
        top=[(-1.0, 0.86), (-0.75, 0.96), (-0.5, 0.97), (0.0, 0.95), (0.4, 0.90), (0.75, 0.83), (1.0, 0.70)],
        plan_front=(0.62, 2.6), plan_rear=(0.70, 3.2),
        r_bottom=0.10, r_top=0.15, crown=0.035, bulge=0.035, tumble_low=0.05,
        cabin=dict(ws=(0.34, 0.04), rear=(-0.32, -0.62), roof=1.40, shoulder=0.075,
                   tumble=0.20, crown=0.05, r_corner=0.07, b_pillar=0.42, side_to="rear_top",
                   seats_rear=False),
        head=dict(x=(0.42, 0.90), z=(-0.20, -0.08), slant=0.05, round=0.35),
        tail=dict(x=(0.50, 0.95), z=(-0.16, -0.06), slant=0.0, round=0.25, bar=True),
        grille=dict(x=0.50, z=(0.10, 0.30), round=0.5),
        pipes=[-0.52, 0.52],
    ),
    # hot hatch: short, tall, steep tailgate, roof spoiler
    "kestrel": dict(
        light=True,   # traffic only now: the lighter build
        L=4.12, W=1.82, wheel_r=0.33, wheelbase=2.62, axle_y=0.02, track_in=0.12,
        bottom=0.15, nose_lift=0.12, tail_lift=0.10,
        top=[(-1.0, 0.98), (-0.8, 1.00), (-0.4, 0.98), (0.0, 0.96), (0.4, 0.92), (0.75, 0.84), (1.0, 0.72)],
        plan_front=(0.68, 2.6), plan_rear=(0.86, 4.5),
        r_bottom=0.10, r_top=0.11, crown=0.03, bulge=0.03, tumble_low=0.04,
        cabin=dict(ws=(0.44, 0.14), rear=(-0.60, -0.88), roof=1.45, shoulder=0.07,
                   tumble=0.17, crown=0.04, r_corner=0.06, b_pillar=0.55, side_to="all"),
        head=dict(x=(0.45, 0.92), z=(-0.17, -0.06), slant=0.06, round=0.3),
        tail=dict(x=(0.55, 0.97), z=(-0.10, 0.03), slant=0.03, round=0.3),
        grille=dict(x=0.58, z=(0.08, 0.32), round=0.45),
        wing=dict(roof=True, span=0.78, chord=0.2),
        pipes=[0.55],
    ),
    # (ronin and halcyon were retired from the garage: see CarCatalog.RETIRED)
    # mid-engine sports car: low nose, cab-forward, short tail
    "solstice": dict(
        L=4.56, W=2.00, wheel_r=0.345, wheelbase=2.66, axle_y=0.00, track_in=0.12,
        bottom=0.12, nose_lift=0.08, tail_lift=0.10,
        top=[(-1.0, 0.88), (-0.7, 0.96), (-0.3, 0.92), (0.0, 0.86), (0.4, 0.78), (0.75, 0.70), (1.0, 0.58)],
        plan_front=(0.55, 3.4), plan_rear=(0.70, 3.6),
        r_bottom=0.09, r_top=0.15, crown=0.03, bulge=0.06, tumble_low=0.06,
        cabin=dict(ws=(0.34, -0.04), rear=(-0.24, -0.64), roof=1.18, shoulder=0.13,
                   tumble=0.24, crown=0.05, r_corner=0.08, b_pillar=None, side_to="quarter"),
        head=dict(x=(0.50, 0.92), z=(-0.09, -0.03), slant=0.12, round=0.3),
        tail=dict(x=(0.40, 0.96), z=(-0.13, -0.04), slant=0.0, round=0.3, bar=True),
        grille=dict(x=0.62, z=(0.04, 0.22), round=0.3),
        rear_vent=dict(x=0.64, z=(-0.30, -0.18), round=0.4),
        diffuser=True, skirt=(3, "Gloss"),
        wing=dict(back=0.07, h=0.025, span=0.90, chord=0.20),   # ducktail lip on the deck
        pipes=[-0.5, 0.5],
    ),
    # wedge supercar: knife nose, high rear deck, wing
    "vortex": dict(
        L=4.72, W=2.04, wheel_r=0.35, wheelbase=2.70, axle_y=-0.04, track_in=0.12,
        bottom=0.11, nose_lift=0.06, tail_lift=0.12,
        top=[(-1.0, 0.94), (-0.7, 1.00), (-0.3, 0.95), (0.0, 0.86), (0.4, 0.74), (0.75, 0.64), (1.0, 0.52)],
        plan_front=(0.50, 3.2), plan_rear=(0.75, 4.5),
        r_bottom=0.08, r_top=0.10, crown=0.025, bulge=0.05, tumble_low=0.06,
        cabin=dict(ws=(0.40, 0.04), rear=(-0.18, -0.50), roof=1.14, shoulder=0.14,
                   tumble=0.26, crown=0.04, r_corner=0.06, b_pillar=None, side_to="quarter"),
        head=dict(x=(0.55, 0.92), z=(-0.07, -0.02), slant=0.15, round=0.1),
        tail=dict(x=(0.35, 0.96), z=(-0.13, -0.05), slant=0.0, round=0.1, bar=True),
        grille=dict(x=0.70, z=(0.03, 0.18), round=0.2),
        rear_vent=dict(x=0.70, z=(-0.31, -0.18), round=0.15),
        diffuser=True, skirt=(3, "Gloss"),
        wing=dict(back=0.12, h=0.20, span=0.95, chord=0.30),
        pipes=[-0.1, 0.1],
    ),
    # front-engine supercar: very long bonnet, set-back cabin
    "zenith": dict(
        L=4.90, W=2.02, wheel_r=0.355, wheelbase=2.90, axle_y=0.10, track_in=0.12,
        bottom=0.12, nose_lift=0.08, tail_lift=0.10,
        top=[(-1.0, 0.86), (-0.75, 0.95), (-0.4, 0.92), (0.0, 0.86), (0.4, 0.80), (0.75, 0.73), (1.0, 0.60)],
        plan_front=(0.60, 3.4), plan_rear=(0.74, 3.4),
        r_bottom=0.09, r_top=0.15, crown=0.04, bulge=0.06, tumble_low=0.06,
        cabin=dict(ws=(0.12, -0.20), rear=(-0.42, -0.74), roof=1.22, shoulder=0.13,
                   tumble=0.24, crown=0.05, r_corner=0.08, b_pillar=None, side_to="quarter"),
        head=dict(x=(0.52, 0.93), z=(-0.10, -0.04), slant=0.14, round=0.35),
        tail=dict(x=(0.30, 0.96), z=(-0.12, -0.05), slant=0.03, round=0.35, bar=True),
        grille=dict(x=0.55, z=(0.04, 0.24), round=0.5),
        rear_vent=dict(x=0.56, z=(-0.29, -0.19), round=0.5),
        diffuser=True, skirt=(3, "Gloss"),
        wing=dict(back=0.09, h=0.08, span=0.92, chord=0.26),    # low wing on short stands
        pipes=[-0.55, -0.45, 0.45, 0.55],
    ),
    # ---- the top of the ladder: "another level"
    # track hypercar: racing-prototype stance, glass canopy, shark fin, big wing, carbon skirts
    "kairos": dict(
        L=4.80, W=2.06, wheel_r=0.36, wheelbase=2.75, axle_y=-0.02, track_in=0.12,
        bottom=0.10, nose_lift=0.04, tail_lift=0.10,
        top=[(-1.0, 0.90), (-0.7, 0.98), (-0.3, 0.94), (0.0, 0.87), (0.4, 0.79), (0.75, 0.69), (1.0, 0.52)],
        plan_front=(0.48, 2.75), plan_rear=(0.78, 5.0),
        r_bottom=0.07, r_top=0.09, crown=0.02, bulge=0.07, tumble_low=0.06,
        cabin=dict(ws=(0.36, 0.02), rear=(-0.18, -0.46), roof=1.11, shoulder=0.20,
                   tumble=0.30, crown=0.04, r_corner=0.06, b_pillar=None, side_to="quarter"),
        head=dict(x=(0.58, 0.93), z=(-0.06, -0.02), slant=0.18, round=0.1, bar=True),
        tail=dict(x=(0.30, 0.97), z=(-0.10, -0.05), slant=0.0, round=0.1, bar=True),
        grille=dict(x=0.50, z=(0.04, 0.11), round=0.6),
        wing=dict(back=0.10, h=0.30, span=0.98, chord=0.36),
        fin=True, diffuser=True, skirt=(4, "Gloss"),
        intake=dict(y=(-0.40, -0.15), z=(0.50, 0.76), slant=0.25),
        pipes=[-0.12, 0.12],
    ),
    # stealth EV wedge: one light bar for a face, blunt cut-off tail, canopy, no pipes
    "nyx": dict(
        L=4.70, W=2.08, wheel_r=0.36, wheelbase=2.80, axle_y=0.0, track_in=0.12,
        bottom=0.10, nose_lift=0.03, tail_lift=0.12,
        top=[(-1.0, 0.97), (-0.7, 0.99), (-0.3, 0.94), (0.0, 0.86), (0.4, 0.76), (0.75, 0.64), (1.0, 0.49)],
        plan_front=(0.45, 3.0), plan_rear=(0.85, 6.0),
        r_bottom=0.06, r_top=0.06, crown=0.015, bulge=0.03, tumble_low=0.04,
        cabin=dict(ws=(0.40, 0.05), rear=(-0.14, -0.60), roof=1.09, shoulder=0.18,
                   tumble=0.30, crown=0.03, r_corner=0.05, b_pillar=None, side_to="quarter"),
        head=dict(x=(0.08, 0.95), z=(-0.045, -0.02), slant=0.0, round=0.05),
        tail=dict(x=(0.04, 0.97), z=(-0.08, -0.05), slant=0.0, round=0.05),
        grille=dict(x=0.56, z=(0.04, 0.10), round=0.6),
        wing=dict(back=0.04, h=0.05, span=0.96, chord=0.22),
        diffuser=True, skirt=(5, "Gloss"),
        intake=dict(y=(-0.40, -0.20), z=(0.50, 0.70), slant=0.30, round=0.3),
        pipes=[],
    ),
    # longtail hypercar: low, wide hips, tapering tail with fin and ducktail wing
    "aether": dict(
        L=5.05, W=2.08, wheel_r=0.37, wheelbase=2.85, axle_y=0.08, track_in=0.12,
        bottom=0.10, nose_lift=0.05, tail_lift=0.12,
        top=[(-1.0, 0.84), (-0.75, 0.92), (-0.4, 0.93), (0.0, 0.87), (0.4, 0.79), (0.75, 0.69), (1.0, 0.52)],
        plan_front=(0.50, 2.75), plan_rear=(0.62, 2.8),
        r_bottom=0.08, r_top=0.12, crown=0.03, bulge=0.07, tumble_low=0.06,
        cabin=dict(ws=(0.34, 0.03), rear=(-0.16, -0.42), roof=1.11, shoulder=0.18,
                   tumble=0.30, crown=0.04, r_corner=0.06, b_pillar=None, side_to="quarter"),
        head=dict(x=(0.55, 0.93), z=(-0.06, -0.02), slant=0.20, round=0.15, bar=True),
        tail=dict(x=(0.20, 0.97), z=(-0.10, -0.06), slant=0.0, round=0.1, bar=True),
        grille=dict(x=0.50, z=(0.04, 0.11), round=0.6),
        wing=dict(back=0.06, h=0.10, span=0.96, chord=0.34),
        fin=True, diffuser=True, skirt=(4, "Gloss"),
        intake=dict(y=(-0.44, -0.15), z=(0.46, 0.74), slant=0.25),
        pipes=[-0.08, 0.08],
    ),
    # American muscle car: long flat bonnet with a scoop, set-back fastback cabin,
    # twin round lamps each side in a wide blunt nose, full-width tail bar, ducktail, quad pipes
    "havoc": dict(
        L=4.86, W=1.98, wheel_r=0.36, wheelbase=2.86, axle_y=0.12, track_in=0.12,
        bottom=0.15, nose_lift=0.10, tail_lift=0.09,
        top=[(-1.0, 0.92), (-0.75, 1.00), (-0.4, 0.99), (0.0, 0.97), (0.4, 0.96), (0.75, 0.94), (1.0, 0.86)],
        plan_front=(0.84, 5.0), plan_rear=(0.86, 5.0),
        r_bottom=0.09, r_top=0.09, crown=0.02, bulge=0.075, tumble_low=0.05,
        cabin=dict(ws=(0.06, -0.22), rear=(-0.40, -0.74), roof=1.33, shoulder=0.12,
                   tumble=0.18, crown=0.04, r_corner=0.06, b_pillar=None, side_to="quarter"),
        head=dict(x=(0.52, 0.90), z=(-0.24, -0.06), slant=0.0, round=1.0, twin=True),
        tail=dict(x=(0.12, 0.95), z=(-0.17, -0.06), slant=0.0, round=0.08, bar=True),
        grille=dict(x=0.93, band=0.03, round=0.35),   # black band across the nose, the lamps set into it
        scoop=dict(y=(0.28, 0.62), w=0.46, h=0.08),
        wing=dict(back=0.05, h=0.0, span=0.88, chord=0.12),
        pipes=[-0.64, -0.53, 0.53, 0.64],
    ),
    # Italian-style mid-engine V12 wedge: knife-edge nose, slit lamps, huge side
    # intakes, louvred engine cover, black engine grille across the tail
    "tempesta": dict(
        L=4.78, W=2.06, wheel_r=0.355, wheelbase=2.72, axle_y=-0.04, track_in=0.12,
        bottom=0.10, nose_lift=0.04, tail_lift=0.10,
        top=[(-1.0, 0.93), (-0.7, 1.00), (-0.3, 0.95), (0.0, 0.87), (0.4, 0.78), (0.75, 0.67), (1.0, 0.51)],
        plan_front=(0.48, 2.75), plan_rear=(0.80, 4.5),
        r_bottom=0.06, r_top=0.08, crown=0.06, bulge=0.07, tumble_low=0.06,
        cabin=dict(ws=(0.42, 0.06), rear=(-0.12, -0.52), roof=1.13, shoulder=0.17,
                   tumble=0.30, crown=0.03, r_corner=0.04, b_pillar=None, side_to="quarter"),
        head=dict(x=(0.52, 0.93), z=(-0.055, -0.018), slant=0.22, round=0.0),
        tail=dict(x=(0.30, 0.96), z=(-0.11, -0.05), slant=0.06, round=0.0),
        grille=dict(x=0.68, z=(0.02, 0.14), round=0.1),
        rear_vent=dict(x=0.76, z=(-0.33, -0.16), round=0.05),
        intake=dict(y=(-0.42, -0.12), z=(0.44, 0.78), slant=0.35, round=0.1),
        louvres=dict(y=(-0.56, -0.86), n=8, w=0.62),
        wing=dict(back=0.05, h=0.04, span=0.92, chord=0.24),
        diffuser=True, skirt=(4, "Gloss"),
        pipes=[-0.07, 0.07],
    ),
}


# Traffic: lighter builds (fewer stations, simple wheels, seats only).
SEDAN = dict(
    light=True, L=4.65, W=1.80, wheel_r=0.33, wheelbase=2.75, axle_y=0.04, track_in=0.12,
    bottom=0.17, nose_lift=0.12, tail_lift=0.10,
    top=[(-1.0, 0.88), (-0.75, 0.97), (-0.4, 0.98), (0.0, 0.96), (0.4, 0.91), (0.75, 0.84), (1.0, 0.72)],
    plan_front=(0.66, 2.6), plan_rear=(0.72, 3.2),
    r_bottom=0.10, r_top=0.12, crown=0.03, bulge=0.03, tumble_low=0.04,
    cabin=dict(ws=(0.36, 0.08), rear=(-0.34, -0.62), roof=1.45, shoulder=0.06,
               tumble=0.17, crown=0.04, r_corner=0.06, b_pillar=0.45, side_to="rear_top"),
    head=dict(x=(0.45, 0.92), z=(-0.16, -0.06), slant=0.04, round=0.4),
    tail=dict(x=(0.55, 0.95), z=(-0.13, -0.05), slant=0.0, round=0.3),
    grille=dict(x=0.45, z=(0.12, 0.30), round=0.5),
    pipes=[],
)
TRAFFIC = {
    "t_sedan": SEDAN,
    "t_police": dict(SEDAN, siren=True, two_tone=(0.30, "Gloss"), repaint={"Paint": "PoliceWhite"}),
    "t_hatch": dict(SEDAN, L=3.98, W=1.74, wheel_r=0.31, wheelbase=2.52, axle_y=0.02,
                    top=[(-1.0, 0.96), (-0.8, 0.99), (-0.4, 0.97), (0.0, 0.95), (0.4, 0.90), (0.75, 0.83), (1.0, 0.72)],
                    plan_front=(0.68, 2.6), plan_rear=(0.86, 4.5),
                    cabin=dict(ws=(0.44, 0.14), rear=(-0.62, -0.88), roof=1.48, shoulder=0.06,
                               tumble=0.15, crown=0.04, r_corner=0.06, b_pillar=0.55, side_to="all"),
                    tail=dict(x=(0.60, 0.97), z=(-0.10, 0.03), slant=0.03, round=0.3)),
    "t_suv": dict(SEDAN, L=4.75, W=1.93, wheel_r=0.38, wheelbase=2.85, axle_y=0.02, bottom=0.26,
                  top=[(-1.0, 1.10), (-0.8, 1.14), (-0.4, 1.14), (0.0, 1.13), (0.4, 1.10), (0.75, 1.04), (1.0, 0.92)],
                  plan_front=(0.72, 3.0), plan_rear=(0.86, 4.5), r_top=0.10,
                  cabin=dict(ws=(0.42, 0.20), rear=(-0.74, -0.88), roof=1.80, shoulder=0.06,
                             tumble=0.12, crown=0.04, r_corner=0.07, b_pillar=0.45, side_to="all"),
                  head=dict(x=(0.50, 0.92), z=(-0.18, -0.07), slant=0.02, round=0.25),
                  tail=dict(x=(0.62, 0.97), z=(-0.14, 0.02), slant=0.0, round=0.25),
                  grille=dict(x=0.50, z=(0.14, 0.40), round=0.3)),
    "t_van": dict(SEDAN, L=5.25, W=2.00, wheel_r=0.36, wheelbase=3.35, axle_y=0.20, bottom=0.24,
                  top=[(-1.0, 1.15), (-0.8, 1.18), (0.0, 1.18), (0.55, 1.16), (0.8, 1.06), (1.0, 0.92)],
                  plan_front=(0.80, 3.0), plan_rear=(0.92, 6.0), r_top=0.08, bulge=0.015,
                  cabin=dict(ws=(0.70, 0.46), rear=(-0.90, -0.94), roof=2.28, shoulder=0.04,
                             tumble=0.06, crown=0.04, r_corner=0.08, b_pillar=None, side_to="front", n=(8, 16, 3),
                             rear_glass=False),
                  head=dict(x=(0.50, 0.92), z=(-0.20, -0.08), slant=0.0, round=0.3),
                  tail=dict(x=(0.78, 0.96), z=(-0.42, -0.08), slant=0.0, round=0.1),
                  grille=dict(x=0.55, z=(0.20, 0.42), round=0.2), doors=False),
    "t_pickup": dict(SEDAN, L=5.35, W=1.96, wheel_r=0.39, wheelbase=3.25, axle_y=0.05, bottom=0.30,
                     top=[(-1.0, 1.18), (-0.6, 1.20), (0.0, 1.20), (0.5, 1.18), (0.8, 1.12), (1.0, 1.00)],
                     plan_front=(0.75, 3.0), plan_rear=(0.92, 6.0), r_top=0.07, bulge=0.015,
                     cabin=dict(ws=(0.40, 0.24), rear=(0.00, -0.04), roof=1.86, shoulder=0.05,
                                tumble=0.10, crown=0.04, r_corner=0.06, b_pillar=None, side_to="rear_top"),
                     head=dict(x=(0.55, 0.92), z=(-0.18, -0.06), slant=0.0, round=0.2),
                     tail=dict(x=(0.80, 0.98), z=(-0.25, -0.05), slant=0.0, round=0.1),
                     grille=dict(x=0.55, z=(0.20, 0.48), round=0.15), bed=(-0.96, -0.08)),
    "t_truck": dict(SEDAN, L=7.6, W=2.30, wheel_r=0.48, wheelbase=4.3, axle_y=0.30, bottom=0.40,
                    top_linear=True,
                    top=[(-1.0, 3.30), (0.46, 3.30), (0.50, 1.40), (0.85, 1.36), (1.0, 1.25)],
                    plan_front=(0.90, 5.0), plan_rear=(0.97, 8.0), r_top=0.06, r_bottom=0.05, crown=0.0,
                    bulge=0.0, tumble_low=0.0,
                    cabin=dict(ws=(0.95, 0.86), rear=(0.62, 0.52), roof=2.70, shoulder=0.05,
                               tumble=0.06, crown=0.02, r_corner=0.08, b_pillar=None, side_to="rear_top",
                               rear_glass=False),
                    box=dict(t=0.49, z=0.9, mat="BoxWhite"),
                    head=dict(x=(0.55, 0.90), z=(-0.40, -0.26), slant=0.0, round=0.2),
                    tail=dict(x=(0.75, 0.95), z=(-2.45, -2.30), slant=0.0, round=0.1),
                    grille=dict(x=0.55, z=(0.20, 0.55), round=0.1), doors=False),
    "t_bus": dict(SEDAN, L=12.0, W=2.50, wheel_r=0.50, wheelbase=6.0, axle_y=-0.6, bottom=0.32,
                  top=[(-1.0, 1.15), (0.0, 1.15), (1.0, 1.15)],
                  plan_front=(0.95, 6.0), plan_rear=(0.96, 6.0), r_top=0.04, r_bottom=0.06, crown=0.0,
                  bulge=0.0, tumble_low=0.0,
                  cabin=dict(ws=(0.995, 0.96), rear=(-0.97, -0.995), roof=3.10, shoulder=0.03,
                             tumble=0.04, crown=0.03, r_corner=0.12, b_pillar=None, side_to="all",
                             pillars=9, n=(4, 54, 3)),
                  two_tone=(0.55, "BusBlue"), repaint={"Paint": "BusWhite"},
                  head=dict(x=(0.60, 0.92), z=(-0.55, -0.42), slant=0.0, round=0.2),
                  tail=dict(x=(0.70, 0.95), z=(-0.50, -0.20), slant=0.0, round=0.1),
                  grille=dict(x=0.50, z=(0.20, 0.45), round=0.1), doors=False),
}
for _w, (_b, _end, _side, _seed) in {"t_sedan_wreck": ("t_sedan", "front", 1.0, 11),
                                    "t_hatch_wreck": ("t_hatch", "rear", -1.0, 12),
                                    "t_suv_wreck": ("t_suv", "front", -1.0, 13)}.items():
    TRAFFIC[_w] = dict(TRAFFIC[_b], crush=(_end, _side, _seed))
# Traffic that looks like the garage: every garage car again as a light build
# (about a third of the triangles), plus three crashed ones for crash sites.
for _id in ("solstice", "vortex", "zenith", "tempesta", "kairos", "nyx", "aether"):
    TRAFFIC["tr_" + _id] = dict(CARS[_id], light=True)
for _w, (_b, _end, _side, _seed) in {"tr_solstice_wreck": ("tr_solstice", "front", 1.0, 21),
                                    "tr_vortex_wreck": ("tr_vortex", "front", -1.0, 23)}.items():
    TRAFFIC[_w] = dict(TRAFFIC[_b], crush=(_end, _side, _seed))
CARS.update(TRAFFIC)

# --------------------------------------------------------------------- helpers

def catmull(keys, t):
    """Smooth interpolation through (t, value) keypoints (Catmull-Rom, clamped ends)."""
    ks = sorted(keys)
    ts = [k[0] for k in ks]
    vs = [k[1] for k in ks]
    if t <= ts[0]:
        return vs[0]
    if t >= ts[-1]:
        return vs[-1]
    i = max(j for j in range(len(ts) - 1) if ts[j] <= t)
    p0 = vs[max(i - 1, 0)]; p1 = vs[i]; p2 = vs[i + 1]; p3 = vs[min(i + 2, len(vs) - 1)]
    s = (t - ts[i]) / (ts[i + 1] - ts[i])
    return 0.5 * ((2 * p1) + (-p0 + p2) * s + (2 * p0 - 5 * p1 + 4 * p2 - p3) * s * s
                  + (-p0 + 3 * p1 - 3 * p2 + p3) * s ** 3)


def smoothstep(a, b, x):
    x = min(max((x - a) / (b - a), 0.0), 1.0)
    return x * x * (3 - 2 * x)


def resample(pts, n):
    """n+1 points evenly spaced along a polyline."""
    pts = np.asarray(pts, float)
    seg = np.linalg.norm(np.diff(pts, axis=0), axis=1)
    cum = np.concatenate([[0.0], np.cumsum(seg)])
    if cum[-1] < 1e-9:
        return np.repeat(pts[:1], n + 1, axis=0)
    s = np.linspace(0, cum[-1], n + 1)
    return np.stack([np.interp(s, cum, pts[:, k]) for k in range(pts.shape[1])], axis=1)


def arc(cx, cz, r, a0, a1, n=16):
    return [(cx + r * math.cos(a), cz + r * math.sin(a)) for a in np.linspace(a0, a1, n)]


# Seat leather (cognac): not a game material name, so car_visual keeps this colour.
SEAT = (0.30, 0.12, 0.045)
LIVERY = {"Seat": SEAT, "PoliceWhite": (0.86, 0.87, 0.88), "BoxWhite": (0.80, 0.81, 0.82), "BusWhite": (0.85, 0.86, 0.87),
          "BusBlue": (0.05, 0.18, 0.45)}


def mat(name):
    m = bpy.data.materials.get(name)
    if m:
        return m
    m = bpy.data.materials.new(name)
    if name in LIVERY:   # exported as a real colour (car_visual keeps materials it doesn't know)
        m.use_nodes = True
        b = m.node_tree.nodes["Principled BSDF"]
        b.inputs["Base Color"].default_value = (*LIVERY[name], 1.0)
        b.inputs["Roughness"].default_value = 0.55 if name == "Seat" else 0.25
        b.inputs["Metallic"].default_value = 0.0
    return m


def mesh_obj(name, verts, faces, mats=None, face_mats=None):
    me = bpy.data.meshes.new(name)
    me.from_pydata([tuple(v) for v in verts], [], faces)
    me.update()
    o = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(o)
    for m in mats or []:
        me.materials.append(mat(m))
    if face_mats is not None:
        me.polygons.foreach_set("material_index", face_mats)
    return o


def select_only(o):
    bpy.ops.object.select_all(action="DESELECT")
    o.select_set(True)
    bpy.context.view_layer.objects.active = o


def merge_close(o, dist=1e-4):
    bm = bmesh.new()
    bm.from_mesh(o.data)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=dist)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(o.data)
    bm.free()


def smooth(o, angle=35.0):
    for p in o.data.polygons:
        p.use_smooth = True
    select_only(o)
    bpy.ops.object.shade_smooth_by_angle(angle=math.radians(angle))


def tris(o):
    return sum(len(p.vertices) - 2 for p in o.data.polygons)

# ------------------------------------------------------------------ the shape

class Shape:
    def __init__(self, c):
        self.c = c
        self.L, self.W = c["L"], c["W"]

    def half_w(self, t):
        """Plan view: full width in the middle, superellipse-rounded nose and tail."""
        t0, p = self.c["plan_front"] if t > 0 else self.c["plan_rear"]
        a = max(0.0, (abs(t) - t0) / (1 - t0))
        return self.W / 2 * max(0.0, 1 - a ** p) ** (1 / p)

    def bottom(self, t):
        c = self.c
        return c["bottom"] + (c["nose_lift"] * smoothstep(0.6, 1.0, t) if t > 0
                              else c["tail_lift"] * smoothstep(0.62, 1.0, -t))

    def top(self, t):
        if self.c.get("top_linear"):
            ks = sorted(self.c["top"])
            return float(np.interp(t, [k[0] for k in ks], [k[1] for k in ks]))
        return catmull(self.c["top"], t)

    def fender(self, t):
        """How far the wings must rise over the wheels so the arch never cuts the
        bonnet open (low sports cars): a bump round each axle, sides only."""
        c = self.c
        r = c["wheel_r"]
        need_top = 2 * r + 0.065 + 0.07
        out = 0.0
        for ya in (c["wheelbase"] / 2 + c["axle_y"], -c["wheelbase"] / 2 + c["axle_y"]):
            ta = 2 * ya / self.L
            sig = (r + 0.16) / (self.L / 2)
            base = self.top(ta)
            out = max(out, max(0.0, need_top - base) * math.exp(-((t - ta) / sig) ** 2))
        return out

    def top_profile(self, t, x, xe, zt):
        """Upper surface height across the car: crowned bonnet, wings raised by fender()."""
        c = self.c
        if xe <= 1e-6:
            return zt + self.fender(t)
        u = min(abs(x) / xe, 1.0)
        return zt + c["crown"] * (1 - u * u) + self.fender(t) * smoothstep(0.45, 0.95, u)

    def section(self, t, n):
        """Half cross-section, bottom centre -> top centre, n+1 points (x, z)."""
        c = self.c
        w = self.half_w(t)
        zb, zt = self.bottom(t), self.top(t)
        fb = self.fender(t)
        h = zt + fb - zb
        rb = min(c["r_bottom"], w * 0.45, h * 0.4)
        rt = min(c["r_top"], w * 0.45, h * 0.5)
        ws = w - c["tumble_low"] * min(1.0, w / (self.W / 2))
        # fixed point counts per piece (bottom, lower round, side, shoulder, top): the
        # same topology at every station, so the grid lines run smoothly along the car
        # (resampling by length made them slide and the reflections ripple)
        nb, na_, nsd, nt_ = (8, 6, 14, 10) if n >= 50 else (4, 4, 10, 6)
        ntop = n - nb - na_ - nsd - nt_
        bx = max(w - rb, 0.0)
        pts = [(bx * s, zb) for s in np.linspace(0, 1, nb + 1)]
        pts += arc(bx, zb + rb, rb, -math.pi / 2, 0.0, na_ + 1)[1:]
        k = min(1.0, w / (self.W / 2))
        zs = zt + fb                      # side and shoulder height (wings raised)
        for s in np.linspace(0, 1, nsd + 1)[1:]:
            x = w + (ws - w) * s + c["bulge"] * math.sin(math.pi * s) * k
            pts.append((x, zb + rb + (zs - rt - zb - rb) * s))
        xe = max(ws - rt, 0.0)
        pts += arc(xe, zs - rt, rt, 0.0, math.pi / 2, nt_ + 1)[1:]
        for s in np.linspace(0, 1, ntop + 1)[1:]:
            x = xe * (1 - s)
            pts.append((x, self.top_profile(t, x, xe, zt)))
        return np.array(pts)

    def side_frac(self, t, z):
        """Where z sits on the side panel of section t: 0 at the lower corner, 1 at the
        shoulder (the section's side points are evenly spaced in this fraction)."""
        c = self.c
        w = self.half_w(t)
        zb, zt = self.bottom(t), self.top(t)
        fb = self.fender(t)
        h = zt + fb - zb
        rb = min(c["r_bottom"], w * 0.45, h * 0.4)
        rt = min(c["r_top"], w * 0.45, h * 0.5)
        span = (zt + fb - rt) - (zb + rb)
        return (z - zb - rb) / span if span > 1e-6 else 1.0

    def top_z(self, t, x):
        """Height of the body's upper surface at (t, x): for the cabin's foot."""
        c = self.c
        w = self.half_w(t)
        rt = min(c["r_top"], w * 0.45, (self.top(t) - self.bottom(t)) * 0.5)
        xe = max(w - c["tumble_low"] - rt, 1e-6)
        return self.top_profile(t, min(abs(x), xe), xe, self.top(t))


def build_lower(sh, ny=120, na=56):
    """The lower body loft (closed, mirrored)."""
    L = sh.L
    verts, faces = [], []
    ts = [-math.cos(math.pi * k / ny) for k in range(ny + 1)]   # dense at both ends
    rows = []
    for t in ts:
        sec = sh.section(t, na)
        y = t * L / 2
        full = [(-x, z) for x, z in sec[::-1]] + [(x, z) for x, z in sec[1:]]
        rows.append([(x, y, z) for x, z in full])
    m = len(rows[0])
    for r in rows:
        verts += r
    for i in range(ny):
        for j in range(m - 1):
            a = i * m + j
            faces.append((a, a + 1, a + m + 1, a + m))
    o = mesh_obj("Body", verts, faces, ["Paint"])
    merge_close(o)
    return o


def build_cabin(sh, light=False):
    """The greenhouse: stations from the windscreen foot to the rear window foot;
    around each: side (glass rows), roof rail corner, roof. Returns the object and
    per-face material names."""
    c = sh.c["cabin"]
    L = sh.L
    tA0, tA1 = c["ws"]
    tC1, tC0 = c["rear"]
    n1, n2, n3 = c.get("n", (8, 12, 6) if light else (14, 22, 12))   # stations: windscreen, roof, rear window
    ns, nc, nr = (6, 3, 7) if light else (9, 5, 12)                    # around: side, corner, roof (half)

    def zbase(t, x):
        return sh.top_z(t, x) - 0.012

    def roof_z(t):
        H = c["roof"]
        if t >= tA1:      # windscreen: from the cowl up to the roof, slightly convex
            s = (tA0 - t) / (tA0 - tA1)
            f = sh.top_z(tA0, 0.0) - 0.012
            return f + (H - f) * (1 - (1 - s) ** 1.45)
        if t >= tC1:
            s = (tA1 - t) / (tA1 - tC1)
            return H + 0.02 * math.sin(math.pi * s)
        s = (tC1 - t) / (tC1 - tC0)
        f = sh.top_z(tC0, 0.0) - 0.012
        return f + (H - f) * (1 - s ** 1.6)

    ts = list(np.linspace(tA0, tA1, n1 + 1)) + list(np.linspace(tA1, tC1, n2 + 1))[1:] + \
        list(np.linspace(tC1, tC0, n3 + 1))[1:]
    hmax = c["roof"] - sh.top(0.0)
    rows = []
    for t in ts:
        wb = sh.half_w(t) - c["shoulder"]
        zr = roof_z(t)
        z0 = zbase(t, wb)
        h = max(zr - z0, 0.0)
        k = h / hmax
        wt = wb - c["tumble"] * k
        rc = min(c["r_corner"], h * 0.45 + 1e-4)
        side = [(wb + (wt - wb) * s + 0.012 * math.sin(math.pi * s) * k, z0 + (zr - rc - z0) * s)
                for s in np.linspace(0, 1, ns + 1)]
        corner = arc(wt - rc, zr - rc, rc, 0.0, math.pi / 2, nc + 1)
        xe = wt - rc
        roof = [(xe * (1 - s), zr + c["crown"] * k * (1 - (1 - s) ** 2)) for s in np.linspace(0, 1, nr + 1)]
        half = side + corner[1:] + roof[1:]
        y = t * L / 2
        # left foot -> over the roof -> right foot (face index j counts from the left foot)
        full = [(-x, z) for x, z in half] + [(x, z) for x, z in half[::-1][1:]]
        rows.append([(x, y, z) for x, z in full])
    m = len(rows[0])
    verts, faces, kinds = [], [], []
    for r in rows:
        verts += r
    nh = ns + nc + nr                      # faces per half around
    yB = c.get("b_pillar")                 # B-pillar at this fraction of the roof stations (None: 2 doors)
    for i in range(len(ts) - 1):
        seg = 0 if i < n1 else (1 if i < n1 + n2 else 2)
        for j in range(m - 1):
            a = i * m + j
            faces.append((a, a + 1, a + m + 1, a + m))
            jj = j if j < nh else (m - 2 - j)          # mirror: distance from the side
            if jj < ns:                                 # side band
                if False:
                    pass
                elif seg == 1 and yB is not None and abs((i - n1 + 0.5) / n2 - yB) < 0.045:
                    kind = "Gloss"                      # B-pillar, black
                elif seg == 1 and c.get("pillars") and ((i - n1 + 0.5) / n2 * c["pillars"]) % 1.0 < 0.12:
                    kind = "Gloss"                      # bus: a pillar between every window
                elif c.get("side_to") == "front" and (seg == 2 or (seg == 1 and (i - n1 + 0.5) / n2 > 0.2)):
                    kind = "Paint"                      # van: cab windows only
                elif seg == 2 and c.get("side_to") == "rear_top":
                    kind = "Paint"                      # C-pillar (saloon)
                elif seg == 2 and c.get("side_to") == "quarter" and (i - n1 - n2 + 0.5) / n3 > 0.45:
                    kind = "Paint"                      # coupe: small quarter window, then the pillar
                elif seg == 2 and c.get("side_to") == "all" and (i - n1 - n2 + 0.5) / n3 > 0.8:
                    kind = "Paint"                      # hatch / estate: D-pillar
                elif seg == 1 and c.get("side_to") in ("rear_top", "quarter") and yB is None and \
                        (i - n1 + 0.5) / n2 > 0.92:
                    kind = "Paint"
                elif seg == 0 and i < 2:
                    kind = "Paint"                      # mirror sail
                else:
                    kind = "GlassTint"
                if jj == 0:   # window foot moulding under glass; paint where the side is solid
                    kind = "Trim" if kind == "GlassTint" else kind
            elif jj < ns + nc:
                kind = "Paint"                          # A-pillar and roof rail
            else:
                kind = "GlassTint" if (seg == 0 or (seg == 2 and c.get("rear_glass", True))
                                       or (seg == 1 and c.get("glass_roof"))) else "Paint"   # canopy
            kinds.append(kind)
    names = ["Paint", "Gloss", "Trim", "GlassTint"]
    o = mesh_obj("Cabin", verts, faces, names, [names.index(k) for k in kinds])
    merge_close(o)
    return o

# ------------------------------------------------------------- projected parts

def outline(x0, x1, z0, z1, rnd, slant, n=40):
    """A rounded, slanted rectangle (superellipse) in the x-z plane."""
    cx, cz = (x0 + x1) / 2, (z0 + z1) / 2
    ax, az = (x1 - x0) / 2, (z1 - z0) / 2
    p = 2 + 8 * (1 - rnd)
    pts = []
    for a in np.linspace(0, 2 * math.pi, n, endpoint=False):
        ca, sa = math.cos(a), math.sin(a)
        x = cx + ax * math.copysign(abs(ca) ** (2 / p), ca)
        z = cz + az * math.copysign(abs(sa) ** (2 / p), sa)
        x += slant * (z - cz) / max(az, 1e-6) * (1 if x > 0 else -1)
        pts.append((x, z))
    return pts


def panel(name, pts, bvh, y_from, direction, offset, bands, rings=4, side=None):
    """Concentric-ring mesh of an outline, projected along `direction` onto the body.
    bands: [(outer scale, material), ...] from the outside in; the last runs to the centre."""
    cx = sum(p[0] for p in pts) / len(pts)
    cz = sum(p[1] for p in pts) / len(pts)
    scales, smat = [], []
    for k, (sc, m) in enumerate(bands):
        inner = bands[k + 1][0] if k + 1 < len(bands) else 0.0
        steps = 1 if k + 1 < len(bands) else rings
        for q in range(steps):
            scales.append(sc + (inner - sc) * q / steps)
            smat.append(m)
    scales.append(0.0)
    names = sorted(set(smat), key=smat.index)
    verts, faces, fm = [], [], []
    n = len(pts)
    for s in scales:
        for x, z in pts:
            x, z = cx + (x - cx) * s, cz + (z - cz) * s
            # pts are (x, z) seen from the front/back, or (y, z) seen from a side
            if side == "top":    # pts are (x, y) seen from above
                org = Vector((x, z, y_from))
            elif side:
                org = Vector((y_from, x, z))
            else:
                org = Vector((x, y_from, z))
            hit = bvh.ray_cast(org, direction)
            if hit[0] is None:   # off the edge of the body: the nearest point on it
                hit = bvh.find_nearest(Vector((org.x, org.y, 0.5)) if side == "top" else
                                       (org * 0.5 if not side else Vector((0.0, x, z))))
            verts.append(tuple(hit[0] + hit[1] * offset))
    for li in range(len(scales) - 1):
        for k in range(n):
            a, b = li * n + k, li * n + (k + 1) % n
            faces.append((a, b, b + n, a + n))
            fm.append(names.index(smat[li]))
    o = mesh_obj(name, verts, faces, names, fm)
    merge_close(o, 1e-5)
    for p in o.data.polygons:
        p.use_smooth = True
    return o


# ------------------------------------------------------------- small real details

def bar(name, a, b, up, w, t, mat_name):
    """A thin box from a to b: w wide across, t thick along `up` (wiper arms and blades)."""
    a, b, up = Vector(a), Vector(b), Vector(up).normalized()
    d = (b - a).normalized()
    side = d.cross(up).normalized()
    up = side.cross(d).normalized()
    verts = []
    for p in (a, b):
        for sw, st in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
            verts.append(tuple(p + side * (sw * w / 2) + up * (st * t / 2)))
    faces = [(0, 1, 2, 3), (7, 6, 5, 4), (0, 4, 5, 1), (1, 5, 6, 2), (2, 6, 7, 3), (3, 7, 4, 0)]
    return mesh_obj(name, verts, faces, [mat_name])


def wipers(sh, c, cab_bvh, body_bvh):
    """Two wipers parked along the foot of the windscreen: matte black blades
    lying on the glass, each on an arm from its pivot in the scuttle panel."""
    L = sh.L
    cab = c["cabin"]
    tA0 = cab["ws"][0]
    y_foot = tA0 * L / 2
    gw = sh.half_w(tA0) - cab["shoulder"] - 0.06      # half the glass width at its foot
    out = []
    for k, (x0, x1, up_glass) in enumerate(((-0.84, -0.06, 0.045), (0.0, 0.78, 0.075))):
        pts = []
        for u in np.linspace(0, 1, 9):
            x = (x0 + (x1 - x0) * u) * gw
            hit = cab_bvh.ray_cast(Vector((x, y_foot - up_glass, 4.0)), Vector((0, 0, -1)))
            if hit[0] is not None:
                pts.append((hit[0], hit[1].normalized()))
        if len(pts) < 3:
            continue
        for i in range(len(pts) - 1):   # the blade: a rubber strip on a spine, just off the glass
            (p0, n0), (p1, n1) = pts[i], pts[i + 1]
            out.append(bar("Wiper", p0 + n0 * 0.009, p1 + n1 * 0.009, n0, 0.016, 0.011, "Trim"))
        mid = pts[len(pts) // 2 - (1 if k == 0 else -1)]
        px = (x0 + (x1 - x0) * (0.62 if k == 0 else 0.32)) * gw
        # the pivot sits in the scuttle at the foot of the glass, so the arm
        # lies flat along the glass rather than standing up off the bonnet
        hit = cab_bvh.ray_cast(Vector((px, y_foot - 0.012, 4.0)), Vector((0, 0, -1)))
        if hit[0] is None:
            continue
        pivot = hit[0] + hit[1].normalized() * 0.008
        top = mid[0] + mid[1] * 0.016
        out.append(bar("WiperArm", pivot, top, hit[1], 0.013, 0.007, "Trim"))
        out.append(bar("WiperPivot", pivot - hit[1].normalized() * 0.006, pivot + hit[1].normalized() * 0.006,
                       (0, 1, 0), 0.022, 0.022, "Trim"))
    return out


def third_brake_light(sh, c, cab_bvh):
    """A slim red strip at the top of the rear window, under the roof's edge."""
    cab = c["cabin"]
    if not cab.get("rear_glass", True) or c.get("box"):
        return []
    z = cab["roof"] - 0.045
    pts = outline(-0.17, 0.17, z - 0.011, z + 0.011, 0.7, 0.0, 28)
    return [panel("Brake3", pts, cab_bvh, -sh.L, Vector((0, 1, 0)), 0.004, [(1.06, "Gloss"), (1.0, "BrakeLight")],
                  rings=2)]


def window_trim(cabin):
    """A thin bright strip round each side window: along every edge where a
    side window's glass meets the painted pillars and roof rail."""
    names = [m.name for m in cabin.data.materials]
    gi = names.index("GlassTint")
    bm = bmesh.new()
    bm.from_mesh(cabin.data)
    verts, faces = [], []
    for e in bm.edges:
        if len(e.link_faces) != 2:
            continue
        f0, f1 = e.link_faces
        g0, g1 = f0.material_index == gi, f1.material_index == gi
        if g0 == g1:
            continue
        glass, other = (f0, f1) if g0 else (f1, f0)
        if abs(glass.normal.x) < 0.45:
            continue                      # side windows only
        a, b = e.verts[0].co.copy(), e.verts[1].co.copy()
        n = glass.normal.normalized()
        d = (b - a).normalized()
        p = n.cross(d).normalized()
        w = 0.01
        base = len(verts)
        for q in (a, b):
            verts += [tuple(q + p * w + n * 0.002), tuple(q - p * w + n * 0.002)]
        faces.append((base, base + 1, base + 3, base + 2))
    bm.free()
    if not faces:
        return []
    o = mesh_obj("WindowTrim", verts, faces, ["Chrome"])
    # each strip faces out of the glass
    o.data.update()
    for poly in o.data.polygons:
        c = poly.center
        if poly.normal.dot(Vector((c.x, 0, 0))) < 0:
            poly.flip()
    return [o]

def _box(name, loc, size, mat_name, rot=(0, 0, 0)):
    bpy.ops.mesh.primitive_cube_add(size=1, location=loc, rotation=rot)
    o = bpy.context.active_object
    o.name = name
    o.scale = size
    bpy.ops.object.transform_apply(scale=True, rotation=True)
    o.data.materials.append(mat(mat_name))
    return o


def _tube(name, a, b, rad, mat_name, verts=8):
    a, b = Vector(a), Vector(b)
    d = b - a
    bpy.ops.mesh.primitive_cylinder_add(vertices=verts, radius=rad, depth=d.length, location=(a + b) / 2)
    o = bpy.context.active_object
    o.name = name
    o.rotation_mode = "QUATERNION"
    o.rotation_quaternion = Vector((0, 0, 1)).rotation_difference(d.normalized())
    bpy.ops.object.transform_apply(rotation=True)
    o.data.materials.append(mat(mat_name))
    return o


def underbody(sh, c):
    """What a real car shows underneath, in the gap above the road: a flat
    black floor, the exhaust running back from the engine to a silencer and
    the tips, lower suspension arms to each wheel, a rear subframe, the fuel
    tank, and (cars without one) a short rear diffuser with a few fins."""
    L, W = c["L"], c["W"]
    r = c["wheel_r"]
    ys = (c["wheelbase"] / 2 + c["axle_y"], -c["wheelbase"] / 2 + c["axle_y"])
    track = W / 2 - c["track_in"]
    zb = c["bottom"]
    if zb < 0.09:
        return []
    out = []
    fw = W / 2 - 0.28
    y_front, y_rear = ys[0] - r - 0.08, ys[1] + r + 0.08
    out.append(_box("Floor", (0, (y_front + y_rear) / 2, zb - 0.012), (fw * 2, y_front - y_rear, 0.02), "Trim"))
    # suspension: an A-shaped lower arm and a hub carrier to each wheel
    for y in ys:
        for sx in (1, -1):
            inner = sx * (track - 0.42)
            hub = Vector((sx * (track - 0.1), y, r * 0.72))
            out.append(_tube("Arm", (inner, y + 0.16, zb - 0.03), hub, 0.018, "Trim"))
            out.append(_tube("Arm", (inner, y - 0.16, zb - 0.03), hub, 0.018, "Trim"))
            out.append(_tube("Link", (sx * (track - 0.38), y - 0.05, zb - 0.02), hub + Vector((0, -0.05, 0.08)), 0.012, "Reflector"))
        # subframe / crossmember between the arms
        out.append(_box("Subframe", (0, y, zb - 0.035), (2 * (track - 0.36), 0.12, 0.05), "Trim"))
    # fuel tank ahead of the rear axle, between the arms
    out.append(_box("Tank", (0, ys[1] + r + 0.32, zb - 0.04), (2 * (track - 0.5), 0.42, 0.07), "Trim"))
    # exhaust: one pipe back from the engine bay to a transverse silencer, then to the tips
    pipes = c.get("pipes") or []
    if pipes:
        ysil = ys[1] - r * 0.2
        srad = min(0.07, (zb - 0.03) / 2)
        zsil = zb - 0.01 - srad
        out.append(_tube("Pipe", (0.12, ys[0] - 0.3, zb - 0.035), (0.12, ysil + 0.2, zb - 0.035), 0.03, "Reflector"))
        out.append(_tube("Silencer", (-min(track - 0.4, 0.55), ysil, zsil), (min(track - 0.4, 0.55), ysil, zsil), srad,
                         "Reflector", 12))
        rear = -0.97 * L / 2
        for f in pipes:
            x = f * W / 2
            out.append(_tube("Pipe", (x * 0.8, ysil - 0.04, zsil), (x, rear + 0.12, sh.bottom(-0.97) + 0.05), 0.026,
                             "Reflector"))
    # a short diffuser with fins at the back, if the car has none of its own
    if not c.get("diffuser"):
        rear_y = -0.97 * L / 2
        zr = sh.bottom(-0.97)
        for k in range(4):
            x = (-0.45 + 0.3 * k) * fw
            out.append(_box("DiffFin", (x, rear_y + 0.16, zr - 0.02), (0.012, 0.30, 0.07), "Gloss"))
    return out

# ------------------------------------------------------------- concept parts

def concept_parts(light=False):
    """The Car Concept's wheels, mirrors and interior, straightened, transforms
    applied, turned to face +Y, materials renamed to the game's."""
    bpy.ops.import_scene.gltf(filepath=CONCEPT)
    for n in ("WheelFrontL", "WheelFrontR", "WheelRearL", "WheelRearR"):
        e = bpy.data.objects[n]
        e.matrix_world = Matrix.Translation(e.matrix_world.translation.copy())
    bpy.context.view_layer.update()

    def wheel_of(o):
        p = o
        while p:
            if p.name.startswith("Wheel") and p.type == "EMPTY":
                return p.name
            p = p.parent
        return None

    turn = Matrix.Rotation(math.pi, 4, "Z")
    groups = {"wheel_out_px": [], "wheel_out_nx": [], "mirror_px": [], "mirror_nx": [], "interior": [], "seats": []}
    hubs = {n: turn @ bpy.data.objects[n].matrix_world.translation for n in ("WheelFrontL", "WheelFrontR")}
    for o in [o for o in bpy.context.scene.objects if o.type == "MESH"]:
        w = wheel_of(o)
        o.data = o.data.copy()
        mw = o.matrix_world.copy()
        o.parent = None
        o.data.transform(turn @ mw)
        o.matrix_world = Matrix.Identity(4)
        n = o.name
        if w in ("WheelFrontL", "WheelFrontR"):
            h = hubs[w]
            o.data.transform(Matrix.Translation(-h))
            groups["wheel_out_px" if h.x > 0 else "wheel_out_nx"].append(o)
        elif "Mirror" in n:
            groups["mirror_px" if o.data.vertices[0].co.x > 0 else "mirror_nx"].append(o)
        elif n.startswith(("InteriorSeats", "InteriorDash", "InteriorSteering", "InteriorFloor")) and \
                not n.startswith("InteriorSteeringEmblem"):
            groups["seats" if n.startswith("InteriorSeats") else "interior"].append(o)
            continue
        else:
            continue
    for key in ("mirror_px", "mirror_nx", "wheel_out_px", "wheel_out_nx"):
        lo, hi = bbox(groups[key])
        print("parts %s: %s %s" % (key, tuple(round(v, 2) for v in lo), tuple(round(v, 2) for v in hi)))
    keep = {o for g in groups.values() for o in g}
    for o in [o for o in bpy.context.scene.objects if o not in keep]:
        bpy.data.objects.remove(o, do_unlink=True)
    remap = {"Rim1": "Rim", "Rim2": "Chrome", "Tireside": "Tire", "Tiretread": "Tire", "Brake": "Caliper",
             "Disc": "Chrome", "Mirror": "Chrome"}
    for o in keep:
        inter = o in groups["interior"] or o in groups["seats"]
        for s in o.material_slots:
            src = s.material.name if s.material else ""
            if inter:   # dark cabin; the seat cushions in leather
                g = "Seat" if o.name.startswith("InteriorSeatsColor") else "Interior"
            elif src.startswith("Paint 1"):
                g = "Paint"
            elif src.startswith("Paint 2"):
                g = "Gloss"
            else:
                g = remap.get(src, "Trim")
            s.material = mat(g)
    for m in [m for m in bpy.data.materials if m.users == 0]:
        bpy.data.materials.remove(m)
    # thinner wheels (rims and callipers are very dense)
    for key in ("wheel_out_px", "wheel_out_nx"):
        for o in list(groups[key]):
            if light and ("BrakePad" in o.name or "BrakeDisc" in o.name):
                groups[key].remove(o)
                bpy.data.objects.remove(o, do_unlink=True)
                continue
            if tris(o) > 2000:
                select_only(o)
                d = o.modifiers.new("d", "DECIMATE")
                d.ratio = (0.04 if light else 0.2) if "Rim" in o.name else 0.25
                bpy.ops.object.modifier_apply(modifier="d")
    if light:
        for o in groups["mirror_px"] + groups["mirror_nx"]:
            select_only(o)
            d = o.modifiers.new("d", "DECIMATE")
            d.ratio = 0.3
            bpy.ops.object.modifier_apply(modifier="d")
    return groups


def join(objs, name):
    objs = [o for o in objs if o]
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    if len(objs) > 1:
        bpy.ops.object.join()
    j = bpy.context.view_layer.objects.active
    j.name = name
    j.data.name = name
    return j


def dup(objs):
    out = []
    for o in objs:
        d = o.copy()
        d.data = o.data.copy()
        bpy.context.scene.collection.objects.link(d)
        out.append(d)
    return out


def bbox(objs):
    pts = [v.co for o in objs for v in o.data.vertices]
    return (Vector([min(p[i] for p in pts) for i in range(3)]), Vector([max(p[i] for p in pts) for i in range(3)]))

def crush(objs, wheels, crush_cfg, W):
    """A crash-site wreck (as in import_mint.py): one end pushed in and buckled (the
    hard-hit side furthest), dented, the wheel on that corner knocked in and leaning."""
    import random
    end, side, seed = crush_cfg
    rng = random.Random(seed)
    sgn = 1.0 if end == "front" else -1.0
    parts = [o for o in objs if o and o.type == "MESH"]
    tip = max((o.matrix_world @ v.co).y * sgn for o in parts for v in o.data.vertices)
    zone, hw = 1.15, W / 2
    noise = {}
    for o in parts:
        mw = o.matrix_world
        inv = mw.inverted()
        for v in o.data.vertices:
            p = mw @ v.co
            d = (p.y * sgn - (tip - zone)) / zone
            if d <= 0:
                continue
            key = (round(p.x, 2), round(p.y, 2), round(p.z, 2))
            if key not in noise:
                noise[key] = Vector((rng.uniform(-1, 1), rng.uniform(-1, 1), rng.uniform(-1, 1))) * 0.014
            bias = 1.0 + 0.55 * side * (p.x / hw)
            p.y -= sgn * 0.55 * d ** 1.4 * max(bias, 0.3)
            p.x *= 1.0 - 0.07 * d
            if p.z > 0.6:
                p.z += 0.06 * math.sin(d * math.pi * 2.2) * d
            p += noise[key] * d
            v.co = inv @ p
        o.data.update()
    want = ("Wheel_F" if end == "front" else "Wheel_R") + ("R" if side > 0 else "L")
    for n, o in wheels.items():
        if n.startswith(want):
            o.rotation_euler.z += 0.38 * -side
            o.rotation_euler.y += 0.22 * side
            o.location.z -= 0.07
            o.location.y -= sgn * 0.2

# ------------------------------------------------------------------- the car

def build(name, c):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    sh = Shape(c)
    L, W = c["L"], c["W"]
    light = c.get("light", False)
    parts = concept_parts(light)

    body = build_lower(sh, *((50, 40) if light else (120, 56)))
    # wheel arches
    r = c["wheel_r"]
    ys = (c["wheelbase"] / 2 + c["axle_y"], -c["wheelbase"] / 2 + c["axle_y"])
    # One cutter per wheel, reaching in only as far as the arch liner: a single
    # full-width cylinder also cut a hole across low bonnets (vortex, kairos, nyx,
    # aether) between the raised wings.
    for y, sx in [(y, sx) for y in ys for sx in (-1, 1)]:
        inner = sh.half_w(2 * y / L) - 0.05 - 0.30   # the liner's inner edge
        depth = W * 0.7 - inner
        bpy.ops.mesh.primitive_cylinder_add(vertices=64, radius=r + 0.045, depth=depth,
                                            location=(sx * (inner + depth / 2), y, r + 0.02),
                                            rotation=(0, math.pi / 2, 0))
        cut = bpy.context.active_object
        b = body.modifiers.new("arch", "BOOLEAN")
        b.object = cut
        b.operation = "DIFFERENCE"
        b.solver = "EXACT"
        select_only(body)
        bpy.ops.object.modifier_apply(modifier="arch")
        bpy.data.objects.remove(cut, do_unlink=True)
    # liveries painted into the lower body
    if c.get("two_tone") or c.get("box") or c.get("skirt"):
        extra = {}
        for p in body.data.polygons:
            t = 2 * p.center.y / L
            m = None
            if c.get("box") and t < c["box"]["t"] and p.center.z > c["box"]["z"]:
                m = c["box"]["mat"]
            elif c.get("two_tone") and p.center.z < sh.top(t) - c["two_tone"][0]:
                m = c["two_tone"][1]
            elif c.get("skirt") and abs(p.normal.z) < 0.9 and \
                    sh.side_frac(t, p.center.z) < c["skirt"][0] / 14.0:
                # carbon skirt: the lowest rows of the side panel (a grid line, so a clean edge)
                m = c["skirt"][1]
            elif c.get("skirt") and p.normal.z < -0.5:
                m = c["skirt"][1]   # underside
            if m:
                if m not in extra:
                    extra[m] = len(body.data.materials)
                    body.data.materials.append(mat(m))
                p.material_index = extra[m]
    # arch liners
    liners = []
    for y in ys:
        verts, faces = [], []
        n = 40
        hw = sh.half_w(2 * y / L)
        for k in range(n + 1):
            a = math.radians(5 + 170 * k / n)
            yy = y + (r + 0.045) * math.cos(a)
            hy = sh.half_w(2 * yy / L) - 0.05
            for x in (hy - 0.30, hy):
                verts.append((x, yy, r + 0.02 + (r + 0.045) * math.sin(a)))
        for k in range(n):
            a = 2 * k
            faces.append((a, a + 2, a + 3, a + 1))
        o = mesh_obj("Liner", verts, faces, ["Tire"])
        o2 = mesh_obj("Liner", [(-v[0], v[1], v[2]) for v in verts], [f[::-1] for f in faces], ["Tire"])
        liners += [o, o2]
    cabin = build_cabin(sh, light)
    smooth(body, 32)
    smooth(cabin, 50)

    # projected parts: lamps, grille, plate
    bm = bmesh.new()
    bm.from_mesh(body.data)
    bvh = BVHTree.FromBMesh(bm)
    hw = W / 2
    zt_front = sh.top(0.97)
    zt_rear = sh.top(-0.97)
    details = []
    hd = c["head"]
    for sgn in (1, -1):
        spans = [hd["x"]]
        if hd.get("twin"):   # two round lamps each side (muscle cars)
            xa, xb = hd["x"]
            gap = 0.04
            mid = (xa + xb) / 2
            spans = [(xa, mid - gap / 2), (mid + gap / 2, xb)]
        for xa, xb in spans:
            pts = outline(sgn * xa * hw, sgn * xb * hw, zt_front + hd["z"][0], zt_front + hd["z"][1],
                          hd["round"], hd["slant"])
            if hd.get("twin"):   # real round lamps: chrome bezel, reflector bowl,
                # a thin LED ring and a dark projector lens in the middle
                bands = [(1.06, "Gloss"), (1.0, "Chrome"), (0.93, "Reflector"), (0.80, "Headlight"),
                         (0.73, "Reflector"), (0.44, "Trim"), (0.36, "Glass")]
            else:
                bands = [(1.10, "Gloss"), (1.0, "Headlight"), (0.9, "Chrome"), (0.55, "Gloss"), (0.4, "Chrome")]
            details.append(panel("Head", pts, bvh, L, Vector((0, -1, 0)), 0.004, bands))
        tl = c["tail"]
        pts = outline(sgn * tl["x"][0] * hw, sgn * tl["x"][1] * hw, zt_rear + tl["z"][0], zt_rear + tl["z"][1],
                      tl["round"], tl["slant"])
        details.append(panel("Tail", pts, bvh, -L, Vector((0, 1, 0)), 0.004,
                             [(1.08, "Gloss"), (1.0, "Taillight"), (0.8, "TailLens")]))
    if c["tail"].get("bar"):
        pts = outline(-c["tail"]["x"][0] * hw, c["tail"]["x"][0] * hw, zt_rear + c["tail"]["z"][0] + 0.03,
                      zt_rear + c["tail"]["z"][1] - 0.02, 0.6, 0.0)
        details.append(panel("TailBar", pts, bvh, -L, Vector((0, 1, 0)), 0.004, [(1.0, "Taillight")]))
    if hd.get("bar"):   # LED strip joining the headlights across the nose
        pts = outline(-hd["x"][0] * hw, hd["x"][0] * hw, zt_front + hd["z"][0] + 0.012,
                      zt_front + hd["z"][0] + 0.026, 0.8, 0.0)
        details.append(panel("HeadBar", pts, bvh, L, Vector((0, -1, 0)), 0.004, [(1.0, "Headlight")]))
    if c.get("rear_vent"):   # dark mesh panel across the tail: engine vent / grille
        rv = c["rear_vent"]
        pts = outline(-rv["x"] * hw, rv["x"] * hw, zt_rear + rv["z"][0], zt_rear + rv["z"][1],
                      rv.get("round", 0.3), rv.get("slant", 0.0))
        details.append(panel("RearVent", pts, bvh, -L, Vector((0, 1, 0)), 0.006, [(1.0, "Gloss")]))
    if c.get("diffuser"):   # dark rear valance (the fins are added below)
        zb = sh.bottom(-0.97)
        pts = outline(-0.66 * hw, 0.66 * hw, zb - 0.03, zb + 0.15, 0.15, 0.0)
        details.append(panel("Diffuser", pts, bvh, -L, Vector((0, 1, 0)), 0.003, [(1.0, "Gloss")]))
    if c.get("intake"):     # side air intakes ahead of the rear wheels
        it = c["intake"]
        pts = outline(it["y"][0] * L / 2, it["y"][1] * L / 2, it["z"][0], it["z"][1], it.get("round", 0.35),
                      it.get("slant", 0.10))
        for sgn in (1, -1):
            details.append(panel("Intake", pts, bvh, sgn * (W / 2 + 0.5), Vector((-sgn, 0, 0)), 0.003,
                                 [(1.07, "Gloss"), (1.0, "Trim")], rings=3, side=True))
    g = c["grille"]
    zb_f = sh.bottom(0.97)
    if g.get("band"):   # a black band across the nose that the lamps sit in
        pad = g["band"]
        z0, z1 = zt_front + hd["z"][0] - pad, zt_front + hd["z"][1] + pad
        pts = outline(-g["x"] * hw, g["x"] * hw, z0, z1, g["round"], 0.0, 64)
        details.append(panel("Grille", pts, bvh, L, Vector((0, -1, 0)), 0.003,
                             [(1.0, "Chrome"), (0.985, "Trim")], rings=16))
    else:
        pts = outline(-g["x"] * hw, g["x"] * hw, zb_f + g["z"][0], zb_f + g["z"][1], g["round"], -0.04)
        details.append(panel("Grille", pts, bvh, L, Vector((0, -1, 0)), 0.003, [(1.04, "Chrome"), (1.0, "Trim")]))
    zb_r = sh.bottom(-0.97)
    pts = outline(-0.26, 0.26, zb_r + 0.20, zb_r + 0.32, 0.1, 0.0, 16)
    details.append(panel("Plate", pts, bvh, -L, Vector((0, 1, 0)), 0.006, [(1.0, "Plate")], rings=2))
    # door shut lines and handles, on both sides
    cab = c["cabin"]
    four = cab.get("b_pillar") is not None
    doors = c.get("doors", True)
    tB = cab["ws"][1] + (cab["rear"][0] - cab["ws"][1]) * (cab["b_pillar"] if four else 0.8)
    yB = tB * L / 2 - 0.02
    yF = ys[0] - (r + 0.045) - 0.07
    yR = ys[1] + (r + 0.045) + 0.03
    def belt(y):
        return sh.top(2 * y / L) - 0.035
    zs = sh.bottom(0) + 0.09
    lines = []
    for y in (yF, yB):
        lines.append([(y + 0.0035 * q, z) for q, z in ((-1, zs), (1, zs), (1, belt(y)), (-1, belt(y)))])
    zr = r * 2 + 0.11
    if four:
        lines.append([(yR + 0.0035 * q, z) for q, z in ((-1, zr), (1, zr), (1, belt(yR)), (-1, belt(yR)))])
    y_end = (ys[1] + r + 0.05) if four else yB
    lines.append([(yF, zs - 0.0035), (yF, zs + 0.0035), (y_end, zs + 0.0035), (y_end, zs - 0.0035)])
    handles = [(yB + 0.17, belt(yB) - 0.10)] + ([(yR + 0.17, belt(yR) - 0.10)] if four else [])
    for sgn in (1, -1):
        xf, d = sgn * (W / 2 + 0.5), Vector((-sgn, 0, 0))
        for k, pts in enumerate(lines if doors else []):
            details.append(panel("Gap", pts, bvh, xf, d, 0.0012, [(1.0, "Gloss")], rings=1, side=True))
        for hy, hz in (handles if doors else []):
            pts = outline(hy - 0.085, hy + 0.085, hz - 0.016, hz + 0.016, 0.7, 0.0, 20)
            details.append(panel("Handle", pts, bvh, xf, d, 0.005, [(1.0, "Chrome")], rings=2, side=True))
    if c.get("bed"):   # pickup: black load-bed cover seen from above
        y0b, y1b = c["bed"]
        pts = outline(-hw + 0.10, hw - 0.10, y0b * L / 2, y1b * L / 2, 0.05, 0.0, 24)
        details.append(panel("Bed", pts, bvh, 6.0, Vector((0, 0, -1)), 0.004, [(1.0, "Trim")], rings=2, side="top"))
    # small real details: parked wipers, the third brake light, window trim
    if c.get("details2", True):
        cbm = bmesh.new()
        cbm.from_mesh(cabin.data)
        cab_bvh = BVHTree.FromBMesh(cbm)
        details += wipers(sh, c, cab_bvh, bvh)
        details += third_brake_light(sh, c, cab_bvh)
        details += window_trim(cabin)
        cbm.free()
    bm.free()
    if not c.get("light"):   # traffic: nobody sees under it, save the draw calls
        details += underbody(sh, c)
    details = join(details, "Details")
    lightbar = None
    if c.get("siren"):
        cab = c["cabin"]
        yb = (cab["ws"][1] + cab["rear"][0]) / 2 * L / 2
        zr = cab["roof"] + cab.get("crown", 0.04)
        bars = []
        for xc, m, sx_ in ((0.0, "Gloss", 1.18), (-0.3, "SirenRed", 0.55), (0.3, "SirenBlue", 0.55)):
            bpy.ops.mesh.primitive_cube_add(size=1, location=(xc, yb, zr + (0.03 if m == "Gloss" else 0.075)))
            b = bpy.context.active_object
            b.scale = (sx_, 0.22 if m == "Gloss" else 0.18, 0.06 if m == "Gloss" else 0.07)
            bpy.ops.object.transform_apply(scale=True)
            b.data.materials.append(mat(m))
            bars.append(b)
        lightbar = join(bars, "LightBar")

    # rear wing (tuners, supercars)
    wing = None
    if c.get("wing"):
        wg = c["wing"]
        rear_y = min(v.co.y for v in body.data.vertices)
        if wg.get("roof"):     # hatch: a lip at the back of the roof, no stands
            yw = c["cabin"]["rear"][0] * L / 2 - 0.02
            zdeck = zw = c["cabin"]["roof"] - 0.03
        else:
            yw = rear_y + wg.get("back", 0.18)
            zdeck = sh.top_z(2 * yw / L, 0.0)
            zw = zdeck + wg["h"]
        span = sh.half_w(2 * yw / L) * wg.get("span", 0.92)
        ch = wg.get("chord", 0.26)
        prof = [(0.0, 0.0), (0.25, 0.022), (0.6, 0.02), (1.0, 0.004), (1.0, -0.004), (0.6, -0.008), (0.25, -0.012)]
        verts, faces = [], []
        nx = 12
        for k in range(nx + 1):
            x = -span + 2 * span * k / nx
            for u, v in prof:
                verts.append((x, yw + ch * 0.5 - u * ch, zw + v + 0.02 * u))
        m = len(prof)
        for k in range(nx):
            for q in range(m):
                a0, a1 = k * m + q, k * m + (q + 1) % m
                faces.append((a0, a1, a1 + m, a0 + m))
        faces.append(tuple(range(m))[::-1])
        faces.append(tuple(nx * m + q for q in range(m)))
        wo = mesh_obj("Wing", verts, faces, ["Gloss"])
        parts_w = [wo]
        for sg in ((-1, 1) if not wg.get("roof") else ()):
            bpy.ops.mesh.primitive_cube_add(size=1, location=(sg * span * 0.62, yw, (zdeck + zw) / 2))
            st = bpy.context.active_object
            st.scale = (0.02, ch * 0.45, (zw - zdeck) + 0.04)
            bpy.ops.object.transform_apply(scale=True)
            st.data.materials.append(mat("Gloss"))
            parts_w.append(st)
        wing = join(parts_w, "Wing")
        smooth(wing, 40)

    # aero: front splitter blade, diffuser fins, shark fin down the engine cover
    aero = []
    if c.get("splitter"):
        front = max(v.co.y for v in body.data.vertices)
        zb = sh.bottom(0.9)
        bpy.ops.mesh.primitive_cube_add(size=1, location=(0, front - 0.12, zb - 0.005))
        sp_ = bpy.context.active_object
        sp_.scale = (sh.half_w(0.9) * 1.85, 0.30, 0.022)
        bpy.ops.object.transform_apply(scale=True)
        bev = sp_.modifiers.new("b", "BEVEL")
        bev.width, bev.segments = 0.008, 2
        select_only(sp_)
        bpy.ops.object.modifier_apply(modifier="b")
        sp_.data.materials.append(mat("Gloss"))
        aero.append(sp_)
    if c.get("diffuser"):
        rear_y = min(v.co.y for v in body.data.vertices)
        zb = sh.bottom(-0.97)
        for k in range(5):
            x = (-0.5 + 0.25 * k) * hw
            bpy.ops.mesh.primitive_cube_add(size=1, location=(x, rear_y + 0.17, zb + 0.03))
            f_ = bpy.context.active_object
            f_.scale = (0.014, 0.36, 0.13)
            bpy.ops.object.transform_apply(scale=True)
            f_.data.materials.append(mat("Gloss"))
            aero.append(f_)
    if c.get("fin"):
        cab = c["cabin"]
        y0, y1 = cab["rear"][0] * L / 2, -0.93 * L / 2
        z0 = cab["roof"] + cab.get("crown", 0.04) - 0.01
        verts, faces = [], []
        n = 24
        for k in range(n + 1):
            u = k / n
            y = y0 + (y1 - y0) * u
            deck = sh.top_z(2 * y / L, 0.0)
            ztop = max(z0 + (deck + 0.045 - z0) * u ** 0.8, deck + 0.02)
            for x, z in ((-0.007, deck - 0.05), (-0.006, ztop - 0.004), (0.0, ztop), (0.006, ztop - 0.004), (0.007, deck - 0.05)):
                verts.append((x, y, z))
        m = 5
        for k in range(n):
            for q in range(m - 1):
                a = k * m + q
                faces.append((a, a + 1, a + 1 + m, a + m))
        faces.append(tuple(range(m)))
        faces.append(tuple(n * m + q for q in range(m))[::-1])
        fo = mesh_obj("Fin", verts, faces, ["Paint"])
        merge_close(fo)
        smooth(fo, 50)
        aero.append(fo)

    if c.get("scoop"):   # raised bonnet scoop with a black mouth facing forward
        sc = c["scoop"]
        y0s, y1s = sc["y"][0] * L / 2, sc["y"][1] * L / 2
        ym = (y0s + y1s) / 2
        zh = sh.top_z(2 * ym / L, 0.0)
        bpy.ops.mesh.primitive_cube_add(size=1, location=(0, ym, zh + sc["h"] / 2 - 0.02))
        so = bpy.context.active_object
        so.scale = (sc["w"] * hw, y1s - y0s, sc["h"] + 0.04)
        bpy.ops.object.transform_apply(scale=True)
        for v in so.data.vertices:   # taper: low at the windscreen end, tall at the mouth
            t = (v.co.y - y0s) / max(y1s - y0s, 1e-3)
            if v.co.z > zh:
                v.co.z = zh - 0.02 + (sc["h"] + 0.02) * (0.35 + 0.65 * t)
            v.co.x *= 0.85 + 0.15 * t
        bev = so.modifiers.new("b", "BEVEL")
        bev.width, bev.segments = 0.02, 3
        select_only(so)
        bpy.ops.object.modifier_apply(modifier="b")
        so.data.materials.append(mat("Paint"))
        smooth(so, 40)
        aero.append(so)
        bpy.ops.mesh.primitive_cube_add(size=1, location=(0, y1s + 0.004, zh + sc["h"] * 0.55))
        mo = bpy.context.active_object
        mo.location.y = y1s - 0.006
        mo.scale = (sc["w"] * hw * 0.78, 0.02, sc["h"] * 0.55)   # 78% of the scoop's width, inside its nose
        bpy.ops.object.transform_apply(scale=True)
        mo.data.materials.append(mat("Gloss"))
        aero.append(mo)
    if c.get("louvres"):   # slats across the engine cover behind the cabin
        lv = c["louvres"]
        for k in range(lv["n"]):
            u = (k + 0.5) / lv["n"]
            y = (lv["y"][0] + (lv["y"][1] - lv["y"][0]) * u) * L / 2
            zd = sh.top_z(2 * y / L, 0.0)
            span_l = sh.half_w(2 * y / L) * lv["w"]
            bpy.ops.mesh.primitive_cube_add(size=1, location=(0, y, zd + 0.006))
            sl_ = bpy.context.active_object
            sl_.scale = (span_l * 2, 0.022, 0.016)
            sl_.rotation_euler = (math.radians(-28), 0, 0)
            bpy.ops.object.transform_apply(scale=True, rotation=True)
            sl_.data.materials.append(mat("Gloss"))
            aero.append(sl_)

    # exhaust tips
    pipes = []
    rear = min(v.co.y for v in body.data.vertices)
    for i, f in enumerate(c["pipes"]):
        x = f * hw
        z = sh.bottom(-0.97) + 0.05
        hit = bvh.ray_cast(Vector((x, rear - 1, z)), Vector((0, 1, 0)))
        yp = hit[0].y if hit[0] else rear + 0.1
        bpy.ops.mesh.primitive_cylinder_add(vertices=16, radius=0.036, depth=0.08,
                                            location=(x, yp + 0.03, z), rotation=(math.pi / 2, 0, 0))
        p = bpy.context.active_object
        p.name = "Exhaust%d" % i
        p.data.materials.append(mat("Chrome"))
        smooth(p, 60)
        pipes.append(p)

    # wheels: the concept's front wheels, scaled to this tyre
    wobjs = {}
    src_r = 0.384
    k = r / src_r
    track = hw - c["track_in"]
    for nm, (x, y) in {"Wheel_FL": (-track, ys[0]), "Wheel_FR": (track, ys[0]),
                       "Wheel_RL": (-track, ys[1]), "Wheel_RR": (track, ys[1])}.items():
        src = parts["wheel_out_nx"] if x < 0 else parts["wheel_out_px"]
        w = join(dup(src), nm)
        w.data.transform(Matrix.Scale(k, 4))
        w.location = (x, y, r)
        wobjs[nm] = w

    # mirrors at the foot of the A-pillar
    tA0 = c["cabin"]["ws"][0]
    ym = (tA0 - 0.12) * L / 2
    mir = []
    for key, sgn in (("mirror_px", 1), ("mirror_nx", -1)):
        objs = dup(parts[key])
        lo, hi = bbox(objs)
        inner = lo.x if sgn > 0 else hi.x
        xa = sgn * (sh.half_w(2 * ym / L) - c["cabin"]["shoulder"] - 0.01)
        za = sh.top(2 * ym / L) + 0.05
        for o in objs:
            o.data.transform(Matrix.Translation((xa - inner, ym - (lo.y + hi.y) / 2, za - lo.z)))
        mir += objs
    mirrors = join(mir, "Mirrors")

    # interior: the concept cabin fitted into this one
    cab = c["cabin"]
    ins = (dup(parts["interior"]) if not light else []) + dup(parts["seats"])
    if cab.get("seats_rear"):
        rs = dup(parts["seats"])
        for o in rs:
            o.data.transform(Matrix.Translation((0, -0.85, 0.02)))
        ins += rs
    lo, hi = bbox(ins)
    y0, y1 = cab["rear"][0] * L / 2 - 0.05, cab["ws"][0] * L / 2 - 0.05
    xw = (sh.half_w(0) - cab["shoulder"]) * 2 * 0.92
    z0, z1 = sh.bottom(0) + 0.12, cab["roof"] - 0.14
    sx, sy, sz = xw / (hi.x - lo.x), (y1 - y0) / (hi.y - lo.y), (z1 - z0) / (hi.z - lo.z)
    sz = min(sz, sx * 1.1)
    sy = min(sy, sx * 1.4)
    y0 = y1 - (hi.y - lo.y) * sy
    for o in ins:
        o.data.transform(Matrix.Translation((0, y0, z0)) @ Matrix.Diagonal((sx, sy, sz, 1)) @
                         Matrix.Translation((-(lo.x + hi.x) / 2, -lo.y, -lo.z)))
    # The concept steers from the middle: move the wheel, column and its dash pod in
    # front of the left front seat (left-hand drive, like the cockpit view).
    steer = [o for o in ins if o.name.startswith("InteriorSteering")]
    fronts = [o for o in ins if o.name.startswith("InteriorSeats") and o.name.split(".")[0].endswith("1")]
    if steer and fronts:
        xs = [(o.matrix_world @ v.co).x for o in fronts for v in o.data.vertices]
        left = [x for x in xs if x < 0]
        seat_x = (min(left) + max(left)) / 2 if left else -xw / 4
        slo, shi = bbox(steer)
        dx = seat_x - (slo.x + shi.x) / 2
        for o in steer:
            o.data.transform(Matrix.Translation((dx, 0, 0)))
    interior = join(ins, "Interior")
    for sl in interior.material_slots:   # dark cabin and leather seats, whatever the source used
        sl.material = mat("Seat") if sl.material and sl.material.name == "Seat" and not light else mat("Interior")
    select_only(interior)
    d = interior.modifiers.new("d", "DECIMATE")
    d.ratio = 0.08 if light else 0.3
    bpy.ops.object.modifier_apply(modifier="d")

    # glass out of the cabin into its own part; the rest joins the body
    select_only(cabin)
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="DESELECT")
    gi = [i for i, m in enumerate(cabin.data.materials) if m.name == "GlassTint"][0]
    cabin.active_material_index = gi
    bpy.ops.object.material_slot_select()
    bpy.ops.mesh.separate(type="SELECTED")
    bpy.ops.object.mode_set(mode="OBJECT")
    glass = [o for o in bpy.context.selected_objects if o != cabin][0]
    glass.name = "Glass"
    glass.data.name = "Glass"
    body = join([body, cabin] + liners + ([wing] if wing else []) + aero, "Body")

    if c.get("repaint"):
        for o in [o for o in bpy.context.scene.objects if o.type == "MESH"]:
            for sl in o.material_slots:
                if sl.material and sl.material.name in c["repaint"]:
                    sl.material = mat(c["repaint"][sl.material.name])
    if c.get("crush"):
        for sl in glass.material_slots:
            sl.material = mat("Cracked")
        crush([body, details, mirrors, glass, interior] + pipes, wobjs, c["crush"], W)
    for o in {o for g in parts.values() for o in g}:   # the parts library itself
        bpy.data.objects.remove(o, do_unlink=True)
    # tidy: drop unused material slots per object, hierarchy, export
    root = bpy.data.objects.new(name, None)
    bpy.context.scene.collection.objects.link(root)
    for o in (body, mirrors, glass, interior, *wobjs.values()):
        o.parent = root
    details.parent = body
    if lightbar:
        lightbar.parent = body
    for p in pipes:
        p.parent = body
    for o in [o for o in bpy.context.scene.objects if o.type == "MESH"]:
        select_only(o)
        bpy.ops.object.material_slot_remove_unused()
        print("part %-10s %6d tris %s" % (o.name, tris(o), [s.material.name for s in o.material_slots]))
    print("%s: total %d triangles" % (name, sum(tris(o) for o in bpy.context.scene.objects if o.type == "MESH")))
    bpy.ops.object.select_all(action="SELECT")
    out = "%s/%s.glb" % (OUT_DIR, name)
    bpy.ops.export_scene.gltf(filepath=out, export_format="GLB", export_yup=True, export_apply=True,
                              export_materials="EXPORT", export_image_format="NONE")
    print("%s: wrote %s" % (name, out))


def main():
    only = arg("--only")
    for name, c in CARS.items():
        if only and name not in only.split(","):
            continue
        build(name, c)


main()
