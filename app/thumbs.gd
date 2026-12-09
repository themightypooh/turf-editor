## Model thumbnails: read from assets\thumbs\<model>.webp, or rendered once off-screen and saved there
## (the same files the browser editor made, so both share them).
class_name ThumbCache
extends Node

signal thumb_ready(model: String, tex: Texture2D)
signal preload_progress(done: int, total: int)   # startup preload of every saved thumbnail

const W := 200
const H := 150
const AMBIENT := 0.3
const KEY := 1.0
const FILL := 0.3
const RIM := 0.35
const EXPOSURE := 0.95

## Set to save renders somewhere other than the shared thumbs folders (the bake tool's preview mode).
var save_dir := ""

var doc: RoomDoc
var models: ModelCache
var _tex := {}            # model -> Texture2D (null: no model)
var _queue: Array[String] = []
var _queued := {}
var _busy := false


## Several previews render in the same frame, one off-screen viewport each, while the model loader
## (16 threads) reads the next ones ahead. Files are written on worker threads.
const LANES := 8
const PREFETCH := 64

## Free each model again after its preview is made (bulk loads of thousands of props).
var forget_after := false

var _lanes: Array = []      # [{vp, cam, slot}]
var _loading := {}          # model -> true while the loader reads it for a preview
var _saves: Array[int] = [] # worker tasks writing .webp files


func _ready() -> void:
	for i in LANES:
		_lanes.append(_make_lane())
	models.model_ready.connect(_on_model)
	set_process(false)


func _make_lane() -> Dictionary:
	var vp := SubViewport.new()
	vp.size = Vector2i(W, H)
	vp.transparent_bg = true
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(vp)
	# Studio lighting kept well under white: most game props have near-white albedo textures, so any
	# strong ambient + key light clips them to flat white. Low ambient, one key, a soft fill and a rim.
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("b4b9c6")
	env.ambient_light_energy = AMBIENT
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = EXPOSURE
	env.tonemap_white = 6.0
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.12
	env.adjustment_saturation = 1.3
	var we := WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)
	var l := DirectionalLight3D.new()
	l.light_energy = KEY
	l.light_color = Color("fff1de")
	l.rotation = Vector3(deg_to_rad(-50), deg_to_rad(35), 0)
	vp.add_child(l)
	var l2 := DirectionalLight3D.new()
	l2.light_energy = FILL
	l2.light_color = Color("bcd0ff")
	l2.rotation = Vector3(deg_to_rad(-20), deg_to_rad(-150), 0)
	vp.add_child(l2)
	var l3 := DirectionalLight3D.new()
	l3.light_energy = RIM
	l3.rotation = Vector3(deg_to_rad(-15), deg_to_rad(200), 0)
	vp.add_child(l3)
	var cam := Camera3D.new()
	cam.fov = 30
	vp.add_child(cam)
	var slot := Node3D.new()
	slot.rotation.x = -PI / 2.0      # slot space is Z up, like the editor's interior root
	slot.position.y = -1000.0        # far below the ceiling cut (a global shader value shared with the main view)
	vp.add_child(slot)
	return {"vp": vp, "cam": cam, "slot": slot}


# ---------------------------------------------------------------- startup preload
## Every saved thumbnail is decoded on worker threads while the editor opens, then turned into
## textures a batch per frame, so the Asset Browser has its previews before you scroll to them.
## Models with no saved thumbnail are left to the on-demand renderer.
const PRELOAD_BATCH := 4000
## Unpacked previews kept as textures; past this the oldest are dropped (rows on screen keep theirs).
const TEX_CAP := 3000

var _pre_models: Array[String] = []
var _pre_paths: PackedStringArray = []
var _pre_imgs: Array = []
var _pre_task := -1
var _bytes := {}          # model -> saved preview file bytes (startup preload)
var _order: Array[String] = []   # unpacked textures, oldest first
## False while bulk loading: previews are only written to disk.
var cache_textures := true
var _pre_next := -1   # >= 0 while making textures


func preload_all(list: Array) -> void:
	if _pre_task >= 0 or _pre_next >= 0:
		return
	_pre_models.clear()
	_pre_paths.clear()
	var seen := {}
	for m in list:
		var s := str(m)
		if s == "" or seen.has(s) or _tex.has(s) or _bytes.has(s):
			continue
		seen[s] = true
		_pre_models.append(s)
		_pre_paths.append(doc.thumb_path(s))
	if _pre_models.is_empty():
		return
	_pre_imgs.clear()
	_pre_imgs.resize(_pre_models.size())
	_pre_task = WorkerThreadPool.add_group_task(_pre_decode, _pre_models.size(), -1, false, "TURF thumbnail preload")
	preload_progress.emit(0, _pre_models.size() * 2)
	set_process(true)


func is_preloading() -> bool:
	return _pre_task >= 0 or _pre_next >= 0


## Reads the saved file only: tens of thousands of previews stay compact in memory (a few KB each)
## and become textures when they come on screen (get_thumb).
func _pre_decode(k: int) -> void:
	var p := _pre_paths[k]
	if FileAccess.file_exists(p):
		var b := FileAccess.get_file_as_bytes(p)
		if b.size() > 0:
			_pre_imgs[k] = b


func _process(_dt: float) -> void:
	var n := _pre_models.size()
	if _pre_task >= 0:
		if not WorkerThreadPool.is_group_task_completed(_pre_task):
			preload_progress.emit(WorkerThreadPool.get_group_processed_element_count(_pre_task), n * 2)
			return
		WorkerThreadPool.wait_for_group_task_completion(_pre_task)
		_pre_task = -1
		_pre_next = 0
	if _pre_next < 0:
		set_process(false)
		return
	var end := mini(_pre_next + PRELOAD_BATCH, n)
	for k in range(_pre_next, end):
		var m := _pre_models[k]
		var b = _pre_imgs[k]
		_pre_imgs[k] = null
		if b != null and not _tex.has(m):
			_bytes[m] = b
	_pre_next = end
	preload_progress.emit(n + end, n * 2)
	if end >= n:
		_pre_next = -1
		_pre_models.clear()
		_pre_paths.clear()
		_pre_imgs.clear()
		set_process(false)


func _exit_tree() -> void:
	flush_saves()
	if _pre_task >= 0:
		WorkerThreadPool.wait_for_group_task_completion(_pre_task)
		_pre_task = -1


## The thumbnail if it is known now; otherwise null, and `ready` fires when it is.
## `urgent` puts the render at the front of the queue (a picker on screen is waiting for it,
## while the asset library may have hundreds queued).
func get_thumb(model: String, urgent := false) -> Texture2D:
	if _tex.has(model):
		return _tex[model]
	if _bytes.has(model):
		var im := Image.new()
		if im.load_webp_from_buffer(_bytes[model]) == OK or im.load_png_from_buffer(_bytes[model]) == OK:
			return _keep(model, ImageTexture.create_from_image(im))
	var p := doc.thumb_path(model)
	if FileAccess.file_exists(p):
		var img := Image.load_from_file(p)
		if img:
			return _keep(model, ImageTexture.create_from_image(img))
	if urgent:
		_queue.erase(model)
		_queue.push_front(model)
		_queued[model] = true
		if not models.has(model):
			models.request(model, true)
		_pump()
	elif not _queued.has(model):
		_queued[model] = true
		_queue.append(model)
		_pump()
	return null


func _keep(model: String, t: Texture2D) -> Texture2D:
	if not _tex.has(model):
		_order.append(model)
	_tex[model] = t
	if _order.size() > TEX_CAP:
		for old in _order.slice(0, TEX_CAP / 4):
			_tex.erase(old)
		_order = _order.slice(TEX_CAP / 4)
	return t


## Whether a preview exists (unpacked, preloaded or saved).
func has_saved(model: String) -> bool:
	return _bytes.has(model) or (_tex.get(model) != null) or FileAccess.file_exists(doc.thumb_path(model))


func forget(model: String) -> void:
	_tex.erase(model)
	_bytes.erase(model)
	_queued.erase(model)


## Render again even if a thumbnail file exists (re-baking after a lighting change).
func rerender(model: String) -> void:
	_tex.erase(model)
	_bytes.erase(model)
	if not _queued.has(model):
		_queued[model] = true
		_queue.append(model)
	_pump()


## Drop queued renders that nobody is looking at any more (the library list changed).
func drop_queue() -> void:
	for m in _queue:
		_queued.erase(m)
	_queue.clear()


func _pump() -> void:
	if _busy or _queue.is_empty():
		return
	# read ahead: keep the loader threads full with the next models in line
	for k in mini(_queue.size(), PREFETCH):
		var m: String = _queue[k]
		if not models.has(m) and not _loading.has(m):
			_loading[m] = true
			models.request(m)
	var batch: Array[String] = []
	var k := 0
	while k < _queue.size() and k < PREFETCH and batch.size() < LANES:
		if models.has(_queue[k]):
			batch.append(_queue[k])
			_queue.remove_at(k)
		else:
			k += 1
	if not batch.is_empty():
		_render(batch)


func _on_model(_m: String) -> void:
	if not _busy:
		_pump()


func _render(batch: Array[String]) -> void:
	_busy = true
	var nodes := []
	for i in batch.size():
		var m := batch[i]
		_queued.erase(m)
		_loading.erase(m)
		var t = models.templates.get(m)
		if t == null:
			nodes.append(null)
			continue
		var lane: Dictionary = _lanes[i]
		var node: Node3D = t.duplicate()
		var slot: Node3D = lane.slot
		var cam: Camera3D = lane.cam
		slot.add_child(node)
		var b := models.box(m)
		var ctr := slot.transform * b.get_center()
		var r := maxf(maxf(b.size.x, b.size.y), b.size.z)
		if r <= 0.0:
			r = 1.0
		cam.near = r / 50.0
		cam.far = r * 20.0
		cam.position = ctr + Vector3(0.9, 0.65, 1.1).normalized() * r * 2.1
		cam.look_at(ctr)
		(lane.vp as SubViewport).render_target_update_mode = SubViewport.UPDATE_ONCE
		nodes.append(node)
	await RenderingServer.frame_post_draw
	_saves = _saves.filter(func(id): return not WorkerThreadPool.is_task_completed(id) or _join(id))
	for i in batch.size():
		var m := batch[i]
		var img: Image = null
		if nodes[i] != null:
			img = (_lanes[i].vp as SubViewport).get_texture().get_image()
			(nodes[i] as Node3D).queue_free()
		if forget_after:
			models.forget(m)
		if img == null or img.is_empty():
			_tex[m] = null
			thumb_ready.emit(m, null)
			continue
		var p := doc.thumb_path(m) if save_dir == "" else save_dir.path_join(m + ".webp")
		var tex := ImageTexture.create_from_image(img)
		if cache_textures:
			_keep(m, tex)
		_saves.append(WorkerThreadPool.add_task(_save.bind(img, p), false, "thumb " + m))
		thumb_ready.emit(m, tex)
	_busy = false
	_pump()


func _join(id: int) -> bool:
	WorkerThreadPool.wait_for_task_completion(id)
	return false


static func _save(img: Image, p: String) -> void:
	DirAccess.make_dir_recursive_absolute(p.get_base_dir())
	img.save_webp(p, true, 0.85)


## Wait until every preview file is written (before quitting).
func flush_saves() -> void:
	for id in _saves:
		WorkerThreadPool.wait_for_task_completion(id)
	_saves.clear()


## Previews still to make (queued or loading).
func pending() -> int:
	return _queue.size()
