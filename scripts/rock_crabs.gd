extends Node3D
## The rock crabs of the granite shores (Grapsus tenuicrustatus; the node is created by
## island_life.gd). They live at the water's edge and are at home on both sides of it: they
## graze the wet rock just above the waves, follow the tide up and down, now and then walk into
## the sea and come out again some way on, and when someone comes near they run: into the
## water and down the rock, or around to its far side. Under water and where the waves reach
## them they press themselves to the stone with their legs spread (M. M. Martinez, "Running in
## the surf", J. Exp. Biol. 204, 2001: so they withstand a much faster current, and run faster).
## Young ones live in and about the tide pools of the east headland.
## They walk on the rock's own surface, by rays: over edges and down steep sides, never onto
## sand, trees or driftwood. For the tests: report(), soak().

const Model := preload("res://scripts/rock_crab_model.gd")
const MOST := 96               # how many there are at the most, the young ones of the pools aside
const NEAR := 45.0             # nearer than this to the player they live; beyond, they only keep up with the tide
const FINE := 10.0             # nearer than this they stand on the rock with all their legs (more rays)

var rock_crabs: Array = []     # {"node", "shell", "size", "pos", "n", "side", "state", ...}
var _ls: Node
var _player: Node3D
var _rng := RandomNumberGenerator.new()
var _frame := 0
var _mat: ShaderMaterial
var _shade_mesh: PlaneMesh
var _shade_mat: ShaderMaterial
var _exclude: Array[RID] = []
var _pp := Vector3.ZERO
var _pspeed := 0.0
var _last_pp := Vector3.INF
var _kind_of := {}             # collision body -> [is rock, is the ground] of each of its shapes


func setup(ls: Node, player: Node3D) -> void:
	_ls = ls
	_player = player
	_rng.seed = 20261226
	if _player is CollisionObject3D:
		_exclude = [(_player as CollisionObject3D).get_rid()]


func _physics_process(delta: float) -> void:
	_frame += 1
	if _frame == 22:           # (the collision shapes are there after a few frames)
		_place()
	if _frame > 22 and _player:
		_update(delta)


# ------------------------------------------------------------------ the rock
func _ray(from: Vector3, to: Vector3) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(from, to)
	q.collision_mask = 1
	q.exclude = _exclude
	return get_world_3d().direct_space_state.intersect_ray(q)


## What a ray has hit: 2 a boulder, 1 the ground, 0 anything else (a trunk, a root, a log).
## (The collision shapes carry this mark for the rain's shadow: scripts/weather.gd.)
func _what(hit: Dictionary) -> int:
	var body: CollisionObject3D = hit["collider"] as CollisionObject3D
	if body == null:
		return 0
	var key := body.get_instance_id()
	if not _kind_of.has(key):
		_kind_of[key] = {}
	var known: Dictionary = _kind_of[key]
	var k := int(hit["shape"])
	if not known.has(k):
		var o: Node = body.shape_owner_get_owner(body.shape_find_owner(k)) as Node
		known[k] = int(o.get_meta("rain")) if o and o.has_meta("rain") else 0
	return known[k]


## Granite: a boulder, or ground that is bare rock (also below the waterline).
func _is_rock(hit: Dictionary) -> bool:
	var w := _what(hit)
	if w != 1:
		return w == 2
	var p: Vector3 = hit["position"]
	var img: Image = _ls._mask
	if img == null:
		return false
	var e: float = _ls.HM_EXT
	var u := int(clampf((p.x + e) / (2.0 * e) * img.get_width(), 0, img.get_width() - 1))
	var v := int(clampf((p.z + e) / (2.0 * e) * img.get_height(), 0, img.get_height() - 1))
	return img.get_pixel(u, v).g > 0.42


## The water's level for this crab: the sea's, or that of its pool once the tide has left it.
func _water(d: Dictionary) -> float:
	var s: float = _ls.sea
	return maxf(s, d["pool_y"]) if d["pool_y"] > -9.0 else s


# ------------------------------------------------------------------ placing
func _place() -> void:
	_mat = ShaderMaterial.new()
	_mat.shader = load("res://shaders/rock_crab.gdshader")
	var mesh := Model.crab()
	_shade_mesh = PlaneMesh.new()
	_shade_mesh.size = Vector2(0.23, 0.17)
	_shade_mat = ShaderMaterial.new()
	_shade_mat.shader = load("res://shaders/contact_shade.gdshader")
	var sea: float = _ls.sea
	# rocks at the waterline: [center, radius, how many to try for]
	var sites: Array = [[Vector3(8, 0, -70), 15.0, 12], [Vector3(-184, 0, -15), 17.0, 12], [Vector3(-181, 0, 9), 8.0, 4], [Vector3(-181, 0, -40), 8.0, 4]]
	var more: Array = []
	for b in _ls.boulder_spots:
		var c: Vector3 = b[0]
		var g: float = _ls.ground(c.x, c.z)
		if float(b[1]) >= 1.2 and g > -1.6 and g < 1.0:
			more.append([c, float(b[1]) * 0.6, 3 if float(b[1]) > 3.0 else 1])
	# (in a mixed order: so none of the shores goes without when the number is used up)
	for i in range(more.size() - 1, 0, -1):
		var j := _rng.randi() % (i + 1)
		var t: Array = more[i]
		more[i] = more[j]
		more[j] = t
	for s: Array in sites + more:
		var made := 0
		for k in 60:
			if made >= int(s[2]) or rock_crabs.size() >= MOST:
				break
			var a := _rng.randf() * TAU
			var r := sqrt(_rng.randf()) * float(s[1])
			var x: float = s[0].x + cos(a) * r
			var z: float = s[0].z + sin(a) * r
			var hit := _ray(Vector3(x, 9.0, z), Vector3(x, -1.5, z))
			if hit.is_empty() or not _is_rock(hit):
				continue
			var p: Vector3 = hit["position"]
			if p.y < sea + 0.05 or p.y > sea + 0.75 or (p.y > sea + 0.4 and k < 40) or (hit["normal"] as Vector3).y < 0.2 or _crowded(p, 0.3):
				continue
			_add(mesh, p, hit["normal"], _rng.randf_range(0.82, 1.18), -99.0, Vector2.ZERO)
			made += 1
	# the young of the tide pools: on the rock of the rim or just under water
	for tp: Dictionary in _ls.tide_pools:
		var at: Vector3 = tp["at"]
		var made := 0
		for k in 80:
			if made >= 2:
				break
			var a := _rng.randf() * TAU
			var r := _rng.randf_range(0.5, 1.15)
			var x := at.x + cos(a) * r * float(tp["rx"])
			var z := at.z + sin(a) * r * float(tp["rz"])
			var hit := _ray(Vector3(x, 1.5, z), Vector3(x, -1.5, z))
			if hit.is_empty() or not _is_rock(hit):
				continue
			var p: Vector3 = hit["position"]
			if p.y < at.y - 0.12 or p.y > at.y + 0.15 or _crowded(p, 0.5):
				continue
			_add(mesh, p, hit["normal"], _rng.randf_range(0.3, 0.46), at.y, Vector2(at.x, at.z))
			made += 1


func _crowded(p: Vector3, r: float) -> bool:
	for o: Dictionary in rock_crabs:
		if (o["pos"] as Vector3).distance_to(p) < r:
			return true
	return false


func _add(mesh: Mesh, p: Vector3, n: Vector3, size: float, pool_y: float, pool_at: Vector2) -> void:
	var root := Node3D.new()
	root.name = "RockCrab%d" % rock_crabs.size()
	add_child(root)
	var shell := MeshInstance3D.new()
	shell.mesh = mesh
	shell.material_override = _mat
	shell.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF      # (see shaders/contact_shade.gdshader)
	shell.visibility_range_end = 60.0
	shell.extra_cull_margin = 0.03
	root.add_child(shell)
	var shade := MeshInstance3D.new()
	shade.mesh = _shade_mesh
	shade.material_override = _shade_mat
	shade.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	shade.visibility_range_end = 25.0
	shade.position.y = 0.002
	root.add_child(shade)
	shell.set_instance_shader_parameter("tone", _rng.randf())
	shell.set_instance_shader_parameter("young", 1.0 if size < 0.6 else 0.0)
	var yaw := _rng.randf() * TAU
	var d := {"node": root, "shell": shell, "size": size, "pos": p, "n": n, "side": Vector3(cos(yaw), 0, sin(yaw)),
		"state": "sit", "timer": _rng.randf_range(0.5, 8.0), "v": 0.0, "gait": _rng.randf() * TAU, "dir": Vector3.ZERO,
		"band": _rng.randf_range(0.08, 0.6) if pool_y < -9.0 else _rng.randf_range(-0.04, 0.08),    # how far above the water it likes to sit
		"dip": _rng.randf_range(20.0, 160.0), "nerve": _rng.randf_range(0.8, 1.2), "low": 0.3, "wet": 0.0, "feed": 0.0, "graze": false,
		"pool_y": pool_y, "pool_at": pool_at, "blocked": 0, "deep": 0.4, "far_t": _rng.randf(), "home": p}
	rock_crabs.append(d)
	_pose(d, 99.0)


# ------------------------------------------------------------------ walking on the rock
## Uphill along the rock at the crab's place (or zero where it is level).
func _uphill(d: Dictionary) -> Vector3:
	var n: Vector3 = d["n"]
	var u := Vector3.UP - n * n.y
	if u.length() > 0.12:
		return u.normalized()
	# nearly level: which way does it rise a step further on?
	var p: Vector3 = d["pos"]
	var g := Vector3.ZERO
	for q: Vector3 in [Vector3.RIGHT, Vector3.LEFT, Vector3.FORWARD, Vector3.BACK]:
		var hit := _ray(p + q * 0.5 + Vector3.UP * 0.6, p + q * 0.5 - Vector3.UP * 0.9)
		g += q * ((hit["position"] as Vector3).y - p.y if not hit.is_empty() else -0.9)
	g -= n * g.dot(n)
	return g.normalized() if g.length() > 0.02 else Vector3.ZERO


## One step along the surface in direction t (a unit vector). False: nothing to walk on there.
func _step(d: Dictionary, t: Vector3, dist: float) -> bool:
	var p: Vector3 = d["pos"]
	var n: Vector3 = d["n"]
	if d.has("goal"):
		var to: Vector3 = d["goal"]
		d["pos"] = p.move_toward(to, maxf(dist * 1.7, 0.006))
		d["n"] = n.lerp(d["goal_n"], 0.2).normalized()
		if (d["pos"] as Vector3).distance_to(to) < 0.001:
			d.erase("goal")
		return true
	var ahead := dist + 0.05 * float(d["size"])
	# a steeper face right ahead, the surface itself, or the way down around an edge
	var hit := _ray(p + n * 0.035, p + n * 0.035 + t * ahead)
	if hit.is_empty():
		hit = _ray(p + t * dist + n * 0.1, p + t * dist - n * 0.16)
	if hit.is_empty():
		var q := p + t * (dist + 0.03) - n * 0.08
		hit = _ray(q, q - t * 0.22)
	if hit.is_empty() or not _is_rock(hit):
		return false
	var hp: Vector3 = hit["position"]
	var hn: Vector3 = hit["normal"]
	if hn.y < -0.15 or hn.dot(n) < -0.3 or hp.distance_to(p) > dist + 0.16 or hp.y < float(_ls.sea) - 1.4:
		return false
	if d["pool_y"] > -9.0 and Vector2(hp.x, hp.z).distance_to(d["pool_at"]) > 2.6 \
			and Vector2(hp.x, hp.z).distance_to(d["pool_at"]) > Vector2(p.x, p.z).distance_to(d["pool_at"]):
		return false
	# (not a jump but a quick scramble where the rock steps up or down)
	# (it steps over a drop or up a ledge a little at a time, over a few frames; `goal` is where it gets to)
	var most := maxf(dist * 1.7, 0.006)
	if hp.distance_to(p) > most * 1.05:
		d["goal"] = hp
		d["goal_n"] = hn
		return true
	d["pos"] = hp
	d["n"] = n.lerp(hn, 0.3).normalized()
	return true


## Sets the crab on the rock. Seen close it stands on the plane through four places under its
## legs, so that on rounded and broken stone the legs neither hang in the air nor sink in.
func _pose(d: Dictionary, dist: float) -> void:
	var n: Vector3 = d["n"]
	var x: Vector3 = d["side"]
	x -= n * x.dot(n)
	if x.length() < 0.1:
		x = n.cross(Vector3.FORWARD)
		if x.length() < 0.1:
			x = n.cross(Vector3.RIGHT)
	x = x.normalized()
	var z := x.cross(n).normalized()
	var p: Vector3 = d["pos"]
	var s: float = d["size"]
	if dist < FINE:
		var f: Array = []
		for q: Vector3 in [x * 0.07, -x * 0.07, z * 0.045, -z * 0.045]:
			var hit := _ray(p + q * s + n * 0.05, p + q * s - n * 0.05)
			f.append((hit["position"] as Vector3) if not hit.is_empty() else p + q * s)
		var fit := ((f[2] as Vector3) - (f[3] as Vector3)).cross((f[0] as Vector3) - (f[1] as Vector3)).normalized()
		if fit.dot(n) < 0.0:
			fit = -fit
		if fit.dot(n) > 0.6:
			n = fit
			x = (x - n * x.dot(n)).normalized()
			z = x.cross(n).normalized()
			# (the middle of the four places: on a ridge it straddles the top, in a dent it stands over it)
			var mid := ((f[0] as Vector3) + (f[1] as Vector3) + (f[2] as Vector3) + (f[3] as Vector3)) * 0.25
			p += n * clampf((mid - p).dot(n), -0.004, 0.02) * 0.6
	d["side"] = x
	var node: Node3D = d["node"]
	var want := Basis(x, n, z)
	if dist < FINE and d.has("basis"):
		want = Basis((d["basis"] as Basis).get_rotation_quaternion().slerp(want.get_rotation_quaternion(), 0.35))
	d["basis"] = want
	node.global_transform = Transform3D(want.scaled(Vector3.ONE * s), p)


# ------------------------------------------------------------------ living
func _tangent(d: Dictionary, v: Vector3) -> Vector3:
	var n: Vector3 = d["n"]
	var t := v - n * v.dot(n)
	if t.length() < 0.02:
		t = n.cross(Vector3.RIGHT if absf(n.x) < 0.8 else Vector3.FORWARD)
	return t.normalized()


func _any_way(d: Dictionary) -> Vector3:
	var a := _rng.randf() * TAU
	return _tangent(d, Vector3(cos(a), 0.0, sin(a)))


## Someone is near: down into the water if the way there does not lead past them, else away
## and around the rock. The neighbors start with it.
func _bolt(d: Dictionary, spread := true) -> void:
	var p: Vector3 = d["pos"]
	var away := _tangent(d, p - _pp)
	var down := -_uphill(d)
	var to_water := down != Vector3.ZERO and down.dot(away) > -0.35 and p.y - _water(d) < 1.3
	d["state"] = "dash" if to_water else "bolt"
	d["dir"] = (away * 0.7 + down).normalized() if to_water else away.rotated((d["n"] as Vector3).normalized(), _rng.randf_range(-0.5, 0.5))
	d["timer"] = _rng.randf_range(2.5, 4.0) if to_water else _rng.randf_range(0.8, 1.6)
	d["deep"] = _rng.randf_range(0.2, 0.65)
	d["blocked"] = 0
	if spread:
		for o: Dictionary in rock_crabs:
			if o != d and o["state"] in ["sit", "stroll", "seek"] and (o["pos"] as Vector3).distance_to(p) < 1.2 and _rng.randf() < 0.6:
				_bolt(o, false)


func _update(delta: float) -> void:
	_pp = _player.global_position + Vector3(0, 0.9, 0)
	if _last_pp != Vector3.INF:
		_pspeed = lerpf(_pspeed, minf(_pp.distance_to(_last_pp) / maxf(delta, 0.001), 8.0), 1.0 - exp(-4.0 * delta))
	_last_pp = _pp
	# someone who stands still or creeps up gets much closer than someone who walks
	var alarm := clampf(1.7 + 0.8 * _pspeed, 1.7, 4.4)
	for d: Dictionary in rock_crabs:
		var dist := (d["pos"] as Vector3).distance_to(_pp)
		if dist > NEAR:
			_keep_up(d, delta)
		else:
			_live(d, dist, alarm * float(d["nerve"]), delta)


## Out of sight: only up and down with the tide, a little every half second.
func _keep_up(d: Dictionary, delta: float) -> void:
	d["far_t"] -= delta
	if d["far_t"] > 0.0:
		return
	d["far_t"] = _rng.randf_range(0.4, 0.6)
	if d["state"] != "sit":
		d["state"] = "sit"
		d["timer"] = _rng.randf_range(0.5, 6.0)
		d["v"] = 0.0
	var err := (_water(d) + float(d["band"])) - (d["pos"] as Vector3).y
	if absf(err) < 0.2:
		return
	var up := _uphill(d)
	if up != Vector3.ZERO and _step(d, up * signf(err), 0.08):
		_pose(d, 99.0)


func _live(d: Dictionary, dist: float, alarm: float, delta: float) -> void:
	var p: Vector3 = d["pos"]
	var water := _water(d)
	var high := p.y - water            # above the water (+), under it (-)
	var err := float(d["band"]) - high
	var want := 0.0
	d["timer"] -= delta
	d["dip"] -= delta
	var over: bool = d["timer"] <= 0.0
	match d["state"]:
		"sit":
			if dist < alarm and high > -0.1:
				_bolt(d)
			elif dist < 1.0:
				_bolt(d)
			elif over:
				if absf(err) > 0.18:
					d["state"] = "seek"
					d["timer"] = _rng.randf_range(2.0, 5.0)
					var up := _uphill(d)
					d["dir"] = (up * signf(err) + _any_way(d) * 0.4).normalized() if up != Vector3.ZERO else _any_way(d)
				elif d["dip"] <= 0.0:
					d["dip"] = _rng.randf_range(60.0, 200.0)
					d["state"] = "enter"
					d["timer"] = 9.0
					d["deep"] = _rng.randf_range(0.12, 0.5)
					d["dir"] = _tangent(d, -_uphill(d) + _any_way(d) * 0.3)
				else:
					d["state"] = "stroll"
					d["timer"] = _rng.randf_range(0.4, 2.2)
					var a := _any_way(d)
					# (rather along the water's edge than up and down)
					var up := _uphill(d)
					d["dir"] = _tangent(d, a - up * a.dot(up) * 0.6)
				d["blocked"] = 0
		"stroll":
			want = 0.09
			if dist < alarm:
				_bolt(d)
			elif over:
				_rest(d)
		"seek":
			want = 0.22
			if dist < alarm and high > -0.1:
				_bolt(d)
			elif over or absf(err) < 0.06:
				_rest(d)
		"enter":
			want = 0.2
			if dist < alarm:
				_bolt(d)
			elif high < -float(d["deep"]):
				d["state"] = "under"
				d["timer"] = _rng.randf_range(8.0, 30.0)
			elif over:
				_rest(d)
		"dash":
			want = 1.05 if high > 0.0 else 0.75
			if high < -float(d["deep"]):
				d["state"] = "under"
				d["timer"] = _rng.randf_range(12.0, 40.0)
			elif over:
				d["state"] = "under" if high < -0.06 else "wait"
				d["timer"] = _rng.randf_range(6.0, 14.0)
		"bolt":
			want = 1.05
			if over:
				d["state"] = "wait"
				d["timer"] = _rng.randf_range(5.0, 12.0)
		"wait":
			# flat on the stone, on the far side
			if dist < alarm * 0.55:
				_bolt(d, false)
			elif over:
				d["timer"] = 2.0
				if dist > alarm * 1.1:
					_rest(d)
		"under":
			if dist < 1.3:
				d["state"] = "slip"
				d["timer"] = _rng.randf_range(0.6, 1.4)
				d["dir"] = _tangent(d, p - _pp)
			elif over:
				if dist > alarm * 1.25:
					d["state"] = "seek"
					d["timer"] = 6.0
					var up := _uphill(d)
					d["dir"] = _tangent(d, up + _any_way(d) * 0.3)
					d["blocked"] = 0
				else:
					d["timer"] = 3.0
		"slip":
			# under water from a swimmer: along the rock, keeping below
			want = 0.5
			if high > -0.12:
				d["dir"] = _tangent(d, (d["dir"] as Vector3) - Vector3.UP * 0.8)
			if over:
				d["state"] = "under"
				d["timer"] = _rng.randf_range(8.0, 20.0)
	if d.has("goal"):
		want = maxf(want, 0.12)          # (never left standing in the air half way down a ledge)
	d["v"] = move_toward(d["v"], want, delta * (7.0 if want > 0.4 or d["v"] > 0.4 else 0.8))
	var v: float = d["v"]
	var s: float = d["size"]
	if v > 0.004:
		v *= clampf(s * 1.4, 0.45, 1.0)      # (the young ones are slower)
		var t := _tangent(d, d["dir"])
		# not over one another
		for o: Dictionary in rock_crabs:
			var off: Vector3 = p - (o["pos"] as Vector3)
			var room := 0.075 * (s + float(o["size"]))
			if o != d and off.length_squared() < room * room and off.dot(t) < 0.0:
				t = _tangent(d, t - off.normalized() * t.dot(off.normalized()) * 1.3 + off.normalized() * 0.3)
				d["dir"] = t
		if _step(d, t, v * delta):
			d["dir"] = t
			var side: Vector3 = d["side"]
			var lead := 1.0 if side.dot(t) >= 0.0 else -1.0
			d["side"] = side.lerp(t * lead, 1.0 - exp(-9.0 * delta)).normalized()
			# (a planted tip covers twice `reach` in half a cycle)
			var reach := lerpf(0.006, 0.021, clampf(v / (0.7 * s), 0.0, 1.0))
			d["gait"] = fmod(float(d["gait"]) + clampf(v * PI / (2.0 * reach * s), 0.0, 75.0) * delta * lead, TAU)
			d["reach"] = reach
		else:
			d["blocked"] += 1
			d["dir"] = t.rotated((d["n"] as Vector3).normalized(), _rng.randf_range(0.5, 1.5) * (1.0 if _rng.randf() < 0.5 else -1.0))
			if d["blocked"] > 25:
				d["blocked"] = 0
				if high < -0.06:
					d["state"] = "under"
				elif d["state"] in ["dash", "bolt"]:
					d["state"] = "wait"
				else:
					d["state"] = "sit"
				d["timer"] = _rng.randf_range(3.0, 8.0)
				d["v"] = 0.0
		_pose(d, dist)
	elif dist < FINE and not d.get("fine", false):
		_pose(d, dist)
		if (d["node"] as Node3D).global_transform.basis.y.normalized().dot((d["basis"] as Basis).y) > 0.999:
			d["fine"] = int(d.get("settle", 0)) > 12
			d["settle"] = int(d.get("settle", 0)) + 1
	if v > 0.004:
		d["fine"] = false
		d["settle"] = 0
	_show(d, dist, high, delta)


func _rest(d: Dictionary) -> void:
	d["state"] = "sit"
	d["timer"] = _rng.randf_range(1.5, 10.0)
	d["graze"] = _rng.randf() < 0.65


## How it holds itself: tall when it runs, flat on the stone in the waves, in hiding and under water.
func _show(d: Dictionary, dist: float, high: float, delta: float) -> void:
	if dist > 25.0:
		return
	var low := 0.3
	if high < 0.1 or d["state"] == "wait":
		low = 0.85
	elif float(d["v"]) > 0.4:
		low = 0.0
	var ease := 1.0 - exp(-5.0 * delta)
	d["low"] = lerpf(d["low"], low, ease)
	d["wet"] = 1.0 if high < 0.0 else maxf(float(d["wet"]) - delta / 90.0, 0.0)
	d["feed"] = lerpf(d["feed"], 1.0 if d["graze"] and (d["state"] == "sit" or d["state"] == "stroll") else 0.0, ease)
	var shell: MeshInstance3D = d["shell"]
	shell.set_instance_shader_parameter("gait", d["gait"])
	shell.set_instance_shader_parameter("reach", float(d.get("reach", 0.0)) * clampf(float(d["v"]) / 0.05, 0.0, 1.0))
	shell.set_instance_shader_parameter("low", d["low"])
	shell.set_instance_shader_parameter("wet", d["wet"])
	shell.set_instance_shader_parameter("feed", d["feed"])


# ------------------------------------------------------------------ for the tests
func report() -> Dictionary:
	var out := {"all": rock_crabs.size(), "young": 0, "under water": 0, "within 0.6 m of the water": 0, "higher": 0}
	for d: Dictionary in rock_crabs:
		var h := (d["pos"] as Vector3).y - _water(d)
		out["young"] += 1 if float(d["size"]) < 0.6 else 0
		out["under water" if h < 0.0 else ("within 0.6 m of the water" if h < 0.6 else "higher")] += 1
		out[d["state"]] = int(out.get(d["state"], 0)) + 1
	return out


## Lets `seconds` pass at once, with a walker at `at` (or where the player is), and measures:
## crabs off the rock, the longest single step, how many went into the water and came out.
func soak(seconds: float, at := Vector3.INF, dt := 0.0333) -> Dictionary:
	var keep := _player
	var stand := Node3D.new()
	if at != Vector3.INF:
		get_parent().add_child(stand)
		stand.global_position = at - Vector3(0, 0.9, 0)
		_player = stand
	var off := {}
	var longest := 0.0
	var worst := ""
	var went_in := 0
	var came_out := 0
	var deepest := 0.0
	var closest := 99.0
	var states := {}
	for i in int(seconds / dt):
		var was: Array = []
		for d: Dictionary in rock_crabs:
			was.append([d["pos"], (d["pos"] as Vector3).y - _water(d) > 0.0])
		_update(dt)
		for k in rock_crabs.size():
			var d: Dictionary = rock_crabs[k]
			var p: Vector3 = d["pos"]
			if p.distance_to(_pp) < NEAR and p.distance_to(was[k][0]) > longest:
				longest = p.distance_to(was[k][0])
				worst = "%s, size %.2f" % [d["state"], d["size"]]
			var above := p.y - _water(d)
			if was[k][1] and above <= 0.0:
				went_in += 1
			elif not was[k][1] and above > 0.0:
				came_out += 1
			deepest = minf(deepest, above)
			closest = minf(closest, p.distance_to(_pp))
			if i % 30 == 0:
				states[d["state"]] = int(states.get(d["state"], 0)) + 1
				var n: Vector3 = d["n"]
				var hit := _ray(p + n * 0.05, p - n * 0.05)
				if (hit.is_empty() or not _is_rock(hit)) and not d.has("goal"):
					off[k] = [p.snapped(Vector3.ONE * 0.01), d["state"], "nothing under it" if hit.is_empty() else "not rock"]
	_player = keep
	stand.queue_free()
	return {"seconds": seconds, "off the rock": off, "longest step (m)": snappedf(longest, 0.001), "by": worst, "went in": went_in, "came out": came_out,
		"deepest": snappedf(deepest, 0.01), "nearest to the walker": snappedf(closest, 0.01), "states (samples)": states}
