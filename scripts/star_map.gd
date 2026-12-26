extends RefCounted
## The stars of the night sky as a texture that sky.gdshader can look things up in. A shader
## cannot go through five thousand stars for every pixel: so the sky is a cube, each of its
## six faces a grid of cells, and each cell lists the stars that shine into it (their exact
## places, not a picture of them: they stay points at any resolution).
## A texel is one star: its place on the cube's face (x, y: -1 .. 1), its brightness and its
## color index B-V. The cell (i, j) of face f is at x = i * DEPTH .. + DEPTH - 1, y = f * GRID + j.
## The catalog is assets/models/stars.json (tools/stars.py says where it comes from).

const GRID := 64
const DEPTH := 6

static var stars := 0         # (for the tests)
static var crowded := 0       # stars that found no room in a cell


## A direction among the stars: x toward the March equinox, z the sky's north pole.
static func dir(ra: float, dec: float) -> Vector3:
	return Vector3(cos(dec) * cos(ra), cos(dec) * sin(ra), sin(dec))


## Which face of the cube a direction meets, and where: Vector3(face, x, y).
static func on_cube(d: Vector3) -> Vector3:
	var a := d.abs()
	if a.x >= a.y and a.x >= a.z:
		return Vector3(0.0 if d.x > 0.0 else 1.0, d.y / a.x, d.z / a.x)
	if a.y >= a.z:
		return Vector3(2.0 if d.y > 0.0 else 3.0, d.x / a.y, d.z / a.y)
	return Vector3(4.0 if d.z > 0.0 else 5.0, d.x / a.z, d.y / a.z)


## How bright a star of this magnitude is drawn. The true scale spans a thousand to one from
## Sirius to the faintest: the eye presses that together, and so does this.
static func brightness(mag: float) -> float:
	# (from magnitude -0.5 up more gently still: Venus would be a lamp)
	return 9.0 * pow(10.0, -0.32 * maxf(mag, -0.5) - 0.07 * minf(mag + 0.5, 0.0))


static func build() -> ImageTexture:
	var text := FileAccess.get_file_as_string("res://assets/models/stars.json")
	var data: Variant = JSON.parse_string(text)
	var list: Array = (data as Dictionary)["stars"] if data is Dictionary else []
	var w := GRID * DEPTH
	var buf := PackedFloat32Array()
	buf.resize(w * GRID * 6 * 4)
	var used := PackedByteArray()
	used.resize(GRID * GRID * 6)
	stars = list.size() / 4
	crowded = 0
	# (the brightest come first in the catalog: they are never the ones without room)
	for k in stars:
		var d := dir(deg_to_rad(float(list[k * 4])), deg_to_rad(float(list[k * 4 + 1])))
		var c := on_cube(d)
		var f := int(c.x)
		var b := brightness(float(list[k * 4 + 2]))
		# the cells its light reaches (a radian is at most three units of the face, at its corners)
		# (how far: as wide as sky.gdshader draws it, a bright one with its glow)
		var r := (0.00072 + 0.00036 * log(1.0 + b) / log(2.0)) * (9.0 if b >= 3.0 else 3.2) * 3.0
		for i in range(maxi(int((c.y - r + 1.0) * 0.5 * GRID), 0), mini(int((c.y + r + 1.0) * 0.5 * GRID), GRID - 1) + 1):
			for j in range(maxi(int((c.z - r + 1.0) * 0.5 * GRID), 0), mini(int((c.z + r + 1.0) * 0.5 * GRID), GRID - 1) + 1):
				var cell := (f * GRID + j) * GRID + i
				var n := used[cell]
				if n >= DEPTH:
					crowded += 1
					continue
				used[cell] = n + 1
				var at := ((f * GRID + j) * w + i * DEPTH + n) * 4
				buf[at] = c.y
				buf[at + 1] = c.z
				buf[at + 2] = b
				buf[at + 3] = float(list[k * 4 + 3])
	return ImageTexture.create_from_image(Image.create_from_data(w, GRID * 6, false, Image.FORMAT_RGBAF, buf.to_byte_array()))
