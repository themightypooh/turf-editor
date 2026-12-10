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


static func terrain(heights: PackedFloat32Array, cols: int, rows: int, step: float) -> Array:
	if heights.size() != cols * rows:
		return []
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var uv := PackedVector2Array()
	var indices := PackedInt32Array()
	vertices.resize(cols * rows)
	normals.resize(cols * rows)
	uv.resize(cols * rows)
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
			uv[i] = Vector2(float(x) / (cols - 1), float(y) / (rows - 1))
			if x == cols - 1 or y == rows - 1:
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
	arrays[Mesh.ARRAY_INDEX] = indices
	return arrays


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


static func material(image: Image) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = ImageTexture.create_from_image(image)
	# Keep street paint and curbs crisp at the oblique camera angle.
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	mat.roughness = 1.0
	mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	return mat


static func instance(arrays: Array, mat: Material) -> MeshInstance3D:
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = mat
	return node
