## Building tab: where a building of our own stands in the world (anchor X/Y/Z/heading) and its front door.
class_name BuildingPanel
extends ScrollContainer

var ui
var ed: Editor
var doc: RoomDoc
var box: VBoxContainer
var _timer: Timer
const NumField := preload("res://app/num_field.gd")
var _door_thumbs := {}
var _live_seen := ""


func setup(owner_ui, editor: Editor) -> void:
	ui = owner_ui
	ed = editor
	doc = ed.doc
	horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box = UITheme.col(10)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(UITheme.margin(box))
	_timer = Timer.new()
	_timer.one_shot = true
	_timer.timeout.connect(render)
	add_child(_timer)
	ed.slots_changed.connect(func(_l): _changed())
	ed.lists_changed.connect(_changed)
	ui.thumbs.thumb_ready.connect(func(m, t):
		var tr = _door_thumbs.get(m)
		if t and tr != null and is_instance_valid(tr):
			tr.texture = t)
	render()


func _changed() -> void:
	if is_instance_valid(_timer) and _timer.is_inside_tree():
		_timer.start(0.3)


func doorway() -> Variant:
	return RoomBuild.find_doorway(doc)


func frame() -> Dictionary:
	return RoomBuild.frame(doc)


func door_model() -> String:
	return str(doc.source.get("doorway", {}).get("door_model", RoomDoc.DOOR_MODEL))


func door_slot() -> int:
	var ds = doc.source.get("doorway", {}).get("door_slot")
	if ds == null:
		return -1
	var i := int(ds)
	return i if i >= 0 and i < doc.n else -1


## Place or refit the door leaf in the opening of the door wall panel (hinge at x=0, leaf along +X).
func place_door(dw: Dictionary, model: String) -> int:
	var leaf := float(RoomDoc.DOOR_MODELS.get(model, 1.25))
	var yaw_rad := deg_to_rad(float(dw.yaw))
	var wall: Array = doc.state(dw.slot).position
	var pos := RoomDoc.round_arr([
		float(wall[0]) - leaf / 2.0 * cos(yaw_rad),
		float(wall[1]) - leaf / 2.0 * sin(yaw_rad),
		0.0,
	])
	var ds := door_slot()
	if ds >= 0:
		var st := doc.state(ds)
		if st.hidden or st.locked:
			ds = -1
	if ds >= 0:
		doc.set_edit(ds, {
			"model": model,
			"position": pos,
			"rotation": RoomDoc.yaw_q(yaw_rad),
			"hidden": false,
			"scale": [1.0, 1.0],
		})
		ed.refresh(ds)
	else:
		ds = ed.place_model(model, pos, yaw_rad)
	return ds


func set_door_model(m: String) -> void:
	var dw = doorway()
	if dw == null:
		return
	ed.begin("Door style")
	var ds := place_door(dw, m)
	ed.after_edit([ds] if ds >= 0 else [])
	_save_entrance(null, {"door_slot": ds if ds >= 0 else null, "door_model": m})


func _save_entrance(anchor: Variant, doorway_d: Variant, quiet := false) -> bool:
	if not ed.save(false):
		ui.toast("[b]Not saved[/b]\nThe layout save failed first.", "err", 0)
		return false
	var why := doc.save_entrance(anchor, doorway_d)
	if why != "":
		ui.toast("[b]Not saved[/b]\n" + why, "err", 0)
		return false
	render()
	if ui.view3d:
		ui.view3d.refresh_all()
	if ui.plan:
		ui.plan.queue_redraw()
	if not quiet:
		ui.toast("Saved.", "ok", 3000)
	if LiveLink.inst:
		LiveLink.inst.request_sync()
	return true


## The game link came up or went away: redraw the in-game card (not while typing in a field).
func live_changed() -> void:
	var L := LiveLink.inst
	var s := "" if L == null else "%s|%s" % [L.state, L.have_player]
	if s == _live_seen:
		return
	_live_seen = s
	var fo := get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	if fo is LineEdit:
		return
	_changed()


func render() -> void:
	for c in box.get_children():
		c.queue_free()
	doc.reload_source()
	if doc.kind == "sky":
		var o: Array = doc.source.get("world", {}).get("origin", [])
		var pts := PackedStringArray()
		for v in o:
			pts.append("%.1f" % float(v))
		box.add_child(UITheme.note("A room in the sky at %s. It has no front door: make a [b]Building[/b] to walk in from the street." % ", ".join(pts)))
		return
	if doc.kind != "building":
		box.add_child(UITheme.note("This is one of the game's interiors: it stands where the game put it."))
		return

	var fr := frame()
	var dw = doorway()
	var dm := door_model()
	var ds := door_slot()

	# ---- where it stands
	var st_row := UITheme.row(8)
	st_row.add_child(Inspector.overline("Where it stands"))
	var spc := Control.new()
	spc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	st_row.add_child(spc)
	var pill := Label.new()
	pill.text = "Placed" if fr.placed else "Not placed yet"
	pill.add_theme_font_size_override("font_size", 11)
	pill.add_theme_color_override("font_color", Color("3ecf8e") if fr.placed else Color("f5b041"))
	var pc := Color("3ecf8e") if fr.placed else Color("f5b041")
	var ps := UITheme.frame(Color(pc, 0.14), Color(pc, 0.5), Vector4(8, 2, 8, 2))
	pill.add_theme_stylebox_override("normal", ps)
	st_row.add_child(pill)
	box.add_child(st_row)
	var lbl := Label.new()
	lbl.text = "The front door's spot on the map (world metres) and the way it faces."
	lbl.add_theme_font_size_override("font_size", 12)
	lbl.add_theme_color_override("font_color", Color("9aa1ad"))
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(lbl)

	var xyz := UITheme.row(6)
	var fields := []
	var origin: Array = fr.origin
	for k in 3:
		# exact values: a field never rounds, so Save without typing leaves the building where it is
		var f = NumField.make(["X", "Y", "Z"][k], Inspector.AXC[k], 2, [0.1, 0.1, 0.05][k], ["East-west", "North-south", "Ground height at the door"][k])
		f.decimals = 3 if absf(float(origin[k]) - snappedf(float(origin[k]), 0.01)) > 1e-6 else 2
		f.set_value(float(origin[k]))
		fields.append(f)
		xyz.add_child(f)
	box.add_child(xyz)

	var hrow := UITheme.row(6)
	var hf = NumField.make("Facing (°)", Color("9aa1ad"), 1, 1.0, "The direction you look when you walk in, in degrees: same style as the X / Y / Z fields")
	hf.decimals = 3 if absf(float(fr.yaw_deg) - snappedf(float(fr.yaw_deg), 0.1)) > 1e-6 else 1
	hf.set_value(float(fr.yaw_deg))
	hrow.add_child(hf)
	var save_btn := UITheme.button("Save position", "Primary")
	save_btn.custom_minimum_size.y = 32
	save_btn.pressed.connect(func():
		var o := [fields[0].value, fields[1].value, fields[2].value]
		var same: bool = fr.placed and absf(float(fr.yaw_deg) - hf.value) < 1e-9
		for k in 3:
			same = same and absf(float(origin[k]) - o[k]) < 1e-9
		if same:
			ui.toast("Position unchanged.", "", 2000)
			return
		_save_entrance({"origin": o, "yaw_deg": hf.value}, null))
	hrow.add_child(save_btn)
	box.add_child(hrow)

	# ---- place it in the running game
	var how := UITheme.col(8)
	var ht := Label.new()
	ht.text = "Place it in the game" if not fr.placed else "Move it in the game"
	ht.add_theme_font_size_override("font_size", 13)
	how.add_child(ht)
	var L := LiveLink.inst
	var live: bool = L != null and L.is_live()
	if not live:
		var why := "Start the game and the editor connects by itself. Then walk to the spot and come back here." if L != null and L.state == "waiting" \
				else "The game link isn't installed yet: use [b]Build & install[/b] once, then start the game."
		how.add_child(UITheme.note(("[color=#f5b041]Not placed yet — the game will spawn it at 0, 0, 0.[/color]\n" if not fr.placed else "") +
				"[color=#9aa1ad]%s[/color]" % why))
	else:
		how.add_child(UITheme.note("[color=#9aa1ad]Walk to the spot in game, then:[/color]"))
	var here := UITheme.button("Use my spot in the game", "Primary", "Front door at your feet, facing the way you look", "map-pin")
	here.custom_minimum_size.y = 34
	here.disabled = not live
	here.pressed.connect(func(): ui.live_place_here())
	how.add_child(here)
	var type_btn := UITheme.button("Type coordinates", "Small", "Jump to the X / Y / Z fields above and type the spot, then Save position")
	type_btn.pressed.connect(func(): (fields[0] as Control).grab_focus())
	how.add_child(type_btn)
	if fr.placed:
		# nudge pad: steps in the building's own frame, live in game
		var pad := GridContainer.new()
		pad.columns = 4
		pad.add_theme_constant_override("h_separation", 4)
		pad.add_theme_constant_override("v_separation", 4)
		var step := 0.25
		for spec in [["Forward", 1, 0, 0, 0], ["Back", -1, 0, 0, 0], ["Left", 0, -1, 0, 0], ["Right", 0, 1, 0, 0],
				["Turn left", 0, 0, 0, 5], ["Turn right", 0, 0, 0, -5], ["Up", 0, 0, 1, 0], ["Down", 0, 0, -1, 0]]:
			var b := UITheme.button(spec[0], "Small")
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			b.tooltip_text = "%s (%s). Shift: bigger step" % [spec[0], "5°" if spec[4] != 0 else ("0.05 m" if spec[3] != 0 else "%.2f m" % step)]
			var sp: Array = spec
			b.pressed.connect(func():
				var big := Input.is_key_pressed(KEY_SHIFT)
				var m := 8.0 if big else 1.0
				ui.live_nudge(sp[1] * step * m, sp[2] * step * m, sp[3] * (0.5 if big else 0.05), sp[4] * (9.0 if big else 1.0)))
			pad.add_child(b)
		how.add_child(pad)
		var go := UITheme.button("Take me there", "", "Teleport to the front door, looking in", "arrow-right")
		go.disabled = not live
		go.pressed.connect(func(): ui.live_go_inside())
		how.add_child(go)
	box.add_child(Inspector.card(how))

	# ---- front door
	box.add_child(Inspector.overline("Front door"))
	if dw == null:
		box.add_child(UITheme.note("[color=#f5b041]No front wall with a door opening is visible.[/color] Undo a delete, or make the building again."))
		return

	var arrival := UITheme.button("Preview arrival", "Small", "Look in through the front door at player eye height")
	arrival.pressed.connect(ui.preview_arrival)
	box.add_child(arrival)
	var dlbl := Label.new()
	dlbl.text = "Door style (it swings in game)"
	dlbl.add_theme_font_size_override("font_size", 12)
	dlbl.add_theme_color_override("font_color", Color("9aa1ad"))
	box.add_child(dlbl)
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	var group := ButtonGroup.new()
	for m in RoomDoc.DOOR_MODELS.keys():
		var b := Button.new()
		b.toggle_mode = true
		b.button_group = group
		b.button_pressed = m == dm
		b.focus_mode = Control.FOCUS_NONE
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size = Vector2(0, 98)
		b.tooltip_text = "%s\n%s · leaf %.2f m" % [_door_name(m), m, float(RoomDoc.DOOR_MODELS[m])]
		var v := UITheme.col(2)
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 6)
		var tr := TextureRect.new()
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tr.custom_minimum_size = Vector2(0, 52)
		tr.texture = ui.thumbs.get_thumb(m)
		var tm: String = m
		_door_thumbs[tm] = tr
		v.add_child(tr)
		var nl := Label.new()
		nl.text = _door_name(m)
		nl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		nl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		nl.add_theme_font_size_override("font_size", 11)
		nl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		v.add_child(nl)
		var hl := Label.new()
		hl.text = "right hinge" if tm.ends_with("_r") else ("left hinge" if tm.ends_with("_l") else "two leaves")
		hl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		hl.add_theme_font_size_override("font_size", 10)
		hl.add_theme_color_override("font_color", Color("5f6673"))
		v.add_child(hl)
		b.add_child(v)
		b.pressed.connect(func(): if tm != door_model() or door_slot() < 0: set_door_model(tm))
		grid.add_child(b)
	box.add_child(grid)

	var btns := UITheme.row(6)
	var sel_btn := UITheme.button("Select the door")
	sel_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sel_btn.disabled = ds < 0
	sel_btn.pressed.connect(func():
		var d := door_slot()
		if d >= 0:
			ui.set_tab("prop")
			ed.select([d], "set", true))
	btns.add_child(sel_btn)

	var refit_btn := UITheme.button("Re-centre door", "", "Put the door back in the middle of the opening")
	refit_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	refit_btn.pressed.connect(func(): set_door_model(door_model()))
	btns.add_child(refit_btn)
	box.add_child(btns)

	if ds < 0:
		box.add_child(UITheme.note("[color=#f5b041]There's no door in the opening yet.[/color] Pick a style above."))
	if dm.begins_with("prop_am_door_comind"):
		box.add_child(UITheme.note("[color=#5f6673]The editor shows a stand-in for this game door. Its width and hinge side are assumed: check in game.[/color]"))


func _door_name(m: String) -> String:
	var n := RoomDoc.door_label(m, false)
	return n if n != "" else doc.label_of(m)
