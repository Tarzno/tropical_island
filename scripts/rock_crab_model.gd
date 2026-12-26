extends RefCounted
## The rock crab of the granite shores (Grapsus tenuicrustatus), built in code for
## shaders/rock_crab.gdshader. In meters, for a shell 7 cm wide (some 19 cm across the legs);
## scripts/rock_crabs.gd scales it from the young of the tide pools to the old ones.
## A flat, almost round disc with a broad straight front, the eyes short and far apart at its
## corners, small claws, and four pairs of long legs whose upper parts are flat blades.
## It runs sideways (along x); its front is +z, the rock is y = 0.
##
## The vertices of a leg are stored relative to their bone, as in small_models.gd: UV = (along
## the bone, offset in the leg's plane), UV2.x = offset across it, NORMAL in the same three
## directions; COLOR.r = 0.25 upper / 0.5 lower part, COLOR.g = which leg / 3, COLOR.b = side.
## Claws: COLOR.r = 0.75, UV2.y = how much of the reach a vertex takes part in.
## COLOR.a paints: 1 shell, 0.75 pale tips, 0.5 underside, 0.3 claws, 0 eyes.

const SM := preload("res://scripts/small_models.gd")

# (the shader has the same numbers: keep the two in step)
const HIP_X := [0.0265, 0.029, 0.0275, 0.0215]
const HIP_Y := 0.0165
const LEG_Z := [0.0165, 0.006, -0.0065, -0.0175]
const LEG_FAN := [0.72, 0.24, -0.24, -0.72]
const LEG_REACH := [0.055, 0.066, 0.068, 0.058]
const L1 := 0.036
const L2 := 0.044


static func _leg_rest(id: int, side: float) -> Dictionary:
	var h := Vector3(side * float(HIP_X[id]), HIP_Y, LEG_Z[id])
	var fan: float = LEG_FAN[id]
	var t := h + Vector3(side * cos(fan), 0, sin(fan)) * float(LEG_REACH[id])
	t.y = 0.0
	var d := t - h
	var dist := clampf(d.length(), 0.015, L1 + L2 - 0.001)
	var dir := d.normalized()
	var u := (Vector3.UP - dir * dir.y).normalized()
	var a := (L1 * L1 - L2 * L2 + dist * dist) / (2.0 * dist)
	var k := h + dir * a + u * sqrt(maxf(L1 * L1 - a * a, 0.0))
	var w := dir.cross(u).normalized()
	var e0 := (k - h).normalized()
	var e1 := (h + dir * dist - k).normalized()
	return {"h": h, "k": k, "w": w, "e0": e0, "v0": w.cross(e0), "e1": e1, "v1": w.cross(e1)}


## The shell's outline at angle a (0 = +x, PI/2 = the front): arched sides, a broad cut-off
## front, a narrower back.
static func _outline(a: float) -> Vector2:
	var x := 0.035 * signf(cos(a)) * pow(absf(cos(a)), 0.72)
	var z := 0.034 * signf(sin(a)) * pow(absf(sin(a)), 0.78)
	x *= 1.0 - 0.3 * smoothstep(0.1, 1.0, -z / 0.034)
	x *= 1.0 - 0.1 * smoothstep(0.35, 0.9, z / 0.034)
	return Vector2(x, minf(z, 0.0285))


static func crab() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var shell := Color(0, 0, 0, 1)
	var under := Color(0, 0, 0, 0.5)
	const N := 32
	# --- the shell: low, hardly domed, with a shallow furrow behind the front
	var pts: Array = []
	for i in 8:
		var r := i / 7.0
		var row: Array = []
		for j in N:
			var o := _outline(TAU * j / N) * r
			var y := HIP_Y + 0.0026 + 0.0072 * pow(1.0 - pow(r, 3.0), 0.8)
			y -= 0.0012 * exp(-pow((o.y - 0.013) / 0.004, 2.0)) * (1.0 - r * r)
			y -= 0.0022 * smoothstep(0.021, 0.0285, o.y)      # the front bends down
			row.append(Vector3(o.x, y, o.y))
		pts.append(row)
	var top: Array = []
	for i in 8:
		var row: Array = []
		for j in N:
			var p: Vector3 = pts[i][j]
			var n := Vector3.UP
			if i > 0:
				var along: Vector3 = pts[i][(j + 1) % N] - pts[i][(j + N - 1) % N]
				var outw: Vector3 = pts[mini(i + 1, 7)][j] - pts[i - 1][j]
				n = along.cross(outw).normalized()
				if n.y < 0.0:
					n = -n
			row.append([p, n, shell, Vector2.ZERO, Vector2.ZERO])
		top.append(row)
	SM._quads(st, top, true)
	var rim: Array = []
	for k in 3:
		var row: Array = []
		for j in N:
			var e: Vector3 = pts[7][j]
			var f: float = [1.0, 1.012, 0.93][k]
			var q := Vector3(e.x * f, e.y - [0.0, 0.0028, 0.0072][k], e.z * f)
			row.append([q, Vector3(e.x, [0.02, 0.0, -0.02][k], e.z).normalized(), shell if k < 2 else under, Vector2.ZERO, Vector2.ZERO])
		rim.append(row)
	SM._quads(st, rim, true)
	var bot: Array = []
	for i in 4:
		var r := 0.93 * (1.0 - i / 3.0)
		var row: Array = []
		for j in N:
			var e: Vector3 = pts[7][j]
			row.append([Vector3(e.x * r, e.y - 0.0072 - 0.003 * sqrt(maxf(1.0 - r * r / 0.8649, 0.0)), e.z * r), Vector3(e.x * r * 0.4, -0.03, e.z * r * 0.4).normalized(), under, Vector2.ZERO, Vector2.ZERO])
		bot.append(row)
	SM._quads(st, bot, true)
	for side: float in [1.0, -1.0]:
		# --- the eyes: short, at the corners of the front
		var ey := HIP_Y + 0.003
		SM._tube(st, [Vector3(0.0185 * side, ey - 0.001, 0.0265), Vector3(0.0205 * side, ey + 0.0025, 0.029), Vector3(0.0215 * side, ey + 0.0045, 0.0298)],
			[[0.0021, 0.0021], [0.0021, 0.0021], [0.002, 0.002]], Vector3.RIGHT, shell)
		SM._blob(st, Vector3(0.0219 * side, ey + 0.0058, 0.0301), Vector3(0.0027, 0.0031, 0.0027), Color(0, 0, 0, 0))
		# --- the claws: small, both alike, held low before the front
		var cl := Color(0.75, 0, 0, 0.3)
		var tipc := Color(0.75, 0, 0, 0.75)
		var s0 := Vector3(0.0185 * side, 0.0135, 0.022)
		var e0 := Vector3(0.028 * side, 0.0135, 0.034)
		var p0 := Vector3(0.0215 * side, 0.0105, 0.0415)
		var p1 := Vector3(0.0135 * side, 0.008, 0.0455)
		var f0 := Vector3(0.0065 * side, 0.0055, 0.0465)
		SM._tube(st, [s0, s0.lerp(e0, 0.5) + Vector3(0, 0.001, 0), e0], [[0.0032, 0.0028], [0.0039, 0.0032], [0.0034, 0.0032]], Vector3.UP, cl, [0.0, 0.3, 0.65])
		SM._blob(st, e0, Vector3(0.0037, 0.0037, 0.0037), Color(0.75, 0, 0, 0.3))
		SM._tube(st, [e0, p0, p1], [[0.0032, 0.003], [0.0056, 0.0038], [0.005, 0.0034]], Vector3.UP, cl, [0.65, 0.9, 1.0])
		SM._tube(st, [p1 + Vector3(0, 0.0022, 0), p1.lerp(f0, 0.55) + Vector3(0, 0.0026, 0.0004), f0 + Vector3(0, 0.0004, 0)], [[0.0024, 0.0026], [0.0018, 0.0022], [0.0009, 0.0016]], Vector3.UP, tipc, [1.0, 1.0, 1.0])
		SM._tube(st, [p1 - Vector3(0, 0.0022, 0), p1.lerp(f0, 0.55) - Vector3(0, 0.0022, -0.0002), f0 - Vector3(0, 0.0006, 0)], [[0.0024, 0.0026], [0.0017, 0.0022], [0.0009, 0.0016]], Vector3.UP, tipc, [1.0, 1.0, 1.0])
		# --- the legs: a broad flat blade to the knee, then a slimmer part and a thorny point.
		# [along, half thickness in the leg's plane, half width across, offset in the plane]
		for id in 4:
			var fr := _leg_rest(id, side)
			var big: float = [0.86, 1.0, 1.05, 0.95][id]
			var bones := [
				[0.25, fr["h"], fr["e0"], fr["v0"], [[-0.004, 0.0026, 0.0036, 0.0], [0.004, 0.0031, 0.0058, 0.0], [0.014, 0.0031, 0.0074, 0.0], [0.025, 0.0028, 0.0067, 0.0], [0.033, 0.0026, 0.0046, 0.0], [L1 + 0.0015, 0.0017, 0.0028, 0.0]]],
				[0.5, fr["k"], fr["e1"], fr["v1"], [[-0.0015, 0.0018, 0.0026, 0.0], [0.004, 0.0027, 0.0043, 0.0], [0.0095, 0.0022, 0.0034, 0.0], [0.0125, 0.0024, 0.0041, 0.0], [0.022, 0.0021, 0.0036, 0.0], [0.03, 0.0018, 0.0026, 0.0], [0.0315, 0.0014, 0.0019, 0.0], [0.038, 0.0011, 0.0014, 0.0007], [L2, 0.0002, 0.0003, -0.0002]]],
			]
			for bn: Array in bones:
				var org: Vector3 = bn[1]
				var e: Vector3 = bn[2]
				var v: Vector3 = bn[3]
				var w: Vector3 = fr["w"]
				var rows: Array = bn[4]
				var g: Array = []
				for i in rows.size():
					var ra: float = rows[i][1]
					var rb: float = float(rows[i][2]) * big
					var row: Array = []
					for q in 10:
						var a := TAU * q / 10.0
						var oa := cos(a) * ra + float(rows[i][3])
						var ob := sin(a) * rb
						var nl := Vector3(0.0, cos(a) * rb, sin(a) * ra).normalized()
						var pos := org + e * float(rows[i][0]) + v * oa + w * ob
						var nreal := (e * nl.x + v * nl.y + w * nl.z).normalized()
						row.append([pos, nreal, Color(bn[0], id / 3.0, 1.0 if side > 0.0 else 0.0, 0.75 if bn[0] > 0.4 and i >= 6 else 1.0), Vector2(rows[i][0], oa), Vector2(ob, 0.0), nl])
					g.append(row)
				SM._quads(st, g, true)
	return st.commit()
