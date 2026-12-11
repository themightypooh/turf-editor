## Home screen, variant C (docs/workflow.md, values from docs/ui-system.md):
##   logo + TURF on top, New room and Open map as two equal 360 x 280 tiles, a smaller Open... under
##   them, and the game folder as one quiet line at the bottom with a Change link.
##   Open... slides a 560 px list of saved rooms and areas in from the right (newest first).
##   New room asks for a name in a centred "Name your room" popup, then opens a plain empty room.
## Nothing on this screen is smaller than 18 px.
class_name HomeScreen
extends Control

signal open_room(dir: String)
signal game_library_changed
signal open_map

# docs/ui-system.md colours
const BG := Color("0f1016")
const PANEL := Color("1c1e27")
const CARD := Color("252833")
const CARD_HOVER := Color("2c303b")
const BUTTON := Color("30343f")
const BUTTON_HOVER := Color("3a3f4d")
const TEXT := Color("f2f3f6")
const TEXT2 := Color("b8bfcc")
const LINE := Color("6b7385")
const DIVIDER := Color("3a3f4c")
const PRIMARY := Color("c81a77")
const PRIMARY_HOVER := Color("d8288a")
const ACCENT := Color("ff3ea5")
const SELECTED_BG := Color("3a1a2c")
const FOCUS := Color("ff8fcf")
const OK_TEXT := Color("6fe3aa")
const DANGER_TEXT := Color("ff9a9e")
const SHEET_W := 560.0

var _err_lbl: Label
var _rooms: PackedStringArray = []
var _probe := RoomDoc.new()

# the Open... side sheet
var _sheet: PanelContainer
var _sheet_list: VBoxContainer
var _sheet_open: Button
var _sheet_empty: Label
var _sheet_pick := ""
var _sheet_tw: Tween

# the "Name your room" popup
var _name_layer: Control
var _name_edit: LineEdit
var _name_err: Label

# rename / delete confirm
var _ask_dlg: ConfirmationDialog
var _ask_edit: LineEdit
var _ask_lbl: Label
var _ask_cb: Callable

# game folder + prop loading (bottom line)
var _ml := ModelLoad.new()
var _chooser: LoadChooser
var _ld_was_busy := false
var _ml_status: Label
var _ml_btn: Button         # Load props / Load more
var _ml_change: Button      # Change (pick another game folder)
var _ml_stop: Button
var _ml_progress: ProgressBar
var _ml_percent: Label
var _ml_poll := 0.0
var _ml_tick := 0.0
var _game_dlg: FileDialog
## The 3D map build (MapBuild) and the in-window question card over Home.
var _mb_btn: Button
var _mb_status: Label
var _mb_progress: ProgressBar
var _mb_stop: Button
var _card: Control
var _card_title: Label
var _card_text: Label
var _card_yes: Button
var _card_no: Button
var _card_yes_cb: Callable
var _card_no_cb: Callable
var _mb_poll := 0.0
var _mb_was_busy := false


func _init() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


static func preview_path(dir: String) -> String:
	## The editor may save a picture of the room here.
	return dir.path_join(".preview.webp")


static func svg_tex(svg: String, scale := 1.0) -> Texture2D:
	var img := Image.new()
	if img.load_svg_from_string(svg, scale) != OK:
		return null
	return ImageTexture.create_from_image(img)


# ---------------------------------------------------------------- small builders
static func _lbl(t: String, px: int, weight := 400, col := TEXT) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_override("font", UITheme.font(weight))
	l.add_theme_font_size_override("font_size", px)
	l.add_theme_color_override("font_color", col)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


static func _sb(bg: Color, border := Color.TRANSPARENT, bw := 2, radius := 8, pad := Vector4(16, 8, 16, 8)) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(bw if border.a > 0.0 else 0)
	s.set_corner_radius_all(radius)
	s.content_margin_left = pad.x
	s.content_margin_top = pad.y
	s.content_margin_right = pad.z
	s.content_margin_bottom = pad.w
	return s


static func _focus_ring(radius := 8) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.draw_center = false
	s.border_color = FOCUS
	s.set_border_width_all(3)
	s.set_corner_radius_all(radius + 3)
	s.expand_margin_left = 3
	s.expand_margin_top = 3
	s.expand_margin_right = 3
	s.expand_margin_bottom = 3
	return s


## A 56 px button: kind "primary" (pink fill, white text) or "" (normal).
static func _btn(t: String, kind := "", h := 56, px := 20) -> Button:
	var b := Button.new()
	b.text = t
	b.custom_minimum_size = Vector2(0, h)
	b.focus_mode = Control.FOCUS_ALL
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.add_theme_font_override("font", UITheme.font(600))
	b.add_theme_font_size_override("font_size", px)
	var fill := PRIMARY if kind == "primary" else BUTTON
	var hover := PRIMARY_HOVER if kind == "primary" else BUTTON_HOVER
	var edge := PRIMARY if kind == "primary" else LINE
	b.add_theme_stylebox_override("normal", _sb(fill, edge))
	b.add_theme_stylebox_override("hover", _sb(hover, edge))
	b.add_theme_stylebox_override("pressed", _sb(hover, ACCENT))
	b.add_theme_stylebox_override("disabled", _sb(Color(fill, 0.5), Color(edge, 0.5)))
	b.add_theme_stylebox_override("focus", _focus_ring())
	for k in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(k, Color.WHITE if kind == "primary" else TEXT)
	b.add_theme_color_override("font_disabled_color", TEXT2)
	return b


## A flat text link in the focus pink (18 px), used on the bottom line.
static func _link(t: String) -> Button:
	var b := Button.new()
	b.text = t
	b.flat = true
	b.focus_mode = Control.FOCUS_ALL
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.custom_minimum_size = Vector2(48, 48)
	b.add_theme_font_override("font", UITheme.font(600))
	b.add_theme_font_size_override("font_size", 18)
	for k in ["font_color", "font_focus_color"]:
		b.add_theme_color_override(k, FOCUS)
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	b.add_theme_color_override("font_pressed_color", Color.WHITE)
	b.add_theme_stylebox_override("focus", _focus_ring())
	for k in ["normal", "hover", "pressed"]:
		b.add_theme_stylebox_override(k, _sb(Color.TRANSPARENT, Color.TRANSPARENT, 0, 8, Vector4(8, 4, 8, 4)))
	return b


# ---------------------------------------------------------------- layout
func _ready() -> void:
	var bg := ColorRect.new()
	bg.color = BG
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	# the centred column: title block, the two big tiles, Open...
	var cc := CenterContainer.new()
	cc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	cc.offset_bottom = -96   # keep clear of the game folder line
	add_child(cc)
	var col := UITheme.col(48)
	cc.add_child(col)

	var title := UITheme.row(16)
	title.alignment = BoxContainer.ALIGNMENT_CENTER
	var logo := TextureRect.new()
	logo.texture = Brand.logo(128, 64)
	logo.custom_minimum_size = Vector2(64, 64)
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	title.add_child(logo)
	title.add_child(_lbl("TURF", 48, 700))
	col.add_child(title)

	var tiles := UITheme.row(24)
	tiles.alignment = BoxContainer.ALIGNMENT_CENTER
	tiles.add_child(_tile("plus", "New room", "Start an empty room", _ask_new_room))
	tiles.add_child(_tile("map-pin", "Open map", "The whole island in 3D", open_map.emit))
	col.add_child(tiles)

	var open_btn := _btn("Open…", "", 56, 22)
	open_btn.name = "OpenSaved"
	open_btn.custom_minimum_size.x = 360
	open_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	open_btn.tooltip_text = "Your saved rooms and areas"
	open_btn.pressed.connect(_show_sheet)
	col.add_child(open_btn)

	_err_lbl = _lbl("", 18, 400, DANGER_TEXT)
	_err_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_err_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_err_lbl.custom_minimum_size.x = 744
	col.add_child(_err_lbl)

	_build_status_line()
	_build_sheet()
	_build_name_popup()
	_build_ask_dialog()
	_build_card()
	refresh_rooms()
	_mb_refresh()
	_first_run()


## One of the two big 360 x 280 tiles: pink icon, 36 px label, one 20 px line.
func _tile(icon: String, label: String, sub: String, cb: Callable) -> Button:
	var b := Button.new()
	b.name = label.replace(" ", "")
	b.custom_minimum_size = Vector2(360, 280)
	b.focus_mode = Control.FOCUS_ALL
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.tooltip_text = sub
	b.add_theme_stylebox_override("normal", _sb(CARD, LINE, 3, 10))
	b.add_theme_stylebox_override("hover", _sb(CARD_HOVER, ACCENT, 3, 10))
	b.add_theme_stylebox_override("pressed", _sb(SELECTED_BG, ACCENT, 3, 10))
	b.add_theme_stylebox_override("focus", _focus_ring(10))
	var v := UITheme.col(16)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ic := UITheme.icon_rect(icon, 72, ACCENT)
	ic.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	v.add_child(ic)
	var l := _lbl(label, 36, 700)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(l)
	var s := _lbl(sub, 20, 400, TEXT2)
	s.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(s)
	b.add_child(v)
	b.pressed.connect(cb)
	return b


## The game folder line, 32 px from the bottom: status, Load props, Change, and progress while loading.
func _build_status_line() -> void:
	var bar := UITheme.col(8)
	bar.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	bar.grow_horizontal = Control.GROW_DIRECTION_BOTH
	bar.grow_vertical = Control.GROW_DIRECTION_BEGIN
	bar.offset_bottom = -32
	add_child(bar)
	var row := UITheme.row(8)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	_ml_status = _lbl("", 18, 400, TEXT2)
	_ml_status.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_ml_status)
	_ml_btn = _link("Load props")
	_ml_btn.tooltip_text = "Choose which groups of game props to load"
	_ml_btn.pressed.connect(_ml_pressed)
	row.add_child(_ml_btn)
	_ml_change = _link("Change")
	_ml_change.tooltip_text = "Pick a different game folder (the one with levels.rpf in it)"
	_ml_change.pressed.connect(_pick_game_folder)
	row.add_child(_ml_change)
	_mb_btn = _link("Build map")
	_mb_btn.tooltip_text = "Build the 3D island from your game, so you can edit areas on the map"
	_mb_btn.pressed.connect(ask_build_map)
	row.add_child(_mb_btn)
	_ml_stop = _link("Stop")
	_ml_stop.tooltip_text = "Stop loading (you can pick it up again later)"
	_ml_stop.pressed.connect(_stop_loading)
	row.add_child(_ml_stop)
	bar.add_child(row)
	var prow := UITheme.row(12)
	prow.alignment = BoxContainer.ALIGNMENT_CENTER
	_ml_progress = ProgressBar.new()
	_ml_progress.custom_minimum_size = Vector2(480, 12)
	_ml_progress.show_percentage = false
	_ml_progress.add_theme_stylebox_override("background", _sb(PANEL, LINE, 1, 6, Vector4.ZERO))
	_ml_progress.add_theme_stylebox_override("fill", _sb(ACCENT, Color.TRANSPARENT, 0, 6, Vector4.ZERO))
	_ml_progress.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	prow.add_child(_ml_progress)
	_ml_percent = _lbl("", 18, 600)
	_ml_percent.custom_minimum_size.x = 56
	prow.add_child(_ml_percent)
	bar.add_child(prow)
	var mrow := UITheme.row(12)
	mrow.alignment = BoxContainer.ALIGNMENT_CENTER
	_mb_status = _lbl("", 18, 400, TEXT2)
	_mb_status.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	mrow.add_child(_mb_status)
	_mb_progress = ProgressBar.new()
	_mb_progress.custom_minimum_size = Vector2(320, 12)
	_mb_progress.show_percentage = false
	_mb_progress.add_theme_stylebox_override("background", _sb(PANEL, LINE, 1, 6, Vector4.ZERO))
	_mb_progress.add_theme_stylebox_override("fill", _sb(ACCENT, Color.TRANSPARENT, 0, 6, Vector4.ZERO))
	_mb_progress.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	mrow.add_child(_mb_progress)
	_mb_stop = _link("Stop")
	_mb_stop.tooltip_text = "Stop building the map (Build map picks up where it left off)"
	_mb_stop.pressed.connect(func(): MapBuild.current().stop())
	mrow.add_child(_mb_stop)
	bar.add_child(mrow)


# ---------------------------------------------------------------- rooms list
func refresh_rooms() -> void:
	_rooms = RoomDoc.list_rooms()
	if _sheet_list:
		_fill_sheet()
	_ml_refresh()


func _room_edited(dir: String) -> int:
	var t := 0
	for f in ["layout.json", "interior.json", "source.json"]:
		var p := dir.path_join(f)
		if FileAccess.file_exists(p):
			t = maxi(t, FileAccess.get_modified_time(p))
	return t


func _room_kind(dir: String) -> String:
	var src = RoomDoc.read_json(dir.path_join("source.json"), {})
	var it = RoomDoc.read_json(dir.path_join("interior.json"), {})
	var k := ""
	if typeof(it) == TYPE_DICTIONARY:
		k = str(it.get("kind", ""))
	if k == "" and typeof(src) == TYPE_DICTIONARY:
		k = str(src.get("kind", ""))
	return "Area" if k == "area" else "Room"


static func _ago(t: int) -> String:
	if t <= 0:
		return "never edited"
	var d := int(Time.get_unix_time_from_system()) - t
	if d < 90:
		return "edited just now"
	if d < 3600:
		return "edited %d min ago" % (d / 60)
	if d < 86400:
		var h := d / 3600
		return "edited %d hour%s ago" % [h, "" if h == 1 else "s"]
	if d < 86400 * 14:
		var n := d / 86400
		return "edited %d day%s ago" % [n, "" if n == 1 else "s"]
	return "edited " + Time.get_date_string_from_unix_time(t)


# ---------------------------------------------------------------- Open... side sheet
func _build_sheet() -> void:
	_sheet = PanelContainer.new()
	_sheet.name = "OpenSheet"
	var st := _sb(PANEL, Color.TRANSPARENT, 0, 0, Vector4(32, 32, 32, 32))
	st.border_color = ACCENT
	st.border_width_left = 3
	_sheet.add_theme_stylebox_override("panel", st)
	_sheet.anchor_left = 1.0
	_sheet.anchor_right = 1.0
	_sheet.anchor_top = 0.0
	_sheet.anchor_bottom = 1.0
	_sheet.offset_left = 0
	_sheet.offset_right = SHEET_W
	_sheet.visible = false
	add_child(_sheet)
	var v := UITheme.col(24)
	_sheet.add_child(v)
	var head := UITheme.row(8)
	var t := _lbl("Open", 30, 700)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(t)
	var folder := _link("Folder")
	folder.tooltip_text = "Show your rooms folder in Explorer"
	folder.pressed.connect(func(): OS.shell_show_in_file_manager(ProjectSettings.globalize_path(RoomDoc.rooms_dir())))
	head.add_child(folder)
	var close := _btn("Close", "", 48, 20)
	close.custom_minimum_size.x = 112
	close.pressed.connect(_hide_sheet)
	head.add_child(close)
	v.add_child(head)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(scroll)
	_sheet_list = UITheme.col(8)
	_sheet_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_sheet_list)
	_sheet_empty = _lbl("Nothing saved yet. Make a New room or Open map to start.", 20, 400, TEXT2)
	_sheet_empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_sheet_empty)
	_sheet_open = _btn("Open", "primary", 64, 22)
	_sheet_open.pressed.connect(func():
		if _sheet_pick != "":
			_open_saved(_sheet_pick))
	v.add_child(_sheet_open)


func _fill_sheet() -> void:
	for c in _sheet_list.get_children():
		c.queue_free()
	var items := []
	for r in _rooms:
		var dir := RoomDoc.rooms_dir().path_join(r)
		items.append({"dir": dir, "t": _room_edited(dir)})
	items.sort_custom(func(a, b): return a.t > b.t)
	var still_there := false
	for it in items:
		_sheet_list.add_child(_sheet_row(it.dir, it.t))
		if it.dir == _sheet_pick:
			still_there = true
	if not still_there:
		_sheet_pick = items[0].dir if not items.is_empty() else ""
	_sheet_empty.visible = items.is_empty()
	_sheet_open.disabled = _sheet_pick == ""
	_mark_pick()


func _sheet_row(dir: String, t: int) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(0, 80)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.focus_mode = Control.FOCUS_ALL
	b.toggle_mode = true
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.tooltip_text = dir
	b.set_meta("dir", dir)
	b.add_theme_stylebox_override("normal", _sb(CARD, CARD, 3, 8))
	b.add_theme_stylebox_override("hover", _sb(CARD_HOVER, CARD_HOVER, 3, 8))
	b.add_theme_stylebox_override("pressed", _sb(SELECTED_BG, ACCENT, 3, 8))
	b.add_theme_stylebox_override("hover_pressed", _sb(SELECTED_BG, ACCENT, 3, 8))
	b.add_theme_stylebox_override("focus", _focus_ring())
	var m := MarginContainer.new()
	m.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for k in ["left", "right"]:
		m.add_theme_constant_override("margin_" + k, 20)
	var v := UITheme.col(4)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var nm := _lbl(dir.get_file(), 22, 700)
	nm.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	v.add_child(nm)
	v.add_child(_lbl("%s · %s" % [_room_kind(dir), _ago(t)], 18, 400, TEXT2))
	m.add_child(v)
	b.add_child(m)
	b.pressed.connect(func():
		_sheet_pick = dir
		_mark_pick())
	b.gui_input.connect(func(ev):
		if ev is InputEventMouseButton and ev.pressed:
			if ev.button_index == MOUSE_BUTTON_LEFT and ev.double_click:
				_open_saved(dir)
			elif ev.button_index == MOUSE_BUTTON_RIGHT:
				_row_menu(dir, b.get_screen_transform() * ev.position))
	return b


func _mark_pick() -> void:
	for c in _sheet_list.get_children():
		if c is Button and c.has_meta("dir"):
			(c as Button).set_pressed_no_signal(str(c.get_meta("dir")) == _sheet_pick)
	_sheet_open.disabled = _sheet_pick == ""


func _show_sheet() -> void:
	_fill_sheet()
	_sheet.visible = true
	if _sheet_tw:
		_sheet_tw.kill()
	_sheet_tw = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_sheet_tw.tween_property(_sheet, "offset_left", -SHEET_W, 0.22)
	_sheet_tw.parallel().tween_property(_sheet, "offset_right", 0.0, 0.22)
	_sheet_open.grab_focus.call_deferred()


func _hide_sheet() -> void:
	if not _sheet.visible:
		return
	if _sheet_tw:
		_sheet_tw.kill()
	_sheet_tw = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	_sheet_tw.tween_property(_sheet, "offset_left", 0.0, 0.18)
	_sheet_tw.parallel().tween_property(_sheet, "offset_right", SHEET_W, 0.18)
	_sheet_tw.tween_callback(func(): _sheet.visible = false)


func _open_saved(dir: String) -> void:
	_hide_sheet()
	open_room.emit(dir)


func _row_menu(dir: String, at: Vector2) -> void:
	var pm := PopupMenu.new()
	pm.add_theme_font_size_override("font_size", 20)
	add_child(pm)
	pm.add_item("Open", 0)
	pm.add_item("Rename…", 1)
	pm.add_item("Duplicate", 2)
	pm.add_item("Show in Explorer", 3)
	pm.add_separator()
	pm.add_item("Delete…", 4)
	pm.id_pressed.connect(_row_action.bind(dir))
	pm.popup_hide.connect(func(): pm.queue_free.call_deferred())
	pm.position = Vector2i(at) + get_window().position
	pm.popup()


func _row_action(id: int, dir: String) -> void:
	match id:
		0:
			_open_saved(dir)
		1:
			_rename(dir)
		2:
			_duplicate(dir)
		3:
			OS.shell_show_in_file_manager(ProjectSettings.globalize_path(dir))
		4:
			_delete(dir)


# ---------------------------------------------------------------- New room popup
func _build_name_popup() -> void:
	_name_layer = Control.new()
	_name_layer.name = "NameRoom"
	_name_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_name_layer.visible = false
	add_child(_name_layer)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.78)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.gui_input.connect(func(ev):
		if ev is InputEventMouseButton and ev.pressed:
			_name_layer.visible = false)
	_name_layer.add_child(dim)
	var cc := CenterContainer.new()
	cc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	cc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_name_layer.add_child(cc)
	var p := PanelContainer.new()
	p.custom_minimum_size.x = 640
	p.add_theme_stylebox_override("panel", _sb(PANEL, LINE, 2, 10, Vector4(32, 32, 32, 32)))
	cc.add_child(p)
	var v := UITheme.col(20)
	p.add_child(v)
	v.add_child(_lbl("Name your room", 30, 700))
	_name_edit = LineEdit.new()
	_name_edit.custom_minimum_size.y = 64
	_name_edit.add_theme_font_override("font", UITheme.font(400))
	_name_edit.add_theme_font_size_override("font_size", 28)
	_name_edit.add_theme_color_override("font_color", TEXT)
	_name_edit.add_theme_stylebox_override("normal", _sb(BG, LINE, 2, 8))
	_name_edit.add_theme_stylebox_override("focus", _sb(BG, FOCUS, 3, 8))
	_name_edit.text_submitted.connect(func(_t): _create_room())
	v.add_child(_name_edit)
	v.add_child(_lbl("You can change its shape and size inside the editor.", 20, 400, TEXT2))
	_name_err = _lbl("", 18, 400, DANGER_TEXT)
	_name_err.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_name_err)
	var row := UITheme.row(12)
	row.alignment = BoxContainer.ALIGNMENT_END
	var cancel := _btn("Cancel")
	cancel.custom_minimum_size.x = 140
	cancel.pressed.connect(func(): _name_layer.visible = false)
	row.add_child(cancel)
	var ok := _btn("Create room", "primary")
	ok.custom_minimum_size.x = 200
	ok.pressed.connect(_create_room)
	row.add_child(ok)
	v.add_child(row)


func _ask_new_room() -> void:
	_err_lbl.text = ""
	var k := 1
	while DirAccess.dir_exists_absolute(RoomDoc.rooms_dir().path_join(slug_of("Room %d" % k))):
		k += 1
	_name_edit.text = "Room %d" % k
	_name_err.text = ""
	_name_layer.visible = true
	_name_edit.grab_focus()
	_name_edit.select_all()


func _create_room() -> void:
	var slug := slug_of(_name_edit.text)
	if slug == "":
		_name_err.text = "Type a name first."
		return
	var work := RoomDoc.rooms_dir().path_join(slug)
	if DirAccess.dir_exists_absolute(work):
		_name_err.text = "There is already a room called %s." % slug
		return
	var err := RoomCreator.create_blank(work, slug.replace("-", "_"), 4.0)
	if err != "":
		_name_err.text = err
		return
	_name_layer.visible = false
	refresh_rooms()
	open_room.emit(work)


func _unhandled_key_input(ev: InputEvent) -> void:
	if not is_visible_in_tree() or not (ev is InputEventKey and ev.pressed and ev.keycode == KEY_ESCAPE):
		return
	if _name_layer.visible:
		_name_layer.visible = false
		get_viewport().set_input_as_handled()
	elif _sheet.visible:
		_hide_sheet()
		get_viewport().set_input_as_handled()


static func slug_of(raw: String) -> String:
	return RegEx.create_from_string("[^a-z0-9_-]+").sub(raw.strip_edges().to_lower(), "-", true).trim_prefix("-").trim_suffix("-")


# ---------------------------------------------------------------- rename / duplicate / delete
func _build_ask_dialog() -> void:
	_ask_dlg = ConfirmationDialog.new()
	_ask_dlg.min_size = Vector2i(560, 0)
	_ask_dlg.add_theme_font_size_override("font_size", 20)
	var v := UITheme.col(12)
	_ask_lbl = _lbl("", 20)
	_ask_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_ask_lbl.custom_minimum_size.x = 520
	v.add_child(_ask_lbl)
	_ask_edit = LineEdit.new()
	_ask_edit.custom_minimum_size.y = 48
	_ask_edit.add_theme_font_size_override("font_size", 22)
	_ask_edit.text_submitted.connect(func(_t): _ask_dlg.hide(); _ask_done())
	v.add_child(_ask_edit)
	_ask_dlg.add_child(v)
	_ask_dlg.confirmed.connect(_ask_done)
	add_child(_ask_dlg)


func _ask_done() -> void:
	if _ask_cb.is_valid():
		var cb := _ask_cb
		_ask_cb = Callable()
		cb.call(_ask_edit.text)


func _ask(title: String, prompt: String, text: Variant, ok: String, cb: Callable) -> void:
	_ask_dlg.title = title
	_ask_lbl.text = prompt
	_ask_edit.visible = text != null
	_ask_edit.text = str(text) if text != null else ""
	_ask_dlg.ok_button_text = ok
	_ask_cb = cb
	_ask_dlg.reset_size()
	_ask_dlg.popup_centered(Vector2i(560, 0))
	if text != null:
		_ask_edit.grab_focus()
		_ask_edit.select_all()


func _rename(dir: String) -> void:
	_ask("Rename", "New folder name (letters, digits, - and _):", dir.get_file(), "Rename", func(t: String):
		var slug := slug_of(t)
		if slug == "" or slug == dir.get_file():
			return
		var to := dir.get_base_dir().path_join(slug)
		if DirAccess.dir_exists_absolute(to):
			_err_lbl.text = "There is already a room called %s." % slug
			return
		var e := DirAccess.rename_absolute(dir, to)
		_err_lbl.text = "" if e == OK else "Could not rename %s (%s). Is it open somewhere?" % [dir.get_file(), error_string(e)]
		if e == OK and _sheet_pick == dir:
			_sheet_pick = to
		refresh_rooms())


## Folder links (junctions) directly inside a room: {name: target}. The rooms' assets folders are junctions
## to a shared folder: never copy or delete through them.
static func links_in(dir: String) -> Dictionary:
	var out := []
	var res := {}
	OS.execute("cmd", ["/c", "dir", "/AL", ProjectSettings.globalize_path(dir).replace("/", "\\")], out)
	var re := RegEx.create_from_string("<(?:JUNCTION|SYMLINKD)>\\s+(.+?)\\s+\\[(.+)\\]")
	for chunk in out:
		for line in str(chunk).split("\n"):
			var m := re.search(line)
			if m:
				res[m.get_string(1).strip_edges()] = m.get_string(2).strip_edges()
	return res


func _duplicate(dir: String) -> void:
	var base := dir.get_file() + "-copy"
	var nm := base
	var k := 2
	while DirAccess.dir_exists_absolute(dir.get_base_dir().path_join(nm)):
		nm = "%s-%d" % [base, k]
		k += 1
	var to := dir.get_base_dir().path_join(nm)
	var links := links_in(dir)
	DirAccess.make_dir_recursive_absolute(to)
	var d := DirAccess.open(dir)
	for f in d.get_files():
		DirAccess.copy_absolute(dir.path_join(f), to.path_join(f))
	for sub in d.get_directories():
		if links.has(sub):
			OS.execute("cmd", ["/c", "mklink", "/J", to.path_join(sub).replace("/", "\\"), str(links[sub])])
		elif sub == "assets":
			# a room with its own exported models: share them, never copy (they are big)
			OS.execute("cmd", ["/c", "mklink", "/J", to.path_join(sub).replace("/", "\\"), ProjectSettings.globalize_path(dir.path_join(sub)).replace("/", "\\")])
		elif sub == "custom":
			_copy_tree(dir.path_join(sub), to.path_join(sub))
		# mod\ (build output), .history and anything else are not copied
	refresh_rooms()


static func _copy_tree(from: String, to: String) -> void:
	DirAccess.make_dir_recursive_absolute(to)
	var d := DirAccess.open(from)
	if d == null:
		return
	for f in d.get_files():
		DirAccess.copy_absolute(from.path_join(f), to.path_join(f))
	for sub in d.get_directories():
		_copy_tree(from.path_join(sub), to.path_join(sub))


func _delete(dir: String) -> void:
	_ask("Delete", "Move [%s] to the Recycle Bin? You can restore it from there." % dir.get_file(), null, "Move to Recycle Bin", func(_t):
		# unlink the shared folders first, so the bin never takes (or empties) what they point to
		for nm in links_in(dir):
			OS.execute("cmd", ["/c", "rmdir", ProjectSettings.globalize_path(dir.path_join(nm)).replace("/", "\\")])
		if not links_in(dir).is_empty():
			_err_lbl.text = "Not deleted: could not unlink a shared folder inside %s." % dir.get_file()
			return
		var e := OS.move_to_trash(ProjectSettings.globalize_path(dir))
		_err_lbl.text = "" if e == OK else "Could not move %s to the Recycle Bin (%s)." % [dir.get_file(), error_string(e)]
		refresh_rooms())


# ---------------------------------------------------------------- game folder + prop loading
func _process(dt: float) -> void:
	var ld := PropLoader.current()
	var ld_busy := ld != null and ld.busy()
	if ld_busy or _ld_was_busy:
		_ml_poll += dt
		_ml_tick += dt
		if _ml_poll >= 0.5 or (_ld_was_busy and not ld_busy):
			_ml_poll = 0.0
			if _ld_was_busy and not ld_busy:
				game_library_changed.emit()
			_ld_was_busy = ld_busy
			_ml_refresh()
			if ld and not ld.error.is_empty():
				_err_lbl.text = ld.error
	var mb := MapBuild.current()
	if mb.busy() or _mb_was_busy:
		_mb_poll += dt
		if _mb_poll >= 0.5:
			_mb_poll = 0.0
			if _mb_was_busy and not mb.busy() and mb.error == "":
				_err_lbl.text = ""
				_show_card("The map is built", "Open map shows the whole island in 3D. Click anywhere on it and pick Edit area.",
					"Open map", "", open_map.emit)
			_mb_was_busy = mb.busy()
			_mb_refresh()
	if _ml.busy():
		_ml_poll += dt
		_ml_tick += dt
		if _ml_poll >= 0.5:
			_ml_poll = 0.0
			var before := _ml.step
			_ml.poll()
			if before == "extract" and _ml.step != "extract":
				game_library_changed.emit()
			_ml_refresh()
			if not _ml.error.is_empty():
				_err_lbl.text = _ml.error


func _mb_refresh() -> void:
	if _mb_status == null:
		return
	var mb := MapBuild.current()
	var running := mb.busy()
	_mb_status.get_parent().visible = running or mb.error != ""
	_mb_progress.visible = running
	_mb_stop.visible = running
	_mb_btn.visible = not running and ModelLoad.saved_game() != "" and not MapBuild.built()
	if running:
		var secs := mb.elapsed_seconds()
		_mb_status.text = "Building the map: %s · %d%% · %d:%02d:%02d" % [mb.status(), int(mb.percent()),
			secs / 3600, secs / 60 % 60, secs % 60]
		_mb_progress.value = mb.percent()
	elif mb.error != "":
		_mb_status.text = mb.error


func _ml_refresh() -> void:
	if _ml_status == null or not is_instance_valid(_ml_status):
		return
	var ld := PropLoader.current()
	var ld_busy := ld != null and ld.busy()
	var busy := _ml.busy() or ld_busy
	var n := ModelLoad.loaded_count()
	var game := ModelLoad.saved_game()
	var pct := ld.progress() * 100.0 if ld_busy else _ml.progress_percent()
	var show_bar := busy and (ld_busy or _ml.step != "coverage")
	_ml_progress.get_parent().visible = show_bar
	_ml_progress.value = pct
	_ml_percent.text = "%d%%" % int(floor(pct))
	_ml_stop.visible = busy
	_ml_btn.visible = not busy and game != ""
	_ml_change.visible = not busy
	if busy:
		_ml_status.text = _ml_busy_text()
		return
	if game == "":
		_ml_status.text = "No game folder yet."
		_ml_change.text = "Choose game folder"
		return
	_ml_change.text = "Change"
	var shown := game if game.length() <= 48 else "…" + game.right(46)
	if n > 0:
		_ml_status.text = "Game folder: %s · %s props loaded" % [shown, _fmt_num(n)]
		_ml_btn.text = "Load more"
	else:
		_ml_status.text = "Game folder: %s · no props loaded yet" % shown
		_ml_btn.text = "Load props"


func _ml_busy_text() -> String:
	var ld := PropLoader.current()
	if ld != null and ld.busy():
		var el := ld.elapsed_seconds()
		var eta := ld.eta_seconds()
		var left := "" if eta < 0 else " · about %s left" % LoadChooser._time(eta)
		var done := " %s of %s props" % [_fmt_num(ld.extracted + ld.failed), _fmt_num(ld.total)] if ld.total > 0 else ""
		return "%s%s%s · %02d:%02d%s" % [ld.stage_text(), ".".repeat(1 + int(_ml_tick * 2.0) % 3), done, el / 60, el % 60, left]
	var secs := _ml.elapsed_seconds()
	var elapsed := "%02d:%02d" % [secs / 60, secs % 60]
	if _ml.step == "coverage":
		return "Starter props ready. Indexing the rest of the game · %s" % elapsed
	if _ml.step == "index":
		return "Finding props in the game · %s" % elapsed
	return "Loading the starter props · %s of %s · %s" % [_fmt_num(_ml.last_count), _fmt_num(_ml.total_count), elapsed]


func _stop_loading() -> void:
	_ml.stop()
	if PropLoader.current():
		PropLoader.current().stop()
	_ml_refresh()


func _ml_pressed() -> void:
	_err_lbl.text = ""
	var g := ModelLoad.saved_game()
	if g != "":
		_open_chooser(g)
	else:
		_pick_game_folder()


func _pick_game_folder() -> void:
	_err_lbl.text = ""
	if _game_dlg == null:
		_game_dlg = FileDialog.new()
		_game_dlg.file_mode = FileDialog.FILE_MODE_OPEN_DIR
		_game_dlg.access = FileDialog.ACCESS_FILESYSTEM
		_game_dlg.use_native_dialog = true
		_game_dlg.title = "Pick your game folder (the one with levels.rpf in it)"
		_game_dlg.dir_selected.connect(_ml_game_picked)
		add_child(_game_dlg)
	_game_dlg.popup_centered_ratio(0.6)


func _ml_game_picked(d: String) -> void:
	if not FileAccess.file_exists(d.path_join(ModelLoad.ARCHIVE)):
		_err_lbl.text = "That folder doesn't look like the game: no %s in it." % ModelLoad.ARCHIVE
		if _card.visible:
			_card_text.text = _err_lbl.text + " Pick the folder that has it."
		return
	var cf := ModelLoad.load_cfg()
	cf.set_value("library", "game", d)
	ModelLoad.save_cfg(cf)
	_ml_refresh()
	_mb_refresh()
	if MapBuild.built() or MapBuild.current().busy():
		_hide_card()
		_open_chooser(d)
		return
	_show_card("Build the map too?",
		"Build the 3D island map so you can pick any spot on it and edit that area? It's built from your own game "
		+ "files and takes a while (up to about an hour). You can keep using TURF meanwhile.\n\nNo: TURF just loads "
		+ "the game props now. You can build the map later with Build map on this screen.",
		"Yes, build it", "No, just the props",
		func(): _start_map_build(); _open_chooser(d),
		func(): _open_chooser(d))


## "What should TURF load?", then the bulk load of what was picked.
func _open_chooser(game_dir: String) -> void:
	if _chooser == null:
		_chooser = LoadChooser.new()
		add_child(_chooser)
		_chooser.chosen.connect(func(groups: Array, full: bool):
			var err := PropLoader.get_or_make(get_tree()).start(ModelLoad.saved_game(), groups, full)
			if err != "":
				_err_lbl.text = err
			_ld_was_busy = true
			_ml_refresh())
	_chooser.open()


static func _fmt_num(n: int) -> String:
	var s := str(n)
	var out := ""
	while s.length() > 3:
		out = "," + s.right(3) + out
		s = s.left(s.length() - 3)
	return s + out


# ------------------------------------------------------------ first run and map build
## Nothing works until TURF knows where the game is: the first thing a new player sees.
func _first_run() -> void:
	if ModelLoad.saved_game() == "":
		_show_card("Point TURF at your game", "TURF builds everything from your own copy of the game. Pick your game "
			+ "folder (the one with levels.rpf in it) to start. Nothing works until you do.",
			"Choose game folder", "", _pick_game_folder, Callable(), true)


## The Map tile or Build map, while there's no 3D island yet.
func ask_build_map() -> void:
	var mb := MapBuild.current()
	if mb.busy():
		_show_card("The map is still building", "%d%% done: %s. Open map works once it's finished." % [int(mb.percent()),
			mb.status()], "OK", "", Callable())
		return
	if ModelLoad.saved_game() == "":
		_first_run()
		return
	_show_card("Build the map?", "The 3D island is built from your own game files. It takes a while (up to about an "
		+ "hour); you can keep using TURF meanwhile.", "Build map", "Not now", _start_map_build, Callable())


func _start_map_build() -> void:
	var err := MapBuild.current().start()
	if err != "":
		_err_lbl.text = err
	_mb_was_busy = true
	_mb_refresh()


func _build_card() -> void:
	_card = Control.new()
	_card.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_card.mouse_filter = Control.MOUSE_FILTER_STOP
	_card.visible = false
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_card.add_child(dim)
	var cc := CenterContainer.new()
	cc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_card.add_child(cc)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _sb(PANEL, LINE, 1, 12, Vector4(32, 28, 32, 28)))
	cc.add_child(panel)
	var v := UITheme.col(20)
	panel.add_child(v)
	_card_title = _lbl("", 28, 700)
	v.add_child(_card_title)
	_card_text = _lbl("", 20, 400, TEXT2)
	_card_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_card_text.custom_minimum_size.x = 620
	v.add_child(_card_text)
	var row := UITheme.row(16)
	row.alignment = BoxContainer.ALIGNMENT_END
	_card_no = _btn("", "", 52, 20)
	_card_no.custom_minimum_size.x = 200
	_card_no.pressed.connect(func(): _card_pick(_card_no_cb))
	row.add_child(_card_no)
	_card_yes = _btn("", "primary", 52, 20)
	_card_yes.custom_minimum_size.x = 220
	_card_yes.pressed.connect(func(): _card_pick(_card_yes_cb))
	row.add_child(_card_yes)
	v.add_child(row)
	add_child(_card)


## keep: the card stays up after the button (the game folder picker, until a folder is set).
var _card_keep := false


func _show_card(title: String, text: String, yes: String, no: String, yes_cb: Callable, no_cb := Callable(),
		keep := false) -> void:
	_card_title.text = title
	_card_text.text = text
	_card_yes.text = yes
	_card_no.text = no
	_card_no.visible = no != ""
	_card_yes_cb = yes_cb
	_card_no_cb = no_cb
	_card_keep = keep
	_card.visible = true
	_card.move_to_front()


func _hide_card() -> void:
	_card.visible = false


func _card_pick(cb: Callable) -> void:
	if not _card_keep:
		_hide_card()
	if cb.is_valid():
		cb.call()
