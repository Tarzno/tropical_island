extends Node3D
## What drips when it rains and for a good while after: the leaves, and the rims of the boulders.
## * The leaves: rain gathers on a crown and falls from the leaf tips in drops much bigger than the
##   rain's own, for some ten minutes after a shower. While the leaves are wet, every gust that goes through
##   them shakes down a small shower. The tips are the crowns' own (assets/models/leaf_drips.json,
##   made by tools/leaf_tips.gd): the lowest leaf of every patch.
## * The rocks: water runs over a boulder and lets go where the stone turns under; one who shelters
##   there (weather.gd keeps the rain off) looks out through a row of drops.
## Only around the walker: a drop cannot be made out further off. The falling and the splash are drawn as in
## the grotto (shaders/drip.gdshader). Created by island_life.gd after the weather, which it goes by.

const REACH := 8.0             # how far from the walker (m)
const TIPS := 190              # leaf tips that drip at a time
const RIMS := 40
const MOST := 380              # drops and splashes drawn
const FALL := 4.9

var leaf_wet := 0.0            # 0 dry .. 1 dripping
var tips: Array = []           # {"at", "land", "every", "next", "from"}
var rims: Array = []
var landed := 0                # (for the tests)
var found_last := 0
var too_low := 0
var collect_us := 0
var _ls: Node
var _player: Node3D
var _weather: Node
var _ambience: Node
var _daycycle: Node
var _rng := RandomNumberGenerator.new()
var _points := {}              # mesh name -> PackedVector3Array
var _crowns: Array = []        # [node, points, middle (world), radius]
var _collected := false
var _center := Vector3(1e6, 0, 0)
var _wanted: Array = []        # tips of the new place whose landing is still to be found
var _rock_rims := {}           # boulder number -> its rim points [{"at", "land", ...}]
var _rock_queue: Array = []
var _drops: Array = []         # [at, land y, seconds since it let go, size]
var _splashes: Array = []      # [place, seconds since, size, a number of its own]
var _mm: MultiMesh
var _node: MultiMeshInstance3D
var _mat: ShaderMaterial
var _gust_was := 1.0


func setup(ls: Node, player: Node3D, weather: Node) -> void:
	_ls = ls
	_player = player
	_weather = weather
	_ambience = get_node_or_null("../../Ambience")
	_daycycle = get_node_or_null("../../DayCycle")
	_rng.seed = 4242
	var f := FileAccess.open("res://assets/models/leaf_drips.json", FileAccess.READ)
	if f:
		var d: Dictionary = JSON.parse_string(f.get_as_text())
		for k: String in d:
			if k.ends_with(" top"):
				continue
			var a: Array = d[k]
			var pts := PackedVector3Array()
			for i in a.size() / 3:
				pts.append(Vector3(a[i * 3], a[i * 3 + 1], a[i * 3 + 2]) * 0.01)
			_points[k] = pts
	var quad := QuadMesh.new()
	_mm = MultiMesh.new()
	_mm.transform_format = MultiMesh.TRANSFORM_3D
	_mm.use_custom_data = true
	_mm.mesh = quad
	_mm.instance_count = MOST
	_mm.visible_instance_count = 0
	_mat = ShaderMaterial.new()
	_mat.shader = load("res://shaders/drip.gdshader")
	_mat.render_priority = 21
	_node = MultiMeshInstance3D.new()
	_node.name = "Drops"
	_node.multimesh = _mm
	_node.material_override = _mat
	_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_node.custom_aabb = AABB(Vector3(-1e5, -1e5, -1e5), Vector3(2e5, 2e5, 2e5))
	_node.visible = false
	add_child(_node)


## Every crown and bush that stands on the island (the full models: what is near the walker is drawn with them).
func _collect() -> void:
	_collected = true
	for n: Node in _ls.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.mesh == null or mi.visibility_range_begin > 0.0 or not _points.has(mi.mesh.resource_name):
			continue
		var box: AABB = mi.global_transform * mi.mesh.get_aabb()
		_crowns.append([mi, _points[mi.mesh.resource_name], box.get_center(), Vector2(box.size.x, box.size.z).length() * 0.5])


func _physics_process(_delta: float) -> void:
	if not _collected and _ls != null and Engine.get_physics_frames() > 30:
		# (while the game starts, not with the first drops)
		var t0 := Time.get_ticks_usec()
		_collect()
		collect_us = Time.get_ticks_usec() - t0
	if _ls == null or _player == null or (leaf_wet <= 0.0 and _weather.runoff <= 0.0):
		return
	var pp := _player.global_position
	if Vector2(pp.x - _center.x, pp.z - _center.z).length() > 2.0:
		_center = pp
		_gather(pp)
	# (a few rays in each frame: where the drops of the new tips land)
	for i in 8:
		if _wanted.is_empty():
			break
		var at: Vector3 = _wanted.pop_back()
		var land := _landing(at)
		if at.y - land.y > 0.25:
			tips.append({"at": at, "land": land, "every": exp(_rng.randf_range(log(0.5), log(3.6))), "next": _rng.randf_range(0.0, 5.0), "from": _rng.randf_range(0.03, 0.5)})
		else:
			too_low += 1
	if not _rock_queue.is_empty():
		_find_rim(_rock_queue.pop_back())
		_take_rims(pp)


## The tips around the walker's new place; those that are still near go on as they are.
func _gather(pp: Vector3) -> void:
	var had := {}
	var keep: Array = []
	for t: Dictionary in tips:
		var at: Vector3 = t["at"]
		if Vector2(at.x - pp.x, at.z - pp.z).length() < REACH:
			keep.append(t)
			had[Vector3i(at * 50.0)] = true
	tips = keep
	_wanted.clear()
	var found: Array = []
	for c: Array in _crowns:
		var m: Vector3 = c[2]
		if Vector2(m.x - pp.x, m.z - pp.z).length() > REACH + float(c[3]):
			continue
		var xf: Transform3D = (c[0] as Node3D).global_transform
		for p: Vector3 in c[1]:
			var at := xf * p
			var d := Vector2(at.x - pp.x, at.z - pp.z).length()
			# (more of them near by: that is where they are seen)
			if d < REACH and _rng.randf() > d / REACH * 0.75 and not had.has(Vector3i(at * 50.0)):
				found.append(at)
	found_last = found.size()
	while tips.size() + _wanted.size() < TIPS and not found.is_empty():
		var i := _rng.randi() % found.size()
		_wanted.append(found[i])
		found[i] = found[-1]
		found.pop_back()
	var rocks: Array = _weather._rocks if _weather.isle_ready else []
	_rock_queue.clear()
	for i in rocks.size():
		var b: AABB = rocks[i]
		if not _rock_rims.has(i) and Rect2(b.position.x, b.position.z, b.size.x, b.size.z).grow(REACH).has_point(Vector2(pp.x, pp.z)):
			_rock_queue.append(i)
	_take_rims(pp)


func _take_rims(pp: Vector3) -> void:
	rims.clear()
	for i: int in _rock_rims:
		for r: Dictionary in _rock_rims[i]:
			var at: Vector3 = r["at"]
			if rims.size() < RIMS and Vector2(at.x - pp.x, at.z - pp.z).length() < REACH + 3.0:
				rims.append(r)


func _query(from: Vector3, to: Vector3) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(from, to, 1)
	if _player is CollisionObject3D:
		q.exclude = [(_player as CollisionObject3D).get_rid()]
	return get_world_3d().direct_space_state.intersect_ray(q)


## Where a drop from `at` lands: the ground, a rock, a log; the water where that is higher.
func _landing(at: Vector3) -> Vector3:
	var g: float = _ls.ground(at.x, at.z)
	var hit := _query(at, Vector3(at.x, g - 0.5, at.z))
	var y: float = maxf((hit["position"] as Vector3).y if not hit.is_empty() else g, float(_ls.sea))
	return Vector3(at.x, y, at.z)


## The rim of boulder `i`: from the ground around it rays go straight up; where one meets the stone's underside
## and the next one the open sky, and the rain comes by there, a drop can let go.
func _find_rim(i: int) -> void:
	var out: Array = []
	_rock_rims[i] = out
	var b: AABB = _weather._rocks[i]
	var step := maxf(0.16, sqrt(b.size.x * b.size.z / 900.0))
	var w := int(b.size.x / step) + 3
	var h := int(b.size.z / step) + 3
	var under := PackedFloat32Array()
	under.resize(w * h)
	for k in h:
		for j in w:
			var x := b.position.x + (j - 1) * step
			var z := b.position.z + (k - 1) * step
			var y := maxf(float(_ls.ground(x, z)), float(_ls.sea)) + 0.12
			under[k * w + j] = 1e4
			if y > b.end.y:
				continue
			var hit := _query(Vector3(x, y, z), Vector3(x, b.end.y + 0.5, z))
			if not hit.is_empty():
				# (only the stone's own underside, and high enough to be an overhang)
				under[k * w + j] = (hit["position"] as Vector3).y if _weather._kind(hit) == 2 and (hit["normal"] as Vector3).y < -0.05 else -1.0
	for k in range(1, h - 1):
		for j in range(1, w - 1):
			var c := under[k * w + j]
			if c < 0.0 or c > 9e3:
				continue
			var x := b.position.x + (j - 1) * step
			var z := b.position.z + (k - 1) * step
			var floor_y := maxf(float(_ls.ground(x, z)), float(_ls.sea))
			if c - floor_y < 0.45:
				continue
			var open := false
			for o: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				if under[(k + o.y) * w + j + o.x] > 9e3:
					var beyond := Vector3(x + o.x * step * 1.5, c + 0.1, z + o.y * step * 1.5)
					if float(_weather._first_roof(beyond, 0)) < beyond.y:
						open = true
			if not open or _rng.randf() < 0.35:
				continue
			var at := Vector3(x, c - 0.015, z)
			var apart := true
			for r: Dictionary in out:
				if (r["at"] as Vector3).distance_to(at) < 0.28:
					apart = false
			if apart:
				out.append({"at": at, "land": Vector3(x, floor_y, z), "every": exp(_rng.randf_range(log(0.35), log(2.4))), "next": _rng.randf(), "from": _rng.randf_range(0.04, 0.4), "rock": i})


func _process(delta: float) -> void:
	if _ls == null or _player == null or _weather == null:
		return
	step(minf(delta, 0.1) * float(_weather.time_scale))


func step(dt: float) -> void:
	var rain: float = _weather.rain
	# the leaves are wet within a minute or two, and drip themselves dry in some ten
	leaf_wet += rain * (1.0 - leaf_wet) * dt / 40.0 - (1.0 - minf(rain * 6.0, 1.0)) * leaf_wet * dt / 200.0
	if leaf_wet < 0.03 and rain < 0.01:
		leaf_wet = 0.0
	var off: bool = _player.get("underwater") == true
	if off or (leaf_wet <= 0.0 and float(_weather.runoff) <= 0.0 and _drops.is_empty() and _splashes.is_empty()):
		_node.visible = false
		_drops.clear()
		_splashes.clear()
		return
	# a gust shakes them: as it rises, a handful at once
	var gust: float = _ambience.gust if _ambience else 1.0
	var shake := clampf((gust - _gust_was) / maxf(dt, 0.001) * 2.0, 0.0, 1.0) * clampf(gust - 0.6, 0.0, 1.0)
	_gust_was = gust
	_let_go(tips, leaf_wet, dt * (1.0 + 7.0 * shake))
	_let_go(rims, float(_weather.runoff), dt)
	_draw(dt)


func _let_go(from: Array, water: float, dt: float) -> void:
	for d: Dictionary in from:
		var least: float = d["from"]
		if water <= least:
			continue
		var flow := clampf((water - least) / (1.0 - least), 0.0, 1.0)
		d["next"] = float(d["next"]) - dt * (0.1 + 0.9 * flow)
		if float(d["next"]) <= 0.0:
			d["next"] = float(d["every"]) * _rng.randf_range(0.6, 1.5)
			if _drops.size() < MOST - 100:
				_drops.append([d["at"], (d["land"] as Vector3).y, 0.0, _rng.randf_range(0.75, 1.2)])


func _draw(dt: float) -> void:
	var n := 0
	var i := 0
	while i < _drops.size():
		var dr: Array = _drops[i]
		var age: float = float(dr[2]) + dt
		dr[2] = age
		var at: Vector3 = dr[0]
		# (the air holds a big drop at some 8 m/s)
		var y := at.y - (FALL * age * age if age < 0.8 else FALL * 0.64 + 7.84 * (age - 0.8))
		if y <= float(dr[1]):
			landed += 1
			if _splashes.size() < 95:
				_splashes.append([Vector3(at.x, float(dr[1]) + 0.012, at.z), 0.0, float(dr[3]), _rng.randf()])
			_drops[i] = _drops[-1]
			_drops.pop_back()
			continue
		var length := maxf(0.012, minf(9.8 * age, 7.84) * 0.02) * float(dr[3])
		_mm.set_instance_transform(n, Transform3D(Basis.IDENTITY, Vector3(at.x, y + length * 0.5, at.z)))
		_mm.set_instance_custom_data(n, Color(length, 0.0085 * float(dr[3]), 0.9, 0.0))
		n += 1
		i += 1
	i = 0
	while i < _splashes.size():
		var sp: Array = _splashes[i]
		var age: float = float(sp[1]) + dt
		sp[1] = age
		if age > 0.2:
			_splashes[i] = _splashes[-1]
			_splashes.pop_back()
			continue
		var f := age / 0.2
		_mm.set_instance_transform(n, Transform3D(Basis.IDENTITY, sp[0]))
		_mm.set_instance_custom_data(n, Color(lerpf(0.02, 0.075, sqrt(f)) * float(sp[2]), float(sp[3]), 0.6 * (1.0 - f), 1.0))
		n += 1
		i += 1
	_mm.visible_instance_count = n
	_node.visible = n > 0
	var night: float = _daycycle.night if _daycycle else 0.0
	_mat.set_shader_parameter("light", lerpf(1.0, 0.12, night) * lerpf(1.0, 0.8, float(_weather.overcast)))


# ------------------------------------------------------------------ for the tests
func report() -> Dictionary:
	var lo := 99.0
	var hi := 0.0
	for t: Dictionary in tips:
		var fall: float = (t["at"] as Vector3).y - (t["land"] as Vector3).y
		lo = minf(lo, fall)
		hi = maxf(hi, fall)
	return {"leaves wet": snappedf(leaf_wet, 0.01), "runoff": snappedf(float(_weather.runoff), 0.01), "crowns": _crowns.size(), "listed in (us)": collect_us, "tips here": tips.size(), "found": found_last, "waiting": _wanted.size(), "with something close under them": too_low, "falls (m)": [snappedf(lo, 0.1), snappedf(hi, 0.1)], "rims here": rims.size(), "rocks looked at": _rock_rims.size(),
		"in the air": _drops.size(), "landed": landed}


## The rims of every boulder at once: how many have one, and the one with the most drops (to go and look).
func all_rims() -> Dictionary:
	var with := 0
	var points := 0
	var t0 := Time.get_ticks_usec()
	var longest := 0
	var best: Array = []
	for i in (_weather._rocks as Array).size():
		if not _rock_rims.has(i):
			var t1 := Time.get_ticks_usec()
			_find_rim(i)
			longest = maxi(longest, Time.get_ticks_usec() - t1)
		var n: int = (_rock_rims[i] as Array).size()
		with += 1 if n > 0 else 0
		points += n
		if n > 0:
			best.append([n, i, ((_rock_rims[i][0] as Dictionary)["at"] as Vector3).snapped(Vector3.ONE * 0.1)])
	best.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	return {"boulders with a rim": with, "points": points, "ms in all": (Time.get_ticks_usec() - t0) / 1000, "longest (us)": longest, "most": best.slice(0, 12)}
