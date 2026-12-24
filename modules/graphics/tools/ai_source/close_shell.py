"""Closes the holes and slots in an AI car shell and makes it one solid skin.

    python close_shell.py <in.glb> <out.glb> [close_cm=6] [grid=420]

TripoSG shells can come out with rows of slot-shaped holes where the surface
is thin (bonnets, doors, the side the photo never showed), and with deep dark
pockets where a vent is. From above those read as a cheese-grater body. This
fills them: the shell is turned into voxels, every gap narrower than about
close_cm (in real car centimetres, taking the car as 4.6 m long) is closed
(dilate, fill the inside, erode back), and a smooth surface is drawn round the
solid. Big openings, such as the wheel arches, keep their shape.

Run it on the raw TripoSG mesh, then decimate.py as usual.
Needs numpy, scipy, scikit-image and trimesh (the TripoSG venv has them).
"""
import os
import sys
import numpy as np
import trimesh
from scipy import ndimage
from skimage import measure

src, dst = sys.argv[1], sys.argv[2]
close_cm = float(sys.argv[3]) if len(sys.argv) > 3 else 6.0
grid = int(sys.argv[4]) if len(sys.argv) > 4 else 420

m = trimesh.load(src, force="mesh")
lo, hi = m.bounds
ext = hi - lo
pitch = ext.max() / grid
# radius in voxels: close_cm of a ~4.6 m car
r = max(1, int(round(close_cm / 460.0 * grid / 2)))
pad = r + 3
dims = np.ceil(ext / pitch).astype(int) + 2 * pad + 1
origin = lo - pad * pitch

# 1. Surface voxels: sample points densely on every face.
pts, _ = trimesh.sample.sample_surface_even(m, int(m.area / (pitch * 0.5) ** 2), radius=None)
pts = np.vstack([pts, m.vertices])
idx = np.floor((pts - origin) / pitch).astype(int)
idx = np.clip(idx, 0, dims - 1)
vox = np.zeros(dims, bool)
vox[idx[:, 0], idx[:, 1], idx[:, 2]] = True

# 2. Close: dilate, fill everything the outside can't reach, erode back.
ball = ndimage.generate_binary_structure(3, 1)
dil = ndimage.binary_dilation(vox, ball, iterations=r)
outside = ndimage.label(~dil)[0]
border = np.unique(np.concatenate([outside[0].ravel(), outside[-1].ravel(), outside[:, 0].ravel(),
                                   outside[:, -1].ravel(), outside[:, :, 0].ravel(), outside[:, :, -1].ravel()]))
border = border[border > 0]
solid = ~np.isin(outside, border)
solid = ndimage.binary_erosion(solid, ball, iterations=r)

# 2b. Cap what is still open as seen from above and from the sides: where the
# outer envelope seen from that direction has a pit narrower than about
# 2 * close_cm (a lattice of slots, a vent you'd see straight into), put a
# skin over it at the height of the pit's rim, and thicken the skin everywhere. The game looks down on the
# cars, so this is what shows. The source is in glTF space: axis 1 is up,
# and the car's width runs along whichever of x and z is shorter.
k = 4 * r + 1
skin = 2 * r + 2
side = 0 if ext[0] < ext[2] else 2
for axis, sign in ((1, 1), (side, 1), (side, -1)):
    s = solid if sign > 0 else np.flip(solid, axis)
    n_ax = s.shape[axis]
    has = s.any(axis=axis)
    # index of the outermost filled voxel along the axis (from the high end)
    top = n_ax - 1 - np.argmax(np.flip(s, axis), axis=axis)
    top = np.where(has, top, -1)
    capped = ndimage.grey_closing(top, size=(k, k))
    capped = np.where(ndimage.binary_closing(has, np.ones((k, k)), border_value=0) | has, capped, -1)
    # every column gets a skin at least `skin` voxels thick under the capped
    # envelope: the AI's surface is often only a voxel or two thick and would
    # otherwise break up into slots again when the surface is smoothed
    rise = capped >= 0
    if not rise.any():
        continue
    coords = np.arange(n_ax).reshape([-1 if a == axis else 1 for a in range(3)])
    cap3 = np.expand_dims(capped, axis)
    rise3 = np.expand_dims(rise, axis)
    add = rise3 & (coords <= cap3) & (coords > cap3 - skin)
    s = s | add
    solid = s if sign > 0 else np.flip(s, axis)
# keep the biggest solid piece
lab, n = ndimage.label(solid)
if n > 1:
    sizes = ndimage.sum(solid, lab, range(1, n + 1))
    solid = lab == (np.argmax(sizes) + 1)

# 3. Smooth surface round the solid.
solid = np.ascontiguousarray(solid)
# A signed distance field (not the 0/1 voxels) so the surface has no stair steps.
sdf = (ndimage.distance_transform_edt(~solid) - ndimage.distance_transform_edt(solid)).astype(np.float32)
field = ndimage.gaussian_filter(sdf, 1.5)
v, f, _, _ = measure.marching_cubes(field, 0.0)
v = v * pitch + origin
out = trimesh.Trimesh(v, f[:, ::-1], process=True)
# Taubin smoothing (keeps volume) irons out the faint voxel terraces left on flat
# roofs and bonnets, which read as contour rings from above.
trimesh.smoothing.filter_taubin(out, lamb=0.5, nu=-0.53, iterations=int(os.environ.get("CS_SMOOTH", "30")))
out.export(dst)
print("closed: r=%d voxels, %d faces, euler %d -> %d" % (r, len(out.faces), m.euler_number, out.euler_number))
