"""Takes chosen pictures of the manual again, each with the camera of the batch it came from (after a
change of textures, light or models): python3 b21_retake.py slug slug ... (names of images/), or
`--all-rock` for those that show rock, bark or leaf litter. Pictures go to shots/again/ as
<slug>_<k>.png: k is the camera offset; for a plant or a place only the one the manual uses, for an
animal all of them, since it stands somewhere else by now. Two games run side by side.
Then `python3 b21_retake.py --take slug=k ...` puts the chosen ones into sources/ and images/."""
import copy, json, os, re, subprocess, sys
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE); sys.path.insert(0, os.path.dirname(HERE))
import gen, prep_images
OUT = os.path.join(HERE, "shots", "again"); MANUAL = os.path.dirname(HERE)
ROCK = """badamier takamaka jackfruit pisonia vacoa mangrove coconut naupaka cocodemer cocodemer_m cocodemer_nut latanier palmiste fern nestfern gecko
flyingfox frog millipede orchid pitcher vanilla barnacles rockcrab rockskipper pool tide_high tide_low grotto pond tortoise termites crestedtern day_golden day_noon rain noddy heron dragonfly""".split()
ANIMALS = "gecko flyingfox frog millipede rockcrab rockskipper tortoise termites crestedtern noddy heron dragonfly".split()
FILES = {re.match(r"b\d+", f).group(0): f for f in os.listdir(HERE) if re.match(r"b\d+.*\.py$", f)}; FILES["nod"] = "b20_noddy.py"


def specs_of(batch):
    got = []
    gen.build = lambda b, specs, *a, **k: got.append((specs, k))
    src = open(os.path.join(HERE, FILES[batch])).read().replace("from gen import *", "from gen import *\nbuild = __import__('gen').build")
    exec(compile(src, FILES[batch], "exec"), {"__file__": os.path.join(HERE, FILES[batch]), "__name__": "again"})
    return got


def jobs_for(slugs):
    by = {}
    for s in slugs:
        b, n = prep_images.P[s][0].split("/"); by.setdefault(b, []).append((s, n))
    out = []
    # (what leaves rain, night or another tide behind comes last; and every batch begins at midday in the dry)
    for b, want in sorted(by.items(), key=lambda x: (x[0] in ("b8", "b9"), x[0])):
        out.append({"kind": "tod", "preset": 0, "frames": 20})
        out.append({"kind": "expr", "frames": 40, "exprs": ["main.get_node('IslandLife/Tide').set_state(0, true)", "main.get_node('DayCycle').set('moon_state', 0)", "main.get_node('DayCycle').get('_label').set_visible(false)", "main.get_node('DayCycle').get('_hint').set_visible(false)", gen.MS + ".free_cam()"]})
        for specs, kw in specs_of(b):
            pre = kw.get("pre") or []
            if pre: out.append({"kind": "expr", "frames": 5, "exprs": pre})
            for sp in specs:
                if "jobs" in sp:
                    names = {n + ".png": s for s, n in want}
                    if not any(j.get("out") in names for j in sp["jobs"]): continue
                    out.append({"kind": "expr", "frames": 5, "exprs": [gen.MS + ".free_cam()"]})
                    last = max(i for i, j in enumerate(sp["jobs"]) if j.get("out") in names)
                    for j in sp["jobs"][:last + 1]:
                        if j.get("out") and j["out"] not in names: continue
                        if j["kind"] == "expr" and any("save(" in e or "probe(" in e for e in j["exprs"]): continue
                        j = copy.deepcopy(j)
                        if j.get("out"): j["out"] = names[j["out"]] + "_0.png"
                        out.append(j)
                    continue
                if any("Tide" in e for e in sp.get("setup") or []) and not any(n.rsplit("_", 1)[0] == sp["name"] for _, n in want):
                    out.append(dict(copy.deepcopy(sp), offs=[]))
                hits = [(s, n) for s, n in want if n.rsplit("_", 1)[0] == sp["name"]]
                for s, n in hits:
                    q = copy.deepcopy(sp); q["name"] = s
                    if s not in ANIMALS: q["offs"] = [sp["offs"][int(n.rsplit("_", 1)[1])]]
                    out.append(q)
    return out


def run(part, items):
    """gen.build's own way of turning a spec into jobs, without its waiting for the game."""
    keep = subprocess.run; made = {}
    def fake(cmd, **k): made["cmd"] = cmd; raise StopIteration
    gen_build = ORIG; subprocess.run = fake
    try: gen_build("again", [i if "jobs" in i or "offs" in i else {"jobs": [i]} for i in items], warmup=750)
    except StopIteration: pass
    finally: subprocess.run = keep
    f = os.path.join(HERE, "again.json"); g = os.path.join(HERE, "again%d.json" % part); os.replace(f, g)
    cmd = made["cmd"][:-1] + [g]; cmd[cmd.index("--script"):cmd.index("--script")] = ["--position", "%d,40" % (part * 1520)]
    return subprocess.Popen(cmd, stdout=open(g[:-5] + ".log", "w"), stderr=subprocess.STDOUT)


ORIG = gen.build
if __name__ == "__main__":
    a = sys.argv[1:]
    if a[0] == "--take":
        from PIL import Image
        for s, k in (x.split("=") for x in a[1:]):
            f = os.path.join(MANUAL, "sources", prep_images.P[s][0] + ".jpg"); Image.open(os.path.join(OUT, "%s_%s.png" % (s, k))).convert("RGB").save(f, quality=93)
        prep_images.ONLY = [x.split("=")[0] for x in a[1:]]; prep_images.main(os.path.join(MANUAL, "sources")); sys.exit()
    slugs = ROCK if a[0] == "--all-rock" else a
    batches = sorted({prep_images.P[s][0].split("/")[0] for s in slugs}); half = {}
    for f in os.listdir(OUT) if os.path.isdir(OUT) else []: os.remove(os.path.join(OUT, f))
    size = {b: sum(prep_images.P[s][0].startswith(b + "/") * (5 if s in ANIMALS else 1) for s in slugs) + 3 for b in batches}; load = [0, 0]
    for b in sorted(batches, key=lambda b: -size[b]): i = load.index(min(load)); half[b] = i; load[i] += size[b]
    ps = [run(i, jobs_for([s for s in slugs if half[prep_images.P[s][0].split("/")[0]] == i])) for i in (0, 1) if load[i]]
    for p in ps:
        try: p.wait(420)
        except subprocess.TimeoutExpired: p.kill(); print("stopped: took too long")
    print(len(os.listdir(OUT)), "pictures")
