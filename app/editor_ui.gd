## TURF bare editor: the 3D view of the room or area with its camera controls, one obvious
## Asset Browser button, and two hotkeys (Ctrl+S save, Ctrl+Q quit). Nothing else is built here.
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

## Low vision: the one button on screen is big, bold and high contrast (near-black on bright yellow).
const ASSET_BUTTON_FONT := 22
const ASSET_BUTTON_BG := Color("ffd43b")
const ASSET_BUTTON_BG_HOVER := Color("ffe066")
const ASSET_BUTTON_TEXT := Color("0b0c10")
const DRAWER_SHARE := 0.42        # the open Asset Browser takes this much of the window height
const DRAWER_MIN_H := 260.0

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

var asset_button: Button
var asset_drawer: PanelContainer
var drawer_open := false
var _drawer_header: HBoxContainer
var _ask_dlg: ConfirmationDialog
var _ask_lbl: Label
var _ask_edit: LineEdit
var _ask_cb: Callable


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
	ed.toast.connect(func(t, k, _m, _u): toast(t, k))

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

	view3d = View3D.new()
	view3d.name = "View3D"
	view3d.bare = true
	view3d.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(view3d)

	# The Asset Browser: docked along the bottom, hidden until the button opens it.
	asset_drawer = PanelContainer.new()
	asset_drawer.name = "AssetBrowser"
	var sb := UITheme.box(UITheme.BG1, Color.TRANSPARENT, 0, Vector4(0, 0, 0, 0))
	sb.border_color = ASSET_BUTTON_BG
	sb.border_width_top = 3
	asset_drawer.add_theme_stylebox_override("panel", sb)
	asset_drawer.anchor_left = 0.0
	asset_drawer.anchor_right = 1.0
	asset_drawer.anchor_top = 1.0
	asset_drawer.anchor_bottom = 1.0
	asset_drawer.visible = false
	var column := UITheme.col(0)
	column.size_flags_vertical = Control.SIZE_EXPAND_FILL
	asset_drawer.add_child(column)
	_drawer_header = UITheme.row(8)
	column.add_child(UITheme.margin(_drawer_header, 12, 8, 12, 4))
	library = LibraryPanel.new()
	library.name = "Library"
	library.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(library)
	add_child(asset_drawer)

	# The one obvious way in: a big yellow button in the top-left corner of the view.
	asset_button = Button.new()
	asset_button.name = "AssetBrowserButton"
	asset_button.focus_mode = Control.FOCUS_NONE
	asset_button.tooltip_text = "Open or close the Asset Browser"
	asset_button.add_theme_font_override("font", UITheme.font(800))
	asset_button.add_theme_font_size_override("font_size", ASSET_BUTTON_FONT)
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
		asset_button.add_theme_color_override(state, ASSET_BUTTON_TEXT)
	asset_button.add_theme_stylebox_override("normal", _button_box(ASSET_BUTTON_BG))
	asset_button.add_theme_stylebox_override("hover", _button_box(ASSET_BUTTON_BG_HOVER))
	asset_button.add_theme_stylebox_override("pressed", _button_box(ASSET_BUTTON_BG.darkened(0.12)))
	asset_button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	asset_button.add_theme_constant_override("h_separation", 12)
	asset_button.position = Vector2(16, 16)
	asset_button.pressed.connect(toggle_asset_browser)
	add_child(asset_button)
	_sync_asset_button()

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


static func _button_box(c: Color) -> StyleBoxFlat:
	var b := StyleBoxFlat.new()
	b.bg_color = c
	b.set_corner_radius_all(10)
	b.content_margin_left = 22
	b.content_margin_right = 22
	b.content_margin_top = 12
	b.content_margin_bottom = 12
	b.border_color = ASSET_BUTTON_TEXT
	b.set_border_width_all(2)
	b.shadow_color = Color(0, 0, 0, 0.55)
	b.shadow_size = 6
	return b


func _finish_asset_drawer() -> void:
	for c in library.header_controls():
		_drawer_header.add_child(c)
	_apply_drawer_state()
	call_deferred("_apply_drawer_state")


# ================================================================ Asset Browser: one button opens / closes it
func toggle_asset_browser() -> void:
	set_asset_browser(not drawer_open)


func set_asset_browser(on: bool) -> void:
	drawer_open = on
	_apply_drawer_state()


func is_asset_browser_open() -> bool:
	return drawer_open and asset_drawer != null and asset_drawer.visible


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


## No toasts in the bare editor: messages go to the log only.
func toast(text: String, kind := "", _ms := 3200, _with_undo := false) -> void:
	var plain := RegEx.create_from_string("\\[/?[a-z]+[^\\]]*\\]").sub(text, "", true).replace("\n", " ")
	print("[TURF%s] %s" % ["" if kind == "" else " " + kind, plain])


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
	if asset_drawer == null or library == null:
		return
	asset_drawer.visible = drawer_open
	library.visible = drawer_open
	var h := maxf(DRAWER_MIN_H, size.y * DRAWER_SHARE)
	asset_drawer.offset_left = 0.0
	asset_drawer.offset_right = 0.0
	asset_drawer.offset_top = -h
	asset_drawer.offset_bottom = 0.0
	_sync_asset_button()


func _sync_asset_button() -> void:
	if asset_button == null:
		return
	asset_button.text = "Close Asset Browser" if drawer_open else "Asset Browser"
	asset_button.icon = Icons.tex("x" if drawer_open else "library", 28, ASSET_BUTTON_TEXT)
	asset_button.reset_size()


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


# ================================================================ the only hotkeys: Ctrl+S save, Ctrl+Q quit
func _input(ev: InputEvent) -> void:
	if not visible or ed == null:
		return
	var ke := ev as InputEventKey
	if ke == null or not ke.pressed or ke.echo or not (ke.ctrl_pressed or ke.meta_pressed):
		return
	match ke.keycode:
		KEY_S:
			if ops.save_now():
				print("[TURF ok] Saved %s" % doc.work)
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
