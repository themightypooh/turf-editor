## TURF bare editor: the 3D view of the room or area with its camera controls, the Asset Browser
## drawer along the bottom (as it was before the strip), a small bar top centre (Undo, Redo, Save, Build,
## and in a map area the "Map objects locked" switch), on-screen messages, and the hotkeys Ctrl+Z / Ctrl+Y
## (Ctrl+Shift+Z) undo / redo, Ctrl+S save, Ctrl+B build, Delete removes the selection, Ctrl+Q quit.
##
## The full editor UI this replaced (header, Outliner, toolbars, Inspector, menus, dialogs, status bar,
## help, command palette...) is parked, not deleted: res://app/parked_ui/ (README.md there says how to
## bring it back). Editing logic lives in EditorOps (app/editor_ops.gd) and Editor (app/editor.gd); this
## shell only calls them.
class_name EditorUI
extends Control

const Icons := preload("res://app/icons/icons.gd")

signal back_home
signal reopen(dir: String)   # kept for main.gd; only the parked Shape tool ever emitted it

## Kept so main.gd / home.gd (map side) still compile; the parked tools read them.
static var pending_toast := {}
static var pending_mode := ""
static var pending_floor := -1

## The Asset Browser drawer, as before the strip: a bar always along the bottom ("Browse assets"),
## click it and the grid slides up; drag the strip above it to resize; the height is remembered.
## Low vision: the bar's text is bigger than the old 12 px.
const DRAWER_BAR_FONT := 20
const DRAWER_SHARE := 0.4         # first open, before any resize: this much of the workspace
const DRAWER_MIN_H := 240.0
const DRAWER_MAX_H := 520.0
const CFG_PATH := "user://turf_ui.cfg"   # same file and key the old editor used

var doc: RoomDoc
var ed: Editor
var ops: EditorOps
var thumbs: ThumbCache
var view3d: View3D
var library: LibraryPanel
## The Asset Browser asks for these; their tools are parked, so they stay null.
var plan = null
var ext_panel = null
var mode_name := "props"

var workspace: VBoxContainer       # the 3D view over the drawer handle over the drawer
var view_box: Control
var asset_button: Button           # the bar's "Browse assets" toggle
var asset_drawer: PanelContainer
var drawer_handle: Control
var drawer_open := false
var _drawer_h := DRAWER_MIN_H
var _drawer_resized := false       # the user has dragged the handle
var _dragging_drawer := false
var _drawer_header: HBoxContainer
var _ask_dlg: ConfirmationDialog
var _ask_lbl: Label
var _ask_edit: LineEdit
var _ask_cb: Callable
var _bar: HBoxContainer            # top centre: Undo, Redo, Save, Build, Map objects locked
var _b_undo: Button
var _b_redo: Button
var _b_lock: Button
var _msg: PanelContainer           # the on-screen message (top centre), hides itself
var _msg_lbl: Label
var _msg_timer: Timer


func open_room(dir: String) -> String:
	var d := RoomDoc.new()
	var err := d.open_dir(dir)
	if err != "":
		return err
	doc = d
	_build_shell()

	# Same strict order as before: view3d -> ed -> view3d.setup -> thumbs -> library
	ed = Editor.new()
	ed.name = "Editor"
	add_child(ed)
	ed.setup(doc, view3d.world_root)
	view3d.setup(ed)
	ops = EditorOps.new(ed, view3d)

	thumbs = ThumbCache.new()
	thumbs.name = "ThumbCache"
	thumbs.doc = doc
	thumbs.models = ed.models
	add_child(thumbs)
	view3d.wall_tool = WallTool.new()
	library.setup(self, ed, thumbs)
	_preload_thumbs.call_deferred()
	ed.toast.connect(func(t, k, m, _u): toast(t, k, m))
	ed.confirm_hide.connect(func(_c): ed.delete_sel(true))
	ed.status_changed.connect(func(_t, _d): _sync_bar())
	ed.slots_changed.connect(func(_l): _sync_bar())
	_b_lock.visible = doc.kind == "area"
	_sync_bar()

	ops.apply_snap(0.25, 15.0)
	ops.set_move_mode("grid")
	# Interiors cut the ceiling so you can see in. A street has upper floors; that cut was slicing them off.
	ed.set_cut(8.0 if doc.kind == "area" else 3.2)
	ed.mode = "3d"
	ed.select(ed.sel.duplicate())
	_finish_asset_drawer()
	library.render()
	if doc.kind == "area":
		view3d.show_rooms = false
	view3d.refresh_all()
	if doc.kind != "area":
		view3d.snap_frame()
	if doc.kind == "building":
		# A building opens looking at it from outside, roof shown, framed on the front door.
		ed.set_cut(8.0)
		ed.set_show_roof(true)
		view3d.set_outside(true)
		view3d.frame_front_door()
	pending_mode = ""
	pending_floor = -1
	if doc.kind == "area":
		_frame_area()
	return ""


## Where the camera starts in an open area (moved unchanged from the old open_room).
func _frame_area() -> void:
	var center: Array = doc.source.get("center", [])
	var shop := Vector2(float(AreaIndex.SHOP_DOOR[0]), float(AreaIndex.SHOP_DOOR[1]))
	if center.size() >= 2 and Vector2(float(center[0]), float(center[1])).distance_to(shop) < 40.0:
		# Stand on the sidewalk, north of the doors, and look at the shop front. Not down onto the roof.
		var door := Vector3(-211.3, 2237.0, 3.2)
		var eye := Vector3(-211.3, 2255.0, 5.0)
		view3d._set_from_cam(view3d.to_world(eye), view3d.to_world(door))
		view3d._update_cam()
	elif center.size() >= 2:
		## Any other spot picked on the map: look at the circle's centre from the south, high enough to see all of it.
		var r := float(doc.source.get("radius", 40.0))
		var z := float(center[2]) if center.size() >= 3 else 0.0
		var look := Vector3(float(center[0]), float(center[1]), z)
		var eye := look + Vector3(0.0, -r * 1.3, r * 0.9 + 6.0)
		view3d._set_from_cam(view3d.to_world(eye), view3d.to_world(look))
		view3d._update_cam()
	var focus_id := str(doc.source.get("focus_id", ""))
	if focus_id != "":
		var focus := AreaIndex.slot_of(doc, focus_id)
		if focus >= 0:
			ops.select([focus])


func _ready() -> void:
	resized.connect(_apply_drawer_state)


# ================================================================ shell: the 3D view, the button, the drawer
func _build_shell() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = UITheme.BG0
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	workspace = VBoxContainer.new()
	workspace.name = "Workspace"
	workspace.add_theme_constant_override("separation", 0)
	workspace.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(workspace)

	view_box = Control.new()
	view_box.name = "ViewBox"
	view_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	view_box.clip_contents = true
	workspace.add_child(view_box)
	view3d = View3D.new()
	view3d.name = "View3D"
	view3d.bare = true
	view3d.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	view_box.add_child(view3d)

	view_box.add_child(_build_bar())
	view_box.add_child(_build_msg())
	workspace.add_child(_build_drawer_handle())
	workspace.add_child(_build_asset_drawer())

	# The Asset Browser's own prompts (naming a saved set, an imported .glb) still need a text box.
	_ask_dlg = ConfirmationDialog.new()
	_ask_dlg.title = "Enter value"
	var av := UITheme.col(10)
	_ask_lbl = Label.new()
	_ask_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_ask_lbl.custom_minimum_size.x = 360
	av.add_child(_ask_lbl)
	_ask_dlg.max_size = Vector2i(560, 480)
	_ask_edit = LineEdit.new()
	_ask_edit.custom_minimum_size.x = 360
	_ask_edit.text_submitted.connect(func(_t):
		_ask_dlg.hide()
		if _ask_cb.is_valid():
			_ask_cb.call(_ask_edit.text))
	av.add_child(_ask_edit)
	_ask_dlg.add_child(av)
	_ask_dlg.confirmed.connect(func():
		if _ask_cb.is_valid():
			_ask_cb.call(_ask_edit.text))
	add_child(_ask_dlg)


## The drawer: a header bar (toggle + the library's own controls) over the asset grid.
func _build_asset_drawer() -> Control:
	asset_drawer = PanelContainer.new()
	asset_drawer.name = "AssetBrowser"
	var sb := UITheme.box(UITheme.BG1, Color.TRANSPARENT, 0, Vector4(0, 0, 0, 0))
	sb.border_color = UITheme.BORDER
	sb.border_width_top = 1
	asset_drawer.add_theme_stylebox_override("panel", sb)
	var column := UITheme.col(0)
	column.size_flags_vertical = Control.SIZE_EXPAND_FILL
	asset_drawer.add_child(column)

	asset_button = UITheme.button("Browse assets", "Primary", "Show or hide the Asset Browser\nCtrl+scroll over the grid resizes the tiles")
	asset_button.name = "AssetBrowserButton"
	asset_button.toggle_mode = true
	asset_button.button_pressed = false
	asset_button.focus_mode = Control.FOCUS_NONE
	asset_button.add_theme_font_size_override("font_size", DRAWER_BAR_FONT)
	asset_button.add_theme_color_override("font_pressed_color", UITheme.ACCENT_HOVER)
	asset_button.add_theme_color_override("font_hover_pressed_color", UITheme.ACCENT_HOVER)
	asset_button.toggled.connect(func(on: bool): set_asset_browser(on))
	var header := UITheme.row(8)
	header.add_child(asset_button)
	header.add_child(UITheme.spacer())
	_drawer_header = UITheme.row(6)
	header.add_child(_drawer_header)
	column.add_child(UITheme.margin(header, 10, 4, 12, 4))

	library = LibraryPanel.new()
	library.name = "Library"
	library.visible = false
	# The library must take the drawer's height, or it opens at its minimum size.
	library.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(library)
	return asset_drawer


## Grab strip above the drawer: drag to resize the Asset Browser (the height is remembered).
func _build_drawer_handle() -> Control:
	drawer_handle = Control.new()
	drawer_handle.name = "DrawerHandle"
	drawer_handle.custom_minimum_size.y = 10
	drawer_handle.mouse_default_cursor_shape = Control.CURSOR_VSIZE
	drawer_handle.visible = false
	drawer_handle.draw.connect(func():
		var w := drawer_handle.size.x
		var y := drawer_handle.size.y * 0.5
		drawer_handle.draw_line(Vector2(w * 0.5 - 24, y), Vector2(w * 0.5 + 24, y), UITheme.TEXT2, 3.0, true))
	drawer_handle.gui_input.connect(func(event: InputEvent):
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			_dragging_drawer = event.pressed
			if not event.pressed and _drawer_resized:
				_cfg_set("drawer", "height", _drawer_h)
		elif event is InputEventMouseMotion and _dragging_drawer:
			_drawer_resized = true
			_drawer_h = clampf(_drawer_h - event.relative.y, DRAWER_MIN_H, DRAWER_MAX_H)
			_apply_drawer_state())
	return drawer_handle


func _cfg_get(section: String, key: String, def: Variant) -> Variant:
	var c := ConfigFile.new()
	if c.load(CFG_PATH) != OK:
		return def
	return c.get_value(section, key, def)


func _cfg_set(section: String, key: String, v: Variant) -> void:
	var c := ConfigFile.new()
	c.load(CFG_PATH)
	c.set_value(section, key, v)
	c.save(CFG_PATH)


func _finish_asset_drawer() -> void:
	for c in library.header_controls():
		_drawer_header.add_child(c)
	_apply_drawer_state()
	call_deferred("_apply_drawer_state")


# ================================================================ Asset Browser: the bottom drawer opens / closes
func toggle_asset_browser() -> void:
	set_asset_browser(not drawer_open)


func set_asset_browser(on: bool) -> void:
	drawer_open = on
	_apply_drawer_state()


func is_asset_browser_open() -> bool:
	return drawer_open and library != null and library.visible


## The Asset Browser's own calls into the editor (its insides are unchanged):
func open_asset_browser(q := "") -> void:
	set_asset_browser(true)
	if q != "":
		if q in LibraryPanel.QUICK_FILTERS:
			library.set_quick_filter(q)
		else:
			library.set_search(q)


func set_tab(tab_name: String) -> void:
	if tab_name.to_lower() == "library":
		set_asset_browser(true)


func set_view(_mode_str: String) -> void:
	ed.mode = "3d"   # the Plan view is parked: the bare editor is 3D only


func prepare_asset_placement() -> bool:
	return ops.prepare_placement()


func choose_facade_asset(part: Dictionary) -> void:
	toast("%s needs the Exterior tools, which are parked on this branch." % str(part.get("label", "That style")), "warn")


func begin_paint_stripe() -> void:
	toast("Paint stripe is part of the parked Exterior tools.", "warn")


func _set_status_hint(text: String) -> void:
	if text != "":
		print("[TURF] ", text)


## Messages show on screen (top centre) for a few seconds, and go to the log.
func toast(text: String, kind := "", ms := 3200, _with_undo := false) -> void:
	var plain := RegEx.create_from_string("\\[/?[a-z]+[^\\]]*\\]").sub(text, "", true)
	print("[TURF%s] %s" % ["" if kind == "" else " " + kind, plain.replace("\n", " ")])
	if _msg == null:
		return
	_msg_lbl.text = plain
	var col: Color = {"ok": UITheme.OK, "warn": UITheme.WARN, "err": UITheme.ERR}.get(kind, UITheme.BORDER)
	var sb := UITheme.box(UITheme.BG1, col, 6, Vector4(14, 8, 14, 8), 2)
	_msg.add_theme_stylebox_override("panel", sb)
	_msg.visible = true
	_msg_timer.start(maxf(float(ms if ms > 0 else 8000), 2500.0) / 1000.0)


# ================================================================ top-centre bar and the message box
func _build_bar() -> Control:
	_bar = UITheme.row(6)
	_bar.name = "EditBar"
	_bar.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_bar.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_bar.offset_top = 10
	_b_undo = _bar_button("Undo", "Undo the last change (Ctrl+Z)", func(): do_undo())
	_b_redo = _bar_button("Redo", "Redo (Ctrl+Y or Ctrl+Shift+Z)", func(): do_redo())
	_b_lock = _bar_button("Map objects locked", "On: the game's own objects in this area can't be moved or deleted by accident.\nOff: they can. Props you add are always editable.", func(): _toggle_map_lock())
	_b_lock.toggle_mode = true
	_b_lock.button_pressed = true
	_bar_button("Save", "Save the layout (Ctrl+S). It also saves by itself as you work.", func(): do_save())
	var b := _bar_button("Build mod", "Save, then write the mod files for the game (Ctrl+B)", func(): do_build())
	b.theme_type_variation = &"Primary"
	return _bar


func _bar_button(text: String, tip: String, cb: Callable) -> Button:
	var b := UITheme.button(text, "", tip)
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 16)
	b.pressed.connect(cb)
	_bar.add_child(b)
	return b


func _build_msg() -> Control:
	_msg = PanelContainer.new()
	_msg.name = "Message"
	_msg.visible = false
	_msg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_msg.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_msg.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_msg.offset_top = 60
	_msg_lbl = Label.new()
	_msg_lbl.add_theme_font_size_override("font_size", 18)
	_msg_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_msg.add_child(_msg_lbl)
	_msg_timer = Timer.new()
	_msg_timer.one_shot = true
	_msg_timer.timeout.connect(func(): _msg.visible = false)
	_msg.add_child(_msg_timer)
	return _msg


func _sync_bar() -> void:
	if _b_undo == null or ops == null:
		return
	_b_undo.disabled = not ops.can_undo()
	_b_redo.disabled = not ops.can_redo()


func _toggle_map_lock() -> void:
	ed.protect_map = _b_lock.button_pressed
	_b_lock.text = "Map objects locked" if ed.protect_map else "Map objects unlocked"
	toast("The game's own objects are locked: only props you add can be moved." if ed.protect_map
			else "The game's own objects can now be moved and deleted. Lock them again when done.", "" if ed.protect_map else "warn")


func do_undo() -> void:
	if not ops.can_undo():
		toast("Nothing to undo.")
		return
	var what := ops.undo()
	toast("Undid: %s" % what if what != "" else "Undone.")
	_sync_bar()


func do_redo() -> void:
	if not ops.can_redo():
		toast("Nothing to redo.")
		return
	ops.redo()
	toast("Redone.")
	_sync_bar()


func do_save() -> void:
	if ops.save_now():
		toast("Saved.", "ok", 2000)
	else:
		toast("Could not save. See the log.", "err")


func do_build() -> void:
	toast("Building...", "", 10000)
	await get_tree().process_frame
	await get_tree().process_frame
	if not ops.save_now():
		toast("Not built: the layout could not be saved first.", "err", 8000)
		return
	var info := RoomBuild.build_info(doc, true, [])
	if not info.get("ok", false):
		toast("%s\n%s" % [info.get("title", "Build failed"), info.get("text", "")], "err", 10000)
		return
	toast("Mod built. %s\n%s" % [info.get("summary", ""), ProjectSettings.globalize_path(doc.work).replace("/", "\\")], "ok", 10000)


func toast_actions(text: String, kind := "", ms := 3200, _actions: Array = []) -> Control:
	toast(text, kind, ms)
	return null


func ask_text(prompt: String, default_val: String, cb: Callable) -> void:
	_ask_lbl.text = prompt
	_ask_edit.text = default_val
	_ask_cb = cb
	_ask_dlg.popup_centered()
	_ask_edit.grab_focus()
	_ask_edit.select_all()


func _apply_drawer_state() -> void:
	if workspace == null or library == null or asset_drawer == null:
		return
	library.visible = drawer_open
	drawer_handle.visible = drawer_open
	asset_button.set_pressed_no_signal(drawer_open)
	asset_button.text = "Asset Browser" if drawer_open else "Browse assets"
	asset_button.theme_type_variation = &"Small" if drawer_open else &"Primary"
	asset_button.icon = Icons.tex("chevron-down" if drawer_open else "chevron-right", 18, UITheme.TEXT2)
	# First open (no drag yet): the remembered height, or ~40% of the workspace.
	if drawer_open and not _drawer_resized and workspace.size.y > 40.0:
		_drawer_h = clampf(float(_cfg_get("drawer", "height", workspace.size.y * DRAWER_SHARE)), DRAWER_MIN_H, DRAWER_MAX_H)
	# Closed collapses to the bar's own height.
	asset_drawer.custom_minimum_size.y = _drawer_h if drawer_open else 0.0


## Every saved Asset Browser preview, decoded while the editor opens (ThumbCache.preload_all). Unchanged.
func _preload_thumbs() -> void:
	var list := []
	for m in doc.customs:
		list.append(m)
	list.append_array(Array(BuildKit.library_models()))
	if doc.kind == "building":
		list.append_array(Array(BuildKitArchetypesV3.all_models()))
		for op in LibraryPanel.STYLE_OPENINGS:
			list.append(str(op[2]))
	for c in doc.catalog:
		list.append(str(c.model))
	list.append_array(doc.model_index.keys())
	thumbs.preload_all(list)


# ================================================================ hotkeys
func _input(ev: InputEvent) -> void:
	if not visible or ed == null:
		return
	var ke := ev as InputEventKey
	if ke == null or not ke.pressed:
		return
	if get_viewport().gui_get_focus_owner() is LineEdit:
		return   # typing in the Asset Browser search
	if (ke.keycode == KEY_DELETE or ke.keycode == KEY_BACKSPACE) and not ke.echo and not ke.ctrl_pressed:
		if not ed.sel.is_empty():
			if ed.movable_sel().is_empty() and ed.sel.any(func(i): return ed.is_map_protected(int(i))):
				toast("That's one of the game's own objects. Turn off \"Map objects locked\" (top bar) to change it.", "warn")
			else:
				ed.delete_sel(true)
			get_viewport().set_input_as_handled()
		return
	if not (ke.ctrl_pressed or ke.meta_pressed):
		return
	match ke.keycode:
		KEY_Z:
			if ke.shift_pressed:
				do_redo()
			else:
				do_undo()
			get_viewport().set_input_as_handled()
		KEY_Y:
			do_redo()
			get_viewport().set_input_as_handled()
		KEY_S:
			if not ke.echo:
				do_save()
			get_viewport().set_input_as_handled()
		KEY_B:
			if not ke.echo:
				do_build()
			get_viewport().set_input_as_handled()
		KEY_Q:
			get_viewport().set_input_as_handled()
			quit_editor()


## Leave T.U.R.F. the same way closing the window does: main.gd writes anything pending and quits
## (and asks first if that write failed). Without main.gd (scripts), write what's pending and quit.
func quit_editor() -> void:
	print("[TURF] Quit (Ctrl+Q)")
	var host := get_parent()
	if host and host.has_method("_ask_quit"):
		host.notification(NOTIFICATION_WM_CLOSE_REQUEST)
		return
	ops.flush()
	get_tree().quit()
