## Home screen, three states from one refresh() path:
##   A  first run (0 rooms, no assets): a centred welcome column with 3 numbered steps
##      (load game assets -> draw your first building -> build & install).
##   B  assets loaded, still 0 rooms: step 1 collapses to a green-checked row, the
##      New building card is the hero, step 3 stays as a quiet line.
##   C  1+ rooms: the same centred column as B (same header block, same compact assets
##      status row), then a "Your scenes" section header (count + Open folder pill) over a
##      responsive, centred grid of scene cards (New scene first, same size as the scene
##      cards), then the quiet EXPORT hint.
class_name HomeScreen
extends Control

signal open_room(dir: String)

const IslandMapWindow := preload("res://app/map3d_window.gd")

const BG0 := Color("0b0c10")
const BG1 := Color("121419")
const BG2 := Color("191c22")
const BG3 := Color("20242c")
const LINE := Color("262a33")
const LINE2 := Color("343a46")
const TEXT := Color("eceef2")
const TEXT2 := Color("9aa1ad")
const TEXT3 := Color("5f6673")
const ACCENT := Color("ff3ea5")
const OK_C := Color("3ecf8e")
const WARN_C := Color("f5b041")
const INFO_C := Color("3ec6ff")
const CARD_W := 320
const THUMB_H := 230
const COL_W := 760               # width of the centred content column (all three states)
const TAGLINE := "3D scene & level editor — create custom spaces, buildings, and interiors."

var _flow: HFlowContainer
var _err_lbl: Label
var _rooms: PackedStringArray = []
var _content: VBoxContainer      # everything the screen shows, rebuilt by refresh_rooms()
var _top_pad: Control            # expanding spacers around _content: centre it vertically
var _bot_pad: Control            # while it is shorter than the window (all three states)
var _ml_layout := "compact"      # how the asset row is presented: "step" (A) / "compact" (B, C)
var _ml_check: TextureRect       # the green check in the compact assets row (hidden when nothing is loaded)
var _built_state := ""           # the state the screen was last built for: "A", "B" or "C"
var _ask_dlg: ConfirmationDialog
var _ask_edit: LineEdit
var _ask_lbl: Label
var _ask_cb: Callable
var _count_lbl: Label
var _probe := RoomDoc.new()
signal game_library_changed

var _ml := ModelLoad.new()
var _chooser: LoadChooser
var _ld_was_busy := false
var _ml_status: Label
var _ml_btn: Button
var _ml_stop: Button
var _ml_progress: ProgressBar
var _ml_percent: Label
var _ml_poll := 0.0
var _ml_tick := 0.0
var _game_dlg: FileDialog


func _init() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


static func preview_path(dir: String) -> String:
	## The editor may save a picture of the room here (shown on its card instead of the drawn plan).
	return dir.path_join(".preview.webp")


static func svg_tex(svg: String, scale := 1.0) -> Texture2D:
	var img := Image.new()
	if img.load_svg_from_string(svg, scale) != OK:
		return null
	return ImageTexture.create_from_image(img)


func _ready() -> void:
	var bg := ColorRect.new()
	bg.color = BG0
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var scroll := ScrollContainer.new()
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	var outer := MarginContainer.new()
	outer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	outer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	for k in ["left", "right"]:
		outer.add_theme_constant_override("margin_" + k, 56)
	outer.add_theme_constant_override("margin_top", 40)
	outer.add_theme_constant_override("margin_bottom", 40)
	scroll.add_child(outer)
	# The content sits between two expanding spacers: when it is shorter than the
	# window (first run, no rooms) it is vertically centred; when it is taller the
	# spacers collapse to 0 and it scrolls from the top as before.
	var wrap := VBoxContainer.new()
	wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wrap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer.add_child(wrap)
	var top_pad := Control.new()
	top_pad.size_flags_vertical = Control.SIZE_EXPAND_FILL
	top_pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.add_child(top_pad)
	_top_pad = top_pad
	_content = UITheme.col(24)
	_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wrap.add_child(_content)
	var bot_pad := Control.new()
	bot_pad.size_flags_vertical = Control.SIZE_EXPAND_FILL
	bot_pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.add_child(bot_pad)
	_bot_pad = bot_pad

	_build_ask_dialog()
	refresh_rooms()


func _process(dt: float) -> void:
	if _err_lbl and is_instance_valid(_err_lbl):
		_err_lbl.visible = _err_lbl.text != ""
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
			if _err_lbl and is_instance_valid(_err_lbl) and ld and not ld.error.is_empty():
				_err_lbl.text = ld.error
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
			if _err_lbl and is_instance_valid(_err_lbl) and not _ml.error.is_empty():
				_err_lbl.text = _ml.error


# ---------------------------------------------------------------- three states
## One refresh path for the whole screen: count rooms + the assets-loaded flag, then
## rebuild everything below the window top.
##   A  first run (0 rooms, assets not loaded): centred welcome column, 3 numbered steps
##   B  assets loaded, still 0 rooms: step 1 collapses to a checked row, New building is the hero
##   C  1+ rooms: today's room grid, with Open folder moved into the YOUR ROOMS row
func refresh_rooms() -> void:
	_rooms = RoomDoc.list_rooms()
	var state := "C" if not _rooms.is_empty() else ("B" if ModelLoad.loaded_count() > 0 and _ml.step != "extract" else "A")
	_built_state = state
	# All three states are centred vertically while they are shorter than the window;
	# once the content is taller the spacers collapse to 0 and it scrolls from the top.
	_top_pad.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_bot_pad.size_flags_vertical = Control.SIZE_EXPAND_FILL
	for c in _content.get_children():
		c.queue_free()
	_flow = null
	_count_lbl = null
	if state == "A":
		_build_first_run()
	elif state == "B":
		_build_first_building()
	else:
		_build_rooms_grid()
	_ml_refresh()


## The screen crosses a state boundary when loading finishes (nothing -> loaded) or
## assets disappear: rebuild once through the same path. Called from _ml_refresh.
func _maybe_relayout() -> void:
	if _built_state == "" or _content == null:
		return
	var want := "C" if not _rooms.is_empty() else ("B" if ModelLoad.loaded_count() > 0 and _ml.step != "extract" else "A")
	if want != _built_state:
		refresh_rooms.call_deferred()


## The centred onboarding column (max ~760 px wide).
func _welcome_col() -> VBoxContainer:
	var v := UITheme.col(16)
	v.custom_minimum_size.x = COL_W
	v.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	return v


## Logo + title + the one state-aware line under them.
func _header_block(title_txt: String, sub: String) -> Control:
	var hdr := UITheme.row(14)
	var logo := TextureRect.new()
	logo.texture = Brand.logo(80, 40)
	logo.custom_minimum_size = Vector2(40, 40)
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	logo.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hdr.add_child(logo)
	var tcol := UITheme.col(2)
	tcol.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tcol.add_child(UITheme.label(title_txt, "Display"))
	var t2 := Label.new()
	t2.text = sub
	t2.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	t2.add_theme_font_size_override("font_size", 13)
	t2.add_theme_color_override("font_color", TEXT2)
	tcol.add_child(t2)
	hdr.add_child(tcol)
	return hdr


func _err_line() -> void:
	_err_lbl = Label.new()
	_err_lbl.add_theme_color_override("font_color", UITheme.ERR)
	_err_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART


## A raised bg-2 card, 16 px padding.
func _card_panel(inner: Control) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", _box(BG2, LINE, 10))
	var m := MarginContainer.new()
	for k in ["left", "top", "right", "bottom"]:
		m.add_theme_constant_override("margin_" + k, 16)
	m.add_child(inner)
	p.add_child(m)
	return p


## STATE A - first run: nothing loaded, no rooms. A centred welcome column.
func _build_first_run() -> void:
	_ml_layout = "step"
	var col := _welcome_col()
	_content.add_child(col)
	col.add_child(_header_block("Welcome to T.U.R.F.", "Build your own places, then walk into them in your game."))
	col.add_child(_step1_card())
	# Steps 2 and 3 sit slightly dimmed until step 1 is done: order without blocking.
	var start_row := UITheme.row(8)
	start_row.add_child(_new_building_btn())
	start_row.add_child(_open_area_btn())
	start_row.add_child(_island_btn())
	col.add_child(_onboard_card(2, "Create your first scene",
			"Open the 3D editor to shape layouts, style exteriors & interiors, and drop props from your game. Open area edits a real block.",
			start_row, true))
	col.add_child(_onboard_card(3, "Build & install",
			"When you're ready, build your scene and install it straight into your game.",
			null, true))
	_err_line()
	col.add_child(_err_lbl)


## Step 1 of the welcome column: the primary load action, with progress text + Stop while it runs.
func _step1_card() -> Control:
	var v := UITheme.col(10)
	v.add_child(UITheme.label("STEP 1", "Overline"))
	v.add_child(UITheme.label("Load your game assets", "Title"))
	var body := Label.new()
	body.text = "T.U.R.F. ships with nothing. It reads props and textures from your own installed game \u2014 nothing is uploaded, nothing in your game is modified."
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_theme_font_size_override("font_size", 13)
	body.add_theme_color_override("font_color", TEXT2)
	v.add_child(body)
	var actions := UITheme.row(10)
	_ml_btn = UITheme.button("Point at game directory", "Primary", "Choose the game folder that contains levels.rpf, then build your local prop library")
	_ml_btn.pressed.connect(_ml_pressed)
	actions.add_child(_ml_btn)
	_ml_stop = UITheme.button("Stop", "Ghost", "Stop loading (you can pick it up again later)")
	_ml_stop.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_ml_stop.pressed.connect(_stop_loading)
	actions.add_child(_ml_stop)
	v.add_child(actions)
	_ml_status = Label.new()
	_ml_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_ml_status.add_theme_font_size_override("font_size", 12)
	_ml_status.add_theme_color_override("font_color", TEXT2)
	_ml_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_child(_ml_status)
	var progress_row := UITheme.row(12)
	_ml_progress = ProgressBar.new()
	_ml_progress.min_value = 0
	_ml_progress.max_value = 100
	_ml_progress.custom_minimum_size.y = 18
	_ml_progress.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ml_progress.show_percentage = false
	_ml_progress.add_theme_stylebox_override("background", UITheme.bevel(BG0, false, Vector4(0, 0, 0, 0), 1, LINE2))
	_ml_progress.add_theme_stylebox_override("fill", UITheme.bevel(ACCENT, true, Vector4(0, 0, 0, 0), 0, ACCENT))
	progress_row.add_child(_ml_progress)
	_ml_percent = Label.new()
	_ml_percent.custom_minimum_size.x = 48
	_ml_percent.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_ml_percent.add_theme_font_size_override("font_size", 12)
	_ml_percent.add_theme_color_override("font_color", TEXT)
	progress_row.add_child(_ml_percent)
	v.add_child(progress_row)
	return _card_panel(v)


## A numbered onboarding step card. dim = a step still ahead of the user.
func _onboard_card(num: int, title_txt: String, body_txt: String, action: Control, dim: bool) -> Control:
	var v := UITheme.col(10)
	v.add_child(UITheme.label("STEP %d" % num, "Overline"))
	var t := UITheme.label(title_txt, "Title")
	if dim:
		t.add_theme_color_override("font_color", TEXT2)
	v.add_child(t)
	var body := Label.new()
	body.text = body_txt
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_theme_font_size_override("font_size", 13)
	body.add_theme_color_override("font_color", TEXT3 if dim else TEXT2)
	v.add_child(body)
	if action != null:
		v.add_child(action)
	return _card_panel(v)


func _new_building_btn() -> Button:
	var b := UITheme.button("New scene", "", "Create a new 3D scene and open it in the editor")
	b.custom_minimum_size.y = 32
	b.pressed.connect(_quick_new_building)
	return b


func _open_area_btn() -> Button:
	var b := UITheme.button("Open area", "", "Pick any spot on the Leonida map and load everything there to edit")
	b.custom_minimum_size.y = 32
	b.pressed.connect(_open_area)
	return b


func _island_btn() -> Button:
	var b := UITheme.button("Island map", "", "Open the whole island as a 3D map and fly it")
	b.custom_minimum_size.y = 32
	b.pressed.connect(_open_island)
	return b


var _area_win: AreaOpen
var _island_win: Window


func _open_area() -> void:
	## One map window: a second click brings the open one forward instead of starting a second index build.
	if is_instance_valid(_area_win) and not _area_win.is_queued_for_deletion():
		_area_win.show()
		_area_win.grab_focus()
		return
	var w := AreaOpen.new()
	_area_win = w
	add_child(w)
	w.picked.connect(func(dir: String): open_room.emit(dir))


func _open_island() -> void:
	## One island window, same rule as the area picker: a second click brings it forward.
	if is_instance_valid(_island_win) and not _island_win.is_queued_for_deletion():
		_island_win.show()
		_island_win.grab_focus()
		return
	var w := IslandMapWindow.new()
	_island_win = w
	add_child(w)


## STATE B - assets loaded, no rooms yet: step 1 collapses to a checked row, the
## existing New building card becomes the hero, step 3 stays as a quiet line.
func _build_first_building() -> void:
	_ml_layout = "compact"
	var col := _welcome_col()
	_content.add_child(col)
	col.add_child(_header_block(Brand.NAME, TAGLINE))
	col.add_child(_assets_status_row())
	var hero := UITheme.label("Create your first scene", "Title")
	hero.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hero.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	col.add_child(hero)
	_flow = HFlowContainer.new()
	_flow.add_theme_constant_override("h_separation", 16)
	_flow.add_theme_constant_override("v_separation", 16)
	_flow.add_child(_new_card())
	_flow.add_child(_area_card())
	_flow.add_child(_island_card())
	var cc := CenterContainer.new()
	cc.add_child(_flow)
	col.add_child(cc)
	col.add_child(_export_hint())
	_err_line()
	col.add_child(_err_lbl)


## STATE C - one or more rooms: the same centred column as B, with the scene grid.
func _build_rooms_grid() -> void:
	_ml_layout = "compact"
	var col := _welcome_col()
	_content.add_child(col)
	col.add_child(_header_block(Brand.NAME, TAGLINE))
	col.add_child(_assets_status_row())

	# "YOUR SCENES · n" on the left, the Open folder pill on the right edge of the column.
	var gap := Control.new()
	gap.custom_minimum_size.y = 8
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(gap)
	var lh := UITheme.row(8)
	var lt := UITheme.label("YOUR SCENES", "Overline")
	lt.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	lh.add_child(lt)
	_count_lbl = UITheme.label("· %d" % _rooms.size(), "Overline")
	_count_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	lh.add_child(_count_lbl)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lh.add_child(sp)
	var browse_btn := UITheme.button("Open folder…", "Small", "Open your rooms folder in Explorer — copy or back up your rooms here", "folder")
	browse_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	browse_btn.pressed.connect(func(): OS.shell_show_in_file_manager(ProjectSettings.globalize_path(RoomDoc.rooms_dir())))
	lh.add_child(browse_btn)
	col.add_child(lh)

	# responsive grid: as many 320 px cards per row as the column fits, each row centred
	# (a lone pair sits centred under the header instead of hugging the left edge).
	_flow = HFlowContainer.new()
	_flow.add_theme_constant_override("h_separation", 16)
	_flow.add_theme_constant_override("v_separation", 16)
	_flow.alignment = FlowContainer.ALIGNMENT_CENTER
	_flow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_child(_flow)
	_flow.add_child(_new_card())
	_flow.add_child(_area_card())
	_flow.add_child(_island_card())
	for r in _rooms:
		_flow.add_child(_room_card(RoomDoc.rooms_dir().path_join(r)))

	col.add_child(_export_hint())
	_err_line()
	col.add_child(_err_lbl)


## A square raised gadget box (Workbench look): `border` is the 1 px outline colour; a transparent
## fill gives a plain outline (focus ring).
static func _box(bg: Color, border: Color, _radius := 0, bw := 1) -> StyleBox:
	if bg.a <= 0.0:
		return UITheme.frame(Color(0, 0, 0, 0), border, Vector4(0, 0, 0, 0))
	return UITheme.bevel(Color(bg, 1.0) if bg.a > 0.5 else bg, true, Vector4(0, 0, 0, 0), bw, border if border.a > 0.0 else UITheme.OUTLINE)


func _card_shell(tip: String) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(CARD_W, THUMB_H + 90)
	b.focus_mode = Control.FOCUS_ALL
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.tooltip_text = tip
	b.add_theme_stylebox_override("normal", _box(BG2, UITheme.OUTLINE))
	b.add_theme_stylebox_override("hover", _box(Color("2c303b"), UITheme.ACCENT_HOVER))
	b.add_theme_stylebox_override("pressed", UITheme.bevel(BG3, false, Vector4(0, 0, 0, 0), 1, ACCENT))
	b.add_theme_stylebox_override("focus", _box(Color.TRANSPARENT, ACCENT, 0, 1))
	return b


func _new_card() -> Control:
	var b := _card_shell("Create a new 3D scene and open it in the editor")
	b.add_theme_stylebox_override("normal", UITheme.bevel(BG2, true, Vector4(0, 0, 0, 0), 1, Color(ACCENT, 0.7)))
	b.add_theme_stylebox_override("hover", UITheme.bevel(Color("2c303b"), true, Vector4(0, 0, 0, 0), 1, ACCENT))
	var cc := CenterContainer.new()
	cc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	cc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var v := UITheme.col(6)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var plus := Label.new()
	plus.text = "+"
	plus.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	plus.add_theme_font_size_override("font_size", 40)
	plus.add_theme_color_override("font_color", ACCENT)
	v.add_child(plus)
	var l := Label.new()
	l.text = "New scene"
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", 16)
	l.add_theme_color_override("font_color", TEXT)
	v.add_child(l)
	var d := Label.new()
	d.text = "Click to start building"
	d.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	d.add_theme_font_size_override("font_size", 12)
	d.add_theme_color_override("font_color", TEXT2)
	v.add_child(d)
	cc.add_child(v)
	b.add_child(cc)
	b.pressed.connect(_quick_new_building)
	return b


func _area_card() -> Control:
	var b := _card_shell("Open a real city block and edit one original placement")
	var cc := CenterContainer.new()
	cc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	cc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var v := UITheme.col(6)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var l := Label.new()
	l.text = "Open area"
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", 16)
	l.add_theme_color_override("font_color", TEXT)
	v.add_child(l)
	var d := Label.new()
	d.text = "Load any spot on the map"
	d.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	d.add_theme_font_size_override("font_size", 12)
	d.add_theme_color_override("font_color", TEXT2)
	v.add_child(d)
	cc.add_child(v)
	b.add_child(cc)
	b.pressed.connect(_open_area)
	return b


func _island_card() -> Control:
	var b := _card_shell("Fly the whole baked island in 3D — zoom in and the detail streams in")
	var cc := CenterContainer.new()
	cc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	cc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var v := UITheme.col(6)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var l := Label.new()
	l.text = "Island map"
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", 16)
	l.add_theme_color_override("font_color", TEXT)
	v.add_child(l)
	var d := Label.new()
	d.text = "The whole island, in 3D"
	d.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	d.add_theme_font_size_override("font_size", 12)
	d.add_theme_color_override("font_color", TEXT2)
	v.add_child(d)
	cc.add_child(v)
	b.add_child(cc)
	b.pressed.connect(_open_island)
	return b


func _room_info(dir: String) -> Dictionary:
	var it = RoomDoc.read_json(dir.path_join("interior.json"), {})
	var src = RoomDoc.read_json(dir.path_join("source.json"), {})
	var lay = RoomDoc.read_json(dir.path_join("layout.json"), {})
	if typeof(it) != TYPE_DICTIONARY:
		it = {}
	if typeof(src) != TYPE_DICTIONARY:
		src = {}
	var kind := str(it.get("kind", src.get("kind", "")))
	var edits: Dictionary = lay.get("edits", {}) if typeof(lay) == TYPE_DICTIONARY else {}
	var slots: Array = it.get("slots", [])
	var props := 0
	for s in slots:
		var e: Dictionary = edits.get(str(int(s.get("slot", 0))), {})
		var m := str(e.get("model", s.get("model", "")))
		if not e.get("hidden", false) and not _probe.is_locked_model(str(s.get("model", ""))) and m != "":
			props += 1
	var size := ""
	var sz = src.get("size")
	if typeof(sz) == TYPE_ARRAY and sz.size() >= 2:
		if float(sz[0]) > 0.01 and float(sz[1]) > 0.01:
			size = "%s×%s m" % [_fmt(sz[0]), _fmt(sz[1])]
		else:
			size = "Blank"
	var placed := true
	if kind == "building":
		var a: Dictionary = src.get("anchor", {})
		placed = a.has("origin") and not a.get("placeholder", false)
	var out := dir.path_join("spawns.json")
	if kind == "":
		out = dir.path_join("mod").path_join(str(src.get("archive", "-")).replace("\\", "/"))
	var built := FileAccess.file_exists(out)
	if built and FileAccess.file_exists(dir.path_join("layout.json")):
		built = FileAccess.get_modified_time(out) >= FileAccess.get_modified_time(dir.path_join("layout.json"))
	return {"kind": kind, "it": it, "edits": edits, "props": props, "size": size, "placed": placed, "built": built,
			"door": src.get("doorway", {}).get("door_slot") if typeof(src.get("doorway")) == TYPE_DICTIONARY else null}


func _room_card(dir: String) -> Control:
	var info := _room_info(dir)
	var kind: String = info.kind
	var tag := "Building" if kind == "building" else ("Sky room" if kind == "sky" else ("Open area" if kind == "area" else "Game interior (advanced)"))
	var b := _card_shell("Open %s\n%s" % [dir.get_file(), dir])
	b.pressed.connect(func(): open_room.emit(dir))
	b.gui_input.connect(func(ev):
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_RIGHT:
			_card_menu(dir, b.get_screen_transform() * ev.position))
	var v := UITheme.col(0)
	v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(v)
	# thumbnail: a saved picture of the room, else its plan drawn from interior.json
	var thumb: Control
	var pv := preview_path(dir)
	if FileAccess.file_exists(pv):
		var img := Image.load_from_file(pv)
		var tr := TextureRect.new()
		tr.texture = ImageTexture.create_from_image(img) if img else null
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		tr.clip_contents = true
		thumb = tr
	else:
		var pt := PlanThumb.new()
		pt.it = info.it
		pt.edits = info.edits
		pt.probe = _probe
		pt.door = info.door
		thumb = pt
	thumb.custom_minimum_size = Vector2(CARD_W - 6, THUMB_H)
	thumb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tm := MarginContainer.new()
	tm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# The picture sits inside the card's bevel, in its own black frame (square corners).
	for k in ["left", "top", "right"]:
		tm.add_theme_constant_override("margin_" + k, 3)
	var tframe := PanelContainer.new()
	tframe.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tframe.add_theme_stylebox_override("panel", UITheme.frame(UITheme.BG0, UITheme.OUTLINE, Vector4(1, 1, 1, 1)))
	tframe.add_child(thumb)
	tm.add_child(tframe)
	v.add_child(tm)
	var body := MarginContainer.new()
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for k in ["left", "right"]:
		body.add_theme_constant_override("margin_" + k, 12)
	body.add_theme_constant_override("margin_top", 10)
	body.add_theme_constant_override("margin_bottom", 10)
	var bv := UITheme.col(3)
	bv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var top := UITheme.row(6)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var nm := Label.new()
	nm.text = dir.get_file()
	nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nm.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	nm.add_theme_font_size_override("font_size", 14)
	nm.add_theme_color_override("font_color", TEXT)
	top.add_child(nm)
	var more := MenuButton.new()
	more.text = "⋯"
	more.flat = true
	more.focus_mode = Control.FOCUS_NONE
	more.tooltip_text = "Rename, duplicate, delete"
	more.add_theme_color_override("font_color", TEXT2)
	more.custom_minimum_size = Vector2(26, 20)
	var pm := more.get_popup()
	_fill_menu(pm, dir)
	top.add_child(more)
	bv.add_child(top)
	var meta := Label.new()
	var parts := []
	if info.size == "Blank":
		parts.append("Blank · draw a footprint")
	elif info.size != "":
		parts.append("%s %s" % [info.size, tag.to_lower() if kind != "" else tag])
	else:
		parts.append(tag)
	parts.append("%d prop%s" % [info.props, "" if info.props == 1 else "s"])
	meta.text = " · ".join(parts)
	meta.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	meta.add_theme_font_size_override("font_size", 12)
	meta.add_theme_color_override("font_color", TEXT2)
	bv.add_child(meta)
	var pills := UITheme.row(6)
	pills.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if kind == "building":
		pills.add_child(_pill("Placed" if info.placed else "Not placed", UITheme.OK if info.placed else Color("ffb84d")))
	pills.add_child(_pill("Built" if info.built else "Not built", Color("5fd38a") if info.built else UITheme.TEXT2))
	bv.add_child(pills)
	body.add_child(bv)
	v.add_child(body)
	return b


static func _pill(t: String, c: Color) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", 11)
	l.add_theme_color_override("font_color", c)
	var s := UITheme.frame(UITheme.BG3, UITheme.BORDER2, Vector4(7, 1, 7, 1))
	l.add_theme_stylebox_override("normal", s)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _fill_menu(pm: PopupMenu, dir: String) -> void:
	pm.clear()
	pm.add_item("Open", 0)
	pm.add_item("Rename…", 1)
	pm.add_item("Duplicate", 2)
	pm.add_item("Show in Explorer", 3)
	pm.add_separator()
	pm.add_item("Delete…", 4)
	pm.id_pressed.connect(_menu_action.bind(dir))


func _menu_action(id: int, dir: String) -> void:
	match id:
		0:
			open_room.emit(dir)
		1:
			_rename(dir)
		2:
			_duplicate(dir)
		3:
			OS.shell_show_in_file_manager(ProjectSettings.globalize_path(dir))
		4:
			_delete(dir)


func _card_menu(dir: String, at: Vector2) -> void:
	var pm := PopupMenu.new()
	add_child(pm)
	_fill_menu(pm, dir)
	pm.popup_hide.connect(func(): pm.queue_free.call_deferred())
	pm.position = Vector2i(at) + get_window().position
	pm.popup()


# ---------------------------------------------------------------- the plan thumbnail
class PlanThumb extends Control:
	var it: Dictionary
	var edits: Dictionary
	var probe: RoomDoc
	var door = null

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size)
		draw_rect(r, Color("14161c"))
		# a faint grid
		for x in range(0, int(size.x), 16):
			draw_line(Vector2(x, 0), Vector2(x, size.y), Color(1, 1, 1, 0.025))
		for y in range(0, int(size.y), 16):
			draw_line(Vector2(0, y), Vector2(size.x, y), Color(1, 1, 1, 0.025))
		var slots: Array = it.get("slots", [])
		var rooms: Array = it.get("rooms", [])
		var lo := Vector2(INF, INF)
		var hi := Vector2(-INF, -INF)
		var pts := []
		for s in slots:
			var e: Dictionary = edits.get(str(int(s.get("slot", 0))), {})
			if e.get("hidden", false):
				continue
			var p: Array = e.get("position", s.get("position", [0, 0, 0]))
			var v := Vector2(float(p[0]), -float(p[1]))
			var m := str(s.get("model", ""))
			pts.append([v, m, int(s.get("slot", 0))])
			lo = lo.min(v)
			hi = hi.max(v)
		var first := 1 if rooms.size() > 1 else 0
		var rb := []
		for k in range(first, rooms.size()):
			var b: Array = rooms[k].get("bbox", [])
			if b.size() == 2:
				var a := Vector2(float(b[0][0]), -float(b[1][1]))
				var c := Vector2(float(b[1][0]), -float(b[0][1]))
				rb.append(Rect2(a, c - a))
				lo = lo.min(a)
				hi = hi.max(c)
		if pts.is_empty() and rb.is_empty():
			return
		var span := (hi - lo).max(Vector2(1, 1))
		var pad := 16.0
		var sc := minf((size.x - pad * 2) / span.x, (size.y - pad * 2) / span.y)
		var off := (size - span * sc) / 2.0 - lo * sc
		for b in rb:
			var rr := Rect2(b.position * sc + off, b.size * sc)
			draw_rect(rr, Color("191c22"))
			draw_rect(rr, Color("343a46"), false, 2.0)
		for q in pts:
			var v: Vector2 = q[0] * sc + off
			var m: String = q[1]
			if m.begins_with("bld_wall") or m.begins_with("bld_corner") or m.begins_with("kit_bld_wall") or m.begins_with("kit_bld_w") or m.begins_with("kit_bld_corner") or m.begins_with("kit_bld_joint"):
				draw_rect(Rect2(v - Vector2(2.5, 2.5), Vector2(5, 5)), Color("2a2f3a"))
			elif m.begins_with("bld_") or m.begins_with("kit_bld_") or probe.is_locked_model(m):
				continue
			elif door != null and q[2] == int(door):
				draw_circle(v, 3.5, Color("ff3ea5"))
			else:
				draw_circle(v, 2.2, Color(0.85, 0.87, 0.92, 0.55))


# ---------------------------------------------------------------- quick new building
func _quick_new_building() -> void:
	_err_lbl.text = ""
	var k := 1
	var nm := "building-%d" % k
	while DirAccess.dir_exists_absolute(RoomDoc.rooms_dir().path_join(nm)):
		k += 1
		nm = "building-%d" % k
	var work := RoomDoc.rooms_dir().path_join(nm)
	var err := RoomCreator.create_blank(work, nm.replace("-", "_"), 4.0)
	if err != "":
		_err_lbl.text = err
		return
	refresh_rooms()
	EditorUI.pending_mode = "shape"
	open_room.emit(work)


static func slug_of(raw: String) -> String:
	return RegEx.create_from_string("[^a-z0-9_-]+").sub(raw.strip_edges().to_lower(), "-", true).trim_prefix("-").trim_suffix("-")


# ---------------------------------------------------------------- rename / duplicate / delete
func _build_ask_dialog() -> void:
	_ask_dlg = ConfirmationDialog.new()
	_ask_dlg.min_size = Vector2i(420, 0)
	_ask_dlg.max_size = Vector2i(560, 480)
	var v := UITheme.col(8)
	_ask_lbl = Label.new()
	_ask_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_ask_lbl.custom_minimum_size.x = 380
	v.add_child(_ask_lbl)
	_ask_edit = LineEdit.new()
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
	_ask_dlg.popup_centered(Vector2i(420, 0))
	if text != null:
		_ask_edit.grab_focus()
		_ask_edit.select_all()


func _rename(dir: String) -> void:
	_ask("Rename room", "New folder name (letters, digits, - and _):", dir.get_file(), "Rename", func(t: String):
		var slug := slug_of(t)
		if slug == "" or slug == dir.get_file():
			return
		var to := dir.get_base_dir().path_join(slug)
		if DirAccess.dir_exists_absolute(to):
			_err_lbl.text = "There is already a room called %s." % slug
			return
		var e := DirAccess.rename_absolute(dir, to)
		_err_lbl.text = "" if e == OK else "Could not rename %s (%s). Is it open somewhere?" % [dir.get_file(), error_string(e)]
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
	_ask("Delete room", "Move [%s] to the Recycle Bin? You can restore it from there." % dir.get_file(), null, "Move to Recycle Bin", func(_t):
		# unlink the shared folders first, so the bin never takes (or empties) what they point to
		for nm in links_in(dir):
			OS.execute("cmd", ["/c", "rmdir", ProjectSettings.globalize_path(dir.path_join(nm)).replace("/", "\\")])
		if not links_in(dir).is_empty():
			_err_lbl.text = "Not deleted: could not unlink a shared folder inside %s." % dir.get_file()
			return
		var e := OS.move_to_trash(ProjectSettings.globalize_path(dir))
		_err_lbl.text = "" if e == OK else "Could not move %s to the Recycle Bin (%s)." % [dir.get_file(), error_string(e)]
		refresh_rooms())


static func _field_lbl(t: String) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_color_override("font_color", TEXT2)
	return l


static func _fmt(v: Variant) -> String:
	var f := snappedf(float(v), 0.01)
	return str(int(f)) if is_equal_approx(f, roundf(f)) else str(f)


static func _dim_spin(val: float, lo: float, hi: float, step: float) -> SpinBox:
	var s := UITheme.spin(step, lo, hi)
	s.allow_greater = false
	s.allow_lesser = false
	s.value = val
	s.custom_minimum_size.x = 96
	return s

# ---------------------------------------------------------------- game models (load your own)
## The compact assets status row shared by states B and C: green check + GAME ASSETS +
## "6,116 models and 21,151 textures loaded" + a small pill "Reload" (Stop while loading).
func _assets_status_row() -> Control:
	var row := UITheme.row(10)
	_ml_check = UITheme.icon_rect("check-circle", 16, OK_C)
	row.add_child(_ml_check)
	var ov := UITheme.label("GAME ASSETS", "Overline")
	ov.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(ov)
	_ml_status = Label.new()
	_ml_status.add_theme_font_size_override("font_size", 12)
	_ml_status.add_theme_color_override("font_color", TEXT2)
	_ml_status.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_ml_status)
	_ml_stop = UITheme.button("Stop", "Ghost", "Stop loading (you can pick it up again later)")
	_ml_stop.visible = false
	_ml_stop.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_ml_stop.pressed.connect(_stop_loading)
	row.add_child(_ml_stop)
	_ml_btn = UITheme.button("Reload", "Small", "Rebuild the prop library from your own game copy")
	_ml_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_ml_btn.pressed.connect(_ml_pressed)
	row.add_child(_ml_btn)
	return row


## The quiet EXPORT line under the cards (states B and C).
func _export_hint() -> Control:
	var q := UITheme.row(8)
	var qn := UITheme.label("TIP", "Overline")
	qn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	q.add_child(qn)
	var qt := Label.new()
	qt.text = "Build & install into your game straight from the editor whenever you're ready."
	qt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	qt.add_theme_font_size_override("font_size", 12)
	qt.add_theme_color_override("font_color", TEXT3)
	qt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	qt.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	q.add_child(qt)
	return q


## Texts for the asset-row layouts: the step-1 card (A) and the compact checked row
## (B and C). Stop + progress replace the button while loading.
func _ml_refresh() -> void:
	if _ml_status == null or not is_instance_valid(_ml_status):
		return
	var ld := PropLoader.current()
	var ld_busy := ld != null and ld.busy()
	var busy := _ml.busy() or ld_busy
	_ml_stop.visible = busy
	_ml_btn.disabled = busy
	var n := ModelLoad.loaded_count()
	var pct := ld.progress() * 100.0 if ld_busy else _ml.progress_percent()
	if _ml_progress and is_instance_valid(_ml_progress):
		_ml_progress.visible = busy and (ld_busy or _ml.step != "coverage")
		_ml_progress.value = pct
	if _ml_percent and is_instance_valid(_ml_percent):
		_ml_percent.visible = busy and (ld_busy or _ml.step != "coverage")
		_ml_percent.text = "%d%%" % int(floor(pct))
	if _ml_check and is_instance_valid(_ml_check):
		_ml_check.visible = n > 0 and not busy
	if busy:
		_ml_btn.text = "Loading…"
		_ml_status.text = _ml_busy_text()
		_maybe_relayout()
		return
	if _ml_layout == "step":
		_ml_btn.text = "Point at game directory"
		if n > 0:
			_ml_status.text = "%s models and %s textures loaded." % [_fmt_num(n), _fmt_num(ModelLoad.loaded_tex_count())]
			_ml_status.visible = true
		else:
			_ml_status.visible = false
	elif n > 0:
		_ml_btn.text = "Load more props"
		_ml_btn.disabled = false
		_ml_status.text = "%s game props loaded, with previews. Load more groups any time." % _fmt_num(n)
	else:
		# scenes exist but the assets were never loaded (or were removed)
		_ml_btn.text = "Load assets"
		_ml_status.text = "not loaded yet — load them from your own copy of the game"
	_maybe_relayout()


func _ml_busy_text() -> String:
	var ld := PropLoader.current()
	if ld != null and ld.busy():
		var el := ld.elapsed_seconds()
		var eta := ld.eta_seconds()
		var left := "" if eta < 0 else " · about %s left" % LoadChooser._time(eta)
		var done := "%s of %s props, %s previews" % [_fmt_num(ld.extracted + ld.failed), _fmt_num(ld.total), _fmt_num(ld.rendered)] if ld.total > 0 else ""
		return "%s%s %s · %02d:%02d%s. You can open or build scenes meanwhile." % [ld.stage_text(), ".".repeat(1 + int(_ml_tick * 2.0) % 3), done, el / 60, el % 60, left]
	var secs := _ml.elapsed_seconds()
	var elapsed := "%02d:%02d" % [secs / 60, secs % 60]
	var dots := ".".repeat(1 + int(_ml_tick * 2.0) % 3)
	if _ml.step == "coverage":
		return "Starter models ready. You can build while the full game archive is indexed · %s elapsed" % elapsed
	if _ml.step == "index":
		var scanned := "%s of %s resources" % [_fmt_num(_ml.index_done), _fmt_num(_ml.index_total)] if _ml.index_total > 0 else "reading the archive directory"
		return "Step 1 of 2: Finding models%s %s · %s elapsed" % [dots, scanned, elapsed]
	var models := "%s of %s models" % [_fmt_num(_ml.last_count), _fmt_num(_ml.total_count)] if _ml.total_count > 0 else "%s models extracted so far" % _fmt_num(_ml.last_count)
	return "Step 2 of 2: Loading the starter library%s %s · %s elapsed" % [dots, models, elapsed]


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
		return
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
		return
	var cf := ModelLoad.load_cfg()
	cf.set_value("library", "game", d)
	ModelLoad.save_cfg(cf)
	_open_chooser(d)


## "What should T.U.R.F. load?", then the bulk load of what was picked.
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

