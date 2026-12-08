## One-click asset loading: builds TURF's prop library (models AND their textures)
## from the user's own game copy. The extractor writes each model's textures into
## textures\ttpf beside the models, so one extract brings everything TURF uses.
##
## TURF ships with no game models at all. This runs the extractor (sixng) the same way the
## library was first built by hand: index the game once, then pull the prop models
## (prop_ / prefab_ / mint_) out of levels.rpf into library\props next to the rooms.
## Everything stays on the user's machine; library.cfg records where it all lives.
class_name ModelLoad
extends RefCounted

const ARCHIVE := "levels.rpf"
const NAME_RE := "^(prop_|prefab_|mint_)"

var step := ""          # "" idle, "index", "extract"
var pid := -1
var game := ""
var sixng := ""
var last_count := 0


static func cfg_path() -> String:
	return RoomDoc.project_dir().path_join("library.cfg")


static func load_cfg() -> ConfigFile:
	var cf := ConfigFile.new()
	cf.load(cfg_path())
	return cf


static func save_cfg(cf: ConfigFile) -> void:
	DirAccess.make_dir_recursive_absolute(RoomDoc.project_dir())
	cf.save(cfg_path())


static func props_root() -> String:
	return RoomDoc.project_dir().path_join("library").path_join("props")


static func work_dir() -> String:
	return RoomDoc.project_dir().path_join("library").path_join("work")


## The extractor: the path saved in library.cfg, then beside the program, then in tools\.
static func find_sixng() -> String:
	var cf := load_cfg()
	var saved := str(cf.get_value("library", "sixng", ""))
	if saved != "" and FileAccess.file_exists(saved):
		return saved
	var exe_dir := OS.get_executable_path().get_base_dir()
	for p in [exe_dir.path_join("sixng.exe"), exe_dir.path_join("tools").path_join("sixng.exe"),
			RoomDoc.project_dir().path_join("tools").path_join("sixng.exe")]:
		if FileAccess.file_exists(p):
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
	DirAccess.make_dir_recursive_absolute(props_root())
	DirAccess.make_dir_recursive_absolute(work_dir())
	var cf := load_cfg()
	cf.set_value("library", "game", game)
	cf.set_value("library", "sixng", sixng)
	cf.set_value("library", "work", work_dir())
	var roots := str(cf.get_value("library", "props", ""))
	var mine := props_root()
	if not roots.split(";", false).has(mine):
		cf.set_value("library", "props", mine if roots == "" else roots + ";" + mine)
	save_cfg(cf)
	_run("index", [ "--game", game, "--work", work_dir(), "index"])
	return ""


func _run(what: String, args: Array) -> void:
	step = what
	pid = OS.create_process(sixng, PackedStringArray(args))


## Call every second or so while busy. Returns true when the whole load just finished.
func poll() -> bool:
	last_count = count_in(props_root())
	if pid > 0 and OS.is_process_running(pid):
		return false
	pid = -1
	if step == "index":
		_run("extract", ["--game", game, "--work", work_dir(), "extract",
				"--kind", "rageobj", "--rtype", "dr,ft", "--name", NAME_RE,
				"--quiet", "-o", props_root(), ARCHIVE])
		return false
	step = ""
	last_count = loaded_count()
	return true


func stop() -> void:
	if pid > 0:
		OS.kill(pid)
	pid = -1
	step = ""
