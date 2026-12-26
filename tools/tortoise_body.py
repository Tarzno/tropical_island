"""The skin of the Aldabra giant tortoises: neck and head, legs, body and tail in one mesh that bends
over a skeleton, with real relief (plates, folds, grain) and its maps. Written as
assets/models/tortoise_body.glb, assets/textures/tortoise_skin_normal.png and _mask.png (R tone, very
dark in the mouth and nostrils; G seams and creases, where dust sits; B horn: beak, claws, plates).
    python3 tools/tortoise_body.py          (numpy and Pillow; under a minute)

After the living animal: the front of the forelegs is covered with rounded plates of 2 to 4 cm that shrink
to grain toward the shoulder and the back; the hind legs carry smaller ones; the neck is finely
grained and lies in folds that run around it, deepest where it enters the shell; the head has large
smooth plates on the snout, smaller ones on the crown, a horny beak, and a round eardrum behind the jaw.
Five claws in front, four behind.

Axes here: x to its right, y forward, z up, meters, standing on z = 0 (written for the game as x, z, -y).
Joints as in scripts/island_life.gd (T_UPPER, T_LOWER, T_FOOT). Every part is a tube: u runs around it from
the underside, v along it; each has a tile of the atlas."""
import json, os, struct
from concurrent.futures import ProcessPoolExecutor
import numpy as np
from PIL import Image
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
AW, AH, PAD = 4096, 2048, 8
#        tile x, y, w, h        mesh rows, columns
PARTS = {"neck": ((0, 0, 2048, 2048), 180, 112), "fore": ((2048, 0, 1024, 1024), 96, 88), "hind": ((3072, 0, 1024, 1024), 88, 80),
         "body": ((2048, 1024, 1024, 1024), 40, 64), "tail": ((3072, 1024, 512, 768), 40, 28), "claw": ((3584, 1024, 256, 256), 12, 14)}
NZ = .30                 # height of the root of the neck
BONES = {"TortBody": (0, 0, 0), "TortNeck1": (0, .42, NZ), "TortNeck2": (0, .535, NZ), "TortNeck3": (0, .65, NZ), "TortHead": (0, .765, NZ), "TortTail": (0, -.44, .285)}
for _n, _x, _y in (("FL", -.25, .3), ("FR", .25, .3), ("BL", -.24, -.3), ("BR", .24, -.3)):
    BONES["TortLeg" + _n] = (_x, _y, .36); BONES["TortShin" + _n] = (_x, _y, .19); BONES["TortFoot" + _n] = (_x, _y, .045)
BI = {n: i for i, n in enumerate(BONES)}
HY, HZ = .765, NZ       # where the head begins


def ss(a, b, x):
    t = np.clip((x - a) / (b - a), 0.0, 1.0)
    return t * t * (3 - 2 * t)


def bell(d, w): return np.exp(-(d / w) ** 2)


class Noise:
    """Smooth value noise in space, -1 .. 1."""
    def __init__(self, seed): self.g = np.random.default_rng(seed).uniform(-1, 1, (64, 64, 64)).astype(np.float32)

    def __call__(self, P, f, off=0.0):
        q = P * f + 31.7 + off; i = np.floor(q).astype(int); t = q - i; t = t * t * (3 - 2 * t); i &= 63; j = (i + 1) & 63; g = self.g
        x0, y0, z0 = i[..., 0], i[..., 1], i[..., 2]; x1, y1, z1 = j[..., 0], j[..., 1], j[..., 2]; a, b, c = t[..., 0], t[..., 1], t[..., 2]
        l = lambda p, q, w: p + (q - p) * w
        return l(l(l(g[x0, y0, z0], g[x1, y0, z0], a), l(g[x0, y1, z0], g[x1, y1, z0], a), b), l(l(g[x0, y0, z1], g[x1, y0, z1], a), l(g[x0, y1, z1], g[x1, y1, z1], a), b), c)


# ------------------------------------------------------------------ shapes
def smooth(a, n):
    k = np.hanning(2 * n + 3)[1:-1]; k /= k.sum()
    return np.convolve(np.pad(a, n, mode="edge"), k, "valid")


def by_length(rows):
    """Rows of a profile resampled so that v runs evenly along the outside."""
    d = np.hypot(np.gradient(rows[:, 0]), np.gradient(rows[:, 1])); s = np.concatenate([[0], np.cumsum((d[1:] + d[:-1]) / 2)]); s /= s[-1]
    t = np.linspace(0, 1, 4000)
    return np.stack([np.interp(t, s, rows[:, i]) for i in range(rows.shape[1])], -1)


def neck_profile():
    #      y (from the head's joint), half width, up, down, middle
    T = np.array([(-.425, .140, .080, .092, -.018), (-.36, .124, .078, .093, -.012), (-.30, .102, .076, .092, -.006), (-.22, .083, .073, .085, -.002), (-.12, .071, .068, .076, 0),
                  (-.04, .063, .062, .067, .002), (.0, .066, .064, .064, .005), (.05, .077, .070, .066, .006), (.09, .077, .071, .064, .006), (.13, .067, .066, .057, .003), (.17, .053, .056, .049, -.002), (.198, .041, .046, .041, -.008)])
    y = np.linspace(T[0, 0], T[-1, 0], 1500); c = [smooth(np.interp(y, T[:, 0], T[:, k]), 50) for k in range(1, 5)]
    # the blunt end of the snout
    a = np.linspace(0, np.pi / 2, 400)[1:]; f = np.maximum(np.cos(a), 0) ** .62
    y = np.concatenate([y, y[-1] + .030 * np.sin(a)]); c = [np.concatenate([q, q[-1] * (f if i < 3 else 1 + 0 * f)]) for i, q in enumerate(c)]
    return by_length(np.stack([y, c[0], c[1], c[2], c[3]], -1))


def leg_profile(fore):
    #      z, radius sideways, radius fore and aft, how far forward the middle lies
    T = np.array([(.41, .066, .080, -.01), (.38, .084, .088, 0), (.34, .096, .092, .004), (.28, .092, .080, .004), (.20, .087, .077, .0), (.13, .083, .074, .002), (.07, .082, .076, .006), (.02, .087, .084, .010), (-.008, .087, .086, .011)]
                 if fore else [(.41, .066, .085, .02), (.38, .084, .096, .008), (.34, .098, .102, 0), (.28, .096, .096, 0), (.20, .088, .089, .002), (.13, .081, .083, .002), (.07, .080, .084, .006), (.02, .086, .092, .010), (-.008, .086, .093, .011)])[::1]
    z = np.linspace(T[0, 0], T[-1, 0], 1200); c = [smooth(np.interp(-z, -T[:, 0], T[:, k]), 60) for k in range(1, 4)]
    a = np.linspace(0, np.pi / 2, 300)[1:]; f = np.maximum(np.cos(a), 0) ** .8
    r = np.linspace(1, 0, 200)[1:]                      # the sole: a rounded edge, then flat to the middle
    e = .84 + .16 * f
    z = np.concatenate([z, z[-1] - .022 * np.sin(a), 0 * r + z[-1] - .022]); s = np.concatenate([e, r * .84])
    c = [np.concatenate([q, q[-1] * (s if i < 2 else 1 + 0 * s)]) for i, q in enumerate(c)]
    return by_length(np.stack([z, c[0], c[1], c[2]], -1))


PROF = {"neck": neck_profile(), "fore": leg_profile(True), "hind": leg_profile(False)}


def shape(part, U, V):
    a = 2 * np.pi * U; sx = np.sin(a); cz = -np.cos(a); t = np.linspace(0, 1, 4000)
    if part in PROF: R = PROF[part]; g = lambda k: np.interp(V, t, R[:, k])
    if part == "neck":
        # rounded section, a little boxy on the head (flat cheeks, flat crown)
        y = g(0); box = 1 - .22 * ss(-.02, .06, y) * ss(.225, .19, y); m = np.maximum(np.abs(sx) ** (2 / box) + np.abs(cz) ** (2 / box), 1e-9) ** (-box / 2)
        return np.stack([g(1) * sx * m, HY + y, HZ + g(4) + np.where(cz > 0, g(2), g(3)) * cz * m], -1)
    if part in ("fore", "hind"):          # u from the back of the leg round by its outer side (the right leg)
        x0, y0, _ = BONES["TortLegFR" if part == "fore" else "TortLegBR"]
        return np.stack([x0 - .5 * np.maximum(g(0) - .28, 0) + g(1) * sx, y0 + g(3) + g(2) * cz, g(0)], -1)
    if part == "body":
        b = np.pi * (.004 + .992 * V); z = np.sin(b) * cz
        return np.stack([.36 * np.sin(b) * sx, .02 + .475 * np.cos(b), .31 + np.where(z > 0, .125, .1) * z], -1)
    if part == "tail":
        r = np.interp(V, [0, .3, .7, .93, 1], [.050, .038, .022, .012, .0005]); d = .205 * V
        return np.stack([r * 1.08 * sx, -.43 - d, .285 - .55 * d - 1.0 * d * d + r * cz], -1)
    r = np.maximum(1 - V ** 2.3, 0) ** .62 * .0135          # claw: along y, bent down, in its own frame
    return np.stack([r * sx * 1.05, -.012 + .056 * V, r * .8 * cz - .016 * V ** 2], -1)


def frame(P):
    du = np.concatenate([P[:, -1:], P, P[:, :1]], 1); du = (du[:, 2:] - du[:, :-2]) / 2; dv = np.gradient(P, axis=0)
    return du, dv


def unit(a): return a / np.maximum(np.linalg.norm(a, axis=-1, keepdims=True), 1e-12)


def normals(du, dv, P, part):
    n = np.cross(du, dv); l = np.linalg.norm(n, axis=-1, keepdims=True)
    # (at the closed ends the rows shrink to a point: take the normal of the row before)
    bad = l[..., 0].mean(1) < 1e-3 * np.median(l); idx = np.arange(len(P)); good = idx[~bad]
    n = n[good[np.clip(np.searchsorted(good, idx), 0, len(good) - 1)]] if part != "body" else n
    n = unit(n); c = P.mean((0, 1)) if part in ("body", "claw") else P.mean(1, keepdims=True)
    return n * np.sign(np.median(np.sum(n * (P - c), -1)))


# ------------------------------------------------------------------ plates
def cells(R, gu, gv, rng, fixed=(), rounds=2):
    """Plates of the wanted radius R (m) at every texel; gu, gv: meters per texel. Returns the plate's number,
    the distance to its edge (m), and its radius. Wraps around in u."""
    H, W = R.shape; free = np.ones((H, W), bool); sy, sx = [], []
    def window(y, x, r):
        hy = min(int(r / gv[y, x]) + 1, H); hx = min(int(r / max(gu[y, x], 1e-6)) + 1, W // 2 - 1)
        return slice(max(y - hy, 0), min(y + hy + 1, H)), np.arange(x - hx, x + hx + 1)
    def put(y, x):
        a, b = window(y, x, 1.62 * R[y, x]); d = ((np.arange(a.start, a.stop) - y)[:, None] * gv[y, x]) ** 2 + ((b - x)[None] * gu[y, x]) ** 2
        w = b % W; free[a.start:a.stop, w] = free[a.start:a.stop, w] & (d > (1.62 * R[y, x]) ** 2); sy.append(y); sx.append(x)
    for y, x in fixed: put(int(y), int(x) % W)
    while True:
        c = np.flatnonzero(free)
        if len(c) == 0: break
        # (large plates first, so that they are not crowded out)
        p = rng.choice(c, min(len(c), max(200, len(c) // 60)), replace=False); p = p[np.argsort(-R.flat[p] * rng.uniform(.7, 1.3, len(p)))]
        for q in p:
            if free.flat[q]: put(q // W, q % W)
    S = np.stack([np.array(sy, float), np.array(sx, float)], -1); nf = len(fixed)
    for it in range(rounds + 1):
        d1 = np.full((H, W), 9.0, np.float32); d2 = d1.copy(); i1 = np.zeros((H, W), np.int32); i2 = i1.copy()
        for k, (y, x) in enumerate(S):
            yi = min(max(int(y), 0), H - 1); xi = int(x) % W; a, b = window(yi, xi, 3.0 * R[yi, xi]); w = b % W
            col = slice(b[0], b[-1] + 1) if b[0] >= 0 and b[-1] < W else w
            gy = gv[yi, xi]; gx = max(gu[yi, xi], 1e-6)
            d = (((np.arange(a.start, a.stop) - y)[:, None] * gy) ** 2 + ((b - xi - (x - int(x)))[None] * gx) ** 2).astype(np.float32)
            D1 = d1[a, col]; D2 = d2[a, col]; I1 = i1[a, col]; I2 = i2[a, col]; f = d < D1; s = ~f & (d < D2)
            d2[a, col] = np.where(f, D1, np.where(s, d, D2)); i2[a, col] = np.where(f, I1, np.where(s, k, I2))
            d1[a, col] = np.where(f, d, D1); i1[a, col] = np.where(f, k, I1)
        if it == rounds: break
        n = np.maximum(np.bincount(i1.ravel(), minlength=len(S)), 1); Y, X = np.mgrid[0:H, 0:W]; dx = (X - S[i1, 1] + W / 2) % W - W / 2
        my = np.bincount(i1.ravel(), Y.ravel(), len(S)) / n; mx = S[:, 1] + np.bincount(i1.ravel(), dx.ravel(), len(S)) / n
        S[nf:, 0] = my[nf:]; S[nf:, 1] = mx[nf:] % W
    A = S[i1]; B = S[i2]; dx = (A[..., 1] - B[..., 1] + W / 2) % W - W / 2; sep = np.hypot((A[..., 0] - B[..., 0]) * gv, dx * gu)
    ry = np.clip(S[:, 0].astype(int), 0, H - 1); rx = S[:, 1].astype(int) % W
    return i1, np.clip((d2 - d1) / (2 * np.maximum(sep, 1e-4)), 0, None), R[ry, rx][i1]


def folds(n, P, along, wave, seed, wander=1.3):
    """Folds across `along` (m): 0 in the creases, 1 on the round of a fold; they fork and run out."""
    ph = along / wave + wander * n(P, 11, seed) + .45 * n(P, 31, seed + 5)
    return np.abs(np.sin(np.pi * ph)) ** .62


def relief(part, P, gu, gv, rng, n):
    """Height (m) over the smooth shape, and the three masks."""
    H, W = P.shape[:2]; x, y, z = P[..., 0], P[..., 1], P[..., 2]; zero = np.zeros((H, W)); horn = zero.copy(); dark = zero.copy(); tone = zero.copy(); fixed = []
    grain = .5 * n(P, 420) + .5 * n(P, 800, 3)
    if part == "neck":
        q = y - HY; d = z - HZ; side = np.abs(x)
        head = ss(-.03, .05, q); top = ss(-.01, .04, d)
        eye_a, eye_b = q - .146, d - .019 - .10 * (q - .146); eye = np.hypot(eye_a, eye_b * 1.35); eye = np.where(d > -.04, eye, 9.0)
        lip = -.0215 - .05 * (q - .2) - .010 * ss(.19, .13, q) + .006 * bell(q - .096, .014) - .006 * ss(.205, .226, q)       # height of the gape
        beak = ss(.168, .184, q - .25 * np.abs(d - lip)) * ss(.034, .022, np.abs(d - lip)) * (d < .012)
        R = .0021 + .0016 * ss(-.14, -.02, q) + head * (.0014 + top * .0042 * ss(-.01, .07, q)) + .0060 * top * ss(.10, .165, q)
        R = R * (1 - .55 * bell(eye - .02, .011)); R = np.where(q > .175, np.maximum(R, .006), R)
        for a, b in ((.198, .0115), (.198, -.0115), (.166, .0), (.142, .016), (.142, -.016), (.118, .0)):      # the large plates of the snout, in pairs
            c = np.argmin(np.where(d > .01, (q - a) ** 2 + (x - b) ** 2, 9)); fixed.append((c // W, c % W))
        plate = head * (.35 + .65 * top)
        ID, b, r = cells(R, gu, gv, rng, fixed)
        base = ss(-.14, -.38, q); f = folds(n, P, q + .25 * d * ss(-.1, -.3, q), .0125 + .010 * base, 0); f2 = folds(n, P, q * .75 + (d + side) * .75, .021, 20, 1.8); f3 = folds(n, P, q * .75 - (d - side) * .75, .024, 40, 1.8)
        slack = (.0005 + .0012 * ss(.02, -.10, q) + .0052 * base) * (1 + .5 * ss(.02, -.05, d)) * (1 - ss(.0, .05, q))
        h = slack * (f - .6) + .45 * slack * (f2 - .6) + .4 * slack * (f3 - .6) + .003 * base * n(P, 14, 9)
        # cheeks and throat: finer creases
        cheek = head * (1 - top) * ss(.14, .08, q); f4 = folds(n, P, d + .5 * q, .010, 60, 1.6); h += .0007 * cheek * (f4 - .6)
        crease = np.clip(slack / .0018, 0, 1) * (.75 * (1 - f) ** 2 + .35 * (1 - f2) ** 3 + .35 * (1 - f3) ** 3) + .35 * cheek * (1 - f4) ** 2
        # features
        almond = np.hypot(eye_a / .0150, (eye_b) / np.where(eye_b > 0, .0098, .0088)); inside = ss(1.06, .92, almond); lid = bell(almond - 1.30, .26) * (almond > .9)
        ring = np.cos(almond * 17 + 2 * n(P, 60)) * bell(almond - 1.75, .5)
        h = h - .011 * inside + .0036 * lid + .0004 * ring + .0042 * bell(eye_a + .002, .021) * bell(eye_b - .019, .0085) - .0030 * bell(eye_a - .030, .014) * bell(eye_b + .003, .014)
        dark += .8 * inside + .25 * bell(almond - 1.04, .10)
        jaw = ss(.088, .102, q); gape = np.abs(d - lip); h = h + jaw * (-.0036 * bell(gape, .0017) + .0021 * bell(d - lip - .005, .0045) - .0008 * ss(0, -.004, d - lip))
        h = h - .0025 * bell(q - .094, .007) * bell(d - lip, .008)                                   # the corner of the mouth
        dark += .85 * jaw * bell(gape, .0014)
        nose = np.hypot((side - .0105) / .0036, (d - .0125 + .35 * (side - .0105)) / .0050) + 99 * (q < .2); h = h - .0055 * ss(1.15, .5, nose) + .0011 * bell(nose - 1.5, .4); dark += ss(1.05, .65, nose)
        ear = np.hypot(q - .040, d - .002) + 9 * (side < .03); drum = ss(.0145, .0115, ear); h = h - .0016 * drum + .0014 * bell(ear - .0155, .003)
        h += .0045 * bell(q - .066, .024) * bell(d + .020, .02) * (side > .03)                        # the muscle of the jaw
        horn += np.clip(beak, 0, 1); plate = plate * (1 - np.clip(beak + inside + lid * .7 + drum, 0, 1)); cush = .0004 + .00105 * plate; hornp = .75 * plate * top
        h += .0002 * beak * n(np.stack([x * 6, y * 1.0, z * .4], -1), 90)
        fine = np.clip(1 - beak - inside - .6 * drum, 0, 1)
    elif part in ("fore", "hind"):
        fore = part == "fore"; x0, y0, _ = BONES["TortLegFR" if fore else "TortLegBR"]; cx = (x - x0); cy = (y - y0 - .006); a = np.arctan2(cx, cy)      # 0 in front, + outside
        face = ss(1.75, .75, np.abs(a - (.35 if fore else .55))); low = ss(.02, .0, z)
        if fore: R = .0026 + face * (.0040 * ss(.42, .32, z) + .0072 * ss(.31, .18, z)) + .0020 * ss(.30, .15, z); R = R * (1 - .30 * face * ss(.05, .01, z)) * (1 + .22 * n(P, 20, 4) * face)
        else: R = .0028 + face * .0046 * ss(.26, .12, z) + .0026 * ss(.22, .05, z); R = R * (1 + .2 * n(P, 20, 4))
        ID, b, r = cells(R, gu, gv, rng)
        loose = ss(.27, .40, z) + (1 - face) * (.55 * bell(z - .19, .055) + .25) + (.35 * bell(z - .06, .03) if fore else .55 * ss(.12, .2, z)); loose = loose * ss(.0, .04, z)
        f = folds(n, P, z + .22 * cy * (1 if fore else -1), .020, 0); f2 = folds(n, P, z * .7 + a * .05, .025, 20, 1.7)
        slack = .0036 * np.clip(loose, 0, 1.2); h = slack * (f - .6) + .5 * slack * (f2 - .6) + .0022 * n(P, 17, 9); crease = np.clip(slack / .0025, 0, 1) * (.8 * (1 - f) ** 2 + .4 * (1 - f2) ** 3)
        plate = ss(.0045, .0085, r); cush = .0006 + (.0027 if fore else .0016) * plate; hornp = .85 * plate
        # a pad of skin at the root of every claw, a furrow between
        for c in claws(fore): k = np.arctan2(c[0], c[1]); h += .0075 * bell(np.angle(np.exp(1j * (a - k))) * .085, .0125) * bell(z - .012, .017)
        fine = 1 - low; h *= 1 - .7 * low; crease *= 1 - low
    elif part == "claw":
        s = n(np.stack([x * 5, y * .5, z * 5], -1), 120); horn += 1; tone = .5 * s + .55 * ss(.012, .045, y) - .2
        return .00035 * s, np.clip(.5 + .3 * tone, 0, 1), .35 * ss(.006, -.004, y), horn
    else:
        tail = part == "tail"; R = (.0030 + .0022 * ss(-.45, -.6, y)) if tail else .0052 + zero
        ID, b, r = cells(R, gu, gv, rng)
        along = y if tail else np.hypot(x, z - .3) + .4 * np.abs(y); f = folds(n, P, along, .017 if tail else .030, 0); slack = .0012 if tail else .0060; h = slack * (f - .6) + (0 if tail else .004) * n(P, 12, 9); crease = .7 * (1 - f) ** 2
        plate = zero + (.5 if tail else 0); cush = .0008 + zero; hornp = .3 * plate; fine = 1 + zero
        if tail: spur = ss(-.600, -.618, y); horn += spur; fine = 1 - spur; crease *= fine
    t = np.clip(b / (.62 * r), 0, 1); own = rng.uniform(-1, 1, ID.max() + 1)[ID]; own2 = rng.uniform(-1, 1, ID.max() + 1)[ID]
    h = h + fine * cush * ((1 - (1 - t) ** 2.6) * (1 + .3 * own2) - .7) + .00010 * grain * (1 - .4 * plate) * (1 + fine)
    # old plates carry faint rings
    h = h + .00005 * plate * fine * np.sin(np.clip(b, 0, .02) * 2 * np.pi / .0022 + own * 3) * ss(.05, .3, t)
    gap = .0005 + .13 * r * (.55 + .45 * plate); seam = np.exp(-(b / gap) ** 2) * fine
    tone = tone + .10 * own * (.4 + .6 * plate) + .10 * n(P, 13, 7) + .07 * n(P, 45, 8) + .05 * grain + .06 * plate * t
    R_ = np.clip(.5 + tone, .22, 1) * (1 - np.clip(dark, 0, 1)); G_ = np.clip(seam * (.45 + .4 * plate) + .8 * np.clip(crease, 0, 1), 0, 1) * (1 - np.clip(dark, 0, 1))
    return h, R_, G_, np.clip(horn + hornp * fine * ss(.05, .35, t), 0, 1)


def claws(fore):
    """Roots of the claws from the middle of the right foot: x, y, height."""
    a = np.radians([-46, -20, 5, 31, 58] if fore else [-40, -11, 18, 47]); rx, ry = (.081, .079) if fore else (.080, .086)
    return [(rx * np.sin(k), ry * np.cos(k) + .011, .004) for k in a]


# ------------------------------------------------------------------ one part: its maps and its mesh
def make(part):
    (tx, ty, tw, th), nv, nu = PARTS[part]; W, H = tw - 2 * PAD, th - 2 * PAD; seed = 100 + list(PARTS).index(part); rng = np.random.default_rng(seed); n = Noise(seed)
    U, V = np.meshgrid(np.arange(W) / W, np.arange(H) / (H - 1)); P = shape(part, U, V); du, dv = frame(P); N = normals(du, dv, P, part)
    gu = np.linalg.norm(du, axis=-1); gv = np.linalg.norm(dv, axis=-1); h, *M = relief(part, P, gu, np.maximum(gv, 1e-6), rng, n)
    # the mesh takes what relief it can carry (h, averaged over its cells); the map holds the rest
    vi = np.linspace(0, H - 1, nv); ui = np.arange(nu) * W / nu; k = max(1, int(W / nu / 2)); kv = max(1, int(H / nv / 2)); hm = np.zeros((nv, nu)); hw = np.concatenate([h[:, -k:], h, h[:, :k + 1]], 1)
    C = np.pad(np.cumsum(np.cumsum(hw, 0), 1), ((1, 0), (1, 0)))
    for i, a in enumerate(vi):
        a0 = max(int(a) - kv, 0); a1 = min(int(a) + kv + 1, H); b0 = ui.astype(int); b1 = b0 + 2 * k + 1; hm[i] = (C[a1, b1] - C[a0, b1] - C[a1, b0] + C[a0, b0]) / ((a1 - a0) * (b1 - b0))
    mu, mv = np.meshgrid(np.arange(nu) / nu, vi / (H - 1)); Q0 = shape(part, mu, mv); e = frame(Q0); Q = Q0 + normals(*e, Q0, part) * hm[..., None]
    e = frame(Q); QN = normals(*e, Q, part); QT = unit(e[0] - QN * np.sum(e[0] * QN, -1, keepdims=True))
    bad = np.linalg.norm(e[0], axis=-1) < 1e-5
    if bad.any(): ang = 2 * np.pi * mu; alt = np.stack([np.cos(ang), 0 * ang, 0 * ang], -1); QT = np.where(bad[..., None], unit(alt - QN * np.sum(alt * QN, -1, keepdims=True)), QT)
    F = P + N * h[..., None]; FN = normals(*frame(F), F, part)
    # interpolated as on screen: row by row, column by column
    def up(A):
        a = np.arange(H) * (nv - 1) / (H - 1); i = np.minimum(a.astype(int), nv - 2); f = (a - i)[:, None, None]; A = A[i] * (1 - f) + A[i + 1] * f
        b = np.arange(W) * nu / W; j = b.astype(int); f = (b - j)[None, :, None]; return A[:, j] * (1 - f) + A[:, (j + 1) % nu] * f
    n1 = unit(up(QN)); t1 = up(QT); t1 = unit(t1 - n1 * np.sum(t1 * n1, -1, keepdims=True)); b1 = np.cross(n1, t1)
    X = np.stack([np.sum(FN * t1, -1), np.sum(FN * b1, -1), np.maximum(np.sum(FN * n1, -1), .15)], -1); X = unit(X)
    out = np.concatenate([np.clip((X * .5 + .5) * 255 + rng.uniform(-.5, .5, X.shape), 0, 255), np.stack(M, -1) * 255], -1).round().astype(np.uint8)
    out = np.pad(np.concatenate([out[:, -PAD:], out, out[:, :PAD]], 1), ((PAD, PAD), (0, 0), (0, 0)), mode="edge")
    # vertices, the first column again at the end
    w = lambda A: np.concatenate([A, A[:, :1]], 1); uv = np.stack(np.meshgrid((tx + PAD + np.arange(nu + 1) * W / nu + .5) / AW, (ty + PAD + vi + .5) / AH), -1)
    I = np.arange(nv * (nu + 1)).reshape(nv, nu + 1); a, b, c, d = I[:-1, :-1], I[:-1, 1:], I[1:, 1:], I[1:, :-1]; tri = np.concatenate([np.stack([a, b, c], -1).reshape(-1, 3), np.stack([a, c, d], -1).reshape(-1, 3)])
    q = w(Q).reshape(-1, 3); nn = w(QN).reshape(-1, 3); f = np.cross(q[tri[:, 1]] - q[tri[:, 0]], q[tri[:, 2]] - q[tri[:, 0]])
    if np.sum(f * nn[tri[:, 0]]) < 0: tri = tri[:, ::-1]
    return part, out, dict(v=q, n=nn, t=np.concatenate([w(QT).reshape(-1, 3), np.ones((len(q), 1))], 1), uv=uv.reshape(-1, 2), uv2=np.zeros((len(q), 2)), tri=tri)


# ------------------------------------------------------------------ the skeleton's hold on the skin
def chain(t, names, joints):
    """Weights along t: one bone passes on to the next around every joint (middle, half width)."""
    W = np.zeros((len(t), len(BONES))); left = np.ones(len(t))
    for i, (c, w) in enumerate(joints): k = ss(c - w, c + w, t); W[:, BI[names[i]]] += left * (1 - k); left = left * k
    W[:, BI[names[-1]]] += left
    return W


def mirrored(m):
    s = np.array([-1.0, 1, 1]); o = dict(m); o["v"] = m["v"] * s; o["n"] = m["n"] * s; o["t"] = m["t"] * np.array([-1.0, 1, 1, -1]); o["tri"] = m["tri"][:, ::-1]
    return o


def eyeball(sgn):
    r = .0148; a = np.array([sgn * .93, .33, .17]); a /= np.linalg.norm(a); b = unit(np.cross(a, [0, 0, 1.0])); c = np.cross(b, a); th = np.linspace(0, np.pi * .62, 12); ph = np.linspace(0, 2 * np.pi, 25)
    T, F = np.meshgrid(th, ph, indexing="ij"); d = np.cos(T)[..., None] * a + np.sin(T)[..., None] * (np.cos(F)[..., None] * b + np.sin(F)[..., None] * c)
    # (seated by where the skin of the head lies there)
    skin = shape("neck", np.linspace(0, 1, 721)[None], np.linspace(.5, 1, 800)[:, None] + 0 * np.linspace(0, 1, 721)[None]).reshape(-1, 3); want = np.array([HY + .146, HZ + .0195]); s = skin[skin[:, 0] * sgn > 0]
    at = s[np.argmin(np.sum((s[:, 1:] - want) ** 2, -1))]; v = (at - a * (r + .0012)) + d * r; I = np.arange(12 * 25).reshape(12, 25); p, q, w_, z = I[:-1, :-1], I[:-1, 1:], I[1:, 1:], I[1:, :-1]
    tri = np.concatenate([np.stack([p, q, w_], -1).reshape(-1, 3), np.stack([p, w_, z], -1).reshape(-1, 3)]); v = v.reshape(-1, 3); d = d.reshape(-1, 3)
    if np.sum(np.cross(v[tri[:, 1]] - v[tri[:, 0]], v[tri[:, 2]] - v[tri[:, 0]]) * d[tri[:, 0]]) < 0: tri = tri[:, ::-1]
    t = unit(np.cross([0, 0, 1.0], d) + 1e-6)
    return dict(v=v, n=d, t=np.concatenate([t, np.ones((len(v), 1))], 1), uv=np.zeros((len(v), 2)) + .001, uv2=np.stack([np.ones(len(v)), (T / np.pi).ravel()], -1), tri=tri)


def assemble(M):
    out = []
    def add(m, W): m = dict(m); m["w"] = W; out.append(m)
    m = M["neck"]; add(m, chain(m["v"][:, 1], ["TortBody", "TortNeck1", "TortNeck2", "TortNeck3", "TortHead"], [(.415, .055), (.535, .055), (.65, .055), (.76, .05)]))
    for s in (1, -1):
        e = eyeball(s); W = np.zeros((len(e["v"]), len(BONES))); W[:, BI["TortHead"]] = 1; add(e, W)
    m = M["body"]; W = np.zeros((len(m["v"]), len(BONES))); W[:, BI["TortBody"]] = 1; add(m, W)
    m = M["tail"]; add(m, chain(-m["v"][:, 1], ["TortBody", "TortTail"], [(.46, .03)]))
    for part, r, l in (("fore", "FR", "FL"), ("hind", "BR", "BL")):
        m = M[part]; x0, y0, _ = BONES["TortFoot" + r]; ms = [m]
        for cx, cy, cz in claws(part == "fore"):
            k = np.arctan2(cx, cy - .011) * .8; c = M["claw"]; dip = -.30; R = np.array([[np.cos(k), np.sin(k), 0], [-np.sin(k), np.cos(k), 0], [0, 0, 1]]) @ np.array([[1, 0, 0], [0, np.cos(dip), -np.sin(dip)], [0, np.sin(dip), np.cos(dip)]])
            g = 1.0 if part == "fore" else 1.08; o = dict(c); o["v"] = c["v"] * g @ R.T + np.array([x0 + cx, y0 + cy, cz]); o["n"] = c["n"] @ R.T; o["t"] = np.concatenate([c["t"][:, :3] @ R.T, c["t"][:, 3:]], 1); ms.append(o)
        for q, nm, f in ((ms, r, lambda a: a), (ms, l, mirrored)):
            for i, a in enumerate(q):
                a = f(a)
                if i: W = np.zeros((len(a["v"]), len(BONES))); W[:, BI["TortFoot" + nm]] = 1
                else: W = chain(-a["v"][:, 2], ["TortBody", "TortLeg" + nm, "TortShin" + nm, "TortFoot" + nm], [(-.385, .05), (-.19, .055), (-.075, .035)])
                add(a, W)
    o = 0; tri = []
    for m in out: tri.append(m["tri"] + o); o += len(m["v"])
    cat = {k: np.concatenate([m[k] for m in out]) for k in ("v", "n", "t", "uv", "uv2", "w")}; cat["tri"] = np.concatenate(tri)
    return cat


def write_glb(path, m):
    ax = lambda q: (q[:, [0, 2, 1]] * np.array([1, 1, -1])).astype("<f4"); blob = b""; views = []; acc = []
    def add(a, typ, ctype, target=None):
        nonlocal blob
        views.append({"buffer": 0, "byteOffset": len(blob), "byteLength": a.nbytes, **({"target": target} if target else {})}); blob += a.tobytes(); blob += b"\0" * (-len(blob) % 4)
        d = {"bufferView": len(views) - 1, "componentType": ctype, "count": a.size if typ == "SCALAR" else len(a), "type": typ}
        if typ == "VEC3": d["min"] = a.min(0).tolist(); d["max"] = a.max(0).tolist()
        acc.append(d); return len(acc) - 1
    j = np.argsort(-m["w"], 1)[:, :4]; w = np.take_along_axis(m["w"], j, 1); w /= w.sum(1, keepdims=True); j[w == 0] = 0
    inv = []
    for p in BONES.values(): I = np.eye(4); I[3, :3] = -ax(np.array([p], float))[0]; inv.append(I)
    at = {"POSITION": add(ax(m["v"]), "VEC3", 5126, 34962), "NORMAL": add(ax(m["n"]), "VEC3", 5126, 34962), "TANGENT": add(np.concatenate([ax(m["t"]), m["t"][:, 3:]], 1).astype("<f4"), "VEC4", 5126, 34962),
          "TEXCOORD_0": add(m["uv"].astype("<f4"), "VEC2", 5126, 34962), "TEXCOORD_1": add(m["uv2"].astype("<f4"), "VEC2", 5126, 34962), "JOINTS_0": add(j.astype("<u2"), "VEC4", 5123, 34962), "WEIGHTS_0": add(w.astype("<f4"), "VEC4", 5126, 34962)}
    idx = add(m["tri"].astype("<u4").ravel(), "SCALAR", 5125, 34963); ib = add(np.array(inv, "<f4"), "MAT4", 5126); nb = len(BONES)
    nodes = [{"name": n, "translation": ax(np.array([p], float))[0].tolist()} for n, p in BONES.items()] + [{"name": "TortSkin", "mesh": 0, "skin": 0}, {"name": "TortRig", "children": list(range(nb))}]
    js = json.dumps({"asset": {"version": "2.0"}, "scene": 0, "scenes": [{"nodes": [nb + 1, nb]}], "nodes": nodes, "skins": [{"joints": list(range(nb)), "inverseBindMatrices": ib, "skeleton": nb + 1}],
                     "meshes": [{"name": "TortSkin", "primitives": [{"attributes": at, "indices": idx}]}], "accessors": acc, "bufferViews": views, "buffers": [{"byteLength": len(blob)}]}).encode()
    js += b" " * (-len(js) % 4)
    with open(path, "wb") as f:
        f.write(struct.pack("<III", 0x46546C67, 2, 28 + len(js) + len(blob))); f.write(struct.pack("<II", len(js), 0x4E4F534A) + js); f.write(struct.pack("<II", len(blob), 0x004E4942) + blob)


if __name__ == "__main__":
    A = np.zeros((AH, AW, 6), np.uint8); A[..., :3] = (128, 128, 255); A[..., 3] = 128; M = {}
    with ProcessPoolExecutor(6) as ex:
        for part, px, m in ex.map(make, PARTS):
            x, y, w, h = PARTS[part][0]; A[y:y + h, x:x + w] = px; M[part] = m; print(part, len(m["v"]), "points", flush=True)
    m = assemble(M); write_glb(os.path.join(ROOT, "assets/models/tortoise_body.glb"), m); print("skin", len(m["v"]), "points", len(m["tri"]), "triangles", m["v"].min(0).round(3), m["v"].max(0).round(3))
    Image.fromarray(A[..., :3]).save(os.path.join(ROOT, "assets/textures/tortoise_skin_normal.png"), optimize=True)
    Image.fromarray(A[..., 3:]).save(os.path.join(ROOT, "assets/textures/tortoise_skin_mask.png"), optimize=True)
