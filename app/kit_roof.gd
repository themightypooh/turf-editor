## Roof kit, version 2: pitched roof pieces that sit on top of the walls, with eave and rake
## overhangs, fascia and soffit boards, smooth hips, and real tiled roofing textures.
## Every material gets its own tileable 256 px texture: one tile is 1 m along the ridge by one
## 1 m-run row up the slope, so strips placed side by side and row by row join seamlessly.
## Pieces are named kit_bld_q*_ (the old kit_bld_r* roof pieces stay so older scenes still load).

extends RefCounted

const PITCH_DEG := 35.0
const LENS := [["4", 4.0], ["2", 2.0], ["1", 1.0], ["05", 0.5], ["025", 0.25]]
const MATS := ["ter", "shg", "mtl", "slt", "cop", "thc"]
const MAT_NAMES := {"ter": "Terracotta", "shg": "Shingle", "mtl": "Metal", "slt": "Slate", "cop": "Copper", "thc": "Wood shake"}
const FINS := ["sidw", "plsw", "stuc", "brkr"]
const FIN_NAMES := {"sidw": "Clapboard", "plsw": "Plaster", "stuc": "Stucco", "brkr": "Brick", "shl": "Building plaster"}
## Gable/shed-end finishes drawn from the building's own wall texture (the default walls), so the
## triangle under the roof is the same surface as the wall below it.
const SHELL_FINS := ["shl"]
const SPANS := [2, 4, 6, 8, 10, 12, 14, 16]
## Overhang codes: 1 flush-ish (0.25 m past the wall line), 2 short (0.5 m), 3 deep (0.75 m).
const OVERHANGS := {"1": 0.25, "2": 0.5, "3": 0.75}
const OVERHANG_NAMES := {"1": "Flush", "2": "Short", "3": "Deep"}
const THICK := 0.07
const TEX := 256

static var _tex_cache: Dictionary = {}


static func tan_p() -> float:
	return tan(deg_to_rad(PITCH_DEG))


# ------------------------------------------------------------------ names

static func all_models() -> PackedStringArray:
	var out := PackedStringArray()
	for m in MATS:
		for l in LENS:
			out.append("kit_bld_qs_%s_%s" % [l[0], m])
			out.append("kit_bld_qr_%s_%s" % [l[0], m])
			for o in OVERHANGS:
				out.append("kit_bld_qe%s_%s_%s" % [o, l[0], m])
				out.append("kit_bld_qu%s_%s_%s" % [o, l[0], m])
		out.append("kit_bld_qtl_%s" % m)
		out.append("kit_bld_qtr_%s" % m)
		out.append("kit_bld_qh_%s" % m)
		for o in OVERHANGS:
			out.append("kit_bld_qec%sl_%s" % [o, m])
			out.append("kit_bld_qec%sr_%s" % [o, m])
			for n in range(1, 9):
				out.append("kit_bld_qhc%s_%d_%s" % [o, n, m])
				out.append("kit_bld_qvl%s_%d_%s" % [o, n, m])
		for k in ["g", "h", "s"]:
			out.append("kit_bld_qpv_%s_%s" % [k, m])
	out.append("kit_bld_qpv_f")
	for l in LENS:
		for o in OVERHANGS:
			out.append("kit_bld_qf%s_%s" % [o, l[0]])
	out.append("kit_bld_qb")
	out.append("kit_bld_qst")
	for o in OVERHANGS:
		out.append("kit_bld_qfc%sl" % o)
		out.append("kit_bld_qfc%sr" % o)
	for o in OVERHANGS:
		out.append("kit_bld_qb%s" % o)
	for l in LENS:
		out.append("kit_bld_qp_%s" % l[0])
	out.append("kit_bld_qpc")
	for f in FINS + SHELL_FINS:
		for s in SPANS:
			out.append("kit_bld_qg_%d_%s" % [s, f])
			out.append("kit_bld_qw_%d_%s" % [s, f])
			out.append("kit_bld_qv_%d_%s" % [s, f])
			for l in ["4", "2", "1"]:
				out.append("kit_bld_qk_%d_%s_%s" % [s, l, f])
	return out


static func preview_model(kind: String, mat: String) -> String:
	if kind == "flat":
		return "kit_bld_qpv_f"
	var k: String = {"gable": "g", "hip": "h", "shed": "s"}.get(kind, "g")
	return "kit_bld_qpv_%s_%s" % [k, mat if MATS.has(mat) else "shg"]


## A readable name for any roof v2 piece, or "" if the name is not one.
static func label_of(m: String) -> String:
	if not m.begins_with("kit_bld_q") or m.begins_with("kit_bld_qn_"):
		return ""
	var p := m.trim_prefix("kit_bld_").split("_")
	var head: String = p[0]
	var last: String = p[p.size() - 1]
	var mat: String = MAT_NAMES.get(last, FIN_NAMES.get(last, ""))
	var len_s := ""
	if p.size() >= 3:
		len_s = _len_text(p[1])
	match head:
		"qs":
			return "Roof slope %s · %s" % [len_s, mat]
		"qr":
			return "Roof ridge %s · %s" % [len_s, mat]
		"qtl", "qtr":
			return "Roof hip corner · %s" % mat
		"qh":
			return "Roof hip cap · %s" % mat
		"qpv":
			return "Roof preview"
		"qb":
			return "Roof rake board"
		"qst":
			return "Front step"
		"qp", "qpc":
			return "Wall top under the roof"
	if head.begins_with("qvl"):
		return "Roof valley %s rows · %s" % [p[1], mat]
	if head.begins_with("qhc"):
		return "Roof hip cap %s rows · %s" % [p[1], mat]
	if head.begins_with("qec"):
		return "Roof eave corner · %s" % mat
	if head.begins_with("qe"):
		return "Roof eave %s · %s" % [len_s, mat]
	if head.begins_with("qu"):
		return "Roof top edge %s · %s" % [len_s, mat]
	if head.begins_with("qfc"):
		return "Fascia corner"
	if head.begins_with("qf"):
		return "Fascia and soffit %s" % _len_text(p[1])
	if head.begins_with("qb"):
		return "Roof rake board"
	if head == "qg":
		return "Gable end %s m · %s" % [p[1], mat]
	if head == "qw" or head == "qv":
		return "Shed roof end %s m · %s" % [p[1], mat]
	if head == "qk":
		return "Shed high wall %s m · %s" % [p[1], mat]
	return "Roof piece"


static func _len_text(code: String) -> String:
	match code:
		"05":
			return "0.5 m"
		"025":
			return "0.25 m"
	return code + " m"


# ------------------------------------------------------------------ textures

## The tileable texture for a roof material (1 m wide by one roof row tall).
static func texture_image(mat: String) -> Image:
	if _tex_cache.has(mat):
		return _tex_cache[mat]
	var img := Image.create(TEX, TEX, false, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("turf-roof-" + mat)
	match mat:
		"ter":
			_tex_terracotta(img, rng)
		"mtl":
			_tex_metal(img, rng, Color8(118, 126, 134), false)
		"cop":
			_tex_metal(img, rng, Color8(170, 100, 62), true)
		"slt":
			_tex_slate(img, rng)
		"thc":
			_tex_shake(img, rng)
		_:
			_tex_shingle(img, rng)
	_tex_cache[mat] = img
	return img


static func texture_png(mat: String) -> PackedByteArray:
	return texture_image(mat).save_png_to_buffer()


static func _px(img: Image, x: int, y: int, c: Color) -> void:
	img.set_pixel(posmod(x, TEX), posmod(y, TEX), Color(clampf(c.r, 0, 1), clampf(c.g, 0, 1), clampf(c.b, 0, 1)))


## Smooth tileable value noise from integer-frequency waves.
static func _wave(x: float, y: float, seed_f: float) -> float:
	var t := TAU / float(TEX)
	return (sin(x * t * 3.0 + seed_f) + sin(y * t * 2.0 + seed_f * 1.7) + sin((x + y) * t * 5.0 + seed_f * 0.3) * 0.5) / 2.5


static func _tex_shingle(img: Image, rng: RandomNumberGenerator) -> void:
	# Asphalt 3-tab shingles: 4 courses per row, tabs a third of a metre, offset each course.
	var courses := 4
	var ch := TEX / courses
	var tabs := 3
	var tw := TEX / tabs
	var base := Color8(96, 90, 88)
	for c in courses:
		var off := (c % 2) * (tw / 2)
		var tone := []
		for t in tabs:
			tone.append(rng.randf_range(-0.09, 0.09))
		for y in range(c * ch, (c + 1) * ch):
			var fy := float(y - c * ch) / float(ch)
			for x in TEX:
				var tx := posmod(x - off, TEX)
				var ti := mini(tx / tw, tabs - 1)
				var g := rng.randf_range(-0.05, 0.05)
				var col := base.lightened(0.0)
				col = Color(col.r + tone[ti] + g, col.g + tone[ti] + g, col.b + tone[ti] + g * 1.2)
				if posmod(tx, tw) < 2:
					col = col.darkened(0.55)
				if fy > 0.86:
					col = col.darkened(0.45 * (fy - 0.86) / 0.14 + 0.15)
				elif fy < 0.06:
					col = col.lightened(0.06)
				_px(img, x, y, col)


static func _tex_terracotta(img: Image, rng: RandomNumberGenerator) -> void:
	# Barrel (S) tiles: 4 columns per metre, 3 courses per row.
	var cols := 4
	var cw := TEX / cols
	var courses := 3
	var ch := TEX / courses + 1
	var base := Color8(178, 84, 52)
	for c in courses:
		var tone := []
		for i in cols:
			tone.append(rng.randf_range(-0.07, 0.07))
		for y in range(c * TEX / courses, mini((c + 1) * TEX / courses, TEX)):
			var fy := float(y - c * TEX / courses) / float(ch)
			for x in TEX:
				var ci := x / cw
				var fx := float(x % cw) / float(cw)
				var bulge := cos((fx - 0.5) * PI)
				var shade := lerpf(-0.30, 0.12, bulge)
				var g := rng.randf_range(-0.035, 0.035)
				var col := Color(base.r + shade + tone[ci] + g, base.g + shade * 0.7 + tone[ci] * 0.6 + g, base.b + shade * 0.5 + g)
				if fy > 0.85:
					col = col.darkened(0.5 * (fy - 0.85) / 0.15 + 0.1)
				_px(img, x, y, col)


static func _tex_slate(img: Image, rng: RandomNumberGenerator) -> void:
	var courses := 4
	var ch := TEX / courses
	var per := 4
	var sw := TEX / per
	var base := Color8(66, 72, 84)
	for c in courses:
		var off := (c % 2) * (sw / 2)
		var tone := []
		for i in per:
			tone.append(rng.randf_range(-0.06, 0.06))
		for y in range(c * ch, (c + 1) * ch):
			var fy := float(y - c * ch) / float(ch)
			for x in TEX:
				var tx := posmod(x - off, TEX)
				var si := tx / sw
				var g := rng.randf_range(-0.03, 0.03) + _wave(x, y, float(si + c)) * 0.025
				var col := Color(base.r + tone[si] + g, base.g + tone[si] + g, base.b + tone[si] * 1.1 + g)
				if posmod(tx, sw) < 2:
					col = col.darkened(0.5)
				if fy > 0.9:
					col = col.darkened(0.5)
				_px(img, x, y, col)


static func _tex_shake(img: Image, rng: RandomNumberGenerator) -> void:
	var courses := 4
	var ch := TEX / courses
	var base := Color8(122, 90, 60)
	for c in courses:
		# Irregular shake widths that add up to the tile width.
		var edges: Array[int] = [0]
		var x0 := 0
		while x0 < TEX - 24:
			x0 += rng.randi_range(22, 48)
			edges.append(mini(x0, TEX))
		edges[edges.size() - 1] = TEX
		var tone := []
		for i in edges.size():
			tone.append(rng.randf_range(-0.08, 0.08))
		var off := rng.randi_range(0, TEX)
		for y in range(c * ch, (c + 1) * ch):
			var fy := float(y - c * ch) / float(ch)
			var ei := 0
			for x in TEX:
				var tx := x
				while ei + 1 < edges.size() and tx >= edges[ei + 1]:
					ei += 1
				var grain := sin(float(x * 7 + off) * 0.9) * 0.025 + rng.randf_range(-0.03, 0.03)
				var col := Color(base.r + tone[ei] + grain, base.g + tone[ei] * 0.8 + grain, base.b + tone[ei] * 0.6 + grain * 0.7)
				if tx - edges[ei] < 2:
					col = col.darkened(0.6)
				if fy > 0.84:
					col = col.darkened(0.4 * (fy - 0.84) / 0.16 + 0.12)
				_px(img, x, y, col)
			ei = 0


static func _tex_metal(img: Image, rng: RandomNumberGenerator, base: Color, patina: bool) -> void:
	# Standing seam panels, a seam every 0.25 m.
	var seam := TEX / 4
	for y in TEX:
		for x in TEX:
			var sx := x % seam
			var g := rng.randf_range(-0.02, 0.02) + _wave(x, y, 1.3) * 0.02
			var col := Color(base.r + g, base.g + g, base.b + g)
			if patina:
				var p := clampf((_wave(x * 1.0, y * 1.0, 4.1) + _wave(y * 2.0, x * 1.0, 2.2)) * 0.6, 0.0, 1.0)
				col = col.lerp(Color8(92, 150, 128), p * 0.75)
			if sx < 3:
				col = col.lightened(0.28)
			elif sx < 6:
				col = col.darkened(0.35)
			elif sx > seam - 3:
				col = col.darkened(0.12)
			_px(img, x, y, col)


## A small preview atlas: the roof texture repeated 2x2 on the left, wall plaster on the right.
static func _preview_png(mat: String) -> PackedByteArray:
	var img := Image.create(256, 128, false, Image.FORMAT_RGB8)
	if mat != "":
		var t := texture_image(mat).duplicate() as Image
		t.resize(64, 64, Image.INTERPOLATE_BILINEAR)
		for oy in 2:
			for ox in 2:
				img.blit_rect(t, Rect2i(0, 0, 64, 64), Vector2i(ox * 64, oy * 64))
	else:
		img.fill_rect(Rect2i(0, 0, 128, 128), Color8(120, 118, 112))
	img.fill_rect(Rect2i(128, 0, 128, 128), Color8(214, 204, 188))
	img.fill_rect(Rect2i(128, 96, 128, 32), Color8(150, 140, 128))
	return img.save_png_to_buffer()


# ------------------------------------------------------------------ mesh helpers

static func _mk() -> Dictionary:
	return {"pos": PackedVector3Array(), "nrm": PackedVector3Array(), "uv": PackedVector2Array(), "idx": PackedInt32Array()}


static func _tri(m: Dictionary, a: Vector3, b: Vector3, c: Vector3, ua: Vector2, ub: Vector2, uc: Vector2) -> void:
	var n := (b - a).cross(c - a)
	if n.length() < 1e-9:
		return
	n = n.normalized()
	var pos: PackedVector3Array = m["pos"]
	var nrm: PackedVector3Array = m["nrm"]
	var uv: PackedVector2Array = m["uv"]
	var idx: PackedInt32Array = m["idx"]
	var base := pos.size()
	pos.append_array([a, b, c])
	nrm.append_array([n, n, n])
	uv.append_array([ua, ub, uc])
	idx.append_array([base, base + 1, base + 2])


## A slab whose top follows zf(plan point) and whose bottom is `th` lower.
## `poly` is convex and counter-clockwise in plan. uvf maps a plan point to a UV.
static func _slab(m: Dictionary, poly: Array, zf: Callable, th: float, uvf: Callable, sides := true) -> void:
	var n := poly.size()
	var top: Array[Vector3] = []
	var bot: Array[Vector3] = []
	for p in poly:
		var z: float = zf.call(p)
		top.append(Vector3(p.x, p.y, z))
		bot.append(Vector3(p.x, p.y, z - th))
	for i in range(1, n - 1):
		_tri(m, top[0], top[i], top[i + 1], uvf.call(poly[0]), uvf.call(poly[i]), uvf.call(poly[i + 1]))
		_tri(m, bot[0], bot[i + 1], bot[i], uvf.call(poly[0]), uvf.call(poly[i + 1]), uvf.call(poly[i]))
	if not sides:
		return
	for i in n:
		var j := (i + 1) % n
		var u0: Vector2 = uvf.call(poly[i])
		var u1: Vector2 = uvf.call(poly[j])
		var u2 := u1 + Vector2(0, 0.02)
		var u3 := u0 + Vector2(0, 0.02)
		_tri(m, bot[i], bot[j], top[j], u3, u2, u1)
		_tri(m, bot[i], top[j], top[i], u3, u1, u0)


static func _plane_z(t: float) -> Callable:
	return func(p: Vector2) -> float: return p.y * t


static func _roof_uv(x_off: float) -> Callable:
	# u runs along the ridge (1 tile per metre), v runs up the slope (1 tile per 1 m-run row).
	return func(p: Vector2) -> Vector2: return Vector2(p.x + x_off, 1.0 - p.y)


static func _reg_uv(reg: Array) -> Callable:
	return func(_p: Vector2) -> Vector2: return BuildKitExtTex._uv_in_region(0.5, 0.5, reg)


static func _box(m: Dictionary, x0: float, x1: float, y0: float, y1: float, z0: float, z1: float, reg: Array) -> void:
	var poly := [Vector2(x0, y0), Vector2(x1, y0), Vector2(x1, y1), Vector2(x0, y1)]
	_slab(m, poly, func(_p: Vector2) -> float: return z1, z1 - z0, _reg_uv(reg))


## Clip a convex polygon (in x/z) to a rectangle.
static func _clip(poly: Array, x0: float, x1: float, z0: float, z1: float) -> Array:
	var out := poly
	for k in 4:
		var src := out
		out = []
		if src.is_empty():
			break
		for i in src.size():
			var a: Vector2 = src[i]
			var b: Vector2 = src[(i + 1) % src.size()]
			var ina := _inside(a, k, x0, x1, z0, z1)
			var inb := _inside(b, k, x0, x1, z0, z1)
			if ina:
				out.append(a)
			if ina != inb:
				out.append(_cut(a, b, k, x0, x1, z0, z1))
	return out


static func _inside(p: Vector2, k: int, x0: float, x1: float, z0: float, z1: float) -> bool:
	match k:
		0:
			return p.x >= x0 - 1e-6
		1:
			return p.x <= x1 + 1e-6
		2:
			return p.y >= z0 - 1e-6
	return p.y <= z1 + 1e-6


static func _cut(a: Vector2, b: Vector2, k: int, x0: float, x1: float, z0: float, z1: float) -> Vector2:
	var t := 0.0
	match k:
		0:
			t = (x0 - a.x) / (b.x - a.x)
		1:
			t = (x1 - a.x) / (b.x - a.x)
		2:
			t = (z0 - a.y) / (b.y - a.y)
		_:
			t = (z1 - a.y) / (b.y - a.y)
	return a.lerp(b, t)


## A wall-plane panel (x along the wall, z up) with its outside facing -y, the wall texture
## tiled 1 per metre with its bottom at z = 0, and plain back and edges.
static func _wall_panel(m: Dictionary, poly: Array, y0: float, y1: float, reg: Array, regf := Callable()) -> void:
	var minx := INF
	var maxx := -INF
	var maxz := -INF
	for p in poly:
		minx = minf(minx, p.x)
		maxx = maxf(maxx, p.x)
		maxz = maxf(maxz, p.y)
	var cx := floorf(minx)
	while cx < maxx - 1e-6:
		var cz := 0.0
		while cz < maxz - 1e-6:
			var cell := _clip(poly, cx, cx + 1.0, cz, cz + 1.0)
			if cell.size() >= 3:
				var pts: Array[Vector3] = []
				var uvs: Array[Vector2] = []
				for q in cell:
					pts.append(Vector3(q.x, y0, q.y))
					if regf.is_valid():
						uvs.append(BuildKitExtTex._uv_in_region(q.x - cx, 1.0 - (q.y - cz), regf.call(cx), RoomCreator.ATLAS, 0))
					else:
						uvs.append(BuildKitExtTex._uv_in_region(q.x - cx, 1.0 - (q.y - cz), reg))
				for i in range(1, pts.size() - 1):
					var a := pts[0]
					var b := pts[i]
					var c := pts[i + 1]
					var ua := uvs[0]
					var ub := uvs[i]
					var uc := uvs[i + 1]
					if (b - a).cross(c - a).y > 0.0:
						_tri(m, a, c, b, ua, uc, ub)
					else:
						_tri(m, a, b, c, ua, ub, uc)
			cz += 1.0
		cx += 1.0
	# Back face and edges, plain. Shell fins have no fixed region (reg is empty): use their first cell.
	var mid := BuildKitExtTex._uv_in_region(0.5, 0.5, reg) if not reg.is_empty() 		else BuildKitExtTex._uv_in_region(0.5, 0.5, regf.call(floorf(minx)), RoomCreator.ATLAS, 0)
	var n := poly.size()
	for i in range(1, n - 1):
		var a := Vector3(poly[0].x, y1, poly[0].y)
		var b := Vector3(poly[i].x, y1, poly[i].y)
		var c := Vector3(poly[i + 1].x, y1, poly[i + 1].y)
		if (b - a).cross(c - a).y < 0.0:
			_tri(m, a, c, b, mid, mid, mid)
		else:
			_tri(m, a, b, c, mid, mid, mid)
	for i in n:
		var p: Vector2 = poly[i]
		var q: Vector2 = poly[(i + 1) % n]
		var a := Vector3(p.x, y0, p.y)
		var b := Vector3(q.x, y0, q.y)
		var c := Vector3(q.x, y1, q.y)
		var d := Vector3(p.x, y1, p.y)
		_tri(m, a, b, c, mid, mid, mid)
		_tri(m, a, c, d, mid, mid, mid)
		_tri(m, a, c, b, mid, mid, mid)
		_tri(m, a, d, c, mid, mid, mid)


# ------------------------------------------------------------------ pieces

## Slope strip: L long (x centred), one 1 m-run row (plan y 0..1), rising toward +y.
static func strip_mesh(L: float) -> Dictionary:
	var m := _mk()
	var t := tan_p()
	var hx := L * 0.5
	_slab(m, [Vector2(-hx, 0), Vector2(hx, 0), Vector2(hx, 1), Vector2(-hx, 1)], _plane_z(t), THICK, _roof_uv(hx), false)
	return m


## Eave strip: continues the slope down and out past the wall line (plan y -d..0).
static func eave_mesh(L: float, d: float) -> Dictionary:
	var m := _mk()
	var t := tan_p()
	var hx := L * 0.5
	_slab(m, [Vector2(-hx, -d), Vector2(hx, -d), Vector2(hx, 0), Vector2(-hx, 0)], _plane_z(t), THICK, _roof_uv(hx), false)
	return m


## Mitred eave corner for a hip: the overhang square outside the wall corner (origin), split
## along its diagonal. The local slope (rising +y) keeps the half nearer its own eave line; the
## end slope (rising away from the square's far side) keeps the other half, so the hip line
## carries straight on down to the corner. "l": the square lies at x -d..0; "r": x 0..d.
static func eave_corner_mesh(d: float, side: String) -> Dictionary:
	var m := _mk()
	var t := tan_p()
	var sg := -1.0 if side == "l" else 1.0
	var o := Vector2.ZERO
	var e := Vector2(sg * d, -d)
	# Both triangles counter-clockwise in plan.
	var side_tri := [e, Vector2(0, -d), o] if side == "l" else [Vector2(0, -d), e, o]
	var end_tri := [e, o, Vector2(-d, 0)] if side == "l" else [o, e, Vector2(d, 0)]
	_slab(m, side_tri, _plane_z(t), THICK, _roof_uv(0.0), false)
	var zf := func(p: Vector2) -> float: return -sg * p.x * t
	var uvf := func(p: Vector2) -> Vector2: return Vector2(p.y, 1.0 + sg * p.x)
	_slab(m, end_tri, zf, THICK, uvf, false)
	return m


## Top edge strip for shed roofs: continues the slope up and out (plan y 0..d).
static func upper_mesh(L: float, d: float) -> Dictionary:
	var m := _mk()
	var t := tan_p()
	var hx := L * 0.5
	_slab(m, [Vector2(-hx, 0), Vector2(hx, 0), Vector2(hx, d), Vector2(-hx, d)], _plane_z(t), THICK, _roof_uv(hx), false)
	return m


## Fascia board at the eave edge plus the soffit back to the wall face.
static func fascia_mesh(L: float, d: float) -> Dictionary:
	var m := _mk()
	var t := tan_p()
	var hx := L * 0.5
	var reg := BuildKitExtTex.detail_region("trm_wht")
	var ze := -d * t
	_box(m, -hx, hx, -d - 0.035, -d + 0.001, ze - 0.22, ze + 0.015, reg)
	if d > 0.21:
		_box(m, -hx, hx, -d, -0.2, ze - 0.22, ze - 0.2, reg)
	return m


## Stone step outside a ground-floor door. The floor is at z = 0 and the walls run 0.3 m lower,
## so without it the door hangs above the base of the wall. Origin: the door's centre on the
## outer wall face; local -y points out. Two treads: 0..-0.3 and a lower one in front.
static func stoop_mesh() -> Dictionary:
	var m := _mk()
	var reg := BuildKitExtTex.detail_region("trm_stn")
	_box(m, -0.95, 0.95, -0.5, 0.0, -0.3, -0.005, reg)
	_box(m, -1.05, 1.05, -0.85, -0.5, -0.3, -0.155, reg)
	return m


## The little block that closes the outside corner where two fascia boards meet (hip corners).
static func fascia_corner_mesh(d: float, side: String) -> Dictionary:
	var m := _mk()
	var t := tan_p()
	var reg := BuildKitExtTex.detail_region("trm_wht")
	var ze := -d * t
	var x0 := -d - 0.035 if side == "l" else d - 0.001
	_box(m, x0, x0 + 0.036, -d - 0.035, -d + 0.001, ze - 0.22, ze + 0.015, reg)
	return m


## Ridge cap: a shallow inverted V centred on the ridge line (local y = 0).
static func ridge_mesh(L: float) -> Dictionary:
	var m := _mk()
	var t := tan_p()
	var hx := L * 0.5
	var w := 0.18
	var zf := func(p: Vector2) -> float: return 0.05 - absf(p.y) * t
	_slab(m, [Vector2(-hx, -w), Vector2(hx, -w), Vector2(hx, 0), Vector2(-hx, 0)], zf, 0.05, _roof_uv(hx))
	_slab(m, [Vector2(-hx, 0), Vector2(hx, 0), Vector2(hx, w), Vector2(-hx, w)], zf, 0.05, _roof_uv(hx))
	return m


## Hip corner triangle for one row. "l": (0,0) (1,0) (1,1) - the top sits above x = 1.
## "r": (0,0) (1,0) (0,1) - the top sits above x = 0.
static func hip_tri_mesh(side: String) -> Dictionary:
	var m := _mk()
	var t := tan_p()
	var poly := [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1)] if side == "l" else [Vector2(0, 0), Vector2(1, 0), Vector2(0, 1)]
	_slab(m, poly, _plane_z(t), THICK, _roof_uv(0.0), false)
	return m


## Hip cap for one row: a ridge-like cap along the plan diagonal (0,0) -> (1,1).
static func hip_cap_mesh() -> Dictionary:
	var m := _mk()
	var t := tan_p()
	var w := 0.12
	var dirv := Vector2(1, 1).normalized()
	var perp := Vector2(-dirv.y, dirv.x)
	var a := Vector2.ZERO
	var b := Vector2(1, 1)
	var zf := func(p: Vector2) -> float:
		var along := (p.x + p.y) * 0.5
		var off := absf((p - a).dot(perp))
		return along * t + 0.05 - off * t
	var uvf := func(p: Vector2) -> Vector2: return Vector2(p.dot(dirv), (p - a).dot(perp))
	_slab(m, [a - perp * w, b - perp * w, b, a], zf, 0.05, uvf)
	_slab(m, [a, b, b + perp * w, a + perp * w], zf, 0.05, uvf)
	return m


## One continuous hip cap from the eave-overhang corner (-d, -d) up the plan diagonal to the
## ridge apex (n, n), draped over both slopes (each falls t/sqrt(2) per metre across the hip).
static func hip_cap_long_mesh(n: int, d: float) -> Dictionary:
	var m := _mk()
	var t := tan_p()
	var w := 0.15
	var fall := t / sqrt(2.0) + 0.05
	var dirv := Vector2(1, 1).normalized()
	var perp := Vector2(-dirv.y, dirv.x)
	var a := Vector2(-d, -d)
	var b := Vector2(float(n), float(n))
	var zf := func(p: Vector2) -> float:
		var along := (p.x + p.y) * 0.5
		return along * t + 0.045 - absf(p.dot(perp)) * fall
	var uvf := func(p: Vector2) -> Vector2: return Vector2(p.dot(dirv) * 0.5, p.dot(perp) * 2.0 + 0.5)
	# The low end is cut along the two eave lines (x = -d and y = -d), so it ends in a V flush
	# with both fascia boards instead of a block or a stub.
	var c := a + dirv * w
	_slab(m, [a, c - perp * w, b - perp * w, b], zf, 0.05, uvf)
	_slab(m, [a, b, b + perp * w, c + perp * w], zf, 0.05, uvf)
	return m


## A valley board where two wings meet: the mirror of the hip cap (low in the middle, following
## both slopes up), from the eave-overhang corner (-d, -d) to (n, n).
static func valley_mesh(n: int, d: float) -> Dictionary:
	var m := _mk()
	var t := tan_p()
	var w := 0.32
	var rise := t / sqrt(2.0)
	var dirv := Vector2(1, 1).normalized()
	var perp := Vector2(-dirv.y, dirv.x)
	var a := Vector2(-d, -d)
	var b := Vector2(float(n), float(n))
	var zf := func(p: Vector2) -> float:
		var along := (p.x + p.y) * 0.5
		return along * t + 0.025 + absf(p.dot(perp)) * rise
	var uvf := func(p: Vector2) -> Vector2: return Vector2(p.dot(dirv) * 0.5, p.dot(perp) + 0.5)
	var c := a + dirv * w
	_slab(m, [a, c - perp * w, b - perp * w, b], zf, 0.03, uvf)
	_slab(m, [a, b, b + perp * w, c + perp * w], zf, 0.03, uvf)
	return m


## Rake board along the gable edge for one row (plan y 0..1), or the eave section (y -d..0).
static func rake_mesh(y0: float, y1: float) -> Dictionary:
	var m := _mk()
	var t := tan_p()
	var reg := BuildKitExtTex.detail_region("trm_wht")
	var zf := func(p: Vector2) -> float: return p.y * t + 0.03
	_slab(m, [Vector2(-0.03, y0), Vector2(0.03, y0), Vector2(0.03, y1), Vector2(-0.03, y1)], zf, 0.25, _reg_uv(reg))
	return m


## Gable infill: a triangle in the end-wall plane, outside facing -y, from the outer wall
## faces up to the underside of the roof, with the wall texture tiled at real scale.
## For a shell finish: the 1 m slice of the building's facade texture for wall cell x = cx (the
## facade tile spans 4 m; rows from its plain band, clear of the cornice, sill line and base).
static func _shell_cell(cx: float) -> Array:
	var reg: Array = RoomCreator.REGIONS["facade"]
	var w := float(reg[2] - reg[0]) / 4.0
	var h := float(reg[3] - reg[1])
	var k := posmod(int(floor(cx)), 4)
	var y0 := float(reg[1]) + h * 0.5     # about 1-2 m up: plain plaster, below the sill line
	return [int(reg[0] + k * w), int(y0), int(reg[0] + (k + 1) * w), int(y0 + w)]


static func _fin_panel(m: Dictionary, poly: Array, fin: String) -> void:
	if fin in SHELL_FINS:
		_wall_panel(m, poly, -0.2, 0.0, [], _shell_cell)
	else:
		_wall_panel(m, poly, -0.2, 0.0, BuildKitExtTex.wall_a_region(fin))


static func gable_mesh(span: int, fin: String) -> Dictionary:
	var m := _mk()
	var t := tan_p()
	var hw := span * 0.5 + 0.2
	var peak := hw * t - 0.01
	_fin_panel(m, [Vector2(-hw, 0), Vector2(hw, 0), Vector2(0, peak)], fin)
	return m


## Shed end infill: right triangle rising toward +x (side "w") or toward -x (side "v").
## The low side sits at x = 0 for "w" (x = 0 at the high side for "v").
static func shed_end_mesh(span: int, fin: String, rising_pos: bool) -> Dictionary:
	var m := _mk()
	var t := tan_p()
	var w := span + 0.4
	var h := w * t - 0.01
	var poly := [Vector2(-0.2, 0), Vector2(span + 0.2, 0), Vector2(span + 0.2, h)] if rising_pos else [Vector2(-span - 0.2, 0), Vector2(0.2, 0), Vector2(-span - 0.2, h)]
	_wall_panel(m, poly, -0.2, 0.0, BuildKitExtTex.wall_a_region(fin))
	return m


## Shed high-side wall: from the wall top up to the roof underside, L long.
static func shed_high_mesh(span: int, L: float, fin: String) -> Dictionary:
	var m := _mk()
	var t := tan_p()
	var h := (span + 0.2) * t - 0.01
	var hx := L * 0.5
	_fin_panel(m, [Vector2(-hx, 0), Vector2(hx, 0), Vector2(hx, h), Vector2(-hx, h)], fin)
	return m


## A tiny house with the roof, for thumbnails in the roof picker (UVs into _preview_png).
static func preview_mesh(kind: String) -> Dictionary:
	var m := _mk()
	var t := tan_p()
	var W := 3.0   # half length (x)
	var D := 2.0   # half depth (y)
	var H := 2.6
	var o := 0.35
	var wall_uv := func(_p: Vector2) -> Vector2: return Vector2(0.75, 0.3)
	var base_uv := func(_p: Vector2) -> Vector2: return Vector2(0.75, 0.9)
	_slab(m, [Vector2(-W, -D), Vector2(W, -D), Vector2(W, D), Vector2(-W, D)], func(_p: Vector2) -> float: return H, H - 0.4, wall_uv)
	_slab(m, [Vector2(-W - 0.05, -D - 0.05), Vector2(W + 0.05, -D - 0.05), Vector2(W + 0.05, D + 0.05), Vector2(-W - 0.05, D + 0.05)], func(_p: Vector2) -> float: return 0.4, 0.4, base_uv)
	var roof_uv := func(p: Vector2) -> Vector2: return Vector2(clampf((p.x + W + o) / (2.0 * (W + o)), 0.0, 1.0) * 0.5, clampf(0.5 + p.y / (2.0 * (D + o)), 0.0, 1.0))
	var hipuv := func(p: Vector2) -> Vector2: return Vector2(clampf(0.5 + p.y / (2.0 * (D + o)), 0.0, 1.0) * 0.5, clampf((p.x + W + o) / (2.0 * (W + o)), 0.0, 1.0))
	match kind:
		"f":
			var cap := func(_p: Vector2) -> Vector2: return Vector2(0.25, 0.5)
			_slab(m, [Vector2(-W, -D), Vector2(W, -D), Vector2(W, D), Vector2(-W, D)], func(_p: Vector2) -> float: return H + 0.05, 0.05, cap)
			for e in [[Vector2(-W, -D), Vector2(W, -D + 0.15)], [Vector2(-W, D - 0.15), Vector2(W, D)], [Vector2(-W, -D), Vector2(-W + 0.15, D)], [Vector2(W - 0.15, -D), Vector2(W, D)]]:
				var a: Vector2 = e[0]
				var b: Vector2 = e[1]
				_slab(m, [a, Vector2(b.x, a.y), b, Vector2(a.x, b.y)], func(_p: Vector2) -> float: return H + 0.5, 0.5, wall_uv)
		"g", "h":
			var zf := func(p: Vector2) -> float: return H + (D - absf(p.y)) * t
			var x0 := -W - o
			var x1 := W + o
			if kind == "g":
				_slab(m, [Vector2(x0, -D - o), Vector2(x1, -D - o), Vector2(x1, 0), Vector2(x0, 0)], zf, 0.08, roof_uv)
				_slab(m, [Vector2(x0, 0), Vector2(x1, 0), Vector2(x1, D + o), Vector2(x0, D + o)], zf, 0.08, roof_uv)
				for sx in [-1.0, 1.0]:
					var xx: float = sx * W
					var a := Vector3(xx, -D, H)
					var b := Vector3(xx, D, H)
					var c := Vector3(xx, 0, H + D * t)
					if sx < 0:
						_tri(m, a, b, c, Vector2(0.75, 0.3), Vector2(0.75, 0.3), Vector2(0.75, 0.3))
					else:
						_tri(m, a, c, b, Vector2(0.75, 0.3), Vector2(0.75, 0.3), Vector2(0.75, 0.3))
			else:
				var r := D + o
				var hx0 := -W - o + r
				var hx1 := W + o - r
				var zh := func(p: Vector2) -> float:
					return H + minf(D - absf(p.y), minf(p.x - (-W - o), (W + o) - p.x) - o) * t
				_slab(m, [Vector2(x0, -r), Vector2(x1, -r), Vector2(hx1, 0), Vector2(hx0, 0)], zh, 0.08, roof_uv)
				_slab(m, [Vector2(hx0, 0), Vector2(hx1, 0), Vector2(x1, r), Vector2(x0, r)], zh, 0.08, roof_uv)
				_slab(m, [Vector2(x0, -r), Vector2(hx0, 0), Vector2(x0, r)], zh, 0.08, hipuv)
				_slab(m, [Vector2(x1, -r), Vector2(x1, r), Vector2(hx1, 0)], zh, 0.08, hipuv)
		"s":
			var zs := func(p: Vector2) -> float: return H + (p.y + D) * t
			_slab(m, [Vector2(-W - o, -D - o), Vector2(W + o, -D - o), Vector2(W + o, D + o), Vector2(-W - o, D + o)], zs, 0.08, roof_uv)
			for sx in [-1.0, 1.0]:
				var xx: float = sx * W
				var a := Vector3(xx, -D, H)
				var b := Vector3(xx, D, H)
				var c := Vector3(xx, D, H + 2.0 * D * t)
				if sx < 0:
					_tri(m, a, b, c, Vector2(0.75, 0.3), Vector2(0.75, 0.3), Vector2(0.75, 0.3))
				else:
					_tri(m, a, c, b, Vector2(0.75, 0.3), Vector2(0.75, 0.3), Vector2(0.75, 0.3))
			_slab(m, [Vector2(-W, D - 0.01), Vector2(W, D - 0.01), Vector2(W, D), Vector2(-W, D)], func(_p: Vector2) -> float: return H + 2.0 * D * t, 2.0 * D * t, wall_uv)
	return m


# ------------------------------------------------------------------ generation

## Covers the parapet band of a plain wall under a pitched roof with the facade texture.
static func parapet_cover_mesh(L: float) -> Dictionary:
	var m := _mk()
	var reg: Array = RoomCreator.REGIONS["facade"]
	var hx := L * 0.5
	var uvf := func(p: Vector2) -> Vector2:
		return Vector2((float(reg[0]) + 8.0 + fposmod(p.x + hx, 4.0) / 4.0 * (float(reg[2] - reg[0]) - 16.0)) / float(RoomCreator.ATLAS), (float(reg[1]) + 0.55 * float(reg[3] - reg[1])) / float(RoomCreator.ATLAS))
	# Upright panel: plan rect is x by y; we build it as a thin slab 0.6 m tall.
	_slab(m, [Vector2(-hx, -0.13), Vector2(hx, -0.13), Vector2(hx, 0.11), Vector2(-hx, 0.11)], func(_p: Vector2) -> float: return 0.6, 0.6, uvf)
	return m


static func parapet_corner_mesh() -> Dictionary:
	var m := _mk()
	var reg: Array = RoomCreator.REGIONS["facade"]
	var c := Vector2((float(reg[0] + reg[2]) * 0.5) / float(RoomCreator.ATLAS), (float(reg[1]) + 0.55 * float(reg[3] - reg[1])) / float(RoomCreator.ATLAS))
	_slab(m, [Vector2(-0.14, -0.14), Vector2(0.14, -0.14), Vector2(0.14, 0.14), Vector2(-0.14, 0.14)], func(_p: Vector2) -> float: return 0.6, 0.6, func(_p: Vector2) -> Vector2: return c)
	return m


static func build(detail_png: PackedByteArray, wall_a_png: PackedByteArray, shell_png := PackedByteArray()) -> Dictionary:
	var out := {}
	if not shell_png.is_empty():
		for l in LENS:
			out["kit_bld_qp_%s" % l[0]] = [parapet_cover_mesh(float(l[1])), shell_png, 0.9, false]
		out["kit_bld_qpc"] = [parapet_corner_mesh(), shell_png, 0.9, false]
	for mat in MATS:
		var png := texture_png(mat)
		var rough := 0.45 if (mat == "mtl" or mat == "cop") else 0.9
		for l in LENS:
			var L: float = l[1]
			out["kit_bld_qs_%s_%s" % [l[0], mat]] = [strip_mesh(L), png, rough, false]
			out["kit_bld_qr_%s_%s" % [l[0], mat]] = [ridge_mesh(L), png, rough, false]
			for o in OVERHANGS:
				out["kit_bld_qe%s_%s_%s" % [o, l[0], mat]] = [eave_mesh(L, OVERHANGS[o]), png, rough, false]
				out["kit_bld_qu%s_%s_%s" % [o, l[0], mat]] = [upper_mesh(L, OVERHANGS[o]), png, rough, false]
		out["kit_bld_qtl_%s" % mat] = [hip_tri_mesh("l"), png, rough, false]
		out["kit_bld_qtr_%s" % mat] = [hip_tri_mesh("r"), png, rough, false]
		out["kit_bld_qh_%s" % mat] = [hip_cap_mesh(), png, rough, false]
		for o in OVERHANGS:
			out["kit_bld_qec%sl_%s" % [o, mat]] = [eave_corner_mesh(OVERHANGS[o], "l"), png, rough, false]
			out["kit_bld_qec%sr_%s" % [o, mat]] = [eave_corner_mesh(OVERHANGS[o], "r"), png, rough, false]
			for n in range(1, 9):
				out["kit_bld_qhc%s_%d_%s" % [o, n, mat]] = [hip_cap_long_mesh(n, OVERHANGS[o]), png, rough, false]
				out["kit_bld_qvl%s_%d_%s" % [o, n, mat]] = [valley_mesh(n, OVERHANGS[o]), png, rough, false]
		var pv := _preview_png(mat)
		for k in ["g", "h", "s"]:
			out["kit_bld_qpv_%s_%s" % [k, mat]] = [preview_mesh(k), pv, rough, false]
	out["kit_bld_qpv_f"] = [preview_mesh("f"), _preview_png(""), 0.9, false]
	for l in LENS:
		for o in OVERHANGS:
			out["kit_bld_qf%s_%s" % [o, l[0]]] = [fascia_mesh(float(l[1]), OVERHANGS[o]), detail_png, 0.8, false]
	out["kit_bld_qb"] = [rake_mesh(0.0, 1.0), detail_png, 0.8, false]
	out["kit_bld_qst"] = [stoop_mesh(), detail_png, 0.9, false]
	for o in OVERHANGS:
		out["kit_bld_qfc%sl" % o] = [fascia_corner_mesh(OVERHANGS[o], "l"), detail_png, 0.8, false]
		out["kit_bld_qfc%sr" % o] = [fascia_corner_mesh(OVERHANGS[o], "r"), detail_png, 0.8, false]
	for o in OVERHANGS:
		# Runs out to the fascia's front face so the two boards meet in a clean corner.
		out["kit_bld_qb%s" % o] = [rake_mesh(-float(OVERHANGS[o]) - 0.035, 0.0), detail_png, 0.8, false]
	for f in FINS + SHELL_FINS:
		var png := wall_a_png
		if f in SHELL_FINS:
			if shell_png.is_empty():
				continue
			png = shell_png
		for s in SPANS:
			out["kit_bld_qg_%d_%s" % [s, f]] = [gable_mesh(s, f), png, 0.85, false]
			out["kit_bld_qw_%d_%s" % [s, f]] = [shed_end_mesh(s, f, true), png, 0.85, false]
			out["kit_bld_qv_%d_%s" % [s, f]] = [shed_end_mesh(s, f, false), png, 0.85, false]
			for l in [["4", 4.0], ["2", 2.0], ["1", 1.0]]:
				out["kit_bld_qk_%d_%s_%s" % [s, l[0], f]] = [shed_high_mesh(s, l[1], f), png, 0.85, false]
	return out


static func generate_family(dir: String, atlases: Dictionary) -> Dictionary:
	var meshes := build(atlases["detail"], atlases["wall_a"], atlases.get("shell", PackedByteArray()))
	var written := PackedStringArray()
	var keys := meshes.keys()
	keys.sort()
	for nm in keys:
		var name_s := str(nm)
		if name_s.length() > 25:
			return {"ok": false, "models": written, "err": "Kit name exceeds 25 chars: %s" % name_s}
		var spec: Array = meshes[nm]
		var e := RoomCreator.write_glb(dir.path_join(name_s + ".glb"), spec[0], spec[1], name_s, float(spec[2]), false)
		if e != OK:
			return {"ok": false, "models": written, "err": "Could not write %s.glb (%s)" % [name_s, error_string(e)]}
		written.append(name_s)
	# Save the material textures beside the kit for the roof picker swatches.
	for mat in MATS:
		var p := dir.path_join("kit_roof_tex_%s.png" % mat)
		var f := FileAccess.open(p, FileAccess.WRITE)
		if f:
			f.store_buffer(texture_png(mat))
			f.close()
	return {"ok": true, "models": written, "err": ""}
