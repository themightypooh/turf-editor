## One-click asset loading: builds TURF's prop library (models AND their textures)
## from the user's own game copy. The extractor writes each model's textures into
## textures\ttpf beside the models, so one extract brings everything TURF uses.
##
## The fast index supplies a small starter library. The broader index runs while the
## user edits and lets the Asset Browser load individual models from the archive.
## Everything stays on the user's machine; library.cfg records where it all lives.
class_name ModelLoad
extends RefCounted

const ARCHIVE := "levels.rpf"
const STARTER_NAME_RE := "^(prop_|prefab_|mint_)"
const STARTER_COUNT := 64

var step := ""          # "" idle, "index", "extract", "coverage"
var pid := -1
var game := ""
var sixng := ""
var last_count := 0
var total_count := 0
var index_done := 0
var index_total := 0
var started_msec := 0
var error := ""


func elapsed_seconds() -> int:
	return 0 if started_msec == 0 else maxi(0, int((Time.get_ticks_msec() - started_msec) / 1000.0))


func progress_percent() -> float:
	if step == "index":
		return 0.0 if index_total <= 0 else minf(49.0, 50.0 * float(index_done) / float(index_total))
	if step == "extract":
		return 50.0 if total_count <= 0 else minf(99.0, 50.0 + 50.0 * float(last_count) / float(total_count))
	return 100.0 if loaded_count() > 0 else 0.0


func _update_index_progress() -> void:
	var path := work_dir().path_join("index").path_join("turbo-index.json")
	if not FileAccess.file_exists(path):
		return
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	if data is Dictionary:
		index_done = int(data.get("done", 0))
		index_total = int(data.get("total", 0))


## Tests point the whole library (config, props, work files) at a scratch folder.
static var base_override := ""


static func base_dir() -> String:
	return base_override if base_override != "" else RoomDoc.project_dir()


static func cfg_path() -> String:
	return base_dir().path_join("library.cfg")


static func load_cfg() -> ConfigFile:
	var cf := ConfigFile.new()
	cf.load(cfg_path())
	return cf


static func save_cfg(cf: ConfigFile) -> void:
	DirAccess.make_dir_recursive_absolute(base_dir())
	cf.save(cfg_path())


static func props_root() -> String:
	return base_dir().path_join("library").path_join("props")


static func work_dir() -> String:
	return base_dir().path_join("library").path_join("work")


static func coverage_work(game_dir: String) -> String:
	var archive := game_dir.path_join(ARCHIVE)
	var revision := "%s-%s" % [FileAccess.get_size(archive), FileAccess.get_modified_time(archive)]
	return work_dir().path_join("coverage").path_join(revision)


static func coverage_ready(game_dir: String) -> bool:
	return not game_dir.is_empty() and FileAccess.file_exists(coverage_work(game_dir).path_join("ready"))


static func game_mesh_root() -> String:
	return base_dir().path_join("library").path_join("game-meshes")


## Prefer the extractor shipped next to this copy of T.U.R.F.
static func find_sixng() -> String:
	var saved := str(load_cfg().get_value("library", "sixng", ""))
	var exe_dir := OS.get_executable_path().get_base_dir()
	for p in [exe_dir.path_join("sixng.exe"), exe_dir.path_join("tools").path_join("sixng.exe"), saved,
			base_dir().path_join("tools").path_join("sixng.exe")]:
		if not p.is_empty() and FileAccess.file_exists(p):
			return p
	return ""


static func saved_game() -> String:
	var g := str(load_cfg().get_value("library", "game", ""))
	return g if FileAccess.file_exists(g.path_join(ARCHIVE)) else ""


## Textures already loaded (the .png files the extract wrote next to the models).
static func loaded_tex_count() -> int:
	var n := 0
	for root in RoomDoc.shared_roots():
		var d := DirAccess.open(root.path_join("textures").path_join("ttpf"))
		if d == null:
			continue
		for f in d.get_files():
			if f.ends_with(".png"):
				n += 1
	return n


## Models already loaded, from every shared root in library.cfg (0 = none yet).
static func loaded_count() -> int:
	var n := 0
	for root in RoomDoc.shared_roots():
		n += count_in(root)
	return n


static func count_in(root: String) -> int:
	var man := root.path_join("manifest.jsonl")
	if FileAccess.file_exists(man):
		var f := FileAccess.open(man, FileAccess.READ)
		if f:
			return f.get_as_text().count("\n")
	var base := root.path_join("models").path_join("levels")
	var d := DirAccess.open(base)
	if d == null:
		return 0
	return d.get_directories().size()


func busy() -> bool:
	return step != ""


## Start (or resume) the load. Returns "" or why it can't start.
func start(game_dir: String) -> String:
	sixng = find_sixng()
	if sixng == "":
		return "Couldn't find the model loader (sixng.exe). It belongs next to TURF.exe — put it there and try again."
	if not FileAccess.file_exists(game_dir.path_join(ARCHIVE)):
		return "That folder doesn't look like the game: no %s in it." % ARCHIVE
	game = game_dir
	error = ""
	last_count = count_in(props_root())
	total_count = STARTER_COUNT
	index_done = 0
	index_total = 0
	var old_progress := work_dir().path_join("index").path_join("turbo-index.json")
	if FileAccess.file_exists(old_progress):
		DirAccess.remove_absolute(old_progress)
	started_msec = Time.get_ticks_msec()
	# The starter pass only covers levels.rpf. Keep its index separate from the broader one.
	DirAccess.make_dir_recursive_absolute(props_root())
	DirAccess.make_dir_recursive_absolute(work_dir())
	var cf := load_cfg()
	cf.set_value("library", "game", game)
	cf.set_value("library", "sixng", sixng)
	cf.set_value("library", "work", work_dir())
	var roots := str(cf.get_value("library", "props", ""))
	var paths := roots.split(";", false)
	for root in [props_root(), game_mesh_root()]:
		if not paths.has(root):
			paths.append(root)
	cf.set_value("library", "props", ";".join(paths))
	save_cfg(cf)
	## The indexes that ship with T.U.R.F. (same game build): in place in a second or two.
	IndexPack.install_sixng(game)
	if loaded_count() > 0:
		if not coverage_ready(game):
			_start_coverage()
	elif FileAccess.file_exists(work_dir().path_join("index/levels.json")):
		_start_starter_extract()
	else:
		_run("index", ["--game", game, "--work", work_dir(), "turbo-index", "levels"])
	return error


## The sixng index build running in this app, whoever started it (the Library or Open area): one at a time,
## because two builds into the same work folder corrupt each other.
static var index_pid := -1


static func index_busy() -> bool:
	return index_pid > 0 and OS.is_process_running(index_pid)


## The same for the full index (coverage_work), which Open area reads map files from.
static var coverage_pid := -1


static func coverage_busy() -> bool:
	return coverage_pid > 0 and OS.is_process_running(coverage_pid)


func _run(what: String, args: Array) -> void:
	step = what
	if what == "index" and index_busy():
		pid = index_pid  # Open area started it: follow that one
		return
	if what == "coverage" and coverage_busy():
		pid = coverage_pid
		return
	pid = OS.create_process(sixng, PackedStringArray(args))
	if what == "index" and pid > 0:
		index_pid = pid
	if what == "coverage" and pid > 0:
		coverage_pid = pid
	if pid < 0:
		error = "Could not start the model loader."
		step = ""


func _start_starter_extract() -> void:
	_run("extract", ["--game", game, "--work", work_dir(), "extract", "--kind", "rageobj", "--rtype", "dr,ft",
		"--name", STARTER_NAME_RE, "--limit", str(STARTER_COUNT), "--lod", "0"] + bake_args(sixng) + [
		"--quiet", "-o", props_root(), ARCHIVE])


static var _bake := {}
static var _bake_lock := Mutex.new()


## ["--bake-res", "1k"] when this sixng has that option, else []. Some builds reject it, and then
## the whole extract fails and exports nothing. Asked once per sixng path.
static func bake_args(exe: String) -> Array:
	_bake_lock.lock()
	var known = _bake.get(exe)
	_bake_lock.unlock()
	if known == null:
		var out: Array = []
		OS.execute(exe, PackedStringArray(["extract", "--help"]), out, true)
		known = "--bake-res" in " ".join(out)
		_bake_lock.lock()
		_bake[exe] = known
		_bake_lock.unlock()
	return ["--bake-res", "1k"] if known else []


func _start_coverage() -> void:
	var work := coverage_work(game)
	DirAccess.make_dir_recursive_absolute(work)
	_run("coverage", ["--game", game, "--work", work, "--quiet", "index", "levels"])


## Call every second or so while busy. Returns true when the whole load just finished.
func poll() -> bool:
	if step == "index":
		_update_index_progress()
	elif step == "extract":
		last_count = count_in(props_root())
	if pid > 0 and OS.is_process_running(pid):
		return false
	var exit_code := OS.get_process_exit_code(pid) if pid > 0 else -1
	pid = -1
	var finished := step
	step = ""
	if finished == "index" and FileAccess.file_exists(work_dir().path_join("index/levels.json")):
		exit_code = 0  # the index file is the proof (a shared run's exit code may be read elsewhere)
	if exit_code != 0:
		error = "Game asset loading stopped during %s (exit %d). Check the SixNG version or retry." % [finished, exit_code]
		return true
	match finished:
		"index":
			_start_starter_extract()
		"extract":
			last_count = loaded_count()
			if last_count == 0:
				error = "No starter meshes were extracted. Check the game folder and SixNG version."
			if not coverage_ready(game):
				_start_coverage()
		"coverage":
			var work := coverage_work(game)
			if FileAccess.file_exists(work.path_join("index/levels.json")):
				var flag := FileAccess.open(work.path_join("ready"), FileAccess.WRITE)
				if flag == null:
					error = "Could not record the completed game archive index."
			else:
				error = "The full game archive index did not finish."
	return not busy()


func stop() -> void:
	if pid > 0:
		OS.kill(pid)
	pid = -1
	step = ""
	started_msec = 0
