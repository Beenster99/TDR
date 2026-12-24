"""Suggests glass and light regions for an AI body, from its shape.

    python ai_regions.py -- <car_id>        (bpy, after building the car once)

Reads modules/graphics/cars_blend/<id>.blend (body, bumpers and cabin of an
AI-bodied car, built with or without regions) and prints an "ai_body"
"regions" list for its shape file: windscreen, side windows and rear glass
from the greenhouse, and headlights, tail lights and grilles at the usual
places. It is a starting point: check the result in a preview and nudge the
numbers by hand.

How it reads the shape (car space, +x forward, metres):
  * top(x): the highest point near the centreline at each station
  * belt: where the windows start, 0.645 of the height unless given:
    python ai_regions.py -- <car_id> 0.6
  * the glass runs from where top(x) first climbs above the belt at the
    front to where it falls back to the belt at the rear
"""

import bpy
import json
import os
import sys
from mathutils import Vector

HERE = os.path.dirname(os.path.abspath(__file__))
BLEND = os.path.join(os.path.dirname(HERE), "cars_blend")
DATA = os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(HERE))), "modules", "cars", "data")


def verts():
    out = []
    for n in ("body", "bumper_front", "bumper_rear", "cabin"):
        ob = bpy.data.objects.get(n)
        if ob and ob.type == "MESH":
            mw = ob.matrix_world
            out += [mw @ v.co for v in ob.data.vertices]
    return out


def main():
    cid = sys.argv[sys.argv.index("--") + 1]
    bpy.ops.wm.open_mainfile(filepath=os.path.join(BLEND, cid + ".blend"))
    vs = verts()
    xs = [v.x for v in vs]
    x0, x1 = min(xs), max(xs)
    H = max(v.z for v in vs)
    step = 0.05
    n = int((x1 - x0) / step) + 1
    top = [0.0] * n
    hw = [[0.0] * 40 for _ in range(n)]       # half width per station per z band
    for v in vs:
        i = min(int((v.x - x0) / step), n - 1)
        if abs(v.y) < 0.3:
            top[i] = max(top[i], v.z)
        b = min(int(v.z / H * 40), 39)
        hw[i][b] = max(hw[i][b], abs(v.y))
    # smooth top a little
    top = [sorted(top[max(0, i - 1):i + 2])[len(top[max(0, i - 1):i + 2]) // 2] for i in range(n)]
    # belt (where the windows start): a share of the height; the AI shells'
    # sides curve in too gradually to find it from the width.
    args = sys.argv[sys.argv.index("--") + 1:]
    belt = H * (float(args[1]) if len(args) > 1 else 0.645)
    W = max(abs(v.y) for v in vs if belt * 0.5 < v.z < belt)
    gx = lambda i: x0 + (i + 0.5) * step
    above = [i for i in range(n) if top[i] > belt + 0.1]
    i_f, i_r = max(above), min(above)            # front and rear end of the greenhouse
    roof = [i for i in range(n) if top[i] > H - 0.06]
    r_f, r_r = max(roof), min(roof)
    xf, xr = gx(i_f), gx(i_r)
    gw = max(hw[(i_f + i_r) // 2][min(int((belt + 0.1) / H * 40), 39):])   # greenhouse half width
    poly = []
    for i in range(i_f, i_r - 1, -1):
        poly.append([round(gx(i), 3), round(max(top[i] - 0.05, belt + 0.04), 3)])
    poly.append([round(xr - 0.05, 3), round(belt + 0.03, 3)])
    poly.insert(0, [round(xf + 0.05, 3), round(belt + 0.03, 3)])
    poly = poly[:1] + poly[1:-1][::2] + poly[-1:]
    regions = [
        {"mat": "glass", "x": [round(gx(r_f) - 0.05, 3), round(xf + 0.05, 3)], "y": [0, round(gw * 0.82, 3)],
         "z": [round(belt + 0.03, 3), round(H - 0.02, 3)], "face": "top", "n": 0.15},
        {"mat": "glass", "y": [round(gw * 0.55, 3), 1.3], "poly_xz": poly, "face": "side", "n": 0.3},
        {"mat": "glass", "x": [round(xr - 0.1, 3), round(gx(r_r) + 0.05, 3)], "y": [0, round(gw * 0.75, 3)],
         "z": [round(belt + 0.05, 3), round(H - 0.02, 3)], "face": "rear", "n": 0.25},
    ]
    # Lights and grilles at the ends, scaled to the nose and tail heights.
    zn = max(v.z for v in vs if v.x > x1 - 0.25)
    zt = max(v.z for v in vs if v.x < x0 + 0.25)
    regions += [
        {"mat": "light_head", "x": [round(x1 - 0.45, 3), round(x1 - 0.12, 3)], "y": [round(W * 0.62, 3), round(W * 0.82, 3)],
         "z": [round(zn * 0.72, 3), round(zn * 0.86, 3)], "face": "front", "n": 0.1},
        {"mat": "light_lens", "x": [round(x1 - 0.55, 3), round(x1 - 0.05, 3)], "y": [round(W * 0.5, 3), round(W * 0.92, 3)],
         "z": [round(zn * 0.64, 3), round(zn * 0.92, 3)], "face": "front", "n": 0.1},
        {"mat": "light_tail", "x": [round(x0 - 0.02, 3), round(x0 + 0.4, 3)], "y": [round(W * 0.45, 3), 1.3],
         "z": [round(zt * 0.66, 3), round(zt * 0.8, 3)], "face": "rear", "n": 0.35},
        {"mat": "grille", "x": [round(x1 - 0.3, 3), round(x1 + 0.05, 3)], "y": [0, round(W * 0.55, 3)],
         "z": [round(zn * 0.18, 3), round(zn * 0.5, 3)], "face": "front", "n": 0.35},
        {"mat": "grille", "x": [round(x0 - 0.05, 3), round(x0 + 0.3, 3)], "y": [0, round(W * 0.5, 3)],
         "z": [round(zt * 0.2, 3), round(zt * 0.45, 3)], "face": "rear", "n": 0.4},
    ]
    print("AIREGIONS " + json.dumps({"belt": round(belt, 3), "regions": regions,
                                     "roof_number_x": round((gx(r_f) + gx(r_r)) / 2, 3),
                                     "mirror": {"x": [round(xf - 0.25, 3), round(xf + 0.2, 3)], "y": [round(W * 0.92, 3), 1.4],
                                                "z": [round(belt - 0.05, 3), round(belt + 0.25, 3)]}}))


main()
