## Headless check: the hashes match known-good values, and Build output matches each room's saved spawns.json.
##   godot --headless --path src\roomeditor-native --script res://tests/check_build.gd
extends SceneTree


func _init() -> void:
	var bad := 0
	# name64 against vicerpf's own output
	for pair in [["bld_floor_4m", "0x495EBB10B693BEEA"], ["a", "0x85555565F6597889"], ["prop_am_door_comind_01a_r", ""], ["a_name_longer_than_sixteen_bytes_x", ""]]:
		var got := RoomBuild.hex64(RoomBuild.name64(pair[0]))
		print("name64 %s = %s %s" % [pair[0], got, "" if pair[1] == "" else ("ok" if got == pair[1] else "WRONG, want " + pair[1])])
		if pair[1] != "" and got != pair[1]:
			bad += 1
	print("joaat bld_floor_4m = 0x%08X (want 0xD9B8FA23)" % RoomBuild.joaat("bld_floor_4m"))
	if RoomBuild.joaat("bld_floor_4m") != 0xD9B8FA23:
		bad += 1

	# spawns.json of every building / sky room against the room's saved copy
	for room in RoomDoc.list_rooms():
		var doc := RoomDoc.new()
		doc.open_dir(RoomDoc.rooms_dir().path_join(room))
		if not doc.kind in ["building", "sky"]:
			continue
		var want = RoomDoc.read_json(doc.work.path_join("spawns.json"))
		var got: Dictionary = RoomBuild.spawns_doc(doc)[0]
		var diffs := _diff_spawns(want, got)
		print("%s: %d spawns, %s" % [room, got.spawns.size(), "same as saved" if diffs.is_empty() else "%d differences" % diffs.size()])
		for d in diffs.slice(0, 6):
			print("   ", d)
		bad += diffs.size()

	print("RESULT: ", "PASS" if bad == 0 else "FAIL (%d)" % bad)
	quit(0 if bad == 0 else 1)


func _diff_spawns(want: Variant, got: Dictionary) -> Array:
	var out := []
	if typeof(want) != TYPE_DICTIONARY:
		return ["no saved spawns.json to compare"]
	for k in ["room", "kind", "placed"]:
		if str(want.get(k)) != str(got.get(k)):
			out.append("%s: %s vs %s" % [k, want.get(k), got.get(k)])
	var ws: Array = want.get("spawns", [])
	var gs: Array = got.spawns
	if ws.size() != gs.size():
		out.append("count %d vs %d" % [ws.size(), gs.size()])
	for i in mini(ws.size(), gs.size()):
		var a: Dictionary = ws[i]
		var b: Dictionary = gs[i]
		if a.slot != b.slot or a.model != b.model or str(a.get("key", "")).to_upper().replace("0X", "0x") != b.key or a.get("door", false) != b.get("door", false):
			out.append("slot %s: %s %s vs %s %s" % [a.slot, a.model, a.get("key"), b.model, b.key])
		for k in 3:
			if absf(float(a.world[k]) - float(b.world[k])) > 2e-4:
				out.append("slot %s world %s vs %s" % [a.slot, a.world, b.world])
				break
		var dh := absf(fposmod(float(a.heading_deg) - float(b.heading_deg) + 180.0, 360.0) - 180.0)
		if dh > 1e-3:
			out.append("slot %s heading %s vs %s" % [a.slot, a.heading_deg, b.heading_deg])
	if want.has("doorway") or got.has("doorway"):
		var a: Dictionary = want.get("doorway", {})
		var b: Dictionary = got.get("doorway", {})
		for k in ["wall_slot", "door_slot", "heading_out_deg", "heading_in_deg"]:
			var num: bool = typeof(a.get(k)) in [TYPE_FLOAT, TYPE_INT] and typeof(b.get(k)) in [TYPE_FLOAT, TYPE_INT]
			if (num and absf(float(a.get(k)) - float(b.get(k))) > 1e-3) or (not num and str(a.get(k)) != str(b.get(k))):
				out.append("doorway %s: %s vs %s" % [k, a.get(k), b.get(k)])
	return out
