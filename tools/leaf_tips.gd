extends SceneTree
## Where the drops fall from (scripts/leaf_drips.gd): for every leaf mesh of the island the points that hang
## lowest, one for every patch of 45 cm of its crown as seen from below; and for every shrub the highest leaves,
## where a bird can sit ("<mesh name> top", scripts/perches.gd). And for every crown's simpler mesh (_lod) the
## cells of 35 cm that hold leaves, with points on the upper side of the branches, to assets/models/leaf_maps.res
## (perches.gd). The points go to
## assets/models/leaf_drips.json (mesh name -> [x, y, z, ...] in the mesh's own space, centimeters).
## Run it again when the trees, palms or bushes are made anew:
##   godot --headless --path . --script tools/leaf_tips.gd
const FILES := ["leaves", "leaves_b", "leaves_c", "leaves_d", "bushes", "palms", "endemic_palms", "forest_trees", "jackfruit", "pisonia", "trees", "takamaka_canopy", "mangroves"]
const PATCH := 0.45
const Perches := preload("res://scripts/perches.gd")
const MOST := 90

func _initialize() -> void:
	var out := {}
	var g := RandomNumberGenerator.new()
	g.seed = 5
	for f: String in FILES:
		var path := "res://assets/models/%s.glb" % f
		if not ResourceLoader.exists(path):
			continue
		var scene := (load(path) as PackedScene).instantiate()
		for mi: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
			var name_ := mi.mesh.resource_name
			var low := name_.to_lower()
			if out.has(name_) or "_lod" in low or not ("leaves" in low or "frond" in low or "crown" in low or "canopy" in low):
				continue
			var cells := {}
			for s in mi.mesh.get_surface_count():
				for v: Vector3 in mi.mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]:
					var c := Vector2i(floori(v.x / PATCH), floori(v.z / PATCH))
					if not cells.has(c) or v.y < (cells[c] as Vector3).y:
						cells[c] = v
			var pts := cells.values()
			while pts.size() > MOST:
				pts.remove_at(g.randi() % pts.size())
			var flat: Array = []
			for p: Vector3 in pts:
				flat.append_array([roundi(p.x * 100.0), roundi(p.y * 100.0), roundi(p.z * 100.0)])
			out[name_] = flat
			if "Bush" in name_:
				out[name_ + " top"] = _tops(mi.mesh)
			print(name_, ": ", cells.size(), " patches, ", pts.size(), " kept")
		scene.free()
	var maps := {}
	for f: String in FILES + ["leaves_lod", "fronds_lod", "takamaka_canopy_lod"]:
		var path := "res://assets/models/%s.glb" % f
		if not ResourceLoader.exists(path):
			continue
		var scene := (load(path) as PackedScene).instantiate()
		for mi: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
			var name_ := mi.mesh.resource_name
			if maps.has(name_) or not Perches.is_far_crown(name_):
				continue
			var cells := {}
			for s in mi.mesh.get_surface_count():
				for v: Vector3 in mi.mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]:
					cells[Perches.cell(v)] = true
			maps[name_] = PackedInt32Array(cells.keys())
		scene.free()
	# the bark: 200 points of each tree that look up, well mixed
	var upper := {}
	for f: String in FILES + ["groundcover"]:
		var path := "res://assets/models/%s.glb" % f
		if not ResourceLoader.exists(path):
			continue
		var scene := (load(path) as PackedScene).instantiate()
		for mi: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
			var name_ := mi.mesh.resource_name
			if upper.has(name_) or not Perches.is_bark(name_):
				continue
			var all := PackedVector3Array()
			var low := mi.mesh.get_aabb().position.y + 1.2
			for s in mi.mesh.get_surface_count():
				var arr := mi.mesh.surface_get_arrays(s)
				for j in (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size():
					if arr[Mesh.ARRAY_NORMAL][j].y > 0.75 and arr[Mesh.ARRAY_VERTEX][j].y > low:
						all.append(arr[Mesh.ARRAY_VERTEX][j])
			var out_ := PackedVector3Array()
			for k in mini(200, all.size()):
				out_.append(all[g.randi() % all.size()])
			upper[name_] = out_
		scene.free()
	var res := Resource.new()
	res.set_meta("upper", upper)
	print("bark: ", upper.size(), " trees")
	res.set_meta("maps", maps)
	print("leaf maps: ", maps.size(), " crowns, saved: ", error_string(ResourceSaver.save(res, "res://assets/models/leaf_maps.res", ResourceSaver.FLAG_COMPRESS)))
	var fa := FileAccess.open("res://assets/models/leaf_drips.json", FileAccess.WRITE)
	fa.store_string(JSON.stringify(out))
	fa.close()
	quit()


## The highest leaf of each patch of 30 cm where the leaves are thick enough to bear a bird; six at most.
func _tops(mesh: Mesh) -> Array:
	var box := mesh.get_aabb()
	var best := {}
	var many := {}
	for v: Vector3 in mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
		if v.y < box.position.y + box.size.y * 0.6:
			continue
		var c := Vector2i(floori(v.x / 0.3), floori(v.z / 0.3))
		many[c] = int(many.get(c, 0)) + 1
		if not best.has(c) or v.y > (best[c] as Vector3).y:
			best[c] = v
	var order := best.keys()
	order.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return (best[a] as Vector3).y > (best[b] as Vector3).y)
	var got: Array = []
	for c: Vector2i in order:
		var free: bool = int(many[c]) > 25
		for o: Vector3 in got:
			free = free and o.distance_to(best[c]) > 0.4
		if free and got.size() < 6:
			got.append(best[c])
	var flat: Array = []
	for p: Vector3 in got:
		flat.append_array([roundi(p.x * 100.0), roundi(p.y * 100.0), roundi(p.z * 100.0)])
	return flat
