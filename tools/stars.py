"""Makes assets/models/stars.json, the star catalog of the night sky (scripts/star_map.gd).

    python3 -I tools/stars.py <stars.6.json of d3-celestial>

Source: github.com/ofrohn/d3-celestial, data/stars.6.json (c) 2015 Olaf Frohn, BSD 3-Clause
License (its text: THIRD-PARTY-LICENSES.txt); the measurements are those of XHIP, an extended
Hipparcos compilation (Anderson and Francis, 2012). Every star down to magnitude 6.0.
Written: right ascension and declination in degrees (turned from the equinox of 2000 to that
of 2027 for the slow swing of the earth's axis), magnitude, color index B-V.
"""
import json, math, sys

YEARS = 27.0
T = YEARS / 100.0
zeta, z, theta = (math.radians(s / 3600.0) for s in (2306.2181 * T, 2306.2181 * T, 2004.3109 * T))
out = []
for f in json.load(open(sys.argv[1]))["features"]:
    ra, dec = (math.radians(v) for v in f["geometry"]["coordinates"])
    p = f["properties"]
    a = math.cos(dec) * math.sin(ra + zeta)
    b = math.cos(theta) * math.cos(dec) * math.cos(ra + zeta) - math.sin(theta) * math.sin(dec)
    c = math.sin(theta) * math.cos(dec) * math.cos(ra + zeta) + math.cos(theta) * math.sin(dec)
    try:
        bv = float(p["bv"])
    except (TypeError, ValueError):
        bv = 0.4
    out.append((float(p["mag"]), round((math.degrees(math.atan2(a, b) + z)) % 360.0, 3), round(math.degrees(math.asin(c)), 3), bv))
out.sort()
flat = []
for mag, ra, dec, bv in out:
    flat += [ra, dec, round(mag, 2), round(bv, 2)]
with open(__file__.rsplit("/tools/", 1)[0] + "/assets/models/stars.json" if "/tools/" in __file__ else "assets/models/stars.json", "w") as fh:
    json.dump({"source": "d3-celestial (c) 2015 Olaf Frohn, BSD 3-Clause; data from XHIP", "fields": ["ra", "dec", "mag", "bv"], "stars": flat}, fh, separators=(",", ":"))
print(len(out), "stars; brightest", out[0])
