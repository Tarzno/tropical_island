extends SceneTree
## Holds scripts/almanac.gd against events whose dates are known:
##   godot --headless --path . --script tools/almanac_test.gd
const A := preload("res://scripts/almanac.gd")

func _d(date: String) -> float:
	return (Time.get_unix_time_from_datetime_string(date) - 946728000.0) / 86400.0

func _apart(a: Vector2, b: Vector2) -> float:
	return rad_to_deg(acos(clampf(sin(a.y) * sin(b.y) + cos(a.y) * cos(b.y) * cos(a.x - b.x), -1.0, 1.0)))

func _say(what: String, got: float, most: float) -> void:
	print("%s  %s: %.3f degrees (at most %.2f)" % ["ok   " if got <= most else "WRONG", what, got, most])

func _initialize() -> void:
	for e: Array in [["2017-08-21T18:26:00", 0.44], ["2024-04-08T18:17:00", 0.35], ["2026-08-12T17:46:00", 0.90], ["2027-08-02T10:07:00", 0.15]]:
		var d := _d(e[0])
		var m := A.moon(d)
		_say("solar eclipse of %s: moon to sun (the shadow's miss is %.2f)" % [e[0], e[1]], _apart(Vector2(m.x, m.y), Vector2(A.sun_longitude(d), 0)), float(e[1]) * 1.02 + 0.35)
	for e: String in ["2018-07-27T20:22:00", "2025-09-07T18:12:00", "2026-03-03T11:34:00"]:
		var d := _d(e)
		var m := A.moon(d)
		_say("lunar eclipse of %s: moon to the point opposite the sun" % e, _apart(Vector2(m.x, m.y), Vector2(A.sun_longitude(d) + PI, 0)), 0.75)
	var d := _d("2012-06-06T01:30:00")
	var v := A.planet("Venus", d)
	_say("transit of Venus, 6 June 2012: Venus to sun", _apart(Vector2(v["lon"], v["lat"]), Vector2(A.sun_longitude(d), 0)), 0.27)
	d = _d("2019-11-11T15:20:00")
	v = A.planet("Mercury", d)
	_say("transit of Mercury, 11 November 2019: Mercury to sun", _apart(Vector2(v["lon"], v["lat"]), Vector2(A.sun_longitude(d), 0)), 0.27)
	d = _d("2020-12-21T18:20:00")
	var j := A.planet("Jupiter", d)
	var s := A.planet("Saturn", d)
	_say("Jupiter to Saturn, 21 December 2020 (0.10)", _apart(Vector2(j["lon"], j["lat"]), Vector2(s["lon"], s["lat"])), 0.25)
	d = _d("2020-10-13T23:20:00")
	v = A.planet("Mars", d)
	_say("Mars opposite the sun, 13 October 2020 (its latitude left out)", absf(rad_to_deg(angle_difference(v["lon"], A.sun_longitude(d) + PI))), 0.3)
	for e: Array in [["2026-06-21T08:24:00", 90.0], ["2026-12-21T20:50:00", 270.0]]:
		_say("solstice of " + str(e[0]), absf(rad_to_deg(angle_difference(A.sun_longitude(_d(e[0])), deg_to_rad(e[1])))), 0.03)
	for e: Array in [["2026-11-03T08:00:00", 16.4], ["2026-02-11T08:00:00", -14.2]]:
		d = _d(e[0])
		var eot := rad_to_deg(angle_difference(A.equatorial(A.sun_longitude(d), 0.0).x, A.mean_sun(d))) * 4.0
		print("%s  sundial against clock, %s: %.1f minutes (%.1f)" % ["ok   " if absf(eot - float(e[1])) < 0.4 else "WRONG", e[0], eot, e[1]])
	for n: String in A.PLANETS:
		var p := A.planet(n, _d("2026-12-26T16:00:00"))
		var q := A.equatorial(p["lon"], p["lat"])
		print("       %s tonight: ra %.2f h, dec %.1f, mag %.1f" % [n, fposmod(rad_to_deg(q.x), 360.0) / 15.0, rad_to_deg(q.y), p["mag"]])
	quit()
