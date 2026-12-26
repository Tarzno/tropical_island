extends Node
## Does the tortoises' skin stay inside the shell? Added to a running game by the test driver
## (add_tool('res://tools/tortoise_fit.gd', 'FIT')); sweep() puts each tortoise through its poses
## (grazing, walking, looking about, pulled in, and halfway) and reports for every pose how far the
## skin stands out through the top of the shell, and how deep it reaches under the ground.
const CELL := 0.01
var _tops: Array = []      # height of the shell over its own ground, by cell
var _skin: Dictionary = {}


func _shell_top(mesh: Mesh) -> Dictionary:
	var a := mesh.surface_get_arrays(0)
	var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var idx: PackedInt32Array = a[Mesh.ARRAY_INDEX]
	var top := {}
	for i in range(0, idx.size(), 3):
		var p := v[idx[i]]; var q := v[idx[i + 1]]; var r := v[idx[i + 2]]
		# (triangles are about a cell in size: their corners and middles are enough)
		for w in [p, q, r, (p + q) / 2.0, (q + r) / 2.0, (p + r) / 2.0, (p + q + r) / 3.0]:
			var c := Vector2i(floori(w.x / CELL), floori(w.z / CELL))
			top[c] = maxf(top.get(c, -1.0), w.y)
	return top


func _posed(skel: Skeleton3D) -> Array:
	if _skin.is_empty():
		var mi := skel.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
		var a := mi.mesh.surface_get_arrays(0)
		_skin = {"v": a[Mesh.ARRAY_VERTEX], "b": a[Mesh.ARRAY_BONES], "w": a[Mesh.ARRAY_WEIGHTS], "skin": mi.skin}
	var m: Array[Transform3D] = []
	var sk: Skin = _skin["skin"]
	for i in sk.get_bind_count():
		var b := sk.get_bind_bone(i)
		if b < 0:
			b = skel.find_bone(sk.get_bind_name(i))
		m.append(skel.get_bone_global_pose(b) * sk.get_bind_pose(i))
	var v: PackedVector3Array = _skin["v"]; var bo: PackedInt32Array = _skin["b"]; var we: PackedFloat32Array = _skin["w"]
	var out := PackedVector3Array(); var main := PackedInt32Array()
	for i in range(0, v.size(), 3):          # every third point
		var p := Vector3.ZERO; var best := 0.0; var who := 0
		for k in 4:
			var w := we[i * 4 + k]
			if w > 0.0:
				p += m[bo[i * 4 + k]] * v[i] * w
				if w > best:
					best = w; who = bo[i * 4 + k]
		out.append(p); main.append(who)
	return [out, main, sk]


func check(t: Dictionary, k: int) -> String:
	var skel: Skeleton3D = t["skel"]
	if _tops.is_empty():
		for i in 2:
			_tops.append(_shell_top(load("res://scripts/island_life.gd").tortoise_shell(i)))
	var r := _posed(skel)
	var inv := (t["shell"] as Node3D).transform.affine_inverse()
	var out := {}
	var low := 0.0
	var lowest := ""
	for i in (r[0] as PackedVector3Array).size():
		var p: Vector3 = r[0][i]
		if p.y < low:
			low = p.y; lowest = (r[2] as Skin).get_bind_name(r[1][i])
		var q := inv * p
		var top: float = _tops[k].get(Vector2i(floori(q.x / CELL), floori(q.z / CELL)), 9.0)
		if q.y > top + 0.001:
			var n: String = (r[2] as Skin).get_bind_name(r[1][i])
			var o: Array = out.get(n, [0, 0.0])
			out[n] = [o[0] + 1, maxf(o[1], snappedf((q.y - top) * 1000.0, 1.0))]
	return "lowest %d mm (%s), through the shell (points, mm) %s" % [roundi(low * 1000.0), lowest, out]


func sweep() -> void:
	var life := get_tree().root.find_child("IslandLife", true, false)
	for k in 2:
		var t: Dictionary = (life.get("_torts") as Array)[k]
		var keep := t.duplicate()
		for pose in [["graze", -0.53, 0.4, 0.0, 0.0], ["graze", -0.5, -0.3, 0.0, 0.0], ["walk", -0.1, 0.4, 0.0, 0.1], ["walk", -0.1, -0.4, 0.0, 0.35], ["walk", -0.1, 0.0, 0.0, 0.6], ["walk", -0.1, 0.0, 0.0, 0.85],
				["look", 0.5, 0.0, 0.0, 0.0], ["look", 0.5, 0.7, 0.0, 0.0], ["look", 0.5, -0.7, 0.0, 0.0], ["look", 0.5, 0.3, 0.1, 0.0], ["look", 0.5, 0.3, 0.2, 0.0], ["look", 0.5, 0.3, 0.3, 0.0], ["look", 0.5, 0.0, 0.4, 0.0], ["look", 0.5, 0.0, 0.5, 0.0], ["look", 0.0, 0.0, 0.6, 0.0], ["look", 0.0, 0.0, 0.7, 0.0], ["look", 0.0, 0.0, 0.85, 0.0], ["look", 0.5, 0.0, 1.0, 0.0]]:
			t["state"] = pose[0]; t["head_pitch"] = pose[1]; t["head_yaw"] = pose[2]; t["withdraw"] = pose[3]; t["phase"] = pose[4]
			t["timer"] = 100.0; t["bite_t"] = 0.0; t["speed"] = 0.11 if pose[0] == "walk" else 0.0; t["step"] = 0.24
			life.call("_update_tortoise", t, 0.0)
			print("FIT ", k, " ", pose, " -> ", check(t, k))
		t.merge(keep, true)


## The same while they live: `seconds` at four times the speed; halfway through somebody walks up to him,
## then away again. Also: how far a standing foot slides.
func soak(seconds: float) -> void:
	_left = seconds
	_all = seconds
	Engine.time_scale = 4.0


var _left := 0.0
var _all := 1.0
var _n := 0
var _bad := {}
var _low := 0.0
var _slip := 0.0
var _slides: Array[float] = []
var _when := ""
var _feet := {}
var _seen := {}


func _process(delta: float) -> void:
	if _left <= 0.0:
		return
	_left -= delta
	_n += 1
	var life := get_tree().root.find_child("IslandLife", true, false)
	var torts := life.get("_torts") as Array
	var him := (torts[0]["node"] as Node3D).global_position
	var part := 1.0 - _left / _all
	(life.get("_player") as Node3D).global_position = him + Vector3(1.2 if part > 0.5 and part < 0.65 else 6.0, 1.0, 0.0)
	for k in 2:
		var t: Dictionary = torts[k]
		var what: String = "hidden" if t["withdraw"] > 0.05 else t["state"]
		_seen["%d %s" % [k, what]] = _seen.get("%d %s" % [k, what], 0) + 1
		for leg in life.get("T_LEGS"):
			var u := fposmod(float(t["phase"]) - float(life.get("T_LEGS")[leg]), 1.0)
			var f: Vector3 = (t["skel"] as Skeleton3D).global_transform * (t["skel"] as Skeleton3D).get_bone_global_pose((t["parts"] as Dictionary)[leg.replace("Leg", "Foot")]).origin
			var id := "%d%s" % [k, leg]
			if what == "walk" and u > 0.05 and u < 0.7 and _feet.has(id):
				var v := Vector2(f.x - _feet[id].x, f.z - _feet[id].z).length() / delta * 1000.0
				_slides.append(v)
				if v > _slip:
					_slip = v
					_when = "%s u %.2f speed %.3f step %.3f delta %.4f" % [id, u, t["speed"], t["step"], delta]
			if what == "walk" and u > 0.05 and u < 0.7:
				_feet[id] = f
			else:
				_feet.erase(id)
		if _n % 12 == k * 6:
			var said := check(t, k)
			if not said.ends_with("{  }"):
				_bad[what] = said
			_low = minf(_low, float(said.get_slice(" ", 1)))
	if _left <= 0.0:
		Engine.time_scale = 1.0
		_slides.sort()
		print("SOAK ", _n, " frames, seen ", _seen, "; lowest ", _low, " mm; a standing foot slides, mm a second: half the time under ", snappedf(_slides[_slides.size() / 2], 0.1), ", 95 of 100 under ", snappedf(_slides[int(_slides.size() * 0.95)], 0.1), ", at most ", snappedf(_slip, 0.1), " (", _when, "); through the shell: ", _bad)
