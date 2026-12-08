## Creates new buildings and sky rooms in rooms\<name>\: procedural textures, 1024x1024 atlas,
## piece .glb files, interior.json, layout.json, source.json and the assets junction.
## It does not build: the mod output (spawns.json) is written when the user runs Build,
## so the publish checklist can honestly say "Not built yet." for a brand-new room.
class_name RoomCreator
extends RefCounted

const TILE := 4.0
const SPARES := 300
const WALL_T := 0.2
const SLAB := 0.3
const PARAPET := 0.6
const DOOR_W := RoomDoc.DOOR_W
const DOOR_H := RoomDoc.DOOR_H
const SKY_ORIGIN := [-3600.0, -7200.0, 900.0]

const ATLAS := 1024
const INSET := 4
const REGIONS := {
	"wallin": [0, 0, 512, 512],
	"facade": [512, 0, 1024, 512],
	"carpet": [0, 512, 512, 1024],
	"ceiling": [512, 512, 768, 768],
	"roof": [768, 512, 1024, 768],
	"concrete": [512, 768, 768, 1024],
	"parapet": [768, 768, 1024, 1024],
}

const SKY_PIECES := {
	"sky_floor_4m_shell": [TILE, TILE, 0.2, -0.2, "carpet", 0.5],
	"sky_ceiling_4m_shell": [TILE, TILE, 0.2, 0.0, "ceiling", 0.25],
	"sky_wall_x_4m_shell": [TILE, 0.2, -1.0, 0.0, "wall", -1.0],
	"sky_wall_y_4m_shell": [0.2, TILE, -1.0, 0.0, "wall", -1.0],
}


# ---------------------------------------------------------------- procedural textures
static func _noise_grid(w: int, h: int, sigma: float, seed_val: int, blur_scale := 1) -> PackedFloat32Array:
	var gw := maxi(1, w / maxi(1, blur_scale))
	var gh := maxi(1, h / maxi(1, blur_scale))
	var rnd := RandomNumberGenerator.new()
	rnd.seed = seed_val
	if blur_scale <= 1:
		var out := PackedFloat32Array()
		out.resize(w * h)
		for i in w * h:
			out[i] = rnd.randfn(0.0, sigma)
		return out
	# Low-res noise upscaled with bilinear interpolation for fast smooth variation
	var img := Image.create(gw, gh, false, Image.FORMAT_RF)
	var raw := PackedFloat32Array()
	raw.resize(gw * gh)
	var sum_sq := 0.0
	for i in gw * gh:
		var v := rnd.randfn(0.0, sigma)
		raw[i] = v
	# Store normalized to 0..1 in RF, then rescale back to sigma
	for y in gh:
		for x in gw:
			img.set_pixel(x, y, Color(raw[y * gw + x] / (sigma * 6.0) + 0.5, 0.0, 0.0, 1.0))
	img.resize(w, h, Image.INTERPOLATE_BILINEAR)
	var out := PackedFloat32Array()
	out.resize(w * h)
	for y in h:
		for x in w:
			var v := (img.get_pixel(x, y).r - 0.5) * (sigma * 6.0)
			out[y * w + x] = v
			sum_sq += v * v
	var std := sqrt(sum_sq / maxf(1.0, float(w * h)))
	if std > 1e-3:
		var k := sigma / std
		for i in w * h:
			out[i] *= k
	return out


static func _add_noise(img: Image, n: PackedFloat32Array) -> void:
	var w := img.get_width()
	var h := img.get_height()
	var data := img.get_data()
	for i in w * h:
		var nv := n[i] / 255.0
		var o := i * 3
		data[o] = clampi(int(roundf(float(data[o]) + nv * 255.0)), 0, 255)
		data[o + 1] = clampi(int(roundf(float(data[o + 1]) + nv * 255.0)), 0, 255)
		data[o + 2] = clampi(int(roundf(float(data[o + 2]) + nv * 255.0)), 0, 255)
	img.set_data(w, h, false, Image.FORMAT_RGB8, data)


static func _fill_rect(img: Image, x0: int, y0: int, x1: int, y1: int, col: Color) -> void:
	var w := img.get_width()
	var h := img.get_height()
	var rx0 := clampi(x0, 0, w)
	var ry0 := clampi(y0, 0, h)
	var rx1 := clampi(x1, 0, w)
	var ry1 := clampi(y1, 0, h)
	if rx1 > rx0 and ry1 > ry0:
		img.fill_rect(Rect2i(rx0, ry0, rx1 - rx0, ry1 - ry0), col)


static func _stroke_rect(img: Image, x0: int, y0: int, x1: int, y1: int, col: Color, lw := 1) -> void:
	_fill_rect(img, x0, y0, x1, y0 + lw, col)
	_fill_rect(img, x0, y1 - lw, x1, y1, col)
	_fill_rect(img, x0, y0, x0 + lw, y1, col)
	_fill_rect(img, x1 - lw, y0, x1, y1, col)


static func _draw_ellipse_outline(img: Image, cx: int, cy: int, rx: float, ry: float, col: Color) -> void:
	var w := img.get_width()
	var h := img.get_height()
	var steps := 48
	for k in steps:
		var a := TAU * float(k) / float(steps)
		var px := int(roundf(float(cx) + cos(a) * rx))
		var py := int(roundf(float(cy) + sin(a) * ry))
		for dy in range(-1, 1):
			for dx in range(-1, 1):
				var x := px + dx
				var y := py + dy
				if x >= 0 and x < w and y >= 0 and y < h:
					img.set_pixel(x, y, col)


static func tex_wall(size := 512) -> Image:
	var w := 512
	var h := 512
	var im := Image.create(w, h, false, Image.FORMAT_RGB8)
	im.fill(Color8(24, 52, 38))
	var motif := Color8(46, 88, 64)
	var stem := Color8(40, 78, 57)
	for y in range(0, 300, 32):
		var off := ((y / 32) % 2) * 32
		for x in range(-16 + off, w, 64):
			_draw_ellipse_outline(im, x + 32, y + 16, 12.0, 10.0, motif)
			_fill_rect(im, x + 32, y + 2, x + 33, y + 30, stem)
	_fill_rect(im, 0, 300, w, 312, Color8(176, 140, 72))
	for x in range(0, w, 128):
		_fill_rect(im, x, 312, x + 128, h, Color8(58, 34, 20))
		_stroke_rect(im, x + 10, 326, x + 118, h - 14, Color8(84, 52, 30), 4)
	_add_noise(im, _noise_grid(w, h, 4.0, 7, 1))
	if size != 512:
		im.resize(size, size, Image.INTERPOLATE_LANCZOS)
	return im


static func tex_ceiling(size := 256) -> Image:
	var w := 256
	var im := Image.create(w, w, false, Image.FORMAT_RGB8)
	im.fill(Color8(30, 26, 24))
	for i in range(0, w, 64):
		_stroke_rect(im, i + 4, 4, i + 60, w - 4, Color8(52, 44, 38), 3)
	if size != w:
		im.resize(size, size, Image.INTERPOLATE_LANCZOS)
	return im


static func tex_carpet(size := 512) -> Image:
	var im := Image.create(size, size, false, Image.FORMAT_RGB8)
	im.fill(Color8(88, 18, 28))
	var step := maxi(16, size / 8)
	for y in range(0, size, step):
		for x in range(0, size, step):
			_stroke_rect(im, x + 4, y + 4, x + step - 4, y + step - 4, Color8(168, 132, 64), 2)
	_add_noise(im, _noise_grid(size, size, 5.0, 19, 1))
	return im


static func tex_facade(size: int, z_lo: float, z_hi: float, roof_z: float) -> Image:
	var w := size
	var h := size
	var im := Image.create(w, h, false, Image.FORMAT_RGB8)
	im.fill(Color8(224, 214, 194))
	var zpx := func(z: float) -> int:
		return int(roundf((z_hi - z) / (z_hi - z_lo) * float(h - 1)))
	var p_top: int = zpx.call(0.35)
	_fill_rect(im, 0, p_top, w, h, Color8(150, 142, 128))
	var course := maxi(6, (h - p_top) / 3)
	var k := 0
	for y in range(p_top, h, course):
		_fill_rect(im, 0, y, w, y + 2, Color8(118, 110, 98))
		for x in range((k % 2) * 48, w, 96):
			_fill_rect(im, x, y, x + 2, y + course, Color8(118, 110, 98))
		k += 1
	_fill_rect(im, 0, p_top - 6, w, p_top, Color8(186, 178, 162))
	var c: int = zpx.call(roof_z)
	_fill_rect(im, 0, c, w, c + 26, Color8(238, 232, 218))
	_fill_rect(im, 0, c + 6, w, c + 9, Color8(206, 198, 182))
	_fill_rect(im, 0, c + 26, w, c + 30, Color8(206, 198, 182))
	_fill_rect(im, 0, c + 30, w, c + 36, Color8(158, 148, 130))
	var s: int = zpx.call(2.9)
	_fill_rect(im, 0, s - 3, w, s + 3, Color8(212, 202, 182))
	var n1 := _noise_grid(w, h, 4.0, 11, 2)
	var n2 := _noise_grid(w, h, 2.5, 12, 16)
	var combined := PackedFloat32Array()
	combined.resize(w * h)
	for i in w * h:
		combined[i] = n1[i] + n2[i]
	_add_noise(im, combined)
	# Rain streaks + darker band at street level
	var streak := _noise_grid(w, 1, 6.0, 13, 1)
	var data := im.get_data()
	for y in clampi(p_top, 0, h):
		var t := lerpf(0.2, 1.0, float(y) / maxf(1.0, float(p_top - 1)))
		var band := 10.0 * clampf(float(y - (p_top - 40)) / 40.0, 0.0, 1.0) if y >= p_top - 40 else 0.0
		for x in w:
			var d := maxf(0.0, streak[x]) * t + band
			var o := (y * w + x) * 3
			data[o] = clampi(int(roundf(float(data[o]) - d)), 0, 255)
			data[o + 1] = clampi(int(roundf(float(data[o + 1]) - d)), 0, 255)
			data[o + 2] = clampi(int(roundf(float(data[o + 2]) - d)), 0, 255)
	im.set_data(w, h, false, Image.FORMAT_RGB8, data)
	return im


static func tex_parapet(size := 256) -> Image:
	var im := Image.create(size, size, false, Image.FORMAT_RGB8)
	im.fill(Color8(222, 212, 192))
	_fill_rect(im, 0, 0, size, size / 5, Color8(200, 194, 182))
	_fill_rect(im, 0, size / 5, size, size / 5 + 3, Color8(160, 152, 138))
	for x in range(0, size, maxi(1, size / 4)):
		_fill_rect(im, x, 0, x + 2, size / 5, Color8(170, 164, 152))
	_add_noise(im, _noise_grid(size, size, 5.0, 21, 2))
	return im


static func tex_concrete(size := 256) -> Image:
	var im := Image.create(size, size, false, Image.FORMAT_RGB8)
	im.fill(Color8(128, 126, 122))
	var n1 := _noise_grid(size, size, 7.0, 31, 2)
	var n2 := _noise_grid(size, size, 6.0, 32, 12)
	var comb := PackedFloat32Array()
	comb.resize(size * size)
	for i in size * size:
		comb[i] = n1[i] + n2[i]
	_add_noise(im, comb)
	return im


static func tex_roof(size := 256) -> Image:
	var im := Image.create(size, size, false, Image.FORMAT_RGB8)
	im.fill(Color8(96, 94, 90))
	var n1 := _noise_grid(size, size, 18.0, 41, 2)
	var n2 := _noise_grid(size, size, 5.0, 42, 14)
	var comb := PackedFloat32Array()
	comb.resize(size * size)
	for i in size * size:
		comb[i] = n1[i] + n2[i]
	_add_noise(im, comb)
	return im


static func write_atlas(path: String, H: float) -> PackedByteArray:
	var im := Image.create(ATLAS, ATLAS, false, Image.FORMAT_RGB8)
	var car := tex_carpet(256)
	var tile := Image.create(512, 512, false, Image.FORMAT_RGB8)
	for x in [0, 256]:
		for y in [0, 256]:
			tile.blit_rect(car, Rect2i(0, 0, 256, 256), Vector2i(x, y))
	var parts := {
		"wallin": tex_wall(512),
		"facade": tex_facade(512, -SLAB, H + SLAB, H + SLAB),
		"carpet": tile,
		"ceiling": tex_ceiling(256),
		"roof": tex_roof(256),
		"concrete": tex_concrete(256),
		"parapet": tex_parapet(256),
	}
	for k in REGIONS:
		var r: Array = REGIONS[k]
		var rw: int = r[2] - r[0]
		var rh: int = r[3] - r[1]
		var part: Image = parts[k]
		if part.get_width() != rw or part.get_height() != rh:
			part.resize(rw, rh, Image.INTERPOLATE_LANCZOS)
		im.blit_rect(part, Rect2i(0, 0, rw, rh), Vector2i(r[0], r[1]))
	im.save_png(path)
	return im.save_png_to_buffer()


# ---------------------------------------------------------------- meshes (game Z-up)
static func _face_quad(fname: String, x0: float, x1: float, y0: float, y1: float, z0: float, z1: float) -> Array:
	match fname:
		"+z":
			return [Vector3(0, 0, 1), [Vector3(x0, y0, z1), Vector3(x1, y0, z1), Vector3(x1, y1, z1), Vector3(x0, y1, z1)], 0, 1]
		"-z":
			return [Vector3(0, 0, -1), [Vector3(x0, y1, z0), Vector3(x1, y1, z0), Vector3(x1, y0, z0), Vector3(x0, y0, z0)], 0, 1]
		"-y":
			return [Vector3(0, -1, 0), [Vector3(x0, y0, z0), Vector3(x1, y0, z0), Vector3(x1, y0, z1), Vector3(x0, y0, z1)], 0, 2]
		"+y":
			return [Vector3(0, 1, 0), [Vector3(x1, y1, z0), Vector3(x0, y1, z0), Vector3(x0, y1, z1), Vector3(x1, y1, z1)], 0, 2]
		"-x":
			return [Vector3(-1, 0, 0), [Vector3(x0, y1, z0), Vector3(x0, y0, z0), Vector3(x0, y0, z1), Vector3(x0, y1, z1)], 1, 2]
		"+x":
			return [Vector3(1, 0, 0), [Vector3(x1, y0, z0), Vector3(x1, y1, z0), Vector3(x1, y1, z1), Vector3(x1, y0, z1)], 1, 2]
	return []


static func box_mesh(sx: float, sy: float, sz: float, z0: float, uv_scale: float, cx := 0.0, cy := 0.0) -> Dictionary:
	var x0 := cx - sx / 2.0
	var x1 := cx + sx / 2.0
	var y0 := cy - sy / 2.0
	var y1 := cy + sy / 2.0
	var z1 := z0 + sz
	var pos := PackedVector3Array()
	var nrm := PackedVector3Array()
	var uv := PackedVector2Array()
	var idx := PackedInt32Array()
	for fname in ["+z", "-z", "-y", "+y", "-x", "+x"]:
		var f := _face_quad(fname, x0, x1, y0, y1, z0, z1)
		var n: Vector3 = f[0]
		var quad: Array = f[1]
		var ua: int = f[2]
		var va: int = f[3]
		var lo := Vector3(INF, INF, INF)
		var hi := Vector3(-INF, -INF, -INF)
		for c in quad:
			lo = lo.min(c)
			hi = hi.max(c)
		var base := pos.size()
		for c in quad:
			pos.append(c)
			nrm.append(n)
			var u := 0.0
			var v := 0.0
			if uv_scale < 0.0:
				u = (c[ua] - lo[ua]) / maxf(hi[ua] - lo[ua], 1e-6)
				v = 1.0 - (c[va] - lo[va]) / maxf(hi[va] - lo[va], 1e-6)
			else:
				u = c[ua] * uv_scale
				v = c[va] * uv_scale
			uv.append(Vector2(u, v))
		idx.append_array([base, base + 1, base + 2, base, base + 2, base + 3])
	return {"pos": pos, "nrm": nrm, "uv": uv, "idx": idx}


static func merge_meshes(parts: Array) -> Dictionary:
	var pos := PackedVector3Array()
	var nrm := PackedVector3Array()
	var uv := PackedVector2Array()
	var idx := PackedInt32Array()
	for pt in parts:
		var base := pos.size()
		pos.append_array(pt.pos)
		nrm.append_array(pt.nrm)
		uv.append_array(pt.uv)
		for k in pt.idx:
			idx.append(k + base)
	return {"pos": pos, "nrm": nrm, "uv": uv, "idx": idx}


static func abox(x0: float, x1: float, y0: float, y1: float, z0: float, z1: float, faces: Dictionary) -> Dictionary:
	var pos := PackedVector3Array()
	var nrm := PackedVector3Array()
	var uv := PackedVector2Array()
	var idx := PackedInt32Array()
	for fname in ["+z", "-z", "-y", "+y", "-x", "+x"]:
		var spec = faces.get(fname)
		if spec == null:
			continue
		var region: String = spec[0]
		var frame = spec[1]
		var f := _face_quad(fname, x0, x1, y0, y1, z0, z1)
		var n: Vector3 = f[0]
		var quad: Array = f[1]
		var ua: int = f[2]
		var va: int = f[3]
		var lo := Vector3(INF, INF, INF)
		var hi := Vector3(-INF, -INF, -INF)
		for c in quad:
			lo = lo.min(c)
			hi = hi.max(c)
		if frame != null:
			lo = frame[0]
			hi = frame[1]
		var reg: Array = REGIONS[region]
		var rx0 := float(reg[0] + INSET)
		var ry0 := float(reg[1] + INSET)
		var rx1 := float(reg[2] - INSET)
		var ry1 := float(reg[3] - INSET)
		var base := pos.size()
		for c in quad:
			var u := clampf((c[ua] - lo[ua]) / maxf(hi[ua] - lo[ua], 1e-6), 0.0, 1.0)
			var v := clampf(1.0 - (c[va] - lo[va]) / maxf(hi[va] - lo[va], 1e-6), 0.0, 1.0)
			pos.append(c)
			nrm.append(n)
			uv.append(Vector2((rx0 + u * (rx1 - rx0)) / float(ATLAS), (ry0 + v * (ry1 - ry0)) / float(ATLAS)))
		idx.append_array([base, base + 1, base + 2, base, base + 2, base + 3])
	return {"pos": pos, "nrm": nrm, "uv": uv, "idx": idx}


static func _all_faces(region: String, frame = null, over := {}) -> Dictionary:
	var f := {}
	for k in ["+z", "-z", "-y", "+y", "-x", "+x"]:
		f[k] = [region, frame]
	for k in over:
		f[k] = over[k]
	return f


static func wall_mesh(H: float, door := false) -> Dictionary:
	var t := WALL_T / 2.0
	var R := H + SLAB
	var top := R + PARAPET
	var fac := [Vector3(-TILE / 2.0, -t, -SLAB), Vector3(TILE / 2.0, t, R)]
	var inn := [Vector3(-TILE / 2.0, -t, 0.0), Vector3(TILE / 2.0, t, H)]
	var par := [Vector3(-TILE / 2.0, -t, R), Vector3(TILE / 2.0, t, top)]
	var band := func(xa: float, xb: float, za: float, zb: float, inside: Array, outside: Array, topface = "parapet", bottom = null) -> Dictionary:
		return abox(xa, xb, -t, t, za, zb, {
			"-y": outside, "+y": inside, "-x": ["concrete", null], "+x": ["concrete", null],
			"+z": [topface, null] if topface != null else null,
			"-z": [bottom, null] if bottom != null else null,
		})
	var parts := [
		band.call(-TILE / 2.0, TILE / 2.0, -SLAB, 0.0, ["concrete", null], ["facade", fac], null, "concrete"),
		band.call(-TILE / 2.0, TILE / 2.0, H, R, ["ceiling", null], ["facade", fac], null),
		band.call(-TILE / 2.0, TILE / 2.0, R, top, ["parapet", par], ["parapet", par]),
	]
	if door:
		var a := -DOOR_W / 2.0
		var b := DOOR_W / 2.0
		parts.append(band.call(-TILE / 2.0, a, 0.0, H, ["wallin", inn], ["facade", fac], null))
		parts.append(band.call(b, TILE / 2.0, 0.0, H, ["wallin", inn], ["facade", fac], null))
		parts.append(band.call(a, b, DOOR_H, H, ["wallin", inn], ["facade", fac], null, "concrete"))
		parts.append(abox(a, b, -t, t, -0.02, 0.0, {"+z": ["concrete", null]}))
	else:
		parts.append(band.call(-TILE / 2.0, TILE / 2.0, 0.0, H, ["wallin", inn], ["facade", fac], null))
	return merge_meshes(parts)


static func corner_mesh(H: float) -> Dictionary:
	var t := WALL_T / 2.0
	var R := H + SLAB
	var fac := [Vector3(-t, -t, -SLAB), Vector3(t, t, R)]
	var par := [Vector3(-t, -t, R), Vector3(t, t, R + PARAPET)]
	return merge_meshes([
		abox(-t, t, -t, t, -SLAB, R, _all_faces("facade", fac, {"+z": null, "-z": ["concrete", null]})),
		abox(-t, t, -t, t, R, R + PARAPET, _all_faces("parapet", par, {"+z": ["parapet", null], "-z": null})),
	])


static func floor_mesh() -> Dictionary:
	var h := TILE / 2.0
	return abox(-h, h, -h, h, -SLAB, 0.0, _all_faces("concrete", null, {"+z": ["carpet", null]}))


static func roof_mesh(H: float) -> Dictionary:
	var h := TILE / 2.0
	return abox(-h, h, -h, h, H, H + SLAB, _all_faces("concrete", null, {"+z": ["roof", null], "-z": ["ceiling", null]}))


# ---------------------------------------------------------------- binary GLB 2.0 writer
static func write_glb(path: String, m: Dictionary, png_bytes: PackedByteArray, mesh_name: String, rough := 0.85, alpha_cutout := false) -> Error:
	var pos: PackedVector3Array = m.pos
	var nrm: PackedVector3Array = m.nrm
	var uv: PackedVector2Array = m.uv
	var idx: PackedInt32Array = m.idx
	var pmin := Vector3(INF, INF, INF)
	var pmax := Vector3(-INF, -INF, -INF)

	var sp_pos := StreamPeerBuffer.new()
	var sp_nrm := StreamPeerBuffer.new()
	var sp_uv := StreamPeerBuffer.new()
	var sp_idx := StreamPeerBuffer.new()

	for i in pos.size():
		var v := pos[i]
		# game Z-up (x, y, z) -> glTF Y-up (x, z, -y)
		var gp := Vector3(v.x, v.z, -v.y)
		pmin = pmin.min(gp)
		pmax = pmax.max(gp)
		sp_pos.put_float(gp.x)
		sp_pos.put_float(gp.y)
		sp_pos.put_float(gp.z)
		var n := nrm[i]
		sp_nrm.put_float(n.x)
		sp_nrm.put_float(n.z)
		sp_nrm.put_float(-n.y)
		var t := uv[i]
		sp_uv.put_float(t.x)
		sp_uv.put_float(t.y)

	for k in idx:
		sp_idx.put_u16(k)

	var blobs: Array[PackedByteArray] = []
	var views: Array[Dictionary] = []
	var bin_len := [0]

	var add_blob := func(raw: PackedByteArray, target: int = 0) -> int:
		var off: int = bin_len[0]
		var pad := (-raw.size()) % 4
		if pad < 0:
			pad += 4
		var padded := raw.duplicate()
		for _p in pad:
			padded.append(0)
		blobs.append(padded)
		bin_len[0] = off + padded.size()
		var bv := {"buffer": 0, "byteOffset": off, "byteLength": raw.size()}
		if target != 0:
			bv["target"] = target
		views.append(bv)
		return views.size() - 1

	var bv_pos: int = add_blob.call(sp_pos.data_array, 34962)
	var bv_nrm: int = add_blob.call(sp_nrm.data_array, 34962)
	var bv_uv: int = add_blob.call(sp_uv.data_array, 34962)
	var bv_idx: int = add_blob.call(sp_idx.data_array, 34963)
	var bv_img: int = add_blob.call(png_bytes, 0)
	var total_bin: int = bin_len[0]

	var acc := [
		{
			"bufferView": bv_pos, "componentType": 5126, "count": pos.size(), "type": "VEC3",
			"min": [pmin.x, pmin.y, pmin.z], "max": [pmax.x, pmax.y, pmax.z],
		},
		{"bufferView": bv_nrm, "componentType": 5126, "count": nrm.size(), "type": "VEC3"},
		{"bufferView": bv_uv, "componentType": 5126, "count": uv.size(), "type": "VEC2"},
		{"bufferView": bv_idx, "componentType": 5123, "count": idx.size(), "type": "SCALAR"},
	]

	var mat: Dictionary = {"name": mesh_name, "pbrMetallicRoughness": {"baseColorTexture": {"index": 0}, "metallicFactor": 0.0, "roughnessFactor": rough}}
	if alpha_cutout:
		mat["alphaMode"] = "MASK"
		mat["alphaCutoff"] = 0.5
		mat["doubleSided"] = true

	var j := {
		"asset": {"version": "2.0", "generator": "mod-platform roomeditor-native"},
		"scene": 0,
		"scenes": [{"nodes": [0]}],
		"nodes": [{"mesh": 0, "name": mesh_name}],
		"meshes": [{"name": mesh_name, "primitives": [{"attributes": {"POSITION": 0, "NORMAL": 1, "TEXCOORD_0": 2}, "indices": 3, "material": 0}]}],
		"materials": [mat],
		"samplers": [{"wrapS": 10497, "wrapT": 10497}],
		"textures": [{"source": 0, "sampler": 0}],
		"images": [{"bufferView": bv_img, "mimeType": "image/png"}],
		"accessors": acc,
		"bufferViews": views,
		"buffers": [{"byteLength": total_bin}],
	}

	var js := JSON.stringify(j).to_utf8_buffer()
	while js.size() % 4 != 0:
		js.append(0x20)

	var out := StreamPeerBuffer.new()
	out.put_u32(0x46546C67)
	out.put_u32(2)
	out.put_u32(28 + js.size() + total_bin)
	out.put_u32(js.size())
	out.put_u32(0x4E4F534A)
	out.put_data(js)
	out.put_u32(total_bin)
	out.put_u32(0x004E4942)
	for b in blobs:
		out.put_data(b)

	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_buffer(out.data_array)
	f.close()
	return OK


# ---------------------------------------------------------------- workspace creation
static func create(work: String, size: Vector3, room_name: String, kind := "building", props_from := "") -> String:
	if FileAccess.file_exists(work.path_join("interior.json")):
		return "%s already holds a room." % work.get_file()
	if size.x < 4.0 or size.x > 80.0 or size.y < 4.0 or size.y > 80.0 or size.z < 2.5 or size.z > 12.0:
		return "Width/depth must be 4-80 m, height 2.5-12 m."
	var err := DirAccess.make_dir_recursive_absolute(work)
	if err != OK:
		return "Could not create %s (%s)" % [work, error_string(err)]
	if kind == "building":
		return _new_building(work, size, room_name, props_from)
	return _new_sky(work, size, room_name, props_from)


static func create_blank(work: String, room_name: String, height_m := 4.0, props_from := "") -> String:
	if FileAccess.file_exists(work.path_join("interior.json")):
		return "Folder already has a room: " + work
	var kres := BuildKit.ensure_generated()
	if not kres.ok:
		return "Could not generate shared Build kit (%s)" % str(kres.err)
	var err := DirAccess.make_dir_recursive_absolute(work)
	if err != OK:
		return "Could not create %s (%s)" % [work, error_string(err)]
	DirAccess.make_dir_recursive_absolute(work.path_join("custom"))
	var H := 3.0 if is_equal_approx(height_m, 3.0) else 4.0
	var slots: Array = []
	var edits := {}
	for i in SPARES:
		slots.append({
			"slot": i,
			"model": "sky_spare",
			"position": [0.0, 0.0, 0.0],
			"rotation": [0.0, 0.0, 0.0, 1.0],
			"scale": [1.0, 1.0],
			"room": 0,
		})
		edits[str(i)] = {"hidden": true}
	RoomDoc.write_json(work.path_join("interior.json"), {
		"interior": room_name,
		"kind": "building",
		"rooms": [{"name": room_name, "bbox": [[-8.0, -8.0, 0.0], [8.0, 8.0, H]]}],
		"slots": slots,
	})
	RoomDoc.write_json(work.path_join("layout.json"), {"edits": edits})
	RoomDoc.write_json(work.path_join("source.json"), {
		"kind": "building",
		"interior": room_name,
		"shape_mode": "polygon",
		"polygon": [],
		"door_edge": {},
		"size": [0.0, 0.0, H],
		"shell_kit": true,
		"anchor": {"origin": [0.0, 0.0, 0.0], "yaw_deg": 0.0, "placeholder": true},
		"doorway": {},
	})
	_link_props(work, props_from)
	return ""


static func _link_props(work: String, props_from: String) -> void:
	if props_from == "" or not DirAccess.dir_exists_absolute(props_from):
		return
	var sp_assets := props_from.path_join("assets")
	var dst_assets := work.path_join("assets")
	if DirAccess.dir_exists_absolute(sp_assets) and not DirAccess.dir_exists_absolute(dst_assets):
		OS.execute("cmd", ["/c", "mklink", "/J", dst_assets.replace("/", "\\"), sp_assets.replace("/", "\\")])
	var sp_cat := props_from.path_join("catalog.json")
	var dst_cat := work.path_join("catalog.json")
	if FileAccess.file_exists(sp_cat) and not FileAccess.file_exists(dst_cat):
		DirAccess.copy_absolute(sp_cat, dst_cat)


static func _new_building(work: String, size: Vector3, room_name: String, props_from: String) -> String:
	var nx := maxi(1, roundi(size.x / TILE))
	var ny := maxi(1, roundi(size.y / TILE))
	var W := float(nx) * TILE
	var D := float(ny) * TILE
	var H := size.z
	var cdir := work.path_join("custom")
	DirAccess.make_dir_recursive_absolute(cdir)
	var std_h := BuildKit.height_for_building(H)
	var m_floor := "bld_floor_4m"
	var m_roof := "bld_roof_4m"
	var m_wall := "bld_wall_4m"
	var m_wall_door := "bld_wall_door_4m"
	var m_corner := "bld_corner"
	if std_h != "":
		var kres := BuildKit.ensure_generated()
		if not kres.ok:
			return "Could not generate shared Build kit (%s)" % str(kres.err)
		m_floor = "kit_bld_floor_4m"
		m_roof = "kit_bld_roof_%s" % std_h
		m_wall = "kit_bld_wall_%s" % std_h
		m_wall_door = "kit_bld_wall_door_%s" % std_h
		m_corner = "kit_bld_corner_%s" % std_h
	else:
		var atlas_png := write_atlas(cdir.path_join("bld_atlas_d.png"), H)
		var meshes := {
			"bld_floor_4m": floor_mesh(),
			"bld_roof_4m": roof_mesh(H),
			"bld_wall_4m": wall_mesh(H, false),
			"bld_wall_door_4m": wall_mesh(H, true),
			"bld_corner": corner_mesh(H),
		}
		for nm in meshes:
			var e := write_glb(cdir.path_join(nm + ".glb"), meshes[nm], atlas_png, nm, 0.9)
			if e != OK:
				return "Could not write %s.glb (%s)" % [nm, error_string(e)]

	var slots: Array = []
	var add_slot := func(model: String, x: float, y: float, z: float, yaw_deg := 0.0) -> Dictionary:
		var s := {
			"slot": slots.size(),
			"model": model,
			"position": [snappedf(x, 1e-4), snappedf(y, 1e-4), z],
			"rotation": RoomDoc.yaw_q(deg_to_rad(yaw_deg)),
			"scale": [1.0, 1.0],
			"room": 0,
		}
		slots.append(s)
		return s

	var xs: Array[float] = []
	for i in nx:
		xs.append(float(i - nx / 2) * TILE)
	var ys: Array[float] = []
	for k in ny:
		ys.append(TILE / 2.0 + float(k) * TILE)
	var xmin: float = xs[0] - TILE / 2.0
	var xmax: float = xs[-1] + TILE / 2.0
	var t := WALL_T / 2.0

	for x in xs:
		for y in ys:
			add_slot.call(m_floor, x, y, 0.0)
			add_slot.call(m_roof, x, y, 0.0)
	var door_wall := {}
	for x in xs:
		var w: Dictionary = add_slot.call(m_wall_door if is_zero_approx(x) else m_wall, x, -t, 0.0, 0.0)
		if is_zero_approx(x):
			door_wall = w
		add_slot.call(m_wall, x, D + t, 0.0, 180.0)
	for y in ys:
		add_slot.call(m_wall, xmin - t, y, 0.0, -90.0)
		add_slot.call(m_wall, xmax + t, y, 0.0, 90.0)
	for c in [[xmin - t, -t], [xmax + t, -t], [xmin - t, D + t], [xmax + t, D + t]]:
		add_slot.call(m_corner, c[0], c[1], 0.0)

	var leaf := float(RoomDoc.DOOR_MODELS[RoomDoc.DOOR_MODEL])
	var wp: Array = door_wall.get("position", [0.0, -t, 0.0])
	var door_slot_dict: Dictionary = add_slot.call(RoomDoc.DOOR_MODEL, float(wp[0]) - leaf / 2.0, float(wp[1]), 0.0, 0.0)
	var door_slot := int(door_slot_dict.slot)

	for _s in SPARES:
		add_slot.call("sky_spare", 0.0, D / 2.0, 0.0)

	var edits := {}
	for s in slots:
		if s.model == "sky_spare":
			edits[str(s.slot)] = {"hidden": true}

	RoomDoc.write_json(work.path_join("interior.json"), {
		"interior": room_name,
		"kind": "building",
		"rooms": [{"name": room_name, "bbox": [[xmin, 0.0, 0.0], [xmax, D, H]]}],
		"slots": slots,
	})
	RoomDoc.write_json(work.path_join("layout.json"), {"edits": edits})
	RoomDoc.write_json(work.path_join("source.json"), {
		"kind": "building",
		"interior": room_name,
		"size": [W, D, H],
		"shell_kit": std_h != "",
		"anchor": {"origin": [0.0, 0.0, 0.0], "yaw_deg": 0.0, "placeholder": true},
		"doorway": {"door_slot": door_slot, "door_model": RoomDoc.DOOR_MODEL},
	})
	_link_props(work, props_from)
	# No build here: the checklist must say "Not built yet." until the user builds (and the
	# anchor is still a placeholder at creation, so an early spawns.json would spawn at 0, 0, 0).
	var doc := RoomDoc.new()
	return doc.open_dir(work)


static func _new_sky(work: String, size: Vector3, room_name: String, props_from: String) -> String:
	var nx := maxi(1, roundi(size.x / TILE))
	var ny := maxi(1, roundi(size.y / TILE))
	var W := float(nx) * TILE
	var D := float(ny) * TILE
	var H := size.z
	var cdir := work.path_join("custom")
	DirAccess.make_dir_recursive_absolute(cdir)

	var tex_imgs := {
		"carpet": tex_carpet(512),
		"wall": tex_wall(512),
		"ceiling": tex_ceiling(256),
	}
	var tex_pngs := {}
	for tk in tex_imgs:
		var im: Image = tex_imgs[tk]
		im.save_png(cdir.path_join("sky_%s_d.png" % tk))
		tex_pngs[tk] = im.save_png_to_buffer()

	for piece in SKY_PIECES:
		var sp: Array = SKY_PIECES[piece]
		var sz: float = H if float(sp[2]) < 0.0 else float(sp[2])
		var m := box_mesh(float(sp[0]), float(sp[1]), sz, float(sp[3]), float(sp[5]))
		var e := write_glb(cdir.path_join(piece + ".glb"), m, tex_pngs[sp[4]], piece, 0.85)
		if e != OK:
			return "Could not write %s.glb (%s)" % [piece, error_string(e)]

	var slots: Array = []
	var add_slot := func(model: String, x: float, y: float, z: float) -> void:
		slots.append({
			"slot": slots.size(),
			"model": model,
			"position": [snappedf(x, 1e-4), snappedf(y, 1e-4), z],
			"rotation": [0.0, 0.0, 0.0, 1.0],
			"scale": [1.0, 1.0],
			"room": 0,
		})

	var x0 := -W / 2.0 + TILE / 2.0
	var y0 := -D / 2.0 + TILE / 2.0
	for i in nx:
		for k in ny:
			add_slot.call("sky_floor_4m_shell", x0 + float(i) * TILE, y0 + float(k) * TILE, 0.0)
			add_slot.call("sky_ceiling_4m_shell", x0 + float(i) * TILE, y0 + float(k) * TILE, H)
	for i in nx:
		add_slot.call("sky_wall_x_4m_shell", x0 + float(i) * TILE, -D / 2.0 - 0.1, 0.0)
		add_slot.call("sky_wall_x_4m_shell", x0 + float(i) * TILE, D / 2.0 + 0.1, 0.0)
	for k in ny:
		add_slot.call("sky_wall_y_4m_shell", -W / 2.0 - 0.1, y0 + float(k) * TILE, 0.0)
		add_slot.call("sky_wall_y_4m_shell", W / 2.0 + 0.1, y0 + float(k) * TILE, 0.0)

	for _s in SPARES:
		add_slot.call("sky_spare", 0.0, 0.0, 0.0)

	var edits := {}
	for s in slots:
		if s.model == "sky_spare":
			edits[str(s.slot)] = {"hidden": true}

	RoomDoc.write_json(work.path_join("interior.json"), {
		"interior": room_name,
		"kind": "sky",
		"rooms": [{"name": room_name, "bbox": [[-W / 2.0, -D / 2.0, 0.0], [W / 2.0, D / 2.0, H]]}],
		"slots": slots,
	})
	RoomDoc.write_json(work.path_join("layout.json"), {"edits": edits})
	RoomDoc.write_json(work.path_join("source.json"), {
		"kind": "sky",
		"interior": room_name,
		"size": [W, D, H],
		"world": {
			"origin": SKY_ORIGIN,
			"yaw_deg": 0.0,
			"evidence": "chosen open sky; check in game that nothing of the map is within the room",
		},
	})
	_link_props(work, props_from)
	# No build here either (see _new_building): Build, not create, writes spawns.json.
	var doc := RoomDoc.new()
	return doc.open_dir(work)
