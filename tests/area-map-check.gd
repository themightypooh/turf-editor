## Open area map: index every block, put circles down in three places, load what's inside, write rooms.
## Run: Godot_console.exe --headless --path src/roomeditor-native --script res://tests/area-map-check.gd
extends SceneTree

var errors := 0
const OUT := "C:/Users/themi/AIScratch/mod-platform/open-area/proof"


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ", label)
	if not ok:
		errors += 1


func run() -> void:
	var t0 := Time.get_ticks_msec()
	var err := AreaIndex.ensure_index(func(text: String, _d: int, _n: int): print("INDEX ", text))
	check(err == "", "index: " + err)
	var table := AreaIndex.block_table()
	var total := 0
	for row in table:
		total += int(row.count)
	print("INDEX blocks=%d placements=%d ms=%d" % [table.size(), total, Time.get_ticks_msec() - t0])
	check(total > 1300000, "more than 1.3 million placements indexed (%d in %d cells)" % [total, table.size()])

	## Spots picked on the poster, converted to game metres the same way the map does.
	var spots := [
		["shop", Vector2(-211.3, 2240.3), 40.0],
		["airport", AreaIndex.map_to_game(Vector2(1580, 2155)), 80.0],
		["key-lento", AreaIndex.map_to_game(Vector2(1620, 3110)), 80.0],
	]
	var summary := []
	for s in spots:
		var name := str(s[0])
		var c: Vector2 = s[1]
		var r := float(s[2])
		var t := Time.get_ticks_msec()
		var n := AreaIndex.count_near(c, r)
		var recs := AreaIndex.load_near(c, r)
		var load_ms := Time.get_ticks_msec() - t
		check(n > 0 and recs.size() >= n, "%s: circle (%.0f, %.0f) r=%d counts %d, loads %d records in %d ms" % [name, c.x, c.y, int(r), n, recs.size(), load_ms])
		var far := 0
		var models := {}
		for rec in recs:
			var p: Array = rec.position
			var reach := r + 0.01
			if str(rec.kind) == "entity":
				reach += AreaIndex.footprint(int(rec.archetype)) * maxf(absf(float(rec.scale[0])), absf(float(rec.scale[1])))
			if Vector2(float(p[0]), float(p[1])).distance_to(c) > reach:
				far += 1
			models[str(rec.model)] = int(models.get(str(rec.model), 0)) + 1
		check(far == 0, "%s: every loaded object reaches into the circle" % name)
		var named := 0
		for m in models:
			if not str(m).begins_with("unk_"):
				named += int(models[m])
		var dest := OUT.path_join("area-" + name)
		var z := float(recs[0].position[2]) if not recs.is_empty() else 0.0
		err = AreaIndex.materialize(recs, [c.x, c.y, z], r, dest, "", "Proof " + name, true)
		check(err == "", "%s: room written to %s %s" % [name, dest, err])
		var doc = RoomDoc.read_json(dest.path_join("interior.json"), {})
		var slots: Array = doc.get("slots", []) if typeof(doc) == TYPE_DICTIONARY else []
		var entities := 0
		for rec in recs:
			if str(rec.kind) == "entity":
				entities += 1
		## Interior markers (kind landmark) locate an interior; rooms hold only placed objects.
		check(slots.size() == entities, "%s: room has %d slots for %d placed objects" % [name, slots.size(), entities])
		var src = RoomDoc.read_json(dest.path_join("source.json"), {})
		var res: Dictionary = src.get("resources", {}) if typeof(src) == TYPE_DICTIONARY else {}
		var files_ok := not res.is_empty()
		for k in res:
			files_ok = files_ok and FileAccess.file_exists(dest.path_join(str(res[k].file)))
		check(files_ok, "%s: room holds its %d original map files" % [name, res.size()])
		var top := models.keys()
		top.sort_custom(func(a, b): return models[a] > models[b])
		print("MODELS %s named=%d/%d top=%s" % [name, named, recs.size(), str(top.slice(0, 8))])
		summary.append({"spot": name, "center": [c.x, c.y], "radius": r, "count": n, "loaded": recs.size(), "named": named, "load_ms": load_ms, "top_models": top.slice(0, 12), "room": dest})
	RoomDoc.write_json(OUT.path_join("summary.json"), {"errors": errors, "spots": summary})
	print("AREA-MAP-CHECK ", "PASS" if errors == 0 else "FAIL (%d)" % errors)
	quit(1 if errors else 0)
