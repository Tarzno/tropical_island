extends RefCounted
## Where the sun, the moon and the planets stand among the stars, by the date. Everything here
## takes `d`, the days since 1 January 2000, 12:00 UTC, and gives ecliptic longitude and
## latitude or right ascension and declination in radians, for the equinox of the date.
## The formulas are the short ones of the Astronomical Almanac (sun: a hundredth of a degree;
## moon: a third of a degree) and, for the planets, the approximate orbits published by the Jet
## Propulsion Laboratory (a few hundredths of a degree between 1800 and 2050).
## tools/almanac_test.gd holds them against eclipses, a transit and a conjunction.

const OBLIQUITY := 23.4365          # degrees (2027)


static func sun_longitude(d: float) -> float:
	var g := deg_to_rad(fposmod(357.528 + 0.9856003 * d, 360.0))
	return deg_to_rad(fposmod(280.46 + 0.9856474 * d + 1.915 * sin(g) + 0.02 * sin(2.0 * g), 360.0))


## The longitude the sun would have if it went at one pace: what clocks go by.
static func mean_sun(d: float) -> float:
	return deg_to_rad(fposmod(280.46 + 0.9856474 * d, 360.0))


static func _s(a: float, b: float, t: float) -> float:
	return sin(deg_to_rad(fposmod(a + b * t, 360.0)))


static func _c(a: float, b: float, t: float) -> float:
	return cos(deg_to_rad(fposmod(a + b * t, 360.0)))


## The moon: Vector3(longitude, latitude, parallax), radians. Its road is tilted five degrees
## against the sun's, and it is now nearer, now further: the parallax (the earth's radius as
## seen from it, 0.90 to 1.02 degrees) says how near.
static func moon(d: float) -> Vector3:
	var t := d / 36525.0
	var lon := 218.32 + fposmod(481267.881 * t, 360.0) + 6.29 * _s(135.0, 477198.87, t) - 1.27 * _s(259.3, -413335.36, t) + 0.66 * _s(235.7, 890534.22, t) \
		+ 0.21 * _s(269.9, 954397.74, t) - 0.19 * _s(357.5, 35999.05, t) - 0.11 * _s(186.5, 966404.03, t)
	var lat := 5.13 * _s(93.3, 483202.02, t) + 0.28 * _s(228.2, 960400.89, t) - 0.28 * _s(318.3, 6003.15, t) - 0.17 * _s(217.6, -407332.21, t)
	var par := 0.9508 + 0.0518 * _c(135.0, 477198.87, t) + 0.0095 * _c(259.3, -413335.36, t) + 0.0078 * _c(235.7, 890534.22, t) + 0.0028 * _c(269.9, 954397.74, t)
	return Vector3(deg_to_rad(fposmod(lon, 360.0)), deg_to_rad(lat), deg_to_rad(par))


## Ecliptic to Vector2(right ascension, declination).
static func equatorial(lon: float, lat: float) -> Vector2:
	var e := deg_to_rad(OBLIQUITY)
	var x := cos(lat) * cos(lon)
	var y := cos(lat) * sin(lon) * cos(e) - sin(lat) * sin(e)
	var z := cos(lat) * sin(lon) * sin(e) + sin(lat) * cos(e)
	return Vector2(atan2(y, x), asin(clampf(z, -1.0, 1.0)))


# semi-major axis (au), eccentricity, inclination, mean longitude, longitude of the perihelion,
# of the node (degrees), and the change of each in a century
const ORBITS := {
	"Mercury": [0.38709927, 0.20563593, 7.00497902, 252.25032350, 77.45779628, 48.33076593, 0.00000037, 0.00001906, -0.00594749, 149472.67411175, 0.16047689, -0.12534081],
	"Venus": [0.72333566, 0.00677672, 3.39467605, 181.97909950, 131.60246718, 76.67984255, 0.00000390, -0.00004107, -0.00078890, 58517.81538729, 0.00268329, -0.27769418],
	"Earth": [1.00000261, 0.01671123, -0.00001531, 100.46457166, 102.93768193, 0.0, 0.00000562, -0.00004392, -0.01294668, 35999.37244981, 0.32327364, 0.0],
	"Mars": [1.52371034, 0.09339410, 1.84969142, -4.55343205, -23.94362959, 49.55953891, 0.00001847, 0.00007882, -0.00813131, 19140.30268499, 0.44441088, -0.29257343],
	"Jupiter": [5.20288700, 0.04838624, 1.30439695, 34.39644051, 14.72847983, 100.47390909, -0.00011607, -0.00013253, -0.00183714, 3034.74612775, 0.21252668, 0.20469106],
	"Saturn": [9.53667594, 0.05386179, 2.48599187, 49.95424423, 92.59887831, 113.66242448, -0.00125060, -0.00050991, 0.00193609, 1222.49362201, -0.41897216, -0.28867794],
}
const PLANETS := ["Mercury", "Venus", "Mars", "Jupiter", "Saturn"]


## A planet's place around the sun, in au (ecliptic of 2000).
static func _orbit(name_: String, t: float) -> PackedFloat64Array:
	var o: Array = ORBITS[name_]
	var a: float = o[0] + o[6] * t
	var e: float = o[1] + o[7] * t
	var i := deg_to_rad(o[2] + o[8] * t)
	var peri: float = o[4] + o[10] * t
	var node: float = o[5] + o[11] * t
	var m := deg_to_rad(wrapf(o[3] + o[9] * t - peri, -180.0, 180.0))
	var w := deg_to_rad(peri - node)
	var n := deg_to_rad(node)
	var ea := m + e * sin(m)
	for k in 6:
		ea -= (ea - e * sin(ea) - m) / (1.0 - e * cos(ea))
	var x := a * (cos(ea) - e)
	var y := a * sqrt(1.0 - e * e) * sin(ea)
	return PackedFloat64Array([
		(cos(w) * cos(n) - sin(w) * sin(n) * cos(i)) * x + (-sin(w) * cos(n) - cos(w) * sin(n) * cos(i)) * y,
		(cos(w) * sin(n) + sin(w) * cos(n) * cos(i)) * x + (-sin(w) * sin(n) + cos(w) * cos(n) * cos(i)) * y,
		sin(w) * sin(i) * x + cos(w) * sin(i) * y])


## A planet as seen from the earth: {"lon", "lat" (radians), "mag" (its brightness)}.
static func planet(name_: String, d: float) -> Dictionary:
	var t := d / 36525.0
	var e := _orbit("Earth", t)
	var p := _orbit(name_, t)
	var x := p[0] - e[0]
	var y := p[1] - e[1]
	var z := p[2] - e[2]
	var dist := sqrt(x * x + y * y + z * z)
	var r := sqrt(p[0] * p[0] + p[1] * p[1] + p[2] * p[2])
	var re := sqrt(e[0] * e[0] + e[1] * e[1] + e[2] * e[2])
	# the phase: how much of its lit side is turned away from us (degrees)
	var ph := rad_to_deg(acos(clampf((r * r + dist * dist - re * re) / (2.0 * r * dist), -1.0, 1.0)))
	var mag := 5.0 * log(r * dist) / log(10.0)
	match name_:
		"Mercury": mag += -0.42 + 0.038 * ph - 0.000273 * ph * ph + 0.000002 * ph * ph * ph
		"Venus": mag += -4.40 + 0.0009 * ph + 0.000239 * ph * ph - 0.00000065 * ph * ph * ph
		"Mars": mag += -1.52 + 0.016 * ph
		"Jupiter": mag += -9.40 + 0.005 * ph
		"Saturn": mag += -8.55            # (with its rings half open)
	# (the equinox moves on by 1.397 degrees in a century)
	return {"lon": atan2(y, x) + deg_to_rad(1.397 * t), "lat": asin(z / dist), "mag": mag}
