extends Node
## For the tests (tools/shot.gd: "add_tool('res://tools/rock_plants.gd', 'RockPlants')", then
## "main.get_node('RockPlants').report(main)"): which trees and palms run into a rock. Every
## granite mesh of the island goes into columns a meter wide; a point is in a rock if the rock's
## faces over it look up more often than down (which holds for boulders that overlap, too).
const CELL := 1.0
var _cols := {}


func build(main: Node) -> int:
	_cols.clear()
	var stone: Material = main.get_material("SeyGranite")
	var n := 0
	for g: Node in main.find_children("*", "GeometryInstance3D", true, false):
		var mesh: Mesh = null
		var xfs: Array = []
		if g is MeshInstance3D:
			mesh = (g as MeshInstance3D).mesh
			xfs = [(g as Node3D).global_transform]
		elif g is MultiMeshInstance3D and (g as MultiMeshInstance3D).multimesh:
			var mm := (g as MultiMeshInstance3D).multimesh
			mesh = mm.mesh
			for i in mm.instance_count:
				xfs.append((g as Node3D).global_transform * mm.get_instance_transform(i))
		if mesh == null or not (g as Node3D).visible:
			continue
		for s in mesh.get_surface_count():
			var m: Material = (g as GeometryInstance3D).material_override
			if m == null and g is MeshInstance3D:
				m = (g as MeshInstance3D).get_active_material(s)
			if m == null:
				m = mesh.surface_get_material(s)
			if m != stone:
				continue
			var a := mesh.surface_get_arrays(s)
			var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
			var ix: PackedInt32Array = a[Mesh.ARRAY_INDEX] if a[Mesh.ARRAY_INDEX] != null else PackedInt32Array(range(v.size()))
			for xf: Transform3D in xfs:
				n += 1
				for t in range(0, ix.size(), 3):
					add(xf * v[ix[t]], xf * v[ix[t + 1]], xf * v[ix[t + 2]])
	return n


func add(a: Vector3, b: Vector3, c: Vector3) -> void:
	for x in range(floori(minf(a.x, minf(b.x, c.x)) / CELL), floori(maxf(a.x, maxf(b.x, c.x)) / CELL) + 1):
		for z in range(floori(minf(a.z, minf(b.z, c.z)) / CELL), floori(maxf(a.z, maxf(b.z, c.z)) / CELL) + 1):
			var k := Vector2i(x, z)
			if not _cols.has(k):
				_cols[k] = []
			(_cols[k] as Array).append([a, b, c])


func inside(p: Vector3) -> bool:
	var sum := 0
	for t: Array in _cols.get(Vector2i(floori(p.x / CELL), floori(p.z / CELL)), []):
		var a: Vector3 = t[0]
		var b: Vector3 = t[1]
		var c: Vector3 = t[2]
		if maxf(a.y, maxf(b.y, c.y)) < p.y:
			continue
		var d := (b.x - a.x) * (c.z - a.z) - (c.x - a.x) * (b.z - a.z)
		if absf(d) < 1e-9:
			continue
		var u := ((p.x - a.x) * (c.z - a.z) - (c.x - a.x) * (p.z - a.z)) / d
		var w := ((b.x - a.x) * (p.z - a.z) - (p.x - a.x) * (b.z - a.z)) / d
		if u < 0.0 or w < 0.0 or u + w > 1.0 or a.y + u * (b.y - a.y) + w * (c.y - a.y) <= p.y:
			continue
		sum += 1 if d > 0.0 else -1
	return sum != 0


## How many of a mesh's points (every `step`th) are in a rock, and at most how high over the ground.
func count(mesh: Mesh, xf: Transform3D, step: int, ls: Node, above := 0.4) -> int:
	var n := 0
	for s in mesh.get_surface_count():
		var v: PackedVector3Array = mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]
		for i in range(0, v.size(), step):
			var p := xf * v[i]
			if _cols.has(Vector2i(floori(p.x / CELL), floori(p.z / CELL))) and p.y > float(ls.ground(p.x, p.z)) + above and inside(p):
				n += 1
	return n


func report(main: Node) -> String:
	var ls := main.get_node("Landscape")
	var out := PackedStringArray(["rocks: %d" % build(main)])
	var bad := 0
	for t: Dictionary in ls.tree_spots:
		var xf: Transform3D = t["xf"]
		var r := {}
		for part: String in ["Bark", "Twigs", "Leaves"]:
			var m: Mesh = ls._tree_parts.get("%s%s" % [t["kind"], part])
			if m:
				r[part] = count(m, xf, 1 if part != "Leaves" else 7, ls)
		if r.values().max() > 0:
			bad += 1
			out.append("%s at %s: %s, to the cave %.1f m" % [t["kind"], Vector2(xf.origin.x, xf.origin.z).snapped(Vector2(0.1, 0.1)), r, ls.cave_edge(Vector2(xf.origin.x, xf.origin.z))])
	out.append("trees: %d of %d run into a rock" % [bad, ls.tree_spots.size()])
	var palms := 0
	for t: Dictionary in ls.palm_trunks:
		var hit := 0
		for i in range(1, (t["pts"] as PackedVector3Array).size()):
			if inside(t["pts"][i]):
				hit += 1
		if hit > 0:
			palms += 1
			out.append("palm at %s: %d of its points" % [t["pts"][0], hit])
	out.append("palm trunks: %d of %d" % [palms, ls.palm_trunks.size()])
	return "\n" + "\n".join(out)


## The best way to turn the tree nearest to `at` on its own trunk (and, if turning does not do, to
## make it a little smaller): [turn in degrees, size, points in the rock] of the best five.
func turns(main: Node, at: Vector2) -> String:
	if _cols.is_empty():
		build(main)
	var ls := main.get_node("Landscape")
	var best_t: Dictionary = ls.tree_spots[0]
	for t: Dictionary in ls.tree_spots:
		var o: Vector3 = (t["xf"] as Transform3D).origin
		if Vector2(o.x, o.z).distance_to(at) < Vector2((best_t["xf"] as Transform3D).origin.x, (best_t["xf"] as Transform3D).origin.z).distance_to(at):
			best_t = t
	var xf: Transform3D = best_t["xf"]
	var res: Array = []
	for size: float in [1.0, 0.92, 0.85]:
		for a in range(0, 360, 10):
			var x := Transform3D(xf.basis * Basis(Vector3.UP, deg_to_rad(a)) * Basis.from_scale(Vector3.ONE * size), xf.origin)
			var n := 0
			for part: Array in [["Bark", 4, 5], ["Twigs", 14, 3], ["Leaves", 90, 1]]:
				var m: Mesh = ls._tree_parts.get("%s%s" % [best_t["kind"], part[0]])
				if m:
					n += count(m, x, part[1], ls) * int(part[2])
			res.append([a, size, n])
		res.sort_custom(func(p: Array, q: Array) -> bool: return p[2] < q[2])
		if res[0][2] == 0:
			break
	return "%s at %s: %s" % [best_t["kind"], xf.origin, res.slice(0, 7)]
