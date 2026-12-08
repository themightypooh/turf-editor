## Model cache: loads each model's .glb once (on worker threads), gives back a template the slots copy,
## and its bounds in slot space (Z up, like the game). Textures come from the editor's pre-scaled copies
## (assets\textures_512, textures_256 for normal/material maps), as the browser editor's server sent them.
class_name ModelCache
extends Node

signal model_ready(model: String)
signal progress(done: int, total: int)

const MAX_TASKS := 3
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
	for k in imgs.size():
		var uri := str(imgs[k].get("uri", ""))
		if uri.contains("textures/") and not uri.contains("textures_"):
			var alt := uri.replace("textures/", "textures_%d/" % (256 if detail.has(k) else 512))
			if FileAccess.file_exists(base.path_join(alt).simplify_path()):
				imgs[k]["uri"] = alt
	var cls := []
	for m in j.get("materials", []):
		var c: Dictionary = m.get("extras", {}).get("classification", {}) if typeof(m.get("extras")) == TYPE_DICTIONARY else {}
		cls.append(str(c.get("class", c.get("render_bucket", ""))) if c else "")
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
	for k in mats.size():
		conv[mats[k]] = EditorPBR.convert(mats[k], cls[k] if k < cls.size() else "")
	for mi in scene.find_children("*", "MeshInstance3D", true, false):
		var mesh: Mesh = mi.mesh
		if mesh == null:
			continue
		for s in mesh.get_surface_count():
			var m := mesh.surface_get_material(s)
			if conv.has(m):
				mesh.surface_set_material(s, conv[m])
			elif m != null and not m is ShaderMaterial:
				mesh.surface_set_material(s, EditorPBR.convert(m, ""))
	var holder := Node3D.new()
	holder.name = "model"
	scene.rotation.x = PI / 2.0
	holder.add_child(scene)
	_drop_animation(holder)
	return holder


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
