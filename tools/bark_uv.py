"""Gives the tubes in the model files (trunks, limbs, twigs, driftwood) coordinates of their own.

    python3 tools/bark_uv.py assets/models/x.glb ... [--write]

Bark used to be laid on from the world's three sides (triplanar_rock.gdshader): right for a
boulder, wrong for a leaning palm, whose rings ran level instead of around the trunk. Every
tube is a stack of rings of points; from its end inward this finds the rings and writes to
each point, as two extra pairs of texture coordinates:
  TEXCOORD_0: cosine and sine of the angle around the limb (carried along it without a twist)
  TEXCOORD_1: the way along the limb in meters, and the limb's circumference in meters (one
              number for the whole limb: the picture must meet itself around it)
No point is moved, added or put in another order: whatever is placed on the bark stays.
Only surfaces whose material's name is in BARKS are touched. Without --write it only reports.
"""
import json, struct, sys
import numpy as np
BARKS = ("PalmBark", "Driftwood", "TakamakaBark", "BadamierBark", "PisoniaBark", "VacoaBark", "MangroveBark")


def read(path):
    b = open(path, "rb").read(); n = struct.unpack("<I", b[12:16])[0]
    return json.loads(b[20:20 + n]), b[20 + n + 8:20 + n + 8 + struct.unpack("<I", b[20 + n:20 + n + 4])[0]]


def acc(g, bin_, i):
    a = g["accessors"][i]; v = g["bufferViews"][a["bufferView"]]
    dt = {5126: "<f4", 5125: "<u4", 5123: "<u2", 5121: "u1"}[a["componentType"]]; k = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}[a["type"]]
    off = v.get("byteOffset", 0) + a.get("byteOffset", 0); st = v.get("byteStride", 0); sz = np.dtype(dt).itemsize * k
    if st and st != sz:
        raw = np.frombuffer(bin_, "u1", st * (a["count"] - 1) + sz, off); raw = np.lib.stride_tricks.as_strided(raw, (a["count"], sz), (st, 1)).copy()
        return raw.view(dt).reshape(a["count"], k)
    return np.frombuffer(bin_, dt, a["count"] * k, off).reshape(a["count"], k)


def tubes(p, idx):
    """[(rings as lists of welded points)] for each connected piece, and the weld map."""
    key = np.round(p * 20000).astype(np.int64); _, first, inv = np.unique(key, axis=0, return_index=True, return_inverse=True); inv = inv.ravel()
    t = inv[idx.reshape(-1, 3)]; t = t[(t[:, 0] != t[:, 1]) & (t[:, 1] != t[:, 2]) & (t[:, 0] != t[:, 2])]
    n = len(first); nb = [set() for _ in range(n)]; edge = {}
    for a, b, c in t:
        for x, y in ((a, b), (b, c), (c, a)):
            nb[x].add(y); nb[y].add(x); e = (min(x, y), max(x, y)); edge[e] = edge.get(e, 0) + 1
    rim = {}
    for (a, b), k in edge.items():
        if k == 1: rim.setdefault(a, set()).add(b); rim.setdefault(b, set()).add(a)
    seen = np.zeros(n, bool); out = []
    for s in range(n):
        if seen[s] or not nb[s]: continue
        comp = [s]; seen[s] = True
        for v in comp:
            for w in nb[v]:
                if not seen[w]: seen[w] = True; comp.append(w)
        # the usual case: the points lie in the file ring after ring. Then every point has an edge to
        # the one a whole ring further on, and that step is the ring's size.
        o = sorted(comp, key=lambda v: first[v]); fit = (0.0, 0)
        for m in range(3, len(o) // 2 + 1):
            if len(o) % m == 0:
                k = sum(o[i + m] in nb[o[i]] for i in range(len(o) - m)) / (len(o) - m) * sum(o[i + (1 if i % m < m - 1 else 1 - m)] in nb[o[i]] for i in range(len(o))) / len(o)
                if k > fit[0] + 1e-9: fit = (k, m)
        if fit[0] > 0.98:
            out.append((1.0, [o[i:i + fit[1]] for i in range(0, len(o), fit[1])])); continue
        # begin with an open end (a loop of edges with one face), else with a point where a cap closes
        loops = []; left = {v for v in comp if v in rim}
        while left:
            l = [left.pop()]
            for v in l:
                for w in rim[v]:
                    if w in left: left.remove(w); l.append(w)
            loops.append(l)
        ends = loops or [[max(comp, key=lambda v: len(nb[v]))]]
        best = None
        for e in ends:
            rings = [e]; got = set(e)
            while True:
                nx = {w for v in rings[-1] for w in nb[v]} - got
                if not nx: break
                rings.append(list(nx)); got |= nx
            sizes = [len(r) for r in rings]; m = max(set(sizes), key=sizes.count); good = sum(z for z in sizes if z == m) / len(comp)
            if best is None or good > best[0]: best = (good, rings)
        out.append(best)
    return first, inv, out


def coords(p, first, inv, rings_of):
    w = p[first].astype(np.float64); n = len(first); uv0 = np.zeros((n, 2)); uv1 = np.zeros((n, 2))
    for _, rings in rings_of:
        c = np.array([w[r].mean(0) for r in rings]); along = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(c, axis=0), axis=1))])
        # the thick end is the beginning
        rad = np.array([np.linalg.norm(w[r] - c[i], axis=1).mean() for i, r in enumerate(rings)])
        if len(rings) > 2 and rad[: len(rad) // 2].mean() < rad[len(rad) // 2:].mean():
            rings, c, rad = rings[::-1], c[::-1], rad[::-1]; along = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(c, axis=0), axis=1))])
        ref = None; full = rad > rad.max() * 0.05; around = 2 * np.pi * np.median(rad[full])
        for i, r in enumerate(rings):
            ax = c[min(i + 1, len(c) - 1)] - c[max(i - 1, 0)]; L = np.linalg.norm(ax); ax = ax / L if L > 1e-9 else np.array([0, 1.0, 0])
            if ref is None: ref = np.cross(ax, [0.31, 0.2, 0.93])
            ref = ref - ax * ref.dot(ax); ref /= max(np.linalg.norm(ref), 1e-9); side = np.cross(ax, ref)
            d = w[r] - c[i]; x, y = d @ ref, d @ side; q = np.maximum(np.hypot(x, y), 1e-9)
            # (a slanting ring: each point at its own place along the limb)
            uv0[r] = np.stack([x / q, y / q], 1) if len(r) > 2 else [1.0, 0.0]; uv1[r] = np.stack([along[i] + d @ ax, np.full(len(r), around)], 1)
    return uv0[inv].astype("<f4"), uv1[inv].astype("<f4")


def main():
    write = "--write" in sys.argv
    for path in [a for a in sys.argv[1:] if not a.startswith("--")]:
        g, bin_ = read(path); add = bytearray(); done = {}; names = [m.get("name", "") for m in g.get("materials", [])]
        for m in g["meshes"]:
            for pr in m["primitives"]:
                nm = names[pr["material"]] if "material" in pr else ""
                if nm.split(".")[0] not in BARKS: continue
                at = pr["attributes"]
                if "TEXCOORD_0" in at and "--again" not in sys.argv: print("   ", m["name"], "has coordinates already"); continue
                p = acc(g, bin_, at["POSITION"]); ix = acc(g, bin_, pr["indices"]).ravel().astype(np.int64)
                first, inv, tb = tubes(p, ix); q = [t[0] for t in tb]
                bad = sum(len(sum(t[1], [])) for t in tb if t[0] < 0.7)
                a0, a1 = coords(p, first, inv, tb)
                print("    %-28s %-13s points %6d welded %6d tubes %5d  rings regular: worst %.2f mean %.2f, points in irregular ones %d, circumference %.2f..%.2f m, longest %.1f m"
                      % (m["name"], nm, len(p), len(first), len(tb), min(q), float(np.mean(q)), bad, a1[:, 1].min(), a1[:, 1].max(), a1[:, 0].max()))
                for sem, arr in (("TEXCOORD_0", a0), ("TEXCOORD_1", a1)):
                    base = len(bin_) + (-len(bin_) % 4) + len(add); add += arr.tobytes()
                    g["bufferViews"].append({"buffer": 0, "byteOffset": base, "byteLength": arr.nbytes, "target": 34962})
                    g["accessors"].append({"bufferView": len(g["bufferViews"]) - 1, "componentType": 5126, "count": len(arr), "type": "VEC2"}); at[sem] = len(g["accessors"]) - 1
                done[m["name"]] = 1
        print(path, len(done), "meshes")
        if write and done:
            b = bin_ + b"\0" * (-len(bin_) % 4) + bytes(add); g["buffers"][0]["byteLength"] = len(b); j = json.dumps(g, separators=(",", ":")).encode(); j += b" " * (-len(j) % 4)
            open(path, "wb").write(struct.pack("<4sII", b"glTF", 2, 28 + len(j) + len(b)) + struct.pack("<I4s", len(j), b"JSON") + j + struct.pack("<I4s", len(b), b"BIN\0") + b)


if __name__ == "__main__":
    main()
