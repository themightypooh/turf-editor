## Rebuild the shop area from the index with the meshes now on disk, and keep the +1 m edit.
extends SceneTree

const ID := "nm1/nm_01b_hd_5_45_61#46"


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var err := AreaIndex.ensure_index()
	if err != "":
		print("INDEX ", err)
		quit(1)
		return
	var records := AreaIndex.load_index()
	var meter := {}
	for rec in records:
		if str(rec.get("id", "")) == ID:
			meter = rec
			break
	if meter.is_empty():
		print("MISSING METER")
		quit(1)
		return
	var dest := RoomDoc.rooms_dir().path_join("nm01b-shop")
	err = AreaIndex.materialize_building(records, AreaIndex.SHOP_DOOR, dest, "", "nm01b shop")
	print("MATERIALIZE ", err)
	var doc := RoomDoc.new()
	var open_err := doc.open_dir(dest)
	print("OPEN ", open_err, " slots ", doc.n)
	var names := {}
	for s in doc.slots:
		names[str(s.model)] = true
	print("MODELS")
	for n in names:
		print(n)
	print("MESH ", _count(doc))
	quit(0)


func _count(doc: RoomDoc) -> String:
	var have := 0
	var miss := 0
	var seen := {}
	for s in doc.slots:
		var m := str(s.model)
		if seen.has(m):
			continue
		seen[m] = true
		if doc.model_path(m) == "":
			miss += 1
		else:
			have += 1
	return "%d with mesh, %d missing" % [have, miss]
