"""Build assets/map.bin: the topographic sheet under the flight.

Sources (open data): Terrarium elevation tiles (Mapzen / AWS Open Data,
derived from SRTM and other public DEMs). Water is taken from the same
model: rivers, reservoirs and docks are perfectly flat there.
The runway comes from the track file: meta.runway = [lat, lon, true heading,
length m, width m] of the take-off threshold.
The projection is the one tools/import_track.py wrote to assets/world.json.

    python3 tools/import_map.py DEM_DIR TRACK.json

Format, little-endian:
  "MAP1"
  u32 polylines; each: u8 kind (0 contour, 1 index contour, 2 water edge,
                       3 runway), u32 points, points * (f32 x, f32 y)
  water mask: u16 w, u16 h, f32 x0, f32 y0, f32 step, w*h bytes coverage
"""
import json, math, struct, sys
from pathlib import Path
import numpy as np
from PIL import Image
from scipy import ndimage
from skimage import measure

dem_dir = Path(sys.argv[1])
idx = json.loads((dem_dir / "index.json").read_text())
z, xs, ys = idx["z"], range(*idx["xs"]), range(*idx["ys"])
w = json.loads(Path("assets/world.json").read_text())

tiles = [[np.asarray(Image.open(dem_dir / f"{x}_{y}.png").convert("RGB"), np.float64)
          for x in xs] for y in ys]
a = np.vstack([np.hstack(r) for r in tiles])
elev = a[..., 0] * 256 + a[..., 1] + a[..., 2] / 256 - 32768

def latlon(row, col):
    n = 2 ** z * 256
    lon = (xs.start * 256 + col) / n * 360 - 180
    lat = math.degrees(math.atan(math.sinh(math.pi * (1 - 2 * (ys.start * 256 + row) / n))))
    return lat, lon

def world(lat, lon):
    return (w["x_mid"] + (lon * w["k"] - w["cx"]) * w["scale"],
            w["y_mid"] - (lat - w["cy"]) * w["scale"])

def to_world(path):
    return [world(*latlon(r, c)) for r, c in path]

lines = []
smooth = ndimage.gaussian_filter(elev, 2.0)
for level in range(int(smooth.min() // 5 + 1) * 5, int(smooth.max()) + 1, 5):
    for c in measure.find_contours(smooth, level):
        c = measure.approximate_polygon(c, 0.35)
        if len(c) >= 3:
            lines.append((1 if level % 25 == 0 else 0, to_world(c)))

# Water: cells where the model is flat to the centimetre over a 5 x 5 window.
flat = (ndimage.maximum_filter(elev, 5) - ndimage.minimum_filter(elev, 5)) < 0.05
water = flat
lab, n = ndimage.label(water)
sizes = ndimage.sum(water, lab, range(1, n + 1))
water = np.isin(lab, 1 + np.nonzero(sizes >= 400)[0])
wsmooth = ndimage.gaussian_filter(water.astype(float), 1.0)
for c in measure.find_contours(wsmooth, 0.5):
    c = measure.approximate_polygon(c, 0.3)
    if len(c) >= 3:
        lines.append((2, to_world(c)))

lat0, lon0, hdg, length, width = json.loads(Path(sys.argv[2]).read_text())["meta"]["runway"]
def offset(lat, lon, north_m, east_m):
    return (lat + north_m / 111320.0,
            lon + east_m / (111320.0 * math.cos(math.radians(lat))))
dn, de = math.cos(math.radians(hdg)), math.sin(math.radians(hdg))
far = offset(lat0, lon0, dn * length, de * length)
corners = []
for (la, lo) in [(lat0, lon0), far]:
    for s in (-1, 1):
        corners.append(offset(la, lo, -de * s * width / 2, dn * s * width / 2))
rw = [world(*corners[i]) for i in (0, 1, 3, 2, 0)]
lines.append((3, rw))

# Water mask resampled on the world grid, 1 world pixel per cell.
pts = np.array([p for k, l in lines if k == 2 for p in l])
corner_a, corner_b = world(*latlon(0, 0)), world(*latlon(*elev.shape))
x0, y0 = corner_a
W = int(corner_b[0] - x0); H = int(corner_b[1] - y0)
gx, gy = np.meshgrid(np.arange(W) + 0.5 + x0, np.arange(H) + 0.5 + y0)
lon = (w["cx"] + (gx - w["x_mid"]) / w["scale"]) / w["k"]
lat = w["cy"] - (gy - w["y_mid"]) / w["scale"]
nn = 2 ** z * 256
col = (lon + 180) / 360 * nn - xs.start * 256
row = (1 - np.arcsinh(np.tan(np.radians(lat))) / math.pi) / 2 * nn - ys.start * 256
mask = ndimage.map_coordinates(wsmooth, [row, col], order=1, mode="nearest")
mask = (np.clip(mask, 0, 1) * 255).astype(np.uint8)

out = bytearray(b"MAP1") + struct.pack("<I", len(lines))
for kind, l in lines:
    out += struct.pack("<BI", kind, len(l))
    out += np.asarray(l, "<f4").tobytes()
out += struct.pack("<HHfff", W, H, x0, y0, 1.0) + mask.tobytes()
Path("assets/map.bin").write_bytes(out)

# Elevation on the world grid, 2 world pixels per cell, decimetres (u16),
# for the woven sheet of the second work (src/loom.adb).
gx2, gy2 = np.meshgrid(np.arange(0, W, 2) + 1.0 + x0, np.arange(0, H, 2) + 1.0 + y0)
lon2 = (w["cx"] + (gx2 - w["x_mid"]) / w["scale"]) / w["k"]
lat2 = w["cy"] - (gy2 - w["y_mid"]) / w["scale"]
col2 = (lon2 + 180) / 360 * nn - xs.start * 256
row2 = (1 - np.arcsinh(np.tan(np.radians(lat2))) / math.pi) / 2 * nn - ys.start * 256
e2 = ndimage.map_coordinates(smooth, [row2, col2], order=1, mode="nearest")
dm = np.clip(np.round(e2 * 10), 0, 65535).astype("<u2")
Path("assets/elev.bin").write_bytes(
    b"ELV1" + struct.pack("<HHfff", dm.shape[1], dm.shape[0], x0, y0, 2.0) + dm.tobytes())
print("elevation grid", dm.shape, "range m", dm.min() / 10, dm.max() / 10)
print("polylines", len(lines), "points", sum(len(l) for _, l in lines),
      "mask", W, H, "bytes", len(out))
print("runway world", [tuple(round(v, 1) for v in p) for p in rw[:4]])
