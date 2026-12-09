## Asset browser: every model (customs, favourites, the exported game models), by category, with thumbnails.
## Click a tile to start placing copies, or drag one into the view to place it once.
## Shift+click or "Replace selected" swaps the selection's model. Right-click favourites it.
class_name LibraryPanel
extends VBoxContainer

var ui                       # EditorUI
var ed: Editor
var doc: RoomDoc
const QUICK_FILTERS := ["All", "Building Pieces", "Building Styles", "Finishes", "Windows", "Doors", "Trims", "Interior", "Lights", "Outside", "Utilities", "Signs", "Letters", "Architecture", "Surfaces", "Awnings", "Decals", "MoreProps"]
const QUICK_LABELS := {
	"All": "All assets",
	"MoreProps": "More props",
	"Finishes": "Wall finishes",
	"Architecture": "Architecture & structure",
	"Building Pieces": "Game building pieces",
	"Building Styles": "Building styles",
	"Surfaces": "Wallpapers & ceilings",
	"Outside": "Outdoor & street",
	"Utilities": "Electrical & utilities",
	"Interior": "Interior & furniture",
	"Decals": "Decals & stripes",
	"Letters": "Sign letters",
}
const TILE_SIZES := [Vector2i.ZERO, Vector2i(64, 44), Vector2i(96, 63), Vector2i(132, 88), Vector2i(176, 116)]
const TREE_W_MIN := 120      # the category tree's width: drag the divider between 120 and 480 px
const TREE_W_MAX := 480
const TREE_W_DEFAULT := 220
const FACADE_FILTERS :=["Building Styles", "Finishes", "Windows", "Doors", "Trims"]
## Full-wall openings: [code, label, preview model]. Each takes a whole wall piece.
const STYLE_OPENINGS := [["shp", "Storefront", "kit_bld_mf44d_w"], ["ctw", "Curtain wall", "kit_bld_cw4_4_g"],
		["whs", "Warehouse bay", "kit_bld_whr_4_c"], ["diner", "Neon diner", "kit_bld_dn_wn_4_4"], ["brut", "Brutalist grid", "kit_bld_br_wf_4_4"],
		["loft", "Factory loft", "kit_bld_lf_wn_4_4"], ["cafe", "Street cafe", "kit_bld_cf_aw_4_rws"], ["trop", "Timber louvers", "kit_bld_tr_lv_4_4"]]
static var _light_set: Dictionary = {}
static var _light_loaded: bool = false

var thumbs: ThumbCache
var models_all: Array = []
var _cat_cache := {}        # model -> category (model ids never change category within a room)
var _facade_parts := {}
const GameMeshSearch := preload("res://app/game_mesh_search.gd")
var _archive_search: ConfirmationDialog
var _archive_button: Button
var _building_pieces: Dictionary[String, String] = {}
var cat := "All"
var quick_filter := "All"
var pick_cb: Callable        # the generator is asking for a model
var _filter: LineEdit
var _scope_btn: Button
var search_category_only := false
var _zoom_slider: HSlider
var _hint: RichTextLabel
var _grid: LibGrid
var _asset_zoom := 2
var _row_of := {}
var _thumb_row := {}        # preview model -> grid row, for style cards whose id is not a model
var _check := 0.0
var _tree: Tree
var _split: HSplitContainer
var _tree_w := TREE_W_DEFAULT
var group := ""              # sub-group path inside the quick filter ("Seating/Chairs"), "" for all of it
var _group_cache := {}       # "q|model" -> group path
var _orphans := {}           # models no other top category takes ("Everything else")
var _tree_items := {}        # "kind|q|group" -> TreeItem
var _overflow: MenuButton
var _sets_menu: PopupMenu
var _recent_on := false
var _file: FileDialog
var _cube: Texture2D
var picked := ""             # the model a click picked (click-to-place / Replace selected)
var _replace_btn: Button
var _place_btn: Button
var _keep_btn: Button
var _pick_bar: HBoxContainer
var _sets: OptionButton
var _save_set: Button
var _place_set: Button


class LibGrid extends ItemList:
	var panel: LibraryPanel
	var _pressed_model := ""

	func _model_at(at: Vector2) -> String:
		var index := get_item_at_position(at, true)
		if index < 0 or is_item_disabled(index):
			return ""
		return str(get_item_metadata(index))

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed and event.ctrl_pressed:
			if event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
				panel._zoom_assets(1 if event.button_index == MOUSE_BUTTON_WHEEL_UP else -1)
				accept_event()
				return
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			var model := _model_at(event.position)
			if event.pressed:
				_pressed_model = model
			else:
				var clicked := _pressed_model != "" and _pressed_model == model
				_pressed_model = ""
				if clicked:
					panel._activate_model.call_deferred(model, event.shift_pressed)
		elif event is InputEventKey and event.pressed and not event.echo and (
				event.keycode in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE]):
			var selected := get_selected_items()
			if not selected.is_empty() and not is_item_disabled(selected[0]):
				panel._activate_model(str(get_item_metadata(selected[0])), event.shift_pressed)
				accept_event()

	func _get_drag_data(at: Vector2) -> Variant:
		if panel.pick_cb.is_valid():
			return null
		var m := _model_at(at)
		if m.is_empty():
			return null
		if not panel.ui.prepare_asset_placement():
			return null
		_pressed_model = ""
		var preview := TextureRect.new()
		preview.texture = get_item_icon(get_item_at_position(at, true))
		preview.custom_minimum_size = Vector2(84, 63)
		preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_drag_preview(preview)
		if panel._facade_parts.has(m):
			if panel.ed.mode != "3d":
				panel.ui.set_view("3d")
			return {"facade_part": panel._facade_parts[m]}
		return {"model": m, "place_only": panel.quick_filter == "Building Pieces"}


func setup(owner_ui, editor: Editor, cache: ThumbCache) -> void:
	hook_loader.call_deferred()
	ui = owner_ui
	ed = editor
	doc = ed.doc
	_cat_cache.clear()
	thumbs = cache
	add_theme_constant_override("separation", 8)
	_filter = LineEdit.new()
	_filter.placeholder_text = "Search assets"
	_filter.clear_button_enabled = true
	_filter.custom_minimum_size = Vector2(190, 30)
	_filter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_filter.text_changed.connect(func(_t): render())
	_filter.gui_input.connect(_filter_input)
	# Search covers the whole library unless you ask for the current category only.
	search_category_only = bool(doc.editor_settings.get("search_category_only", false))
	_scope_btn = UITheme.button("This category only", "Ghost", "Search only the current category. Off: search the whole library.")
	_scope_btn.toggle_mode = true
	_scope_btn.focus_mode = Control.FOCUS_NONE
	_scope_btn.custom_minimum_size.y = 30
	_scope_btn.set_pressed_no_signal(search_category_only)
	_scope_btn.visible = false
	_scope_btn.toggled.connect(func(on: bool):
		search_category_only = on
		doc.editor_settings["search_category_only"] = on
		render())
	_overflow = MenuButton.new()
	_overflow.text = "···"
	_overflow.tooltip_text = "Import, recent models and furnishing sets"
	_overflow.focus_mode = Control.FOCUS_NONE
	_overflow.custom_minimum_size = Vector2(36, 30)
	var pop := _overflow.get_popup()
	pop.add_item("Load more game props…", 4)
	pop.add_item("Search game archive…", 3)
	pop.add_item("Import .glb…", 0)
	pop.add_check_item("Recent", 1)
	if doc.kind == "building":
		pop.add_item("Paint stripe", 2)
	pop.add_separator()
	_sets_menu = PopupMenu.new()
	_sets_menu.name = "SetsMenu"
	pop.add_child(_sets_menu)
	pop.add_submenu_item("Sets & assemblies", "SetsMenu")
	pop.id_pressed.connect(_on_overflow_id)
	pop.about_to_popup.connect(func(): pop.set_item_checked(1, _recent_on))
	_sets_menu.id_pressed.connect(_on_set_menu_id)

	# category tree | grid, with a draggable divider; the tree's width is remembered per room
	var content := HSplitContainer.new()
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.drag_area_margin_begin = 4
	content.drag_area_margin_end = 4
	# The split clamps its offset whenever the drawer is laid out small (closed, animating), so the chosen
	# width lives in _tree_w and is put back on every resize; dragging the divider changes _tree_w.
	_split = content
	_tree_w = clampi(int(doc.editor_settings.get("asset_tree_width", TREE_W_DEFAULT)), TREE_W_MIN, TREE_W_MAX)
	content.resized.connect(_apply_tree_width)
	content.dragged.connect(func(offset: int):
		_tree_w = clampi(offset, TREE_W_MIN, TREE_W_MAX)
		doc.editor_settings["asset_tree_width"] = _tree_w)
	content.drag_ended.connect(func():
		_apply_tree_width()
		doc.save_editor_settings())
	add_child(content)

	# ---- left: category tree (top categories, their groups and sub-groups, each with a count)
	var left := UITheme.col(4)
	_tree = Tree.new()
	_tree.columns = 2
	_tree.hide_root = true
	_tree.select_mode = Tree.SELECT_ROW
	_tree.focus_mode = Control.FOCUS_NONE
	_tree.scroll_horizontal_enabled = false
	_tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_tree.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tree.set_column_expand(0, true)
	_tree.set_column_expand(1, false)
	_tree.set_column_custom_minimum_width(1, 44)
	_tree.set_column_clip_content(0, true)
	_tree.add_theme_font_size_override("font_size", 12)
	_tree.add_theme_constant_override("v_separation", 3)
	_tree.add_theme_constant_override("item_margin", 12)
	_tree.add_theme_constant_override("draw_guides", 0)
	_tree.add_theme_constant_override("draw_relationship_lines", 0)
	_tree.add_theme_stylebox_override("panel", UITheme.box(Color(0, 0, 0, 0), Color.TRANSPARENT, 0, Vector4(0, 0, 0, 0)))
	_tree.add_theme_stylebox_override("focus", UITheme.box(Color(0, 0, 0, 0), Color.TRANSPARENT, 0, Vector4(0, 0, 0, 0)))
	_tree.add_theme_stylebox_override("selected", UITheme.box(UITheme.ACCENT_SOFT, Color.TRANSPARENT, 4, Vector4(0, 0, 0, 0)))
	_tree.add_theme_stylebox_override("selected_focus", UITheme.box(UITheme.ACCENT_SOFT, Color.TRANSPARENT, 4, Vector4(0, 0, 0, 0)))
	_tree.add_theme_stylebox_override("hovered", UITheme.box(Color(1, 1, 1, 0.05), Color.TRANSPARENT, 4, Vector4(0, 0, 0, 0)))
	_tree.item_selected.connect(_on_tree_selected)
	_tree.item_activated.connect(func():
		var it := _tree.get_selected()
		if it and it.get_child_count() > 0:
			it.collapsed = not it.collapsed)
	left.add_child(_tree)
	# Furnishing-set state holders: their actions live in the overflow menu.
	_sets = OptionButton.new()
	_sets.item_selected.connect(func(_index): _place_set.disabled = _sets.selected <= 0)
	_place_set = UITheme.button("Place set", "Small", "Preview and place the chosen set or assembly")
	_place_set.pressed.connect(_start_set)
	_save_set = UITheme.button("Save set…", "Small", "Save the selected props as a set or building assembly for every scene. The last selected prop is its anchor. Placed copies stay separate, editable props.")
	_save_set.pressed.connect(_capture_set)
	_render_sets()
	var leftm := UITheme.margin(left, 8, 6, 4, 6)
	leftm.custom_minimum_size.x = TREE_W_MIN
	leftm.size_flags_horizontal = Control.SIZE_FILL   # not expand: the divider sets its width
	leftm.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_child(leftm)

	# ---- right: hint, pick bar, grid (the search field lives in the drawer header)
	var results := UITheme.col(3)
	results.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hint = UITheme.note("")
	_archive_button = UITheme.button("Search game archive…", "Small", "Find and load original meshes beyond the local cache", "search")
	_archive_button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_archive_button.pressed.connect(_open_archive_search)
	_archive_button.visible = false
	var hint_row := UITheme.row(8)
	_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint_row.add_child(_hint)
	hint_row.add_child(_archive_button)
	results.add_child(UITheme.margin(hint_row, 6, 2, 6, 0))
	_pick_bar = UITheme.row(6)
	_place_btn = UITheme.button("Place", "Primary", "Place it in the view: one click, one prop (Keep placing for copies). R or the wheel turns the preview. Esc cancels.")
	_place_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_place_btn.custom_minimum_size.y = 30
	_place_btn.pressed.connect(func(): _start_place(picked))
	_pick_bar.add_child(_place_btn)
	ed.keep_placing = bool(doc.editor_settings.get("keep_placing", false))
	_keep_btn = UITheme.button("Keep placing", "", "On: each click places another copy until you press Esc or right-click.\nOff: one click places one (Shift+click still repeats).")
	_keep_btn.toggle_mode = true
	_keep_btn.focus_mode = Control.FOCUS_NONE
	_keep_btn.custom_minimum_size.y = 30
	_keep_btn.set_pressed_no_signal(ed.keep_placing)
	_keep_btn.toggled.connect(func(on: bool):
		ed.keep_placing = on
		doc.editor_settings["keep_placing"] = on
		update_state())
	_pick_bar.add_child(_keep_btn)
	_replace_btn =UITheme.button("Replace selected", "", "Swap the selected props to this model (Shift+click a tile does the same)")
	_replace_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_replace_btn.custom_minimum_size.y = 30
	_replace_btn.pressed.connect(func(): replace_selected())
	_pick_bar.add_child(_replace_btn)
	results.add_child(UITheme.margin(_pick_bar, 6, 0, 6, 0))
	_grid = LibGrid.new()
	_grid.panel = self
	_grid.max_columns = 0
	_grid.same_column_width = true
	_asset_zoom = clampi(int(doc.editor_settings.get("asset_zoom", _asset_zoom)), 0, TILE_SIZES.size() - 1)
	_apply_asset_zoom()
	_zoom_slider = HSlider.new()
	_zoom_slider.min_value = 0
	_zoom_slider.max_value = TILE_SIZES.size() - 1
	_zoom_slider.step = 1
	_zoom_slider.value = _asset_zoom
	_zoom_slider.custom_minimum_size = Vector2(90, 30)
	_zoom_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_zoom_slider.focus_mode = Control.FOCUS_NONE
	_zoom_slider.tooltip_text = "Thumbnail size"
	_zoom_slider.value_changed.connect(func(v): _zoom_assets(int(v) - _asset_zoom))
	_grid.tooltip_text = "Ctrl+scroll changes thumbnail size. Scroll down to switch to a list."
	_grid.add_theme_font_size_override("font_size", 11)
	_grid.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_grid.allow_rmb_select = true
	_grid.select_mode = ItemList.SELECT_SINGLE
	_grid.item_clicked.connect(_clicked)
	_grid.add_theme_constant_override("h_separation", 6)
	_grid.add_theme_constant_override("v_separation", 6)
	var gm := UITheme.margin(_grid, 12, 0, 8, 12)
	gm.size_flags_vertical = Control.SIZE_EXPAND_FILL
	gm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	results.add_child(gm)
	content.add_child(results)
	thumbs.thumb_ready.connect(_on_thumb)
	ed.selection_changed.connect(update_state)
	ed.recent_models_changed.connect(func():
		if cat == "Recent":
			render())
	_cube = _make_cube()
	_build_facade_catalog()
	_build_models()
	cat = "All"
	render_cats()


## Controls the drawer header hosts: the search field and the overflow menu.
func header_controls() -> Array:
	return [_filter, _scope_btn, _zoom_slider, _overflow] if _zoom_slider else [_filter, _scope_btn, _overflow]


## True while a search should ignore the current category (the default).
func _search_wide() -> bool:
	return not _filter.text.strip_edges().is_empty() and not search_category_only and not pick_cb.is_valid()


func _set_recent(on: bool) -> void:
	_recent_on = on
	if on:
		_select_tree("special", "All", "Recent")
		return
	_select_tree("top", "All", "")


## The tree's selection -> quick filter, collection (Favourites/Custom/Recent) and sub-group.
func _on_tree_selected() -> void:
	var it := _tree.get_selected()
	if it == null:
		return
	var meta: Dictionary = it.get_metadata(0)
	# keep only the chosen branch open, so the tree never sprawls
	var open := {}
	var p := it
	while p:
		open[p] = true
		p = p.get_parent()
	for other in _tree_items.values():
		if other.get_child_count() > 0:
			other.collapsed = not open.has(other)
	quick_filter = str(meta.q)
	if str(meta.kind) == "special":
		cat = str(meta.g)
		group = ""
		_recent_on = cat == "Recent"
		if _recent_on:
			_filter.clear()
	else:
		cat = "All"
		group = str(meta.g)
		_recent_on = false
	render()


func _select_tree(kind: String, q: String, g: String) -> void:
	var it: TreeItem = _tree_items.get("%s|%s|%s" % [kind, q, g])
	if it == null:
		it = _tree_items.get("top|%s|" % q)
	if it == null:
		return
	var p := it.get_parent()
	while p:
		p.collapsed = false
		p = p.get_parent()
	it.select(0)
	_tree.scroll_to_item(it)
	_on_tree_selected()


func _group_of(m: String, q: String) -> String:
	var k := q + "|" + m
	if not _group_cache.has(k):
		_group_cache[k] = AssetGroups.path_of(q, m, _cat_of(m), doc.label_of(m))
	return _group_cache[k]


func _in_group(m: String) -> bool:
	if group == "":
		return true
	var g := _group_of(m, quick_filter)
	return g == group or g.begins_with(group + "/")


func _on_overflow_id(id: int) -> void:
	match id:
		0:
			_ask_import()
		1:
			_set_recent(not _recent_on)
		2:
			ui.begin_paint_stripe()
		3:
			_open_archive_search()
		4:
			_open_load_chooser()


var _chooser: LoadChooser
var _incoming := {}       # props the bulk loader finished, not yet in the list
var _incoming_wait := 0.0


func _open_load_chooser() -> void:
	var game := ModelLoad.saved_game()
	if game == "":
		ui._set_status_hint("Point T.U.R.F. at your game folder on the home screen first.")
		return
	if _chooser == null:
		_chooser = LoadChooser.new()
		add_child(_chooser)
		_chooser.chosen.connect(func(groups: Array, full: bool):
			var ld := PropLoader.get_or_make(get_tree())
			var err := ld.start(game, groups, full)
			if err != "":
				ui._set_status_hint(err)
			hook_loader())
	_chooser.open()


## New props show up in the list while the bulk loader runs (a batch every few seconds).
func hook_loader() -> void:
	var ld := PropLoader.current()
	if ld and not ld.models_added.is_connected(_on_props_added):
		ld.models_added.connect(_on_props_added)


func _on_props_added(added: Dictionary) -> void:
	_incoming.merge(added, true)


func _take_incoming() -> void:
	var root := ModelLoad.props_root()
	for m in _incoming:
		if not doc.model_index.has(m):
			doc.model_index[m] = _incoming[m]
			doc.shared_from[m] = root
	_incoming.clear()
	_build_models()
	render_cats()


func _open_archive_search() -> void:
	if _archive_search == null:
		_archive_search = GameMeshSearch.new()
		_archive_search.mesh_loaded.connect(_on_archive_mesh_loaded)
		add_child(_archive_search)
	_archive_search.show_search()


func refresh_game_library() -> void:
	doc._scan_models()
	_build_models()
	render_cats()


func _on_archive_mesh_loaded(model: String, path: String) -> void:
	var root := ModelLoad.game_mesh_root()
	doc.model_index[model] = path
	doc.shared_from[model] = root
	if ed.models.templates.has(model) and ed.models.templates[model] == null:
		ed.models.forget(model)
	_build_models()
	render_cats()
	_start_place(model)


func _rebuild_sets_menu() -> void:
	if _sets_menu == null:
		return
	_sets_menu.clear()
	for i in range(1, _sets.item_count):
		_sets_menu.add_item(str(_sets.get_item_metadata(i)), 100 + i)
	_sets_menu.add_separator()
	_sets_menu.add_item("Save selection as set…", 999)


func _on_set_menu_id(id: int) -> void:
	if id == 999:
		_capture_set()
		return
	var idx := id - 100
	if idx >= 1 and idx < _sets.item_count:
		_sets.select(idx)
		_place_set.disabled = false
		_start_set()


func _apply_tree_width() -> void:
	if _split == null or _split.size.x < TREE_W_MIN + 200:
		return
	var want := mini(_tree_w, int(_split.size.x) - 200)   # 4.7: the offset is the first pane's width
	if _split.split_offset != want:
		_split.set_deferred("split_offset", want)


## Rebuild the category tree: specials (Favourites, Recent, Custom), then each top category with its
## groups and sub-groups ("More" last), each row with its count. Keeps the current selection.
func _build_tree() -> void:
	var keep_kind := "special" if cat in ["Favourites", "Custom", "Recent"] else "top"
	var keep_g := cat if keep_kind == "special" else group
	_orphans.clear()
	var model_tops: Array = QUICK_FILTERS.filter(func(q): return not (q in FACADE_FILTERS) and q != "All" and q != "MoreProps")
	for m in models_all:
		var taken := false
		for q in model_tops:
			if _matches_quick(m, q):
				taken = true
				break
		if not taken:
			_orphans[m] = true
	var counts := {}
	var paths := {}          # q -> {path: true}
	var favs := 0
	var custom := 0
	for m in models_all:
		if doc.is_fav(m):
			favs += 1
		if doc.customs.has(m):
			custom += 1
		for q in QUICK_FILTERS:
			if q in FACADE_FILTERS or not _matches_quick(m, q):
				continue
			counts[q] = counts.get(q, 0) + 1
			var g := _group_of(m, q)
			if g == "":
				continue
			if not paths.has(q):
				paths[q] = {}
			var parts := g.split("/")
			var acc := ""
			for part in parts:
				acc = part if acc == "" else acc + "/" + part
				counts[q + "|" + acc] = counts.get(q + "|" + acc, 0) + 1
				paths[q][acc] = true
	for m in _facade_parts:
		var fq := str(_facade_parts[m].category)
		counts[fq] = counts.get(fq, 0) + 1
		var fg := str(_facade_parts[m].get("group", ""))
		if fg != "":
			if not paths.has(fq):
				paths[fq] = {}
			var acc_f := ""
			for part_name in fg.split("/"):
				acc_f = part_name if acc_f == "" else acc_f + "/" + part_name
				counts[fq + "|" + acc_f] = counts.get(fq + "|" + acc_f, 0) + 1
				paths[fq][acc_f] = true
	var pieces := {}
	for part_group in _building_pieces.values():
		pieces[part_group] = true
		var count_key := "Building Pieces|%s" % part_group
		counts[count_key] = counts.get(count_key, 0) + 1
	paths["Building Pieces"] = pieces
	counts["Building Pieces"] = _building_pieces.size()

	_tree.clear()
	_tree_items.clear()
	var root := _tree.create_item()
	_tree_row(root, "★  Favourites", favs, "special", "All", "Favourites")
	_tree_row(root, "Recently placed", -1, "special", "All", "Recent")
	if custom > 0:
		_tree_row(root, "Custom models", custom, "special", "All", "Custom")
	for q in QUICK_FILTERS:
		if doc.kind != "building" and q in FACADE_FILTERS:
			continue
		var n: int = counts.get(q, 0)
		if n == 0 and q not in ["All", "Building Pieces"]:
			continue
		var top := _tree_row(root, str(QUICK_LABELS.get(q, q)), n, "top", q, "")
		top.set_custom_font_size(0, 13)
		if not paths.has(q):
			continue
		var list: Array = paths[q].keys()
		list.sort_custom(func(a, b):
			var la := (a as String).get_slice("/", (a as String).count("/"))
			var lb := (b as String).get_slice("/", (b as String).count("/"))
			if a.count("/") == b.count("/") and (la == AssetGroups.MORE) != (lb == AssetGroups.MORE):
				return lb == AssetGroups.MORE
			return (a as String).naturalnocasecmp_to(b) < 0)
		for p in list:
			var parent: TreeItem = top
			if p.contains("/"):
				parent = _tree_items.get("top|%s|%s" % [q, p.get_base_dir()], top)
			var leaf: String = p.get_slice("/", p.count("/"))
			_tree_row(parent, leaf, counts.get(q + "|" + p, 0), "top", q, p)
	for it in _tree_items.values():
		it.collapsed = true
	var keep_q := "All" if keep_kind == "special" else quick_filter
	var sel: TreeItem = _tree_items.get("%s|%s|%s" % [keep_kind, keep_q, keep_g], _tree_items.get("top|%s|" % keep_q, _tree_items.get("top|All|")))
	if sel:
		var p := sel.get_parent()
		while p:
			p.collapsed = false
			p = p.get_parent()
		sel.collapsed = false
		sel.select(0)


func _tree_row(parent: TreeItem, text: String, n: int, kind: String, q: String, g: String) -> TreeItem:
	var it := _tree.create_item(parent)
	it.set_text(0, text)
	it.set_tooltip_text(0, text)
	if n >= 0:
		it.set_text(1, str(n))
	it.set_text_alignment(1, HORIZONTAL_ALIGNMENT_RIGHT)
	it.set_custom_color(1, UITheme.TEXT3)
	it.set_metadata(0, {"kind": kind, "q": q, "g": g})
	_tree_items["%s|%s|%s" % [kind, q, g]] = it
	return it



func _zoom_assets(direction: int) -> void:
	var next := clampi(_asset_zoom + direction, 0, TILE_SIZES.size() - 1)
	if next == _asset_zoom:
		return
	_asset_zoom = next
	_apply_asset_zoom()
	doc.editor_settings["asset_zoom"] = _asset_zoom
	doc.save_editor_settings()
	_check = 0.0
	if not _grid.get_selected_items().is_empty():
		_grid.ensure_current_is_visible()


func _apply_asset_zoom() -> void:
	var list_view := _asset_zoom == 0
	var tile_size: Vector2i = TILE_SIZES[_asset_zoom]
	_grid.icon_mode = ItemList.ICON_MODE_LEFT if list_view else ItemList.ICON_MODE_TOP
	_grid.max_columns = 1 if list_view else 0
	_grid.fixed_icon_size = Vector2i(22, 22) if list_view else tile_size
	_grid.fixed_column_width = 0 if list_view else tile_size.x + 10
	_grid.max_text_lines = 1 if list_view else 2


func _build_facade_catalog() -> void:
	if doc.kind != "building":
		return
	for style in ExteriorPanel.WALL_STYLE_LABELS:
		var model := "kit_bld_sk_4_4_%s" % style
		_facade_parts[model] = {"label": ExteriorPanel.WALL_STYLE_LABELS[style], "category": "Finishes", "section": "walls", "code": style}
	for window in ExteriorPanel.WIN_TYPES:
		var code: String = window[0]
		if code in ["dor", "gar"]:
			var model := "kit_bld_wb2_door_4" if code == "dor" else "kit_bld_wb4_gar_4"
			_facade_parts[model] = {"label": window[1], "category": "Doors", "section": "windows", "code": code, "see_through": true}
		elif BuildKitExt.WIN_BAY_SPECS.has(code):
			var width := int(BuildKitExt.WIN_BAY_SPECS[code][0])
			_facade_parts["kit_bld_wb%d_%s_4" % [width, code]] = {
				"label": "%s window · see-through" % window[1], "category": "Windows", "section": "windows", "code": code, "see_through": true}
			_facade_parts["kit_bld_wn_%s_wht" % code] = {
				"label": "%s window · solid" % window[1], "category": "Windows", "section": "windows", "code": code, "see_through": false}
	for op in STYLE_OPENINGS:
		_facade_parts["style:open:%s" % op[0]] = {"label": op[1], "category": "Building Styles", "group": "Openings", "section": "opening",
				"code": op[0], "see_through": true, "thumb": op[2]}
	var cat3 := {}
	for c in BuildKitArchetypesV3.CATEGORIES:
		cat3[c[0]] = c[1]
	for id in BuildKitArchetypesV3.ARCHETYPES:
		var a: Dictionary = BuildKitArchetypesV3.ARCHETYPES[id]
		var roof := bool(a.get("roof", false))
		_facade_parts["style:arch3:%s" % id] = {"label": str(a.label), "category": "Building Styles",
				"group": "Rooftop" if roof else "Wall styles/%s" % cat3.get(a.get("cat", ""), "Other"),
				"section": "roof" if roof else "arch3", "field": "arch3", "code": str(id), "thumb": "kit_bld_a3_%s" % id}
	for kit in [["arch4", "Wall elements", BuildKitArchetypesV4], ["arch5", "Wall attachments", BuildKitArchetypesV5]]:
		var cats := {}
		for c in kit[2].CATEGORIES:
			cats[c[0]] = c[1]
		for id in kit[2].PARTS:
			var a: Dictionary = kit[2].PARTS[id]
			var roof := bool(a.get("roof", false))
			_facade_parts["style:%s:%s" % [kit[0], id]] = {"label": str(a.label), "category": "Building Styles",
					"group": "Rooftop" if roof else "%s/%s" % [kit[1], cats.get(a.get("cat", ""), "Other")],
					"section": "roof" if roof else str(kit[0]), "field": str(kit[0]), "code": str(id),
					"thumb": "kit_bld_%s_%s" % ["a4" if kit[0] == "arch4" else "a5", id]}
	for trim in ExteriorPanel.TRIM_PROFILES:
		var code: String = trim[0]
		var model := "kit_bld_tr_lin_sgl_stn" if code == "lin" else "kit_bld_tr_%s_4_%s" % [code, "ter" if code == "spt" else "stn"]
		_facade_parts[model] = {"label": trim[1], "category": "Trims", "section": "trims", "code": code}


## Game-prop roots the browser should know about even when library.cfg's props
## list is stale or its drive is missing: the extracted prop library that lives
## next to the rooms, the extractor's own target beside the project, the models
## dir, and a stock folder sitting beside the project folder.
static func _stock_roots() -> Array:
	var proj := RoomDoc.project_dir()
	var cfg := []
	for r in RoomDoc.shared_roots():
		cfg.append(r)
	var out := []
	for p in [proj.path_join("props"), proj.path_join("library").path_join("props"),
			proj.path_join("models").path_join("props"), proj.get_base_dir().path_join("props")]:
		if DirAccess.dir_exists_absolute(p.path_join("models")) and not cfg.has(p) and not out.has(p):
			out.append(p)
	return out


## Merge the extracted game-props stock into the doc's model index so search, the
## quick filters and the Generator cover everything the app has extracted, not
## just props already placed or kept in a room. Only directory names are read —
## no .glb is loaded until a prop is placed or its thumbnail rendered.
func _merge_stock() -> void:
	var roots := _stock_roots()
	for root in roots:
		# RoomDoc's scanner knows the <root>/models/<archive>/<name>_<offset>/model.glb layout.
		doc._scan_root(root)
	var td := {}
	for root in roots:
		var d := DirAccess.open(root.path_join("thumbs"))
		if d == null:
			continue
		for f in d.get_files():
			if f.ends_with(".webp"):
				td[f.trim_suffix(".webp")] = root
	for m in doc.model_index:
		if doc.shared_from.has(m) or not td.has(m):
			continue
		doc.shared_from[m] = td[m]


## Use name boundaries so e.g. a roof vent or a wall mirror is not a roof or wall panel.
## These groups describe the exported model's name. A card always places the whole GLB.
static func building_piece_group(model: String) -> String:
	if model.begins_with("kit_") or model.begins_with("bld_"):
		return ""
	var tokens := _tokens(model)
	for token in tokens:
		if token in ["lod", "slod", "occl", "proxy", "collision", "vehicle", "callsign", "lightmap", "fakeint", "mirror", "mailbox", "cupboard", "fridge", "loudspeaker", "decor", "beverage", "pallet"]:
			return ""
	for token in tokens:
		if token in ["railing", "railings", "balcony", "balconies", "balustrade", "parapet"]:
			return "Balconies & railings"
	for token in tokens:
		if token in ["door", "doors", "doorway", "doorframe", "window", "windows", "storefront", "shutter", "shutters", "glassfront"]:
			return "Doors & windows"
		if token in ["stair", "stairs", "staircase", "stairwell", "steps", "ramp", "ladder"]:
			return "Stairs & access"
		if token in ["column", "columns", "pillar", "pillars", "arch", "arches", "canopy", "awning", "cornice", "beams", "beam", "trim"]:
			return "Columns, canopies & trim"
	if "vent" in tokens or "fan" in tokens or "sign" in tokens or "light" in tokens or "decal" in tokens:
		return ""
	for token in tokens:
		if token in ["roof", "roofs", "rooftop", "skylight", "gutter", "eaves"]:
			return "Roofs & roof edges"
		if token in ["wall", "walls", "floor", "floors", "ceiling", "partition", "cladding"]:
			return "Walls, floors & ceilings"
	for token in tokens:
		if token in ["building", "bldg", "shops", "warehouse", "apartments", "facade", "shell", "hangar"]:
			return "Shells & facades"
	return ""


func _build_models() -> void:
	var seen := {}
	models_all = []
	_merge_stock()
	_building_pieces.clear()
	for model in doc.model_index:
		if doc.customs.has(model) or doc.re_hex.search(model):
			continue
		var part_group := building_piece_group(model)
		if part_group.is_empty() and str(doc.model_index[model]).begins_with(ModelLoad.game_mesh_root() + "/"):
			part_group = "Other game meshes"
		if not part_group.is_empty():
			_building_pieces[model] = part_group
	var add := func(m: String):
		if seen.has(m) or _facade_parts.has(m) or doc.is_locked_model(m) or doc.re_hex.search(m):
			return
		seen[m] = true
		models_all.append(m)
	for m in doc.customs:
		add.call(m)
	for m in BuildKit.library_models():
		add.call(m)
	for c in doc.catalog:
		add.call(str(c.model))
	for m in doc.model_index:
		add.call(m)
	for i in doc.n:
		add.call(str(doc.state(i).model))
		add.call(str(doc.slots[i].model))


static func _ensure_lights_loaded() -> void:
	if _light_loaded:
		return
	_light_loaded = true
	var p := "res://app/data/light_props.txt"
	if not FileAccess.file_exists(p):
		return
	var txt := FileAccess.get_file_as_string(p)
	for raw in txt.split("\n"):
		var line := raw.strip_edges()
		if line == "" or line.begins_with("#"):
			continue
		_light_set[line] = true


static func is_light_model(m: String) -> bool:
	_ensure_lights_loaded()
	return _light_set.has(m) or m.begins_with("kit_x_lmp_") or m.begins_with("kit_x_st_lp_") or m in ["kit_x_ur_fl_w", "kit_x_ur_em_l", "kit_x_in_chnd", "kit_x_in_trkl_4", "kit_x_in_neon_4"]


## Type a search into the drawer's search box and filter by it (open_asset_browser
## with anything that isn't a quick-filter name lands here).
func set_search(q: String) -> void:
	_filter.text = q
	render()


func set_quick_filter(q: String) -> void:
	if not (q in QUICK_FILTERS):
		return
	_select_tree("top", q, "")


func _matches_quick(m: String, q := "") -> bool:
	var target := quick_filter if q == "" else q
	match target:
		"Building Pieces":
			return _building_pieces.has(m)
		"All":
			return not m.begins_with("kit_x_lt_") and not m.begins_with("kit_x_ps_")
		"Building Styles", "Finishes", "Windows", "Doors", "Trims":
			return false
		"Architecture":
			return _cat_of(m) == "Architecture" or m.begins_with("kit_x_ac_w") or m.begins_with("kit_x_ex_d") or m.begins_with("kit_x_pp_") or m.begins_with("kit_x_st_lp_")
		"Surfaces":
			return m.begins_with("kit_x_wp_") or m.begins_with("kit_x_wp4_") or m.begins_with("kit_x_clg_") or m.begins_with("kit_x_rfp_")
		"Outside":
			if m.begins_with("kit_x_aw_") or m.begins_with("kit_x_cn_") or m.begins_with("kit_x_lt_") or m.begins_with("kit_x_dc_") or m.begins_with("kit_x_dl_") or m.begins_with("kit_x_ps_") or m.begins_with("kit_x_sb_"):
				return false
			return _cat_of(m) in ["Architecture", "Alley & Trash", "Street & Exterior"] or m.begins_with("kit_plat_") or m.begins_with("kit_x_st_lp_") or m.begins_with("kit_x_rfp_") or m.begins_with("kit_x_wr_") or m.begins_with("kit_x_pi_") or m in ["kit_x_ur_dmp", "kit_x_ur_fhy", "kit_x_ur_fl_w"] or m.begins_with("kit_x_ur_sh_") or m.begins_with("kit_x_dr_") or m.begins_with("kit_x_st_") or m.begins_with("kit_x_rt_")
		"Utilities":
			return _cat_of(m) == "Power & Utility"
		"Interior":
			if m.begins_with("kit_x_"):
				return m.begins_with("kit_x_in_") or m.begins_with("kit_x_pi_h") or m.begins_with("kit_x_pi_sp_") or m.begins_with("kit_x_wr_tr_") or m.begins_with("kit_x_hv_d") or m.begins_with("kit_x_hv_r") or m.begins_with("kit_x_hv_vnt_") or m.begins_with("kit_x_el_box_") or m == "kit_x_el_sw" or m.begins_with("kit_x_ur_rad_") or m in ["kit_x_ur_fex", "kit_x_ur_cam", "kit_x_ur_pip_b"]
			return _cat_of(m) in ["Seating", "Tables & Desks", "Beds & Bedroom", "Kitchen & Appliances", "Bathroom", "Storage", "Electronics", "Decor"]
		"Lights":
			return is_light_model(m) or _cat_of(m) == "Lighting"
		"Signs":
			if m.begins_with("kit_x_lt_"):
				return false
			return _cat_of(m) == "Signs" or m.begins_with("kit_x_sb_") or m.begins_with("kit_x_rsb_")
		"Awnings":
			return m.begins_with("kit_x_aw_") or m.begins_with("kit_x_cn_")
		"Decals":
			return m.begins_with("kit_x_dc_pst") or m.begins_with("kit_x_dc_n") or m.begins_with("kit_x_dl_") or m.begins_with("kit_x_ps_")
		"Letters":
			return m.begins_with("kit_x_lt_")
		"MoreProps":
			return _orphans.has(m)
	return true


func _cat_of(m: String) -> String:
	if not _cat_cache.has(m):
		var base := "Custom" if doc.customs.has(m) else doc.cat_of(m)
		_cat_cache[m] = AssetGroups.infer_category(m, base)
	return _cat_cache[m]


func render_cats() -> void:
	_build_tree()
	render()


static func _tokens(s: String) -> PackedStringArray:
	return s.to_lower().replace("-", "_").replace(" ", "_").split("_", false)


## Search relevance: a label or model-id token that starts with the query ("Floor
## lamp" for "lamp") outranks a loose substring ("Bar clamps"), so substring noise
## never lands on top. Ties fall through to the alphabetical order of render().
func _search_rank(m: String, f: String) -> int:
	var label := doc.label_of(m).to_lower()
	for t in _tokens(label):
		if t.begins_with(f):
			return 0
	for t in _tokens(m):
		if t.begins_with(f):
			return 1
	if label.contains(f):
		return 2
	return 3


func render() -> void:
	var f := _filter.text.to_lower().strip_edges()
	var use := {}
	for i in doc.n:
		var st := doc.state(i)
		if not st.hidden:
			use[st.model] = use.get(st.model, 0) + 1
	var ranks := {}
	var labels := {}
	var wide := _search_wide()
	var is_building_pieces := quick_filter == "Building Pieces" and not wide
	var candidates: Array = _building_pieces.keys() if is_building_pieces else models_all
	if wide:
		candidates = models_all.duplicate()
		var have := {}
		for m in models_all:
			have[m] = true
		for m in _building_pieces:
			if not have.has(m):
				candidates.append(m)
	var list := candidates.filter(func(m):
		if not wide and not _matches_quick(m):
			return false
		if f != "":
			var category := str(_building_pieces[m]).to_lower() if _building_pieces.has(m) else _cat_of(m).to_lower()
			if not (m.to_lower().contains(f) or doc.label_of(m).to_lower().contains(f) or category.contains(f)):
				return false
			ranks[m] = _search_rank(m, f)
		labels[m] = doc.label_of(m)
		if is_building_pieces:
			return group.is_empty() or _building_pieces[m] == group
		if f != "":
			return true
		if cat == "Favourites":
			return doc.is_fav(m)
		if cat == "Custom":
			return doc.customs.has(m)
		return _in_group(m))
	list.sort_custom(func(a, b):
		if f != "":
			var ra: int = ranks.get(a, 3)
			var rb: int = ranks.get(b, 3)
			if ra != rb:
				return ra < rb
		var fa := doc.is_fav(a)
		var fb := doc.is_fav(b)
		if fa != fb:
			return fa
		return (labels[a] as String).naturalnocasecmp_to(labels[b]) < 0)
	if cat == "Recent" and f.is_empty():
		list = []
		for m in doc.editor_settings.get("recent_models", []):
			if models_all.has(m) or doc.model_index.has(m) or doc.customs.has(m):
				list.append(m)
	thumbs.drop_queue()
	_grid.clear()
	_row_of.clear()
	_thumb_row.clear()
	var facade_count := 0
	if not pick_cb.is_valid() and (quick_filter in FACADE_FILTERS or not f.is_empty()):
		for m in _facade_parts:
			var part: Dictionary = _facade_parts[m]
			if not wide and quick_filter != "All" and quick_filter != part.category:
				continue
			if f.is_empty() and group != "" and quick_filter == part.category:
				var pg := str(part.get("group", ""))
				if pg != group and not pg.begins_with(group + "/"):
					continue
			if not f.is_empty() and not ("%s %s %s" % [part.label, part.category, m]).to_lower().contains(f):
				continue
			var icon := _cube
			if str(part.section) == "walls" and ui != null and ui.ext_panel != null:
				icon = ui.ext_panel._wall_swatch_tex(str(part.code))
			var index := _grid.add_item(part.label, icon)
			_grid.set_item_metadata(index, m)
			if str(part.category) == "Building Styles":
				var how := "Select walls and click, or drag onto a wall. Needs a 4 m wall piece."
				if part.section == "roof":
					how = "Click to add it to the roof (click again to remove). Several fit side by side."
				elif part.section in ["arch4", "arch5"]:
					how = "Select walls and click, or drag onto a wall. Stacks with other elements and attachments."
				_grid.set_item_tooltip(index, "%s · %s\n%s" % [part.label, str(part.group).replace("/", " · "), how])
			else:
				_grid.set_item_tooltip(index, "%s · %s\nDrag onto a wall to apply. Click to configure it in the Inspector." % [part.label, part.category])
			_row_of[m] = index
			if part.has("thumb"):
				_thumb_row[str(part.thumb)] = index
			facade_count += 1
	for m in list:
		var n: int = use.get(m, 0)
		var lbadge := "💡 " if is_light_model(m) else ""
		var t := ("★ " if doc.is_fav(m) else "") + lbadge + doc.label_of(m) + ("  ×%d" % n if n else "")
		var k := _grid.add_item(t, _cube)
		_grid.set_item_metadata(k, m)
		if _building_pieces.has(m):
			_grid.set_item_tooltip(k, "%s · %s\nGame model: %s\nClick or drag to place this mesh." % [doc.label_of(m), _building_pieces[m], m])
		else:
			_grid.set_item_tooltip(k, "%s · %s\n%s\nClick or drag into the view: place it (on top of props too) · Alt: free placement\nShift+click or Replace selected: swap the selected props to this model · Right-click: favourite" % [doc.label_of(m), _cat_of(m), m])
		_row_of[m] = k
	if list.is_empty() and facade_count == 0:
		_grid.add_item("No custom models yet. Click Import .glb or drop a .glb file on the view." if cat == "Custom" and f == "" else ("Place a prop to add it here." if cat == "Recent" and f == "" else "No results"))
		_grid.set_item_selectable(0, false)
		_grid.set_item_disabled(0, true)
	_check = 0.0
	update_state()


func _process(dt: float) -> void:
	if not _incoming.is_empty():
		_incoming_wait += dt
		if _incoming_wait > 3.0:
			_incoming_wait = 0.0
			_take_incoming()
	if not is_visible_in_tree():
		return
	_check -= dt
	if _check > 0:
		return
	_check = 0.15
	# thumbnails for what is on screen (and a screen below)
	var sb := _grid.get_v_scroll_bar()
	var view := Rect2(0, sb.value - 20, _grid.size.x, _grid.size.y * 2 + 40)
	for k in _grid.item_count:
		if _grid.get_item_icon(k) != _cube:
			continue
		var r := _grid.get_item_rect(k)
		if r.intersects(view):
			var m = _grid.get_item_metadata(k)
			if m == null:
				continue
			if _facade_parts.has(m) and _facade_parts[m].has("thumb"):
				m = _facade_parts[m].thumb
			var t := thumbs.get_thumb(str(m))
			if t:
				_grid.set_item_icon(k, t)


func _on_thumb(m: String, tex: Texture2D) -> void:
	if tex and _row_of.has(m) and _row_of[m] < _grid.item_count:
		_grid.set_item_icon(_row_of[m], tex)
	if tex and _thumb_row.has(m) and _thumb_row[m] < _grid.item_count:
		_grid.set_item_icon(_thumb_row[m], tex)


func update_state() -> void:
	var mov := ed.movable_sel().size()
	if not _hint.meta_clicked.is_connected(_cancel_pick):
		_hint.meta_clicked.connect(_cancel_pick)
	var f := _filter.text.strip_edges()
	var found := "" if f == "" else "[color=#9aa1ad]%d results%s.[/color] " % [_row_of.size(),
			" in the whole library" if _search_wide() else (" in %s" % quick_filter if quick_filter != "All" else "")]
	# The scope choice only matters while searching inside a category.
	_scope_btn.visible = f != "" and quick_filter != "All" and not pick_cb.is_valid()
	if quick_filter == "Building Pieces" and _building_pieces.is_empty():
		_hint.text = "No game building meshes in the local model library. Use Search game archive to load a mesh from your game."
	elif quick_filter == "Building Pieces" and _row_of.is_empty():
		_hint.text = "No matching pieces in this group. Try another group or clear the search."
	elif f != "" and _row_of.is_empty() and not pick_cb.is_valid():
		_hint.text = ("Nothing called '%s' in %s. Turn off This category only to search the whole library." % [f, quick_filter]) if search_category_only and quick_filter != "All" else ("Nothing called '%s'. Clear search to see everything." % f)
	elif pick_cb.is_valid():
		_hint.text = "[color=#3ec6ff][b]Pick a model for the generator.[/b][/color]  [url=cancel]cancel[/url]"
	elif quick_filter == "Building Styles":
		_hint.text = found + "Select walls, then click a style or drag it onto a wall. Rooftop styles go on the roof."
	elif quick_filter in FACADE_FILTERS:
		_hint.text = ""
	elif picked != "":
		_hint.text = found + "[b]%s[/b] · %s%s" % [doc.label_of(picked),
				"Keep placing is on: each click in the view places another copy." if ed.keep_placing else "one click in the view places one. Turn on Keep placing (or hold Shift) for copies.",
				" Use Replace selected to swap models." if mov else ""]
	elif quick_filter == "Building Pieces":
		_hint.text = found + "Click or drag a game mesh to place it. Each card is one mesh."
	else:
		_hint.text = found
	_hint.visible = not _hint.text.is_empty()
	_archive_button.visible = quick_filter == "Building Pieces" and not pick_cb.is_valid()
	_pick_bar.visible = picked != "" and not pick_cb.is_valid()
	_save_set.disabled = mov == 0 or pick_cb.is_valid()
	_place_set.disabled = _sets.selected <= 0 or pick_cb.is_valid()
	_replace_btn.visible = mov > 0
	_replace_btn.text = "Replace %d selected" % mov if mov > 1 else "Replace selected"
	_grid.deselect_all()
	if picked != "" and _row_of.has(picked):
		_grid.select(_row_of[picked], true)


## The inspector's "Replace…": show the Library ready to pick the replacement.
func begin_replace() -> void:
	_filter.grab_focus()
	_hint.text = "Shift+click a model to replace the selection."
	_hint.show()


## Swap the selected props to the picked model (or `m`).
func replace_selected(m := "") -> void:
	if m == "":
		m = picked
	if m == "" or ed.movable_sel().is_empty():
		return
	ed.swap_model(m)


## Click-to-place: hand the model to the views' placement ghost (snapped to the surface, R / wheel turn it).
func _render_sets(chosen := "") -> void:
	_sets.clear()
	_sets.add_item("Sets & assemblies")
	var sets := _all_sets()
	var names := sets.keys()
	names.sort()
	for set_name in names:
		_sets.add_item("%s · %d slots" % [set_name, sets[set_name].size()])
		_sets.set_item_metadata(_sets.item_count - 1, set_name)
		if set_name == chosen:
			_sets.select(_sets.item_count - 1)
	_place_set.disabled = _sets.selected <= 0
	_rebuild_sets_menu()


## Saved sets and assemblies live beside the library so every scene can place them. Sets saved
## by older versions inside one scene still show (and win a name clash) in that scene.
static func shared_sets_path() -> String:
	return RoomDoc.project_dir().path_join("library").path_join("assemblies.json")


func _shared_sets() -> Dictionary:
	var p := shared_sets_path()
	if not FileAccess.file_exists(p):
		return {}
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(p))
	return data if data is Dictionary else {}


func _save_shared_sets(sets: Dictionary) -> bool:
	var p := shared_sets_path()
	DirAccess.make_dir_recursive_absolute(p.get_base_dir())
	return RoomDoc.write_json(p, sets) == OK


func _all_sets() -> Dictionary:
	var out := _shared_sets()
	out.merge(doc.editor_settings.get("furnishing_sets", {}), true)
	return out


func _capture_set() -> void:
	var members := ed.capture_furnishing_set()
	if members.is_empty():
		return
	ui.ask_text("Name this set of %d props" % members.size(), "", func(value: String):
		var label := value.strip_edges()
		if label.is_empty():
			return
		if _all_sets().has(label):
			ui.toast("A set named %s already exists. Choose another name." % label, "warn", 4000)
			return
		var shared := _shared_sets()
		shared[label] = members
		if not _save_shared_sets(shared):
			ui.toast("Could not save the set.", "warn", 4000)
			return
		ui.toast("Saved [b]%s[/b] (%d pieces). It is available in every scene." % [label, members.size()], "ok", 3200)
		_render_sets(label))


func _start_set() -> void:
	if not ui.prepare_asset_placement():
		return
	if _sets.selected <= 0 or pick_cb.is_valid():
		return
	var label := str(_sets.get_selected_metadata())
	var members: Array = _all_sets().get(label, [])
	if members.is_empty():
		return
	for member in members:
		if doc.model_path(member.model).is_empty() and not models_all.has(member.model):
			ui.toast("Missing model %s in %s." % [str(member.model), label], "warn", 4200)
			return
	var viewport = ui.view3d if ed.mode == "3d" else ui.plan
	viewport.begin_set_ghost(label, members)
	ui.toast("Click to place %s. R or wheel turns the set. Esc cancels." % label, "", 3200)


func _start_place(m: String) -> void:
	if m == "" or not ui.prepare_asset_placement():
		return
	picked = m
	var v = ui.view3d if ed.mode == "3d" else ui.plan
	if v and v.has_method("begin_place_ghost"):
		v.begin_place_ghost(m, 0.0, Vector2.ONE, true)
	elif ui.view3d and ui.view3d.has_method("surface_at") and ed.mode == "3d":
		# no ghost yet: place in the middle of the view
		var p = ui.view3d.surface_at(ui.view3d.size / 2.0)
		if p != null:
			ed.place_at(m, p)
	update_state()


## Clear the picked model (the views call this when a placement ends, or Esc).
func end_pick() -> void:
	picked = ""
	update_state()


func _filter_input(ev: InputEvent) -> void:
	if ev is InputEventKey and ev.pressed and ev.keycode == KEY_DOWN and _grid.item_count > 0:
		_grid.grab_focus()
		_grid.select(0)
		_filter.accept_event()
	elif ev is InputEventKey and ev.pressed and (ev.keycode == KEY_ENTER or ev.keycode == KEY_KP_ENTER) and _grid.item_count > 0:
		var m = _grid.get_item_metadata(0)
		if m != null:
			_activate_model(str(m))
			_filter.accept_event()


func _cancel_pick(_m = null) -> void:
	if not pick_cb.is_valid():
		return
	pick_cb = Callable()
	update_state()
	ui.set_tab("generate")


func pick(cb: Callable) -> void:
	pick_cb = cb
	ui.set_tab("library")
	set_quick_filter("All")


func _clicked(k: int, _at: Vector2, button: int) -> void:
	var m = _grid.get_item_metadata(k)
	if m != null and button == MOUSE_BUTTON_RIGHT and not _facade_parts.has(m):
		doc.toggle_fav(m)
		ui.toast("%s [b]%s[/b] %s favourites." % ["Added" if doc.is_fav(m) else "Removed", doc.label_of(m), "to" if doc.is_fav(m) else "from"], "", 2500)
		render_cats()


func _activate_model(m: String, replace := false) -> void:
	if m.is_empty() or not is_visible_in_tree():
		return
	if _facade_parts.has(m):
		ui.choose_facade_asset(_facade_parts[m])
		return
	if pick_cb.is_valid():
		var cb := pick_cb
		pick_cb = Callable()
		cb.call(m)
		ui.set_tab("generate")
		update_state()
		return
	if replace and quick_filter != "Building Pieces" and not ed.movable_sel().is_empty():
		picked = m
		replace_selected(m)
		update_state()
		return
	_start_place(m)


# ---------------------------------------------------------------- custom models (.glb)
func _ask_import() -> void:
	if _file == null:
		_file = FileDialog.new()
		_file.file_mode = FileDialog.FILE_MODE_OPEN_FILE
		_file.access = FileDialog.ACCESS_FILESYSTEM
		_file.use_native_dialog = true
		_file.filters = PackedStringArray(["*.glb ; glTF Binary"])
		_file.title = "Import a model (.glb)"
		_file.file_selected.connect(func(p): import_glb(p))
		add_child(_file)
	_file.popup_centered_ratio(0.6)


func import_glb(path: String, drop_at: Variant = null) -> void:
	if not path.to_lower().ends_with(".glb"):
		ui.toast("Only .glb files (export glTF Binary from Blender).", "warn")
		return
	var guess := path.get_file().get_basename().to_lower()
	guess = RegEx.create_from_string("[^a-z0-9_]+").sub(guess, "_", true)
	guess = RegEx.create_from_string("^[^a-z]+").sub(guess, "")
	guess = guess.left(48) if guess != "" else "custom_model"
	ui.ask_text("Model name in the game (lowercase, letters, digits and _):", guess, func(nm: String):
		nm = nm.strip_edges()
		if nm == "":
			return
		var why := doc.import_glb(path, nm)
		if why != "":
			ui.toast("[b]Import failed[/b]\n" + why, "err", 0)
			return
		_cat_cache.clear()
		ed.models.forget(nm)
		thumbs.forget(nm)
		if not models_all.has(nm):
			models_all.push_front(nm)
		cat = "Custom"
		ui.set_tab("library")
		render_cats()
		for i in doc.n:
			if doc.state(i).model == nm:
				ed.objs[i].set_meta("model", "")
				ed.refresh(i)
		ui.toast("Imported [b]%s[/b]. Drag it into the view to place it." % nm, "ok", 5000)
		if drop_at != null:
			ed.place_at(nm, drop_at))


static func _make_cube() -> Texture2D:
	var img := Image.create(92, 69, false, Image.FORMAT_RGBA8)
	img.fill(Color("191c22"))
	var c := Color(1, 1, 1, 0.10)
	for k in 18:
		for d in [Vector2i(37 + k, 25), Vector2i(37 + k, 43), Vector2i(37, 25 + k), Vector2i(55, 25 + k)]:
			img.set_pixelv(d, c)
	return ImageTexture.create_from_image(img)
