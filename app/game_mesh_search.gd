## Searches the game index and loads only the chosen original mesh into a local cache.
extends ConfirmationDialog

signal mesh_loaded(model: String, path: String)

var _query := LineEdit.new()
var _search := Button.new()
var _status := Label.new()
var _list := ItemList.new()
var _prev := Button.new()
var _next := Button.new()
var _results: Array = []
var _page := 0
var _job := Thread.new()
var _operation := ""
var _work := ""

const PAGE_SIZE := 80


func _ready() -> void:
	title = "Search game archive"
	size = Vector2i(680, 500)
	min_size = Vector2i(480, 370)
	ok_button_text = "Load and place"
	dialog_hide_on_ok = false
	get_ok_button().disabled = true
	var content := UITheme.col(8)
	add_child(content)
	var row := UITheme.row(8)
	content.add_child(row)
	_query.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_query.placeholder_text = "Model name or ID, e.g. roof or storefront"
	row.add_child(_query)
	_search.text = "Search"
	row.add_child(_search)
	_search.pressed.connect(_start_search)
	_query.text_submitted.connect(func(_text): _start_search())
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	content.add_child(_status)
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.item_selected.connect(func(_i): get_ok_button().disabled = _job.is_started())
	_list.item_activated.connect(func(_i): _start_load())
	content.add_child(_list)
	var pages := UITheme.row(8)
	content.add_child(pages)
	_prev.text = "Previous"
	_next.text = "Next"
	pages.add_child(_prev)
	pages.add_child(_next)
	_prev.pressed.connect(func(): _page -= 1; _render_results())
	_next.pressed.connect(func(): _page += 1; _render_results())
	confirmed.connect(_start_load)
	close_requested.connect(hide)
	_set_busy(false)


func show_search() -> void:
	if not _job.is_started():
		var game := ModelLoad.saved_game()
		if game.is_empty():
			_status.text = "Use Load assets from my game on Home to select your game folder."
		elif not ModelLoad.coverage_ready(game):
			_status.text = "The starter index covers some props. Broader results appear once the background archive index finishes."
		elif _results.is_empty():
			_status.text = "Search the local archive index. Only meshes you select are exported."
	popup_centered()
	_query.grab_focus()


func _set_busy(busy: bool) -> void:
	_search.disabled = busy
	get_ok_button().disabled = busy or _list.get_selected_items().is_empty()
	_prev.disabled = busy or _page <= 0
	_next.disabled = busy or (_page + 1) * PAGE_SIZE >= _results.size()
	set_process(busy)


func _start_search() -> void:
	if _job.is_started():
		return
	var query := _query.text.strip_edges().replace(" ", "_").to_lower()
	if not RegEx.create_from_string("^[a-z0-9_.@-]{3,80}$").search(query):
		_status.text = "Enter at least three letters or digits, a model name, or an archive ID."
		return
	var game := ModelLoad.saved_game()
	var exe := ModelLoad.find_sixng()
	if game.is_empty() or exe.is_empty():
		_status.text = "Use Load assets from my game on Home to set up the local archive."
		return
	_work = ModelLoad.coverage_work(game) if ModelLoad.coverage_ready(game) else ModelLoad.work_dir()
	if not FileAccess.file_exists(_work.path_join("index/levels.json")):
		_status.text = "The archive index is still being prepared. Try again when the starter library is ready."
		return
	_results.clear()
	_list.clear()
	_page = 0
	_status.text = "Searching game files…"
	_operation = "search"
	_begin(_search_archive.bind(exe, game, _work, query))


func _start_load() -> void:
	var selected := _list.get_selected_items()
	if _job.is_started() or selected.is_empty():
		return
	var entry: Dictionary = _list.get_item_metadata(selected[0])
	var game := ModelLoad.saved_game()
	var exe := ModelLoad.find_sixng()
	if game.is_empty() or exe.is_empty():
		_status.text = "The game folder or loader is unavailable."
		return
	_status.text = "Loading %s from the game…" % entry.name
	_operation = "load"
	_begin(_extract_mesh.bind(exe, game, _work, ModelLoad.game_mesh_root(), entry))


func _begin(task: Callable) -> void:
	if _job.start(task) != OK:
		_status.text = "Could not start the archive task. Try again."
		return
	_set_busy(true)


func _process(_dt: float) -> void:
	if _job.is_alive():
		return
	var result: Dictionary = _job.wait_to_finish()
	_set_busy(false)
	if result.has("error"):
		_status.text = str(result.error)
	elif _operation == "search":
		_results = result.rows
		_render_results()
	elif visible:
		hide()
		mesh_loaded.emit(str(result.model), str(result.path))


func _exit_tree() -> void:
	if _job.is_started():
		_job.wait_to_finish()


func _render_results() -> void:
	_list.clear()
	var first := _page * PAGE_SIZE
	var end := mini(first + PAGE_SIZE, _results.size())
	for i in range(first, end):
		var entry: Dictionary = _results[i]
		var row := _list.add_item("%s   ·   %s" % [entry.name, entry.id])
		_list.set_item_metadata(row, entry)
		_list.set_item_tooltip(row, "Load the complete mesh from this source entry.")
	_status.text = "No matching meshes in this index." if _results.is_empty() else "Showing %d–%d of %d meshes." % [first + 1, end, _results.size()]
	_set_busy(false)


static func _search_archive(exe: String, game: String, work: String, query: String) -> Dictionary:
	var output := []
	var entry_id := RegEx.create_from_string("^levels\\.rpf@[a-fA-F0-9]+$")
	var filter := ["--id", query] if entry_id.search(query) else ["--name", query.replace(".", "\\.")]
	var args := ["--game", game, "--work", work, "--quiet", "list", "--kind", "rageobj", "--rtype", "dr,ft"]
	args.append_array(filter)
	args.append("levels")
	var rc := OS.execute(exe, PackedStringArray(args), output, true)
	if rc != 0:
		return {"error": "The archive search failed (exit %d)." % rc}
	var data: Variant = JSON.parse_string("".join(output))
	# sixng list answers {"archive", "count", "entries": [...], "ok"}; older builds gave a bare array.
	if data is Dictionary and (data as Dictionary).get("entries") is Array:
		data = data.entries
	if not data is Array:
		return {"error": "The model loader returned an unreadable result."}
	var model_name := RegEx.create_from_string("^[a-zA-Z0-9_][a-zA-Z0-9_-]*$")
	var rows: Array = []
	for entry in data:
		if entry is Dictionary and model_name.search(str(entry.get("name", ""))) and entry_id.search(str(entry.get("id", ""))):
			rows.append({"name": str(entry.name), "id": str(entry.id)})
	rows.sort_custom(func(a, b): return str(a.name).naturalnocasecmp_to(str(b.name)) < 0)
	return {"rows": rows}


static func _extract_mesh(exe: String, game: String, work: String, root: String, entry: Dictionary) -> Dictionary:
	var model := str(entry.name)
	var offset := str(entry.id).get_slice("@", 1)
	var file := root.path_join("models/levels").path_join("%s_%s" % [model, offset]).path_join("model.glb")
	if FileAccess.file_exists(file):
		return {"model": model, "path": file}
	var output := []
	var rc := OS.execute(exe, PackedStringArray(["--game", game, "--work", work, "--quiet", "extract",
		"--id", str(entry.id), "--lod", "0"] + ModelLoad.bake_args(exe) + ["--out", root, "levels"]), output, true)
	if rc != 0 or not FileAccess.file_exists(file):
		return {"error": "The game entry did not export a placeable mesh (exit %d)." % rc}
	return {"model": model, "path": file}
