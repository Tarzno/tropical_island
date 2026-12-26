"""Version 1.1, second part: `python3 b23_cleaners.py station|tortoise|perch` (each a game of its own) ->
shots/b23<part>/. The cleaner wrasses with a client that is called to their station, the
tortoises with their new shells and skin, the land birds up on a branch or a shrub."""
import sys
from gen import *
part = sys.argv[1]
CL = "main.get_node('IslandLife/ReefLife/Cleaners')"; LB = N('LandBirds')
HIDE = ["main.get_node('DayCycle').get('_label').set_visible(false)", "main.get_node('DayCycle').get('_hint').set_visible(false)", "add_tool('res://tools/swimmer_test.gd', 'ST')"]
def arr(node, prop, keys): return MS + ".g(%s, '%s', %s)" % (node, prop, json.dumps(keys).replace('"', "'"))
FAST, SLOW = "main.get_node('ST').speed(4.0)", "main.get_node('ST').speed(1.0)"
if part == "station":
    spot = CL + ".stations[1]['spot']"
    specs = [dict(name="go", target=spot, offs=[(3, 0.3, 3)], setup=[CL + ".call_now(1)"], setup_wait=30, wait=200, stand=6)] + \
            [dict(name="w%02d" % k, target=CL + ".marker(%d)" % (2 + k % 2), offs=[[(0.3, 0.05, -0.3), (-0.3, 0.06, 0.3), (0.34, 0.06, 0.24), (-0.32, 0.05, -0.28)][k // 2 % 4]], fov=46, wait=45, stand=6) for k in range(22)]
elif part == "tortoise":
    specs = [dict(name="tort", target=arr(IL, '_torts', [0, 'node']), offs=[(1.5, 0.6, -1.7), (1.2, 0.5, -1.9), (-1.2, 0.55, -1.8), (-1.5, 0.6, -1.6), (0.7, 0.55, -2.1), (1.9, 0.75, -1.2)], local=True, fov=38, lift=(0, 0.33, -0.25), wait=60),
             dict(name="tortf", target=arr(IL, '_torts', [1, 'node']), offs=[(1.7, 0.7, -1.3), (-1.7, 0.7, -1.2), (1.9, 0.8, 0.6)], local=True, fov=42, lift=(0, 0.3, 0), wait=60)]
else:
    at = "Vector3(-45, main.get_node('Landscape').ground(-45, -40) + 0.2, -40)"
    specs = [dict(name="go", target=at, player=at, offs=[(2, 1, 2)], wait=600)]
    for i, kind in ((2, "fody"), (3, "robin")):
        specs += [dict(name="go" + kind, target=at, player=at, setup=[LB + ".summon()"], setup_wait=500, setup_after=[LB + ".up_now(%d)" % i], after_wait=420, offs=[(2, 1, 2)], wait=5),
                  dict(name=kind, target=arr(LB, 'groups', [i, 'birds', 0, 'root']), player=at, offs=[(0.5, 0.12, 0.3), (-0.5, 0.12, 0.3), (0.4, 0.15, -0.45), (-0.4, 0.15, -0.45)], fov=32, lift=(0, 0.06, 0), wait=20)]
build("b23" + part, specs, warmup=900 if part == "station" else 200, pre=HIDE, res="900x600")
