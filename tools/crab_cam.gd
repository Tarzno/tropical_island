extends Node
## Test helper for the rock crabs (add_tool in tools/shot.gd): finds one near a place, by its state.
func pick(main: Node, at: Vector3, k := 0, wet := false) -> Node3D:
	var rc: Node = main.get_node("IslandLife/RockCrabs")
	var l: Array = rc.rock_crabs.filter(func(d: Dictionary) -> bool: return ((d["pos"] as Vector3).y < rc._water(d) - 0.05) == wet)
	l.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return (a["pos"] as Vector3).distance_to(at) < (b["pos"] as Vector3).distance_to(at))
	return l[mini(k, l.size() - 1)]["node"]
## Puts the walker near a crab without frightening it (or right at it: near = 1.5).
func stand(main: Node, at: Vector3, k: int, near: float) -> String:
	var n := pick(main, at, k)
	var p: Node3D = main.get_node("Player")
	p.global_position = n.global_position + Vector3(near * 0.6, 0.6, near * 0.8)
	return "%s at %s" % [n.name, n.global_position]
## The k-th young crab of the tide pools.
func young(main: Node, k: int) -> Node3D:
	return main.get_node("IslandLife/RockCrabs").rock_crabs.filter(func(d: Dictionary) -> bool: return float(d["size"]) < 0.6)[k]["node"]
## Walks someone past the crabs at `speed` for `secs`, from a to b and back, and says how near they let them come.
func walk_by(main: Node, a: Vector3, b: Vector3, speed: float, secs: float) -> String:
	var rc: Node = main.get_node("IslandLife/RockCrabs")
	var keep: Node3D = rc._player
	var w := Node3D.new()
	main.add_child(w)
	rc._player = w
	var ran := {}
	var near := 99.0
	var into := 0
	var hop := 0.0
	var t := 0.0
	while t < secs:
		var f := pingpong(t * speed / a.distance_to(b), 1.0)
		w.global_position = a.lerp(b, f) - Vector3(0, 0.9, 0)
		var was: Array = rc.rock_crabs.map(func(d: Dictionary) -> Array: return [d["state"], d["pos"]])
		rc._update(1.0 / 60.0)
		for k in was.size():
			var d: Dictionary = rc.rock_crabs[k]
			var r: float = (d["pos"] as Vector3).distance_to(rc._pp)
			near = minf(near, r)
			if r < 40.0:
				hop = maxf(hop, (d["pos"] as Vector3).distance_to(was[k][1]))
			if was[k][0] != d["state"] and String(d["state"]) in ["dash", "bolt"]:
				ran[k] = snappedf(r, 0.1)
			if was[k][0] == "dash" and d["state"] == "under":
				into += 1
		t += 1.0 / 60.0
	rc._player = keep
	w.queue_free()
	var l: Array = ran.values()
	l.sort()
	return "%d ran, at %s m; %d reached the water; nearest %.2f m; longest step in a frame %.3f m" % [ran.size(), l, into, near, hop]
## Milliseconds a frame for all of them, with a walker at `at`.
func cost(main: Node, at: Vector3) -> String:
	var rc: Node = main.get_node("IslandLife/RockCrabs")
	main.get_node("Player").global_position = at
	var worst := 0
	var sum := 0
	for i in 600:
		var t := Time.get_ticks_usec()
		rc._update(1.0 / 60.0)
		t = Time.get_ticks_usec() - t
		sum += t
		worst = maxi(worst, t)
	return "mean %.3f ms, worst %.3f ms" % [sum / 600000.0, worst / 1000.0]
func shadows(main: Node, on: int) -> void:
	for d: Dictionary in main.get_node("IslandLife/RockCrabs").rock_crabs:
		(d["shell"] as MeshInstance3D).cast_shadow = on as GeometryInstance3D.ShadowCastingSetting
