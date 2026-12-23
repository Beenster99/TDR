#!/usr/bin/env python3
"""Smooth corners on every track: no kinks, no sudden steps in the road's width.

The centre lines come from mapped data (TUMFTM / OpenStreetMap ways) with a
point every few metres, and they carry small kinks: one point a metre off, or
a corner whose turn is bunched into one point (Spa's La Source had one point
at an 8 m radius between points at 18-35 m). Drawn at 2.16x the real width
(widen.py), the road's edges magnify every kink, so corners looked jagged.
The widening's caps (inside of tight corners, stretches side by side) also
left steps of up to 10 m in the road's width from one point to the next.

This fixes both, keeping each corner where it is and its radius close to the
real one:

* The centre line is refitted as a smooth curve that stays close to the
  mapped points (penalised least squares on the second difference, which
  only takes out bends shorter than SMOOTH_M; a real hairpin is far longer).
  Where a corner is still tighter than MIN_RADIUS_M (real circuits'
  tightest hairpins are about 12-15 m on the centre line) the curve is let
  go a little more there, never more than MAX_MOVE_M off the mapped line.
* Points are spaced evenly along the new line again, the same number as
  before, so everything stored per point (widths, heights, banking,
  barriers, run-off) still lines up.
* The inside edge of a tight corner keeps a radius of at least INNER_EDGE_M
  (at 2.16x the width it used to come to a sharp point at hairpins).
* Each edge's width may only change by WIDTH_SLOPE metres per metre along
  the lap; a step becomes a ramp. Widths only ever get narrower, so the
  caps from widen.py still hold.
* Distances along the lap (pit entry/exit, joker, dirt, jumps, crossovers)
  are moved to match the new line.

Run it on track files built before it (each file records "corners_smoothed",
so running it twice does nothing; --force smooths again):

    python3 modules/tracks/tools/smooth_corners.py [--check] [--force] [track ids...]

Afterwards: pit_clearance.py, raceline.py (not for derby arenas), and
modules/graphics/tools/fit_scenery.py, as after widen.py.
"""
import glob
import json
import os
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
DATA = os.path.join(HERE, "..", "data")

SMOOTH_M = 40.0        # bends shorter than this (kinks, noise) are smoothed out
MIN_RADIUS_M = {"circuit": 12.0, "rallycross": 10.0, "derby": 7.0}
MAX_MOVE_M = {"circuit": 4.0, "rallycross": 3.0, "derby": 2.0}
WIDTH_SLOPE = 0.25     # an edge widens or narrows at most 1 m per 4 m along
WIDTH_ROUND_M = 40.0   # and eases in and out of that over a curve this round
INNER_EDGE_M = {"circuit": 6.0, "rallycross": 6.0, "derby": 2.5}  # inside edge of a corner: radius at least this
RADIUS_SPAN_M = 10.0   # radius measured over this many metres either side
TOLERANCE_M = 0.05     # a track that moves less than this is left as it is


def curvature(p, span):
    """Signed curvature at each point of a closed line, from the circle
    through the points `span` either side (left turn positive)."""
    a, c = np.roll(p, span, 0), np.roll(p, -span, 0)
    ab, bc = p - a, c - p
    cross = ab[:, 0] * bc[:, 1] - ab[:, 1] * bc[:, 0]
    la = np.linalg.norm(ab, axis=1)
    lb = np.linalg.norm(bc, axis=1)
    lc = np.linalg.norm(c - a, axis=1)
    return 2.0 * cross / np.maximum(la * lb * lc, 1e-9)


def kinkiness(p):
    """Worst point-to-point wobble in curvature (1/m): the curvature at each
    point against the average over its neighbours. A smooth corner has ~0."""
    k = curvature(p, 1)
    return round(float(np.abs(k - _box(k, 4)).max()), 4)


def _second_diff(n):
    d = np.zeros((n, n))
    i = np.arange(n)
    d[i, (i - 1) % n] = 1.0
    d[i, i] = -2.0
    d[i, (i + 1) % n] = 1.0
    return d


def _fit(p0, lam, anchor):
    """Closed curve p minimising sum anchor*|p - p0|^2 + sum lam*|d2 p|^2."""
    d = _second_diff(len(p0))
    a = np.diag(anchor) + d.T @ (lam[:, None] * d)
    return np.linalg.solve(a, anchor[:, None] * p0)


def _resample(p, start, frac):
    """Points along the closed line p at fractions `frac` of its length,
    counted from the point on it nearest `start`."""
    q = np.vstack([p, p[:1]])
    seg = np.linalg.norm(np.diff(q, axis=0), axis=1)
    s = np.concatenate([[0.0], np.cumsum(seg)])
    # where `start` projects onto the line
    a, b = q[:-1], q[1:]
    ab = b - a
    t = np.clip(((start - a) * ab).sum(1) / np.maximum((ab * ab).sum(1), 1e-12), 0.0, 1.0)
    dist = np.linalg.norm(a + ab * t[:, None] - start, axis=1)
    i = int(np.argmin(dist))
    s0 = s[i] + t[i] * seg[i]
    at = (s0 + frac * s[-1]) % s[-1]
    return np.column_stack([np.interp(at, s, q[:, 0]), np.interp(at, s, q[:, 1])])


def _normals(p):
    d = np.roll(p, -1, 0) - np.roll(p, 1, 0)
    d /= np.maximum(np.linalg.norm(d, axis=1, keepdims=True), 1e-9)
    return np.column_stack([-d[:, 1], d[:, 0]])


def _sideways(p, p0, nrm0):
    """How far each point has moved across the mapped line (not along it)."""
    return np.abs(((p - p0) * nrm0).sum(1))


def _cum_s(p):
    seg = np.linalg.norm(np.roll(p, -1, 0) - p, axis=1)
    return np.concatenate([[0.0], np.cumsum(seg)[:-1]]), float(seg.sum())


def _box(v, r):
    if r <= 0:
        return v
    k = np.ones(2 * r + 1) / (2 * r + 1)
    return np.convolve(np.concatenate([v[-r:], v, v[:r]]), k, "valid")


def smooth_line(p0, discipline):
    """The smoothed centre line (same point count, evenly spaced) and the
    worst move off the mapped line."""
    n = len(p0)
    ds = _cum_s(p0)[1] / n
    span = max(1, int(round(RADIUS_SPAN_M / ds)))
    r_min = MIN_RADIUS_M.get(discipline, 12.0)
    move_max = MAX_MOVE_M.get(discipline, 3.0)
    # (cut-off: a bend of wavelength SMOOTH_M is damped to about half)
    base = (SMOOTH_M / (2.0 * np.pi)) ** 4 / ds ** 4
    lam = np.full(n, base)
    anchor = np.ones(n)
    nrm0 = _normals(p0)
    s0, lap0 = _cum_s(p0)
    frac = s0 / lap0
    p = _fit(p0, lam, anchor)
    for _ in range(40):
        k = np.abs(curvature(p, span))
        move = _sideways(p, p0, nrm0)
        tight = _box((k * r_min > 1.0).astype(float), span) > 0
        far = move > move_max
        if not tight.any() and not far.any():
            break
        # let the line go more where a corner is too tight, but hold it
        # closer where it has moved too far (the move cap wins)
        grow = tight & ~(_box(far.astype(float), span) > 0)
        if not grow.any() and not far.any():
            break
        # (spread smoothly along the lap: a weight that jumps from one point
        # to the next would put a kink of its own there)
        lam = lam * (1.0 + 0.6 * _box(_box(grow.astype(float), span), span))
        anchor = anchor * (1.0 + 0.5 * _box(_box(far.astype(float), span), span))
        p = _fit(p0, lam, anchor)
    p = _resample(p, p0[0], frac)
    return p, _sideways(p, p0, nrm0)


def limit_slope(w, ds, slope, round_m=WIDTH_ROUND_M):
    """Lower each width so it never rises from any other point faster than a
    rounded ramp: a parabola (bending 1/round_m) that turns into a straight
    `slope` per metre. A step or a sharp dip in the width becomes a smooth
    U, so the edge drawn from it has no corner. Never widens anything."""
    n = len(w)
    knee = slope * round_m                      # where the parabola meets the line
    reach = float(w.max() - w.min()) / slope + knee
    m = min(n // 2, int(np.ceil(reach / ds)) + 1)
    d = np.arange(-m, m + 1) * ds
    a = np.abs(d)
    ramp = np.where(a < knee, a * a / (2.0 * round_m), slope * a - 0.5 * slope * knee)
    out = w.copy()
    for k, r in zip(range(-m, m + 1), ramp):
        out = np.minimum(out, np.roll(w, k) + r)
    return out


def edge_radius(p, w, side):
    """Radius at each point of the edge drawn `w` out on `side` (+1 the
    "right" width, -1 the "left")."""
    e = p + _normals(p) * (side * w)[:, None]
    return 1.0 / np.maximum(np.abs(curvature(e, 1)), 1e-9), curvature(p, 1) * side > 0


def crossing(p, cum, lap, sa, sb, search_m=25.0):
    """Where the line really crosses itself near distances sa and sb: the two
    segments that intersect, as [s on the first pass, s on the second]."""
    n = len(p)
    q = np.vstack([p, p[:1]])

    def segs(s0):
        i0 = int(np.searchsorted(cum, s0 % lap, side="right")) - 1
        k = int(np.ceil(search_m / (lap / n)))
        return [(i0 + j) % n for j in range(-k, k + 1)]

    best = None
    for i in segs(sa):
        a0, a1 = q[i], q[i + 1]
        for j in segs(sb):
            b0, b1 = q[j], q[j + 1]
            da, db = a1 - a0, b1 - b0
            den = da[0] * db[1] - da[1] * db[0]
            if abs(den) < 1e-9:
                continue
            r = b0 - a0
            t = (r[0] * db[1] - r[1] * db[0]) / den
            u = (r[0] * da[1] - r[1] * da[0]) / den
            if 0.0 <= t <= 1.0 and 0.0 <= u <= 1.0:
                ta = cum[i] + t * np.linalg.norm(da)
                tb = cum[j] + u * np.linalg.norm(db)
                off = abs(ta - sa) + abs(tb - sb)
                if best is None or off < best[0]:
                    best = (off, ta, tb)
    if best is None:
        return [round(sa, 1), round(sb, 1)]
    return [round(float(best[1]), 1), round(float(best[2]), 1)]


def remap_s(old_s, old_len, new_s, new_len, s):
    """Distance along the old lap -> distance along the new one."""
    xs = np.concatenate([old_s, [old_len]])
    ys = np.concatenate([new_s, [new_len]])
    s = float(s) % old_len
    return round(float(np.interp(s, xs, ys)), 1)


def smooth_arrays(p0, wr, wl, discipline="circuit"):
    """Smoothed centre line and edge widths (for the track builders, before
    anything else is hung off the centre line), and how far each point
    moved sideways."""
    p0 = np.asarray(p0, float)
    p, side = smooth_line(p0, discipline)
    ds = _cum_s(p)[1] / len(p)
    wr, wl = inside_caps(p, np.asarray(wr, float), np.asarray(wl, float), ds, discipline)
    out = []
    edge_min = INNER_EDGE_M.get(discipline, 6.0)
    span = max(1, int(round(RADIUS_SPAN_M / ds)))
    for w, sd in ((wr, 1.0), (wl, -1.0)):
        cap = w.copy()
        w2 = limit_slope(cap, ds, WIDTH_SLOPE)
        # where the inside edge still bends tighter than edge_min, narrow it
        # there a little more and round it off again
        for _ in range(30):
            r, inside = edge_radius(p, w2, sd)
            bad = inside & (r < edge_min)
            if not bad.any():
                break
            near = _box(bad.astype(float), span) > 0
            cap = np.where(near, np.minimum(cap, w2) * 0.93, cap)
            w2 = limit_slope(cap, ds, WIDTH_SLOPE)
        out.append(w2)
    return p, out[0], out[1], side


def inside_caps(p, wr, wl, ds, discipline):
    """Keep the inside edge of a tight corner a curve, not a point: its radius
    stays at least INNER_EDGE_M (or half the centre line's, in the very
    tightest). A positive curvature here turns towards the "right" width."""
    span = max(1, int(round(RADIUS_SPAN_M / ds)))
    k = curvature(p, span)
    r = 1.0 / np.maximum(np.abs(k), 1e-9)
    cap = np.maximum(r - INNER_EDGE_M.get(discipline, 6.0), 0.5 * r)
    wr = np.where(k > 0, np.minimum(wr, cap), wr)
    wl = np.where(k < 0, np.minimum(wl, cap), wl)
    return wr, wl


def process(d):
    """Smooth a track file's corners in place. Returns (changed, report)."""
    cl = np.array(d["centerline"], float)
    discipline = str(d.get("discipline", "circuit"))
    p0, wr, wl = cl[:, :2], cl[:, 2], cl[:, 3]
    n = len(p0)
    old_s, old_len = _cum_s(p0)
    p, wr2, wl2, side = smooth_arrays(p0, wr, wl, discipline)
    moved = float(side.max())
    new_s, new_len = _cum_s(p)
    ds = new_len / n
    span = max(1, int(round(RADIUS_SPAN_M / ds)))
    k_old, k_new = np.abs(curvature(p0, span)), np.abs(curvature(p, span))
    report = {
        "moved_max_m": round(moved, 2),
        "moved_mean_m": round(float(side.mean()), 2),
        "r_min_old": round(1.0 / max(k_old.max(), 1e-9), 1),
        "r_min_new": round(1.0 / max(k_new.max(), 1e-9), 1),
        "kink_old": kinkiness(p0),
        "kink_new": kinkiness(p),
        "width_step_old": round(float(max(np.abs(np.diff(wr)).max(), np.abs(np.diff(wl)).max())), 2),
        "width_step_new": round(float(max(np.abs(np.diff(wr2)).max(), np.abs(np.diff(wl2)).max())), 2),
        "narrowed_max_m": round(float(max((wr - wr2).max(), (wl - wl2).max())), 2),
        "length_old": round(old_len, 1),
        "length_new": round(new_len, 1),
    }
    if moved < TOLERANCE_M and report["narrowed_max_m"] < TOLERANCE_M:
        return False, report
    d["centerline"] = [[round(float(x), 2), round(float(y), 2), round(float(a), 2), round(float(b), 2)]
                       for (x, y), a, b in zip(p, wr2, wl2)]
    # start_index: centre-line indices are unchanged, so it still holds
    rm = lambda s: remap_s(old_s, old_len, new_s, new_len, s)  # noqa: E731
    d["length_m"] = round(new_len, 1)
    for key in ("pit_lane", "joker"):
        part = d.get(key)
        if isinstance(part, dict):
            for f in ("entry_s", "exit_s"):
                if f in part:
                    part[f] = rm(part[f])
    if d.get("dirt"):
        d["dirt"] = [[rm(a), rm(b)] for a, b in d["dirt"]]
    for j in d.get("jumps", []):
        j["s"] = rm(j["s"])
    if d.get("crossovers"):
        d["crossovers"] = [crossing(p, new_s, new_len, rm(a), rm(b)) for a, b in d["crossovers"]]
    d["corners_smoothed"] = stamp(discipline)
    return True, report


def stamp(discipline="circuit"):
    """What a track file records once its corners are smoothed (so running
    this again leaves it alone unless the settings change)."""
    return {"smooth_m": SMOOTH_M, "min_radius_m": MIN_RADIUS_M.get(discipline, 12.0),
            "width_slope": WIDTH_SLOPE, "width_round_m": WIDTH_ROUND_M, "inner_edge_m": INNER_EDGE_M.get(discipline, 6.0)}


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    check = "--check" in sys.argv
    files = sorted(glob.glob(os.path.join(DATA, "*.json")))
    if args:
        files = [f for f in files if os.path.splitext(os.path.basename(f))[0] in args]
    for f in files:
        with open(f) as fh:
            d = json.load(fh)
        if d.get("corners_smoothed") == stamp(str(d.get("discipline", "circuit"))) and "--force" not in sys.argv:
            print(f"{d['id']:24s} already smoothed")
            continue
        changed, r = process(d)
        print(f"{d['id']:24s} moved max {r['moved_max_m']:5.2f} m (mean {r['moved_mean_m']:.2f})  "
              f"tightest R {r['r_min_old']:5.1f} -> {r['r_min_new']:5.1f} m  "
              f"kink {r['kink_old']:.3f} -> {r['kink_new']:.3f}  "
              f"width step {r['width_step_old']:5.2f} -> {r['width_step_new']:4.2f} m "
              f"(narrowed <= {r['narrowed_max_m']:.1f})  "
              f"length {r['length_old']:.0f} -> {r['length_new']:.0f} m" + ("" if changed else "  (unchanged)"))
        if changed and not check:
            with open(f, "w") as fh:
                json.dump(d, fh, separators=(",", ":"))


if __name__ == "__main__":
    main()
