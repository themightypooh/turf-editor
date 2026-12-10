## Prop tab: the selected prop's model, place, turn and scale; with several selected, align / distribute / turn.
## Fields are exact: typing a value changes only that field (no rounding to a step, the other axes untouched).
class_name Inspector
extends ScrollContainer

const NumField := preload("res://app/num_field.gd")
const Icons := preload("res://app/icons/icons.gd")
const TEXT := Color("eceef2")
const TEXT2 := Color("9aa1ad")
const TEXT3 := Color("5f6673")
const CARD := Color("191c22")
const LINE := Color("262a33")
const AXC := [Color("ff4d5e"), Color("5ee07a"), Color("4d8dff")]

var ui
var ed: Editor
var doc: RoomDoc
var box: VBoxContainer
var _f := {}          # field controls of the single-prop view
var _sync := false
var _slider_live := false
var _shown := -2
var _live_from := {}


func setup(owner_ui, editor: Editor) -> void:
	ui = owner_ui
	ed = editor
	doc = ed.doc
	horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box = UITheme.col(10)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(UITheme.margin(box, 18, 4, 18, 18))
	ed.selection_changed.connect(func(): show_sel(false))
	ed.slots_changed.connect(func(_l): show_sel(true))
	ed.lists_changed.connect(func(): show_sel(not ed.sel.is_empty()))
	ui.thumbs.thumb_ready.connect(func(m, t): if _f.has("thumb") and is_instance_valid(_f["thumb"]) and _f.get("model") == m and t: _f["thumb"].texture = t)
	show_sel(false)


func _clear() -> void:
	for c in box.get_children():
		c.queue_free()
	_f = {}


# ---------------------------------------------------------------- small building blocks
## Section label: sentence case, readable weight and contrast, a little air above.
static func overline(t: String) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_override("font", UITheme.font(600))
	l.add_theme_font_size_override("font_size", 12)
	l.add_theme_color_override("font_color", TEXT2)
	var sb := StyleBoxEmpty.new()
	sb.content_margin_top = 6
	l.add_theme_stylebox_override("normal", sb)
	return l


static func card(child: Control, pad := 12) -> PanelContainer:
	var p := PanelContainer.new()
	var s := UITheme.bevel(CARD, true, Vector4(pad, pad, pad, pad), 1, UITheme.OUTLINE)
	p.add_theme_stylebox_override("panel", s)
	p.add_child(child)
	return p


func _btn(text: String, tip: String, cb: Callable, variation := "") -> Button:
	var b := UITheme.button(text, variation, tip)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.custom_minimum_size.y = 28
	b.pressed.connect(cb)
	return b


func _grid(cols: int) -> GridContainer:
	var g := GridContainer.new()
	g.columns = cols
	g.add_theme_constant_override("h_separation", 6)
	g.add_theme_constant_override("v_separation", 6)
	return g


func _sub(t: String) -> Label:
	var d := Label.new()
	d.text = t
	d.add_theme_font_size_override("font_size", 12)
	d.add_theme_color_override("font_color", TEXT2)
	d.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	return d


# ---------------------------------------------------------------- views
func show_sel(fields_only: bool) -> void:
	if fields_only:
		if ed.sel.size() == 1 and _f.has("x") and _shown == ed.sel[0]:
			_fill_fields()
		elif ed.sel.is_empty() and _f.has("history"):
			_fill_history()
		return
	_clear()
	_shown = -2
	if ed.sel.is_empty():
		_show_empty()
		return
	if ed.sel.size() > 1:
		_show_multi()
		return
	_show_one(ed.primary())


## With nothing selected this pane is the undo history (the card's title says so).
func _show_empty() -> void:
	var hv := UITheme.col(2)
	_f["history"] = hv
	box.add_child(hv)
	_fill_history()


## The visible undo history: click a step to go back (or forward) to it.
func _fill_history() -> void:
	var hv: VBoxContainer = _f.get("history")
	if hv == null or not is_instance_valid(hv):
		return
	for c in hv.get_children():
		c.queue_free()
	var h := ed.history()
	var done := h.filter(func(x): return x.done).size()
	var rows := [{"label": "Opened", "done": true, "at": 0}]
	for k in h.size():
		rows.append({"label": h[k].label, "done": h[k].done, "at": k + 1})
	var first := maxi(0, rows.size() - 12)
	if first > 0:
		hv.add_child(_sub("  … %d earlier steps" % first))
	for k in range(first, rows.size()):
		var r: Dictionary = rows[k]
		var b := Button.new()
		b.flat = true
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.focus_mode = Control.FOCUS_NONE
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		b.custom_minimum_size.y = 24
		var cur: bool = r.at == done
		b.text = ("●  " if cur else "    ") + str(r.label)
		b.add_theme_font_size_override("font_size", 12)
		b.add_theme_color_override("font_color", Color("ff3ea5") if cur else (TEXT2 if r.done else TEXT3))
		b.tooltip_text = "Current state" if cur else ("Undo back to here" if r.done else "Redo up to here")
		var at: int = r.at
		b.pressed.connect(func(): ed.jump_history(at))
		hv.add_child(b)
	if rows.size() == 1:
		var c := _sub("    Changes you make show up here. Undo with Ctrl+Z.")
		c.add_theme_font_size_override("font_size", 11)   # caption
		c.add_theme_color_override("font_color", TEXT3)
		c.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		c.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
		hv.add_child(c)


func _card_title(t: String) -> void:
	if ui and ui.get("_inspector_title") != null:
		ui._inspector_title.text = t


func _icon_btn(icon_name: String, tip: String, cb: Callable) -> Button:
	var b := UITheme.tool_button(icon_name, tip, false, 18)
	b.custom_minimum_size = Vector2(36, 32)
	b.pressed.connect(cb)
	return b


func _show_one(i: int) -> void:
	_shown = i
	_card_title(ed.display_name(i))
	var st := doc.state(i)
	var g := ed.objs[i]
	var s: Dictionary = doc.slots[i]
	# head: thumbnail, names, badges
	var head := UITheme.row(12)
	var th := TextureRect.new()
	th.custom_minimum_size = Vector2(64, 48)
	th.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	th.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	th.texture = ui.thumbs.get_thumb(st.model)
	_f["thumb"] = th
	_f["model"] = st.model
	var thumb_box := PanelContainer.new()
	thumb_box.add_theme_stylebox_override("panel", UITheme.box(UITheme.BG2, Color.TRANSPARENT, 10, Vector4(4, 4, 4, 4)))
	thumb_box.add_child(th)
	head.add_child(thumb_box)
	var names := UITheme.col(2)
	names.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	names.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var sub := _sub(doc.room_name(int(s.room)))
	sub.tooltip_text = ed.tooltip_of(i)
	sub.mouse_filter = Control.MOUSE_FILTER_PASS
	names.add_child(sub)
	var badges := []
	if doc.edits.has(i) and not st.locked:
		badges.append("[color=#ff5cb4]edited[/color]")
	if st.locked:
		badges.append("[color=#9aa1ad]part of the building[/color]")
	if st.hidden:
		badges.append("[color=#9aa1ad]deleted · free slot[/color]")
	if ed.is_view_hidden(i):
		badges.append("[color=#3ec6ff]hidden in editor[/color]")
	var in_room := doc.room_at(g.position.x, g.position.y, g.position.z)
	if int(s.room) >= doc.first and in_room >= doc.first and in_room != int(s.room):
		badges.append("[color=#f5b041]outside its room[/color]")
	if not badges.is_empty():
		var bn := UITheme.note("  ·  ".join(badges))
		if in_room != int(s.room) and in_room >= doc.first:
			bn.tooltip_text = "The game draws a prop only while its own room is visible."
		names.add_child(bn)
	head.add_child(names)
	var favrow := HBoxContainer.new()
	favrow.add_theme_constant_override("separation", 6)
	if not st.locked:
		var is_fav := doc.is_fav(st.model)
		var fav := UITheme.button("Favourited" if is_fav else "Favourite", "Small", "Favourite: keep it at the top of the Library", "star")
		fav.pressed.connect(func():
			doc.toggle_fav(st.model)
			if ui.library:
				ui.library.render_cats()
			show_sel(false))
		if is_fav:
			fav.add_theme_color_override("font_color", Color("ffd43b"))
		fav.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		favrow.add_child(fav)
		var rep_btn := UITheme.button("Replace with…", "Small", "Replace model: pick another in the Library, then click Replace selected (or Shift+click a tile)", "replace")
		rep_btn.pressed.connect(func():
			ui.set_tab("library")
			if ui.library and ui.library.has_method("begin_replace"):
				ui.library.begin_replace())
		rep_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		favrow.add_child(rep_btn)
	box.add_child(head)
	box.add_child(favrow)
	if st.locked:
		if str(st.model).begins_with("bld_wall_door"):
			box.add_child(UITheme.note("The front wall with the door opening. The door itself, and where the building stands, are in the Building tab."))
			box.add_child(_btn("Open the Building tab", "", func(): ui.set_tab("building")))
		else:
			box.add_child(UITheme.note("Walls, floor and roof are part of the building: they can't be moved, hidden or deleted. View ▸ Walls hides them all while you work."))
		_was(i)
		return
	if doc.kind == "area":
		var scope := str(s.get("scope", "instance"))
		var mesh := "Its mesh is the selectable shape." if doc.model_path(st.model) != "" else "No local mesh: the marker stands in for this one record."
		box.add_child(UITheme.note("[color=#eceef2]%s[/color]\n[color=#9aa1ad]%s · record %s #%d · %s. %s Other copies of this model are separate records.[/color]" % [str(s.get("placement_id", "")), str(s.get("archive", "")), str(s.get("resource", "")), int(s.get("index", -1)), scope, mesh]))
	# position
	box.add_child(overline("Position  ·  m"))
	var pr := UITheme.row(6)
	var pstep := ed.SNAP if ed.snap else 0.05
	var decimals := 3 if doc.kind == "area" else 2
	for k in 2:
		var ax: String = ["x", "y", "z"][k]
		var f = NumField.make(ax.to_upper(), AXC[k], decimals, pstep, "%s position in metres. For an open area, X Y Z are game-world metres." % ax.to_upper())
		f.suffix = " m"
		_wire(f, ax)
		_f[ax] = f
		pr.add_child(f)
	box.add_child(pr)
	# height: how far above this floor, with step buttons (the snap size) and drop
	box.add_child(overline("Height above the floor  ·  m"))
	box.add_child(_height_row(true))
	# turn
	box.add_child(overline("Turn  ·  °"))
	var tr := UITheme.row(8)
	var sl := HSlider.new()
	sl.min_value = -180
	sl.max_value = 180
	sl.step = 15 if ed.snap else 1
	sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sl.focus_mode = Control.FOCUS_NONE
	sl.drag_started.connect(func(): _slider_live = true; ed.begin("Turn"))
	sl.drag_ended.connect(func(_c): _slider_live = false; ed.commit_nodes([i]))
	sl.value_changed.connect(func(v):
		if _sync:
			return
		if _slider_live:
			_set_field("h", v)
			ed.slots_changed.emit([])
		else:
			_commit_field("h", v))
	tr.add_child(sl)
	var hf = NumField.make("↻", Color("ffd43b"), 1, _turn_step(), "Turn in degrees: type any value (snap only affects the slider and arrows)")
	hf.custom_minimum_size.x = 96
	hf.size_flags_horizontal = Control.SIZE_SHRINK_END
	_wire(hf, "h")
	tr.add_child(hf)
	_f["hr"] = sl
	_f["h"] = hf
	box.add_child(tr)
	# size: one uniform field; tick "Non-uniform" for separate XY / Z
	box.add_child(overline("Size"))
	var uf = NumField.make("Size", Color("9aa1ad"), 2, 0.05, "Size: one scale for the whole prop (1.00 = original size)")
	uf.min_value = 0.05
	uf.max_value = 20.0
	_wire(uf, "sall")
	_f["sall"] = uf
	box.add_child(uf)
	var sc0 := g.transform.basis.get_scale()
	var nu := CheckBox.new()
	nu.text = "Non-uniform"
	nu.tooltip_text = "Different scale across (XY) and in height (Z)"
	nu.set_pressed_no_signal(absf(sc0.x - sc0.z) > 0.001)
	box.add_child(nu)
	var sr := UITheme.row(6)
	for pair in [["XY", "sxy"], ["Z", "sz"]]:
		var f = NumField.make(pair[0], Color("9aa1ad"), 2, 0.05, "Scale across (XY) or in height (Z)")
		f.min_value = 0.05
		f.max_value = 20.0
		_wire(f, pair[1])
		_f[pair[1]] = f
		sr.add_child(f)
	sr.visible = nu.button_pressed
	nu.toggled.connect(func(on): sr.visible = on)
	box.add_child(sr)
	if doc.kind in ["building", "sky"] and not doc.state(i).locked:
		var sn := UITheme.label("Spawned props keep the game model's size. Build blocks a resized prop.", "Caption")
		sn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		sn.add_theme_color_override("font_color", UITheme.WARN)
		sn.visible = absf(sc0.x - 1.0) > 0.001 or absf(sc0.z - 1.0) > 0.001
		_f["scale_note"] = sn
		box.add_child(sn)
	# actions: labelled buttons in a 2x2 grid (names readable without hovering;
	# tooltips carry the shortcuts), the rest in a "More" menu
	box.add_child(overline("Actions"))
	var acts := PanelContainer.new()
	acts.add_theme_stylebox_override("panel", UITheme.box(UITheme.BG2, Color.TRANSPARENT, 10, Vector4(4, 4, 4, 4)))
	var ar_grid := _grid(2)
	ar_grid.add_child(_btn("Place another", "Start placing copies of this model", func():
		var active_view = ui.view3d if ed.mode == "3d" else ui.plan
		var current := doc.state(i)
		active_view.begin_place_ghost(current.model, ed.yaw_of(i), Vector2(current.scale[0], current.scale[1]), true), "Small"))
	ar_grid.add_child(_btn("Duplicate", "Ctrl+D  ·  repeats the offset of your last moved copy", ed.duplicate_sel, "Small"))
	var drop_btn := _btn("Drop", "G  ·  drop to the floor, onto the surface below", ed.drop_sel, "Small")
	_live_drop_tip(drop_btn)
	ar_grid.add_child(drop_btn)
	var vh := ed.is_view_hidden(i)
	ar_grid.add_child(_btn("Show" if vh else "Hide", "H  ·  in the editor only (the game still has it). Alt+H shows all.", ed.view_hide_sel, "Small"))
	var ar_row := VBoxContainer.new()
	ar_row.add_theme_constant_override("separation", 6)
	ar_row.add_child(ar_grid)
	var ar_btns := UITheme.row(6)
	var more := UITheme.button("More…", "Small", "More actions: copy model ID, copy / paste transform, reset")
	more.custom_minimum_size = Vector2(76, 28)
	more.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var mp := PopupMenu.new()
	mp.add_item("Copy model ID", 0)
	mp.add_item("Copy transform    Ctrl+Shift+C", 1)
	mp.add_item("Paste transform    Ctrl+Shift+V", 2)
	mp.set_item_disabled(2, ed.clip_xf.is_empty())
	mp.add_separator()
	mp.add_item("Reset to original", 3)
	mp.set_item_disabled(mp.get_item_index(3), not doc.edits.has(i))
	mp.id_pressed.connect(_on_more.bind(i))
	more.add_child(mp)
	more.pressed.connect(func():
		var r := more.get_global_rect()
		mp.popup(Rect2i(Vector2i(Vector2(more.get_window().position) + Vector2(r.position.x, r.end.y + 4)), Vector2i(220, 0))))
	ar_btns.add_child(more)
	var del := _btn("Restore" if st.hidden else "Delete", "Del  ·  remove it from the game layout (frees its slot). Ctrl+Z undoes.",
			func(): ed.hide_sel(true) if st.hidden else ed.delete_sel(), "Danger" if not st.hidden else "Small")
	del.custom_minimum_size = Vector2(76, 28)
	del.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ar_btns.add_child(del)
	ar_row.add_child(ar_btns)
	acts.add_child(ar_row)
	box.add_child(acts)
	if _is_glow_prop(st.model):
		var glow_chk := CheckBox.new()
		glow_chk.text = "Glows at night"
		glow_chk.tooltip_text = "Emit light / glow at night in-game"
		var cur_glow := bool(doc.edits.get(i, {}).get("glows_night", _default_glow(st.model)))
		glow_chk.set_pressed_no_signal(cur_glow)
		glow_chk.toggled.connect(func(on): _set_glows_night([i], on))
		box.add_child(glow_chk)
	var sgid := ed.group_of(i)
	if sgid.begins_with("sign_") or doc.edits.get(i, {}).has("sign_meta"):
		box.add_child(_btn("Edit sign text", "Open Signs tool loaded with this sign's text and style", func():
			if ui and ui.has_method("edit_sign_group"):
				ui.edit_sign_group(sgid)))
	# radial array
	var rtog := UITheme.button("Copy in a circle…", "Ghost", "Copies around a centre in front of the prop, each facing it")
	rtog.icon = Icons.tex("chevron-right", 14, Color.WHITE)
	rtog.toggle_mode = true
	rtog.alignment = HORIZONTAL_ALIGNMENT_LEFT
	rtog.add_theme_font_size_override("font_size", 12)
	rtog.add_theme_color_override("font_color", TEXT2)
	box.add_child(rtog)
	var ar := UITheme.row(6)
	ar.visible = false
	rtog.toggled.connect(func(on):
		ar.visible = on
		rtog.icon = Icons.tex("chevron-down" if on else "chevron-right", 14, Color.WHITE))
	var cnt = NumField.make("N", Color("9aa1ad"), 0, 1, "How many in the circle (this prop included)")
	cnt.min_value = 2
	cnt.max_value = 64
	cnt.set_value(6)
	ar.add_child(cnt)
	var rad = NumField.make("R", Color("9aa1ad"), 2, 0.25, "Radius in metres (the centre is in front of this prop)")
	rad.min_value = 0.1
	rad.max_value = 50
	rad.set_value(1.0)
	ar.add_child(rad)
	ar.add_child(_btn("Make", "Copies around a centre in front of the prop, each facing it", func(): ed.radial_array(int(cnt.value), rad.value, true)))
	box.add_child(ar)
	_repeat_section(box)
	_was(i)
	_fill_fields()


## Repeat bays / stack floors: copies of the selection stepped by its own width or height.
func _repeat_section(box: Control) -> void:
	var tog := UITheme.button("Repeat bays or floors…", "Ghost", "Copy the selection in a row (facade bays) or a stack (floors), each copy stepped by its own size")
	tog.icon = Icons.tex("chevron-right", 14, Color.WHITE)
	tog.toggle_mode = true
	tog.alignment = HORIZONTAL_ALIGNMENT_LEFT
	tog.add_theme_font_size_override("font_size", 12)
	tog.add_theme_color_override("font_color", TEXT2)
	box.add_child(tog)
	var col := UITheme.col(6)
	col.visible = false
	tog.toggled.connect(func(on):
		col.visible = on
		tog.icon = Icons.tex("chevron-down" if on else "chevron-right", 14, Color.WHITE))
	var nums := UITheme.row(6)
	var cnt = NumField.make("N", Color("9aa1ad"), 0, 1, "How many in all, the selection included")
	cnt.min_value = 2
	cnt.max_value = 40
	cnt.set_value(3)
	nums.add_child(cnt)
	var gap = NumField.make("Gap", Color("9aa1ad"), 2, 0.05, "Extra space between copies in metres (negative overlaps them)")
	gap.min_value = -5
	gap.max_value = 20
	gap.set_value(0.0)
	nums.add_child(gap)
	col.add_child(nums)
	var dirs := _grid(2)
	for d in [["Along ▸", "along", "Repeat along the prop's length (its local X): facade bays"],
			["◂ Back", "back", "Repeat the other way along its length"],
			["Across", "across", "Repeat along its depth (local Y), for meshes whose front runs that way"],
			["Up ▲", "up", "Stack copies on top: repeat a storey"]]:
		var how: String = d[1]
		dirs.add_child(_btn(d[0], d[2], func(): ed.repeat_sel(how, int(cnt.value), float(gap.value)), "Small"))
	col.add_child(dirs)
	col.add_child(UITheme.note("[color=#9aa1ad]Copies stay separate props. Dragged pieces snap to neighbouring edges; hold Alt to move freely.[/color]"))
	box.add_child(col)


func _on_more(id: int, i: int) -> void:
	match id:
		0:
			DisplayServer.clipboard_set(str(doc.state(i).model))
		1:
			ed.copy_transform()
		2:
			ed.paste_transform()
		3:
			ed.reset_sel()


## ▼ [height] ▲ Drop — the visible way to raise or lower props (keys: Shift+PgUp / Shift+PgDn, G).
func _height_row(single: bool) -> Control:
	var hr := UITheme.row(4)
	var down := _icon_btn("arrow-down", "Lower by the snap step  (Shift+PgDn)", func(): ed.nudge(Vector3(0, 0, -_z_step())))
	var up := _icon_btn("arrow-up", "Raise by the snap step  (Shift+PgUp)", func(): ed.nudge(Vector3(0, 0, _z_step())))
	hr.add_child(down)
	if single:
		var f = NumField.make("↑", AXC[2], 3, _z_step(), "Height above this floor in metres. Drag the chip or use the arrows to raise or lower.")
		f.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_wire(f, "elev")
		_f["elev"] = f
		hr.add_child(f)
	else:
		var lbl := UITheme.label("Raise or lower all", "Caption")
		lbl.add_theme_color_override("font_color", UITheme.TEXT2)
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		hr.add_child(lbl)
	hr.add_child(up)
	var drop := UITheme.button("Drop", "Ghost", "Drop onto the floor or the surface below  (G)", "arrow-down-floor")
	drop.add_theme_font_size_override("font_size", 12)
	drop.custom_minimum_size.y = 28
	drop.pressed.connect(ed.drop_sel)
	_live_drop_tip(drop)
	hr.add_child(drop)
	return hr


## Drop buttons say what the prop will land on, worked out when the pointer reaches the button.
func _live_drop_tip(b: Button) -> void:
	b.mouse_entered.connect(func():
		var list := ed.movable_sel()
		if list.is_empty():
			return
		var info := ed.ground_info(int(list[-1]))
		var where := "Lands on %s at %.2f m" % [str(info.label), float(info.top)]
		if list.size() > 1:
			where = "Each prop lands on the surface below it · the last selected lands on %s at %.2f m" % [str(info.label), float(info.top)]
		b.tooltip_text = "%s  (G)" % where)


func _z_step() -> float:
	return ed.snap_step if ed.snap else 0.05


## The floor a prop stands on: the upper floor once it's up there, else its room's floor.
func floor_base(i: int) -> float:
	var g := ed.objs[i]
	var uz := doc.upper_floor_z()
	if uz > 0.0 and g.position.z >= uz - 0.05:
		return uz
	var r := doc.room_at(g.position.x, g.position.y, g.position.z)
	return doc.floor_z(r if r >= 0 else int(doc.slots[i].room))


func _turn_step() -> float:
	return ed.SNAP_DEG if ed.snap else 1.0


func _was(i: int) -> void:
	if not doc.edits.has(i):
		return
	var s: Dictionary = doc.slots[i]
	var p: Array = s.position
	box.add_child(UITheme.note("[color=#5f6673]Originally %s at %.2f, %.2f, %.2f[/color]" % [doc.label_of(s.model), p[0], p[1], p[2]]))


## Typed or arrowed value: one undo step, only this field. Scrubbing the chip: live, one undo step at the end.
func _wire(f, key: String) -> void:
	f.committed.connect(func(v): _commit_field(key, v))
	f.scrub_started.connect(func(): ed.begin("Move" if key in ["x", "y", "z", "elev"] else ("Turn" if key == "h" else "Scale")))
	f.scrubbed.connect(func(v):
		_set_field(key, v)
		ed.slots_changed.emit([]))
	f.scrub_ended.connect(func(_v):
		var i := ed.primary()
		if i >= 0:
			ed.commit_nodes([i]))


func _commit_field(key: String, v: float) -> void:
	if _sync:
		return
	var i := ed.primary()
	if i < 0 or not doc.movable(i):
		return
	ed.begin({"x": "Move X", "y": "Move Y", "z": "Move Z", "elev": "Height", "h": "Turn", "sxy": "Scale", "sz": "Scale", "sall": "Scale"}.get(key, "Edit"))
	_set_field(key, v)
	ed.commit_nodes([i])


## Change one component of the primary prop's node, leaving everything else exactly as it is.
func _set_field(key: String, v: float) -> void:
	var i := ed.primary()
	if i < 0:
		return
	var g := ed.objs[i]
	match key:
		"x":
			g.position.x = v
		"y":
			g.position.y = v
		"z":
			g.position.z = v
		"elev":
			g.position.z = floor_base(i) + v
		"h":
			var d := deg_to_rad(v) - ed.yaw_of(i)
			g.transform.basis = Basis(Vector3(0, 0, 1), d) * g.transform.basis
		"sxy", "sz", "sall":
			var sc := g.transform.basis.get_scale()
			var q := g.transform.basis.get_rotation_quaternion()
			if key == "sxy":
				sc.x = v
				sc.y = v
			elif key == "sz":
				sc.z = v
			else:
				sc = Vector3(v, v, v)
			g.transform.basis = Basis(q).scaled(sc)


func _fill_fields() -> void:
	var i := ed.primary()
	if i < 0 or not _f.has("x"):
		return
	var g := ed.objs[i]
	_sync = true
	_f.x.set_value(g.position.x)
	_f.y.set_value(g.position.y)
	if _f.has("z"):
		_f.z.set_value(g.position.z)
	if _f.has("elev") and not _f["elev"]._scrub:
		_f["elev"].set_value(g.position.z - floor_base(i))
		_f["elev"].tooltip_text = "Height above this floor (m). Absolute Z: %.2f m" % g.position.z
	var turn := rad_to_deg(ed.yaw_of(i))
	if absf(turn - roundf(turn)) < 0.005:
		turn = roundf(turn)
	_f.h.set_value(turn)
	if not _slider_live:
		_f.hr.set_value_no_signal(turn)
	var sc := g.transform.basis.get_scale()
	if _f.has("sxy"):
		_f["sxy"].set_value(sc.x)
	if _f.has("sz"):
		_f["sz"].set_value(sc.z)
	if _f.has("sall"):
		_f["sall"].set_value(sc.x)
	if _f.has("scale_note") and is_instance_valid(_f["scale_note"]):
		_f["scale_note"].visible = absf(sc.x - 1.0) > 0.001 or absf(sc.z - 1.0) > 0.001
	_sync = false


func update_snap() -> void:
	if _f.has("hr") and is_instance_valid(_f["hr"]):
		_f["hr"].step = 15 if ed.snap else 1
	if _f.has("h") and is_instance_valid(_f["h"]):
		_f["h"].arrow_step = _turn_step()
	for ax in ["x", "y", "z", "elev"]:
		if _f.has(ax) and is_instance_valid(_f[ax]):
			_f[ax].arrow_step = ed.SNAP if ed.snap else 0.05


func _show_multi() -> void:
	var list := ed.sel.duplicate()
	var mov := ed.movable_sel()
	var counts := {}
	for i in list:
		var m: String = doc.state(i).model
		counts[m] = counts.get(m, 0) + 1
	_card_title("%d props selected" % list.size())
	var parts := []
	for m in counts.keys().slice(0, 4):
		parts.append("%d× %s" % [counts[m], doc.label_of(m)])
	var sub := _sub(", ".join(parts) + (", …" if counts.size() > 4 else ""))
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	box.add_child(sub)
	var gid := ""
	var same_group := not mov.is_empty()
	for i in mov:
		var g := ed.group_of(i)
		if g == "":
			same_group = false
			break
		if gid == "":
			gid = g
		elif gid != g:
			same_group = false
			break
	if same_group and gid != "":
		var grow := UITheme.row(6)
		grow.add_child(UITheme.chip("Sign group" if gid.begins_with("sign_") else "Wall group", UITheme.INFO, Color(UITheme.INFO, 0.14)))
		grow.add_child(UITheme.spacer())
		if gid.begins_with("sign_"):
			grow.add_child(_btn("Edit sign text", "Open Signs tool loaded with this sign", func():
				if ui and ui.has_method("edit_sign_group"):
					ui.edit_sign_group(gid), "Small"))
		grow.add_child(_btn("Ungroup", "Detach pieces so they select individually (or Alt+click)", ed.ungroup_sel, "Small"))
		box.add_child(grow)
	if mov.size() < list.size():
		box.add_child(UITheme.note("[color=#9aa1ad]%d of them are part of the building and stay put.[/color]" % (list.size() - mov.size())))
	box.add_child(overline("Align"))
	var al := _grid(4)
	for a in [["Left", "x0"], ["Centre X", "xc"], ["Right", "x1"], ["Spread X", "dx"], ["Top", "y1"], ["Centre Y", "yc"], ["Bottom", "y0"], ["Spread Y", "dy"]]:
		var how: String = a[1]
		var bt := _btn(a[0], "Distribute evenly" if how.begins_with("d") else "Align", func(): ed.align(how), "Small")
		al.add_child(bt)
	box.add_child(al)
	box.add_child(overline("Height"))
	box.add_child(_height_row(false))
	box.add_child(_btn("Match height", "Set all selected movable props to the active prop's height", func(): _match_z(mov), "Small"))
	box.add_child(overline("Turn"))
	var seg := UITheme.row(0)
	var group := ButtonGroup.new()
	for m in [["As group", "group", "Turn around the selection's centre (R)"], ["Each in place", "each", "Turn every prop where it stands (R)"]]:
		var bt := UITheme.button(m[0], "", m[2])
		bt.toggle_mode = true
		bt.button_group = group
		bt.button_pressed = ed.turn_mode == m[1]
		bt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bt.custom_minimum_size.y = 28
		var mode: String = m[1]
		bt.toggled.connect(func(on): if on: ed.turn_mode = mode)
		seg.add_child(bt)
	box.add_child(seg)
	var tr := _grid(3)
	tr.add_child(_btn("−90°", "Shift+R", func(): ed.rotate_sel(-PI / 2)))
	tr.add_child(_btn("+90°", "R", func(): ed.rotate_sel(PI / 2)))
	tr.add_child(_btn("Match", "Face the same way as the last-selected prop", ed.match_turn))
	box.add_child(tr)
	box.add_child(overline("Size"))
	var msz = NumField.make("Size", Color("9aa1ad"), 2, 0.05, "Set every selected prop to this size (mixed sizes show the first prop's)")
	msz.min_value = 0.05
	msz.max_value = 20.0
	if not mov.is_empty():
		msz.set_value(ed.objs[int(mov[0])].transform.basis.get_scale().x)
	msz.committed.connect(func(v):
		ed.begin("Scale")
		for idx in mov:
			var gg := ed.objs[idx]
			var q := gg.transform.basis.get_rotation_quaternion()
			gg.transform.basis = Basis(q).scaled(Vector3(v, v, v))
		ed.commit_nodes(mov))
	box.add_child(msz)
	box.add_child(overline("Turn all"))
	var mtn = NumField.make("↻", Color("ffd43b"), 1, _turn_step(), "Turn every selected prop to this angle (degrees)")
	if not mov.is_empty():
		mtn.set_value(rad_to_deg(ed.yaw_of(int(mov[0]))))
	mtn.committed.connect(func(v):
		if mov.is_empty():
			return
		var delta := deg_to_rad(v) - ed.yaw_of(int(mov[0]))
		ed.begin("Turn")
		for idx in mov:
			var gg := ed.objs[idx]
			gg.transform.basis = Basis(Vector3(0, 0, 1), delta) * gg.transform.basis
		ed.commit_nodes(mov))
	box.add_child(mtn)
	box.add_child(overline("Actions"))
	var g := _grid(2)
	g.add_child(_btn("Duplicate", "Ctrl+D", ed.duplicate_sel))
	var drop_all := _btn("Drop to floor", "G", ed.drop_sel)
	_live_drop_tip(drop_all)
	g.add_child(drop_all)
	g.add_child(_btn("Hide", "H: editor only", ed.view_hide_sel))
	g.add_child(_btn("Delete", "Del: frees their slots", func(): ed.delete_sel()))
	var paste := _btn("Paste turn & scale", "Ctrl+Shift+V", ed.paste_transform)
	paste.disabled = ed.clip_xf.is_empty()
	g.add_child(paste)
	g.add_child(_btn("Reset all", "Back to the original", ed.reset_sel))
	box.add_child(g)
	_repeat_section(box)
	box.add_child(UITheme.note("[color=#9aa1ad]Drag any of them to move the group. To swap their model, pick one in the Library and click Replace selected.[/color]"))


func _is_glow_prop(m: String) -> bool:
	var ml := m.to_lower()
	return LibraryPanel.is_light_model(m) or m.begins_with("kit_l_d_n") or m.begins_with("kit_l_b_n") or ml.contains("neon")


func _default_glow(m: String) -> bool:
	return m.begins_with("kit_l_d_n") or m.begins_with("kit_l_b_n") or LibraryPanel.is_light_model(m)


func _set_glows_night(slots: Array, on: bool) -> void:
	ed.begin("Glows at night")
	for idx in slots:
		var e: Dictionary = doc.edits.get(idx, {}).duplicate()
		e["glows_night"] = on
		doc.set_edit(idx, e)
	ed.after_edit(slots)
	if LiveLink.inst:
		LiveLink.inst.request_sync()


func _match_z(mov: Array) -> void:
	if mov.size() < 2:
		return
	var ref_i: int = ed.primary()
	if not (ref_i in mov):
		ref_i = int(mov[0])
	var target_z: float = ed.objs[ref_i].position.z
	ed.begin("Match Z")
	for idx in mov:
		ed.objs[idx].position.z = target_z
	ed.commit_nodes(mov)
