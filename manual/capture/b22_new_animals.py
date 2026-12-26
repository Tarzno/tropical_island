"""The animals of version 1.1: `python3 b22_new_animals.py snapper|young|dusk|sand` (each a game of its own, so
that they can run side by side) -> shots/b22<part>/. The red snappers are called to a swimmer; the
cockroaches are taken at dusk in the forest and by the moon on the beach."""
import sys
from gen import *
part = sys.argv[1]
SN = "main.get_node('IslandLife/ReefLife/Snappers')"; CO = N('Cockroaches'); SL = N('SmallLand')
HIDE = ["main.get_node('DayCycle').get('_label').set_visible(false)", "main.get_node('DayCycle').get('_hint').set_visible(false)"]
def arr(node, prop, keys): return MS + ".g(%s, '%s', %s)" % (node, prop, json.dumps(keys).replace('"', "'"))
side = lambda r, h: [(r, h, 0), (-r, h, 0), (r * .8, h, -r * .6), (-r * .8, h, -r * .6)]
if part == "snapper":
    specs = [dict(name="snap", target=arr(SN, 'fish', [0, 'node']), offs=side(1.15, 0.12), local=True, fov=40, wait=50, stand=9),
             dict(name="snapfar", target=arr(SN, 'fish', [0, 'node']), offs=[(2.2, 0.5, -1.5), (-2.2, 0.7, 1.5)], local=True, fov=65, wait=50, stand=9)]
elif part == "young":
    specs = [dict(name="young", target=arr(SN, 'fish', [1, 'node']), offs=side(1.0, 0.15) + [(1.4, 0.4, 1.0)], local=True, fov=42, wait=50, stand=9)]
else:
    DC = "main.get_node('DayCycle')"
    # dusk: the forest, a quarter after sunset; sand: under the palms of the start beach by the full moon
    x, z, yaw, hour = (-45, -40, 0.0, 18.35) if part == "dusk" else (-12, 20, 0.9, 21.5)
    PF = "Vector3(%d, main.get_node('Landscape').ground(%d, %d) + 0.1, %d)" % (x, x, z, z)
    specs = [dict(name="warm", clock=hour, setup=[DC + ".set_moon(1)", "main.get_node('Player').set('global_position', %s)" % PF, "main.get_node('Player').set('_yaw', %s)" % yaw,
                  MS + ".player(%s)" % PF, MS + ".aim(%s, Vector3(2, 1, 2), 60, false)" % PF], setup_wait=500, target=PF, player=PF, offs=[(2, 1, 2)], wait=10),
             dict(name="near", target=CO + ".nearest(false)", player=PF, offs=[(0.1, 0.1, 0.1), (-0.1, 0.1, 0.1), (0.1, 0.1, -0.1), (-0.1, 0.1, -0.1), (0.0, 0.15, 0.03)], fov=36, wait=12),
             dict(name="trunk", target=CO + ".nearest(true)", player=PF, offs=[(0.0, 0.17, 0.05), (0.08, 0.16, 0), (-0.08, 0.16, 0)], local=True, fov=36, wait=12),
             dict(name="eyes", target=CO + ".nearest(false)", player=PF, offs=[(0.9, 1.5, 0.9), (-1.0, 1.5, 0.8)], fov=50, wait=12)]
build("b22" + part, specs, warmup=900, pre=HIDE, res="1200x800")
