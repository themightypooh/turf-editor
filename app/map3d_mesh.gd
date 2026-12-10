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


## Triangles [first, first + triangles) of a block mesh; all of them by default.
static func blocks(raw: PackedByteArray, first := 0, triangles := -1) -> Array:
	if raw.is_empty() or raw.size() % 48 != 0:
		return []
	if triangles < 0:
		triangles = raw.size() / 48 - first
	if first < 0 or triangles <= 0 or (first + triangles) * 48 > raw.size():
		return []
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colours := PackedColorArray()
	var count := triangles * 3
	var base := first * 48
	vertices.resize(count)
	normals.resize(count)
	colours.resize(count)
	for i in range(0, count, 3):
		for j in range(i, i + 3):
			var at := base + j * 16
			vertices[j] = Vector3(raw.decode_float(at), raw.decode_float(at + 8), raw.decode_float(at + 4))
			colours[j] = Color8(raw[at + 12], raw[at + 13], raw[at + 14], raw[at + 15])
		var normal := (vertices[i + 2] - vertices[i]).cross(vertices[i + 1] - vertices[i]).normalized()
		normals[i] = normal
		normals[i + 1] = normal
		normals[i + 2] = normal
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colours
	return arrays


## Triangles [first, first + triangles) of a Godot-layout block mesh
## (`godot-pn8c`: every position as f32 triples, then every flat normal as
## RGBA8 snorm, then RGBA8 colours) out of `total`. Only slices and native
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
