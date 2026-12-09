## Procedural Exterior Atlases (5x 1024x1024) and UV/Mesh Helpers for Wave B Exterior Kit.
## Generates:
##   - kit_ext_wall_a_d.png (RGB8): 12 Wave-1 1m x 1m seamless wall styles with 4px toroidal bleed
##   - kit_ext_wall_b_d.png (RGB8): 10 Wave-2 seamless wall styles + 2 Vice-City murals (mur1, mur2)
##   - kit_ext_detail_d.png (RGB8): window frames, dark glass, trims, shutters, awnings, decks, roofs, metals
##   - kit_ext_sign_d.png   (RGB8): neon, channel letters, painted, deco stripes, posters, plaques, numbers
##   - kit_ext_alpha_d.png  (RGBA8): crisp alpha-cutout graffiti, cracks, leaks, grime, stencils, deco panes
class_name BuildKitExtTex
extends RefCounted

const ATLAS := 1024
const INSET := 4
const WALL_CELL := 256
const WALL_INNER := 248 # 256 - 2 * 4px toroidal bleed
const GRID_CELL := 128

const WALL_A_STYLES := [
	"plsc", "plsw", "plsp", "plsm",
	"plsb", "brkr", "brkw", "brkd",
	"conc", "stuc", "sidw", "metl",
]

const WALL_B_STYLES := [
	"stnb", "tilm", "cglb", "cglg",
	"plsd", "brkg", "stnw", "conp",
	"bloc", "metr",
]

## Sculpted cladding. Cells are the two free corners of the wall B atlas, under the murals.
const PROFILE_STYLES := ["wave", "chev"]
const PROFILE_REGIONS := {
	"wave": [512, 768, 768, 1024],
	"chev": [768, 768, 1024, 1024],
}

const WALL_C_STYLES := [
	"terc", "sage", "ochr", "brky",
	"brkt", "stnc", "stns", "trvt",
	"wood", "wdhr", "wddk", "tile",
	"tlgr", "copr", "cglk", "brtl",
]

const MURALS := {
	"mur1": [512, 512, 1024, 768],
	"mur2": [0, 768, 512, 1024],
}

const DETAIL_KEYS := [
	"frm_wht", "frm_blk", "frm_wod", "glass",
	"trm_stn", "trm_wht", "trm_drk", "trm_ter",
	"sht_grn", "sht_blu", "sht_wht", "sht_blk",
	"awn_red", "awn_grn", "awn_blu", "awn_blk",
	"awn_wht", "awn_rws", "awn_gws", "awn_bws",
	"dec_cnc", "dec_tle", "dec_wod", "dec_rbr",
	"mtl_irn", "mtl_stl", "mtl_cbl", "mtl_rib",
	"rof_ter", "rof_shg", "rof_mtl", "plt_sol",
	"plt_fol", "rof_slt", "rof_cop", "rof_thc",
]

const SIGN_KEYS := [
	"neo_pnk", "neo_cyn", "neo_yel", "neo_grn", "neo_org", "neo_wht",
	"chn_red", "chn_wht", "chn_blu", "chn_ret",
	"pnt_blk", "pnt_wht", "pnt_red", "pnt_gld",
	"str_pnk", "str_cyn", "str_yel", "str_mnt", "str_cor", "str_wht",
	"pst_1", "pst_2", "pst_3", "pst_4", "pst_5", "pst_6", "pst_7", "pst_8",
	"plq_1", "plq_2", "plq_3",
	"sgn_opn", "sgn_cls", "sgn_npk", "sgn_arr",
	"num_0", "num_1", "num_2", "num_3", "num_4",
	"num_5", "num_6", "num_7", "num_8", "num_9",
	"bkb_blk", "bkb_wht", "bkb_red", "bkb_blu",
]

const ALPHA_KEYS := [
	"g01", "g02", "g03", "g04", "g05", "g06",
	"g07", "g08", "g09", "g10", "g11", "g12",
	"cr1", "cr2", "cr3", "cr4",
	"lk1", "lk2", "lk3", "lk4",
	"gm1", "gm2", "gm3",
	"st1", "st2", "st3", "st4",
	"pan_sgl", "pan_tal", "pan_prt", "pan_par", "pan_bnd", "pan_shp", "pan_dor",
]


# ---------------------------------------------------------------- region lookup
static func wall_a_region(style: String) -> Array:
	var idx := WALL_A_STYLES.find(style)
	if idx < 0:
		idx = 0
	var cx := (idx % 4) * WALL_CELL
	var cy := (idx / 4) * WALL_CELL
	return [cx, cy, cx + WALL_CELL, cy + WALL_CELL]


static func is_profile(style: String) -> bool:
	return PROFILE_STYLES.has(style)


static func wall_b_region(style: String) -> Array:
	if PROFILE_REGIONS.has(style):
		return PROFILE_REGIONS[style]
	if MURALS.has(style):
		return MURALS[style]
	var idx := WALL_B_STYLES.find(style)
	if idx < 0:
		idx = 0
	var cx := (idx % 4) * WALL_CELL
	var cy := (idx / 4) * WALL_CELL
	return [cx, cy, cx + WALL_CELL, cy + WALL_CELL]


static func wall_c_region(style: String) -> Array:
	var idx := WALL_C_STYLES.find(style)
	if idx < 0:
		idx = 0
	var cx := (idx % 4) * WALL_CELL
	var cy := (idx / 4) * WALL_CELL
	return [cx, cy, cx + WALL_CELL, cy + WALL_CELL]


static func is_wall_a(style: String) -> bool:
	return WALL_A_STYLES.has(style)


static func is_wall_c(style: String) -> bool:
	return WALL_C_STYLES.has(style)


static func is_mural(style: String) -> bool:
	return MURALS.has(style)


static func all_wall_styles() -> PackedStringArray:
	var out := PackedStringArray()
	for s in WALL_A_STYLES:
		out.append(s)
	for s in WALL_B_STYLES:
		out.append(s)
	for s in WALL_C_STYLES:
		out.append(s)
	for s in PROFILE_STYLES:
		out.append(s)
	return out


static func _grid_region(keys: Array, key: String) -> Array:
	var idx := keys.find(key)
	if idx < 0:
		idx = 0
	var cx := (idx % 8) * GRID_CELL
	var cy := (idx / 8) * GRID_CELL
	return [cx, cy, cx + GRID_CELL, cy + GRID_CELL]


static func detail_region(key: String) -> Array:
	return _grid_region(DETAIL_KEYS, key)


static func sign_region(key: String) -> Array:
	return _grid_region(SIGN_KEYS, key)


static func alpha_region(key: String) -> Array:
	return _grid_region(ALPHA_KEYS, key)


# ---------------------------------------------------------------- mesh / UV helpers
static func _uv_in_region(u: float, v: float, reg: Array, atlas_size := ATLAS, inset := INSET) -> Vector2:
	var rx0 := float(int(reg[0]) + inset)
	var ry0 := float(int(reg[1]) + inset)
	var rx1 := float(int(reg[2]) - inset)
	var ry1 := float(int(reg[3]) - inset)
	return Vector2(
		(rx0 + clampf(u, 0.0, 1.0) * (rx1 - rx0)) / float(atlas_size),
		(ry0 + clampf(v, 0.0, 1.0) * (ry1 - ry0)) / float(atlas_size)
	)


static func ext_box(x0: float, x1: float, y0: float, y1: float, z0: float, z1: float, faces: Dictionary, atlas_size := ATLAS, inset := INSET) -> Dictionary:
	var pos := PackedVector3Array()
	var nrm := PackedVector3Array()
	var uv := PackedVector2Array()
	var idx := PackedInt32Array()
	for fname in ["+z", "-z", "-y", "+y", "-x", "+x"]:
		var spec = faces.get(fname)
		if spec == null:
			continue
		var reg: Array = spec[0]
		var frame = spec[1]
		var f := RoomCreator._face_quad(fname, x0, x1, y0, y1, z0, z1)
		var n: Vector3 = f[0]
		var quad: Array = f[1]
		var ua := int(f[2])
		var va := int(f[3])
		var lo := Vector3(INF, INF, INF)
		var hi := Vector3(-INF, -INF, -INF)
		for c in quad:
			lo = lo.min(c)
			hi = hi.max(c)
		if frame != null:
			lo = frame[0]
			hi = frame[1]
		var base := pos.size()
		for c in quad:
			var u := clampf((c[ua] - lo[ua]) / maxf(hi[ua] - lo[ua], 1e-6), 0.0, 1.0)
			var v := clampf(1.0 - (c[va] - lo[va]) / maxf(hi[va] - lo[va], 1e-6), 0.0, 1.0)
			pos.append(c)
			nrm.append(n)
			uv.append(_uv_in_region(u, v, reg, atlas_size, inset))
		idx.append_array([base, base + 1, base + 2, base, base + 2, base + 3])
	return {"pos": pos, "nrm": nrm, "uv": uv, "idx": idx}


static func ext_box_all(x0: float, x1: float, y0: float, y1: float, z0: float, z1: float, reg: Array, top_reg: Variant = null) -> Dictionary:
	var tr: Array = top_reg if top_reg != null else reg
	return ext_box(x0, x1, y0, y1, z0, z1, {
		"+z": [tr, null], "-z": [reg, null],
		"-y": [reg, null], "+y": [reg, null],
		"-x": [reg, null], "+x": [reg, null],
	})


## Emits 1m x 1m tiled quads with proportionally cropped last row/col UVs for an axis-aligned face.
static func tiled_face(fname: String, x0: float, x1: float, y0: float, y1: float, z0: float, z1: float, reg: Array, tile_m := 1.0, atlas_size := ATLAS, inset := INSET) -> Dictionary:
	var pos := PackedVector3Array()
	var nrm := PackedVector3Array()
	var uv := PackedVector2Array()
	var idx := PackedInt32Array()
	var rx0 := float(int(reg[0]) + inset)
	var ry0 := float(int(reg[1]) + inset)
	var rx1 := float(int(reg[2]) - inset)
	var ry1 := float(int(reg[3]) - inset)

	var emit_quad := func(q: Array, n: Vector3, u_max: float, v_min: float) -> void:
		var base := pos.size()
		pos.append(q[0])
		pos.append(q[1])
		pos.append(q[2])
		pos.append(q[3])
		nrm.append_array([n, n, n, n])
		uv.append(Vector2((rx0 + 0.0 * (rx1 - rx0)) / float(atlas_size), (ry0 + 1.0 * (ry1 - ry0)) / float(atlas_size)))
		uv.append(Vector2((rx0 + u_max * (rx1 - rx0)) / float(atlas_size), (ry0 + 1.0 * (ry1 - ry0)) / float(atlas_size)))
		uv.append(Vector2((rx0 + u_max * (rx1 - rx0)) / float(atlas_size), (ry0 + v_min * (ry1 - ry0)) / float(atlas_size)))
		uv.append(Vector2((rx0 + 0.0 * (rx1 - rx0)) / float(atlas_size), (ry0 + v_min * (ry1 - ry0)) / float(atlas_size)))
		idx.append_array([base, base + 1, base + 2, base, base + 2, base + 3])

	if fname == "-y" or fname == "+y":
		var n := Vector3(0.0, -1.0, 0.0) if fname == "-y" else Vector3(0.0, 1.0, 0.0)
		var yv := y0 if fname == "-y" else y1
		var z := z0
		while z < z1 - 1e-5:
			var zb := minf(z + tile_m, z1)
			var dz := zb - z
			var v_min := 1.0 - clampf(dz / tile_m, 0.0, 1.0)
			var x := x0
			while x < x1 - 1e-5:
				var xb := minf(x + tile_m, x1)
				var dx := xb - x
				var u_max := clampf(dx / tile_m, 0.0, 1.0)
				if fname == "-y":
					emit_quad.call([Vector3(x, yv, z), Vector3(xb, yv, z), Vector3(xb, yv, zb), Vector3(x, yv, zb)], n, u_max, v_min)
				else:
					emit_quad.call([Vector3(xb, yv, z), Vector3(x, yv, z), Vector3(x, yv, zb), Vector3(xb, yv, zb)], n, u_max, v_min)
				x = xb
			z = zb
	elif fname == "-x" or fname == "+x":
		var n := Vector3(-1.0, 0.0, 0.0) if fname == "-x" else Vector3(1.0, 0.0, 0.0)
		var xv := x0 if fname == "-x" else x1
		var z := z0
		while z < z1 - 1e-5:
			var zb := minf(z + tile_m, z1)
			var dz := zb - z
			var v_min := 1.0 - clampf(dz / tile_m, 0.0, 1.0)
			var y := y0
			while y < y1 - 1e-5:
				var yb := minf(y + tile_m, y1)
				var dy := yb - y
				var u_max := clampf(dy / tile_m, 0.0, 1.0)
				if fname == "-x":
					emit_quad.call([Vector3(xv, yb, z), Vector3(xv, y, z), Vector3(xv, y, zb), Vector3(xv, yb, zb)], n, u_max, v_min)
				else:
					emit_quad.call([Vector3(xv, y, z), Vector3(xv, yb, z), Vector3(xv, yb, zb), Vector3(xv, y, zb)], n, u_max, v_min)
				y = yb
			z = zb
	elif fname == "+z" or fname == "-z":
		var n := Vector3(0.0, 0.0, 1.0) if fname == "+z" else Vector3(0.0, 0.0, -1.0)
		var zv := z1 if fname == "+z" else z0
		var y := y0
		while y < y1 - 1e-5:
			var yb := minf(y + tile_m, y1)
			var dy := yb - y
			var v_min := 1.0 - clampf(dy / tile_m, 0.0, 1.0)
			var x := x0
			while x < x1 - 1e-5:
				var xb := minf(x + tile_m, x1)
				var dx := xb - x
				var u_max := clampf(dx / tile_m, 0.0, 1.0)
				if fname == "+z":
					emit_quad.call([Vector3(x, y, zv), Vector3(xb, y, zv), Vector3(xb, yb, zv), Vector3(x, yb, zv)], n, u_max, v_min)
				else:
					emit_quad.call([Vector3(x, yb, zv), Vector3(xb, yb, zv), Vector3(xb, y, zv), Vector3(x, y, zv)], n, u_max, v_min)
				x = xb
			y = yb
	return {"pos": pos, "nrm": nrm, "uv": uv, "idx": idx}


# ---------------------------------------------------------------- toroidal wrap & pixel helpers
static func _blit_toroidal(dst: Image, tile: Image, cx: int, cy: int) -> void:
	var tw := tile.get_width()
	var th := tile.get_height()
	for dy in WALL_CELL:
		var sy := (dy - INSET + th) % th
		for dx in WALL_CELL:
			var sx := (dx - INSET + tw) % tw
			dst.set_pixel(cx + dx, cy + dy, tile.get_pixel(sx, sy))


static func _add_seamless_noise(im: Image, sigma: float, seed_val: int) -> void:
	var w := im.get_width()
	var h := im.get_height()
	var n := RoomCreator._noise_grid(w, h, sigma, seed_val, 1)
	RoomCreator._add_noise(im, n)


static func _make_brick_tile(base: Color, mortar: Color, seed_val: int, vary := 14) -> Image:
	var w := WALL_INNER
	var h := WALL_INNER
	var im := Image.create(w, h, false, Image.FORMAT_RGB8)
	im.fill(mortar)
	var rnd := RandomNumberGenerator.new()
	rnd.seed = seed_val
	var rows := 8 # 248 / 8 = 31px per course
	var cols := 4 # 248 / 4 = 62px per brick
	var rh := w / rows
	var cw := w / cols
	for r in rows:
		var y0 := r * rh + 1
		var y1 := (r + 1) * rh - 2
		var off := (cw / 2) if (r % 2 == 1) else 0
		for c in cols + 1:
			var bx0 := (c * cw + off) % w
			var tone := rnd.randi_range(-vary, vary)
			var col := Color(
				clampf(base.r + float(tone) / 255.0, 0.0, 1.0),
				clampf(base.g + float(tone) / 255.0 * 0.8, 0.0, 1.0),
				clampf(base.b + float(tone) / 255.0 * 0.6, 0.0, 1.0)
			)
			for px in range(2, cw - 1):
				var x := (bx0 + px) % w
				im.fill_rect(Rect2i(x, y0, 1, y1 - y0), col)
	_add_seamless_noise(im, 4.0, seed_val + 1)
	return im


static func _make_plaster_tile(base: Color, seed_val: int, sigma := 5.0) -> Image:
	var w := WALL_INNER
	var im := Image.create(w, w, false, Image.FORMAT_RGB8)
	im.fill(base)
	_add_seamless_noise(im, sigma, seed_val)
	return im


static func _make_concrete_tile(base: Color, seam: Color, seed_val: int, panels := false) -> Image:
	var w := WALL_INNER
	var im := Image.create(w, w, false, Image.FORMAT_RGB8)
	im.fill(base)
	if panels:
		var step := w / 2 # 124
		for y in [0, step]:
			im.fill_rect(Rect2i(0, y, w, 2), seam)
			for x in [0, step]:
				im.fill_rect(Rect2i(x, y, 2, step), seam)
				for rx in [x + 12, x + step - 14]:
					for ry in [y + 12, y + step - 14]:
						im.fill_rect(Rect2i(rx, ry, 4, 4), seam)
	else:
		im.fill_rect(Rect2i(0, 0, w, 2), seam)
		im.fill_rect(Rect2i(0, w / 2, w, 2), seam)
	_add_seamless_noise(im, 5.5, seed_val)
	return im


static func _make_siding_tile(base: Color, shadow: Color, seed_val: int) -> Image:
	var w := WALL_INNER
	var im := Image.create(w, w, false, Image.FORMAT_RGB8)
	im.fill(base)
	var rows := 8
	var rh := w / rows
	for r in rows:
		var y := r * rh
		im.fill_rect(Rect2i(0, y, w, 3), shadow)
		im.fill_rect(Rect2i(0, y + 3, w, 2), base.lightened(0.12))
	_add_seamless_noise(im, 3.0, seed_val)
	return im


static func _make_wave_tile() -> Image:
	var w := WALL_INNER
	var im := Image.create(w, w, false, Image.FORMAT_RGB8)
	var cream := Color8(236, 228, 214)
	im.fill(cream)
	for y in w:
		var s := sin(TAU * float(y) / (float(w) / 4.0))
		var c := cream.lightened(0.10 * s)
		im.fill_rect(Rect2i(0, y, w, 1), c)
	_add_seamless_noise(im, 2.2, 301)
	return im


static func _make_chev_tile() -> Image:
	var w := WALL_INNER
	var im := Image.create(w, w, false, Image.FORMAT_RGB8)
	im.fill(Color8(214, 196, 162))
	var board_a := Color8(240, 224, 190)
	var board_b := Color8(224, 206, 168)
	var gap := Color8(168, 148, 112)
	var span := 28
	for y in w:
		for x in w:
			var d := int(floor(float(x + y) / float(span)))
			var along := (x + y) % span
			im.set_pixel(x, y, gap if along < 3 else (board_a if d % 2 == 0 else board_b))
	_add_seamless_noise(im, 1.6, 302)
	return im


static func _make_metal_tile(base: Color, rib: Color, seed_val: int, horiz := false) -> Image:
	var w := WALL_INNER
	var im := Image.create(w, w, false, Image.FORMAT_RGB8)
	im.fill(base)
	var count := 8
	var step := w / count
	for i in count:
		var p := i * step
		if horiz:
			im.fill_rect(Rect2i(0, p, w, 5), rib)
			im.fill_rect(Rect2i(0, p + 5, w, 3), base.lightened(0.14))
		else:
			im.fill_rect(Rect2i(p, 0, 5, w), rib)
			im.fill_rect(Rect2i(p + 5, 0, 3, w), base.lightened(0.14))
	_add_seamless_noise(im, 2.5, seed_val)
	return im


static func _make_stone_tile(base: Color, mortar: Color, seed_val: int, large := false) -> Image:
	var w := WALL_INNER
	var im := Image.create(w, w, false, Image.FORMAT_RGB8)
	im.fill(mortar)
	var rnd := RandomNumberGenerator.new()
	rnd.seed = seed_val
	var rows := 4 if large else 8
	var cols := 2 if large else 4
	var rh := w / rows
	var cw := w / cols
	for r in rows:
		var y0 := r * rh + 2
		var y1 := (r + 1) * rh - 2
		var off := (cw / 2) if (r % 2 == 1) else 0
		for c in cols + 1:
			var bx0 := (c * cw + off) % w
			var tone := rnd.randf_range(-0.07, 0.07)
			var col := Color(clampf(base.r + tone, 0.0, 1.0), clampf(base.g + tone, 0.0, 1.0), clampf(base.b + tone, 0.0, 1.0))
			for px in range(2, cw - 2):
				var x := (bx0 + px) % w
				im.fill_rect(Rect2i(x, y0, 1, y1 - y0), col)
	_add_seamless_noise(im, 5.0, seed_val + 3)
	return im


static func _make_tile_mosaic(base: Color, grout: Color, seed_val: int) -> Image:
	var w := WALL_INNER
	var im := Image.create(w, w, false, Image.FORMAT_RGB8)
	im.fill(grout)
	var rnd := RandomNumberGenerator.new()
	rnd.seed = seed_val
	var n := 8
	var s := w / n
	for r in n:
		for c in n:
			var t := rnd.randf_range(-0.06, 0.08)
			var col := Color(clampf(base.r + t * 0.5, 0.0, 1.0), clampf(base.g + t, 0.0, 1.0), clampf(base.b + t, 0.0, 1.0))
			im.fill_rect(Rect2i(c * s + 1, r * s + 1, s - 2, s - 2), col)
	_add_seamless_noise(im, 2.0, seed_val + 5)
	return im


static func _make_curtain_glass(base: Color, mullion: Color, seed_val: int) -> Image:
	var w := WALL_INNER
	var im := Image.create(w, w, false, Image.FORMAT_RGB8)
	for y in w:
		var t := float(y) / float(w)
		var c := base.lerp(base.lightened(0.22), 1.0 - t)
		im.fill_rect(Rect2i(0, y, w, 1), c)
	# Subtle diagonal reflection streak
	for i in w:
		var x := (i * 2) % w
		var y := i
		im.fill_rect(Rect2i(x, y, mini(14, w - x), 1), base.lightened(0.32))
	var step := w / 2
	for p in [0, step]:
		im.fill_rect(Rect2i(p, 0, 4, w), mullion)
		im.fill_rect(Rect2i(0, p, w, 4), mullion)
	_add_seamless_noise(im, 1.5, seed_val)
	return im


# ---------------------------------------------------------------- murals (512x256)
static func _make_mural_palm_sunset(w := 512, h := 256) -> Image:
	var im := Image.create(w, h, false, Image.FORMAT_RGB8)
	# Sunset sky gradient
	var c_top := Color8(48, 22, 92)
	var c_mid := Color8(232, 68, 128)
	var c_low := Color8(255, 196, 64)
	for y in h:
		var t := float(y) / float(h)
		var c := c_top.lerp(c_mid, t * 2.0) if t < 0.5 else c_mid.lerp(c_low, (t - 0.5) * 2.0)
		im.fill_rect(Rect2i(0, y, w, 1), c)
	# Striped synthwave sun
	var sx := w / 2
	var sy := int(h * 0.55)
	var sr := 74
	for y in range(sy - sr, sy + sr):
		if y < 0 or y >= h:
			continue
		if y > sy + 8 and ((y / 8) % 2 == 0):
			continue
		var dy := float(y - sy)
		var dx := int(sqrt(maxf(0.0, float(sr * sr) - dy * dy)))
		var sun_c := Color8(255, 224, 96).lerp(Color8(255, 72, 132), float(y - (sy - sr)) / float(sr * 2))
		im.fill_rect(Rect2i(maxi(0, sx - dx), y, mini(w, sx + dx) - maxi(0, sx - dx), 1), sun_c)
	# Horizon water & palms silhouettes
	im.fill_rect(Rect2i(0, int(h * 0.78), w, h - int(h * 0.78)), Color8(24, 16, 48))
	var palm_col := Color8(18, 12, 34)
	for px_v in [110, 400]:
		var px: int = px_v
		for y in range(90, h):
			var sway := int(sin(float(y) * 0.03) * 8.0)
			im.fill_rect(Rect2i(px + sway - 4, y, 8, 1), palm_col)
		for a_idx in 7:
			var ang := -PI * 0.9 + float(a_idx) * (PI * 0.8 / 6.0)
			for r in 58:
				var fx := px + int(cos(ang) * float(r))
				var fy := 92 + int(sin(ang) * float(r) * 0.45 + float(r * r) * 0.008)
				if fx >= 0 and fx < w - 4 and fy >= 0 and fy < h - 4:
					im.fill_rect(Rect2i(fx, fy, 4, 4), palm_col)
	return im


static func _make_mural_art_deco(w := 512, h := 256) -> Image:
	var im := Image.create(w, h, false, Image.FORMAT_RGB8)
	im.fill(Color8(18, 22, 42))
	var pnk := Color8(255, 64, 168)
	var cyn := Color8(48, 232, 244)
	var gld := Color8(244, 198, 72)
	# Sunburst rays from bottom centre
	var cx := w / 2
	var cy := h
	for y in h:
		for x in w:
			var ang := atan2(float(cy - y), float(x - cx))
			var sector := int(floorf(ang / (PI / 14.0)))
			if sector % 2 == 0 and ((x + y) % 3 != 0):
				im.set_pixel(x, y, Color8(32, 38, 72))
	# Concentric deco arches
	for rad in [180, 145, 110, 75]:
		var col := pnk if rad == 180 else (cyn if rad == 145 else (gld if rad == 110 else pnk))
		for a_i in 360:
			var a := PI * float(a_i) / 360.0
			var px := cx + int(cos(a) * float(rad))
			var py := cy - int(sin(a) * float(rad))
			if px >= 2 and px < w - 2 and py >= 2 and py < h - 2:
				im.fill_rect(Rect2i(px - 2, py - 2, 5, 5), col)
	# Chevron borders
	for x in range(16, w - 16, 32):
		im.fill_rect(Rect2i(x, 14, 18, 4), gld)
		im.fill_rect(Rect2i(x + 8, 24, 18, 4), cyn)
	return im


# ---------------------------------------------------------------- atlas writers
static func write_wall_a_atlas(path: String) -> PackedByteArray:
	var im := Image.create(ATLAS, ATLAS, false, Image.FORMAT_RGB8)
	var tiles := {
		"plsc": _make_plaster_tile(Color8(236, 226, 206), 101, 4.5),
		"plsw": _make_plaster_tile(Color8(244, 242, 236), 102, 3.5),
		"plsp": _make_plaster_tile(Color8(242, 198, 204), 103, 4.0),
		"plsm": _make_plaster_tile(Color8(192, 228, 214), 104, 4.0),
		"plsb": _make_plaster_tile(Color8(184, 212, 232), 105, 4.0),
		"brkr": _make_brick_tile(Color8(156, 74, 56), Color8(204, 196, 184), 106, 16),
		"brkw": _make_brick_tile(Color8(232, 228, 220), Color8(206, 202, 194), 107, 10),
		"brkd": _make_brick_tile(Color8(84, 62, 58), Color8(138, 130, 122), 108, 12),
		"conc": _make_concrete_tile(Color8(168, 166, 160), Color8(136, 134, 128), 109, false),
		"stuc": _make_plaster_tile(Color8(218, 194, 158), 110, 9.0),
		"sidw": _make_siding_tile(Color8(236, 234, 226), Color8(184, 182, 174), 111),
		"metl": _make_metal_tile(Color8(142, 148, 156), Color8(102, 108, 118), 112, false),
	}
	for i in WALL_A_STYLES.size():
		var st: String = WALL_A_STYLES[i]
		_blit_toroidal(im, tiles[st], (i % 4) * WALL_CELL, (i / 4) * WALL_CELL)
	im.save_png(path)
	return im.save_png_to_buffer()


static func write_wall_b_atlas(path: String) -> PackedByteArray:
	var im := Image.create(ATLAS, ATLAS, false, Image.FORMAT_RGB8)
	var tiles := {
		"stnb": _make_stone_tile(Color8(188, 178, 156), Color8(142, 134, 118), 201, false),
		"tilm": _make_tile_mosaic(Color8(68, 168, 172), Color8(212, 224, 222), 202),
		"cglb": _make_curtain_glass(Color8(32, 68, 104), Color8(38, 42, 48), 203),
		"cglg": _make_curtain_glass(Color8(34, 82, 74), Color8(38, 42, 48), 204),
		"plsd": _make_plaster_tile(Color8(74, 78, 84), 205, 5.0),
		"brkg": _make_brick_tile(Color8(122, 126, 130), Color8(168, 170, 172), 206, 12),
		"stnw": _make_stone_tile(Color8(226, 222, 214), Color8(178, 174, 166), 207, true),
		"conp": _make_concrete_tile(Color8(176, 178, 176), Color8(122, 124, 124), 208, true),
		"bloc": _make_brick_tile(Color8(148, 146, 140), Color8(116, 114, 108), 209, 8),
		"metr": _make_metal_tile(Color8(112, 116, 124), Color8(72, 76, 84), 210, true),
	}
	for i in WALL_B_STYLES.size():
		var st: String = WALL_B_STYLES[i]
		_blit_toroidal(im, tiles[st], (i % 4) * WALL_CELL, (i / 4) * WALL_CELL)
	var m1 := _make_mural_palm_sunset(512, 256)
	var m2 := _make_mural_art_deco(512, 256)
	im.blit_rect(m1, Rect2i(0, 0, 512, 256), Vector2i(512, 512))
	im.blit_rect(m2, Rect2i(0, 0, 512, 256), Vector2i(0, 768))
	_blit_toroidal(im, _make_wave_tile(), 512, 768)
	_blit_toroidal(im, _make_chev_tile(), 768, 768)
	im.save_png(path)
	return im.save_png_to_buffer()


static func _make_wood_shingle_tile(base: Color, seam: Color, seed_val: int) -> Image:
	var w := WALL_INNER
	var h := WALL_INNER
	var im := Image.create(w, h, false, Image.FORMAT_RGB8)
	im.fill(base)
	var rnd := RandomNumberGenerator.new()
	rnd.seed = seed_val
	var rows := 8
	var cols := 6
	var rh := w / rows
	var cw := w / cols
	for r in rows:
		var y0 := r * rh
		var off := (cw / 2) if (r % 2 == 1) else 0
		for c in cols + 1:
			var bx0 := (c * cw + off) % w
			var tone := rnd.randi_range(-12, 12)
			var col := Color(clampf(base.r + float(tone) / 255.0, 0.0, 1.0), clampf(base.g + float(tone) / 255.0 * 0.8, 0.0, 1.0), clampf(base.b + float(tone) / 255.0 * 0.6, 0.0, 1.0))
			for py in range(y0, mini(h, y0 + rh - 2)):
				for px in range(1, cw):
					im.set_pixel((bx0 + px) % w, py, col)
		for x in w:
			im.set_pixel(x, mini(h - 1, y0 + rh - 2), seam)
			im.set_pixel(x, mini(h - 1, y0 + rh - 1), seam)
	_add_seamless_noise(im, 4.0, seed_val)
	return im


static func _make_travertine_tile(base: Color, vein: Color, seed_val: int) -> Image:
	var w := WALL_INNER
	var h := WALL_INNER
	var im := Image.create(w, h, false, Image.FORMAT_RGB8)
	im.fill(base)
	for y in h:
		var t := 0.5 + 0.5 * sin(float(y) * 0.14 + sin(float(y) * 0.05) * 2.0)
		var col := base.lerp(vein, t * 0.35)
		for x in w:
			im.set_pixel(x, y, col)
	for y in [0, h / 2]:
		for x in w:
			im.set_pixel(x, y, vein)
	for x in [0, w / 2]:
		for y in h:
			im.set_pixel(x, y, vein)
	_add_seamless_noise(im, 3.5, seed_val)
	return im


static func write_wall_c_atlas(path: String) -> PackedByteArray:
	var im := Image.create(ATLAS, ATLAS, false, Image.FORMAT_RGB8)
	var tiles := {
		"terc": _make_plaster_tile(Color8(198, 108, 76), 401, 5.5),
		"sage": _make_plaster_tile(Color8(144, 168, 146), 402, 4.5),
		"ochr": _make_plaster_tile(Color8(214, 174, 104), 403, 6.0),
		"brky": _make_brick_tile(Color8(196, 172, 118), Color8(164, 156, 142), 404, 12),
		"brkt": _make_brick_tile(Color8(168, 188, 186), Color8(136, 148, 146), 405, 16),
		"stnc": _make_stone_tile(Color8(146, 138, 128), Color8(94, 88, 82), 406, false),
		"stns": _make_stone_tile(Color8(82, 88, 96), Color8(52, 56, 62), 407, true),
		"trvt": _make_travertine_tile(Color8(222, 212, 194), Color8(184, 172, 152), 408),
		"wood": _make_wood_shingle_tile(Color8(146, 106, 74), Color8(96, 66, 44), 409),
		"wdhr": _make_metal_tile(Color8(154, 104, 62), Color8(94, 58, 32), 410, false),
		"wddk": _make_metal_tile(Color8(54, 48, 44), Color8(30, 26, 24), 411, true),
		"tile": _make_brick_tile(Color8(236, 236, 232), Color8(186, 188, 186), 412, 4),
		"tlgr": _make_tile_mosaic(Color8(36, 118, 86), Color8(204, 218, 208), 413),
		"copr": _make_metal_tile(Color8(94, 168, 146), Color8(64, 122, 104), 414, true),
		"cglk": _make_curtain_glass(Color8(86, 68, 50), Color8(36, 32, 28), 415),
		"brtl": _make_concrete_tile(Color8(142, 140, 134), Color8(96, 94, 90), 416, true),
	}
	for i in WALL_C_STYLES.size():
		var st: String = WALL_C_STYLES[i]
		_blit_toroidal(im, tiles[st], (i % 4) * WALL_CELL, (i / 4) * WALL_CELL)
	im.save_png(path)
	return im.save_png_to_buffer()


static func _make_swatch(col: Color, sigma := 2.5, seed_val := 1) -> Image:
	var im := Image.create(GRID_CELL, GRID_CELL, false, Image.FORMAT_RGB8)
	im.fill(col)
	if sigma > 0.0:
		RoomCreator._add_noise(im, RoomCreator._noise_grid(GRID_CELL, GRID_CELL, sigma, seed_val, 2))
	return im


static func _make_striped_swatch(c1: Color, c2: Color) -> Image:
	var im := Image.create(GRID_CELL, GRID_CELL, false, Image.FORMAT_RGB8)
	for x in GRID_CELL:
		var col := c1 if ((x / 16) % 2 == 0) else c2
		im.fill_rect(Rect2i(x, 0, 1, GRID_CELL), col)
	return im


static func _make_glass_swatch() -> Image:
	var im := Image.create(GRID_CELL, GRID_CELL, false, Image.FORMAT_RGB8)
	var base := Color8(26, 34, 44)
	for y in GRID_CELL:
		var t := float(y) / float(GRID_CELL)
		var c := base.lerp(Color8(46, 62, 80), 1.0 - t)
		im.fill_rect(Rect2i(0, y, GRID_CELL, 1), c)
	for i in GRID_CELL:
		var x := clampi(i - 10, 0, GRID_CELL - 12)
		im.fill_rect(Rect2i(x, i, 10, 1), Color8(72, 96, 118))
	return im


static func write_detail_atlas(path: String) -> PackedByteArray:
	var im := Image.create(ATLAS, ATLAS, false, Image.FORMAT_RGB8)
	var parts := {
		"frm_wht": _make_swatch(Color8(238, 236, 230), 2.0, 301),
		"frm_blk": _make_swatch(Color8(34, 36, 40), 2.0, 302),
		"frm_wod": _make_swatch(Color8(118, 76, 46), 4.0, 303),
		"glass": _make_glass_swatch(),
		"trm_stn": _make_swatch(Color8(210, 204, 190), 5.0, 304),
		"trm_wht": _make_swatch(Color8(242, 240, 236), 2.5, 305),
		"trm_drk": _make_swatch(Color8(52, 54, 58), 3.0, 306),
		"trm_ter": _make_swatch(Color8(178, 86, 54), 5.0, 307),
		"sht_grn": _make_swatch(Color8(42, 92, 64), 3.0, 308),
		"sht_blu": _make_swatch(Color8(48, 84, 128), 3.0, 309),
		"sht_wht": _make_swatch(Color8(236, 234, 228), 2.0, 310),
		"sht_blk": _make_swatch(Color8(32, 34, 38), 2.0, 311),
		"awn_red": _make_swatch(Color8(188, 42, 46), 3.0, 312),
		"awn_grn": _make_swatch(Color8(38, 124, 74), 3.0, 313),
		"awn_blu": _make_swatch(Color8(42, 88, 168), 3.0, 314),
		"awn_blk": _make_swatch(Color8(34, 36, 40), 2.5, 315),
		"awn_wht": _make_swatch(Color8(240, 238, 232), 2.0, 316),
		"awn_rws": _make_striped_swatch(Color8(192, 42, 46), Color8(242, 240, 236)),
		"awn_gws": _make_striped_swatch(Color8(38, 124, 74), Color8(242, 240, 236)),
		"awn_bws": _make_striped_swatch(Color8(42, 88, 168), Color8(242, 240, 236)),
		"dec_cnc": _make_swatch(Color8(168, 166, 160), 6.0, 317),
		"dec_tle": _make_striped_swatch(Color8(186, 134, 102), Color8(164, 114, 84)),
		"dec_wod": _make_striped_swatch(Color8(136, 88, 52), Color8(102, 64, 36)),
		"dec_rbr": _make_swatch(Color8(46, 48, 52), 4.0, 318),
		"mtl_irn": _make_swatch(Color8(38, 40, 44), 3.0, 319),
		"mtl_stl": _make_swatch(Color8(164, 170, 178), 3.0, 320),
		"mtl_cbl": _make_swatch(Color8(194, 198, 204), 2.0, 321),
		"mtl_rib": _make_striped_swatch(Color8(198, 202, 206), Color8(148, 152, 158)),
		"rof_ter": _make_striped_swatch(Color8(184, 86, 52), Color8(142, 62, 36)),
		"rof_shg": _make_swatch(Color8(68, 70, 76), 8.0, 322),
		"rof_mtl": _make_striped_swatch(Color8(114, 124, 134), Color8(84, 92, 102)),
		"plt_sol": _make_swatch(Color8(68, 46, 32), 9.0, 323),
		"plt_fol": _make_swatch(Color8(46, 112, 52), 10.0, 324),
		"rof_slt": _make_striped_swatch(Color8(58, 64, 74), Color8(44, 48, 56)),
		"rof_cop": _make_striped_swatch(Color8(92, 164, 142), Color8(66, 124, 106)),
		"rof_thc": _make_striped_swatch(Color8(138, 98, 64), Color8(104, 70, 44)),
	}
	for k in DETAIL_KEYS:
		var reg := detail_region(k)
		var part: Image = parts[k]
		im.blit_rect(part, Rect2i(0, 0, GRID_CELL, GRID_CELL), Vector2i(int(reg[0]), int(reg[1])))
	im.save_png(path)
	return im.save_png_to_buffer()


static func _make_poster(bg: Color, ac1: Color, ac2: Color, variant: int) -> Image:
	var im := Image.create(GRID_CELL, GRID_CELL, false, Image.FORMAT_RGB8)
	im.fill(bg)
	RoomCreator._stroke_rect(im, 8, 8, GRID_CELL - 8, GRID_CELL - 8, Color8(240, 236, 224), 4)
	if variant % 2 == 0:
		im.fill_rect(Rect2i(22, 24, GRID_CELL - 44, 42), ac1)
		im.fill_rect(Rect2i(22, 74, GRID_CELL - 44, 10), ac2)
		im.fill_rect(Rect2i(22, 92, GRID_CELL - 64, 10), ac2)
	else:
		im.fill_rect(Rect2i(36, 24, 56, 56), ac1)
		im.fill_rect(Rect2i(22, 88, GRID_CELL - 44, 16), ac2)
	return im


static func _make_digit_tile(digit: int) -> Image:
	var im := Image.create(GRID_CELL, GRID_CELL, false, Image.FORMAT_RGB8)
	im.fill(Color8(24, 28, 36))
	RoomCreator._stroke_rect(im, 8, 8, GRID_CELL - 8, GRID_CELL - 8, Color8(212, 176, 84), 4)
	# 7-segment digit rendering
	var segs := {
		0: [1, 1, 1, 1, 1, 1, 0], 1: [0, 1, 1, 0, 0, 0, 0], 2: [1, 1, 0, 1, 1, 0, 1],
		3: [1, 1, 1, 1, 0, 0, 1], 4: [0, 1, 1, 0, 0, 1, 1], 5: [1, 0, 1, 1, 0, 1, 1],
		6: [1, 0, 1, 1, 1, 1, 1], 7: [1, 1, 1, 0, 0, 0, 0], 8: [1, 1, 1, 1, 1, 1, 1],
		9: [1, 1, 1, 1, 0, 1, 1],
	}
	var s: Array = segs[digit]
	var col := Color8(244, 238, 224)
	if s[0]: im.fill_rect(Rect2i(38, 24, 52, 10), col)
	if s[1]: im.fill_rect(Rect2i(80, 24, 10, 40), col)
	if s[2]: im.fill_rect(Rect2i(80, 64, 10, 40), col)
	if s[3]: im.fill_rect(Rect2i(38, 94, 52, 10), col)
	if s[4]: im.fill_rect(Rect2i(38, 64, 10, 40), col)
	if s[5]: im.fill_rect(Rect2i(38, 24, 10, 40), col)
	if s[6]: im.fill_rect(Rect2i(38, 59, 52, 10), col)
	return im


static func write_sign_atlas(path: String) -> PackedByteArray:
	var im := Image.create(ATLAS, ATLAS, false, Image.FORMAT_RGB8)
	var parts := {
		"neo_pnk": _make_swatch(Color8(255, 64, 178), 0.0),
		"neo_cyn": _make_swatch(Color8(44, 238, 248), 0.0),
		"neo_yel": _make_swatch(Color8(255, 226, 62), 0.0),
		"neo_grn": _make_swatch(Color8(68, 244, 112), 0.0),
		"neo_org": _make_swatch(Color8(255, 134, 42), 0.0),
		"neo_wht": _make_swatch(Color8(248, 250, 255), 0.0),
		"chn_red": _make_swatch(Color8(218, 36, 44), 1.5, 401),
		"chn_wht": _make_swatch(Color8(242, 240, 236), 1.5, 402),
		"chn_blu": _make_swatch(Color8(38, 92, 188), 1.5, 403),
		"chn_ret": _make_swatch(Color8(28, 30, 34), 1.5, 404),
		"pnt_blk": _make_swatch(Color8(28, 30, 34), 2.0, 405),
		"pnt_wht": _make_swatch(Color8(240, 238, 232), 2.0, 406),
		"pnt_red": _make_swatch(Color8(192, 42, 46), 2.0, 407),
		"pnt_gld": _make_swatch(Color8(218, 172, 62), 2.0, 408),
		"str_pnk": _make_swatch(Color8(248, 84, 174), 1.0, 409),
		"str_cyn": _make_swatch(Color8(54, 218, 232), 1.0, 410),
		"str_yel": _make_swatch(Color8(248, 212, 64), 1.0, 411),
		"str_mnt": _make_swatch(Color8(122, 228, 188), 1.0, 412),
		"str_cor": _make_swatch(Color8(248, 118, 92), 1.0, 413),
		"str_wht": _make_swatch(Color8(244, 242, 238), 1.0, 414),
		"pst_1": _make_poster(Color8(24, 34, 68), Color8(248, 72, 152), Color8(56, 226, 240), 0),
		"pst_2": _make_poster(Color8(168, 34, 42), Color8(244, 206, 68), Color8(240, 236, 228), 1),
		"pst_3": _make_poster(Color8(22, 62, 48), Color8(236, 134, 52), Color8(240, 236, 228), 2),
		"pst_4": _make_poster(Color8(46, 24, 64), Color8(56, 226, 240), Color8(248, 72, 152), 3),
		"pst_5": _make_poster(Color8(232, 222, 198), Color8(36, 38, 44), Color8(184, 48, 48), 4),
		"pst_6": _make_poster(Color8(28, 28, 34), Color8(218, 174, 62), Color8(240, 236, 228), 5),
		"pst_7": _make_poster(Color8(32, 92, 128), Color8(248, 218, 72), Color8(248, 92, 132), 6),
		"pst_8": _make_poster(Color8(142, 54, 38), Color8(236, 222, 188), Color8(52, 84, 72), 7),
		"plq_1": _make_poster(Color8(146, 114, 54), Color8(48, 36, 18), Color8(48, 36, 18), 0),
		"plq_2": _make_poster(Color8(42, 46, 52), Color8(212, 216, 220), Color8(164, 168, 174), 1),
		"plq_3": _make_poster(Color8(88, 38, 34), Color8(222, 188, 108), Color8(222, 188, 108), 0),
		"sgn_opn": _make_poster(Color8(20, 24, 34), Color8(54, 232, 124), Color8(255, 68, 148), 1),
		"sgn_cls": _make_poster(Color8(28, 20, 24), Color8(238, 52, 62), Color8(240, 236, 228), 1),
		"sgn_npk": _make_poster(Color8(238, 236, 230), Color8(208, 36, 44), Color8(28, 30, 34), 0),
		"sgn_arr": _make_poster(Color8(24, 30, 42), Color8(255, 212, 54), Color8(54, 228, 244), 1),
		"bkb_blk": _make_swatch(Color8(26, 28, 32), 2.0, 415),
		"bkb_wht": _make_swatch(Color8(238, 236, 230), 2.0, 416),
		"bkb_red": _make_swatch(Color8(178, 34, 40), 2.0, 417),
		"bkb_blu": _make_swatch(Color8(32, 68, 138), 2.0, 418),
	}
	for d in 10:
		parts["num_%d" % d] = _make_digit_tile(d)
	for k in SIGN_KEYS:
		var reg := sign_region(k)
		var part: Image = parts[k]
		im.blit_rect(part, Rect2i(0, 0, GRID_CELL, GRID_CELL), Vector2i(int(reg[0]), int(reg[1])))
	im.save_png(path)
	return im.save_png_to_buffer()


# ---------------------------------------------------------------- RGBA8 alpha-cutout atlas
static func _make_alpha_tile(kind: String, idx: int) -> Image:
	var im := Image.create(GRID_CELL, GRID_CELL, false, Image.FORMAT_RGBA8)
	im.fill(Color(0.0, 0.0, 0.0, 0.0))
	var rnd := RandomNumberGenerator.new()
	rnd.seed = 600 + idx * 31
	if kind == "graf":
		var cols := [Color8(255, 62, 168), Color8(54, 232, 244), Color8(255, 218, 54), Color8(138, 244, 68)]
		var c1: Color = cols[idx % cols.size()]
		var c2: Color = cols[(idx + 1) % cols.size()]
		for s in 5:
			var x0 := rnd.randi_range(16, 72)
			var y0 := rnd.randi_range(22, 86)
			var x1 := rnd.randi_range(x0 + 18, 112)
			var y1 := rnd.randi_range(y0 + 10, 108)
			for step in 28:
				var t := float(step) / 27.0
				var px := int(lerpf(float(x0), float(x1), t))
				var py := int(lerpf(float(y0), float(y1), t) + sin(t * TAU) * 8.0)
				im.fill_rect(Rect2i(clampi(px - 3, 6, 116), clampi(py - 3, 6, 116), 7, 7), c1 if s % 2 == 0 else c2)
	elif kind == "crack":
		var cx := 64
		for y in range(10, 118):
			cx = clampi(cx + rnd.randi_range(-2, 2), 18, 110)
			im.fill_rect(Rect2i(cx, y, 3, 2), Color8(28, 26, 24, 255))
			if y % 29 == 0:
				for bx in 18:
					im.fill_rect(Rect2i(clampi(cx + bx, 8, 118), clampi(y + bx / 2, 8, 118), 2, 2), Color8(36, 34, 32, 255))
	elif kind == "leak":
		var col := Color8(58, 54, 46, 255)
		for x in range(28, 100, 6):
			var len_y := rnd.randi_range(44, 110)
			for y in range(8, len_y):
				# Stippled alpha gradient (crisp 0 or 255)
				if rnd.randf() > float(y) / float(len_y + 16):
					im.fill_rect(Rect2i(x, y, 4, 2), col)
	elif kind == "grime":
		var col := Color8(48, 46, 40, 255)
		for y in range(64, 122):
			var prob := float(y - 64) / 58.0
			for x in range(6, 122, 2):
				if rnd.randf() < prob * 0.85:
					im.fill_rect(Rect2i(x, y, 2, 2), col)
	elif kind == "stencil":
		var col := Color8(232, 228, 218, 255)
		im.fill_rect(Rect2i(24, 24, 80, 12), col)
		im.fill_rect(Rect2i(24, 92, 80, 12), col)
		im.fill_rect(Rect2i(24, 24, 14, 80), col)
		im.fill_rect(Rect2i(90, 24, 14, 80), col)
		im.fill_rect(Rect2i(48, 56, 32, 16), col)
	elif kind == "pane":
		var frm := Color8(38, 40, 44, 255)
		im.fill_rect(Rect2i(8, 8, 112, 6), frm)
		im.fill_rect(Rect2i(8, 114, 112, 6), frm)
		im.fill_rect(Rect2i(8, 8, 6, 112), frm)
		im.fill_rect(Rect2i(114, 8, 6, 112), frm)
		for p in [42, 82]:
			im.fill_rect(Rect2i(p, 8, 4, 112), frm)
			im.fill_rect(Rect2i(8, p, 112, 4), frm)
	return im


static func write_alpha_atlas(path: String) -> PackedByteArray:
	var im := Image.create(ATLAS, ATLAS, false, Image.FORMAT_RGBA8)
	im.fill(Color(0.0, 0.0, 0.0, 0.0))
	for i in ALPHA_KEYS.size():
		var k: String = ALPHA_KEYS[i]
		var reg := alpha_region(k)
		var kind := "pane"
		if k.begins_with("g") and not k.begins_with("gm"):
			kind = "graf"
		elif k.begins_with("cr"):
			kind = "crack"
		elif k.begins_with("lk"):
			kind = "leak"
		elif k.begins_with("gm"):
			kind = "grime"
		elif k.begins_with("st"):
			kind = "stencil"
		var tile := _make_alpha_tile(kind, i)
		im.blit_rect(tile, Rect2i(0, 0, GRID_CELL, GRID_CELL), Vector2i(int(reg[0]), int(reg[1])))
	im.save_png(path)
	return im.save_png_to_buffer()
