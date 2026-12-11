## Opens a circle of the island in the editor: writes the area room, starts
## getting its models from the game, hands the room to `open_room`, and keeps
## one loading bar on top of the (hidden) editor until everything is in.
## Lives under the tree root, so it outlasts the map or picker that started it.
class_name AreaLoad
extends Control

## One bar for the whole wait: getting the area's models from the game and the editor putting them in
## the scene. It moves every frame: between landings it carries on at the rate seen so far (a little
## ahead of the real count at most), and the elapsed time ticks, so a slow stretch never looks frozen.
const FETCH_SHARE := 0.85

var _bar: ProgressBar
var _stage_text: Label
var _time_text: Label
var _stage := ""          # "fetch" (editor not open yet), "scene" (editor open, hidden), "done"
var _fetch := Vector2i.ZERO
var _fetching := false
var _shown := 0.0
var _t0 := 0
var _handed_at := 0
var _idle_since := 0
var _last_real := 0.0
var _last_change := 0
var _cache: Node
var _editor: Control


static func last_path() -> String:
	return AreaIndex.cache_dir().path_join("last_pick.json")


## Write the room for the circle and open it through `open_room(dir)`.
## Returns "" once the room is handed over, or why it could not be opened.
## On success this node puts itself on the tree root and frees itself when done.
static func open(tree: SceneTree, center: Vector2, radius: float, focus_id: String, open_room: Callable) -> String:
	var records := AreaIndex.load_near(center, radius)
	if records.is_empty():
		return "Nothing is placed inside that circle. Try a spot on land."
	## Ground height: the nearest placement's Z, so the editor frames the street, not sea level.
	var near := INF
	var z := 0.0
	for rec in records:
		var p: Array = rec.position
		var d := Vector2(float(p[0]), float(p[1])).distance_to(center)
		if d < near:
			near = d
			z = float(p[2])
	var spot := [center.x, center.y, z]
	RoomDoc.write_json(last_path(), {"center": [center.x, center.y], "radius": radius})
	## The same spot and size again opens that room with its edits; its meshes are still checked below
	## (an earlier open may have been closed before they all came in).
	var dest := AreaIndex.existing_area(spot, radius)
	## Compass form (W2641 S477) like the game's own grid names; a minus sign doesn't survive titles and slugs.
	var ew := "%s%d" % ["W" if center.x < 0.0 else "E", int(round(absf(center.x)))]
	var ns := "%s%d" % ["S" if center.y < 0.0 else "N", int(round(absf(center.y)))]
	if dest == "":
		dest = RoomDoc.rooms_dir().path_join("area-%s-%s-%dm" % [ew.to_lower(), ns.to_lower(), int(radius)])
		if DirAccess.dir_exists_absolute(dest):
			## Same name, but not a room this index made for this circle: keep it, use a new name.
			var n := 2
			while DirAccess.dir_exists_absolute("%s-%d" % [dest, n]):
				n += 1
			dest = "%s-%d" % [dest, n]
		var err := AreaIndex.materialize(records, spot, radius, dest, focus_id, "Area %s %s (%d x %d m)" % [ew, ns, int(radius) * 2, int(radius) * 2], true)
		if err != "":
			return err
	## Every model in the circle needs a mesh: buildings and ground pieces are not in the prop library.
	## The editor opens now with every placement in place; the meshes stream in behind it, the ones that
	## reach closest to the centre first (a building's or ground piece's footprint counts, not its pivot).
	var near_of := {}
	for rec in records:
		if str(rec.kind) != "entity":
			continue
		var p: Array = rec.position
		var sc: Array = rec.scale
		var reach := AreaIndex.footprint(int(rec.archetype)) * maxf(absf(float(sc[0])), absf(float(sc[1])))
		var d := maxf(0.0, Vector2(float(p[0]), float(p[1])).distance_to(center) - reach)
		var m := str(rec.model)
		near_of[m] = minf(float(near_of.get(m, INF)), d)
	var order: Array = near_of.keys()
	order.sort_custom(func(a, b): return float(near_of[a]) < float(near_of[b]))
	var loader := AreaLoad.new()
	tree.root.add_child(loader)
	loader._begin(dest, order, open_room)
	return ""


func _init() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var shade := ColorRect.new()
	shade.color = Color(UITheme.BG0, 0.94)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(shade)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(460, 0)
	panel.add_theme_stylebox_override("panel", UITheme.box(UITheme.BG1, Color.TRANSPARENT, 10, Vector4(20, 16, 20, 16)))
	center.add_child(panel)
	var col := UITheme.col(8)
	panel.add_child(col)
	col.add_child(UITheme.label("Opening the area", "Title"))
	_bar = ProgressBar.new()
	_bar.show_percentage = false
	_bar.max_value = 1000
	_bar.custom_minimum_size.y = 10
	col.add_child(_bar)
	var r := UITheme.row(8)
	_stage_text = UITheme.label("")
	r.add_child(_stage_text)
	r.add_child(UITheme.spacer())
	_time_text = UITheme.label("", "Num")
	_time_text.add_theme_color_override("font_color", UITheme.TEXT2)
	r.add_child(_time_text)
	col.add_child(r)


func _begin(dest: String, order: Array, open_room: Callable) -> void:
	_stage = "fetch"
	_t0 = Time.get_ticks_msec()
	_last_change = _t0
	var fetch := AreaFetch.begin(get_tree(), dest, order)
	if fetch:
		_fetch = Vector2i(0, fetch.total)
		_fetching = true
		fetch.arrived.connect(func(_r, names: Array): _fetch.x += names.size())
		fetch.finished.connect(func(_r, _res): _fetching = false)
	## Let the bar draw before the editor is built (that holds the main thread for a moment).
	await get_tree().process_frame
	await get_tree().process_frame
	_handed_at = Time.get_ticks_msec()
	open_room.call(dest)
	## The editor opens hidden under this bar and shows when everything is in.
	get_parent().move_child(self, -1)
	var eds := get_tree().root.find_children("*", "EditorUI", true, false)
	if not eds.is_empty():
		_editor = eds[eds.size() - 1]
		_editor.visible = false
	_stage = "scene"


## The real progress, 0..1: the fetch is most of it, the editor's loading the rest.
func _real_progress() -> float:
	var ff := 1.0 if not _fetching else float(_fetch.x) / maxf(1, _fetch.y)
	var m := _models()
	var fm := float(m.x) / maxf(1, m.y) if m.y > 0 else 0.0
	return FETCH_SHARE * ff + (1.0 - FETCH_SHARE) * (fm if not _fetching else fm * ff)


## (done, total) of the editor's model loading, once the editor exists.
func _models() -> Vector2i:
	if _stage != "scene":
		return Vector2i.ZERO
	if not is_instance_valid(_cache):
		_cache = null
		var found := get_tree().root.find_children("*", "ModelCache", true, false)
		if not found.is_empty():
			_cache = found[found.size() - 1]
	if _cache == null:
		return Vector2i.ZERO
	return Vector2i(int(_cache.done), int(_cache.total))


func _process(dt: float) -> void:
	if _stage == "" or _stage == "done":
		return
	var now := Time.get_ticks_msec()
	var elapsed := maxf(0.5, (now - _t0) / 1000.0)
	var real := _real_progress()
	if real > _last_real + 0.0005:
		_last_real = real
		_last_change = now
	## Where the bar should be now: the real value plus the time since it last moved at the average rate
	## so far (before anything lands, as if the whole wait were 45 s), never far ahead of the real value.
	var rate := real / elapsed if real > 0.02 else 1.0 / 45.0
	var guess := minf(real + rate * (now - _last_change) / 1000.0, minf(real + 0.08, 0.98))
	var target := maxf(real, guess)
	if target > _shown:
		_shown = minf(target, _shown + maxf(dt * 0.6 * (target - _shown) * 4.0, dt * 0.01))
	_bar.value = 1000.0 * _shown
	var dots := ".".repeat(1 + int(now / 400) % 3)
	if _fetching:
		_stage_text.text = ("Getting models from the game: %d of %d" % [_fetch.x, _fetch.y]) + dots
	else:
		var m := _models()
		_stage_text.text = ("Putting them in the scene: %d of %d" % [m.x, m.y] if m.y > 0 else "Building the scene") + dots
	_time_text.text = "%d s" % int(elapsed)
	if _stage == "scene" and not _fetching:
		var m := _models()
		var idle: bool = _cache != null and m.x >= m.y and not _cache.busy()
		if not idle:
			_idle_since = 0
		elif _idle_since == 0:
			_idle_since = now
		## Done when the editor has had nothing left to load for a moment (it asks for retried models
		## right after the fetch ends), or as a fallback when no editor turned up.
		if (idle and now - _idle_since > 400) or (_cache == null and now - _handed_at > 20000):
			_finish()


func _finish() -> void:
	_stage = "done"
	_bar.value = 1000
	_stage_text.text = "Ready"
	print("AREA_READY after %.1f s" % ((Time.get_ticks_msec() - _t0) / 1000.0))
	if is_instance_valid(_editor):
		_editor.visible = true
	var tw := create_tween()
	tw.tween_interval(0.15)
	tw.tween_callback(queue_free)
