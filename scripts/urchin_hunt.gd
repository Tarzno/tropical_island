extends Node3D
## The triggerfish's meal: how the two triggerfish of reef_life.gd take a long-spined urchin.
## As in nature the fish does not bite into the spines. It hangs in front of the urchin, its
## head down, and blows jets of water at its foot until it tips over; then it bites into the
## bare underside, where the spines are short, and sheds broken spines all around. What is
## left is an open shell. Now and then an urchin holds fast and the fish lets it be, and one
## that was tipped but not bitten rights itself.
##
## The urchins of the sea floor are MultiMeshes (seabed.gd). The one that is hunted is taken
## out of its MultiMesh and drawn by itself while this goes on. Fifteen minutes after a meal
## another urchin sits in the same place, once nobody can see it happen: the reef never runs
## out of them.
##
## reef_life.gd asks choose() for an urchin, brings the fish to its stand, and from there
## leaves the fish to contact() until that returns false. This node is a child of ReefLife.

const LEN := 3.6                 # the length the fish's mesh is built at
const MOUTH := Vector3(0.0, -0.16, -1.8)          # its mouth, in the mesh
const REGROW := 900.0            # seconds until another urchin sits there
const GRAINS := 260
const PUFFS := 60
const HOLDS_FAST := 0.2          # the share of urchins that do not tip

var _ls: Node
var _seabed: Node
var _player: Node3D
var _rng := RandomNumberGenerator.new()
var _time := 0.0
var _mat_loose: ShaderMaterial
var _mat_shell: StandardMaterial3D
var _shell_mesh: ArrayMesh
var _mouth_mesh: ArrayMesh
var _grain_mm: MultiMesh
var _grains: Array = []          # one dictionary each: p, v, size, color, long, t, rot
var _grain_next := 0
var _puff_mm: MultiMesh
var _puffs: Array = []           # [place, speed, age, life]
var _crunches: Array[AudioStream] = []
var _players: Array[AudioStreamPlayer3D] = []

var loose: Array = []            # urchins drawn by themselves (see _take())
var stats := {"hunts": 0, "tipped": 0, "held fast": 0, "eaten": 0, "broken off": 0, "righted": 0, "regrown": 0, "none in reach": 0}
var least_at := {}               # (for the tests) the least room under a hunting fish's body, by stage


func setup(ls: Node, seabed: Node, player: Node3D) -> void:
	_ls = ls
	_seabed = seabed
	_player = player
	_rng.seed = 60606
	_mat_loose = seabed.loose_urchin_material()
	_mat_shell = StandardMaterial3D.new()
	_mat_shell.vertex_color_use_as_albedo = true
	_mat_shell.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mat_shell.roughness = 0.85
	_shell_mesh = _shell()
	_mouth_mesh = _mouth()
	_grain_mm = MultiMesh.new()
	_grain_mm.transform_format = MultiMesh.TRANSFORM_3D
	_grain_mm.use_colors = true
	var box := BoxMesh.new()
	box.size = Vector3.ONE
	_grain_mm.mesh = box
	_grain_mm.instance_count = GRAINS
	_grain_mm.visible_instance_count = 0
	_grain_mm.custom_aabb = AABB(Vector3(-300, -40, -300), Vector3(600, 80, 600))
	var mi := MultiMeshInstance3D.new()
	mi.name = "Grains"
	mi.multimesh = _grain_mm
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.roughness = 1.0
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	_puff_mm = MultiMesh.new()
	_puff_mm.transform_format = MultiMesh.TRANSFORM_3D
	_puff_mm.use_custom_data = true
	var quad := QuadMesh.new()
	_puff_mm.mesh = quad
	_puff_mm.instance_count = PUFFS
	_puff_mm.visible_instance_count = 0
	_puff_mm.custom_aabb = _grain_mm.custom_aabb
	var pi := MultiMeshInstance3D.new()
	pi.name = "Silt"
	pi.multimesh = _puff_mm
	var pm := ShaderMaterial.new()
	pm.shader = Shader.new()
	pm.shader.code = SILT_SHADER
	pm.render_priority = 101       # (after the underwater veil, which goes by what is solid: see jellyfish.gd)
	pi.material_override = pm
	pi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(pi)
	# (the parrotfish's bite serves for the urchin's shell too; "Hydro": heard under water only)
	for i in 6:
		var path := "res://assets/audio/crunch_%d.wav" % i
		if ResourceLoader.exists(path):
			_crunches.append(load(path))
	for i in 2:
		var cp := AudioStreamPlayer3D.new()
		cp.bus = "Hydro" if AudioServer.get_bus_index("Hydro") >= 0 else "Master"
		cp.unit_size = 3.0
		cp.max_distance = 16.0
		cp.volume_db = -9.0
		add_child(cp)
		_players.append(cp)


# ------------------------------------------------------------------ choosing
## The urchins a fish can take: within its territory, in water deep enough, standing so that
## it can hang in front of them without its body in a coral, a rock or another urchin's
## spines. Corals do not move: this is found once, an urchin a frame, when the sea floor is
## done. Where a territory has fewer than ENOUGH of them, a few more are set at the feet of
## its corals first (the clown triggerfish's had two urchins, both wedged in). They come last
## of all and draw their own random numbers: nothing else on the sea floor moves for them.
const ENOUGH := 9
var _fish: Array = []
var _ok: Callable
var _queue: Array = []           # [fish, urchin] still to be looked at
var _stock_left := 400
var _stock_rng := RandomNumberGenerator.new()
var planted := 0


func know(fish: Array, ok: Callable) -> void:
	_fish = fish
	_stock_rng.seed = 4711
	_ok = ok
	for t: Dictionary in fish:
		t["prey_list"] = []
		for u: Dictionary in _seabed.urchins_near(t["home"], float(t["range"])):
			_queue.append([t, u])


func _look_at_one() -> void:
	if _queue.is_empty():
		if _stock_left > 0 and not _fish.is_empty():
			# (one fish after the other, a few places a frame)
			_stock_left -= 1
			_stock(_fish[_stock_left % _fish.size()])
		return
	var e: Array = _queue.pop_back()
	var t: Dictionary = e[0]
	var ways := _ways(t, e[1])
	if not ways.is_empty():
		(t["prey_list"] as Array).append({"u": e[1], "ways": ways})


## The bearings from which the fish t has room at the urchin u.
func _ways(t: Dictionary, u: Dictionary) -> Array:
	var out: Array = []
	var xf: Transform3D = u["xf"]
	# (the smaller fish takes the smaller urchins)
	if (float(t["len"]) < 0.6 and xf.basis.get_scale().x > 1.0) or not _ok.call(t, Vector2(xf.origin.x, xf.origin.z)):
		return out
	for h in 12:
		var dir := Vector2.from_angle(TAU * h / 12.0)
		if room_for(t, u, dir) > 0.04:
			out.append(dir)
	return out


func _stock(t: Dictionary) -> void:
	var g := _stock_rng
	var have: int = (t["prey_list"] as Array).size()
	var home: Vector2 = t["home"]
	if have >= ENOUGH:
		return
	for attempt in 3:
		var q := home + Vector2.from_angle(g.randf() * TAU) * (sqrt(g.randf()) * (float(t["range"]) - 0.5))
		var turn := g.randf() * TAU
		var sc := g.randf_range(0.7, 0.98)
		var y: float = _ls.ground(q.x, q.y)
		if not _seabed.room(q, 0.12, 1.0) or _seabed.overhung(q, 0.12):
			continue
		# (at the foot of a coral: it shelters there by day)
		var foot := false
		for h in 8:
			var e := q + Vector2.from_angle(TAU * h / 8.0) * 0.75
			if float(_seabed.top_at(e, 0.05)) > y + 0.15:
				foot = true
		if not foot:
			continue
		var xf := Transform3D((Basis(Quaternion(Vector3.UP, _seabed._normal(q))) * Basis(Vector3.UP, turn)).scaled(Vector3.ONE * sc), Vector3(q.x, y + 0.004, q.y))
		if _ways(t, {"xf": xf, "gone": false}).is_empty():
			continue
		_seabed._put(_seabed._occupied, q, 0.12)
		planted += 1
		_seabed.add_urchins([xf], xf.origin)
		for u: Dictionary in _seabed.urchins_near(q, 0.02):
			_queue.append([t, u])
		return


## One of them for the fish t; empty if none is there just now.
## Not one with a swimmer (`eye`) beside it or beside the way there.
func choose(t: Dictionary, eye: Vector3) -> Dictionary:
	var from: Vector3 = t["pos"]
	var free: Array = (t.get("prey_list", []) as Array).filter(func(e: Dictionary) -> bool:
		return not e["u"]["gone"] and Geometry3D.get_closest_point_to_segment(eye, from, center(e["u"]) + Vector3(0, 0.4, 0)).distance_to(eye) > 2.6)
	if free.is_empty():
		stats["none in reach"] += 1
		return {}
	var e: Dictionary = free[_rng.randi() % free.size()]
	var ways: Array = e["ways"]
	var dir: Vector2 = ways[_rng.randi() % ways.size()]
	var k := float(t["len"]) / LEN
	var stand := _blow_mouth(center(e["u"]), dir) - _basis(dir, BLOW_PITCH, 0.0) * MOUTH * k
	# (high enough there to turn about without a fin in a coral)
	var high := -99.0
	for h in 12:
		for r: float in [0.0, 0.25, 0.5]:
			var p := Vector2(stand.x, stand.z) + Vector2.from_angle(TAU * h / 12.0) * (r * float(t["len"]))
			high = maxf(high, float(_seabed.top_at(p, 0.05)))
	return {"u": e["u"], "dir": dir, "stand": stand, "high": maxf(high + 1.05 * k + 0.08, stand.y)}


const BLOW_PITCH := -0.6
const BITE_PITCH := -0.95


func center(u: Dictionary) -> Vector3:
	var xf: Transform3D = u["xf"]
	return xf.origin + Vector3(0, 0.026 * xf.basis.get_scale().y, 0)


func _basis(dir: Vector2, pitch: float, roll: float) -> Basis:
	return Basis(Vector3.UP, atan2(-dir.x, -dir.y)) * Basis(Vector3.RIGHT, pitch) * Basis(Vector3.BACK, roll)


func _blow_mouth(c: Vector3, dir: Vector2) -> Vector3:
	return c + Vector3(-dir.x, 0, -dir.y) * 0.3 + Vector3(0, 0.17, 0)


## The least room between the fish's underside and what stands on the floor, in the pose it
## blows in and in the one it bites in (other urchins count with their spines).
func room_for(t: Dictionary, u: Dictionary, dir: Vector2) -> float:
	var k := float(t["len"]) / LEN
	var c := center(u)
	var others: Array = _seabed.urchins_near(Vector2(c.x, c.z), 1.3)
	var least := 9.0
	for pose in 2:
		var b := _basis(dir, BLOW_PITCH if pose == 0 else BITE_PITCH, 0.0)
		var mouth := _blow_mouth(c, dir) if pose == 0 else c + Vector3(-dir.x * 0.05, 0.05, -dir.y * 0.05)
		least = minf(least, body_room(mouth - b * MOUTH * k, b, k, others, u, 0.13))
		if least < 0.0:
			break
	return least


func body_room(pos: Vector3, b: Basis, k: float, others: Array, but: Dictionary, margin := 0.0) -> float:
	var least := 9.0
	# along the body: how far behind the middle, how far down its underside reaches there
	for s: Vector2 in [Vector2(-1.2, 0.4), Vector2(-0.5, 0.78), Vector2(0.1, 0.84), Vector2(0.7, 0.98), Vector2(1.7, 0.5)]:
		var p := pos + b * Vector3(0, -s.y, s.x) * k
		# (top_at(): the corals' true outlines; coral_top()'s map takes them half a meter wider)
		var top: float = _seabed.top_at(Vector2(p.x, p.z), 0.05)
		if margin > 0.0 and p.y - top > 0.0:
			for o: Vector2 in [Vector2(margin, 0), Vector2(-margin, 0), Vector2(0, margin), Vector2(0, -margin)]:
				top = maxf(top, float(_seabed.top_at(Vector2(p.x, p.z) + o, 0.05)))
		least = minf(least, p.y - top)
		var mid := pos + b * Vector3(0, 0, s.x) * k
		for o: Dictionary in others:
			if o["gone"] or is_same(o, but):
				continue
			var oc := center(o)
			if Vector2(oc.x - mid.x, oc.z - mid.z).length() < 0.2:
				least = minf(least, p.y - (oc.y + 0.24 * (o["xf"] as Transform3D).basis.get_scale().y))
	return least


# ------------------------------------------------------------------ the hunt itself
## The fish t is at its stand: it takes over the urchin of t["prey"].
func begin(t: Dictionary) -> void:
	stats["hunts"] += 1
	var prey: Dictionary = t["prey"]
	if not prey.has("loose"):
		prey["loose"] = _take(prey["u"], prey["dir"])
	var l: Dictionary = prey["loose"]
	l["busy"] = true
	prey["stage"] = "bite" if l["down"] else "aim"
	prey["t"] = 0.0
	prey["next"] = _rng.randf_range(1.0, 2.0)
	prey["jets"] = _rng.randi_range(3, 6)
	prey["bites"] = _rng.randi_range(7, 11)
	prey["bitten"] = 0
	prey["lunge"] = false       # going in for a bite
	prey["fast"] = _rng.randf() < HOLDS_FAST
	prey["kick"] = 0.0           # how far a jet has thrown it back


## One step of the hunt; it sets the fish's place, bearing, pitch and roll. False when over.
func contact(t: Dictionary, delta: float) -> bool:
	var prey: Dictionary = t["prey"]
	var l: Dictionary = prey["loose"]
	var dir: Vector2 = prey["dir"]
	var k := float(t["len"]) / LEN
	var c: Vector3 = l["c"]
	prey["t"] += delta
	prey["kick"] = lerpf(float(prey["kick"]), 0.0, 1.0 - exp(-5.0 * delta))
	var pitch := BLOW_PITCH
	var roll := 0.0
	var mouth := _blow_mouth(c, dir)
	var facing := absf(angle_difference(float(t["yaw"]), atan2(-dir.x, -dir.y)))
	var turning := false
	match prey["stage"]:
		"aim":
			# (above everything until it has turned toward the urchin, then down)
			roll = sin(_time * 1.3) * 0.12
			var over := absf((t["pos"] as Vector3).x - (prey["stand"] as Vector3).x) + absf((t["pos"] as Vector3).z - (prey["stand"] as Vector3).z) > 0.12
			if facing > 0.12 or over:
				turning = true
				pitch = 0.0
				roll = 0.0
			elif prey["t"] > float(prey["next"]) + 1.0 and _mouth_of(t).distance_to(mouth) < 0.06:
				prey["stage"] = "blow"
				prey["t"] = 0.0
				prey["next"] = 0.3
			elif prey["t"] > 25.0:
				return false
		"blow":
			roll = sin(_time * 0.9) * 0.16
			mouth += Vector3(-dir.x, 0.2, -dir.y) * float(prey["kick"])
			if prey["t"] > float(prey["next"]):
				prey["t"] = 0.0
				if prey["jets"] <= 0:
					# (it has tipped over, or it has not and the fish has had enough)
					if not l["down"]:
						stats["held fast"] += 1
						prey["stage"] = "rise"
						return true
					prey["stage"] = "bite"
					prey["next"] = 1.2
				else:
					prey["jets"] -= 1
					prey["kick"] = 0.05
					prey["next"] = _rng.randf_range(0.8, 1.6)
					_jet(l, dir)
					# the first jets rock it, the last one turns it over
					l["spin"] += _rng.randf_range(1.6, 2.6)
					if prey["jets"] == 0 and not prey["fast"]:
						l["down"] = true
						stats["tipped"] += 1
						prey["next"] = 1.6
		"bite":
			pitch = BITE_PITCH
			roll = sin(_time * 1.7) * 0.2
			# drawn back a hand's breadth, in with the bite
			var touch := c + Vector3(-dir.x * 0.012, 0.038 * float(l["sc"]), -dir.y * 0.012)
			mouth = touch + Vector3(-dir.x, 1.0, -dir.y).normalized() * (0.0 if prey["lunge"] else 0.06)
			if prey["t"] > float(prey["next"]) and not prey["lunge"]:
				prey["lunge"] = true
			if prey["lunge"] and (_mouth_of(t).distance_to(touch) < 0.016 or prey["t"] > float(prey["next"]) + 0.8):
				prey["lunge"] = false
				prey["t"] = 0.0
				if prey["bitten"] >= int(prey["bites"]):
					_finish(l)
					stats["eaten"] += 1
					prey["stage"] = "rise"
					return true
				prey["bitten"] += 1
				prey["next"] = _rng.randf_range(0.7, 1.7)
				l["broken"] = float(prey["bitten"]) / float(prey["bites"])
				l["wobble"] = _rng.randf_range(-0.12, 0.12)
				_shed(l, dir)
				_crunch(c)
		"rise":
			# (up again before it turns away)
			turning = true
			pitch = 0.0
			if (t["pos"] as Vector3).y > float(prey["high"]) - 0.06 or prey["t"] > 8.0:
				return false
	var b := _basis(dir, pitch, roll)
	var want := mouth - b * MOUTH * k
	if turning:
		var stand: Vector3 = prey["stand"]
		want = Vector3(stand.x, prey["high"], stand.z)
	var step := (want - (t["pos"] as Vector3)) * (1.0 - exp(-(11.0 if prey["stage"] == "bite" else 3.0) * delta))
	t["pos"] = (t["pos"] as Vector3) + step.limit_length((0.55 if prey["stage"] == "bite" else 0.3) * delta)
	t["speed"] = 0.0
	var dyaw := clampf(angle_difference(float(t["yaw"]), atan2(-dir.x, -dir.y)), -1.1 * delta, 1.1 * delta)
	if turning and (t["pos"] as Vector3).y < float(prey["high"]) - 0.08:
		dyaw = 0.0                # (up first)
	t["yaw"] = float(t["yaw"]) + dyaw
	t["pitch"] = lerpf(float(t["pitch"]), pitch, 1.0 - exp(-3.0 * delta))
	t["roll"] = lerpf(float(t["roll"]), roll, 1.0 - exp(-3.0 * delta))
	t["bend"] = lerpf(float(t["bend"]), clampf(-dyaw / maxf(delta, 0.001) * 0.25, -0.4, 0.4), 1.0 - exp(-4.0 * delta))
	t["phase"] = fmod(float(t["phase"]) + delta * 6.0, TAU * 16.0)
	return true


func _mouth_of(t: Dictionary) -> Vector3:
	var b := Basis(Vector3.UP, float(t["yaw"])) * Basis(Vector3.RIGHT, float(t["pitch"])) * Basis(Vector3.BACK, float(t["roll"]))
	return (t["pos"] as Vector3) + b * MOUTH * (float(t["len"]) / LEN)


## The fish leaves its prey (somebody came too near, night fell): it may come back to it.
func leave(t: Dictionary) -> void:
	stats["broken off"] += 1
	release(t)


func release(t: Dictionary) -> void:
	var prey: Dictionary = t["prey"]
	if prey.has("loose"):
		prey["loose"]["busy"] = false
		prey["loose"]["left"] = _time


# ------------------------------------------------------------------ urchins by themselves
## Takes the urchin u out of its MultiMesh and draws it alone.
func _take(u: Dictionary, dir: Vector2) -> Dictionary:
	# (one that was hunted before and has not righted itself yet)
	for o: Dictionary in loose:
		if is_same(o["u"], u):
			return o
	_seabed.hide_urchin(u)
	var xf: Transform3D = u["xf"]
	var root := Node3D.new()
	add_child(root)
	var mi := MeshInstance3D.new()
	mi.mesh = _seabed._urchin_mesh
	mi.material_override = _mat_loose
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.set_instance_shader_parameter("who", float(int(u["i"])))
	root.add_child(mi)
	var mo := MeshInstance3D.new()
	mo.mesh = _mouth_mesh
	mo.material_override = _mat_shell
	mo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.add_child(mo)
	var l := {"u": u, "root": root, "mi": mi, "c": center(u), "axis": Vector3(dir.y, 0, -dir.x), "tilt": 0.0, "spin": 0.0,
		"down": false, "broken": 0.0, "wobble": 0.0, "busy": true, "left": _time, "eaten": -1.0, "sc": xf.basis.get_scale().x}
	loose.append(l)
	_pose_loose(l)
	return l


## How far a tipped urchin lies over (radians): its underside looks up at the fish.
const OVER := 2.35


func _pose_loose(l: Dictionary) -> void:
	var xf: Transform3D = (l["u"] as Dictionary)["xf"]
	var tilt: float = l["tilt"] + l["wobble"]
	# (it turns about its own middle, which lifts a little: it lies on its spines then)
	var c: Vector3 = l["c"]
	var turn := Basis(l["axis"], tilt)
	var lift := 0.03 * float(l["sc"]) * sin(minf(absf(tilt), PI * 0.5))
	(l["root"] as Node3D).global_transform = Transform3D(turn * xf.basis, c + Vector3(0, lift, 0) + turn * (xf.origin - c))


## The meal is over: an open shell and nothing else.
func _finish(l: Dictionary) -> void:
	l["eaten"] = _time
	l["busy"] = false
	(l["mi"] as MeshInstance3D).queue_free()
	var mi := MeshInstance3D.new()
	mi.mesh = _shell_mesh
	mi.material_override = _mat_shell
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	(l["root"] as Node3D).add_child(mi)
	l["mi"] = mi
	var c: Vector3 = l["c"]
	(l["root"] as Node3D).global_transform = Transform3D(Basis(l["axis"], 0.25) * Basis(Vector3.UP, _rng.randf() * TAU) * Basis.from_scale(Vector3.ONE * float(l["sc"])),
		Vector3(c.x, float(_ls.ground(c.x, c.z)) + 0.002, c.z))


func _unseen(p: Vector3) -> bool:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return true
	var d := cam.global_position.distance_to(p)
	return d > 32.0 or (d > 6.0 and not cam.is_position_in_frustum(p))


func update(delta: float) -> void:
	_time += delta
	_look_at_one()
	for i in range(loose.size() - 1, -1, -1):
		var l: Dictionary = loose[i]
		if float(l["eaten"]) >= 0.0:
			if _time - float(l["eaten"]) > REGROW and _unseen(l["c"]):
				_give_back(i)
				stats["regrown"] += 1
			continue
		if l["down"]:
			if l["busy"] or float(l["broken"]) > 0.0 or _time - float(l["left"]) < 45.0:
				# over it goes, slowly as things fall in water, and stays there
				l["tilt"] = lerpf(float(l["tilt"]), OVER, 1.0 - exp(-3.2 * delta))
				l["wobble"] = lerpf(float(l["wobble"]), 0.0, 1.0 - exp(-4.0 * delta))
				# (bitten into and left: it will not get up again)
				if not l["busy"] and float(l["broken"]) > 0.0 and _time - float(l["left"]) > 120.0:
					_finish(l)
			else:
				# it rights itself on its tube feet: half a minute
				l["tilt"] = move_toward(float(l["tilt"]), 0.0, delta * OVER / 30.0)
				if float(l["tilt"]) < 0.001:
					l["down"] = false
					l["spin"] = 0.0
					stats["righted"] += 1
		else:
			# rocked by a jet: thrown back, and it settles again
			l["spin"] = float(l["spin"]) - float(l["tilt"]) * 30.0 * delta
			l["spin"] = float(l["spin"]) * exp(-3.5 * delta)
			l["tilt"] = maxf(float(l["tilt"]) + float(l["spin"]) * delta, 0.0)
			if not l["busy"] and float(l["tilt"]) < 0.002 and _time - float(l["left"]) > 3.0:
				_give_back(i)
				continue
		(l["mi"] as MeshInstance3D).set_instance_shader_parameter("broken", l["broken"])
		_pose_loose(l)
	_update_grains(delta)
	if not _puffs.is_empty() or _puff_mm.visible_instance_count > 0:
		_update_puffs(delta)


func _give_back(i: int) -> void:
	var l: Dictionary = loose[i]
	_seabed.show_urchin(l["u"])
	(l["root"] as Node3D).queue_free()
	loose.remove_at(i)


# ------------------------------------------------------------------ sand and broken spines
## A jet of water at the urchin's foot: sand flies up behind and beside it.
func _jet(l: Dictionary, dir: Vector2) -> void:
	var c: Vector3 = l["c"]
	for n in 8:
		var a := dir.rotated(_rng.randf_range(-1.0, 1.0))
		_puff(Vector3(c.x, float(_ls.ground(c.x, c.z)) + 0.03, c.z) + Vector3(a.x, 0, a.y) * 0.04, Vector3(a.x, 0, a.y) * _rng.randf_range(0.15, 0.5) + Vector3(0, _rng.randf_range(0.03, 0.14), 0))
	for n in 40:
		var side := _rng.randf_range(-1.0, 1.0)
		var d := dir.rotated(side * 1.1)
		var p := Vector3(c.x + d.x * _rng.randf_range(-0.05, 0.09), 0.0, c.z + d.y * _rng.randf_range(-0.05, 0.09))
		p.y = float(_ls.ground(p.x, p.z)) + 0.004
		var g := _rng.randf_range(0.5, 0.8)
		_grain(p, Vector3(d.x, 0, d.y) * _rng.randf_range(0.15, 0.75) + Vector3(0, _rng.randf_range(0.08, 0.42), 0),
			Vector3.ONE * _rng.randf_range(0.002, 0.0042), Color(g, g * 0.9, g * 0.74), 0.045)


## A bite: pieces of spines, and crumbs.
func _shed(l: Dictionary, dir: Vector2) -> void:
	var c: Vector3 = (l["c"] as Vector3) + Vector3(0, 0.05, 0)
	for n in 9:
		var d := Vector3(_rng.randf_range(-1, 1), _rng.randf_range(0.1, 1.0), _rng.randf_range(-1, 1)) - Vector3(dir.x, 0, dir.y) * 0.3
		if n < 6:
			_grain(c + d * 0.03, d * _rng.randf_range(0.1, 0.28), Vector3(0.0028, 0.0028, _rng.randf_range(0.03, 0.11)), Color(0.03, 0.03, 0.04), 0.06)
		else:
			_grain(c + d * 0.03, d * _rng.randf_range(0.08, 0.2), Vector3.ONE * _rng.randf_range(0.003, 0.007), Color(0.5, 0.32, 0.2), 0.03)


func _grain(p: Vector3, v: Vector3, size: Vector3, color: Color, sink: float) -> void:
	var g := {"p": p, "v": v, "size": size, "color": color, "sink": sink, "t": 0.0, "life": _rng.randf_range(9.0, 16.0) * (4.0 if size.z > 0.02 else 1.0),
		"b": Basis(Vector3(_rng.randf_range(-1, 1), _rng.randf_range(-1, 1), _rng.randf_range(-1, 1)).normalized(), _rng.randf() * TAU), "down": false}
	if _grains.size() < GRAINS:
		_grains.append(g)
	else:
		_grains[_grain_next] = g
		_grain_next = (_grain_next + 1) % GRAINS


func _puff(p: Vector3, v: Vector3) -> void:
	if _puffs.size() >= PUFFS:
		_puffs.pop_front()
	_puffs.append([p, v, 0.0, _rng.randf_range(2.6, 4.5), _rng.randf()])


## The silt hangs in the water for a few seconds, spreading and thinning.
func _update_puffs(delta: float) -> void:
	for i in range(_puffs.size() - 1, -1, -1):
		var q: Array = _puffs[i]
		q[2] += delta
		if q[2] > q[3]:
			_puffs.remove_at(i)
			continue
		q[1] = (q[1] as Vector3) * exp(-2.2 * delta)
		q[0] = (q[0] as Vector3) + (q[1] as Vector3) * delta
	_puff_mm.visible_instance_count = _puffs.size()
	for i in _puffs.size():
		var q: Array = _puffs[i]
		var a: float = float(q[2]) / float(q[3])
		_puff_mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * (0.10 + 0.34 * sqrt(a))), q[0]))
		_puff_mm.set_instance_custom_data(i, Color(minf(a * 14.0, 1.0) * (1.0 - a) * (1.0 - a), q[4], 0, 0))


const SILT_SHADER := """shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;
// A puff of silt: a soft ragged disc that faces the viewer. INSTANCE_CUSTOM.x how thick, .y which.
global uniform float sea_sun;
varying vec2 v_c;
void vertex() {
	v_c = INSTANCE_CUSTOM.xy;
	float s = length(MODEL_MATRIX[0].xyz);
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0] * s, INV_VIEW_MATRIX[1] * s, INV_VIEW_MATRIX[2] * s, MODEL_MATRIX[3]);
}
void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float a = atan(p.y, p.x);
	float r = length(p) * (1.0 + 0.13 * sin(a * 3.0 + v_c.y * 40.0) + 0.08 * sin(a * 5.0 - v_c.y * 90.0));
	float soft = smoothstep(1.0, 0.0, r);
	ALBEDO = vec3(0.72, 0.68, 0.57) * mix(0.2, 1.0, sea_sun);
	ALPHA = soft * soft * v_c.x * 0.85;
}"""


func _update_grains(delta: float) -> void:
	if _grains.is_empty():
		return
	for i in range(_grains.size() - 1, -1, -1):
		var g: Dictionary = _grains[i]
		g["t"] += delta
		if g["t"] > g["life"]:
			_grains.remove_at(i)
			continue
		if g["down"]:
			continue
		var v: Vector3 = g["v"]
		v = v * exp(-2.6 * delta)
		g["v"] = v
		var p: Vector3 = (g["p"] as Vector3) + (v + Vector3(0, -float(g["sink"]), 0)) * delta
		var y: float = float(_ls.ground(p.x, p.z)) + 0.002
		if p.y <= y and v.y < 0.03:
			p.y = y
			g["down"] = true
			if (g["size"] as Vector3).z > 0.02:
				g["b"] = Basis(Vector3.UP, _rng.randf() * TAU)       # (a spine comes to lie flat)
		g["p"] = p
	_grain_next = _grain_next % maxi(_grains.size(), 1)
	_grain_mm.visible_instance_count = _grains.size()
	for i in _grains.size():
		var g: Dictionary = _grains[i]
		var s: Vector3 = g["size"] * clampf(float(g["life"]) - float(g["t"]), 0.01, 1.0)
		_grain_mm.set_instance_transform(i, Transform3D((g["b"] as Basis) * Basis.from_scale(s), g["p"]))
		_grain_mm.set_instance_color(i, g["color"])


func _crunch(at: Vector3) -> void:
	if _crunches.is_empty() or _player == null or not _player.get("underwater") or at.distance_to(_player.global_position) > 11.0:
		return
	for cp in _players:
		if not cp.playing:
			cp.stream = _crunches[_rng.randi() % _crunches.size()]
			cp.global_position = at
			cp.pitch_scale = _rng.randf_range(0.95, 1.25)
			cp.play()
			return


# ------------------------------------------------------------------ meshes
## What is left: the lower half of the shell as an open bowl with a ragged rim, dark outside,
## pale violet inside, a few stumps of spines on it.
func _shell() -> ArrayMesh:
	var g := RandomNumberGenerator.new()
	g.seed = 12
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := 16
	var rim: Array = []
	for j in n:
		rim.append(PI * 0.5 - g.randf_range(-0.25, 0.4))
	for inner in 2:
		var r := Vector3(0.04, 0.027, 0.04) * (1.0 if inner == 0 else 0.9)
		var col := Color(0.05, 0.04, 0.06) if inner == 0 else Color(0.52, 0.44, 0.52)
		for i in 4:
			for j in n:
				var q: Array = []
				for o: Vector2i in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(1, 1), Vector2i(0, 1)]:
					var th := PI - (PI - float(rim[(j + o.y) % n])) * (i + o.x) / 4.0
					var ph := TAU * (j + o.y) / n
					var d := Vector3(sin(th) * cos(ph), cos(th), sin(th) * sin(ph))
					q.append([Vector3(0, 0.026, 0) + d * r, d if inner == 0 else -d, col * (1.0 if inner == 0 else 0.75 + 0.25 * (i + o.x) / 4.0)])
				_seabed._emit(st, q[0], q[1], q[2])
				_seabed._emit(st, q[0], q[2], q[3])
	for s in 12:
		var ph := TAU * s / 12.0 + g.randf_range(-0.2, 0.2)
		var d := Vector3(cos(ph), g.randf_range(-0.1, 0.35), sin(ph)).normalized()
		var a := Vector3(0, 0.02, 0) + d * 0.035
		var e := a + d * g.randf_range(0.012, 0.05)
		var u := d.cross(Vector3.UP).normalized() * 0.0024
		var w := d.cross(u).normalized() * 0.0024
		for k: Array in [[u, w], [w, -u], [-u, -w], [-w, u]]:
			var nn: Vector3 = ((k[0] as Vector3) + (k[1] as Vector3)).normalized()
			_seabed._emit(st, [a + k[0], nn, Color(0.03, 0.03, 0.04)], [a + k[1], nn, Color(0.03, 0.03, 0.04)], [e, nn, Color(0.03, 0.03, 0.04)])
	return st.commit()


## The urchin's own mouth, in the middle of its underside: a pale skin with five white teeth
## (nobody sees it until the urchin lies on its back).
func _mouth() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var y := -0.0018
	var dn := Vector3.DOWN
	for s in 14:
		var a := Vector3(cos(TAU * s / 14.0), 0, sin(TAU * s / 14.0))
		var b := Vector3(cos(TAU * (s + 1) / 14.0), 0, sin(TAU * (s + 1) / 14.0))
		var skin := Color(0.2, 0.13, 0.14)
		_seabed._emit(st, [Vector3(0, y - 0.002, 0), dn, skin], [a * 0.017 + Vector3(0, y + 0.0015, 0), dn, skin], [b * 0.017 + Vector3(0, y + 0.0015, 0), dn, skin])
	for s in 5:
		var a := Vector3(cos(TAU * s / 5.0), 0, sin(TAU * s / 5.0))
		var side := a.cross(Vector3.UP) * 0.0022
		var white := Color(0.85, 0.83, 0.76)
		_seabed._emit(st, [a * 0.0065 + side + Vector3(0, y - 0.002, 0), dn, white], [a * 0.0065 - side + Vector3(0, y - 0.002, 0), dn, white], [Vector3(0, y - 0.005, 0) + a * 0.0008, dn, white])
	return st.commit()


# ------------------------------------------------------------------ for the tests
func measure(t: Dictionary) -> void:
	var b := Basis(Vector3.UP, float(t["yaw"])) * Basis(Vector3.RIGHT, float(t["pitch"])) * Basis(Vector3.BACK, float(t["roll"]))
	var r := body_room(t["pos"], b, float(t["len"]) / LEN, [], {})
	var stage: String = (t["prey"] as Dictionary).get("stage", "?")
	least_at[stage] = snappedf(minf(float(least_at.get(stage, 9.0)), r), 0.001)


## A node at the urchin that fish number i of `fish` is at or on its way to (for `chase`).
func marker(fish: Array, i: int) -> Node3D:
	var m := get_node_or_null("Marker") as Node3D
	if m == null:
		m = Node3D.new()
		m.name = "Marker"
		add_child(m)
	var prey: Dictionary = fish[i]["prey"]
	if prey.has("u"):
		# (turned so that the fish comes from +z, and to the side with the clearer view)
		var dir: Vector2 = prey["dir"]
		var c := center(prey["u"])
		var side := Vector2(-dir.y, dir.x)
		var a := c + Vector3(side.x, 0, side.y) * 0.7
		var o := c - Vector3(side.x, 0, side.y) * 0.7
		var clear := maxf(_ls.ground(a.x, a.z), _seabed.coral_top(a.x, a.z)) <= maxf(_ls.ground(o.x, o.z), _seabed.coral_top(o.x, o.z))
		var x := Vector3(side.x, 0, side.y) * (1.0 if clear else -1.0)
		m.global_transform = Transform3D(Basis(x, Vector3.UP, x.cross(Vector3.UP)), c)
	else:
		m.global_position = fish[i]["pos"]
	return m


func report() -> Dictionary:
	var out := stats.duplicate()
	out["by themselves now"] = loose.size()
	out["grains"] = _grains.size()
	out["urchins set for them"] = planted
	out["each can reach"] = _fish.map(func(t: Dictionary) -> int: return (t["prey_list"] as Array).size())
	out["least room under a hunting fish (m)"] = least_at
	return out
