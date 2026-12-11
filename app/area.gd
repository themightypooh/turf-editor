## Open area: a cached index of every map block, a map to pick a spot on, and one room the existing editor can move.
## Slot positions are game-world metres, Z-up, the same numbers the metadata file stores.
## The 3D view turns that space -90° about X, so a point (x, y, z) is drawn at (x, z, -y).
class_name AreaIndex
extends RefCounted

const ENTITY := 0xCE501483
const MLO_INSTANCE := 0x09CC28BE
## Index layout version. 4 = every map file of levels.rpf through sixng, in 512 m cells. 5 = names from the full index.
const INDEX_VERSION := 5
## A map file (placement list) and the interior room lists that share its entity struct but not its space.
const MAP_DATA := 0xD3593FA6
const INTERIOR_LIST := 0x35ABC248
const F_LOD_LEVEL := 0x6C8F1715
const LOD_HD := 0
const LOD_ORPHAN_HD := 5
## Cell size of the index, metres (the game's own ground tiles are 512 m).
const CELL := 512.0
## Model definition (name, bounding box, bounding sphere). Read for each model's footprint.
const ARCHETYPE := 0x82D6FC83
const F_BS_CENTRE := 0xD61872FF
const F_BS_RADIUS := 0x82E8C5DE
const F_BB_MIN := 0xD9EF8236
const F_BB_MAX := 0xE78AA618
const F_ARCH_NAME := 0xE6E17F14
## Footprint radius when a model's definition lives outside the map blocks (the prop archives). Props are small.
const PROP_RADIUS := 1.0

## Shop door from the nm_01b interior instance, used as the default search centre.
const SHOP_DOOR := [-211.315, 2240.317, 2.102]
const DEFAULT_RADIUS := 32.0


static func cache_dir() -> String:
	return RoomDoc.project_dir().path_join("library").path_join("area-cache")


static func display_of(game: Array) -> Array:
	## Game Z-up (x, y, z) -> the view's Y-up point (x, z, -y).
	return [float(game[0]), float(game[2]), -float(game[1])]


static func game_of_display(shown: Array) -> Array:
	## Inverse of display_of. Slot positions are game space, not this.
	return [float(shown[0]), -float(shown[2]), float(shown[1])]


## Everything comes from the user's own game install through sixng, the extractor that ships next to
## TURF.exe: no other tool, no name list, nothing outside the library folder.
static func tools() -> Dictionary:
	var game := ModelLoad.saved_game()
	var sixng := ModelLoad.find_sixng()
	## Map files are only in the full index (coverage_work); the quick one lists models. Until the full one
	## is built, the quick one is all there is.
	var full := ModelLoad.coverage_work(game) if game != "" and ModelLoad.coverage_ready(game) else ModelLoad.work_dir()
	return {"game": game, "sixng": sixng, "work": ModelLoad.work_dir(), "full": full,
		"levels": game.path_join(ModelLoad.ARCHIVE) if game != "" else ""}


static func fingerprint() -> Dictionary:
	var t := tools()
	var levels := str(t.levels)
	return {
		"version": INDEX_VERSION,
		"levels": levels.get_file(),
		"levels_size": _file_size(levels),
		"levels_mtime": FileAccess.get_modified_time(levels) if levels != "" else 0,
	}


static func _file_size(path: String) -> int:
	if path == "" or not FileAccess.file_exists(path):
		return -1
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return -1
	var n := f.get_length()
	f.close()
	return n


static func blocks_path() -> String:
	return cache_dir().path_join("blocks.json")


static func block_file(name: String, folder := "blocks") -> String:
	return cache_dir().path_join(folder).path_join(name + ".jsonl")


## [{name, count, min:[x,y], max:[x,y], reach}] for every map cell. Empty before the first index.
static func block_table() -> Array:
	var t = RoomDoc.read_json(blocks_path(), {})
	if typeof(t) != TYPE_DICTIONARY:
		return []
	return t.get("blocks", [])


static func cache_ready() -> bool:
	if not FileAccess.file_exists(blocks_path()):
		return false
	var have = RoomDoc.read_json(blocks_path(), {})
	var want := fingerprint()
	if typeof(have) != TYPE_DICTIONARY:
		return false
	var fp: Dictionary = have.get("fingerprint", {})
	return int(fp.get("version", 0)) == INDEX_VERSION and int(fp.get("levels_size", -2)) == int(want.levels_size) and int(fp.get("levels_mtime", -2)) == int(want.levels_mtime)


static func _sixng(t: Dictionary, args: Array, out: Array = [], work := "") -> int:
	var full := ["--game", str(t.game), "--work", str(t.work) if work == "" else work, "--quiet"] + args
	return OS.execute(str(t.sixng), PackedStringArray(full), out, false)


## The full archive index (every resource, the map files among them). Shared with the Library, which
## builds it once alongside the quick model index (about 9 minutes).
static func ensure_full_index(t: Dictionary, progress := Callable()) -> String:
	var game := str(t.game)
	var work := ModelLoad.coverage_work(game)
	for attempt in 2:
		while ModelLoad.coverage_busy():
			if progress.is_valid():
				progress.call("Waiting for the full game index the Library is building (about 9 minutes)...", 0, 0)
			OS.delay_msec(1000)
		## The Library marks it ready a moment after its run ends.
		for i in 10:
			if ModelLoad.coverage_ready(game):
				return ""
			OS.delay_msec(500)
	if progress.is_valid():
		progress.call("Indexing every game file (about 9 minutes)...", 0, 0)
	DirAccess.make_dir_recursive_absolute(work)
	var pid := OS.create_process(str(t.sixng), PackedStringArray(["--game", game, "--work", work, "--quiet", "index", "levels"]))
	if pid <= 0:
		return "Could not start sixng.exe."
	ModelLoad.coverage_pid = pid
	while OS.is_process_running(pid):
		OS.delay_msec(1000)
	if not FileAccess.file_exists(work.path_join("index/levels.json")) or OS.get_process_exit_code(pid) != 0 and not ModelLoad.coverage_ready(game):
		return "sixng could not index every game file (exit %d). Close Open area and try again." % OS.get_process_exit_code(pid)
	var flag := FileAccess.open(work.path_join("ready"), FileAccess.WRITE)
	flag = null
	return ""


## The extractor's own archive index (also what the Library's model loader builds). Waits for a
## build the Library already started instead of starting a second one into the same folder.
static func ensure_sixng_index(t: Dictionary, progress := Callable()) -> String:
	var index := str(t.work).path_join("index").path_join("levels.json")
	while ModelLoad.index_busy():
		if progress.is_valid():
			progress.call("Waiting for the game index the Library is building (about 8 minutes)...", 0, 0)
		OS.delay_msec(1000)
	if FileAccess.file_exists(index):
		return ""
	if progress.is_valid():
		progress.call("Indexing the game archive (about 8 minutes)...", 0, 0)
	DirAccess.make_dir_recursive_absolute(str(t.work))
	var pid := OS.create_process(str(t.sixng), PackedStringArray(["--game", str(t.game), "--work", str(t.work), "--quiet", "turbo-index", "levels"]))
	if pid <= 0:
		return "Could not start sixng.exe."
	ModelLoad.index_pid = pid
	while OS.is_process_running(pid):
		OS.delay_msec(1000)
	if not FileAccess.file_exists(index):
		return "sixng could not index levels.rpf (exit %d). Close Open area and try again." % OS.get_process_exit_code(pid)
	return ""


## Index the whole island once. progress(text, done, total) may run on a thread.
## 1. sixng meta lists what every metadata resource of levels.rpf holds.
## 2. Map files (placement lists) and model definition files are extracted raw, a chunk at a time.
## 3. Placements go into 512 m cells (jsonl + x,y,footprint .xy); model names come from sixng's list.
static var _build_lock := Mutex.new()


static func ensure_index(progress := Callable()) -> String:
	## One build at a time; a second caller waits for it and then finds the index ready.
	if not _build_lock.try_lock():
		if progress.is_valid():
			progress.call("The map index is already being built; waiting for it...", 0, 0)
		_build_lock.lock()
	var err := _ensure_index(progress)
	_build_lock.unlock()
	return err


static func _ensure_index(progress: Callable) -> String:
	var t := tools()
	if str(t.game) == "":
		return "Pick the game folder on Home first (the folder with levels.rpf)."
	if str(t.sixng) == "":
		return "Couldn't find sixng.exe. It belongs next to TURF.exe."
	if cache_ready():
		return _ensure_boxes(t, progress)
	## The index that ships with T.U.R.F., when it was built from this game build: seconds, not minutes.
	if IndexPack.install_area(str(t.game), progress) and cache_ready():
		return _ensure_boxes(t, progress)
	var err := ensure_sixng_index(t, progress)
	if err == "":
		err = ensure_full_index(t, progress)
	if err != "":
		return err
	t = tools()
	var started := Time.get_ticks_msec()
	if progress.is_valid():
		progress.call("Reading what every map file holds (about 3 minutes)…", 0, 0)
	var picks := _pick_files(t)
	if picks.has("error"):
		return str(picks.error)
	var map_ids: Dictionary = picks.map
	var def_ids: Dictionary = picks.defs
	var all: Array = map_ids.keys()
	for id in def_ids:
		if not map_ids.has(id):
			all.append(id)
	if all.is_empty():
		return "sixng found no map files in levels.rpf."
	## Built beside the old index and swapped in only when complete: a failed or stopped build leaves
	## the last good index working.
	var build := cache_dir().path_join("blocks-build")
	_remove_dir(build)
	_remove_dir(cache_dir().path_join("raw-tmp"))
	DirAccess.make_dir_recursive_absolute(build)
	var cells := {}
	var need := {}
	var arch := {}
	var boxes := {}
	var total := 0
	var chunk := 2500
	var i := 0
	while i < all.size():
		var part: Array = all.slice(i, i + chunk)
		if progress.is_valid():
			progress.call("Indexing the map: %d of %d files, %d placements so far…" % [i, all.size(), total], i, all.size())
		## A fresh folder per chunk: Windows may still be deleting the last one.
		var tmp := cache_dir().path_join("raw-tmp").path_join(str(i))
		var files := _extract_raw(t, part, tmp)
		if files.has("error"):
			files = _extract_raw(t, part, tmp + "-again")
		if files.has("error"):
			_remove_dir(cache_dir().path_join("raw-tmp"))
			return str(files.error)
		for id in files:
			var data := FileAccess.get_file_as_bytes(str(files[id]))
			total += _scan_file(str(id), data, map_ids.has(id), def_ids.has(id), cells, need, arch, boxes)
		_remove_dir(tmp)
		_remove_dir(tmp + "-again")
		var wrote := _flush_cells(cells)
		if wrote != "":
			return wrote
		i += chunk
	_remove_dir(cache_dir().path_join("raw-tmp"))
	if total == 0:
		return "sixng extracted the map files but none held placements."
	if progress.is_valid():
		progress.call("Naming %d models…" % need.size(), all.size(), all.size())
	var table: Array = []
	for name in cells:
		var c: Dictionary = cells[name]
		var row := {"name": name, "count": int(c.count), "min": [c.lo.x, c.lo.y], "max": [c.hi.x, c.hi.y]}
		_write_xy(row, c.rows, arch, "blocks-build")
		table.append(row)
	table.sort_custom(func(a, b): return str(a.name) < str(b.name))
	var radii := {}
	for h in need:
		if arch.has(h):
			radii[str(h)] = snappedf(float(arch[h]), 0.01)
	RoomDoc.write_json(cache_dir().path_join("archetypes.json"), radii)
	_write_boxes(boxes, need)
	_radius_cache = {}
	_xy_cache = {}
	var names := _sixng_names(t, need)
	## Swap the finished cells in. blocks.json is written last, so the index only counts as ready once all is there.
	var live := cache_dir().path_join("blocks")
	var old := cache_dir().path_join("blocks-old")
	_remove_dir(old)
	if DirAccess.dir_exists_absolute(live) and DirAccess.rename_absolute(live, old) != OK:
		return "Could not replace the old map index in %s (is a file in it open?)." % live
	if DirAccess.rename_absolute(build, live) != OK:
		return "Could not move the new map index into %s." % live
	_remove_dir(old)
	var names_out := {}
	for h in names:
		names_out[str(h)] = names[h]
	RoomDoc.write_json(cache_dir().path_join("names.json"), names_out)
	_names_cache = {}
	var fp := fingerprint()
	fp["records"] = total
	fp["named"] = names.size()
	fp["map_files"] = map_ids.size()
	fp["seconds"] = (Time.get_ticks_msec() - started) / 1000
	RoomDoc.write_json(blocks_path(), {"fingerprint": fp, "blocks": table})
	return ""


## Which metadata resources hold placements (map files) and which hold model definitions.
## Interior room lists (they carry STRUCT_INTERIOR_LIST) are in the interior's own space, not the world's: skipped.
static func boxes_path() -> String:
	return cache_dir().path_join("archetype_boxes.json")


static func _write_boxes(boxes: Dictionary, need: Dictionary) -> void:
	var out := {}
	for h in need:
		if boxes.has(h):
			var b: Array = boxes[h]
			out[str(h)] = b.map(func(v): return snappedf(float(v), 0.01))
	RoomDoc.write_json(boxes_path(), out)
	_box_cache = {}


## Each model's own bounding box, for the area test. An index made before boxes were kept gets them
## here once: only the model definition files are read (about a minute), the placements stay as they are.
static func _ensure_boxes(t: Dictionary, progress: Callable) -> String:
	if FileAccess.file_exists(boxes_path()) and FileAccess.get_file_as_bytes(boxes_path()).size() > 2:
		return ""
	if progress.is_valid():
		progress.call("Reading model sizes (once, about a minute)…", 0, 0)
	var picks := _pick_files(t)
	if picks.has("error"):
		return ""  # the radius test still works
	var ids: Array = picks.defs.keys()
	var need := {}
	var raw = RoomDoc.read_json(cache_dir().path_join("archetypes.json"), {})
	if typeof(raw) == TYPE_DICTIONARY:
		for k in raw:
			need[int(k)] = true
	var boxes := {}
	var arch := {}
	var i := 0
	while i < ids.size():
		if progress.is_valid():
			progress.call("Reading model sizes: %d of %d files…" % [i, ids.size()], i, ids.size())
		var tmp := cache_dir().path_join("raw-tmp").path_join("boxes-%d" % i)
		var files := _extract_raw(t, ids.slice(i, i + 2500), tmp)
		for id in files:
			if str(id) == "error":
				continue
			var data := FileAccess.get_file_as_bytes(str(files[id]))
			if data.size() < 0x50 or data.slice(0x10, 0x15).get_string_from_ascii() != "0DRPz":
				continue
			var meta := RoomBuild.Meta.new(data)
			if not meta.ok():
				continue
			meta.parse()
			if meta.structs.has(ARCHETYPE):
				_read_archetypes(meta, arch, boxes)
		_remove_dir(tmp)
		i += 2500
	_remove_dir(cache_dir().path_join("raw-tmp"))
	if boxes.is_empty():
		return ""
	_write_boxes(boxes, need)
	return ""


static var _box_cache := {}


## The model's box placed in the world, as an x/y rect: [min x, min y, max x, max y]. Empty when the box is unknown.
static func placed_rect(arch: int, position: Array, rotation: Array, scale: Array) -> Array:
	if _box_cache.is_empty():
		var raw = RoomDoc.read_json(boxes_path(), {})
		if typeof(raw) == TYPE_DICTIONARY:
			for k in raw:
				_box_cache[int(k)] = raw[k]
		_box_cache[-1] = []
	var b: Array = _box_cache.get(arch, [])
	if b.size() != 6:
		return []
	var q := RoomDoc.to_world_q(rotation)
	var sxy := float(scale[0]) if scale.size() > 0 else 1.0
	var sz := float(scale[1]) if scale.size() > 1 else 1.0
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for c in 8:
		var v := Vector3(b[3] if c & 1 else b[0], b[4] if c & 2 else b[1], b[5] if c & 4 else b[2])
		v = q * Vector3(v.x * sxy, v.y * sxy, v.z * sz)
		lo = Vector2(minf(lo.x, v.x), minf(lo.y, v.y))
		hi = Vector2(maxf(hi.x, v.x), maxf(hi.y, v.y))
	var p := Vector2(float(position[0]), float(position[1]))
	return [p.x + lo.x, p.y + lo.y, p.x + hi.x, p.y + hi.y]


static func _pick_files(t: Dictionary) -> Dictionary:
	var scan := cache_dir().path_join("scan")
	_remove_dir(scan)
	var out: Array = []
	var rc := _sixng(t, ["meta", "-o", scan, ModelLoad.ARCHIVE], out, str(t.full))
	var index := scan.path_join("meta").path_join("levels").path_join("index.jsonl")
	var f := FileAccess.open(index, FileAccess.READ)
	if f == null:
		return {"error": "sixng could not list the map files (exit %d). %s" % [rc, "\n".join(out).strip_edges().left(300)]}
	var map := {}
	var defs := {}
	var k_map := "%08x" % MAP_DATA
	var k_ent := "%08x" % ENTITY
	var k_mlo := "%08x" % MLO_INSTANCE
	var k_arch := "%08x" % ARCHETYPE
	var k_room := "%08x" % INTERIOR_LIST
	while not f.eof_reached():
		var line := f.get_line()
		var has_arch := line.contains(k_arch)
		var has_map := line.contains(k_map) and (line.contains(k_ent) or line.contains(k_mlo))
		if not has_arch and not has_map:
			continue
		var e = JSON.parse_string(line)
		if not e is Dictionary:
			continue
		var s := {}
		for pair in e.get("structs", []):
			if int(pair[1]) > 0:
				s[str(pair[0])] = true
		var id := str(e.id)
		if s.has(k_arch):
			defs[id] = true
		elif s.has(k_map) and (s.has(k_ent) or s.has(k_mlo)) and not s.has(k_room):
			map[id] = true
	f.close()
	_remove_dir(scan)
	return {"map": map, "defs": defs}


## Extract entries raw into dir (emptied first). Returns {id: file} or {"error": text}.
static func _extract_raw(t: Dictionary, ids: Array, dir: String) -> Dictionary:
	_remove_dir(dir)
	DirAccess.make_dir_recursive_absolute(dir)
	var list := dir.path_join("ids.txt")
	var f := FileAccess.open(list, FileAccess.WRITE)
	if f == null:
		return {"error": "Could not write %s." % list}
	for id in ids:
		f.store_line(str(id))
	f.close()
	var out: Array = []
	var rc := _sixng(t, ["extract", "--id-file", list, "--raw", "-o", dir, ModelLoad.ARCHIVE], out, str(t.full))
	var got := {}
	var man := FileAccess.open(dir.path_join("manifest.jsonl"), FileAccess.READ)
	if man == null:
		return {"error": "sixng could not extract the map files (exit %d). %s" % [rc, "\n".join(out).strip_edges().left(300)]}
	while not man.eof_reached():
		var line := man.get_line().strip_edges()
		if line == "":
			continue
		var e = JSON.parse_string(line)
		if e is Dictionary and str(e.get("status", "")) == "ok" and not (e.get("files", []) as Array).is_empty():
			got[str(e.id)] = dir.path_join(str(e.files[0]))
	man.close()
	return got


static func _cell_name(x: float, y: float) -> String:
	var cx := int(floor(x / CELL))
	var cy := int(floor(y / CELL))
	return "%s%02d_%s%02d" % ["w" if cx < 0 else "e", absi(cx), "s" if cy < 0 else "n", absi(cy)]


## Write each cell's new lines and close its file again: the island has over a thousand cells, and Windows
## lets a program hold only about 500 files open. Returns "" or the error.
static func _flush_cells(cells: Dictionary) -> String:
	for name in cells:
		var c: Dictionary = cells[name]
		if (c.lines as PackedStringArray).is_empty():
			continue
		var path := block_file(name, "blocks-build")
		var f := FileAccess.open(path, FileAccess.READ_WRITE if c.written else FileAccess.WRITE)
		if f == null:
			return "Could not write %s (%s)." % [path, error_string(FileAccess.get_open_error())]
		f.seek_end()
		f.store_string("
".join(c.lines) + "
")
		f.close()
		c.written = true
		c.lines = PackedStringArray()
	return ""


## One extracted resource: its model definitions (footprints) and, for a map file, its placements.
## Returns how many placements it added.
static func _scan_file(id: String, data: PackedByteArray, is_map: bool, is_defs: bool, cells: Dictionary, need: Dictionary, arch: Dictionary, boxes := {}) -> int:
	if data.size() < 0x50 or data.slice(0x10, 0x15).get_string_from_ascii() != "0DRPz":
		return 0
	var meta := RoomBuild.Meta.new(data)
	if not meta.ok():
		return 0
	meta.parse()
	if is_defs and meta.structs.has(ARCHETYPE):
		_read_archetypes(meta, arch, boxes)
	if not is_map:
		return 0
	var records: Array = []
	var file := id.get_slice("@", 1)
	if meta.structs.has(ENTITY):
		_read_entities(meta, id, file, records, need)
	if meta.structs.has(MLO_INSTANCE):
		_read_landmarks(meta, data, id, file, records, need)
	var n := 0
	for rec in records:
		var p: Array = rec.position
		var x := float(p[0])
		var y := float(p[1])
		if not is_finite(x) or not is_finite(y) or absf(x) > 20000.0 or absf(y) > 20000.0:
			continue
		var name := _cell_name(x, y)
		if not cells.has(name):
			cells[name] = {"lines": PackedStringArray(), "written": false, "count": 0, "rows": [],
				"lo": Vector2(INF, INF), "hi": Vector2(-INF, -INF)}
		var c: Dictionary = cells[name]
		rec["block"] = name
		c.lo = Vector2(minf(c.lo.x, x), minf(c.lo.y, y))
		c.hi = Vector2(maxf(c.hi.x, x), maxf(c.hi.y, y))
		c.count = int(c.count) + 1
		if str(rec.kind) == "entity":
			var sc: Array = rec.scale
			c.rows.append([x, y, int(rec.archetype), maxf(absf(float(sc[0])), absf(float(sc[1])))])
		else:
			c.rows.append([x, y, -1, 1.0])
		c.lines.append(JSON.stringify(rec))
		n += 1
	return n


## Each model's footprint: the distance from its pivot to the far side of its bounding sphere, in metres.
static func _read_archetypes(meta: RoomBuild.Meta, arch: Dictionary, boxes := {}) -> void:
	var name_m := meta.member(ARCHETYPE, F_ARCH_NAME)
	var c_m := meta.member(ARCHETYPE, F_BS_CENTRE)
	var r_m := meta.member(ARCHETYPE, F_BS_RADIUS)
	if name_m < 0 or c_m < 0 or r_m < 0:
		return
	var lo_m := meta.member(ARCHETYPE, F_BB_MIN)
	var hi_m := meta.member(ARCHETYPE, F_BB_MAX)
	for o in meta.objects(ARCHETYPE):
		var h := meta.u32(o + name_m)
		if lo_m >= 0 and hi_m >= 0:
			var b := []
			for k in 3:
				b.append(meta.d.decode_float(o + lo_m + 4 * k))
			for k in 3:
				b.append(meta.d.decode_float(o + hi_m + 4 * k))
			var good := true
			for k in 3:
				if not is_finite(b[k]) or not is_finite(b[k + 3]) or b[k] > b[k + 3] or b[k + 3] - b[k] > 5000.0:
					good = false
			if good:
				if boxes.has(h):
					var a: Array = boxes[h]
					for k in 3:
						b[k] = minf(b[k], a[k])
						b[k + 3] = maxf(b[k + 3], a[k + 3])
				boxes[h] = b
		var c := Vector2(meta.d.decode_float(o + c_m), meta.d.decode_float(o + c_m + 4))
		var r := c.length() + meta.d.decode_float(o + r_m)
		if is_finite(r) and r > 0.0 and r < 5000.0:
			arch[h] = maxf(float(arch.get(h, 0.0)), r)


## x, y, footprint triples of a cell's placed objects, so the map can count a circle without reading the jsonl.
## The cell's bounds grow by its largest footprint, so a circle beside the cell still finds its big pieces.
static func _write_xy(row: Dictionary, rows: Array, arch: Dictionary, folder := "blocks") -> void:
	var xyr := PackedFloat32Array()
	var reach := 0.0
	for e in rows:
		var r := (float(arch.get(int(e[2]), PROP_RADIUS)) if int(e[2]) != -1 else 0.0) * float(e[3])
		xyr.append(float(e[0]))
		xyr.append(float(e[1]))
		xyr.append(r)
		reach = maxf(reach, r)
	var f := FileAccess.open(block_file(str(row.name), folder) + ".xy", FileAccess.WRITE)
	if f != null:
		f.store_buffer(xyr.to_byte_array())
		f.close()
	if row.has("min"):
		row["min"] = [float(row.min[0]) - reach, float(row.min[1]) - reach]
		row["max"] = [float(row.max[0]) + reach, float(row.max[1]) + reach]
	row["reach"] = reach


## Placements of a map file: full detail (HD) and stand-alone (orphan HD) only; the distance stand-ins
## (LOD, SLOD) are other copies of the same buildings.
static func _read_entities(meta: RoomBuild.Meta, id: String, file: String, records: Array, need: Dictionary) -> void:
	var pos_m := meta.member(ENTITY, RoomBuild.joaat("position"))
	var rot_m := meta.member(ENTITY, RoomBuild.joaat("rotation"))
	var arch_m := meta.member(ENTITY, RoomBuild.F_ENT_ARCHETYPE)
	var flag_m := meta.member(ENTITY, RoomBuild.joaat("flags"))
	var sxy_m := meta.member(ENTITY, RoomBuild.F_SCALEXY)
	var sz_m := meta.member(ENTITY, RoomBuild.F_SCALEZ)
	var lod_m := meta.member(ENTITY, F_LOD_LEVEL)
	if pos_m < 0 or arch_m < 0 or rot_m < 0:
		return
	var i := -1
	for o in meta.objects(ENTITY):
		i += 1
		if lod_m >= 0:
			var lod := meta.d[o + lod_m]
			if lod != LOD_HD and lod != LOD_ORPHAN_HD:
				continue
		var arch := meta.u32(o + arch_m)
		need[arch] = true
		var pos := [meta.d.decode_float(o + pos_m), meta.d.decode_float(o + pos_m + 4), meta.d.decode_float(o + pos_m + 8)]
		var rot := [meta.d.decode_float(o + rot_m), meta.d.decode_float(o + rot_m + 4), meta.d.decode_float(o + rot_m + 8), meta.d.decode_float(o + rot_m + 12)]
		var sxy := meta.d.decode_float(o + sxy_m) if sxy_m >= 0 else 1.0
		var sz := meta.d.decode_float(o + sz_m) if sz_m >= 0 else 1.0
		records.append({
			"id": "%s#%d" % [file, i],
			"kind": "entity",
			"scope": "instance",
			"resource": id,
			"index": i,
			"offset": o,
			"archetype": arch,
			"guid": RoomBuild.hex64(meta.u64(o + 0x20)),
			"position": pos,
			"rotation": rot,
			"scale": [sxy, sz],
			"flags": meta.u32(o + flag_m) if flag_m >= 0 else 0,
		})


static func _read_landmarks(meta: RoomBuild.Meta, data: PackedByteArray, id: String, file: String, records: Array, need: Dictionary) -> void:
	var i := 0
	for o in meta.objects(MLO_INSTANCE):
		if o + 0x48 > data.size():
			continue
		var arch := meta.u32(o + 0x44)
		need[arch] = true
		var pos := [meta.d.decode_float(o + 0x38), meta.d.decode_float(o + 0x3C), meta.d.decode_float(o + 0x40)]
		records.append({
			"id": "%s#mlo%d" % [file, i],
			"kind": "landmark",
			"scope": "interior-instance",
			"resource": id,
			"index": i,
			"offset": o,
			"archetype": arch,
			"guid": RoomBuild.hex64(meta.u64(o + 0x20)),
			"position": pos,
			"rotation": [meta.d.decode_float(o + 0x10), meta.d.decode_float(o + 0x14), meta.d.decode_float(o + 0x18), meta.d.decode_float(o + 0x1C)],
			"scale": [1.0, 1.0],
			"flags": 0,
		})
		i += 1


## Model names from sixng's own list of the archive's meshes (name -> hash), for the hashes placed.
static func _sixng_names(t: Dictionary, need: Dictionary) -> Dictionary:
	var found := {}
	var out: Array = []
	## The full index: the quick one names only a few thousand models.
	_sixng(t, ["list", ModelLoad.ARCHIVE, "--kind", "rageobj", "--rtype", "dr,ft", "--ndjson"], out, str(t.full))
	for chunk in out:
		for line in str(chunk).split("\n", false):
			var at := line.find("\"name\":\"")
			if at < 0:
				continue
			at += 8
			var end := line.find("\"", at)
			if end <= at:
				continue
			var name := line.substr(at, end - at)
			var h := RoomBuild.joaat(name.to_lower())
			if need.has(h) and not found.has(h):
				found[h] = name
	return found

static var _names_cache := {}


static func model_names() -> Dictionary:
	if _names_cache.is_empty():
		var raw = RoomDoc.read_json(cache_dir().path_join("names.json"), {})
		if typeof(raw) == TYPE_DICTIONARY:
			for k in raw:
				_names_cache[int(k)] = str(raw[k])
	return _names_cache


## A building is several models that share a stem: the shell and its _dtl/_decal/... overlays.
## They have different footprints, so one can reach the square while the other does not.
static func _part_stem(model: String) -> String:
	var re := RegEx.create_from_string("(_(dtl|detail|details|dec|decal|decals|dcl|ovl|ovly|overlay|glass|em|emis|emissive|shadow|proxy|lod|rail|rails|frame|frames|ns))+$")
	return re.sub(model.to_lower(), "")


static func _load_block(name: String, out: Array, names: Dictionary, center := Vector2.ZERO, radius := -1.0) -> void:
	var dropped: Array = []
	var kept: Array = []
	_load_block_pass(name, kept, names, center, radius, dropped)
	## Bring in the other parts of any building that reached the square, so no overlay floats alone:
	## for each kept part, the nearest copy of each sibling model (another model with the same stem).
	var by_stem := {}
	var have := {}
	for rec in kept:
		if str(rec.kind) == "entity":
			have[str(rec.model)] = true
			var st := _part_stem(str(rec.model))
			if not by_stem.has(st):
				by_stem[st] = []
			by_stem[st].append(rec.position)
	var best := {}
	for rec in dropped:
		var m := str(rec.model)
		var st := _part_stem(m)
		if have.has(m) or not by_stem.has(st):
			continue
		var p: Array = rec.position
		for q in by_stem[st]:
			var d := Vector2(float(p[0]) - float(q[0]), float(p[1]) - float(q[1])).length()
			if d < 60.0 and (not best.has(m) or d < best[m][0]):
				best[m] = [d, rec]
	for m in best:
		kept.append(best[m][1])
	out.append_array(kept)


static func _load_block_pass(name: String, out: Array, names: Dictionary, center: Vector2, radius: float, dropped: Array) -> void:
	var f := FileAccess.open(block_file(name), FileAccess.READ)
	if f == null:
		return
	while not f.eof_reached():
		var line := f.get_line()
		if line == "":
			continue
		var rec = JSON.parse_string(line)
		if not rec is Dictionary:
			continue
		var arch := int(rec.archetype)
		if radius >= 0.0:
			## The area is a square, radius = half its side. An object belongs to it when its footprint box
			## overlaps the square: buildings and ground pieces are large, and their pivot is often outside.
			## A square test keeps whole ground tiles in a block, where a circle test left a cross.
			var p: Array = rec.position
			var reach := radius
			var r: Array = []
			if str(rec.kind) == "entity":
				var sc: Array = rec.scale
				## The model's real box, turned the way it is placed. A long bridge or road strip has a huge
				## bounding radius, so the radius test pulled it in from far outside the square.
				r = placed_rect(arch, p, rec.rotation, sc)
				reach += footprint(arch) * maxf(absf(float(sc[0])), absf(float(sc[1])))
			var outside := false
			if r.size() == 4:
				outside = r[2] < center.x - radius or r[0] > center.x + radius or r[3] < center.y - radius or r[1] > center.y + radius
			else:
				outside = absf(float(p[0]) - center.x) > reach or absf(float(p[1]) - center.y) > reach
			if outside:
				if str(rec.kind) == "entity":
					rec["archetype"] = arch
					rec["model"] = str(names.get(arch, "unk_%08x" % arch))
					dropped.append(rec)
				continue
		rec["archetype"] = arch
		rec["model"] = str(names.get(arch, "unk_%08x" % arch))
		out.append(rec)
	f.close()


## Blocks whose placements reach within radius of (x, y).
static func blocks_near(center: Vector2, radius: float) -> Array:
	var out: Array = []
	for row in block_table():
		if not row.has("min"):
			continue
		var r := Rect2(Vector2(row.min[0], row.min[1]), Vector2(row.max[0] - row.min[0], row.max[1] - row.min[1]))
		if r.grow(radius).has_point(center):
			out.append(str(row.name))
	return out


static var _xy_cache := {}


## How many objects reach into the square (half side = radius), counting each object's own footprint.
## Reads only the small .xy files (x, y, footprint per object).
static func count_near(center: Vector2, radius: float) -> int:
	var n := 0
	for name in blocks_near(center, radius):
		if not _xy_cache.has(name):
			_xy_cache[name] = FileAccess.get_file_as_bytes(block_file(name) + ".xy").to_float32_array()
		var xyr: PackedFloat32Array = _xy_cache[name]
		var i := 0
		while i + 2 < xyr.size():
			var dx := xyr[i] - center.x
			var dy := xyr[i + 1] - center.y
			var reach := radius + xyr[i + 2]
			if absf(dx) <= reach and absf(dy) <= reach:
				n += 1
			i += 3
	return n


static var _radius_cache := {}


## Footprint radius (metres, scale 1) of a model, from the map blocks' own definitions.
static func footprint(archetype: int) -> float:
	if _radius_cache.is_empty():
		var raw = RoomDoc.read_json(cache_dir().path_join("archetypes.json"), {})
		if typeof(raw) == TYPE_DICTIONARY:
			for k in raw:
				_radius_cache[int(k)] = float(raw[k])
		_radius_cache[-1] = 0.0
	return float(_radius_cache.get(archetype, PROP_RADIUS))


## Every placement within radius of (x, y), from the blocks that reach there.
static func load_near(center: Vector2, radius: float) -> Array:
	var out: Array = []
	var names := model_names()
	for name in blocks_near(center, radius):
		_load_block(name, out, names, center, radius)
	return out


## Every placement of every block. Large; for tests and checks.
static func load_index() -> Array:
	var out: Array = []
	var names := model_names()
	for row in block_table():
		_load_block(str(row.name), out, names)
	return out


## Search all blocks without loading them: model names first, then the raw lines of matching blocks.
static func search_all(query: String, limit := 30) -> Array:
	var q := query.strip_edges().to_lower()
	if q == "":
		return []
	var names := model_names()
	var hashes := {}
	for h in names:
		if str(names[h]).to_lower().contains(q):
			hashes[h] = true
	var out: Array = []
	for row in block_table():
		var f := FileAccess.open(block_file(str(row.name)), FileAccess.READ)
		if f == null:
			continue
		while not f.eof_reached() and out.size() < limit:
			var line := f.get_line()
			if line == "":
				continue
			var hit := line.to_lower().contains(q)
			if not hit and not hashes.is_empty():
				var at := line.find("\"archetype\":")
				if at >= 0:
					var end := line.find(",", at)
					hit = hashes.has(int(line.substr(at + 12, end - at - 12)))
			if not hit:
				continue
			var rec = JSON.parse_string(line)
			if rec is Dictionary:
				var arch := int(rec.archetype)
				rec["archetype"] = arch
				rec["model"] = str(names.get(arch, "unk_%08x" % arch))
				out.append(rec)
		f.close()
		if out.size() >= limit:
			break
	## Interiors first: they are the places people look for.
	out.sort_custom(func(a, b): return str(a.kind) == "landmark" and str(b.kind) != "landmark")
	return out


static func parse_coords(query: String) -> Variant:
	var parts := query.replace(",", " ").split(" ", false)
	if parts.size() < 2:
		return null
	if not parts[0].is_valid_float() or not parts[1].is_valid_float():
		return null
	var z := float(parts[2]) if parts.size() >= 3 and parts[2].is_valid_float() else 0.0
	return [float(parts[0]), float(parts[1]), z]


static func search(records: Array, query: String, limit := 24) -> Array:
	var q := query.strip_edges()
	var coords = parse_coords(q)
	var hits: Array = []
	if coords != null:
		for rec in records:
			if str(rec.get("kind", "")) != "entity":
				continue
			var p: Array = rec.position
			var d := Vector2(float(p[0]), float(p[1])).distance_to(Vector2(coords[0], coords[1]))
			hits.append([d, rec])
		hits.sort_custom(func(a, b): return a[0] < b[0])
	else:
		var needle := q.to_lower()
		for rec in records:
			var blob := "%s %s %s" % [str(rec.get("model", "")), str(rec.get("resource", "")), str(rec.get("id", ""))]
			if needle != "" and not blob.to_lower().contains(needle):
				continue
			var p: Array = rec.position
			hits.append([0.0, rec])
			if hits.size() >= limit * 4:
				break
	var out: Array = []
	for h in hits:
		out.append(h[1])
		if out.size() >= limit:
			break
	return out


static func slot_of(doc: RoomDoc, placement_id: String) -> int:
	for i in doc.n:
		if str(doc.slots[i].get("placement_id", "")) == placement_id:
			return i
	return -1


## The placement the editor is showing, in game metres. Same record a click selects.
static func resolve(doc: RoomDoc, placement_id: String) -> Dictionary:
	var i := slot_of(doc, placement_id)
	if i < 0:
		return {}
	var s: Dictionary = doc.slots[i]
	var st := doc.state(i)
	return {
		"id": placement_id,
		"slot": i,
		"model": st.model,
		"scope": str(s.get("scope", "instance")),
		"resource": str(s.get("resource", "")),
		"archive": str(s.get("archive", "")),
		"index": int(s.get("index", -1)),
		"offset": int(s.get("offset", -1)),
		"position": st.position,
		"rotation": st.rotation,
		"scale": st.scale,
		"original": s.position,
	}


## The same write the inspector uses: move the node, then commit_nodes.
static func submit(ed: Editor, placement_id: String, position: Array) -> String:
	var i := slot_of(ed.doc, placement_id)
	if i < 0:
		return "No placement %s in this area." % placement_id
	if not ed.doc.movable(i):
		return "Placement %s is locked." % placement_id
	if position.size() != 3:
		return "Position needs 3 numbers."
	ed.begin("Move")
	ed.objs[i].position = Vector3(float(position[0]), float(position[1]), float(position[2]))
	ed.commit_nodes([i])
	return ""


## A room already made from this index for the same spot and size (older rooms are remade).
static func existing_area(center: Array, radius: float, slack := 3.0) -> String:
	for name in RoomDoc.list_rooms():
		var dir := RoomDoc.rooms_dir().path_join(name)
		var src = RoomDoc.read_json(dir.path_join("source.json"), {})
		if typeof(src) != TYPE_DICTIONARY or str(src.get("kind", "")) != "area":
			continue
		var c: Array = src.get("center", [])
		if c.size() < 2 or int(src.get("version", 1)) < 5 or not is_equal_approx(float(src.get("radius", -1.0)), radius):
			continue
		if Vector2(float(c[0]), float(c[1])).distance_to(Vector2(float(center[0]), float(center[1]))) <= slack:
			return dir
	return ""


## Write a room folder the normal editor opens. Returns "" or an error.
## The sidewalk objects worth seeing. Interior clutter (ceiling lights, mannequins, stock) is not the street.
static func _street_prop(model: String) -> bool:
	var m := model.to_lower()
	if m.contains("ceiling") or m.contains("mannequin") or m.contains("jewel") or m.contains("litter") or m.contains("rug") or m.contains("watch") or m.contains("beer") or m.contains("insulation") or m.contains("membrane") or m.contains("hardhat"):
		return false
	return m.contains("door") or m.contains("bin") or m.contains("meter") or m.contains("bollard") or m.contains("streetlight") or m.contains("hydrant") or m.contains("barrier") or m.contains("sign") or m.contains("bench") or m.contains("planter") or m.contains("canopy")


static func _shell_stem(model: String) -> String:
	var re := RegEx.new()
	if re.compile("^(nm_[a-z0-9]+_shops_\\d+[a-z])") != OK:
		return ""
	var hit := re.search(model.to_lower())
	if hit == null:
		return ""
	return hit.get_string(1)


static func _is_street(model: String) -> bool:
	var m := model.to_lower()
	for word in ["parking", "meter", "streetlight", "bollard", "hydrant", "bin_", "litter", "noparking", "barrier", "sign_route", "sign_reg", "sign_parking", "payatmeter"]:
		if m.contains(word):
			return true
	return false


## The one building whose shell sits nearest the spot: its wall, roof, floor and detail meshes, its doors, and the props inside that shop. Not the street.
static func _pick_building(records: Array, center: Array) -> Array:
	var cx := float(center[0])
	var cy := float(center[1])
	var here := Vector2(cx, cy)
	## Score each building by its nearest piece. The shell pivot can sit on the far end of a long row.
	var best := {}
	for rec in records:
		if str(rec.get("kind", "")) != "entity":
			continue
		var stem := _shell_stem(str(rec.get("model", "")))
		if stem == "":
			continue
		var p: Array = rec.position
		var d := Vector2(float(p[0]), float(p[1])).distance_to(here)
		if not best.has(stem) or d < float(best[stem]):
			best[stem] = d
	var shell := ""
	var shell_d := 80.0
	for stem in best:
		if float(best[stem]) < shell_d:
			shell_d = float(best[stem])
			shell = str(stem)
	if shell == "":
		return []
	var origin := here
	var origin_d := 40.0
	var milo := ""
	for rec in records:
		if str(rec.get("kind", "")) != "landmark":
			continue
		if not str(rec.get("resource", "")).contains("milo"):
			continue
		var p: Array = rec.position
		var d := Vector2(float(p[0]), float(p[1])).distance_to(here)
		if d < origin_d:
			origin_d = d
			origin = Vector2(float(p[0]), float(p[1]))
			milo = str(rec.resource)
	var picked: Array = []
	for rec in records:
		if str(rec.get("kind", "")) != "entity":
			continue
		var model := str(rec.get("model", ""))
		var low := model.to_lower()
		var p: Array = rec.position
		var d := Vector2(float(p[0]), float(p[1])).distance_to(origin)
		var take := false
		if low == shell or low.begins_with(shell + "_"):
			take = true
		elif milo != "" and str(rec.get("resource", "")) == milo:
			take = true
		elif d <= 18.0 and not _is_street(low) and not low.begins_with("nm_") and not low.begins_with("unk_"):
			take = true
		if take:
			picked.append([d, rec])
	picked.sort_custom(func(a, b): return a[0] < b[0])
	return picked


static func materialize_building(records: Array, center: Array, dest: String, focus_id := "", title := "Open area") -> String:
	var picked := _pick_building(records, center)
	if picked.is_empty():
		return "No building shell near that spot."
	return _write_room(picked, center, 18.0, dest, focus_id, title)


## records from load_near are already the square (footprints included): pass picked_already so they are all kept.
static func materialize(records: Array, center: Array, radius: float, dest: String, focus_id := "", title := "Open area", picked_already := false) -> String:
	var picked: Array = []
	var cx := float(center[0])
	var cy := float(center[1])
	for rec in records:
		if str(rec.get("kind", "")) != "entity":
			continue
		var p: Array = rec.position
		var d := Vector2(float(p[0]), float(p[1])).distance_to(Vector2(cx, cy))
		if not picked_already and (absf(float(p[0]) - cx) > radius or absf(float(p[1]) - cy) > radius):
			continue
		picked.append([d, rec])
	picked.sort_custom(func(a, b): return a[0] < b[0])
	if focus_id != "":
		var have := false
		for row in picked:
			if str(row[1].id) == focus_id:
				have = true
				break
		if not have:
			for rec in records:
				if str(rec.get("id", "")) == focus_id:
					picked.push_front([0.0, rec])
					break
	if picked.is_empty():
		return "Nothing is placed within %.0f m of that spot." % radius
	return _write_room(picked, center, radius, dest, focus_id, title)


static func _write_room(picked: Array, center: Array, radius: float, dest: String, focus_id: String, title: String) -> String:
	if DirAccess.dir_exists_absolute(dest):
		_remove_dir(dest)
	DirAccess.make_dir_recursive_absolute(dest)
	var slots: Array = []
	var resources := {}
	var lo := [INF, INF, INF]
	var hi := [-INF, -INF, -INF]
	var wanted := {}
	for row in picked:
		wanted[str(row[1].resource)] = true
	## The room keeps its own copy of each map file it came from, straight from levels.rpf.
	var got := _extract_raw(tools(), wanted.keys(), dest.path_join("originals-tmp")) if not wanted.is_empty() else {}
	if not got.has("error"):
		DirAccess.make_dir_recursive_absolute(dest.path_join("originals"))
		for res in got:
			var rel := "originals/%s.r7a" % str(res).get_slice("@", 1)
			DirAccess.rename_absolute(str(got[res]), dest.path_join(rel))
			resources[res] = {"file": rel, "entry": str(res)}
	_remove_dir(dest.path_join("originals-tmp"))
	for row in picked:
		var rec: Dictionary = row[1]
		var p: Array = rec.position
		for k in 3:
			lo[k] = minf(lo[k], float(p[k]))
			hi[k] = maxf(hi[k], float(p[k]))
		var res := str(rec.resource)
		slots.append({
			"slot": slots.size(),
			"model": str(rec.model),
			"position": rec.position,
			"rotation": rec.rotation,
			"scale": rec.scale,
			"room": 0,
			"placement_id": str(rec.id),
			"scope": "instance",
			"resource": res,
			"archive": str(rec.get("archive", "")),
			"index": int(rec.index),
			"offset": int(rec.offset),
			"archetype": int(rec.archetype),
			"guid": str(rec.get("guid", "")),
			"flags": int(rec.get("flags", 0)),
		})
	for k in 3:
		lo[k] -= 2.0
		hi[k] += 4.0
	var interior := {
		"interior": title,
		"kind": "area",
		"slots": slots,
		"rooms": [{"name": "street", "label": "Street", "bbox": [lo, hi]}],
	}
	var source := {
		"kind": "area",
		"version": 5,  # 5: real model boxes; 4: building parts load together; 3: square area (2 was a circle)
		"title": title,
		"center": center,
		"radius": radius,
		"focus_id": focus_id,
		"fingerprint": fingerprint(),
		"coordinate_space": "Slot position is game-world metres, Z-up. The view draws (x, z, -y). Moving X in the inspector moves game-world X.",
		"resources": resources,
		"note": "Each slot is one placed instance. The same model nearby is a different record. guid is shared by the model and is not an instance id.",
	}
	RoomDoc.write_json(dest.path_join("interior.json"), interior)
	RoomDoc.write_json(dest.path_join("source.json"), source)
	RoomDoc.write_json(dest.path_join("layout.json"), {"edits": {}})
	return ""


static func _remove_dir(dir: String) -> void:
	var d := DirAccess.open(dir)
	if d == null:
		return
	for f in d.get_files():
		DirAccess.remove_absolute(dir.path_join(f))
	for sub in d.get_directories():
		_remove_dir(dir.path_join(sub))
	DirAccess.remove_absolute(dir)


## ---------------------------------------------------------------- meshes for what the circle holds
## Model names that already have a mesh in a library the editor reads (folder names are <model>_<offset>).
static func meshed_models() -> Dictionary:
	var have := {}
	var roots: Array = RoomDoc.shared_roots()
	if not roots.has(ModelLoad.game_mesh_root()):
		roots.append(ModelLoad.game_mesh_root())
	for root in roots:
		var base := str(root).path_join("models")
		for arch in DirAccess.get_directories_at(base):
			for sub in DirAccess.get_directories_at(base.path_join(arch)):
				var cut := sub.rfind("_")
				if cut > 0 and FileAccess.file_exists(base.path_join(arch).path_join(sub).path_join("model.glb")):
					have[sub.left(cut)] = true
	return have


## Export from the game every model of the room that has no mesh yet: buildings, ground tiles, props.
## models: in the order they should arrive (nearest first). Each is fetched by its exact archive entry id
## (no name search), in growing chunks so the first meshes land in seconds; each chunk's textures are cut
## to editor size (WebP) on every core, then on_chunk(names) is called (from this thread) so a viewer can
## show them. stop() returning true ends it between chunks (the running extract is killed).
## Returns {"exported": n, "missing": [names with no mesh], "seconds": s}.
static func export_models(models: Array, progress := Callable(), on_chunk := Callable(), stop := Callable()) -> Dictionary:
	var started := Time.get_ticks_msec()
	var have := meshed_models()
	var want: Array = []
	var seen := {}
	for m in models:
		var name := str(m)
		if not have.has(name) and not name.begins_with("unk_") and not seen.has(name):
			seen[name] = true
			want.append(name)
	if want.is_empty():
		return {"exported": 0, "missing": [], "seconds": 0}
	var t := tools()
	if str(t.sixng) == "" or str(t.game) == "":
		return {"exported": 0, "missing": want, "error": "sixng or the game folder is not set."}
	var relay := func(text: String, _d: int, _n: int) -> void:
		if progress.is_valid():
			progress.call(text)
	IndexPack.install_sixng(str(t.game))
	var ierr := ensure_sixng_index(t, relay)
	if ierr == "":
		ierr = ensure_full_index(t, relay)
	if ierr != "":
		return {"exported": 0, "missing": want, "error": ierr}
	t = tools()
	var t_ids := Time.get_ticks_msec()
	var ids := model_ids(t)
	print("AREA setup %.1f s (ids %.1f s)" % [(Time.get_ticks_msec() - started) / 1000.0, (Time.get_ticks_msec() - t_ids) / 1000.0])
	var root := ModelLoad.game_mesh_root()
	var base := root.path_join("models").path_join("levels")
	DirAccess.make_dir_recursive_absolute(base)
	var tmp := cache_dir().path_join("fetch")
	DirAccess.make_dir_recursive_absolute(tmp)
	## One extractor run for the whole area: each start reloads the archive index (about 3 s) and two at
	## once only fight over the disk, while one run already works on many models at a time (small ones are
	## done within seconds). Models land while it goes on: the extractor appends one manifest line per
	## finished model, and each poll shrinks and hands over whatever finished since the last one.
	var runs: Array = [want]
	var manifest := root.path_join("manifest.jsonl")
	var claimed := {}
	var lock := Mutex.new()
	var landed_names := {}
	var count := {"exported": 0, "done": 0}   # lambdas copy ints, so the counters live here
	var no := 0
	var stopped := false
	var land := func(dirs: Array, names: Array) -> void:
		var t_shrink := Time.get_ticks_msec()
		_shrink_dirs(dirs, claimed, lock)
		var fresh: Array = []
		for n in names:
			if not landed_names.has(n):
				landed_names[n] = true
				fresh.append(n)
		count.exported += fresh.size()
		count.done += fresh.size()
		print("AREA landed %d (shrink %.1f s), %d of %d, at %.1f s" % [fresh.size(), (Time.get_ticks_msec() - t_shrink) / 1000.0, count.done, want.size(), (Time.get_ticks_msec() - started) / 1000.0])
		if progress.is_valid():
			progress.call("Getting models from the game: %d of %d..." % [count.done, want.size()])
		if on_chunk.is_valid() and not fresh.is_empty():
			on_chunk.call(fresh)
	## A last pass for anything a run did not deliver (a start that failed, a model it skipped).
	var retried := false
	while not runs.is_empty() and not stopped:
		var part: Array = runs.pop_front()
		no += 1
		var offset := FileAccess.get_size(manifest) if FileAccess.file_exists(manifest) else 0
		var r := {}
		for attempt in 3:
			r = _start_chunk(t, ids, root, tmp.path_join("ids_%d.txt" % no), part)
			if not r.is_empty():
				break
			OS.delay_msec(500)
		if r.is_empty():
			push_warning("AreaIndex: the extractor did not start for %d models" % part.size())
		else:
			var running := true
			while running:
				if stop.is_valid() and stop.call():
					OS.kill(int(r.pid))
					stopped = true
					break
				running = OS.is_process_running(int(r.pid))
				var got := _read_manifest(manifest, offset)
				offset = int(got.offset)
				if not got.dirs.is_empty():
					land.call(got.dirs, got.names)
				elif running:
					OS.delay_msec(100)
			print("AREA run %d: %d models, sixng %.1f s, at %.1f s" % [no, part.size(), (Time.get_ticks_msec() - int(r.t0)) / 1000.0, (Time.get_ticks_msec() - started) / 1000.0])
		if runs.is_empty() and not retried and not stopped:
			retried = true
			## Anything already on disk (an earlier session's export) lands now; the rest is asked for again.
			var left: Array = []
			for n in want:
				if not landed_names.has(n):
					left.append(n)
			if not left.is_empty():
				var have_now := meshed_models()
				var on_disk: Array = left.filter(func(n): return have_now.has(n))
				if not on_disk.is_empty():
					land.call([], _shrink_new(base, on_disk, claimed, lock))
				var again: Array = left.filter(func(n): return not have_now.has(n))
				if not again.is_empty():
					runs.append(again)
	_drop_unused_textures(root)
	var now := meshed_models()
	var missing: Array = []
	for name in want:
		if not now.has(name):
			missing.append(name)
	return {"exported": int(count.exported), "missing": missing, "seconds": (Time.get_ticks_msec() - started) / 1000.0}


## New lines of the extractor's manifest from byte offset on: {offset, dirs, names} of finished models.
## Only whole lines count (the extractor may be mid-write on the last one).
static func _read_manifest(path: String, offset: int) -> Dictionary:
	var out := {"offset": offset, "dirs": [], "names": []}
	if not FileAccess.file_exists(path) or FileAccess.get_size(path) <= offset:
		return out
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return out
	f.seek(offset)
	var bytes := f.get_buffer(f.get_length() - offset)
	f = null
	var cut := bytes.rfind(10)
	if cut < 0:
		return out
	out.offset = offset + cut + 1
	var root := path.get_base_dir()
	for line in bytes.slice(0, cut).get_string_from_utf8().split("\n", false):
		var e = JSON.parse_string(line)
		if typeof(e) != TYPE_DICTIONARY or str(e.get("status", "")) != "ok":
			continue
		for file in e.get("files", []):
			if str(file).ends_with("/model.glb"):
				var dir := root.path_join(str(file).get_base_dir())
				out.dirs.append(dir)
				var sub := dir.get_file()
				out.names.append(sub.left(sub.rfind("_")))
				break
	return out


## Cut the textures of these model folders to editor size (see _shrink_new). Half the cores: the extractor
## is still running beside it and needs the rest.
static func _shrink_dirs(dirs: Array, claimed: Dictionary, lock: Mutex) -> void:
	dirs = dirs.filter(func(d): return FileAccess.file_exists(str(d).path_join("model.json")))
	if dirs.is_empty():
		return
	var full: Array = []
	var task := WorkerThreadPool.add_group_task(func(k: int) -> void:
		var dir: String = dirs[k]
		PropLoader.drop_raw(dir)
		var made := PropLoader.shrink_model(dir.path_join("model.glb"), claimed, lock)
		lock.lock()
		full.append_array(made)
		lock.unlock(), dirs.size(), maxi(1, OS.get_processor_count() / 2), true, "area textures")
	WorkerThreadPool.wait_for_group_task_completion(task)
	## Keep an empty file so the extractor treats the texture as written.
	for p in full:
		var fh := FileAccess.open(str(p), FileAccess.WRITE)
		fh = null


## Start one extractor for these names. Returns {pid, part, t0}, or {} when nothing could start.
static func _start_chunk(t: Dictionary, ids: Dictionary, root: String, list: String, part: Array) -> Dictionary:
	var f := FileAccess.open(list, FileAccess.WRITE)
	var named: Array = []
	var n := 0
	for name in part:
		if ids.has(name):
			f.store_line(str(ids[name]))
			n += 1
		else:
			named.append(name)
	f.close()
	var args: Array
	if n > 0:
		args = ["--game", str(t.game), "--work", str(t.full), "--quiet", "extract", "--id-file", list, "--lod", "0"]
	elif not named.is_empty():
		## Not in the id list (should not happen): find them by name.
		args = ["--game", str(t.game), "--work", str(t.full), "--quiet", "extract", "--kind", "rageobj",
			"--rtype", "dr,ft", "--name", "^(%s)$" % "|".join(named), "--lod", "0"]
	else:
		return {}
	var pid := OS.create_process(str(t.sixng), PackedStringArray(args + ModelLoad.bake_args(str(t.sixng)) + ["-o", root, ModelLoad.ARCHIVE]))
	if pid <= 0:
		return {}
	return {"pid": pid, "part": part, "t0": Time.get_ticks_msec()}


## Run sixng to the end, or until stop() says so (then kill it).
static func _run_stoppable(exe: String, args: Array, stop: Callable) -> void:
	var pid := OS.create_process(exe, PackedStringArray(args))
	if pid <= 0:
		return
	while OS.is_process_running(pid):
		if stop.is_valid() and stop.call():
			OS.kill(pid)
			return
		OS.delay_msec(50)


## The model folders the last extract wrote for these names: textures cut to editor size on every core,
## raw buffers dropped, full-size copies emptied. Returns the names that now have a mesh.
static func _shrink_new(base: String, names: Array, claimed: Dictionary, lock: Mutex) -> Array:
	var wanted := {}
	for n in names:
		wanted[str(n)] = true
	var dirs: Array = []
	var landed: Array = []
	for sub in DirAccess.get_directories_at(base):
		var cut := sub.rfind("_")
		if cut <= 0 or not wanted.has(sub.left(cut)):
			continue
		var dir := base.path_join(sub)
		if not FileAccess.file_exists(dir.path_join("model.glb")):
			continue
		landed.append(sub.left(cut))
		if FileAccess.file_exists(dir.path_join("model.json")):
			dirs.append(dir)
	if not dirs.is_empty():
		var full: Array = []
		var task := WorkerThreadPool.add_group_task(func(k: int) -> void:
			var dir: String = dirs[k]
			PropLoader.drop_raw(dir)
			var made := PropLoader.shrink_model(dir.path_join("model.glb"), claimed, lock)
			lock.lock()
			full.append_array(made)
			lock.unlock(), dirs.size(), -1, true, "area textures")
		WorkerThreadPool.wait_for_group_task_completion(task)
		## Keep an empty file so the extractor treats the texture as written.
		for p in full:
			var fh := FileAccess.open(str(p), FileAccess.WRITE)
			fh = null
	return landed


## Full-size textures no model reads (the extractor writes extra maps): delete, as the prop library does.
## Only once every extractor has stopped: a running one may have written a texture its model still needs.
static func _drop_unused_textures(root: String) -> void:
	var tex := root.path_join("textures").path_join("ttpf")
	var web := root.path_join("textures_web").path_join("ttpf")
	for fname in DirAccess.get_files_at(tex):
		var p := tex.path_join(fname)
		if fname.ends_with(".png") and FileAccess.get_size(p) > 0 and not FileAccess.file_exists(web.path_join(fname.get_basename() + ".webp")):
			DirAccess.remove_absolute(p)


static var _ids_cache := {}


## Model name -> its archive entry id (levels.rpf@offset), from sixng's list of the full index. Cached.
static func model_ids(t: Dictionary) -> Dictionary:
	if not _ids_cache.is_empty():
		return _ids_cache
	var path := cache_dir().path_join("model_ids.json")
	var raw = RoomDoc.read_json(path, {})
	if typeof(raw) == TYPE_DICTIONARY and not raw.is_empty() and str(raw.get("_index", "")) == str(t.full):
		_ids_cache = raw
		return _ids_cache
	var out: Array = []
	_sixng(t, ["list", ModelLoad.ARCHIVE, "--kind", "rageobj", "--rtype", "dr,ft", "--ndjson"], out, str(t.full))
	var ids := {"_index": str(t.full)}
	for chunk in out:
		for line in str(chunk).split("\n", false):
			var at := line.find("\"name\":\"")
			var idat := line.find("\"id\":\"")
			if at < 0 or idat < 0:
				continue
			at += 8
			var name := line.substr(at, line.find("\"", at) - at)
			idat += 6
			if not ids.has(name):
				ids[name] = line.substr(idat, line.find("\"", idat) - idat)
	RoomDoc.write_json(path, ids)
	_ids_cache = ids
	return ids


## The block a circle is "in" for naming: the most common map block, not a ground tile (s01_w05_s04_w08).
static func main_block(records: Array) -> String:
	var tile := RegEx.create_from_string("^[ns][0-9]+_[ew][0-9]+")
	var count := {}
	for rec in records:
		var b := str(rec.get("block", ""))
		if tile.search(b) == null:
			count[b] = int(count.get(b, 0)) + 1
	var best := ""
	for b in count:
		if best == "" or int(count[b]) > int(count[best]):
			best = b
	return best if best != "" else (str(records[0].block) if not records.is_empty() else "area")
