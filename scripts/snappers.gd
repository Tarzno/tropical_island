extends Node3D
## Two-spot red snappers (Lutjanus bohar, "varavara" in Creole) on the reef off the start beach;
## the node is created by reef_life.gd. A big one roams the reef's edge by itself; two younger
## ones, which still have the silver spots, keep together. They swim higher and further than
## the triggerfish, over the corals, with a few strokes and a glide. They are curious: when a
## swimmer comes into their part of the reef one of them comes over, goes around them once at
## two and a half meters and more, one eye on them, and is off again. Coming at it too close
## sends it away. At dusk they hunt: now and then one of them dashes at speed, and the
## schools of small fish scatter before it (SeaLife.big_bodies()). At night they hang low
## over the reef. For the tests: report(), soak(), visit_now().

const LOOK_AT := 2.7           # how near the curious one comes
const SHY := 1.7               # nearer than this it gives way

var fish: Array = []
var _rl: Node
var _ls: Node
var _seabed: Node
var _daycycle: Node
var _small: Node               # the schools of small fish (scripts/fish.gd)
var _rng := RandomNumberGenerator.new()
var _everybody := false        # (the soak: nobody is left out for being far away)
var _dusk_test := -1.0


func setup(rl: Node, ls: Node, seabed: Node, daycycle: Node) -> void:
	_rl = rl
	_ls = ls
	_seabed = seabed
	_daycycle = daycycle
	_small = _rl.get_node_or_null("../../Fish")
	_rng.seed = 1417
	var mesh: ArrayMesh = load("res://scripts/sea_models.gd").snapper()
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/sea_creature.gdshader")
	mat.set_shader_parameter("species", 10)
	var cands: Array = (_seabed.edge_spots as Array) + (_seabed.sand_spots as Array)
	# [length, about where its part of the reef is, how far around, silver spots, swims with]
	for spec: Array in [[0.72, Vector2(58.0, -8.0), 19.0, 0.0, -1], [0.47, Vector2(52.0, 34.0), 15.0, 1.0, -1], [0.42, Vector2(52.0, 34.0), 16.5, 1.0, 1]]:
		var home := Vector2.ZERO
		var best := 1e9
		for s: Vector3 in cands:
			var q := Vector2(s.x, s.z)
			if q.distance_to(spec[1]) < best and _ok({"home": q, "range": spec[2]}, q):
				best = q.distance_to(spec[1])
				home = q
		if best > 1e8:
			continue
		var mi := MeshInstance3D.new()
		mi.name = "Snapper%d" % fish.size()
		mi.mesh = mesh
		mi.material_override = mat
		mi.extra_cull_margin = 0.5
		add_child(mi)
		mi.set_instance_shader_parameter("two_spots", spec[3])
		if int(spec[4]) >= 0 and int(spec[4]) < fish.size():
			home = fish[int(spec[4])]["home"]
		var pos := Vector3(home.x + 0.8 * fish.size(), 0, home.y)
		pos.y = minf(_top(pos) + 1.1, float(_ls.sea) - 0.7)
		var f := {"node": mi, "len": float(spec[0]), "home": home, "range": float(spec[2]), "pos": pos, "yaw": _rng.randf() * TAU, "pitch": 0.0, "roll": 0.0,
			"target": pos, "state": "cruise", "t": _rng.randf_range(4.0, 12.0), "speed": 0.3, "phase": _rng.randf() * TAU, "amp": 0.5, "bend": 0.0,
			"stroke": 0.0, "look": 0.0, "h": 1.0, "curious": _rng.randf_range(4.0, 20.0), "around": 0.0, "side": 1.0, "dash": _rng.randf_range(8.0, 25.0),
			"with": int(spec[4]), "nearest": 1e9, "fastest": 0.0, "visits": 0, "dashes": 0}
		fish.append(f)
		_goal(f, null)
		_pose(f)


func _top(p: Vector3) -> float:
	return float(_seabed.top_at(Vector2(p.x, p.z), 1.0))


## Water for a snapper at q: as for the triggerfish (not over the garden eels, not in the
## grouper's patch, half a meter under the surface at the least).
func _ok(f: Dictionary, q: Vector2) -> bool:
	return _rl._trig_ok(f, q)


## Is the straight way from its place to q free, as far as `most` meters?
func _way(f: Dictionary, q: Vector2, most := 6.0) -> bool:
	var p := Vector2((f["pos"] as Vector3).x, (f["pos"] as Vector3).z)
	var far := minf(p.distance_to(q), most)
	var dir := (q - p).normalized()
	var s := 1.0
	while s < far:
		if not _ok(f, p + dir * s):
			return false
		s += 1.0
	return true


func _goal(f: Dictionary, from: Variant) -> void:
	var home: Vector2 = f["home"]
	var here := Vector2((f["pos"] as Vector3).x, (f["pos"] as Vector3).z)
	var best := home
	var best_d := -1.0
	for k in 14:
		var a := _rng.randf() * TAU
		var q := home + Vector2(cos(a), sin(a)) * (sqrt(_rng.randf()) * float(f["range"]))
		if not _ok(f, q):
			continue
		var d := _rng.randf()
		if from != null:
			var them := Vector2((from as Vector3).x, (from as Vector3).z)
			d = q.distance_to(them)
			if Geometry2D.get_closest_point_to_segment(them, here, q).distance_to(them) < minf(here.distance_to(them), 2.2) - 0.1:
				d *= 0.1
		elif not _way(f, q, 8.0):
			d *= 0.2
		# (a real stretch each time, not a turn on the spot)
		if from == null and q.distance_to(here) < 5.0:
			d *= 0.3
		if d > best_d:
			best_d = d
			best = q
	f["target"] = Vector3(best.x, 0, best.y)
	f["h"] = _rng.randf_range(0.7, 1.9)


## At dusk: makes for the nearest school of small fish in its part of the reef. False: none there.
func _stalk(f: Dictionary, them: Vector2) -> bool:
	var c: Variant = _small.school_near(f["pos"], 26.0) if _small else null
	if c == null:
		return false
	var q := Vector2((c as Vector3).x, (c as Vector3).z)
	if not _ok(f, q) or q.distance_to(them) < 4.0:
		return false
	f["target"] = Vector3(q.x, 0, q.y)
	f["t"] = 20.0
	return true


func _dusk() -> float:
	if _dusk_test >= 0.0:
		return _dusk_test
	var e: float = float(_daycycle.sun_elev) if _daycycle and "sun_elev" in _daycycle else 90.0
	return smoothstep(-9.0, -5.0, e) * (1.0 - smoothstep(6.0, 11.0, e))


## The ones that are dashing, for the small fish: [place, how wide].
func hunters() -> Array:
	var out: Array = []
	for f: Dictionary in fish:
		if f["state"] == "dash":
			out.append([f["pos"], 0.7])
	return out


## The cleaner wrasses' station calls the big one (scripts/cleaners.gd): it goes to `spot`, by day and with
## a free way there, and stands for `seconds`. False: not now.
func call_in(spot: Vector3, yaw: float, seconds: float) -> bool:
	if fish.is_empty() or _dusk() > 0.4:
		return false
	var f: Dictionary = fish[0]
	var q := Vector2(spot.x, spot.z)
	if f["state"] != "cruise" or q.distance_to(Vector2((f["pos"] as Vector3).x, (f["pos"] as Vector3).z)) > 30.0:
		return false
	f.merge({"state": "clean", "target": spot, "clean_y": spot.y, "clean_yaw": yaw, "clean_s": seconds, "stood": 0.0, "t": seconds + 60.0}, true)
	return true


func stands() -> int:
	var f: Dictionary = fish[0]
	return -1 if f["state"] != "clean" else (1 if float(f["stood"]) > 0.0 else 0)


func done() -> void:
	var f: Dictionary = fish[0]
	if f["state"] == "clean":
		f["state"] = "cruise"
		_goal(f, null)
		f["t"] = 30.0


func update(delta: float, eye: Vector3, night: float) -> void:
	var dusk := _dusk()
	# somebody in the water (not on the beach, not in the shallows)?
	var there := eye.y < float(_ls.sea) + 0.6 and float(_ls.ground(eye.x, eye.z)) < float(_ls.sea) - 1.2
	for f: Dictionary in fish:
		_one(f, delta, eye, night, dusk, there)


func _one(f: Dictionary, delta: float, eye: Vector3, night: float, dusk: float, there: bool) -> void:
	var pos: Vector3 = f["pos"]
	var d := pos.distance_to(eye)
	if not _everybody and d > 60.0:
		return
	f["nearest"] = minf(float(f["nearest"]), d)
	for k: String in ["t", "look", "curious", "dash"]:
		f[k] = float(f[k]) - delta
	var asleep := night > 0.75 and dusk < 0.3
	var lead: Dictionary = fish[int(f["with"])] if int(f["with"]) >= 0 and int(f["with"]) < fish.size() else {}
	var here := Vector2(pos.x, pos.z)
	var them := Vector2(eye.x, eye.z)
	var want_speed := lerpf(0.42, 0.62, dusk)
	var want_h: float = f["h"]
	var turn := 1.1
	var level := -99.0
	if d < SHY and f["state"] != "away" and f["state"] != "dash":
		f["state"] = "away"
		f["t"] = 5.0
		f["curious"] = _rng.randf_range(50.0, 110.0)
		_goal(f, eye)
	match f["state"]:
		"cruise":
			if not lead.is_empty() and not asleep:
				# the younger one keeps a length behind and beside the other
				var ly: float = lead["yaw"]
				var at: Vector3 = (lead["pos"] as Vector3) + Vector3(cos(ly), 0, -sin(ly)) * 0.75 + Vector3(sin(ly), 0, cos(ly)) * 0.6
				if _ok(f, Vector2(at.x, at.z)):
					f["target"] = at + Vector3(-sin(ly), 0, -cos(ly)) * 0.8
					var gap := here.distance_to(Vector2(at.x, at.z))
					want_speed = clampf(float(lead["speed"]) + (gap - 0.5) * 0.35, 0.2, 1.1)
					want_h = float(lead["h"]) - 0.15
				elif f["t"] <= 0.0:
					_goal(f, null)
					f["t"] = 8.0
			elif asleep:
				f["state"] = "rest"
			elif there and float(f["curious"]) <= 0.0 and d < 15.0 and d > 3.2 and dusk < 0.8 and _way(f, them.lerp(here, minf(LOOK_AT / maxf(here.distance_to(them), 0.1), 1.0)), 15.0):
				f["state"] = "visit"
				f["t"] = 40.0
				f["around"] = 0.0
				f["side"] = 1.0 if _rng.randf() < 0.5 else -1.0
				f["visits"] = int(f["visits"]) + 1
			elif dusk > 0.5 and float(f["dash"]) <= 0.0:
				f["dash"] = _rng.randf_range(18.0, 50.0)
				var yaw0: float = f["yaw"]
				var q := here + Vector2(-sin(yaw0), -cos(yaw0)).rotated(_rng.randf_range(-0.5, 0.5)) * 4.5
				# (through a school, if there is one in reach)
				var prey: Variant = _small.school_near(pos, 9.0) if _small else null
				f["prey_y"] = -99.0
				if prey == null and _stalk(f, them):
					f["dash"] = 2.0          # (one further off: closer first)
				elif prey != null:
					var c := Vector2((prey as Vector3).x, (prey as Vector3).z)
					var beyond := c + (c - here).normalized() * 1.5
					if _way(f, beyond, 11.0):
						q = beyond
						f["prey_y"] = (prey as Vector3).y
				if float(f["dash"]) > 2.0 and _way(f, q, 11.0) and q.distance_to(them) > 4.0 and Geometry2D.get_closest_point_to_segment(them, here, q).distance_to(them) > 3.5:
					f["state"] = "dash"
					f["t"] = 0.9 + here.distance_to(q) / 2.4
					f["target"] = Vector3(q.x, 0, q.y)
					f["dashes"] = int(f["dashes"]) + 1
			elif here.distance_to(Vector2((f["target"] as Vector3).x, (f["target"] as Vector3).z)) < 0.9 or f["t"] <= 0.0:
				_goal(f, null)
				f["t"] = _rng.randf_range(25.0, 50.0)
			elif float(f["look"]) <= 0.0:
				f["look"] = 0.3
				var to2 := (Vector2((f["target"] as Vector3).x, (f["target"] as Vector3).z) - here).normalized()
				if not _ok(f, here + to2 * 1.6) and _ok(f, here):
					_goal(f, null)
		"visit":
			# once around the swimmer, at its own distance
			var off := here - them
			var a := off.angle()
			var ring := LOOK_AT + 0.25 * sin(float(f["t"]) * 0.7)
			if off.length() < ring + 1.0:
				f["around"] = float(f["around"]) + 0.4 / ring * delta
			var q := them + Vector2.from_angle(a + float(f["side"]) * 0.45) * ring
			f["target"] = Vector3(q.x, 0, q.y)
			want_speed = 0.62 if off.length() > ring + 2.0 else 0.42
			turn = 1.5
			level = eye.y - 0.35       # (it comes up, or down, to have a good look)
			if not there or float(f["around"]) > TAU * 0.85 or f["t"] <= 0.0 or d > 18.0 or dusk > 0.9 or not _ok(f, here.lerp(q, 0.8)):
				f["state"] = "cruise"
				f["curious"] = _rng.randf_range(60.0, 150.0)
				_goal(f, eye)
				f["t"] = 30.0
		"away":
			want_speed = 1.2 if d < SHY + 0.5 else 0.8
			turn = 2.2
			if f["t"] <= 0.0 or d > 6.0:
				f["state"] = "cruise"
				f["t"] = 20.0
			elif float(f["look"]) <= -1.0 and d < SHY + 0.6:
				f["look"] = 0.0
				_goal(f, eye)
		"dash":
			want_speed = 2.6
			turn = 2.5
			level = float(f.get("prey_y", -99.0))
			if _small:
				f["scared"] = int(f.get("scared", 0)) + int(_small.strike(pos + Vector3(-sin(float(f["yaw"])), 0, -cos(float(f["yaw"]))) * 0.4, 1.1))
			if f["t"] <= 0.0 or here.distance_to(Vector2((f["target"] as Vector3).x, (f["target"] as Vector3).z)) < 0.8 or d < 3.0:
				f["state"] = "cruise"
				_goal(f, eye if d < 4.0 else null)
				f["t"] = 25.0
		"clean":
			# at the cleaner wrasses' station: up to the place, then it stands, slanted, and is gone over
			var at := Vector2((f["target"] as Vector3).x, (f["target"] as Vector3).z)
			var gap := here.distance_to(at)
			level = float(f["clean_y"])
			want_speed = clampf(gap * 0.5, 0.0, 0.5)
			if gap < 0.3:
				f["stood"] = float(f["stood"]) + delta
			if float(f["stood"]) > 0.0:
				want_speed = 0.0 if gap < 0.45 else 0.12
			if f["t"] <= 0.0 or float(f["stood"]) > float(f["clean_s"]) or dusk > 0.5 or asleep:
				done()
		"rest":
			want_speed = 0.05
			want_h = 0.45
			if not asleep:
				f["state"] = "cruise"
				_goal(f, null)
				f["t"] = 20.0
	# out of the way of the others of the reef: the triggerfish, the grouper, another snapper
	var push := Vector2.ZERO
	for o: Dictionary in fish + (_rl.triggers as Array) + ([_rl.grouper] if not (_rl.grouper as Dictionary).is_empty() else []):
		if is_same(o, f):
			continue
		var gap3: Vector3 = pos - (o["pos"] as Vector3)
		var room: float = 0.5 * (float(f["len"]) + float(o.get("len", 1.7))) + 0.25
		if gap3.length() < room + 0.6 and absf(gap3.y) < 0.7:
			push += Vector2(gap3.x, gap3.z).normalized() * clampf((room + 0.6 - gap3.length()) / 0.6, 0.0, 1.0)
	var to := Vector2((f["target"] as Vector3).x, (f["target"] as Vector3).z) - here
	if push != Vector2.ZERO:
		to = to.normalized() + push * 1.6
	var yaw: float = f["yaw"]
	var diff := angle_difference(yaw, atan2(-to.x, -to.y)) if to.length() > 0.05 else 0.0
	if f["state"] == "clean" and float(f["stood"]) > 0.0 and to.length() < 0.45:
		diff = angle_difference(yaw, float(f["clean_yaw"]))
	var dyaw := clampf(diff, -turn * delta, turn * delta)
	yaw += dyaw
	f["yaw"] = yaw
	want_speed *= 1.0 - clampf(absf(diff) / 2.0, 0.0, 0.6)
	# over whatever stands here and ahead, and under the surface; looking further ahead at speed
	var fwd := Vector3(-sin(yaw), 0, -cos(yaw))
	var speed: float = f["speed"]
	var under := _top(pos)
	var ahead := maxf(_top(pos + fwd * 0.7), _top(pos + fwd * (1.1 + speed * 0.7)))
	var floor_y := maxf(under, ahead)
	var roof := float(_ls.sea) - 0.55
	var want_y := minf(floor_y + want_h, roof)
	if level > -90.0:
		want_y = clampf(level, minf(floor_y + 0.5, roof), roof)
	var least := floor_y + 0.32 + 0.1 * float(f["len"])
	if pos.y < least:
		want_speed *= clampf(1.0 - (least - pos.y) * 1.6, 0.12, 1.0)       # (up first, then on)
	f["speed"] = move_toward(speed, want_speed, delta * (3.2 if f["state"] == "dash" else (1.6 if f["state"] == "away" else 0.45)))
	speed = f["speed"]
	f["fastest"] = maxf(float(f["fastest"]), speed)
	var vy := clampf((want_y - pos.y) * 1.6, -0.4, 0.75)
	pos += fwd * (speed * delta) + Vector3(0, vy * delta, 0)
	f["pos"] = pos
	f["pitch"] = lerpf(float(f["pitch"]), 0.32 if f["state"] == "clean" and float(f["stood"]) > 0.0 else clampf(atan2(vy, maxf(speed, 0.25)) * 0.65, -0.45, 0.45), 1.0 - exp(-2.5 * delta))
	f["roll"] = lerpf(float(f["roll"]), clampf(dyaw / maxf(delta, 0.001) * 0.16, -0.25, 0.25), 1.0 - exp(-2.5 * delta))
	# a few strokes, then a glide
	f["stroke"] = fmod(float(f["stroke"]) + delta, 3.4)
	var strokes := 1.0 if speed > 0.8 else lerpf(0.22, 0.85, smoothstep(0.0, 0.4, float(f["stroke"])) * (1.0 - smoothstep(1.7, 2.3, float(f["stroke"]))))
	f["amp"] = lerpf(float(f["amp"]), strokes * (0.4 if f["state"] == "rest" else 1.0), 1.0 - exp(-4.0 * delta))
	f["phase"] = fmod(float(f["phase"]) + delta * (1.6 + speed * 6.5 * 0.6 / float(f["len"])), TAU * 16.0)
	f["bend"] = lerpf(float(f["bend"]), clampf(-dyaw / maxf(delta, 0.001) * 0.55, -0.8, 0.8), 1.0 - exp(-4.0 * delta))
	_pose(f)


func _pose(f: Dictionary) -> void:
	var mi: MeshInstance3D = f["node"]
	var b := Basis(Vector3.UP, float(f["yaw"])) * Basis(Vector3.RIGHT, float(f["pitch"])) * Basis(Vector3.BACK, float(f["roll"]))
	mi.global_transform = Transform3D(b.scaled(Vector3.ONE * (float(f["len"]) / 3.6)), f["pos"])
	mi.set_instance_shader_parameter("phase", f["phase"])
	mi.set_instance_shader_parameter("amp", f["amp"])
	mi.set_instance_shader_parameter("bend", f["bend"])


# ------------------------------------------------------------------ for the tests
func visit_now() -> void:
	for f: Dictionary in fish:
		f["curious"] = 0.0


func report() -> Array:
	var out: Array = []
	for f: Dictionary in fish:
		out.append({"length": f["len"], "home": f["home"], "at": (f["pos"] as Vector3).snapped(Vector3.ONE * 0.1), "state": f["state"], "visits": f["visits"], "dashes": f["dashes"], "small fish put to flight": f.get("scared", 0),
			"nearest a swimmer": snappedf(float(f["nearest"]), 0.01), "fastest": snappedf(float(f["fastest"]), 0.01)})
	return out


## Their lives in a moment. `swimmer`: 0 nobody, 1 somebody drifts through the big one's part
## of the reef near the surface, 2 the same at a diver's depth; `dusk`: 1 as at dusk.
func soak(seconds := 600.0, swimmer := 0, dusk := 0.0) -> Dictionary:
	_everybody = true
	_dusk_test = dusk
	var dt := 0.05
	var o := {"samples": 0, "in a coral or the floor": 0, "least room": 99.0, "at the surface": 0, "far from home": 0, "nearest to one another or a triggerfish": 99.0}
	var states := {}
	var way := 0.0
	var steepest := 0.0
	for f: Dictionary in fish:
		f["nearest"] = 1e9
		f["fastest"] = 0.0
		f["visits"] = 0
		f["dashes"] = 0
	var h: Vector2 = fish[0]["home"]
	if dusk > 0.5 and _small:
		# (two schools are set down in the hunters' parts of the reef, and live along)
		for k in mini(2, (_small._schools as Array).size()):
			var sc: Dictionary = _small._schools[k]
			var hk: Vector2 = fish[k]["home"]
			var to := Vector3(hk.x + 3.0, float(_seabed.top_at(hk, 1.0)) + 1.0 - float(_ls.sea), hk.y)
			for q: Dictionary in sc["fish"]:
				q["pos"] = (q["pos"] as Vector3) + to - (sc["center"] as Vector3)
			sc["center"] = to
			sc["target"] = to
	for s in int(seconds / dt):
		if dusk > 0.5 and _small:
			for k in mini(2, (_small._schools as Array).size()):
				_small._update_fish(_small._schools[k], dt, Vector3(1e5, 0, 0), false, Vector3.ZERO, false)
		var eye := Vector3(1e5, 0, 0)
		if swimmer > 0:
			var q := h + Vector2(cos(s * dt * 0.02), sin(s * dt * 0.027)) * 9.0
			eye = Vector3(q.x, float(_ls.sea) - 0.1, q.y)
			if swimmer == 2:
				eye.y = minf(float(_seabed.top_at(q, 1.0)) + 1.2, eye.y)
		var was: Array = fish.map(func(f: Dictionary) -> Vector3: return f["pos"])
		update(dt, eye, 0.0)
		for k in fish.size():
			var f: Dictionary = fish[k]
			var p: Vector3 = f["pos"]
			way += p.distance_to(was[k])
			steepest = maxf(steepest, absf(p.y - (was[k] as Vector3).y) / dt)
			if s % 5 == 0:
				o["samples"] += 1
				states[f["state"]] = int(states.get(f["state"], 0)) + 1
				var room := p.y - float(_seabed.top_at(Vector2(p.x, p.z), 0.0)) - 0.17 * float(f["len"])
				o["least room"] = minf(o["least room"], room)
				if room < 0.0:
					o["in a coral or the floor"] += 1
				if p.y > float(_ls.sea) - 0.35:
					o["at the surface"] += 1
				if Vector2(p.x, p.z).distance_to(f["home"]) > float(f["range"]) + 3.0:
					o["far from home"] += 1
				for g: Dictionary in fish + (_rl.triggers as Array):
					if not is_same(f, g):
						o["nearest to one another or a triggerfish"] = minf(o["nearest to one another or a triggerfish"], p.distance_to(g["pos"]))
	_everybody = false
	_dusk_test = -1.0
	o["swum (m)"] = snappedf(way, 0.1)
	o["fastest up or down"] = snappedf(steepest, 0.01)
	o["states"] = states
	o["now"] = report()
	return o
