extends Node
## Test (add_tool in tools/shot.gd): what do the schools of small fish make of a swimmer? One is sent through
## the middle of each school at three paces, and then hangs still for a minute and a half; before
## (`by_pace` off: as until 2026-12-26) and now.
func run(main: Node) -> String:
	var fi: Node = main.get_node("Fish")
	var pl: Node3D = main.get_node("Player")
	var home := pl.global_position
	var out := PackedStringArray()
	fi.set_process(false)
	var sea := float(main.get_node("Landscape").sea)
	for now: bool in [false, true]:
		fi.by_pace = now
		for v: float in [1.9, 1.1, 0.35]:
			var nearest := 0.0
			var parted := 0
			var back := 0.0
			var n := 0
			var fastest := 0.0
			for s: Dictionary in fi._schools:
				# (each from a quiet start)
				pl.global_position = (s["center"] as Vector3) + Vector3(12, sea, 0)
				for i in 200:
					fi._process(0.033)
				var c: Vector3 = s["center"]
				s["target"] = c
				var least := 1e9
				var both := {}
				var T := 14.0 / v
				var t := -7.0 / v
				while t < 7.0 / v:
					var at := c + Vector3(v * t, 0, 0)
					at.y = maxf(c.y, float(fi._ground(at.x, at.z)) + 0.4)
					pl.global_position = at + Vector3(0, sea - 0.75, 0)
					fi._process(0.033)
					t += 0.033
					for f: Dictionary in s["fish"]:
						var o: Vector3 = (f["pos"] as Vector3) - at
						least = minf(least, o.length())
						fastest = maxf(fastest, (f["vel"] as Vector3).length())
						if absf(o.x) < 0.5 and absf(o.z) < 5.0:
							both[signf(o.z)] = true
				nearest += least
				parted += 1 if both.size() == 2 else 0
				# how far from the swimmer's track the school is ten seconds later
				for i in 300:
					pl.global_position += Vector3(v * 0.033, 0, 0)
					fi._process(0.033)
				back += Vector2((s["center"] as Vector3).x - c.x, (s["center"] as Vector3).z - c.z).length()
				n += 1
			out.append("%s, %.2f m/s: nearest fish %.2f m, parted on both sides %d of %d, 10 s later %.1f m from where they were, fastest fish %.2f m/s" % ["now   " if now else "before", v, nearest / n, parted, n, back / n, fastest])
		for s: Dictionary in fi._schools:
			if not (s["prm"] as Dictionary).get("curious", false):
				continue
			pl.global_position = (s["center"] as Vector3) + Vector3(5.0, sea - 0.9, 0)
			s["bored"] = 0.0
			var line := PackedStringArray()
			for i in 2700:
				fi._process(0.033)
				if i % 300 == 299:
					var d := 0.0
					var m := 1e9
					for f: Dictionary in s["fish"]:
						var e := (f["pos"] as Vector3).distance_to(fi._body)
						d += e / s["fish"].size()
						m = minf(m, e)
					line.append("%.1f (%.1f)%s" % [d, m, " calm %.0f look %.0f bored %.0f to %s c %s body %s" % [fi.calm, float(s.get("look", 0)), float(s.get("bored", 0)), s["target"], s["center"], fi._body] if i < 1300 and OS.has_environment("FISH_DEBUG") else ""])
			out.append("%s, keeping still, sergeants every 10 s, mean (nearest): %s" % ["now   " if now else "before", ", ".join(line)])
			break
	pl.global_position = home
	fi.set_process(true)
	return "\n".join(out)


## (time lapse for whoever waits for an animal to do something)
func speed(k: float) -> void:
	Engine.time_scale = k
