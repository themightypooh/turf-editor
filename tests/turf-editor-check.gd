## Headless-safe behaviour check for the redesigned editor chrome (scratch rooms only).
## Run: Godot_console.exe --path . --script res://tests/turf-editor-check.gd -- <scratch_dir>
extends SceneTree

var errors := 0
var scratch := "C:/Users/themi/AppData/Local/Temp/turf-check"


func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	if a.size() >= 1:
		scratch = a[0]
	run.call_deferred()


func check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ", label)
	if not ok:
		errors += 1


func collect_texts(c: Node, out: Array) -> void:
	if c is Button:
		out.append((c as Button).text)
	elif c is Label:
		out.append((c as Label).text)
	for ch in c.get_children():
		collect_texts(ch, out)


func key(ui: EditorUI, code: int, shift := false) -> void:
	var k := InputEventKey.new()
	k.keycode = code
	k.pressed = true
	k.shift_pressed = shift
	ui._input(k)


func run() -> void:
	root.size = Vector2i(1280, 720)
	LiveLink.dir_override = scratch.path_join("no-game")
	var live := LiveLink.new()
	root.add_child(live)
	var shell := Control.new()
	shell.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shell.theme = UITheme.make()
	root.add_child(shell)
	var base := scratch.path_join("rooms-%d" % Time.get_ticks_usec())
	# --- blank building opens in Shape mode with a calm layout
	var blank := base.path_join("blank")
	check(RoomCreator.create_blank(blank, "blank").is_empty(), "blank building created")
	var ui := EditorUI.new()
	shell.add_child(ui)
	check(ui.open_room(blank).is_empty(), "blank opened")
	await create_timer(0.5).timeout
	check(ui.mode_name == "shape" and ui.shape_ed.visible, "blank starts in Shape")
	check(not ui._left_panel.visible and not ui._dock.visible, "Shape: Outliner and Asset Browser step aside")
	ui._sync_card()
	check(not ui._right_panel.visible and not ui._bbar.is_visible_in_tree(), "Shape: no Inspector card, no building bar")
	var se = ui.shape_ed
	check(not se._stats_chip.visible and not se._action_bar.visible, "Shape empty: no stats chip, no action bar")
	var strip_ok := true
	for k in ["draw", "edit", "ff_rect", "ff_door", "ff_add_door"]:
		strip_ok = strip_ok and se._tool_btns.has(k) and se._tool_btns[k].is_visible_in_tree()
	check(strip_ok, "freeform tool strip has all five tools (incl. Add a door)")
	key(ui, KEY_V)
	check(se.tool == "edit" and se._tool_btns["edit"].button_pressed, "V selects Edit corners and the strip follows")
	key(ui, KEY_R)
	check(se.tool == "ff_rect", "R selects Rectangle")
	key(ui, KEY_D)
	check(se.tool == "ff_door", "D selects Front door")
	key(ui, KEY_W)
	check(se.tool == "draw", "W selects Draw walls")
	check(not se._info_pill.visible, "empty canvas: only the centre prompt, no pill")
	key(ui, KEY_SLASH, true)
	check(ui._help_modal.visible and ui._help_shape_keys.visible and not ui._help_props_keys.visible, "? opens Shape shortcuts in Shape mode")
	key(ui, KEY_ESCAPE)
	check(not ui._help_modal.visible, "Esc closes help")
	var c: Vector2 = se.size * 0.5
	for off in [Vector2(-100, -80), Vector2(100, -80), Vector2(100, 80), Vector2(-100, 80)]:
		var mb := InputEventMouseButton.new()
		mb.button_index = MOUSE_BUTTON_LEFT
		mb.position = c + off
		mb.pressed = true
		se._gui_input(mb)
		var up := mb.duplicate()
		up.pressed = false
		se._gui_input(up)
	check(se._info_pill.visible and se._info.text.contains("corner"), "drawing: one hint pill explains how to close")
	key(ui, KEY_ENTER)
	check(se.poly.size() >= 3 and se.draft.is_empty(), "Enter closes the outline")
	check(not se._apply_btn.disabled and se._action_bar.visible, "closed outline: floating Apply bar with Apply enabled")
	check(se._stats_chip.visible and se._stats.text.contains("m²"), "live size chip shows the outline's size")
	check(not se._add_door_btn.disabled, "Add a door tool enabled once there is an outline")
	# --- leaving Shape without applying restores the layout
	se.discard()
	check(not se._action_bar.visible, "Discard: action bar goes away")
	ui.set_mode("props")
	check(ui._left_panel.visible and ui._dock.visible, "props: Outliner and Asset Browser back")
	ui._bleft_toggle.button_pressed = false
	check(not ui._left_panel.visible, "Outliner toggle hides it")
	ui.open_shape()
	ui.set_mode("props")
	check(not ui._left_panel.visible, "user's hidden Outliner stays hidden after Shape")
	ui._bleft_toggle.button_pressed = true
	ui.open_history()
	ui._sync_card()
	check(ui._right_panel.visible and ui._inspector_title.text == "History", "history button opens the History card")
	ui._bright_toggle.button_pressed = false
	check(not ui._right_panel.visible, "Inspector toggle hides the card")
	ui._bright_toggle.button_pressed = true
	ui.close_inspector()
	ui._sync_card()
	check(not ui._right_panel.visible, "close hides the card")
	ui._bdrawer_toggle.button_pressed = true
	check(ui.library.visible and ui._drawer_open, "header toggle opens Asset Browser")
	ui._asset_toggle.button_pressed = false
	check(not ui._bdrawer_toggle.button_pressed, "drawer toggle follows the drawer")
	key(ui, KEY_SLASH, true)
	check(ui._help_modal.visible and ui._help_props_keys.visible and not ui._help_shape_keys.visible, "? opens workspace shortcuts in props")
	key(ui, KEY_ESCAPE)
	check(not ui._level_select.visible and ui._levels_box.visible and ui._level_btns.size() == 1, "single floor: Floors panel shows Ground + Add floor")
	ui.queue_free()
	await process_frame
	# --- two-floor building: one floor switcher in the header
	var two := base.path_join("two")
	check(RoomCreator.create(two, Vector3(12, 16, 4), "two", "building").is_empty(), "two-floor base")
	var d := RoomDoc.new()
	if d.open_dir(two).is_empty():
		var cells := EditorUI.Shape.cells_from_doc(d)
		var door := EditorUI.Shape.door_from_doc(d, cells)
		var upper := {}
		upper[cells.keys()[0]] = true
		var res := EditorUI.Shape.apply(d, cells, door, {}, upper)
		check(str(res.get("err", "")).is_empty(), "upper floor added")
	var ui2 := EditorUI.new()
	shell.add_child(ui2)
	check(ui2.open_room(two).is_empty(), "two-floor opened")
	ui2.set_mode("props")
	await process_frame
	check(ui2._levels_box.visible and ui2._level_btns.size() == 2, "two floors: Floors panel lists both")
	var pk := InputEventKey.new()
	pk.keycode = KEY_PAGEUP
	ui2._handle_key(pk)
	check(ui2.ed.active_floor == 1 and ui2._level_select.selected == 1, "Page Up switches floor and the header follows")
	pk.keycode = KEY_PAGEDOWN
	ui2._handle_key(pk)
	check(ui2.ed.active_floor == 0 and ui2._level_select.selected == 0, "Page Down back to ground")
	ui2._sync_card()
	check(not ui2._right_panel.visible and ui2._bbar.is_visible_in_tree(), "3D nothing selected: no card, building bar shown")
	ui2._open_building_bar("roof")
	ui2._sync_card()
	check(ui2._right_panel.visible and ui2._inspector_title.text == "Roof" and ui2._bbar_btns["roof"].button_pressed, "bar Roof opens the Roof card")
	ui2._open_building_bar("roof")
	ui2._sync_card()
	check(not ui2._right_panel.visible, "pressing Roof again closes it")
	ui2._open_building_bar("signs")
	ui2._sync_card()
	check(ui2._right_panel.visible and ui2._inspector_title.text == "Signs", "bar Signs opens the Signs card")
	ui2._open_building_bar("place")
	ui2._sync_card()
	check(ui2._right_panel.visible and ui2._inspector_pane == "building", "bar Location opens Location")
	ui2._open_building_bar("generate")
	ui2._sync_card()
	check(ui2._right_panel.visible and ui2._inspector_pane == "generate", "bar Furnish opens Generate furnishings")
	ui2.close_inspector()
	ui2._sync_card()
	check(not ui2._right_panel.visible, "close returns to the plain viewport")
	var segs := Exterior.segments(ui2.doc)
	for seg in segs:
		if not seg.is_door and not seg.is_diag and seg.length >= 2:
			ui2._select_wall(seg)
			break
	ui2._sync_card()
	check(ui2._right_panel.visible and ui2._inspector_title.text != "Inspector" and ui2._inspector_title.text != "" and ui2.view3d.axw_inset > 0.0, "wall selected: card titled with the wall, orientation widget moves aside")
	ui2.close_inspector()
	var picked := -1
	for slot in ui2.doc.n:
		if ui2.doc.movable(slot) and ui2.ed.objs[slot].visible:
			picked = slot
			break
	if picked >= 0:
		ui2.ed.select([picked])
		ui2._sync_card()
		check(ui2._right_panel.visible and ui2._inspector_title.text == ui2.ed.display_name(picked), "prop selected: card titled with the prop")
		var k := InputEventKey.new()
		k.keycode = KEY_ESCAPE
		k.pressed = true
		ui2._input(k)
		ui2._sync_card()
		check(ui2.ed.sel.is_empty() and not ui2._right_panel.visible, "Esc deselects and the card goes")
	ui2.open_shape()
	check(not ui2._levels_box.visible, "Shape hides the Floors panel (legacy shape has its own)")
	ui2.set_mode("props")
	check(ui2._levels_box.visible, "Floors panel back after Shape")
	# --- A1: Furnish-card names never come out as raw model-id fragments
	var garbage := ui2.doc.label_of("dn_rail_2_metrom_dn_track14_railing_a")
	check(not garbage.contains("track14") and not garbage.contains("metrom") and not garbage.contains("_"), "garbage model id gets a readable name (%s)" % garbage)
	var role_re := RegEx.create_from_string("cabinet|shelf|rack|locker|counter|table|chair")
	var bad_names := 0
	for cc in ui2.doc.catalog:
		var m := str(cc.get("model", ""))
		if role_re.search(m):
			var lb := ui2.doc.label_of(m)
			for tok in lb.split(" ", false):
				var has_d := false
				var has_l := false
				for ch in tok.to_lower():
					if ch >= "0" and ch <= "9":
						has_d = true
					elif ch >= "a" and ch <= "z":
						has_l = true
				if has_d and has_l and tok.length() > 2 and not tok.ends_with("m"):
					bad_names += 1
	check(bad_names == 0, "no glued digit/letter fragments in Furnish role names")
	# --- P0-2: the front-door leaf is a BUILDING row, not a prop
	var dslot := int(ui2.doc.source.get("doorway", {}).get("door_slot", -1))
	if dslot >= 0 and ui2._row_items.has(dslot):
		check(ui2._row_items[dslot].get_text(0) == "Front door", "door leaf listed as Front door in BUILDING")
	# --- A4: open_asset_browser with a non-category query fills the search box
	ui2.open_asset_browser("zzzznothing")
	check(ui2.library._filter.text == "zzzznothing", "asset search box takes the query passed in")
	ui2.library.set_search("")
	# --- P0-4: the prop card's actions are labelled buttons
	var picked2 := -1
	for slot in ui2.doc.n:
		if ui2.doc.movable(slot) and ui2.ed.objs[slot].visible:
			picked2 = slot
			break
	if picked2 >= 0:
		ui2.ed.select([picked2])
		ui2._sync_card()
		var texts: Array = []
		collect_texts(ui2._inspector_panes["prop"], texts)
		check("Duplicate" in texts and "Delete" in texts and "Drop" in texts, "prop card actions are labelled (Duplicate / Drop / Delete)")
		check("Size" in texts or texts.any(func(t): return str(t).begins_with("Size")), "prop card has a Size section")
	print("RESULT ", "PASS" if errors == 0 else "FAIL (%d)" % errors)
	quit(0 if errors == 0 else 1)
