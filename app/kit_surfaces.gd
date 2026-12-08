## Procedural Interior Wallpapers (16 styles -> 32 panels), Ceiling Panels (8),
## and Flat-Roof / Floor Deck Panels (8) for TURF ("ext_surfaces" family).
class_name BuildKitSurfaces
extends RefCounted

const ATLAS := 1024
const CELL := 256
const INSET := 4
const INNER := 248

const WALLPAPER_STYLES := [
	"flr", "str", "dec", "bot",
	"geo", "pln", "blh", "nvy",
	"sge", "ter", "wnw", "wnd",
	"slt", "brk", "mrb", "til",
]

const CEIL_STYLES := [
	"tin", "wod", "wdd", "aco",
	"pls", "cnc", "slt", "str",
]

const ROOF_FLOOR_STYLES := [
	"grv", "mem", "pvr", "grs",
	"dck", "til", "chk", "hrg",
]


static func _region_4x4(idx: int) -> Array:
	var cx := (idx % 4) * CELL
	var cy := (idx / 4) * CELL
	return [cx, cy, cx + CELL, cy + CELL]


static func wallpaper_region(style: String) -> Array:
	return _region_4x4(maxi(0, WALLPAPER_STYLES.find(style)))


static func ceil_region(style: String) -> Array:
	return _region_4x4(maxi(0, CEIL_STYLES.find(style)))


static func roof_floor_region(style: String) -> Array:
	return _region_4x4(8 + maxi(0, ROOF_FLOOR_STYLES.find(style)))


static func _blit_toroidal(dst: Image, tile: Image, cx: int, cy: int) -> void:
	var tw := tile.get_width()
	var th := tile.get_height()
	for dy in CELL:
		var sy := (dy - INSET + th) % th
		for dx in CELL:
			var sx := (dx - INSET + tw) % tw
			dst.set_pixel(cx + dx, cy + dy, tile.get_pixel(sx, sy))


static func _wp_solid(col: Color, seed_val: int, sigma := 3.0) -> Image:
	var im := Image.create(INNER, INNER, false, Image.FORMAT_RGB8)
	im.fill(col)
	RoomCreator._add_noise(im, RoomCreator._noise_grid(INNER, INNER, sigma, seed_val, 1))
	return im


static func _wp_stripe(c1: Color, c2: Color, stripe_w: int, seed_val: int) -> Image:
	var im := Image.create(INNER, INNER, false, Image.FORMAT_RGB8)
	for x in INNER:
		var col := c1 if ((x / stripe_w) % 2 == 0) else c2
		for y in INNER:
			im.set_pixel(x, y, col)
	RoomCreator._add_noise(im, RoomCreator._noise_grid(INNER, INNER, 2.0, seed_val, 1))
	return im


static func _wp_damask(bg: Color, fg: Color, seed_val: int) -> Image:
	var im := Image.create(INNER, INNER, false, Image.FORMAT_RGB8)
	im.fill(bg)
	var step := 62
	for gy in range(0, INNER, step):
		for gx in range(0, INNER, step):
			var ox := (step / 2) if ((gy / step) % 2 == 1) else 0
			var cx := (gx + ox) % INNER
			var cy := gy + step / 2
			for dy in range(-18, 19):
				for dx in range(-14, 15):
					if absf(float(dx)) / 14.0 + absf(float(dy)) / 18.0 <= 0.95:
						var px := (cx + dx + INNER) % INNER
						var py := (cy + dy + INNER) % INNER
						if absf(float(dx)) + absf(float(dy)) > 10.0 or (absi(dx) <= 3 and absi(dy) <= 6):
							im.set_pixel(px, py, fg)
	RoomCreator._add_noise(im, RoomCreator._noise_grid(INNER, INNER, 2.5, seed_val, 1))
	return im


static func _wp_deco(bg: Color, gold: Color, seed_val: int) -> Image:
	var im := Image.create(INNER, INNER, false, Image.FORMAT_RGB8)
	im.fill(bg)
	var step := 62
	for gy in range(0, INNER, step):
		for gx in range(0, INNER, step):
			var ox := (step / 2) if ((gy / step) % 2 == 1) else 0
			var cx := (gx + ox) % INNER
			var cy := (gy + step - 4) % INNER
			for r in [16, 28]:
				for a_i in 36:
					var a := PI * float(a_i) / 35.0
					var px := (cx + int(roundf(cos(a) * float(r))) + INNER) % INNER
					var py := (cy - int(roundf(sin(a) * float(r))) + INNER) % INNER
					im.set_pixel(px, py, gold)
	RoomCreator._add_noise(im, RoomCreator._noise_grid(INNER, INNER, 2.0, seed_val, 1))
	return im


static func _wp_botanical(bg: Color, leaf: Color, accent: Color, seed_val: int) -> Image:
	var im := Image.create(INNER, INNER, false, Image.FORMAT_RGB8)
	im.fill(bg)
	var step := 62
	for gy in range(0, INNER, step):
		for gx in range(0, INNER, step):
			var cx := (gx + ((gy / step) % 2) * 31) % INNER
			var cy := (gy + 31) % INNER
			for i in range(-18, 19):
				var px := (cx + i + INNER) % INNER
				var py := (cy - absi(i) / 2 + INNER) % INNER
				im.set_pixel(px, py, leaf)
				im.set_pixel(px, (py + 2) % INNER, leaf)
			for dy in range(-5, 6):
				for dx in range(-5, 6):
					if dx * dx + dy * dy <= 20:
						im.set_pixel((cx + dx + INNER) % INNER, (cy + 10 + dy + INNER) % INNER, accent)
	RoomCreator._add_noise(im, RoomCreator._noise_grid(INNER, INNER, 2.5, seed_val, 1))
	return im


static func _wp_geo(bg: Color, c1: Color, c2: Color, seed_val: int) -> Image:
	var im := Image.create(INNER, INNER, false, Image.FORMAT_RGB8)
	im.fill(bg)
	var step := 62
	for y in INNER:
		for x in INNER:
			var lx := x % step
			var ly := y % step
			if absi(lx - step / 2) + absi(ly - step / 2) < 18:
				im.set_pixel(x, y, c1)
			elif absi(lx - step / 2) + absi(ly - step / 2) < 23:
				im.set_pixel(x, y, c2)
	RoomCreator._add_noise(im, RoomCreator._noise_grid(INNER, INNER, 2.0, seed_val, 1))
	return im


static func _wp_wainscot(upper: Color, lower: Color, rail: Color, seed_val: int) -> Image:
	var im := Image.create(INNER, INNER, false, Image.FORMAT_RGB8)
	for y in INNER:
		var col := upper if y < 146 else (rail if y < 154 else lower)
		for x in INNER:
			im.set_pixel(x, y, col)
	for x in range(8, INNER - 8, 62):
		RoomCreator._stroke_rect(im, x, 166, x + 46, INNER - 14, rail, 3)
	RoomCreator._add_noise(im, RoomCreator._noise_grid(INNER, INNER, 2.5, seed_val, 1))
	return im


static func _wp_marble(base: Color, vein: Color, seed_val: int) -> Image:
	var im := Image.create(INNER, INNER, false, Image.FORMAT_RGB8)
	im.fill(base)
	for y in INNER:
		for x in INNER:
			var v := sin(float(x) * 0.05 + float(y) * 0.035 + sin(float(y) * 0.08) * 1.8)
			if absf(v) < 0.14:
				im.set_pixel(x, y, base.lerp(vein, 0.55))
	RoomCreator._add_noise(im, RoomCreator._noise_grid(INNER, INNER, 2.5, seed_val, 1))
	return im


static func write_wallpaper_atlas(path: String) -> PackedByteArray:
	var im := Image.create(ATLAS, ATLAS, false, Image.FORMAT_RGB8)
	var tiles := {
		"flr": _wp_damask(Color8(232, 224, 210), Color8(186, 162, 134), 501),
		"str": _wp_stripe(Color8(46, 66, 98), Color8(236, 230, 218), 16, 502),
		"dec": _wp_deco(Color8(28, 78, 78), Color8(206, 174, 92), 503),
		"bot": _wp_botanical(Color8(238, 232, 218), Color8(56, 118, 74), Color8(224, 118, 128), 504),
		"geo": _wp_geo(Color8(232, 226, 216), Color8(212, 122, 76), Color8(62, 92, 114), 505),
		"pln": _wp_solid(Color8(238, 232, 218), 506, 3.5),
		"blh": _wp_solid(Color8(232, 192, 198), 507, 3.0),
		"nvy": _wp_solid(Color8(36, 50, 74), 508, 3.0),
		"sge": _wp_solid(Color8(136, 158, 134), 509, 3.5),
		"ter": _wp_solid(Color8(192, 112, 84), 510, 4.0),
		"wnw": _wp_wainscot(Color8(224, 220, 212), Color8(242, 240, 236), Color8(198, 194, 186), 511),
		"wnd": _wp_wainscot(Color8(236, 228, 212), Color8(138, 92, 56), Color8(102, 64, 36), 512),
		"slt": _wp_stripe(Color8(152, 106, 66), Color8(64, 42, 26), 12, 513),
		"brk": BuildKitExtTex._make_brick_tile(Color8(168, 86, 68), Color8(204, 196, 184), 514, 12),
		"mrb": _wp_marble(Color8(240, 238, 234), Color8(168, 172, 178), 515),
		"til": BuildKitExtTex._make_brick_tile(Color8(242, 242, 238), Color8(192, 194, 192), 516, 4),
	}
	for i in WALLPAPER_STYLES.size():
		var st: String = WALLPAPER_STYLES[i]
		_blit_toroidal(im, tiles[st], (i % 4) * CELL, (i / 4) * CELL)
	im.save_png(path)
	return im.save_png_to_buffer()


static func _make_checker_tile(c1: Color, c2: Color, cell: int, seed_val: int) -> Image:
	var im := Image.create(INNER, INNER, false, Image.FORMAT_RGB8)
	for y in INNER:
		for x in INNER:
			var col := c1 if (((x / cell) + (y / cell)) % 2 == 0) else c2
			im.set_pixel(x, y, col)
	RoomCreator._add_noise(im, RoomCreator._noise_grid(INNER, INNER, 2.0, seed_val, 1))
	return im


static func _make_grid_tile(bg: Color, line: Color, cell: int, seed_val: int) -> Image:
	var im := Image.create(INNER, INNER, false, Image.FORMAT_RGB8)
	im.fill(bg)
	for y in INNER:
		for x in INNER:
			if (x % cell) < 3 or (y % cell) < 3:
				im.set_pixel(x, y, line)
	RoomCreator._add_noise(im, RoomCreator._noise_grid(INNER, INNER, 3.0, seed_val, 1))
	return im


static func _make_tin_tile(base: Color, hi: Color, lo: Color, seed_val: int) -> Image:
	var im := Image.create(INNER, INNER, false, Image.FORMAT_RGB8)
	im.fill(base)
	var cell := 62
	for gy in range(0, INNER, cell):
		for gx in range(0, INNER, cell):
			RoomCreator._stroke_rect(im, gx + 2, gy + 2, gx + cell - 2, gy + cell - 2, hi, 2)
			RoomCreator._stroke_rect(im, gx + 10, gy + 10, gx + cell - 10, gy + cell - 10, lo, 2)
	RoomCreator._add_noise(im, RoomCreator._noise_grid(INNER, INNER, 2.0, seed_val, 1))
	return im


static func _make_star_ceiling(seed_val: int) -> Image:
	var im := Image.create(INNER, INNER, false, Image.FORMAT_RGB8)
	im.fill(Color8(18, 22, 36))
	var rnd := RandomNumberGenerator.new()
	rnd.seed = seed_val
	for i in 48:
		var x := rnd.randi_range(2, INNER - 3)
		var y := rnd.randi_range(2, INNER - 3)
		var b := rnd.randi_range(190, 255)
		im.set_pixel(x, y, Color8(b, b, 220))
	return im


static func write_ceil_atlas(path: String) -> PackedByteArray:
	var im := Image.create(ATLAS, ATLAS, false, Image.FORMAT_RGB8)
	var ceil_tiles := {
		"tin": _make_tin_tile(Color8(214, 214, 210), Color8(236, 236, 232), Color8(168, 168, 164), 601),
		"wod": _wp_stripe(Color8(168, 118, 74), Color8(142, 96, 56), 24, 602),
		"wdd": _wp_stripe(Color8(86, 56, 36), Color8(68, 42, 26), 24, 603),
		"aco": _make_grid_tile(Color8(232, 232, 228), Color8(178, 182, 186), 62, 604),
		"pls": _make_tin_tile(Color8(240, 236, 228), Color8(250, 248, 244), Color8(204, 198, 188), 605),
		"cnc": BuildKitExtTex._make_concrete_tile(Color8(154, 156, 158), Color8(116, 118, 120), 606, false),
		"slt": _wp_stripe(Color8(146, 100, 62), Color8(48, 34, 24), 12, 607),
		"str": _make_star_ceiling(608),
	}
	for i in CEIL_STYLES.size():
		var st: String = CEIL_STYLES[i]
		_blit_toroidal(im, ceil_tiles[st], (i % 4) * CELL, (i / 4) * CELL)

	var rf_tiles := {
		"grv": _wp_solid(Color8(112, 110, 106), 609, 14.0),
		"mem": _wp_solid(Color8(228, 230, 232), 610, 3.0),
		"pvr": _make_grid_tile(Color8(182, 178, 170), Color8(128, 124, 118), 62, 611),
		"grs": _wp_solid(Color8(68, 134, 64), 612, 11.0),
		"dck": _wp_stripe(Color8(144, 96, 58), Color8(94, 58, 34), 20, 613),
		"til": _make_grid_tile(Color8(184, 102, 70), Color8(138, 76, 52), 48, 614),
		"chk": _make_checker_tile(Color8(236, 234, 228), Color8(36, 38, 42), 31, 615),
		"hrg": _make_checker_tile(Color8(176, 128, 78), Color8(148, 104, 60), 24, 616),
	}
	for i in ROOF_FLOOR_STYLES.size():
		var st: String = ROOF_FLOOR_STYLES[i]
		var idx: int = 8 + i
		_blit_toroidal(im, rf_tiles[st], (idx % 4) * CELL, (idx / 4) * CELL)

	im.save_png(path)
	return im.save_png_to_buffer()


static func _panel_y(L: float, H: float, reg: Array) -> Dictionary:
	var hx := L * 0.5
	return RoomCreator.merge_meshes([
		BuildKitExtTex.tiled_face("-y", -hx, hx, -0.03, 0.0, 0.0, H, reg),
		BuildKitExtTex.ext_box(-hx, hx, -0.03, 0.0, 0.0, H, {
			"+y": [reg, null], "-x": [reg, null], "+x": [reg, null], "+z": [reg, null], "-z": [reg, null],
		}),
	])


static func _panel_z(S: float, z0: float, z1: float, face: String, reg: Array) -> Dictionary:
	var hs := S * 0.5
	var opp := "+z" if face == "-z" else "-z"
	var faces := {"-x": [reg, null], "+x": [reg, null], "-y": [reg, null], "+y": [reg, null]}
	faces[opp] = [reg, null]
	return RoomCreator.merge_meshes([
		BuildKitExtTex.tiled_face(face, -hs, hs, -hs, hs, z0, z1, reg),
		BuildKitExtTex.ext_box(-hs, hs, -hs, hs, z0, z1, faces),
	])


static func all_models() -> PackedStringArray:
	var out := PackedStringArray()
	for st in WALLPAPER_STYLES:
		out.append("kit_x_wp_2_%s" % st)
		out.append("kit_x_wp_4_%s" % st)
		out.append("kit_x_wp4_%s" % st)
	for st in CEIL_STYLES:
		out.append("kit_x_clg_4_%s" % st)
	for st in ROOF_FLOOR_STYLES:
		out.append("kit_x_rfp_4_%s" % st)
	return out


static func generate_family(dir: String, force := false) -> Dictionary:
	var wp_path := dir.path_join("kit_int_wall_d.png")
	var cl_path := dir.path_join("kit_surf_ceil_d.png")
	var wp_png := FileAccess.get_file_as_bytes(wp_path) if (not force and FileAccess.file_exists(wp_path)) else PackedByteArray()
	if wp_png.is_empty():
		wp_png = write_wallpaper_atlas(wp_path)
	var cl_png := FileAccess.get_file_as_bytes(cl_path) if (not force and FileAccess.file_exists(cl_path)) else PackedByteArray()
	if cl_png.is_empty():
		cl_png = write_ceil_atlas(cl_path)

	var written := PackedStringArray()
	for st in WALLPAPER_STYLES:
		var reg := wallpaper_region(st)
		for w in [2, 4]:
			var nm := "kit_x_wp_%d_%s" % [w, st]
			var e := RoomCreator.write_glb(dir.path_join(nm + ".glb"), _panel_y(float(w), 3.0, reg), wp_png, nm, 0.85, false)
			if e != OK:
				return {"ok": false, "models": written, "err": "Could not write %s.glb (%s)" % [nm, error_string(e)]}
			written.append(nm)
		var nm4 := "kit_x_wp4_%s" % st
		var e4 := RoomCreator.write_glb(dir.path_join(nm4 + ".glb"), _panel_y(4.0, 4.0, reg), wp_png, nm4, 0.85, false)
		if e4 != OK:
			return {"ok": false, "models": written, "err": "Could not write %s.glb (%s)" % [nm4, error_string(e4)]}
		written.append(nm4)
	for st in CEIL_STYLES:
		var nm := "kit_x_clg_4_%s" % st
		var e := RoomCreator.write_glb(dir.path_join(nm + ".glb"), _panel_z(4.0, -0.04, 0.0, "-z", ceil_region(st)), cl_png, nm, 0.85, false)
		if e != OK:
			return {"ok": false, "models": written, "err": "Could not write %s.glb (%s)" % [nm, error_string(e)]}
		written.append(nm)
	for st in ROOF_FLOOR_STYLES:
		var nm := "kit_x_rfp_4_%s" % st
		var e := RoomCreator.write_glb(dir.path_join(nm + ".glb"), _panel_z(4.0, 0.0, 0.04, "+z", roof_floor_region(st)), cl_png, nm, 0.85, false)
		if e != OK:
			return {"ok": false, "models": written, "err": "Could not write %s.glb (%s)" % [nm, error_string(e)]}
		written.append(nm)
	return {"ok": true, "models": written, "err": ""}
