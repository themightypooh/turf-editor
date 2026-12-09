## Model cache: loads each model's .glb once (on worker threads), gives back a template the slots copy,
## and its bounds in slot space (Z up, like the game). Textures come from the editor's pre-scaled copies
## (assets\textures_512, textures_256 for normal/material maps), as the browser editor's server sent them.
class_name ModelCache
extends Node

signal model_ready(model: String)
signal progress(done: int, total: int)

const MAX_TASKS := 16
const PLACEHOLDER := AABB(Vector3(-0.2, -0.2, 0.0), Vector3(0.4, 0.4, 0.4))

var doc: RoomDoc
var templates := {}     # model -> Node3D (null: no model file / failed)
var boxes := {}         # model -> AABB, slot space
var total := 0
var done := 0
var _queue: Array = []
var _queued := {}
var _tasks := {}        # task id -> model
var _results := {}      # model -> Node3D, filled by the workers
var _mutex := Mutex.new()
var _tri := {}          # Mesh -> TriangleMesh (picking)


func request(model: String, urgent := false) -> void:
	if templates.has(model):
		return
	if _queued.has(model):
		if urgent and _queue.has(model):
			_queue.erase(model)
			_queue.push_front(model)
		return
	_queued[model] = true
	total += 1
	if urgent:
		_queue.push_front(model)
	else:
		_queue.append(model)
	progress.emit(done, total)


func has(model: String) -> bool:
	return templates.has(model)


func box(model: String) -> AABB:
	return boxes.get(model, PLACEHOLDER)


## Forget a model (a custom .glb was re-imported) so the next request loads it again.
func forget(model: String) -> void:
	templates.erase(model)
	boxes.erase(model)
	_queued.erase(model)


func busy() -> bool:
	return not _queue.is_empty() or not _tasks.is_empty()


func _process(_dt: float) -> void:
	while _tasks.size() < MAX_TASKS and not _queue.is_empty():
		var m: String = _queue.pop_front()
		var path := doc.model_path(m)
		if DisplayServer.get_name() == "headless":
			_finish(m, load_glb(path) if not path.is_empty() else null)
			break
		var assets := doc.work.path_join("assets")
		var id := WorkerThreadPool.add_task(_work.bind(m, path, assets), false, "model " + m)
		_tasks[id] = m
	for id in _tasks.keys():
		if WorkerThreadPool.is_task_completed(id):
			WorkerThreadPool.wait_for_task_completion(id)
			var m: String = _tasks[id]
			_tasks.erase(id)
			_mutex.lock()
			var node = _results.get(m)
			_results.erase(m)
			_mutex.unlock()
			_finish(m, node)


## Leaving (Home, reopening after a reshape, quitting): let running loads finish before this node is freed,
## or a worker writes into a freed cache.
func _exit_tree() -> void:
	_queue.clear()
	for id in _tasks.keys():
		WorkerThreadPool.wait_for_task_completion(id)
	_tasks.clear()
	for node in templates.values() + _results.values():
		if is_instance_valid(node):
			node.free()
	templates.clear()
	_results.clear()
	_tri.clear()


func _work(model: String, path: String, assets: String) -> void:
	var node: Node3D = null
	if path != "":
		node = load_glb(path)
	_mutex.lock()
	_results[model] = node
	_mutex.unlock()


func _finish(model: String, node: Variant) -> void:
	_queued.erase(model)
	templates[model] = node
	boxes[model] = PLACEHOLDER if node == null else bounds_of(node)
	done += 1
	progress.emit(done, total)
	model_ready.emit(model)


## Where the editor-size WebP copy of a glb texture lives ("../textures/ttpf/x.png" -> "../textures_web/ttpf/x.webp").
static func web_uri(uri: String) -> String:
	return uri.replace("textures/", "textures_web/").get_basename() + ".webp"


## sixng writes some maps (often normal maps) to the shared textures folder three levels up but links
## them as "textures/ttpf/x.png" beside the model. Point such a link at the shared copy when only that exists.
static func shared_uri(base: String, uri: String) -> String:
	if not uri.begins_with("textures/"):
		return uri
	if FileAccess.file_exists(base.path_join(uri)) or FileAccess.file_exists(base.path_join(web_uri(uri))):
		return uri
	var up := "../../../" + uri
	if FileAccess.file_exists(base.path_join(up).simplify_path()) or FileAccess.file_exists(base.path_join(web_uri(up)).simplify_path()):
		return up
	return uri


## A .glb as a node tree in slot space (the glTF's Y-up turned to Z-up), materials made the editor's.
static func load_glb(path: String) -> Node3D:
	var b := FileAccess.get_file_as_bytes(path)
	if b.size() < 20 or b.decode_u32(0) != 0x46546C67:
		return null
	var jlen := b.decode_u32(12)
	var j = JSON.parse_string(b.slice(20, 20 + jlen).get_string_from_utf8())
	if typeof(j) != TYPE_DICTIONARY:
		return null
	var bin := PackedByteArray()
	var at := 20 + jlen
	if at + 8 <= b.size():
		bin = b.slice(at + 8, at + 8 + b.decode_u32(at))
	var base := path.get_base_dir()
	# normal and metal/roughness maps come from the 256 px copies, colour from the 512 px ones
	var detail := {}
	var texs: Array = j.get("textures", [])
	for m in j.get("materials", []):
		for t in [m.get("normalTexture"), m.get("pbrMetallicRoughness", {}).get("metallicRoughnessTexture")]:
			if typeof(t) == TYPE_DICTIONARY and t.has("index") and int(t.index) < texs.size():
				detail[int(texs[int(t.index)].get("source", 0))] = true
	var imgs: Array = j.get("images", [])
	var webp := {}
	for k in imgs.size():
		var uri := shared_uri(base, str(imgs[k].get("uri", "")))
		imgs[k]["uri"] = uri
		if uri.contains("textures/") and not uri.contains("textures_"):
			# bulk-loaded props keep editor-size WebP copies (PropLoader.shrink_model)
			var web := web_uri(uri)
			if FileAccess.file_exists(base.path_join(web).simplify_path()):
				imgs[k]["uri"] = web
				webp[k] = true
				continue
			var alt := uri.replace("textures/", "textures_%d/" % (256 if detail.has(k) else 512))
			if FileAccess.file_exists(base.path_join(alt).simplify_path()):
				imgs[k]["uri"] = alt
	if not webp.is_empty():
		# Godot's glTF reader takes WebP images only through EXT_texture_webp
		var used: Array = j.get("extensionsUsed", [])
		if not used.has("EXT_texture_webp"):
			used.append("EXT_texture_webp")
		j["extensionsUsed"] = used
		for t in texs:
			var src := int(t.get("source", -1))
			if webp.has(src):
				var ext: Dictionary = t.get("extensions", {})
				ext["EXT_texture_webp"] = {"source": src}
				t["extensions"] = ext
	var cls := []
	for m in j.get("materials", []):
		var c: Dictionary = m.get("extras", {}).get("classification", {}) if typeof(m.get("extras")) == TYPE_DICTIONARY else {}
		## terrain_decal: the grass-wisp overlays the game colours from a per-placement tint palette and its
		## own terrain blend. Drawn here they are neon or white strands across every lawn, so they are left out.
		cls.append("hidden" if str(c.get("shader", "")) == "terrain_decal" else (str(c.get("class", c.get("render_bucket", ""))) if c else ""))
	bin = _decal_fade(j, bin)
	## Layered ground: its per-vertex layer weights (_COLOR1) go in COLOR_0, which Godot reads; COLOR_0's
	## own tint-palette colour is not used by the terrain shader.
	var layered := {}     # material name -> [multilayer, vertex weights]
	var mlist: Array = j.get("materials", [])
	for mesh in j.get("meshes", []):
		for prim in mesh.get("primitives", []):
			var mi := int(prim.get("material", -1))
			if mi < 0 or mi >= mlist.size():
				continue
			var ex = mlist[mi].get("extras")
			var ml = ex.get("multilayer") if typeof(ex) == TYPE_DICTIONARY else null
			if not EditorTerrain.is_layered(ml):
				continue
			var attrs: Dictionary = prim.get("attributes", {})
			var vw := attrs.has("_COLOR1")
			if vw:
				attrs["COLOR_0"] = attrs["_COLOR1"]
			else:
				attrs.erase("COLOR_0")
			var key := str(mlist[mi].get("name", mi))
			var had: Array = layered.get(key, [ml, false])
			layered[key] = [ml, bool(had[1]) or vw]
	# the glb again, with the new image paths
	var js := JSON.stringify(j).to_utf8_buffer()
	while js.size() % 4:
		js.append(0x20)
	while bin.size() % 4:
		bin.append(0)
	var out := PackedByteArray()
	out.resize(12)
	out.encode_u32(0, 0x46546C67)
	out.encode_u32(4, 2)
	out.encode_u32(8, 12 + 8 + js.size() + (8 + bin.size() if bin.size() else 0))
	var h := PackedByteArray()
	h.resize(8)
	h.encode_u32(0, js.size())
	h.encode_u32(4, 0x4E4F534A)
	out.append_array(h)
	out.append_array(js)
	if bin.size():
		h.encode_u32(0, bin.size())
		h.encode_u32(4, 0x004E4942)
		out.append_array(h)
		out.append_array(bin)
	var gd := GLTFDocument.new()
	var st := GLTFState.new()
	if gd.append_from_buffer(out, base + "/", st) != OK:
		return null
	var scene := gd.generate_scene(st) as Node3D
	if scene == null:
		return null
	# the meshes carry Godot's own materials from the parse: swap each for the editor's (same index order)
	var mats := st.get_materials()
	var conv := {}
	var by_name := {}
	var lib_root := base.get_base_dir().get_base_dir().get_base_dir()
	for k in mats.size():
		var nm := str(mats[k].resource_name)
		if layered.has(nm):
			conv[mats[k]] = EditorTerrain.make(layered[nm][0], lib_root, layered[nm][1])
		else:
			conv[mats[k]] = EditorPBR.convert(mats[k], cls[k] if k < cls.size() else "")
		by_name[nm] = conv[mats[k]]
	for mi in scene.find_children("*", "MeshInstance3D", true, false):
		var mesh: Mesh = mi.mesh
		if mesh == null:
			continue
		for s in mesh.get_surface_count():
			var m := mesh.surface_get_material(s)
			if conv.has(m):
				mesh.surface_set_material(s, conv[m])
			elif m != null and by_name.has(str(m.resource_name)):
				## the reader copies a material when it gives it vertex colours: same name, same material
				mesh.surface_set_material(s, by_name[str(m.resource_name)])
			elif m != null and not m is ShaderMaterial:
				mesh.surface_set_material(s, EditorPBR.convert(m, ""))
	for mi in scene.find_children("*", "MeshInstance3D", true, false):
		_split_overlays(mi)
	var holder := Node3D.new()
	holder.name = "model"
	scene.rotation.x = PI / 2.0
	holder.add_child(scene)
	_drop_animation(holder)
	return holder


## Ground overlays (tyre tracks, dirt, grass edges, leaves) fade out by the game's own vertex alpha, which
## the export keeps in _COLOR0 while COLOR_0 holds the tint palette at alpha 1. Without the fade every
## overlay paints its whole strip at full strength. For see-through materials, put _COLOR0's alpha into
## COLOR_0 (or give the primitive a white COLOR_0 carrying that alpha). Returns the (possibly longer) bin.
static func _decal_fade(j: Dictionary, bin: PackedByteArray) -> PackedByteArray:
	var mats: Array = j.get("materials", [])
	var accs: Array = j.get("accessors", [])
	var views: Array = j.get("bufferViews", [])
	if bin.is_empty():
		return bin
	var done := {}
	for mesh in j.get("meshes", []):
		for prim in mesh.get("primitives", []):
			var at: Dictionary = prim.get("attributes", {})
			var mi := int(prim.get("material", -1))
			if not at.has("_COLOR0") or mi < 0 or mi >= mats.size() or str(mats[mi].get("alphaMode", "")) != "BLEND":
				continue
			var src: Array = _read_vec4(accs, views, bin, int(at["_COLOR0"]))
			if src.is_empty():
				continue
			if at.has("COLOR_0"):
				var ci := int(at["COLOR_0"])
				if done.has(ci):
					continue
				done[ci] = true
				var dst: Dictionary = accs[ci]
				if str(dst.get("type", "")) != "VEC4" or int(dst.get("count", 0)) != src.size():
					continue
				var v: Dictionary = views[int(dst.bufferView)]
				var ct := int(dst.componentType)
				var size := 4 if ct == 5126 else (2 if ct == 5123 else 1)
				var stride := int(v.get("byteStride", size * 4))
				var off := int(v.get("byteOffset", 0)) + int(dst.get("byteOffset", 0)) + size * 3
				for k in src.size():
					var a: float = src[k].w
					var o := off + k * stride
					if ct == 5126:
						bin.encode_float(o, a)
					elif ct == 5123:
						bin.encode_u16(o, int(round(a * 65535.0)))
					else:
						bin.encode_u8(o, int(round(a * 255.0)))
			else:
				## No colour on this primitive: add one, white, with the fade.
				while bin.size() % 4:
					bin.append(0)
				var start := bin.size()
				var add := PackedByteArray()
				add.resize(src.size() * 16)
				for k in src.size():
					add.encode_float(k * 16, 1.0)
					add.encode_float(k * 16 + 4, 1.0)
					add.encode_float(k * 16 + 8, 1.0)
					add.encode_float(k * 16 + 12, src[k].w)
				bin.append_array(add)
				views.append({"buffer": 0, "byteOffset": start, "byteLength": add.size()})
				accs.append({"bufferView": views.size() - 1, "componentType": 5126, "count": src.size(), "type": "VEC4"})
				at["COLOR_0"] = accs.size() - 1
	var bufs: Array = j.get("buffers", [])
	if not bufs.is_empty():
		bufs[0]["byteLength"] = bin.size()
	j["accessors"] = accs
	j["bufferViews"] = views
	return bin


static func _read_vec4(accs: Array, views: Array, bin: PackedByteArray, ai: int) -> Array:
	if ai < 0 or ai >= accs.size():
		return []
	var a: Dictionary = accs[ai]
	if str(a.get("type", "")) != "VEC4" or not a.has("bufferView"):
		return []
	var v: Dictionary = views[int(a.bufferView)]
	var ct := int(a.componentType)
	var size := 4 if ct == 5126 else (2 if ct == 5123 else 1)
	var stride := int(v.get("byteStride", size * 4))
	var off := int(v.get("byteOffset", 0)) + int(a.get("byteOffset", 0))
	var n := int(a.get("count", 0))
	if off + (n - 1) * stride + size * 4 > bin.size():
		return []
	var out := []
	out.resize(n)
	for k in n:
		var o := off + k * stride
		var c := Vector4()
		for q in 4:
			var x: float
			if ct == 5126:
				x = bin.decode_float(o + q * size)
			elif ct == 5123:
				x = bin.decode_u16(o + q * size) / 65535.0
			else:
				x = bin.decode_u8(o + q * size) / 255.0
			c[q] = x
		out[k] = c
	return out


## See-through surfaces (ground overlays, decals, glass) go to a sibling mesh tagged no_outline: the hover
## and selection outlines grow every surface of an object, and on a flat overlay strip that paints the
## whole strip as a solid band. Surfaces left out (alpha_mul 0) are dropped.
static func _split_overlays(mi: MeshInstance3D) -> void:
	var mesh := mi.mesh as ArrayMesh
	if mesh == null or mesh.get_blend_shape_count() > 0:
		return
	var keep: Array = []
	var over: Array = []
	for s in mesh.get_surface_count():
		var m := mesh.surface_get_material(s) as ShaderMaterial
		var blend := m != null and m.shader != null and m.shader.code.contains("blend_mix")
		if blend:
			var am = m.get_shader_parameter("alpha_mul")
			if am != null and float(am) <= 0.0:
				continue
		(over if blend else keep).append(s)
	if over.is_empty() and keep.size() == mesh.get_surface_count():
		return
	var solid := ArrayMesh.new()
	var thin := ArrayMesh.new()
	for s in keep + over:
		var dst := solid if keep.has(s) else thin
		## the format carries the custom channels' types (extra vertex colours, UV sets); without it they fail
		var fmt := mesh.surface_get_format(s) & ~(Mesh.ARRAY_FORMAT_VERTEX | Mesh.ARRAY_FORMAT_NORMAL | Mesh.ARRAY_FORMAT_TANGENT 			| Mesh.ARRAY_FORMAT_COLOR | Mesh.ARRAY_FORMAT_TEX_UV | Mesh.ARRAY_FORMAT_TEX_UV2 | Mesh.ARRAY_FORMAT_BONES 			| Mesh.ARRAY_FORMAT_WEIGHTS | Mesh.ARRAY_FORMAT_INDEX | Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES)
		dst.add_surface_from_arrays(mesh.surface_get_primitive_type(s), mesh.surface_get_arrays(s), [], {}, fmt)
		dst.surface_set_material(dst.get_surface_count() - 1, mesh.surface_get_material(s))
	mi.mesh = solid if solid.get_surface_count() > 0 else null
	if thin.get_surface_count() > 0:
		var o := MeshInstance3D.new()
		o.name = mi.name + "_overlays"
		o.mesh = thin
		o.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		o.set_meta("no_outline", true)
		mi.add_child(o)


static func _drop_animation(n: Node) -> void:
	for c in n.get_children():
		if c is AnimationPlayer:
			c.free()
		else:
			_drop_animation(c)


## Bounds of a model tree in its own (slot) space.
static func bounds_of(root: Node3D) -> AABB:
	var acc := [AABB(), false]
	_bounds(root, Transform3D.IDENTITY, acc)
	return acc[0] if acc[1] else PLACEHOLDER


static func _bounds(n: Node, xf: Transform3D, acc: Array) -> void:
	for c in n.get_children():
		if not c is Node3D:
			continue
		var t: Transform3D = xf * c.transform
		if c is MeshInstance3D and c.mesh:
			var a: AABB = t * c.mesh.get_aabb()
			acc[0] = a if not acc[1] else acc[0].merge(a)
			acc[1] = true
		_bounds(c, t, acc)


## Triangle mesh of a Mesh, for exact picking (made once, on first use).
func tri(mesh: Mesh) -> TriangleMesh:
	if not _tri.has(mesh):
		_tri[mesh] = mesh.generate_triangle_mesh()
	return _tri[mesh]
