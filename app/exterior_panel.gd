## Selection-driven Inspector sections for exterior building parts.
class_name ExteriorPanel
extends ScrollContainer

const BuildKitRoof := preload("res://app/kit_roof.gd")
const NumField := preload("res://app/num_field.gd")
const SIGN_COLOR_NAMES := {"p": "Pink", "c": "Cyan", "y": "Yellow", "g": "Green", "o": "Orange", "w": "White", "r": "Red", "b": "Blue", "k": "Black"}
const BB_COLOR_NAMES := {"blk": "Black", "wht": "White", "red": "Red", "blu": "Blue"}
const Icons := preload("res://app/icons/icons.gd")

const WALL_STYLE_LABELS := {
	"plsc": "Cream Plaster",
	"plsw": "White Plaster",
	"plsp": "Pastel Pink",
	"plsm": "Mint Plaster",
	"plsb": "Sky Blue",
	"brkr": "Red Brick",
	"brkw": "Whitewash Brick",
	"brkd": "Dark Brick",
	"conc": "Raw Concrete",
	"stuc": "Sand Stucco",
	"sidw": "White Clapboard",
	"metl": "Ribbed Metal",
	"stnb": "Brown Stone",
	"tilm": "Mosaic Tile",
	"cglb": "Blue Curtain Glass",
	"cglg": "Green Curtain Glass",
	"plsd": "Charcoal Plaster",
	"brkg": "Grey Brick",
	"stnw": "Limestone",
	"conp": "Precast Concrete",
	"bloc": "CMU Block",
	"metr": "Corrugated Metal",
	"mur1": "Palm Sunset Mural",
	"mur2": "Art Deco Mural",
	"terc": "Terracotta Plaster",
	"sage": "Sage Plaster",
	"ochr": "Ochre Stucco",
	"brky": "Yellow Buff Brick",
	"brkt": "Painted Teal Brick",
	"stnc": "Cobble Fieldstone",
	"stns": "Ashlar Slate Stone",
	"trvt": "Veined Travertine",
	"wood": "Cedar Shingles",
	"wdhr": "Horizontal Teak",
	"wddk": "Charred Timber",
	"tile": "White Subway Tile",
	"tlgr": "Emerald Deco Tile",
	"copr": "Patina Copper",
	"cglk": "Bronze Curtain Glass",
	"brtl": "Board-Formed Concrete",
	"wave": "Wave Cladding",
	"chev": "Chevron Boards",
}

const WALL_FALLBACK_COLORS := {
	"plsc": Color("eadfc8"), "plsw": Color("f0eee9"), "plsp": Color("f2c6cf"), "plsm": Color("bfe8d7"),
	"plsb": Color("b8d8eb"), "brkr": Color("9b4535"), "brkw": Color("d9d2c9"), "brkd": Color("4c3734"),
	"conc": Color("8e9296"), "stuc": Color("d5c4a1"), "sidw": Color("eceae4"), "metl": Color("6b747d"),
	"stnb": Color("7f6a56"), "tilm": Color("5892a8"), "cglb": Color("396c8e"), "cglg": Color("3f7a6c"),
	"plsd": Color("474b52"), "brkg": Color("7d7b78"), "stnw": Color("d2cbb8"), "conp": Color("a4a8ad"),
	"bloc": Color("878b8f"), "metr": Color("786459"), "mur1": Color("e97e6b"), "mur2": Color("39b5c6"),
	"terc": Color("c66c4c"), "sage": Color("90a892"), "ochr": Color("d6ae68"), "brky": Color("c4ac76"),
	"brkt": Color("a8bcba"), "stnc": Color("928a80"), "stns": Color("525860"), "trvt": Color("ded4c2"),
	"wood": Color("926a4a"), "wdhr": Color("9a683e"), "wddk": Color("36302c"), "tile": Color("ecece8"),
	"tlgr": Color("247656"), 	"copr": Color("5ea892"), "cglk": Color("564432"), "brtl": Color("8e8c86"),
	"wave": Color("ece4d6"), "chev": Color("e0cba6"),
}

const WIN_TYPES := [
	["sgl", "Single", "Standard 1m/2m window"],
	["tal", "Tall", "Tall vertical window"],
	["prt", "Porthole", "Circular porthole window"],
	["par", "Paired", "Wide paired window"],
	["bnd", "Ribbon", "Wide horizontal ribbon window"],
	["bay", "Bay window", "Projecting 2 m bay window"],
	["ctw", "Curtain wall", "Full glass curtain wall with spandrel, mullions & edge piers"],
	["whs", "Warehouse", "4 m warehouse bay with roll door, clerestory & loading dock"],
	["diner", "Neon diner", "Chrome bulkhead, panoramic windows & neon marquee"],
	["brut", "Brutalist", "Deep concrete waffle grid or vertical brise-soleil fins"],
	["loft", "Factory loft", "Multi-pane steel factory sash & exposed I-beam"],
	["cafe", "Street cafe", "Striped bistro awning, French doors & sidewalk terrace"],
	["trop", "Timber louvers", "Teak sun-louver screen & slab-edge tropical planter"],
	["shp", "Storefront", "Full shopfront: glass, sign band, piers and a door. Ground floor."],
	["dor", "Door", "Exterior door bay (see-through only)"],
	["gar", "Garage", "Garage bay (see-through only)"],
]

const SHOP_LOOKS := [
	["chev", "Chevron"],
	["wave", "Wave"],
	["plsw", "Plaster"],
	["brkr", "Brick"],
	["metl", "Metal"],
	["wdhr", "Timber"],
	["cglb", "Glass"],
]

const SHOP_FASCIA := [
	["wht", "White", Color("eceae4")],
	["crm", "Cream", Color("eadfc8")],
	["blk", "Black", Color("262930")],
	["gld", "Gold", Color("d4a84b")],
]

const SHOP_MULLIONS := [
	["open", "Open", "Glass with only the outer frame"],
	["std", "Standard", "A mullion on each side of the door"],
	["dense", "Close-set", "Two mullions on each side of the door"],
]

const SHOP_DOORS := [
	["none", "None", "Glass only. No door leaf."],
	["sgl", "Single", "One centred door"],
	["dbl", "Double", "A pair of doors, like a shop entrance"],
]

const SHOP_RISERS := [
	["", "None"],
	["stns", "Slate"],
	["brkr", "Brick"],
	["tile", "Tile"],
	["conc", "Concrete"],
	["plsw", "Plaster"],
	["metl", "Metal"],
]

const SHOP_SHUTTERS := [
	["none", "None"],
	["half", "Half"],
	["closed", "Closed"],
]

const FRAME_COLORS := [
	["wht", "White", Color("eceae4")],
	["blk", "Black", Color("262930")],
	["wod", "Wood", Color("8b5a34")],
]

const LAYOUT_MODES := [
	["single", "Just one", "Apply adds one window or door to each selected wall and keeps the ones already there"],
	["piece", "Repeat along wall", "Optional: one window on every 4 m piece of the selected walls (replaces their openings)"],
	["alt", "Every other piece", "Optional: one window on every second piece of the selected walls"],
	["every", "Two per piece", "Optional: two windows on every piece of the selected walls"],
]

const SHUTTER_OPTS := [
	["", "None"],
	["grn", "Green"],
	["blu", "Blue"],
	["wht", "White"],
	["blk", "Black"],
]

const TRIM_PROFILES := [
	["cor", "Cornice", "Top-of-wall projecting cornice"],
	["bnd", "Band", "Horizontal floor-line band course"],
	["pln", "Plinth", "Ground-level base plinth"],
	["lin", "Lintel", "Window/door header lintel"],
	["cap", "Parapet Cap", "Top-of-parapet coping cap"],
	["ldg", "Walkable Ledge", "Projecting walkable floor ledge"],
	["spt", "Spanish Tile", "Spanish tile eave trim"],
]

const TRIM_FINISHES := [
	["stn", "Stone", Color("c9c2b2")],
	["wht", "White", Color("eceae4")],
	["drk", "Dark", Color("32363e")],
	["ter", "Terracotta", Color("b65d3d")],
]

const RAIL_OPTS := [
	["irn", "Iron"],
	["gls", "Glass"],
	["cnc", "Concrete"],
	["wod", "Wood"],
	["bal", "Balustrade"],
	["cbl", "Cable"],
]

const DECK_OPTS := [
	["", "None"],
	["wod", "Wood"],
	["tle", "Tile"],
	["rbr", "Rubber"],
]

const ROOF_KINDS := [
	["flat", "Flat", "Flat roof with parapet and optional deck/rail"],
	["gable", "Gable", "Double-sloped gable roof (auto-fits rectangular, L/T/U, large & polygon plans)"],
	["hip", "Hip", "Four-sided hip roof (auto-fits rectangular, L/T/U, large & polygon plans)"],
	["shed", "Shed", "Single-slope shed roof (auto-fits rectangular, L/T/U, large & polygon plans)"],
]

const ROOF_MATS := [
	["ter", "Terracotta"],
	["shg", "Shingle"],
	["mtl", "Metal"],
	["slt", "Slate"],
	["cop", "Copper"],
	["thc", "Wood Shake"],
]

const GABLE_INFILLS := [
	["match", "Match walls"],
	["sidw", "Clapboard"],
	["plsw", "Plaster"],
	["stuc", "Stucco"],
	["brkr", "Brick"],
]

static var _swatch_cache: Dictionary = {}

var ui
var ed: Editor
var doc: RoomDoc
var active_tool: String = ""
var _walls_box: Control
var _win_box: Control

# Wall tool state
var wall_style: String = "brkr"
var _wall_btns: Dictionary = {}
var _wall_clear_btn: Button
var _paste_style_btn: Button

# Window tool state
var win_real: bool = true
var win_type: String = "sgl"
var win_frame: String = "wht"
var win_layout: String = "single"
var win_privacy: bool = false
var win_lit: bool = false
var win_shutters: String = ""
var win_wbox: bool = false
var win_bars: bool = false
var win_clear: bool = false
var shop_pier: String = "chev"
var shop_upper: String = "wave"
var shop_fascia: String = "wht"
var shop_mullions: String = "std"
var shop_door: String = "dbl"
var shop_name: String = "CALLUS"
var shop_subname: String = ""
var shop_riser: String = ""
var shop_shutter: String = "none"
var shop_soffit: bool = true
var shop_fake_int: bool = false
var shop_row_alt_pier: String = "plsw"
var ctw_glass: String = "b"
var ctw_mullions: String = "s"
var ctw_pier: String = "drk"
var whs_roll: String = "half"
var whs_clerestory: bool = true
var whs_dock: bool = true
var diner_neon: String = "pnk"
var brut_style: String = "waffle"
var cafe_awning: String = "rws"
var win_stack_floors: bool = false
var win_ac_sleeves: String = ""
var _shop_box: Control
var _ctw_box: Control
var _whs_box: Control
var _arch2_box: Control
var _win_real_btn: Button
var _win_fake_btn: Button
var _win_type_btns: Dictionary = {}

# Trim tool state
var trim_profile: String = "cor"
var trim_finish: String = "stn"
var trim_quoin: bool = false
var trim_pilaster: bool = false
var trim_downpipe: bool = false
var trim_base: String = ""
var trim_stoop: String = ""
var civic_mat: String = "stn"
var civic_colonnade: bool = false
var civic_pediment: bool = false
var civic_steps: bool = false
var deco_crown: bool = false
var deco_eyebrow: bool = false
var deco_fins: bool = false
var deco_col: String = "wht"
var deco_neon: String = "pnk"
var med_arcade: bool = false
var med_hood: bool = false
var med_grille: bool = false
var med_mat: String = "plsc"
var motel_breezeway: bool = false
var motel_unit: bool = false
var beaux_mansard: bool = false
var beaux_surround: bool = false
var trop_planter: bool = false
var arch3_style: String = ""
var arch4_part: String = ""
var arch5_part: String = ""
var style_clear := false
var _styles_on: HFlowContainer          # building styles on the selected walls, each with a remove button
var _roof_style_btns := {}             # "field|id" -> toggle button on the Roof card
var trim_clear: bool = false

# Balcony tool state
var balc_mode: String = "balcony"
var balc_depth: float = 1.5
var balc_slab: String = "cnc"
var balc_rail: String = "irn"
var balc_door: bool = false
var balc_clear: bool = false

# Roof tool state
var roof_action: String = ""  # "", "hatch"
var _pitched_btns: Dictionary = {}
var _roof_rect_note: Label
var _roof_place_chk: CheckBox
var _deck_btns: Dictionary = {}
var _rail_btns: Dictionary = {}
var _roof_mat_btns: Dictionary = {}
var _roof_infill_btns: Dictionary = {}

# Signs tool state
var sign_text: String = "CLUB"
var sign_font: String = "d"
var sign_style: String = "neo"
var sign_size: String = "6"
var sign_color: String = "p"
var sign_backboard: bool = false
var sign_bb_color: String = "blk"
var sign_glows_night: bool = true
var sign_placing: bool = false
var sign_edit_group: String = ""
var _sign_text_edit: LineEdit
var _sign_color_row: HFlowContainer
var _sign_size_row: HFlowContainer
var _sign_glow_chk: CheckBox
var _sign_bb_chk: CheckBox
var _sign_place_btn: Button
var _sign_update_btn: Button
var _sign_font_btns: Dictionary = {}
var _sign_style_btns: Dictionary = {}
var _sign_bb_col_btns: Dictionary = {}

var _root: VBoxContainer
var _wall_heading: Label
var _selection_actions := {}
var _inspecting_wall := false
var _building_sections: VBoxContainer
var _hatch_btn: Button
var _wall_controls := {}
var _summary: VBoxContainer
var _crumb: Label
var _wall_title: Label
var _sum_rows := {}
var _more_open := false
var _more_pane: VBoxContainer
var _more_toggle: Button
var _summary_paste: Button
var _section_toggles := {}
var _views: Dictionary = {}
var _apply_panes := {}
var _sign_hint: Label
var _click_inner := Callable()
var _click_proxy_cb := Callable()


func setup(owner_ui, editor: Editor) -> void:
	ui = owner_ui
	ed = editor
	doc = ed.doc
	horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL

	_root = UITheme.col(10)
	_root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(UITheme.margin(_root, 14, 4, 14, 16))

	_summary = UITheme.col(6)
	_summary.visible = false
	_root.add_child(_summary)
	_crumb = UITheme.label("", "Caption")
	_crumb.add_theme_color_override("font_color", UITheme.TEXT3)
	_summary.add_child(_crumb)
	_wall_title = Label.new()
	_wall_title.add_theme_font_override("font", UITheme.font(700))
	_wall_title.add_theme_font_size_override("font_size", 20)
	_summary.add_child(_wall_title)
	# The floating card's header shows the wall name and crumb; keep these as text holders.
	_crumb.visible = false
	_wall_title.visible = false
	_sum_rows["finish"] = _summary_row("Finish", "", func(): _open_finish_picker())
	_sum_rows["opening"] = _summary_row("Windows", "window", func(): _open_windows_picker())
	_sum_rows["trim"] = _summary_row("Trim", "trim", func(): _open_trims_picker())
	# Balconies and porches live one level up (not buried under "More wall
	# settings"): at 720p their Apply row was two folds deep.
	_views["balconies"] = _fold_section("balconies", "Balconies and porches", _build_balconies_view())
	_summary.add_child(_views["balconies"])
	_more_toggle = _disclosure("More wall settings")
	_more_toggle.tooltip_text = "Window layout, frame colour, extras and the full wall tools"
	_more_toggle.toggled.connect(func(on):
		_more_open = on
		_more_pane.visible = on
		_more_toggle.icon = Icons.tex("chevron-down" if on else "chevron-right", 14, Color.WHITE)
		_sync_apply_rows())
	_summary.add_child(_more_toggle)
	_more_pane = UITheme.col(10)
	_more_pane.visible = false
	_summary.add_child(_more_pane)
	var style_row := UITheme.row(6)
	var copy_btn := UITheme.button("Copy style", "Ghost", "Copy this wall's finish and details  (Ctrl+C)", "copy")
	copy_btn.pressed.connect(func(): ui.copy_exterior_style())
	style_row.add_child(copy_btn)
	_summary_paste = UITheme.button("Paste style", "Ghost", "Paste the copied wall styling onto the selected walls  (Ctrl+V)", "copy")
	_summary_paste.pressed.connect(func(): ui.paste_exterior_style())
	style_row.add_child(_summary_paste)
	_summary.add_child(style_row)

	_building_sections = UITheme.col(6)
	_root.add_child(_building_sections)
	var bcrumb := UITheme.label("Whole building", "Caption")
	bcrumb.add_theme_color_override("font_color", UITheme.TEXT3)
	_building_sections.add_child(bcrumb)
	var btitle := Label.new()
	btitle.text = "Building"
	btitle.add_theme_font_override("font", UITheme.font(700))
	btitle.add_theme_font_size_override("font_size", 20)
	_building_sections.add_child(btitle)
	for section in [["roof", "Roof", "roof", "Deck, rails, hatch"], ["signs", "Signs", "sign", "Letters and neon"],
			["place", "Location", "map-pin", "Where it stands"], ["generate", "Generate furnishings", "sparkle", "Auto-fill the rooms"]]:
		var key: String = section[0]
		var row := _summary_row(section[1], section[2], func():
			if key == "place":
				ui._show_building_section("place")
			elif key == "generate":
				ui.set_tab("generate")
			else:
				open_building_section(key), _building_sections)
		row.value.text = section[3]
	var bhint := UITheme.label("Click a wall in the viewport or the Outliner to style it.", "Caption")
	bhint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	bhint.custom_minimum_size.x = 120
	bhint.add_theme_color_override("font_color", UITheme.TEXT3)
	_building_sections.add_child(UITheme.hsep())
	_building_sections.add_child(bhint)

	_views["walls"] = _build_wall_sections()
	_views["trims"] = _fold_section("trims", "Trims", _build_trims_view())
	_views["roof"] = _build_roof_view()
	_views["signs"] = _build_signs_view()

	for k in _views:
		var v: Control = _views[k]
		v.visible = (k == active_tool)
		if k in ["walls", "trims"]:
			_more_pane.add_child(v)
		elif k in ["roof", "signs"]:
			_root.add_child(v)

	if ed:
		ed.selection_changed.connect(refresh_state)
	_show_section(active_tool)
	_arm_click_proxy.call_deferred()


func _show_section(key: String) -> void:
	_inspecting_wall = false
	_building_sections.hide()
	_summary.hide()
	_wall_heading.hide()
	_sync_apply_rows()
	active_tool = key
	for k in _views:
		(_views[k] as Control).visible = (k == key)
	cancel_placement()
	_sync_apply_rows()
	refresh_state()


func inspect_wall() -> void:
	_inspecting_wall = true
	_building_sections.hide()
	_summary.show()
	active_tool = "wall_selection"
	for k in _views:
		_views[k].visible = k in ["walls", "trims", "balconies"]
	_wall_heading.show()
	scroll_vertical = 0
	_sync_apply_rows()
	refresh_state()


func inspect_building() -> void:
	_show_section("")
	_building_sections.show()


func open_building_section(key: String) -> void:
	_show_section(key)
	# The section list lives in the viewport's bottom bar now; the card shows just this section.
	_building_sections.hide()
	if key == "roof":
		ui.set_roof(true)


func _apply_row(parent: Control, key: String, title: String) -> void:
	var row := UITheme.col(4)
	var apply := UITheme.button(title, "Primary")
	apply.pressed.connect(func(): ui.apply_wall_inspector(key))
	row.add_child(apply)
	var reason := UITheme.label("", "Caption")
	reason.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	row.add_child(reason)
	_selection_actions[key] = row
	_apply_panes[key] = parent
	row.hide()
	parent.add_child(row)


## Apply rows only count as visible when their whole section chain is expanded —
## the tester saw "visible" Apply rows under collapsed panes.
func _sync_apply_rows() -> void:
	for key in _selection_actions:
		var row: Control = _selection_actions[key]
		var pane: Control = _apply_panes.get(key)
		row.visible = _inspecting_wall and (pane == null or _chain_visible(pane))


## True while no Control between `c` and this panel's content is collapsed.
func _chain_visible(c: Control) -> bool:
	while c != null and c != self:
		if not c.visible:
			return false
		c = c.get_parent() as Control
	return true


## After expanding a section, bring its Apply row into view (720p finding).
func _reveal_section_apply(pane: Control) -> void:
	if pane == null or not pane.visible:
		return
	for key in _apply_panes:
		if _apply_panes[key] == pane and _selection_actions.has(key):
			_scroll_to_control(_selection_actions[key])
			return


func _scroll_to_control(c: Control) -> void:
	if c == null:
		return
	await get_tree().process_frame
	if is_instance_valid(c) and c.is_visible_in_tree():
		ensure_control_visible(c)


func refresh_state() -> void:
	if doc == null:
		return
	if _paste_style_btn and ui:
		_paste_style_btn.disabled = ui.ext_style_clip.is_empty()
	if _summary_paste and ui:
		_summary_paste.disabled = ui.ext_style_clip.is_empty()
	if _roof_place_chk and ui and ui.view3d:
		_roof_place_chk.set_pressed_no_signal(ui.view3d.allow_roof_place)
	_sync_roof_styles()
	if _inspecting_wall:
		_sync_styles_on()
	if _inspecting_wall:
		var targets: Array[Dictionary] = ui.wall_targets()
		var side_names := {}
		for t in targets:
			side_names[ui.wall_name_of(t)] = true
		_wall_heading.text = "Ctrl+click walls to add or remove · Esc clears"
		_wall_heading.visible = side_names.size() > 1
		for key in _selection_actions:
			var row: Control = _selection_actions[key]
			var valid := 0
			var reason := ""
			for seg in targets:
				var error: String = ui._validate_ext_target(key, seg)
				if error.is_empty():
					valid += 1
				else:
					reason = error
			row.get_child(0).disabled = valid == 0
			row.get_child(1).text = reason if valid == 0 else ("%d of %d walls support these options." % [valid, targets.size()] if valid < targets.size() else "")
			row.get_child(1).visible = not row.get_child(1).text.is_empty()
	_sync_apply_rows()
	if _inspecting_wall:
		_refresh_summary()
	_refresh_roof_rect()
	_refresh_sign_selection()


# ---------------------------------------------------------------- helpers
## Section label: readable sentence case, a little air above it (no tiny grey capitals).
func _sec(title: String) -> Label:
	var l := Label.new()
	l.text = title.substr(0, 1).to_upper() + title.substr(1).to_lower() if title == title.to_upper() else title
	l.add_theme_font_override("font", UITheme.font(600))
	l.add_theme_font_size_override("font_size", 12)
	l.add_theme_color_override("font_color", UITheme.TEXT2)
	l.add_theme_constant_override("line_spacing", 0)
	var sb := StyleBoxEmpty.new()
	sb.content_margin_top = 8
	l.add_theme_stylebox_override("normal", sb)
	return l


## A full-width quiet disclosure row: chevron + label, no box until hovered.
func _disclosure(title: String) -> Button:
	var t := UITheme.button(title, "Ghost")
	t.alignment = HORIZONTAL_ALIGNMENT_LEFT
	t.toggle_mode = true
	t.icon = Icons.tex("chevron-right", 14, Color.WHITE)
	t.custom_minimum_size.y = 34
	t.add_theme_font_override("font", UITheme.font(600))
	t.add_theme_font_size_override("font_size", 12)
	var pad := Vector4(8, 4, 8, 4)
	t.add_theme_stylebox_override("normal", UITheme.box(Color(0, 0, 0, 0), Color.TRANSPARENT, 8, pad))
	t.add_theme_stylebox_override("hover", UITheme.box(Color(1, 1, 1, 0.05), Color.TRANSPARENT, 8, pad))
	t.add_theme_stylebox_override("pressed", UITheme.box(Color(0, 0, 0, 0), Color.TRANSPARENT, 8, pad))
	t.add_theme_stylebox_override("hover_pressed", UITheme.box(Color(1, 1, 1, 0.05), Color.TRANSPARENT, 8, pad))
	t.add_theme_color_override("font_color", UITheme.TEXT2)
	t.add_theme_color_override("font_pressed_color", UITheme.TEXT)
	t.add_theme_color_override("font_hover_pressed_color", UITheme.TEXT)
	return t


func _flow(sep := 6) -> HFlowContainer:
	var f := HFlowContainer.new()
	f.add_theme_constant_override("h_separation", sep)
	f.add_theme_constant_override("v_separation", sep)
	f.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return f


func _chip_btn(text: String, tip: String, grp: ButtonGroup = null, min_w := 0) -> Button:
	var b := UITheme.button(text, "Small", tip)
	b.toggle_mode = true
	if grp:
		b.button_group = grp
	if min_w > 0:
		b.custom_minimum_size.x = min_w
	return b


func _color_chip(col: Color, label: String, tip: String, grp: ButtonGroup) -> Button:
	var b := UITheme.button(label, "Small", tip)
	b.toggle_mode = true
	b.button_group = grp
	var img := Image.create(14, 14, false, Image.FORMAT_RGBA8)
	img.fill(col)
	b.icon = ImageTexture.create_from_image(img)
	return b


# ---------------------------------------------------------------- Tool 2: Walls
func _wall_swatch_tex(style: String) -> Texture2D:
	if _swatch_cache.has(style):
		return _swatch_cache[style]
	var dir := BuildKit.kit_dir()
	var is_a := BuildKitExtTex.is_wall_a(style)
	var is_c := BuildKitExtTex.is_wall_c(style)
	var png_path := dir.path_join("kit_ext_wall_a_d.png" if is_a else ("kit_ext_wall_c_d.png" if is_c else "kit_ext_wall_b_d.png"))
	var tex: Texture2D = null
	if FileAccess.file_exists(png_path):
		var im := Image.new()
		if im.load(png_path) == OK:
			var reg: Array = BuildKitExtTex.wall_a_region(style) if is_a else (BuildKitExtTex.wall_c_region(style) if is_c else BuildKitExtTex.wall_b_region(style))
			var rx := int(reg[0]) + 4
			var ry := int(reg[1]) + 4
			var rw := mini(int(reg[2]) - int(reg[0]) - 8, im.get_width() - rx)
			var rh := mini(int(reg[3]) - int(reg[1]) - 8, im.get_height() - ry)
			if rw > 0 and rh > 0:
				var crop := im.get_region(Rect2i(rx, ry, rw, rh))
				crop.resize(48, 48, Image.INTERPOLATE_BILINEAR)
				tex = ImageTexture.create_from_image(crop)
	if tex == null:
		var fb := Image.create(48, 48, false, Image.FORMAT_RGBA8)
		fb.fill(WALL_FALLBACK_COLORS.get(style, Color("8a8f99")))
		tex = ImageTexture.create_from_image(fb)
	_swatch_cache[style] = tex
	return tex


## A property row: swatch, the property name small above its current value, chevron.
func _summary_row(title: String, icon_name: String, cb: Callable, parent: Control = null) -> Dictionary:
	var b := Button.new()
	b.custom_minimum_size.y = 60
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var pad := Vector4(10, 6, 10, 6)
	b.add_theme_stylebox_override("normal", UITheme.box(UITheme.BG2, Color.TRANSPARENT, 10, pad))
	b.add_theme_stylebox_override("hover", UITheme.box(UITheme.BG3, Color(1, 1, 1, 0.06), 10, pad))
	b.add_theme_stylebox_override("pressed", UITheme.box(UITheme.BG3, UITheme.ACCENT, 10, pad))
	b.add_theme_stylebox_override("hover_pressed", UITheme.box(UITheme.BG3, UITheme.ACCENT, 10, pad))
	var h := UITheme.row(12)
	h.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	h.offset_left = 10
	h.offset_top = 6
	h.offset_right = -10
	h.offset_bottom = -6
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var icon_box := PanelContainer.new()
	icon_box.add_theme_stylebox_override("panel", UITheme.box(UITheme.BG3, Color.TRANSPARENT, 8, Vector4(0, 0, 0, 0)))
	icon_box.clip_contents = true
	icon_box.custom_minimum_size = Vector2(44, 44)
	icon_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	icon_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var icon := TextureRect.new()
	icon.custom_minimum_size = Vector2(44, 44)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if icon_name != "":
		icon.texture = Icons.tex(icon_name, 20, UITheme.TEXT2)
		icon.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	icon_box.add_child(icon)
	h.add_child(icon_box)
	var texts := UITheme.col(1)
	texts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	texts.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	texts.custom_minimum_size.x = 40
	var t := Label.new()
	t.text = title
	t.clip_text = true
	t.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	t.add_theme_font_size_override("font_size", 11)
	t.add_theme_color_override("font_color", UITheme.TEXT3)
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	texts.add_child(t)
	var v := Label.new()
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.clip_text = true
	v.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	v.add_theme_font_override("font", UITheme.font(500))
	v.add_theme_font_size_override("font_size", 13)
	v.add_theme_color_override("font_color", UITheme.TEXT)
	texts.add_child(v)
	h.add_child(texts)
	var chev := UITheme.icon_rect("chevron-right", 16, UITheme.TEXT3)
	h.add_child(chev)
	b.add_child(h)
	b.pressed.connect(cb)
	(parent if parent != null else _summary).add_child(b)
	return {"btn": b, "icon": icon, "value": v}


## Distinct finish codes ("" = default) across the selected wall pieces.
func _target_styles(targets: Array) -> Array:
	var segcfg: Dictionary = doc.source.get("exterior", {}).get("segments", {})
	var seen := {}
	for t in targets:
		seen[str(segcfg.get(str(t.segkey), {}).get("style", ""))] = true
	return seen.keys()


var _finish_pop: PopupPanel


func _sel_name(targets: Array) -> String:
	var names := {}
	for t in targets:
		names[ui.wall_name_of(t)] = true
	return names.keys()[0] if names.size() == 1 else "%d walls" % names.size()


## One swatch grid under a summary card. items: [{label, tex, on, cb}].
## Every choice applies to every piece of every wall named in the Inspector title.
func _open_picker(card: String, title: String, items: Array, browse_cat: String) -> void:
	if _finish_pop:
		_finish_pop.queue_free()
	_finish_pop = PopupPanel.new()
	_finish_pop.add_theme_stylebox_override("panel", UITheme.box(UITheme.BG1, UITheme.BORDER, UITheme.R_CARD, Vector4(10, 10, 10, 10)))
	var col := UITheme.col(8)
	col.add_child(UITheme.label(title, "LabelStrong"))
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.custom_minimum_size = Vector2(300, mini(320, 98 * ceili(items.size() / 3.0)))
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	for it in items:
		var item: Dictionary = it
		var b := Button.new()
		b.focus_mode = Control.FOCUS_NONE
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		b.custom_minimum_size = Vector2(92, 92)
		b.tooltip_text = str(item.get("tip", item.label))
		var on := bool(item.get("on", false))
		b.add_theme_stylebox_override("normal", UITheme.box(UITheme.BG2, UITheme.ACCENT if on else Color.TRANSPARENT, UITheme.R_INPUT, Vector4(4, 4, 4, 4)))
		b.add_theme_stylebox_override("hover", UITheme.box(UITheme.BG3, UITheme.ACCENT_HOVER, UITheme.R_INPUT, Vector4(4, 4, 4, 4)))
		b.add_theme_stylebox_override("pressed", UITheme.box(UITheme.BG3, UITheme.ACCENT, UITheme.R_INPUT, Vector4(4, 4, 4, 4)))
		var v := UITheme.col(4)
		v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		v.offset_left = 6
		v.offset_top = 6
		v.offset_right = -6
		v.offset_bottom = -4
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var sw := TextureRect.new()
		sw.texture = item.tex
		sw.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		sw.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED if bool(item.get("cover", true)) else TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		sw.clip_contents = true
		sw.size_flags_vertical = Control.SIZE_EXPAND_FILL
		sw.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_child(sw)
		var l := UITheme.label(str(item.label), "Caption")
		l.clip_text = true
		l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if on:
			l.add_theme_color_override("font_color", UITheme.ACCENT_HOVER)
		v.add_child(l)
		b.add_child(v)
		var cb: Callable = item.cb
		b.pressed.connect(func():
			_finish_pop.hide()
			cb.call()
			refresh_state())
		grid.add_child(b)
	sc.add_child(grid)
	col.add_child(sc)
	var browse := UITheme.button("Browse in Asset Browser", "Ghost", "Drag these onto walls from the drawer")
	browse.pressed.connect(func():
		_finish_pop.hide()
		ui.open_asset_browser(browse_cat))
	col.add_child(browse)
	_finish_pop.add_child(col)
	add_child(_finish_pop)
	var r: Rect2 = (_sum_rows[card].btn as Button).get_global_rect()
	var win := get_window()
	var x := clampi(int(r.end.x) - 320, 4, win.size.x - 330)
	_finish_pop.popup(Rect2i(Vector2i(x, int(r.end.y) + 4), Vector2i(320, 0)))


## Model preview from the thumbnail cache, or a plain icon while it renders.
func _part_tex(model: String, fallback_icon: String) -> Texture2D:
	var t: Texture2D = null
	if ui.thumbs:
		t = ui.thumbs.get_thumb(model)
	return t if t != null else Icons.tex(fallback_icon, 40, UITheme.TEXT2)


func _open_finish_picker() -> void:
	var targets: Array = ui.wall_targets()
	if targets.is_empty():
		return
	var styles := _target_styles(targets)
	var current: String = styles[0] if styles.size() == 1 else "?"
	var codes: Array = [""]
	codes.append_array(WALL_STYLE_LABELS.keys())
	var items := []
	for code in codes:
		var c: String = code
		items.append({"label": str(WALL_STYLE_LABELS.get(c, "Building plaster (default)")), "tex": _wall_swatch_tex(c), "on": c == current,
				"cb": func(): apply_finish_to_selection(c)})
	_open_picker("finish", "Finish for %s" % _sel_name(targets), items, "Finishes")


## Window codes present on the selected pieces: {code: true}, plus "" if any piece has none.
func _target_windows(targets: Array) -> Dictionary:
	var segcfg: Dictionary = doc.source.get("exterior", {}).get("segments", {})
	var seen := {}
	for t in targets:
		var cfg: Dictionary = segcfg.get(str(t.segkey), {})
		var any := false
		for b in cfg.get("bays", []):
			seen["%s|1" % str(b.get("kind", ""))] = true
			any = true
		for f in cfg.get("fakes", []):
			seen["%s|0" % str(f.get("type", ""))] = true
			any = true
		if not any:
			seen[""] = true
	return seen


func _open_windows_picker() -> void:
	var targets: Array = ui.wall_targets()
	if targets.is_empty():
		return
	var have := _target_windows(targets)
	var items := [{"label": "No windows", "tex": Icons.tex("x", 40, UITheme.TEXT2), "cover": false, "on": have.size() == 1 and have.has(""),
			"tip": "Remove every window and door bay from these walls", "cb": func(): _clear_windows(targets)}]
	for m in ui.library._facade_parts:
		var part: Dictionary = ui.library._facade_parts[m]
		if str(part.section) != "windows":
			continue
		var key := "%s|%d" % [str(part.code), 1 if bool(part.get("see_through", true)) else 0]
		# Short enough to read in full: "Single glass", "Tall solid"...
		var label := str(part.label).replace(" window · see-through", " glass").replace(" window · solid", " solid").replace(" · see-through", " glass").replace(" · solid", " solid")
		items.append({"label": label, "tex": _part_tex(m, "window" if str(part.category) == "Windows" else "door"), "cover": false,
				"on": have.size() == 1 and have.has(key), "tip": str(part.label), "cb": func(): _apply_part(part)})
	_open_picker("opening", "Windows for %s" % _sel_name(targets), items, "Windows")


func _open_trims_picker() -> void:
	var targets: Array = ui.wall_targets()
	if targets.is_empty():
		return
	var segcfg: Dictionary = doc.source.get("exterior", {}).get("segments", {})
	var on_all := {}
	for spec in TRIM_PROFILES:
		var code := str(spec[0])
		var all := true
		for t in targets:
			if not segcfg.get(str(t.segkey), {}).get("trims", {}).has(code):
				all = false
				break
		on_all[code] = all
	var any_trim := false
	for t in targets:
		if not segcfg.get(str(t.segkey), {}).get("trims", {}).is_empty():
			any_trim = true
	var items := [{"label": "No trim", "tex": Icons.tex("x", 40, UITheme.TEXT2), "cover": false, "on": not any_trim,
			"tip": "Remove all trim from these walls", "cb": func(): _clear_trims(targets)}]
	for m in ui.library._facade_parts:
		var part: Dictionary = ui.library._facade_parts[m]
		if str(part.section) != "trims":
			continue
		var code := str(part.code)
		var has_it: bool = on_all.get(code, false)
		items.append({"label": str(part.label), "tex": _part_tex(m, "trim"), "cover": false, "on": has_it,
				"tip": ("%s is on — click to remove it" if has_it else "Add %s") % str(part.label),
				"cb": func(): _toggle_trim(part, has_it)})
	_open_picker("trim", "Trim for %s  ·  click again to remove" % _sel_name(targets), items, "Trims")


func _apply_part(part: Dictionary) -> void:
	ui.choose_facade_asset(part)
	ui.toast("%s on %s." % [str(part.label), _sel_name(ui.wall_targets())], "ok", 3200, true)


func _toggle_trim(part: Dictionary, remove: bool) -> void:
	if not remove:
		_apply_part(part)
		return
	trim_profile = str(part.code)
	trim_clear = true
	ui._apply_ext_targets("trims", ui.wall_targets())
	trim_clear = false
	ui._outline_selected_walls()
	ui.toast("Removed %s from %s." % [str(part.label), _sel_name(ui.wall_targets())], "ok", 3200, true)


func _clear_windows(_stale: Array = []) -> void:
	var targets: Array = ui.wall_targets()
	ui._commit_exterior_edit("Remove Exterior Windows", func():
		var ext: Dictionary = ui._ensure_ext_dict()
		for t in targets:
			var scfg: Dictionary = ui._ensure_seg_cfg(ext, str(t.segkey))
			scfg.erase("bays")
			scfg.erase("fakes"))
	ui._outline_selected_walls()
	ui.toast("Removed windows from %s." % _sel_name(targets), "ok", 3200, true)


func _clear_trims(_stale: Array = []) -> void:
	var targets: Array = ui.wall_targets()
	ui._commit_exterior_edit("Remove Exterior Trims", func():
		var ext: Dictionary = ui._ensure_ext_dict()
		for t in targets:
			var scfg: Dictionary = ui._ensure_seg_cfg(ext, str(t.segkey))
			scfg.erase("trims")
			scfg.erase("quoin")
			scfg.erase("pilaster"))
	ui._outline_selected_walls()
	ui.toast("Removed trim from %s." % _sel_name(targets), "ok", 3200, true)


func apply_finish_to_selection(style: String) -> void:
	var targets: Array[Dictionary] = ui.wall_targets()
	if targets.is_empty():
		return
	select_wall_style(style)
	ui._apply_ext_targets("walls", targets, true)
	ui._outline_selected_walls()
	refresh_state()
	var names := {}
	for t in targets:
		names[ui.wall_name_of(t)] = true
	ui.toast("%s on %s." % [str(WALL_STYLE_LABELS.get(style, "Building plaster (default)")), names.keys()[0] if names.size() == 1 else "%d walls" % names.size()], "ok", 3200, true)


## Lights the summary row a dragged asset will change ("" clears it).
func highlight_summary(section: String) -> void:
	var key: String = {"walls": "finish", "windows": "opening", "trims": "trim"}.get(section, "")
	var lit := UITheme.box(UITheme.ACCENT_SOFT, UITheme.ACCENT, UITheme.R_INPUT, Vector4(8, 5, 8, 5))
	var off := UITheme.box(Color.TRANSPARENT, Color.TRANSPARENT, UITheme.R_INPUT, Vector4(8, 5, 8, 5))
	for k in _sum_rows:
		(_sum_rows[k].btn as Button).add_theme_stylebox_override("normal", lit if k == key else off)


func _refresh_summary() -> void:
	if not _inspecting_wall or ui == null:
		return
	var targets: Array[Dictionary] = ui.wall_targets()
	if targets.is_empty():
		return
	var seg: Dictionary = targets[0]
	_crumb.text = "%s / Walls" % ("Upper floor" if int(seg.floor) == 1 else "Ground floor")
	# Name the selection by side: one side (even split by a door) reads "Front wall".
	var sides := {}
	for t in targets:
		sides[ui.wall_name_of(t)] = true
	_wall_title.text = ui.wall_name_of(seg) if sides.size() <= 1 else "%d walls selected" % sides.size()
	var cfg: Dictionary = doc.source.get("exterior", {}).get("segments", {}).get(str(seg.segkey), {})
	var frow: Dictionary = _sum_rows.finish
	var styles := _target_styles(targets)
	var shown: String = styles[0] if styles.size() == 1 else wall_style
	(frow.icon as TextureRect).texture = _wall_swatch_tex(shown)
	if styles.size() > 1:
		(frow.value as Label).text = "Mixed · %d finishes" % styles.size()
	else:
		var applies := _wall_title.text if sides.size() <= 1 else "%d walls" % sides.size()
		(frow.value as Label).text = "%s\nApplies to: %s" % [str(WALL_STYLE_LABELS.get(shown, "Building plaster (default)")) if shown != "" else "Building plaster (default)", applies]
	(_sum_rows.opening.value as Label).text = _opening_summary(cfg)
	(_sum_rows.trim.value as Label).text = _trim_summary(cfg)


func _opening_summary(cfg: Dictionary) -> String:
	var bays: Array = cfg.get("bays", [])
	var fakes: Array = cfg.get("fakes", [])
	if bays.is_empty() and fakes.is_empty():
		return "None"
	var real := not bays.is_empty()
	var opening: Dictionary = bays[0] if real else fakes[0]
	var code := str(opening.get("kind" if real else "type", "sgl"))
	if code == "dor":
		return "Door"
	if code == "gar":
		return "Garage door"
	var label := code
	for spec in WIN_TYPES:
		if str(spec[0]) == code:
			label = str(spec[1])
			break
	var count := bays.size() if real else fakes.size()
	var noun := ("%s window" % label) if real else ("Solid %s window" % label.to_lower())
	return noun if count <= 1 else "%s · %d along the wall" % [noun, count]


func _trim_summary(cfg: Dictionary) -> String:
	var trims: Dictionary = cfg.get("trims", {})
	if trims.is_empty():
		return "None"
	var profile := str(trims.keys()[0])
	var finish := str(trims[profile])
	var plabel := profile
	for spec in TRIM_PROFILES:
		if str(spec[0]) == profile:
			plabel = str(spec[1])
			break
	var flabel := finish
	for spec in TRIM_FINISHES:
		if str(spec[0]) == finish:
			flabel = str(spec[1])
			break
	return "%s · %s" % [plabel, flabel]


func _build_wall_sections() -> Control:
	var box := UITheme.col(10)
	_wall_heading = _sec("Wall")
	box.add_child(_wall_heading)
	_walls_box = _build_walls_view()
	_win_box = _build_windows_view()
	box.add_child(_fold_section("walls", "Wall finish", _walls_box))
	box.add_child(_fold_section("windows", "Windows and doors", _win_box))
	_apply_row(_walls_box, "walls", "Apply finish")
	_apply_row(_win_box, "windows", "Apply windows and doors")
	_apply_panes["walls"] = _walls_box
	_apply_panes["windows"] = _win_box
	return box


func _fold_section(key: String, title: String, pane: Control) -> Control:
	var section := UITheme.col(8)
	var toggle := _disclosure(title)
	pane.hide()
	toggle.toggled.connect(func(expanded):
		pane.visible = expanded
		toggle.icon = Icons.tex("chevron-down" if expanded else "chevron-right", 14, Color.WHITE)
		_sync_apply_rows()
		if expanded:
			_reveal_section_apply(pane))
	section.add_child(toggle)
	section.add_child(pane)
	_section_toggles[key] = toggle
	return section


func cancel_placement() -> void:
	roof_action = ""
	sign_placing = false
	if _sign_hint:
		_sign_hint.visible = false
	if _hatch_btn:
		_hatch_btn.set_pressed_no_signal(false)
	if _sign_place_btn:
		_sign_place_btn.set_pressed_no_signal(false)


func load_wall_selection(seg: Dictionary) -> void:
	var exterior: Dictionary = doc.source.get("exterior", {})
	var cfg: Dictionary = exterior.get("segments", {}).get(seg.segkey, {})
	select_wall_style(str(cfg.get("style", exterior.get("default", {}).get("style", ""))))
	var bays: Array = cfg.get("bays", [])
	var solid: Array = cfg.get("fakes", [])
	win_real = not bays.is_empty() or solid.is_empty()
	var windows := bays if win_real else solid
	var opening: Dictionary = windows[0] if not windows.is_empty() else {}
	win_type = str(opening.get("kind" if win_real else "type", "sgl"))
	win_frame = str(opening.get("frame", cfg.get("frame", "wht")))
	win_layout = "single"
	win_shutters = str(cfg.get("shutters", ""))
	win_privacy = bool(cfg.get("privacy", false))
	win_lit = bool(cfg.get("lit", false))
	win_wbox = bool(cfg.get("wbox", false))
	win_bars = bool(cfg.get("bars", false))
	win_clear = false
	var trims: Dictionary = cfg.get("trims", {})
	trim_profile = str(trims.keys()[0]) if not trims.is_empty() else "cor"
	trim_finish = str(trims.get(trim_profile, "stn"))
	trim_quoin = bool(cfg.get("quoin", false))
	trim_pilaster = bool(cfg.get("pilaster", false))
	trim_clear = false
	balc_mode = "porch" if int(seg.floor) == 0 else "balcony"
	balc_clear = false
	balc_depth = 1.5
	balc_slab = "cnc"
	balc_rail = "irn"
	balc_door = false
	for platform in exterior.get("balconies", []):
		if seg.segkey in platform.get("segkeys", []):
			balc_mode = "porch" if platform.get("porch", false) else "balcony"
			balc_depth = float(platform.get("depth", 1.5))
			balc_slab = str(platform.get("slab", "cnc"))
			balc_rail = str(platform.get("rail", "irn"))
			balc_door = bool(platform.get("door", false))
			break
	for escape in exterior.get("fire_escapes", []):
		if seg.segkey == escape.get("segkey", ""):
			balc_mode = "fire_escape"
			break
	_sync_wall_controls()


func choose_catalog_part(part: Dictionary) -> void:
	match str(part.section):
		"walls":
			select_wall_style(str(part.code))
		"windows", "opening":
			win_real = bool(part.get("see_through", true))
			win_type = str(part.code)
			win_clear = false
		"trims":
			trim_profile = str(part.code)
			trim_finish = "ter" if trim_profile == "spt" else "stn"
			trim_clear = false
	_sync_wall_controls()
	refresh_state()
	var toggle: Button = _section_toggles.get("windows" if part.section == "opening" else part.section)
	if toggle == null:
		return
	toggle.button_pressed = true
	ensure_control_visible.call_deferred(toggle)


func _track_wall_control(property: String, button: BaseButton, value: Variant = true) -> void:
	if not _wall_controls.has(property):
		_wall_controls[property] = []
	_wall_controls[property].append([button, value])


func _sync_wall_controls() -> void:
	for property in _wall_controls:
		for entry in _wall_controls[property]:
			entry[0].set_pressed_no_signal(get(property) == entry[1])
	_win_real_btn.set_pressed_no_signal(win_real)
	_win_fake_btn.set_pressed_no_signal(not win_real)
	_sync_win_type_avail()


func _build_walls_view() -> Control:
	var box := UITheme.col(10)
	var top := UITheme.row(6)
	var vo := UITheme.button("View outside", "Small", "Switch to outside view and frame the building", "outside")
	vo.pressed.connect(func():
		if ui and ui.has_method("focus_outside"):
			ui.focus_outside())
	top.add_child(vo)
	_wall_clear_btn = UITheme.button("Plain plaster (clear)", "Small", "Clear painted/clad wall style back to plain plaster")
	_wall_clear_btn.toggle_mode = true
	_wall_clear_btn.pressed.connect(func():
		wall_style = ""
		_sync_wall_btns())
	top.add_child(_wall_clear_btn)
	box.add_child(top)

	var cp := UITheme.row(6)
	var cbtn := UITheme.button("Copy style", "Small", "Ctrl+C: copy selected wall’s finish and details")
	cbtn.pressed.connect(func():
		if ui and ui.has_method("copy_exterior_style"):
			ui.copy_exterior_style())
	cp.add_child(cbtn)
	_paste_style_btn = UITheme.button("Paste style", "Small", "Ctrl+V: paste copied wall styling onto the selected walls")
	_paste_style_btn.pressed.connect(func():
		if ui and ui.has_method("paste_exterior_style"):
			ui.paste_exterior_style())
	cp.add_child(_paste_style_btn)
	box.add_child(cp)

	var g1 := GridContainer.new()
	g1.columns = 3
	g1.add_theme_constant_override("h_separation", 6)
	g1.add_theme_constant_override("v_separation", 6)
	for st in BuildKitExtTex.WALL_A_STYLES:
		g1.add_child(_make_wall_swatch_btn(str(st)))
	box.add_child(g1)

	box.add_child(_sec("More finishes and murals"))
	var g2 := GridContainer.new()
	g2.columns = 3
	g2.add_theme_constant_override("h_separation", 6)
	g2.add_theme_constant_override("v_separation", 6)
	var w2 := ["wave", "chev"]
	for st in BuildKitExtTex.WALL_B_STYLES:
		w2.append(str(st))
	w2.append("mur1")
	w2.append("mur2")
	for st in w2:
		g2.add_child(_make_wall_swatch_btn(str(st)))
	box.add_child(g2)

	box.add_child(_sec("Architectural & specialty"))
	var g3 := GridContainer.new()
	g3.columns = 3
	g3.add_theme_constant_override("h_separation", 6)
	g3.add_theme_constant_override("v_separation", 6)
	for st in BuildKitExtTex.WALL_C_STYLES:
		g3.add_child(_make_wall_swatch_btn(str(st)))
	box.add_child(g3)

	box.add_child(UITheme.hsep())
	var leg := UITheme.note("[color=#9aa1ad]Select[/color] one wall · [color=#9aa1ad]Shift[/color] side · [color=#9aa1ad]Ctrl[/color] floor · [color=#9aa1ad]Ctrl+Shift[/color] building")
	leg.tooltip_text = "Hold modifier keys while clicking a wall in the 3D view"
	box.add_child(leg)
	_sync_wall_btns()
	return box


func _make_wall_swatch_btn(style: String) -> Button:
	var label := str(WALL_STYLE_LABELS.get(style, style))
	var b := UITheme.button(label, "Small", "Paint wall with %s (%s)" % [label, style])
	b.toggle_mode = true
	b.icon = _wall_swatch_tex(style)
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
	b.expand_icon = false
	b.custom_minimum_size = Vector2(96, 62)
	b.add_theme_font_size_override("font_size", 10)
	b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	b.pressed.connect(func():
		wall_style = style
		_sync_wall_btns())
	_wall_btns[style] = b
	return b


func _sync_wall_btns() -> void:
	for k in _wall_btns:
		(_wall_btns[k] as Button).set_pressed_no_signal(k == wall_style)
	if _wall_clear_btn:
		_wall_clear_btn.set_pressed_no_signal(wall_style == "")


func select_wall_style(style: String) -> void:
	wall_style = style
	_sync_wall_btns()


# ---------------------------------------------------------------- Tool 3: Windows
func _build_windows_view() -> Control:
	var box := UITheme.col(10)
	var seg := UITheme.row(0)
	var mgrp := ButtonGroup.new()
	_win_real_btn = _chip_btn("See-through", "See-through. Shows the room behind it.", mgrp)
	_win_real_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_win_real_btn.button_pressed = win_real
	_win_real_btn.toggled.connect(func(on):
		if on:
			win_real = true
			_sync_win_type_avail()
			refresh_state())
	_win_fake_btn = _chip_btn("Solid", "Solid wall behind. Works on any wall.", mgrp)
	_win_fake_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_win_fake_btn.button_pressed = not win_real
	_win_fake_btn.toggled.connect(func(on):
		if on:
			win_real = false
			if win_type in ["dor", "gar"]:
				win_type = "sgl"
			_sync_win_type_avail()
			refresh_state())
	seg.add_child(_win_real_btn)
	seg.add_child(_win_fake_btn)
	box.add_child(seg)

	box.add_child(_sec("Window style"))
	var tf := _flow(6)
	var tgrp := ButtonGroup.new()
	for spec in WIN_TYPES:
		var code: String = spec[0]
		var b := _chip_btn(spec[1], spec[2], tgrp)
		b.button_pressed = (code == win_type)
		b.toggled.connect(func(on):
			if on:
				win_type = code
				_sync_shop_box()
				refresh_state())
		_track_wall_control("win_type", b, code)
		_win_type_btns[code] = b
		tf.add_child(b)
	box.add_child(tf)
	box.add_child(_build_shop_options())
	box.add_child(_build_ctw_options())
	box.add_child(_build_whs_options())
	box.add_child(_build_arch2_options())

	box.add_child(_sec("Frame Colour"))
	var ff := _flow(6)
	var fgrp := ButtonGroup.new()
	for fc in FRAME_COLORS:
		var code: String = fc[0]
		var b := _color_chip(fc[2], fc[1], "Window frame colour: %s" % fc[1], fgrp)
		b.button_pressed = (code == win_frame)
		b.toggled.connect(func(on):
			if on:
				win_frame = code)
		_track_wall_control("win_frame", b, code)
		ff.add_child(b)
	box.add_child(ff)

	box.add_child(_sec("How many"))
	var lf := _flow(6)
	var lgrp := ButtonGroup.new()
	for lm in LAYOUT_MODES:
		var code: String = lm[0]
		var b := _chip_btn(lm[1], lm[2], lgrp)
		b.button_pressed = (code == win_layout)
		b.toggled.connect(func(on):
			if on:
				win_layout = code)
		_track_wall_control("win_layout", b, code)
		lf.add_child(b)
	box.add_child(lf)

	box.add_child(_sec("Extras"))
	# Four options in a 2x2 grid instead of four stacked rows (720p fit).
	var xg := GridContainer.new()
	xg.columns = 2
	xg.add_theme_constant_override("h_separation", 12)
	xg.add_theme_constant_override("v_separation", 2)
	var priv := CheckBox.new()
	priv.text = "Privacy pane"
	priv.tooltip_text = "Add frosted/privacy glass pane inside the window"
	priv.toggled.connect(func(on): win_privacy = on)
	_track_wall_control("win_privacy", priv)
	xg.add_child(priv)

	var lit := CheckBox.new()
	lit.text = "Lit at night"
	lit.tooltip_text = "Emit warm interior window glow at night"
	lit.toggled.connect(func(on): win_lit = on)
	_track_wall_control("win_lit", lit)
	xg.add_child(lit)

	var wb := CheckBox.new()
	wb.text = "Window box"
	wb.tooltip_text = "Add planter window box below the sill"
	wb.toggled.connect(func(on): win_wbox = on)
	_track_wall_control("win_wbox", wb)
	xg.add_child(wb)

	var br := CheckBox.new()
	br.text = "Security bars"
	br.tooltip_text = "Add iron security bars over the window"
	br.toggled.connect(func(on): win_bars = on)
	_track_wall_control("win_bars", br)
	xg.add_child(br)
	box.add_child(xg)

	var st_chk := CheckBox.new()
	st_chk.text = "Stack on upper/lower floors"
	st_chk.tooltip_text = "Copy the same window positions to matching walls on other floors"
	st_chk.toggled.connect(func(on): win_stack_floors = on)
	box.add_child(st_chk)

	box.add_child(_sec("AC sleeves under windows"))
	var acf := _flow(6)
	var acgrp := ButtonGroup.new()
	for spec in [["", "None"], ["half", "Half"], ["all", "All"]]:
		var code: String = spec[0]
		var b := _chip_btn(spec[1], "Under-window AC sleeves: %s" % spec[1], acgrp)
		b.button_pressed = (code == win_ac_sleeves)
		b.toggled.connect(func(on):
			if on:
				win_ac_sleeves = code)
		acf.add_child(b)
	box.add_child(acf)

	box.add_child(_sec("Shutters"))
	var sf := _flow(6)
	var sgrp := ButtonGroup.new()
	for sh in SHUTTER_OPTS:
		var code: String = sh[0]
		var b := _chip_btn(sh[1], "Window shutters: %s" % sh[1], sgrp)
		b.button_pressed = (code == win_shutters)
		b.toggled.connect(func(on):
			if on:
				win_shutters = code)
		_track_wall_control("win_shutters", b, code)
		sf.add_child(b)
	box.add_child(sf)

	var clr := _chip_btn("Remove windows", "Remove windows of the selected type when applied")
	clr.toggled.connect(func(on):
		win_clear = on
		refresh_state())
	_track_wall_control("win_clear", clr)
	box.add_child(clr)
	_sync_win_type_avail()
	_sync_shop_box()
	return box


func _build_shop_options() -> Control:
	var box := UITheme.col(8)
	_shop_box = box
	box.add_child(_sec("Shopfront"))
	var name_row := UITheme.row(6)
	var name_edit := LineEdit.new()
	name_edit.text = shop_name
	name_edit.placeholder_text = "Name on the sign band"
	name_edit.max_length = 48
	name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_edit.tooltip_text = "Painted on the band above the glass (comma-separated for a shop row). Leave blank for no name."
	name_edit.text_changed.connect(func(t: String): shop_name = t)
	name_row.add_child(name_edit)
	box.add_child(name_row)

	var sub_edit := LineEdit.new()
	sub_edit.text = shop_subname
	sub_edit.placeholder_text = "Second line (optional, e.g. FOOTWEAR)"
	sub_edit.max_length = 24
	sub_edit.tooltip_text = "Smaller gold line under the main shop name."
	sub_edit.text_changed.connect(func(t: String): shop_subname = t)
	box.add_child(sub_edit)

	box.add_child(_sec("Piers"))
	box.add_child(_shop_look_row("pier"))
	box.add_child(_sec("Above the sign"))
	box.add_child(_shop_look_row("upper"))

	box.add_child(_sec("Sign band"))
	var ff := _flow(6)
	var fgrp := ButtonGroup.new()
	for spec in SHOP_FASCIA:
		var code: String = spec[0]
		var b := _color_chip(spec[2], spec[1], "Sign band: %s" % spec[1], fgrp)
		b.button_pressed = (code == shop_fascia)
		b.toggled.connect(func(on: bool):
			if on:
				shop_fascia = code)
		ff.add_child(b)
	box.add_child(ff)

	box.add_child(_sec("Mullions"))
	var mf := _flow(6)
	var mgrp := ButtonGroup.new()
	for spec in SHOP_MULLIONS:
		var code: String = spec[0]
		var b := _chip_btn(spec[1], spec[2], mgrp)
		b.button_pressed = (code == shop_mullions)
		b.toggled.connect(func(on: bool):
			if on:
				shop_mullions = code)
		mf.add_child(b)
	box.add_child(mf)

	box.add_child(_sec("Door"))
	var df := _flow(6)
	var dgrp := ButtonGroup.new()
	for spec in SHOP_DOORS:
		var code: String = spec[0]
		var b := _chip_btn(spec[1], spec[2], dgrp)
		b.button_pressed = (code == shop_door)
		b.toggled.connect(func(on: bool):
			if on:
				shop_door = code)
		df.add_child(b)
	box.add_child(df)

	box.add_child(_sec("Stall riser"))
	var rf := _flow(6)
	var rgrp := ButtonGroup.new()
	for spec in SHOP_RISERS:
		var code: String = spec[0]
		var b := _chip_btn(spec[1], "Stall riser material: %s" % spec[1], rgrp)
		b.button_pressed = (code == shop_riser)
		b.toggled.connect(func(on: bool):
			if on:
				shop_riser = code)
		rf.add_child(b)
	box.add_child(rf)

	box.add_child(_sec("Roller shutter"))
	var shf := _flow(6)
	var shgrp := ButtonGroup.new()
	for spec in SHOP_SHUTTERS:
		var code: String = spec[0]
		var b := _chip_btn(spec[1], "Roller shutter: %s" % spec[1], shgrp)
		b.button_pressed = (code == shop_shutter)
		b.toggled.connect(func(on: bool):
			if on:
				shop_shutter = code)
		shf.add_child(b)
	box.add_child(shf)

	var sx_row := UITheme.row(10)
	var sof_chk := CheckBox.new()
	sof_chk.text = "Soffit lights"
	sof_chk.button_pressed = shop_soffit
	sof_chk.toggled.connect(func(on: bool): shop_soffit = on)
	sx_row.add_child(sof_chk)
	var fi_chk := CheckBox.new()
	fi_chk.text = "Fake interior"
	fi_chk.button_pressed = shop_fake_int
	fi_chk.toggled.connect(func(on: bool): shop_fake_int = on)
	sx_row.add_child(fi_chk)
	box.add_child(sx_row)

	box.add_child(_sec("Shop row (whole side)"))
	box.add_child(_shop_look_row("alt_pier"))
	var row_btn := UITheme.button("Apply as shop row", "Small", "Turn every ground-floor 2 m / 4 m piece on this side into a storefront with alternating piers")
	row_btn.pressed.connect(func():
		if ui and ui.has_method("apply_shop_row"):
			ui.apply_shop_row())
	box.add_child(row_btn)
	return box


func _shop_look_row(which: String) -> Control:
	var flow := _flow(6)
	var grp := ButtonGroup.new()
	var current := shop_pier if which == "pier" else (shop_row_alt_pier if which == "alt_pier" else shop_upper)
	var prefix := "Pier" if which == "pier" else ("Alternating pier" if which == "alt_pier" else "Upper")
	for spec in SHOP_LOOKS:
		var code: String = spec[0]
		var b := _chip_btn(spec[1], "%s cladding: %s" % [prefix, spec[1]], grp)
		b.button_pressed = (code == current)
		b.toggled.connect(func(on: bool):
			if on:
				if which == "pier":
					shop_pier = code
				elif which == "alt_pier":
					shop_row_alt_pier = code
				else:
					shop_upper = code)
		flow.add_child(b)
	return flow


func _build_ctw_options() -> Control:
	var box := UITheme.col(8)
	_ctw_box = box
	box.add_child(_sec("Curtain wall"))
	var gf := _flow(6)
	var ggrp := ButtonGroup.new()
	for spec in [["b", "Blue glass"], ["g", "Green glass"], ["k", "Bronze glass"]]:
		var code: String = spec[0]
		var b := _chip_btn(spec[1], "Curtain wall glass: %s" % spec[1], ggrp)
		b.button_pressed = (code == ctw_glass)
		b.toggled.connect(func(on: bool):
			if on:
				ctw_glass = code)
		gf.add_child(b)
	box.add_child(gf)
	var mf := _flow(6)
	var mgrp := ButtonGroup.new()
	for spec in [["w", "Wide mullions"], ["s", "Standard"], ["d", "Close-set"]]:
		var code: String = spec[0]
		var b := _chip_btn(spec[1], "Mullion spacing: %s" % spec[1], mgrp)
		b.button_pressed = (code == ctw_mullions)
		b.toggled.connect(func(on: bool):
			if on:
				ctw_mullions = code)
		mf.add_child(b)
	box.add_child(mf)
	var pf := _flow(6)
	var pgrp := ButtonGroup.new()
	for spec in [["drk", "Dark pier"], ["stn", "Stone"], ["wht", "White"], ["mtl", "Metal"]]:
		var code: String = spec[0]
		var b := _chip_btn(spec[1], "Pier & spandrel material: %s" % spec[1], pgrp)
		b.button_pressed = (code == ctw_pier)
		b.toggled.connect(func(on: bool):
			if on:
				ctw_pier = code)
		pf.add_child(b)
	box.add_child(pf)
	return box


func _build_whs_options() -> Control:
	var box := UITheme.col(8)
	_whs_box = box
	box.add_child(_sec("Warehouse bay"))
	var rf := _flow(6)
	var rgrp := ButtonGroup.new()
	for spec in [["closed", "Closed roll"], ["half", "Half-open"], ["open", "Open"]]:
		var code: String = spec[0]
		var b := _chip_btn(spec[1], "Roll-up door: %s" % spec[1], rgrp)
		b.button_pressed = (code == whs_roll)
		b.toggled.connect(func(on: bool):
			if on:
				whs_roll = code)
		rf.add_child(b)
	box.add_child(rf)
	var row := UITheme.row(10)
	var cl_chk := CheckBox.new()
	cl_chk.text = "Clerestory band"
	cl_chk.button_pressed = whs_clerestory
	cl_chk.toggled.connect(func(on: bool): whs_clerestory = on)
	row.add_child(cl_chk)
	var dk_chk := CheckBox.new()
	dk_chk.text = "Loading dock"
	dk_chk.button_pressed = whs_dock
	dk_chk.toggled.connect(func(on: bool): whs_dock = on)
	row.add_child(dk_chk)
	box.add_child(row)
	return box


func _build_arch2_options() -> Control:
	var box := UITheme.col(6)
	_arch2_box = box
	box.add_child(_sec("Style options"))
	var df := _flow(6)
	var dgrp := ButtonGroup.new()
	for spec in [["pnk", "Pink neon"], ["cyn", "Cyan neon"], ["yel", "Yellow neon"]]:
		var code: String = spec[0]
		var b := _chip_btn(spec[1], "Diner neon: %s" % spec[1], dgrp)
		b.button_pressed = (code == diner_neon)
		b.toggled.connect(func(on: bool):
			if on:
				diner_neon = code)
		df.add_child(b)
	box.add_child(df)
	var bf := _flow(6)
	var bgrp := ButtonGroup.new()
	for spec in [["waffle", "Waffle grid"], ["fins", "Vertical fins"]]:
		var code: String = spec[0]
		var b := _chip_btn(spec[1], "Brutalist concrete: %s" % spec[1], bgrp)
		b.button_pressed = (code == brut_style)
		b.toggled.connect(func(on: bool):
			if on:
				brut_style = code)
		bf.add_child(b)
	box.add_child(bf)
	var cf := _flow(6)
	var cgrp := ButtonGroup.new()
	for spec in [["rws", "Red stripe"], ["gws", "Green stripe"], ["bws", "Blue stripe"], ["blk", "Black"]]:
		var code: String = spec[0]
		var b := _chip_btn(spec[1], "Cafe awning: %s" % spec[1], cgrp)
		b.button_pressed = (code == cafe_awning)
		b.toggled.connect(func(on: bool):
			if on:
				cafe_awning = code)
		cf.add_child(b)
	box.add_child(cf)
	return box


func _sync_shop_box() -> void:
	if _shop_box:
		_shop_box.visible = (win_type == "shp")
	if _ctw_box:
		_ctw_box.visible = (win_type == "ctw")
	if _whs_box:
		_whs_box.visible = (win_type == "whs")
	if _arch2_box:
		_arch2_box.visible = (win_type in ["diner", "brut", "cafe"])


func _sync_win_type_avail() -> void:
	for k in ["dor", "gar"]:
		if _win_type_btns.has(k):
			var b: Button = _win_type_btns[k]
			b.disabled = not win_real
			b.tooltip_text = "Exterior bay (see-through only)" if win_real else "Doors and garage bays require the see-through option"
	if _win_type_btns.has(win_type):
		(_win_type_btns[win_type] as Button).set_pressed_no_signal(true)


# ---------------------------------------------------------------- Tool 4: Trims
func _build_trims_view() -> Control:
	var box := UITheme.col(10)
	box.add_child(_sec("Profile"))
	var pf := _flow(6)
	var pgrp := ButtonGroup.new()
	for tp in TRIM_PROFILES:
		var code: String = tp[0]
		var b := _chip_btn(tp[1], tp[2], pgrp)
		b.button_pressed = (code == trim_profile)
		b.toggled.connect(func(on):
			if on:
				trim_profile = code)
		_track_wall_control("trim_profile", b, code)
		pf.add_child(b)
	box.add_child(pf)

	box.add_child(_sec("Finish"))
	var ff := _flow(6)
	var fgrp := ButtonGroup.new()
	for tf in TRIM_FINISHES:
		var code: String = tf[0]
		var b := _color_chip(tf[2], tf[1], "Trim finish: %s" % tf[1], fgrp)
		b.button_pressed = (code == trim_finish)
		b.toggled.connect(func(on):
			if on:
				trim_finish = code)
		_track_wall_control("trim_finish", b, code)
		ff.add_child(b)
	box.add_child(ff)

	box.add_child(_sec("Corner & Vertical Accents"))
	var q := CheckBox.new()
	q.text = "Quoins (outer corners)"
	q.tooltip_text = "Add alternating stone/brick corner quoins on outer corners"
	q.toggled.connect(func(on): trim_quoin = on)
	_track_wall_control("trim_quoin", q)
	box.add_child(q)

	var p := CheckBox.new()
	p.text = "Pilasters (wall ends)"
	p.tooltip_text = "Add vertical pilasters at segment ends"
	p.toggled.connect(func(on): trim_pilaster = on)
	_track_wall_control("trim_pilaster", p)
	box.add_child(p)

	var dp := CheckBox.new()
	dp.text = "Corner downpipe"
	dp.tooltip_text = "Add a rainwater downpipe at outer corners"
	dp.toggled.connect(func(on): trim_downpipe = on)
	box.add_child(dp)

	box.add_child(_sec("Rusticated base (ground floor)"))
	var bf := _flow(6)
	var bgrp := ButtonGroup.new()
	for spec in [["", "None"], ["stn", "Stone"], ["brkr", "Brick"], ["drk", "Dark"]]:
		var code: String = spec[0]
		var b := _chip_btn(spec[1], "Rusticated ground base: %s" % spec[1], bgrp)
		b.button_pressed = (code == trim_base)
		b.toggled.connect(func(on):
			if on:
				trim_base = code)
		bf.add_child(b)
	box.add_child(bf)

	box.add_child(_sec("Entry stoop & surround (door)"))
	var stf := _flow(6)
	var stgrp := ButtonGroup.new()
	for spec in [["", "None"], ["stn", "Stone"], ["wht", "White"], ["brkr", "Brick"]]:
		var code: String = spec[0]
		var b := _chip_btn(spec[1], "Entry stoop & surround: %s" % spec[1], stgrp)
		b.button_pressed = (code == trim_stoop)
		b.toggled.connect(func(on):
			if on:
				trim_stoop = code)
		stf.add_child(b)
	box.add_child(stf)

	box.add_child(_sec("Civic front"))
	var cf := _flow(6)
	var cgrp := ButtonGroup.new()
	for spec in [["stn", "Stone"], ["wht", "White"]]:
		var code: String = spec[0]
		var b := _chip_btn(spec[1], "Civic front material: %s" % spec[1], cgrp)
		b.button_pressed = (code == civic_mat)
		b.toggled.connect(func(on):
			if on:
				civic_mat = code)
		cf.add_child(b)
	box.add_child(cf)
	var c_row := _flow(8)
	for cspec in [["Colonnade", func(on: bool): civic_colonnade = on], ["Door pediment", func(on: bool): civic_pediment = on], ["Full-width steps", func(on: bool): civic_steps = on]]:
		var cb := CheckBox.new()
		cb.text = str(cspec[0])
		cb.toggled.connect(cspec[1])
		c_row.add_child(cb)
	box.add_child(c_row)

	box.add_child(_sec("Architectural styles"))
	var deco_r := _flow(6)
	for dspec in [["Deco crown", func(on: bool): deco_crown = on], ["Deco eyebrow", func(on: bool): deco_eyebrow = on], ["Neon fin", func(on: bool): deco_fins = on]]:
		var cb := CheckBox.new()
		cb.text = str(dspec[0])
		cb.toggled.connect(dspec[1])
		deco_r.add_child(cb)
	box.add_child(deco_r)
	var med_r := _flow(6)
	for mspec in [["Med. arcade", func(on: bool): med_arcade = on], ["Tile hood", func(on: bool): med_hood = on], ["Iron grille", func(on: bool): med_grille = on]]:
		var cb := CheckBox.new()
		cb.text = str(mspec[0])
		cb.toggled.connect(mspec[1])
		med_r.add_child(cb)
	box.add_child(med_r)
	var mb_r := _flow(6)
	for mbs in [["Motel breezeway", func(on: bool): motel_breezeway = on], ["Motel unit", func(on: bool): motel_unit = on], ["Mansard roof", func(on: bool): beaux_mansard = on], ["Beaux surround", func(on: bool): beaux_surround = on], ["Tropical planter", func(on: bool): trop_planter = on]]:
		var cb := CheckBox.new()
		cb.text = str(mbs[0])
		cb.toggled.connect(mbs[1])
		mb_r.add_child(cb)
	box.add_child(mb_r)

	var clr := _chip_btn("Remove trim", "Remove the chosen trim profile or accents when applied")
	clr.toggled.connect(func(on): trim_clear = on)
	_track_wall_control("trim_clear", clr)
	box.add_child(clr)
	_apply_row(box, "trims", "Apply trim")

	# Building styles: their own Apply, so applying one never adds a trim (and the other way round).
	var tbox := box
	box = UITheme.col(10)
	tbox.add_child(_sec("Building styles"))
	var sh := UITheme.label("A wall style replaces the piece's style. Elements and attachments stack: add several to one wall. Also in the Asset Browser under Building styles.", "Caption")
	sh.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sh.add_theme_color_override("font_color", UITheme.TEXT3)
	tbox.add_child(sh)
	tbox.add_child(box)
	box.add_child(_sec("On the selected walls"))
	_styles_on = HFlowContainer.new()
	_styles_on.add_theme_constant_override("h_separation", 6)
	_styles_on.add_theme_constant_override("v_separation", 6)
	box.add_child(_styles_on)
	box.add_child(_sec("Wall style (%d)" % BuildKitArchetypesV3.ARCHETYPES.values().filter(func(a): return not bool(a.get("roof", false))).size()))
	var a3_cat := OptionButton.new()
	var a3_sty := OptionButton.new()
	for ci in BuildKitArchetypesV3.CATEGORIES.size():
		a3_cat.add_item(str(BuildKitArchetypesV3.CATEGORIES[ci][1]), ci)
	var fill_a3 := func(cat_idx: int) -> void:
		a3_sty.clear()
		a3_sty.add_item("None", 0)
		a3_sty.set_item_metadata(0, "")
		var cat_code := str(BuildKitArchetypesV3.CATEGORIES[cat_idx][0])
		var idx := 1
		for aid in BuildKitArchetypesV3.ARCHETYPES.keys():
			var info: Dictionary = BuildKitArchetypesV3.ARCHETYPES[aid]
			if str(info.get("cat", "")) == cat_code and not bool(info.get("roof", false)):
				a3_sty.add_item(str(info.get("label", aid)), idx)
				a3_sty.set_item_metadata(idx, str(aid))
				idx += 1
		arch3_style = ""
	fill_a3.call(0)
	a3_cat.item_selected.connect(func(ci: int): fill_a3.call(ci))
	a3_sty.item_selected.connect(func(si: int): arch3_style = str(a3_sty.get_item_metadata(si)))
	box.add_child(a3_cat)
	box.add_child(a3_sty)

	box.add_child(_sec("Wall elements (%d)" % BuildKitArchetypesV4.PARTS.values().filter(func(a): return not bool(a.get("roof", false))).size()))
	var a4_cat := OptionButton.new()
	var a4_prt := OptionButton.new()
	for ci in BuildKitArchetypesV4.CATEGORIES.size():
		a4_cat.add_item(str(BuildKitArchetypesV4.CATEGORIES[ci][1]), ci)
	var fill_a4 := func(cat_idx: int) -> void:
		a4_prt.clear()
		a4_prt.add_item("None", 0)
		a4_prt.set_item_metadata(0, "")
		var cat_code := str(BuildKitArchetypesV4.CATEGORIES[cat_idx][0])
		var idx := 1
		for pid in BuildKitArchetypesV4.PARTS.keys():
			var info: Dictionary = BuildKitArchetypesV4.PARTS[pid]
			if str(info.get("cat", "")) == cat_code and not bool(info.get("roof", false)):
				a4_prt.add_item(str(info.get("label", pid)), idx)
				a4_prt.set_item_metadata(idx, str(pid))
				idx += 1
		arch4_part = ""
	fill_a4.call(0)
	a4_cat.item_selected.connect(func(ci: int): fill_a4.call(ci))
	a4_prt.item_selected.connect(func(si: int): arch4_part = str(a4_prt.get_item_metadata(si)))
	box.add_child(a4_cat)
	box.add_child(a4_prt)

	box.add_child(_sec("Wall attachments (%d)" % BuildKitArchetypesV5.PARTS.size()))
	var a5_cat := OptionButton.new()
	var a5_prt := OptionButton.new()
	for ci in BuildKitArchetypesV5.CATEGORIES.size():
		a5_cat.add_item(str(BuildKitArchetypesV5.CATEGORIES[ci][1]), ci)
	var fill_a5 := func(cat_idx: int) -> void:
		a5_prt.clear()
		a5_prt.add_item("None", 0)
		a5_prt.set_item_metadata(0, "")
		var cat_code := str(BuildKitArchetypesV5.CATEGORIES[cat_idx][0])
		var idx := 1
		for pid in BuildKitArchetypesV5.PARTS.keys():
			var info: Dictionary = BuildKitArchetypesV5.PARTS[pid]
			if str(info.get("cat", "")) == cat_code:
				a5_prt.add_item(str(info.get("label", pid)), idx)
				a5_prt.set_item_metadata(idx, str(pid))
				idx += 1
		arch5_part = ""
	fill_a5.call(0)
	a5_cat.item_selected.connect(func(ci: int): fill_a5.call(ci))
	a5_prt.item_selected.connect(func(si: int): arch5_part = str(a5_prt.get_item_metadata(si)))
	box.add_child(a5_cat)
	box.add_child(a5_prt)
	var sclr := _chip_btn("Remove chosen styles", "Take the chosen styles off the selected walls when applied")
	sclr.toggled.connect(func(on): style_clear = on)
	_track_wall_control("style_clear", sclr)
	box.add_child(sclr)
	_apply_row(box, "styles", "Apply building style")
	box = tbox
	_apply_panes["trims"] = box
	return box


# ---------------------------------------------------------------- Tool 5: Balconies
func _build_balconies_view() -> Control:
	var box := UITheme.col(10)
	var mf := _flow(6)
	var mgrp := ButtonGroup.new()
	for md in [["balcony", "Balcony", "Upper-floor cantilevered balcony"],
			["porch", "Porch (ground)", "Ground-floor porch slab and steps"],
			["fire_escape", "Fire escape", "Upper-floor iron fire escape ladder & landing"]]:
		var code: String = md[0]
		var b := _chip_btn(md[1], md[2], mgrp)
		b.button_pressed = (code == balc_mode)
		b.toggled.connect(func(on):
			if on:
				balc_mode = code
				refresh_state())
		_track_wall_control("balc_mode", b, code)
		mf.add_child(b)
	box.add_child(mf)

	var df := _flow(6)
	var dgrp := ButtonGroup.new()
	for dspec in [[1.0, "1.0 m"], [1.5, "1.5 m"]]:
		var dv: float = float(dspec[0])
		var b := _chip_btn(dspec[1], "Balcony depth: %s" % dspec[1], dgrp)
		b.button_pressed = is_equal_approx(dv, balc_depth)
		b.toggled.connect(func(on):
			if on:
				balc_depth = dv)
		_track_wall_control("balc_depth", b, dv)
		df.add_child(b)

	var sf := _flow(6)
	var sgrp := ButtonGroup.new()
	for sl in [["cnc", "Concrete"], ["tle", "Tile"], ["wod", "Wood"]]:
		var code: String = sl[0]
		var b := _chip_btn(sl[1], "Balcony slab material: %s" % sl[1], sgrp)
		b.button_pressed = (code == balc_slab)
		b.toggled.connect(func(on):
			if on:
				balc_slab = code)
		_track_wall_control("balc_slab", b, code)
		sf.add_child(b)
	# Depth and slab share one row to keep the Apply button inside 720p.
	var dcol := UITheme.col(4)
	dcol.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dcol.add_child(_sec("Depth"))
	dcol.add_child(df)
	var scol := UITheme.col(4)
	scol.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scol.add_child(_sec("Slab"))
	scol.add_child(sf)
	var dsrow := UITheme.row(10)
	dsrow.add_child(dcol)
	dsrow.add_child(scol)
	box.add_child(dsrow)

	box.add_child(_sec("Railing"))
	var rf := _flow(6)
	var rgrp := ButtonGroup.new()
	for rl in RAIL_OPTS:
		var code: String = rl[0]
		var b := _chip_btn(rl[1], "Railing style: %s" % rl[1], rgrp)
		b.button_pressed = (code == balc_rail)
		b.toggled.connect(func(on):
			if on:
				balc_rail = code)
		_track_wall_control("balc_rail", b, code)
		rf.add_child(b)
	box.add_child(rf)

	var door_chk := CheckBox.new()
	door_chk.text = "Walk-out door bay"
	door_chk.tooltip_text = "Replace solid wall behind balcony with a walk-out glass door"
	door_chk.toggled.connect(func(on): balc_door = on)
	_track_wall_control("balc_door", door_chk)

	var clr := _chip_btn("Remove balcony or porch", "Remove the balcony, porch or fire escape when applied")
	clr.toggled.connect(func(on):
		balc_clear = on
		refresh_state())
	_track_wall_control("balc_clear", clr)
	# One row for the door toggle and remove, keeping Apply within 720p.
	var orow := _flow(8)
	orow.add_child(door_chk)
	orow.add_child(clr)
	box.add_child(orow)
	_apply_row(box, "balconies", "Apply balcony or porch")
	_apply_panes["balconies"] = box
	return box


# ---------------------------------------------------------------- Tool 6: Roof
## Roof shapes: one preview card each (rendered in the current material).
const ROOF_LOOKS := [
	["flat", "", "Flat", "A flat roof behind a parapet wall"],
	["gable", "", "Gable", "Two slopes meeting at a ridge, with triangular gable ends"],
	["hip", "", "Hip", "Slopes on every side, meeting at a short ridge"],
	["shed", "", "Shed", "One slope, high on one side"],
]
const OVERHANG_OPTS := [["1", "Flush", "Eaves stop just past the walls"], ["2", "Short", "Half a metre of eave past the walls"], ["3", "Deep", "Three-quarters of a metre of eave past the walls"]]

var _look_btns: Array = []          # [Button, kind, mat]
var _roof_pitched_box: Control
var _roof_gable_box: Control
var _roof_flat_box: Control
var _roof_adv_box: Control
var _roof_adv_flat: Control
var _overhang_btns: Dictionary = {}
var _wall_a_img: Image


func _thumb_card(title: String, model: String, tip: String) -> Button:
	var b := _picture_button(title, tip, 112, 11, TextureRect.STRETCH_KEEP_ASPECT_CENTERED)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.set_meta("model", model)
	if ui and ui.thumbs:
		_card_set_icon(b, ui.thumbs.get_thumb(model, true))
	return b


func _swatch(tex: Texture2D, title: String, tip: String, grp: ButtonGroup) -> Button:
	var b := _picture_button(title, tip, 84, 10, TextureRect.STRETCH_KEEP_ASPECT_COVERED)
	b.custom_minimum_size.x = 78
	b.button_group = grp
	_card_set_icon(b, tex)
	return b


## A toggle button with a picture filling its upper part and a caption under it. The picture is
## a TextureRect child (Button's own icon will not scale up past the texture's size).
func _picture_button(title: String, tip: String, h: int, font_px: int, stretch: int) -> Button:
	var b := Button.new()
	b.toggle_mode = true
	b.tooltip_text = tip
	b.custom_minimum_size = Vector2(0, h)
	# The chosen card: sunken, with a TURF-pink outline so it reads at a glance.
	var on := UITheme.bevel(Color("3a1a2c"), false, Vector4(4, 4, 4, 4), 2, Color("040508"), UITheme.ACCENT, UITheme.ACCENT)
	b.add_theme_stylebox_override("pressed", on)
	b.add_theme_stylebox_override("hover_pressed", on)
	var v := VBoxContainer.new()
	v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	v.offset_left = 5
	v.offset_top = 5
	v.offset_right = -5
	v.offset_bottom = -4
	v.add_theme_constant_override("separation", 2)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(v)
	var img := TextureRect.new()
	img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	img.stretch_mode = stretch
	img.size_flags_vertical = Control.SIZE_EXPAND_FILL
	img.clip_contents = true
	img.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	img.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(img)
	var l := Label.new()
	l.text = title
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	l.add_theme_font_size_override("font_size", font_px)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(l)
	b.set_meta("img", img)
	return b


func _card_set_icon(b: Button, t: Texture2D) -> void:
	var img = b.get_meta("img", null)
	if img is TextureRect and is_instance_valid(img):
		img.texture = t
	else:
		b.icon = t


func _infill_tex(fin: String) -> Texture2D:
	if _wall_a_img == null:
		var p := BuildKit.kit_dir().path_join("kit_ext_wall_a_d.png")
		if FileAccess.file_exists(p):
			_wall_a_img = Image.load_from_file(p)
	if _wall_a_img == null:
		return null
	var reg: Array = BuildKitExtTex.wall_a_region(fin)
	var r := Rect2i(int(reg[0]) + 4, int(reg[1]) + 4, int(reg[2]) - int(reg[0]) - 8, int(reg[3]) - int(reg[1]) - 8)
	if r.size.x <= 0 or r.size.y <= 0 or r.end.x > _wall_a_img.get_width() or r.end.y > _wall_a_img.get_height():
		return null
	var img := _wall_a_img.get_region(r)
	img.resize(64, 64, Image.INTERPOLATE_BILINEAR)
	return ImageTexture.create_from_image(img)


var _leave_flat_dlg: ConfirmationDialog
var _leave_flat_cb: Callable


## Flat-roof-only extras the current roof has: names to tell the user before a pitched roof hides them.
func _flat_extras_in_use() -> Array:
	var cur: Dictionary = doc.source.get("exterior", {}).get("roof", {}) if doc else {}
	var out := []
	var hatch: Variant = cur.get("hatch", null)
	if (hatch is Dictionary and not (hatch as Dictionary).is_empty()) or (hatch is bool and hatch):
		out.append("the roof hatch")
	if str(cur.get("deck", "")) != "":
		out.append("the roof deck")
	if str(cur.get("rail", "")) != "":
		out.append("the railing")
	var bulkhead: Variant = cur.get("bulkhead", null)
	if (bulkhead is Dictionary and not (bulkhead as Dictionary).is_empty()) or (bulkhead is bool and bulkhead):
		out.append("the stair bulkhead")
	return out


## Ask before a pitched roof hides flat-roof extras. Their settings stay saved and come back on Flat.
func _confirm_leave_flat(shape: String, extras: Array, apply: Callable) -> void:
	if _leave_flat_dlg == null:
		_leave_flat_dlg = ConfirmationDialog.new()
		_leave_flat_dlg.dialog_autowrap = true
		_leave_flat_dlg.min_size = Vector2i(420, 0)
		_leave_flat_dlg.confirmed.connect(func():
			if _leave_flat_cb.is_valid():
				_leave_flat_cb.call())
		_leave_flat_dlg.canceled.connect(func(): refresh_state())
		add_child(_leave_flat_dlg)
	var names := ", ".join(extras.slice(0, -1)) + (" and " if extras.size() > 1 else "") + str(extras[-1])
	_leave_flat_dlg.title = "Switch to a %s roof?" % shape.to_lower()
	var one := extras.size() == 1
	_leave_flat_dlg.dialog_text = "%s %s only on flat roofs, so a %s roof hides %s.\n\nThe settings stay saved: switch back to Flat and %s back." % [
			names[0].to_upper() + names.substr(1), "works" if one else "work", shape.to_lower(),
			"it" if one else "them", "it comes" if one else "they come"]
	_leave_flat_dlg.ok_button_text = "Switch to %s" % shape
	_leave_flat_cb = apply
	_leave_flat_dlg.popup_centered()


## Every rooftop style: [[field, id, label], ...] (v3 roof archetypes, then v4 roof parts).
static func roof_style_specs() -> Array:
	var out := []
	for id in BuildKitArchetypesV3.ARCHETYPES:
		var a: Dictionary = BuildKitArchetypesV3.ARCHETYPES[id]
		if bool(a.get("roof", false)):
			out.append(["arch3", str(id), str(a.label)])
	for id in BuildKitArchetypesV4.PARTS:
		var a: Dictionary = BuildKitArchetypesV4.PARTS[id]
		if bool(a.get("roof", false)):
			out.append(["arch4", str(id), str(a.label)])
	return out


func _sync_roof_styles() -> void:
	if doc == null:
		return
	var roof: Dictionary = doc.source.get("exterior", {}).get("roof", {})
	for k in _roof_style_btns:
		var b: Button = _roof_style_btns[k]
		if is_instance_valid(b):
			b.set_pressed_no_signal(Exterior.style_list(roof.get(str(k).get_slice("|", 0), null)).has(str(k).get_slice("|", 1)))


## Chips for the building styles on the selected walls; the × takes that style off all of them.
func _sync_styles_on() -> void:
	if _styles_on == null or not is_instance_valid(_styles_on) or ui == null:
		return
	for c in _styles_on.get_children():
		c.queue_free()
	var targets: Array = ui.wall_targets()
	var segcfg: Dictionary = doc.source.get("exterior", {}).get("segments", {})
	var seen := {}
	for t in targets:
		var cfg: Dictionary = segcfg.get(str(t.segkey), {})
		for field in ["arch3", "arch4", "arch5"]:
			for id in Exterior.style_list(cfg.get(field, null)):
				seen["%s|%s" % [field, id]] = true
	if seen.is_empty():
		var none := UITheme.label("None yet.", "Caption")
		none.add_theme_color_override("font_color", UITheme.TEXT3)
		_styles_on.add_child(none)
		return
	for k in seen:
		var field := str(k).get_slice("|", 0)
		var id := str(k).get_slice("|", 1)
		var table: Dictionary = BuildKitArchetypesV3.ARCHETYPES if field == "arch3" else (BuildKitArchetypesV4.PARTS if field == "arch4" else BuildKitArchetypesV5.PARTS)
		var b := UITheme.button("%s  ×" % str(table.get(id, {}).get("label", id)), "Small", "Remove it from the selected walls")
		b.pressed.connect(func():
			ui.apply_wall_styles(ui.wall_targets(), [[field, id]], true)
			refresh_state())
		_styles_on.add_child(b)


func _set_roof(fields: Dictionary) -> void:
	if ui and ui.has_method("apply_roof_fields"):
		ui.apply_roof_fields(fields)
	elif ui:
		for k in fields:
			ui.apply_roof_field(k, fields[k])


func _build_roof_view() -> Control:
	var box := UITheme.col(10)
	var decorate := UITheme.button("Decorate roof", "Primary", "Show the roof from above and pick props in the Asset Browser")
	decorate.pressed.connect(func(): ui.decorate_roof())
	box.add_child(decorate)
	box.add_child(_sec("Shape"))
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	for lk in ROOF_LOOKS:
		var kind: String = lk[0]
		var b := _thumb_card(lk[2], BuildKitRoof.preview_model(kind, "ter"), "%s roof: %s" % [lk[2], lk[3]])
		b.pressed.connect(func():
			if kind == "flat":
				_set_roof({"kind": "flat"})
			else:
				var cur: Dictionary = doc.source.get("exterior", {}).get("roof", {}) if doc else {}
				var cm := str(cur.get("mat", "ter"))
				var apply := func(): _set_roof({"kind": kind, "mat": cm if BuildKitRoof.MATS.has(cm) else "ter"})
				var extras := _flat_extras_in_use()
				if str(cur.get("kind", "flat")) == "flat" and not extras.is_empty():
					_confirm_leave_flat(str(lk[2]), extras, apply)
				else:
					apply.call())
		_look_btns.append([b, kind, ""])
		if kind != "flat":
			_pitched_btns[kind] = b
		grid.add_child(b)
	box.add_child(grid)
	if ui and ui.thumbs:
		ui.thumbs.thumb_ready.connect(func(m: String, t: Texture2D):
			if not is_instance_valid(self) or t == null:
				return
			for e in _look_btns:
				var lb: Button = e[0]
				if is_instance_valid(lb) and str(lb.get_meta("model", "")) == m:
					_card_set_icon(lb, t))

	_roof_rect_note = UITheme.label("", "Small")
	_roof_rect_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_roof_rect_note)

	# --- pitched roofs only
	var pb := UITheme.col(8)
	_roof_pitched_box = pb
	pb.add_child(_sec("Material"))
	var mf := _flow(6)
	var mgrp := ButtonGroup.new()
	for rm in ROOF_MATS:
		var code: String = rm[0]
		var tex := ImageTexture.create_from_image(BuildKitRoof.texture_image(code))
		var b := _swatch(tex, rm[1], "Roof material: %s" % rm[1], mgrp)
		b.pressed.connect(func(): _set_roof({"mat": code}))
		_roof_mat_btns[code] = b
		mf.add_child(b)
	pb.add_child(mf)
	pb.add_child(_sec("Eaves"))
	var of := _flow(6)
	var ogrp := ButtonGroup.new()
	for oo in OVERHANG_OPTS:
		var code: String = oo[0]
		var b := _chip_btn(oo[1], oo[2], ogrp)
		b.pressed.connect(func(): _set_roof({"overhang": code}))
		_overhang_btns[code] = b
		of.add_child(b)
	pb.add_child(of)
	var gb := UITheme.col(8)
	_roof_gable_box = gb
	gb.add_child(_sec("Gable ends"))
	var inf := _flow(6)
	var igrp := ButtonGroup.new()
	for gi in GABLE_INFILLS:
		var code: String = gi[0]
		var itex: Texture2D = Icons.tex("copy", 36, UITheme.TEXT2) if code == "match" else _infill_tex(code)
		var itip := "Use the same finish as the walls below (recommended)" if code == "match" else "Wall finish of the triangle under the roof: %s" % gi[1]
		var b := _swatch(itex, gi[1], itip, igrp)
		b.pressed.connect(func(): _set_roof({"infill": code}))
		_roof_infill_btns[code] = b
		inf.add_child(b)
	gb.add_child(inf)
	pb.add_child(gb)
	box.add_child(pb)

	# --- flat roofs only
	var fb := UITheme.col(8)
	_roof_flat_box = fb
	fb.add_child(_sec("Roof edge"))
	var fr := _flow(6)
	var cap_b := UITheme.button("Stone cap", "Small", "Stone cap along the top of the parapet")
	cap_b.pressed.connect(func():
		if ui and ui.has_method("apply_top_parapet_trim"):
			ui.apply_top_parapet_trim("stn"))
	fr.add_child(cap_b)
	var ter_b := UITheme.button("Tile cap", "Small", "Terracotta tile cap along the top of the parapet")
	ter_b.pressed.connect(func():
		if ui and ui.has_method("apply_top_parapet_trim"):
			ui.apply_top_parapet_trim("ter"))
	fr.add_child(ter_b)
	var rp_b := UITheme.button("Taller parapet", "Small", "Turn the raised parapet wall on or off")
	rp_b.pressed.connect(func():
		if ui and ui.has_method("toggle_top_raised_parapet"):
			ui.toggle_top_raised_parapet())
	fr.add_child(rp_b)
	fb.add_child(fr)
	fb.add_child(_sec("Deck"))
	var df := _flow(6)
	var dgrp := ButtonGroup.new()
	for dk in DECK_OPTS:
		var code: String = dk[0]
		var b := _chip_btn(dk[1], "Flat roof deck finish: %s" % dk[1], dgrp)
		b.pressed.connect(func(): _set_roof({"deck": code}))
		_deck_btns[code] = b
		df.add_child(b)
	fb.add_child(df)
	fb.add_child(_sec("Roof life (AC, vents, antennas)"))
	var rl_state := {"ac": false, "vents": false, "antennas": false, "layout": "edge", "density": "std"}
	var apply_life := func() -> void:
		_set_roof({"life": rl_state.duplicate()})
	var rl_chks := _flow(8)
	for lspec in [["ac", "AC units"], ["vents", "Vents"], ["antennas", "Antennas"]]:
		var lk: String = lspec[0]
		var cb := CheckBox.new()
		cb.text = lspec[1]
		cb.toggled.connect(func(on: bool):
			rl_state[lk] = on
			apply_life.call())
		rl_chks.add_child(cb)
	fb.add_child(rl_chks)
	var rl_opts := _flow(6)
	var rl_lgrp := ButtonGroup.new()
	for los in [["edge", "Roof edge"], ["row", "Center row"]]:
		var code: String = los[0]
		var b := _chip_btn(los[1], "Roof life layout: %s" % los[1], rl_lgrp)
		b.button_pressed = (code == "edge")
		b.toggled.connect(func(on: bool):
			if on:
				rl_state["layout"] = code
				apply_life.call())
		rl_opts.add_child(b)
	var rl_dgrp := ButtonGroup.new()
	for dos in [["sparse", "Sparse"], ["std", "Standard"], ["dense", "Dense"]]:
		var code: String = dos[0]
		var b := _chip_btn(dos[1], "Roof life density: %s" % dos[1], rl_dgrp)
		b.button_pressed = (code == "std")
		b.toggled.connect(func(on: bool):
			if on:
				rl_state["density"] = code
				apply_life.call())
		rl_opts.add_child(b)
	fb.add_child(rl_opts)
	fb.add_child(_sec("Skyline crown"))
	var cr_state := {"pergola": false, "billboard": "", "screen": false, "spire": ""}
	var apply_crown := func() -> void:
		_set_roof({"crown": cr_state.duplicate()})
	var cr_chks := _flow(8)
	for cspec in [["pergola", "Pergola"], ["screen", "Mech. screen"]]:
		var ck: String = cspec[0]
		var cb := CheckBox.new()
		cb.text = cspec[1]
		cb.toggled.connect(func(on: bool):
			cr_state[ck] = on
			apply_crown.call())
		cr_chks.add_child(cb)
	var bb_cb := CheckBox.new()
	bb_cb.text = "Neon billboard"
	bb_cb.toggled.connect(func(on: bool):
		cr_state["billboard"] = "pnk" if on else ""
		apply_crown.call())
	cr_chks.add_child(bb_cb)
	var sp_cb := CheckBox.new()
	sp_cb.text = "Deco spire"
	sp_cb.toggled.connect(func(on: bool):
		cr_state["spire"] = "cyn" if on else ""
		apply_crown.call())
	cr_chks.add_child(sp_cb)
	fb.add_child(cr_chks)
	fb.add_child(_sec("Rooftop styles"))
	var rsh := UITheme.label("Click to add or remove. Several fit side by side on a flat roof.", "Caption")
	rsh.add_theme_color_override("font_color", UITheme.TEXT3)
	fb.add_child(rsh)
	var ra_f := _flow(6)
	_roof_style_btns.clear()
	for spec in roof_style_specs():
		var field: String = spec[0]
		var code: String = spec[1]
		var b := _chip_btn(spec[2], "Rooftop: %s. Click to add it, click again to remove it." % spec[2])
		b.pressed.connect(func(): ui.toggle_roof_style(field, code); _sync_roof_styles())
		_roof_style_btns["%s|%s" % [field, code]] = b
		ra_f.add_child(b)
	fb.add_child(ra_f)
	_sync_roof_styles()
	box.add_child(fb)

	box.add_child(_sec("Chimney"))
	var chf := _flow(6)
	var chgrp := ButtonGroup.new()
	for chs in [["", "None"], ["brk", "Brick"], ["stn", "Stone"]]:
		var code: String = chs[0]
		var b := _chip_btn(chs[1], "Roof chimney: %s" % chs[1], chgrp)
		b.pressed.connect(func(): _set_roof({"chimney": code}))
		chf.add_child(b)
	box.add_child(chf)

	# --- advanced, folded away
	var adv_btn := UITheme.button("▸ More options", "Ghost", "Railings, roof hatch, rooftop structures")
	adv_btn.toggle_mode = true
	adv_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	box.add_child(adv_btn)
	var ab := UITheme.col(8)
	_roof_adv_box = ab
	ab.visible = false
	adv_btn.toggled.connect(func(on):
		ab.visible = on
		adv_btn.text = ("▾ More options" if on else "▸ More options"))
	var afl := UITheme.col(8)
	_roof_adv_flat = afl
	afl.add_child(_sec("Railing"))
	var rrf := _flow(6)
	var rrgrp := ButtonGroup.new()
	var none_r := _chip_btn("None", "No railing round the roof", rrgrp)
	none_r.pressed.connect(func(): _set_roof({"rail": ""}))
	_rail_btns[""] = none_r
	rrf.add_child(none_r)
	for rl in RAIL_OPTS:
		var code: String = rl[0]
		var b := _chip_btn(rl[1], "Railing round the roof: %s" % rl[1], rrgrp)
		b.pressed.connect(func(): _set_roof({"rail": code}))
		_rail_btns[code] = b
		rrf.add_child(b)
	afl.add_child(rrf)
	afl.add_child(_sec("Roof hatch · flat roofs only"))
	var hf := _flow(6)
	var h_b := UITheme.button("Place hatch", "Small", "Click the flat roof in 3D to put the access hatch there. Gable, hip and shed roofs hide it; it returns on Flat.")
	_hatch_btn = h_b
	h_b.toggle_mode = true
	h_b.toggled.connect(func(on):
		if on and ed.mode != "3d":
			ui.set_view("3d")
		roof_action = "hatch" if on else "")
	hf.add_child(h_b)
	var rh_b := UITheme.button("Remove hatch", "Small", "Take the roof hatch away")
	rh_b.pressed.connect(func(): _set_roof({"hatch": null}))
	hf.add_child(rh_b)
	afl.add_child(hf)
	afl.add_child(_sec("Rooftop structures"))
	var sf := _flow(6)
	for st in [["kit_bld_rbk", "Stair hut", "Put a stair bulkhead on the roof"],
			["kit_x_wtk", "Water tank", "Put a water tank on the roof"],
			["kit_x_rsf_4", "Sign frame", "Put a 4 m sign frame on the roof"]]:
		var mdl: String = st[0]
		var b := UITheme.button(st[1], "Small", st[2])
		b.pressed.connect(func(): ui.decorate_roof(mdl))
		sf.add_child(b)
	afl.add_child(sf)
	ab.add_child(afl)
	_roof_place_chk = CheckBox.new()
	_roof_place_chk.text = "Place props on the visible roof"
	_roof_place_chk.tooltip_text = "In Outside view, aim at the roof to place props on its surface. Turn this off to place through it."
	_roof_place_chk.toggled.connect(func(on):
		if ui and ui.view3d:
			ui.view3d.allow_roof_place = on)
	ab.add_child(_roof_place_chk)
	box.add_child(ab)
	return box


func _refresh_roof_rect() -> void:
	if doc == null or _look_btns.is_empty():
		return
	var rcheck := Exterior.roof_rects_from_doc(doc)
	var ok := bool(rcheck.get("ok", false))
	var err := str(rcheck.get("err", ""))
	var roof_cfg: Dictionary = doc.source.get("exterior", {}).get("roof", {})
	var kind := str(roof_cfg.get("kind", "flat"))
	if kind == "":
		kind = "flat"
	var cur_mat := str(roof_cfg.get("mat", "ter"))
	if not BuildKitRoof.MATS.has(cur_mat):
		cur_mat = "ter"
	for e in _look_btns:
		var b: Button = e[0]
		var k: String = e[1]
		b.set_pressed_no_signal(k == kind)
		# Preview each shape in the roof's current material.
		var want := BuildKitRoof.preview_model(k, cur_mat)
		var img = b.get_meta("img", null)
		var empty: bool = img is TextureRect and img.texture == null
		if str(b.get_meta("model", "")) != want or empty:
			b.set_meta("model", want)
			_card_set_icon(b, ui.thumbs.get_thumb(want, true) if ui and ui.thumbs else null)
		if k != "flat":
			b.disabled = not ok
			if not ok:
				b.tooltip_text = err
	if _roof_rect_note:
		var rr: Array[Rect2] = []
		for r in rcheck.get("rects", []):
			rr.append(r)
		var wings: int = Exterior.merge_roof_wings(rr).size() if ok else 0
		if not ok:
			_roof_rect_note.text = err
			_roof_rect_note.visible = true
		elif wings > 1 and kind != "flat":
			_roof_rect_note.text = "This footprint gets %d roof wings that meet in valleys." % wings
			_roof_rect_note.visible = true
		else:
			_roof_rect_note.text = ""
			_roof_rect_note.visible = false
	var pitched := kind != "flat"
	if _roof_pitched_box:
		_roof_pitched_box.visible = pitched
	if _roof_gable_box:
		_roof_gable_box.visible = kind == "gable" or kind == "shed"
	if _roof_flat_box:
		_roof_flat_box.visible = not pitched
	if _roof_adv_flat:
		_roof_adv_flat.visible = not pitched
	var cur_deck := str(roof_cfg.get("deck", ""))
	for k in _deck_btns:
		(_deck_btns[k] as Button).set_pressed_no_signal(k == cur_deck)
	var cur_rail := str(roof_cfg.get("rail", ""))
	for k in _rail_btns:
		(_rail_btns[k] as Button).set_pressed_no_signal(k == cur_rail)
	for k in _roof_mat_btns:
		(_roof_mat_btns[k] as Button).set_pressed_no_signal(k == cur_mat)
	var cur_inf := str(roof_cfg.get("infill", "match"))
	for k in _roof_infill_btns:
		(_roof_infill_btns[k] as Button).set_pressed_no_signal(k == cur_inf)
	var cur_ov := str(roof_cfg.get("overhang", "2"))
	for k in _overhang_btns:
		(_overhang_btns[k] as Button).set_pressed_no_signal(k == cur_ov)


# ---------------------------------------------------------------- Tool 7: Signs
func _build_signs_view() -> Control:
	var box := UITheme.col(10)
	box.add_child(_sec("Sign Text"))
	_sign_text_edit = LineEdit.new()
	_sign_text_edit.text = sign_text
	_sign_text_edit.placeholder_text = "Enter sign text…"
	_sign_text_edit.tooltip_text = "Letters, numbers, and & ' - . ! ? $ #"
	_sign_text_edit.text_changed.connect(func(t): sign_text = t)
	# Field arrives pre-filled with "CLUB": select all on focus so typing replaces it.
	_sign_text_edit.focus_entered.connect(func(): _sign_text_edit.select_all.call_deferred())
	box.add_child(_sign_text_edit)

	# Font and Style share one row to keep the Place button inside 720p.
	var ff := _flow(6)
	var fgrp := ButtonGroup.new()
	for fk in ["d", "b"]:
		var lbl := "Deco" if fk == "d" else "Bold Sans"
		var b := _chip_btn(lbl, "Sign typeface: %s" % lbl, fgrp)
		b.button_pressed = (fk == sign_font)
		b.toggled.connect(func(on):
			if on:
				sign_font = fk)
		_sign_font_btns[fk] = b
		ff.add_child(b)

	var sf := _flow(6)
	var sgrp := ButtonGroup.new()
	for st in [["neo", "Neon"], ["chn", "Channel"], ["pnt", "Painted"]]:
		var code: String = st[0]
		var b := _chip_btn(st[1], "Letter style: %s" % st[1], sgrp)
		b.button_pressed = (code == sign_style)
		b.toggled.connect(func(on):
			if on:
				sign_style = code
				if code == "neo":
					sign_glows_night = true
					if _sign_glow_chk:
						_sign_glow_chk.set_pressed_no_signal(true)
				_rebuild_sign_style_options())
		_sign_style_btns[code] = b
		sf.add_child(b)
	var fsrow := UITheme.row(10)
	var fcol := UITheme.col(4)
	fcol.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fcol.add_child(_sec("Font"))
	fcol.add_child(ff)
	var stycol := UITheme.col(4)
	stycol.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stycol.add_child(_sec("Style"))
	stycol.add_child(sf)
	fsrow.add_child(fcol)
	fsrow.add_child(stycol)
	box.add_child(fsrow)

	_sign_color_row = _flow(6)
	_sign_size_row = _flow(6)
	# Colour and Letter Height share one row as well.
	var csrow := UITheme.row(10)
	var ccol := UITheme.col(4)
	ccol.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ccol.add_child(_sec("Colour"))
	ccol.add_child(_sign_color_row)
	var hcol := UITheme.col(4)
	hcol.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hcol.add_child(_sec("Letter height"))
	hcol.add_child(_sign_size_row)
	csrow.add_child(ccol)
	csrow.add_child(hcol)
	box.add_child(csrow)

	_sign_bb_chk = CheckBox.new()
	_sign_bb_chk.text = "Backboard"
	_sign_bb_chk.tooltip_text = "Mount letters on a solid rectangular sign backboard"
	_sign_bb_chk.toggled.connect(func(on): sign_backboard = on)

	_sign_glow_chk = CheckBox.new()
	_sign_glow_chk.text = "Glows at night"
	_sign_glow_chk.button_pressed = sign_glows_night
	_sign_glow_chk.tooltip_text = "Illuminate sign letters/neon at night in-game"
	_sign_glow_chk.toggled.connect(func(on): sign_glows_night = on)
	# Backboard, its colours and the night glow share one wrapping row (720p fit).
	var bb := _flow(8)
	var bbgrp := ButtonGroup.new()
	bb.add_child(_sign_bb_chk)
	for bc in BuildKitLetters.BACKBOARD_COLORS:
		var col: Color = BuildKitLetters.SIGN_COLORS.get("sb_" + bc, Color.BLACK)
		var b := _color_chip(col, "", "Backboard colour: %s" % BB_COLOR_NAMES.get(bc, bc), bbgrp)
		b.button_pressed = (bc == sign_bb_color)
		b.toggled.connect(func(on):
			if on:
				sign_bb_color = bc)
		_sign_bb_col_btns[bc] = b
		bb.add_child(b)
	bb.add_child(_sign_glow_chk)
	box.add_child(bb)

	_sign_place_btn = UITheme.button("Place on wall / roof frame", "Primary", "Click a wall face or rooftop sign frame in 3D to place this sign")
	_sign_place_btn.toggle_mode = true
	_sign_place_btn.toggled.connect(func(on):
		if on and ed.mode != "3d":
			ui.set_view("3d")
		sign_placing = on
		if _sign_hint:
			_sign_hint.visible = on
		if on:
			_scroll_to_control(_sign_place_btn)
			_arm_click_proxy())
	box.add_child(_sign_place_btn)
	_sign_hint = UITheme.label("Click a wall or rooftop sign frame in 3D · Esc to cancel", "Caption")
	_sign_hint.add_theme_color_override("font_color", UITheme.WARN)
	_sign_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_sign_hint.visible = false
	box.add_child(_sign_hint)

	_sign_update_btn = UITheme.button("Update selected sign", "", "Rebuild the selected sign group with the current text & style")
	_sign_update_btn.disabled = true
	_sign_update_btn.pressed.connect(func():
		if ui and ui.has_method("update_selected_sign"):
			ui.update_selected_sign())
	var ub_row := UITheme.row(6)
	ub_row.add_child(_sign_update_btn)
	var br := UITheme.button("Browse stock signs", "Small", "Browse stock signs in the Asset Browser")
	br.pressed.connect(func():
		if ui and ui.has_method("browse_stock_signs"):
			ui.browse_stock_signs())
	ub_row.add_child(br)
	box.add_child(ub_row)

	_rebuild_sign_style_options()
	return box


func _rebuild_sign_style_options() -> void:
	if _sign_color_row == null or _sign_size_row == null:
		return
	for c in _sign_color_row.get_children():
		c.queue_free()
	for c in _sign_size_row.get_children():
		c.queue_free()
	var spec := {}
	for s in BuildKitLetters.STYLE_SPECS:
		if s["style"] == sign_style:
			spec = s
			break
	if spec.is_empty():
		return
	var cols: Array = spec["colors"]
	if not cols.has(sign_color):
		sign_color = str(cols[0])
	var cgrp := ButtonGroup.new()
	for cc in cols:
		var ccode := str(cc)
		var col: Color = BuildKitLetters.SIGN_COLORS.get("%s_%s" % [sign_style, ccode], Color.WHITE)
		var cname: String = "Gold" if sign_style == "pnt" and ccode == "g" else str(SIGN_COLOR_NAMES.get(ccode, ccode))
		var b := _color_chip(col, "", "Sign colour: %s" % cname, cgrp)
		b.button_pressed = (ccode == sign_color)
		b.toggled.connect(func(on):
			if on:
				sign_color = ccode)
		_sign_color_row.add_child(b)
	var sizes: Array = spec["sizes"]
	var valid_sz := false
	for sz in sizes:
		if sz[0] == sign_size:
			valid_sz = true
	if not valid_sz:
		sign_size = str(sizes[0][0])
	var cur_m := 0.6
	for sz in sizes:
		if str(sz[0]) == sign_size:
			cur_m = float(sz[1])
	var hf = NumField.make("H", Color("9aa1ad"), 1, 0.1, "Letter height in metres")
	hf.min_value = 0.1
	hf.max_value = 2.0
	hf.suffix = " m"
	hf.set_value(cur_m)
	hf.committed.connect(func(v):
		var best := str(sizes[0][0])
		var bd := 1e9
		for sz in sizes:
			var d := absf(float(sz[1]) - v)
			if d < bd:
				bd = d
				best = str(sz[0])
		sign_size = best)
	_sign_size_row.add_child(hf)


func load_sign_meta(meta: Dictionary, gid: String) -> void:
	sign_edit_group = gid
	sign_text = str(meta.get("text", "CLUB"))
	sign_font = str(meta.get("font", "d"))
	sign_style = str(meta.get("style", "neo"))
	sign_size = str(meta.get("size", "6"))
	sign_color = str(meta.get("color", "p"))
	sign_backboard = bool(meta.get("backboard", false))
	sign_bb_color = str(meta.get("bb_color", "blk"))
	sign_glows_night = bool(meta.get("glows_night", sign_style == "neo"))
	if _sign_text_edit:
		_sign_text_edit.text = sign_text
	if _sign_font_btns.has(sign_font):
		(_sign_font_btns[sign_font] as Button).set_pressed_no_signal(true)
	if _sign_style_btns.has(sign_style):
		(_sign_style_btns[sign_style] as Button).set_pressed_no_signal(true)
	_rebuild_sign_style_options()
	if _sign_bb_chk:
		_sign_bb_chk.set_pressed_no_signal(sign_backboard)
	if _sign_bb_col_btns.has(sign_bb_color):
		(_sign_bb_col_btns[sign_bb_color] as Button).set_pressed_no_signal(true)
	if _sign_glow_chk:
		_sign_glow_chk.set_pressed_no_signal(sign_glows_night)
	if _sign_update_btn:
		_sign_update_btn.disabled = (sign_edit_group == "")


func _refresh_sign_selection() -> void:
	if _sign_update_btn == null or ed == null:
		return
	var gid := ""
	for i in ed.sel:
		var g := ed.group_of(i)
		if g.begins_with("sign_"):
			gid = g
			break
	sign_edit_group = gid
	_sign_update_btn.disabled = (gid == "")
	if _sign_place_btn:
		_sign_place_btn.set_pressed_no_signal(sign_placing)


## Wrap the viewport click callback (without touching editor_ui.gd) so a click
## that misses every wall while a sign is armed says so instead of swallowing it.
func _arm_click_proxy() -> void:
	if ui == null or ui.view3d == null:
		return
	if not _click_proxy_cb.is_valid():
		_click_proxy_cb = Callable(self, "_ext_click_proxy")
	var cur: Callable = ui.view3d.ext_click_cb
	if cur.is_valid() and cur != _click_proxy_cb:
		_click_inner = cur
		ui.view3d.ext_click_cb = _click_proxy_cb


func _ext_click_proxy(pos: Vector2, mb: InputEventMouseButton) -> bool:
	var handled: bool = _click_inner.call(pos, mb) if _click_inner.is_valid() else false
	# A successful placement disarms via cancel_placement(); still armed = missed.
	if handled and sign_placing and ui:
		ui.toast("Click on a wall (or a rooftop sign frame) to place the sign · Esc to cancel", "warn", 2600)
	return handled
