extends Node3D
## Where a bird can sit: places on the up-facing side of the trees' branches, on the topmost leaves of the shrubs
## and on the tops of boulders, found
## on the bark itself, tree by tree as somebody comes near, and kept. Each place
## knows how high it is over the ground and which way its branch runs, so that a bird sits across
## it. And how many leaves hang between a place and the walker's eyes (veil()): a bird on a branch
## deep in the leaves is not seen. For scripts/land_birds.gd, which creates this node.

const PER_STEP := 10           # points of a tree's bark tried in one physics step (of 200)
const LEAF := 0.35             # the grain of the leaf maps (m)

var trees := {}                # number of a tree in `wood` -> its places [{"at", "axis", "h", "rock"}]
var wood: Array = []           # every tree with branches that stands on the island: [middle (x, z), reach, top]
var crowns: Array = []         # every crown and bush: [node, its box in the world]
var stones: Array = []         # the same on the boulders' tops, and which boulders were looked at
var _stones_seen := {}
var _rocks: Array = []         # the boxes of all boulders
var _ls: Node
var _weather: Node
var _rng := RandomNumberGenerator.new()
var _queue: Array = []
var _around := Vector3(1e6, 0, 0)
var longest_what := ""
var longest := 0               # (for the tests) the dearest step so far (microseconds)
var _now := -1                 # the tree being looked at, and how many of its rays are done
var _done := 0
var _shrub_tops := {}          # name of a shrub's mesh -> its highest points (tools/leaf_tips.gd)
var _leaves := {}              # leaf mesh -> {number of a cell: true}: where its leaves are, in its own space
var _stored := {}              # what is worked out beforehand (_from_store())
var _near_crowns: Array = []   # those around the walker
var _mapping: Array = []       # the one being mapped: [its map, its points, how many are done]
var _maps: Array = []          # leaf meshes that are still to be mapped (one in a physics step)


func setup(ls: Node) -> void:
	_ls = ls
	_rng.seed = 5151


## All the wood and all the leaves (the trees of the start beach are in no list of the landscape's: they came
## with the first scene. So the meshes themselves are asked).
func _collect() -> void:
	for n: Node in _ls.get_parent().find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.mesh == null or mi.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY:
			continue
		var name_ := mi.mesh.resource_name
		var box: AABB = mi.global_transform * mi.mesh.get_aabb()
		var c := box.get_center()
		if is_bark(name_):
			wood.append([Vector2(c.x, c.z), Vector2(box.size.x, box.size.z).length() * 0.5, box.end.y, mi])
		elif is_far_crown(name_):
			crowns.append([mi, box])
		elif name_.begins_with("bushes_Bush") and name_.ends_with("Leaves"):
			wood.append([Vector2(c.x, c.z), Vector2(box.size.x, box.size.z).length() * 0.5, box.end.y, mi, true])
	for path: String in ["Landscape/Boulders", "Rocks"]:
		var n := _ls.get_parent().get_node_or_null(path)
		if n:
			for mi: MeshInstance3D in n.find_children("*", "MeshInstance3D", true, false):
				if mi.mesh:
					_rocks.append(mi.global_transform * mi.mesh.get_aabb())


func near(p: Vector3) -> void:
	if Vector2(p.x - _around.x, p.z - _around.z).length() < 5.0:
		return
	_around = p
	if wood.is_empty():
		_collect()
	_queue.clear()
	for i in wood.size():
		var d := (wood[i][0] as Vector2).distance_to(Vector2(p.x, p.z))
		if not trees.has(i) and d < 34.0:
			_queue.append([d, i])
	for i in _rocks.size():
		var o := (_rocks[i] as AABB).get_center()
		if not _stones_seen.has(i) and Vector2(o.x - p.x, o.z - p.z).length() < 34.0:
			_queue.append([Vector2(o.x - p.x, o.z - p.z).length(), -1 - i])
	_queue.sort()
	_queue.reverse()
	_near_crowns.clear()
	_maps.clear()
	for c: Array in crowns:
		if (c[1] as AABB).grow(30.0).has_point(Vector3(p.x, (c[1] as AABB).get_center().y, p.z)):
			_near_crowns.append(c)
			var mesh := (c[0] as MeshInstance3D).mesh
			if not _leaves.has(mesh) and not _maps.has(mesh):
				_maps.append(mesh)


func _physics_process(_delta: float) -> void:
	var t0 := Time.get_ticks_usec()
	_work()
	t0 = Time.get_ticks_usec() - t0
	if t0 > longest:
		longest = t0
		longest_what = "maps %d, tree %d" % [_maps.size(), _now]


## A little of what is to do: one leaf map, or a few points of one tree.
func _work() -> void:
	if not _maps.is_empty() or not _mapping.is_empty():
		_map_some()
		return
	if _now < 0:
		if _queue.is_empty():
			return
		var i := int(_queue.pop_back()[1])
		if i < 0:
			_look_stone(-1 - i)
			return
		_now = i
		_done = 0
		trees[i] = []
	if (wood[_now] as Array).size() > 4:
		_look_shrub(_now)
		_now = -1
		return
	if _look(_now, _done, PER_STEP):
		_now = -1
	_done += PER_STEP


func _ray(from: Vector3, to: Vector3) -> Dictionary:
	return get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, to, 1))


## Is this the bark of a tree with branches?
static func is_bark(name_: String) -> bool:
	return name_.ends_with("Bark") or "TakamakaTrunks" in name_


## What tools/leaf_tips.gd worked out beforehand: "maps" (the leaf maps) or "upper" (points on the upper
## side of the branches, by the bark mesh's name).
func _from_store(what: String, name_: String, none: Variant) -> Variant:
	if _stored.is_empty():
		var res: Resource = load("res://assets/models/leaf_maps.res")
		_stored = {"maps": res.get_meta("maps"), "upper": res.get_meta("upper")} if res else {"maps": {}, "upper": {}}
	return (_stored[what] as Dictionary).get(name_, none)


## Tries `n` points of tree `i` from number `from` on. True when it is done.
func _look(i: int, from: int, n: int) -> bool:
	var out: Array = trees[i]
	var mi: MeshInstance3D = wood[i][3]
	var pts: PackedVector3Array = _from_store("upper", mi.mesh.resource_name, PackedVector3Array())
	var xf := mi.global_transform
	for k in range(from, mini(from + n, pts.size())):
		var p := xf * pts[k]
		var g: float = maxf(_ls.ground(p.x, p.z), 0.0)
		if p.y - g < 1.2 or p.y - g > 10.0:
			continue
		var hit := _ray(p + Vector3(0, 0.25, 0), p - Vector3(0, 0.1, 0))
		if hit.is_empty() or (hit["normal"] as Vector3).y < 0.72 or _is_rock(hit):
			continue
		var at: Vector3 = hit["position"]
		var taken := false
		for o: Dictionary in out:
			if (o["at"] as Vector3).distance_to(at) < 0.35:
				taken = true
		if taken:
			continue
		var axis := _axis(at)
		if axis != Vector3.ZERO:
			out.append({"at": at, "axis": axis, "h": at.y - g, "rock": false})
	return from + n >= pts.size()


## The top of a shrub: the highest leaf of each patch, where the leaves are thick enough to bear a bird.
func _look_shrub(i: int) -> void:
	var mi: MeshInstance3D = wood[i][3]
	if _shrub_tops.is_empty():
		_shrub_tops[""] = PackedVector3Array()
		var f := FileAccess.open("res://assets/models/leaf_drips.json", FileAccess.READ)
		var d: Dictionary = JSON.parse_string(f.get_as_text()) if f else {}
		for k: String in d:
			if k.ends_with(" top"):
				var flat: Array = d[k]
				var pts := PackedVector3Array()
				for j in flat.size() / 3:
					pts.append(Vector3(flat[j * 3], flat[j * 3 + 1], flat[j * 3 + 2]) * 0.01)
				_shrub_tops[k.trim_suffix(" top")] = pts
	for v: Vector3 in _shrub_tops.get(mi.mesh.resource_name, PackedVector3Array()):
		var at := mi.global_transform * v - Vector3(0, 0.075, 0)       # (down among the topmost leaves)
		var a := _rng.randf() * TAU
		var g: float = maxf(_ls.ground(at.x, at.z), 0.0)
		if at.y - g > 0.8:
			(trees[i] as Array).append({"at": at, "axis": Vector3(cos(a), 0, sin(a)), "h": at.y - g, "rock": false, "shrub": true})


## The top of a boulder: a level place or two, a meter or more over the ground.
func _look_stone(i: int) -> void:
	_stones_seen[i] = true
	var b: AABB = _rocks[i]
	var o := b.get_center()
	var r := minf(b.size.x, b.size.z) * 0.5
	var got: Array = []
	for k in 24:
		var q := Vector2.from_angle(_rng.randf() * TAU) * (_rng.randf() * r * 0.6)
		var g: float = maxf(_ls.ground(o.x + q.x, o.z + q.y), 0.0)
		var hit := _ray(Vector3(o.x + q.x, b.end.y + 0.3, o.z + q.y), Vector3(o.x + q.x, g + 1.0, o.z + q.y))
		if not hit.is_empty() and (hit["normal"] as Vector3).y > 0.85 and _is_rock(hit):
			var a := _rng.randf() * TAU
			got.append({"at": hit["position"], "axis": Vector3(cos(a), 0, sin(a)), "h": (hit["position"] as Vector3).y - g, "rock": true})
	got.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["h"] > b["h"])
	stones.append_array(got.slice(0, 3))


func _is_rock(hit: Dictionary) -> bool:
	if _weather == null:
		_weather = get_node_or_null("../../Weather")
	return _weather != null and int(_weather._kind(hit)) != 0


## Which way the branch at `at` runs: the bark goes on a hand's width along it at both ends, and falls away
## to both sides (not on a trunk's broad fork, nor on a stub's end). ZERO: no branch to sit on.
func _axis(at: Vector3) -> Vector3:
	var best := Vector3.ZERO
	var least := 1e9
	var gone := 0
	for k in 8:
		var a := PI * k / 8.0
		var d := Vector3(cos(a), 0, sin(a)) * 0.13
		var ys: Array = []
		for s: float in [1.0, -1.0]:
			var p := at + d * s
			var h := _ray(p + Vector3(0, 0.16, 0), p - Vector3(0, 0.16, 0))
			if h.is_empty():
				break
			ys.append((h["position"] as Vector3).y)
		if ys.size() < 2:
			gone += 1
			continue
		# (a branch runs on evenly: up at one end as much as down at the other)
		var bend := absf((float(ys[0]) + float(ys[1])) * 0.5 - at.y)
		var slope := absf(float(ys[0]) - float(ys[1])) / 0.26
		if bend < 0.03 and slope < 0.75 and bend + slope * 0.05 < least:
			least = bend + slope * 0.05
			best = Vector3(d.x, (float(ys[0]) - float(ys[1])) * 0.5, d.z).normalized()
	return best if gone >= 2 else Vector3.ZERO


## The places from `r0` to `r1` meters around `around`, `lo` to `hi` over the ground.
func places(around: Vector3, r0: float, r1: float, lo: float, hi: float, with_stones := false) -> Array:
	var out: Array = []
	if with_stones:
		for p: Dictionary in stones:
			var ds := Vector2((p["at"] as Vector3).x - around.x, (p["at"] as Vector3).z - around.z).length()
			if ds >= r0 and ds <= r1 and float(p["h"]) >= 1.0:
				out.append(p)
	for i: int in trees:
		if (wood[i][0] as Vector2).distance_to(Vector2(around.x, around.z)) > r1 + float(wood[i][1]):
			continue
		for p: Dictionary in trees[i]:
			var d := Vector2((p["at"] as Vector3).x - around.x, (p["at"] as Vector3).z - around.z).length()
			if d >= r0 and d <= r1 and (float(p["h"]) >= lo or p.has("shrub") and float(p["h"]) >= minf(lo, 1.0)) and float(p["h"]) <= hi:
				out.append(p)
	return out


## Is this the simpler mesh of a crown (the one drawn at a distance)? Its leaves are mapped.
static func is_far_crown(name_: String) -> bool:
	return "_lod" in name_ and not "_lod2" in name_ and ("Leaves" in name_ or "L_Tree" in name_ or "Canopy" in name_ or "Fronds" in name_ or "Crown" in name_)


## The number of the cell a point of a crown is in.
static func cell(v: Vector3) -> int:
	var c := Vector3i((v / LEAF).floor()) + Vector3i(512, 512, 512)
	return ((c.x & 1023) << 20) | ((c.y & 1023) << 10) | (c.z & 1023)


## Where the leaves of a crown are (worked out beforehand: tools/leaf_tips.gd), some of it in each step.
func _map_some() -> void:
	if _mapping.is_empty():
		var mesh: Mesh = _maps.pop_back()
		_leaves[mesh] = {}
		_mapping = [_leaves[mesh], _from_store("maps", mesh.resource_name, PackedInt32Array()), 0]
		return
	var map: Dictionary = _mapping[0]
	var cells: PackedInt32Array = _mapping[1]
	var i: int = _mapping[2]
	var end := mini(i + 4000, cells.size())
	while i < end:
		map[cells[i]] = true
		i += 1
	_mapping[2] = i
	if i >= cells.size():
		_mapping = []


## How many patches of leaves the line from `eye` to a bird at `at` goes through.
func veil(eye: Vector3, at: Vector3) -> int:
	var to := at + Vector3(0, 0.12, 0)
	var n := int(eye.distance_to(to) / (LEAF * 0.7)) + 1
	var count := 0
	for c: Array in _near_crowns:
		if not (c[1] as AABB).intersects_segment(eye, to):
			continue
		var mi: MeshInstance3D = c[0]
		var map: Dictionary = _leaves.get(mi.mesh, {})
		var inv := mi.global_transform.affine_inverse()
		var a := inv * eye
		var b := inv * to
		var last := -1
		for k in range(1, n + 1):
			var q := cell(a.lerp(b, float(k) / n))
			if q != last and map.has(q):
				count += 1
			last = q
	return count


## Another place on the same branch, `off` meters along it from `p`; empty if the branch does not go on there.
func beside(p: Dictionary, off: float) -> Dictionary:
	if p.has("shrub"):
		return {}
	var q := (p["at"] as Vector3) + (p["axis"] as Vector3) * off
	var h := _ray(q + Vector3(0, 0.12, 0), q - Vector3(0, 0.12, 0))
	if h.is_empty() or (h["normal"] as Vector3).y < 0.65:
		return {}
	return {"at": h["position"], "axis": p["axis"], "h": p["h"], "rock": p["rock"]}


# ------------------------------------------------------------------ for the tests
func report() -> Dictionary:
	var n := 0
	var bands := [0, 0, 0, 0]
	var none := 0
	var shrubs := 0
	for i: int in trees:
		n += (trees[i] as Array).size()
		none += 1 if (trees[i] as Array).is_empty() else 0
		for p: Dictionary in trees[i]:
			if p.has("shrub"):
				shrubs += 1
				continue
			bands[0 if p["h"] < 2.5 else (1 if p["h"] < 4.0 else (2 if p["h"] < 6.0 else 3))] += 1
	return {"trees": trees.size(), "crowns here": _near_crowns.size(), "leaf maps": _leaves.size(), "to do": _queue.size() + _maps.size(), "longest step (us)": [longest, longest_what], "without a place": none, "places": n, "on boulders": stones.size(), "on shrubs": shrubs, "under 2.5 m, 4 m, 6 m, higher": bands}


## The trees and boulders within `r` of `p`: where, how far they reach, how many places.
func list(p: Vector3, r: float) -> Array:
	var out: Array = []
	for i in wood.size():
		var d := (wood[i][0] as Vector2).distance_to(Vector2(p.x, p.z))
		if d < r:
			out.append([snappedf(d, 1.0), (wood[i][0] as Vector2).snapped(Vector2.ONE), snappedf(wood[i][1], 0.1), snappedf(wood[i][2], 0.1), (trees[i] as Array).size() if trees.has(i) else -1])
	out.sort()
	for i in _rocks.size():
		var o := (_rocks[i] as AABB).get_center()
		if Vector2(o.x - p.x, o.z - p.z).length() < r:
			out.append(["rock", Vector2(o.x, o.z).snapped(Vector2.ONE), snappedf((_rocks[i] as AABB).end.y, 0.1)])
	return out
