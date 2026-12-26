extends RefCounted
## The American cockroach (Periplaneta americana), built in code for shaders/cockroach.gdshader.
## In meters, life size: the body 4 cm, the feelers longer than that. It runs forward (-Z), the
## ground is y = 0. A flat oval under two long glossy wings laid one over the other, a broad
## shield over the head, six spiny legs that sprawl out and back, two short tails.
## Legs: the vertices relative to their bone, as in small_models.gd: UV = (along the bone,
## offset in the leg's plane), UV2.x = across; COLOR.r = 0.25 upper / 0.5 lower part, COLOR.g =
## which leg / 2 (0 front .. 1 hind), COLOR.b = side. Feelers: UV2.y = how far out (0 .. 1).
## COLOR.a paints: 1 wings, 0.8 the shield, 0.5 body and legs, 0.3 feelers, 0 eyes.

const SM := preload("res://scripts/small_models.gd")

# (the shader has the same numbers: keep the two in step)
const HIP_X := 0.0042
const HIP_Y := 0.0042
const HIP_Z := [-0.0085, -0.002, 0.004]
const FAN := [0.75, -0.3, -0.95]          # the leg's bearing: 0 straight out to its side, + forward
const REACH := [0.0125, 0.0165, 0.0235]
const L1 := [0.0085, 0.0105, 0.0135]
const L2 := [0.0095, 0.0125, 0.0175]


static func _leg(id: int, side: float) -> Dictionary:
	var h := Vector3(side * HIP_X, HIP_Y, HIP_Z[id])
	var l1: float = L1[id]
	var l2: float = L2[id]
	var t := h + Vector3(side * cos(FAN[id]), 0, -sin(FAN[id])) * float(REACH[id])
	t.y = 0.0
	var d := t - h
	var dist := clampf(d.length(), 0.004, l1 + l2 - 0.0003)
	var dir := d.normalized()
	var u := (Vector3.UP - dir * dir.y).normalized()
	var a := (l1 * l1 - l2 * l2 + dist * dist) / (2.0 * dist)
	var k := h + dir * a + u * sqrt(maxf(l1 * l1 - a * a, 0.0))
	var w := dir.cross(u).normalized()
	var e0 := (k - h).normalized()
	var e1 := (h + dir * dist - k).normalized()
	return {"h": h, "k": k, "w": w, "e0": e0, "v0": w.cross(e0), "e1": e1, "v1": w.cross(e1)}


static func cockroach() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var body := Color(0, 0, 0, 0.5)
	SM._blob(st, Vector3(0, 0.0050, 0.003), Vector3(0.0076, 0.0027, 0.0165), body)
	# --- the wings: a low roof from behind the shield to a little beyond the body's end
	var g: Array = []
	for i in 13:
		var t := i / 12.0
		var z := lerpf(-0.0095, 0.0235, t)
		var w := 0.0074 * pow(sin(PI * clampf(0.2 + 0.68 * t, 0.0, 1.0)), 0.55) * sqrt(1.0 - 0.93 * pow(clampf((t - 0.78) / 0.22, 0.0, 1.0), 2.2))
		var row: Array = []
		for j in 11:
			var s := j / 5.0 - 1.0
			var y := 0.0052 + 0.0031 * sqrt(maxf(1.0 - s * s * 0.92, 0.0)) * (1.0 - 0.35 * t) + 0.0003 * (1.0 if s > 0.12 * (1.0 - t) else 0.0)
			var n := Vector3(s * 0.75, 1.0 - 0.55 * absf(s), 0.1 * t).normalized()
			row.append([Vector3(s * w, y, z), n, Color(0, 0, 0, 1), Vector2(s, t), Vector2.ZERO])
		g.append(row)
	SM._quads(st, g, false)
	# --- the shield, and the small head tucked under it
	SM._blob(st, Vector3(0, 0.0072, -0.0118), Vector3(0.0066, 0.0017, 0.0047), Color(0, 0, 0, 0.8))
	SM._blob(st, Vector3(0, 0.0052, -0.0158), Vector3(0.0027, 0.0029, 0.0019), body)
	for side: float in [1.0, -1.0]:
		SM._blob(st, Vector3(0.0022 * side, 0.0061, -0.0163), Vector3(0.0009, 0.0014, 0.0011), Color(0, 0, 0, 0))
		# --- the feelers: longer than the body, in a wide curve to the front
		var f0 := Vector3(0.0013 * side, 0.0062, -0.0172)
		var fp: Array = []
		var fr: Array = []
		var fw: Array = []
		for i in 10:
			var t := i / 9.0
			fp.append(f0 + Vector3(side * (0.026 * pow(t, 1.25)), 0.009 * sin(t * 2.2), -0.042 * t + 0.008 * t * t))
			var r := lerpf(0.0004, 0.00013, t)
			fr.append([r, r])
			fw.append(t)
		SM._tube(st, fp, fr, Vector3.UP, Color(0, 0, 0, 0.3), fw)
		# --- the two short tails
		SM._tube(st, [Vector3(0.0032 * side, 0.0052, 0.0165), Vector3(0.0052 * side, 0.0056, 0.0215), Vector3(0.0068 * side, 0.0062, 0.0255)], [[0.0006, 0.0008], [0.0006, 0.0008], [0.0001, 0.0001]], Vector3.UP, body)
		# --- the legs: a flat thigh, a shin with thorns, a thin foot
		for id in 3:
			var lg := _leg(id, side)
			var l1: float = L1[id]
			var l2: float = L2[id]
			var bones := [
				[0.25, lg["h"], lg["e0"], lg["v0"], [[-0.0008, 0.0009, 0.0008], [l1 * 0.3, 0.0016, 0.0009], [l1 * 0.7, 0.0013, 0.0008], [l1 + 0.0003, 0.0007, 0.0006]]],
				[0.5, lg["k"], lg["e1"], lg["v1"], [[-0.0003, 0.0006, 0.0006], [l2 * 0.35, 0.0007, 0.0006], [l2 * 0.62, 0.0006, 0.0005], [l2 * 0.68, 0.0003, 0.0003], [l2, 0.00012, 0.00012]]],
			]
			for bn: Array in bones:
				var rows: Array = []
				for q: Array in bn[4]:
					var row: Array = []
					for c in 6:
						var a := TAU * c / 6.0
						row.append(_v(bn, lg["w"], id, side, float(q[0]), cos(a) * float(q[1]), sin(a) * float(q[2]), Vector3(0, cos(a), sin(a))))
					rows.append(row)
				SM._quads(st, rows, true)
			# the thorns, in pairs down the shin
			for k in 4:
				var at := l2 * (0.2 + 0.13 * k)
				for up: float in [1.0, -1.0]:
					var th := 0.0024 if id > 0 else 0.0016
					var p := [_v(bones[1], lg["w"], id, side, at, up * 0.0004, 0.0002, Vector3(0, up, 0.3)), _v(bones[1], lg["w"], id, side, at + 0.0006, up * 0.0004, -0.0002, Vector3(0, up, -0.3)),
						_v(bones[1], lg["w"], id, side, at + 0.0013, up * th, 0.0, Vector3(1, up, 0).normalized())]
					SM._emit(st, p[0], p[1], p[2])
	return st.commit()


static func _v(bn: Array, w: Vector3, id: int, side: float, along: float, oa: float, ob: float, nl: Vector3) -> Array:
	var e: Vector3 = bn[2]
	var v: Vector3 = bn[3]
	nl = nl.normalized()
	return [(bn[1] as Vector3) + e * along + v * oa + w * ob, (e * nl.x + v * nl.y + w * nl.z).normalized(), Color(bn[0], id / 2.0, 1.0 if side > 0.0 else 0.0, 0.5),
		Vector2(along, oa), Vector2(ob, 0.0), nl]
