## CPU-only decoding and geometry preparation shared by the 3D view loaders.
extends RefCounted

static func read_packed(path: String, length: int) -> PackedByteArray:
	if length == 0:
		return PackedByteArray()
	var packed := FileAccess.get_file_as_bytes(path)
	if packed.size() < 4 or packed.decode_u32(0) != length:
		return PackedByteArray()
	return packed.slice(4).decompress(length, FileAccess.COMPRESSION_ZSTD)


static func webp(path: String) -> Image:
	var image := Image.new()
	if image.load_webp_from_buffer(FileAccess.get_file_as_bytes(path)) != OK:
		return null
	return image


## Baked BC7 ground (".gbc7"): "TGB7", then side, mip levels and raw byte
## count as u32 LE, then one zstd frame holding every mip level, largest
## first, ready for the GPU (the exe cannot compress textures itself).
static func bc7(path: String) -> Image:
	var packed := FileAccess.get_file_as_bytes(path)
	if packed.size() < 16 or packed.slice(0, 4).get_string_from_ascii() != "TGB7":
		return null
	var side := packed.decode_u32(4)
	var raw_size := packed.decode_u32(12)
	var raw := packed.slice(16).decompress(raw_size, FileAccess.COMPRESSION_ZSTD)
	if raw.size() != raw_size:
		return null
	if raw_size != _bptc_size(side):
		push_error("Ground %s: %d BC7 bytes are not a %d px mip chain." % [path, raw_size, side])
		return null
	var image := Image.create_from_data(side, side, true, Image.FORMAT_BPTC_RGBA, raw)
	if image == null or image.is_empty():
		# The baker writes mips down to 1x1; should this Godot stop its BPTC
		# chain at one 4x4 block, drop the last two levels (one block each).
		image = Image.create_from_data(side, side, true, Image.FORMAT_BPTC_RGBA, raw.slice(0, raw_size - 32))
	return image if image != null and not image.is_empty() else null


## Bytes of a square BPTC image with mipmaps as the baker writes it: every
## level halves to 1x1, each padded to whole 4x4 blocks of 16 bytes.
static func _bptc_size(side: int) -> int:
	var total := 0
	var s := side
	while true:
		var blocks := (s + 3) >> 2
		total += blocks * blocks * 16
		if s == 1:
			break
		s = s >> 1
	return total


static func terrain(heights: PackedFloat32Array, cols: int, rows: int, step: float, uv_padding := 0.0, compact := false) -> Array:
	if heights.size() != cols * rows:
		return []
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var uv := PackedVector2Array()
	var indices := PackedInt32Array()
	vertices.resize(cols * rows)
	normals.resize(cols * rows)
	uv.resize(cols * rows)
	if not compact:
		indices.resize(6 * (cols - 1) * (rows - 1))
	var written := 0
	for y in rows:
		var north := maxi(0, y - 1) * cols
		var south := mini(y + 1, rows - 1) * cols
		for x in cols:
			var i := y * cols + x
			var dx := heights[y * cols + mini(x + 1, cols - 1)] - heights[y * cols + maxi(0, x - 1)]
			var dz := heights[south + x] - heights[north + x]
			vertices[i] = Vector3(x * step, heights[i], y * step)
			normals[i] = Vector3(-dx, 2.0 * step, -dz).normalized()
			uv[i] = Vector2.ONE * uv_padding + Vector2(float(x) / (cols - 1), float(y) / (rows - 1)) * (1.0 - 2.0 * uv_padding)
			if compact or x == cols - 1 or y == rows - 1:
				continue
			indices[written] = i
			indices[written + 1] = i + 1
			indices[written + 2] = i + cols
			indices[written + 3] = i + 1
			indices[written + 4] = i + cols + 1
			indices[written + 5] = i + cols
			written += 6
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_INDEX] = _compact_ground_indices(cols, rows) if compact else indices
	return arrays


## Coalesce 2×2 cells in the interior. Edge fans retain the full-resolution
## seam vertices so adjacent tiles still share the same boundary profile.
static func _compact_ground_indices(cols: int, rows: int) -> PackedInt32Array:
	var indices := PackedInt32Array()
	for y in range(0, rows - 1, 2):
		for x in range(0, cols - 1, 2):
			var a := y * cols + x
			var b := a + 2
			var c := a + 2 * cols
			var d := c + 2
			if x > 0 and y > 0 and x < cols - 3 and y < rows - 3:
				indices.append_array([a, b, c, b, d, c])
				continue
			var rim := PackedInt32Array([a])
			if y == 0:
				rim.append(a + 1)
			rim.append(b)
			if x == cols - 3:
				rim.append(b + cols)
			rim.append(d)
			if y == rows - 3:
				rim.append(c + 1)
			rim.append(c)
			if x == 0:
				rim.append(a + cols)
			var center := a + cols + 1
			for i in rim.size():
				indices.append_array([center, rim[i], rim[(i + 1) % rim.size()]])
	return indices


## Triangles [first, first + triangles) of a payload body (godot layout:
## every position as f32 triples east/elevation/south, then every flat
## normal as RGBA8 snorm, then RGBA8 colours) out of `total`. Only slices
## and native
## conversions: no per-vertex script, so even million-triangle tiles decode
## in milliseconds. Normals go to CUSTOM1 and colours to CUSTOM0 for
## map3d_blocks.gdshader, which sets NORMAL from CUSTOM1.
static func blocks_godot(raw: PackedByteArray, total: int, first := 0, triangles := -1) -> Array:
	if triangles < 0:
		triangles = total - first
	if raw.size() != total * GODOT_TRIANGLE_BYTES or first < 0 or triangles <= 0 or first + triangles > total:
		return []
	var a := first * 36
	var b := (first + triangles) * 36
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = raw.slice(a, b).to_vector3_array()
	arrays[Mesh.ARRAY_CUSTOM1] = raw.slice(total * 36 + first * 12, total * 36 + (first + triangles) * 12)
	arrays[Mesh.ARRAY_CUSTOM0] = raw.slice(total * 48 + first * 12, total * 48 + (first + triangles) * 12)
	return arrays


## Bytes per triangle in the `godot-pn8c` layout: 3 x (12 position + 4 normal + 4 colour).
const GODOT_TRIANGLE_BYTES := 60
const GODOT_FLAGS := (Mesh.ARRAY_CUSTOM_RGBA8_UNORM << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT) \
	| (Mesh.ARRAY_CUSTOM_RGBA8_SNORM << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT)


static func instance(arrays: Array, mat: Material) -> MeshInstance3D:
	var mesh := ArrayMesh.new()
	var flags := GODOT_FLAGS if arrays[Mesh.ARRAY_CUSTOM0] != null else 0
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, flags)
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = mat
	return node

## Payload (.t3) header: 64 bytes, magic "TMP1", u32 version, u32 submesh
## count (3: opaque, glass, road), then 3 x (u32 first_triangle, u32
## triangle_count). Returns [total_triangles, [[first, count], ...]] for a
## decompressed payload, or [] if the header or size does not check out.
## The body after the header is the godot layout blocks_godot() slices.
const PAYLOAD_HEADER_BYTES := 64


static func payload_ranges(raw: PackedByteArray) -> Array:
	if raw.size() < PAYLOAD_HEADER_BYTES or raw.slice(0, 4).get_string_from_ascii() != "TMP1":
		return []
	if raw.decode_u32(4) != 1 or raw.decode_u32(8) != 3:
		return []
	var ranges := []
	var total := 0
	for i in 3:
		var first := raw.decode_u32(12 + i * 8)
		var count := raw.decode_u32(16 + i * 8)
		if first != total:
			return []
		ranges.append([first, count])
		total += count
	if raw.size() != PAYLOAD_HEADER_BYTES + total * GODOT_TRIANGLE_BYTES:
		return []
	return [total, ranges]
