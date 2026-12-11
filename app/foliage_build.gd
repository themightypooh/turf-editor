## Builds the 3D map's vegetation from the real plant models.
##
##   Godot --headless --path . --script res://app/foliage_build.gd -- \
##   or: TURF.exe --headless -- --turf-foliage <game-dir> <sixng.exe> <sixng-work> [--probe] [--src <dir>] [--out <foliage.bin>]
##
## Each species' model is extracted from the player's own game into
## build/map/foliage-src (the build cache). The real branches and leaf cards
## are kept and drawn as an untextured clay model: one flat colour for wood,
## one for leaves, with the leaf outlines cut by a mask made from the model's
## texture alpha. Like the clay buildings, the result (map3d/island/
## foliage.bin) is a local build output: nothing from the game is committed
## to the repository or put in deliver/.
extends SceneTree

const Foliage := preload("res://app/map3d_foliage.gd")
const SOURCE := "res://build/map/foliage-src"
const OUTPUT := "res://map3d/island/foliage.bin"
## Wood weld size in metres and leaf-card budget, per level of detail.
const WOOD_WELD := [0.05, 0.1, 0.16]
const WOOD_CAP := [4000, 900, 220]
const LEAF_CAP := [6000, 2000, 700]
## Leaf silhouettes are simplified, not copied: the texture alpha is blurred
## by this many texels (of 256) and re-cut, so individual leaves melt into
## smooth lobed masses and clean frond shapes.
const SIMPLIFY := 7
## Palm fronds are thin and feathered: a lighter touch keeps their shape.
const SIMPLIFY_PALM := 2
var _simplify := SIMPLIFY
## Fewer cards further out grow to keep the crown full, but never past this
## size: a card larger than it stays as it is.
const MAX_CARD := 4.0
## Leaf masks: one cell per source texture in a square alpha atlas.
const MASK_CELL := 256
const ATLAS_CELLS := 8

var _images := {}
var _cells := {}
var _atlas := Image.create_empty(MASK_CELL * ATLAS_CELLS, MASK_CELL * ATLAS_CELLS, false, Image.FORMAT_L8)


func _initialize() -> void:
	run.call_deferred()


## The exit code, for TURF.exe's --turf-foliage (the packaged exe ignores --script and runs
## this tree as a plain object from main.gd).
var exit_code := -1


func _quit(code: int) -> void:
	exit_code = code
	quit(code)


func run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0 and args[0] == "--turf-foliage":
		args = args.slice(1)
	if args.size() < 3:
		printerr("Usage: -- <game-dir> <sixng.exe> <sixng-work> [--probe]")
		_quit(2)
		return
	var probe := args.has("--probe")
	## --src <dir> / --out <file>: TURF's in-app map build writes into the player's TURF folder.
	var source := _flag(args, "--src", ProjectSettings.globalize_path(SOURCE))
	var output := _flag(args, "--out", OUTPUT)
	if not _extract(args[0], args[1], args[2], source):
		_quit(1)
		return
	var out := PackedByteArray()
	var started := Time.get_ticks_msec()
	out.append_array("FLG2".to_ascii_buffer())
	_u32(out, Foliage.SPECIES.size())
	for entry: Array in Foliage.SPECIES:
		var model := _model_path(source, entry[2])
		if model == "":
			printerr("No model for ", entry[2])
			_quit(1)
			return
		_simplify = SIMPLIFY_PALM if entry[0] == Foliage.KIND_PALM else SIMPLIFY
		var parts := _read(model, probe)
		if parts.is_empty():
			_quit(1)
			return
		var built := _plant(parts)
		var size: Vector2 = built[0]
		print("SPECIES %-34s width %5.1f m height %5.1f m  triangles close/mid/far %s" % [entry[2], size.x, size.y,
			str(built[2])])
		_f32(out, size.x)
		_f32(out, size.y)
		for level: PackedByteArray in built[1]:
			out.append_array(level)
	_u32(out, _atlas.get_width())
	out.append_array(_atlas.get_data())
	var packed := PackedByteArray()
	_u32(packed, out.size())
	packed.append_array(out.compress(FileAccess.COMPRESSION_ZSTD))
	DirAccess.make_dir_recursive_absolute(output.get_base_dir())
	var file := FileAccess.open(output, FileAccess.WRITE)
	file.store_buffer(packed)
	file.close()
	print("FOLIAGE %d species, %d leaf masks, %d bytes, %.1f s" % [Foliage.SPECIES.size(), _cells.size(),
		packed.size(), (Time.get_ticks_msec() - started) / 1000.0])
	_quit(0)


# ---------------------------------------------------------- extraction ----

func _flag(args: PackedStringArray, name: String, fallback: String) -> String:
	var i := args.find(name)
	return args[i + 1] if i >= 0 and i + 1 < args.size() else fallback


func _model_path(source: String, name: String) -> String:
	var root := source.path_join("models/levels")
	if not DirAccess.dir_exists_absolute(root):
		return ""
	for folder in DirAccess.get_directories_at(root):
		if folder.begins_with(name + "_") and FileAccess.file_exists(root.path_join(folder).path_join("model.glb")):
			return root.path_join(folder).path_join("model.glb")
	return ""


## Extracts every species model that is not in the cache yet, in one run.
func _extract(game: String, sixng: String, work: String, source: String) -> bool:
	var missing := PackedStringArray()
	for entry: Array in Foliage.SPECIES:
		if _model_path(source, entry[2]) == "" and not missing.has(entry[2]):
			missing.append(entry[2])
	if missing.is_empty():
		return true
	DirAccess.make_dir_recursive_absolute(source)
	var output := []
	var code := OS.execute(sixng, ["--game", game, "extract", "--work", work, "--kind", "rageobj",
		"--name", "^(" + "|".join(missing) + ")$", "--lod", "0", "--tex", "png", "--quiet", "-o", source,
		"levels.rpf"], output, true)
	print("EXTRACT %d models, exit %d" % [missing.size(), code])
	if code != 0:
		printerr("\n".join(output))
	return code == 0


# ------------------------------------------------------------- reading ----

## Wood triangles [points, colour] and leaf triangles [points, colour, uvs
## in the mask atlas], in model space.
func _read(path: String, probe: bool) -> Dictionary:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_file(path, state) != OK:
		printerr("Could not read ", path)
		return {}
	var scene: Node = doc.generate_scene(state)
	var wood := []
	var leaves := []
	for node in scene.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		var xf := _to_root(mi, scene)
		for s in mi.mesh.get_surface_count():
			var arrays := mi.mesh.surface_get_arrays(s)
			var material := mi.get_active_material(s) as BaseMaterial3D
			var image := _albedo(material)
			var tint := material.albedo_color if material != null else Color.WHITE
			var leafy := _is_leaf(material, image)
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var uvs := PackedVector2Array() if arrays[Mesh.ARRAY_TEX_UV] == null else arrays[Mesh.ARRAY_TEX_UV] as PackedVector2Array
			var index := PackedInt32Array() if arrays[Mesh.ARRAY_INDEX] == null else arrays[Mesh.ARRAY_INDEX] as PackedInt32Array
			if index.is_empty():
				for i in verts.size():
					index.append(i)
			var cell := _mask_cell(image) if leafy and not uvs.is_empty() else -1
			if probe:
				print("  surface %s/%d tris %d leaf %s cell %d" % [mi.name, s, index.size() / 3, leafy, cell])
			var colour := _mean(image, tint)
			for t in range(0, index.size() - 2, 3):
				var p := [xf * verts[index[t]], xf * verts[index[t + 1]], xf * verts[index[t + 2]]]
				if cell >= 0:
					var uv := [_atlas_uv(uvs[index[t]], cell), _atlas_uv(uvs[index[t + 1]], cell),
						_atlas_uv(uvs[index[t + 2]], cell)]
					leaves.append([p, colour, uv])
				elif not leafy:
					wood.append([p, colour])
	scene.free()
	return {"wood": wood, "leaves": leaves}


func _to_root(node: Node3D, root: Node) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var n: Node = node
	while n != null and n != root:
		if n is Node3D:
			xf = (n as Node3D).transform * xf
		n = n.get_parent()
	return xf


func _albedo(material: BaseMaterial3D) -> Image:
	if material == null or material.albedo_texture == null:
		return null
	var texture := material.albedo_texture
	if _images.has(texture):
		return _images[texture]
	var image := texture.get_image()
	if image != null:
		image = image.duplicate()
		if image.is_compressed():
			image.decompress()
		image.convert(Image.FORMAT_RGBA8)
		image.resize(MASK_CELL, MASK_CELL, Image.INTERPOLATE_LANCZOS)
	_images[texture] = image
	return image


func _is_leaf(material: BaseMaterial3D, image: Image) -> bool:
	if material == null:
		return false
	if material.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
		return true
	if image == null:
		return false
	var holes := 0
	for y in range(0, MASK_CELL, 16):
		for x in range(0, MASK_CELL, 16):
			holes += int(image.get_pixel(x, y).a < 0.5)
	return holes > 20


## Mean colour of the opaque texels, times the material colour.
static func _mean(image: Image, tint: Color) -> Color:
	if image == null:
		return tint
	var sum := Color(0, 0, 0, 0)
	for y in range(0, image.get_height(), 4):
		for x in range(0, image.get_width(), 4):
			var px := image.get_pixel(x, y)
			if px.a >= 0.5:
				sum += Color(px.r, px.g, px.b, 1.0)
	if sum.a == 0.0:
		return tint
	return Color(sum.r / sum.a * tint.r, sum.g / sum.a * tint.g, sum.b / sum.a * tint.b)


## The atlas cell holding this texture's alpha as a leaf-outline mask.
func _mask_cell(image: Image) -> int:
	if image == null:
		return -1
	if _cells.has(image):
		return _cells[image]
	var cell := _cells.size()
	if cell >= ATLAS_CELLS * ATLAS_CELLS:
		push_warning("Leaf mask atlas is full")
		return -1
	var origin := Vector2i(cell % ATLAS_CELLS, cell / ATLAS_CELLS) * MASK_CELL
	var alpha := PackedFloat32Array()
	alpha.resize(MASK_CELL * MASK_CELL)
	for y in MASK_CELL:
		for x in MASK_CELL:
			alpha[y * MASK_CELL + x] = image.get_pixel(x, y).a
	alpha = _blur(_blur(alpha, _simplify, true), _simplify, false)
	for y in MASK_CELL:
		for x in MASK_CELL:
			# Re-cut with a soft edge; the shader's 0.5 scissor makes it crisp.
			var a := smoothstep(0.3, 0.5, alpha[y * MASK_CELL + x])
			_atlas.set_pixel(origin.x + x, origin.y + y, Color(a, a, a))
	_cells[image] = cell
	return cell


## Box blur of a square mask along one axis, clamped at the edges.
static func _blur(src: PackedFloat32Array, r: int, horizontal: bool) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(src.size())
	var n := MASK_CELL
	for line in n:
		var sum := 0.0
		for k in range(-r, r + 1):
			var i := clampi(k, 0, n - 1)
			sum += src[line * n + i] if horizontal else src[i * n + line]
		for i in n:
			out[line * n + i if horizontal else i * n + line] = sum / (2 * r + 1)
			var add := clampi(i + r + 1, 0, n - 1)
			var drop := clampi(i - r, 0, n - 1)
			sum += (src[line * n + add] - src[line * n + drop]) if horizontal else (src[add * n + line] - src[drop * n + line])
	return out


static func _atlas_uv(uv: Vector2, cell: int) -> Vector2:
	var inner := Vector2(clampf(fposmod(uv.x, 1.0), 0.004, 0.996), clampf(fposmod(uv.y, 1.0), 0.004, 0.996))
	return (Vector2(cell % ATLAS_CELLS, cell / ATLAS_CELLS) + inner) / ATLAS_CELLS


# ------------------------------------------------------------ building ----

## [Vector2(width, height), [close, mid, far] encoded levels, [triangles]].
func _plant(parts: Dictionary) -> Array:
	var lo := Vector3(INF, INF, INF)
	var hi := Vector3(-INF, -INF, -INF)
	for group in ["wood", "leaves"]:
		for tri: Array in parts[group]:
			for p: Vector3 in tri[0]:
				lo = lo.min(p)
				hi = hi.max(p)
	var half := maxf(maxf(absf(lo.x), absf(hi.x)), maxf(absf(lo.z), absf(hi.z)))
	var base := lo.y
	var height := hi.y - base
	var scale := Vector3(0.5 / half, 1.0 / height, 0.5 / half)
	var leaf := _leaf_colour(parts["leaves"])
	var cards := _cards(parts["leaves"])
	var levels := []
	var counts := []
	for lod in Foliage.LODS:
		var mesh := _Mesh.new()
		_wood(mesh, parts["wood"], lod, base, height)
		_leaves(mesh, cards, lod, leaf, base, height)
		counts.append(mesh.indices.size() / 3)
		levels.append(mesh.encode(base, scale))
	return [Vector2(half * 2.0, height), levels, counts]


class _Mesh:
	var positions := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()

	func vertex(p: Vector3, n: Vector3, c: Color, uv := Vector2.ZERO) -> int:
		positions.append(p)
		normals.append(n)
		colors.append(c)
		uvs.append(uv)
		return positions.size() - 1

	## u32 vertex and index counts, then per vertex 3 f32 position, 3 i8
	## normal + 1 pad, RGBA8 colour (alpha 0 = wood, 255 = leaf), 2 f32
	## mask UV, then u16 or u32 indices. Positions are normalised to the unit
	## plant footprint.
	func encode(base: float, scale: Vector3) -> PackedByteArray:
		var out := PackedByteArray()
		out.resize(8)
		out.encode_u32(0, positions.size())
		out.encode_u32(4, indices.size())
		var v := PackedByteArray()
		v.resize(positions.size() * 28)
		for i in positions.size():
			var p := Vector3(positions[i].x * scale.x, (positions[i].y - base) * scale.y, positions[i].z * scale.z)
			var n := normals[i].normalized()
			var o := i * 28
			v.encode_float(o, p.x)
			v.encode_float(o + 4, p.y)
			v.encode_float(o + 8, p.z)
			v.encode_s8(o + 12, int(round(n.x * 127.0)))
			v.encode_s8(o + 13, int(round(n.y * 127.0)))
			v.encode_s8(o + 14, int(round(n.z * 127.0)))
			v.encode_u32(o + 16, colors[i].to_abgr32())
			v.encode_float(o + 20, uvs[i].x)
			v.encode_float(o + 24, uvs[i].y)
		out.append_array(v)
		var wide := positions.size() > 65535
		var ix := PackedByteArray()
		ix.resize(indices.size() * (4 if wide else 2))
		for i in indices.size():
			if wide:
				ix.encode_u32(i * 4, indices[i])
			else:
				ix.encode_u16(i * 2, indices[i])
		out.append_array(ix)
		return out


## Clay colour for bark and roots: the real hue, calm and mid-toned.
static func _wood_colour(c: Color) -> Color:
	return Color.from_hsv(c.h, clampf(c.s * 0.6, 0.06, 0.32), clampf(c.v * 1.15, 0.36, 0.56), 0.0)


## One clay green per species, from the real leaves' mean colour.
static func _leaf_colour(leaves: Array) -> Color:
	var sum := Color(0, 0, 0, 0)
	for tri: Array in leaves:
		sum += Color(tri[1].r, tri[1].g, tri[1].b, 1.0)
	if sum.a == 0.0:
		return Color(0.36, 0.5, 0.3)
	var c := Color(sum.r / sum.a, sum.g / sum.a, sum.b / sum.a)
	var h := lerpf(c.h, 0.27, 0.3) if absf(c.h - 0.27) < 0.2 else c.h
	return Color.from_hsv(h, clampf(c.s * 0.8, 0.22, 0.5), clampf(c.v * 1.1, 0.34, 0.58), 1.0)


## A card's clay colour: green parts take the species green; bark-like cut
## outs (palm boots, crownshafts, husks) take the wood clay of their hue.
static func _card_colour(real: Color, green: Color) -> Color:
	if real.s < 0.18 or real.h < 0.12 or real.h > 0.5:
		var wood := _wood_colour(real)
		return Color(wood.r, wood.g, wood.b, 1.0)
	return green


## Welds the woody triangles to a grid: twigs collapse, trunks, limbs and
## roots keep their real course. Further out only the largest wood stays.
func _wood(mesh: _Mesh, tris: Array, lod: int, base: float, height: float) -> void:
	var weld: float = WOOD_WELD[lod]
	var cells := {}
	var sums := []
	var cols := []
	var faces := []
	for tri: Array in tris:
		var ids := []
		for p: Vector3 in tri[0]:
			var key := Vector3i((p / weld).floor())
			if not cells.has(key):
				cells[key] = sums.size()
				sums.append(Vector4.ZERO)
				cols.append(Color(0, 0, 0, 0))
			var i: int = cells[key]
			sums[i] += Vector4(p.x, p.y, p.z, 1.0)
			cols[i] += Color(tri[1].r, tri[1].g, tri[1].b, 1.0)
			ids.append(i)
		if ids[0] != ids[1] and ids[1] != ids[2] and ids[0] != ids[2]:
			faces.append(ids)
	var seen := {}
	var kept := []
	for f: Array in faces:
		var key := f.duplicate()
		key.sort()
		if not seen.has(key):
			seen[key] = true
			kept.append(f)
	if kept.size() > WOOD_CAP[lod]:
		# Trunks and main limbs are the largest wood faces; twigs go first.
		kept.sort_custom(func(a, b): return _area(sums, a) > _area(sums, b))
		kept.resize(WOOD_CAP[lod])
	var face_normals := {}
	for f: Array in kept:
		var p0 := _centroid(sums[f[0]])
		var n := (_centroid(sums[f[1]]) - p0).cross(_centroid(sums[f[2]]) - p0)
		for i: int in f:
			face_normals[i] = face_normals.get(i, Vector3.ZERO) + n
	var remap := {}
	for f: Array in kept:
		for i: int in f:
			if not remap.has(i):
				var c: Color = cols[i]
				var colour := _wood_colour(Color(c.r / c.a, c.g / c.a, c.b / c.a))
				var p := _centroid(sums[i])
				var shade := 0.78 + 0.22 * clampf((p.y - base) / maxf(height * 0.4, 0.5), 0.0, 1.0)
				remap[i] = mesh.vertex(p, face_normals[i], Color(colour.r * shade, colour.g * shade, colour.b * shade, 0.0))
			mesh.indices.append(remap[i])


static func _centroid(s: Vector4) -> Vector3:
	return Vector3(s.x, s.y, s.z) / s.w


static func _area(sums: Array, f: Array) -> float:
	var p0 := _centroid(sums[f[0]])
	return (_centroid(sums[f[1]]) - p0).cross(_centroid(sums[f[2]]) - p0).length()


## Leaf triangles grouped into whole cards (triangles sharing a corner).
static func _cards(tris: Array) -> Array:
	var parent := range(tris.size())
	var find := func(i: int) -> int:
		while parent[i] != i:
			parent[i] = parent[parent[i]]
			i = parent[i]
		return i
	var corners := {}
	for t in tris.size():
		for p: Vector3 in tris[t][0]:
			var key := Vector3i((p * 500.0).round())
			if corners.has(key):
				var a: int = find.call(t)
				var b: int = find.call(corners[key])
				if a != b:
					parent[a] = b
			else:
				corners[key] = t
	var groups := {}
	for t in tris.size():
		var root: int = find.call(t)
		if not groups.has(root):
			groups[root] = []
		groups[root].append(tris[t])
	return groups.values()


## Real leaf cards: all of them close up; further out an even subset, each
## card scaled about its centre so the crown keeps its fullness.
func _leaves(mesh: _Mesh, cards: Array, lod: int, colour: Color, base: float, height: float) -> void:
	var total := 0
	for card: Array in cards:
		total += card.size()
	var keep := minf(1.0, float(LEAF_CAP[lod]) / maxf(1.0, total))
	var grow := clampf(1.0 / sqrt(keep), 1.0, 3.2)
	# Cards that cover the most leaf per triangle first (palm fronds, broad
	# leaf sprays), until the level's triangle budget is spent.
	var order := range(cards.size())
	var areas := cards.map(func(card: Array) -> float:
		var sum := 0.0
		for tri: Array in card:
			sum += ((tri[0][1] - tri[0][0]) as Vector3).cross(tri[0][2] - tri[0][0]).length()
		return sum / card.size())
	order.sort_custom(func(a: int, b: int) -> bool: return areas[a] > areas[b])
	var budget: int = LEAF_CAP[lod]
	for i: int in order:
		var card: Array = cards[i]
		if budget <= 0:
			break
		budget -= card.size()
		var centre := Vector3.ZERO
		var n := 0
		for tri: Array in card:
			for p: Vector3 in tri[0]:
				centre += p
				n += 1
		centre /= n
		var extent := 0.0
		for tri: Array in card:
			for p: Vector3 in tri[0]:
				extent = maxf(extent, p.distance_to(centre))
		var g := clampf(MAX_CARD / maxf(extent * 2.0, 0.01), 1.0, grow)
		# Crown tops catch the sun; the inside of the crown is a little darker.
		var rise := clampf((centre.y - base) / maxf(height, 0.1), 0.0, 1.0)
		var shade := 0.82 + 0.26 * rise
		var tone := _card_colour(card[0][1], colour)
		var c := Color(tone.r * shade, tone.g * shade, tone.b * shade, 1.0)
		for tri: Array in card:
			var p: Array = tri[0]
			var q := [centre + (p[0] - centre) * g, centre + (p[1] - centre) * g, centre + (p[2] - centre) * g]
			var face := ((q[1] - q[0]) as Vector3).cross(q[2] - q[0]).normalized()
			# Leaf normals lean outward from the crown so it shades as a mass.
			var out := ((centre - Vector3(0.0, base + height * 0.6, 0.0)).normalized() + Vector3.UP * 0.3).normalized()
			var normal := (out * 0.7 + face * 0.3).normalized()
			for k in 3:
				mesh.indices.append(mesh.vertex(q[k], normal, c, tri[2][k]))


static func _u32(out: PackedByteArray, value: int) -> void:
	var at := out.size()
	out.resize(at + 4)
	out.encode_u32(at, value)


static func _f32(out: PackedByteArray, value: float) -> void:
	var at := out.size()
	out.resize(at + 4)
	out.encode_float(at, value)
