"""The manual's night pictures, with the real stars: `python3 night_sky.py` takes them into
shots/sky/; `python3 night_sky.py lines <lines.json of d3-celestial>` then draws the lines
and names of three constellations into close cuts of them (images/sky_*.jpg; the others go to sources/sky/ for prep_images.py)."""
import datetime, json, math, os, subprocess, sys
HERE = os.path.dirname(os.path.abspath(__file__)); ROOT = os.path.dirname(os.path.dirname(HERE))
OUT = os.path.join(HERE, "shots", "sky"); SRC = os.path.join(os.path.dirname(HERE), "sources", "sky")
DC = "main.get_node('DayCycle')"; MS = "main.get_node('MS')"
dt = datetime.datetime
W, H = 1500, 1000
# name: (when by the island's clock, yaw, pitch, field of view, constellation, its label, stars to name [name, ra h, dec])
SKY = {
 "orion": (dt(2026, 12, 26, 20, 15), 88, 27, 62, ["Ori"], "ORION", [("Betelgeuse", 5.92, 7.4), ("Rigel", 5.24, -8.2), ("Sirius", 6.75, -16.7)]),
 "crux": (dt(2027, 5, 10, 20, 30), 4, 26, 62, ["Cru"], "SOUTHERN CROSS", [("The Pointers", 14.66, -60.8), ("Canopus", 6.4, -52.7)]),
 "scorpius": (dt(2027, 7, 5, 20, 0), 48, 36, 64, ["Sco"], "SCORPIUS", [("Antares", 16.49, -26.4)]),
}
def unix(local): return (local - dt.now().astimezone().utcoffset() - dt(1970, 1, 1)).total_seconds()
def when(local): return [{"kind": "expr", "exprs": ["%s.set('sun_unix', %.1f)" % (DC, unix(local))]}, {"kind": "clock", "hour": local.hour + local.minute / 60.0}]
def moon(n): return {"kind": "expr", "exprs": ["%s.set_moon(%d)" % (DC, n)]}
def shot(name, pos, yaw, pitch, fov, **kw): return dict({"kind": "shot", "pos": pos, "yaw": yaw, "pitch": pitch, "fov": fov, "frames": 330, "out": name + ".png"}, **kw)
def take():
    os.makedirs(OUT, exist_ok=True)
    a = [moon(4), {"kind": "expr", "exprs": ["%s.presets[4].merge({'cirrus': 0.12, 'cumulus': 0.1}, true)" % DC]}]
    for n, s in SKY.items(): a += when(s[0]) + [shot(n, [-52, 48, -10], s[1], s[2], s[3])]
    b = [moon(4)] + when(dt(2027, 7, 4, 20, 30)) + [shot("milkyway", [6, 1.7, 0], -25, 27, 78, above=True)]
    b += [{"kind": "expr", "exprs": ["%s.toggle_glow() if not %s.glow_wanted() else 0" % (DC, DC)]}, shot("glow2", [3, 2.4, 10], -20, -14, 72, frames=500)]
    b += [moon(1)] + when(dt(2027, 1, 22, 4, 50)) + [shot("moonpath", [2, 2.2, 28], -106, 12, 60)]
    b += [{"kind": "expr", "exprs": ["add_tool('res://tools/manual_shots.gd', 'MS')", "%s.set('out_dir', '%s')" % (MS, OUT)]}]
    fa = "main.get_node('Fauna')"
    b += [{"kind": "expr", "exprs": ["%s.player(Vector3(-50, 14, -4))" % MS, "%s.aim(Vector3(-50, 16, -4), Vector3(3, 0, 3), 50, false)" % MS], "frames": 700}]
    for k, o in enumerate([(1.2, 0.2, -1.2), (-1.2, 0.2, -1.2), (1.6, 0.0, 0.0), (0.2, 0.9, -1.4), (0.3, -0.8, -1.4), (1.5, 0.3, 1.0), (-1.4, -0.3, -0.9), (-1.6, -0.4, 0.2)]):
        b += [{"kind": "expr", "exprs": ["%s.aim(%s.g(%s, '_bats', [0, 'node']), Vector3(%s, %s, %s), 34, true)" % ((MS, MS, fa) + o)], "frames": 3}, {"kind": "expr", "exprs": ["%s.save('bat_%d.png')" % (MS, k)], "frames": 30}]
    ps = []
    for i, jobs in enumerate((a, b)):
        f = os.path.join(OUT, "job%d.json" % i); json.dump({"out": OUT, "warmup": 700, "jobs": jobs}, open(f, "w"))
        ps.append(subprocess.Popen(["/Applications/Godot.app/Contents/MacOS/Godot", "--path", ROOT, "--resolution", "%dx%d" % (W, H), "--position", "%d,40" % (i * 1520), "--script", "tools/shot.gd", "--", f],
                                   stdout=open(f + ".log", "w"), stderr=subprocess.STDOUT))
    for p in ps:
        try: p.wait(100)
        except subprocess.TimeoutExpired: p.kill()
def place(ra, dec, local, yaw, pitch, fov):
    """Where a star (radians, of the date) is in the picture, or None."""
    d = (local - datetime.timedelta(hours=4) - dt(2000, 1, 1, 12)).total_seconds() / 86400
    h = math.radians(280.46062 + 360.98564737 * d + 55.45) - ra; la = math.radians(-4.6)
    v = (math.cos(dec) * math.sin(h), math.sin(la) * math.sin(dec) + math.cos(la) * math.cos(dec) * math.cos(h), math.cos(la) * math.sin(dec) - math.sin(la) * math.cos(dec) * math.cos(h))
    y, p = math.radians(yaw), math.radians(pitch)
    f = (-math.sin(y) * math.cos(p), math.sin(p), -math.cos(y) * math.cos(p)); r = (math.cos(y), 0.0, -math.sin(y))
    u = (r[1] * f[2] - r[2] * f[1], r[2] * f[0] - r[0] * f[2], r[0] * f[1] - r[1] * f[0])
    dot = lambda a, b: sum(i * j for i, j in zip(a, b)); z = dot(v, f)
    if z < 0.1: return None
    k = H / 2 / math.tan(math.radians(fov) / 2)
    return (W / 2 + dot(v, r) / z * k, H / 2 - dot(v, u) / z * k)
def of_date(ra, dec):
    t = 0.27; ze = math.radians(2306.2181 * t / 3600); th = math.radians(2004.3109 * t / 3600)
    a = math.cos(dec) * math.sin(ra + ze); b = math.cos(th) * math.cos(dec) * math.cos(ra + ze) - math.sin(th) * math.sin(dec); c = math.sin(th) * math.cos(dec) * math.cos(ra + ze) + math.cos(th) * math.sin(dec)
    return math.atan2(a, b) + ze, math.asin(c)
def lines(path):
    from PIL import Image, ImageDraw, ImageFont
    os.makedirs(SRC, exist_ok=True)
    font = lambda n, s: ImageFont.truetype(os.path.join(os.path.dirname(HERE), "fonts", n), s)
    fonts = os.listdir(os.path.join(os.path.dirname(HERE), "fonts")); bold = [f for f in fonts if f.endswith("Bold.ttf") and "Nunito" in f and "Extra" not in f][0]
    data = {f["id"]: f["geometry"]["coordinates"] for f in json.load(open(path))["features"]}
    for n, (local, yaw, pitch, fov, ids, label, names) in SKY.items():
        im = Image.open(os.path.join(OUT, n + ".png")).convert("RGB").point(lambda v: min(255, int(255 * (v / 255) ** 0.8)))
        S = 2; over = Image.new("RGBA", (W * S, H * S), (0, 0, 0, 0)); d = ImageDraw.Draw(over); pts = []
        for cid in ids:
            for line in data[cid]:
                q = [place(*of_date(math.radians(a), math.radians(b)), local, yaw, pitch, fov) for a, b in line]
                for a, b in zip(q, q[1:]):
                    L = math.hypot(b[0] - a[0], b[1] - a[1]); g = min(9 / max(L, 1), 0.3)      # (the stars stay free)
                    d.line([((a[0] + (b[0] - a[0]) * k) * S, (a[1] + (b[1] - a[1]) * k) * S) for k in (g, 1 - g)], fill=(150, 215, 225, 190), width=3 * S)
                pts += q
        lx = sum(p[0] for p in pts) / len(pts); ly = max(p[1] for p in pts) + 26 if n != "crux" else min(p[1] for p in pts) - 84
        d.text((lx * S, ly * S), label, font=font(bold, 52 * S), fill=(190, 235, 240, 255), anchor="ma")
        for (name, ra, dec) in names:
            p = place(ra / 12 * math.pi, math.radians(dec), local, yaw, pitch, fov)
            if p and 20 < p[0] < W - 160 and 20 < p[1] < H - 40: d.text(((p[0] + 16) * S, (p[1] + (30 if n == "crux" and "P" in name else 0)) * S), name, font=font(bold, 42 * S), fill=(235, 235, 225, 235), anchor="lm")
        over = over.resize((W, H), Image.LANCZOS); im.paste(over, (0, 0), over)
        # a cut of two to one around the figure
        cw = {"orion": 1120, "crux": 820, "scorpius": 1180}[n]; ch = cw // 2
        cx = lx + {"orion": 60, "crux": -40, "scorpius": 0}[n]; cy = (min(p[1] for p in pts) + max(p[1] for p in pts)) / 2 + {"orion": 40, "crux": 45, "scorpius": 28}[n]
        x0 = int(min(max(cx - cw / 2, 0), W - cw)); y0 = int(min(max(cy - ch / 2, 0), H - ch))
        im.crop((x0, y0, x0 + cw, y0 + ch)).resize((900, 450), Image.LANCZOS).save(os.path.join(os.path.dirname(HERE), "images", "sky_" + n + ".jpg"), quality=88)
    for n in ("milkyway", "glow2", "moonpath", "bat_4"): Image.open(os.path.join(OUT, n + ".png")).convert("RGB").save(os.path.join(SRC, n + ".jpg"), quality=92)
if __name__ == "__main__":
    lines(sys.argv[2]) if len(sys.argv) > 2 else take()
