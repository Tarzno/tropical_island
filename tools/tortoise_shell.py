"""The shells of the two Aldabra giant tortoises: relief, growth rings and seams, worked out here and
written as assets/models/tortoise_shells.glb (meshes TortShell0, the male's, and TortShell1, the
female's) with two maps each in assets/textures/: tortoise_shell<k>_normal.png (the normal in the
model's own space) and tortoise_shell<k>_mask.png (R growth rings, G seam, B scuffs).
    python3 tools/tortoise_shell.py          (numpy and Pillow; about half a minute)

The plates (scutes) are those of the species: five vertebrals down the back, the middle three
six-sided; four costals on each side, whose seams meet the vertebrals at their corners; around the rim
a small nuchal over the neck, eleven marginals a side and one broad supracaudal over the tail. Each
plate grew from a small first plate (areola) by adding a ring at its edge, so the rings repeat the
outline of the plate, and each stands up as a cushion, more so in the male here.

Everything is a function of p, a point of the unit disk: the shell seen from above, |p| = 0 at the top and
1 at the rim, +y toward the head. The maps are drawn over the same disk (uv = 0.5 + 0.47 p).
The outline (rim height, dome) is that of tools/assets4.py: tortoise(), so neck, legs and body fit."""
import json, math, os, struct
from concurrent.futures import ProcessPoolExecutor
import numpy as np
from PIL import Image, ImageDraw, ImageFilter
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RX, RY, TOP = 0.43, 0.56, 0.8
RING = 0.80              # |p| of the seam between the costals and the marginals
UVS = 0.47
SIZE = 2048
#          cushions (m): vertebrals, costals, marginals; rings (m); how much is worn smooth
KIND = [{"seed": 11, "hv": 0.036, "hc": 0.030, "hm": 0.010, "ring": 0.0016, "worn": 0.35},
        {"seed": 47, "hv": 0.020, "hc": 0.017, "hm": 0.007, "ring": 0.0012, "worn": 0.55}]


def ss(a, b, x):
    t = np.clip((x - a) / (b - a), 0.0, 1.0)
    return t * t * (3 - 2 * t)


class Noise:
    """Smooth value noise over the plane, -1 .. 1."""
    def __init__(self, seed): self.g = np.random.default_rng(seed).uniform(-1, 1, (256, 256))

    def __call__(self, x, y, f):
        x = x * f + 77.3; y = y * f + 31.7
        i = np.floor(x).astype(int); j = np.floor(y).astype(int); u = x - i; v = y - j
        u = u * u * (3 - 2 * u); v = v * v * (3 - 2 * v); g = self.g
        a = g[i & 255, j & 255]; b = g[(i + 1) & 255, j & 255]; c = g[i & 255, (j + 1) & 255]; d = g[(i + 1) & 255, (j + 1) & 255]
        return (a * (1 - u) + b * u) * (1 - v) + (c * (1 - u) + d * u) * v


def on_ring(deg): return (RING * math.sin(math.radians(deg)), RING * math.cos(math.radians(deg)))     # degrees from the head


def plates(rng):
    """Outlines, right side (x > 0) and mirrored, each corner a little off; 'R' marks an edge along the ring."""
    j = lambda x, y: (x + rng.normal(0, 0.012), y + rng.normal(0, 0.012))
    out = []
    side = []
    for s in (1, -1):
        a = [j(.16, .42), j(.18, .125), j(.18, -.135), j(.16, -.43)]
        b = [j(.275, .28), j(.295, .0), j(.275, -.29)]
        e = [on_ring(d + rng.normal(0, 1.2)) for d in (21, 63, 92, 121, 155)]
        a, b, e = ([(s * x, y) for x, y in q] for q in (a, b, e))
        side.append((a, b, e))
        out += [([e[0], "R", e[1], b[0], a[0]], "c"), ([b[0], e[1], "R", e[2], b[1], a[1]], "c"),
                ([b[1], e[2], "R", e[3], b[2], a[2]], "c"), ([b[2], e[3], "R", e[4], a[3]], "c")]
    (a, b, e), (A, B, E) = side
    out += [([e[0], "R", E[0], A[0], a[0]], "v"), ([a[0], b[0], a[1], A[1], B[0], A[0]], "v"), ([a[1], b[1], a[2], A[2], B[1], A[1]], "v"),
            ([a[2], b[2], a[3], A[3], B[2], A[2]], "v"), ([a[3], e[4], "R", E[4], A[3]], "v")]
    return out


class Shell:
    def __init__(self, kind):
        self.k = kind; rng = np.random.default_rng(kind["seed"]); self.n = Noise(kind["seed"] + 1)
        self.pl = []
        for pts, what in plates(rng):
            edges = []; ring = False; q = [p for p in pts if p != "R"]
            c = np.mean(np.array(q), 0)
            if "R" in pts: c = c * 0.5 + 0.5 * c / np.linalg.norm(c) * min(np.linalg.norm(c) * 1.12, 0.7)
            c = c * (0.9 if what == "c" else 1.0) + (np.array([0, -0.015]) if what == "v" else 0)
            for i, p in enumerate(pts):
                if p == "R": continue
                nx = pts[(i + 1) % len(pts)]
                if nx == "R": ring = True; continue
                p = np.array(p); d = np.array(nx) - p; nn = np.array([d[1], -d[0]]) / np.linalg.norm(d); dist = nn @ (p - c)
                if dist < 0: nn, dist = -nn, -dist
                edges.append((nn, dist))
            self.pl.append((c, edges, ring, what))
        # around the rim, degrees from the head: nuchal, eleven a side, supracaudal
        w = [4.0] + [4.0 + (180 - 4.0 - 12.0) * i / 11 for i in range(1, 12)]
        w = [w[0]] + [x + rng.normal(0, 0.8) for x in w[1:-1]] + [w[-1]]
        self.bounds = np.array([-180 - (180 - w[-1])] + [-x for x in reversed(w)] + w)
        # each plate's own years: a height at every g (0 the first plate .. 1 the seam) and a shade
        m = len(self.pl) + 25; G = np.linspace(0, 1, 1200); self.years = np.zeros((m, 1200)); self.shade = np.zeros((m, 1200))
        for c in range(m):
            n = rng.integers(20, 27) if c < len(self.pl) else rng.integers(9, 13)
            at = np.cumsum(rng.uniform(0.45, 1.6, n)); at = np.concatenate([[0], at / at[-1]])
            amp = rng.uniform(0.35, 1.0, n); tone = rng.uniform(-1, 1, n); i = np.clip(np.searchsorted(at, G, "right") - 1, 0, n - 1)
            t = (G - at[i]) / (at[i + 1] - at[i])
            self.years[c] = amp[i] * (np.sin(np.pi * np.clip(t, 0, 1)) ** 0.6 - 0.6); self.shade[c] = tone[i] * 0.45 + (np.sin(np.pi * t) ** 0.7 - 0.6) * amp[i]
        self.tone = rng.uniform(-1, 1, m)

    def field(self, x, y):
        """Plate number, g (0 .. 1 from the first plate to the seam), distance to the seam (m)."""
        n = self.n
        wx = x + 0.010 * n(x, y, 7) + 0.0035 * n(x, y, 23); wy = y + 0.010 * n(y + 3, x, 7) + 0.0035 * n(y + 3, x, 23)
        s = np.hypot(wx, wy); best = np.full(x.shape, 9.0); cell = np.zeros(x.shape, int); g = np.zeros(x.shape); d = np.zeros(x.shape)
        for i, (c, edges, ring, what) in enumerate(self.pl):
            q = [((wx - c[0]) * nn[0] + (wy - c[1]) * nn[1]) / dist for nn, dist in edges]; ds = [(1 - u) * dist for u, (_, dist) in zip(q, edges)]
            if ring:
                r0 = np.linalg.norm(c); q.append((s - r0) / (RING - r0)); ds.append(RING - s)
            top = np.maximum.reduce(q); hit = top < best
            soft = np.sum([np.clip(u, 0, 2) ** 9 for u in q], 0) ** (1 / 9)
            best = np.where(hit, top, best); cell = np.where(hit, i, cell); g = np.where(hit, soft, g); d = np.where(hit, np.minimum.reduce(ds), d)
        ang = np.degrees(np.arctan2(wx, wy)); b = self.bounds; ang = np.where(ang < b[0], ang + 360, ang); ang = np.where(ang >= b[-1], ang - 360, ang)
        i = np.clip(np.searchsorted(b, ang, "right") - 1, 0, len(b) - 2); mid = (b[i] + b[i + 1]) / 2; half = (b[i + 1] - b[i]) / 2; u = (ang - mid) / half
        s0 = 0.955; q = [np.abs(u + 0.12), (s0 - s) / (s0 - RING)]; soft = (np.clip(q[0], 0, 2) ** 7 + np.clip(q[1], 0, 2) ** 7) ** (1 / 7)
        dm = np.minimum((1 - np.abs(u)) * np.radians(half) * s, s - RING); rim = s > RING
        cell = np.where(rim, len(self.pl) + i, cell); g = np.where(rim, soft, g); d = np.where(rim, dm, d)
        return cell, np.clip(g, 0, 1), np.maximum(d, 0) * 0.6, np.where(rim, u, 0.0)

    def base(self, x, y, u):
        s = np.clip(np.hypot(x, y), 1e-6, 1.0); r = np.maximum(np.hypot(x, y), 1e-9); cx = x / r; sy = y / r
        rim = 0.27 + 0.13 * np.clip(sy, 0, 1) ** 3 + 0.04 * np.clip(-sy, 0, 1) ** 2
        a = s * np.pi / 2; rr = np.sin(a) ** 0.85; z = rim + (TOP - rim) * np.clip(np.cos(a), 0, 1) ** 0.95
        t = np.clip((s - 0.82) / 0.18, 0, 1); back = np.clip(-sy, 0, 1) ** 1.5; front = np.clip(sy, 0, 1) ** 2
        # the rim: flared behind, a little lifted over the neck, each plate's edge bulging between its seams
        fl = 1 + 0.006 * t + t * t * (0.10 * back + 0.045 * front) + t ** 3 * (0.010 + 0.024 * (back + front)) * (1 - u * u)
        z = z + t * t * (0.022 * back + 0.02 * front + 0.042 * front ** 2)      # (an arch for the raised neck)
        hump = 1 + 0.04 * sy * s
        return np.stack([RX * rr * cx * fl / hump, RY * rr * sy * fl, z], -1)

    def height(self, x, y, fine):
        cell, g, d, u = self.field(x, y); k = self.k; np_ = len(self.pl); n = self.n
        H = np.where(cell >= np_, k["hm"], np.where(cell >= 8, k["hv"], k["hc"]))
        h = H * (1 - g ** 2.1) * (1 + 0.18 * self.tone[cell]) - 0.0045 * np.exp(-(d / 0.0055) ** 2) + 0.003 * n(x, y, 5)
        # (the cushions of the costals run on into the plates of the rim: no waist there)
        h = h + 0.55 * k["hc"] * np.exp(-((np.hypot(x, y) - RING) / 0.11) ** 2)
        if not fine: return h, None
        gi = np.clip(g + 0.018 * n(x + 9, y, 9) + 0.004 * n(x, y + 9, 40), 0, 1) * 1199; i = gi.astype(int)
        smooth = ss(-0.5, 0.6, n(x + 5, y + 2, 3.1) + 0.9 * (k["worn"] - 0.5))         # where the shell is rubbed smooth
        keep = ss(0.16, 0.5, g) * (1 - 0.75 * smooth) * ss(0.0, 0.006, d)
        grain = 0.5 * n(x, y, 90) + 0.35 * n(y, x, 190) + 0.25 * n(x + 1, y, 330)
        h = h + k["ring"] * self.years[cell, i] * keep + 0.00028 * grain
        # the first plate itself: a faint pitted disk
        h = h - 0.0009 * np.exp(-((g - 0.17) / 0.025) ** 2) * (1 - 0.6 * smooth)
        tone = 0.5 + 0.20 * self.shade[cell, i] * (0.35 + 0.65 * keep) + 0.10 * self.tone[cell] + 0.13 * n(x, y, 4) + 0.07 * grain - 0.10 * ss(0.012, 0.0, d)
        seam = np.exp(-(d / (0.0036 + 0.0016 * n(x, y, 14))) ** 2) * (0.75 + 0.25 * n(x, y, 30))
        scuff = 0.55 * ss(0.05, 0.8, n(x + 4, y, 6) + 0.5 * n(x, y + 4, 26)) * ss(0.75, 0.2, g) + 0.18 * smooth
        return h, (tone, seam, scuff)

    def surface(self, x, y, fine=False):
        """The point of the shell at p, and the masks."""
        e = 1e-3; _, _, _, u = self.field(x, y); P = self.base(x, y, u)
        r = np.maximum(np.hypot(x, y), 1e-9); q = np.minimum(r, 0.985) / r
        bx = x * q; by = y * q; N = np.cross(self.base(bx + e, by, u) - self.base(bx - e, by, u), self.base(bx, by + e, u) - self.base(bx, by - e, u))
        N /= np.linalg.norm(N, axis=-1, keepdims=True)
        h, m = self.height(x, y, fine)
        return P + N * h[..., None], m


def maps(k):
    sh = Shell(KIND[k]); t = (np.arange(SIZE) + 0.5) / SIZE; X, Y = np.meshgrid((t - 0.5) / UVS, (t - 0.5) / UVS); r = np.hypot(X, Y)
    q = np.minimum(r, 0.99) / np.maximum(r, 1e-9)
    # (in strips: the arrays are large)
    P = np.zeros((SIZE, SIZE, 3), np.float64); M = np.zeros((SIZE, SIZE, 3))
    for a in range(0, SIZE, 256):
        s = slice(a, a + 256); P[s], m = sh.surface(X[s], Y[s], True); M[s] = np.stack(m, -1)
    N = np.cross(np.gradient(P, axis=1), np.gradient(P, axis=0)); N /= np.maximum(np.linalg.norm(N, axis=-1, keepdims=True), 1e-12)
    ix = np.clip(((X * q * UVS + 0.5) * SIZE).astype(int), 0, SIZE - 1); iy = np.clip(((Y * q * UVS + 0.5) * SIZE).astype(int), 0, SIZE - 1)
    N = N[iy, ix]; M = M[iy, ix]
    # scuffs and scratches, mostly across the top, where branches drag
    rng = np.random.default_rng(KIND[k]["seed"] + 5); im = Image.new("L", (SIZE, SIZE), 0); dr = ImageDraw.Draw(im)
    for _ in range(420):
        a = rng.uniform(0, 2 * np.pi); rr = rng.uniform(0, 0.95) ** 0.7; c = np.array([np.cos(a), np.sin(a)]) * rr * UVS * SIZE + SIZE / 2
        d = rng.normal(np.pi / 2, 0.8); L = rng.exponential(45) + 10; b = rng.normal(0, 0.25); pts = []
        for j in range(6): pts.append(tuple(c)); c = c + np.array([np.cos(d), np.sin(d)]) * L / 5; d += b / 5
        dr.line(pts, fill=int(rng.uniform(40, 170)), width=int(rng.choice([1, 1, 2, 3])))
    M[..., 2] = np.clip(M[..., 2] + np.asarray(im.filter(ImageFilter.GaussianBlur(0.8))) / 255.0, 0, 1)
    N = N[..., [0, 2, 1]] * np.array([1, 1, -1])       # to the game's axes: up is y, the head at -z
    dith = rng.uniform(-0.5, 0.5, N.shape)
    # (row 0 of the picture is v = 0)
    Image.fromarray(np.clip(np.round((N * 0.5 + 0.5) * 255 + dith), 0, 255).astype(np.uint8)).save(os.path.join(ROOT, "assets/textures/tortoise_shell%d_normal.png" % k), optimize=True)
    Image.fromarray(np.clip(np.round(M * 255), 0, 255).astype(np.uint8)).save(os.path.join(ROOT, "assets/textures/tortoise_shell%d_mask.png" % k), optimize=True)
    return k


def mesh(k, nth=192, ns=64):
    sh = Shell(KIND[k]); th = np.arange(nth + 1) / nth * 2 * np.pi; s = np.arange(1, ns + 1) / ns
    S, T = np.meshgrid(s, th, indexing="ij"); x = S * np.cos(T); y = S * np.sin(T); x[:, -1] = x[:, 0]; y[:, -1] = y[:, 0]
    P, _ = sh.surface(x, y); top, _ = sh.surface(np.array([1e-4]), np.array([1e-4]))
    uv = np.stack([0.5 + UVS * x, 0.5 + UVS * y], -1); rows = [P]; uvs = [uv]; under = [np.zeros(P.shape[:2])]
    # the lip, thick and rounded, and the underside back to the plastron
    rim = P[-1]
    for scl, dz in ((0.99, -0.014), (0.965, -0.022), (0.9, -0.018), (0.8, 0.02), (0.72, None)):
        r = rim * np.array([scl, scl, 1.0]); r[:, 2] = 0.2 if dz is None else rim[:, 2] + dz
        rows.append(r[None]); uvs.append(uv[-1:]); under.append(np.ones((1, nth + 1)))
    V = np.concatenate(rows); UV = np.concatenate(uvs); U = np.concatenate(under); nr = V.shape[0]
    v = np.concatenate([V.reshape(-1, 3), top, [[0, 0, 0.19]]]); uvf = np.concatenate([UV.reshape(-1, 2), [[0.5, 0.5], [0.5, 0.5]]]); un = np.concatenate([U.reshape(-1), [0, 1]])
    I = lambda i, j: i * (nth + 1) + j; tri = []
    for j in range(nth):
        tri.append((len(v) - 2, I(0, j), I(0, j + 1))); tri.append((len(v) - 1, I(nr - 1, j + 1), I(nr - 1, j)))
    i, j = np.meshgrid(np.arange(nr - 1), np.arange(nth), indexing="ij"); i = i.ravel(); j = j.ravel()
    tri = np.concatenate([np.array(tri), np.stack([I(i, j), I(i + 1, j), I(i + 1, j + 1)], -1), np.stack([I(i, j), I(i + 1, j + 1), I(i, j + 1)], -1)])
    n = np.zeros_like(v); f = np.cross(v[tri[:, 1]] - v[tri[:, 0]], v[tri[:, 2]] - v[tri[:, 0]])
    for c in range(3): np.add.at(n, tri[:, c], f)
    for i in range(nr): a, b = I(i, 0), I(i, nth); n[a] += n[b]; n[b] = n[a]
    n /= np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-12)
    ax = lambda q: (q[:, [0, 2, 1]] * np.array([1, 1, -1])).astype("<f4")
    return ax(v), ax(n), uvf.astype("<f4"), np.stack([un, un * 0], -1).astype("<f4"), tri.astype("<u4")


def write_glb(path):
    blob = b""; views = []; acc = []; meshes = []; nodes = []
    def add(a, typ, ctype, target):
        nonlocal blob
        views.append({"buffer": 0, "byteOffset": len(blob), "byteLength": a.nbytes, "target": target}); blob += a.tobytes()
        d = {"bufferView": len(views) - 1, "componentType": ctype, "count": a.size if typ == "SCALAR" else len(a), "type": typ}
        if typ == "VEC3": d["min"] = a.min(0).tolist(); d["max"] = a.max(0).tolist()
        acc.append(d); return len(acc) - 1
    for k in (0, 1):
        v, n, uv, uv2, tri = mesh(k)
        meshes.append({"name": "TortShell%d" % k, "primitives": [{"attributes": {"POSITION": add(v, "VEC3", 5126, 34962), "NORMAL": add(n, "VEC3", 5126, 34962),
            "TEXCOORD_0": add(uv, "VEC2", 5126, 34962), "TEXCOORD_1": add(uv2, "VEC2", 5126, 34962)}, "indices": add(tri.ravel(), "SCALAR", 5125, 34963)}]})
        nodes.append({"name": "TortShell%d" % k, "mesh": k}); print("shell", k, len(v), "points", len(tri), "triangles", v.min(0), v.max(0))
    js = json.dumps({"asset": {"version": "2.0"}, "scene": 0, "scenes": [{"nodes": [0, 1]}], "nodes": nodes, "meshes": meshes, "accessors": acc, "bufferViews": views, "buffers": [{"byteLength": len(blob)}]}).encode()
    js += b" " * (-len(js) % 4); blob += b"\0" * (-len(blob) % 4)
    with open(path, "wb") as f:
        f.write(struct.pack("<III", 0x46546C67, 2, 28 + len(js) + len(blob))); f.write(struct.pack("<II", len(js), 0x4E4F534A) + js); f.write(struct.pack("<II", len(blob), 0x004E4942) + blob)


if __name__ == "__main__":
    with ProcessPoolExecutor(2) as ex:
        jobs = [ex.submit(maps, k) for k in (0, 1)]
        write_glb(os.path.join(ROOT, "assets/models/tortoise_shells.glb"))
        for j in jobs: print("maps", j.result())
