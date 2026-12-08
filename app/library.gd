## Asset browser: every model (customs, favourites, the exported game models), by category, with thumbnails.
## Click a tile to start placing copies, or drag one into the view to place it once.
## Shift+click or "Replace selected" swaps the selection's model. Right-click favourites it.
class_name LibraryPanel
extends VBoxContainer

var ui                       # EditorUI
var ed: Editor
var doc: RoomDoc
const QUICK_FILTERS := ["All", "Finishes", "Windows", "Doors", "Trims", "Architecture", "Surfaces", "Outside", "Utilities", "Interior", "Lights", "Signs", "Awnings", "Decals", "Letters"]
const QUICK_LABELS := {
	"All": "All assets",
	"Finishes": "Wall finishes",
	"Architecture": "Architecture & 3D",
	"Surfaces": "Wallpapers & Ceilings",
	"Outside": "Outside & Alley",
	"Utilities": "Power & Utility",
	"Interior": "Home & Interior",
	"Decals": "Decals & Stripes",
	"Letters": "Sign Letters",
}
const TILE_SIZES := [Vector2i.ZERO, Vector2i(64, 44), Vector2i(96, 63), Vector2i(132, 88), Vector2i(176, 116)]
const FACADE_FILTERS := ["Finishes", "Windows", "Doors", "Trims"]
static var _light_set: Dictionary = {}
static var _light_loaded: bool = false

var thumbs: ThumbCache
var models_all: Array = []
var _cat_cache := {}        # model -> category (model ids never change category within a room)
var _facade_parts := {}
var cat := "All"
var quick_filter := "All"
var pick_cb: Callable        # the generator is asking for a model
var _filter: LineEdit
var _zoom_slider: HSlider
var _cats: OptionButton
var _hint: RichTextLabel
var _grid: LibGrid
var _asset_zoom := 2
var _row_of := {}
var _check := 0.0
var _cat_rows := {}          # quick filter -> {btn, count}
var _overflow: MenuButton
var _sets_menu: PopupMenu
var _recent_on := false
var _file: FileDialog
var _cube: Texture2D
var picked := ""             # the model a click picked (click-to-place / Replace selected)
var _replace_btn: Button
var _place_btn: Button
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
		return {"model": m}


func setup(owner_ui, editor: Editor, cache: ThumbCache) -> void:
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
	_overflow = MenuButton.new()
	_overflow.text = "···"
	_overflow.tooltip_text = "Import, recent models and furnishing sets"
	_overflow.focus_mode = Control.FOCUS_NONE
	_overflow.custom_minimum_size = Vector2(36, 30)
	var pop := _overflow.get_popup()
	pop.add_item("Import .glb…", 0)
	pop.add_check_item("Recent", 1)
	if doc.kind == "building":
		pop.add_item("Paint stripe", 2)
	pop.add_separator()
	_sets_menu = PopupMenu.new()
	_sets_menu.name = "SetsMenu"
	pop.add_child(_sets_menu)
	pop.add_submenu_item("Furnishing sets", "SetsMenu")
	pop.id_pressed.connect(_on_overflow_id)
	pop.about_to_popup.connect(func(): pop.set_item_checked(1, _recent_on))
	_sets_menu.id_pressed.connect(_on_set_menu_id)

	var content := UITheme.row(0)
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(content)

	# ---- left: category list + collection picker
	var left := UITheme.col(4)
	var cat_group := ButtonGroup.new()
	for q in QUICK_FILTERS:
		if doc.kind != "building" and q in FACADE_FILTERS:
			continue
		var row := UITheme.row(4)
		var bar := Panel.new()
		bar.custom_minimum_size = Vector2(3, 18)
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar.add_theme_stylebox_override("panel", UITheme.box(UITheme.ACCENT if q == quick_filter else Color.TRANSPARENT, Color.TRANSPARENT, 0, Vector4(0, 0, 0, 0)))
		row.add_child(bar)
		var b := UITheme.button(str(QUICK_LABELS.get(q, q)), "Small")
		b.add_theme_stylebox_override("normal", UITheme.box(Color(0, 0, 0, 0), Color.TRANSPARENT, 0, Vector4(8, 3, 8, 3)))
		b.add_theme_stylebox_override("hover", UITheme.box(Color(1, 1, 1, 0.05), Color.TRANSPARENT, 0, Vector4(8, 3, 8, 3)))
		b.add_theme_stylebox_override("pressed", UITheme.box(UITheme.ACCENT_SOFT, Color.TRANSPARENT, 0, Vector4(8, 3, 8, 3)))
		b.add_theme_stylebox_override("hover_pressed", UITheme.box(UITheme.ACCENT_SOFT, Color.TRANSPARENT, 0, Vector4(8, 3, 8, 3)))
		b.toggle_mode = true
		b.button_group = cat_group
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.focus_mode = Control.FOCUS_NONE
		b.set_pressed_no_signal(q == quick_filter)
		var value: String = q
		b.pressed.connect(func(): _choose_quick(value))
		var cnt := UITheme.label("", "Caption")
		cnt.add_theme_color_override("font_color", UITheme.TEXT3)
		row.add_child(b)
		row.add_child(cnt)
		left.add_child(row)
		_cat_rows[q] = {"btn": b, "count": cnt, "bar": bar}
	left.add_child(UITheme.hsep())
	left.add_child(UITheme.label("Collection", "Caption"))
	_cats = OptionButton.new()
	_cats.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cats.fit_to_longest_item = false
	_cats.item_selected.connect(func(k):
		cat = _cats.get_item_metadata(k)
		_recent_on = false
		set_quick_filter("All"))
	left.add_child(_cats)
	# Furnishing-set state holders: their actions live in the overflow menu.
	_sets = OptionButton.new()
	_sets.item_selected.connect(func(_index): _place_set.disabled = _sets.selected <= 0)
	_place_set = UITheme.button("Place set", "Small", "Preview and place the selected furnishing set")
	_place_set.pressed.connect(_start_set)
	_save_set = UITheme.button("Save set…", "Small", "Save selected props as a set. The last selected prop is its anchor.")
	_save_set.pressed.connect(_capture_set)
	_render_sets()
	var leftm := UITheme.margin(left, 12, 6, 8, 6)
	leftm.custom_minimum_size.x = 188
	var left_scroll := ScrollContainer.new()
	left_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	left_scroll.custom_minimum_size.x = 188
	left_scroll.add_child(leftm)
	content.add_child(left_scroll)

	# ---- right: hint, pick bar, grid (the search field lives in the drawer header)
	var results := UITheme.col(3)
	results.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hint = UITheme.note("")
	results.add_child(UITheme.margin(_hint, 6, 2, 6, 0))
	_pick_bar = UITheme.row(6)
	_place_btn = UITheme.button("Place", "Primary", "Place copies in the view. R or the wheel turns the preview. Esc cancels.")
	_place_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_place_btn.custom_minimum_size.y = 30
	_place_btn.pressed.connect(func(): _start_place(picked))
	_pick_bar.add_child(_place_btn)
	_replace_btn = UITheme.button("Replace selected", "", "Swap the selected props to this model (Shift+click a tile does the same)")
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
	return [_filter, _zoom_slider, _overflow] if _zoom_slider else [_filter, _overflow]


func _choose_quick(q: String) -> void:
	cat = "All"
	_recent_on = false
	for collection in _cats.item_count:
		if _cats.get_item_metadata(collection) == cat:
			_cats.select(collection)
			break
	set_quick_filter(q)


func _set_recent(on: bool) -> void:
	_recent_on = on
	if on:
		cat = "Recent"
		_filter.clear()
	else:
		cat = str(_cats.get_selected_metadata()) if _cats.selected >= 0 else "All"
	render()


func _on_overflow_id(id: int) -> void:
	match id:
		0:
			_ask_import()
		1:
			_set_recent(not _recent_on)
		2:
			ui.begin_paint_stripe()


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


func _refresh_cat_counts() -> void:
	for q in _cat_rows:
		var n := 0
		for m in _facade_parts:
			if q == "All" or str(_facade_parts[m].category) == q:
				n += 1
		for m in models_all:
			if _matches_quick(m, q):
				n += 1
		(_cat_rows[q].count as Label).text = str(n) if n > 0 else ""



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
		else:
			var width := int(BuildKitExt.WIN_BAY_SPECS[code][0])
			_facade_parts["kit_bld_wb%d_%s_4" % [width, code]] = {
				"label": "%s window · see-through" % window[1], "category": "Windows", "section": "windows", "code": code, "see_through": true}
			_facade_parts["kit_bld_wn_%s_wht" % code] = {
				"label": "%s window · solid" % window[1], "category": "Windows", "section": "windows", "code": code, "see_through": false}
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


func _build_models() -> void:
	var seen := {}
	models_all = []
	_merge_stock()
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
	quick_filter = q
	for value in _cat_rows:
		(_cat_rows[value].btn as Button).set_pressed_no_signal(value == q)
		if _cat_rows[value].has("bar"):
			(_cat_rows[value].bar as Panel).add_theme_stylebox_override("panel", UITheme.box(UITheme.ACCENT if value == q else Color.TRANSPARENT, Color.TRANSPARENT, 0, Vector4(0, 0, 0, 0)))
	render()


func _matches_quick(m: String, q := "") -> bool:
	var target := quick_filter if q == "" else q
	match target:
		"All":
			return not m.begins_with("kit_x_lt_") and not m.begins_with("kit_x_ps_")
		"Finishes", "Windows", "Doors", "Trims":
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
				return m.begins_with("kit_x_ar_") or m.begins_with("kit_x_st_") or m.begins_with("kit_x_rl_") or m.begins_with("kit_x_cl_") or m.begins_with("kit_x_bm_") or m.begins_with("kit_x_pl_") or m.begins_with("kit_x_cb_") or m.begins_with("kit_x_mz_") or m.begins_with("kit_x_sp_") or m.begins_with("kit_x_co_") or m.begins_with("kit_x_fp_") or m.begins_with("kit_x_in_") or m.begins_with("kit_x_sc_") or m.begins_with("kit_x_bn_") or m.begins_with("kit_x_lv_") or m.begins_with("kit_x_wp_") or m.begins_with("kit_x_wp4_") or m.begins_with("kit_x_clg_") or m in ["kit_x_rfp_4_chk", "kit_x_rfp_4_hrg"] or m.begins_with("kit_x_pi_h") or m.begins_with("kit_x_pi_sp_") or m.begins_with("kit_x_wr_tr_") or m.begins_with("kit_x_hv_d") or m.begins_with("kit_x_hv_r") or m.begins_with("kit_x_hv_vnt_") or m.begins_with("kit_x_el_box_") or m == "kit_x_el_sw" or m.begins_with("kit_x_ur_rad_") or m in ["kit_x_ur_fex", "kit_x_ur_em_l", "kit_x_ur_cam", "kit_x_ur_pip_b"]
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
	return true


func _cat_of(m: String) -> String:
	if not _cat_cache.has(m):
		_cat_cache[m] = "Custom" if doc.customs.has(m) else doc.cat_of(m)
	return _cat_cache[m]


func render_cats() -> void:
	var counts := {"All": models_all.size(), "Favourites": 0, "Custom": 0}
	for m in models_all:
		if doc.is_fav(m):
			counts["Favourites"] += 1
		var c := _cat_of(m)
		counts[c] = counts.get(c, 0) + 1
	var names := ["Build kit", "Custom", "All", "Favourites"]
	for c in RoomDoc.CATS:
		names.append(c[0])
	names.append("Other")
	_cats.clear()
	for nm in names:
		if counts.get(nm, 0) == 0 and nm != "Custom":
			continue
		_cats.add_item("%s (%d)" % [nm, counts.get(nm, 0)])
		_cats.set_item_metadata(_cats.item_count - 1, nm)
		if nm == cat:
			_cats.select(_cats.item_count - 1)
	_refresh_cat_counts()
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
	var list := models_all.filter(func(m):
		if not _matches_quick(m):
			return false
		if f != "":
			# search looks in every category
			if not (m.to_lower().contains(f) or doc.label_of(m).to_lower().contains(f) or _cat_of(m).to_lower().contains(f)):
				return false
			ranks[m] = _search_rank(m, f)
		labels[m] = doc.label_of(m)
		if f != "":
			return true
		if cat == "Favourites":
			return doc.is_fav(m)
		return cat == "All" or _cat_of(m) == cat)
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
	var facade_count := 0
	if not pick_cb.is_valid() and (quick_filter in FACADE_FILTERS or not f.is_empty()):
		for m in _facade_parts:
			var part: Dictionary = _facade_parts[m]
			if quick_filter != "All" and quick_filter != part.category:
				continue
			if not f.is_empty() and not ("%s %s %s" % [part.label, part.category, m]).to_lower().contains(f):
				continue
			var icon := _cube
			if str(part.section) == "walls" and ui != null and ui.ext_panel != null:
				icon = ui.ext_panel._wall_swatch_tex(str(part.code))
			var index := _grid.add_item(part.label, icon)
			_grid.set_item_metadata(index, m)
			_grid.set_item_tooltip(index, "%s · %s\nDrag onto a wall to apply. Click to configure it in the Inspector." % [part.label, part.category])
			_row_of[m] = index
			facade_count += 1
	for m in list:
		var n: int = use.get(m, 0)
		var lbadge := "💡 " if is_light_model(m) else ""
		var t := ("★ " if doc.is_fav(m) else "") + lbadge + doc.label_of(m) + ("  ×%d" % n if n else "")
		var k := _grid.add_item(t, _cube)
		_grid.set_item_metadata(k, m)
		_grid.set_item_tooltip(k, "%s · %s\n%s\nClick: start placing · Drag onto a prop to replace it in 3D. Alt+drag to place on it.\nShift+click: replace the selected props · Right-click: favourite" % [doc.label_of(m), _cat_of(m), m])
		_row_of[m] = k
	if list.is_empty() and facade_count == 0:
		_grid.add_item("No custom models yet. Click Import .glb or drop a .glb file on the view." if cat == "Custom" and f == "" else ("Place a prop to add it here." if cat == "Recent" and f == "" else "Nothing called '%s'. Clear search to see everything." % f))
		_grid.set_item_selectable(0, false)
		_grid.set_item_disabled(0, true)
	_check = 0.0
	update_state()


func _process(dt: float) -> void:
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
			var t := thumbs.get_thumb(str(m))
			if t:
				_grid.set_item_icon(k, t)


func _on_thumb(m: String, tex: Texture2D) -> void:
	if tex and _row_of.has(m) and _row_of[m] < _grid.item_count:
		_grid.set_item_icon(_row_of[m], tex)


func update_state() -> void:
	var mov := ed.movable_sel().size()
	if not _hint.meta_clicked.is_connected(_cancel_pick):
		_hint.meta_clicked.connect(_cancel_pick)
	var f := _filter.text.strip_edges()
	var found := "" if f == "" else "[color=#9aa1ad]%d results in all categories.[/color] " % (_row_of.size())
	if pick_cb.is_valid():
		_hint.text = "[color=#3ec6ff][b]Pick a model for the generator.[/b][/color]  [url=cancel]cancel[/url]"
	elif quick_filter in FACADE_FILTERS:
		_hint.text = ""
	elif picked != "":
		_hint.text = found + "[b]%s[/b] · click its tile to place copies.%s" % [doc.label_of(picked),
				" Use Replace selected to swap models." if mov else ""]
	else:
		_hint.text = found
	_hint.visible = not _hint.text.is_empty()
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
	_sets.add_item("Furnishing sets")
	var sets: Dictionary = doc.editor_settings.get("furnishing_sets", {})
	var names := sets.keys()
	names.sort()
	for set_name in names:
		_sets.add_item("%s · %d slots" % [set_name, sets[set_name].size()])
		_sets.set_item_metadata(_sets.item_count - 1, set_name)
		if set_name == chosen:
			_sets.select(_sets.item_count - 1)
	_place_set.disabled = _sets.selected <= 0
	_rebuild_sets_menu()


func _capture_set() -> void:
	var members := ed.capture_furnishing_set()
	if members.is_empty():
		return
	ui.ask_text("Name this set of %d props" % members.size(), "", func(value: String):
		var label := value.strip_edges()
		if label.is_empty():
			return
		var sets: Dictionary = doc.editor_settings.get("furnishing_sets", {})
		if sets.has(label):
			ui.toast("A set named %s already exists. Choose another name." % label, "warn", 4000)
			return
		sets[label] = members
		doc.editor_settings["furnishing_sets"] = sets
		if doc.save_editor_settings() != OK:
			sets.erase(label)
			ui.toast("Could not save the furnishing set.", "warn", 4000)
			return
		_render_sets(label))


func _start_set() -> void:
	if not ui.prepare_asset_placement():
		return
	if _sets.selected <= 0 or pick_cb.is_valid():
		return
	var label := str(_sets.get_selected_metadata())
	var sets: Dictionary = doc.editor_settings.get("furnishing_sets", {})
	var members: Array = sets.get(label, [])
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
	if replace and not ed.movable_sel().is_empty():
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
