extends Node
## Test (add_tool in tools/shot.gd): does a school of small fish scatter before a dashing snapper?
## One is sent through the middle of the nearest school; without and with the state "dash".
func run(main: Node) -> String:
	var fi: Node = main.get_node("Fish")
	var sn: Node = main.get_node("IslandLife/ReefLife/Snappers")
	var out := PackedStringArray()
	for state: String in ["cruise", "dash"]:
		for k in mini(3, fi._schools.size()):
			var s: Dictionary = fi._schools[k]
			var f: Dictionary = sn.fish[0]
			var keep: Array = [f["pos"], f["state"]]
			var c := Vector3.ZERO
			for q: Dictionary in s["fish"]:
				c += (q["pos"] as Vector3) / s["fish"].size()
			var before := _spread(s, c)
			f["state"] = state
			var fastest := 0.0
			for i in 60:
				f["pos"] = c + Vector3(0, float(main.get_node("Landscape").sea), 0) + Vector3(2.0 - i * 0.05, 0, 0)
				var was: Array = s["fish"].map(func(q: Dictionary) -> Vector3: return q["pos"])
				if state == "dash":
					fi.strike(f["pos"] + Vector3(-0.4, 0, 0), 1.1)
				fi._process(1.0 / 60.0)
				for j in was.size():
					fastest = maxf(fastest, (s["fish"][j]["pos"] as Vector3).distance_to(was[j]) * 60.0)
			out.append("%s, school %d of %d fish: fastest %.2f m/s, mean distance from the middle %.2f -> %.2f m" % [state, k, was_n(s), fastest, before, _spread(s, c)])
			f["pos"] = keep[0]
			f["state"] = keep[1]
	return "\n".join(out)
func was_n(s: Dictionary) -> int:
	return (s["fish"] as Array).size()
func _spread(s: Dictionary, c: Vector3) -> float:
	var t := 0.0
	for q: Dictionary in s["fish"]:
		t += (q["pos"] as Vector3).distance_to(c)
	return t / (s["fish"] as Array).size()
