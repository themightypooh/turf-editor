## Shape mode: a top-down canvas over the viewport where you paint the building's footprint in 4 m cells,
## pick the front door on any outside wall, and apply. Walls, corner posts, floor and roof rebuild around it.
##   LMB paint (or erase / rectangle / door, by tool) · RMB erase · MMB / Space+drag pan · wheel zoom
extends Control

const Shape := preload("res://app/shape.gd")
const Icons := preload("res://app/icons/icons.gd")

signal applied(result: Dictionary)
signal closed
signal history_changed
signal browse_game_pieces

const FILL := Color("1b1f27")
const FILL_NEW := Color("1d2a2a")
const WALL := Color("3a404c")
const GRID := Color(1, 1, 1, 0.035)
const GRID_MAJOR := Color(1, 1, 1, 0.07)

var doc: RoomDoc
var ed: Editor
var cells := {}
var door := {}
var partitions := {}
var _orig_partitions := {}
var _partition_hover: Variant = null
var upper := {}
var openings := {}
var diagonals := {}
var _orig_upper := {}
var _orig_openings := {}
var _orig_diagonals := {}
var _edit_upper := false
var _orig_cells := {}
var _orig_door := {}
var _props := []                 # [{p: Vector2, name}]
var _undo: Array = []
var _redo: Array = []
var tool := "paint"              # paint / erase / rect / door
var _scale := 18.0               # px per metre
var _pan := Vector2.ZERO          # world point at the canvas centre
var _drag := ""                  # "", "paint", "erase", "rect", "pan"
var _drag_from := Vector2.ZERO
var _rect_a := Vector2i.ZERO
var _rect_b := Vector2i.ZERO
var _rect_erase := false
var _stroke_changed := false
var _hover := Vector2i(999999, 999999)
var _hover_edge := {}
var _space := false

var _tool_btns := {}
var _freeform := false
var poly: Array[Vector2] = []
var draft: Array[Vector2] = []
var poly_door := {}
var extra_doors: Array[Dictionary] = []
var height_m := 4.0
var _orig_poly: Array[Vector2] = []
var _orig_poly_door := {}
var _orig_extra_doors: Array[Dictionary] = []
var _orig_height := 4.0
var storeys := 1                 # freeform: 1 = ground only, 2 = ground + upper floor
var stair := {}                  # freeform upper floor: {x, y, dir} stairwell centre and climb direction
var _orig_storeys := 1
var _orig_stair := {}
var _floors_opt: OptionButton
var _upper_props := 0
var _hover_v := -1
var _hover_mid := -1
var _hover_door := -1
var _drag_door := -1
var _hover_poly_edge := {}
var _hover_world := Vector2.ZERO
var _close_hover := false
var _drag_v := -1
var _drag_snap := {}
var _rect_a_w := Vector2.ZERO
var _rect_b_w := Vector2.ZERO
var _freeform_only: Array[Control] = []
var _legacy_only: Array[Control] = []
var _height_opt: OptionButton
var _add_door_btn: Button
var _stairs_btn: Button
var _shape_level: OptionButton
var _info: Label
var _msg: Label
var _apply_btn: Button
var _apply_btn2: Button
var _discard_btn2: Button
var _tool_labels := {}
var _undo_btn: Button
var _redo_btn: Button


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_ALL
	clip_contents = true
	_build_chrome()
	resized.connect(_sync_tool_labels)
	_sync_tool_labels.call_deferred()


## Tool words next to the icons at normal widths; icons only under 1100 px.
func _sync_tool_labels() -> void:
	var wide := size.x >= 1100.0
	for key in _tool_btns:
		(_tool_btns[key] as Button).text = str(_tool_labels.get(key, "")) if wide else ""
	if _apply_btn2:
		_apply_btn2.disabled = _apply_btn.disabled if _apply_btn else true
	if _discard_btn2:
		_discard_btn2.disabled = _discard_btn.disabled if _discard_btn else true


const TOOLS := [
	["paint", "brush", "Paint", "B", "Drag to add floor. Right-drag erases."],
	["rect", "square", "Rectangle", "R", "Drag a box of floor. Hold Shift to erase a box."],
	["erase", "eraser", "Erase", "E", "Drag to remove floor."],
	["diagonal", "diagonal", "Diagonal corner", "C", "Click an outside corner square to cut it at 45°. Click again to square it."],
	["door", "door", "Front door", "D", "Click an outside wall to put the door there."],
	["partition", "walls", "Partition", "P", "Click between painted cells. Shift+click adds an open doorway. Right-click removes a partition."],
	["opening", "layers", "Floor opening", "O", "On Upper, click a painted tile to toggle a 4 m floor opening."],
]
const FREEFORM_TOOLS := [
	["draw", "wall-line", "Draw walls", "W", "Click points anywhere to draw walls. Click start or Enter to close."],
	["edit", "move", "Edit corners", "V", "Drag corners to reshape, drag + to split walls, right-click to remove."],
	["ff_rect", "square", "Rectangle", "R", "Drag a quick rectangle — then pull corners or split walls freely."],
	["ff_door", "door", "Front door", "D", "Click any wall (2 m+) to place the front door there."],
	["ff_add_door", "door-plus", "Add a door", "", "Click any wall (2 m+) to add an extra door. Esc cancels."],
	["ff_stairs", "stairs", "Stairs", "S", "With 2 floors: click inside to move the stairwell, click it again to turn it."],
]


func _build_chrome() -> void:
	# ---- top: one glass strip. Tools (icon + tooltip with key) | height or floor | frame, help, more.
	var top := CenterContainer.new()
	top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top.offset_top = 12
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bar := PanelContainer.new()
	bar.add_theme_stylebox_override("panel", UITheme.glass_box(UITheme.R_CARD, Vector4(5, 5, 5, 5)))
	var r := UITheme.row(2)
	for list_pair in [[FREEFORM_TOOLS, _freeform_only], [TOOLS, _legacy_only]]:
		var list: Array = list_pair[0]
		var bucket: Array = list_pair[1]
		for t in list:
			var tip := ("%s  (%s)\n%s" % [t[2], t[3], t[4]]) if str(t[3]) != "" else ("%s\n%s" % [t[2], t[4]])
			var b := UITheme.tool_button(str(t[1]), tip, true, 18)
			b.text = str(t[2])
			b.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
			_tool_labels[str(t[0])] = str(t[2])
			b.custom_minimum_size = Vector2(0, 30)
			var key: String = t[0]
			b.pressed.connect(func(): set_tool(key))
			_tool_btns[key] = b
			r.add_child(b)
			bucket.append(b)
			if key == "ff_add_door":
				_add_door_btn = b
			if key == "ff_stairs":
				_stairs_btn = b
	r.add_child(_sep())
	_floors_opt = OptionButton.new()
	_floors_opt.add_item("1 floor", 0)
	_floors_opt.add_item("2 floors", 1)
	_floors_opt.select(0)
	_floors_opt.tooltip_text = "How many floors: 2 adds an upper floor with a stairwell"
	_floors_opt.focus_mode = Control.FOCUS_NONE
	_floors_opt.flat = true
	_floors_opt.add_theme_color_override("font_color", UITheme.TEXT)
	_floors_opt.add_theme_color_override("font_hover_color", UITheme.TEXT)
	_floors_opt.add_theme_color_override("font_pressed_color", UITheme.TEXT)
	_floors_opt.add_theme_color_override("font_disabled_color", UITheme.TEXT2)
	_floors_opt.item_selected.connect(func(idx: int): set_storeys(idx + 1))
	r.add_child(_floors_opt)
	_shape_level = OptionButton.new()
	_shape_level.add_item("Editing ground")
	_shape_level.add_item("Editing upper")
	_shape_level.tooltip_text = "Which floor you're painting"
	_shape_level.focus_mode = Control.FOCUS_NONE
	_shape_level.flat = true
	_shape_level.item_selected.connect(func(index):
		_edit_upper = index == 1
		set_tool("paint")
		_changed())
	r.add_child(_shape_level)
	_height_opt = OptionButton.new()
	_height_opt.add_item("3 m walls", 0)
	_height_opt.set_item_metadata(0, 3.0)
	_height_opt.add_item("4 m walls", 1)
	_height_opt.set_item_metadata(1, 4.0)
	_height_opt.select(1)
	_height_opt.tooltip_text = "Wall height (uses the shared Build kit)"
	_height_opt.focus_mode = Control.FOCUS_NONE
	_height_opt.flat = true
	_height_opt.item_selected.connect(func(idx: int):
		var nv := float(_height_opt.get_item_metadata(idx))
		if not is_equal_approx(height_m, nv):
			_push_undo(_snapshot())
			height_m = nv
			_changed())
	r.add_child(_height_opt)
	_freeform_only.append(_height_opt)
	r.add_child(_sep())
	_discard_btn2 = UITheme.button("Discard", "Ghost", "Discard changes: back to the building as it is  (Esc)")
	_discard_btn2.custom_minimum_size = Vector2(76, 30)
	_discard_btn2.pressed.connect(discard)
	r.add_child(_discard_btn2)
	_apply_btn2 = UITheme.button("Apply", "Primary", "Rebuild walls, floor and roof  (Enter)", "check")
	_apply_btn2.custom_minimum_size = Vector2(88, 30)
	_apply_btn2.pressed.connect(apply_shape)
	r.add_child(_apply_btn2)
	r.add_child(_sep())
	var fr := UITheme.tool_button("frame", "Frame the shape  (Home)")
	fr.pressed.connect(frame)
	r.add_child(fr)
	_more_menu = MenuButton.new()
	_more_menu.icon = Icons.tex("more", 18, Color.WHITE)
	_more_menu.flat = true
	_more_menu.focus_mode = Control.FOCUS_NONE
	_more_menu.custom_minimum_size = Vector2(30, 30)
	_more_menu.tooltip_text = "More"
	_more_menu.get_popup().add_item("Clear floor plan", 0)
	_more_menu.get_popup().id_pressed.connect(func(_i): _clear_polygon())
	r.add_child(_more_menu)
	_freeform_only.append(_more_menu)
	# Header undo/redo drive the shape history; these stay hidden as state holders.
	_undo_btn = Button.new()
	_undo_btn.visible = false
	r.add_child(_undo_btn)
	_redo_btn = Button.new()
	_redo_btn.visible = false
	r.add_child(_redo_btn)
	bar.add_child(r)
	top.add_child(bar)
	add_child(top)
	# ---- live size: a small quiet chip, top-right of the canvas (only once there is a shape)
	_stats_chip = PanelContainer.new()
	_stats_chip.add_theme_stylebox_override("panel", UITheme.glass_box(UITheme.R_CARD, Vector4(12, 7, 12, 7)))
	_stats_chip.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_stats_chip.offset_right = -14
	_stats_chip.offset_top = 14
	_stats_chip.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_stats_chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stats_chip.visible = false
	_stats = UITheme.label("", "Num")
	_stats.add_theme_color_override("font_color", UITheme.TEXT)
	_stats_chip.add_child(_stats)
	add_child(_stats_chip)
	# ---- bottom centre: the one contextual hint, and under it Apply / Discard once there's a change
	var bottom := VBoxContainer.new()
	bottom.add_theme_constant_override("separation", 8)
	bottom.alignment = BoxContainer.ALIGNMENT_END
	bottom.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	bottom.offset_bottom = -16
	bottom.grow_horizontal = Control.GROW_DIRECTION_BOTH
	bottom.grow_vertical = Control.GROW_DIRECTION_BEGIN
	bottom.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bottom)
	_game_pieces_btn = UITheme.button("Start with game building pieces", "Small", "Open an empty 3D workspace and browse game meshes", "library")
	_game_pieces_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_game_pieces_btn.pressed.connect(func(): browse_game_pieces.emit())
	bottom.add_child(_game_pieces_btn)
	_info_pill = PanelContainer.new()
	_info_pill.add_theme_stylebox_override("panel", UITheme.glass_box(UITheme.R_CARD, Vector4(12, 6, 12, 6)))
	_info_pill.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_info_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_info_pill.visible = false
	_info = UITheme.label("", "Caption")
	_info.add_theme_color_override("font_color", UITheme.TEXT2)
	_info_pill.add_child(_info)
	bottom.add_child(_info_pill)
	_action_bar = PanelContainer.new()
	_action_bar.add_theme_stylebox_override("panel", UITheme.shadowed(UITheme.box(Color(UITheme.BG1, 0.97), Color(1, 1, 1, 0.08), 14, Vector4(8, 8, 8, 8)), 24, 0.5, Vector2(0, 8)))
	_action_bar.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_action_bar.visible = false
	var ab := UITheme.row(8)
	_msg = UITheme.label("", "Caption")
	_msg.visible = false
	_msg.custom_minimum_size.x = 0
	_msg.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var msg_m := MarginContainer.new()
	msg_m.add_theme_constant_override("margin_left", 8)
	msg_m.add_theme_constant_override("margin_right", 4)
	msg_m.add_child(_msg)
	ab.add_child(msg_m)
	_discard_btn = UITheme.button("Discard", "Ghost", "Discard changes: back to the building as it is  (Esc)")
	_discard_btn.custom_minimum_size = Vector2(88, 36)
	_discard_btn.pressed.connect(discard)
	ab.add_child(_discard_btn)
	_apply_btn = UITheme.button("Apply shape", "Primary", "Rebuild walls, floor and roof  (Enter)", "check")
	_apply_btn.custom_minimum_size = Vector2(140, 36)
	_apply_btn.pressed.connect(apply_shape)
	ab.add_child(_apply_btn)
	_action_bar.add_child(ab)
	bottom.add_child(_action_bar)
	_hint_timer = Timer.new()
	_hint_timer.one_shot = true
	_hint_timer.wait_time = 4.0
	_hint_timer.timeout.connect(func():
		_hint_hold = false
		_update_hint())
	add_child(_hint_timer)
	_sync_tool_menu()


var _game_pieces_btn: Button
var _info_pill: PanelContainer
var _stats_chip: PanelContainer
var _stats: Label
var _action_bar: PanelContainer
var _hint_timer: Timer
var _hint_hold := false     # the tool just changed: show its hint for a few seconds


## The single contextual hint. Empty canvas -> the big centre prompt says it all (no pill).
func _update_hint() -> void:
	if _info_pill == null:
		return
	_update_overlay()
	_game_pieces_btn.visible = _freeform and poly.is_empty() and draft.is_empty()
	var t := ""
	if _freeform:
		if tool == "draw" and not draft.is_empty():
			t = "%d corner%s · click the first corner or press Enter to close · Backspace removes the last" % [draft.size(), "" if draft.size() == 1 else "s"]
		elif tool == "ff_add_door":
			t = "Click any wall (2 m+) to add a door · Esc cancels"
		elif tool == "ff_stairs" and storeys == 2:
			t = "Upper floor added · click inside to move the stairwell, click it again to turn it · then Apply"
		elif _hint_hold and not (poly.is_empty() and draft.is_empty()):
			t = _tool_hint(tool)
	else:
		if _edit_upper:
			t = "Upper floor · %d squares · %d open · paint over ground squares · O cuts a stair opening" % [upper.size(), openings.size()]
		elif _hint_hold:
			t = _tool_hint(tool)
	_info.text = t
	_info_pill.visible = t != ""


## Live size chip + Apply/Discard bar.
func _update_overlay() -> void:
	if _stats_chip == null:
		return
	var t := ""
	if _freeform:
		if not poly.is_empty():
			var r := Shape.poly_bounds(poly)
			t = "%.1f × %.1f m   ·   %d m²   ·   %d walls" % [r.size.x, r.size.y, roundi(Shape.poly_area(poly)), poly.size()]
			if extra_doors.size() > 0:
				t += "   ·   %d doors" % (extra_doors.size() + 1)
			if storeys == 2:
				t += "   ·   2 floors"
	elif not cells.is_empty():
		var r := Shape.bounds(cells)
		var area := (float(cells.size()) - float(diagonals.size()) * 0.5) * Shape.TILE * Shape.TILE
		t = "%d × %d m   ·   %d m²   ·   %d walls" % [int(r.size.x), int(r.size.y), int(area), Shape.boundary(cells, diagonals).size() + diagonals.size()]
	_stats.text = t
	_stats_chip.visible = t != ""
	if _action_bar:
		_action_bar.visible = is_dirty() or (_msg != null and _msg.text != "")
	_sync_tool_labels()


func _tool_hint(key: String) -> String:
	for list in [FREEFORM_TOOLS, TOOLS]:
		for tt in list:
			if str(tt[0]) == key:
				return str(tt[4])
	return ""


var _tool_menu: MenuButton
var _more_menu: MenuButton


func _fill_tool_menu() -> void:
	var pop := _tool_menu.get_popup()
	pop.clear()
	var list: Array = FREEFORM_TOOLS if _freeform else TOOLS
	for i in list.size():
		var t: Array = list[i]
		pop.add_radio_check_item("%s\t%s" % [t[2], t[3]], i)
		pop.set_item_icon(i, Icons.tex(str(t[1]), 16, UITheme.TEXT2))
		pop.set_item_checked(i, str(t[0]) == tool)
		pop.set_item_tooltip(i, str(t[4]))


func _sync_tool_menu() -> void:
	if _tool_menu == null or not is_instance_valid(_tool_menu):
		return
	var list: Array = FREEFORM_TOOLS if _freeform else TOOLS
	var label := "Tools"
	var ic := "shape"
	for t in list:
		if str(t[0]) == tool:
			label = str(t[2])
			ic = str(t[1])
	_tool_menu.text = label + "  ▾"
	_tool_menu.icon = Icons.tex(ic, 16, UITheme.TEXT)


var _stat_lbls := {}
var _door_lbl: Label
var _discard_btn: Button
var _side_sub: Label


## Shape mode no longer uses the side Inspector: size, door and Apply / Discard live on the canvas.
## Kept as an (empty) pane so the editor's pane table stays uniform.
func side_panel() -> Control:
	var host := Control.new()
	host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return host


func _gap(px: int) -> Control:
	var c := Control.new()
	c.custom_minimum_size.y = px
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


func _sep() -> Control:
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 4)
	m.add_theme_constant_override("margin_right", 4)
	m.add_child(UITheme.vsep(18))
	return m


# ================================================================ open / close
func _apply_mode_visibility() -> void:
	for c in _freeform_only:
		c.visible = _freeform
	for c in _legacy_only:
		c.visible = not _freeform
	_sync_floor_controls()
	_sync_tool_menu()
	if _side_sub:
		_side_sub.text = "Draw any floor plan freely. Walls, corners and roof follow the outline." if _freeform else "Paint the floor plan in 4 m squares. Walls, corners and roof follow the outline."


## Floors: how many storeys the building has (1 or 2). Grid buildings paint their upper floor;
## freeform buildings repeat the outline upstairs with a stairwell.
func floor_count() -> int:
	if _freeform:
		return storeys
	return 2 if not upper.is_empty() else 1


func set_storeys(n: int) -> void:
	n = clampi(n, 1, 2)
	if n == floor_count():
		_sync_floor_controls()
		return
	_push_undo(_snapshot())
	if _freeform:
		storeys = n
		if n == 2:
			if not Shape.stair_ok(poly, stair, height_m):
				stair = Shape.auto_stair(poly, poly_door, height_m)
			set_tool("ff_stairs")
		else:
			if tool == "ff_stairs":
				set_tool("edit")
	else:
		if n == 2:
			upper = {}
			for c in cells:
				if not diagonals.has(c):
					upper[c] = true
			_edit_upper = true
			set_tool("opening")
		else:
			upper = {}
			openings = {}
			_edit_upper = false
			set_tool("paint")
	_changed()


## Shown in the strip: the floors picker (and, for grid buildings with an upper floor, which one you paint).
func _sync_floor_controls() -> void:
	if _floors_opt == null:
		return
	var n := floor_count()
	_floors_opt.select(n - 1)
	_floors_opt.disabled = _freeform and poly.size() < 3
	_shape_level.visible = not _freeform and n == 2
	if _shape_level.visible:
		_shape_level.select(1 if _edit_upper else 0)
	if _stairs_btn:
		_stairs_btn.visible = _freeform and storeys == 2


func _place_stair(at: Vector2) -> void:
	var w := to_world(at)
	var r := Shape.stair_rect(stair)
	var cand := []
	if r.has_area() and r.has_point(w):
		var d0 := int(stair.get("dir", 0))
		for k in range(1, 5):
			cand.append({"x": stair.x, "y": stair.y, "dir": (d0 + k) % 4})
	else:
		var c := Vector2(snappedf(w.x, 0.5), snappedf(w.y, 0.5))
		var d0 := int(stair.get("dir", 0))
		for k in 4:
			cand.append({"x": c.x, "y": c.y, "dir": (d0 + k) % 4})
	for st in cand:
		if Shape.stair_ok(poly, st, height_m):
			_push_undo(_snapshot())
			stair = st
			_changed()
			return
	_flash_msg("No room for a 2 × 4 m stairwell there. Try further from the walls' corners.")


func _clear_polygon() -> void:
	if poly.is_empty() and draft.is_empty():
		return
	_push_undo(_snapshot())
	poly.clear()
	draft.clear()
	poly_door = {}
	extra_doors.clear()
	set_tool("draw")
	_changed()


func open(d: RoomDoc, e: Editor) -> void:
	doc = d
	ed = e
	_freeform = str(doc.source.get("shape_mode", "")) == "polygon"
	_apply_mode_visibility()
	var sz: Array = doc.source.get("size", [])
	height_m = 3.0 if sz.size() >= 3 and is_equal_approx(float(sz[2]), 3.0) else 4.0
	_orig_height = height_m
	if _height_opt:
		_height_opt.select(0 if is_equal_approx(height_m, 3.0) else 1)
	if _freeform:
		poly = Shape.polygon_from_doc(doc)
		draft.clear()
		var de: Dictionary = doc.source.get("door_edge", {})
		poly_door = de.duplicate() if de is Dictionary else {}
		if not poly.is_empty() and Shape.check_polygon(poly, poly_door) != "":
			poly_door = Shape.default_door_edge(poly)
		extra_doors = Shape.extra_doors_from_doc(doc)
		storeys = 2 if doc.upper_floor_z() > 0.0 else 1
		var st_src = doc.source.get("stair", {})
		stair = (st_src as Dictionary).duplicate() if st_src is Dictionary else {}
		if not stair.is_empty():
			stair = {"x": float(stair.get("x", 0.0)), "y": float(stair.get("y", 0.0)), "dir": int(stair.get("dir", 0))}
		_orig_storeys = storeys
		_orig_stair = stair.duplicate()
		_orig_poly = poly.duplicate()
		_orig_poly_door = poly_door.duplicate()
		_orig_extra_doors = _dup_doors(extra_doors)
		cells = {}
		door = {}
		upper = {}
		openings = {}
		diagonals = {}
		partitions = {}
	else:
		poly = []
		draft = []
		poly_door = {}
		_orig_poly = []
		_orig_poly_door = {}
		cells = Shape.cells_from_doc(doc)
		door = Shape.door_from_doc(doc, cells)
		if not Shape.door_ok(cells, door):
			door = Shape.default_door(cells)
		upper = Shape.cells_from_source(doc, "upper_cells")
		openings = Shape.cells_from_source(doc, "upper_openings")
		diagonals = Shape.diagonals_from_doc(doc)
		_orig_upper = upper.duplicate()
		_orig_openings = openings.duplicate()
		_orig_diagonals = diagonals.duplicate()
		_edit_upper = false
		_shape_level.select(0)
		storeys = 1
		stair = {}
		_orig_storeys = 1
		_orig_stair = {}
		partitions = Shape.partitions_from_doc(doc)
		_orig_partitions = partitions.duplicate()
		_orig_cells = cells.duplicate()
		_orig_door = door.duplicate()
	_undo.clear()
	_redo.clear()
	_props.clear()
	for i in doc.n:
		if Shape.is_structural(doc, i):
			continue
		var st := doc.state(i)
		if st.hidden or str(st.model) == "sky_spare":
			continue
		var p: Array = st.position
		_props.append({"p": Vector2(float(p[0]), float(p[1])), "z": float(p[2]), "name": ed.display_name(i) if ed else str(st.model)})
	if _freeform:
		set_tool("draw" if poly.is_empty() else "edit")
	else:
		set_tool("paint")
	visible = true
	grab_focus()
	frame.call_deferred()
	_changed()


func is_dirty() -> bool:
	if _freeform:
		if poly.size() != _orig_poly.size():
			return true
		for i in poly.size():
			if not poly[i].is_equal_approx(_orig_poly[i]):
				return true
		return poly_door != _orig_poly_door or extra_doors != _orig_extra_doors or not is_equal_approx(height_m, _orig_height) \
			or storeys != _orig_storeys or (storeys == 2 and stair != _orig_stair)
	return not _same(cells, _orig_cells) or door != _orig_door or partitions != _orig_partitions or upper != _orig_upper or openings != _orig_openings or diagonals != _orig_diagonals


func can_apply() -> bool:
	if not is_dirty():
		return false
	if _freeform:
		return Shape.check_polygon(poly, poly_door) == ""
	return Shape.check(cells, door, diagonals) == ""


static func _same(a: Dictionary, b: Dictionary) -> bool:
	if a.size() != b.size():
		return false
	for k in a:
		if not b.has(k):
			return false
	return true


func cancel_shape() -> void:
	visible = false
	closed.emit()


## Throw away unapplied changes (stays in Shape mode).
func discard() -> void:
	if not is_dirty():
		return
	_push_undo(_snapshot())
	if _freeform:
		poly = _orig_poly.duplicate()
		draft.clear()
		poly_door = _orig_poly_door.duplicate()
		extra_doors = _dup_doors(_orig_extra_doors)
		height_m = _orig_height
		storeys = _orig_storeys
		stair = _orig_stair.duplicate()
		if _height_opt:
			_height_opt.select(0 if is_equal_approx(height_m, 3.0) else 1)
	else:
		cells = _orig_cells.duplicate()
		door = _orig_door.duplicate()
		partitions = _orig_partitions.duplicate()
		upper = _orig_upper.duplicate()
		openings = _orig_openings.duplicate()
		diagonals = _orig_diagonals.duplicate()
	_changed()


func apply_shape() -> void:
	if _freeform:
		var why := Shape.check_polygon(poly, poly_door)
		if why != "":
			_flash_msg(why)
			return
		if not is_dirty():
			_set_msg("Nothing to apply yet — the shape is unchanged.", UITheme.TEXT2)
			return
		if ed and not ed.save(false):
			_flash_msg("Couldn't save the layout first, so the shape wasn't changed.")
			return
		var res := Shape.apply_polygon(doc, poly, poly_door, height_m, extra_doors, storeys, stair)
		if res.err != "":
			_flash_msg(res.err)
			return
		visible = false
		applied.emit(res)
		return
	var why := Shape.check(cells, door, diagonals)
	if why != "":
		_flash_msg(why)
		return
	if not is_dirty():
		_set_msg("Nothing to apply yet — the shape is unchanged.", UITheme.TEXT2)
		return
	if ed and not ed.save(false):
		_flash_msg("Couldn't save the layout first, so the shape wasn't changed.")
		return
	var res := Shape.apply(doc, cells, door, partitions, upper, openings, diagonals)
	if res.err != "":
		_flash_msg(res.err)
		return
	visible = false
	applied.emit(res)


func set_tool(t: String) -> void:
	var changed := t != tool
	tool = t
	for k in _tool_btns:
		_tool_btns[k].set_pressed_no_signal(k == t)
	if changed and _hint_timer and is_inside_tree():
		_hint_hold = true
		_hint_timer.start()
	_update_hint()
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if t == "door" else Control.CURSOR_CROSS
	_sync_tool_menu()
	queue_redraw()


# ================================================================ undo
static func _dup_doors(arr: Array[Dictionary]) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for d in arr:
		out.append(d.duplicate())
	return out


func _snapshot() -> Dictionary:
	if _freeform:
		return {"poly": poly.duplicate(), "draft": draft.duplicate(), "poly_door": poly_door.duplicate(), "extra_doors": _dup_doors(extra_doors), "height_m": height_m, "storeys": storeys, "stair": stair.duplicate()}
	return {"cells": cells.duplicate(), "door": door.duplicate(), "partitions": partitions.duplicate(), "upper": upper.duplicate(), "openings": openings.duplicate(), "diagonals": diagonals.duplicate()}


func _push_undo(snap: Dictionary) -> void:
	_undo.append(snap)
	if _undo.size() > 200:
		_undo.pop_front()
	_redo.clear()


func can_undo() -> bool:
	return not _undo.is_empty()


func can_redo() -> bool:
	return not _redo.is_empty()


func undo() -> void:
	if _undo.is_empty():
		return
	_redo.append(_snapshot())
	var s: Dictionary = _undo.pop_back()
	if _freeform:
		poly.assign(s.poly)
		draft.assign(s.draft)
		poly_door = s.poly_door.duplicate()
		extra_doors = _dup_doors(s.get("extra_doors", []))
		height_m = float(s.get("height_m", 4.0))
		storeys = int(s.get("storeys", 1))
		stair = (s.get("stair", {}) as Dictionary).duplicate()
		if _height_opt:
			_height_opt.select(0 if is_equal_approx(height_m, 3.0) else 1)
		if not draft.is_empty():
			set_tool("draw")
		elif not poly.is_empty() and tool == "draw":
			set_tool("edit")
	else:
		cells = s.cells
		door = s.door
		partitions = s.partitions
		upper = s.upper
		openings = s.openings
		diagonals = s.get("diagonals", {})
	_changed()


func redo() -> void:
	if _redo.is_empty():
		return
	_undo.append(_snapshot())
	var s: Dictionary = _redo.pop_back()
	if _freeform:
		poly.assign(s.poly)
		draft.assign(s.draft)
		poly_door = s.poly_door.duplicate()
		extra_doors = _dup_doors(s.get("extra_doors", []))
		height_m = float(s.get("height_m", 4.0))
		storeys = int(s.get("storeys", 1))
		stair = (s.get("stair", {}) as Dictionary).duplicate()
		if _height_opt:
			_height_opt.select(0 if is_equal_approx(height_m, 3.0) else 1)
		if not draft.is_empty():
			set_tool("draw")
		elif not poly.is_empty() and tool == "draw":
			set_tool("edit")
	else:
		cells = s.cells
		door = s.door
		partitions = s.partitions
		upper = s.upper
		openings = s.openings
		diagonals = s.get("diagonals", {})
	_changed()


## After any change: keep the door valid, update the readouts.
func _changed() -> void:
	if _freeform:
		var r := Shape.poly_bounds(poly)
		var area := Shape.poly_area(poly)
		var why := ""
		if not poly.is_empty():
			if poly_door.is_empty() or int(poly_door.get("edge", -1)) >= poly.size():
				poly_door = Shape.default_door_edge(poly)
			why = Shape.check_polygon(poly, poly_door)
		var out := 0
		_upper_props = 0
		for pr in _props:
			if not poly.is_empty() and not Shape.point_in_poly(poly, pr.p):
				out += 1
			if _orig_storeys == 2 and storeys == 1 and float(pr.get("z", 0.0)) >= _orig_height - 0.05:
				_upper_props += 1
		if storeys == 2 and poly.size() >= 3 and not Shape.stair_ok(poly, stair, height_m):
			stair = Shape.auto_stair(poly, poly_door, height_m)
		if why == "" and storeys == 2 and stair.is_empty() and poly.size() >= 3:
			why = "There's no room for a 2 × 4 m stairwell. Make the building bigger, or use 1 floor."
		if why != "":
			_set_msg(why, UITheme.WARN)
		elif _upper_props > 0:
			_set_msg("Removing the upper floor leaves %d prop%s floating up there." % [_upper_props, "" if _upper_props == 1 else "s"], UITheme.WARN)
		elif out > 0:
			_set_msg("%d prop%s will be outside the walls (shown red)." % [out, "" if out == 1 else "s"], UITheme.WARN)
		else:
			_set_msg("", UITheme.TEXT2)
		_update_hint()
		_apply_btn.disabled = poly.is_empty() or why != "" or not is_dirty()
		if _discard_btn:
			_discard_btn.disabled = not is_dirty()
		if not _stat_lbls.is_empty():
			_stat_lbls.size.text = "%.1f × %.1f m" % [r.size.x, r.size.y] if not poly.is_empty() else "—"
			_stat_lbls.area.text = "%d m²" % roundi(area) if not poly.is_empty() else "—"
			_stat_lbls.walls.text = str(poly.size()) if not poly.is_empty() else "0"
		if _door_lbl:
			if poly.is_empty() or poly_door.is_empty():
				_door_lbl.text = "Goes on any wall 2 m or longer, once the outline is drawn."
			else:
				var ex_txt := "" if extra_doors.is_empty() else " · +%d extra" % extra_doors.size()
				_door_lbl.text = "Front on wall #%d%s." % [int(poly_door.edge) + 1, ex_txt]
		if _add_door_btn:
			_add_door_btn.disabled = poly.size() < 3
		_sync_floor_controls()
		_undo_btn.disabled = _undo.is_empty()
		_redo_btn.disabled = _redo.is_empty()
		history_changed.emit()
		queue_redraw()
		return
	for c in upper.keys():
		if not cells.has(c):
			upper.erase(c)
	for c in openings.keys():
		if not upper.has(c):
			openings.erase(c)
	for key in partitions.keys():
		if not Shape.partition_valid(cells, key):
			partitions.erase(key)
	for c in diagonals.keys():
		if Shape.can_diagonal(cells, c) != str(diagonals[c]):
			diagonals.erase(c)
	if not Shape.door_ok(cells, door, diagonals):
		door = Shape.default_door(cells, diagonals)
	var r := Shape.bounds(cells) if not cells.is_empty() else Rect2()
	var area := (float(cells.size()) - float(diagonals.size()) * 0.5) * Shape.TILE * Shape.TILE
	var why := Shape.check(cells, door, diagonals)
	var out := 0
	for pr in _props:
		if not Shape.inside(cells, pr.p, diagonals):
			out += 1
	if why != "":
		_set_msg(why, UITheme.WARN)
	elif out > 0:
		_set_msg("%d prop%s will be outside the walls (shown red)." % [out, "" if out == 1 else "s"], UITheme.WARN)
	else:
		_set_msg("", UITheme.TEXT2)
	_update_hint()
	_apply_btn.disabled = why != "" or not is_dirty()
	if _discard_btn:
		_discard_btn.disabled = not is_dirty()
	if not _stat_lbls.is_empty():
		_stat_lbls.size.text = "%d × %d m" % [int(r.size.x), int(r.size.y)] if not cells.is_empty() else "—"
		_stat_lbls.area.text = "%d m²" % int(area)
		_stat_lbls.walls.text = str(Shape.boundary(cells, diagonals).size() + diagonals.size())
	if _door_lbl:
		if door.is_empty():
			_door_lbl.text = "No outside wall to put it on."
		else:
			var facing: String = {"s": "front", "n": "back", "w": "left", "e": "right"}[door.side]
			_door_lbl.text = "On the %s side%s." % [facing, "" if door == _orig_door else " (moved)"]
	_sync_floor_controls()
	_undo_btn.disabled = _undo.is_empty()
	_redo_btn.disabled = _redo.is_empty()
	history_changed.emit()
	queue_redraw()


func _set_msg(t: String, col: Color) -> void:
	_msg.text = t
	_msg.visible = t != ""
	_msg.add_theme_color_override("font_color", col)


func _flash_msg(t: String) -> void:
	_set_msg(t, UITheme.ERR)
	var tw := create_tween()
	_msg.modulate = Color(1.4, 1.4, 1.4)
	tw.tween_property(_msg, "modulate", Color.WHITE, 0.4)


# ================================================================ view
func to_screen(p: Vector2) -> Vector2:
	# world +y is up on screen
	return size / 2.0 + Vector2(p.x - _pan.x, -(p.y - _pan.y)) * _scale


func to_world(s: Vector2) -> Vector2:
	var d := (s - size / 2.0) / _scale
	return _pan + Vector2(d.x, -d.y)


func frame() -> void:
	if _freeform:
		var pts := poly if not poly.is_empty() else draft
		if pts.is_empty():
			_pan = Vector2.ZERO
			_scale = 28.0
			queue_redraw()
			return
		var rp := Shape.poly_bounds(pts).grow(6.0)
		_pan = rp.get_center()
		if size.x > 0 and size.y > 0:
			_scale = clampf(minf((size.x - 80) / maxf(rp.size.x, 4.0), (size.y - 200) / maxf(rp.size.y, 4.0)), 4.0, 80.0)
		queue_redraw()
		return
	var r := Shape.bounds(cells) if not cells.is_empty() else Rect2(-8, 0, 16, 16)
	r = r.grow(6.0)
	_pan = r.get_center()
	if size.x > 0 and size.y > 0:
		_scale = clampf(minf((size.x - 80) / r.size.x, (size.y - 200) / r.size.y), 4.0, 80.0)
	queue_redraw()


func _cell_at(s: Vector2) -> Vector2i:
	return Shape.cell_of(to_world(s))


## The outside edge nearest the mouse (within ~1.2 m), for the door tool.
func _edge_at(s: Vector2) -> Dictionary:
	var w := to_world(s)
	var best := {}
	var bd := 1.4
	for e in Shape.boundary(cells, diagonals):
		var m := Shape.side_mid(e.cell, e.side)
		var d := m.distance_to(w)
		if d < bd:
			bd = d
			best = e
	return best


# ================================================================ input
func _partition_at(at: Vector2) -> Variant:
	var point := to_world(at)
	var cell := Shape.cell_of(point)
	var best: Variant = null
	var distance := 0.9
	for key in [Vector3i(cell.x, cell.y, 0), Vector3i(cell.x, cell.y, 1),
			Vector3i(cell.x, cell.y - 1, 0), Vector3i(cell.x - 1, cell.y, 1)]:
		if not Shape.partition_valid(cells, key):
			continue
		var axis := Vector2.RIGHT if key.z == 0 else Vector2.DOWN
		var middle := Shape.partition_midpoint(key)
		var half := axis * Shape.TILE * 0.5
		var near := Geometry2D.get_closest_point_to_segment(point, middle - half, middle + half)
		var delta := point.distance_to(near)
		if delta < distance:
			best = key
			distance = delta
	return best


func _edit_partition(at: Vector2, kind: String) -> void:
	var key = _partition_at(at)
	if key == null:
		_flash_msg("Click a shared edge between two painted floor cells.")
		return
	if str(partitions.get(key, "")) == kind:
		return
	_push_undo(_snapshot())
	if kind.is_empty():
		partitions.erase(key)
	else:
		partitions[key] = kind
	_changed()


func _snap_world(raw: Vector2, shift: bool) -> Vector2:
	if shift:
		return raw
	return Vector2(snappedf(raw.x, 0.5), snappedf(raw.y, 0.5))


func _snap_draw_pt(screen_pos: Vector2, shift: bool, ctrl: bool) -> Vector2:
	var raw := to_world(screen_pos)
	if draft.is_empty():
		return _snap_world(raw, shift)
	if draft.size() >= 3 and to_screen(draft[0]).distance_to(screen_pos) <= 14.0:
		_close_hover = true
		return draft[0]
	_close_hover = false
	var last := draft[-1]
	var d := raw - last
	var dist := d.length()
	if dist < 0.05:
		return last
	if shift:
		return raw
	var step_deg := 45.0 if ctrl else 15.0
	var ang := deg_to_rad(snappedf(rad_to_deg(atan2(d.y, d.x)), step_deg))
	var slen := maxf(0.5, snappedf(dist, 0.5))
	return last + Vector2(cos(ang), sin(ang)) * slen


func _poly_hit_vertex(screen_pos: Vector2) -> int:
	for i in poly.size():
		if to_screen(poly[i]).distance_to(screen_pos) <= 12.0:
			return i
	return -1


func _poly_hit_mid(screen_pos: Vector2) -> int:
	for i in poly.size():
		var mid := (poly[i] + poly[(i + 1) % poly.size()]) * 0.5
		if to_screen(mid).distance_to(screen_pos) <= 12.0:
			return i
	return -1


func _door_world_pos(de: Dictionary) -> Vector2:
	var ei := int(de.get("edge", -1))
	if ei < 0 or ei >= poly.size():
		return Vector2(INF, INF)
	var a: Vector2 = poly[ei]
	var b: Vector2 = poly[(ei + 1) % poly.size()]
	var L := a.distance_to(b)
	if L < 1.99:
		return Vector2(INF, INF)
	var u := (b - a) / L
	var s := clampf(float(de.get("t", 0.5)) * L, 1.0, L - 1.0)
	return a + u * s


func _door_pill_pos(de: Dictionary) -> Vector2:
	var ei := int(de.get("edge", -1))
	if ei < 0 or ei >= poly.size():
		return Vector2(INF, INF)
	var a: Vector2 = poly[ei]
	var b: Vector2 = poly[(ei + 1) % poly.size()]
	var L := a.distance_to(b)
	if L < 1.99:
		return Vector2(INF, INF)
	var u := (b - a) / L
	var nrm := Vector2(u.y, -u.x)
	var s := clampf(float(de.get("t", 0.5)) * L, 1.0, L - 1.0)
	return to_screen(a + u * s + nrm * 3.2)


func _poly_hit_door(screen_pos: Vector2) -> int:
	if not poly_door.is_empty():
		var wp := _door_world_pos(poly_door)
		if wp.x < INF and (to_screen(wp).distance_to(screen_pos) <= 18.0 or _door_pill_pos(poly_door).distance_to(screen_pos) <= 22.0):
			return 0
	for k in extra_doors.size():
		var de: Dictionary = extra_doors[k]
		var wp := _door_world_pos(de)
		if wp.x < INF and (to_screen(wp).distance_to(screen_pos) <= 18.0 or _door_pill_pos(de).distance_to(screen_pos) <= 22.0):
			return k + 1
	return -1


func _poly_edge_at_free(screen_pos: Vector2, shift := false, exclude_door_idx := -1, max_dist := 1.6) -> Dictionary:
	var w := to_world(screen_pos)
	var best := {}
	var bd := max_dist
	for i in poly.size():
		var a: Vector2 = poly[i]
		var b: Vector2 = poly[(i + 1) % poly.size()]
		var L := a.distance_to(b)
		if L < 1.99:
			continue
		var u := (b - a) / L
		var s := clampf((w - a).dot(u), 1.0, L - 1.0)
		if not shift:
			s = clampf(snappedf(s, 0.5), 1.0, L - 1.0)
		var near := a + u * s
		var d := w.distance_to(near)
		if d < bd:
			var clash := false
			if exclude_door_idx != 0 and int(poly_door.get("edge", -1)) == i:
				var s0 := clampf(float(poly_door.get("t", 0.5)) * L, 1.0, L - 1.0)
				if absf(s - s0) < 2.1:
					clash = true
			for k in extra_doors.size():
				if exclude_door_idx != k + 1 and int(extra_doors[k].get("edge", -1)) == i:
					var sk := clampf(float(extra_doors[k].get("t", 0.5)) * L, 1.0, L - 1.0)
					if absf(s - sk) < 2.1:
						clash = true
						break
			if not clash:
				bd = d
				best = {"edge": i, "t": snappedf(s / L, 0.001)}
	return best


func _poly_edge_at(screen_pos: Vector2) -> Dictionary:
	return _poly_edge_at_free(screen_pos, false, 0, 1.4)


func _close_draft() -> void:
	if draft.size() < 3:
		return
	var norm := Shape.normalize_poly(draft)
	if norm.size() < 3:
		_flash_msg("Need at least 3 distinct corners.")
		return
	_push_undo(_snapshot())
	poly = norm
	draft.clear()
	_close_hover = false
	poly_door = Shape.default_door_edge(poly)
	set_tool("edit")
	_changed()


func _gui_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton:
		var mb := ev as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			if mb.pressed:
				var before := to_world(mb.position)
				_scale = clampf(_scale * (1.15 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.15), 4.0, 80.0)
				_pan += before - to_world(mb.position)
				queue_redraw()
			accept_event()
			return
		if _freeform:
			if mb.pressed:
				grab_focus()
				if mb.button_index == MOUSE_BUTTON_MIDDLE or (mb.button_index == MOUSE_BUTTON_LEFT and _space):
					_drag = "pan"
					_drag_from = mb.position
				elif mb.button_index == MOUSE_BUTTON_LEFT:
					if mb.double_click and tool == "draw" and draft.size() >= 3:
						_close_draft()
					else:
						_begin_freeform(mb.position, mb.shift_pressed, mb.ctrl_pressed)
				elif mb.button_index == MOUSE_BUTTON_RIGHT:
					if tool == "draw" and not draft.is_empty():
						_push_undo(_snapshot())
						draft.pop_back()
						_changed()
					elif tool in ["edit", "ff_door", "ff_add_door"]:
						var di := _poly_hit_door(mb.position)
						if di > 0:
							_push_undo(_snapshot())
							extra_doors.remove_at(di - 1)
							_hover_door = -1
							_changed()
						elif di == 0:
							_flash_msg("Front door can't be removed — drag it along any wall.")
						elif tool == "edit":
							var vi := _poly_hit_vertex(mb.position)
							if vi >= 0:
								if poly.size() <= 3:
									_flash_msg("A building needs at least 3 corners.")
								else:
									_push_undo(_snapshot())
									poly.remove_at(vi)
									var de := int(poly_door.get("edge", -1))
									if de == vi or de >= poly.size():
										poly_door = Shape.default_door_edge(poly)
									elif de > vi:
										poly_door["edge"] = de - 1
									for k in range(extra_doors.size() - 1, -1, -1):
										var ee := int(extra_doors[k].get("edge", -1))
										if ee == vi or ee >= poly.size():
											extra_doors.remove_at(k)
										elif ee > vi:
											extra_doors[k]["edge"] = ee - 1
									_changed()
			else:
				_end_freeform()
			accept_event()
			return
		if mb.pressed:
			grab_focus()
			if mb.button_index == MOUSE_BUTTON_MIDDLE or (mb.button_index == MOUSE_BUTTON_LEFT and _space):
				_drag = "pan"
				_drag_from = mb.position
			elif mb.button_index == MOUSE_BUTTON_LEFT:
				_begin(tool, mb.position, mb.shift_pressed)
			elif mb.button_index == MOUSE_BUTTON_RIGHT and tool == "partition" and not _edit_upper:
				_edit_partition(mb.position, "")
			elif mb.button_index == MOUSE_BUTTON_RIGHT:
				_begin("erase" if tool != "rect" else "rect", mb.position, true)
		else:
			_end()
		accept_event()
	elif ev is InputEventMouseMotion:
		var mm := ev as InputEventMouseMotion
		if _drag == "pan":
			_pan -= Vector2(mm.relative.x, -mm.relative.y) / _scale
		elif _freeform:
			if _drag == "poly_v" and _drag_v >= 0 and _drag_v < poly.size():
				poly[_drag_v] = _snap_world(to_world(mm.position), mm.shift_pressed)
				_changed()
			elif _drag == "poly_door":
				var moved := _poly_edge_at_free(mm.position, mm.shift_pressed, _drag_door, 4.5)
				if not moved.is_empty():
					if _drag_door == 0:
						poly_door = moved
					elif _drag_door > 0 and _drag_door - 1 < extra_doors.size():
						extra_doors[_drag_door - 1] = moved
					_changed()
			elif _drag == "poly_rect":
				_rect_b_w = _snap_world(to_world(mm.position), mm.shift_pressed)
			_hover_world = _snap_draw_pt(mm.position, mm.shift_pressed, mm.ctrl_pressed) if tool == "draw" else _snap_world(to_world(mm.position), mm.shift_pressed)
			_hover_door = _poly_hit_door(mm.position) if tool in ["edit", "ff_door"] and _drag == "" else -1
			_hover_v = _poly_hit_vertex(mm.position) if tool == "edit" and _drag == "" and _hover_door < 0 else -1
			_hover_mid = _poly_hit_mid(mm.position) if tool == "edit" and _drag == "" and _hover_door < 0 and _hover_v < 0 else -1
			if tool == "ff_door" and _hover_door < 0:
				_hover_poly_edge = _poly_edge_at_free(mm.position, mm.shift_pressed, 0, 1.6)
			elif tool == "ff_add_door":
				_hover_poly_edge = _poly_edge_at_free(mm.position, mm.shift_pressed, -1, 1.6)
			else:
				_hover_poly_edge = {}
			if _hover_door >= 0 or _drag == "poly_door":
				mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
			else:
				mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if tool in ["ff_door", "ff_add_door"] else Control.CURSOR_CROSS
			queue_redraw()
			accept_event()
			return
		elif _drag == "paint" or _drag == "erase":
			_stroke(mm.position, _drag == "paint")
		elif _drag == "rect":
			_rect_b = _cell_at(mm.position)
		_hover = _cell_at(mm.position)
		_hover_edge = _edge_at(mm.position) if tool == "door" else {}
		_partition_hover = _partition_at(mm.position) if tool == "partition" else null
		queue_redraw()
		accept_event()


func _begin_freeform(at: Vector2, shift: bool, ctrl: bool) -> void:
	match tool:
		"draw":
			var pt := _snap_draw_pt(at, shift, ctrl)
			if draft.size() >= 3 and _close_hover:
				_close_draft()
				return
			if draft.is_empty() and not poly.is_empty():
				var snap := _snapshot()
				poly.clear()
				poly_door = {}
				extra_doors.clear()
				draft.append(pt)
				_push_undo(snap)
				_changed()
			elif draft.is_empty() or draft[-1].distance_to(pt) >= 0.25:
				_push_undo(_snapshot())
				draft.append(pt)
				_changed()
		"edit":
			var di := _poly_hit_door(at)
			if di >= 0:
				_drag_snap = _snapshot()
				_drag = "poly_door"
				_drag_door = di
				return
			var vi := _poly_hit_vertex(at)
			if vi >= 0:
				_drag_snap = _snapshot()
				_drag = "poly_v"
				_drag_v = vi
				return
			var mi := _poly_hit_mid(at)
			if mi >= 0:
				_push_undo(_snapshot())
				var mid := (poly[mi] + poly[(mi + 1) % poly.size()]) * 0.5
				poly.insert(mi + 1, mid)
				var de := int(poly_door.get("edge", -1))
				if de > mi:
					poly_door["edge"] = de + 1
				for ex in extra_doors:
					if int(ex.get("edge", -1)) > mi:
						ex["edge"] = int(ex.edge) + 1
				_drag_snap = {}
				_drag = "poly_v"
				_drag_v = mi + 1
				_changed()
		"ff_rect":
			_drag = "poly_rect"
			_rect_a_w = _snap_world(to_world(at), shift)
			_rect_b_w = _rect_a_w
		"ff_door":
			var di := _poly_hit_door(at)
			if di >= 0:
				_drag_snap = _snapshot()
				_drag = "poly_door"
				_drag_door = di
				return
			var e := _poly_edge_at_free(at, shift, 0, 1.6)
			if e.is_empty():
				_flash_msg("Click a wall at least 2 m long (clear of other doors) to place the front door.")
				return
			_drag_snap = _snapshot()
			poly_door = e
			_drag = "poly_door"
			_drag_door = 0
			_changed()
		"ff_stairs":
			if storeys == 2 and poly.size() >= 3:
				_place_stair(at)
		"ff_add_door":
			var e := _poly_edge_at_free(at, shift, -1, 1.6)
			if e.is_empty():
				_flash_msg("Click a wall at least 2 m long (clear of existing doors) to add a door.")
				return
			_push_undo(_snapshot())
			extra_doors.append(e)
			set_tool("edit")
			_changed()


func _end_freeform() -> void:
	if _drag == "poly_v":
		if not _drag_snap.is_empty():
			var old_p: Array = _drag_snap.poly
			var moved := old_p.size() != poly.size()
			if not moved:
				for i in poly.size():
					if not poly[i].is_equal_approx(old_p[i]):
						moved = true
						break
			if moved:
				_push_undo(_drag_snap)
			_drag_snap = {}
		_drag_v = -1
		_changed()
	elif _drag == "poly_door":
		if not _drag_snap.is_empty():
			if poly_door != _drag_snap.poly_door or extra_doors != _drag_snap.extra_doors:
				_push_undo(_drag_snap)
			_drag_snap = {}
		_drag_door = -1
		_changed()
	elif _drag == "poly_rect":
		var x0 := minf(_rect_a_w.x, _rect_b_w.x)
		var x1 := maxf(_rect_a_w.x, _rect_b_w.x)
		var y0 := minf(_rect_a_w.y, _rect_b_w.y)
		var y1 := maxf(_rect_a_w.y, _rect_b_w.y)
		if x1 - x0 >= 1.5 and y1 - y0 >= 1.5:
			_push_undo(_snapshot())
			poly = [Vector2(x0, y0), Vector2(x1, y0), Vector2(x1, y1), Vector2(x0, y1)]
			draft.clear()
			extra_doors.clear()
			poly_door = Shape.default_door_edge(poly)
			set_tool("edit")
			_changed()
	_drag = ""
	queue_redraw()


func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_EXIT:
		_hover = Vector2i(999999, 999999)
		_hover_edge = {}
		_partition_hover = null
		queue_redraw()
	elif what == NOTIFICATION_RESIZED and visible:
		queue_redraw()


func _begin(t: String, at: Vector2, shift: bool) -> void:
	if _edit_upper and t in ["door", "partition", "diagonal"]:
		_flash_msg("Front doors, partitions and diagonal corners are edited on Ground.")
		return
	match t:
		"diagonal":
			var c := _cell_at(at)
			if diagonals.has(c):
				_push_undo(_snapshot())
				diagonals.erase(c)
				_changed()
			else:
				var cut := Shape.can_diagonal(cells, c, diagonals)
				if cut == "":
					_flash_msg("Click an outside corner square (with two adjacent painted neighbors).")
					return
				_push_undo(_snapshot())
				diagonals[c] = cut
				_changed()
		"paint", "erase":
			_push_undo(_snapshot())
			_stroke_changed = false
			_drag = t
			_stroke(at, t == "paint")
		"rect":
			_drag = "rect"
			_rect_erase = shift
			_rect_a = _cell_at(at)
			_rect_b = _rect_a
		"opening":
			var c := _cell_at(at)
			if not _edit_upper or not upper.has(c):
				_flash_msg("Choose a painted tile on Upper.")
				return
			_push_undo(_snapshot())
			if openings.has(c):
				openings.erase(c)
			else:
				openings[c] = true
			_changed()
		"partition":
			_edit_partition(at, "opening" if shift else "wall")
		"door":
			var e := _edge_at(at)
			if e.is_empty():
				_flash_msg("Click an outside wall to put the front door there.")
				return
			if door.is_empty() or e.cell != door.cell or e.side != door.side:
				_push_undo(_snapshot())
				door = e
				_changed()


func _stroke(at: Vector2, add: bool) -> void:
	var c := _cell_at(at)
	var level := upper if _edit_upper else cells
	if add and _edit_upper and not cells.has(c):
		return
	if add and not level.has(c):
		if level.size() >= Shape.MAX_CELLS:
			_flash_msg("That's the most cells a building can have.")
			return
		level[c] = true
		_stroke_changed = true
		_changed()
	elif not add and level.has(c):
		level.erase(c)
		_stroke_changed = true
		_changed()


func _end() -> void:
	if (_drag == "paint" or _drag == "erase") and not _stroke_changed and not _undo.is_empty():
		_undo.pop_back()
	elif _drag == "rect":
		var lo := Vector2i(mini(_rect_a.x, _rect_b.x), mini(_rect_a.y, _rect_b.y))
		var hi := Vector2i(maxi(_rect_a.x, _rect_b.x), maxi(_rect_a.y, _rect_b.y))
		var snap := _snapshot()
		var level := upper if _edit_upper else cells
		var changed := false
		for x in range(lo.x, hi.x + 1):
			for y in range(lo.y, hi.y + 1):
				var c := Vector2i(x, y)
				if _rect_erase and level.has(c):
					level.erase(c)
					changed = true
				elif not _rect_erase and not level.has(c) and level.size() < Shape.MAX_CELLS and (not _edit_upper or cells.has(c)):
					level[c] = true
					changed = true
		if changed:
			_push_undo(snap)
			_changed()
	_drag = ""
	queue_redraw()


## Keys while shaping (EditorUI forwards them here). True when used.
func handle_key(ke: InputEventKey) -> bool:
	var ctrl := ke.ctrl_pressed or ke.meta_pressed
	if ke.keycode == KEY_SPACE:
		_space = ke.pressed
		return true
	if not ke.pressed or ke.echo:
		return false
	match ke.keycode:
		KEY_Z:
			if ctrl:
				if ke.shift_pressed:
					redo()
				else:
					undo()
				return true
		KEY_Y:
			if ctrl:
				redo()
				return true
		KEY_W:
			if _freeform:
				set_tool("draw")
				return true
		KEY_V:
			if _freeform:
				set_tool("edit")
				return true
		KEY_B:
			if not _freeform:
				set_tool("paint")
			return true
		KEY_E:
			if not _freeform:
				set_tool("erase")
			return true
		KEY_C:
			if not _freeform:
				set_tool("diagonal")
			return true
		KEY_R:
			set_tool("ff_rect" if _freeform else "rect")
			return true
		KEY_D:
			set_tool("ff_door" if _freeform else "door")
			return true
		KEY_S:
			if _freeform and storeys == 2 and not ctrl:
				set_tool("ff_stairs")
			return true
		KEY_P:
			if not _freeform:
				set_tool("partition")
			return true
		KEY_O:
			if not _freeform:
				set_tool("opening")
			return true
		KEY_BACKSPACE:
			if _freeform and tool == "draw" and not draft.is_empty():
				_push_undo(_snapshot())
				draft.pop_back()
				_changed()
				return true
		KEY_HOME, KEY_F:
			frame()
			return true
		KEY_ESCAPE:
			if _freeform and tool == "ff_add_door":
				set_tool("edit")
				queue_redraw()
			elif _freeform and tool == "draw" and not draft.is_empty():
				_push_undo(_snapshot())
				draft.clear()
				_close_hover = false
				_changed()
			elif _drag != "":
				_drag = ""
				queue_redraw()
			else:
				discard()
			return true
		KEY_ENTER, KEY_KP_ENTER:
			if _freeform and tool == "draw" and draft.size() >= 3:
				_close_draft()
			else:
				apply_shape()
			return true
	return true   # swallow everything else so editor shortcuts don't act on hidden props


# ================================================================ drawing
func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), UITheme.BG0)
	_draw_grid()
	if _freeform:
		_draw_freeform()
		return
	var cs := Shape.TILE * _scale
	# floor
	for c in cells:
		var col := FILL_NEW if not _orig_cells.has(c) else FILL
		if diagonals.has(c):
			var pts := PackedVector2Array()
			for wp in Shape.diag_triangle(c, str(diagonals[c])):
				pts.append(to_screen(wp))
			draw_colored_polygon(pts, col)
		else:
			var m := Shape.cell_centre(c)
			var tl := to_screen(m + Vector2(-Shape.TILE / 2.0, Shape.TILE / 2.0))
			draw_rect(Rect2(tl, Vector2(cs, cs)), col)
	if _edit_upper:
		for cell in upper:
			var m := Shape.cell_centre(cell)
			var tl := to_screen(m + Vector2(-Shape.TILE / 2.0, Shape.TILE / 2.0))
			var rect := Rect2(tl, Vector2(cs, cs)).grow(-2.0)
			draw_rect(rect, Color(UITheme.ACCENT, 0.32 if not openings.has(cell) else 0.08))
			draw_rect(rect, UITheme.ACCENT, false, 1.5)
			if openings.has(cell):
				draw_line(rect.position, rect.end, UITheme.ACCENT, 1.0)
				draw_line(Vector2(rect.end.x, rect.position.y), Vector2(rect.position.x, rect.end.y), UITheme.ACCENT, 1.0)
	# removed cells: dashed ghost
	for c in _orig_cells:
		if not cells.has(c):
			var m := Shape.cell_centre(c)
			var tl := to_screen(m + Vector2(-Shape.TILE / 2.0, Shape.TILE / 2.0))
			draw_rect(Rect2(tl, Vector2(cs, cs)).grow(-3), Color(UITheme.ERR, 0.10))
			draw_rect(Rect2(tl, Vector2(cs, cs)).grow(-3), Color(UITheme.ERR, 0.35), false, 1.0)
	# rectangle preview
	if _drag == "rect":
		var lo := Vector2i(mini(_rect_a.x, _rect_b.x), mini(_rect_a.y, _rect_b.y))
		var hi := Vector2i(maxi(_rect_a.x, _rect_b.x), maxi(_rect_a.y, _rect_b.y))
		var a := to_screen(Shape.cell_centre(lo) + Vector2(-Shape.TILE / 2.0, -Shape.TILE / 2.0))
		var b := to_screen(Shape.cell_centre(hi) + Vector2(Shape.TILE / 2.0, Shape.TILE / 2.0))
		var rr := Rect2(Vector2(a.x, b.y), Vector2(b.x - a.x, a.y - b.y))
		var col := UITheme.ERR if _rect_erase else UITheme.ACCENT
		draw_rect(rr, Color(col, 0.12))
		draw_rect(rr, col, false, 1.5)
		_pill("%d × %d m" % [(hi.x - lo.x + 1) * 4, (hi.y - lo.y + 1) * 4], rr.position + Vector2(rr.size.x / 2.0, -14), col)
	# walls
	var wpx := maxf(3.0, 0.2 * _scale * 1.6)
	for e in Shape.boundary(cells, diagonals):
		var d := Vector2(Shape.SIDES[e.side].d)
		var m := Shape.side_mid(e.cell, e.side)
		var along := Vector2(-d.y, d.x) * (Shape.TILE / 2.0 + 0.1)
		var off := d * 0.1
		draw_line(to_screen(m + off - along), to_screen(m + off + along), WALL, wpx)
	for c in diagonals:
		var cut := str(diagonals[c])
		var ends := Shape.diag_wall_ends(c, cut)
		var dn := (Shape.DIAG_CUTS[cut].n as Vector2).normalized() * 0.1
		draw_line(to_screen(ends[0] + dn), to_screen(ends[1] + dn), WALL, wpx)
	for key in partitions:
		_draw_partition(key, partitions[key], WALL, wpx)
	if tool == "partition" and _partition_hover != null:
		_draw_partition(_partition_hover, str(partitions.get(_partition_hover, "wall")), UITheme.ACCENT, wpx)
	# door
	if not door.is_empty():
		_draw_door(door, UITheme.ACCENT, true)
	if tool == "door" and not _hover_edge.is_empty() and (door.is_empty() or _hover_edge.cell != door.cell or _hover_edge.side != door.side):
		_draw_door(_hover_edge, Color(UITheme.ACCENT, 0.5), false)
	# hover cell
	if tool == "diagonal" and _drag != "pan" and _hover.x != 999999:
		if diagonals.has(_hover):
			var pts := PackedVector2Array()
			for wp in Shape.diag_triangle(_hover, str(diagonals[_hover])):
				pts.append(to_screen(wp))
			pts.append(pts[0])
			draw_polyline(pts, UITheme.ACCENT, 2.0)
		else:
			var cut := Shape.can_diagonal(cells, _hover, diagonals)
			if cut != "":
				var pts := PackedVector2Array()
				for wp in Shape.diag_triangle(_hover, cut):
					pts.append(to_screen(wp))
				draw_colored_polygon(pts, Color(UITheme.INFO, 0.18))
				pts.append(pts[0])
				draw_polyline(pts, UITheme.INFO, 2.0)
	elif tool in ["paint", "erase", "rect"] and _drag != "pan" and _hover.x != 999999:
		var m := Shape.cell_centre(_hover)
		var tl := to_screen(m + Vector2(-Shape.TILE / 2.0, Shape.TILE / 2.0))
		var erase := tool == "erase"
		draw_rect(Rect2(tl, Vector2(cs, cs)).grow(-1), Color(UITheme.ERR if erase else Color.WHITE, 0.35), false, 1.5)
	# props
	for pr in _props:
		var ok := Shape.inside(cells, pr.p, diagonals)
		draw_circle(to_screen(pr.p), 3.0 if ok else 4.0, Color(UITheme.TEXT2, 0.7) if ok else UITheme.ERR)
	# origin axes
	var o := to_screen(Vector2.ZERO)
	draw_line(o, o + Vector2(22, 0), Color(UITheme.AX[0], 0.8), 2.0)
	draw_line(o, o + Vector2(0, -22), Color(UITheme.AX[1], 0.8), 2.0)
	_draw_scale_bar()


func _draw_freeform() -> void:
	# Blank canvas prompt
	# The only hint on an empty canvas; it goes away with the first click.
	if poly.is_empty() and draft.is_empty() and _drag != "poly_rect":
		var f := UITheme.font(600)
		var f2 := UITheme.font(400)
		var msg := "Click anywhere to place the first corner"
		var sub := "or press R and drag a rectangle"
		var w := f.get_string_size(msg, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
		var w2 := f2.get_string_size(sub, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
		var cy := size.y * 0.5 - 40
		draw_string(f, Vector2((size.x - w) * 0.5, cy), msg, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, UITheme.TEXT)
		draw_string(f2, Vector2((size.x - w2) * 0.5, cy + 22), sub, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, UITheme.TEXT3)
	# Closed polygon fill + walls + handles
	var wpx := maxf(3.0, 0.2 * _scale * 1.5)
	if poly.size() >= 3:
		var spts := PackedVector2Array()
		for p in poly:
			spts.append(to_screen(p))
		draw_colored_polygon(spts, FILL_NEW if is_dirty() else FILL)
		var n := poly.size()
		for i in n:
			var a := poly[i]
			var b := poly[(i + 1) % n]
			var d := b - a
			var L := d.length()
			var sa := to_screen(a)
			var sb := to_screen(b)
			draw_line(sa, sb, WALL, wpx)
			if L >= 0.5 and _scale >= 8.0:
				var mid_s := (sa + sb) * 0.5
				var u := d / L
				var nrm_s := Vector2(u.y, u.x)
				var fnum := UITheme.font(500, true)
				var ltxt := "%.1f m" % L
				var lw := fnum.get_string_size(ltxt, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
				draw_string(fnum, mid_s + nrm_s * 12.0 - Vector2(lw * 0.5, -4), ltxt, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, UITheme.TEXT3)
		# Doors (Front door + extra doors)
		if not poly_door.is_empty() and int(poly_door.get("edge", -1)) >= 0 and int(poly_door.get("edge", -1)) < n:
			var f_hi := _hover_door == 0 or (_drag == "poly_door" and _drag_door == 0)
			_draw_poly_door(poly_door, Color("ff70bd") if f_hi else UITheme.ACCENT, "Front door")
		for k in extra_doors.size():
			var ex: Dictionary = extra_doors[k]
			if int(ex.get("edge", -1)) >= 0 and int(ex.get("edge", -1)) < n:
				var e_hi := _hover_door == k + 1 or (_drag == "poly_door" and _drag_door == k + 1)
				_draw_poly_door(ex, Color("7ee0ff") if e_hi else UITheme.INFO, "Door %d" % (k + 2))
		if storeys == 2 and not stair.is_empty():
			_draw_stair()
		if tool == "ff_door" and not _hover_poly_edge.is_empty() and _hover_poly_edge != poly_door:
			_draw_poly_door(_hover_poly_edge, Color(UITheme.ACCENT, 0.55), "")
		elif tool == "ff_add_door" and not _hover_poly_edge.is_empty():
			_draw_poly_door(_hover_poly_edge, Color(UITheme.INFO, 0.7), "Click to add door")
		# Edit handles (vertices & + midpoints, skipping midpoints covered by a door)
		if tool == "edit":
			for i in n:
				var mid := to_screen((poly[i] + poly[(i + 1) % n]) * 0.5)
				var near_door := false
				if not poly_door.is_empty():
					var wp0 := _door_world_pos(poly_door)
					if wp0.x < INF and to_screen(wp0).distance_to(mid) < 22.0:
						near_door = true
				for ex in extra_doors:
					var wx_pos := _door_world_pos(ex)
					if wx_pos.x < INF and to_screen(wx_pos).distance_to(mid) < 22.0:
						near_door = true
						break
				if near_door:
					continue
				var mh := i == _hover_mid
				draw_circle(mid, 6.0 if mh else 4.5, UITheme.INFO if mh else Color(UITheme.TEXT2, 0.45))
				draw_line(mid - Vector2(3, 0), mid + Vector2(3, 0), UITheme.BG0, 1.4)
				draw_line(mid - Vector2(0, 3), mid + Vector2(0, 3), UITheme.BG0, 1.4)
			for i in n:
				var sp := to_screen(poly[i])
				var vh := i == _hover_v or i == _drag_v
				draw_circle(sp, 7.0 if vh else 5.0, UITheme.ACCENT if vh else UITheme.TEXT)
				draw_circle(sp, 3.0 if vh else 2.0, UITheme.BG0)
	# In-progress draft polyline
	if not draft.is_empty():
		var dpts := PackedVector2Array()
		for p in draft:
			dpts.append(to_screen(p))
		if dpts.size() >= 2:
			draw_polyline(dpts, UITheme.INFO, 2.5)
		var last_s := dpts[-1]
		var hov_s := to_screen(_hover_world)
		draw_line(last_s, hov_s, UITheme.ACCENT if _close_hover else Color(UITheme.INFO, 0.75), 2.0)
		var seg_d := draft[-1].distance_to(_hover_world)
		var seg_ang := fposmod(rad_to_deg(atan2(_hover_world.y - draft[-1].y, _hover_world.x - draft[-1].x)), 360.0)
		var ptxt := "Click to close" if _close_hover else "%.1f m · %.0f°" % [seg_d, seg_ang]
		_pill(ptxt, (last_s + hov_s) * 0.5 + Vector2(0, -16), UITheme.ACCENT if _close_hover else UITheme.INFO)
		for i in dpts.size():
			var is0 := i == 0 and draft.size() >= 3
			draw_circle(dpts[i], 7.0 if (is0 and _close_hover) else 5.0, UITheme.ACCENT if is0 else UITheme.INFO)
	elif tool == "draw" and _drag != "pan":
		draw_circle(to_screen(_hover_world), 4.5, Color(UITheme.INFO, 0.7))
	# Rectangle drag preview
	if _drag == "poly_rect":
		var a := to_screen(Vector2(minf(_rect_a_w.x, _rect_b_w.x), maxf(_rect_a_w.y, _rect_b_w.y)))
		var b := to_screen(Vector2(maxf(_rect_a_w.x, _rect_b_w.x), minf(_rect_a_w.y, _rect_b_w.y)))
		var rr := Rect2(a, b - a)
		draw_rect(rr, Color(UITheme.ACCENT, 0.12))
		draw_rect(rr, UITheme.ACCENT, false, 1.5)
		_pill("%.1f × %.1f m" % [absf(_rect_b_w.x - _rect_a_w.x), absf(_rect_b_w.y - _rect_a_w.y)], rr.position + Vector2(rr.size.x * 0.5, -14), UITheme.ACCENT)
	# Props
	for pr in _props:
		var ok := not poly.is_empty() and Shape.point_in_poly(poly, pr.p)
		draw_circle(to_screen(pr.p), 3.0 if ok else 4.0, Color(UITheme.TEXT2, 0.7) if ok else UITheme.ERR)
	# Origin axes + scale bar
	var o := to_screen(Vector2.ZERO)
	draw_line(o, o + Vector2(22, 0), Color(UITheme.AX[0], 0.8), 2.0)
	draw_line(o, o + Vector2(0, -22), Color(UITheme.AX[1], 0.8), 2.0)
	_draw_scale_bar()


## The stairwell (upper floor hole) with an arrow pointing the way up.
func _draw_stair() -> void:
	var r := Shape.stair_rect(stair)
	var a := to_screen(r.position)
	var b := to_screen(r.end)
	var sr := Rect2(Vector2(minf(a.x, b.x), minf(a.y, b.y)), (b - a).abs())
	var hot := tool == "ff_stairs"
	draw_rect(sr, Color(UITheme.INFO, 0.16 if hot else 0.10))
	draw_rect(sr, Color(UITheme.INFO, 0.9 if hot else 0.55), false, 1.5)
	var d: Vector2 = Shape.STAIR_DIRS[int(stair.get("dir", 0)) % 4]
	var ds := Vector2(d.x, -d.y)
	var c := sr.get_center()
	var L := (absf(ds.x) * sr.size.x + absf(ds.y) * sr.size.y) * 0.5 - 6.0
	var steps := 8
	for k in steps:
		var t := -L + (2.0 * L) * (float(k) + 0.5) / float(steps)
		var perp := Vector2(-ds.y, ds.x) * ((absf(ds.y) * sr.size.x + absf(ds.x) * sr.size.y) * 0.5 - 5.0)
		draw_line(c + ds * t - perp, c + ds * t + perp, Color(UITheme.INFO, 0.35), 1.0)
	draw_line(c - ds * L * 0.7, c + ds * L * 0.7, Color.WHITE, 2.0)
	var tip := c + ds * L * 0.7
	draw_line(tip, tip - ds * 7.0 + Vector2(-ds.y, ds.x) * 5.0, Color.WHITE, 2.0)
	draw_line(tip, tip - ds * 7.0 - Vector2(-ds.y, ds.x) * 5.0, Color.WHITE, 2.0)
	_pill("Stairs up", Vector2(c.x, sr.position.y - 12.0), UITheme.INFO)


func _draw_poly_door(de: Dictionary, col: Color, label_text: String) -> void:
	var ei := int(de.get("edge", -1))
	if ei < 0 or ei >= poly.size():
		return
	var a := poly[ei]
	var b := poly[(ei + 1) % poly.size()]
	var d := b - a
	var L := d.length()
	if L < 1.99:
		return
	var u := d / L
	var nrm := Vector2(u.y, -u.x)
	var s := clampf(float(de.get("t", 0.5)) * L, 1.0, L - 1.0)
	var m := a + u * s
	var along := u * 0.75
	var wpx := maxf(4.0, 0.2 * _scale * 2.0)
	draw_line(to_screen(m + nrm * 0.1 - along), to_screen(m + nrm * 0.1 + along), col, wpx)
	var tip := to_screen(m - nrm * 0.6)
	var tail := to_screen(m + nrm * 2.2)
	draw_line(tail, tip, col, 2.0)
	var dir := (tip - tail).normalized()
	var dnrm := Vector2(-dir.y, dir.x)
	draw_colored_polygon(PackedVector2Array([tip, tip - dir * 9 + dnrm * 5, tip - dir * 9 - dnrm * 5]), col)
	if label_text != "":
		_pill(label_text, to_screen(m + nrm * 3.2), col)


func _draw_grid() -> void:
	var lo := to_world(Vector2(0, size.y))
	var hi := to_world(Vector2(size.x, 0))
	var step := Shape.TILE
	var x0 := floorf((lo.x + 2.0) / step) * step - 2.0
	var y0 := floorf(lo.y / step) * step
	var x := x0
	while x <= hi.x + step:
		var sx := to_screen(Vector2(x, 0)).x
		var major := is_zero_approx(fposmod(x + 2.0, step * 4.0))
		draw_line(Vector2(sx, 0), Vector2(sx, size.y), GRID_MAJOR if major else GRID, 1.0)
		x += step
	var y := y0
	while y <= hi.y + step:
		var sy := to_screen(Vector2(0, y)).y
		var major := is_zero_approx(fposmod(y, step * 4.0))
		draw_line(Vector2(0, sy), Vector2(size.x, sy), GRID_MAJOR if major else GRID, 1.0)
		y += step


func _draw_partition(key: Vector3i, kind: String, colour: Color, thickness: float) -> void:
	var midpoint := Shape.partition_midpoint(key)
	var axis := Vector2.RIGHT if key.z == 0 else Vector2.DOWN
	var half := axis * Shape.TILE * 0.5
	if kind == "opening":
		var gap := axis * RoomDoc.DOOR_W * 0.5
		draw_line(to_screen(midpoint - half), to_screen(midpoint - gap), colour, thickness)
		draw_line(to_screen(midpoint + gap), to_screen(midpoint + half), colour, thickness)
	else:
		draw_line(to_screen(midpoint - half), to_screen(midpoint + half), colour, thickness)


func _draw_door(e: Dictionary, col: Color, label: bool) -> void:
	var d := Vector2(Shape.SIDES[e.side].d)
	var m := Shape.side_mid(e.cell, e.side)
	var along := Vector2(-d.y, d.x) * 0.75
	var wpx := maxf(4.0, 0.2 * _scale * 2.0)
	draw_line(to_screen(m + d * 0.1 - along), to_screen(m + d * 0.1 + along), col, wpx)
	# arrow pointing in, from outside
	var tip := to_screen(m - d * 0.6)
	var tail := to_screen(m + d * 2.2)
	draw_line(tail, tip, col, 2.0)
	var dir := (tip - tail).normalized()
	var nrm := Vector2(-dir.y, dir.x)
	draw_colored_polygon(PackedVector2Array([tip, tip - dir * 9 + nrm * 5, tip - dir * 9 - nrm * 5]), col)
	if label:
		_pill("Front door", to_screen(m + d * 3.2), col)


func _pill(text: String, centre: Vector2, col: Color) -> void:
	var f := UITheme.font(600)
	var fs := 11
	var w := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var r := Rect2(centre - Vector2(w / 2.0 + 7, 9), Vector2(w + 14, 18))
	var sb := UITheme.box(Color(col, 0.18), Color(col, 0.6), 9, Vector4(0, 0, 0, 0))
	draw_style_box(sb, r)
	draw_string(f, Vector2(r.position.x + 7, r.position.y + 13), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE)


func _draw_scale_bar() -> void:
	var m := 4.0
	for cand in [1.0, 2.0, 4.0, 8.0, 16.0, 32.0]:
		if cand * _scale >= 60.0:
			m = cand
			break
	var px := m * _scale
	var at := Vector2(size.x - px - 24, size.y - 30)
	draw_line(at, at + Vector2(px, 0), UITheme.TEXT2, 2.0)
	draw_line(at + Vector2(0, -4), at + Vector2(0, 4), UITheme.TEXT2, 2.0)
	draw_line(at + Vector2(px, -4), at + Vector2(px, 4), UITheme.TEXT2, 2.0)
	var f := UITheme.font(500, true)
	draw_string(f, at + Vector2(0, -8), "%d m" % int(m), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, UITheme.TEXT2)
