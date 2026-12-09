## Headless check for building styles (archetype kits v3-v5): stacking on a wall, rooftop packing,
## the 4 m fit rule, the Asset Browser's Building styles cards, and that styles never write trims.
## Run: Godot_console.exe --headless --path . -s res://tests/turf-styles-check.gd -- <scratch_dir>
extends SceneTree

var errors := 0
var scratch := "C:/Users/themi/AppData/Local/Temp/turf-styles-check"


func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	if a.size() >= 1:
		scratch = a[0]
	run.call_deferred()


func check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ", label)
	if not ok:
		errors += 1


func keys_of(doc: RoomDoc) -> Array:
	return (Exterior.pieces(doc).pieces as Array).map(func(p): return str(p.key))


func models_with(doc: RoomDoc, prefix: String) -> Array:
	return (Exterior.pieces(doc).pieces as Array).filter(func(p): return str(p.model).begins_with(prefix))


func run() -> void:
	root.size = Vector2i(1280, 720)
	LiveLink.dir_override = scratch.path_join("no-game")
	var live := LiveLink.new()
	root.add_child(live)
	var shell := Control.new()
	shell.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shell.theme = UITheme.make()
	root.add_child(shell)
	var path := scratch.path_join("rooms-%d" % Time.get_ticks_usec()).path_join("sty")
	check(RoomCreator.create(path, Vector3(16, 12, 4), "sty", "building").is_empty(), "styles test building created")
	var ui := EditorUI.new()
	shell.add_child(ui)
	check(ui.open_room(path).is_empty(), "styles test building opened")
	ui.set_mode("props")
	await process_frame
	var doc := ui.doc

	# --- sizes come from the GLB bounds
	var sz := Exterior.kit_model_size("kit_bld_a5_neonwave")
	check(absf(sz.x - 3.7) < 0.05 and sz.z > 0.2, "attachment size read from its GLB (%s)" % sz)
	check(Exterior.style_fits("kit_bld_a5_neonwave", 4.0) and not Exterior.style_fits("kit_bld_a5_neonwave", 2.0), "a 3.7 m attachment fits a 4 m piece, not a 2 m one")
	check(Exterior.style_fits("kit_bld_a5_intercom", 2.0), "a 1.1 m intercom fits a 2 m piece")

	# --- pick a 4 m straight wall piece
	var seg4: Dictionary = {}
	var seg2: Dictionary = {}
	for seg in Exterior.segments(doc):
		if seg.is_diag:
			continue
		if seg4.is_empty() and float(seg.length) >= 3.9 and not seg.is_door:
			seg4 = seg
		if seg2.is_empty() and float(seg.length) < 2.5:
			seg2 = seg
	check(not seg4.is_empty(), "found a 4 m wall piece")

	# --- legacy single strings still build
	doc.source["exterior"] = {"version": 1, "segments": {str(seg4.segkey): {"arch3": "pharmacy", "arch5": "neonwave"}}}
	check(models_with(doc, "kit_bld_a3_pharmacy").size() == 1 and models_with(doc, "kit_bld_a5_neonwave").size() == 1, "older rooms with one style per field still build")

	# --- apply through the editor: stack, replace, remove; trims untouched
	ui._select_wall_side([str(seg4.segkey)])
	var tg: Array = ui.wall_targets()
	check(tg.size() >= 1, "wall selected (%d pieces)" % tg.size())
	ui.apply_wall_styles(tg, [["arch5", "cctvpair"], ["arch5", "bikerack"], ["arch4", "ductrun"]])
	var cfg: Dictionary = doc.source.exterior.segments[str(seg4.segkey)]
	check(Exterior.style_list(cfg.get("arch5")) == ["neonwave", "cctvpair", "bikerack"], "attachments stack on one piece (%s)" % [cfg.get("arch5")])
	check(models_with(doc, "kit_bld_a5_").filter(func(p): return Vector2(p.pos.x, p.pos.y).distance_to(Vector2(seg4.pos.x, seg4.pos.y)) < 0.01).size() == 3, "three attachments emitted on that piece")
	check(Exterior.style_list(cfg.get("arch4")) == ["ductrun"], "a wall element is added alongside")
	ui.apply_wall_styles(tg, [["arch3", "bank"]])
	check(str(doc.source.exterior.segments[str(seg4.segkey)].get("arch3")) == "bank", "a wall style replaces the previous wall style")
	check(not doc.source.exterior.segments[str(seg4.segkey)].has("trims") or (doc.source.exterior.segments[str(seg4.segkey)].trims as Dictionary).is_empty(),
		"applying styles writes no trim")
	ui.ed.undo()
	check(str(doc.source.exterior.segments[str(seg4.segkey)].get("arch3")) == "pharmacy", "one undo restores the previous wall style")
	ui.apply_wall_styles(tg, [["arch5", "bikerack"]], true)
	check(not Exterior.style_list(doc.source.exterior.segments[str(seg4.segkey)].get("arch5")).has("bikerack"), "remove takes just that attachment off")

	# --- Inspector apply row for styles does not write trims either
	ui.ext_panel.arch5_part = "sconcrow"
	ui.ext_panel.arch3_style = ""
	ui.ext_panel.arch4_part = ""
	ui._select_wall_side([str(seg4.segkey)])
	ui._apply_ext_targets("styles", ui.wall_targets())
	var cfg2: Dictionary = doc.source.exterior.segments[str(seg4.segkey)]
	check(Exterior.style_list(cfg2.get("arch5")).has("sconcrow"), "Apply building style adds the chosen attachment")
	check(not cfg2.has("trims") or (cfg2.trims as Dictionary).is_empty(), "Apply building style leaves trims alone")
	ui.ext_panel.arch5_part = ""

	# --- 2 m pieces refuse wide styles
	if not seg2.is_empty():
		check(ui._validate_ext_target("arch5", seg2, {"code": "neonwave"}) != "", "a 3.7 m attachment is refused on a 2 m piece")
		check(ui._validate_ext_target("arch5", seg2, {"code": "intercom"}) == "", "a narrow intercom is allowed on a 2 m piece")
		doc.source.exterior.segments[str(seg2.segkey)] = {"arch5": ["neonwave"]}
		var r := Exterior.pieces(doc)
		check(not (r.pieces as Array).any(func(p): return str(p.key).begins_with("arch5:%s:" % seg2.segkey)) and (r.warnings as Array).any(func(w): return str(w).contains("4 m wall piece")),
			"a stored too-wide style is skipped with a warning, not overhung")
		doc.source.exterior.segments.erase(str(seg2.segkey))
	else:
		print("SKIP no 2 m piece in this footprint")

	# --- roof: several styles packed side by side, no overlaps, toggle on and off
	for pair in [["arch3", "wtower"], ["arch4", "satdish"], ["arch4", "cooltwr"], ["arch4", "cellmast"]]:
		check(ui.toggle_roof_style(pair[0], pair[1]), "roof %s added" % pair[1])
	var roofp: Array = models_with(doc, "kit_bld_a3_wtower") + models_with(doc, "kit_bld_a4_")
	roofp = roofp.filter(func(p): return str(p.key).begins_with("roof:style:"))
	check(roofp.size() == 4, "four rooftop styles placed (%d)" % roofp.size())
	var rects: Array = Exterior.roof_rects_from_doc(doc).rects
	var boxes := []
	var inside := true
	for p in roofp:
		var s := Exterior.kit_model_size(str(p.model))
		var b := Rect2(Vector2(p.pos.x - s.x / 2.0, p.pos.y - s.y / 2.0), Vector2(s.x, s.y))
		boxes.append(b)
		if not rects.any(func(rc): return (rc as Rect2).grow(0.01).encloses(b)):
			inside = false
	var overlap := false
	for i in boxes.size():
		for j in range(i + 1, boxes.size()):
			if (boxes[i] as Rect2).grow(-0.01).intersects(boxes[j]):
				overlap = true
	check(inside and not overlap, "rooftop styles sit inside the roof and do not overlap")
	check(not ui.toggle_roof_style("arch4", "satdish"), "clicking a rooftop style again removes it")
	check(Exterior.style_list(doc.source.exterior.roof.get("arch4")) == ["cooltwr", "cellmast"], "the other rooftop styles stay")
	var packed := Exterior.pack_roof([Rect2(0, 0, 5, 5)], ["kit_bld_a4_skylt", "kit_bld_a3_helipad"])
	check(packed.placed.size() == 0 or packed.skipped.size() >= 1, "a roof too small for everything reports what did not fit")

	# --- Asset Browser cards
	var lib = ui.library
	var styles: Array = lib._facade_parts.keys().filter(func(k): return str(lib._facade_parts[k].category) == "Building Styles")
	var n3 := BuildKitArchetypesV3.ARCHETYPES.size()
	var n45 := BuildKitArchetypesV4.PARTS.size() + BuildKitArchetypesV5.PARTS.size()
	check(styles.size() == lib.STYLE_OPENINGS.size() + n3 + n45, "every opening, style, element, attachment and rooftop piece has a card (%d)" % styles.size())
	var missing_thumb_model := styles.filter(func(k): return not FileAccess.file_exists(BuildKit.kit_dir().path_join(str(lib._facade_parts[k].thumb) + ".glb")))
	check(missing_thumb_model.is_empty(), "every card's preview model exists (%s)" % [missing_thumb_model.slice(0, 4)])
	lib.set_quick_filter("Building Styles")
	await process_frame
	check(lib._grid.item_count == styles.size(), "Building styles lists all its cards (%d)" % lib._grid.item_count)
	lib._select_tree("top", "Building Styles", "Wall attachments")
	await process_frame
	check(lib._grid.item_count == BuildKitArchetypesV5.PARTS.size(), "the Wall attachments group shows just the attachments (%d)" % lib._grid.item_count)
	# a card click applies to the selected wall
	ui._select_wall_side([str(seg4.segkey)])
	ui.choose_facade_asset(lib._facade_parts["style:arch5:juliet"])
	check(Exterior.style_list(doc.source.exterior.segments[str(seg4.segkey)].get("arch5")).has("juliet"), "clicking an attachment card adds it to the selected wall")
	ui.choose_facade_asset(lib._facade_parts["style:arch4:skylt"])
	check(Exterior.style_list(doc.source.exterior.roof.get("arch4")).has("skylt"), "clicking a rooftop card adds it to the roof")
	ui.choose_facade_asset(lib._facade_parts["style:open:ctw"])
	var bays: Array = doc.source.exterior.segments[str(seg4.segkey)].get("bays", [])
	check(not bays.is_empty() and str(bays[0].kind) == "ctw", "clicking the Curtain wall card puts a curtain wall on the selected wall")

	ui.queue_free()
	await process_frame
	print("RESULT ", "PASS" if errors == 0 else "FAIL (%d)" % errors)
	quit(0 if errors == 0 else 1)
