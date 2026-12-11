## The prebuilt game index that ships beside TURF.exe (TURF-index.zip). Everyone runs the same game build,
## so where everything is (sixng's archive index: entry offsets, names and sizes; the area index: placement
## positions, model names, footprints) is the same for everyone. It holds no game assets: no meshes, no
## textures, no game file bytes. Built once here (build), stamped with the game build it came from; a new
## install whose levels.rpf matches unpacks it instead of indexing (about 15 minutes). A different game
## build does not match and indexes on its own machine as before.
class_name IndexPack
extends RefCounted

const FILE := "TURF-index.zip"
const PACK_VERSION := 1
## Enough of levels.rpf to cover its header and table of contents (about 110 KB): any game patch that
## moves or changes an entry changes these bytes.
const HEAD_BYTES := 1 << 20

static var _lock := Mutex.new()
static var _id_cache := {}
static var _manifest_cache := {}


## The game build: archive size plus an MD5 of its header and table of contents.
static func game_id(levels: String) -> Dictionary:
	if levels == "" or not FileAccess.file_exists(levels):
		return {}
	_lock.lock()
	var hit = _id_cache.get(levels)
	_lock.unlock()
	if hit != null:
		return hit
	var f := FileAccess.open(levels, FileAccess.READ)
	if f == null:
		return {}
	var size := f.get_length()
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_MD5)
	ctx.update(f.get_buffer(mini(HEAD_BYTES, size)))
	f.close()
	var id := {"size": size, "head_md5": ctx.finish().hex_encode()}
	_lock.lock()
	_id_cache[levels] = id
	_lock.unlock()
	return id


## Where the pack is: beside TURF.exe, or (running from the project) in build\.
static func pack_path() -> String:
	for p in [OS.get_executable_path().get_base_dir().path_join(FILE),
			RoomDoc.project_dir().path_join("build").path_join(FILE)]:
		if FileAccess.file_exists(p):
			return p
	return ""


static func _manifest(path: String) -> Dictionary:
	_lock.lock()
	var hit = _manifest_cache.get(path)
	_lock.unlock()
	if hit != null:
		return hit
	var z := ZIPReader.new()
	var m := {}
	if z.open(path) == OK:
		var j = JSON.parse_string(z.read_file("manifest.json").get_string_from_utf8())
		if typeof(j) == TYPE_DICTIONARY:
			m = j
		z.close()
	_lock.lock()
	_manifest_cache[path] = m
	_lock.unlock()
	return m


## True when there is a pack and it was built from this game build.
static func matches(game: String) -> bool:
	var p := pack_path()
	if p == "" or game == "":
		return false
	var m := _manifest(p)
	var want: Dictionary = m.get("game", {})
	var have := game_id(game.path_join(ModelLoad.ARCHIVE))
	return int(m.get("pack_version", 0)) == PACK_VERSION and not have.is_empty() \
		and int(want.get("size", -1)) == int(have.size) and str(want.get("head_md5", "")) == str(have.head_md5)


## sixng's indexes (the quick model index in work\index, the full archive index in coverage_work):
## about 110 MB, a second or two. Returns true when they are in place from the pack.
static func install_sixng(game: String) -> bool:
	if not matches(game):
		return false
	var full := ModelLoad.coverage_work(game)
	if ModelLoad.coverage_ready(game) and FileAccess.file_exists(ModelLoad.work_dir().path_join("index/levels.json")):
		return true
	_lock.lock()
	var ok := _unpack("sixng-quick/", ModelLoad.work_dir().path_join("index"), game) \
		and _unpack("sixng-full/", full.path_join("index"), game)
	if ok:
		var f := FileAccess.open(full.path_join("ready"), FileAccess.WRITE)
		f.store_string("from %s" % FILE)
		f = null
	_lock.unlock()
	return ok


## The area index (every placement, by 512 m cell): about 550 MB unpacked, some seconds. Call off the
## main thread. Returns true when it is in place from the pack.
static func install_area(game: String, progress := Callable()) -> bool:
	if not install_sixng(game):
		return false
	if AreaIndex.cache_ready():
		return true
	if progress.is_valid():
		progress.call("Unpacking the map index that came with T.U.R.F...", 0, 0)
	var dir := AreaIndex.cache_dir()
	var tmp := dir.path_join("pack-tmp")
	AreaIndex._remove_dir(tmp)
	_lock.lock()
	var ok := _unpack("area/", tmp, game)
	_lock.unlock()
	if not ok:
		AreaIndex._remove_dir(tmp)
		return false
	## This machine's own file date and folders, so the cache reads as this install's.
	var levels := game.path_join(ModelLoad.ARCHIVE)
	var bt = RoomDoc.read_json(tmp.path_join("blocks.json"), {})
	if typeof(bt) != TYPE_DICTIONARY:
		return false
	var fp: Dictionary = bt.get("fingerprint", {})
	fp["levels_size"] = FileAccess.get_size(levels)
	fp["levels_mtime"] = FileAccess.get_modified_time(levels)
	fp["from_pack"] = true
	bt["fingerprint"] = fp
	var ids = RoomDoc.read_json(tmp.path_join("model_ids.json"), {})
	if typeof(ids) == TYPE_DICTIONARY:
		ids["_index"] = ModelLoad.coverage_work(game)
		RoomDoc.write_json(tmp.path_join("model_ids.json"), ids)
	## blocks.json last: it is what says the index is ready.
	DirAccess.remove_absolute(tmp.path_join("blocks.json"))
	AreaIndex._remove_dir(dir.path_join("blocks"))
	DirAccess.make_dir_recursive_absolute(dir)
	for name in DirAccess.get_files_at(tmp):
		DirAccess.rename_absolute(tmp.path_join(name), dir.path_join(name))
	DirAccess.rename_absolute(tmp.path_join("blocks"), dir.path_join("blocks"))
	AreaIndex._remove_dir(tmp)
	RoomDoc.write_json(AreaIndex.blocks_path(), bt)
	AreaIndex._ids_cache = {}
	return AreaIndex.cache_ready()


## Every pack file under prefix, written under dest (folders kept). sixng's archive index records the
## archive's path and date: this machine's are written in.
static func _unpack(prefix: String, dest: String, game: String) -> bool:
	var z := ZIPReader.new()
	if z.open(pack_path()) != OK:
		return false
	var levels := game.path_join(ModelLoad.ARCHIVE)
	var n := 0
	for name in z.get_files():
		if not name.begins_with(prefix) or name.ends_with("/"):
			continue
		var out := dest.path_join(name.substr(prefix.length()))
		DirAccess.make_dir_recursive_absolute(out.get_base_dir())
		var bytes := z.read_file(name)
		if name.get_file() == "levels.json" and prefix.begins_with("sixng"):
			var head := bytes.slice(0, 400).get_string_from_utf8()
			var fixed := head.replace("\"path\":\"\"", "\"path\":%s" % JSON.stringify(levels.replace("/", "\\"))) \
				.replace("\"mtime\":0,", "\"mtime\":%d," % FileAccess.get_modified_time(levels))
			var nb := fixed.to_utf8_buffer()
			nb.append_array(bytes.slice(400))
			bytes = nb
		var f := FileAccess.open(out, FileAccess.WRITE)
		if f == null:
			z.close()
			return false
		f.store_buffer(bytes)
		f = null
		n += 1
	z.close()
	return n > 0


## Build the pack from this machine's indexes (dev: run tests/build-index-pack.gd). The archive path and
## date are blanked (the installer writes the user's own in).
## quick_dir / full_dir: sixng index folders to ship, when they should come from another install (the
## shipped sixng's own); default this machine's.
static func build(game: String, out_path: String, quick_dir := "", full_dir := "") -> String:
	if not ModelLoad.coverage_ready(game) or not AreaIndex.cache_ready():
		return "Build the indexes first (Library and Open area), then make the pack."
	var levels := game.path_join(ModelLoad.ARCHIVE)
	var zp := ZIPPacker.new()
	if zp.open(out_path) != OK:
		return "Can't write " + out_path
	var manifest := {"pack_version": PACK_VERSION, "game": game_id(levels), "area_index_version": AreaIndex.INDEX_VERSION,
		"built": Time.get_datetime_string_from_system(true), "note": "Index data only: offsets, names, positions. No game assets."}
	_add(zp, "manifest.json", JSON.stringify(manifest, "  ").to_utf8_buffer())
	var quick := quick_dir if quick_dir != "" else ModelLoad.work_dir().path_join("index")
	var full := full_dir if full_dir != "" else ModelLoad.coverage_work(game).path_join("index")
	for pair in [[quick, "sixng-quick/"], [full, "sixng-full/"]]:
		for name in ["levels.json", "shader_params.json", "texture_dupes.json"]:
			var p := str(pair[0]).path_join(name)
			if not FileAccess.file_exists(p):
				continue
			var bytes := FileAccess.get_file_as_bytes(p)
			if name == "levels.json":
				bytes = _blank_machine(bytes)
			_add(zp, str(pair[1]) + name, bytes)
	var area := AreaIndex.cache_dir()
	for name in ["blocks.json", "archetypes.json", "archetype_boxes.json", "names.json", "model_ids.json"]:
		var bytes := FileAccess.get_file_as_bytes(area.path_join(name))
		if name == "model_ids.json":
			var ids = JSON.parse_string(bytes.get_string_from_utf8())
			ids["_index"] = ""
			bytes = JSON.stringify(ids).to_utf8_buffer()
		_add(zp, "area/" + name, bytes)
	for name in DirAccess.get_files_at(area.path_join("blocks")):
		_add(zp, "area/blocks/" + name, FileAccess.get_file_as_bytes(area.path_join("blocks").path_join(name)))
	zp.close()
	return ""


static func _blank_machine(bytes: PackedByteArray) -> PackedByteArray:
	var head := bytes.slice(0, 400).get_string_from_utf8()
	var rx := RegEx.create_from_string("\"path\":\"[^\"]*\"")
	head = rx.sub(head, "\"path\":\"\"")
	rx = RegEx.create_from_string("\"mtime\":\\d+,")
	head = rx.sub(head, "\"mtime\":0,")
	var out := head.to_utf8_buffer()
	out.append_array(bytes.slice(400))
	return out


static func _add(zp: ZIPPacker, name: String, bytes: PackedByteArray) -> void:
	zp.start_file(name)
	zp.write_file(bytes)
	zp.close_file()
