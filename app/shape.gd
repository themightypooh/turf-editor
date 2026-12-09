## Building shape: the footprint as 4 m floor cells, and rebuilding the structure (floor, roof, walls,
## corner posts, front door) around any set of cells. Props keep their place; their slot numbers are remapped.
##
## Cell (cx, cy) covers x in [cx*4 - 2, cx*4 + 2], y in [cy*4, cy*4 + 4] (the same lattice room_creator uses).
## A door edge is {"cell": Vector2i, "side": "s"/"n"/"w"/"e"}.
extends RefCounted

const TILE := 4.0
const WALL_T := 0.2
const MAX_CELLS := 400
const SIDES := {
	"s": {"d": Vector2i(0, -1), "yaw": 0.0},
	"n": {"d": Vector2i(0, 1), "yaw": 180.0},
	"w": {"d": Vector2i(-1, 0), "yaw": -90.0},
	"e": {"d": Vector2i(1, 0), "yaw": 90.0},
}
const DIAG_CUTS := {
	"se": {"sides": ["s", "e"], "yaw": 0.0, "wall_yaw": 45.0, "n": Vector2(1.0, -1.0)},
	"ne": {"sides": ["n", "e"], "yaw": 90.0, "wall_yaw": 135.0, "n": Vector2(1.0, 1.0)},
	"nw": {"sides": ["n", "w"], "yaw": 180.0, "wall_yaw": -135.0, "n": Vector2(-1.0, 1.0)},
	"sw": {"sides": ["s", "w"], "yaw": -90.0, "wall_yaw": -45.0, "n": Vector2(-1.0, -1.0)},
}

## Last applied change, so "Undo shape" can put the files back: {work, files: {name: text}}.
static var last_backup := {}


static func cell_centre(c: Vector2i) -> Vector2:
	return Vector2(c.x * TILE, c.y * TILE + TILE / 2.0)


static func cell_of(p: Vector2) -> Vector2i:
	return Vector2i(roundi(p.x / TILE), floori(p.y / TILE))


## Outward normal and midpoint of a cell side.
static func side_mid(c: Vector2i, side: String) -> Vector2:
	var d: Vector2i = SIDES[side].d
	return cell_centre(c) + Vector2(d) * (TILE / 2.0)


static func is_structural(doc: RoomDoc, i: int) -> bool:
	var m := str(doc.slots[i].model)
	if m.begins_with("bld_") or m.begins_with("kit_bld_"):
		return true
	if i == int(doc.source.get("doorway", {}).get("door_slot", -1)):
		return true
	for s in doc.source.get("extra_door_slots", []):
		if int(s) == i:
			return true
	if i == int(doc.source.get("stair_slot", -1)):
		return true
	return false


## The building's current cells, read from its floor tiles.
static func cells_from_doc(doc: RoomDoc) -> Dictionary:
	var out := {}
	for s in doc.slots:
		var m := str(s.model)
		if (m == "bld_floor_4m" or m == "kit_bld_floor_4m" or m == "kit_bld_floor_tri") and absf(float(s.position[2])) < 0.01:
			var p: Array = s.position
			out[cell_of(Vector2(float(p[0]), float(p[1])))] = true
	return out


## The current front door edge, found from the door wall's position.
static func door_from_doc(doc: RoomDoc, cells: Dictionary) -> Dictionary:
	var diagonals := diagonals_from_doc(doc)
	for i in doc.n:
		var m := str(doc.slots[i].model)
		if m != "bld_wall_door_4m" and not m.begins_with("kit_bld_wall_door_"):
			continue
		var p: Array = doc.state(i).position
		var pv := Vector2(float(p[0]), float(p[1]))
		for c in cells:
			for side in SIDES:
				var want := side_mid(c, side) + Vector2(SIDES[side].d) * (WALL_T / 2.0)
				if is_boundary(cells, c, side, diagonals) and want.distance_to(pv) < 0.1 and absf(float(p[2])) < 0.01:
					return {"cell": c, "side": side}
	return {}


static func diagonals_from_doc(doc: RoomDoc) -> Dictionary:
	var out := {}
	for entry in doc.source.get("diagonals", []):
		if entry is Array and entry.size() >= 3:
			var cut := str(entry[2])
			if DIAG_CUTS.has(cut):
				out[Vector2i(int(entry[0]), int(entry[1]))] = cut
	if not out.is_empty():
		return out
	for s in doc.slots:
		if str(s.model) == "kit_bld_floor_tri" and absf(float(s.position[2])) < 0.01:
			var p: Array = s.position
			var c := cell_of(Vector2(float(p[0]), float(p[1])))
			var yd := fposmod(RoomBuild.yaw_deg_of(s.rotation), 360.0)
			var cut := "se"
			if absf(yd - 90.0) < 10.0:
				cut = "ne"
			elif absf(yd - 180.0) < 10.0:
				cut = "nw"
			elif absf(yd - 270.0) < 10.0:
				cut = "sw"
			out[c] = cut
	return out


static func diagonals_to_source(diagonals: Dictionary) -> Array:
	var out := []
	var keys := diagonals.keys()
	keys.sort_custom(func(a: Vector2i, b: Vector2i): return a.y < b.y or (a.y == b.y and a.x < b.x))
	for c in keys:
		out.append([c.x, c.y, str(diagonals[c])])
	return out


static func can_diagonal(cells: Dictionary, c: Vector2i, diagonals := {}) -> String:
	if not cells.has(c):
		return ""
	for cut in ["se", "ne", "nw", "sw"]:
		var cut_sides: Array = DIAG_CUTS[cut].sides
		if cells.has(c + SIDES[cut_sides[0]].d) or cells.has(c + SIDES[cut_sides[1]].d):
			continue
		var kept := []
		for side in ["s", "n", "w", "e"]:
			if not cut_sides.has(side):
				kept.append(side)
		var nb0: Vector2i = c + SIDES[kept[0]].d
		var nb1: Vector2i = c + SIDES[kept[1]].d
		if not cells.has(nb0) or not cells.has(nb1):
			continue
		if diagonals.has(nb0) or diagonals.has(nb1):
			continue
		return cut
	return ""


static func diag_triangle(c: Vector2i, cut: String) -> Array[Vector2]:
	var m := cell_centre(c)
	var h := TILE / 2.0
	var yaw := deg_to_rad(float(DIAG_CUTS[cut].yaw))
	var out: Array[Vector2] = []
	for p in [Vector2(-h, -h), Vector2(h, h), Vector2(-h, h)]:
		out.append(m + p.rotated(yaw))
	return out


static func diag_wall_ends(c: Vector2i, cut: String) -> Array[Vector2]:
	var m := cell_centre(c)
	var h := TILE / 2.0
	var yaw := deg_to_rad(float(DIAG_CUTS[cut].yaw))
	return [m + Vector2(-h, -h).rotated(yaw), m + Vector2(h, h).rotated(yaw)]


static func is_boundary(cells: Dictionary, c: Vector2i, side: String, diagonals := {}) -> bool:
	if not cells.has(c):
		return false
	if diagonals.has(c) and (DIAG_CUTS[str(diagonals[c])].sides as Array).has(side):
		return false
	return not cells.has(c + SIDES[side].d)


## Every outside edge: [{cell, side}].
static func boundary(cells: Dictionary, diagonals := {}) -> Array:
	var out := []
	for c in cells:
		for side in SIDES:
			if is_boundary(cells, c, side, diagonals):
				out.append({"cell": c, "side": side})
	return out


## A sensible door when the old one is gone: the front-most (lowest y) outside edge facing south, nearest x = 0.
static func default_door(cells: Dictionary, diagonals := {}) -> Dictionary:
	var best := {}
	var score := INF
	for e in boundary(cells, diagonals):
		var m := side_mid(e.cell, e.side)
		var sc := m.y * 100.0 + absf(m.x) + (0.0 if e.side == "s" else 10000.0)
		if sc < score:
			score = sc
			best = e
	return best


static func door_ok(cells: Dictionary, door: Dictionary, diagonals := {}) -> bool:
	return not door.is_empty() and is_boundary(cells, door.cell, door.side, diagonals)


## Cells joined edge to edge in one piece?
static func connected(cells: Dictionary, diagonals := {}) -> bool:
	if cells.is_empty():
		return false
	var start: Vector2i = cells.keys()[0]
	var seen := {start: true}
	var todo := [start]
	while not todo.is_empty():
		var c: Vector2i = todo.pop_back()
		var cut_sides: Array = DIAG_CUTS[str(diagonals[c])].sides if diagonals.has(c) else []
		for side in SIDES:
			if cut_sides.has(side):
				continue
			var nb: Vector2i = c + SIDES[side].d
			if not cells.has(nb) or seen.has(nb):
				continue
			var opp: String = {"s": "n", "n": "s", "w": "e", "e": "w"}[side]
			if diagonals.has(nb) and (DIAG_CUTS[str(diagonals[nb])].sides as Array).has(opp):
				continue
			seen[nb] = true
			todo.append(nb)
	return seen.size() == cells.size()


static func bounds(cells: Dictionary) -> Rect2:
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for c in cells:
		var m := cell_centre(c)
		lo = lo.min(m - Vector2(TILE, TILE) / 2.0)
		hi = hi.max(m + Vector2(TILE, TILE) / 2.0)
	return Rect2(lo, hi - lo)


## Is a floor point inside the painted shape?
static func inside(cells: Dictionary, p: Vector2, diagonals := {}) -> bool:
	var c := cell_of(p)
	if not cells.has(c):
		return false
	if diagonals.has(c):
		var n: Vector2 = (DIAG_CUTS[str(diagonals[c])].n as Vector2).normalized()
		return (p - cell_centre(c)).dot(n) <= 0.01
	return true


## Problems that stop Apply ("" when fine).
static func check(cells: Dictionary, door: Dictionary, diagonals := {}) -> String:
	if cells.is_empty():
		return "Paint at least one floor cell."
	if cells.size() > MAX_CELLS:
		return "That's more than %d cells (%d m²). Make it smaller." % [MAX_CELLS, int(MAX_CELLS * TILE * TILE)]
	if not connected(cells, diagonals):
		return "The shape is in separate pieces. Join them into one building."
	if not door_ok(cells, door, diagonals):
		return "Pick a front door on an outside wall."
	return ""


## The structural slots for a shape: [{model, position, rotation, scale, room}], and the door slot's index in it.
static func cells_from_source(doc: RoomDoc, field: String) -> Dictionary:
	var result := {}
	for xy in doc.source.get(field, []):
		if xy is Array and xy.size() == 2:
			result[Vector2i(int(xy[0]), int(xy[1]))] = true
	return result


static func cells_to_source(cells: Dictionary) -> Array:
	var result := []
	for xy in cells:
		result.append([xy.x, xy.y])
	return result


static func partitions_from_doc(doc: RoomDoc) -> Dictionary:
	var out := {}
	for entry in doc.source.get("partitions", []):
		if entry is Array and entry.size() == 4:
			var key := Vector3i(int(entry[0]), int(entry[1]), int(entry[2]))
			if key.z in [0, 1] and str(entry[3]) in ["wall", "opening"]:
				out[key] = str(entry[3])
	return out


## Partition keys use the lower/left cell and one of its north (0) or east (1) edges.
static func partition_side(key: Vector3i) -> String:
	return "n" if key.z == 0 else "e"


static func partition_valid(cells: Dictionary, key: Vector3i) -> bool:
	var cell := Vector2i(key.x, key.y)
	return cells.has(cell) and cells.has(cell + SIDES[partition_side(key)].d)


static func room_regions(cells: Dictionary, partitions: Dictionary) -> Array:
	var unseen := cells.duplicate()
	var result := []
	while not unseen.is_empty():
		var start: Vector2i = unseen.keys()[0]
		var room := {start: true}
		var queue: Array[Vector2i] = [start]
		unseen.erase(start)
		var index := 0
		while index < queue.size():
			var cell := queue[index]
			index += 1
			for delta in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
				var next: Vector2i = cell + delta
				if not unseen.has(next):
					continue
				var edge := Vector3i(mini(cell.x, next.x), mini(cell.y, next.y), 0 if delta.x == 0 else 1)
				if partitions.has(edge):
					continue
				unseen.erase(next)
				room[next] = true
				queue.append(next)
		result.append({"cells": room, "bounds": bounds(room)})
	result.sort_custom(func(a, b):
		var p: Vector2 = a.bounds.position
		var q: Vector2 = b.bounds.position
		return p.y < q.y or (is_equal_approx(p.y, q.y) and p.x < q.x))
	return result


static func partition_midpoint(key: Vector3i) -> Vector2:
	return side_mid(Vector2i(key.x, key.y), partition_side(key))


static func shell_models_for(doc: RoomDoc) -> Dictionary:
	var size: Array = doc.source.get("size", [])
	var H := float(size[2]) if size.size() >= 3 else 4.0
	var std_h := BuildKit.height_for_building(H)
	var diag_h := std_h if std_h != "" else ("3m" if H <= 3.5 else "4m")
	var use_kit := std_h != "" or bool(doc.source.get("shell_kit", false))
	if not use_kit:
		for s in doc.slots:
			if str(s.model).begins_with("kit_bld_wall_"):
				use_kit = true
				break
	if use_kit:
		var hk := std_h if std_h != "" else diag_h
		return {
			"floor": "kit_bld_floor_4m",
			"roof": "kit_bld_roof_%s" % hk,
			"wall": "kit_bld_wall_%s" % hk,
			"wall_door": "kit_bld_wall_door_%s" % hk,
			"corner": "kit_bld_corner_%s" % hk,
			"joint": "kit_bld_joint_%s" % diag_h,
			"floor_tri": "kit_bld_floor_tri",
			"roof_tri": "kit_bld_roof_tri_%s" % diag_h,
			"wall_diag": "kit_bld_wall_diag_%s" % diag_h,
			"uses_kit": true,
		}
	return {
		"floor": "bld_floor_4m",
		"roof": "bld_roof_4m",
		"wall": "bld_wall_4m",
		"wall_door": "bld_wall_door_4m",
		"corner": "bld_corner",
		"joint": "kit_bld_joint_%s" % diag_h,
		"floor_tri": "kit_bld_floor_tri",
		"roof_tri": "kit_bld_roof_tri_%s" % diag_h,
		"wall_diag": "kit_bld_wall_diag_%s" % diag_h,
		"uses_kit": false,
	}


static func structure(cells: Dictionary, door: Dictionary, door_model: String, partitions := {}, upper := {}, openings := {}, rise := 0.0, diagonals := {}, shell := {}) -> Dictionary:
	var m_floor := str(shell.get("floor", "bld_floor_4m"))
	var m_roof := str(shell.get("roof", "bld_roof_4m"))
	var m_wall := str(shell.get("wall", "bld_wall_4m"))
	var m_wall_door := str(shell.get("wall_door", "bld_wall_door_4m"))
	var m_corner := str(shell.get("corner", "bld_corner"))
	var m_joint := str(shell.get("joint", "kit_bld_joint_4m"))
	var m_floor_tri := str(shell.get("floor_tri", "kit_bld_floor_tri"))
	var m_roof_tri := str(shell.get("roof_tri", "kit_bld_roof_tri_4m"))
	var m_wall_diag := str(shell.get("wall_diag", "kit_bld_wall_diag_4m"))
	var out := []
	var add := func(model: String, p: Vector2, yaw_deg := 0.0, z := 0.0) -> int:
		out.append({
			"model": model,
			"position": [snappedf(p.x, 1e-4), snappedf(p.y, 1e-4), z],
			"rotation": RoomDoc.yaw_q(deg_to_rad(yaw_deg)),
			"scale": [1.0, 1.0],
			"room": 0,
		})
		return out.size() - 1
	var keys := cells.keys()
	keys.sort_custom(func(a: Vector2i, b: Vector2i): return a.y < b.y or (a.y == b.y and a.x < b.x))
	for c in keys:
		if diagonals.has(c):
			var cut := str(diagonals[c])
			var dyaw := float(DIAG_CUTS[cut].yaw)
			add.call(m_floor_tri, cell_centre(c), dyaw)
			if not upper.has(c):
				add.call(m_roof_tri, cell_centre(c), dyaw)
		else:
			add.call(m_floor, cell_centre(c))
			if not upper.has(c):
				add.call(m_roof, cell_centre(c))
	var t := WALL_T / 2.0
	var door_wall := Vector2.ZERO
	var door_yaw := 0.0
	for c in keys:
		for side in ["s", "e", "n", "w"]:
			if not is_boundary(cells, c, side, diagonals):
				continue
			var nrm := Vector2(SIDES[side].d)
			var p := side_mid(c, side) + nrm * t
			var is_door: bool = not door.is_empty() and door.cell == c and door.side == side
			add.call(m_wall_door if is_door else m_wall, p, SIDES[side].yaw)
			if is_door:
				door_wall = p
				door_yaw = SIDES[side].yaw
		if diagonals.has(c):
			var cut := str(diagonals[c])
			var dn := (DIAG_CUTS[cut].n as Vector2).normalized()
			add.call(m_wall_diag, cell_centre(c) + dn * t, float(DIAG_CUTS[cut].wall_yaw))
	# corner posts: every outside (convex) corner of a cell, plus mitered cylindrical joints at diagonal ends
	var posts := {}
	var add_post := func(p: Vector2, model_name := m_corner) -> void:
		var k := Vector2i(roundi(p.x * 100.0), roundi(p.y * 100.0))
		if not posts.has(k):
			posts[k] = true
			add.call(model_name, p)
	for c in keys:
		if diagonals.has(c):
			var cut := str(diagonals[c])
			var dn := (DIAG_CUTS[cut].n as Vector2).normalized()
			var mc := cell_centre(c)
			var cut_sides: Array = DIAG_CUTS[cut].sides
			for end_pt in diag_wall_ends(c, cut):
				var adj_n := Vector2(SIDES[cut_sides[0]].d)
				if (end_pt - mc).dot(Vector2(SIDES[cut_sides[1]].d)) > 0.0:
					adj_n = Vector2(SIDES[cut_sides[1]].d)
				add_post.call(miter_joint(end_pt, adj_n, dn, t), m_joint)
			continue
		for pair in [["s", "w"], ["s", "e"], ["n", "w"], ["n", "e"]]:
			if is_boundary(cells, c, pair[0], diagonals) and is_boundary(cells, c, pair[1], diagonals):
				var d := Vector2(SIDES[pair[0]].d + SIDES[pair[1]].d)
				add_post.call(cell_centre(c) + d * (TILE / 2.0) + d * t)
	# the door leaf: hinged at the left edge of the opening, as room_creator does it
	var leaf := float(RoomDoc.DOOR_MODELS.get(door_model, RoomDoc.DOOR_MODELS[RoomDoc.DOOR_MODEL]))
	var off := Vector2(-leaf / 2.0, 0.0).rotated(deg_to_rad(door_yaw))
	var door_i: int = add.call(door_model, door_wall + off, door_yaw)
	var door_wall_i := -1
	for i in out.size():
		if out[i].model == m_wall_door:
			door_wall_i = i
			break
	for key in partitions:
		if not partition_valid(cells, key):
			continue
		var model := m_wall_door if partitions[key] == "opening" else m_wall
		var index: int = add.call(model, partition_midpoint(key), SIDES[partition_side(key)].yaw)
		out[index]["partition"] = true
	for c in upper:
		if not openings.has(c):
			add.call(m_floor, cell_centre(c), 0.0, rise)
		add.call(m_roof, cell_centre(c), 0.0, rise)
	var upper_posts := {}
	for edge in boundary(upper):
		var n := Vector2(SIDES[edge.side].d)
		var midpoint := side_mid(edge.cell, edge.side)
		add.call(m_wall, midpoint + n * t, SIDES[edge.side].yaw, rise)
	for c in upper:
		for pair in [["s", "w"], ["s", "e"], ["n", "w"], ["n", "e"]]:
			if is_boundary(upper, c, pair[0]) and is_boundary(upper, c, pair[1]):
				var d := Vector2(SIDES[pair[0]].d + SIDES[pair[1]].d)
				var point := cell_centre(c) + d * (TILE * 0.5 + t)
				if not upper_posts.has(point):
					upper_posts[point] = true
					add.call(m_corner, point, 0.0, rise)
	return {"slots": out, "door": door_i, "door_wall": door_wall_i}


## Rewrite the room's interior.json / layout.json / source.json for a new shape.
## Returns {err, outside: [new slot indices of props now outside the walls], door_moved}.
static func apply(doc: RoomDoc, cells: Dictionary, door: Dictionary, partitions := {}, upper := {}, openings := {}, diagonals := {}) -> Dictionary:
	var clean_diag := {}
	for c in diagonals:
		if can_diagonal(cells, c, clean_diag) == str(diagonals[c]):
			clean_diag[c] = str(diagonals[c])
	var why := check(cells, door, clean_diag)
	if why != "":
		return {"err": why}
	for cell in upper:
		if not cells.has(cell):
			return {"err": "The upper floor requires a painted cell underneath it."}
	if not upper.is_empty() and (upper.size() == openings.size() or not connected(upper)):
		return {"err": "The upper floor must be connected and leave at least one floor tile."}
	for cell in openings:
		if not upper.has(cell):
			return {"err": "An opening must be on a painted upper-floor cell."}
	var size: Array = doc.source.get("size", [])
	var height := float(size[2]) if size.size() >= 3 else 3.5
	var rise := height + RoomCreator.SLAB
	var shell := shell_models_for(doc)
	if shell.uses_kit or not clean_diag.is_empty():
		var kres := BuildKit.ensure_generated()
		if not kres.ok:
			return {"err": "Could not generate Build kit (%s)" % str(kres.err)}
	var work := doc.work
	var names := ["interior.json", "layout.json", "source.json"]
	var backup := {}
	for nm in names:
		var f := work.path_join(nm)
		backup[nm] = FileAccess.get_file_as_string(f) if FileAccess.file_exists(f) else ""

	var old_door := int(doc.source.get("doorway", {}).get("door_slot", -1))
	var door_model := RoomDoc.DOOR_MODEL
	if old_door >= 0 and old_door < doc.n:
		door_model = str(doc.state(old_door).model)
	var st := structure(cells, door, door_model, partitions, upper, openings, rise, clean_diag, shell)
	var new_slots: Array = st.slots
	var remap := {}   # old index -> new index
	for i in doc.n:
		if is_structural(doc, i):
			continue
		var s: Dictionary = doc.slots[i].duplicate(true)
		remap[i] = new_slots.size()
		new_slots.append(s)
	for k in new_slots.size():
		new_slots[k]["slot"] = k

	var edits := {}
	for i in doc.edits:
		if remap.has(int(i)):
			edits[str(remap[int(i)])] = doc.edits[i]

	var H := 3.5
	var sz: Array = doc.source.get("size", [])
	if sz.size() >= 3:
		H = float(sz[2])
	else:
		var b0: Array = doc.rooms[0].bbox if not doc.rooms.is_empty() else [[0, 0, 0], [0, 0, 3.5]]
		H = float(b0[1][2])
	var r := bounds(cells)
	var it = RoomDoc.read_json(work.path_join("interior.json"), {})
	it["slots"] = new_slots
	var rooms: Array = it.get("rooms", [])
	var bbox := [[snappedf(r.position.x, 1e-4), snappedf(r.position.y, 1e-4), 0.0], [snappedf(r.end.x, 1e-4), snappedf(r.end.y, 1e-4), H if upper.is_empty() else H + rise]]
	if rooms.is_empty():
		rooms = [{"name": doc.name, "bbox": bbox}]
	else:
		rooms[0]["bbox"] = bbox
	it["rooms"] = rooms
	var lay = RoomDoc.read_json(work.path_join("layout.json"), {})
	if typeof(lay) != TYPE_DICTIONARY:
		lay = {}
	lay["edits"] = edits
	var src: Dictionary = doc.source.duplicate(true)
	src["size"] = [r.size.x, r.size.y, H]
	var dw: Dictionary = src.get("doorway", {})
	dw["door_slot"] = st.door
	dw["wall_slot"] = st.door_wall
	dw["door_model"] = door_model
	src["doorway"] = dw
	var cells_out := []
	for c in cells:
		cells_out.append([c.x, c.y])
	src["cells"] = cells_out
	var partitions_out := []
	for key in partitions:
		if partition_valid(cells, key):
			partitions_out.append([key.x, key.y, key.z, partitions[key]])
	src["partitions"] = partitions_out
	src["upper_cells"] = cells_to_source(upper)
	src["upper_openings"] = cells_to_source(openings)
	src["upper_floor_z"] = rise if not upper.is_empty() else 0.0
	src["diagonals"] = diagonals_to_source(clean_diag)
	src["shell_kit"] = shell.uses_kit
	src.erase("exterior_slots")
	src.erase("exterior_hidden_shells")

	var old_cells := cells_from_doc(doc)
	var old_door_edge := door_from_doc(doc, old_cells)
	var door_moved: bool = old_door_edge.is_empty() or old_door_edge.cell != door.cell or old_door_edge.side != door.side

	for pair in [["interior.json", it], ["layout.json", lay], ["source.json", src]]:
		var e := RoomDoc.write_json(work.path_join(pair[0]), pair[1])
		if e != OK:
			_restore(work, backup)
			return {"err": "Could not write %s (%s). Nothing changed." % [pair[0], error_string(e)]}
	last_backup = {"work": work, "files": backup}

	var dropped_exterior := 0
	if doc.source.has("exterior"):
		var fresh := RoomDoc.new()
		if fresh.open_dir(work) == "":
			var ext_res := Exterior.apply(fresh, true)
			dropped_exterior = int(ext_res.get("dropped", 0))

	# props (not spares, not hidden) that now stand outside the walls
	var outside := []
	for old_i in remap:
		var s2 := doc.state(old_i)
		if s2.hidden or str(s2.model) == "sky_spare":
			continue
		var p: Array = s2.position
		if not inside(cells, Vector2(float(p[0]), float(p[1])), clean_diag):
			outside.append(remap[old_i])
	return {"err": "", "outside": outside, "door_moved": door_moved, "dropped_exterior": dropped_exterior, "storeys": 1 if upper.is_empty() else 2}


static func can_undo(work: String) -> bool:
	return last_backup.get("work", "") == work


## Put back the files from before the last Apply.
static func undo(work: String) -> String:
	if not can_undo(work):
		return "Nothing to undo."
	var err := _restore(work, last_backup.files)
	last_backup = {}
	return err


static func _restore(work: String, files: Dictionary) -> String:
	for nm in files:
		var txt: String = files[nm]
		if txt == "":
			continue
		var f := FileAccess.open(work.path_join(nm), FileAccess.WRITE)
		if f == null:
			return "Could not write %s." % nm
		f.store_string(txt)
		f.close()
	return ""


# ================================================================ Freeform polygon buildings
static func miter_joint(p: Vector2, n1: Vector2, n2: Vector2, r: float) -> Vector2:
	var u1 := n1.normalized()
	var u2 := n2.normalized()
	var denom := maxf(0.25, 1.0 + u1.dot(u2))
	var off := (u1 + u2) * (r / denom)
	if off.length() > 0.35:
		off = off.normalized() * 0.35
	return p + off


static func polygon_from_doc(doc: RoomDoc) -> Array[Vector2]:
	var out: Array[Vector2] = []
	for pt in doc.source.get("polygon", []):
		if pt is Array and pt.size() >= 2:
			out.append(Vector2(float(pt[0]), float(pt[1])))
	return out


static func polygon_to_source(poly: Array[Vector2]) -> Array:
	var out := []
	for p in poly:
		out.append([snappedf(p.x, 1e-3), snappedf(p.y, 1e-3)])
	return out


static func extra_doors_from_doc(doc: RoomDoc) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for d in doc.source.get("extra_doors", []):
		if d is Dictionary and d.has("edge"):
			out.append({"edge": int(d.edge), "t": float(d.get("t", 0.5))})
	return out


static func _remap_door_on_reverse(de: Dictionary, n: int) -> Dictionary:
	var out := de.duplicate()
	var old_e := int(out.get("edge", -1))
	if old_e >= 0 and old_e < n:
		out["edge"] = (n - 2 - old_e + n) % n
		out["t"] = 1.0 - float(out.get("t", 0.5))
	return out


static func signed_area(poly: Array[Vector2]) -> float:
	if poly.size() < 3:
		return 0.0
	var a := 0.0
	for i in poly.size():
		var p: Vector2 = poly[i]
		var q: Vector2 = poly[(i + 1) % poly.size()]
		a += p.x * q.y - q.x * p.y
	return a * 0.5


static func poly_area(poly: Array[Vector2]) -> float:
	return absf(signed_area(poly))


static func normalize_poly(poly: Array[Vector2]) -> Array[Vector2]:
	var out: Array[Vector2] = []
	for p in poly:
		if out.is_empty() or out[-1].distance_to(p) >= 0.1:
			out.append(p)
	if out.size() >= 2 and out[0].distance_to(out[-1]) < 0.1:
		out.pop_back()
	if out.size() >= 3 and signed_area(out) < 0.0:
		out.reverse()
	return out


static func point_in_poly(poly: Array[Vector2], p: Vector2) -> bool:
	var n := poly.size()
	if n < 3:
		return false
	var inside_f := false
	var j := n - 1
	for i in n:
		var a: Vector2 = poly[i]
		var b: Vector2 = poly[j]
		if ((a.y > p.y) != (b.y > p.y)) and (p.x < (b.x - a.x) * (p.y - a.y) / ((b.y - a.y) + 1e-12) + a.x):
			inside_f = not inside_f
		j = i
	return inside_f


static func _seg_dist_sq(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var l2 := ab.length_squared()
	if l2 <= 1e-10:
		return p.distance_squared_to(a)
	var t := clampf((p - a).dot(ab) / l2, 0.0, 1.0)
	return p.distance_squared_to(a + ab * t)


static func dist_to_poly_boundary(poly: Array[Vector2], p: Vector2) -> float:
	if poly.size() < 2:
		return INF
	var best := INF
	for i in poly.size():
		best = minf(best, _seg_dist_sq(p, poly[i], poly[(i + 1) % poly.size()]))
	return sqrt(best)


static func point_in_poly_expanded(poly: Array[Vector2], p: Vector2, margin: float) -> bool:
	return point_in_poly(poly, p) or dist_to_poly_boundary(poly, p) <= margin


static func segments_intersect_proper(a1: Vector2, a2: Vector2, b1: Vector2, b2: Vector2) -> bool:
	var d1 := (a2 - a1)
	var d2 := (b2 - b1)
	var cross := d1.x * d2.y - d1.y * d2.x
	if absf(cross) < 1e-6:
		return false
	var t := ((b1.x - a1.x) * d2.y - (b1.y - a1.y) * d2.x) / cross
	var u := ((b1.x - a1.x) * d1.y - (b1.y - a1.y) * d1.x) / cross
	return t > 0.002 and t < 0.998 and u > 0.002 and u < 0.998


static func poly_self_intersects(poly: Array[Vector2]) -> bool:
	var n := poly.size()
	if n < 4:
		return false
	for i in n:
		var a1: Vector2 = poly[i]
		var a2: Vector2 = poly[(i + 1) % n]
		for j in range(i + 2, n):
			if i == 0 and j == n - 1:
				continue
			if segments_intersect_proper(a1, a2, poly[j], poly[(j + 1) % n]):
				return true
	return false


static func default_door_edge(poly: Array[Vector2]) -> Dictionary:
	var n := poly.size()
	if n < 3:
		return {}
	var best_i := -1
	var best_y := INF
	for i in n:
		var a: Vector2 = poly[i]
		var b: Vector2 = poly[(i + 1) % n]
		if a.distance_to(b) < 1.99:
			continue
		var my := (a.y + b.y) * 0.5
		if my < best_y - 0.01:
			best_y = my
			best_i = i
	return {"edge": best_i, "t": 0.5} if best_i >= 0 else {}


static func poly_bounds(poly: Array[Vector2]) -> Rect2:
	if poly.is_empty():
		return Rect2()
	var lo := poly[0]
	var hi := poly[0]
	for p in poly:
		lo = lo.min(p)
		hi = hi.max(p)
	return Rect2(lo, hi - lo)


static func check_polygon(poly: Array[Vector2], door_edge: Dictionary) -> String:
	if poly.size() < 3:
		return "Draw at least 3 walls to close the building."
	if poly_self_intersects(poly):
		return "Walls cross over each other. Untangle the corners."
	for i in poly.size():
		var L := poly[i].distance_to(poly[(i + 1) % poly.size()])
		if L < 0.45:
			return "One of the walls is shorter than 0.5 m."
	var area := poly_area(poly)
	if area < 4.0:
		return "The floor area is too small (at least 4 m²)."
	if area > 4000.0:
		return "Building is too large (max 4,000 m²)."
	var ei := int(door_edge.get("edge", -1))
	if ei < 0 or ei >= poly.size():
		return "Needs at least one straight wall 2 m or longer for the front door."
	var dl := poly[ei].distance_to(poly[(ei + 1) % poly.size()])
	if dl < 1.99:
		return "The front door wall must be at least 2 m long."
	return ""


static func fill_lengths(L: float) -> Array[float]:
	var out: Array[float] = []
	var rem := L
	for seg in [4.0, 2.0, 1.0, 0.5, 0.25]:
		while rem >= seg - 0.001:
			out.append(seg)
			rem -= seg
	if rem > 0.125:
		out.append(0.25)
	return out


static func _rect_inside_poly(poly: Array[Vector2], center: Vector2, half: float, yaw: float, margin: float) -> bool:
	if not point_in_poly_expanded(poly, center, margin):
		return false
	var corners: Array[Vector2] = []
	var inner_corners: Array[Vector2] = []
	var ih := maxf(0.05, half - margin)
	for sgn in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		corners.append(center + (sgn * half).rotated(yaw))
		inner_corners.append(center + (sgn * ih).rotated(yaw))
	for c in corners:
		if not point_in_poly_expanded(poly, c, margin):
			return false
	for k in 4:
		var a1: Vector2 = inner_corners[k]
		var a2: Vector2 = inner_corners[(k + 1) % 4]
		for i in poly.size():
			if segments_intersect_proper(a1, a2, poly[i], poly[(i + 1) % poly.size()]):
				return false
	return true


static func _poly_touches_square(poly: Array[Vector2], center: Vector2, half: float) -> bool:
	var lo := center - Vector2(half + 0.15, half + 0.15)
	var hi := center + Vector2(half + 0.15, half + 0.15)
	var r := Rect2(lo, hi - lo)
	for p in poly:
		if r.has_point(p):
			return true
	var sq := [Vector2(lo.x, lo.y), Vector2(hi.x, lo.y), Vector2(hi.x, hi.y), Vector2(lo.x, hi.y)]
	for c in sq:
		if point_in_poly_expanded(poly, c, 0.15):
			return true
	for k in 4:
		for i in poly.size():
			if segments_intersect_proper(sq[k], sq[(k + 1) % 4], poly[i], poly[(i + 1) % poly.size()]):
				return true
	return false


static func _tile_quad(poly: Array[Vector2], cx: float, cy: float, sz: float, hk: String, H: float, add: Callable, base_z := 0.0, do_floor := true, do_roof := true, hole := Rect2()) -> void:
	var c := Vector2(cx, cy)
	var half := sz * 0.5
	var sq := Rect2(c - Vector2(half, half), Vector2(sz, sz))
	if hole.has_area() and hole.grow(0.02).encloses(sq):
		return
	var in_hole := hole.has_area() and sq.grow(-0.02).intersects(hole)
	if not in_hole and _rect_inside_poly(poly, c, half, 0.0, 0.06):
		if sz >= 3.9:
			if do_floor:
				add.call("kit_bld_floor_4m", c, 0.0, base_z)
			if do_roof:
				add.call("kit_bld_roof_" + hk, c, 0.0, base_z)
		elif sz >= 1.9:
			if do_floor:
				add.call("kit_bld_fl_2m", c, 0.0, base_z)
			if do_roof:
				add.call("kit_bld_rf_2m", c, 0.0, base_z + H)
		elif sz >= 0.9:
			if do_floor:
				add.call("kit_bld_fl_1m", c, 0.0, base_z)
			if do_roof:
				add.call("kit_bld_rf_1m", c, 0.0, base_z + H)
		else:
			if do_floor:
				add.call("kit_bld_fl_05m", c, 0.0, base_z)
			if do_roof:
				add.call("kit_bld_rf_05m", c, 0.0, base_z + H)
		return
	if sz <= 0.55 or not _poly_touches_square(poly, c, half):
		return
	var q := sz * 0.25
	var hs := sz * 0.5
	for off in [Vector2(-q, -q), Vector2(q, -q), Vector2(-q, q), Vector2(q, q)]:
		_tile_quad(poly, cx + off.x, cy + off.y, hs, hk, H, add, base_z, do_floor, do_roof, hole)


# ================================================================ Storeys: an upper floor over a freeform building
const STAIR_DIRS := [Vector2(0, -1), Vector2(1, 0), Vector2(0, 1), Vector2(-1, 0)]   # climbing direction per dir 0..3


static func stair_run(H: float) -> float:
	return 3.6 if H < 3.5 else 4.4


## The stairwell: a 2 x 4 m hole in the upper floor, long side along the climb.
static func stair_rect(stair: Dictionary) -> Rect2:
	if stair.is_empty():
		return Rect2()
	var c := Vector2(float(stair.get("x", 0.0)), float(stair.get("y", 0.0)))
	var dir := int(stair.get("dir", 0)) % 4
	var sz := Vector2(2.0, 4.0) if dir % 2 == 0 else Vector2(4.0, 2.0)
	return Rect2(c - sz * 0.5, sz)


## Where the bottom step of the flight sits (the top lands on the stairwell's far edge).
static func stair_base(stair: Dictionary, H: float) -> Vector2:
	var c := Vector2(float(stair.get("x", 0.0)), float(stair.get("y", 0.0)))
	var d: Vector2 = STAIR_DIRS[int(stair.get("dir", 0)) % 4]
	return c + d * 2.0 - d * stair_run(H)


static func stair_ok(poly: Array[Vector2], stair: Dictionary, H: float) -> bool:
	if poly.size() < 3 or stair.is_empty():
		return false
	var r := stair_rect(stair)
	var pts: Array[Vector2] = [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y), r.get_center()]
	for p in pts:
		if not point_in_poly(poly, p) or dist_to_poly_boundary(poly, p) < 0.14:
			return false
	for v in poly:
		if r.grow(-0.05).has_point(v):
			return false
	var b := stair_base(stair, H)
	return point_in_poly(poly, b) and dist_to_poly_boundary(poly, b) >= 0.3


## Pick a stairwell spot: inside, against a wall, away from the front door.
static func auto_stair(poly: Array[Vector2], door_edge: Dictionary, H: float) -> Dictionary:
	if poly.size() < 3:
		return {}
	var door_pt := poly_bounds(poly).get_center()
	var ei := int(door_edge.get("edge", -1))
	if ei >= 0 and ei < poly.size():
		door_pt = poly[ei].lerp(poly[(ei + 1) % poly.size()], float(door_edge.get("t", 0.5)))
	var bb := poly_bounds(poly)
	var best := {}
	var best_score := -INF
	var y := snappedf(bb.position.y, 0.5)
	while y <= bb.end.y:
		var x := snappedf(bb.position.x, 0.5)
		while x <= bb.end.x:
			for dir in 4:
				var st := {"x": x, "y": y, "dir": dir}
				if not stair_ok(poly, st, H):
					continue
				var r := stair_rect(st)
				var wall_d := INF
				for m in [Vector2(r.position.x, r.get_center().y), Vector2(r.end.x, r.get_center().y), Vector2(r.get_center().x, r.position.y), Vector2(r.get_center().x, r.end.y)]:
					wall_d = minf(wall_d, dist_to_poly_boundary(poly, m))
				var score := door_pt.distance_to(r.get_center()) - 3.0 * wall_d
				if score > best_score:
					best_score = score
					best = st
			x += 0.5
		y += 0.5
	return best


static func structure_polygon(poly_in: Array[Vector2], door_edge_in: Dictionary, height_m: float, door_model := RoomDoc.DOOR_MODEL, extra_doors_in: Array = [], storeys := 1, stair_in := {}) -> Dictionary:
	var poly: Array[Vector2] = poly_in.duplicate()
	var door_edge := door_edge_in.duplicate()
	var extra_doors: Array[Dictionary] = []
	for ed_item in extra_doors_in:
		if ed_item is Dictionary:
			extra_doors.append(ed_item.duplicate())
	if poly.size() >= 3 and signed_area(poly) < 0.0:
		var n_rev := poly.size()
		poly.reverse()
		door_edge = _remap_door_on_reverse(door_edge, n_rev)
		for k in extra_doors.size():
			extra_doors[k] = _remap_door_on_reverse(extra_doors[k], n_rev)

	var hk := "3m" if is_equal_approx(height_m, 3.0) else "4m"
	var H := 3.0 if hk == "3m" else 4.0
	var t := WALL_T / 2.0
	var out := []
	var add := func(model: String, p: Vector2, yaw_deg := 0.0, z := 0.0) -> int:
		out.append({
			"model": model,
			"position": [snappedf(p.x, 1e-4), snappedf(p.y, 1e-4), snappedf(z, 1e-4)],
			"rotation": RoomDoc.yaw_q(deg_to_rad(yaw_deg)),
			"scale": [1.0, 1.0],
			"room": 0,
		})
		return out.size() - 1

	var wall_model_for := func(seg_l: float) -> String:
		if is_equal_approx(seg_l, 4.0):
			return "kit_bld_wall_" + hk
		if is_equal_approx(seg_l, 2.0):
			return "kit_bld_w2_" + hk
		if is_equal_approx(seg_l, 1.0):
			return "kit_bld_w1_" + hk
		if is_equal_approx(seg_l, 0.5):
			return "kit_bld_w05_" + hk
		return "kit_bld_w025_" + hk

	var n := poly.size()
	var door_wall_i := -1
	var door_wall_pos := Vector2.ZERO
	var door_yaw := 0.0
	var extra_door_walls: Array[Dictionary] = []
	var kept_extra_doors: Array[Dictionary] = []

	for i in n:
		var a: Vector2 = poly[i]
		var b: Vector2 = poly[(i + 1) % n]
		var d := b - a
		var L := d.length()
		if L < 0.01:
			continue
		var u := d / L
		var nrm := Vector2(u.y, -u.x)
		var yaw_deg := rad_to_deg(atan2(u.y, u.x))
		var place_span := func(s0: float, s1: float, z0: float) -> void:
			var span := s1 - s0
			if span < 0.125:
				return
			var segs := fill_lengths(span)
			var total := 0.0
			for s in segs:
				total += s
			var cur := s0 + (span - total) * 0.5
			for s in segs:
				var mid_s := cur + s * 0.5
				add.call(wall_model_for.call(s), a + u * mid_s + nrm * t, yaw_deg, z0)
				cur += s

		var edge_doors: Array[Dictionary] = []
		if i == int(door_edge.get("edge", -1)) and L >= 1.99:
			var s_prim := clampf(float(door_edge.get("t", 0.5)) * L, 1.0, L - 1.0)
			edge_doors.append({"s": s_prim, "primary": true, "t": s_prim / L})
		for ex in extra_doors:
			if int(ex.get("edge", -1)) == i and L >= 1.99:
				var s_ex := clampf(float(ex.get("t", 0.5)) * L, 1.0, L - 1.0)
				var clash := false
				for kd in edge_doors:
					if absf(s_ex - float(kd.s)) < 2.05:
						clash = true
						break
				if not clash:
					edge_doors.append({"s": s_ex, "primary": false, "t": s_ex / L})
					kept_extra_doors.append({"edge": i, "t": snappedf(s_ex / L, 0.001)})
		edge_doors.sort_custom(func(da: Dictionary, db: Dictionary): return float(da.s) < float(db.s))

		var cur_s := 0.0
		for dd in edge_doors:
			var sd := float(dd.s)
			place_span.call(cur_s, sd - 1.0, 0.0)
			var dw_pos := a + u * sd + nrm * t
			var dwi: int = add.call("kit_bld_wall_door2_" + hk, dw_pos, yaw_deg, 0.0)
			if bool(dd.primary):
				door_wall_i = dwi
				door_wall_pos = dw_pos
				door_yaw = yaw_deg
			else:
				extra_door_walls.append({"pos": dw_pos, "yaw": yaw_deg})
			cur_s = sd + 1.0
		place_span.call(cur_s, L, 0.0)
		if storeys >= 2:
			place_span.call(0.0, L, H)    # the upper storey: solid walls on the same outline

	# Mitered cylindrical corner joints at every vertex
	for i in n:
		var prev: Vector2 = poly[(i - 1 + n) % n]
		var cur: Vector2 = poly[i]
		var next: Vector2 = poly[(i + 1) % n]
		var d1 := (cur - prev).normalized()
		var d2 := (next - cur).normalized()
		var n1 := Vector2(d1.y, -d1.x)
		var n2 := Vector2(d2.y, -d2.x)
		add.call("kit_bld_joint_" + hk, miter_joint(cur, n1, n2, t), 0.0, 0.0)
		if storeys >= 2:
			add.call("kit_bld_joint_" + hk, miter_joint(cur, n1, n2, t), 0.0, H)

	# Front door leaf + extra door leaves
	var leaf := float(RoomDoc.DOOR_MODELS.get(door_model, RoomDoc.DOOR_MODELS[RoomDoc.DOOR_MODEL]))
	var door_i := -1
	if door_wall_i >= 0:
		var off := Vector2(-leaf / 2.0, 0.0).rotated(deg_to_rad(door_yaw))
		door_i = add.call(door_model, door_wall_pos + off, door_yaw, 0.0)
	var extra_door_slots: Array[int] = []
	for edw in extra_door_walls:
		var ey := float(edw.yaw)
		var eoff := Vector2(-leaf / 2.0, 0.0).rotated(deg_to_rad(ey))
		extra_door_slots.append(add.call(door_model, (edw.pos as Vector2) + eoff, ey, 0.0))

	# Upper storey: a stairwell hole and the flight up to it
	var stair := {}
	var hole := Rect2()
	var stair_slot := -1
	if storeys >= 2:
		stair = stair_in.duplicate() if stair_ok(poly, stair_in, H) else auto_stair(poly, door_edge, H)
		if not stair.is_empty():
			hole = stair_rect(stair)
			var sb := stair_base(stair, H)
			stair_slot = add.call("kit_x_st_%d_wod" % int(H), sb, float(int(stair.dir) % 4) * 90.0, 0.0)

	# Phase 1: Quadtree interior floor & roof tiling (4 m -> 2 m -> 1 m -> 0.5 m)
	var bb := poly_bounds(poly)
	var gx0 := floorf(bb.position.x / 4.0) * 4.0
	var gy0 := floorf(bb.position.y / 4.0) * 4.0
	var gx1 := ceilf(bb.end.x / 4.0) * 4.0
	var gy1 := ceilf(bb.end.y / 4.0) * 4.0
	var y_cur := gy0 + 2.0
	while y_cur < gy1:
		var x_cur := gx0 + 2.0
		while x_cur < gx1:
			_tile_quad(poly, x_cur, y_cur, 4.0, hk, H, add, 0.0, true, storeys < 2)
			if storeys >= 2:
				_tile_quad(poly, x_cur, y_cur, 4.0, hk, H, add, H, true, true, hole)
			x_cur += 4.0
		y_cur += 4.0

	# Phase 2: Angled-edge flush strips along non-axis-aligned walls
	for i in n:
		var a: Vector2 = poly[i]
		var b: Vector2 = poly[(i + 1) % n]
		var d := b - a
		var L := d.length()
		if L < 0.5:
			continue
		var u := d / L
		if absf(u.x) <= 0.01 or absf(u.y) <= 0.01:
			continue
		var nrm := Vector2(u.y, -u.x)
		var yaw_deg := rad_to_deg(atan2(u.y, u.x))
		var yaw_rad := deg_to_rad(yaw_deg)
		var one_centers: Array[float] = []
		var s := 0.5
		while s <= L - 0.5 + 0.01:
			var sc := minf(s, L - 0.5)
			var ctr := a + u * sc - nrm * 0.5
			if _rect_inside_poly(poly, ctr, 0.5, yaw_rad, 0.07):
				add.call("kit_bld_fl_1m", ctr, yaw_deg, -0.004)
				if storeys >= 2:
					if not hole.grow(0.6).has_point(ctr):
						add.call("kit_bld_fl_1m", ctr, yaw_deg, H - 0.004)
						add.call("kit_bld_rf_1m", ctr, yaw_deg, 2.0 * H + 0.004)
				else:
					add.call("kit_bld_rf_1m", ctr, yaw_deg, H + 0.004)
				one_centers.append(sc)
			s += 1.0
		s = 0.25
		while s <= L - 0.25 + 0.01:
			var sc := minf(s, L - 0.25)
			var covered := false
			for oc in one_centers:
				if absf(sc - oc) < 0.45:
					covered = true
					break
			if not covered:
				var ctr := a + u * sc - nrm * 0.25
				if _rect_inside_poly(poly, ctr, 0.25, yaw_rad, 0.07):
					add.call("kit_bld_fl_05m", ctr, yaw_deg, -0.004)
					if storeys >= 2:
						if not hole.grow(0.35).has_point(ctr):
							add.call("kit_bld_fl_05m", ctr, yaw_deg, H - 0.004)
							add.call("kit_bld_rf_05m", ctr, yaw_deg, 2.0 * H + 0.004)
					else:
						add.call("kit_bld_rf_05m", ctr, yaw_deg, H + 0.004)
			s += 0.5

	return {"slots": out, "door": door_i, "door_wall": door_wall_i, "poly": poly, "door_edge": door_edge, "extra_doors": kept_extra_doors, "extra_door_slots": extra_door_slots,
		"storeys": 2 if storeys >= 2 else 1, "stair": stair, "stair_slot": stair_slot}


static func apply_polygon(doc: RoomDoc, poly_in: Array[Vector2], door_edge_in: Dictionary, height_m: float, extra_doors_in: Array = [], storeys := 1, stair_in := {}) -> Dictionary:
	var poly: Array[Vector2] = poly_in.duplicate()
	var door_edge := door_edge_in.duplicate()
	var extra_doors: Array[Dictionary] = []
	for ed_item in extra_doors_in:
		if ed_item is Dictionary:
			extra_doors.append(ed_item.duplicate())
	if poly.size() >= 3 and signed_area(poly) < 0.0:
		var n := poly.size()
		poly.reverse()
		door_edge = _remap_door_on_reverse(door_edge, n)
		for k in extra_doors.size():
			extra_doors[k] = _remap_door_on_reverse(extra_doors[k], n)
	var why := check_polygon(poly, door_edge)
	if why != "":
		return {"err": why}
	var kres := BuildKit.ensure_generated()
	if not kres.ok:
		return {"err": "Could not generate Build kit (%s)" % str(kres.err)}

	var work := doc.work
	var names := ["interior.json", "layout.json", "source.json"]
	var backup := {}
	for nm in names:
		var f := work.path_join(nm)
		backup[nm] = FileAccess.get_file_as_string(f) if FileAccess.file_exists(f) else ""

	var old_door := int(doc.source.get("doorway", {}).get("door_slot", -1))
	var door_model := RoomDoc.DOOR_MODEL
	if old_door >= 0 and old_door < doc.n:
		door_model = str(doc.state(old_door).model)
	var H := 3.0 if is_equal_approx(height_m, 3.0) else 4.0
	var st := structure_polygon(poly, door_edge, H, door_model, extra_doors, storeys, stair_in)
	var levels := int(st.storeys)
	var new_slots: Array = st.slots
	var remap := {}
	for i in doc.n:
		if is_structural(doc, i):
			continue
		var s: Dictionary = doc.slots[i].duplicate(true)
		remap[i] = new_slots.size()
		new_slots.append(s)
	for k in new_slots.size():
		new_slots[k]["slot"] = k

	var edits := {}
	for i in doc.edits:
		if remap.has(int(i)):
			edits[str(remap[int(i)])] = doc.edits[i]

	var r := poly_bounds(poly)
	var it = RoomDoc.read_json(work.path_join("interior.json"), {})
	it["slots"] = new_slots
	var rooms: Array = it.get("rooms", [])
	var bbox := [[snappedf(r.position.x, 1e-4), snappedf(r.position.y, 1e-4), 0.0], [snappedf(r.end.x, 1e-4), snappedf(r.end.y, 1e-4), H * levels]]
	if rooms.is_empty():
		rooms = [{"name": doc.name, "bbox": bbox}]
	else:
		rooms[0]["bbox"] = bbox
	it["rooms"] = rooms

	var lay := {"edits": edits}
	var src = RoomDoc.read_json(work.path_join("source.json"), {})
	src["size"] = [snappedf(r.size.x, 1e-3), snappedf(r.size.y, 1e-3), H]
	src["shape_mode"] = "polygon"
	src["polygon"] = polygon_to_source(st.poly)
	src["door_edge"] = st.door_edge
	src["extra_doors"] = st.extra_doors
	src["extra_door_slots"] = st.extra_door_slots
	src["doorway"] = {"door_slot": st.door, "wall_slot": st.door_wall, "door_model": door_model}
	src["partitions"] = []
	src["upper_cells"] = []
	src["upper_openings"] = []
	src["upper_floor_z"] = H if levels >= 2 else 0.0
	src["storeys"] = levels
	if levels >= 2 and not (st.stair as Dictionary).is_empty():
		src["stair"] = st.stair
		src["stair_slot"] = st.stair_slot
	else:
		src.erase("stair")
		src.erase("stair_slot")
	src["diagonals"] = []
	src["shell_kit"] = true
	src.erase("exterior_slots")
	src.erase("exterior_hidden_shells")

	for pair in [["interior.json", it], ["layout.json", lay], ["source.json", src]]:
		var e := RoomDoc.write_json(work.path_join(pair[0]), pair[1])
		if e != OK:
			_restore(work, backup)
			return {"err": "Could not write %s (%s). Nothing changed." % [pair[0], error_string(e)]}
	last_backup = {"work": work, "files": backup}

	var dropped_exterior := 0
	if doc.source.has("exterior"):
		var fresh := RoomDoc.new()
		if fresh.open_dir(work) == "":
			var ext_res := Exterior.apply(fresh, true)
			dropped_exterior = int(ext_res.get("dropped", 0))

	var outside := []
	for old_i in remap:
		var s2 := doc.state(old_i)
		if s2.hidden or str(s2.model) == "sky_spare":
			continue
		var p: Array = s2.position
		if not point_in_poly(poly, Vector2(float(p[0]), float(p[1]))):
			outside.append(remap[old_i])
	return {"err": "", "outside": outside, "door_moved": false, "dropped_exterior": dropped_exterior, "storeys": levels}
