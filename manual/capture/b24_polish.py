"""Version 1.1, the manual looked through: `python3 b24_polish.py land|air|reef|coral|again [window position]` (each a
game of its own, side by side) -> shots/b24<part>/. The animals whose pictures were cut off, dark or hidden."""
import sys
from gen import *
part = sys.argv[1]
CR = N('Critters'); SL = N('SmallLand'); SB = N('ShoreBirds'); RL = N('ReefLife'); SBD = N('Seabed'); CO = "main.get_node('Colony')"
HIDE = ["main.get_node('DayCycle').get('_label').set_visible(false)", "main.get_node('DayCycle').get('_hint').set_visible(false)"]
def eight(r, h, n=8): return [(round(r * math.cos(6.2832 * k / n + .4), 3), h, round(r * math.sin(6.2832 * k / n + .4), 3)) for k in range(n)]
import math
def stay(p): return [MS + ".player(%s)" % p, MS + ".aim(%s, Vector3(3, 1, 3), 40, false)" % p]
specs = [dict(name="warm", tod=0, target=V(0, 3, 0), offs=[(5, 1, 5)], wait=60)]
if part == "land":
    for i in range(12): specs.append(dict(name="skink%d" % i, target=arr(IL, '_skinks', [i, 'node']), offs=[(.2, .16, .2), (-.2, .16, -.14)], fov=34, stand=9, wait=50))
    PF = MS + ".tree('Taka0', 0) + Vector3(2.5, 0.2, 2.5)"
    specs.append(dict(name="milli", setup=stay(PF) + [SL + ".set('force', 1)"], setup_wait=700, target=SL + ".nearest(1)", player=PF, offs=eight(.3, .26), fov=36, wait=40))
    specs.append(dict(name="snail", target=SL + ".nearest(2)", player=PF, offs=eight(.24, .12), fov=36, lift=(0, .025, 0), wait=40))
elif part == "air":
    PE = V(-12, 1.2, 25); PP = V(-52, 3.6, -101)
    specs.append(dict(name="b", setup=stay(PE), setup_wait=300, target=PE, player=PE, offs=[(3, 1, 3)], wait=10))
    for i in range(6): specs.append(dict(name="bfly%d" % i, target=arr(CR, 'butterflies', [i, 'node']), player=PE, offs=[(.17, .09, .17), (-.17, .12, .17), (.05, .26, .08), (.2, .12, -.2)], fov=34, wait=17))
    for i in range(3): specs.append(dict(name="frigd%d" % i, target=arr(CO, '_displays', [i, 'node']), offs=eight(2.3, .5), fov=34, wait=40))
    for i in range(4): specs.append(dict(name="sooty%d" % i, target=arr(SB, 'sooty_standing', [i, 'root']), offs=ring(.7, .2), fov=34, lift=(0, .12, 0), wait=40))
    for i in range(3): specs.append(dict(name="dragon%d" % i, setup=stay(PP) if i == 0 else None, setup_wait=300, target=arr(CR, 'dragonflies', [i, 'node']), player=PP, offs=[(.16, .12, .16), (-.16, .1, .16), (.16, .02, -.16), (-.16, .05, -.16), (.04, .22, .06)], fov=34, wait=22))
elif part == "reef":
    for kind in (0, 1):
        for i in range(4): specs.append(dict(name="anem%d%d" % (kind, i), target=MS + ".pick(%s, 'anemones', 'kind', %d, %d, 'pos')" % (RL, kind, i), offs=eight(.42, .26, 5), fov=36, lift=(0, .11, 0), stand=8, wait=45))
    for i in range(6): specs.append(dict(name="moray%d" % i, target=arr(RL, 'morays', [i, 'node']), offs=[(.25, .12, -.62), (-.25, .12, -.62), (.6, .15, -.3), (-.6, .15, -.3)], local=True, fov=34, stand=9, wait=50))
elif part == "again":      # (what the first round did not catch: a skink in the sun, a whole millipede on the ground, the honeycomb moray's head)
    for i in (0, 2, 4): specs.append(dict(name="moray%d" % i, target=arr(RL, 'morays', [i, 'node']), offs=[(.55, .3, -1.35), (-.55, .3, -1.35), (.95, .25, -.95), (-.95, .25, -.95), (0, .6, -1.3)], local=True, lift=(0, .03, 0), fov=36, stand=9, wait=50))
    for i in (1, 3, 6, 7, 8, 10, 11): specs.append(dict(name="skink%d" % i, tod=1 if i == 1 else None, target=arr(IL, '_skinks', [i, 'node']), offs=[(.26, .2, .22), (-.24, .2, -.2)], fov=36, stand=9, wait=45))
    PF = MS + ".tree('Taka0', 0) + Vector3(2.5, 0.2, 2.5)"
    for i in range(7): specs.append(dict(name="milli%d" % i, setup=stay(PF) + [SL + ".set('force', 1)"] if i == 0 else None, setup_wait=600, target=arr(SL, 'millipedes', [i, 'head']), player=PF, offs=[(.26, .3, .2), (-.24, .3, -.22)], fov=50, wait=40))
else:
    for i in range(12): specs.append(dict(name="clam%d" % i, target=arr(SBD, 'clam_spots', [i]), offs=[(.38, .42, .38), (-.38, .42, -.38)], fov=40, lift=(0, .1, 0), wait=40))
    for i in range(8): specs.append(dict(name="leath%d" % i, target=MS + ".coral(10, %d)" % i, offs=[(.75, .65, .5), (-.5, .65, -.75)], fov=45, lift=(0, .12, 0), wait=40))
    for i in range(6): specs.append(dict(name="tab%d" % i, target=MS + ".coral(4, %d)" % i, offs=[(1.9, 1.15, 1.3), (-1.3, 1.15, -1.9)], fov=50, lift=(0, .35, 0), wait=40))
    for i in range(4): specs.append(dict(name="eel%d" % i, target=arr(RL, 'colonies', [i, 'pos']), offs=[(.6, .3, .5), (-.5, .3, .6), (.6, .22, -.6)], fov=36, lift=(0, .2, 0), stand=22, wait=60))
build("b24" + part, specs, warmup=500, pre=HIDE + ([MS + ".set('clear', 0.2)"] if part == "coral" else []), res="1080x720", pos=sys.argv[2] if len(sys.argv) > 2 else None)
