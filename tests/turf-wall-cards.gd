extends SceneTree
const OUT := "C:/Users/themi/AIScratch/mod-platform/turf-finish"
var errors := 0
func _initialize() -> void:
	run.call_deferred()
func check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ", label)
	if not ok:
		errors += 1
func snap(n: String) -> void:
	await create_timer(1.0).timeout
	await process_frame
	root.get_texture().get_image().save_png(OUT.path_join(n))
func styles_of(ui, targets: Array) -> Array:
	var segcfg: Dictionary = ui.doc.source.get("exterior", {}).get("segments", {})
	var out := []
	for t in targets:
		out.append(str(segcfg.get(str(t.segkey), {}).get("style", "")))
	return out
func run() -> void:
	root.size = Vector2i(1280, 720)
	var shell := Control.new()
	shell.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shell.theme = UITheme.make()
	root.add_child(shell)
	var ui := EditorUI.new()
	shell.add_child(ui)
	check(ui.open_room(OUT.path_join("fx")) == "", "open")
	await create_timer(3.0).timeout
	ui.set_mode("props")
	ui.focus_outside()
	# pick the side with the most pieces (front wall split by the door)
	var best := {}
	var best_n := 0
	for s in Exterior.segments(ui.doc):
		if s.is_door or int(s.floor) != 0:
			continue
		ui._select_wall(s)
		if ui.wall_targets().size() > best_n:
			best_n = ui.wall_targets().size()
			best = s
	ui._select_wall(best)
	var targets: Array = ui.wall_targets()
	print("side=", ui.wall_name_of(best), " pieces=", targets.size())
	check(targets.size() >= 2, "a side with several pieces is selected")
	await snap("f1-card.png")
	ui.ext_panel._open_finish_picker()
	await create_timer(1.0).timeout
	ui.ext_panel._finish_pop.get_texture().get_image().save_png(OUT.path_join("f2-picker.png"))
	check(ui.ext_panel._finish_pop.visible, "Finish card opens the picker")
	var before := styles_of(ui, targets)
	ui.ext_panel._finish_pop.hide()
	ui.ext_panel.apply_finish_to_selection("stnw")
	var after := styles_of(ui, targets)
	check(after.all(func(x): return x == "stnw"), "every piece got Limestone %s" % [after])
	check(ui.ext_panel._sum_rows.finish.value.text == "Limestone", "card shows Limestone")
	await snap("f3-applied.png")
	ui._do_undo()
	check(styles_of(ui, targets) == before, "one undo restores all pieces")
	# ---- Windows card
	var seg := func(t): return ui.doc.source.get("exterior", {}).get("segments", {}).get(str(t.segkey), {})
	ui.ext_panel._open_windows_picker()
	await create_timer(1.5).timeout
	ui.ext_panel._finish_pop.get_texture().get_image().save_png(OUT.path_join("f4-windows.png"))
	ui.ext_panel._finish_pop.hide()
	var part_w: Dictionary = ui.library._facade_parts["kit_bld_wn_tal_wht"]
	ui.ext_panel._apply_part(part_w)
	var ok_w := true
	for t in targets:
		var fk: Array = seg.call(t).get("fakes", [])
		if fk.is_empty() or str(fk[0].get("type")) != "tal":
			ok_w = false
	check(ok_w, "Tall window on every piece (layout permitting)")
	ui.ext_panel._clear_windows(targets)
	var none_w := true
	for sg in Exterior.segments(ui.doc):
		if int(sg.floor) == 0 and ui.wall_name_of(sg) == ui.wall_name_of(best) and (seg.call(sg).has("bays") or seg.call(sg).has("fakes")):
			none_w = false
			print("left window on ", sg.segkey, " ", seg.call(sg))
	check(none_w, "No windows clears every piece")
	check(ui.ext_panel._sum_rows.opening.value.text == "None", "Windows card says None")
	# ---- Trim card
	ui.ext_panel._clear_trims(targets)
	ui.ext_panel._open_trims_picker()
	await create_timer(1.5).timeout
	ui.ext_panel._finish_pop.get_texture().get_image().save_png(OUT.path_join("f5-trim.png"))
	ui.ext_panel._finish_pop.hide()
	var part_t: Dictionary = ui.library._facade_parts["kit_bld_tr_bnd_4_stn"]
	ui.ext_panel._toggle_trim(part_t, false)
	print("pieces now ", ui.wall_targets().size())
	var live := {}
	for sg in Exterior.segments(ui.doc):
		live[str(sg.segkey)] = sg
	var side_now := 0
	for sg in live.values():
		if int(sg.floor) == 0 and ui.wall_name_of(sg) == ui.wall_name_of(best):
			side_now += 1
	check(ui.wall_targets().all(func(t): return live.has(str(t.segkey))) and ui.wall_targets().size() == side_now, "selection tracks the wall's current pieces (%d/%d)" % [ui.wall_targets().size(), side_now])
	check(ui.wall_targets().all(func(t): return seg.call(t).get("trims", {}).has("bnd")), "Band trim on every piece")
	ui.ext_panel._toggle_trim(part_t, true)
	check(ui.wall_targets().all(func(t): return not seg.call(t).get("trims", {}).has("bnd")), "Band trim removed from every piece")
	ui._select_wall(best)
	await snap("f6-card.png")
	quit(errors)
