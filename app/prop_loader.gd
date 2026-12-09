## Bulk prop loading from the player's own game: the groups chosen on the "What should T.U.R.F.
## load?" screen are extracted, their textures cut to editor size, and every preview rendered, so the
## Asset Browser has them all ready. Nothing here ships with T.U.R.F.: it all comes from the user's copy.
##
## Speed: extraction starts from the fast index (under a minute) while the full index builds next to
## it; several extractor processes run at once in batches sorted by archive position; textures are
## shrunk on worker threads; previews render several per frame as each batch lands. Everything is
## resumable: models already on disk are skipped.
class_name PropLoader
extends Node

signal changed
signal models_added(models: Dictionary)   # model -> model.glb path

const WORKERS := 4
const BATCH := 50
## Props this big (decompressed bytes) can take a minute or more each: they get a batch of their own,
## started first, so they run next to everything else instead of stretching the end of the load.
const BIG := 5000000
const BATCH_TIMEOUT_MS := 300000
const PROPS_PER_SEC := 11.0
const MB_PER_PROP := 0.25         # with editor-size textures (measured: 0.24)
const MB_PER_PROP_FULL := 4.5     # keeping the full-size textures too
const FULL_INDEX_SEC := 540
## Props per group in the game (names counted from an index: an estimate until the user's own index
## is read, then replaced by the real counts).
const GROUP_EST := {"build": 816, "decor": 1480, "doors": 836, "home": 2275, "kitchen": 1754, "lights": 444,
		"other": 3841, "plants": 2328, "shop": 2023, "signs": 4014, "street": 2632, "utility": 995}

static var _instance: PropLoader

var groups: Array = []            # chosen group ids
var keep_full := false
var game := ""
var sixng := ""
var root := ""                    # library the props go into
var error := ""
var started_msec := 0
var total := 0                    # props queued for this load
var extracted := 0                # props on disk and shrunk
var rendered := 0                 # previews made
var failed := 0                   # props the extractor could not export
var counts := {}                  # group -> props in the game (real once an index is read)

var _fast_pid := -1
var _full_pid := -1
var _full_work := ""
var _parse_task := -1
var _parse_result: Array = []
var _parse_work := ""
var _queued_names := {}
var _pending: Array = []          # [{entries, work}]
var _running: Array = []          # [{pid, entries, file}]
var _shrinking: Array = []        # [{task, entries, ok}]
var _batch_no := 0
var _have := {}                   # model folder names already on disk
var _claimed := {}                # texture copies being made
var _claim_lock := Mutex.new()
var _truncate: Array = []         # full-size textures to empty once every preview is made
var _truncate_lock := Mutex.new()
var _poll := 0.0
var _doc: RoomDoc
var _models: ModelCache
var _thumbs: ThumbCache


## The one loader of this run of T.U.R.F. (it outlives the home screen and the editor).
static func get_or_make(tree: SceneTree) -> PropLoader:
	if _instance == null or not is_instance_valid(_instance):
		_instance = PropLoader.new()
		_instance.name = "PropLoader"
		tree.root.add_child.call_deferred(_instance)
	return _instance


static func current() -> PropLoader:
	return _instance if _instance != null and is_instance_valid(_instance) else null


func _ready() -> void:
	set_process(busy())


func busy() -> bool:
	return started_msec > 0


## 0..1 over extracting and previews together.
func progress() -> float:
	if total <= 0:
		return 0.0
	return clampf(float(extracted + failed + rendered + failed) / float(total * 2), 0.0, 1.0)


## Seconds left, from the speed so far (-1 while it is too early to tell).
func eta_seconds() -> int:
	var el := elapsed_seconds()
	var p := progress()
	if el < 15 or p < 0.02:
		return -1
	var left := int(el / p * (1.0 - p))
	if _full_pid > 0:
		left = maxi(left, FULL_INDEX_SEC - el)
	return left


## What is happening, in a few words.
func stage_text() -> String:
	if _fast_pid > 0:
		return "Finding props in the game"
	if total == 0 and (_parse_task >= 0 or _full_pid > 0):
		return "Reading the game index"
	if not _running.is_empty() or not _pending.is_empty() or not _shrinking.is_empty():
		return "Loading props" + (" (still indexing the rest of the game)" if _full_pid > 0 else "")
	if _thumbs and (_thumbs.pending() > 0 or _thumbs._busy):
		return "Making previews"
	if _full_pid > 0:
		return "Indexing the rest of the game"
	return "Finishing"


func elapsed_seconds() -> int:
	return 0 if started_msec == 0 else int((Time.get_ticks_msec() - started_msec) / 1000.0)


## Estimated [seconds, megabytes] to load these groups.
static func estimate(group_ids: Array, full_textures: bool, real_counts := {}) -> Array:
	var n := 0
	for g in group_ids:
		n += int(real_counts.get(g, GROUP_EST.get(g, 0)))
	return [int(n / PROPS_PER_SEC), int(n * (MB_PER_PROP_FULL if full_textures else MB_PER_PROP))]


static func count_of(group_ids: Array, real_counts := {}) -> int:
	var n := 0
	for g in group_ids:
		n += int(real_counts.get(g, GROUP_EST.get(g, 0)))
	return n


## Props per group in the user's own index, or {} when no index is ready yet.
static func real_counts() -> Dictionary:
	var cf := ModelLoad.load_cfg()
	var saved = cf.get_value("library", "group_counts", {})
	return saved if saved is Dictionary else {}


## What the user picked last time ([] when they never chose).
static func chosen_groups() -> Array:
	var v = ModelLoad.load_cfg().get_value("library", "load_groups", [])
	return v if v is Array else []


## Start loading. `add` keeps groups loaded before (Load more...). Returns "" or why it can't start.
func start(game_dir: String, group_ids: Array, full_textures := false) -> String:
	if busy():
		for g in group_ids:
			if not groups.has(g):
				groups.append(g)
		_requeue_all()
		return ""
	sixng = ModelLoad.find_sixng()
	if sixng == "":
		return "Couldn't find the model loader (sixng.exe). It belongs next to TURF.exe: put it there and try again."
	if not FileAccess.file_exists(game_dir.path_join(ModelLoad.ARCHIVE)):
		return "That folder doesn't look like the game: no %s in it." % ModelLoad.ARCHIVE
	game = game_dir
	groups = group_ids.duplicate()
	keep_full = full_textures
	if root == "":
		root = ModelLoad.props_root()
	error = ""
	total = 0
	extracted = 0
	rendered = 0
	failed = 0
	_queued_names.clear()
	_pending.clear()
	DirAccess.make_dir_recursive_absolute(root.path_join("models").path_join("levels"))
	DirAccess.make_dir_recursive_absolute(ModelLoad.work_dir().path_join("bulk"))
	var cf := ModelLoad.load_cfg()
	cf.set_value("library", "game", game)
	cf.set_value("library", "sixng", sixng)
	cf.set_value("library", "work", ModelLoad.work_dir())
	var prev = cf.get_value("library", "load_groups", [])
	var all_groups: Array = prev if prev is Array else []
	for g in groups:
		if not all_groups.has(g):
			all_groups.append(g)
	cf.set_value("library", "load_groups", all_groups)
	cf.set_value("library", "keep_full_textures", keep_full)
	var paths := str(cf.get_value("library", "props", "")).split(";", false)
	for r in [root, ModelLoad.game_mesh_root()]:
		if not paths.has(r):
			paths.append(r)
	cf.set_value("library", "props", ";".join(paths))
	ModelLoad.save_cfg(cf)
	_scan_have()
	_setup_previews()
	# every prop already in the library (an earlier load, the starter set) gets editor-size textures
	# too, so the clean-up at the end never takes a texture a model still reads
	if not keep_full:
		var existing: Array = []
		for folder in _have:
			var cut := str(folder).rfind("_")
			if cut > 0:
				existing.append({"name": str(folder).substr(0, cut), "id": "%s@%s" % [ModelLoad.ARCHIVE, str(folder).substr(cut + 1)]})
		for k in range(0, existing.size(), BATCH * 4):
			_start_shrink(existing.slice(k, k + BATCH * 4), false)
	started_msec = Time.get_ticks_msec()
	_full_work = ModelLoad.coverage_work(game)
	## The indexes that ship with T.U.R.F. (same game build): in place in a second or two.
	IndexPack.install_sixng(game)
	# 1. the fast index (under a minute), or straight to its props when it exists
	var fast := ModelLoad.work_dir()
	if FileAccess.file_exists(fast.path_join("index/levels.json")):
		_parse(fast)
	else:
		## One index build per work folder: follow the one Open area may have started.
		if ModelLoad.index_busy():
			_fast_pid = ModelLoad.index_pid
		else:
			_fast_pid = OS.create_process(sixng, PackedStringArray(["--game", game, "--work", fast, "--quiet", "turbo-index", "levels"]))
			ModelLoad.index_pid = _fast_pid
	# 2. the full index alongside (about 9 minutes, once)
	# _full_pid: > 0 building, 0 built and waiting to be read (after the fast index), -1 done
	if ModelLoad.coverage_ready(game):
		_full_pid = 0
	else:
		DirAccess.make_dir_recursive_absolute(_full_work)
		if ModelLoad.coverage_busy():
			_full_pid = ModelLoad.coverage_pid
		else:
			_full_pid = OS.create_process(sixng, PackedStringArray(["--game", game, "--work", _full_work, "--quiet", "index", "levels"]))
			ModelLoad.coverage_pid = _full_pid
	set_process(true)
	changed.emit()
	return ""


func stop() -> void:
	for r in _running:
		OS.kill(int(r.pid))
	_running.clear()
	_pending.clear()
	for p in [_fast_pid, _full_pid]:
		if p > 0:
			OS.kill(p)
	_fast_pid = -1
	_full_pid = -1
	for s in _shrinking:
		WorkerThreadPool.wait_for_group_task_completion(int(s.task))
	_shrinking.clear()
	if _thumbs:
		_thumbs.drop_queue()
		_thumbs.flush_saves()
	_finish_truncate()
	started_msec = 0
	set_process(false)
	changed.emit()


func _exit_tree() -> void:
	if busy():
		stop()


# ---------------------------------------------------------------- previews
func _setup_previews() -> void:
	if _thumbs != null:
		return
	_doc = RoomDoc.new()
	_models = ModelCache.new()
	_models.doc = _doc
	add_child(_models)
	_thumbs = ThumbCache.new()
	_thumbs.doc = _doc
	_thumbs.models = _models
	_thumbs.forget_after = true
	_thumbs.cache_textures = false
	add_child(_thumbs)
	_thumbs.thumb_ready.connect(func(_m, _t): rendered += 1)


# ---------------------------------------------------------------- index -> batches
func _scan_have() -> void:
	_have.clear()
	var d := DirAccess.open(root.path_join("models").path_join("levels"))
	if d:
		for sub in d.get_directories():
			_have[sub] = true


func _parse(work: String) -> void:
	_parse_work = work
	_parse_result = []
	var want := groups.duplicate()
	_parse_task = WorkerThreadPool.add_task(_parse_index.bind(work.path_join("index/levels.json"), want), false, "TURF prop index")


## Worker thread: every placeable prop of the chosen groups, sorted by archive position.
func _parse_index(path: String, want: Array) -> void:
	var out: Array = []
	var cnt := {}
	var j = JSON.parse_string(FileAccess.get_file_as_string(path))
	var ents: Array = (j.get("entries", []) if j is Dictionary else j) if j != null else []
	var seen := {}
	for e in ents:
		if typeof(e) != TYPE_DICTIONARY or str(e.get("kind", "")) != "rageobj":
			continue
		var rt := str(e.get("rtype", ""))
		if rt != "dr" and rt != "ft":
			continue
		var n := str(e.get("name", ""))
		if n == "" or seen.has(n) or not PropGroups.is_prop(n):
			continue
		seen[n] = true
		var g := PropGroups.group_of(n)
		cnt[g] = cnt.get(g, 0) + 1
		if want.has(g):
			out.append({"name": n, "id": str(e.id), "off": float(e.get("off", e.get("offset", 0.0))), "group": g, "size": int(e.get("usize", 0))})
	out.sort_custom(func(a, b): return a.off < b.off)
	_parse_result = [out, cnt]


func _requeue_all() -> void:
	# groups were added while loading: read the best index again
	if ModelLoad.coverage_ready(game):
		_parse(_full_work)
	elif FileAccess.file_exists(ModelLoad.work_dir().path_join("index/levels.json")):
		_parse(ModelLoad.work_dir())


func _take_parse() -> void:
	WorkerThreadPool.wait_for_task_completion(_parse_task)
	_parse_task = -1
	if _parse_result.is_empty():
		return
	var ents: Array = _parse_result[0]
	var cnt: Dictionary = _parse_result[1]
	if _parse_work == _full_work:
		counts = cnt
		var cf := ModelLoad.load_cfg()
		cf.set_value("library", "group_counts", cnt)
		ModelLoad.save_cfg(cf)
	var batch: Array = []
	var existing: Array = []
	for e in ents:
		if _queued_names.has(e.name):
			continue
		_queued_names[e.name] = true
		total += 1
		var folder := "%s_%s" % [e.name, str(e.id).get_slice("@", 1)]
		if _have.has(folder):
			extracted += 1
			existing.append(e)
			_preview_if_missing(e.name, root.path_join("models/levels").path_join(folder).path_join("model.glb"))
			continue
		if int(e.get("size", 0)) > BIG:
			_pending.push_front({"entries": [e], "work": _parse_work})
			continue
		batch.append(e)
		if batch.size() >= BATCH:
			_pending.append({"entries": batch, "work": _parse_work})
			batch = []
	if not batch.is_empty():
		_pending.append({"entries": batch, "work": _parse_work})
	changed.emit()


# ---------------------------------------------------------------- main loop
func _process(dt: float) -> void:
	_poll -= dt
	if _poll > 0.0:
		return
	_poll = 0.2
	if _parse_task >= 0 and WorkerThreadPool.is_task_completed(_parse_task):
		_take_parse()
	# indexes
	if _fast_pid > 0 and not OS.is_process_running(_fast_pid):
		var rc := OS.get_process_exit_code(_fast_pid)
		_fast_pid = -1
		## The index file is the proof: the exit code is not always readable when Open area shares the run.
		if rc == 0 or FileAccess.file_exists(ModelLoad.work_dir().path_join("index/levels.json")):
			_parse(ModelLoad.work_dir())
		else:
			error = "The quick game index stopped (exit %d). The full index carries on." % rc
	if _full_pid > 0 and not OS.is_process_running(_full_pid):
		var rc := OS.get_process_exit_code(_full_pid)
		_full_pid = 0
		if rc == 0 and FileAccess.file_exists(_full_work.path_join("index/levels.json")):
			var f := FileAccess.open(_full_work.path_join("ready"), FileAccess.WRITE)
			f = null
		else:
			_full_pid = -1
			error = "The full game index stopped (exit %d). Props from the quick index still load." % rc
	if _full_pid == 0 and _fast_pid < 0 and _parse_task < 0:
		_full_pid = -1
		_parse(_full_work)
	# extractor processes
	for r in _running.duplicate():
		if OS.is_process_running(int(r.pid)):
			if Time.get_ticks_msec() - int(r.t0) < BATCH_TIMEOUT_MS:
				continue
			OS.kill(int(r.pid))   # stuck: what it finished is kept, the rest counts as failed
			print("PropLoader: stopped a batch after %d s (first %s)" % [BATCH_TIMEOUT_MS / 1000, r.entries[0].name])
		_running.erase(r)
		var took := (Time.get_ticks_msec() - int(r.t0)) / 1000.0
		if took > 20.0:
			print("PropLoader: batch of %d took %.0f s (first %s)" % [r.entries.size(), took, r.entries[0].name])
		DirAccess.remove_absolute(str(r.file))
		_start_shrink(r.entries)
	while _running.size() < WORKERS and not _pending.is_empty():
		var b: Dictionary = _pending.pop_front()
		_batch_no += 1
		var file := ModelLoad.work_dir().path_join("bulk").path_join("batch_%d.txt" % _batch_no)
		var f := FileAccess.open(file, FileAccess.WRITE)
		if f == null:
			error = "Could not write the load list in %s." % file.get_base_dir()
			break
		for e in b.entries:
			f.store_line(str(e.id))
		f.close()
		var pid := OS.create_process(sixng, PackedStringArray(["--game", game, "--work", str(b.work), "--quiet", "extract",
				"--kind", "rageobj", "--rtype", "dr,ft", "--id-file", file, "--lod", "0"] + ModelLoad.bake_args(sixng) + ["-o", root, ModelLoad.ARCHIVE]))
		if pid < 0:
			error = "Could not start the model loader."
			break
		_running.append({"pid": pid, "entries": b.entries, "file": file, "t0": Time.get_ticks_msec()})
	# shrink tasks -> previews
	for s in _shrinking.duplicate():
		if not WorkerThreadPool.is_group_task_completed(int(s.task)):
			continue
		WorkerThreadPool.wait_for_group_task_completion(int(s.task))
		_shrinking.erase(s)
		if not s.fresh:
			continue
		var added := {}
		for k in s.entries.size():
			var e: Dictionary = s.entries[k]
			if s.ok[k]:
				var glb := _glb_of(e)
				added[e.name] = glb
				_preview_if_missing(e.name, glb)
		extracted += added.size()
		failed += s.entries.size() - added.size()
		if not added.is_empty():
			models_added.emit(added)
	changed.emit()
	if _fast_pid < 0 and _full_pid < 0 and _parse_task < 0 and _running.is_empty() and _pending.is_empty() \
			and _shrinking.is_empty() and _thumbs.pending() == 0 and not _thumbs._busy:
		_thumbs.flush_saves()
		_finish_truncate()
		started_msec = 0
		set_process(false)
		changed.emit()


func _glb_of(e: Dictionary) -> String:
	return root.path_join("models/levels").path_join("%s_%s" % [e.name, str(e.id).get_slice("@", 1)]).path_join("model.glb")


func _preview_if_missing(m: String, glb: String) -> void:
	_doc.model_index[m] = glb
	_doc.shared_from[m] = root
	if FileAccess.file_exists(_doc.thumb_path(m)):
		rendered += 1
		return
	_thumbs.get_thumb(m)


# ---------------------------------------------------------------- textures
func _start_shrink(entries: Array, fresh := true) -> void:
	var ok: Array = []
	ok.resize(entries.size())
	ok.fill(false)
	var s := {"entries": entries, "ok": ok, "task": -1, "fresh": fresh}
	s.task = WorkerThreadPool.add_group_task(_shrink_one.bind(s), entries.size(), -1, false, "TURF textures")
	_shrinking.append(s)


func _shrink_one(k: int, s: Dictionary) -> void:
	var glb := _glb_of(s.entries[k])
	if not FileAccess.file_exists(glb):
		return
	s.ok[k] = true
	drop_raw(glb.get_base_dir())
	var done := shrink_model(glb, _claimed, _claim_lock)
	if not keep_full and not done.is_empty():
		_truncate_lock.lock()
		_truncate.append_array(done)
		_truncate_lock.unlock()


## The extractor's raw dumps beside a model (decoded buffers, its JSON description): T.U.R.F. reads
## only model.glb and the textures, and these are most of a prop's disk space.
static func drop_raw(dir: String) -> void:
	for f in ["sys.bin", "model.json", "materials.json"]:
		if FileAccess.file_exists(dir.path_join(f)):
			DirAccess.remove_absolute(dir.path_join(f))
	var bufs := dir.path_join("buffers")
	if DirAccess.dir_exists_absolute(bufs):
		for f in DirAccess.get_files_at(bufs):
			DirAccess.remove_absolute(bufs.path_join(f))
		DirAccess.remove_absolute(bufs)


## Editor-size WebP copies of a model's textures (colour 512 px, normal and material maps 256 px)
## in textures_web\ beside textures\. Returns the full-size files that now have a copy.
static func shrink_model(glb: String, claimed: Dictionary, lock: Mutex) -> Array:
	var b := FileAccess.get_file_as_bytes(glb)
	if b.size() < 20 or b.decode_u32(0) != 0x46546C67:
		return []
	var j = JSON.parse_string(b.slice(20, 20 + b.decode_u32(12)).get_string_from_utf8())
	if typeof(j) != TYPE_DICTIONARY:
		return []
	var texs: Array = j.get("textures", [])
	var detail := {}
	for m in j.get("materials", []):
		for t in [m.get("normalTexture"), m.get("pbrMetallicRoughness", {}).get("metallicRoughnessTexture")]:
			if typeof(t) == TYPE_DICTIONARY and t.has("index") and int(t.index) < texs.size():
				detail[int(texs[int(t.index)].get("source", 0))] = true
	var base := glb.get_base_dir()
	var out: Array = []
	var imgs: Array = j.get("images", [])
	for k in imgs.size():
		var uri := ModelCache.shared_uri(base, str(imgs[k].get("uri", "")))
		if not uri.contains("textures/") or uri.contains("textures_"):
			continue
		var src := base.path_join(uri).simplify_path()
		var dst := base.path_join(ModelCache.web_uri(uri)).simplify_path()
		lock.lock()
		var mine := not claimed.has(dst) and not FileAccess.file_exists(dst)
		if mine:
			claimed[dst] = true
		lock.unlock()
		if not mine:
			continue
		var img := Image.load_from_file(src) if FileAccess.file_exists(src) and FileAccess.get_size(src) > 0 else null
		if img == null or img.is_empty():
			continue
		var cap := 256 if detail.has(k) else 512
		if maxi(img.get_width(), img.get_height()) > cap:
			var sc := float(cap) / float(maxi(img.get_width(), img.get_height()))
			img.resize(maxi(1, int(img.get_width() * sc)), maxi(1, int(img.get_height() * sc)), Image.INTERPOLATE_BILINEAR)
		DirAccess.make_dir_recursive_absolute(dst.get_base_dir())
		if img.save_webp(dst, true, 0.8) == OK:
			out.append(src)
	## Layered ground (four_layer): its layer colours, normals, weight lookup and tint are named only in
	## the material's extras, not linked as images. Keep editor copies of them too (EditorTerrain reads them).
	var root := base.get_base_dir().get_base_dir().get_base_dir()
	for m in j.get("materials", []):
		var ex = m.get("extras")
		var ml = ex.get("multilayer") if typeof(ex) == TYPE_DICTIONARY else null
		if typeof(ml) != TYPE_DICTIONARY or str(ml.get("family", "")) != "four_layer":
			continue
		var want := {}
		for l in ml.get("layers", []):
			want[str(l.get("colour", {}).get("png", ""))] = 512
			want[str(l.get("normal", {}).get("png", ""))] = 256
		want[str(ml.get("weights", {}).get("texture", {}).get("png", ""))] = 512
		want[str(ml.get("macro", {}).get("tint", {}).get("png", ""))] = 256
		for rel in want:
			if rel == "" or rel == "<null>":
				continue
			var src := root.path_join(rel).simplify_path()
			var dst := root.path_join(ModelCache.web_uri(rel)).simplify_path()
			lock.lock()
			var mine := not claimed.has(dst) and not FileAccess.file_exists(dst)
			if mine:
				claimed[dst] = true
			lock.unlock()
			if not mine:
				continue
			var img := Image.load_from_file(src) if FileAccess.file_exists(src) and FileAccess.get_size(src) > 0 else null
			if img == null or img.is_empty():
				continue
			var cap: int = want[rel]
			if maxi(img.get_width(), img.get_height()) > cap:
				var sc := float(cap) / float(maxi(img.get_width(), img.get_height()))
				img.resize(maxi(1, int(img.get_width() * sc)), maxi(1, int(img.get_height() * sc)), Image.INTERPOLATE_BILINEAR)
			DirAccess.make_dir_recursive_absolute(dst.get_base_dir())
			if img.save_webp(dst, true, 0.9) == OK:
				out.append(src)
	return out


## Empty the full-size textures that have editor copies (kept as empty files so the extractor
## still sees them as done and doesn't write them again).
func _finish_truncate() -> void:
	_truncate_lock.lock()
	var list := _truncate.duplicate()
	_truncate.clear()
	_truncate_lock.unlock()
	for p in list:
		var f := FileAccess.open(str(p), FileAccess.WRITE)
		f = null
	if keep_full or list.is_empty():
		return
	# What is left at full size is not used by any model (the extractor writes extra maps):
	# delete it; the extractor writes it again if a later prop needs it.
	var dir := root.path_join("textures/ttpf")
	var web := root.path_join("textures_web/ttpf")
	for f in DirAccess.get_files_at(dir):
		if not f.ends_with(".png"):
			continue
		var p := dir.path_join(f)
		if FileAccess.get_size(p) > 0 and not FileAccess.file_exists(web.path_join(f.get_basename() + ".webp")):
			DirAccess.remove_absolute(p)
