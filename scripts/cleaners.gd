extends Node3D
## Bluestreak cleaner wrasses (Labroides dimidiatus): fish a finger long that live by picking parasites
## and dead skin off others. Each pair or trio has its station, a big coral off the start beach,
## and its clients come there: a fish of a passing school (scripts/fish.gd: invite()) leaves the others,
## holds still, head up or head down, and is gone over from snout to tail; so does the big red snapper
## (scripts/snappers.gd), and the station nearest the giant grouper's home has the grouper.
## A wrasse that sees a client come dances: it bobs up and down on the spot. With a
## swimmer who keeps still under water one comes up, dances before the mask and goes over them too, at
## half a meter; from one who rushes in they slip down behind their coral. At night they lie at its foot.
## Created by reef_life.gd when the coral garden has grown: they take no place from anybody.
## Model: reef_models.gd: cleaner_wrasse(), species 3 in shaders/reef_fish.gdshader.

const NEAR := 45.0             # beyond this nobody sees them: they wait
const LOOK_NEAR := 0.5         # no nearer to a swimmer's eye than this

var stations: Array = []       # see _add_station()
var fish: Array = []
var placed := false
var placed_us := 0             # (for the tests) how long the search for the stations took
var _rl: Node
var _ls: Node
var _seabed: Node
var _small: Node
var _player: Node3D
var _mm: MultiMesh
var _rng := RandomNumberGenerator.new()
var _forms := {}               # mesh -> its outline (_form())
var _eye_was := Vector3.ZERO
var _pace := 0.0
var _calm := 0.0
var _everybody := false        # (the soak: nobody is left out for being far away)
var _under := false
var _time := 0.0
var _markers: Array = []


func setup(rl: Node, ls: Node, seabed: Node, player: Node3D) -> void:
	_rl = rl
	_ls = ls
	_seabed = seabed
	_player = player
	_small = _rl.get_node_or_null("../../Fish")
	_rng.seed = 7707
	var t0 := Time.get_ticks_usec()
	_place()
	placed_us = Time.get_ticks_usec() - t0
	_mm = MultiMesh.new()
	_mm.transform_format = MultiMesh.TRANSFORM_3D
	_mm.use_custom_data = true
	_mm.mesh = load("res://scripts/reef_models.gd").cleaner_wrasse()
	_mm.instance_count = fish.size()
	_mm.custom_aabb = AABB(Vector3(-300, -40, -300), Vector3(600, 80, 600))
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/reef_fish.gdshader")
	var mi := MultiMeshInstance3D.new()
	mi.name = "Wrasses"
	mi.multimesh = _mm
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	placed = true
	_draw()


# ------------------------------------------------------------------ the stations
## The first by the grouper's home, the second where people snorkel first, the third in the big
## snapper's part of the reef.
func _place() -> void:
	var g: Dictionary = _rl.grouper
	var snappers: Array = _rl.snappers.fish if _rl.snappers else []
	var want: Array = []
	if not g.is_empty():
		want.append([Vector2((g["home"] as Vector3).x, (g["home"] as Vector3).z), true])
	want.append([Vector2(42.0, 14.0), false])
	want.append([snappers[0]["home"] if not snappers.is_empty() else Vector2(58.0, -8.0), false])
	for w: Array in want:
		var best := {}
		var best_v := 1e9
		for b: Array in _seabed.big_corals:
			var p: Vector2 = b[0]
			var ground: float = b[3]
			var top := ground + float(b[2])
			# (deep enough at low water, and a coral that stands up from the floor)
			if ground > -2.3 or ground < -6.6 or top > -1.6 or float(b[2]) < 0.35 or float(b[1]) > 1.5:
				continue
			var d := p.distance_to(w[0])
			if d > (8.0 if w[1] else 26.0) or d - float(b[2]) * 4.0 >= best_v or not _apart(p):
				continue
			var spot := _spot(b, w[1])
			if spot == Vector3.INF:
				continue
			best_v = d - float(b[2]) * 4.0
			best = {"coral": b, "spot": spot, "big": w[1]}
		if not best.is_empty():
			_add_station(best)


func _apart(p: Vector2) -> bool:
	for s: Dictionary in stations:
		if Vector2((s["pos"] as Vector3).x, (s["pos"] as Vector3).z).distance_to(p) < 9.0:
			return false
	for c: Dictionary in (_rl.colonies as Array) + (_rl.morays as Array) + (_rl.octopuses as Array):
		if Vector2((c["pos"] as Vector3).x, (c["pos"] as Vector3).z).distance_to(p) < 3.0:
			return false
	for l: Dictionary in _rl.lionfish:
		if (l["c"] as Vector2).distance_to(p) < 3.0:
			return false
	return true


## Where a client stands beside the coral `b`: water over open floor (for the grouper: room for it).
func _spot(b: Array, big: bool) -> Vector3:
	var p: Vector2 = b[0]
	var best := Vector3.INF
	var best_d := 1e9
	for ring: float in ([1.0, 1.5, 2.0] if big else [0.45, 0.6, 0.8]):
		for i in 24:
			var a := TAU * i / 24.0
			var q := p + Vector2.from_angle(a) * (float(b[1]) + ring)
			var y: float = _ls.ground(q.x, q.y)
			if big:
				var h: Vector3 = _rl.grouper["home"]
				if q.distance_to(Vector2(h.x, h.z)) > 8.5 or not _rl._grouper_free(q, 1.0):
					continue
				y += 0.95
			else:
				y += clampf(float(b[2]) * 0.9, 0.55, 1.1)
				if float(_seabed.top_at(q, 0.3)) > y - 0.35 or float(_small._coral(q.x, q.y)) > y - 0.3 or y > -1.3:
					continue
			# (rather on the side of the open water)
			var d := ring * 10.0 + _rng.randf()
			if d < best_d:
				best_d = d
				best = Vector3(q.x, y, q.y)
		if best != Vector3.INF:
			break
	return best


func _add_station(d: Dictionary) -> void:
	var b: Array = d["coral"]
	var n := stations.size()
	var pos := Vector3((b[0] as Vector2).x, float(b[3]), (b[0] as Vector2).y)
	var s := {"pos": pos, "r": float(b[1]), "h": float(b[2]), "spot": d["spot"], "big": d["big"], "client": {}, "t": _rng.randf_range(4.0, 15.0),
		"big_t": _rng.randf_range(25.0, 90.0), "served": {}, "fish": [], "look_t": 0.0}
	for k in (3 if n == 1 else 2):
		var f := {"st": s, "rank": k, "len": [0.105, 0.088, 0.07][k] * _rng.randf_range(0.95, 1.05), "pos": pos + Vector3(0, float(b[2]) + 0.15 + 0.1 * k, 0), "dir": Vector3.FORWARD.rotated(Vector3.UP, _rng.randf() * TAU),
			"vel": Vector3.ZERO, "goal": pos + Vector3(0, float(b[2]) + 0.15, 0), "t": 0.0, "state": "home", "phase": _rng.randf(), "amp": 0.2, "turn": 0.5, "dance": 0.0,
			"u": 0.2, "a": 1.0, "to_u": 0.2, "to_a": 1.0, "peck": 0.0, "bob": _rng.randf() * TAU, "hide": 0.0}
		(s["fish"] as Array).append(f)
		fish.append(f)
	stations.append(s)


# ------------------------------------------------------------------ the clients' outlines
## How far out a fish's skin (fins too) is, for 16 places along it and 12 around it, from its mesh.
const FORM_U := 16
const FORM_A := 12

func _form(mesh: Mesh) -> Dictionary:
	if _forms.has(mesh):
		return _forms[mesh]
	var box := mesh.get_aabb()
	var r := PackedFloat32Array()
	r.resize(FORM_U * FORM_A)
	for i in mesh.get_surface_count():
		for v: Vector3 in mesh.surface_get_arrays(i)[Mesh.ARRAY_VERTEX]:
			var u := clampi(int((v.z - box.position.z) / box.size.z * FORM_U), 0, FORM_U - 1)
			var a := posmod(roundi(atan2(v.x, v.y) / TAU * FORM_A), FORM_A)
			r[u * FORM_A + a] = maxf(r[u * FORM_A + a], Vector2(v.x, v.y).length())
	# (gaps between the mesh's points, and a hand's softness: the most of the neighbors)
	var src := r.duplicate()
	for u in FORM_U:
		for a in FORM_A:
			var m := 0.0
			for du in range(-1, 2):
				for da in range(-1, 2):
					m = maxf(m, src[clampi(u + du, 0, FORM_U - 1) * FORM_A + posmod(a + da, FORM_A)] * (1.0 if du == 0 and da == 0 else 0.84))
			r[u * FORM_A + a] = m
	_forms[mesh] = {"z0": box.position.z, "len": box.size.z, "r": r}
	return _forms[mesh]


func _reach(form: Dictionary, u: float, a: float) -> float:
	var fu := clampf(u * FORM_U - 0.5, 0.0, FORM_U - 1.001)
	var fa := fposmod(a / TAU * FORM_A, FORM_A)
	var i := int(fu)
	var j := int(fa)
	var r: PackedFloat32Array = form["r"]
	var k := (j + 1) % FORM_A
	return lerpf(lerpf(r[i * FORM_A + j], r[i * FORM_A + k], fa - j), lerpf(r[(i + 1) * FORM_A + j], r[(i + 1) * FORM_A + k], fa - j), fu - i)


## Where the client is: its place in the world (scaled), and its mesh.
func _client_at(c: Dictionary) -> Transform3D:
	if c["kind"] == "small":
		var f: Dictionary = c["f"]
		return Transform3D((f["basis"] as Basis).scaled(Vector3.ONE * float(f["scale"])), (f["pos"] as Vector3) + Vector3(0, float(_small._tide), 0))
	return (c["node"] as Node3D).global_transform


## The place just off the client's skin at (u: 0 snout .. 1 tail, a: around it, 0 the back), and the way out from it.
func _on(c: Dictionary, xf: Transform3D, u: float, a: float, off: float) -> Array:
	var form: Dictionary = c["form"]
	var sc := xf.basis.get_scale().x
	var way := Vector3(sin(a), cos(a), 0.0)
	var p := way * (_reach(form, u, a) + off / sc) + Vector3(0, 0, float(form["z0"]) + u * float(form["len"]))
	return [xf * p, (xf.basis * way).normalized()]


# ------------------------------------------------------------------ calling and serving
func _call_client(s: Dictionary, night: float) -> void:
	var spot: Vector3 = s["spot"]
	var away: Vector3 = spot - (s["pos"] as Vector3)
	var yaw := atan2(-away.x, -away.z) + PI * 0.5 * (1.0 if _rng.randf() < 0.5 else -1.0)       # side on to the coral
	if float(s["big_t"]) <= 0.0:
		s["big_t"] = _rng.randf_range(150.0, 330.0)
		if s["big"]:
			if _rl.grouper_call(spot, _rng.randf_range(35.0, 60.0)):
				s["client"] = {"kind": "grouper", "node": _rl.grouper["node"], "form": _form((_rl.grouper["node"] as MeshInstance3D).mesh), "state": "coming", "t": 60.0}
				return
		elif _rl.snappers and _rl.snappers.call_in(spot, yaw, _rng.randf_range(20.0, 35.0)):
			var f: Dictionary = _rl.snappers.fish[0]
			s["client"] = {"kind": "snapper", "node": f["node"], "f": f, "form": _form((f["node"] as MeshInstance3D).mesh), "state": "coming", "t": 60.0}
			return
	if _small == null or night > 0.3:
		return
	var at := spot
	if s["big"]:
		# (the small ones do not stand where the grouper does, but nearer the coral)
		at = (s["pos"] as Vector3) + Vector3(away.x, 0, away.z).normalized() * (float(s["r"]) + 0.5)
		at.y = spot.y - 0.2
	var f: Dictionary = _small.invite(at, yaw, 15.0)
	if f.is_empty():
		return
	var mesh: Mesh = null
	for m: String in _small._fish_by_mesh:
		for o: Dictionary in _small._fish_by_mesh[m]:
			if is_same(o, f):
				mesh = (_small._mm[m] as MultiMesh).mesh
	s["client"] = {"kind": "small", "f": f, "form": _form(mesh), "state": "coming", "t": 45.0}


## Is the client still the station's, and has it come?
func _client_stands(c: Dictionary) -> int:
	match c["kind"]:
		"small":
			var f: Dictionary = c["f"]
			return -1 if not f.has("client") else (1 if f["client"]["there"] else 0)
		"grouper":
			return _rl.grouper_stands()
	return _rl.snappers.stands()


func _send_off(s: Dictionary) -> void:
	var c: Dictionary = s["client"]
	match c["kind"]:
		"small":
			if (c["f"] as Dictionary).has("client"):
				_small.let_go(c["f"])
		"grouper":
			_rl.grouper_done()
		_:
			_rl.snappers.done()
	s["client"] = {}
	s["t"] = _rng.randf_range(10.0, 35.0)


func _update_station(s: Dictionary, delta: float, night: float, eye: Vector3, there: bool) -> void:
	s["t"] = float(s["t"]) - delta
	s["big_t"] = float(s["big_t"]) - delta
	s["look_t"] = float(s["look_t"]) - delta
	var c: Dictionary = s["client"]
	if c.is_empty():
		if float(s["t"]) <= 0.0 and night < 0.4:
			s["t"] = 4.0
			# (nobody comes with a swimmer right at the place)
			if not there or eye.distance_to(s["spot"]) > 1.8:
				_call_client(s, night)
		return
	c["t"] = float(c["t"]) - delta
	var stands := _client_stands(c)
	if stands < 0 or float(c["t"]) <= 0.0 or night > 0.6:
		if c["state"] == "served" and (stands >= 0 or c["kind"] != "small" and float(c["t"]) < 42.0):
			(s["served"] as Dictionary)[c["kind"]] = int((s["served"] as Dictionary).get(c["kind"], 0)) + 1
		elif c["state"] == "served":
			(s["served"] as Dictionary)["left early"] = int((s["served"] as Dictionary).get("left early", 0)) + 1
		else:
			(s["served"] as Dictionary)["never came"] = int((s["served"] as Dictionary).get("never came", 0)) + 1
		_send_off(s)
	elif c["state"] == "coming" and stands == 1:
		c["state"] = "served"
		c["t"] = _rng.randf_range(14.0, 30.0) if c["kind"] == "small" else 60.0      # (the big ones go by themselves)


# ------------------------------------------------------------------ the wrasses
func _top(p: Vector3) -> float:
	return float(_seabed.top_at(Vector2(p.x, p.z), 0.06))


func _home_goal(f: Dictionary, eye: Vector3, hide: bool, night: bool) -> void:
	var s: Dictionary = f["st"]
	var pos: Vector3 = s["pos"]
	var a := _rng.randf() * TAU
	var r := float(s["r"]) + _rng.randf_range(0.09, 0.3)
	var h := _rng.randf_range(0.3, 1.0) * float(s["h"]) + 0.12
	if hide:
		# behind the coral, seen from the swimmer, and low
		a = atan2(pos.z - eye.z, pos.x - eye.x) + _rng.randf_range(-0.5, 0.5)
		r = float(s["r"]) + 0.1
		h = 0.14
	elif night:
		a = 2.4 * int(f["rank"]) + 0.7
		r = float(s["r"]) + 0.08
		h = 0.07
	elif _rng.randf() < 0.45:
		r = _rng.randf() * float(s["r"])
		h = float(s["h"]) + _rng.randf_range(0.1, 0.32)
	var g := pos + Vector3(cos(a) * r, 0, sin(a) * r)
	g.y = maxf(pos.y + h, _top(g) + 0.06)
	f["goal"] = g


func _process(delta: float) -> void:
	if not placed or _player == null:
		return
	var eye := _player.global_position + Vector3(0, 0.95, 0)
	_under = _player.get("underwater") == true
	var cam := get_viewport().get_camera_3d()
	if _under and cam:
		eye = cam.global_position
	update(minf(delta, 0.1), eye, float(_rl._daycycle.night) if _rl._daycycle else 0.0)


func update(delta: float, eye: Vector3, night: float) -> void:
	_time += delta
	var v := (eye - _eye_was) / maxf(delta, 0.001)
	_eye_was = eye
	v.y *= 0.5
	_pace = lerpf(_pace, minf(v.length(), 6.0), 1.0 - exp(-3.0 * delta))
	_calm = _calm + delta if _pace < 0.35 else 0.0
	var there := eye.y < float(_ls.sea) + 0.6 and float(_ls.ground(eye.x, eye.z)) < float(_ls.sea) - 1.0
	var any := false
	for s: Dictionary in stations:
		if not _everybody and eye.distance_to(s["pos"]) > NEAR:
			if not (s["client"] as Dictionary).is_empty():
				_send_off(s)
			continue
		any = true
		_update_station(s, delta, night, eye, there)
		for f: Dictionary in s["fish"]:
			_one(f, s, delta, eye, night > 0.6, there)
	visible = any
	if any:
		_draw()
	if not _markers.is_empty():
		_move_markers()


func _one(f: Dictionary, s: Dictionary, delta: float, eye: Vector3, asleep: bool, there: bool) -> void:
	var pos: Vector3 = f["pos"]
	var d := pos.distance_to(eye) if there else 1e9
	var c: Dictionary = s["client"]
	f["t"] = float(f["t"]) - delta
	f["hide"] = float(f["hide"]) - delta
	var want := pos
	var face := Vector3.ZERO
	var pace := 0.25
	var dance := 0.0
	# somebody rushes in, or is right upon it: down behind the coral
	if d < lerpf(0.4, 1.9, clampf((_pace - 0.3) / 1.4, 0.0, 1.0)) and float(f["hide"]) <= 0.0 and not asleep:
		f["hide"] = _rng.randf_range(3.0, 6.0)
		f["state"] = "hide"
		_home_goal(f, eye, true, false)
	if float(f["hide"]) > 0.0:
		want = f["goal"]
		pace = 0.9
	elif asleep:
		if f["state"] != "asleep":
			f["state"] = "asleep"
			_home_goal(f, eye, false, true)
		want = f["goal"]
	elif not c.is_empty() and c["state"] == "served" and (int(f["rank"]) < 2 or c["kind"] != "small"):
		if f["state"] != "clean":
			f["state"] = "clean"
			f["t"] = 0.0
			f["u"] = -1.0
		var xf := _client_at(c)
		if float(f["u"]) < 0.0:
			# (where on the client it arrives: the place nearest to it)
			var l := xf.affine_inverse() * pos
			f["u"] = clampf((l.z - float(c["form"]["z0"])) / float(c["form"]["len"]), 0.08, 0.92)
			f["a"] = fposmod(atan2(l.x, l.y), TAU)
			f["to_u"] = f["u"]
			f["to_a"] = f["a"]
		var size := float(c["form"]["len"]) * xf.basis.get_scale().x
		if float(f["t"]) <= 0.0:
			# on to the next place: mostly a little further on, now and then right over to the other side;
			# much about the head and the gills
			f["t"] = _rng.randf_range(0.7, 2.6)
			f["to_u"] = clampf(float(f["u"]) + _rng.randf_range(-0.2, 0.2), 0.06, 0.9) if _rng.randf() < 0.7 else _rng.randf_range(0.06, 0.32)
			f["to_a"] = float(f["a"]) + _rng.randf_range(-0.9, 0.9) * (1.0 if _rng.randf() < 0.8 else 2.6)
		var du := float(f["to_u"]) - float(f["u"])
		var da := float(f["to_a"]) - float(f["a"])
		var girth := maxf(_reach(c["form"], float(f["u"]), float(f["a"])) * xf.basis.get_scale().x, 0.03)
		var way := Vector2(du * size, da * girth)
		var step := minf(way.length(), 0.22 * delta)
		if way.length() > 0.002:
			f["u"] = float(f["u"]) + du * step / way.length()
			f["a"] = float(f["a"]) + da * step / way.length()
		var moving := way.length() > 0.02
		# (picking: the snout goes to the skin and back, quick little jerks)
		f["peck"] = 0.0 if moving else maxf(sin(_time * 9.0 + float(f["bob"])), 0.0)
		var half := float(f["len"]) * 0.5
		var at := _on(c, xf, float(f["u"]), float(f["a"]), half * (0.55 if moving else 0.78) + 0.016 - 0.012 * float(f["peck"]))
		want = at[0]
		var on := _on(c, xf, float(f["u"]) + signf(du) * 0.03, float(f["a"]) + signf(da) * 0.1, half * 0.62 + 0.02)
		var along := (on[0] as Vector3) - (at[0] as Vector3)
		face = ((along.normalized() if along.length() > 0.001 else xf.basis.z.normalized()) - (at[1] as Vector3) * (0.15 if moving else 1.3)).normalized()
		pace = 0.7
	elif not c.is_empty() and c["state"] == "coming":
		# it dances: up over the coral, toward the client, bobbing
		f["state"] = "dance"
		var spot: Vector3 = s["spot"]
		var to := spot - (s["pos"] as Vector3)
		to.y = 0.0
		want = (s["pos"] as Vector3) + to.normalized() * (float(s["r"]) * 0.5 + 0.12 * int(f["rank"])) + to.normalized().cross(Vector3.UP) * 0.22 * (int(f["rank"]) - 0.5)
		want.y = maxf((s["pos"] as Vector3).y + float(s["h"]) + 0.2, _top(want) + 0.18)
		face = (_client_at(c).origin - pos).normalized()
		dance = 1.0
	elif there and _under and int(f["rank"]) == 0 and _calm > 5.0 and float(s["look_t"]) <= 0.0 and eye.distance_to(s["pos"]) < 3.6 + float(s["r"]):
		# a swimmer who keeps still is looked over too
		f["state"] = "swimmer"
		var t := float(f.get("with", 0.0)) + delta
		f["with"] = t
		var side := Basis(Vector3.UP, sin(t * 0.55) * 0.8)
		var toward := (s["pos"] as Vector3) + Vector3(0, float(s["h"]), 0) - eye
		toward.y *= 0.4
		want = eye + (side * toward.normalized()) * (LOOK_NEAR + 0.12 + 0.05 * sin(t * 1.3))
		want.y = clampf(want.y, _top(want) + 0.15, float(_ls.sea) - 0.25)
		face = (eye - pos).normalized() + (side * toward.normalized()).cross(Vector3.UP) * 0.8
		dance = 0.8 if fmod(t, 6.0) < 2.5 else 0.0
		if t > 24.0:
			f["with"] = 0.0
			s["look_t"] = _rng.randf_range(60.0, 140.0)
			s["looked"] = int(s.get("looked", 0)) + 1
	else:
		if f["state"] != "home" or float(f["t"]) <= 0.0:
			f["state"] = "home"
			f["t"] = _rng.randf_range(1.0, 5.0)
			_home_goal(f, eye, false, false)
		want = f["goal"]
	# not into one another
	for o: Dictionary in s["fish"]:
		if not is_same(o, f):
			var gap := pos - (o["pos"] as Vector3)
			if gap.length() < 0.14:
				want += (gap.normalized() if gap.length() > 0.001 else Vector3(0.1 * (int(f["rank"]) - 0.5), 0, 0)) * (0.16 - gap.length())
	# there: quick short moves, slower as it comes near
	var to_want := want - pos
	var most := pace if to_want.length() < 0.5 else maxf(pace, 0.55)
	var go := (to_want * (5.0 if f["state"] == "clean" else 2.6)).limit_length(most)
	var vel := (f["vel"] as Vector3).lerp(go, 1.0 - exp(-8.0 * delta))
	var np := pos + vel * delta
	# never into a coral, the floor or a swimmer's face; out of the water neither
	var top := _top(np) + 0.05
	if np.y < top:
		if top - np.y < 0.03:
			np.y = top
		else:
			np = Vector3(pos.x, pos.y + 0.45 * delta, pos.z)       # (up along it, then over)
			vel = Vector3(0, 0.45, 0)
	if d < 5.0 and np.distance_to(eye) < LOOK_NEAR and float(f["hide"]) <= 0.0:
		np = eye + (np - eye).normalized() * minf(maxf(np.distance_to(eye), pos.distance_to(eye)) + 0.2 * delta, LOOK_NEAR)
	if f["state"] == "clean" and not c.is_empty():
		# (a client that jerks or turns pushes it along: never into its skin)
		var cx := _client_at(c)
		var l := cx.affine_inverse() * np
		var cu := (l.z - float(c["form"]["z0"])) / float(c["form"]["len"])
		if cu > 0.0 and cu < 1.0:
			var skin := _reach(c["form"], cu, atan2(l.x, l.y)) + 0.012 / cx.basis.get_scale().x
			var r := Vector2(l.x, l.y)
			if r.length() < skin:
				r = (r.normalized() if r.length() > 0.001 else Vector2(1, 0)) * skin
				np = cx * Vector3(r.x, r.y, l.z)
	np.y = minf(np.y, float(_ls.sea) - 0.18)
	f["pos"] = np
	f["vel"] = vel
	var speed := vel.length()
	var dir: Vector3 = f["dir"]
	var tgt := face if face != Vector3.ZERO else (vel.normalized() if speed > 0.05 else Vector3(dir.x, dir.y * 0.3, dir.z))
	if face != Vector3.ZERO and to_want.length() > 0.25 and speed > 0.2:
		tgt = vel.normalized()
	tgt.y = clampf(tgt.y, -0.9, 0.9)
	tgt = tgt.normalized()
	if tgt.length() < 0.5:
		tgt = dir
	var nd := (dir.slerp(tgt, 1.0 - exp(-9.0 * delta)) if dir.dot(tgt) > -0.97 else dir.rotated(Vector3.UP, 6.0 * delta)).normalized()
	if absf(nd.y) > 0.93:
		nd = Vector3(nd.x + 0.05, nd.y * 0.9, nd.z + 0.05).normalized()
	f["turn"] = lerpf(float(f["turn"]), 0.5 - clampf(dir.cross(nd).y / maxf(delta, 0.001) * 0.12, -0.4, 0.4), 1.0 - exp(-8.0 * delta))
	f["dir"] = nd
	f["dance"] = lerpf(float(f["dance"]), dance, 1.0 - exp(-4.0 * delta))
	f["amp"] = lerpf(float(f["amp"]), clampf(speed / 0.7, 0.05, 1.0), 1.0 - exp(-6.0 * delta))
	f["phase"] = fposmod(float(f["phase"]) + delta * (0.4 if asleep else 1.6 + speed * 7.0), 1.0)


func _draw() -> void:
	for i in fish.size():
		var f: Dictionary = fish[i]
		var w := _time * TAU * 1.5 + float(f["bob"])
		var k: float = f["dance"]
		# (the dance: the whole fish rises and dips, the tail end the more)
		var b := Basis.looking_at(f["dir"], Vector3.UP) * Basis(Vector3.RIGHT, sin(w + 1.1) * 0.4 * k)
		_mm.set_instance_transform(i, Transform3D(b.scaled(Vector3.ONE * (float(f["len"]) / 3.6)), (f["pos"] as Vector3) + Vector3(0, sin(w) * 0.035 * k, 0)))
		_mm.set_instance_custom_data(i, Color(3.0 / 255.0, f["phase"], f["amp"], f["turn"]))


# ------------------------------------------------------------------ for the tests
func report() -> Array:
	var out: Array = []
	for s: Dictionary in stations:
		var c: Dictionary = s["client"]
		out.append({"at": (s["pos"] as Vector3).snapped(Vector3.ONE * 0.1), "coral r, h": [snappedf(s["r"], 0.01), snappedf(s["h"], 0.01)], "spot": (s["spot"] as Vector3).snapped(Vector3.ONE * 0.1), "for the grouper": s["big"],
			"client": [c["kind"], c["state"]] if not c.is_empty() else [], "served": s["served"], "swimmers looked over": s.get("looked", 0),
			"wrasses": (s["fish"] as Array).map(func(f: Dictionary) -> String: return f["state"])})
	return out


## The next one comes now: `kind` "" anybody, "big" the grouper or the snapper.
func call_now(i: int, kind := "") -> void:
	var s: Dictionary = stations[i]
	if not (s["client"] as Dictionary).is_empty():
		_send_off(s)
	s["t"] = 0.0
	s["big_t"] = 0.0 if kind == "big" else 200.0


## Their lives in a moment, those of the schools, the grouper and the snappers with them. `swimmer`: 0 nobody,
## 1 somebody who hangs still by station `at`, 2 somebody who swims through it again and again.
func soak(seconds := 300.0, swimmer := 0, at := 1) -> Dictionary:
	_everybody = true
	var o := {"samples": 0, "in a coral or the floor": 0, "least over it": 99.0, "at the surface": 0, "inside their client": 0, "from its skin (cm)": [99.0, 0.0], "nearest to one another": 99.0, "nearest a swimmer": 99.0, "fastest": 0.0, "NaN": 0}
	var states := {}
	var dt := 1.0 / 30.0
	var s0: Dictionary = stations[at]
	var base := (s0["pos"] as Vector3) + Vector3(0, float(s0["h"]) + 0.6, 0)
	var was_place := _player.global_position
	var had := _under
	# (the schools go by the walker: they are brought along)
	_small.set_process(false)
	for i in int(seconds / dt):
		var t := i * dt
		var eye := Vector3(1e5, 0, 0)
		if swimmer == 1:
			eye = base + Vector3(1.9, 0.5, 0.6)
		elif swimmer == 2:
			eye = base + Vector3(sin(t * 0.35) * 5.0, 0.2, cos(t * 0.21) * 2.0)
		_under = swimmer > 0
		_player.global_position = (eye if swimmer > 0 else base + Vector3(14.0, 1.0, 0)) - Vector3(0, 0.95, 0)
		_small._process(dt)
		_rl._everybody = true
		_rl._update_grouper(dt, eye, 0.0)
		_rl._everybody = false
		if _rl.snappers:
			_rl.snappers._everybody = true
			_rl.snappers.update(dt, eye, 0.0)
			_rl.snappers._everybody = false
		var was: Array = fish.map(func(f: Dictionary) -> Vector3: return f["pos"])
		update(dt, eye, 0.0)
		for k in fish.size():
			var f: Dictionary = fish[k]
			var p: Vector3 = f["pos"]
			if is_nan(p.x + p.y + p.z):
				o["NaN"] += 1
				continue
			o["fastest"] = maxf(o["fastest"], p.distance_to(was[k]) / dt)
			if i % 6 != 0:
				continue
			o["samples"] += 1
			for q: Dictionary in (f["st"] as Dictionary)["fish"]:
				if not is_same(q, f):
					o["nearest to one another"] = minf(o["nearest to one another"], p.distance_to(q["pos"]))
			states[f["state"]] = int(states.get(f["state"], 0)) + 1
			var room := p.y - float(_seabed.top_at(Vector2(p.x, p.z), 0.0))
			o["least over it"] = minf(o["least over it"], room)
			if room < 0.01:
				o["in a coral or the floor"] += 1
			if p.y > float(_ls.sea) - 0.1:
				o["at the surface"] += 1
			if swimmer > 0:
				o["nearest a swimmer"] = minf(o["nearest a swimmer"], p.distance_to(eye))
			var c: Dictionary = (f["st"] as Dictionary)["client"]
			if f["state"] == "clean" and not c.is_empty():
				var xf := _client_at(c)
				var l := xf.affine_inverse() * p
				var gap := (Vector2(l.x, l.y).length() - _reach(c["form"], (l.z - float(c["form"]["z0"])) / float(c["form"]["len"]), atan2(l.x, l.y))) * xf.basis.get_scale().x * 100.0
				if l.z > float(c["form"]["z0"]):
					o["from its skin (cm)"][0] = minf(o["from its skin (cm)"][0], gap)
					o["from its skin (cm)"][1] = maxf(o["from its skin (cm)"][1], gap)
					if gap < 0.0:
						o["inside their client"] += 1
	_everybody = false
	_under = had
	_player.global_position = was_place
	_small.set_process(true)
	o["states"] = states
	o["stations"] = report()
	return o


## A node that goes with a wrasse (`k`), or with station `k`'s client, for the test driver's camera.
func marker(k: int, client := false) -> Node3D:
	var m := Node3D.new()
	add_child(m)
	m.set_meta("k", k)
	m.set_meta("client", client)
	_markers.append(m)
	_move_markers()
	return m


func _move_markers() -> void:
	for m: Node3D in _markers:
		var k := int(m.get_meta("k"))
		if m.get_meta("client"):
			var c: Dictionary = stations[k]["client"]
			m.global_position = _client_at(c).origin if not c.is_empty() else stations[k]["spot"]
		else:
			m.global_position = fish[k]["pos"]
