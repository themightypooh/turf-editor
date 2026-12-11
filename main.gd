## Entry point for TURF: manages HomeScreen <-> EditorUI / 3D map, CLI args, and save-on-close.
extends Control

const IslandMapView := preload("res://app/map3d_view.gd")

var _home: HomeScreen
var _editor: EditorUI
var _map_view: Control
var _area_win: AreaOpen


func _ready() -> void:
	theme = UITheme.make()
	get_window().min_size = Vector2i(1280, 720)
	get_window().title = "T.U.R.F."
	DisplayServer.window_set_title("T.U.R.F.")
	call_deferred("_retitle")
	RenderingServer.set_default_clear_color(UITheme.BG0)
	get_tree().set_auto_accept_quit(false)
	var probe := _probe_arg()
	if not probe.is_empty():
		_run_probe(probe)
		return
	var live := LiveLink.new()
	live.name = "LiveLink"
	add_child(live)
	var arg_room := _parse_room_arg()
	if arg_room != "":
		_open_room(arg_room)
	else:
		_show_home()


## Test hook for the packaged exe, which ignores --script:
##   TURF.exe [--headless] -- --turf-probe <abs.gd> [probe args]
## The probe is a GDScript (any base that can be new()'d) with
##   func run(main: Node, args: PackedStringArray) -> int   (may await)
## Its return value is the exit code. A watchdog quits with 124 after
## --turf-probe-timeout seconds (default 600) so a probe can never hang the exe.
func _probe_arg() -> PackedStringArray:
	var args := OS.get_cmdline_user_args()
	var i := args.find("--turf-probe")
	if i < 0 or i + 1 >= args.size():
		return PackedStringArray()
	return args.slice(i + 1)


func _run_probe(args: PackedStringArray) -> void:
	var path := args[0]
	var rest := args.slice(1)
	var timeout := 600.0
	var t := rest.find("--turf-probe-timeout")
	if t >= 0 and t + 1 < rest.size():
		timeout = rest[t + 1].to_float()
	get_tree().create_timer(timeout, true, false, true).timeout.connect(func():
		printerr("turf-probe: timeout after %ss" % timeout)
		get_tree().quit(124))
	var src := FileAccess.get_file_as_string(path)
	if src.is_empty():
		printerr("turf-probe: cannot read %s" % path)
		get_tree().quit(2)
		return
	var script := GDScript.new()
	script.source_code = src
	if script.reload() != OK:
		printerr("turf-probe: compile failed %s" % path)
		get_tree().quit(3)
		return
	# The root is still adding children during _ready: start the probe a frame later.
	await get_tree().process_frame
	var probe = script.new()
	if probe is Node:
		add_child(probe)
	var code = await probe.run(self, rest)
	get_tree().quit(int(code) if code != null else 0)


func _retitle() -> void:
	get_window().title = "T.U.R.F."
	DisplayServer.window_set_title("T.U.R.F.")


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		if _editor and _editor.ed and not _editor.ed.save(false):
			_ask_quit()
			return
		get_tree().quit()
	elif what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		# The autosave debounce (0.3 s) is pending: flush it now so minimising or alt-tabbing
		# can't lose the last edit. save(false) is a no-op when nothing is pending.
		if _editor and _editor.ed and _editor.ed.is_dirty():
			_editor.ed.save(false)


## Closing with changes that could not be saved: say so instead of dropping them.
func _ask_quit() -> void:
	var d := ConfirmationDialog.new()
	d.title = "Changes not saved"
	d.dialog_text = "Your last changes couldn't be saved (%s).\nQuit anyway and lose them?" % _editor.ed._save_err
	d.dialog_autowrap = true
	d.min_size = Vector2i(460, 0)
	d.ok_button_text = "Quit without saving"
	d.cancel_button_text = "Keep editing"
	d.get_ok_button().theme_type_variation = "Danger"
	d.confirmed.connect(func(): get_tree().quit())
	d.canceled.connect(d.queue_free)
	add_child(d)
	d.popup_centered()


func _parse_room_arg() -> String:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		args = OS.get_cmdline_args()
	for i in args.size():
		var a := args[i]
		if a == "--room" and i + 1 < args.size():
			return _resolve_room(args[i + 1])
		if not a.begins_with("-") and not a.ends_with(".tscn") and not a.ends_with(".gd"):
			var cand := _resolve_room(a)
			if cand != "":
				return cand
	return ""


static func _resolve_room(spec: String) -> String:
	if FileAccess.file_exists(spec.path_join("interior.json")):
		return spec
	var in_rooms := RoomDoc.rooms_dir().path_join(spec)
	if FileAccess.file_exists(in_rooms.path_join("interior.json")):
		return in_rooms
	return ""


func _show_home() -> void:
	if LiveLink.inst:
		LiveLink.inst.unfollow()
	if _editor:
		_editor.queue_free()
		_editor = null
	_close_map()
	if _home == null:
		_home = HomeScreen.new()
		_home.open_room.connect(_open_room)
		_home.open_map.connect(_show_map)
		_home.game_library_changed.connect(func():
			if is_instance_valid(_editor):
				_editor.library.refresh_game_library())
		add_child(_home)
	else:
		_home.visible = true
		_home.refresh_rooms()


## The whole island in 3D, in this window: its own loading screen covers it until the view is in.
func _show_map() -> void:
	## No 3D island on this PC (a fresh install has none: it is built from the player's game files):
	## the 2D map picker, which ships in the exe, picks the area instead.
	var island := preload("res://app/map3d.gd").data_root().path_join("island/manifest.json")
	var manifest: Dictionary = RoomDoc.read_json(island, {}) if FileAccess.file_exists(island) else {}
	if int(manifest.get("format_version", -1)) != 4:
		if is_instance_valid(_area_win) and not _area_win.is_queued_for_deletion():
			_area_win.show()
			_area_win.grab_focus()
			return
		## Inside TURF's own window, not a separate one.
		get_viewport().gui_embed_subwindows = true
		_area_win = AreaOpen.new()
		add_child(_area_win)
		_area_win.picked.connect(_open_room)
		var win := get_window().size
		_area_win.size = Vector2i(mini(1280, win.x - 40), mini(880, win.y - 40))
		_area_win.position = (win - _area_win.size) / 2
		return
	if _home:
		_home.visible = false
	if not is_instance_valid(_map_view):
		_map_view = IslandMapView.new()
		_map_view.back.connect(_show_home)
		_map_view.open_area.connect(_open_room)
		add_child(_map_view)


func _close_map() -> void:
	if is_instance_valid(_map_view):
		_map_view.queue_free()
	_map_view = null


func _open_room(dir: String) -> void:
	if _home:
		_home.visible = false
	_close_map()
	if _editor:
		_editor.queue_free()
		_editor = null
	_editor = EditorUI.new()
	_editor.back_home.connect(_show_home)
	_editor.reopen.connect(func(d: String): _open_room.call_deferred(d))
	add_child(_editor)
	var err := _editor.open_room(dir)
	if err != "":
		_editor.queue_free()
		_editor = null
		_show_home()
		if _home and _home._err_lbl:
			_home._err_lbl.text = err
