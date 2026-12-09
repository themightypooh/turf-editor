## TURF workspace with building outliner, viewport tools, Inspector and asset drawer.
class_name EditorUI
extends Control

const Icons := preload("res://app/icons/icons.gd")
const Shape := preload("res://app/shape.gd")
const ShapeEditor := preload("res://app/shape_editor.gd")

signal back_home
signal reopen(dir: String)   # the room's files were rewritten (Shape): open it again

## A message to show after the room reopens (set before emitting reopen).
static var pending_toast := {}

## Help ▸ Shortcuts: [section, [[keys, what]]]. Keys use "+" inside a combo and " / " between alternatives.
const KEYS := [
	["Select", [
		["Click", "Select a wall or prop"],
		["Shift+Click", "Add to the selection"],
		["Ctrl+Click", "Toggle in the selection"],
		["Drag", "Box-select (on empty space)"],
		["Ctrl+A", "Select all props in the room"],
		["Esc", "Deselect"],
		["Ctrl+F", "Search the props list"],
		["Enter", "In search: select every match"],
		["Right-click a prop", "Cut, copy, paste here, duplicate, delete, hide, drop, mirror, fill a line, scatter, group, lock, save set, frame"],
		["Right-click empty space", "Paste here, select all, show hidden"],
	]],
	["Edit", [
		["W / E", "Move / rotate gizmo"],
		["L", "Draw wall tool (Build kit)"],
		["R / Shift+R", "Turn 90° / −90°"],
		["[ / ]", "Turn 15°"],
		["Arrows", "Nudge 0.25 m (Shift 1 m, Alt 5 cm)"],
		["I", "Sample a prop and place copies"],
		["M", "Measure distance in Plan"],
		["Ctrl+1–4", "Save a viewpoint"],
		["Shift+1–4", "Recall a viewpoint"],
		["Ctrl+D", "Duplicate (repeats your last offset)"],
		["Ctrl+C / Ctrl+X", "Copy / cut selected props"],
		["Ctrl+V", "Paste copied props (or paste here from the right-click menu)"],
		["Ctrl+G / Ctrl+Shift+G", "Group / ungroup selected props"],
		["Ctrl+L / Ctrl+Shift+L", "Lock / unlock selected props"],
		["Ctrl+Shift+C", "Copy position and turn"],
		["Ctrl+Shift+V", "Paste position and turn"],
		["Del", "Delete selected props"],
		["Alt", "Hold while dragging: no snap"],
		["Ctrl+Z / Ctrl+Y", "Undo / redo"],
	]],
	["Floors and height", [
		["PgUp / PgDn", "Upper / ground floor"],
		["Shift+PgUp", "Raise selected props"],
		["Shift+PgDn", "Lower selected props"],
		["G", "Drop onto the surface below (roofs too)"],
		["N / Shift+N", "Plan placement: next / previous surface"],
		["Ctrl+K", "Command palette: every action"],
	]],
	["View", [
		["Alt+Drag / Middle-drag", "Orbit"],
		["Right-drag+WASD", "Fly (Q/E down/up, wheel = speed)"],
		["Wheel", "Zoom toward the cursor"],
		["F", "Focus the selection"],
		["Home", "Frame everything"],
		["T", "Top view"],
		["Tab", "3D ⇄ Plan"],
		["H", "Hide in the editor only"],
		["Alt+H", "Show everything hidden"],
		["/", "Isolate the selection"],
		["Ctrl+S", "Save now (also autosaves)"],
		["?", "Help"],
	]],
]

## Help ▸ Shortcuts while shaping the building (the Shape canvas has its own keys).
const KEYS_SHAPE := [
	["Draw (free shape)", [
		["W", "Draw walls"],
		["V", "Edit corners"],
		["R", "Rectangle"],
		["D", "Front door"],
		["S", "Stairs (with 2 floors)"],
		["Click", "Add a corner"],
		["Enter / Double-click", "Close the outline"],
		["Backspace / Right-click", "Remove the last corner"],
		["Shift", "Hold: no angle snap"],
		["Ctrl", "Hold: 45° steps"],
	]],
	["Paint (4 m squares)", [
		["B", "Paint floor"],
		["E", "Erase floor"],
		["R", "Rectangle (Shift erases)"],
		["C", "Diagonal corner"],
		["D", "Front door"],
		["P", "Partition"],
		["O", "Floor opening (Upper)"],
	]],
	["View and apply", [
		["Middle-drag / Space+drag", "Pan"],
		["Wheel", "Zoom"],
		["Home / F", "Frame the shape"],
		["Ctrl+Z / Ctrl+Y", "Undo / redo"],
		["Enter", "Apply shape"],
		["Esc", "Cancel drawing, then discard"],
		["?", "Help"],
	]],
]

## Mode to switch to after the room reopens (a reshape reloads the room).
static var pending_mode := ""
var mode_name := "props"
var _asset_toggle: Button
var _inspector_title: Label
var _pub := {}           # Build & install pane widgets

const SNAP_SIZES := [0.05, 0.1, 0.25, 0.5, 1.0]
const SNAP_ANGLES := [5.0, 15.0, 45.0, 90.0]

var doc: RoomDoc
var ed: Editor
var thumbs: ThumbCache
var view3d: View3D
var plan: PlanView
var inspector: Inspector
var library: LibraryPanel
var gen: GenPanel
var building: BuildingPanel
var shape_ed: Control

var _title_main: Label
var _title_edit: LineEdit
var _title_sub: Label
var _b3d: Button
var _bplan: Button
var _bundo: Button
var _bredo: Button
var _status_dot: Panel
var _status_lbl: Label
var _bbuild: Button
var _bbuild_more: Button
var _build_pop: PopupPanel
var _publish_timer: Timer
var _installed_cache := -1  # -1 unknown, 0 no, 1 yes

var _prop_count: Label
var _filter: LineEdit
var _tree: Tree
var _closed_groups := {"advanced": true, "spare": true, "locked": true, "openings": true, "props": false, "walls": false, "edited": false}
## The Outliner lists only what you edit (walls, roof, props). The generated pieces the building
## is made of stay out of it unless this is switched on from its ⋯ menu.
var _show_structure := false
var _outliner_menu: PopupMenu
var _row_menu: PopupMenu
var _row_menu_slot := -1
var _prop_menu: PopupMenu
var _empty_menu: PopupMenu
var _menu_at: Variant = null
var _fill_dlg: ConfirmationDialog
var _fill_gap: SpinBox
var _fill_follow: CheckBox
var _fill_jitter: SpinBox
var _fill_count_lbl: Label
var _fill_target := Vector3.ZERO
var _scatter_dlg: ConfirmationDialog
var _scatter_count: SpinBox
var _scatter_radius: SpinBox
var _scatter_turn: SpinBox
var _scatter_target := Vector3.ZERO
var _row_items := {}       # slot -> TreeItem
var _ordered_slots := []   # flat list of slot ints in tree order (for Shift range-select)
var _last_clicked := -1
var _sync_tree := false
var _matched := []

var _toolbar: PanelContainer
var _camera_tools: PanelContainer
var _bookmark_menu: PopupMenu
var _level_select: OptionButton
var _show_hidden: Button
var _snap_readout: Label
var _bmove: Button
var _brot: Button
var _bwall: Button
var _wall_bar: PanelContainer
var _wall_h_opt: OptionButton
var _wall_fin_opt: OptionButton
var wall_tool: WallTool
var _last_wt_undo := Vector2i(-1, -1)
var _bsnap: Button
var _move_pill: HBoxContainer
var _move_btns := {}
var move_mode: String = "grid"
var ext_panel: ExteriorPanel
var ext_style_clip: Dictionary = {}
var _hovered_seg: Dictionary = {}
var _wall_targets: Array[Dictionary] = []
var _selecting_wall := false
var _asset_drop_preview := false
var _stripe_active: bool = false
var _stripe_start: Variant = null
var _bsnap_more: Button
var _snap_menu: PopupMenu
var _bframe: Button
var _btop: Button
var _boutside: Button
var _bview_outside: Button
var _bview_inside: Button
var _bview: Button
var _view_pop: PopupPanel
var _chk_walls: CheckButton
var _chk_rooms: CheckButton
var _cut_slider: HSlider
var _cut_val: Label
var _cut_before: Variant = null
var _sep_gizmo: Control
var _sep_cam: Control
var _tip_box: PanelContainer
var _tip_lbl: Label
var _load_card: PanelContainer
var _load_lbl: Label
var _load_title: Label
var _load_bar: ProgressBar
var _empty_card: Control
var _empty_dismissed := false

var _status_left: Label
var _status_right: Label
var _drawer_split: VBoxContainer
var _drawer_open := false
var _drawer_h := 240.0
var _drawer_handle: Control
var _dragging_drawer := false
var _drawer_resized := false       # the user has dragged the drawer divider
var _drawer_header_extra: HBoxContainer
var _draw_menu: MenuButton
var _view_menu: MenuButton
var _dock: PanelContainer
var _inspector_panes := {}
var _inspector_pane := ""
var _exterior_host: Control
var _toasts: VBoxContainer
var _help_modal: ColorRect
var _confirm_hide: ConfirmationDialog
var _ask_dlg: ConfirmationDialog
var _ask_lbl: Label
var _ask_edit: LineEdit
var _ask_cb: Callable
var _install_dlg: ConfirmationDialog
var _install_list: VBoxContainer
var _install_checks: Array = []
var _install_assets: LineEdit
var _install_adv: VBoxContainer
var _install_adv_btn: Button
var _install_warn: RichTextLabel
var _install_browse_host: FileDialog
var _install_browse_assets: FileDialog

var _tex_eye: Texture2D
var _tex_eye_off: Texture2D
var _tex_lock: Texture2D
var _tex_restore: Texture2D
var _tex_edit_dot: Texture2D
var _tex_blank: Texture2D
var _live_btn: Button
var _broof: Button
var _live_menu: PopupMenu
var _live_said := ""
var _versions_menu: PopupMenu
var _versions: Array = []
var _crumb_sep: Label
var _bleft_toggle: Button
var _bright_toggle: Button
var _bdrawer_toggle: Button
var _left_panel: Control
var _right_panel: Control
var _left_open := true          # the user's choice; Shape mode hides the Outliner without changing it
var _status_bar: Control
var _history_btn: Button
var _center: Control
var _card_sub: Label
var _card_close: Button
var _pane_stack: Control
var _history_open := false     # the undo history was asked for (it has no selection of its own)
var _bbar: PanelContainer
var _bbar_btns := {}
const CARD_W := 320.0


func open_room(dir: String) -> String:
	var d := RoomDoc.new()
	var err := d.open_dir(dir)
	if err != "":
		return err
	doc = d
	_tex_eye = Icons.tex("eye", 16, UITheme.TEXT2)
	_tex_eye_off = Icons.tex("eye-off", 16, UITheme.TEXT3)
	_tex_lock = Icons.tex("lock", 14, UITheme.TEXT3)
	_tex_restore = Icons.tex("undo", 15, UITheme.TEXT2)
	_tex_edit_dot = Icons.tex("dot", 10, UITheme.ACCENT)
	_tex_blank = Icons.tex("dot", 10, Color(0, 0, 0, 0))
	_build_shell()

	# Strict initialization order: view3d -> ed -> view3d.setup -> thumbs -> plan -> panels
	ed = Editor.new()
	ed.name = "Editor"
	add_child(ed)
	ed.setup(doc, view3d.world_root)
	view3d.setup(ed)

	thumbs = ThumbCache.new()
	thumbs.name = "ThumbCache"
	thumbs.doc = doc
	thumbs.models = ed.models
	add_child(thumbs)

	plan.setup(ed)
	plan.support_query = view3d.overhead_supports
	wall_tool = WallTool.new()
	view3d.wall_tool = wall_tool
	plan.wall_tool = wall_tool
	library.setup(self, ed, thumbs)
	thumbs.preload_progress.connect(_on_thumb_preload)
	_preload_thumbs.call_deferred()
	inspector.setup(self, ed)
	gen.setup(self, ed)
	building.setup(self, ed)
	ext_panel = ExteriorPanel.new()
	ext_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_exterior_host.add_child(ext_panel)
	ext_panel.setup(self, ed)
	view3d.ext_move_cb = _on_ext_move
	view3d.ext_click_cb = _on_ext_click
	view3d.context_requested.connect(_on_view_context)
	view3d.asset_drop_target_cb = _asset_drop_target
	view3d.asset_drop_commit_cb = _commit_asset_drop
	view3d.asset_drop_end_cb = _end_asset_drop_preview

	# Wire signals
	ed.selection_changed.connect(_on_selection_changed)
	ed.slots_changed.connect(func(_l): _upd_undo())
	ed.lists_changed.connect(_on_lists_changed)
	ed.status_changed.connect(_on_status_changed)
	ed.toast.connect(func(t, k, m, u): toast(t, k, m, u))
	ed.confirm_hide.connect(_on_confirm_hide)
	ed.models.progress.connect(_on_model_progress)
	var fetch := AreaFetch.for_room(ed.doc.work)
	if fetch:
		_area_fetch = Vector2i(0, fetch.total)
		fetch.arrived.connect(func(_r, names: Array):
			_area_fetch.x += names.size()
			_refresh_load_card())
		fetch.finished.connect(func(_r, res: Dictionary):
			_area_fetch = Vector2i.ZERO
			_refresh_load_card()
			var missing: Array = res.get("missing", [])
			if not missing.is_empty():
				toast("%d model(s) have no mesh in the game files; they show as boxes." % missing.size(), "", 5000))

	view3d.hover_tip.connect(func(t, at): _show_tip(t, at))
	plan.hover_tip.connect(func(t, at): _show_tip(t, at))
	view3d.mouse_exited.connect(func(): _show_tip("", Vector2.ZERO))
	plan.mouse_exited.connect(func(): _show_tip("", Vector2.ZERO))

	_title_main.text = _pretty_name(doc.name if doc.name != "" else doc.work.get_file())
	_fit_title()
	_title_main.tooltip_text = "Click to rename\n" + doc.work
	_title_sub.text = "" if doc.kind == "building" else _kind_name()
	_title_sub.tooltip_text = _kind_name()
	_boutside.visible = doc.kind == "building"
	_render_tree()
	ed.set_status()
	_upd_undo()
	_apply_snap(0.25, 15.0)
	set_move_mode(move_mode)
	# Interiors cut the ceiling so you can see in. A street has upper floors; that cut was slicing them off.
	var cut0 := 8.0 if doc.kind == "area" else 3.2
	ed.set_cut(cut0)
	if _cut_slider:
		_cut_slider.set_value_no_signal(cut0)
	if _cut_val:
		_cut_val.text = "Off" if cut0 >= 8.0 else "%.1f m" % cut0
	set_view("3d")
	_finish_asset_drawer()
	library.render()
	if doc.kind == "area":
		view3d.show_rooms = false
	view3d.refresh_all()
	if doc.kind != "area":
		view3d.snap_frame()
	if doc.kind == "building":
		_first_open_building()
	# Only start an empty building in Shape when it has no placed meshes.
	var start := pending_mode
	pending_mode = ""
	var blank: bool = doc.kind == "building" and doc.source.get("shape_mode", "") == "polygon" and doc.source.get("polygon", []).is_empty()
	set_mode(("shape" if blank and ed.prop_count() == 0 else "props") if start.is_empty() else start)
	if doc.kind == "area":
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
				ed.select([focus])
				plan.focus([focus])
	if pending_floor >= 0 and doc.kind == "building" and mode_name == "props":
		_set_building_floor(pending_floor, false)
		_select_floor(pending_floor)
	pending_floor = -1
	_render_levels()
	_sync_levels()
	_sync_guide(true)
	_update_empty_card()
	_show_pending_toast.call_deferred()
	_live_attach()
	_update_status_bar()
	if doc.recovered != "":
		toast_actions.call_deferred("[b]Recovered your work[/b]\n" + doc.recovered.strip_edges(), "warn", 0, [["Earlier versions", _open_versions]])
	return ""


func _ready() -> void:
	var w := get_window()
	if w and not w.files_dropped.is_connected(_on_files_dropped):
		w.files_dropped.connect(_on_files_dropped)
	resized.connect(_on_resized)


func _exit_tree() -> void:
	_live_detach()
	var w := get_window()
	if w and w.files_dropped.is_connected(_on_files_dropped):
		w.files_dropped.disconnect(_on_files_dropped)


static func _pretty_name(n: String) -> String:
	if n.contains("_") or n.contains("-") or n == n.to_lower():
		return n.replace("_", " ").replace("-", " ").capitalize()
	return n


func _begin_inline_rename() -> void:
	if doc == null or _title_edit == null:
		return
	_title_main.visible = false
	_title_edit.text = doc.work.get_file()
	_title_edit.visible = true
	_title_edit.grab_focus()
	_title_edit.select_all()


func _commit_inline_rename(raw: String) -> void:
	if _title_edit == null or not _title_edit.visible:
		return
	_title_edit.visible = false
	_title_main.visible = true
	if doc == null:
		return
	var slug := HomeScreen.slug_of(raw)
	if slug == "" or slug == doc.work.get_file():
		return
	var new_dir := doc.work.get_base_dir().path_join(slug)
	if DirAccess.dir_exists_absolute(new_dir):
		toast("[b]Not renamed[/b]\nThere is already a building called %s." % slug, "warn", 4.0)
		return
	if ed and not ed.save(false):
		toast("[b]Not renamed[/b]\nSave the current layout first.", "err", 4.0)
		return
	_live_detach()
	var old_dir := doc.work
	var e := DirAccess.rename_absolute(old_dir, new_dir)
	if e != OK:
		_live_attach()
		toast("[b]Not renamed[/b]\nCould not rename folder (%s)." % error_string(e), "err", 5.0)
		return
	var new_int := slug.replace("-", "_")
	doc.work = new_dir
	doc.name = new_int
	for pair in [["interior.json", "interior"], ["source.json", "interior"]]:
		var p := new_dir.path_join(pair[0])
		var d = RoomDoc.read_json(p, {})
		if typeof(d) == TYPE_DICTIONARY:
			d[pair[1]] = new_int
			if pair[0] == "interior.json" and d.has("rooms") and d.rooms is Array and not d.rooms.is_empty():
				d.rooms[0]["name"] = new_int
			RoomDoc.write_json(p, d)
	_title_main.text = _pretty_name(new_int)
	_fit_title()
	_title_main.tooltip_text = "Click to rename\n" + new_dir
	_live_attach()
	toast("Renamed to %s." % _title_main.text, "ok", 3.0)


## The room name takes its own width (no early "Buildi…"), up to a cap that keeps the header calm.
func _fit_title() -> void:
	var f := _title_main.get_theme_font("font")
	var w := f.get_string_size(_title_main.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x if f else 120.0
	_title_main.custom_minimum_size.x = minf(ceilf(w) + 2.0, 280.0)


func _kind_name() -> String:
	match doc.kind:
		"building":
			return "Building"
		"sky":
			return "Sky room"
		"area":
			return "Open area"
	return "Game interior (advanced)"


# ================================================================ shell
func _build_shell() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = UITheme.BG0
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	var root := UITheme.col(0)
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(root)

	root.add_child(_build_header())

	var body := UITheme.row(0)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(body)
	body.add_child(_build_left())
	var workspace := VBoxContainer.new()
	# A VBox with an explicit drawer height, not a VSplitContainer: this engine
	# build ignores VSplitContainer.split_offset, which collapsed the drawer.
	workspace.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	workspace.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_drawer_split = workspace
	body.add_child(workspace)
	workspace.add_child(_build_centre())
	# The Inspector is no longer a permanent full-height column: it's a floating card over the
	# viewport that appears only when there is something to show (a selection or an open section).
	_center.add_child(_build_right())
	_center.add_child(_build_building_bar())
	workspace.add_child(_build_drawer_handle())
	workspace.add_child(_build_asset_drawer())
	root.add_child(_build_status_bar())

	_build_help_modal()
	_build_palette()
	_confirm_hide = ConfirmationDialog.new()
	_confirm_hide.title = "Delete props?"
	_confirm_hide.ok_button_text = "Delete"
	_confirm_hide.confirmed.connect(func():
		if ed.has_method("delete_sel"):
			ed.delete_sel(true)
		else:
			ed.hide_sel(true))
	add_child(_confirm_hide)
	_confirm_hide.get_ok_button().theme_type_variation = "Danger"

	_ask_dlg = ConfirmationDialog.new()
	_ask_dlg.title = "Enter value"
	var av := UITheme.col(10)
	_ask_lbl = Label.new()
	_ask_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_ask_lbl.custom_minimum_size.x = 360   # wrapped text needs a width or the window grows off the screen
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
	_ask_dlg.get_ok_button().theme_type_variation = "Primary"

	_build_prop_tool_dialogs()
	_build_install_dialog()

	_publish_timer = Timer.new()
	_publish_timer.one_shot = true
	_publish_timer.timeout.connect(_refresh_open_publish_status)
	add_child(_publish_timer)


func _build_header() -> Control:
	# One calm row: where you are on the left, the view and history in the middle,
	# one quiet status plus the panel toggles and Build & Install on the right.
	var hdr := PanelContainer.new()
	hdr.theme_type_variation = "Header"
	hdr.custom_minimum_size.y = 48
	var h := UITheme.row(6)
	h.alignment = BoxContainer.ALIGNMENT_BEGIN

	var back := UITheme.tool_button("arrow-left", "All rooms (saves first)")
	back.pressed.connect(go_home)
	h.add_child(back)

	var logo := TextureRect.new()
	logo.texture = Icons.logo(22)
	logo.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	logo.custom_minimum_size = Vector2(26, 26)
	logo.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	logo.tooltip_text = "T.U.R.F."
	h.add_child(logo)

	# Breadcrumb: room name (click to rename) / floor switcher.
	var titles := UITheme.row(6)
	titles.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_title_main = Label.new()
	_title_main.add_theme_font_override("font", UITheme.font(600))
	_title_main.add_theme_font_size_override("font_size", 13)
	_title_main.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_title_main.clip_text = true
	_title_main.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_title_main.mouse_filter = Control.MOUSE_FILTER_STOP
	_title_main.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_title_main.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			_begin_inline_rename())
	titles.add_child(_title_main)
	_title_edit = LineEdit.new()
	_title_edit.visible = false
	_title_edit.custom_minimum_size = Vector2(160, 26)
	_title_edit.add_theme_font_size_override("font_size", 13)
	_title_edit.text_submitted.connect(func(t: String): _commit_inline_rename(t))
	_title_edit.focus_exited.connect(func():
		if _title_edit.visible:
			_commit_inline_rename(_title_edit.text))
	titles.add_child(_title_edit)
	# Kind is only worth saying when it isn't a plain building.
	_title_sub = UITheme.label("", "Caption")
	_title_sub.add_theme_color_override("font_color", UITheme.TEXT3)
	_title_sub.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	titles.add_child(_title_sub)
	_crumb_sep = UITheme.label("/", "Caption")
	_crumb_sep.add_theme_color_override("font_color", UITheme.TEXT3)
	_crumb_sep.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	titles.add_child(_crumb_sep)
	# The one floor switcher (was a dropdown in the Outliner + text in the status bar).
	_level_select = OptionButton.new()
	_level_select.add_item("Ground floor")
	if doc.upper_floor_z() > 0.0:
		_level_select.add_item("Upper floor")
	_level_select.tooltip_text = "Switch floors  (Page Up / Page Down)"
	_level_select.flat = true
	_level_select.focus_mode = Control.FOCUS_NONE
	_level_select.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_level_select.add_theme_font_size_override("font_size", 13)
	_level_select.add_theme_color_override("font_color", UITheme.TEXT2)
	_level_select.item_selected.connect(_select_floor)
	titles.add_child(_level_select)
	h.add_child(titles)

	var lspace := Control.new()
	lspace.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(lspace)

	# 3D / Plan segment
	var seg := PanelContainer.new()
	seg.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	seg.add_theme_stylebox_override("panel", UITheme.box(UITheme.BG0, Color.TRANSPARENT, 8, Vector4(2, 2, 2, 2)))
	var srow := UITheme.row(2)
	_b3d = UITheme.button("3D", "Ghost", "3D view  (Tab)", "cube")
	_b3d.toggle_mode = true
	_b3d.custom_minimum_size.y = 26
	_b3d.pressed.connect(func(): set_view("3d"))
	_bplan = UITheme.button("Plan", "Ghost", "Floor plan  (Tab)", "grid")
	_bplan.toggle_mode = true
	_bplan.custom_minimum_size.y = 26
	_bplan.pressed.connect(func(): set_view("plan"))
	for b in [_b3d, _bplan]:
		b.add_theme_stylebox_override("normal", UITheme.box(Color(0, 0, 0, 0), Color.TRANSPARENT, 6, Vector4(9, 3, 11, 3)))
		b.add_theme_stylebox_override("hover", UITheme.box(Color(1, 1, 1, 0.05), Color.TRANSPARENT, 6, Vector4(9, 3, 11, 3)))
		b.add_theme_stylebox_override("pressed", UITheme.box(UITheme.BG3, Color.TRANSPARENT, 6, Vector4(9, 3, 11, 3)))
		b.add_theme_stylebox_override("hover_pressed", UITheme.box(UITheme.BG3, Color.TRANSPARENT, 6, Vector4(9, 3, 11, 3)))
		b.add_theme_font_size_override("font_size", 12)
		srow.add_child(b)
	seg.add_child(srow)
	h.add_child(seg)

	var hist := UITheme.row(0)
	hist.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_bundo = UITheme.tool_button("undo", "Undo  (Ctrl+Z)")
	_bundo.pressed.connect(_do_undo)
	hist.add_child(_bundo)
	_bredo = UITheme.tool_button("redo", "Redo  (Ctrl+Y)")
	_bredo.pressed.connect(_do_redo)
	hist.add_child(_bredo)
	h.add_child(hist)

	var header_space := Control.new()
	header_space.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(header_space)

	# One quiet status: save state, then the game link as a small icon beside it.
	var st := UITheme.row(6)
	st.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_status_dot = UITheme.dot(UITheme.OK, 6) as Panel
	st.add_child(_status_dot)
	_status_lbl = UITheme.label("Saved", "Caption")
	_status_lbl.custom_minimum_size.x = 0
	_status_lbl.add_theme_color_override("font_color", UITheme.TEXT3)
	st.add_child(_status_lbl)
	# click the save status: go back to an earlier saved version
	st.mouse_filter = Control.MOUSE_FILTER_STOP
	for c in st.get_children():
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	st.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	st.tooltip_text = "Saved automatically. Click to go back to an earlier version."
	st.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			_open_versions())
	h.add_child(st)
	_versions_menu = PopupMenu.new()
	_versions_menu.id_pressed.connect(_on_version_pick)
	add_child(_versions_menu)

	# Live game link: an icon (tinted by state); words only when it matters.
	_live_btn = Button.new()
	_live_btn.flat = true
	_live_btn.focus_mode = Control.FOCUS_NONE
	_live_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_live_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_live_btn.custom_minimum_size = Vector2(UITheme.ROW_H, UITheme.ROW_H)
	_live_btn.add_theme_font_size_override("font_size", 12)
	_live_btn.pressed.connect(_open_live_menu)
	h.add_child(_live_btn)
	_live_menu = PopupMenu.new()
	_live_menu.id_pressed.connect(_on_live_menu)
	add_child(_live_menu)

	h.add_child(UITheme.vsep(18))
	# Panel toggles + help: everything that is hidden stays one click away.
	_bleft_toggle = UITheme.tool_button("panel-left", "Show or hide the Outliner", true, 18)
	_bleft_toggle.button_pressed = true
	_bleft_toggle.toggled.connect(func(on: bool): _set_left_open(on, true))
	h.add_child(_bleft_toggle)
	_bdrawer_toggle = UITheme.button("Asset Browser", "Small", "Show or hide the Asset Browser", "library")
	_bdrawer_toggle.toggle_mode = true
	_bdrawer_toggle.focus_mode = Control.FOCUS_NONE
	_bdrawer_toggle.toggled.connect(func(on: bool):
		if _asset_toggle and _asset_toggle.button_pressed != on:
			_asset_toggle.button_pressed = on)
	h.add_child(_bdrawer_toggle)
	_bright_toggle = UITheme.tool_button("panel-right", "Show or hide the Inspector card (it appears when something is selected)", true, 18)
	_bright_toggle.button_pressed = true
	_bright_toggle.toggled.connect(func(on: bool): _set_right_open(on))
	h.add_child(_bright_toggle)
	var bcmd := UITheme.tool_button("search", "Find any action  (Ctrl+K)")
	bcmd.pressed.connect(open_palette)
	h.add_child(bcmd)
	var bhelp := UITheme.tool_button("help", "Help and keyboard shortcuts  (?)")
	bhelp.pressed.connect(func(): _toggle_help(true))
	h.add_child(bhelp)
	var gap := Control.new()
	gap.custom_minimum_size.x = 4
	h.add_child(gap)

	# Build & Install split button
	var split := UITheme.row(1)
	split.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_bbuild = UITheme.button("Build & Install", "Primary", "Save, build the mod, then install it into your game", "build")
	_bbuild.custom_minimum_size.y = 32
	_split_style(_bbuild, true)
	_bbuild.pressed.connect(func(): _build(true))
	split.add_child(_bbuild)
	_bbuild_more = Button.new()
	_bbuild_more.theme_type_variation = "Primary"
	_bbuild_more.icon = Icons.tex("chevron-down", 16, Color.WHITE)
	_bbuild_more.focus_mode = Control.FOCUS_NONE
	_bbuild_more.tooltip_text = "Build readiness & options"
	_bbuild_more.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_bbuild_more.custom_minimum_size = Vector2(30, 32)
	_split_style(_bbuild_more, false)
	split.add_child(_bbuild_more)
	_build_pop = PopupPanel.new()
	_build_pop.add_child(_build_publish_pane())
	_build_pop.about_to_popup.connect(_refresh_publish)
	add_child(_build_pop)
	_bbuild_more.pressed.connect(open_build_popover)
	h.add_child(split)

	hdr.add_child(UITheme.margin(h, 4, 0, 4, 0))
	return hdr


func _split_style(b: Button, left: bool) -> void:
	var cols := {"normal": UITheme.ACCENT, "hover": UITheme.ACCENT_HOVER, "pressed": UITheme.ACCENT_PRESS,
			"hover_pressed": UITheme.ACCENT_PRESS, "disabled": Color(UITheme.ACCENT, 0.4)}
	for st in cols:
		var pressed: bool = st == "pressed" or st == "hover_pressed"
		var s := UITheme.bevel(cols[st], not pressed, Vector4(12, 6, 12, 6) if left else Vector4(7, 6, 7, 6), 2, UITheme.OUTLINE, Color("ffa6d6"), Color("7d0a47"))
		b.add_theme_stylebox_override(st, s)


func _popup_menu_at(m: PopupMenu, global_pos: Vector2, min_w := 0) -> void:
	var win := get_window()
	var screen_pos := Vector2(win.position) + global_pos
	m.min_size = Vector2i(min_w, 0)
	m.popup(Rect2i(Vector2i(screen_pos), Vector2i(min_w, 0)))


# ================================================================ prop right-click menu, fill, scatter
func _on_view_context(pos: Vector2, slot: int) -> void:
	_menu_at = view3d.surface_at(pos)
	var s := slot
	if s >= 0 and not doc.movable(s):
		s = -1                      # a wall / roof: show the empty-space menu
	if s >= 0:
		if not ed.is_sel(s):
			ed.select_slot_or_group(s)
		_fill_prop_menu()
		_popup_menu_at(_prop_menu, view3d.get_global_rect().position + pos, 252)
	else:
		_fill_empty_menu()
		_popup_menu_at(_empty_menu, view3d.get_global_rect().position + pos, 220)


func _fill_prop_menu() -> void:
	var m := _prop_menu
	m.clear()
	var movable: Array = ed.movable_sel()
	var can_move := not movable.is_empty()
	m.add_item("Cut  (Ctrl+X)", 0)
	m.set_item_disabled(m.get_item_count() - 1, not can_move)
	m.add_item("Copy  (Ctrl+C)", 1)
	m.set_item_disabled(m.get_item_count() - 1, not can_move)
	if ed.clip_has():
		m.add_item("Paste here (%d)" % ed.clip_count(), 2)
	else:
		m.add_item("Paste here", 2)
		m.set_item_disabled(m.get_item_count() - 1, true)
	m.set_item_tooltip(m.get_item_count() - 1, "Puts the copied props' bottom-centre on the surface you right-clicked")
	m.add_item("Duplicate  (Ctrl+D)", 3)
	m.set_item_disabled(m.get_item_count() - 1, not can_move)
	m.add_item("Delete  (Del)", 4)
	m.set_item_disabled(m.get_item_count() - 1, not can_move)
	m.add_item("Hide in view", 5)
	m.set_item_disabled(m.get_item_count() - 1, not can_move)
	m.add_separator()
	m.add_item("Drop to surface  (G)", 7)
	m.set_item_disabled(m.get_item_count() - 1, not can_move)
	m.add_item("Mirror left-right", 8)
	m.set_item_disabled(m.get_item_count() - 1, not can_move)
	m.add_item("Mirror front-back", 9)
	m.set_item_disabled(m.get_item_count() - 1, not can_move)
	m.add_separator()
	m.add_item("Fill a line to here…", 10)
	m.set_item_disabled(m.get_item_count() - 1, not can_move)
	m.set_item_tooltip(m.get_item_count() - 1, "Repeat the prop from where it stands to the point you right-clicked")
	m.add_item("Scatter copies here…", 11)
	m.set_item_disabled(m.get_item_count() - 1, not can_move)
	m.set_item_tooltip(m.get_item_count() - 1, "Scatter copies of the selected props around the point you right-clicked")
	m.add_separator()
	m.add_item("Select all of this model", 6)
	m.add_item("Group  (Ctrl+G)", 12)
	m.set_item_disabled(m.get_item_count() - 1, movable.size() < 2)
	m.add_item("Ungroup  (Ctrl+Shift+G)", 13)
	m.set_item_disabled(m.get_item_count() - 1, not movable.any(func(i): return ed.group_of(int(i)) != ""))
	m.add_item("Lock  (Ctrl+L)", 14)
	m.set_item_disabled(m.get_item_count() - 1, not movable.any(func(i): return not ed.is_user_locked(int(i))))
	m.set_item_tooltip(m.get_item_count() - 1, "Locked props can't be picked or moved in 3D or Plan until you unlock them")
	m.add_item("Unlock  (Ctrl+Shift+L)", 15)
	m.set_item_disabled(m.get_item_count() - 1, not ed.sel.any(func(i): return ed.is_user_locked(int(i))))
	m.add_separator()
	m.add_item("Save set…", 16)
	m.add_item("Frame", 17)


func _fill_empty_menu() -> void:
	var m := _empty_menu
	m.clear()
	if ed.clip_has():
		m.add_item("Paste here (%d)" % ed.clip_count(), 20)
	else:
		m.add_item("Paste here", 20)
		m.set_item_disabled(m.get_item_count() - 1, true)
	m.add_item("Select all", 21)
	m.add_item("Show hidden", 22)
	m.set_item_disabled(m.get_item_count() - 1, ed.view_hidden.is_empty())


func _on_prop_menu(id: int) -> void:
	match id:
		0:
			ed.clip_copy(true)
		1:
			ed.clip_copy(false)
		2:
			ed.clip_paste(_menu_at)
		3:
			ed.duplicate_sel()
		4:
			ed.delete_sel()
		5:
			ed.view_hide_sel()
		6:
			var slot := ed.primary()
			if slot >= 0:
				var model := str(doc.state(slot).model)
				var all := []
				for i in doc.n:
					if str(doc.state(i).model) == model and not doc.state(i).hidden:
						all.append(i)
				ed.select(all)
		7:
			ed.drop_sel()
		8:
			ed.mirror_sel("x")
		9:
			ed.mirror_sel("y")
		10:
			_ask_fill_line(_menu_at)
		11:
			_ask_scatter(_menu_at)
		12:
			ed.group_sel()
		13:
			ed.ungroup_sel()
		14:
			ed.lock_sel()
		15:
			ed.unlock_sel()
		16:
			library._capture_set()
		17:
			_frame_active()


func _on_empty_menu(id: int) -> void:
	match id:
		20:
			ed.clip_paste(_menu_at)
		21:
			ed.select_all()
		22:
			ed.show_all_view_hidden()


func _spin(minv: float, maxv: float, step: float, val: float) -> SpinBox:
	var s := SpinBox.new()
	s.min_value = minv
	s.max_value = maxv
	s.step = step
	s.value = val
	s.custom_minimum_size.x = 110
	return s


func _build_prop_tool_dialogs() -> void:
	_fill_dlg = ConfirmationDialog.new()
	_fill_dlg.title = "Fill a line"
	_fill_dlg.ok_button_text = "Fill"
	_fill_dlg.max_size = Vector2i(560, 420)
	var fv := UITheme.col(8)
	var frow := UITheme.row(8)
	frow.add_child(UITheme.label("Gap between copies (m)", "", ""))
	frow.add_child(UITheme.spacer())
	_fill_gap = _spin(0.0, 10.0, 0.05, 0.25)
	frow.add_child(_fill_gap)
	fv.add_child(frow)
	_fill_follow = CheckBox.new()
	_fill_follow.text = "Turn each copy to follow the line"
	_fill_follow.button_pressed = true
	fv.add_child(_fill_follow)
	var jrow := UITheme.row(8)
	jrow.add_child(UITheme.label("Random turn (± degrees)", "", ""))
	jrow.add_child(UITheme.spacer())
	_fill_jitter = _spin(0.0, 180.0, 5.0, 0.0)
	jrow.add_child(_fill_jitter)
	fv.add_child(jrow)
	_fill_count_lbl = UITheme.label("", "Caption")
	_fill_count_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_fill_count_lbl.custom_minimum_size.x = 360
	fv.add_child(_fill_count_lbl)
	_fill_dlg.add_child(fv)
	_fill_gap.value_changed.connect(func(_v): _update_fill_count())
	_fill_dlg.confirmed.connect(func():
		ed.fill_line(_fill_target, {"gap": _fill_gap.value, "follow": _fill_follow.button_pressed, "jitter": _fill_jitter.value}))
	add_child(_fill_dlg)
	_fill_dlg.get_ok_button().theme_type_variation = "Primary"

	_scatter_dlg = ConfirmationDialog.new()
	_scatter_dlg.title = "Scatter copies"
	_scatter_dlg.ok_button_text = "Scatter"
	_scatter_dlg.max_size = Vector2i(560, 460)
	var sv := UITheme.col(8)
	var crow := UITheme.row(8)
	crow.add_child(UITheme.label("Number of copies", "", ""))
	crow.add_child(UITheme.spacer())
	_scatter_count = _spin(1, 100, 1, 8)
	crow.add_child(_scatter_count)
	sv.add_child(crow)
	var rrow := UITheme.row(8)
	rrow.add_child(UITheme.label("Spread radius (m)", "", ""))
	rrow.add_child(UITheme.spacer())
	_scatter_radius = _spin(0.2, 40.0, 0.1, 2.0)
	rrow.add_child(_scatter_radius)
	sv.add_child(rrow)
	var trow := UITheme.row(8)
	trow.add_child(UITheme.label("Random turn (± degrees)", "", ""))
	trow.add_child(UITheme.spacer())
	_scatter_turn = _spin(0.0, 180.0, 5.0, 45.0)
	trow.add_child(_scatter_turn)
	sv.add_child(trow)
	var note := UITheme.label("Copies land on the surface below them and avoid props already there.", "Caption")
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.custom_minimum_size.x = 360
	sv.add_child(note)
	_scatter_dlg.add_child(sv)
	_scatter_dlg.confirmed.connect(func():
		ed.scatter_here(_scatter_target, {"count": int(_scatter_count.value), "radius": _scatter_radius.value, "turn": _scatter_turn.value}))
	add_child(_scatter_dlg)
	_scatter_dlg.get_ok_button().theme_type_variation = "Primary"


func _ask_fill_line(at: Variant) -> void:
	if not (at is Vector3):
		return
	if ed.primary() < 0:
		toast("Select the prop to repeat first.", "warn", 2600)
		return
	_fill_target = at
	_fill_gap.value = 0.25
	_fill_follow.button_pressed = true
	_fill_jitter.value = 0.0
	_update_fill_count()
	_fill_dlg.popup_centered()


func _update_fill_count() -> void:
	if not is_instance_valid(_fill_count_lbl):
		return
	var plan := ed.fill_line_plan(_fill_target, _fill_gap.value)
	var n := int(plan.get("count", 0))
	if n <= 0:
		_fill_count_lbl.text = "The line is too short for a copy. Aim further away or lower the gap."
	else:
		_fill_count_lbl.text = "%d copy%s · spacing %.2f m along %.1f m" % [n, "" if n == 1 else "s", float(plan.get("spacing", 0.0)), float(plan.get("length", 0.0))]


func _ask_scatter(at: Variant) -> void:
	if not (at is Vector3):
		return
	if ed.movable_sel().is_empty():
		toast("Select the props to scatter first.", "warn", 2800)
		return
	_scatter_target = at
	_scatter_count.value = 8
	_scatter_radius.value = 2.0
	_scatter_turn.value = 45.0
	_scatter_dlg.popup_centered()


## One mode tab: icon + label + a status mark (tick when done, amber dot when it needs you).
func _build_left() -> Control:
	var left_panel := PanelContainer.new()
	left_panel.custom_minimum_size.x = 216
	left_panel.add_theme_stylebox_override("panel", _side_box(true))
	_left_panel = left_panel
	var v := UITheme.col(10)
	left_panel.add_child(UITheme.margin(v, 14, 12, 12, 10))

	var lh := UITheme.row(6)
	lh.add_child(UITheme.label("Outliner", "Title"))
	lh.add_child(UITheme.spacer())
	var lm := MenuButton.new()
	lm.icon = Icons.tex("more", 18, Color.WHITE)
	lm.tooltip_text = "Outliner options"
	lm.focus_mode = Control.FOCUS_NONE
	lm.flat = true
	_outliner_menu = lm.get_popup()
	_outliner_menu.about_to_popup.connect(_fill_outliner_menu)
	_outliner_menu.id_pressed.connect(_on_outliner_menu)
	lh.add_child(lm)
	v.add_child(lh)

	_filter = LineEdit.new()
	_filter.placeholder_text = "Find a part"
	_filter.clear_button_enabled = true
	_filter.right_icon = Icons.tex("search", 16, UITheme.TEXT3)
	_filter.tooltip_text = "Ctrl+F · Enter selects every match · ↓ moves into the list"
	_filter.text_changed.connect(func(_t): _render_tree())
	_filter.text_submitted.connect(func(_t): _select_matches())
	_filter.gui_input.connect(_on_filter_key)
	v.add_child(_filter)

	_prop_count = UITheme.label("", "Caption")
	_prop_count.add_theme_color_override("font_color", UITheme.TEXT3)
	_prop_count.visible = false
	v.add_child(_prop_count)

	_tree = Tree.new()
	_tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_tree.hide_root = true
	_tree.select_mode = Tree.SELECT_MULTI
	_tree.allow_reselect = true
	_tree.auto_tooltip = false
	_tree.item_selected.connect(_on_tree_selected)
	_tree.multi_selected.connect(_on_tree_multi)
	_tree.item_activated.connect(_on_tree_activated)
	_tree.button_clicked.connect(_on_tree_button)
	_tree.item_collapsed.connect(_on_tree_collapsed)
	_tree.gui_input.connect(_on_tree_gui_input)
	_tree.item_edited.connect(_on_tree_item_edited)
	_row_menu = PopupMenu.new()
	_row_menu.id_pressed.connect(_on_row_menu)
	add_child(_row_menu)
	_prop_menu = PopupMenu.new()
	_prop_menu.id_pressed.connect(_on_prop_menu)
	add_child(_prop_menu)
	_empty_menu = PopupMenu.new()
	_empty_menu.id_pressed.connect(_on_empty_menu)
	add_child(_empty_menu)
	v.add_child(_tree)
	return left_panel


func _build_centre() -> Control:
	var center := Control.new()
	_center = center
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	center.clip_contents = true

	view3d = View3D.new()
	view3d.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.add_child(view3d)
	plan = PlanView.new()
	plan.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	plan.visible = false
	center.add_child(plan)

	# One compact tool pill floats at the upper-left edge of the viewport:
	# Select / Move / Rotate / Draw, the snap controls beside them, and View.
	_toolbar = PanelContainer.new()
	_toolbar.add_theme_stylebox_override("panel", UITheme.glass_box(UITheme.R_CARD, Vector4(5, 5, 5, 5)))
	_toolbar.position = Vector2(12, 12)
	var tool_rows := UITheme.col(4)
	var tr := UITheme.row(2)
	tool_rows.add_child(tr)
	var select_btn := UITheme.button("Select", "Tool", "Return to selection")
	select_btn.pressed.connect(func():
		prepare_asset_placement()
		_stripe_active = false
		_stripe_start = null
		view3d.clear_ext_outlines()
		set_wall_tool(false)
		view3d.cancel_place_ghost()
		plan.cancel_place_ghost()
		_show_selection_inspector())
	tr.add_child(select_btn)
	_bmove = UITheme.tool_button("move", "Move  (W)", true)
	_bmove.pressed.connect(func(): _set_gizmo("translate"))
	_brot = UITheme.tool_button("rotate", "Rotate  (E)", true)
	_brot.pressed.connect(func(): _set_gizmo("rotate"))
	_bmove.button_pressed = true
	_bmove.text = "Move"
	_brot.text = "Rotate"
	for tb in [_bmove, _brot]:
		tb.add_theme_font_size_override("font_size", 12)
		tb.custom_minimum_size.x = 0
		tb.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
	tr.add_child(_bmove)
	tr.add_child(_brot)
	# The wall tool's state holder; the visible control lives in the Draw menu.
	_bwall = UITheme.button("Wall", "Tool", "Draw angled walls, half walls or railings  (L)", "wall-line")
	_bwall.toggle_mode = true
	_draw_menu = MenuButton.new()
	_draw_menu.text = "Draw ▾"
	_draw_menu.tooltip_text = "Draw and build tools"
	_draw_menu.focus_mode = Control.FOCUS_NONE
	_draw_menu.custom_minimum_size.y = 30
	_draw_menu.add_theme_font_size_override("font_size", 12)
	var dpop := _draw_menu.get_popup()
	if doc.kind == "building":
		dpop.add_item("Shape / footprint…", 0)
	dpop.add_check_item("Draw walls  (L)", 1)
	if doc.kind == "building":
		dpop.add_item("Paint stripe", 2)
	dpop.id_pressed.connect(_on_draw_menu)
	tr.add_child(_draw_menu)
	_sep_gizmo = _tb_sep()
	tr.add_child(_sep_gizmo)
	_move_pill = UITheme.row(0)
	var mgrp := ButtonGroup.new()
	for mspec in [["grid", "Grid", "Snap movement to grid & angle (C to cycle)"],
			["normal", "Normal", "Free 1:1 smooth movement (C to cycle)"],
			["precision", "Precision", "0.2x dampened fine movement & 0.01 m steps (C to cycle)"]]:
		var mcode: String = mspec[0]
		var mb := UITheme.button(mspec[1], "Small", mspec[2])
		mb.toggle_mode = true
		mb.button_group = mgrp
		mb.button_pressed = (mcode == move_mode)
		mb.custom_minimum_size.y = 26
		mb.toggled.connect(func(on):
			if on:
				set_move_mode(mcode))
		_move_btns[mcode] = mb
		_move_pill.add_child(mb)
	_move_pill.visible = false   # state holders; Grid / Normal / Precision live in the snap menu
	tr.add_child(_move_pill)
	_bsnap = _move_btns["grid"]
	_bsnap_more = _chevron_button("Snap size")
	_snap_menu = PopupMenu.new()
	_snap_menu.hide_on_checkable_item_selection = false
	_snap_menu.add_separator("Movement")
	_snap_menu.add_radio_check_item("Grid snap   C", 20)
	_snap_menu.add_radio_check_item("Normal (free)", 21)
	_snap_menu.add_radio_check_item("Precision (0.2×)", 22)
	_snap_menu.add_separator("Grid")
	for k in SNAP_SIZES.size():
		_snap_menu.add_radio_check_item(("%.2f m" % SNAP_SIZES[k]).replace(".00 m", " m").replace("0 m", " m") if SNAP_SIZES[k] < 1.0 else "1 m", k)
	_snap_menu.add_separator("Angle")
	for k in SNAP_ANGLES.size():
		_snap_menu.add_radio_check_item("%d°" % int(SNAP_ANGLES[k]), 10 + k)
	_snap_menu.id_pressed.connect(_on_snap_menu)
	add_child(_snap_menu)
	_bsnap_more.pressed.connect(func():
		var r := _bsnap_more.get_global_rect()
		_popup_menu_at(_snap_menu, Vector2(r.position.x - 30, r.end.y + 8), 150))
	tr.add_child(_bsnap_more)
	_snap_readout = UITheme.label("", "Num")
	_snap_readout.tooltip_text = "Movement and snap: click to change  (C cycles)"
	_snap_readout.mouse_filter = Control.MOUSE_FILTER_STOP
	_snap_readout.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_snap_readout.gui_input.connect(func(e):
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			var r := _bsnap_more.get_global_rect()
			_popup_menu_at(_snap_menu, Vector2(r.position.x - 30, r.end.y + 8), 170))
	tr.add_child(_snap_readout)
	tr.add_child(_tb_sep())
	# Camera / visibility state holders; the visible controls live in the View menu.
	_bframe = UITheme.tool_button("frame", "Frame everything  (Home) · F focuses the selection")
	_bframe.pressed.connect(func():
		if not ed.sel.is_empty():
			if ed.mode == "3d":
				view3d.focus(ed.sel)
			else:
				plan.focus(ed.sel)
		else:
			ed.set_room(-1)
			_frame_active())
	_btop = UITheme.tool_button("top", "Top view  (T)")
	_btop.pressed.connect(func():
		set_view("3d")
		view3d.top_view())
	_boutside = UITheme.tool_button("outside", "Outside: the whole building with its facade and roof", true)
	_boutside.pressed.connect(_toggle_outside)
	_bview_outside = UITheme.button("View outside", "Ghost", "Frame the whole building from outside", "outside")
	_bview_outside.pressed.connect(func():
		set_view("3d")
		_boutside.set_pressed_no_signal(true)
		_toggle_outside())
	_bview_inside = UITheme.button("View inside", "Ghost", "Frame the interior and hide the roof", "home")
	_bview_inside.pressed.connect(func():
		set_view("3d")
		_boutside.set_pressed_no_signal(false)
		_toggle_outside()
		set_roof(false))
	_broof = UITheme.button("Roof hidden", "Ghost", "Show or hide the roof  (U)", "eye-off")
	_broof.toggle_mode = true
	_broof.toggled.connect(func(on: bool): set_roof(on))
	_bview = UITheme.tool_button("view", "View options: walls, room outlines, ceiling cut")
	_build_view_popup()
	_view_menu = MenuButton.new()
	_view_menu.text = "View ▾"
	_view_menu.tooltip_text = "Camera and visibility"
	_view_menu.focus_mode = Control.FOCUS_NONE
	_view_menu.custom_minimum_size.y = 30
	_view_menu.add_theme_font_size_override("font_size", 12)
	var vpop := _view_menu.get_popup()
	vpop.add_item("Frame everything  (Home)", 0)
	vpop.add_item("Focus selection  (F)", 1)
	vpop.add_item("Top view  (T)", 2)
	vpop.add_separator()
	vpop.add_item("View outside", 3)
	vpop.add_item("View inside", 4)
	vpop.add_check_item("Roof shown  (U)", 5)
	vpop.add_separator()
	vpop.add_check_item("Walls and structure", 6)
	vpop.add_check_item("Room outlines", 7)
	vpop.add_item("Ceiling cut…", 8)
	vpop.add_separator()
	_bookmark_menu = PopupMenu.new()
	_bookmark_menu.name = "BookmarksMenu"
	_bookmark_menu.id_pressed.connect(func(id: int):
		if id >= 4:
			_save_viewpoint(id - 4)
		else:
			_recall_viewpoint(id))
	vpop.add_child(_bookmark_menu)
	vpop.add_submenu_item("Viewpoints", "BookmarksMenu")
	vpop.add_item("Layouts…", 9)
	vpop.add_item("Help  (?)", 10)
	vpop.id_pressed.connect(_on_view_menu)
	vpop.about_to_popup.connect(_sync_view_menu)
	tr.add_child(_view_menu)
	_toolbar.add_child(tool_rows)
	center.add_child(_toolbar)

	# ---- wall tool options bar (below top toolbar)
	_wall_bar = PanelContainer.new()
	_wall_bar.visible = false
	_wall_bar.add_theme_stylebox_override("panel", UITheme.glass_box(UITheme.R_CARD, Vector4(10, 6, 10, 6)))
	var wr := UITheme.row(8)
	wr.add_child(UITheme.label("Height", "Caption"))
	_wall_h_opt = OptionButton.new()
	for h in BuildKit.WALL_HEIGHTS:
		_wall_h_opt.add_item(str(h[2]))
		_wall_h_opt.set_item_metadata(_wall_h_opt.item_count - 1, str(h[0]))
	_wall_h_opt.select(2)
	_wall_h_opt.focus_mode = Control.FOCUS_NONE
	_wall_h_opt.item_selected.connect(func(idx: int):
		if wall_tool:
			wall_tool.height_key = str(_wall_h_opt.get_item_metadata(idx))
			_refresh_wall_views())
	wr.add_child(_wall_h_opt)
	wr.add_child(UITheme.label("Finish", "Caption"))
	_wall_fin_opt = OptionButton.new()
	for f in BuildKit.FINISHES:
		_wall_fin_opt.add_item(f.capitalize())
		_wall_fin_opt.set_item_metadata(_wall_fin_opt.item_count - 1, f)
	_wall_fin_opt.focus_mode = Control.FOCUS_NONE
	_wall_fin_opt.item_selected.connect(func(idx: int):
		if wall_tool:
			wall_tool.finish = str(_wall_fin_opt.get_item_metadata(idx))
			_refresh_wall_views())
	wr.add_child(_wall_fin_opt)
	var whint := UITheme.label("Click points · Double-click / Enter finishes · Shift free · Ctrl 45°", "Caption")
	whint.add_theme_color_override("font_color", UITheme.TEXT2)
	wr.add_child(whint)
	var wfin := UITheme.button("Finish", "Primary", "Place wall segments  (Enter)", "check")
	wfin.custom_minimum_size.y = 26
	wfin.pressed.connect(func(): _finish_wall_tool())
	wr.add_child(wfin)
	var wcan := UITheme.button("Cancel", "Small", "Cancel wall  (Esc)")
	wcan.pressed.connect(func(): set_wall_tool(false))
	wr.add_child(wcan)
	_wall_bar.add_child(wr)
	tool_rows.add_child(_wall_bar)

	# ---- hover tooltip
	_tip_box = PanelContainer.new()
	_tip_box.visible = false
	_tip_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tip_box.add_theme_stylebox_override("panel", UITheme.shadowed(UITheme.box(Color("0f1115f2"), UITheme.BORDER2, UITheme.R_INPUT, Vector4(9, 6, 9, 6)), 10, 0.4, Vector2(0, 3)))
	_tip_lbl = Label.new()
	_tip_lbl.add_theme_font_size_override("font_size", UITheme.FS_LABEL)
	_tip_box.add_child(_tip_lbl)
	center.add_child(_tip_box)

	# ---- model loading card (bottom right)
	_load_card = PanelContainer.new()
	_load_card.add_theme_stylebox_override("panel", UITheme.glass_box(UITheme.R_CARD, Vector4(12, 10, 12, 10)))
	_load_card.visible = false
	_load_card.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_load_card.offset_right = -14
	_load_card.offset_bottom = -14
	_load_card.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_load_card.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_load_card.custom_minimum_size.x = 210
	_load_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var lc := UITheme.col(6)
	var lt := UITheme.row(6)
	_load_title = UITheme.label("Loading models", "LabelStrong")
	lt.add_child(_load_title)
	lt.add_child(UITheme.spacer())
	_load_lbl = UITheme.label("0 / 0", "Num")
	_load_lbl.add_theme_color_override("font_color", UITheme.TEXT2)
	lt.add_child(_load_lbl)
	lc.add_child(lt)
	_load_bar = ProgressBar.new()
	_load_bar.show_percentage = false
	_load_bar.custom_minimum_size.y = 4
	lc.add_child(_load_bar)
	_load_card.add_child(lc)
	center.add_child(_load_card)

	# ---- empty building card (centre)
	var ec := CenterContainer.new()
	ec.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ec.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ec.visible = false
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", UITheme.glass_box(14, Vector4(24, 22, 24, 20)))
	card.custom_minimum_size.x = 380
	var cv := UITheme.col(10)
	var top := UITheme.row(10)
	var ib := PanelContainer.new()
	ib.add_theme_stylebox_override("panel", UITheme.box(UITheme.ACCENT_SOFT, Color.TRANSPARENT, 10, Vector4(8, 8, 8, 8)))
	ib.add_child(UITheme.icon_rect("cube", 22, UITheme.ACCENT_HOVER))
	ib.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	top.add_child(ib)
	var tt := UITheme.col(2)
	tt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tt.add_child(UITheme.label("Your building is ready", "Title"))
	var sub := UITheme.label("Next, fill it: drag props in from the Asset Browser, let Furnish fill the rooms, or add a floor.", "Caption")
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub.custom_minimum_size.x = 260
	tt.add_child(sub)
	top.add_child(tt)
	var cx := UITheme.tool_button("x", "Dismiss", false, 16)
	cx.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	cx.pressed.connect(func():
		_empty_dismissed = true
		_update_empty_card())
	top.add_child(cx)
	cv.add_child(top)
	var br := UITheme.row(8)
	br.alignment = BoxContainer.ALIGNMENT_END
	var bfloor_btn := UITheme.button("Add floor", "", "Add an upper floor with stairs", "plus")
	bfloor_btn.pressed.connect(func():
		_empty_dismissed = true
		_update_empty_card()
		add_floor())
	bfloor_btn.visible = doc.kind == "building" and doc.upper_floor_z() <= 0.0
	var bfurn_btn := UITheme.button("Furnish", "", "Auto-fill the rooms with props", "sparkle")
	bfurn_btn.pressed.connect(func():
		_empty_dismissed = true
		_update_empty_card()
		_open_building_bar("generate"))
	var bdismiss := UITheme.button("Browse assets", "Primary", "Open the Asset Browser and drag props in", "library")
	bdismiss.pressed.connect(func():
		_empty_dismissed = true
		_update_empty_card()
		set_tab("library"))
	br.add_child(bfloor_btn)
	br.add_child(bfurn_btn)
	br.add_child(bdismiss)
	cv.add_child(br)
	card.add_child(cv)
	ec.add_child(card)
	_empty_card = ec
	center.add_child(ec)

	# ---- floors switcher (left edge) and the getting-started chip (lower left)
	center.add_child(_build_levels())
	center.add_child(_build_guide())

	# ---- Shape mode canvas (over the viewport and its chrome, under the toasts)
	shape_ed = ShapeEditor.new()
	shape_ed.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shape_ed.visible = false
	shape_ed.applied.connect(_on_shape_applied)
	shape_ed.browse_game_pieces.connect(browse_game_building_pieces)
	shape_ed.history_changed.connect(_upd_undo)
	center.add_child(shape_ed)

	# ---- toasts (bottom centre)
	_toasts = UITheme.col(8)
	_toasts.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_toasts.offset_top = 10
	_toasts.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_toasts.grow_vertical = Control.GROW_DIRECTION_END
	_toasts.alignment = BoxContainer.ALIGNMENT_BEGIN
	_toasts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.add_child(_toasts)
	return center


func _chevron_button(tip: String) -> Button:
	var b := UITheme.tool_button("chevron-down", tip, false, 14)
	b.custom_minimum_size = Vector2(16, UITheme.ROW_H)
	b.add_theme_stylebox_override("normal", UITheme.box(Color(0, 0, 0, 0), Color.TRANSPARENT, 6, Vector4(1, 5, 1, 5)))
	b.add_theme_stylebox_override("hover", UITheme.box(Color(1, 1, 1, 0.06), Color.TRANSPARENT, 6, Vector4(1, 5, 1, 5)))
	b.add_theme_stylebox_override("pressed", UITheme.box(UITheme.BG3, Color.TRANSPARENT, 6, Vector4(1, 5, 1, 5)))
	return b


func _tb_sep() -> Control:
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 4)
	m.add_theme_constant_override("margin_right", 4)
	m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	m.add_child(UITheme.vsep(16))
	return m


func _build_view_popup() -> void:
	_view_pop = PopupPanel.new()
	var v := UITheme.col(10)
	v.custom_minimum_size.x = 226
	v.add_child(UITheme.h2("Show"))
	_chk_walls = CheckButton.new()
	_chk_walls.text = "Walls and structure"
	_chk_walls.button_pressed = true
	_chk_walls.focus_mode = Control.FOCUS_NONE
	_chk_walls.toggled.connect(func(on): ed.set_show_walls(on))
	v.add_child(_chk_walls)
	_chk_rooms = CheckButton.new()
	_chk_rooms.text = "Room outlines"
	_chk_rooms.button_pressed = true
	_chk_rooms.focus_mode = Control.FOCUS_NONE
	_chk_rooms.toggled.connect(func(on):
		view3d.show_rooms = on
		if view3d.has_method("_redraw_rooms"):
			view3d._redraw_rooms()
		plan.show_rooms = on
		plan.queue_redraw())
	v.add_child(_chk_rooms)
	_show_hidden = UITheme.button("Show all hidden", "Small", "Restore editor visibility for hidden props (Alt+H)")
	_show_hidden.pressed.connect(func():
		ed.show_all_view_hidden()
		_refresh_show_hidden())
	v.add_child(_show_hidden)
	_view_pop.about_to_popup.connect(_refresh_show_hidden)
	v.add_child(UITheme.hsep())
	var cr := UITheme.row(6)
	cr.add_child(UITheme.h2("Ceiling cut"))
	cr.add_child(UITheme.spacer())
	_cut_val = UITheme.label("3.2 m", "Num")
	cr.add_child(_cut_val)
	v.add_child(cr)
	_cut_slider = HSlider.new()
	_cut_slider.min_value = 0.5
	_cut_slider.max_value = 8.0
	_cut_slider.step = 0.1
	_cut_slider.value = 3.2
	_cut_slider.focus_mode = Control.FOCUS_NONE
	_cut_slider.tooltip_text = "Cut above the active floor. Double-click to reset. Far right turns it off."
	_cut_slider.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and ev.pressed and ev.double_click and ev.button_index == MOUSE_BUTTON_LEFT:
			_cut_slider.set_deferred("value", 3.2))
	_cut_slider.value_changed.connect(_on_cut_changed)
	v.add_child(_cut_slider)
	var cap := UITheme.label("Hides everything above this height so you can see in.", "Caption")
	cap.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	cap.add_theme_color_override("font_color", UITheme.TEXT3)
	v.add_child(cap)
	_view_pop.add_child(UITheme.margin(v, 14, 12, 14, 12))
	add_child(_view_pop)


func _build_right() -> Control:
	var right_panel := PanelContainer.new()
	var cs := UITheme.shadowed(UITheme.box(Color(UITheme.BG1, 0.985), Color(1, 1, 1, 0.07), 14, Vector4(0, 0, 0, 0)), 28, 0.5, Vector2(0, 10))
	right_panel.add_theme_stylebox_override("panel", cs)
	right_panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	right_panel.offset_left = -CARD_W - 12.0
	right_panel.offset_right = -12.0
	right_panel.offset_top = 12.0
	right_panel.offset_bottom = 200.0
	right_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	right_panel.custom_minimum_size.x = CARD_W
	right_panel.visible = false
	right_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_right_panel = right_panel
	var right_v := UITheme.col(0)
	right_panel.add_child(right_v)

	# Header: what you're looking at (title + where it is), then history and close.
	var inspector_header := UITheme.row(4)
	var titles := UITheme.col(1)
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_card_sub = UITheme.label("", "Caption")
	_card_sub.add_theme_color_override("font_color", UITheme.TEXT3)
	_card_sub.visible = false
	titles.add_child(_card_sub)
	_inspector_title = Label.new()
	_inspector_title.text = "Inspector"
	_inspector_title.add_theme_font_override("font", UITheme.font(600))
	_inspector_title.add_theme_font_size_override("font_size", 15)
	_inspector_title.clip_text = true
	_inspector_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	titles.add_child(_inspector_title)
	inspector_header.add_child(titles)
	# Undo history lives in the selection inspector's empty state: this button opens it.
	var history_btn := UITheme.tool_button("inspector", "Undo history · click a step to jump to it")
	_history_btn = history_btn
	history_btn.pressed.connect(open_history)
	inspector_header.add_child(history_btn)
	var room_actions := MenuButton.new()
	room_actions.text = "Actions"
	room_actions.get_popup().add_item("Generate furnishings", 0)
	if doc.kind == "sky":
		room_actions.get_popup().add_item("Location", 1)
	room_actions.get_popup().id_pressed.connect(func(id): set_tab("generate" if id == 0 else "location"))
	room_actions.visible = false   # these live in the bottom bar now
	inspector_header.add_child(room_actions)
	_card_close = UITheme.tool_button("x", "Close  (Esc deselects)", false, 16)
	_card_close.pressed.connect(close_inspector)
	inspector_header.add_child(_card_close)
	right_v.add_child(UITheme.margin(inspector_header, 18, 14, 10, 6))

	var pane_stack := Control.new()
	pane_stack.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pane_stack.clip_contents = true
	_pane_stack = pane_stack
	right_v.add_child(pane_stack)
	inspector = Inspector.new()
	library = LibraryPanel.new()
	gen = GenPanel.new()
	building = BuildingPanel.new()
	_exterior_host = Control.new()
	_inspector_panes = {"prop": inspector, "generate": gen, "building": building,
			"shape": shape_ed.side_panel(), "exterior": _exterior_host}
	for k in _inspector_panes:
		var p: Control = _inspector_panes[k]
		p.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		p.visible = false
		pane_stack.add_child(p)
	return right_panel


## Building-level sections, always one click away at the bottom of the viewport
## (replaces the list of chevron rows that filled the Inspector when nothing was selected).
func _build_building_bar() -> Control:
	var wrap := CenterContainer.new()
	wrap.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	wrap.offset_bottom = -14
	wrap.grow_horizontal = Control.GROW_DIRECTION_BOTH
	wrap.grow_vertical = Control.GROW_DIRECTION_BEGIN
	wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bbar = PanelContainer.new()
	_bbar.add_theme_stylebox_override("panel", UITheme.glass_box(12, Vector4(5, 5, 5, 5)))
	var r := UITheme.row(2)
	var items := []
	if doc.kind == "building":
		items = [["shape", "shape", "Shape", "Footprint, doors and floors (opens the Shape canvas)"],
				["roof", "roof", "Roof", "Roof shape, deck, rails and hatch"],
				["signs", "sign", "Signs", "Letters and neon on the building"],
				["place", "map-pin", "Location", "Where the building stands in the game, and its front door"],
				["generate", "sparkle", "Furnish", "Auto-fill the rooms with props"]]
	else:
		if doc.kind == "sky":
			items.append(["place", "map-pin", "Location", "Where the room sits in the game"])
		if doc.kind != "area":
			items.append(["generate", "sparkle", "Furnish", "Auto-fill the rooms with props"])
	if items.is_empty():
		_bbar.free()
		_bbar = null
		wrap.visible = false
		return wrap
	for it in items:
		var key: String = it[0]
		var b := UITheme.button(it[2], "Ghost", it[3])
		b.icon = Icons.tex(it[1], 16, Color.WHITE)
		b.toggle_mode = true
		b.custom_minimum_size.y = 32
		b.add_theme_font_size_override("font_size", 12)
		var pad := Vector4(10, 4, 12, 4)
		b.add_theme_stylebox_override("normal", UITheme.box(Color(0, 0, 0, 0), Color.TRANSPARENT, 8, pad))
		b.add_theme_stylebox_override("hover", UITheme.box(Color(1, 1, 1, 0.06), Color.TRANSPARENT, 8, pad))
		b.add_theme_stylebox_override("pressed", UITheme.box(UITheme.ACCENT_SOFT, Color.TRANSPARENT, 8, pad))
		b.add_theme_stylebox_override("hover_pressed", UITheme.box(UITheme.ACCENT_SOFT, Color.TRANSPARENT, 8, pad))
		b.add_theme_color_override("font_color", UITheme.TEXT2)
		b.add_theme_color_override("font_hover_color", UITheme.TEXT)
		b.add_theme_color_override("font_pressed_color", UITheme.ACCENT_HOVER)
		b.add_theme_color_override("font_hover_pressed_color", UITheme.ACCENT_HOVER)
		b.add_theme_color_override("icon_normal_color", UITheme.TEXT2)
		b.add_theme_color_override("icon_hover_color", UITheme.TEXT)
		b.add_theme_color_override("icon_pressed_color", UITheme.ACCENT_HOVER)
		b.add_theme_color_override("icon_hover_pressed_color", UITheme.ACCENT_HOVER)
		b.pressed.connect(func(): _open_building_bar(key))
		_bbar_btns[key] = b
		r.add_child(b)
	_bbar.add_child(r)
	wrap.add_child(_bbar)
	return wrap


func _open_building_bar(key: String) -> void:
	if key == "shape":
		open_shape()
		return
	if _bbar_active() == key:
		close_inspector()
		return
	_history_open = false
	if key == "generate":
		set_tab("generate")
	elif key == "place" and doc.kind != "building":
		_show_pane("building")
		building.render()
	else:
		_show_building_section(key)
	_set_right_open(true)


## Which bottom-bar section the card is showing ("" when it shows a selection or nothing).
func _bbar_active() -> String:
	if _right_panel == null or not _right_panel.visible:
		return ""
	match _inspector_pane:
		"generate":
			return "generate"
		"building":
			return "place"
		"exterior":
			if ext_panel and not ext_panel._inspecting_wall and ext_panel.active_tool in ["roof", "signs"]:
				return ext_panel.active_tool
	return ""


## One popover / modal at a time: opening any of them closes the others.
func _close_overlays() -> void:
	if _build_pop:
		_build_pop.hide()
	if _help_modal:
		_help_modal.visible = false
	close_palette()
	if _versions_menu:
		_versions_menu.hide()
	if _levels_menu:
		_levels_menu.hide()


func open_history() -> void:
	if mode_name == "shape":
		return
	_close_overlays()
	_clear_wall_selection()
	_history_open = true
	set_tab("inspect")
	_set_right_open(true)


## Close the card: drop the selection / section and go back to the plain viewport.
func close_inspector() -> void:
	_history_open = false
	if ext_panel and (ext_panel.sign_placing or not ext_panel.roof_action.is_empty()):
		_cancel_target_placement()
	_clear_wall_selection()
	if not ed.sel.is_empty():
		ed.select([])
	_show_selection_inspector()


## Does the current pane have something worth a card?
func _card_wanted() -> bool:
	if mode_name == "shape" or ed == null:
		return false
	match _inspector_pane:
		"prop":
			return not ed.sel.is_empty() or _history_open
		"exterior":
			return ext_panel != null and (ext_panel._inspecting_wall or ext_panel.active_tool != "")
		"generate", "building":
			return true
	return false


## Card visibility, size (fits its content up to the viewport) and header text; bottom bar state.
func _sync_card() -> void:
	if _right_panel == null or _center == null:
		return
	var show := _card_wanted() and (_bright_toggle == null or _bright_toggle.button_pressed)
	if _right_panel.visible != show:
		_right_panel.visible = show
	if view3d:
		view3d.axw_inset = (CARD_W + 12.0) if show else 0.0
	var bar_host: Node = _bbar.get_parent() if _bbar else null
	if bar_host:
		var bar_on := mode_name != "shape"
		if bar_host.visible != bar_on:
			bar_host.visible = bar_on
		var act := _bbar_active()
		for k in _bbar_btns:
			if _bbar_btns[k].button_pressed != (k == act):
				_bbar_btns[k].set_pressed_no_signal(k == act)
	if not show:
		return
	# header: walls take their name from the wall panel (its own title row is hidden)
	if _inspector_pane == "exterior" and ext_panel and ext_panel._inspecting_wall:
		if _inspector_title.text != ext_panel._wall_title.text:
			_inspector_title.text = ext_panel._wall_title.text
		var crumb: String = ext_panel._crumb.text
		if _card_sub.text != crumb:
			_card_sub.text = crumb
		_card_sub.visible = crumb != ""
	elif _inspector_pane == "prop" and ed.sel.is_empty():
		_inspector_title.text = "History"
		_card_sub.visible = false
	else:
		_card_sub.visible = false
	# height: fit the pane's content, never taller than the viewport
	var pane: Control = _inspector_panes.get(_inspector_pane)
	var sc: Control = ext_panel if pane == _exterior_host else pane
	var content_h := 120.0
	if sc is ScrollContainer and sc.get_child_count() > 0:
		content_h = (sc.get_child(0) as Control).get_combined_minimum_size().y
	var head_h: float = (_right_panel.get_child(0).get_child(0) as Control).get_combined_minimum_size().y
	var max_h := maxf(160.0, _center.size.y - 24.0 - (56.0 if _bbar and _bbar.is_visible_in_tree() else 0.0))
	var want := clampf(content_h + 4.0, 60.0, max_h - head_h)
	if not is_equal_approx(_pane_stack.custom_minimum_size.y, want):
		_pane_stack.custom_minimum_size.y = want
	var h: float = head_h + want
	if not is_equal_approx(_right_panel.offset_bottom, _right_panel.offset_top + h):
		_right_panel.offset_bottom = _right_panel.offset_top + h


func _build_asset_drawer() -> Control:
	_dock = PanelContainer.new()
	_dock.add_theme_stylebox_override("panel", _side_box(true))
	var column := UITheme.col(0)
	_dock.add_child(column)
	_asset_toggle = UITheme.button("Browse assets", "Small", "Show or hide the Asset Browser\nCtrl+scroll over the grid resizes the tiles")
	_asset_toggle.icon = Icons.tex("chevron-right", 14, UITheme.TEXT2)
	_asset_toggle.toggle_mode = true
	_asset_toggle.button_pressed = false
	_asset_toggle.focus_mode = Control.FOCUS_NONE
	_asset_toggle.add_theme_color_override("font_pressed_color", UITheme.ACCENT_HOVER)
	_asset_toggle.add_theme_color_override("font_hover_pressed_color", UITheme.ACCENT_HOVER)
	_asset_toggle.toggled.connect(func(open):
		_drawer_open = open
		_apply_drawer_state()
		_apply_drawer_state.call_deferred())
	var header := UITheme.row(8)
	header.add_child(_asset_toggle)
	header.add_child(UITheme.spacer())
	_drawer_header_extra = UITheme.row(6)
	header.add_child(_drawer_header_extra)
	column.add_child(UITheme.margin(header, 10, 2, 12, 2))
	library.visible = false
	# The library must take the drawer's height, or it opens at its minimum
	# size: a one-row sliver above an empty panel.
	column.size_flags_vertical = Control.SIZE_EXPAND_FILL
	library.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(library)
	return _dock


## A thin strip for transient, contextual hints only (e.g. while dragging an asset).
## Nothing permanent lives here any more: floor is in the header, shortcuts are in Help (?).
func _build_status_bar() -> Control:
	var bar := PanelContainer.new()
	var sb := UITheme.box(UITheme.BG1, Color.TRANSPARENT, 0, Vector4(0, 0, 0, 0))
	sb.border_color = UITheme.BORDER
	sb.border_width_top = 1
	bar.add_theme_stylebox_override("panel", sb)
	var h := UITheme.row(8)
	_status_left = UITheme.label("", "Caption")
	_status_left.add_theme_color_override("font_color", UITheme.TEXT3)
	h.add_child(_status_left)
	h.add_child(UITheme.spacer())
	_status_right = UITheme.label("", "Caption")
	h.add_child(_status_right)
	bar.add_child(UITheme.margin(h, 12, 3, 12, 3))
	bar.visible = false
	_status_bar = bar
	return bar


func _set_status_hint(text: String) -> void:
	if _status_right == null:
		return
	_status_right.text = text
	if _status_bar:
		_status_bar.visible = text != ""


func _update_status_bar() -> void:
	if ed == null:
		return
	# The floor lives in the header switcher; keep it in sync (Page Up / Page Down, Outliner).
	if _level_select and _level_select.selected != ed.active_floor and ed.active_floor < _level_select.item_count:
		_level_select.select(ed.active_floor)
	_update_header_context()


## Header breadcrumb: the floor switcher shows only when there is more than one floor to pick.
func _update_header_context() -> void:
	if _level_select == null or doc == null:
		return
	var shaping := mode_name == "shape"
	var multi := _level_select.item_count > 1
	_level_select.visible = false     # the floors switcher lives at the viewport's left edge
	_level_select.disabled = not multi
	_crumb_sep.visible = false
	_sync_levels()
	_title_sub.visible = _title_sub.text != ""


func _set_left_open(on: bool, from_user := false) -> void:
	if from_user:
		_left_open = on
	if _left_panel:
		_left_panel.visible = on
	if _bleft_toggle:
		_bleft_toggle.set_pressed_no_signal(on)


func _set_right_open(on: bool) -> void:
	# The card shows itself when there's content; this is the user's "allow it" switch.
	if _bright_toggle:
		_bright_toggle.set_pressed_no_signal(on)
	_sync_card()


## Panels that don't help the current mode step aside; the user's own choice comes back after.
func _apply_mode_layout() -> void:
	var shaping := mode_name == "shape"
	_set_left_open(_left_open and not shaping)
	if _bleft_toggle:
		_bleft_toggle.disabled = shaping
	if _dock:
		_dock.visible = not shaping
	if _drawer_handle:
		_drawer_handle.visible = _drawer_open and not shaping
	if _bdrawer_toggle:
		_bdrawer_toggle.disabled = shaping
	if _bright_toggle:
		_bright_toggle.disabled = shaping
	if _history_btn:
		_history_btn.visible = not shaping
	_update_header_context()


func _apply_drawer_state() -> void:
	if _drawer_split == null or library == null or _dock == null:
		return
	library.visible = _drawer_open
	_asset_toggle.text = "Asset Browser" if _drawer_open else "Browse assets"
	_asset_toggle.theme_type_variation = &"Small" if _drawer_open else &"Primary"
	_asset_toggle.icon = Icons.tex("chevron-down" if _drawer_open else "chevron-right", 14, UITheme.TEXT2)
	if _bdrawer_toggle:
		_bdrawer_toggle.set_pressed_no_signal(_drawer_open)
	if _drawer_handle:
		_drawer_handle.visible = _drawer_open and mode_name != "shape"
	# First open (no user resize yet): the remembered height, or ~40% of the
	# workspace so the grid is actually visible at 720p.
	if _drawer_open and not _drawer_resized and _drawer_split.size.y > 40.0:
		_drawer_h = clampf(float(_cfg_get("drawer", "height", _drawer_split.size.y * 0.4)), 240.0, 520.0)
	# The drawer's height is explicit: closed collapses to the header's minimum.
	_dock.custom_minimum_size.y = _drawer_h if _drawer_open else 0.0


## Thin grab strip above the drawer: drag to resize the asset browser.
func _build_drawer_handle() -> Control:
	_drawer_handle = Control.new()
	_drawer_handle.custom_minimum_size.y = 7
	_drawer_handle.mouse_default_cursor_shape = Control.CURSOR_DRAG
	_drawer_handle.visible = false
	_drawer_handle.draw.connect(func():
		var w := _drawer_handle.size.x
		var y := _drawer_handle.size.y * 0.5
		_drawer_handle.draw_line(Vector2(w * 0.5 - 18, y), Vector2(w * 0.5 + 18, y), UITheme.BORDER, 2.0, true))
	_drawer_handle.gui_input.connect(func(event: InputEvent):
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			_dragging_drawer = event.pressed
			if not event.pressed and _drawer_resized:
				_cfg_set("drawer", "height", _drawer_h)
		elif event is InputEventMouseMotion and _dragging_drawer:
			_drawer_resized = true
			_drawer_h = clampf(_drawer_h + event.relative.y, 240.0, 520.0)
			_apply_drawer_state())
	return _drawer_handle


func _finish_asset_drawer() -> void:
	for c in library.header_controls():
		_drawer_header_extra.add_child(c)
	_apply_drawer_state()
	call_deferred("_apply_drawer_state")


## Opens the asset browser drawer: a quick-filter name picks that category,
## anything else is typed into the search box and filtered.
func open_asset_browser(q := "") -> void:
	_close_overlays()
	if not _drawer_open:
		_asset_toggle.button_pressed = true
	if q != "":
		if q in LibraryPanel.QUICK_FILTERS:
			library.set_quick_filter(q)
		else:
			library.set_search(q)


func browse_game_building_pieces() -> void:
	if prepare_asset_placement():
		_empty_dismissed = true
		_update_empty_card()
		set_view("3d")
		open_asset_browser("Building Pieces")
		library.set_search("")


func choose_facade_asset(part: Dictionary) -> void:
	var sec := str(part.section)
	if sec == "roof":
		var on := toggle_roof_style(str(part.field), str(part.code))
		toast(("%s added to the roof." if on else "%s removed from the roof.") % part.label, "ok", 2400, true)
		ext_panel.refresh_state()
		return
	if sec == "opening":
		var otg := wall_targets()
		if otg.is_empty():
			toast("Select a wall to use %s." % part.label, "", 2400)
			return
		ext_panel.choose_catalog_part(part)
		_apply_ext_targets("windows", otg, true)
		_outline_selected_walls()
		ext_panel.refresh_state()
		return
	if sec in ["arch3", "arch4", "arch5"]:
		var tg := wall_targets()
		if tg.is_empty():
			toast("Select a wall to use %s." % part.label, "", 2400)
			return
		var ok: Array[Dictionary] = []
		var why := ""
		for t in tg:
			var e := _validate_ext_target(sec, t, part)
			if e == "":
				ok.append(t)
			elif why == "":
				why = e
		if ok.is_empty():
			toast(why, "warn", 3000)
			return
		apply_wall_styles(ok, [[sec, str(part.code)]])
		toast("%s on %s." % [part.label, ext_panel._sel_name(ok)], "ok", 2400, true)
		_outline_selected_walls()
		ext_panel.refresh_state()
		return
	if wall_targets().is_empty():
		toast("Select a wall to use %s." % part.label, "", 2400)
		return
	ext_panel.choose_catalog_part(part)
	if str(part.section) == "windows":
		# One pick = one window or door per selected wall (in its middle piece); the openings
		# already there stay. Repeating along a wall is the Layout option in the Windows card.
		var mids := _middle_pieces(wall_targets())
		var at := {}
		for m in mids:
			at[str(m.segkey)] = 0.0
		var errs := ""
		var ok_mids: Array[Dictionary] = []
		for m in mids:
			var e := _validate_ext_target("windows", m, part)
			if e == "":
				ok_mids.append(m)
			elif errs == "":
				errs = e
		if ok_mids.is_empty():
			if errs != "":
				toast(errs, "warn", 3000)
			return
		_place_single_windows(ok_mids, at)
	else:
		# A finish or trim applies to every selected wall (undoable).
		_apply_ext_targets(str(part.section), wall_targets(), true)
	_outline_selected_walls()
	ext_panel.refresh_state()


## The middle piece of each named wall among `targets` (one per wall).
func _middle_pieces(targets: Array[Dictionary]) -> Array[Dictionary]:
	var by_side := {}
	var order := []
	for tseg in targets:
		var nm := wall_name_of(tseg)
		if not by_side.has(nm):
			by_side[nm] = []
			order.append(nm)
		by_side[nm].append(tseg)
	var out: Array[Dictionary] = []
	for nm in order:
		var lst: Array = by_side[nm]
		lst.sort_custom(func(a, b): return Vector2(a.pos.x, a.pos.y).dot(a.tangent) < Vector2(b.pos.x, b.pos.y).dot(b.tangent))
		out.append(lst[lst.size() / 2])
	return out


func prepare_asset_placement() -> bool:
	if mode_name == "shape":
		set_mode("props")
		if mode_name == "shape":
			return false
	if not _wall_targets.is_empty():
		_clear_wall_selection()
		_show_selection_inspector()
	_cancel_target_placement()
	if wall_tool.active:
		set_wall_tool(false)
	_stripe_active = false
	_stripe_start = null
	view3d.clear_ext_outlines()
	return true


func _inspect_building(section := "building") -> void:
	if mode_name == "shape":
		return
	_clear_wall_selection()
	_selecting_wall = true
	ed.select([])
	_selecting_wall = false
	_show_pane("exterior")
	_inspector_title.text = "Inspector" if section == "building" else _level_select.get_item_text(ed.active_floor)
	ext_panel.inspect_building()


func _show_building_section(section: String) -> void:
	if section == "place":
		_clear_wall_selection()
		if doc.kind == "building":
			set_view("3d")
			focus_outside()
			set_roof(true)
		_show_pane("building")
		building.render()
	else:
		_inspect_building()
		ext_panel.open_building_section(section)
		_inspector_title.text = {"roof": "Roof", "signs": "Signs"}.get(section, "Building")


func _show_selection_inspector() -> void:
	if not _wall_targets.is_empty():
		return
	if not ed.sel.is_empty():
		_show_pane("prop")
	elif doc.kind == "building":
		_show_pane("exterior")
		_inspector_title.text = "Inspector"
		ext_panel.inspect_building()
	elif doc.kind == "sky":
		_show_pane("building")
	elif doc.kind == "area":
		_set_right_open(false)
	else:
		_show_pane("generate")


func _cancel_target_placement() -> bool:
	if not ext_panel or (not ext_panel.sign_placing and ext_panel.roof_action.is_empty()):
		return false
	ext_panel.cancel_placement()
	view3d.clear_ext_outlines()
	return true


func _side_box(is_left: bool) -> StyleBoxFlat:
	var b := UITheme.box(UITheme.BG1, Color.TRANSPARENT, 0, Vector4(0, 0, 0, 0))
	b.border_color = UITheme.BORDER
	if is_left:
		b.border_width_right = 1
	else:
		b.border_width_left = 1
	return b


# ================================================================ help
func _build_help_modal() -> void:
	_help_modal = ColorRect.new()
	_help_modal.color = Color(0.02, 0.02, 0.03, 0.72)
	_help_modal.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_help_modal.visible = false
	_help_modal.gui_input.connect(func(ev):
		if ev is InputEventMouseButton and ev.pressed:
			_toggle_help(false))
	var cc := CenterContainer.new()
	cc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	cc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var card := PanelContainer.new()
	card.theme_type_variation = "Modal"
	card.custom_minimum_size.x = 1060
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	var cv := UITheme.col(16)

	var top := UITheme.row(10)
	top.add_child(UITheme.icon_rect("help", 20, UITheme.ACCENT_HOVER))
	var h := UITheme.label("Help", "Title")
	h.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(h)
	top.add_child(UITheme.keys("Esc"))
	var cls := UITheme.tool_button("x", "Close  (Esc)", false, 16)
	cls.pressed.connect(func(): _toggle_help(false))
	top.add_child(cls)
	cv.add_child(top)

	# Workspace guide
	var steps_box := UITheme.col(10)
	_help_steps = steps_box
	steps_box.add_child(UITheme.h2("Getting started"))
	var steps := GridContainer.new()
	steps.columns = 5
	steps.add_theme_constant_override("h_separation", 10)
	steps.add_theme_constant_override("v_separation", 10)
	var gs := [
		["shape", "1  Shape", "Draw the footprint and doors. Shape is in the bottom bar."],
		["layers", "2  Floors", "+ Add floor at the left edge adds an upper floor with stairs. PgUp / PgDn switches."],
		["library", "3  Furnish", "Drag props from the Asset Browser, or use Furnish. Raise them with ▲ ▼ in the card."],
		["map-pin", "4  Location", "Location in the bottom bar sets where it stands in the game."],
		["rocket", "5  Build & Install", "Top right. Ctrl+K finds any action by name."],
	]
	for k in gs.size():
		var sc := PanelContainer.new()
		sc.theme_type_variation = "Card"
		sc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sc.size_flags_stretch_ratio = 1.0
		var sv := UITheme.col(8)
		var sr := UITheme.row(8)
		sr.add_child(UITheme.label(gs[k][1], "LabelStrong"))
		sr.add_child(UITheme.spacer())
		sr.add_child(UITheme.icon_rect(gs[k][0], 18, UITheme.TEXT3))
		sv.add_child(sr)
		var nt := UITheme.note(gs[k][2])
		nt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		sv.add_child(nt)
		sc.add_child(sv)
		steps.add_child(sc)
	steps_box.add_child(steps)
	cv.add_child(steps_box)

	cv.add_child(UITheme.hsep())
	cv.add_child(_help_key_columns(KEYS, false))
	cv.add_child(_help_key_columns(KEYS_SHAPE, true))
	card.add_child(UITheme.margin(cv, 24, 20, 24, 22))
	cc.add_child(card)
	_help_modal.add_child(cc)
	add_child(_help_modal)


var _help_steps: Control
var _help_props_keys: Control
var _help_shape_keys: Control


func _help_key_columns(sections: Array, shape: bool) -> Control:
	var cols := GridContainer.new()
	cols.columns = 3
	cols.add_theme_constant_override("h_separation", 28)
	cols.add_theme_constant_override("v_separation", 14)
	if shape:
		_help_shape_keys = cols
	else:
		_help_props_keys = cols
	for sec in sections:
		var sv := UITheme.col(7)
		sv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sv.add_child(UITheme.h2(sec[0]))
		for pair in sec[1]:
			var r := UITheme.row(10)
			var d := UITheme.label(pair[1], "Caption")
			d.add_theme_color_override("font_color", UITheme.TEXT2)
			d.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			d.clip_text = false
			d.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
			d.tooltip_text = pair[1]
			d.mouse_filter = Control.MOUSE_FILTER_PASS
			r.add_child(d)
			var kc := UITheme.keys(pair[0])
			kc.alignment = BoxContainer.ALIGNMENT_END
			r.add_child(kc)
			sv.add_child(r)
		cols.add_child(sv)
	return cols


func _toggle_help(on: bool) -> void:
	if on:
		_close_overlays()
	# Show the keys for what you're doing now: the Shape canvas or the 3D / Plan workspace.
	var shaping := mode_name == "shape"
	if _help_props_keys:
		_help_props_keys.visible = not shaping
	if _help_shape_keys:
		_help_shape_keys.visible = shaping
	if _help_steps:
		_help_steps.visible = not shaping
	_help_modal.visible = on


# ================================================================ public API for panels
func set_tab(tab_name: String) -> void:
	match tab_name.to_lower():
		"library":
			_asset_toggle.button_pressed = true
		"generate":
			if mode_name != "shape":
				_clear_wall_selection()
				_show_pane("generate")
				gen.refresh()
		"inspect", "inspector", "prop":
			_show_pane("prop")
		"building", "entrance", "location":
			set_mode("place")
		"shape":
			open_shape()
		"build":
			open_build_popover()


func set_view(mode_str: String) -> void:
	if ed.mode != mode_str:
		view3d.reset_interaction()      # a drag or fly-look cut off by the view flip
		view3d.cancel_place_ghost()
		plan.cancel_place_ghost()
		plan.cancel_plan_tool()
	ed.mode = mode_str
	var is_3d := mode_str == "3d"
	view3d.visible = is_3d
	plan.visible = not is_3d
	_b3d.set_pressed_no_signal(is_3d)
	_bplan.set_pressed_no_signal(not is_3d)
	# 3D-only tools hide in Plan
	for c in [_bmove, _brot, _sep_gizmo, _btop, _boutside]:
		c.visible = is_3d and (mode_name in ["", "props"] or c in [_btop, _boutside])
	_boutside.visible = is_3d and doc.kind == "building"
	if _bview_outside:
		_bview_outside.visible = is_3d and (doc.kind == "building")
	if _bview_inside:
		_bview_inside.visible = is_3d and doc.kind == "building" and mode_name == "props"
	_show_tip("", Vector2.ZERO)
	ed.select(ed.sel.duplicate())
	if not is_3d:
		plan.show_plan()
	else:
		view3d.refresh_all()


## Toast with an optional Undo button (the editor's signal).
func toast(text: String, kind := "", ms := 3200, with_undo := false) -> void:
	var acts := []
	if with_undo:
		acts.append(["Undo", func(): ed.undo()])
	toast_actions(text, kind, ms, acts)


## Toast at the top centre, under the header: colour bar, icon, text, action buttons [[label, Callable], ...], close.
## kind: "" (info), "ok", "warn", "err". ms = 0 keeps it until closed.
func toast_actions(text: String, kind := "", ms := 3200, actions: Array = []) -> Control:
	text = _tidy_text(text)
	while _toasts.get_child_count() >= 3:
		var old := _toasts.get_child(0)
		_toasts.remove_child(old)
		old.queue_free()
	var col: Color = {"ok": UITheme.OK, "warn": UITheme.WARN, "err": UITheme.ERR}.get(kind, UITheme.INFO)
	var icon_name: String = {"ok": "check-circle", "warn": "warn", "err": "err"}.get(kind, "info")
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	card.add_theme_stylebox_override("panel", UITheme.shadowed(UITheme.box(Color("1a1d24f7"), UITheme.BORDER2, UITheme.R_CARD, Vector4(0, 0, 8, 0)), 22, 0.5, Vector2(0, 8)))
	var row := UITheme.row(10)
	var bar := Panel.new()
	bar.custom_minimum_size.x = 3
	var bsb := UITheme.box(col, Color.TRANSPARENT, 0, Vector4(0, 0, 0, 0))
	bar.add_theme_stylebox_override("panel", bsb)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(bar)
	var ic := UITheme.icon_rect(icon_name, 18, col)
	ic.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	var icm := MarginContainer.new()
	icm.add_theme_constant_override("margin_top", 11)
	icm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icm.add_child(ic)
	row.add_child(icm)
	var rtl := RichTextLabel.new()
	rtl.bbcode_enabled = true
	rtl.fit_content = true
	rtl.scroll_active = false
	rtl.selection_enabled = false
	rtl.add_theme_font_size_override("normal_font_size", 13)
	rtl.add_theme_font_size_override("bold_font_size", 13)
	rtl.add_theme_font_size_override("mono_font_size", 12)
	rtl.text = text
	rtl.custom_minimum_size.x = _text_width(text)
	rtl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var tm := MarginContainer.new()
	tm.add_theme_constant_override("margin_top", 10)
	tm.add_theme_constant_override("margin_bottom", 10)
	tm.add_child(rtl)
	row.add_child(tm)
	var arow := UITheme.row(6)
	arow.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	for k in actions.size():
		var a: Array = actions[k]
		var ab := UITheme.button(str(a[0]), "Small" if k > 0 or actions.size() == 1 else "Small")
		if k == 0 and kind in ["ok", "warn"] and str(a[0]) != "Undo":
			ab.add_theme_color_override("font_color", col.lightened(0.15))
		var cb: Callable = a[1]
		ab.pressed.connect(func():
			cb.call()
			_close_toast(card))
		arow.add_child(ab)
	var close := UITheme.tool_button("x", "Close", false, 14)
	close.custom_minimum_size = Vector2(24, 24)
	close.pressed.connect(func(): _close_toast(card))
	arow.add_child(close)
	row.add_child(arow)
	card.add_child(row)
	card.modulate.a = 0.0
	_toasts.add_child(card)
	var tw := card.create_tween()
	tw.tween_property(card, "modulate:a", 1.0, 0.14)
	if ms > 0:
		get_tree().create_timer(float(ms) / 1000.0).timeout.connect(_close_toast_id.bind(card.get_instance_id()))
	return card


func _close_toast_id(id: int) -> void:
	var o := instance_from_id(id)
	if o is Control:
		_close_toast(o)


func _close_toast(card: Control) -> void:
	if not is_instance_valid(card) or card.is_queued_for_deletion():
		return
	var tw := card.create_tween()
	tw.tween_property(card, "modulate:a", 0.0, 0.2)
	tw.tween_callback(card.queue_free)


static func _tidy_text(t: String) -> String:
	# "slot 42.0" -> "slot 42": slot numbers are ints even when JSON made them floats
	var re := RegEx.create_from_string("(?i)(slot\\s+#?)(\\d+)\\.0\\b")
	return re.sub(t, "$1$2", true)


func _text_width(bb: String) -> float:
	var plain := RegEx.create_from_string("\\[[^\\]]*\\]").sub(bb, "", true)
	var f := UITheme.font(500)
	var w := 0.0
	for line in plain.split("\n"):
		w = maxf(w, f.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x)
	return clampf(w + 6.0, 160.0, 440.0)


func ask_text(prompt: String, default_val: String, cb: Callable) -> void:
	_ask_lbl.text = prompt
	_ask_edit.text = default_val
	_ask_cb = cb
	_ask_dlg.popup_centered()
	_ask_edit.grab_focus()
	_ask_edit.select_all()


# ================================================================ Build & Install status
func _queue_publish_status() -> void:
	if is_instance_valid(_publish_timer) and _publish_timer.is_inside_tree():
		_publish_timer.start(0.35)


func _refresh_open_publish_status() -> void:
	if ed != null and _build_pop and _build_pop.visible:
		_refresh_publish()


## Shape changes the viewport interaction. Other commands reveal Inspector sections.
func set_mode(key: String) -> void:
	if key == "build":
		open_build_popover()
		return
	var shaping := key == "shape" and doc.kind == "building"
	if mode_name == "shape" and not shaping and shape_ed.is_dirty():
		if shape_ed.can_apply():
			pending_mode = key
			shape_ed.apply_shape()
			return
		shape_ed.discard()
	if shaping:
		if mode_name != "shape":
			_clear_wall_selection()
			_cancel_target_placement()
			set_wall_tool(false)
			view3d.cancel_place_ghost()
			plan.cancel_place_ghost()
			shape_ed.open(doc, ed)
		mode_name = "shape"
		_show_pane("shape")
	else:
		mode_name = "props"
		match key:
			"place", "roof", "signs":
				_show_building_section(key)
			_:
				_show_selection_inspector()
	shape_ed.visible = shaping
	_toolbar.visible = not shaping
	if _camera_tools:
		_camera_tools.visible = not shaping
	_b3d.get_parent().get_parent().visible = not shaping
	_apply_mode_layout()
	_sync_levels()
	_sync_guide(true)
	_show_tip("", Vector2.ZERO)
	_update_empty_card()
	_refresh_open_publish_status()
	_upd_undo()


func open_build_popover() -> void:
	if _build_pop == null or _bbuild_more == null:
		return
	_close_overlays()
	_build_pop.reset_size()
	var r := _bbuild_more.get_global_rect()
	var win := get_window()
	var w := 360
	var screen_pos := Vector2(win.position) + Vector2(r.end.x - w, r.end.y + 6)
	_build_pop.popup(Rect2i(Vector2i(screen_pos), Vector2i(w, 0)))


## Show or hide the building's roof in the editor (never in game).
func set_roof(on: bool) -> void:
	if ed == null:
		return
	ed.set_show_roof(on)
	if _broof:
		_broof.set_pressed_no_signal(on)
		_broof.text = "Roof shown" if on else "Roof hidden"
		_broof.icon = Icons.tex("eye" if on else "eye-off", 16, UITheme.TEXT2)
		_broof.visible = doc.kind == "building"


func _show_pane(key: String) -> void:
	if _inspector_pane == "generate" and key != "generate":
		if gen and not gen.preview.is_empty():
			gen.clear()
		if library.pick_cb.is_valid():
			library.pick_cb = Callable()
			library.update_state()
	if key != "exterior":
		_cancel_target_placement()
	if key != "prop":
		_history_open = false
	_inspector_pane = key
	for pane in _inspector_panes:
		_inspector_panes[pane].visible = pane == key
	if key == "prop" and not ed.sel.is_empty():
		return  # the prop inspector names the card after the selection
	_inspector_title.text = {
		"prop": "Props",
		"generate": "Generate furnishings",
		"building": "Location",
		"shape": "Shape the building",
	}.get(key, "Inspector")


## Shape mode: paint the building's footprint over the viewport.
func open_shape() -> void:
	_close_overlays()
	set_mode("shape")


func _on_shape_closed() -> void:
	set_mode("props")


func _on_shape_applied(res: Dictionary) -> void:
	var out: Array = res.get("outside", [])
	var t := "Building reshaped: walls, floor and roof rebuilt."
	var floors_before := floor_count()
	var floors_after := int(res.get("storeys", floors_before))
	if floors_after > floors_before:
		t = "Upper floor added, with stairs. You're on it now: the floors switcher is at the left (PgUp / PgDn)."
		pending_floor = 1
	elif floors_after < floors_before:
		t = "Upper floor removed."
		pending_floor = 0
	if res.get("door_moved", false):
		t += " The front door moved: check the spot in Location."
	if pending_mode == "":
		pending_mode = "props"   # show the rebuilt building in 3D
	if not out.is_empty():
		t += " %d prop%s now outside the walls (selected)." % [out.size(), "" if out.size() == 1 else "s"]
	var dropped_ext := int(res.get("dropped_exterior", 0))
	if dropped_ext > 0:
		t += " %d painted wall pieces no longer exist." % dropped_ext
	# the files now use new slot numbers: this editor must never save its old edits over them
	if ed._save_timer:
		ed._save_timer.stop()
	ed.process_mode = Node.PROCESS_MODE_DISABLED
	pending_toast = {"text": t, "kind": "warn" if not out.is_empty() or res.get("door_moved", false) or dropped_ext > 0 else "ok", "select": out}
	reopen.emit(doc.work)


func _show_pending_toast() -> void:
	if pending_toast.is_empty():
		return
	var p := pending_toast
	pending_toast = {}
	var sel: Array = p.get("select", [])
	if not sel.is_empty():
		ed.select(sel)
	var work := doc.work
	toast_actions(p.text, p.kind, 9000, [["Undo shape", func():
		var err := Shape.undo(work)
		if err != "":
			toast(err, "err")
		else:
			pending_toast = {"text": "Shape change undone.", "kind": "ok", "select": []}
			pending_mode = mode_name
			reopen.emit(work)]])


func _process(_dt: float) -> void:
	_sync_card()
	_guide_tick += _dt
	if _guide_tick > 0.8:
		_guide_tick = 0.0
		_sync_guide()
	if wall_tool and _wall_bar and _bwall:
		if _wall_bar.visible != wall_tool.active:
			_wall_bar.visible = wall_tool.active
		if _bwall.button_pressed != wall_tool.active:
			_bwall.set_pressed_no_signal(wall_tool.active)
		if _draw_menu:
			var dpop := _draw_menu.get_popup()
			var di := dpop.get_item_index(1)
			if di >= 0 and dpop.is_item_checked(di) != wall_tool.active:
				dpop.set_item_checked(di, wall_tool.active)
		var wt_state := Vector2i(wall_tool.points.size(), wall_tool._redo_pts.size()) if wall_tool.active else Vector2i(-1, -1)
		if wt_state != _last_wt_undo:
			_last_wt_undo = wt_state
			_upd_undo()


func _on_resized() -> void:
	if ed:
		_refresh_open_publish_status()
	if _drawer_split:
		_apply_drawer_state()


func _is_installed() -> bool:
	# Per room, not "the platform DLL is in any game": a fresh room must not claim it is
	# installed just because another room's install left the shared DLL behind.
	var dirs: Array = doc.editor_settings.get("installed_hosts", [])
	if dirs.is_empty():
		return false
	for h in ModInstall.discover_hosts():
		if dirs.has(str(h.mods_dir)) and FileAccess.file_exists(str(h.mods_dir).path_join(ModInstall.DLL_NAME)):
			return true
	return false


# ================================================================ left panel: rooms & props tree
func _name_of(i: int) -> String:
	if ed.has_method("display_name"):
		return ed.display_name(i)
	return doc.label_of(doc.state(i).model)


## The ⋯ menu: expand/collapse, the room filter (one entry per room) and the built-in parts switch.
func _fill_outliner_menu() -> void:
	var m := _outliner_menu
	m.clear()
	m.add_item("Expand all", 0)
	m.add_item("Collapse all", 1)
	m.add_separator()
	m.add_check_item("Show built-in and deleted parts", 2)
	m.set_item_checked(m.get_item_index(2), _show_structure)
	m.set_item_tooltip(m.get_item_index(2), "The generated pieces the building is made of (roof tiles, trims). They can't be edited.")
	var rows := _room_rows()
	if rows.size() > 1:
		m.add_separator("Show")
		m.add_radio_check_item("Whole %s" % ("building" if doc.kind == "building" else "interior"), 100)
		m.set_item_checked(m.get_item_index(100), ed.room_sel < 0)
		for r in rows:
			m.add_radio_check_item(str(r.text), 101 + int(r.id))
			m.set_item_checked(m.get_item_index(101 + int(r.id)), ed.room_sel == int(r.id))


func _room_rows() -> Array:
	var rows := []
	for i in doc.rooms.size():
		var any_slot := false
		for s in doc.slots:
			if int(s.room) == i:
				any_slot = true
				break
		if i == 0 and not any_slot:
			continue
		var extra := (" · " + doc.room_size(i)) if i >= doc.first else ""
		rows.append({"id": i, "text": "%s%s" % [doc.room_name(i), extra]})
	return rows


## A plain section heading row (WALLS, ROOF, PROPS...): not selectable, folds its rows.
func _section(parent: TreeItem, key: String, title: String, count: int, f: String) -> TreeItem:
	var gi := _tree.create_item(parent)
	gi.set_text(0, title.to_upper())
	if count > 0:
		gi.set_suffix(0, "  %d" % count)
	gi.set_custom_color(0, UITheme.TEXT3)
	gi.set_custom_font(0, UITheme.font(600))
	gi.set_custom_font_size(0, 11)
	gi.set_selectable(0, false)
	gi.set_metadata(0, {"group": key})
	gi.collapsed = _closed_groups.get(key, false) and f == ""
	return gi


func _render_tree() -> void:
	_sync_tree = true
	_tree.clear()
	_row_items.clear()
	_ordered_slots.clear()
	var root := _tree.create_item()
	var f := _filter.text.to_lower().strip_edges()

	_matched = []
	for i in doc.n:
		var s: Dictionary = doc.slots[i]
		if ed.room_sel >= 0 and int(s.room) != ed.room_sel:
			continue
		if f != "":
			var st := doc.state(i)
			var nm := _name_of(i).to_lower()
			if not nm.contains(f) and not str(st.model).to_lower().contains(f) and str(i) != f:
				continue
		_matched.append(i)

	# One floor at a time (the Floors panel picks it); a search looks through every floor.
	var upper_z := doc.upper_floor_z()
	var parts := _matched
	if upper_z > 0.0 and f == "":
		parts = _matched.filter(func(slot: int) -> bool:
			var upper := float(doc.state(slot).position[2]) >= upper_z - 0.01
			return upper == (ed.active_floor == 1))
	_add_floor_parts(root, parts, f)
	_sync_tree = false
	_mark_tree_selection()


## Groups one floor's wall segments into named sides (Front / Left / Right / Rear,
## diagonals after) by clustering their outward normals. The front is the side
## carrying the front door; without one, the side facing plan +Y is the front.
func _wall_sides(segs: Array) -> Array:
	var clusters := {}
	var order := []
	for seg in segs:
		var n: Vector2 = seg.normal
		var key := str(roundi(rad_to_deg(n.angle()) / 15.0))
		if not clusters.has(key):
			clusters[key] = {"normal": n, "segs": []}
			order.append(key)
		clusters[key].segs.append(seg)
	if clusters.is_empty():
		return []
	var front_n := Vector2(0, 1)
	var best := -2.0
	for key in clusters:
		var n: Vector2 = clusters[key].normal
		var has_door := false
		for seg in clusters[key].segs:
			if bool(seg.is_front_door):
				has_door = true
		if has_door:
			front_n = n
			best = 2.0
		elif best < 1.0 and n.dot(Vector2(0, 1)) > best:
			best = n.dot(Vector2(0, 1))
			front_n = n
	var used := {}
	var out := []
	for key in order:
		var n: Vector2 = clusters[key].normal
		var d := rad_to_deg(angle_difference(front_n.angle(), n.angle()))
		var base := "Diagonal wall"
		var rank := 4
		if absf(d) <= 22.5:
			base = "Front wall"
			rank = 0
		elif absf(d) >= 157.5:
			base = "Rear wall"
			rank = 3
		elif absf(absf(d) - 90.0) <= 22.5:
			base = "Left wall" if d > 0.0 else "Right wall"
			rank = 1 if d > 0.0 else 2
		var side_name := base
		var k := 2
		while used.has(side_name):
			side_name = "%s %d" % [base, k]
			k += 1
		used[side_name] = true
		var segkeys := []
		for seg in clusters[key].segs:
			segkeys.append(str(seg.segkey))
		out.append({"key": key, "name": side_name, "rank": rank, "segs": clusters[key].segs, "segkeys": segkeys})
	out.sort_custom(func(a, b):
		if int(a.rank) != int(b.rank):
			return int(a.rank) < int(b.rank)
		return str(a.name) < str(b.name))
	return out


## The outliner/inspector name of the side a wall segment belongs to.
func wall_name_of(seg: Dictionary) -> String:
	var floor_segs: Array[Dictionary] = []
	for s in Exterior.segments(doc):
		if int(s.floor) == int(seg.floor):
			floor_segs.append(s)
	for side in _wall_sides(floor_segs):
		if str(seg.segkey) in side.segkeys:
			return str(side.name)
	return "Wall"


func _add_wall_group(parent: TreeItem, sides: Array, f: String) -> TreeItem:
	if sides.is_empty():
		return parent
	var gi := _section(parent, "walls", "Building", 0, f)
	for side in sides:
		var ti := _tree.create_item(gi)
		ti.set_text(0, str(side.name))
		ti.set_metadata(0, {"wall_side": str(side.key), "segs": side.segkeys})
		for seg in side.segs:
			_row_items[int(seg.slot)] = ti
	return gi


func _add_floor_parts(root: TreeItem, parts: Array, f: String) -> void:
	var grp_props := []
	var grp_spare := []
	var grp_locked := []
	for i in parts:
		var st := doc.state(i)
		if st.hidden:
			grp_spare.append(i)
		elif st.locked:
			grp_locked.append(i)
		else:
			grp_props.append(i)
	_prop_count.text = "%d match%s" % [_matched.size(), "" if _matched.size() == 1 else "es"]
	_prop_count.visible = f != ""

	# The front-door leaf (and any extra door leaves) are building parts, not props.
	var door_slots := {}
	if doc.kind == "building":
		var dslot := int(doc.source.get("doorway", {}).get("door_slot", -1))
		if dslot >= 0:
			door_slots[dslot] = "Front door"
		var dn := 2
		for s in doc.source.get("extra_door_slots", []):
			door_slots[int(s)] = "Door %d" % dn
			dn += 1
		if not door_slots.is_empty():
			grp_props = grp_props.filter(func(i): return not door_slots.has(i))
	var structure := grp_locked
	if doc.kind == "building":
		var seg_by_slot := {}
		for seg in Exterior.segments(doc):
			seg_by_slot[int(seg.slot)] = seg
		var wall_slots := {}
		var floor_segs: Array[Dictionary] = []
		for i in grp_locked:
			if seg_by_slot.has(i):
				wall_slots[i] = true
				floor_segs.append(seg_by_slot[i])
		var bsec := _add_wall_group(root, _wall_sides(floor_segs), f)
		for dslot in door_slots:
			if not (dslot in parts):
				continue
			var di := _tree.create_item(bsec)
			di.set_text(0, str(door_slots[dslot]))
			di.set_metadata(0, {"slot": dslot})
			di.set_tooltip_text(0, ed.tooltip_of(dslot) if ed.has_method("tooltip_of") else "Door leaf")
			_row_items[dslot] = di
			_ordered_slots.append(dslot)
		if f == "" or "roof".contains(f):
			var rcfg: Dictionary = doc.source.get("exterior", {}).get("roof", {})
			var rk := str(rcfg.get("kind", "flat"))
			var ri := _tree.create_item(bsec)
			ri.set_text(0, "Roof")
			var rmat := ""
			for rm in ExteriorPanel.ROOF_MATS:
				if str(rm[0]) == str(rcfg.get("mat", "ter")):
					rmat = str(rm[1])
			ri.set_suffix(0, " · %s%s" % ["Flat" if rk in ["", "flat"] else rk.capitalize(), (", " + rmat) if rmat != "" and rk not in ["", "flat"] else ""])
			ri.set_metadata(0, {"roof": true})
			ri.set_tooltip_text(0, "Roof shape, material and eaves")
		structure = grp_locked.filter(func(i): return not wall_slots.has(i))
	# Edited props keep their little dot; there's no separate "Edited" list to hunt through.
	_add_group(root, "props", "Props", grp_props, f)
	# A new building starts with hundreds of template parts switched off; listing them is noise.
	if not grp_spare.is_empty() and (doc.kind != "building" or _show_structure):
		_add_group(root, "spare", "Deleted", grp_spare, f)
	if _show_structure and not structure.is_empty():
		_add_group(root, "locked", "Built-in parts", structure, f)
	if grp_props.is_empty() and f == "":
		var e := _tree.create_item(root)
		e.set_text(0, "No props here yet. Drag some in from Assets below.")
		e.set_custom_color(0, UITheme.TEXT3)
		e.set_selectable(0, false)
	elif parts.is_empty() and f != "":
		var e := _tree.create_item(root)
		e.set_text(0, "Nothing matches “%s”" % _filter.text)
		e.set_custom_color(0, UITheme.TEXT3)
		e.set_selectable(0, false)


func _add_group(parent: TreeItem, key: String, title: String, items: Array, f: String) -> void:
	if items.is_empty():
		return
	var gi := _section(parent, key, title, items.size(), f)
	for i in items:
		var st := doc.state(i)
		var ti := _tree.create_item(gi)
		ti.set_text(0, _name_of(i))
		ti.set_metadata(0, {"slot": i})
		ti.set_tooltip_text(0, ed.tooltip_of(i) if ed.has_method("tooltip_of") else "Slot %d · %s" % [i, st.model])
		var vh: bool = ed.has_method("is_view_hidden") and ed.is_view_hidden(i)
		if doc.kind != "building" and doc.edits.has(i):
			ti.set_icon(0, _tex_edit_dot)
			ti.set_tooltip_text(0, ti.get_tooltip_text(0) + "\nChanged from the original")
		if st.hidden:
			ti.set_custom_color(0, UITheme.TEXT3)
			ti.add_button(0, _tex_restore, 1, false, "Restore this prop")
		elif ed.is_user_locked(i):
			ti.set_custom_color(0, UITheme.TEXT2)
			ti.add_button(0, _tex_lock, 3, true, "Locked: can't be picked or moved. Click to unlock")
		elif st.locked:
			ti.set_custom_color(0, UITheme.TEXT2)
			ti.add_button(0, _tex_lock, 2, true, "Part of the building: can't be moved or hidden")
		else:
			if vh:
				ti.set_custom_color(0, UITheme.TEXT3)
			ti.add_button(0, _tex_eye_off if vh else _tex_eye, 0, false, "Show in the editor" if vh else "Hide in the editor only  (H)")
		_row_items[i] = ti
		_ordered_slots.append(i)


func _mark_tree_selection() -> void:
	_sync_tree = true
	_tree.deselect_all()
	var first_item: TreeItem = null
	var selected: Array = ed.sel.duplicate()
	for seg in _wall_targets:
		selected.append(int(seg.slot))
	for i in selected:
		var ti: TreeItem = _row_items.get(i)
		if ti:
			var p := ti.get_parent()
			while p != null:
				if p.collapsed:
					p.collapsed = false
				p = p.get_parent()
			ti.select(0)
			if first_item == null:
				first_item = ti
	if first_item:
		_tree.scroll_to_item(first_item)
	_sync_tree = false


func _select_matches() -> void:
	var list := []
	for i in _matched:
		if doc.movable(i) and not doc.state(i).hidden:
			list.append(i)
	if list.is_empty():
		return
	ed.select(list, "set", false)
	toast("Selected %d matching prop%s." % [list.size(), "" if list.size() == 1 else "s"], "", 2000)


func _on_filter_key(ev: InputEvent) -> void:
	if ev is InputEventKey and ev.pressed and ev.keycode == KEY_DOWN:
		var first: int = -1
		for i in _ordered_slots:
			first = i
			break
		_tree.grab_focus()
		if first >= 0 and ed.sel.is_empty():
			ed.select([first], "set", false)
		_filter.accept_event()


func _on_tree_collapsed(item: TreeItem) -> void:
	if _sync_tree:
		return
	var meta = item.get_metadata(0)
	if typeof(meta) == TYPE_DICTIONARY and meta.has("group"):
		_closed_groups[meta.group] = item.collapsed


func _on_outliner_menu(id: int) -> void:
	if id == 2:
		_show_structure = not _show_structure
		_render_tree()
		return
	if id >= 100:
		var rid := id - 101
		if rid != ed.room_sel:
			ed.set_room(rid)
			_frame_active()
		return
	var collapse := id == 1
	var stack: Array = [_tree.get_root()]
	while not stack.is_empty():
		var it: TreeItem = stack.pop_back()
		var child := it.get_first_child()
		while child != null:
			if child.get_child_count() > 0:
				child.collapsed = collapse
				stack.append(child)
			child = child.get_next()


func _on_tree_selected() -> void:
	if _sync_tree:
		return
	var item := _tree.get_selected()
	if item == null:
		return
	var meta = item.get_metadata(0)
	if typeof(meta) != TYPE_DICTIONARY:
		return
	if meta.has("roof"):
		_show_building_section.call_deferred("roof")
		return
	if meta.has("building"):
		_inspect_building.call_deferred()
		return
	if meta.has("floor"):
		_select_floor.call_deferred(int(meta.floor))
		return
	if meta.has("room"):
		var rid := int(meta.room)
		if rid != ed.room_sel:
			ed.set_room(rid)
			_frame_active()
		return
	if meta.has("wall_side"):
		_select_wall_side.call_deferred(meta.segs, Input.is_key_pressed(KEY_CTRL) or Input.is_key_pressed(KEY_SHIFT) or Input.is_key_pressed(KEY_META))
		return
	if not meta.has("slot"):
		return
	var slot := int(meta.slot)
	if not ed.on_active_floor(slot):
		_select_part_on_floor.call_deferred(slot)
		return
	if _inspect_wall_slot(slot):
		return
	if Input.is_key_pressed(KEY_SHIFT) and _last_clicked >= 0:
		var a := _ordered_slots.find(_last_clicked)
		var b := _ordered_slots.find(slot)
		if a >= 0 and b >= 0:
			ed.select(_ordered_slots.slice(mini(a, b), maxi(a, b) + 1), "add")
			return
	_last_clicked = slot
	var ctrl := Input.is_key_pressed(KEY_CTRL) or Input.is_key_pressed(KEY_META)
	ed.select([slot], "toggle" if ctrl else "set", not ctrl)


func _select_part_on_floor(slot: int) -> void:
	_set_building_floor(0 if ed.active_floor == 1 else 1)
	if not _inspect_wall_slot(slot):
		ed.select([slot])


func _inspect_wall_slot(slot: int) -> bool:
	if mode_name == "shape" or doc.kind != "building" or not doc.state(slot).locked:
		return false
	if Editor.is_roof(str(doc.state(slot).model)):
		_show_building_section("roof")
		return true
	for seg in Exterior.segments(doc):
		if int(seg.slot) == slot:
			_select_wall(seg, Input.is_key_pressed(KEY_SHIFT), Input.is_key_pressed(KEY_CTRL))
			return true
	return false


func _on_tree_multi(item: TreeItem, _col: int, selected: bool) -> void:
	if _sync_tree:
		return
	var clicked = item.get_metadata(0)
	if selected and clicked is Dictionary and not clicked.has("slot"):
		if clicked.has("roof"):
			_show_building_section.call_deferred("roof")
		elif clicked.has("floor"):
			_select_floor.call_deferred(int(clicked.floor))
		elif clicked.has("building"):
			_inspect_building.call_deferred()
		elif clicked.has("wall_side"):
			_select_wall_side.call_deferred(clicked.segs, Input.is_key_pressed(KEY_CTRL) or Input.is_key_pressed(KEY_SHIFT) or Input.is_key_pressed(KEY_META))
		elif clicked.has("room"):
			var rid := int(clicked.room)
			if rid != ed.room_sel:
				ed.set_room(rid)
				_frame_active()
		return
	if selected and clicked is Dictionary and clicked.has("slot"):
		var slot := int(clicked.slot)
		if not ed.on_active_floor(slot):
			_select_part_on_floor.call_deferred(slot)
			return
		if _inspect_wall_slot(slot):
			return
	var picked := []
	var cur := _tree.get_next_selected(null)
	while cur != null:
		var meta = cur.get_metadata(0)
		if typeof(meta) == TYPE_DICTIONARY and meta.has("slot"):
			picked.append(int(meta.slot))
		cur = _tree.get_next_selected(cur)
	if not picked.is_empty():
		ed.select(picked, "set", false)


func _on_tree_activated() -> void:
	var item := _tree.get_selected()
	if item == null:
		return
	var meta = item.get_metadata(0)
	if typeof(meta) == TYPE_DICTIONARY and meta.has("slot"):
		ed.select([int(meta.slot)], "set", true)


## Right-click a prop row: Rename / Duplicate / Hide / Delete / Select all of this
## model / Frame. F2 or the menu renames inline (stored in editor-settings only).
func _on_tree_gui_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_RIGHT:
		var item := _tree.get_item_at_position(ev.position)
		if item == null:
			return
		var meta = item.get_metadata(0)
		if typeof(meta) != TYPE_DICTIONARY or not meta.has("slot"):
			return
		var slot := int(meta.slot)
		if not (slot in ed.sel):
			ed.select([slot])
		_row_menu_slot = slot
		_row_menu.clear()
		_row_menu.add_item("Rename", 0)
		_row_menu.add_item("Duplicate", 1)
		_row_menu.add_item("Hide", 2)
		_row_menu.add_item("Delete", 3)
		_row_menu.add_separator()
		_row_menu.add_item("Select all of this model", 4)
		_row_menu.add_item("Frame", 5)
		var r := _tree.get_global_rect()
		_popup_menu_at(_row_menu, r.position + ev.position, 210)
		_tree.accept_event()
	elif ev is InputEventKey and ev.pressed and ev.keycode == KEY_F2:
		var item2 := _tree.get_selected()
		if item2:
			var meta2 = item2.get_metadata(0)
			if typeof(meta2) == TYPE_DICTIONARY and meta2.has("slot"):
				item2.set_editable(0, true)
				_tree.edit_selected(true)
				_tree.accept_event()


func _on_tree_item_edited() -> void:
	var item := _tree.get_edited()
	if item == null:
		return
	item.set_editable(0, false)
	var meta = item.get_metadata(0)
	if typeof(meta) != TYPE_DICTIONARY or not meta.has("slot"):
		return
	var slot := int(meta.slot)
	var names: Dictionary = doc.editor_settings.get("prop_names", {}).duplicate()
	var t := item.get_text(0).strip_edges()
	if t == "" or t == doc.label_of(str(doc.state(slot).model)):
		names.erase(str(slot))
	else:
		names[str(slot)] = t
	doc.editor_settings["prop_names"] = names
	doc.save_editor_settings()
	_render_tree()
	_sync_card()


func _on_row_menu(id: int) -> void:
	var slot := _row_menu_slot
	if slot < 0:
		return
	match id:
		0:
			var item: TreeItem = _row_items.get(slot)
			if item:
				item.set_editable(0, true)
				_tree.edit_selected(true)
		1:
			ed.duplicate_sel()
		2:
			ed.view_hide_sel()
		3:
			ed.delete_sel()
		4:
			var m := str(doc.state(slot).model)
			var all := []
			for i in doc.n:
				if str(doc.state(i).model) == m and not doc.state(i).hidden:
					all.append(i)
			ed.select(all)
		5:
			_frame_active()


func _on_tree_button(item: TreeItem, _col: int, id: int, _btn: int) -> void:
	var meta = item.get_metadata(0)
	if typeof(meta) != TYPE_DICTIONARY or not meta.has("slot"):
		return
	var i := int(meta.slot)
	if id == 0:
		if ed.has_method("toggle_view_hidden"):
			ed.toggle_view_hidden([i])
	elif id == 1:
		ed.begin("Restore %s" % _name_of(i))
		doc.set_edit(i, {"hidden": false})
		ed.refresh(i)
		ed.after_edit([i])
	elif id == 2:
		toast("Walls, floor and roof are part of the building and can't be moved or hidden. Use View ▸ Walls to hide them all.", "warn", 3600)
	elif id == 3:
		ed.unlock_slots([i])


# ================================================================ toolbar & signals
func _on_selection_changed() -> void:
	_mark_tree_selection()
	if not ed.sel.is_empty():
		_history_open = false
	if _selecting_wall:
		return
	if not ed.sel.is_empty():
		_clear_wall_selection()
	if mode_name == "props" and not ed.placing_now and not view3d.is_placing():
		for slot in ed.sel:
			var gid := ed.group_of(slot)
			if not gid.is_empty() and doc.edits.get(slot, {}).has("sign_meta"):
				edit_sign_group(gid)
				return
		_show_selection_inspector()


func _on_lists_changed() -> void:
	_render_tree()
	if not _wall_targets.is_empty():
		_outline_selected_walls()
	_upd_undo()
	_update_empty_card()
	_queue_publish_status()


func _do_undo() -> void:
	if mode_name == "shape" and shape_ed and shape_ed.visible:
		shape_ed.undo()
	elif mode_name == "props" and wall_tool and wall_tool.active and wall_tool.can_undo():
		wall_tool.undo_point()
		_refresh_wall_views()
		_upd_undo()
	elif ed:
		var hist := ed.history()
		var label := ""
		for hh in hist:
			if hh.done:
				label = str(hh.label)
		ed.undo()
		_refresh_inspected_wall()
		if label != "":
			toast_actions("Undid: %s" % label, "", 3200, [["Redo", func(): _do_redo()]])


func _do_redo() -> void:
	if mode_name == "shape" and shape_ed and shape_ed.visible:
		shape_ed.redo()
	elif mode_name == "props" and wall_tool and wall_tool.active and wall_tool.can_redo():
		wall_tool.redo_point()
		_refresh_wall_views()
		_upd_undo()
	elif ed:
		ed.redo()
		_refresh_inspected_wall()


func _refresh_inspected_wall() -> void:
	if _wall_targets.is_empty():
		return
	var targets := wall_targets()
	if targets.is_empty():
		_clear_wall_selection()
		_show_selection_inspector()
	else:
		ext_panel.load_wall_selection(targets[0])
		ext_panel.refresh_state()
		_outline_selected_walls()


func _upd_undo() -> void:
	if _bundo == null or _bredo == null:
		return
	if mode_name == "shape" and shape_ed:
		_bundo.disabled = not shape_ed.can_undo()
		_bredo.disabled = not shape_ed.can_redo()
		_bundo.tooltip_text = "Undo shape edit  (Ctrl+Z)"
		_bredo.tooltip_text = "Redo shape edit  (Ctrl+Y)"
		return
	if mode_name == "props" and wall_tool and wall_tool.active and (wall_tool.can_undo() or wall_tool.can_redo()):
		_bundo.disabled = not wall_tool.can_undo()
		_bredo.disabled = not wall_tool.can_redo()
		_bundo.tooltip_text = "Undo wall point  (Ctrl+Z)"
		_bredo.tooltip_text = "Redo wall point  (Ctrl+Y)"
		return
	_bundo.disabled = not ed.can_undo()
	_bredo.disabled = not ed.can_redo()
	var undo_t := "Undo  (Ctrl+Z)"
	var redo_t := "Redo  (Ctrl+Y)"
	if ed.has_method("history"):
		var hist: Array = ed.history()
		var last_done := ""
		var next_redo := ""
		for hstep in hist:
			if hstep.done:
				last_done = str(hstep.label)
			elif next_redo == "":
				next_redo = str(hstep.label)
		if last_done != "":
			undo_t = "Undo %s  (Ctrl+Z)" % last_done
		if next_redo != "":
			redo_t = "Redo %s  (Ctrl+Y)" % next_redo
	_bundo.tooltip_text = undo_t
	_bredo.tooltip_text = redo_t


func _on_status_changed(text: String, dirty: bool) -> void:
	var state := "dirty" if dirty else "ok"
	if ed.has_method("save_state"):
		state = ed.save_state()
	if RegEx.create_from_string("^\\d").search(text):
		text = "Unsaved changes" if dirty else "Saved"
	_status_lbl.text = text
	var col: Color = {"ok": UITheme.OK, "dirty": UITheme.WARN, "error": UITheme.ERR}.get(state, UITheme.OK)
	_status_dot.add_theme_stylebox_override("panel", UITheme.box(col, Color.TRANSPARENT, 7, Vector4(0, 0, 0, 0)))
	_status_lbl.add_theme_color_override("font_color", UITheme.ERR if state == "error" else (UITheme.TEXT2 if state == "dirty" else UITheme.TEXT3))
	_queue_publish_status()


func _on_confirm_hide(count: int) -> void:
	_confirm_hide.dialog_text = "Delete %d props?\n\nCtrl+Z brings them back." % count
	_confirm_hide.popup_centered()


var _model_load := Vector2i.ZERO   # (done, total) of model loading
var _area_fetch := Vector2i.ZERO   # (arrived, total) of an open area's models coming from the game
var _thumb_load := Vector2i.ZERO   # (done, total) of the thumbnail preload


## Every saved Asset Browser preview, decoded while the editor opens (ThumbCache.preload_all).
func _preload_thumbs() -> void:
	var list := []
	for m in doc.customs:
		list.append(m)
	list.append_array(Array(BuildKit.library_models()))
	if doc.kind == "building":   # Building styles cards (their previews are kit pieces the room locks)
		list.append_array(Array(BuildKitArchetypesV3.all_models()))
		for op in LibraryPanel.STYLE_OPENINGS:
			list.append(str(op[2]))
	for c in doc.catalog:
		list.append(str(c.model))
	list.append_array(doc.model_index.keys())
	thumbs.preload_all(list)


func _on_model_progress(done: int, total: int) -> void:
	_model_load = Vector2i(done, total)
	_refresh_load_card()


func _on_thumb_preload(done: int, total: int) -> void:
	_thumb_load = Vector2i(done, total)
	_refresh_load_card()


## One card for both: models while they load, otherwise the preview preload.
func _refresh_load_card() -> void:
	var title := "Loading models"
	var p := _model_load
	if _area_fetch.y > 0 and _area_fetch.x < _area_fetch.y:
		title = "Getting models from the game"
		p = _area_fetch
	elif not (p.y > 0 and p.x < p.y):
		title = "Loading previews"
		p = _thumb_load
	_load_card.visible = p.y > 0 and p.x < p.y
	if _load_card.visible:
		_load_title.text = title
		_load_lbl.text = "%d%%" % roundi(100.0 * p.x / p.y) if title == "Loading previews" else "%d / %d" % [p.x, p.y]
		_load_bar.max_value = maxf(1, p.y)
		_load_bar.value = p.x


func set_wall_tool(on: bool) -> void:
	if wall_tool == null:
		return
	if on:
		if mode_name != "props":
			set_mode("props")
		_cancel_target_placement()
		_clear_wall_selection()
		view3d.cancel_place_ghost()
		plan.cancel_place_ghost()
		plan.cancel_plan_tool()
		wall_tool.begin(ed)
		if _wall_h_opt:
			wall_tool.height_key = str(_wall_h_opt.get_item_metadata(_wall_h_opt.selected))
		if _wall_fin_opt:
			wall_tool.finish = str(_wall_fin_opt.get_item_metadata(_wall_fin_opt.selected))
	else:
		wall_tool.cancel()
	if _bwall:
		_bwall.set_pressed_no_signal(wall_tool.active)
	if _wall_bar:
		_wall_bar.visible = wall_tool.active
	_refresh_wall_views()


func _on_draw_menu(id: int) -> void:
	match id:
		0:
			open_shape()
		1:
			set_wall_tool(not wall_tool.active)
		2:
			begin_paint_stripe()


func _sync_view_menu() -> void:
	var pop := _view_menu.get_popup()
	pop.set_item_checked(pop.get_item_index(5), _broof.button_pressed)
	pop.set_item_checked(pop.get_item_index(6), _chk_walls.button_pressed)
	pop.set_item_checked(pop.get_item_index(7), _chk_rooms.button_pressed)
	_bookmark_menu.clear()
	var bookmarks: Dictionary = doc.editor_settings.get("viewpoints", {})
	for i in 4:
		_bookmark_menu.add_item("Recall viewpoint %d" % (i + 1), i)
		_bookmark_menu.set_item_disabled(i, not bookmarks.has(str(i)))
	_bookmark_menu.add_separator()
	for i in 4:
		_bookmark_menu.add_item("Save viewpoint %d" % (i + 1), i + 4)


func _on_view_menu(id: int) -> void:
	match id:
		0:
			if not ed.sel.is_empty():
				if ed.mode == "3d":
					view3d.focus(ed.sel)
				else:
					plan.focus(ed.sel)
			else:
				ed.set_room(-1)
				_frame_active()
		1:
			if not ed.sel.is_empty():
				if ed.mode == "3d":
					view3d.focus(ed.sel)
				else:
					plan.focus(ed.sel)
		2:
			set_view("3d")
			view3d.top_view()
		3:
			set_view("3d")
			_boutside.set_pressed_no_signal(true)
			_toggle_outside()
		4:
			set_view("3d")
			_boutside.set_pressed_no_signal(false)
			_toggle_outside()
			set_roof(false)
		5:
			set_roof(not _broof.button_pressed)
		6:
			var on_walls := not _chk_walls.button_pressed
			_chk_walls.set_pressed_no_signal(on_walls)
			ed.set_show_walls(on_walls)
		7:
			var on_rooms := not _chk_rooms.button_pressed
			_chk_rooms.set_pressed_no_signal(on_rooms)
			view3d.show_rooms = on_rooms
			if view3d.has_method("_redraw_rooms"):
				view3d._redraw_rooms()
			plan.show_rooms = on_rooms
			plan.queue_redraw()
		8:
			var r := _view_menu.get_global_rect()
			var win := get_window()
			_view_pop.popup(Rect2i(Vector2i(Vector2(win.position) + Vector2(r.position.x - 90, r.end.y + 8)), Vector2i(250, 0)))
		9:
			_open_variants()
		10:
			_toggle_help(true)


func _refresh_wall_views() -> void:
	if view3d:
		view3d.refresh_wall_ghost()
	if plan:
		plan.queue_redraw()


func _finish_wall_tool() -> void:
	if not wall_tool or not wall_tool.active:
		return
	if ed.mode == "3d":
		view3d.finish_wall_tool()
	else:
		plan.finish_wall_tool()
	if _bwall:
		_bwall.set_pressed_no_signal(wall_tool.active)
	if _wall_bar:
		_wall_bar.visible = wall_tool.active


func _set_gizmo(m: String) -> void:
	if wall_tool and wall_tool.active:
		set_wall_tool(false)
	ed.gizmo_mode = m
	_bmove.set_pressed_no_signal(m == "translate")
	_brot.set_pressed_no_signal(m == "rotate")
	if view3d.has_method("_redraw_gizmo"):
		view3d._redraw_gizmo()
	ed.view_changed.emit()


func _refresh_show_hidden() -> void:
	var count := ed.view_hidden.size()
	_show_hidden.text = "Show all hidden (%d)" % count
	_show_hidden.disabled = count == 0


func _update_snap_readout() -> void:
	if move_mode == "grid":
		_snap_readout.text = "%s m · %d°" % [str(snappedf(ed.snap_step, 0.01)), int(ed.snap_deg)]
	elif move_mode == "precision":
		_snap_readout.text = "0.01 m · 1° (0.2×)"
	else:
		_snap_readout.text = "Free"


func set_move_mode(m: String) -> void:
	move_mode = m
	ed.snap = (m == "grid")
	if view3d:
		view3d.move_mode = m
	for k in _move_btns:
		(_move_btns[k] as Button).set_pressed_no_signal(k == m)
	if _snap_menu:
		for i in 3:
			_snap_menu.set_item_checked(_snap_menu.get_item_index(20 + i), ["grid", "normal", "precision"][i] == m)
	_update_snap_readout()
	if inspector and inspector.has_method("update_snap"):
		inspector.update_snap()


func _cycle_move_mode() -> void:
	var order := ["grid", "normal", "precision"]
	var idx := order.find(move_mode)
	set_move_mode(order[(idx + 1) % order.size()])


func _toggle_snap() -> void:
	set_move_mode("normal" if move_mode == "grid" else "grid")


func _on_snap_menu(id: int) -> void:
	if id >= 20:
		set_move_mode(["grid", "normal", "precision"][id - 20])
		return
	if id >= 10:
		_apply_snap(-1.0, SNAP_ANGLES[id - 10])
	else:
		_apply_snap(SNAP_SIZES[id], -1.0)
	if move_mode != "grid":
		set_move_mode("grid")


## Grid size (m) and angle step (°); -1 keeps the current one. Needs Editor.snap_step / snap_deg.
func _apply_snap(step: float, deg: float) -> void:
	if step > 0 and "snap_step" in ed:
		ed.set("snap_step", step)
	if deg > 0 and "snap_deg" in ed:
		ed.set("snap_deg", deg)
	var cur_step: float = ed.get("snap_step") if "snap_step" in ed else Editor.SNAP
	var cur_deg: float = ed.get("snap_deg") if "snap_deg" in ed else Editor.SNAP_DEG
	for k in SNAP_SIZES.size():
		_snap_menu.set_item_checked(_snap_menu.get_item_index(k), is_equal_approx(SNAP_SIZES[k], cur_step))
	for k in SNAP_ANGLES.size():
		_snap_menu.set_item_checked(_snap_menu.get_item_index(10 + k), is_equal_approx(SNAP_ANGLES[k], cur_deg))
	if _move_btns.has("grid"):
		(_move_btns["grid"] as Button).tooltip_text = "Grid: %s m, %d° (C to cycle, Ctrl to toggle)" % [str(snappedf(cur_step, 0.01)), int(cur_deg)]
	_update_snap_readout()
	if inspector and inspector.has_method("update_snap"):
		inspector.update_snap()


func _open_variants() -> void:
	var variants: Dictionary = doc.editor_settings.get("layout_variants", {})
	var menu := PopupMenu.new()
	add_child(menu)
	menu.add_item("Save current layout…", 0)
	var names := variants.keys()
	names.sort()
	if not names.is_empty():
		menu.add_separator()
	for i in names.size():
		menu.add_item(str(names[i]), i + 1)
	menu.id_pressed.connect(func(id: int):
		if id == 0:
			ask_text("Save current layout as", "", func(input: String):
				var label := input.strip_edges()
				if label.is_empty():
					return
				if variants.has(label):
					toast("This layout name is already in use.", "warn", 3200)
					return
				variants[label] = {"edits": doc.edits_json().duplicate(true), "structure": JSON.stringify(doc.slots).sha256_text()}
				doc.editor_settings["layout_variants"] = variants
				if doc.save_editor_settings() == OK:
					toast("Saved layout %s." % label, "ok", 2400)
				else:
					variants.erase(label)
					toast("Could not save the layout variant.", "warn", 4200))
		elif id <= names.size() and ed.restore_variant(variants[names[id - 1]]):
			toast("Loaded layout %s. Ctrl+Z brings back the previous arrangement." % str(names[id - 1]), "ok", 3600))
	menu.popup_hide.connect(menu.queue_free)
	_popup_menu_at(menu, get_viewport().get_mouse_position(), 230)


func _save_viewpoint(index: int) -> void:
	var bookmarks: Dictionary = doc.editor_settings.get("viewpoints", {})
	bookmarks[str(index)] = {
		"mode": ed.mode, "camera": view3d.camera_bookmark(), "plan": [plan.cx, plan.cy, plan.k],
		"floor": ed.active_floor, "outside": view3d.outside, "cut": float(_cut_before) if _cut_before != null else _cut_slider.value,
	}
	doc.editor_settings["viewpoints"] = bookmarks
	if doc.save_editor_settings() == OK:
		toast("Saved viewpoint %d." % (index + 1), "ok", 1900)
	else:
		toast("Could not save viewpoint %d to disk." % (index + 1), "warn", 4300)


func _recall_viewpoint(index: int) -> void:
	var bookmarks: Dictionary = doc.editor_settings.get("viewpoints", {})
	if not bookmarks.has(str(index)):
		toast("Viewpoint %d is empty. Ctrl+%d saves it." % [index + 1, index + 1], "", 2500)
		return
	var saved: Dictionary = bookmarks[str(index)]
	var outside := bool(saved.get("outside", false))
	_boutside.set_pressed_no_signal(outside)
	_cut_before = float(saved.get("cut", 3.2)) if outside else null
	_cut_slider.value = 8.0 if outside else float(saved.get("cut", 3.2))
	view3d.set_outside(outside, false)
	_set_building_floor(int(saved.get("floor", 0)), false)
	set_view("plan" if saved.get("mode") == "plan" else "3d")
	view3d.restore_bookmark(saved.get("camera", []))
	var plan_state: Array = saved.get("plan", [])
	if plan_state.size() == 3:
		plan.cx = float(plan_state[0])
		plan.cy = float(plan_state[1])
		plan.k = clampf(float(plan_state[2]), 4.0, 400.0)
		plan.framed = true
		plan.queue_redraw()


func _select_floor(index: int) -> void:
	_cancel_target_placement()
	_set_building_floor(index)
	if mode_name == "props" and doc.kind == "building":
		_inspect_building("floor")


func _set_building_floor(index: int, close_outside := true) -> void:
	_clear_wall_selection()
	var had_ghost: bool = view3d.is_placing() or plan.is_placing()
	view3d.cancel_place_ghost()
	plan.cancel_place_ghost()
	if gen != null and not gen.preview.is_empty():
		gen.clear()
	if close_outside and _boutside.button_pressed:
		_boutside.set_pressed_no_signal(false)
		_toggle_outside()
	view3d.switch_floor(index)
	_level_select.select(ed.active_floor)
	_sync_levels()
	_last_clicked = -1
	_render_tree()
	if gen != null and gen.is_visible_in_tree():
		gen.refresh()
	plan.queue_redraw()
	_update_status_bar()
	if had_ghost:
		toast("Placement cancelled.", "", 2000)


func _toggle_outside() -> void:
	var on := _boutside.button_pressed
	if on:
		if _cut_before == null:
			_cut_before = _cut_slider.value
		_cut_slider.value = 8.0
		set_roof(true)
	elif _cut_before != null:
		_cut_slider.value = float(_cut_before)
		_cut_before = null
	view3d.set_outside(on)
	_update_status_bar()


func _first_open_building() -> void:
	_boutside.button_pressed = true
	_toggle_outside()
	if view3d.has_method("frame_front_door"):
		view3d.frame_front_door()


func _update_empty_card() -> void:
	if _empty_card == null or ed == null:
		return
	var empty := doc.kind == "building" and ed.has_method("prop_count") and ed.prop_count() == 0
	_empty_card.visible = empty and not _empty_dismissed and mode_name == "props"


func _on_cut_changed(v: float) -> void:
	ed.set_cut(v)
	_cut_val.text = "%.1f m" % v if v < 8.0 else "Off"
	plan.queue_redraw()


func _frame_active() -> void:
	if ed.mode == "3d":
		view3d.frame()
	else:
		plan.frame()


func _show_tip(text: String, at: Vector2) -> void:
	if text == "" or _help_modal.visible:
		_tip_box.visible = false
		return
	_tip_lbl.text = text
	_tip_box.visible = true
	_tip_box.reset_size()
	var vp_size := view3d.size
	var pos := at + Vector2(16, 16)
	pos.x = minf(pos.x, maxf(8.0, vp_size.x - _tip_box.size.x - 8.0))
	pos.y = minf(pos.y, maxf(8.0, vp_size.y - _tip_box.size.y - 8.0))
	_tip_box.position = pos


# ================================================================ build & install
## The Build & install popover's content: readiness checklist, object budget, and actions.
func _build_publish_pane() -> Control:
	var v := UITheme.col(12)
	v.custom_minimum_size.x = 336
	var head := UITheme.row(10)
	var ib := PanelContainer.new()
	ib.add_theme_stylebox_override("panel", UITheme.box(UITheme.ACCENT_SOFT, Color.TRANSPARENT, 10, Vector4(7, 7, 7, 7)))
	ib.add_child(UITheme.icon_rect("rocket", 20, UITheme.ACCENT_HOVER))
	ib.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	head.add_child(ib)
	var hv := UITheme.col(2)
	hv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hv.add_child(UITheme.label("Build & install", "Title"))
	var sub := UITheme.label("Readiness checklist and mod export.", "Caption")
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hv.add_child(sub)
	head.add_child(hv)
	v.add_child(head)
	var card := PanelContainer.new()
	card.theme_type_variation = "Card"
	var list := UITheme.col(8)
	card.add_child(list)
	v.add_child(card)
	_pub["list"] = list
	var go := UITheme.button("Build & install", "Primary", "Save, build the mod, then install it into your game", "rocket")
	go.custom_minimum_size.y = 38
	go.pressed.connect(func():
		if _build_pop:
			_build_pop.hide()
		_build(true))
	v.add_child(go)
	var r := UITheme.row(8)
	var b1 := UITheme.button("Build only", "", "Write the mod files without installing", "build")
	b1.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b1.pressed.connect(func():
		if _build_pop:
			_build_pop.hide()
		_build(false))
	var b2 := UITheme.button("Install…", "", "Copy the last build into a game", "install")
	b2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b2.pressed.connect(func():
		if _build_pop:
			_build_pop.hide()
		_open_install_dialog())
	r.add_child(b1)
	r.add_child(b2)
	v.add_child(r)
	var r2 := UITheme.row(8)
	var check := UITheme.button("Check building", "Small", "Run the same checks used before Build")
	check.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	check.pressed.connect(func():
		if _build_pop:
			_build_pop.hide()
		_show_diagnostics())
	var b3 := UITheme.button("Show built file", "Ghost", "Open the folder with the built mod file", "folder")
	b3.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b3.pressed.connect(func():
		if _build_pop:
			_build_pop.hide()
		_show_output())
	r2.add_child(check)
	r2.add_child(b3)
	v.add_child(r2)
	var wrap := UITheme.margin(v, 14, 14, 14, 14)
	_pub["root"] = wrap
	return wrap


func preview_arrival() -> void:
	_set_building_floor(0, false)
	set_view("3d")
	_boutside.set_pressed_no_signal(true)
	if not view3d.outside:
		_toggle_outside()
	if view3d.preview_arrival():
		toast("Entrance preview · eye height 1.65 m · terrain clearance needs an in-game check.", "", 4500)


func _show_diagnostics() -> void:
	var findings := RoomBuild.preflight(doc) + ed.layout_checks()
	var dialog := AcceptDialog.new()
	dialog.title = "Build checks"
	dialog.initial_position = Window.WINDOW_INITIAL_POSITION_CENTER_MAIN_WINDOW_SCREEN
	dialog.min_size = Vector2i(530, 180)
	dialog.confirmed.connect(dialog.queue_free)
	dialog.close_requested.connect(dialog.queue_free)
	add_child(dialog)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size = Vector2(520, minf(420, maxf(100, findings.size() * 46)))
	dialog.add_child(scroll)
	var rows := UITheme.col(8)
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(UITheme.margin(rows))
	if findings.is_empty():
		rows.add_child(UITheme.label("Build checks passed.", "LabelStrong"))
	for finding in findings:
		var row := UITheme.row(10)
		rows.add_child(row)
		var message := UITheme.label(str(finding.text).replace("storeys", "floors"), "Caption")
		message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		message.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		message.add_theme_color_override("font_color", UITheme.ERR if finding.level == "err" else UITheme.WARN)
		row.add_child(message)
		if finding.get("action", "") != "":
			var locate := UITheme.button("Locate", "Small")
			locate.pressed.connect(func():
				dialog.queue_free()
				var action := str(finding.action)
				set_mode("place" if action == "building" else action)
				var slot := int(finding.get("slot", -1))
				if slot >= 0 and slot < doc.n:
					_set_building_floor(0 if ed.doc.upper_floor_z() <= 0.0 or float(doc.state(slot).position[2]) < ed.doc.upper_floor_z() - 0.01 else 1)
					ed.select([slot])
					if ed.mode == "3d":
						view3d.focus([slot])
					else:
						plan.focus([slot]))
			row.add_child(locate)
		if finding.has("ignore"):
			var ignore := UITheme.button("Intentional", "Small", "Keep this exact placement without the float warning")
			ignore.pressed.connect(func():
				var ignored: Array = doc.editor_settings.get("ignored_layout_warnings", [])
				ignored.append(finding.ignore)
				doc.editor_settings["ignored_layout_warnings"] = ignored
				if doc.save_editor_settings() != OK:
					ignored.pop_back()
					toast("Could not save the warning override.", "warn", 3400)
					return
				row.queue_free())
			row.add_child(ignore)
	dialog.popup_centered()


func _refresh_publish() -> void:
	if _installed_cache < 0:
		_installed_cache = 1 if _is_installed() else 0
	if not _pub.has("list") or ed == null:
		return
	var list: VBoxContainer = _pub.list
	for c in list.get_children():
		c.queue_free()
	var w: Dictionary = ed.workflow() if ed.has_method("workflow") else {}
	var props := int(w.get("props", 0))
	var rows := []
	if doc.kind == "building":
		rows.append(["Shape", "ok", "Walls, floor and roof are ready.", "", ""])
	rows.append(["Props", "ok" if props > 0 else "warn", "%d prop%s placed." % [props, "" if props == 1 else "s"] if props > 0 else "No props yet: it will be an empty building.", "Props" if props == 0 else "", "props"])
	if doc.kind in ["building", "sky"]:
		var placed: bool = w.get("placed", true)
		rows.append(["Location", "ok" if placed else "warn", "Placed in the game world." if placed else "Not placed: it would spawn at 0, 0, 0.", "" if placed else "Set location", "place"])
	var ext_count := 0
	var total_objs := doc.n
	for i in doc.n:
		if str(doc.state(i).model).begins_with("kit_bld_"):
			ext_count += 1
	var budget_state := "warn" if total_objs > 2000 else "ok"
	rows.append(["Object budget", budget_state, "%d of 2,000 objects (%d exterior)%s." % [total_objs, ext_count, " — over the budget" if total_objs > 2000 else ""], "", ""])
	var built: bool = w.get("built", false)
	var stale: bool = w.get("stale", false)
	rows.append(["Built", "ok" if built and not stale else ("warn" if built else "todo"), "Up to date." if built and not stale else ("Changed since the last build." if built else "Not built yet."), "", ""])
	rows.append(["Installed", "ok" if _installed_cache == 1 else "todo", "In your game's mods folder." if _installed_cache == 1 else "Not installed in a game yet.", "", ""])
	for row in rows:
		var h := UITheme.row(10)
		var icon_name: String = {"ok": "check-circle", "warn": "warn", "todo": "dot"}[row[1]]
		var col: Color = {"ok": UITheme.OK, "warn": UITheme.WARN, "todo": UITheme.TEXT3}[row[1]]
		var ic := UITheme.icon_rect(icon_name, 18, col)
		ic.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		h.add_child(ic)
		var tv := UITheme.col(0)
		tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tv.add_child(UITheme.label(row[0], "LabelStrong"))
		var d := UITheme.label(row[2], "Caption")
		d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		d.custom_minimum_size.x = 150
		tv.add_child(d)
		h.add_child(tv)
		if row[3] != "":
			var target: String = row[4]
			var b := UITheme.button(row[3], "Small")
			b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			b.pressed.connect(func():
				if _build_pop:
					_build_pop.hide()
				if target == "props":
					set_tab("library")
				else:
					set_mode(target))
			h.add_child(b)
		list.add_child(h)


func _build(and_install: bool) -> void:
	if _bbuild.disabled:
		return
	_bbuild.disabled = true
	_bbuild_more.disabled = true
	var old_text := _bbuild.text
	_bbuild.text = "Building…"
	await get_tree().process_frame
	await get_tree().process_frame
	var info: Dictionary
	if not ed.save(false):
		info = {"ok": false, "blocked": false, "title": "Not built", "text": "The layout could not be saved first. Fix the save error and try again.", "out_path": ""}
	else:
		info = RoomBuild.build_info(doc, false, ed.layout_checks())
	_bbuild.disabled = false
	_bbuild_more.disabled = false
	_bbuild.text = old_text
	_show_build_result(info, and_install)
	_queue_publish_status()


func _show_build_result(info: Dictionary, and_install: bool) -> void:
	if info.get("blocked", false):
		var acts := []
		var act := str(info.get("action", ""))
		if act != "":
			acts.append(["Show checks", _show_diagnostics])
		if str(info.get("code", "")) == "not_placed":
			acts.append(["Set location", func(): set_mode("place")])
			acts.append(["Build anyway", func(): _show_build_result(RoomBuild.build_info(doc, true, ed.layout_checks()), false)])
		toast_actions("[b]%s[/b]\n%s" % [info.get("title", "Not built"), info.get("text", "")], "warn", 0, acts)
		return
	if not info.get("ok", false):
		toast_actions("[b]%s[/b]\n%s" % [info.get("title", "Build failed"), info.get("text", "")], "err", 0)
		return
	var out := str(info.get("out_path", ""))
	_cfg_set("built", doc.work.md5_text(), true)
	_sync_guide(true)
	var msg := "[b]Mod built[/b]  %s" % str(info.get("summary", ""))
	if out != "":
		msg += "\n[color=#9aa1ad]%s[/color]" % out.replace("/", "\\")
	var acts := []
	if not and_install:
		acts.append(["Install now", func(): _open_install_dialog()])
	if out != "":
		acts.append(["Show file", func(): OS.shell_show_in_file_manager(ProjectSettings.globalize_path(out))])
	var warns: Array = info.get("warnings", [])
	toast_actions(msg, "ok", 9000 if and_install else 12000, acts)
	var review := warns.filter(func(w): return w.get("level", "") == "warn" and w.get("code", "") != "not_placed")
	if not review.is_empty():
		toast_actions("%d build warning%s" % [review.size(), "" if review.size() == 1 else "s"],
			"warn", 10000, [["Show checks", _show_diagnostics]])
	if and_install:
		_install_quick()


## Build & Install after the first time: put it straight into the games that already have the mod.
func _install_quick() -> void:
	var dirs: Array[String] = []
	var names: Array[String] = []
	for h in ModInstall.discover_hosts():
		if h.get("installed", false):
			dirs.append(str(h.mods_dir))
			names.append(str(h.get("name", h.label)))
	if dirs.is_empty() or ModInstall.dll_source_path() == "":
		_open_install_dialog()
		return
	var res := ModInstall.install_to(dirs, ModInstall.default_assets_dir(doc))
	_installed_cache = -1
	_queue_publish_status()
	if not res.ok:
		toast_actions("[b]Install finished with problems[/b]\n%s" % "\n".join(res.installed + res.errors), "err", 0)
		return
	var live := LiveLink.inst != null and LiveLink.inst.is_live()
	toast_actions("[b]Installed[/b] into %s\n%s" % [", ".join(names),
		"The game is running: your changes are already in it. New models show after the next game start." if live
		else "Start the game: the editor connects by itself and keeps it up to date."], "ok", 7000,
		[["Other games...", func(): _open_install_dialog()]])


func _on_build_menu(id: int) -> void:
	if id == 0:
		_build(false)
	elif id == 1:
		_open_install_dialog()
	elif id == 2:
		_show_output()


func _show_output() -> void:
	var out := RoomBuild.output_path(doc)
	if out != "" and FileAccess.file_exists(out):
		OS.shell_show_in_file_manager(ProjectSettings.globalize_path(out))
	else:
		toast("Nothing built yet. Use Build & Install first.", "warn", 3200)


func _build_install_dialog() -> void:
	_install_dlg = ConfirmationDialog.new()
	_install_dlg.title = "Install into your game"
	_install_dlg.ok_button_text = "Install"
	_install_dlg.cancel_button_text = "Cancel"
	_install_dlg.min_size = Vector2i(560, 0)
	_install_dlg.max_size = Vector2i(680, 760)
	_install_dlg.get_ok_button().theme_type_variation = "Primary"
	_install_dlg.get_ok_button().custom_minimum_size.x = 120
	_install_dlg.confirmed.connect(_on_install_confirmed)
	var v := UITheme.col(12)
	v.custom_minimum_size = Vector2(520, 0)
	var head := UITheme.row(10)
	head.add_child(UITheme.icon_rect("install", 22, UITheme.ACCENT_HOVER))
	var hv := UITheme.col(2)
	hv.add_child(UITheme.label("Install into your game", "Title"))
	hv.add_child(UITheme.label("Copies the mod into each game you tick. Your rooms come along with it.", "Caption"))
	head.add_child(hv)
	v.add_child(head)
	# This room's install status, straight under the title.
	var st: Dictionary = ModInstall.room_status(doc)
	if str(st.get("line", "")) != "":
		var stl := UITheme.label(str(st.get("line")), "Caption")
		stl.custom_minimum_size.x = 520
		v.add_child(stl)
	if str(st.get("warn", "")) != "":
		var stw := UITheme.label(str(st.get("warn")), "Caption")
		stw.add_theme_color_override("font_color", Color("f5b041"))
		stw.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		stw.custom_minimum_size.x = 520
		v.add_child(stw)
	_install_warn = UITheme.note("")
	_install_warn.custom_minimum_size.x = 520
	_install_warn.visible = false
	v.add_child(_install_warn)
	v.add_child(UITheme.h2("Games found on this PC"))
	_install_list = UITheme.col(6)
	v.add_child(_install_list)
	var add_btn := UITheme.button("Add a game folder…", "Small", "Pick the mods folder of LARP, Vigilante, MiniVI or VIper", "plus")
	add_btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	add_btn.pressed.connect(func():
		if _install_browse_host == null:
			_install_browse_host = FileDialog.new()
			_install_browse_host.file_mode = FileDialog.FILE_MODE_OPEN_DIR
			_install_browse_host.access = FileDialog.ACCESS_FILESYSTEM
			_install_browse_host.use_native_dialog = true
			_install_browse_host.title = "Pick the game's mods folder"
			_install_browse_host.dir_selected.connect(func(d):
				ModInstall.save_custom_target(d)
				_refresh_install_hosts())
			add_child(_install_browse_host)
		_install_browse_host.popup_centered_ratio(0.6))
	v.add_child(add_btn)

	var next := PanelContainer.new()
	next.add_theme_stylebox_override("panel", UITheme.box(Color(UITheme.INFO, 0.08), Color(UITheme.INFO, 0.25), 8, Vector4(12, 9, 12, 9)))
	var nr := UITheme.row(10)
	nr.add_child(UITheme.icon_rect("info", 16, UITheme.INFO))
	var nt := UITheme.note("[b]What happens next:[/b] start the game and walk to the building's spot. The front door opens into your room. Re-install after each build.")
	nt.custom_minimum_size.x = 520
	nr.add_child(nt)
	next.add_child(nr)
	v.add_child(next)

	_install_adv_btn = UITheme.button("Advanced", "Ghost", "Asset folder link", "chevron-right")
	_install_adv_btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_install_adv_btn.add_theme_font_size_override("font_size", 12)
	v.add_child(_install_adv_btn)
	_install_adv = UITheme.col(6)
	_install_adv.visible = false
	_install_adv_btn.pressed.connect(func():
		_install_adv.visible = not _install_adv.visible
		_install_adv_btn.icon = Icons.tex("chevron-down" if _install_adv.visible else "chevron-right", 16, Color.WHITE)
		_install_dlg.reset_size())
	_install_adv_btn.icon = Icons.tex("chevron-right", 16, Color.WHITE)
	_install_adv.add_child(UITheme.label("Assets folder, linked as mods\\assets (a junction, nothing is copied)", "Caption"))
	var arow := UITheme.row(6)
	_install_assets = LineEdit.new()
	_install_assets.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_install_assets.placeholder_text = "e.g. D:\\POOH6-mods\\override"
	arow.add_child(_install_assets)
	var abrowse := UITheme.button("Browse…", "Small")
	abrowse.pressed.connect(func():
		if _install_browse_assets == null:
			_install_browse_assets = FileDialog.new()
			_install_browse_assets.file_mode = FileDialog.FILE_MODE_OPEN_DIR
			_install_browse_assets.access = FileDialog.ACCESS_FILESYSTEM
			_install_browse_assets.use_native_dialog = true
			_install_browse_assets.title = "Pick the assets folder to link as mods\\assets"
			_install_browse_assets.dir_selected.connect(func(d): _install_assets.text = d)
			add_child(_install_browse_assets)
		_install_browse_assets.popup_centered_ratio(0.6))
	arow.add_child(abrowse)
	_install_adv.add_child(arow)
	v.add_child(_install_adv)
	_install_dlg.add_child(v)
	add_child(_install_dlg)


func _refresh_install_hosts() -> void:
	for c in _install_list.get_children():
		c.queue_free()
	_install_checks.clear()
	var has_dll := ModInstall.dll_source_path() != ""
	_install_warn.visible = not has_dll
	_install_warn.text = "[color=#f5b041]The mod file (%s) wasn't found in build\\ or next to TURF.exe, so there's nothing to install yet.[/color]" % ModInstall.DLL_NAME
	var hosts := ModInstall.discover_hosts()
	if hosts.is_empty():
		var none := UITheme.note("[color=#f5b041]No games found automatically. Click “Add a game folder…” and pick its mods folder.[/color]")
		none.custom_minimum_size.x = 520
		_install_list.add_child(none)
		return
	for h in hosts:
		var card := PanelContainer.new()
		card.add_theme_stylebox_override("panel", UITheme.box(UITheme.BG2, UITheme.BORDER, 8, Vector4(10, 6, 10, 6)))
		var r := UITheme.row(10)
		var cb := CheckBox.new()
		cb.button_pressed = h.get("auto_tick", true)
		cb.tooltip_text = str(h.get("tip", ""))
		cb.focus_mode = Control.FOCUS_NONE
		cb.set_meta("mods_dir", h.mods_dir)
		r.add_child(cb)
		var tv := UITheme.col(0)
		tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tv.add_child(UITheme.label(str(h.get("name", h.label)), "LabelStrong"))
		var p := UITheme.label(str(h.mods_dir).replace("/", "\\"), "Caption")
		p.add_theme_color_override("font_color", UITheme.TEXT3)
		p.clip_text = true
		p.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		p.tooltip_text = str(h.mods_dir)
		p.mouse_filter = Control.MOUSE_FILTER_PASS
		tv.add_child(p)
		r.add_child(tv)
		if h.get("installed", false):
			r.add_child(UITheme.chip("Installed", UITheme.OK, Color(UITheme.OK, 0.12)))
		elif not h.get("exists", true):
			r.add_child(UITheme.chip("New folder", UITheme.TEXT2))
		card.add_child(r)
		_install_list.add_child(card)
		_install_checks.append(cb)


func _open_install_dialog() -> void:
	_refresh_install_hosts()
	_install_assets.text = ModInstall.default_assets_dir(doc)
	var st: Dictionary = ModInstall.room_status(doc)
	var ok_btn := _install_dlg.get_ok_button()
	ok_btn.disabled = ModInstall.dll_source_path() == "" or not bool(st.get("can_install", false))
	ok_btn.tooltip_text = str(st.get("reason", ""))
	_install_dlg.reset_size()
	_install_dlg.popup_centered()


func _on_install_confirmed() -> void:
	var dirs: Array[String] = []
	var names: Array[String] = []
	for cb in _install_checks:
		if cb.button_pressed:
			dirs.append(str(cb.get_meta("mods_dir")))
	for h in ModInstall.discover_hosts():
		if dirs.has(str(h.mods_dir)):
			names.append(str(h.get("name", h.label)))
	if dirs.is_empty():
		toast("Tick at least one game to install into.", "warn", 3200)
		return
	var res := ModInstall.install_to(dirs, _install_assets.text.strip_edges())
	_installed_cache = -1
	if not res.installed.is_empty():
		var rec: Array = doc.editor_settings.get("installed_hosts", [])
		for d in res.installed:
			if not rec.has(str(d)):
				rec.append(str(d))
		doc.editor_settings["installed_hosts"] = rec
		doc.save_editor_settings()
	_queue_publish_status()
	if res.ok:
		toast_actions("[b]Installed[/b] into %s\nStart the game and walk to the building's spot." % ", ".join(names), "ok", 9000)
	else:
		var msgs: Array = res.installed + res.errors
		toast_actions("[b]Install finished with problems[/b]\n%s" % "\n".join(msgs), "err", 0)


func _on_files_dropped(files: PackedStringArray) -> void:
	if files.is_empty():
		return
	var path := files[0]
	var drop_at: Variant = null
	var mpos := view3d.get_local_mouse_position() if ed.mode == "3d" else plan.get_local_mouse_position()
	var rect := Rect2(Vector2.ZERO, view3d.size if ed.mode == "3d" else plan.size)
	if rect.has_point(mpos):
		drop_at = view3d.surface_at(mpos) if ed.mode == "3d" else plan.to_world(mpos)
	library.import_glb(path, drop_at)


# ================================================================ earlier versions (.history)
func _open_versions() -> void:
	ed.save(false)
	var m := _versions_menu
	m.clear()
	_versions = doc.history_files("layout.json").slice(0, 20)
	if _versions.is_empty():
		m.add_item("No earlier versions yet (one is kept each minute you edit)", -1)
		m.set_item_disabled(0, true)
	else:
		m.add_item("Go back to the version from...", -1)
		m.set_item_disabled(0, true)
		for k in _versions.size():
			m.add_item(RoomDoc.history_label(_versions[k]), k)
	# No separator here: the custom popup draws it as a blank row, which reads as a dead item.
	m.add_item("Open the backups folder", 1000)
	var r := _status_lbl.get_global_rect()
	_popup_menu_at(m, Vector2(r.position.x - 20, r.end.y + 10), 280)


func _on_version_pick(id: int) -> void:
	if id == 1000:
		var hd := doc.work.path_join(".history")
		DirAccess.make_dir_recursive_absolute(hd)
		OS.shell_open(ProjectSettings.globalize_path(hd))
		return
	if id < 0 or id >= _versions.size():
		return
	var f: String = _versions[id]
	var data = RoomDoc.read_json(doc.work.path_join(".history").path_join(f), null)
	if typeof(data) != TYPE_DICTIONARY or typeof(data.get("edits")) != TYPE_DICTIONARY:
		toast("That backup can't be read.", "err", 4000)
		return
	var keep := {}
	var dropped := 0
	for k in data.edits:
		if int(k) >= 0 and int(k) < doc.n:
			keep[k] = data.edits[k]
		else:
			dropped += 1
	ed.begin("Back to %s" % RoomDoc.history_label(f))
	ed._restore(JSON.stringify(keep))
	ed.select([])
	_upd_undo()
	toast_actions("Back to the version from %s.%s" % [RoomDoc.history_label(f),
		"" if dropped == 0 else " %d changes were for an earlier shape and were left out." % dropped], "ok", 6000,
		[["Undo", func(): ed.undo(); _upd_undo()]])


# ================================================================ live game link
func _live_attach() -> void:
	var L := LiveLink.inst
	if L == null:
		_live_btn.visible = false
		return
	L.state_changed.connect(_live_refresh)
	L.sync_done.connect(_on_live_sync)
	ed.slots_changed.connect(func(_l): L.request_sync())
	L.follow(doc)
	_live_refresh()


func _live_detach() -> void:
	var L := LiveLink.inst
	if L == null:
		return
	if L.state_changed.is_connected(_live_refresh):
		L.state_changed.disconnect(_live_refresh)
	if L.sync_done.is_connected(_on_live_sync):
		L.sync_done.disconnect(_on_live_sync)


func live_ok() -> bool:
	return LiveLink.inst != null and LiveLink.inst.is_live()


func _building_uses_exterior_kit() -> bool:
	if doc == null:
		return false
	for i in doc.n:
		var m := str(doc.state(i).model)
		if m.begins_with("kit_bld_sk_") or m.begins_with("kit_x_"):
			return true
	return false


func _exterior_kit_installed() -> bool:
	var L := LiveLink.inst
	if L != null and L.has_method("missing_models"):
		for m in L.missing_models():
			var ms := str(m)
			if ms.begins_with("kit_bld_sk_") or ms.begins_with("kit_x_"):
				return false
	var manifest_path := ProjectSettings.globalize_path("res://").path_join("../pack/pack_manifest.json").simplify_path()
	if not FileAccess.file_exists(manifest_path):
		return false
	var txt := FileAccess.get_file_as_string(manifest_path)
	var parsed: Variant = JSON.parse_string(txt)
	if not (parsed is Dictionary):
		return false
	var models: Array = (parsed as Dictionary).get("models", [])
	for entry in models:
		if entry is Dictionary:
			var nm := str((entry as Dictionary).get("name", ""))
			if nm.begins_with("kit_bld_sk_") or nm.begins_with("kit_x_"):
				return true
	return false


func _live_refresh() -> void:
	var L := LiveLink.inst
	if L == null or _live_btn == null:
		return
	var col := UITheme.TEXT3
	var t := "Game link off"
	var speak := false   # words only when the link needs a look; otherwise a quiet icon
	match L.state:
		"waiting":
			col = UITheme.TEXT3
			t = "Game not running"
			speak = true
		"live":
			col = UITheme.OK if L.enabled else Color("f5b041")
			t = ("Live in game" if doc.kind in ["building", "sky"] else "Game connected") if L.enabled else "Live paused"
			speak = true
	if _building_uses_exterior_kit() and not _exterior_kit_installed():
		col = Color("f5b041")
		t = "Exterior kit: install once (one restart)"
		speak = true
	_live_btn.text = ("Install kit" if t.begins_with("Exterior kit") else t) if speak else ""
	_live_btn.icon = Icons.tex("gamepad", 18, col if speak else UITheme.TEXT3)
	_live_btn.add_theme_color_override("font_color", col.lerp(UITheme.TEXT, 0.35))
	_live_btn.tooltip_text = "%s\n%s\nClick for in-game actions." % [t, L.text]
	if building and building.has_method("live_changed"):
		building.live_changed()


func _on_live_sync(t: String, kind: String) -> void:
	_live_refresh()
	if t == "" or t == _live_said:
		return
	_live_said = t
	toast(t, kind, 6000 if kind == "warn" else 2500)


func _open_live_menu() -> void:
	var L := LiveLink.inst
	if L == null:
		return
	var m := _live_menu
	m.clear()
	var live := L.is_live()
	var bld := doc.kind == "building"
	var placed: bool = RoomBuild.frame(doc).placed
	m.add_item("Take me to the building", 0)
	m.set_item_disabled(m.get_item_index(0), not (live and placed and doc.kind in ["building", "sky"]))
	if bld:
		m.add_item("Put the building where I'm standing", 1)
		m.set_item_disabled(m.get_item_index(1), not (live and L.have_player))
	m.add_item("Send the room to the game again", 2)
	m.set_item_disabled(m.get_item_index(2), not live or not (doc.kind in ["building", "sky"]))
	m.add_item("Drop selected props to the ground", 6)
	m.set_item_disabled(m.get_item_index(6), not live or ed.movable_sel().is_empty())
	m.set_item_tooltip(m.get_item_index(6), "Sits them on the game's real terrain (outside props) and saves that height")
	m.add_separator()
	m.add_check_item("Live updates", 3)
	m.set_item_checked(m.get_item_index(3), L.enabled)
	m.add_check_item("Keep this window on top of the game", 4)
	m.set_item_checked(m.get_item_index(4), get_window().always_on_top)
	m.add_separator()
	m.add_item("How live editing works", 5)
	var r := _live_btn.get_global_rect()
	_popup_menu_at(m, Vector2(r.position.x, r.end.y + 6), 300)


func _on_live_menu(id: int) -> void:
	var L := LiveLink.inst
	match id:
		0:
			live_go_inside()
		1:
			live_place_here()
		2:
			L.retry_missing()
			toast("Sending the room to the game...", "", 2000)
		3:
			L.set_enabled(not L.enabled)
		4:
			get_window().always_on_top = not get_window().always_on_top
		6:
			live_drop_to_ground()
		5:
			toast_actions("[b]Editing live[/b]\nWith the game running, every change you make here shows up in game a moment later: " +
				"props, the building's shape and its location. No restart.\n" +
				"[color=#9aa1ad]A restart is needed only once after Build & install brings new models into the game " +
				"(an imported model, or the building's wall pieces the first time).[/color]", "", 0)


## Selected props onto the game's real ground (the editor's own ground is flat), saved as one undo step.
func live_drop_to_ground() -> void:
	var L := LiveLink.inst
	var slots := ed.movable_sel()
	if L == null or slots.is_empty():
		return
	var why := L.drop_to_ground(slots, func(heights: Dictionary) -> void:
		if heights.is_empty():
			toast("The game didn't report a ground height. Try again closer to the building.", "warn", 4000)
			return
		var oz := float(RoomBuild.frame(doc).origin[2])
		ed.begin("Drop to ground")
		for s in heights:
			var p: Array = doc.state(s).position
			doc.set_edit(s, {"position": [p[0], p[1], snappedf(float(heights[s]) - oz, 0.001)]})
			ed.refresh(s)
		ed.after_edit(heights.keys())
		_upd_undo()
		toast_actions("%d prop%s set on the ground." % [heights.size(), "" if heights.size() == 1 else "s"], "ok", 4000,
			[["Undo", func(): ed.undo(); _upd_undo()]]))
	if why != "":
		toast(why, "warn", 3600)


func live_go_inside() -> void:
	var L := LiveLink.inst
	if L == null or not L.is_live():
		toast("Start the game first: the editor connects by itself.", "warn", 3200)
		return
	var why := L.go_inside()
	if why != "":
		toast(why, "warn", 3200)
	else:
		toast("Taking you to the front door...", "", 2200)


func live_place_here() -> void:
	var L := LiveLink.inst
	if L == null or not L.is_live() or not L.have_player:
		toast("Start the game first: the editor connects by itself.", "warn", 3200)
		return
	var a = L.anchor_at_player()
	if a == null:
		return
	if building._save_entrance(a, null):
		L.request_sync()
		_queue_publish_status()
		toast("Placed where you stand, front door at your feet.", "ok", 3000)


## Move the building's spot by steps in its own frame: forward/right metres, up metres, turn degrees.
func live_nudge(fwd: float, right: float, up: float, turn: float) -> void:
	var fr := RoomBuild.frame(doc)
	if not fr.placed:
		toast("Set the location first.", "warn", 2600)
		return
	var o: Array = fr.origin
	var r := deg_to_rad(float(fr.yaw_deg))
	var f := Vector2(-sin(r), cos(r))
	var rt := Vector2(cos(r), sin(r))
	var p := Vector2(o[0], o[1]) + f * fwd + rt * right
	if building._save_entrance({"origin": [snappedf(p.x, 0.001), snappedf(p.y, 0.001), snappedf(float(o[2]) + up, 0.001)],
			"yaw_deg": fposmod(float(fr.yaw_deg) + turn, 360.0)}, null, true):
		if LiveLink.inst:
			LiveLink.inst.request_sync()


# ================================================================ keyboard shortcuts
func _input(ev: InputEvent) -> void:
	if not visible or ed == null:
		return
	if ev is InputEventKey:
		var ke := ev as InputEventKey
		if _palette and _palette.visible:
			if ke.pressed and _palette_key(ke):
				get_viewport().set_input_as_handled()
			return
		if ke.pressed and not ke.echo and ke.keycode == KEY_K and (ke.ctrl_pressed or ke.meta_pressed):
			open_palette()
			get_viewport().set_input_as_handled()
			return
		if shape_ed and shape_ed.visible:
			if ke.pressed and not ke.echo and (_help_modal.visible or ke.keycode == KEY_QUESTION or (ke.keycode == KEY_SLASH and ke.shift_pressed)):
				if _help_modal.visible:
					if ke.keycode in [KEY_ESCAPE, KEY_QUESTION, KEY_SLASH]:
						_toggle_help(false)
				else:
					_toggle_help(true)
				get_viewport().set_input_as_handled()
				return
			var fo := get_viewport().gui_get_focus_owner()
			if not (fo is LineEdit or fo is TextEdit) and shape_ed.handle_key(ke):
				get_viewport().set_input_as_handled()
			return
		if ke.keycode == KEY_SPACE:
			plan.space = ke.pressed
		if not ke.pressed or ke.echo:
			return
		var focus := get_viewport().gui_get_focus_owner()
		if focus is LineEdit or focus is TextEdit or focus is SpinBox:
			if ke.keycode == KEY_ESCAPE:
				focus.release_focus()
				get_viewport().set_input_as_handled()
			return
		if _handle_key(ke):
			get_viewport().set_input_as_handled()


func _handle_key(ke: InputEventKey) -> bool:
	var ctrl := ke.ctrl_pressed or ke.meta_pressed
	var base_step := ed.snap_step if move_mode == "grid" else (0.01 if move_mode == "precision" else 0.10)
	var step := 0.05 if ke.alt_pressed else (1.0 if ke.shift_pressed else base_step)
	if _help_modal.visible:
		if ke.keycode == KEY_ESCAPE or ke.keycode == KEY_QUESTION or (ke.keycode == KEY_SLASH and ke.shift_pressed):
			_toggle_help(false)
			return true
		return false
	# Right mouse held in 3D = fly mode: the view owns W A S D Q E.
	if ed.mode == "3d" and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT) and not ctrl:
		return false
	if ke.keycode == KEY_TAB:
		set_view("plan" if ed.mode == "3d" else "3d")
		return true
	if not ke.alt_pressed and ke.keycode >= KEY_1 and ke.keycode <= KEY_4:
		var index := ke.keycode - KEY_1
		if ctrl and not ke.shift_pressed:
			_save_viewpoint(index)
			return true
		if not ctrl and ke.shift_pressed:
			_recall_viewpoint(index)
			return true
	if ctrl:
		match ke.keycode:
			KEY_Z:
				if ke.shift_pressed:
					_do_redo()
				else:
					_do_undo()
				return true
			KEY_Y:
				_do_redo()
				return true
			KEY_S:
				if ed.save(true):
					toast("Saved.", "ok", 1400)
				return true
			KEY_K:
				open_palette()
				return true
			KEY_D:
				ed.duplicate_sel()
				return true
			KEY_F:
				_filter.grab_focus()
				_filter.select_all()
				return true
			KEY_A:
				ed.select_all()
				return true
			KEY_C:
				if ke.shift_pressed and ed.has_method("copy_transform"):
					ed.copy_transform()
					return true
				if not ke.shift_pressed:
					if not _wall_targets.is_empty():
						copy_exterior_style()
					else:
						ed.clip_copy(false)
					return true
			KEY_X:
				if not ke.shift_pressed and _wall_targets.is_empty():
					ed.clip_copy(true)
					return true
			KEY_V:
				if ke.shift_pressed and ed.has_method("paste_transform"):
					ed.paste_transform()
					return true
				if not ke.shift_pressed:
					if not _wall_targets.is_empty():
						paste_exterior_style()
					else:
						ed.clip_paste(null)
					return true
			KEY_G:
				if ke.shift_pressed:
					ed.ungroup_sel()
				else:
					ed.group_sel()
				return true
			KEY_L:
				if ke.shift_pressed:
					ed.unlock_sel()
				else:
					ed.lock_sel()
				return true
		return false
	match ke.keycode:
		KEY_C:
			if not ke.alt_pressed and not ke.shift_pressed:
				_cycle_move_mode()
				return true
		KEY_W:
			_set_gizmo("translate")
			return true
		KEY_E:
			_set_gizmo("rotate")
			return true
		KEY_L:
			if mode_name == "props" and not ctrl and not ke.alt_pressed and not ke.shift_pressed:
				set_wall_tool(not (wall_tool and wall_tool.active))
				return true
		KEY_ENTER, KEY_KP_ENTER:
			if wall_tool and wall_tool.active:
				_finish_wall_tool()
				return true
		KEY_BACKSPACE:
			if wall_tool and wall_tool.active:
				wall_tool.pop_point()
				_refresh_wall_views()
				return true
			if ed.has_method("delete_sel"):
				ed.delete_sel()
			else:
				ed.hide_sel()
			return true
		KEY_R:
			if (view3d.is_placing() if ed.mode == "3d" else plan.is_placing()):
				return false
			ed.rotate_sel(-PI / 2.0 if ke.shift_pressed else PI / 2.0)
			return true
		KEY_BRACKETLEFT:
			ed.rotate_sel(PI / 12.0)
			return true
		KEY_BRACKETRIGHT:
			ed.rotate_sel(-PI / 12.0)
			return true
		KEY_M:
			if mode_name != "props" or ke.shift_pressed or ke.alt_pressed:
				return false
			set_view("plan")
			plan.begin_measure()
			toast("Click two points to measure. Hold Alt for free endpoints. Esc exits.", "", 3200)
			return true
		KEY_I:
			if mode_name != "props" or ke.alt_pressed or ke.shift_pressed:
				return false
			var active_view = view3d if ed.mode == "3d" else plan
			if ed.mode == "plan":
				plan.cancel_plan_tool()
			active_view.set_eyedropper(not active_view.sampling_prop)
			if active_view.sampling_prop:
				toast("Click a prop to sample it. Click again to place copies. Esc cancels.", "", 4200)
			return true
		KEY_G:
			ed.drop_sel()
			return true
		KEY_F:
			if not ed.sel.is_empty():
				if ed.mode == "3d":
					view3d.focus(ed.sel)
				else:
					plan.focus(ed.sel)
			return true
		KEY_T:
			if ed.mode == "3d":
				view3d.top_view()
			return true
		KEY_U:
			if doc.kind == "building":
				set_roof(not ed.show_roof)
			return true
		KEY_H:
			if ke.alt_pressed:
				if ed.has_method("show_all_view_hidden"):
					ed.show_all_view_hidden()
			elif ed.has_method("view_hide_sel"):
				ed.view_hide_sel()
			else:
				ed.hide_sel()
			return true
		KEY_DELETE:
			if ed.has_method("delete_sel"):
				ed.delete_sel()
			else:
				ed.hide_sel()
			return true
		KEY_HOME:
			_frame_active()
			return true
		KEY_ESCAPE:
			if _cancel_target_placement():
				return true
			if not _wall_targets.is_empty():
				_clear_wall_selection()
				_show_selection_inspector()
				return true
			if _stripe_active:
				_stripe_active = false
				_stripe_start = null
				view3d.clear_ext_outlines()
				toast("Paint stripe cancelled.", "", 2000)
				return true
			if wall_tool and wall_tool.active:
				set_wall_tool(false)
				return true
			if ed.mode == "plan" and plan.cancel_plan_tool():
				return true
			var active_view = view3d if ed.mode == "3d" else plan
			if active_view.sampling_prop or active_view.is_placing():
				active_view.cancel_place_ghost()
				return true
			if not gen.preview.is_empty():
				gen.clear()
			else:
				ed.select([])
			return true
		KEY_SLASH:
			if ke.shift_pressed:
				_toggle_help(true)
			elif ed.has_method("isolate_sel"):
				ed.isolate_sel()
			return true
		KEY_QUESTION:
			_toggle_help(true)
			return true
		KEY_PAGEUP, KEY_PAGEDOWN:
			var direction := 1 if ke.keycode == KEY_PAGEUP else -1
			if ke.shift_pressed or ke.alt_pressed or doc.kind != "building":
				if ed.sel.is_empty():
					toast("Select props first, then Shift+PgUp / PgDn raises or lowers them.", "", 2400)
				ed.nudge(Vector3(0, 0, step * direction))
			elif floor_count() < 2:
				toast("This building has one floor. Add one with \"+ Add floor\" at the left.", "", 2600)
			else:
				_select_floor(clampi(ed.active_floor + direction, 0, _level_select.item_count - 1))
				_sync_levels()
			return true
		KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN:
			if ed.sel.is_empty():
				return false
			var axes := _screen_axes()
			var v := Vector2.ZERO
			if ke.keycode == KEY_RIGHT:
				v = axes[0]
			elif ke.keycode == KEY_LEFT:
				v = -axes[0]
			elif ke.keycode == KEY_UP:
				v = axes[1]
			elif ke.keycode == KEY_DOWN:
				v = -axes[1]
			ed.nudge(Vector3(v.x * step, v.y * step, 0.0))
			return true
	return false


func _screen_axes() -> Array[Vector2]:
	if ed.mode != "3d":
		return [Vector2(1, 0), Vector2(0, 1)]
	var f_world := -view3d.cam.global_transform.basis.z
	var f_int := (view3d.world_root.transform.basis.inverse() * f_world)
	var flat := Vector2(f_int.x, f_int.y)
	if flat.length() < 1e-4:
		flat = Vector2(0, 1)
	else:
		flat = flat.normalized()
	var fw := Vector2(signf(flat.x), 0.0) if absf(flat.x) > absf(flat.y) else Vector2(0.0, signf(flat.y))
	var rt := Vector2(fw.y, -fw.x)
	return [rt, fw]


# ---------------------------------------------------------------- exterior 3D tools
func _ensure_ext_dict() -> Dictionary:
	if not doc.source.has("exterior") or not (doc.source["exterior"] is Dictionary):
		doc.source["exterior"] = {}
	return doc.source["exterior"] as Dictionary


func _ensure_seg_cfg(ext: Dictionary, sk: String) -> Dictionary:
	if not ext.has("segments") or not (ext["segments"] is Dictionary):
		ext["segments"] = {}
	var segs_d: Dictionary = ext["segments"]
	if not segs_d.has(sk) or not (segs_d[sk] is Dictionary):
		segs_d[sk] = {}
	return segs_d[sk] as Dictionary


func _commit_exterior_edit(label: String, mutator: Callable) -> void:
	ed.begin(label)
	mutator.call()
	var res := Exterior.apply(doc, false)
	view3d.sync_exterior_slots()
	var changed: Array = res.get("changed_slots", [])
	for idx in changed:
		var si := int(idx)
		if si >= 0 and si < ed.objs.size():
			ed.refresh(si)
	doc.save_source()
	doc.save_layout()
	ed.after_edit(changed)
	if LiveLink.inst:
		LiveLink.inst.request_sync()
	if ext_panel:
		ext_panel.refresh_state()


func _pick_ext_segment(pos: Vector2, exact := false, known_hit: Dictionary = {}) -> Dictionary:
	var hit := known_hit if not known_hit.is_empty() else view3d.pick(pos, true)
	if hit.is_empty():
		return {}
	var slot := int(hit.get("slot", -1))
	var segs := Exterior.segments(doc)
	for seg in segs:
		if int(seg.slot) == slot:
			return {"seg": seg, "hit": hit}
	var ext_slots: Dictionary = doc.source.get("exterior_slots", {})
	var key_hit := ""
	for k in ext_slots:
		if int(ext_slots[k]) == slot:
			key_hit = str(k)
			break
	if key_hit != "":
		for seg in segs:
			if key_hit.contains(str(seg.segkey)):
				return {"seg": seg, "hit": hit}
	if exact:
		return {}
	var hp: Vector3 = view3d.to_interior(hit.point)
	var best_seg := {}
	var best_d := 2.5
	for seg in segs:
		var sp: Vector3 = seg.pos
		if absf(sp.z - hp.z) > 3.5:
			continue
		var d := Vector2(sp.x, sp.y).distance_to(Vector2(hp.x, hp.y))
		if d < best_d:
			best_d = d
			best_seg = seg
	if not best_seg.is_empty():
		return {"seg": best_seg, "hit": hit}
	return {}


func _resolve_ext_targets(seg: Dictionary, shift: bool, ctrl: bool) -> Array[Dictionary]:
	var segs := Exterior.segments(doc)
	var out: Array[Dictionary] = []
	if shift and ctrl:
		return segs
	if ctrl:
		for s in segs:
			if int(s.floor) == int(seg.floor):
				out.append(s)
		return out
	if shift:
		var p0 := Vector2(seg.pos.x, seg.pos.y)
		var n0: Vector2 = seg.normal
		var d0 := deg_to_rad(float(seg.dir_deg))
		for s in segs:
			if int(s.floor) != int(seg.floor):
				continue
			if absf(angle_difference(deg_to_rad(float(s.dir_deg)), d0)) > 0.15:
				continue
			var p1 := Vector2(s.pos.x, s.pos.y)
			if absf((p1 - p0).dot(n0)) < 0.35:
				out.append(s)
		return out
	# A plain click takes the whole named wall, like the Outliner; Alt picks one part.
	if Input.is_key_pressed(KEY_ALT):
		out.append(seg)
		return out
	return _side_segs(seg)


## Every segment of the named wall (Front wall, Left wall…) that seg belongs to.
func _side_segs(seg: Dictionary) -> Array[Dictionary]:
	var floor_segs: Array[Dictionary] = []
	for s in Exterior.segments(doc):
		if int(s.floor) == int(seg.floor):
			floor_segs.append(s)
	var out: Array[Dictionary] = []
	for side in _wall_sides(floor_segs):
		if str(seg.segkey) in side.segkeys:
			for s in floor_segs:
				if str(s.segkey) in side.segkeys:
					out.append(s)
			return out
	out.append(seg)
	return out


## Walls a facade drop on seg changes: the whole selection when seg is in it,
## otherwise seg's whole named wall. Alt limits it to the part under the cursor.
func _drop_wall_targets(seg: Dictionary) -> Array[Dictionary]:
	if Input.is_key_pressed(KEY_ALT):
		var one: Array[Dictionary] = [seg]
		return one
	var current := wall_targets()
	for s in current:
		if str(s.segkey) == str(seg.segkey):
			return current
	return _side_segs(seg)


## Walls a window/door/balcony drop changes: just the wall piece under the cursor, or every
## selected wall piece when several walls were Ctrl+clicked and this one is among them.
func _drop_single_targets(seg: Dictionary) -> Array[Dictionary]:
	var current := wall_targets()
	var sides := {}
	var inside := false
	for s in current:
		sides[wall_name_of(s)] = true
		if str(s.segkey) == str(seg.segkey):
			inside = true
	if inside and sides.size() > 1:
		return current
	var one: Array[Dictionary] = [seg]
	return one


## Where along the wall piece (metres from its middle) a drop at `p` lands, snapped to 0.5 m
## and kept inside the piece so the window fits.
func _drop_offset(seg: Dictionary, p: Vector2, code: String) -> float:
	var bw: float = {"par": 2.0, "bnd": 2.0, "shp": 2.0, "dor": 2.0, "gar": 4.0}.get(code, 1.0)
	var seg_len := float(seg.length)
	bw = minf(bw, seg_len)
	var tan_v: Vector2 = seg.tangent
	var off := (p - Vector2(seg.pos.x, seg.pos.y)).dot(tan_v)
	var lim := maxf(0.0, seg_len * 0.5 - bw * 0.5)
	return clampf(snappedf(off, 0.5), -lim, lim)


func _seg_slots(seg: Dictionary) -> Array[int]:
	var out: Array[int] = []
	var s_idx := int(seg.slot)
	if s_idx >= 0 and s_idx < ed.objs.size() and ed.objs[s_idx].visible:
		out.append(s_idx)
	var sk := str(seg.segkey)
	var ext_slots: Dictionary = doc.source.get("exterior_slots", {})
	for k in ext_slots:
		if str(k).contains(sk):
			var idx := int(ext_slots[k])
			if idx >= 0 and idx < ed.objs.size() and ed.objs[idx].visible and not (idx in out):
				out.append(idx)
	return out


func _validate_ext_target(tool_key: String, seg: Dictionary, part: Dictionary = {}) -> String:
	if ext_panel == null:
		return ""
	match tool_key:
		"windows":
			if part.is_empty() and ext_panel.win_clear:
				return ""
			var see_through := bool(part.get("see_through", ext_panel.win_real))
			var style := str(part.get("code", ext_panel.win_type))
			if see_through:
				if bool(seg.is_diag):
					return "Diagonal walls support solid windows."
				if style == "shp":
					if int(seg.floor) > 0:
						return "Storefronts are ground floor only."
					if float(seg.length) < 2.0:
						return "A storefront needs a 2 m or 4 m wall."
				elif style in ["ctw", "diner", "brut", "loft", "cafe", "trop"]:
					if float(seg.length) < 1.9:
						return "This style needs a 2 m or 4 m wall."
				elif style == "whs":
					if int(seg.floor) > 0 or float(seg.length) < 3.5:
						return "A warehouse bay needs a 4 m ground-floor wall."
				elif bool(seg.is_front_door):
					return "Cannot place a window on the front door wall."
				if float(seg.length) < 1.0:
					return "Walls shorter than 1 m support solid windows."
				if style in ["dor", "gar"] and float(seg.length) < 2.0:
					return "Doors and garage bays need at least a 2 m wall."
			else:
				if style in ["dor", "gar"]:
					return "Doors and garages require the see-through option."
		"styles", "arch3", "arch4", "arch5":
			var styles := [[tool_key, str(part.code)]] if tool_key != "styles" else _panel_styles()
			if tool_key == "styles" and (ext_panel.style_clear or styles.is_empty()):
				return "" if not styles.is_empty() else "Pick a building style first."
			if bool(seg.is_diag):
				return "Building styles go on straight walls."
			for st in styles:
				if not Exterior.style_fits(style_model(st[0], st[1]), float(seg.length)):
					return "This style needs a 4 m wall piece."
		"balconies":
			if ext_panel.balc_clear:
				return ""
			if ext_panel.balc_mode == "balcony" and int(seg.floor) == 0:
				return "Balconies require an upper floor (use Porch on ground floor)."
			if ext_panel.balc_mode == "porch" and int(seg.floor) > 0:
				return "Porches are ground-floor only."
			if ext_panel.balc_mode == "fire_escape" and int(seg.floor) == 0:
				return "Fire escapes attach to upper-floor walls."
	return ""


var _sign_preview_key := ""


## Where a sign sits on a rooftop sign frame: {origin (interior), yaw (degrees, like wall yaw)}.
func _frame_sign_anchor(slot: int) -> Dictionary:
	var fpos := ed.objs[slot].position
	var fyaw := rad_to_deg(ed.yaw_of(slot))   # yaw_of is radians; signs take degrees
	var nrm := Vector2(sin(deg_to_rad(fyaw)), -cos(deg_to_rad(fyaw)))
	return {"origin": Vector3(fpos.x + nrm.x * 0.06, fpos.y + nrm.y * 0.06, fpos.z + 0.8), "yaw": fyaw}


## Ghost letters on the frame, laid out exactly as placement will lay them out.
func _show_sign_preview(slot: int, origin: Vector3, yaw_deg: float) -> void:
	var txt := ext_panel.sign_text.strip_edges()
	var key := "%d|%s|%s|%s|%s|%s|%s" % [slot, txt, ext_panel.sign_font, ext_panel.sign_style, ext_panel.sign_size, ext_panel.sign_color, origin]
	if key == _sign_preview_key:
		return
	_sign_preview_key = key
	var list := []
	if txt != "":
		var yr := deg_to_rad(yaw_deg)
		var tan_v := Vector2(cos(yr), sin(yr))
		for it in BuildKitLetters.layout_sign(txt, ext_panel.sign_font, ext_panel.sign_style, ext_panel.sign_size, ext_panel.sign_color):
			var lx := float(it["local_x"])
			list.append({"model": str(it["model"]), "x": origin.x + tan_v.x * lx, "y": origin.y + tan_v.y * lx, "z": origin.z, "yaw": yr})
	view3d.set_ghosts(list)


func _clear_sign_preview() -> void:
	if _sign_preview_key != "":
		_sign_preview_key = ""
		view3d.clear_ghosts()


func _viewport_ext_tool() -> String:
	if mode_name == "props" and ext_panel:
		if ext_panel.sign_placing:
			return "signs"
		if ext_panel.roof_action == "hatch":
			return "roof"
	return mode_name


func _on_ext_move(pos: Vector2, _mm: InputEventMouseMotion) -> bool:
	if _stripe_active:
		return _handle_stripe_move(pos)
	var tool := _viewport_ext_tool()
	if tool != "signs":
		_clear_sign_preview()
	if tool not in ["roof", "signs"] or ext_panel == null:
		return false
	if tool == "signs":
		var hit := view3d.pick(pos, true)
		var slot := int(hit.get("slot", -1))
		if slot >= 0:
			var mdl := str(doc.state(slot).model)
			if mdl.begins_with("kit_x_rsf_"):
				view3d.set_ext_outlines({slot: "ghost"})
				var anchor := _frame_sign_anchor(slot)
				_show_sign_preview(slot, anchor.origin, float(anchor.yaw))
				_show_tip("Click to place sign on this frame: \"%s\" · facing %d°" % [ext_panel.sign_text, roundi(fposmod(float(anchor.yaw), 360.0))], pos)
				return true
			if not _pick_ext_segment(pos).is_empty():
				_clear_sign_preview()
				view3d.set_ext_outlines({slot: "ghost"})
				_show_tip("Click to place sign: \"%s\"" % ext_panel.sign_text, pos)
				return true
		_clear_sign_preview()
		view3d.clear_ext_outlines()
		_show_tip("Hover a wall face or rooftop sign frame", pos)
		return true
	if tool == "roof" and ext_panel.roof_action == "hatch":
		var rhit := view3d.pick(pos, true)
		var rslot := int(rhit.get("slot", -1))
		if rslot >= 0 and Editor.is_roof(str(doc.state(rslot).model)):
			view3d.set_ext_outlines({rslot: "ghost"})
			_show_tip("Click to place roof hatch here", pos)
		else:
			view3d.clear_ext_outlines()
			_show_tip("Hover a flat roof panel to place hatch", pos)
		return true
	return false

func _on_ext_click(pos: Vector2, mb: InputEventMouseButton) -> bool:
	if _stripe_active:
		return _handle_stripe_click(pos)
	if _viewport_ext_tool() == "props" and doc.kind == "building":
		if view3d._gizmo_hit(pos, View3D.G_PRESS_PX) >= 0:
			return false
		var hit := view3d.pick(pos)
		if not hit.is_empty():
			var wall := _pick_ext_segment(pos, true, hit)
			if not wall.is_empty():
				_select_wall(wall.seg, mb.shift_pressed, mb.ctrl_pressed)
				return true
		if not _wall_targets.is_empty():
			_clear_wall_selection()
			_show_selection_inspector()
		if not hit.is_empty() and Editor.is_roof(str(doc.state(int(hit.slot)).model)):
			_show_building_section("roof")
			return true
		if hit.is_empty():
			# A click that landed on the building but found nothing to pick: say so instead of
			# silently doing nothing (testers clicked the same wall 27 times).
			var surf = view3d.surface_at(pos)
			if surf != null and ed.floor_allows_anchor(surf.x, surf.y):
				toast("No wall there. Click a wall's face, or press Tab and click its outline in Plan.", "", 3200)
		return false
	var tool := _viewport_ext_tool()
	if tool not in ["roof", "signs"] or ext_panel == null:
		return false
	if tool == "signs":
		var hit := view3d.pick(pos, true)
		var slot := int(hit.get("slot", -1))
		if slot < 0:
			return true
		var mdl := str(doc.state(slot).model)
		if mdl.begins_with("kit_x_rsf_"):
			var anchor := _frame_sign_anchor(slot)
			_clear_sign_preview()
			_place_or_update_sign(anchor.origin, float(anchor.yaw), [], "")
			ext_panel.cancel_placement()
			view3d.clear_ext_outlines()
			ext_panel.refresh_state()
			return true
		var picked_s := _pick_ext_segment(pos)
		if not picked_s.is_empty():
			var seg: Dictionary = picked_s.seg
			var hp: Vector3 = view3d.to_interior(picked_s.hit.point)
			var nrm_s: Vector2 = seg.normal
			var origin := Vector3(hp.x + nrm_s.x * 0.04, hp.y + nrm_s.y * 0.04, hp.z)
			_place_or_update_sign(origin, float(seg.yaw), [], "")
			ext_panel.cancel_placement()
			view3d.clear_ext_outlines()
			ext_panel.refresh_state()
			return true
		return true

	if tool == "roof" and ext_panel.roof_action == "hatch":
		var rhit := view3d.pick(pos, true)
		var rslot := int(rhit.get("slot", -1))
		if rslot >= 0 and Editor.is_roof(str(doc.state(rslot).model)):
			var rp: Vector3 = ed.objs[rslot].position
			apply_roof_field("hatch", {"pos": [rp.x, rp.y]})
			ext_panel.cancel_placement()
			view3d.clear_ext_outlines()
		return true
	return false

func _select_wall_side(segkeys: Array, toggle := false) -> void:
	var picked: Array[Dictionary] = []
	for seg in Exterior.segments(doc):
		if str(seg.segkey) in segkeys:
			picked.append(seg)
	if picked.is_empty():
		return
	if toggle:
		picked = _toggle_walls(picked)
		if picked.is_empty():
			_clear_wall_selection()
			_show_selection_inspector()
			return
	_selecting_wall = true
	ed.select([])
	_selecting_wall = false
	_wall_targets = picked
	_hovered_seg = picked[0]
	_mark_tree_selection()
	_empty_dismissed = true
	_update_empty_card()
	ext_panel.load_wall_selection(picked[0])
	_show_pane("exterior")
	_inspector_title.text = "Inspector"
	ext_panel.inspect_wall()
	_outline_selected_walls()


## Adds the given walls to the wall selection, or takes them out when all are already in it.
func _toggle_walls(walls: Array[Dictionary]) -> Array[Dictionary]:
	var cur := wall_targets()
	var have := {}
	for s in cur:
		have[str(s.segkey)] = true
	var all_in := true
	for s in walls:
		if not have.has(str(s.segkey)):
			all_in = false
	var out: Array[Dictionary] = []
	if all_in:
		var drop := {}
		for s in walls:
			drop[str(s.segkey)] = true
		for s in cur:
			if not drop.has(str(s.segkey)):
				out.append(s)
	else:
		out = cur.duplicate()
		for s in walls:
			if not have.has(str(s.segkey)):
				out.append(s)
	return out


func _select_wall(seg: Dictionary, shift := false, ctrl := false) -> void:
	var picked := _resolve_ext_targets(seg, false, false)
	if shift or ctrl:
		# Ctrl/Shift+click adds that wall to the selection, or takes it out again.
		picked = _toggle_walls(picked)
		if picked.is_empty():
			_clear_wall_selection()
			_show_selection_inspector()
			return
	_selecting_wall = true
	ed.select([])
	_selecting_wall = false
	_wall_targets = picked
	_hovered_seg = seg
	_mark_tree_selection()
	_empty_dismissed = true
	_update_empty_card()
	ext_panel.load_wall_selection(seg)
	_show_pane("exterior")
	_inspector_title.text = "Inspector"
	ext_panel.inspect_wall()
	_outline_selected_walls()


func _outline_selected_walls() -> void:
	# The first selected wall is drawn strongest; other walls of a multi-selection a little lighter.
	var outlines := {}
	var first_side := ""
	for seg in wall_targets():
		var side := wall_name_of(seg)
		if first_side == "":
			first_side = side
		for slot in _seg_slots(seg):
			outlines[slot] = "sel" if side == first_side else "sel2"
	view3d.set_ext_outlines(outlines)


func _clear_wall_selection() -> void:
	if _wall_targets.is_empty():
		return
	_wall_targets.clear()
	_mark_tree_selection()
	_hovered_seg = {}
	view3d.clear_ext_outlines()


func wall_targets() -> Array[Dictionary]:
	var current := Exterior.segments(doc)
	var targets: Array[Dictionary] = []
	for selected in _wall_targets:
		for seg in current:
			if seg.segkey == selected.segkey:
				targets.append(seg)
				break
	return targets


func apply_wall_inspector(tool_key: String) -> void:
	_apply_ext_targets(tool_key, wall_targets())
	_outline_selected_walls()


func _asset_drop_target(at: Vector2, data: Dictionary) -> Dictionary:
	if data.has("facade_part") and str(data.facade_part.section) == "roof":
		_set_status_hint("Drop to add it to the roof · Esc to cancel")
		_show_tip("Add %s to the roof" % data.facade_part.label, at)
		return {"roof": true}
	if data.has("facade_part"):
		_set_status_hint("Drop to apply · Alt: this part only · Esc to cancel")
		var hit := _pick_ext_segment(at, true)
		if hit.is_empty():
			_end_asset_drop_preview()
			return {"error": "Drop onto a wall."}
		var seg: Dictionary = hit.seg
		var part: Dictionary = data.facade_part
		var error := _validate_ext_target("windows" if str(part.section) == "opening" else str(part.section), seg, part)
		var surface := str(part.section) in ["walls", "trims", "arch3", "arch4", "arch5", "opening"]
		var targets := _drop_wall_targets(seg) if surface else _drop_single_targets(seg)
		var at_m := 0.0
		if not surface:
			var hp: Vector3 = view3d.to_interior((hit.hit as Dictionary).get("point", Vector3.ZERO)) if hit.has("hit") and (hit.hit as Dictionary).has("point") else Vector3(seg.pos.x, seg.pos.y, 0.0)
			at_m = _drop_offset(seg, Vector2(hp.x, hp.y), str(part.code))
		var keys := []
		var outline := {}
		for t in targets:
			keys.append(str(t.segkey))
			for slot in _seg_slots(t):
				outline[slot] = "ghost" if error.is_empty() else "refuse"
		_asset_drop_preview = true
		view3d.set_ext_outlines(outline)
		ext_panel.highlight_summary(str(part.section) if error.is_empty() else "")
		var tip := error
		if error.is_empty() and not surface:
			tip = "Place one %s here" % str(part.label).to_lower() if targets.size() <= 1 else "Place %s on %d selected walls" % [str(part.label).to_lower(), targets.size()]
		elif error.is_empty():
			tip = ("Replace finish with %s" if str(part.section) == "walls" else "Apply %s") % part.label
			if Input.is_key_pressed(KEY_ALT):
				tip += " · this part only"
			else:
				var names := {}
				for t in targets:
					names[wall_name_of(t)] = true
				tip += " on %s" % (names.keys()[0] if names.size() == 1 else "%d walls" % names.size())
				tip += " · Alt: this part only"
		_show_tip(tip, at)
		return {"wall": seg, "keys": keys, "error": error, "single": not surface, "at": at_m}
	# Dragging a model always places it, on top of whatever is under the pointer.
	# Swapping a prop's model is the explicit Replace selected action (Library, Inspector).
	_end_asset_drop_preview()
	return {}


func _commit_asset_drop(target: Dictionary, data: Dictionary) -> void:
	_end_asset_drop_preview()
	_show_tip("", Vector2.ZERO)
	if target.has("roof"):
		choose_facade_asset(data.facade_part)
		return
	if target.has("wall") and str(data.facade_part.section) in ["arch3", "arch4", "arch5", "opening"]:
		_select_wall_side(target.get("keys", [str(target.wall.segkey)]))
		choose_facade_asset(data.facade_part)
		return
	if target.has("wall"):
		var part: Dictionary = data.facade_part
		if bool(target.get("single", false)):
			# One drop places one window or door, where it was dropped (no whole-row fill).
			var keys: Array = target.get("keys", [str(target.wall.segkey)])
			var tsegs: Array[Dictionary] = []
			for sg in Exterior.segments(doc):
				if str(sg.segkey) in keys:
					tsegs.append(sg)
			ext_panel.choose_catalog_part(part)
			if str(part.section) == "windows":
				_apply_window_targets(tsegs, true, {str(target.wall.segkey): float(target.get("at", 0.0))})
			else:
				_apply_ext_targets(str(part.section), tsegs, true)
			if tsegs.size() > 1:
				_select_wall_side(keys)
			else:
				_select_wall_side([str(target.wall.segkey)])
			toast("Placed %s%s." % [str(part.label).to_lower(), "" if tsegs.size() <= 1 else " on %d walls" % tsegs.size()], "", 1800)
			_outline_selected_walls()
			return
		_select_wall_side(target.get("keys", [str(target.wall.segkey)]))
		ext_panel.choose_catalog_part(part)
		_apply_ext_targets(str(part.section), wall_targets(), true)
		_outline_selected_walls()


func _end_asset_drop_preview() -> void:
	if _asset_drop_preview:
		_asset_drop_preview = false
		_outline_selected_walls()
		_show_tip("", Vector2.ZERO)
		ext_panel.highlight_summary("")
	_set_status_hint("")


func _apply_ext_targets(tool_key: String, targets: Array[Dictionary], replace_opening := false) -> void:
	var valid_targets: Array[Dictionary] = []
	var first_err := ""
	for tseg in targets:
		var err := _validate_ext_target(tool_key, tseg)
		if err == "":
			valid_targets.append(tseg)
		elif first_err == "":
			first_err = err
	if valid_targets.is_empty():
		if first_err != "":
			toast(first_err, "warn", 3000)
		return

	match tool_key:
		"walls":
			var st := ext_panel.wall_style
			_commit_exterior_edit("Paint Exterior Walls", func():
				var ext := _ensure_ext_dict()
				for tseg in valid_targets:
					var scfg := _ensure_seg_cfg(ext, str(tseg.segkey))
					if st == "":
						scfg.erase("style")
					else:
						scfg["style"] = st)
		"windows":
			_apply_window_targets(valid_targets, replace_opening)
		"trims":
			_apply_trim_targets(valid_targets)
		"balconies":
			_apply_balcony_targets(valid_targets)
		"styles":
			_apply_style_targets(valid_targets)
	return


func _apply_window_targets(targets: Array[Dictionary], replace_opening: bool, at_by_key: Dictionary = {}) -> void:
	if not at_by_key.is_empty() and not ext_panel.win_clear:
		_place_single_windows(targets, at_by_key)
		return
	if ext_panel.win_layout in ["single", "center"] and not ext_panel.win_clear and not targets.is_empty():
		# The default layout places ONE opening per selected wall and keeps the others.
		_place_single_windows(_middle_pieces(targets), {})
		return
	_commit_exterior_edit("Edit Exterior Windows", func():
		var ext := _ensure_ext_dict()
		if ext_panel.win_clear:
			for tseg in targets:
				var scfg := _ensure_seg_cfg(ext, str(tseg.segkey))
				if ext_panel.win_real:
					scfg.erase("bays")
				else:
					scfg.erase("fakes")
			return
		var chosen := targets
		if ext_panel.win_layout == "alt":
			chosen = []
			for i in targets.size():
				if i % 2 == 0:
					chosen.append(targets[i])
		elif ext_panel.win_layout in ["single", "center"] and not targets.is_empty():
			# One per named wall: the middle piece of each selected wall.
			var by_side := {}
			var order := []
			for tseg in targets:
				var nm := wall_name_of(tseg)
				if not by_side.has(nm):
					by_side[nm] = []
					order.append(nm)
				by_side[nm].append(tseg)
			chosen = []
			for nm in order:
				var lst: Array = by_side[nm]
				lst.sort_custom(func(a, b): return Vector2(a.pos.x, a.pos.y).dot(a.tangent) < Vector2(b.pos.x, b.pos.y).dot(b.tangent))
				chosen.append(lst[lst.size() / 2])
		for tseg in chosen:
			var scfg := _ensure_seg_cfg(ext, str(tseg.segkey))
			var seg_len := float(tseg.length)
			if ext_panel.win_type == "shp":
				scfg["bays"] = [_shop_bay(seg_len)]
				scfg.erase("fakes")
				scfg["frame"] = ext_panel.win_frame
				continue
			if ext_panel.win_type == "ctw":
				scfg["bays"] = [{"kind": "ctw", "width": seg_len, "at": 0.0, "glass": ext_panel.ctw_glass, "mullions": ext_panel.ctw_mullions, "pier": ext_panel.ctw_pier, "frame": ext_panel.win_frame}]
				scfg.erase("fakes")
				continue
			if ext_panel.win_type == "whs":
				scfg["bays"] = [{"kind": "whs", "width": seg_len, "at": 0.0, "roll": ext_panel.whs_roll, "clerestory": ext_panel.whs_clerestory, "dock": ext_panel.whs_dock}]
				scfg.erase("fakes")
				continue
			if ext_panel.win_type in ["diner", "brut", "loft", "cafe", "trop"]:
				scfg["bays"] = [{"kind": ext_panel.win_type, "width": seg_len, "at": 0.0, "neon": ext_panel.diner_neon, "style": ext_panel.brut_style, "awning": ext_panel.cafe_awning}]
				scfg.erase("fakes")
				continue
			if ext_panel.win_type == "ctw":
				scfg["bays"] = [{"kind": "ctw", "width": seg_len, "at": 0.0, "glass": ext_panel.ctw_glass, "mullions": ext_panel.ctw_mullions, "pier": ext_panel.ctw_pier, "frame": ext_panel.win_frame}]
				scfg.erase("fakes")
				continue
			if ext_panel.win_type == "whs":
				scfg["bays"] = [{"kind": "whs", "width": seg_len, "at": 0.0, "roll": ext_panel.whs_roll, "clerestory": ext_panel.whs_clerestory, "dock": ext_panel.whs_dock}]
				scfg.erase("fakes")
				continue
			if ext_panel.win_type in ["diner", "brut", "loft", "cafe", "trop"]:
				scfg["bays"] = [{"kind": ext_panel.win_type, "width": seg_len, "at": 0.0, "neon": ext_panel.diner_neon, "style": ext_panel.brut_style, "awning": ext_panel.cafe_awning}]
				scfg.erase("fakes")
				continue
			if replace_opening:
				scfg.erase("fakes" if ext_panel.win_real else "bays")
			if ext_panel.win_real:
				# The cut must match the window piece's own width, or the wall is left
				# with open gaps either side of a narrow window (1 m pieces in a 2 m cut).
				var bw: float = {"par": 2.0, "bnd": 2.0, "bay": 2.0, "shp": seg_len, "dor": 2.0, "gar": 4.0}.get(ext_panel.win_type, 1.0)
				bw = minf(bw, seg_len)
				var bays: Array = []
				if ext_panel.win_type == "shp":
					bays.append(_shop_bay(seg_len))
				elif ext_panel.win_layout == "every" and seg_len >= bw * 2.0 + 1.5:
					bays.append({"kind": ext_panel.win_type, "width": bw, "at": -(bw * 0.5 + 0.5), "frame": ext_panel.win_frame})
					bays.append({"kind": ext_panel.win_type, "width": bw, "at": bw * 0.5 + 0.5, "frame": ext_panel.win_frame})
				else:
					bays.append({"kind": ext_panel.win_type, "width": bw, "at": 0.0, "frame": ext_panel.win_frame})
				scfg["bays"] = bays
				scfg["frame"] = ext_panel.win_frame
				scfg["privacy"] = ext_panel.win_privacy
				scfg["lit"] = ext_panel.win_lit
				if ext_panel.win_shutters != "":
					scfg["shutters"] = ext_panel.win_shutters
				else:
					scfg.erase("shutters")
				scfg["wbox"] = ext_panel.win_wbox
				scfg["bars"] = ext_panel.win_bars
				if ext_panel.win_ac_sleeves != "":
					scfg["ac_sleeves"] = ext_panel.win_ac_sleeves
				else:
					scfg.erase("ac_sleeves")
				if ext_panel.win_stack_floors:
					for oseg in Exterior.segments(doc):
						if int(oseg.floor) != int(tseg.floor) and not bool(oseg.is_diag) and not bool(oseg.is_door):
							if Vector2(oseg.pos.x, oseg.pos.y).distance_to(Vector2(tseg.pos.x, tseg.pos.y)) < 0.25 and absf(float(oseg.yaw) - float(tseg.yaw)) < 5.0:
								var oscfg := _ensure_seg_cfg(ext, str(oseg.segkey))
								oscfg["bays"] = bays.duplicate(true)
								oscfg["frame"] = ext_panel.win_frame
								if ext_panel.win_ac_sleeves != "":
									oscfg["ac_sleeves"] = ext_panel.win_ac_sleeves
			else:
				var fakes: Array = []
				if ext_panel.win_layout == "every" and seg_len >= 3.5:
					fakes.append({"type": ext_panel.win_type, "at": -1.0, "frame": ext_panel.win_frame})
					fakes.append({"type": ext_panel.win_type, "at": 1.0, "frame": ext_panel.win_frame})
				else:
					fakes.append({"type": ext_panel.win_type, "at": 0.0, "frame": ext_panel.win_frame})
				scfg["fakes"] = fakes)


## Adds ONE window or door to each target wall piece: at the drop point on the piece that was
## dropped on, centred on the others. Openings it would overlap are replaced; the rest stay.
func _place_single_windows(targets: Array[Dictionary], at_by_key: Dictionary) -> void:
	_commit_exterior_edit("Place Window", func():
		var ext := _ensure_ext_dict()
		for tseg in targets:
			var scfg := _ensure_seg_cfg(ext, str(tseg.segkey))
			var seg_len := float(tseg.length)
			var bw: float = {"par": 2.0, "bnd": 2.0, "shp": seg_len, "dor": 2.0, "gar": 4.0}.get(ext_panel.win_type, 1.0)
			bw = minf(bw, seg_len)
			if ext_panel.win_type == "shp":
				scfg["bays"] = [_shop_bay(seg_len)]
				scfg.erase("fakes")
				scfg["frame"] = ext_panel.win_frame
				continue
			if ext_panel.win_type == "ctw":
				scfg["bays"] = [{"kind": "ctw", "width": seg_len, "at": 0.0, "glass": ext_panel.ctw_glass, "mullions": ext_panel.ctw_mullions, "pier": ext_panel.ctw_pier, "frame": ext_panel.win_frame}]
				scfg.erase("fakes")
				continue
			if ext_panel.win_type == "whs":
				scfg["bays"] = [{"kind": "whs", "width": seg_len, "at": 0.0, "roll": ext_panel.whs_roll, "clerestory": ext_panel.whs_clerestory, "dock": ext_panel.whs_dock}]
				scfg.erase("fakes")
				continue
			if ext_panel.win_type in ["diner", "brut", "loft", "cafe", "trop"]:
				scfg["bays"] = [{"kind": ext_panel.win_type, "width": seg_len, "at": 0.0, "neon": ext_panel.diner_neon, "style": ext_panel.brut_style, "awning": ext_panel.cafe_awning}]
				scfg.erase("fakes")
				continue
			var at := float(at_by_key.get(str(tseg.segkey), 0.0))
			var lim := maxf(0.0, seg_len * 0.5 - bw * 0.5)
			at = clampf(at, -lim, lim)
			var list_key := "bays" if ext_panel.win_real else "fakes"
			var kept: Array = []
			for o in scfg.get(list_key, []):
				if not (o is Dictionary):
					continue
				var ow: float = float(o.get("width", 1.0 if list_key == "fakes" else 1.0))
				var oa := float(o.get("at", 0.0))
				if absf(oa - at) < (ow + bw) * 0.5 - 0.01:
					continue
				kept.append(o)
			if ext_panel.win_real:
				kept.append({"kind": ext_panel.win_type, "width": bw, "at": at, "frame": ext_panel.win_frame})
				scfg["frame"] = ext_panel.win_frame
			else:
				kept.append({"type": ext_panel.win_type, "at": at, "frame": ext_panel.win_frame, "width": bw})
			scfg[list_key] = kept)


func _shop_bay(seg_len: float, pier_override := "", name_override := "") -> Dictionary:
	return {
		"kind": "shop",
		"width": seg_len,
		"at": 0.0,
		"frame": ext_panel.win_frame,
		"pier": pier_override if pier_override != "" else ext_panel.shop_pier,
		"upper": ext_panel.shop_upper,
		"fascia": ext_panel.shop_fascia,
		"mullions": ext_panel.shop_mullions,
		"door": ext_panel.shop_door,
		"name": name_override if name_override != "" else ext_panel.shop_name.strip_edges(),
		"subname": ext_panel.shop_subname.strip_edges(),
		"riser": ext_panel.shop_riser,
		"shutter": ext_panel.shop_shutter,
		"soffit": ext_panel.shop_soffit,
		"fake_int": ext_panel.shop_fake_int,
	}


func apply_shop_row() -> void:
	var targets: Array[Dictionary] = wall_targets()
	var ground: Array[Dictionary] = []
	for tseg in targets:
		if int(tseg.floor) == 0 and not bool(tseg.is_diag) and float(tseg.length) >= 1.9:
			ground.append(tseg)
	if ground.is_empty():
		toast("Select a ground-floor wall (2 m or 4 m pieces) for a shop row.", "warn", 3000)
		return
	ground.sort_custom(func(a, b): return Vector2(a.pos.x, a.pos.y).dot(a.tangent) < Vector2(b.pos.x, b.pos.y).dot(b.tangent))
	var names: Array[String] = []
	for part in ext_panel.shop_name.split(","):
		var s := part.strip_edges()
		if s != "":
			names.append(s)
	_commit_exterior_edit("Apply Shop Row", func():
		var ext := _ensure_ext_dict()
		for i in ground.size():
			var tseg: Dictionary = ground[i]
			var scfg := _ensure_seg_cfg(ext, str(tseg.segkey))
			var pier := ext_panel.shop_pier if (i % 2 == 0) else ext_panel.shop_row_alt_pier
			var nm := names[i % names.size()] if not names.is_empty() else ""
			scfg["bays"] = [_shop_bay(float(tseg.length), pier, nm)]
			scfg.erase("fakes")
			scfg["frame"] = ext_panel.win_frame)
	_outline_selected_walls()
	toast("Applied shop row to %d ground-floor bays." % ground.size(), "ok", 3000, true)


func _apply_trim_targets(targets: Array[Dictionary]) -> void:
	_commit_exterior_edit("Edit Exterior Trims", func():
		var ext := _ensure_ext_dict()
		for tseg in targets:
			var scfg := _ensure_seg_cfg(ext, str(tseg.segkey))
			var trims: Dictionary = scfg.get("trims", {})
			if ext_panel.trim_clear:
				trims.erase(ext_panel.trim_profile)
				if ext_panel.trim_quoin:
					scfg.erase("quoin")
				if ext_panel.trim_pilaster:
					scfg.erase("pilaster")
				if ext_panel.trim_downpipe:
					scfg.erase("downpipe")
				if ext_panel.trim_base != "":
					scfg.erase("base")
				if ext_panel.trim_stoop != "":
					scfg.erase("stoop")
				if ext_panel.civic_colonnade or ext_panel.civic_pediment or ext_panel.civic_steps:
					scfg.erase("civic")
				if ext_panel.deco_crown or ext_panel.deco_eyebrow or ext_panel.deco_fins:
					scfg.erase("deco")
				if ext_panel.med_arcade or ext_panel.med_hood or ext_panel.med_grille:
					scfg.erase("med")
				if ext_panel.motel_breezeway or ext_panel.motel_unit:
					scfg.erase("motel")
				if ext_panel.beaux_mansard or ext_panel.beaux_surround:
					scfg.erase("beaux")
				if ext_panel.trop_planter:
					scfg.erase("trop_planter")
			else:
				trims[ext_panel.trim_profile] = ext_panel.trim_finish
				if ext_panel.trim_quoin:
					scfg["quoin"] = ext_panel.trim_finish
				if ext_panel.trim_pilaster:
					scfg["pilaster"] = ext_panel.trim_finish
				if ext_panel.trim_downpipe:
					scfg["downpipe"] = true
				if ext_panel.trim_base != "":
					scfg["base"] = ext_panel.trim_base
				if ext_panel.trim_stoop != "":
					scfg["stoop"] = ext_panel.trim_stoop
				if ext_panel.civic_colonnade or ext_panel.civic_pediment or ext_panel.civic_steps:
					scfg["civic"] = {
						"mat": ext_panel.civic_mat,
						"colonnade": ext_panel.civic_colonnade,
						"pediment": ext_panel.civic_pediment,
						"steps": ext_panel.civic_steps,
					}
				if ext_panel.deco_crown or ext_panel.deco_eyebrow or ext_panel.deco_fins:
					scfg["deco"] = {"crown": ext_panel.deco_crown, "eyebrow": ext_panel.deco_eyebrow, "fins": ext_panel.deco_fins, "col": ext_panel.deco_col, "neon": ext_panel.deco_neon}
				if ext_panel.med_arcade or ext_panel.med_hood or ext_panel.med_grille:
					scfg["med"] = {"arcade": ext_panel.med_arcade, "hood": ext_panel.med_hood, "grille": ext_panel.med_grille, "mat": ext_panel.med_mat}
				if ext_panel.motel_breezeway or ext_panel.motel_unit:
					scfg["motel"] = {"breezeway": ext_panel.motel_breezeway, "unit": ext_panel.motel_unit}
				if ext_panel.beaux_mansard or ext_panel.beaux_surround:
					scfg["beaux"] = {"mansard": ext_panel.beaux_mansard, "surround": ext_panel.beaux_surround}
				if ext_panel.trop_planter:
					scfg["trop_planter"] = true
			scfg["trims"] = trims)


## The building style (v3 wall style, v4 element, v5 attachment) a picker or card stands for.
## [[field, id], ...] from the Inspector's style dropdowns.
func _panel_styles() -> Array:
	var out := []
	if ext_panel.arch3_style != "":
		out.append(["arch3", ext_panel.arch3_style])
	if ext_panel.arch4_part != "":
		out.append(["arch4", ext_panel.arch4_part])
	if ext_panel.arch5_part != "":
		out.append(["arch5", ext_panel.arch5_part])
	return out


static func style_model(field: String, id: String) -> String:
	return {"arch3": "kit_bld_a3_", "arch4": "kit_bld_a4_", "arch5": "kit_bld_a5_"}.get(field, "kit_bld_a3_") + id


## Add (or with remove, take off) building styles on wall pieces. A wall style replaces the piece's
## wall style; elements and attachments stack, so a piece can carry several. One undo step.
func apply_wall_styles(targets: Array, styles: Array, remove := false) -> void:
	if styles.is_empty() or targets.is_empty():
		return
	_commit_exterior_edit("Remove Building Style" if remove else "Apply Building Style", func():
		var ext := _ensure_ext_dict()
		for tseg in targets:
			var scfg := _ensure_seg_cfg(ext, str(tseg.segkey))
			for st in styles:
				var field: String = st[0]
				var id: String = st[1]
				if field == "arch3":
					if remove:
						if str(scfg.get("arch3", "")) == id:
							scfg.erase("arch3")
					else:
						scfg["arch3"] = id
					continue
				var lst := Exterior.style_list(scfg.get(field, null))
				if remove:
					lst.erase(id)
				elif not lst.has(id):
					lst.append(id)
				if lst.is_empty():
					scfg.erase(field)
				else:
					scfg[field] = lst)


func _apply_style_targets(targets: Array[Dictionary]) -> void:
	apply_wall_styles(targets, _panel_styles(), ext_panel.style_clear)


## Toggle one rooftop style (field arch3 or arch4 on the roof). Returns true when it is now on.
func toggle_roof_style(field: String, id: String) -> bool:
	var roof: Dictionary = doc.source.get("exterior", {}).get("roof", {})
	var lst := Exterior.style_list(roof.get(field, null))
	var on := not lst.has(id)
	if on:
		lst.append(id)
	else:
		lst.erase(id)
	apply_roof_fields({field: lst if not lst.is_empty() else null})
	return on


func _apply_balcony_targets(targets: Array[Dictionary]) -> void:
	_commit_exterior_edit("Edit Balconies", func():
		var ext := _ensure_ext_dict()
		var tkeys := {}
		for tseg in targets:
			tkeys[str(tseg.segkey)] = true
		var bals: Array = ext.get("balconies", [])
		var fes: Array = ext.get("fire_escapes", [])
		for b in bals:
			if b is Dictionary:
				var kept := []
				for sk in b.get("segkeys", []):
					if not tkeys.has(str(sk)):
						kept.append(sk)
				b["segkeys"] = kept
		bals = bals.filter(func(b): return b is Dictionary and not (b.get("segkeys", []) as Array).is_empty())
		fes = fes.filter(func(fe): return fe is Dictionary and not tkeys.has(str(fe.get("segkey", ""))))
		if not ext_panel.balc_clear:
			if ext_panel.balc_mode == "fire_escape":
				for sk in tkeys:
					fes.append({"segkey": sk, "width": "2m"})
			else:
				var sk_list := []
				for sk in tkeys:
					sk_list.append(sk)
				bals.append({
					"segkeys": sk_list,
					"depth": ext_panel.balc_depth,
					"slab": ext_panel.balc_slab,
					"rail": ext_panel.balc_rail,
					"porch": ext_panel.balc_mode == "porch",
					"door": ext_panel.balc_door,
				})
		ext["balconies"] = bals
		ext["fire_escapes"] = fes)


func copy_exterior_style() -> void:
	if _hovered_seg.is_empty():
		toast("Select a wall to copy its finish and details.", "warn", 2200)
		return
	var scfg: Dictionary = doc.source.get("exterior", {}).get("segments", {}).get(_hovered_seg.segkey, {})
	ext_style_clip = {}
	for k in ["style", "bays", "fakes", "frame", "privacy", "shutters", "wbox", "bars", "lit", "trims", "quoin", "pilaster", "raised_parapet"]:
		if scfg.has(k):
			ext_style_clip[k] = scfg[k].duplicate(true) if scfg[k] is Dictionary or scfg[k] is Array else scfg[k]
	toast("Copied wall style.", "", 1800)
	if ext_panel:
		ext_panel.refresh_state()


func paste_exterior_style() -> void:
	if ext_style_clip.is_empty() or _hovered_seg.is_empty():
		return
	var targets := wall_targets()
	if targets.is_empty():
		targets = _side_segs(_hovered_seg)
	_commit_exterior_edit("Paste Wall Style", func():
		var ext := _ensure_ext_dict()
		for tseg in targets:
			var scfg := _ensure_seg_cfg(ext, str(tseg.segkey))
			for k in ["style", "bays", "fakes", "frame", "privacy", "shutters", "wbox", "bars", "lit", "trims", "quoin", "pilaster", "raised_parapet"]:
				if ext_style_clip.has(k):
					var v = ext_style_clip[k]
					scfg[k] = v.duplicate(true) if v is Dictionary or v is Array else v
				else:
					scfg.erase(k))


func apply_roof_field(field: String, val: Variant) -> void:
	_commit_exterior_edit("Edit Roof", func():
		var ext := _ensure_ext_dict()
		if not ext.has("roof") or not (ext["roof"] is Dictionary):
			ext["roof"] = {}
		var r: Dictionary = ext["roof"]
		if val == null or (val is String and str(val) == ""):
			r.erase(field)
		else:
			r[field] = val)


## Several roof settings in one undo step (a roof look sets the shape and material together).
func apply_roof_fields(fields: Dictionary) -> void:
	_commit_exterior_edit("Edit Roof", func():
		var ext := _ensure_ext_dict()
		if not ext.has("roof") or not (ext["roof"] is Dictionary):
			ext["roof"] = {}
		var r: Dictionary = ext["roof"]
		for field in fields:
			var val: Variant = fields[field]
			if val == null or (val is String and str(val) == ""):
				r.erase(field)
			else:
				r[field] = val)


func apply_top_parapet_trim(fin: String) -> void:
	var top_f := 1 if doc.upper_floor_z() > 0.0 else 0
	_commit_exterior_edit("Parapet Cap", func():
		var ext := _ensure_ext_dict()
		for seg in Exterior.segments(doc):
			if int(seg.floor) == top_f:
				var scfg := _ensure_seg_cfg(ext, str(seg.segkey))
				var tr: Dictionary = scfg.get("trims", {})
				tr["cap"] = fin
				scfg["trims"] = tr)


func toggle_top_raised_parapet() -> void:
	var top_f := 1 if doc.upper_floor_z() > 0.0 else 0
	_commit_exterior_edit("Toggle Raised Parapet", func():
		var ext := _ensure_ext_dict()
		var any_on := false
		for seg in Exterior.segments(doc):
			if int(seg.floor) == top_f:
				if str(ext.get("segments", {}).get(seg.segkey, {}).get("raised_parapet", "")) != "":
					any_on = true
					break
		for seg in Exterior.segments(doc):
			if int(seg.floor) == top_f:
				var scfg := _ensure_seg_cfg(ext, str(seg.segkey))
				if any_on:
					scfg.erase("raised_parapet")
				else:
					scfg["raised_parapet"] = "stn")


func decorate_roof(model := "") -> void:
	if doc.kind != "building" or not prepare_asset_placement():
		return
	set_view("3d")
	_boutside.set_pressed_no_signal(true)
	_toggle_outside()
	_chk_walls.set_pressed_no_signal(true)
	ed.set_show_walls(true)
	view3d.allow_roof_place = true
	ext_panel.refresh_state()
	view3d.frame_roof()
	if model == "":
		close_inspector()
		open_asset_browser("Outside")
	else:
		view3d.begin_place_ghost(model)


func focus_outside() -> void:
	if doc.kind == "building" and _boutside and not _boutside.button_pressed:
		_boutside.set_pressed_no_signal(true)
		_toggle_outside()
	view3d.snap_frame()


func browse_stock_signs() -> void:
	set_mode("props")
	set_tab("library")
	if library:
		library.set_quick_filter("Signs")


func edit_sign_group(gid: String) -> void:
	if gid == "":
		return
	var slots := ed.group_slots(gid)
	var meta := {}
	for s in slots:
		if doc.edits.get(s, {}).has("sign_meta"):
			meta = doc.edits[s]["sign_meta"]
			break
	_clear_wall_selection()
	_show_pane("exterior")
	_inspector_title.text = "Sign"
	ext_panel.open_building_section("signs")
	if not meta.is_empty():
		ext_panel.load_sign_meta(meta, gid)


func update_selected_sign() -> void:
	if ext_panel == null or ext_panel.sign_edit_group == "":
		return
	var slots := ed.group_slots(ext_panel.sign_edit_group)
	if slots.is_empty():
		return
	var meta := {}
	for s in slots:
		if doc.edits.get(s, {}).has("sign_meta"):
			meta = doc.edits[s]["sign_meta"]
			break
	var op: Array = meta.get("origin", [ed.objs[slots[0]].position.x, ed.objs[slots[0]].position.y, ed.objs[slots[0]].position.z])
	var origin := Vector3(float(op[0]), float(op[1]), float(op[2]))
	var yaw := float(meta.get("yaw", ed.yaw_of(slots[0])))
	_place_or_update_sign(origin, yaw, slots, ext_panel.sign_edit_group)


func _place_or_update_sign(origin: Vector3, yaw: float, reuse_slots: Array, gid_in: String) -> void:
	var txt := ext_panel.sign_text.strip_edges()
	if txt == "":
		toast("Enter sign text first.", "warn", 2200)
		return
	var items := BuildKitLetters.layout_sign(txt, ext_panel.sign_font, ext_panel.sign_style, ext_panel.sign_size, ext_panel.sign_color)
	if items.is_empty():
		toast("No valid characters in sign text.", "warn", 2200)
		return
	var need := items.size() + (1 if ext_panel.sign_backboard else 0)
	var gid := gid_in if gid_in != "" else ("sign_%d" % Time.get_ticks_msec())
	var meta := {
		"text": ext_panel.sign_text,
		"font": ext_panel.sign_font,
		"style": ext_panel.sign_style,
		"size": ext_panel.sign_size,
		"color": ext_panel.sign_color,
		"backboard": ext_panel.sign_backboard,
		"bb_color": ext_panel.sign_bb_color,
		"glows_night": ext_panel.sign_glows_night,
		"origin": [origin.x, origin.y, origin.z],
		"yaw": yaw,
	}
	var yr := deg_to_rad(yaw)
	var tan_v := Vector2(cos(yr), sin(yr))
	var nrm_v := Vector2(sin(yr), -cos(yr))
	var slots_to_use: Array[int] = []
	for s in reuse_slots:
		slots_to_use.append(int(s))
	var used := {}
	for s in slots_to_use:
		used[s] = true
	while slots_to_use.size() < need:
		var sp := ed.take_spare([origin.x, origin.y, origin.z], used)
		if sp < 0:
			toast("Not enough spare prop slots for this sign.", "warn", 3200)
			return
		used[sp] = true
		slots_to_use.append(sp)

	ed.begin("Place Sign" if reuse_slots.is_empty() else "Update Sign")
	var k := 0
	var q := RoomDoc.yaw_q(yr)
	if ext_panel.sign_backboard:
		var total_w := 1.0
		if not items.is_empty():
			total_w = absf(float(items[-1]["local_x"]) - float(items[0]["local_x"])) + 0.8
		var bb_len := 1
		for bl in BuildKitLetters.BACKBOARD_LENGTHS:
			bb_len = int(bl)
			if float(bl) >= total_w:
				break
		var bb_mdl := BuildKitLetters.backboard_name(bb_len, ext_panel.sign_bb_color)
		doc.set_edit(slots_to_use[k], {
			"model": bb_mdl,
			"position": RoomDoc.round_arr([origin.x, origin.y, origin.z]),
			"rotation": q,
			"scale": [1.0, 1.0],
			"hidden": false,
			"group": gid,
			"sign_meta": meta,
			"glows_night": false,
		})
		k += 1
	var fwd_off := 0.025 if ext_panel.sign_backboard else 0.0
	for it in items:
		var lx := float(it["local_x"])
		var p := Vector3(origin.x + tan_v.x * lx + nrm_v.x * fwd_off, origin.y + tan_v.y * lx + nrm_v.y * fwd_off, origin.z)
		doc.set_edit(slots_to_use[k], {
			"model": str(it["model"]),
			"position": RoomDoc.round_arr([p.x, p.y, p.z]),
			"rotation": q,
			"scale": [1.0, 1.0],
			"hidden": false,
			"group": gid,
			"sign_meta": meta,
			"glows_night": ext_panel.sign_glows_night,
		})
		k += 1
	for extra_i in range(k, slots_to_use.size()):
		var es := slots_to_use[extra_i]
		var e: Dictionary = doc.edits.get(es, {}).duplicate()
		e["hidden"] = true
		e.erase("group")
		e.erase("sign_meta")
		doc.set_edit(es, e)
	for s in slots_to_use:
		ed.refresh(s)
	ed.after_edit(slots_to_use)
	ed.select(slots_to_use.slice(0, k))
	if LiveLink.inst:
		LiveLink.inst.request_sync()


# ---------------------------------------------------------------- Paint Stripe (2-click facade tool)
func begin_paint_stripe() -> void:
	set_mode("props")
	if ed.mode != "3d":
		set_view("3d")
	_stripe_active = true
	_stripe_start = null
	toast("Paint stripe: click start point on a wall, then click end point. Esc cancels.", "", 4000)


func _handle_stripe_move(pos: Vector2) -> bool:
	var picked := _pick_ext_segment(pos)
	if picked.is_empty():
		view3d.clear_ext_outlines()
		_show_tip("Hover a wall to place painted stripe", pos)
		return true
	var seg: Dictionary = picked.seg
	var om := {}
	for sl in _seg_slots(seg):
		om[sl] = "ghost"
	view3d.set_ext_outlines(om)
	_show_tip("Click end point for stripe" if _stripe_start != null else "Click start point for stripe", pos)
	return true


func _handle_stripe_click(pos: Vector2) -> bool:
	var picked := _pick_ext_segment(pos)
	if picked.is_empty():
		return true
	var seg: Dictionary = picked.seg
	var hp: Vector3 = view3d.to_interior(picked.hit.point)
	if _stripe_start == null:
		_stripe_start = {"seg": seg, "pt": hp}
		toast("Now click the stripe end point along the facade.", "", 2500)
		return true
	var s0: Dictionary = _stripe_start.seg
	var p0: Vector3 = _stripe_start.pt
	var z_h := p0.z
	var segs := Exterior.segments(doc)
	var fl := int(s0.floor)
	var p_a := Vector2(p0.x, p0.y)
	var p_b := Vector2(hp.x, hp.y)
	var gid := "stripe_%d" % Time.get_ticks_msec()
	var pieces_to_place: Array[Dictionary] = []
	var col := "pnk"
	var w_code := "m"
	var d_yaw := fposmod(float(s0.yaw), 360.0)
	var tan0 := Vector2(cos(deg_to_rad(d_yaw)), sin(deg_to_rad(d_yaw)))
	var nrm0 := Vector2(sin(deg_to_rad(d_yaw)), -cos(deg_to_rad(d_yaw)))
	if int(seg.floor) == fl and absf(angle_difference(deg_to_rad(float(seg.yaw)), deg_to_rad(d_yaw))) < 0.15:
		var span := (p_b - p_a).dot(tan0)
		var dir_s := 1.0 if span >= 0.0 else -1.0
		var rem := absf(span)
		var cur := p_a
		while rem > 0.25:
			var step_l := 4.0 if rem >= 3.5 else (2.0 if rem >= 1.75 else (1.0 if rem >= 0.75 else 0.5))
			var lcode := "4" if step_l == 4.0 else ("2" if step_l == 2.0 else ("1" if step_l == 1.0 else "05"))
			var mid := cur + tan0 * (dir_s * step_l * 0.5) + nrm0 * (Exterior.WALL_T * 0.5 + 0.025)
			pieces_to_place.append({"model": "kit_x_ps_%s_%s_%s" % [w_code, col, lcode], "pos": Vector3(mid.x, mid.y, z_h), "yaw": d_yaw})
			cur += tan0 * (dir_s * step_l)
			rem -= step_l
	else:
		# Corner wrap: place segment on start wall + c90 corner + segment on end wall
		var corners := Exterior.outer_corners(doc, segs)
		var mid_a := p_a + nrm0 * (Exterior.WALL_T * 0.5 + 0.025)
		pieces_to_place.append({"model": "kit_x_ps_%s_%s_2" % [w_code, col], "pos": Vector3(mid_a.x, mid_a.y, z_h), "yaw": d_yaw})
		for c in corners:
			if int(c.floor) == fl and (int(c.seg_a.slot) == int(s0.slot) or int(c.seg_b.slot) == int(s0.slot)):
				var cp: Vector3 = c.pos
				pieces_to_place.append({"model": "kit_x_ps_%s_%s_c90" % [w_code, col], "pos": Vector3(cp.x, cp.y, z_h), "yaw": float(c.yaw)})
				break
		var nrm1: Vector2 = seg.normal
		var mid_b := p_b + nrm1 * (Exterior.WALL_T * 0.5 + 0.025)
		pieces_to_place.append({"model": "kit_x_ps_%s_%s_2" % [w_code, col], "pos": Vector3(mid_b.x, mid_b.y, z_h), "yaw": float(seg.yaw)})

	_stripe_active = false
	_stripe_start = null
	view3d.clear_ext_outlines()
	if pieces_to_place.is_empty():
		return true
	var used := {}
	var placed: Array[int] = []
	ed.begin("Paint Stripe")
	for pc in pieces_to_place:
		var sp := ed.take_spare([pc.pos.x, pc.pos.y, pc.pos.z], used)
		if sp < 0:
			break
		used[sp] = true
		doc.set_edit(sp, {
			"model": str(pc.model),
			"position": RoomDoc.round_arr([pc.pos.x, pc.pos.y, pc.pos.z]),
			"rotation": RoomDoc.yaw_q(deg_to_rad(float(pc.yaw))),
			"scale": [1.0, 1.0],
			"hidden": false,
			"group": gid,
		})
		ed.refresh(sp)
		placed.append(sp)
	ed.after_edit(placed)
	if not placed.is_empty():
		ed.select(placed)
	if LiveLink.inst:
		LiveLink.inst.request_sync()
	return true


# ================================================================ floors (levels)
## The floors switcher floats at the viewport's left edge, stacked like the building:
## Upper over Ground, the active one lit. "+ Add floor" / the floors menu sit under them.
var _levels_box: PanelContainer
var _levels_col: HBoxContainer
var _level_btns := {}
var _levels_add: Button
var _levels_more: Button
var _levels_menu: PopupMenu
static var pending_floor := -1


func _build_levels() -> Control:
	_levels_box = PanelContainer.new()
	_levels_box.add_theme_stylebox_override("panel", UITheme.glass_box(12, Vector4(5, 7, 5, 5)))
	_levels_box.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_levels_box.offset_left = 12
	_levels_box.offset_top = 10
	_levels_box.visible = false
	_levels_col = UITheme.row(2)
	_levels_box.add_child(_levels_col)
	_levels_menu = PopupMenu.new()
	_levels_menu.hide_on_checkable_item_selection = false
	_levels_menu.id_pressed.connect(_on_levels_menu)
	add_child(_levels_menu)
	return _levels_box


func _level_button(text: String, icon_name: String, tip: String) -> Button:
	var b := UITheme.button(text, "Ghost", tip)
	if icon_name != "":
		b.icon = Icons.tex(icon_name, 16, Color.WHITE)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.custom_minimum_size = Vector2(108, 30)
	b.add_theme_font_size_override("font_size", 12)
	var pad := Vector4(9, 4, 10, 4)
	b.add_theme_stylebox_override("normal", UITheme.box(Color(0, 0, 0, 0), Color.TRANSPARENT, 8, pad))
	b.add_theme_stylebox_override("hover", UITheme.box(Color(1, 1, 1, 0.06), Color.TRANSPARENT, 8, pad))
	b.add_theme_stylebox_override("pressed", UITheme.box(UITheme.ACCENT_SOFT, Color.TRANSPARENT, 8, pad))
	b.add_theme_stylebox_override("hover_pressed", UITheme.box(UITheme.ACCENT_SOFT, Color.TRANSPARENT, 8, pad))
	b.add_theme_color_override("font_color", UITheme.TEXT2)
	b.add_theme_color_override("font_hover_color", UITheme.TEXT)
	b.add_theme_color_override("font_pressed_color", UITheme.ACCENT_HOVER)
	b.add_theme_color_override("font_hover_pressed_color", UITheme.ACCENT_HOVER)
	b.add_theme_color_override("icon_normal_color", UITheme.TEXT2)
	b.add_theme_color_override("icon_pressed_color", UITheme.ACCENT_HOVER)
	b.add_theme_color_override("icon_hover_pressed_color", UITheme.ACCENT_HOVER)
	return b


func floor_count() -> int:
	return 2 if doc and doc.kind == "building" and doc.upper_floor_z() > 0.0 else 1


## Rebuild the floors switcher (cheap: two or three buttons).
func _render_levels() -> void:
	if _levels_col == null or doc == null:
		return
	for c in _levels_col.get_children():
		c.queue_free()
	_level_btns.clear()
	var cap := UITheme.label("Floors", "Caption")
	cap.add_theme_color_override("font_color", UITheme.TEXT3)
	cap.add_theme_font_size_override("font_size", 11)
	cap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var capm := UITheme.margin(cap, 9, 0, 0, 0)
	_levels_col.add_child(capm)
	var names := ["Ground", "Upper"]
	for idx in range(floor_count() - 1, -1, -1):
		var f: int = idx
		var b := _level_button(names[f], "layers" if f == 1 else "home", "%s floor  ·  PgUp / PgDn switches floors" % names[f])
		b.toggle_mode = true
		b.button_pressed = ed.active_floor == f
		b.pressed.connect(func():
			_select_floor(f)
			_sync_levels())
		_level_btns[f] = b
		_levels_col.add_child(b)
	_levels_col.add_child(UITheme.vsep(18))
	if floor_count() < 2:
		_levels_add = _level_button("Add floor", "plus", "Add an upper floor with a stairwell (opens Shape to review, then Apply)")
		_levels_add.add_theme_color_override("font_color", UITheme.ACCENT_HOVER)
		_levels_add.add_theme_color_override("icon_normal_color", UITheme.ACCENT_HOVER)
		_levels_add.pressed.connect(add_floor)
		_levels_col.add_child(_levels_add)
	else:
		_levels_add = null
	_levels_more = _level_button("Floor options", "more", "See the floor below, remove the upper floor, move the stairs")
	_levels_more.pressed.connect(func():
		_levels_menu.clear()
		_levels_menu.add_check_item("See the floor below (faded)", 0)
		_levels_menu.set_item_checked(0, ed.ghost_below)
		_levels_menu.set_item_disabled(0, floor_count() < 2)
		_levels_menu.add_separator()
		_levels_menu.add_item("Move the stairs…", 1)
		_levels_menu.set_item_disabled(_levels_menu.get_item_index(1), floor_count() < 2)
		_levels_menu.add_item("Add an upper floor…", 3)
		_levels_menu.set_item_disabled(_levels_menu.get_item_index(3), floor_count() >= 2)
		_levels_menu.add_item("Remove the upper floor…", 2)
		_levels_menu.set_item_disabled(_levels_menu.get_item_index(2), floor_count() < 2)
		var r := _levels_more.get_global_rect()
		_popup_menu_at(_levels_menu, Vector2(r.end.x + 6, r.position.y), 230))
	_levels_col.add_child(_levels_more)


func _on_levels_menu(id: int) -> void:
	match id:
		0:
			ed.set_ghost_below(not ed.ghost_below)
			_levels_menu.set_item_checked(0, ed.ghost_below)
			toast("Floor below shown faded." if ed.ghost_below else "Floor below hidden.", "", 1800)
		1:
			open_shape()
			if shape_ed.has_method("set_tool") and shape_ed._freeform:
				shape_ed.set_tool("ff_stairs")
			elif not shape_ed._freeform:
				shape_ed.set_tool("opening")
		2:
			remove_floor()
		3:
			add_floor()


## Which floor is lit, and whether the switcher shows at all (buildings, outside Shape).
func _sync_levels() -> void:
	if _levels_box == null or doc == null:
		return
	var show := doc.kind == "building" and mode_name != "shape"
	_levels_box.visible = show
	if not show:
		return
	if _level_btns.size() != floor_count():
		_render_levels()
	for f in _level_btns:
		_level_btns[f].set_pressed_no_signal(ed.active_floor == f)


## + Add floor: opens Shape with a second floor and a stairwell picked for you; Apply makes it real.
func add_floor() -> void:
	if doc.kind != "building" or floor_count() >= 2:
		return
	open_shape()
	if mode_name != "shape":
		return
	shape_ed.set_storeys(2)
	toast("Upper floor ready to add. Move the stairs if you like, then press Apply.", "", 4200)


## Remove the upper floor: opens Shape at 1 floor; nothing changes until Apply (Discard undoes).
func remove_floor() -> void:
	if doc.kind != "building" or floor_count() < 2:
		return
	open_shape()
	if mode_name != "shape":
		return
	shape_ed.set_storeys(1)
	toast("Press Apply to remove the upper floor, or Discard to keep it.", "warn", 4200)


## Back to the room list (saves first).
func go_home() -> void:
	if ed and not ed.save(false):
		toast("[b]Not left[/b]\nYour last changes couldn't be saved yet, so the room stays open. Fix the save error first.", "err", 0)
		return
	back_home.emit()


# ================================================================ getting-started guide
## A small "Next step" chip at the lower left. Click it for the five steps; each one is a button.
## It disappears when everything's done, and can be hidden (Help or Ctrl+K brings it back).
var _guide: PanelContainer
var _guide_chip: Button
var _guide_card: VBoxContainer
var _guide_close: Button
var _pal_recent: Array = []
var _guide_pips: HBoxContainer
var _guide_open := false
var _guide_tick := 0.0
var _guide_sig := ""
var cfg_path := "user://turf_ui.cfg"


func _cfg_get(section: String, key: String, def: Variant) -> Variant:
	var c := ConfigFile.new()
	if c.load(cfg_path) != OK:
		return def
	return c.get_value(section, key, def)


func _cfg_set(section: String, key: String, v: Variant) -> void:
	var c := ConfigFile.new()
	c.load(cfg_path)
	c.set_value(section, key, v)
	c.save(cfg_path)


func _build_guide() -> Control:
	_guide = PanelContainer.new()
	_guide.add_theme_stylebox_override("panel", UITheme.glass_box(12, Vector4(6, 6, 6, 6)))
	_guide.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_guide.offset_left = 12
	_guide.offset_bottom = -52
	_guide.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_guide.visible = false
	var v := UITheme.col(4)
	_guide_card = UITheme.col(2)
	_guide_card.visible = false
	v.add_child(_guide_card)
	var r := UITheme.row(2)
	_guide_chip = Button.new()
	_guide_chip.flat = true
	_guide_chip.focus_mode = Control.FOCUS_NONE
	_guide_chip.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_guide_chip.icon = Icons.tex("flag", 16, Color.WHITE)
	_guide_chip.add_theme_color_override("icon_normal_color", UITheme.ACCENT_HOVER)
	_guide_chip.add_theme_color_override("icon_hover_color", UITheme.ACCENT_HOVER)
	_guide_chip.add_theme_font_size_override("font_size", 12)
	_guide_chip.add_theme_color_override("font_color", UITheme.TEXT)
	_guide_chip.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_guide_chip.tooltip_text = "Getting started: click for all the steps"
	_guide_chip.pressed.connect(func():
		var nx := next_step()
		if not nx.is_empty():
			_guide_open = false
			_sync_guide(true)
			(nx[4] as Callable).call())
	r.add_child(_guide_chip)
	_guide_pips = UITheme.row(3)
	_guide_pips.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	for k in 5:
		var pip := Panel.new()
		pip.custom_minimum_size = Vector2(8, 8)
		pip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_guide_pips.add_child(pip)
	r.add_child(_guide_pips)
	var steps_btn := UITheme.tool_button("chevron-right", "Show all the steps", false, 14)
	steps_btn.custom_minimum_size = Vector2(24, 24)
	steps_btn.pressed.connect(func():
		_guide_open = not _guide_open
		_sync_guide(true))
	r.add_child(steps_btn)
	_guide_close = UITheme.tool_button("x", "Hide the guide (Help or Ctrl+K brings it back)", false, 14)
	_guide_close.custom_minimum_size = Vector2(24, 24)
	_guide_close.pressed.connect(func():
		_cfg_set("guide", "hidden", true)
		_guide_open = false
		_sync_guide(true)
		toast("Guide hidden. Ctrl+K ▸ Show the getting-started guide brings it back.", "", 3200))
	r.add_child(_guide_close)
	v.add_child(r)
	_guide.add_child(v)
	return _guide


func show_guide() -> void:
	_cfg_set("guide", "hidden", false)
	_guide_open = true
	_sync_guide(true)


func _prop_total() -> int:
	var n := 0
	for i in doc.n:
		if Shape.is_structural(doc, i):
			continue
		var st := doc.state(i)
		if st.hidden or st.locked or str(st.model) == "sky_spare":
			continue
		n += 1
	return n


## [key, title, done, optional, action]
func guide_steps() -> Array:
	var out := []
	if doc.kind == "building":
		var shaped: bool = not doc.source.get("polygon", []).is_empty() or str(doc.source.get("shape_mode", "")) != "polygon"
		out.append(["shape", "Shape the building", shaped, false, open_shape])
		out.append(["floors", "Add floors", floor_count() >= 2, true, add_floor])
	out.append(["furnish", "Add props or Furnish", _prop_total() > 0, false, func():
		set_tab("library")
		toast("Drag a prop from the Asset Browser into the view, or use Furnish in the bottom bar to fill rooms.", "", 4200)])
	if doc.kind in ["building", "sky"]:
		out.append(["place", "Place it in the game", RoomBuild.frame(doc).placed, false, func(): _open_building_bar("place")])
	out.append(["build", "Build & Install", bool(_cfg_get("built", doc.work.md5_text(), false)), false, func(): _build(true)])
	return out


func next_step() -> Array:
	for s in guide_steps():
		if not s[2] and not s[3]:
			return s
	return []


func _sync_guide(force := false) -> void:
	if _guide == null or doc == null:
		return
	var steps := guide_steps()
	var nx := next_step()
	var hidden: bool = bool(_cfg_get("guide", "hidden", false))
	var show := not hidden and mode_name == "props" and not nx.is_empty()
	var sig := "%s|%s|%s|%s" % [show, _guide_open, str(steps.map(func(s): return s[2])), nx[0] if not nx.is_empty() else ""]
	if sig == _guide_sig and not force:
		return
	_guide_sig = sig
	_guide.visible = show
	if not show:
		return
	var done := steps.filter(func(s): return s[2]).size()
	_guide_chip.text = "Next: %s   %d/%d" % [nx[1], done, steps.size()]
	_guide_chip.tooltip_text = "Click to do this step now"
	if _guide_pips:
		for k in _guide_pips.get_child_count():
			var pip := _guide_pips.get_child(k) as Panel
			var c := UITheme.TEXT3
			if k < steps.size():
				c = UITheme.OK if steps[k][2] else (UITheme.ACCENT if not nx.is_empty() and steps[k][0] == nx[0] else UITheme.TEXT3)
			pip.add_theme_stylebox_override("panel", UITheme.box(c, Color.TRANSPARENT, 0, Vector4(0, 0, 0, 0)))
	_guide_card.visible = _guide_open
	for c in _guide_card.get_children():
		c.queue_free()
	if not _guide_open:
		return
	var head := UITheme.label("Getting started", "LabelStrong")
	_guide_card.add_child(UITheme.margin(head, 8, 4, 8, 4))
	for k in steps.size():
		var s: Array = steps[k]
		var b := Button.new()
		b.flat = true
		b.focus_mode = Control.FOCUS_NONE
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size = Vector2(236, 30)
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		var is_next: bool = not nx.is_empty() and s[0] == nx[0]
		b.text = "%d   %s%s" % [k + 1, s[1], "  (optional)" if s[3] and not s[2] else ""]
		b.icon = Icons.tex("check-circle" if s[2] else "circle", 16, Color.WHITE)
		var col: Color = UITheme.OK if s[2] else (UITheme.ACCENT_HOVER if is_next else UITheme.TEXT3)
		b.add_theme_color_override("icon_normal_color", col)
		b.add_theme_color_override("icon_hover_color", col)
		b.add_theme_color_override("font_color", UITheme.TEXT3 if s[2] else (UITheme.TEXT if is_next else UITheme.TEXT2))
		b.add_theme_color_override("font_hover_color", UITheme.TEXT)
		b.add_theme_font_size_override("font_size", 12)
		var pad := Vector4(8, 3, 8, 3)
		b.add_theme_stylebox_override("normal", UITheme.box(Color(UITheme.ACCENT, 0.10) if is_next else Color(0, 0, 0, 0), Color.TRANSPARENT, 8, pad))
		b.add_theme_stylebox_override("hover", UITheme.box(Color(1, 1, 1, 0.06), Color.TRANSPARENT, 8, pad))
		b.add_theme_stylebox_override("pressed", UITheme.box(Color(1, 1, 1, 0.08), Color.TRANSPARENT, 8, pad))
		b.tooltip_text = "Done" if s[2] else "Click to do this now"
		var act: Callable = s[4]
		b.pressed.connect(func():
			_guide_open = false
			_sync_guide(true)
			act.call())
		_guide_card.add_child(b)
	_guide_card.add_child(UITheme.hsep())


# ================================================================ command palette (Ctrl+K)
var _palette: ColorRect
var _pal_edit: LineEdit
var _pal_list: Tree
var _pal_empty: Label
var _pal_cmds: Array = []      # [label, keys, Callable]
var _pal_shown: Array = []


func _build_palette() -> void:
	_palette = ColorRect.new()
	_palette.color = Color(0.02, 0.02, 0.03, 0.55)
	_palette.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_palette.visible = false
	_palette.gui_input.connect(func(ev):
		if ev is InputEventMouseButton and ev.pressed:
			close_palette())
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", UITheme.shadowed(UITheme.box(UITheme.BG1, Color(1, 1, 1, 0.08), 14, Vector4(10, 10, 10, 10)), 30, 0.55, Vector2(0, 10)))
	card.set_anchors_preset(Control.PRESET_CENTER_TOP)
	card.offset_top = 90
	card.custom_minimum_size = Vector2(520, 0)
	card.grow_horizontal = Control.GROW_DIRECTION_BOTH
	card.offset_left = -260
	card.offset_right = 260
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	var v := UITheme.col(8)
	var top := UITheme.row(8)
	top.add_child(UITheme.icon_rect("search", 18, UITheme.TEXT3))
	_pal_edit = LineEdit.new()
	_pal_edit.placeholder_text = "Type a command: add floor, raise, roof, build…"
	_pal_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pal_edit.flat = true
	_pal_edit.add_theme_font_size_override("font_size", 14)
	_pal_edit.text_changed.connect(func(_t): _fill_palette())
	_pal_edit.text_submitted.connect(func(_t): _run_palette(_pal_cur()))
	top.add_child(_pal_edit)
	top.add_child(UITheme.keys("Esc"))
	v.add_child(top)
	v.add_child(UITheme.hsep())
	# Two columns: the command, and its shortcut (dim, right-aligned) so the eye can scan both.
	_pal_list = Tree.new()
	_pal_list.custom_minimum_size = Vector2(0, 340)
	_pal_list.focus_mode = Control.FOCUS_NONE
	_pal_list.hide_root = true
	_pal_list.columns = 2
	_pal_list.set_column_expand(0, true)
	_pal_list.set_column_expand(1, false)
	_pal_list.set_column_custom_minimum_width(1, 110)
	_pal_list.select_mode = Tree.SELECT_ROW
	_pal_list.scroll_horizontal_enabled = false
	_pal_list.add_theme_font_size_override("font_size", 13)
	_pal_list.add_theme_constant_override("draw_guides", 0)
	_pal_list.add_theme_constant_override("draw_relationship_lines", 0)
	_pal_list.add_theme_constant_override("v_separation", 6)
	_pal_list.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	_pal_list.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	_pal_list.item_activated.connect(func(): _run_palette(_pal_cur()))
	_pal_list.item_mouse_selected.connect(func(_at, _b): _run_palette(_pal_cur()))
	v.add_child(_pal_list)
	_pal_empty = UITheme.label("No matching command. Try fewer words.", "Small")
	_pal_empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pal_empty.visible = false
	v.add_child(_pal_empty)
	card.add_child(v)
	_palette.add_child(card)
	add_child(_palette)


func _palette_commands() -> Array:
	var c := []
	var bld := doc.kind == "building"
	if mode_name == "shape":
		c.append(["Apply shape", "Enter", func(): shape_ed.apply_shape()])
		c.append(["Discard shape changes", "Esc", func(): shape_ed.discard()])
		c.append(["Leave Shape (back to 3D)", "", func(): set_mode("props")])
	if bld:
		if floor_count() < 2:
			c.append(["Add a floor (upper floor + stairs)", "", add_floor])
		else:
			c.append(["Go to the ground floor", "PgDn", func(): _select_floor(0)])
			c.append(["Go to the upper floor", "PgUp", func(): _select_floor(1)])
			c.append(["See the floor below (toggle)", "", func(): _on_levels_menu(0)])
			c.append(["Move the stairs", "", func(): _on_levels_menu(1)])
			c.append(["Remove the upper floor", "", remove_floor])
		c.append(["Shape the building (footprint, doors, floors)", "", open_shape])
		c.append(["Roof", "", func(): _open_building_bar("roof")])
		c.append(["Signs", "", func(): _open_building_bar("signs")])
		c.append(["Show or hide the roof", "U", func(): set_roof(not ed.show_roof)])
	if doc.kind in ["building", "sky"]:
		c.append(["Location in the game", "", func(): _open_building_bar("place")])
	c.append(["Furnish: auto-fill rooms with props", "", func(): _open_building_bar("generate")])
	c.append(["Asset Browser: add props", "", func(): set_tab("library")])
	c.append(["Browse game building pieces", "", browse_game_building_pieces])
	c.append(["Raise selection", "Shift+PgUp", func(): ed.nudge(Vector3(0, 0, ed.snap_step))])
	c.append(["Lower selection", "Shift+PgDn", func(): ed.nudge(Vector3(0, 0, -ed.snap_step))])
	c.append(["Drop selection to the floor", "G", ed.drop_sel])
	c.append(["Duplicate selection", "Ctrl+D", ed.duplicate_sel])
	c.append(["Draw walls", "L", func(): set_wall_tool(true)])
	c.append(["Measure", "M", func():
		set_view("plan")
		plan.begin_measure()])
	c.append(["3D view", "Tab", func(): set_view("3d")])
	c.append(["Plan view", "Tab", func(): set_view("plan")])
	c.append(["Top view", "T", func():
		set_view("3d")
		view3d.top_view()])
	c.append(["Frame everything", "Home", _frame_active])
	c.append(["Undo", "Ctrl+Z", _do_undo])
	c.append(["Redo", "Ctrl+Y", _do_redo])
	c.append(["History", "", open_history])
	c.append(["Save now", "Ctrl+S", func():
		if ed.save(true):
			toast("Saved.", "ok", 1600)])
	c.append(["Build & Install", "", func(): _build(true)])
	c.append(["Build options and checks", "", open_build_popover])
	c.append(["Show the getting-started guide", "", show_guide])
	c.append(["Help and keyboard shortcuts", "?", func(): _toggle_help(true)])
	c.append(["Back to all rooms", "", go_home])
	return c


func open_palette() -> void:
	if _palette == null:
		return
	_pal_cmds = _palette_commands()
	_pal_edit.text = ""
	_fill_palette()
	_palette.visible = true
	_pal_edit.grab_focus()


func close_palette() -> void:
	if _palette:
		_palette.visible = false
		if _pal_edit.has_focus():
			_pal_edit.release_focus()


static func _pal_fuzzy(q: String, label: String) -> int:
	# Subsequence fuzzy match: returns a score (lower = better) or -1 for no match.
	var l := label.to_lower()
	var qi := 0
	var score := 0
	var last := -1
	for i in l.length():
		if qi >= q.length():
			break
		if l[i] == q[qi]:
			score += i - last - 1
			last = i
			qi += 1
	if qi < q.length():
		return -1
	return score


func _fill_palette() -> void:
	var q := _pal_edit.text.strip_edges().to_lower()
	_pal_list.clear()
	_pal_shown.clear()
	var root := _pal_list.create_item()
	var cmds := _pal_cmds.duplicate()
	if q == "":
		# Recent commands first.
		cmds.sort_custom(func(a, b):
			var ra: int = _pal_recent.find(a[0])
			var rb: int = _pal_recent.find(b[0])
			if ra != rb:
				return (ra if ra >= 0 else 999) < (rb if rb >= 0 else 999)
			return false)
	else:
		var scored := []
		for cmd in cmds:
			var sc := _pal_fuzzy(q.replace(" ", ""), str(cmd[0]))
			if sc >= 0:
				scored.append([sc, cmd])
		scored.sort_custom(func(a, b): return int(a[0]) < int(b[0]))
		cmds = scored.map(func(s): return s[1])
	for cmd in cmds:
		var label: String = cmd[0]
		var keys: String = cmd[1]
		var it := _pal_list.create_item(root)
		it.set_text(0, label)
		it.set_tooltip_text(0, label)
		it.set_text(1, keys)
		it.set_text_alignment(1, HORIZONTAL_ALIGNMENT_RIGHT)
		it.set_custom_color(1, UITheme.TEXT3)
		it.set_metadata(0, _pal_shown.size())
		_pal_shown.append(cmd)
	_pal_empty.visible = _pal_shown.is_empty()
	_pal_list.visible = not _pal_shown.is_empty()
	if not _pal_shown.is_empty():
		_pal_select(0)


func _pal_cur() -> int:
	var it := _pal_list.get_selected()
	return int(it.get_metadata(0)) if it else 0


func _pal_select(i: int) -> void:
	var root := _pal_list.get_root()
	if root == null or i < 0 or i >= root.get_child_count():
		return
	var it := root.get_child(i)
	it.select(0)
	_pal_list.scroll_to_item(it)


func _run_palette(idx: int) -> void:
	if idx < 0 or idx >= _pal_shown.size():
		return
	var cmd: Array = _pal_shown[idx]
	_pal_recent.erase(cmd[0])
	_pal_recent.push_front(cmd[0])
	if _pal_recent.size() > 6:
		_pal_recent.resize(6)
	close_palette()
	(cmd[2] as Callable).call()


func _palette_key(ke: InputEventKey) -> bool:
	match ke.keycode:
		KEY_ESCAPE:
			close_palette()
			return true
		KEY_DOWN, KEY_UP:
			if _pal_shown.is_empty():
				return true
			_pal_select(clampi(_pal_cur() + (1 if ke.keycode == KEY_DOWN else -1), 0, _pal_shown.size() - 1))
			return true
		KEY_ENTER, KEY_KP_ENTER:
			_run_palette(_pal_cur())
			return true
	return false
