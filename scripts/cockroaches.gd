extends Node3D
## American cockroaches (Periplaneta americana) at night: like the rats, the mynahs and the
## coconuts they came with ships and are at home on these islands now. By day they sit under
## bark, in the crowns of the palms and in the leaf litter, and nothing is seen of them. From
## dusk on a few are about near the walker, on the forest floor, among what lies at the top of
## the beach (there the pale sand shows them at night) and low on the trunks: a quick run,
## a halt with the long feelers sweeping, another run. They feel a step coming and are gone,
## always away from the walker: under the leaves, or around to the far side of the trunk.
## Somebody who stands still sees them come out again. (Nothing here is to frighten: never
## toward the walker, never more than a few.)
## The ground, the bark and where an animal may be are asked of small_land.gd. For the tests:
## `force` (1 out whatever the hour, -1 nobody), report(), soak(), nearest().

const Model := preload("res://scripts/cockroach_model.gd")
const MOST := 7
const ON_TRUNKS := 3           # ... of them

var force := 0
var all: Array = []
var _sl: Node
var _ls: Node
var _player: Node3D
var _daycycle: Node
var _rng := RandomNumberGenerator.new()
var _frame := 0


func setup(sl: Node, ls: Node, player: Node3D) -> void:
	_sl = sl
	_ls = ls
	_player = player
	_daycycle = get_node_or_null("../../DayCycle")
	_rng.seed = 1758
	var mesh := Model.cockroach()
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/cockroach.gdshader")
	for i in MOST:
		var mi := MeshInstance3D.new()
		mi.name = "Cockroach%d" % i
		mi.mesh = mesh
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.extra_cull_margin = 0.02
		mi.layers = 2
		mi.visible = false
		add_child(mi)
		all.append({"node": mi, "trunk": i < ON_TRUNKS, "sc": _rng.randf_range(0.88, 1.12), "state": "hidden", "timer": _rng.randf_range(0.5, 8.0), "pos": Vector3.ZERO, "up": Vector3.UP,
			"yaw": 0.0, "want": 0.0, "v": 0.0, "go": 0.0, "gait": 0.0, "stride": 0.0, "deep": 1.0, "blocked": 0, "sweep": 1.0, "turn_t": 0.0, "bolted": 0})


func activity() -> float:
	if force != 0:
		return 1.0 if force > 0 else 0.0
	# (out as the sun goes down: there is light enough then to see them)
	return smoothstep(4.0, 0.0, float(_daycycle.sun_elev)) if _daycycle else 0.0


func _physics_process(delta: float) -> void:
	_frame += 1
	if _frame > 40 and _player:
		step(delta, _player.global_position, float(_sl._still))


func step(delta: float, pp: Vector3, still: float) -> void:
	var out := int(round(MOST * activity()))
	for i in all.size():
		var d: Dictionary = all[i]
		d["timer"] = float(d["timer"]) - delta
		if d["state"] == "hidden":
			if i < out and float(d["timer"]) <= 0.0:
				d["timer"] = _rng.randf_range(1.5, 4.0)
				if d["trunk"]:
					_onto_trunk(d, pp)
				else:
					_onto_floor(d, pp)
			continue
		var pos: Vector3 = d["pos"]
		var dist := Vector2(pp.x - pos.x, pp.z - pos.z).length()
		if dist > 16.0 or (i >= out and (dist > 9.0 or not _sl._in_view(pp, pos))):
			_hide(d, _rng.randf_range(1.0, 6.0))
			continue
		# a step near by, or somebody right over it
		var felt := dist < (1.7 if still < 0.4 else 0.35)
		if d["trunk"]:
			_on_trunk(d, delta, pp, dist, felt)
		else:
			_on_floor(d, delta, pp, felt)


func _hide(d: Dictionary, wait: float) -> void:
	d["state"] = "hidden"
	d["timer"] = wait
	(d["node"] as Node3D).visible = false


func _apart(d: Dictionary, p: Vector3) -> bool:
	for o: Dictionary in all:
		if not is_same(o, d) and o["state"] != "hidden" and (o["pos"] as Vector3).distance_to(p) < 0.9:
			return false
	return true


# ------------------------------------------------------------------ on the ground
## The top of a beach and the sand under the coconut palms: well above the reach of the water,
## no rock, nothing solid.
func _strand(p: Vector3) -> bool:
	var g: float = _sl._ground(p.x, p.z)
	if g < 0.75 or g > 3.2 or _ls.rocky(Vector2(p.x, p.z), 0.4) or float(_ls.stream_dist(Vector2(p.x, p.z))) < 2.5 or float(_ls.cave_dist(Vector2(p.x, p.z))) < 11.0:
		return false
	return not _sl._solid(p.x, p.z)


## The way to the nearest hiding place, as far as seven meters (or zero: none so near): the
## foot of a trunk, or leaf litter. As long as it is far.
func _shelter(p: Vector3) -> Vector3:
	var best := Vector3.ZERO
	var best_d := 7.0
	for b: Vector3 in _sl.trunks():
		var to := Vector3(b.x - p.x, 0, b.z - p.z)
		if to.length() < best_d:
			best_d = to.length()
			best = to
	if best != Vector3.ZERO:
		return best
	for r: float in [1.5, 3.0, 5.0, 7.0]:
		for k in 8:
			var dir := Vector3(cos(k * TAU / 8.0), 0, sin(k * TAU / 8.0))
			if (_ls.cover(p.x + dir.x * r, p.z + dir.z * r) as Color).r > 0.35:
				return dir * r
	return Vector3.ZERO


func _sandy(p: Vector3) -> bool:
	return (_ls.cover(p.x, p.z) as Color).r < 0.35


func _may(p: Vector3) -> bool:
	return _sl._floor_ok(p, false) or (_sandy(p) and _strand(p))


## No shrub over p or right beside it (their volumes are on layer 2): under one it is not seen.
func _open(p: Vector3) -> bool:
	for o: Vector2 in [Vector2.ZERO, Vector2(0.5, 0), Vector2(-0.5, 0), Vector2(0, 0.5), Vector2(0, -0.5)]:
		if not (_sl._ray(Vector3(p.x + o.x, p.y + 14.0, p.z + o.y), Vector3(p.x + o.x, p.y - 0.2, p.z + o.y), 2) as Dictionary).is_empty():
			return false
	return true


func _strand_spot(pp: Vector3) -> Dictionary:
	for k in 5:
		var p: Vector3 = _sl._near(pp, 2.2, 7.0, 0.9)
		p.y = _sl._ground(p.x, p.z)
		if _sandy(p) and _strand(p) and _open(p) and _shelter(p) != Vector3.ZERO:
			var hit: Dictionary = _sl._floor(p)
			if not hit.is_empty() and (hit["normal"] as Vector3).y > 0.8:
				return hit
	return {}


func _onto_floor(d: Dictionary, pp: Vector3) -> void:
	var spot: Dictionary = _sl._floor_spot(pp, 2.0, 6.5) if _rng.randf() < 0.5 else {}
	var on_sand := spot.is_empty()
	if on_sand:
		spot = _strand_spot(pp)
	if spot.is_empty() or not _apart(d, spot["position"]):
		return
	d["pos"] = spot["position"]
	d["up"] = spot["normal"]
	d["yaw"] = _rng.randf() * TAU
	d["want"] = d["yaw"]
	# (it comes out from under the leaves; on the sand it is simply there, if nobody looks that way
	# or it is far enough off in the dark)
	if on_sand and _sl._in_view(pp, d["pos"]) and (d["pos"] as Vector3).distance_to(pp) < 4.5:
		return
	d["deep"] = 0.0 if on_sand else 1.0
	d["blocked"] = 0
	d["v"] = 0.0
	_run(d, 0.16)
	(d["node"] as Node3D).visible = true
	_pose(d)


func _run(d: Dictionary, v: float) -> void:
	d["state"] = "run"
	d["go"] = v
	d["timer"] = _rng.randf_range(0.5, 2.2)
	d["turn_t"] = _rng.randf_range(0.2, 0.7)


func _on_floor(d: Dictionary, delta: float, pp: Vector3, felt: bool) -> void:
	var pos: Vector3 = d["pos"]
	var away := atan2(-(pos.x - pp.x), -(pos.z - pp.z))
	if felt and not (d["state"] in ["bolt", "dive"]):
		d["state"] = "bolt"
		d["timer"] = _rng.randf_range(0.6, 1.4)
		d["want"] = away + _rng.randf_range(-0.7, 0.7)
		d["turn_t"] = _rng.randf_range(0.12, 0.3)
		d["bolted"] = int(d["bolted"]) + 1
	d["turn_t"] = float(d["turn_t"]) - delta
	var want_v := 0.0
	var turn := 7.0
	match d["state"]:
		"halt":
			if float(d["timer"]) <= 0.0:
				if _rng.randf() < 0.12 and not _sandy(pos):
					d["state"] = "dive"
					d["go"] = 0.12
				else:
					d["want"] = float(d["yaw"]) + _rng.randf_range(-1.3, 1.3)
					_run(d, _rng.randf_range(0.1, 0.3))
		"run":
			want_v = d["go"]
			if float(d["turn_t"]) <= 0.0:
				d["turn_t"] = _rng.randf_range(0.2, 0.7)
				d["want"] = float(d["want"]) + _rng.randf_range(-0.5, 0.5)
			if float(d["timer"]) <= 0.0:
				d["state"] = "halt"
				d["timer"] = _rng.randf_range(0.8, 5.5)
		"bolt":
			want_v = 1.05
			turn = 16.0
			if float(d["turn_t"]) <= 0.0:
				# (zigzag, but never back toward the walker)
				d["turn_t"] = _rng.randf_range(0.12, 0.3)
				d["want"] = away + clampf(angle_difference(away, float(d["want"])) + _rng.randf_range(-0.6, 0.6), -1.1, 1.1)
				# (over the sand it makes for the leaves)
				var home := _shelter(pos) if _sandy(pos) else Vector3.ZERO
				if home != Vector3.ZERO and home.length() < 0.55:
					d["state"] = "dive"          # (in between the roots at the trunk's foot)
					d["go"] = 0.3
					d["want"] = atan2(-home.x, -home.z)
				elif home != Vector3.ZERO:
					d["want"] = away + clampf(angle_difference(away, atan2(-home.x, -home.z)), -1.25, 1.25) + _rng.randf_range(-0.25, 0.25)
			if d["state"] == "dive":
				pass
			elif float(d["timer"]) <= 0.0 and _sandy(pos):
				# no leaves here to go under: on, and at last it sits still, small in the dark
				if float(d["timer"]) < -3.0 or pos.distance_to(pp) > 6.0:
					d["state"] = "halt"
					d["timer"] = _rng.randf_range(4.0, 10.0)
			elif float(d["timer"]) <= 0.0:
				d["state"] = "dive"
				d["go"] = 0.5
		"dive":
			want_v = d["go"]
	# under the leaves, or out from under them
	var hide_it: bool = d["state"] == "dive"
	d["deep"] = move_toward(float(d["deep"]), 1.0 if hide_it else 0.0, delta * (4.5 if hide_it else 2.2))
	if hide_it and float(d["deep"]) >= 1.0:
		_hide(d, _rng.randf_range(12.0, 40.0))
		return
	d["yaw"] = float(d["yaw"]) + clampf(angle_difference(float(d["yaw"]), float(d["want"])), -turn * delta, turn * delta)
	d["v"] = move_toward(float(d["v"]), want_v, delta * 9.0)
	var move: float = float(d["v"]) * delta
	if move > 0.0:
		var hit := _floor_step(d, pos, float(d["yaw"]), move, pp)
		if hit.is_empty():
			# around it, or under the leaves where it is
			d["blocked"] = int(d["blocked"]) + 1
			d["v"] = 0.0
			var swing := _rng.randf_range(0.6, 1.5) * (1.0 if _rng.randf() < 0.5 else -1.0)
			d["want"] = away + swing if d["state"] == "bolt" else float(d["yaw"]) + swing * 1.4
			if int(d["blocked"]) > 10 and d["state"] != "dive":
				if _sandy(pos):
					d["state"] = "halt"
					d["timer"] = 2.0
					d["blocked"] = 0
				else:
					d["state"] = "dive"
					d["go"] = 0.0
		else:
			d["blocked"] = 0
			d["pos"] = hit["position"]
			d["up"] = (d["up"] as Vector3).lerp(hit["normal"], 0.3).normalized()
			_legs(d, move, delta)
	_pose(d)


func _floor_step(d: Dictionary, pos: Vector3, yaw: float, move: float, pp: Vector3) -> Dictionary:
	# (feeling a finger's length ahead, however small the step)
	var ahead: Dictionary = _sl._milli_step(pos, yaw, move + 0.04)
	if ahead.is_empty() or not _may(ahead["position"]):
		return {}
	var q: Vector3 = ahead["position"]
	if d["state"] != "bolt" and Vector2(q.x - pp.x, q.z - pp.z).length() < 0.5 and Vector2(q.x - pp.x, q.z - pp.z).length() < Vector2(pos.x - pp.x, pos.z - pp.z).length():
		return {}       # (not over the walker's feet)
	return _sl._milli_step(pos, yaw, move)


# ------------------------------------------------------------------ on a trunk
func _onto_trunk(d: Dictionary, pp: Vector3) -> void:
	var near: Array = []
	for b: Vector3 in _sl.trunks():
		var dd := Vector2(b.x - pp.x, b.z - pp.z).length()
		if dd > 2.0 and dd < 8.0 and _sl._in_view(pp, b) and float(_ls.cave_dist(Vector2(b.x, b.z))) > 10.0:
			near.append(b)
	if near.is_empty():
		return
	var b: Vector3 = near[_rng.randi() % near.size()]
	var il := get_parent()
	if not _apart(d, b) or (il.has_method("gecko_at") and (il.gecko_at(b) or il.termite_palm_at(b))):
		return
	# it comes around from the far side
	var to_p := Vector3(pp.x - b.x, 0, pp.z - b.z).normalized().rotated(Vector3.UP, (1.0 if _rng.randf() < 0.5 else -1.0) * _rng.randf_range(1.7, 2.6))
	var axis := Vector3(b.x, _sl._ground(b.x, b.z) + _rng.randf_range(0.6, 1.9), b.z)
	var hit: Dictionary = _sl._ray(axis + to_p * 1.5, axis - to_p * 0.3)
	if hit.is_empty() or absf((hit["normal"] as Vector3).y) > 0.5 or Vector2((hit["position"] as Vector3).x - b.x, (hit["position"] as Vector3).z - b.z).length() > 1.1 or (hit["position"] as Vector3).distance_to(pp) < 1.8:
		return
	d["pos"] = hit["position"]
	d["up"] = hit["normal"]
	d["deep"] = 0.0
	d["blocked"] = 0
	d["v"] = 0.0
	d["yaw"] = _round_to(d, pp)
	d["want"] = d["yaw"]
	_run(d, 0.2)
	d["timer"] = _rng.randf_range(1.0, 2.4)
	(d["node"] as Node3D).visible = true
	_pose(d)


## The way around the trunk toward the side the walker sees (as an angle from straight up).
func _round_to(d: Dictionary, pp: Vector3, sgn := 1.0) -> float:
	var n: Vector3 = d["up"]
	var to := Vector3(pp.x - (d["pos"] as Vector3).x, 0, pp.z - (d["pos"] as Vector3).z).normalized() * sgn
	var left: Vector3 = _sl._trunk_dir(n, PI * 0.5)
	return (1.0 if left.dot(to) > 0.0 else -1.0) * _rng.randf_range(1.0, 1.5)


func _on_trunk(d: Dictionary, delta: float, pp: Vector3, dist: float, felt: bool) -> void:
	var pos: Vector3 = d["pos"]
	var n: Vector3 = d["up"]
	var height: float = pos.y - float(_sl._ground(pos.x, pos.z))
	var faces := n.dot(Vector3(pp.x - pos.x, 0, pp.z - pos.z).normalized())
	if felt and d["state"] != "bolt" and faces > -0.4:
		d["state"] = "bolt"
		d["timer"] = 2.5
		d["want"] = _round_to(d, pp, -1.0)
		d["bolted"] = int(d["bolted"]) + 1
	d["turn_t"] = float(d["turn_t"]) - delta
	var want_v := 0.0
	var turn := 7.0
	match d["state"]:
		"halt":
			if float(d["timer"]) <= 0.0:
				# (more up and down than around; at the ends of its stretch back)
				var a := (0.0 if _rng.randf() < 0.5 else PI) + _rng.randf_range(-0.7, 0.7)
				if height > 2.3:
					a = PI + _rng.randf_range(-0.6, 0.6)
				elif height < 0.45:
					a = _rng.randf_range(-0.6, 0.6)
				elif faces < 0.0:
					a = _round_to(d, pp)
				d["want"] = a
				_run(d, _rng.randf_range(0.1, 0.28))
				d["timer"] = _rng.randf_range(0.3, 1.6)
		"run":
			want_v = d["go"]
			if float(d["timer"]) <= 0.0 or height > 2.8 or height < 0.25:
				d["state"] = "halt"
				d["timer"] = _rng.randf_range(0.8, 6.0) if height < 2.8 and height > 0.25 else 0.05
		"bolt":
			want_v = 0.8
			turn = 16.0
			if faces < -0.75 or float(d["timer"]) <= 0.0:
				# out of sight behind the trunk
				d["state"] = "halt"
				d["timer"] = _rng.randf_range(7.0, 20.0)
				if float(d["timer"]) > 14.0 and faces < -0.5:
					_hide(d, _rng.randf_range(6.0, 20.0))
					return
	d["yaw"] = float(d["yaw"]) + clampf(angle_difference(float(d["yaw"]), float(d["want"])), -turn * delta, turn * delta)
	d["v"] = move_toward(float(d["v"]), want_v, delta * 9.0)
	var move: float = float(d["v"]) * delta
	if move > 0.0:
		var probe := maxf(move, 0.006)
		var dir: Vector3 = _sl._trunk_dir(n, float(d["yaw"]))
		var hit: Dictionary = _sl._trunk_step(pos, n, dir, probe)
		if hit.is_empty() or (height < 0.12 and dir.y < 0.0):
			d["blocked"] = int(d["blocked"]) + 1
			d["v"] = 0.0
			d["want"] = float(d["want"]) + PI * 0.5 + _rng.randf_range(0.0, 1.5)
			if int(d["blocked"]) > 12:
				# (nowhere to go on this bark: taken away as soon as nobody looks)
				d["state"] = "halt"
				d["timer"] = 3.0
				if not _sl._in_view(pp, pos) or faces < -0.3 or dist > 7.0:
					_hide(d, 5.0)
					return
		else:
			d["blocked"] = 0
			d["pos"] = pos.lerp(hit["position"], clampf(move / probe, 0.0, 1.0))
			d["up"] = n.lerp(hit["normal"], 0.35).normalized()
			_legs(d, move, delta)
	_pose(d)


# ------------------------------------------------------------------ how it looks
func _legs(d: Dictionary, move: float, delta: float) -> void:
	# (a planted foot covers 11 mm in half a cycle; faster than the eye follows they blur)
	d["gait"] = fmod(float(d["gait"]) + minf(move * PI / (0.011 * float(d["sc"])), 70.0 * delta), TAU)


func _pose(d: Dictionary) -> void:
	var up: Vector3 = d["up"]
	var fwd: Vector3
	if d["trunk"]:
		fwd = _sl._trunk_dir(up, float(d["yaw"]))
	else:
		fwd = Vector3(-sin(float(d["yaw"])), 0, -cos(float(d["yaw"])))
	fwd = (fwd - up * fwd.dot(up)).normalized()
	var b := Basis(fwd.cross(up).normalized(), up, -fwd)
	var deep: float = d["deep"]
	if deep > 0.0:
		# (head first under the leaves)
		b = b * Basis(Vector3.RIGHT, -0.45 * sin(deep * PI * 0.5) * (1.0 if d["state"] == "dive" else -0.4))
	var node: MeshInstance3D = d["node"]
	node.global_transform = Transform3D(b.scaled(Vector3.ONE * float(d["sc"])), (d["pos"] as Vector3) - up * (0.022 * deep))
	d["stride"] = lerpf(float(d["stride"]), clampf(float(d["v"]) / 0.12, 0.0, 1.0), 0.4)
	d["sweep"] = lerpf(float(d["sweep"]), 0.25 if d["state"] == "bolt" else 1.0, 0.1)
	node.set_instance_shader_parameter("gait", d["gait"])
	node.set_instance_shader_parameter("stride", d["stride"])
	node.set_instance_shader_parameter("sweep", d["sweep"])


# ------------------------------------------------------------------ for the tests
func report() -> Dictionary:
	var states := {}
	var bolted := 0
	for d: Dictionary in all:
		var k := ("trunk " if d["trunk"] else "floor ") + String(d["state"])
		states[k] = int(states.get(k, 0)) + 1
		bolted += int(d["bolted"])
	return {"activity": activity(), "states": states, "fled": bolted}


func nearest(trunk: bool) -> Node3D:
	var best: Node3D = null
	var best_d := 1e9
	for d: Dictionary in all:
		var dd := (d["pos"] as Vector3).distance_to(_player.global_position)
		if d["state"] != "hidden" and d["trunk"] == trunk and dd < best_d and float(d["deep"]) < 0.1:
			best_d = dd
			best = d["node"]
	return best


## Their night in a moment. `walk` (m/s): the walker goes to and fro over ten meters; 0: stands.
func soak(seconds := 300.0, walk := 0.0) -> Dictionary:
	var was := force
	force = 1
	var pp := _player.global_position
	var dir: Vector3 = _sl._look_dir()
	var dt := 1.0 / 60.0
	var out := {"shown on the floor": 0, "shown on trunks": 0, "in the air or in something": 0, "where it may not be": 0, "on the sand": 0, "diving into sand": 0, "nearest": 99.0, "longest step": 0.0, "toward the walker while fleeing": 0, "highest on a trunk": 0.0}
	for d: Dictionary in all:
		d["bolted"] = 0
	var last := {}
	for s in int(seconds / dt):
		var w := pp + dir * (pingpong(s * dt * walk, 10.0) if walk > 0.0 else 0.0)
		w.y = _sl._ground(w.x, w.z)
		step(dt, w, 0.0 if walk > 0.0 else 10.0)
		for k in all.size():
			var d: Dictionary = all[k]
			if d["state"] == "hidden":
				last.erase(k)
				continue
			var p: Vector3 = d["pos"]
			if last.has(k):
				out["longest step"] = maxf(out["longest step"], p.distance_to(last[k]))
				if d["state"] == "bolt" and not d["trunk"] and p.distance_to(w) < (last[k] as Vector3).distance_to(w) - walk * dt - 0.004:
					out["toward the walker while fleeing"] += 1
			last[k] = p
			if s % 15 == 0:
				out["shown on trunks" if d["trunk"] else "shown on the floor"] += 1
				out["nearest"] = minf(out["nearest"], Vector2(p.x - w.x, p.z - w.z).length())
				var n: Vector3 = d["up"]
				var hit: Dictionary = _sl._ray(p + n * 0.03, p - n * 0.03)
				if hit.is_empty():
					out["in the air or in something"] += 1
				if d["trunk"]:
					out["highest on a trunk"] = maxf(out["highest on a trunk"], p.y - float(_sl._ground(p.x, p.z)))
				else:
					if _sandy(p):
						out["on the sand"] += 1
						if d["state"] == "dive" and _shelter(p).length() > 0.8:
							out["diving into sand"] += 1
					if not _may(p):
						out["where it may not be"] += 1
	force = was
	out["now"] = report()
	return out
