"""Turns the five maps Comfy Tatami makes of one picture into what the game's shaders take.
    python3 tools/pbr.py <folder with the maps> <prefix> <name> [--like assets/textures/old_albedo.png] [--size 2048] [--write]
reads  <prefix>basecolor*.png, normal*, height* (16 bit), roughness*, ao*
writes assets/textures/<name>_albedo.png, <name>_normal.png, <name>_orh.png (R occlusion,
G roughness, B height). Without --write it only reports.

* Tatami's normals may follow DirectX (Unreal: green points down the picture) or OpenGL (Godot:
  up). That is not believed but measured, against the height map, and turned if need be.
* --like: the new picture takes the old one's mean color and half of its contrast's difference, so
  that a texture can be exchanged without the island changing its color. (Not for a picture of many
  colors: leaves turned orange. There --bright 0.08 sets the mean brightness, linear, and leaves the rest.)
* It says how well the picture tiles: the step across its edges against the step between
  neighbors inside it (1.0: no seam at all).
"""
import argparse, glob, os, sys
import numpy as np
from PIL import Image

ap = argparse.ArgumentParser()
ap.add_argument("folder"); ap.add_argument("prefix"); ap.add_argument("name")
ap.add_argument("--like"); ap.add_argument("--bright", type=float, default=0.0); ap.add_argument("--size", type=int, default=2048); ap.add_argument("--write", action="store_true")
a = ap.parse_args()


def load(kind, gray):
    fs = sorted(glob.glob(os.path.join(a.folder, a.prefix + kind + "*.png")))
    if not fs:
        sys.exit("no %s%s*.png in %s" % (a.prefix, kind, a.folder))
    im = Image.open(fs[-1])
    x = np.asarray(im).astype(np.float64)
    x /= 65535.0 if x.max() > 255 or im.mode.startswith("I") else 255.0
    if x.ndim == 3:
        x = x[..., :3].mean(2) if gray else x[..., :3]
    print("%-10s %s %s mean %s" % (kind, os.path.basename(fs[-1]), im.size, np.round(x.reshape(-1, x.shape[-1] if x.ndim == 3 else 1).mean(0), 3)))
    return x


def fit(x):
    if x.shape[0] == a.size:
        return x
    chans = [x] if x.ndim == 2 else [x[..., i] for i in range(3)]
    out = [np.asarray(Image.fromarray(c.astype(np.float32)).resize((a.size, a.size), Image.LANCZOS)) for c in chans]
    return out[0] if x.ndim == 2 else np.stack(out, -1)


def seam(x):
    g = x if x.ndim == 2 else x.mean(2)
    return np.abs(g[0] - g[-1]).mean() / np.abs(np.diff(g, axis=0)).mean(), np.abs(g[:, 0] - g[:, -1]).mean() / np.abs(np.diff(g, axis=1)).mean()


col, nor, hei, rou, ao = (fit(load(k, g)) for k, g in (("basecolor", 0), ("normal", 0), ("height", 1), ("roughness", 1), ("ao", 1)))
for k, x in (("basecolor", col), ("normal", nor), ("height", hei)):
    print("seam %-10s top/bottom %.2f, left/right %.2f" % ((k,) + seam(x)))

# --- which way is green?
n = nor * 2.0 - 1.0
blur = lambda h: sum(np.roll(np.roll(h, i, 0), j, 1) for i in range(-2, 3) for j in range(-2, 3)) / 25.0
h = blur(hei)
gx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)).ravel(); gy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)).ravel()     # (y: down the picture)
cx = np.corrcoef(-gx, blur(n[..., 0]).ravel())[0, 1]; cy = np.corrcoef(gy, blur(n[..., 1]).ravel())[0, 1]
print("red against the height's slope: %.2f (must be positive); green: %.2f (positive: OpenGL, negative: DirectX)" % (cx, cy))
if cy < 0:
    n[..., 1] *= -1.0; print("green turned: it was DirectX")
if cx < 0:
    n[..., 0] *= -1.0; print("red turned as well (the height map has white for low, or red points left): LOOK AT THE RESULT")
# no lean over the whole picture (a rock face has none), and unit length
n[..., 0] -= n[..., 0].mean(); n[..., 1] -= n[..., 1].mean()
n[..., 2] = np.maximum(n[..., 2], 0.05); n /= np.linalg.norm(n, axis=2, keepdims=True)
print("mean tilt of the normals: %.1f degrees" % np.degrees(np.arccos(np.clip(n[..., 2], -1, 1))).mean())

lin = lambda c: np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)
srgb = lambda c: np.where(c <= 0.0031308, c * 12.92, 1.055 * np.maximum(c, 1e-9) ** (1 / 2.4) - 0.055)
if a.like:
    old = lin(np.asarray(Image.open(a.like).convert("RGB")).astype(np.float64) / 255.0); new = lin(col)
    om, nm = old.reshape(-1, 3).mean(0), new.reshape(-1, 3).mean(0)
    os_, ns = old.mean(2).std() / old.mean(), new.mean(2).std() / new.mean()
    k = (1.0 + os_ / ns) / 2.0
    print("color: new mean %s -> old mean %s; contrast new %.2f, old %.2f" % (np.round(nm, 3), np.round(om, 3), ns, os_))
    col = srgb(np.clip((1.0 + (new / nm - 1.0) * min(k, 1.4)) * om, 0.0, 1.0))
if a.bright:
    new = lin(col); m = new.mean(); print("brightness %.3f -> %.3f, its own colors and contrast" % (m, a.bright)); col = srgb(np.clip(new * a.bright / m, 0.0, 1.0))
# spread the height over the whole range
lo, hi = np.percentile(hei, [0.5, 99.5]); hei = np.clip((hei - lo) / max(hi - lo, 1e-6), 0, 1)
if a.write:
    o = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "assets", "textures", a.name)
    u8 = lambda x: (np.clip(x, 0, 1) * 255.0 + 0.5).astype(np.uint8)
    Image.fromarray(u8(col)).save(o + "_albedo.png", optimize=True)
    Image.fromarray(u8(n * 0.5 + 0.5)).save(o + "_normal.png", optimize=True)
    Image.fromarray(u8(np.stack([ao, rou, hei], -1))).save(o + "_orh.png", optimize=True)
    for s in ("_albedo", "_normal", "_orh"): print("wrote", o + s + ".png", os.path.getsize(o + s + ".png") // 1024, "KB")
