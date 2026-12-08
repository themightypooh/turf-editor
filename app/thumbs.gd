## Model thumbnails: read from assets\thumbs\<model>.webp, or rendered once off-screen and saved there
## (the same files the browser editor made, so both share them).
class_name ThumbCache
extends Node

signal thumb_ready(model: String, tex: Texture2D)

const W := 200
const H := 150

var doc: RoomDoc
var models: ModelCache
var _tex := {}            # model -> Texture2D (null: no model)
var _queue: Array[String] = []
var _queued := {}
var _busy := false
var _vp: SubViewport
var _cam: Camera3D
var _slot: Node3D


func _ready() -> void:
	_vp = SubViewport.new()
	_vp.size = Vector2i(W, H)
	_vp.transparent_bg = true
	_vp.own_world_3d = true
	_vp.msaa_3d = Viewport.MSAA_4X
	_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_vp)
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("c8cbd6")
	env.ambient_light_energy = 0.8
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.1
	var we := WorldEnvironment.new()
	we.environment = env
	_vp.add_child(we)
	var l := DirectionalLight3D.new()
	l.light_energy = 1.8
	l.rotation = Vector3(deg_to_rad(-50), deg_to_rad(35), 0)
	_vp.add_child(l)
	var l2 := DirectionalLight3D.new()
	l2.light_energy = 0.5
	l2.light_color = Color("bcd0ff")
	l2.rotation = Vector3(deg_to_rad(-20), deg_to_rad(-150), 0)
	_vp.add_child(l2)
	_cam = Camera3D.new()
	_cam.fov = 30
	_vp.add_child(_cam)
	_slot = Node3D.new()
	_slot.rotation.x = -PI / 2.0      # slot space is Z up, like the editor's interior root
	_slot.position.y = -1000.0        # far below the ceiling cut (a global shader value shared with the main view)
	_vp.add_child(_slot)
	models.model_ready.connect(_on_model)


## The thumbnail if it is known now; otherwise null, and `ready` fires when it is.
## `urgent` puts the render at the front of the queue (a picker on screen is waiting for it,
## while the asset library may have hundreds queued).
func get_thumb(model: String, urgent := false) -> Texture2D:
	if _tex.has(model):
		return _tex[model]
	var p := doc.thumb_path(model)
	if FileAccess.file_exists(p):
		var img := Image.load_from_file(p)
		if img:
			var t := ImageTexture.create_from_image(img)
			_tex[model] = t
			return t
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


func forget(model: String) -> void:
	_tex.erase(model)
	_queued.erase(model)


## Drop queued renders that nobody is looking at any more (the library list changed).
func drop_queue() -> void:
	for m in _queue:
		_queued.erase(m)
	_queue.clear()


func _pump() -> void:
	if _busy or _queue.is_empty():
		return
	var m: String = _queue[0]
	if models.has(m):
		_render(m)
	else:
		models.request(m)


func _on_model(m: String) -> void:
	if not _busy and not _queue.is_empty() and _queue[0] == m:
		_render(m)


func _render(m: String) -> void:
	_busy = true
	_queue.pop_front()
	_queued.erase(m)
	var t = models.templates.get(m)
	if t == null:
		_tex[m] = null
		thumb_ready.emit(m, null)
		_busy = false
		_pump.call_deferred()
		return
	var node: Node3D = t.duplicate()
	_slot.add_child(node)
	var b := models.box(m)
	var ctr := _slot.transform * b.get_center()
	var r := maxf(maxf(b.size.x, b.size.y), b.size.z)
	if r <= 0.0:
		r = 1.0
	_cam.near = r / 50.0
	_cam.far = r * 20.0
	_cam.position = ctr + Vector3(0.9, 0.65, 1.1).normalized() * r * 2.1
	_cam.look_at(ctr)
	_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	var img := _vp.get_texture().get_image()
	node.queue_free()
	if img and not img.is_empty():
		var p := doc.thumb_path(m)
		DirAccess.make_dir_recursive_absolute(p.get_base_dir())
		img.save_webp(p, true, 0.85)
		var tex := ImageTexture.create_from_image(img)
		_tex[m] = tex
		thumb_ready.emit(m, tex)
	else:
		_tex[m] = null
		thumb_ready.emit(m, null)
	_busy = false
	_pump()
