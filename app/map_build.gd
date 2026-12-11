## Builds the 3D island map on the player's own PC, from their own game files, into map3d\island
## beside TURF.exe. The same steps that built it for development, run by TURF in one go:
##   1. the game index (from the pack that ships with TURF when it matches this game build)
##   2. sixng exports the map inputs: water areas, road paths, placement batches
##   3. TURF-MapBuilder.exe pulls and reduces every building mesh (the long part)
##   4. TURF-MapBuilder.exe bakes the island tiles
##   5. the trees (foliage.bin), made by TURF itself from the game's plant models
## Runs on a thread. Every input and output lives under ModelLoad.base_dir() (the TURF folder).
class_name MapBuild
extends RefCounted

const BUILDER := "TURF-MapBuilder.exe"
const INPUTS := "source/map-inputs/leonida-map"
## Map pictures that ship inside TURF.exe as raw copies in res://map/ship/<name>.bin (Godot
## skips source/ and re-encodes .png on export), written out for the builder.
const SHIPPED := ["source/map-inputs/leonida-map/tiles/world-combined/terrain-height.json",
	"source/map-inputs/leonida-map/tiles/world-combined/terrain-height.png",
	"assets/map/leonida_relief.png"]
const BATCH := "512"
const STEPS := ["Getting the game index ready", "Reading water, roads and placements from the game",
	"Pulling building meshes from the game", "Baking the island", "Making the trees"]

static var _current: MapBuild

var step := -1          # index into STEPS while running
var step_done := 0.0    # 0..1 inside the step
var detail := ""
var error := ""
var finished := false
var started_msec := 0
var _thread: Thread
var _pid := -1
var _stop := false
var _mutex := Mutex.new()


static func current() -> MapBuild:
	if _current == null:
		_current = MapBuild.new()
	return _current


static func root() -> String:
	return ModelLoad.base_dir()


static func builder_path() -> String:
	for p in [root().path_join(BUILDER), root().path_join("tools/airport-map/target/release/turf-airport-map.exe")]:
		if FileAccess.file_exists(p):
			return p
	return ""


## The island this build makes, in place and complete.
static func built() -> bool:
	var m := root().path_join("map3d/island/manifest.json")
	return FileAccess.file_exists(m) and int(RoomDoc.read_json(m, {}).get("format_version", -1)) == 4


func busy() -> bool:
	return _thread != null and not finished


func elapsed_seconds() -> int:
	return 0 if started_msec == 0 else int((Time.get_ticks_msec() - started_msec) / 1000.0)


## 0..100 over the whole build, weighted by how long each step takes.
func percent() -> float:
	const WEIGHT := [2.0, 6.0, 70.0, 18.0, 4.0]
	if step < 0:
		return 0.0
	var before := 0.0
	for i in step:
		before += WEIGHT[i]
	return minf(99.0, before + WEIGHT[mini(step, 4)] * clampf(step_done, 0.0, 1.0))


func status() -> String:
	_mutex.lock()
	var s: String = "" if step < 0 else STEPS[step] + (" · " + detail if detail != "" else "")
	_mutex.unlock()
	return s


## Returns "" or why it can't start.
func start() -> String:
	if busy():
		return ""
	if ModelLoad.saved_game() == "":
		return "Pick your game folder first."
	if ModelLoad.find_sixng() == "":
		return "Couldn't find sixng.exe. It belongs next to TURF.exe."
	if builder_path() == "":
		return "Couldn't find %s. It belongs next to TURF.exe." % BUILDER
	if _thread != null:
		_thread.wait_to_finish()
	error = ""
	finished = false
	_stop = false
	step = 0
	step_done = 0.0
	started_msec = Time.get_ticks_msec()
	_thread = Thread.new()
	_thread.start(_run)
	return ""


func stop() -> void:
	_stop = true
	if _pid > 0 and OS.is_process_running(_pid):
		## The builder starts its own sixng workers: end the whole tree, not just the builder.
		if OS.get_name() == "Windows":
			OS.execute("taskkill", ["/T", "/F", "/PID", str(_pid)])
		else:
			OS.kill(_pid)


func _at(i: int, done: float, text := "") -> void:
	_mutex.lock()
	step = i
	step_done = done
	detail = text
	_mutex.unlock()


func _run() -> void:
	var err := _build()
	if _stop and err == "":
		err = "Stopped. Build map picks up where it left off."
	error = err
	if err == "":
		preload("res://app/map3d.gd").forget_root()
	finished = true


func _build() -> String:
	var base := root()
	var game := ModelLoad.saved_game()
	var sixng := ModelLoad.find_sixng()
	## 1. Index
	_at(0, 0.0)
	var err := AreaIndex.ensure_index(func(text: String, _d, _t): _at(0, 0.5, text))
	if err != "":
		return err
	var work := ModelLoad.coverage_work(game)
	if _stop:
		return ""
	## 2. Map inputs
	for rel in SHIPPED:
		var dst := base.path_join(rel)
		if not FileAccess.file_exists(dst):
			DirAccess.make_dir_recursive_absolute(dst.get_base_dir())
			var bytes := FileAccess.get_file_as_bytes("res://map/ship/%s.bin" % rel.get_file())
			if bytes.is_empty():
				return "TURF is missing its map picture %s. Download TURF again." % rel.get_file()
			var f := FileAccess.open(dst, FileAccess.WRITE)
			f.store_buffer(bytes)
			f = null
	var data := base.path_join(INPUTS).path_join("world-data")
	var tmp := base.path_join("build/map/exports")
	var wanted := {
		"water_quads.json": data.path_join("water_quads/water_quads.json"),
		"regions.json": data.path_join("paths/levels/regions.json"),
		"graph.json": data.path_join("paths/levels/graph.json"),
		"batches.jsonl": data.path_join("placement-batches/batches.jsonl"),
		"batch_props.bin": data.path_join("placement-batches/batch_props.bin"),
	}
	var have_all := true
	for k in wanted:
		have_all = have_all and FileAccess.file_exists(wanted[k])
	if not have_all:
		var runs := [
			["Indexing common.rpf", ["index", "common.rpf"]],
			["Water", ["water-quads", "-o", tmp.path_join("water")]],
			["Roads", ["paths", "--out", tmp.path_join("paths")]],
			["Placements", ["placements", "--batches-only", "--out", tmp.path_join("placements")]],
		]
		for i in runs.size():
			if _stop:
				return ""
			_at(1, float(i) / runs.size(), runs[i][0])
			var code := _exec(sixng, ["--game", game, "--work", work, "--quiet"] + runs[i][1], base)
			if code != 0:
				return "sixng stopped while reading the map (%s, exit %d)." % [runs[i][0], code]
		var found := {}
		_find(tmp, wanted.keys(), found)
		for k in wanted:
			if not found.has(k):
				return "sixng did not write %s. Check that the game folder is right." % k
			DirAccess.make_dir_recursive_absolute(str(wanted[k]).get_base_dir())
			DirAccess.copy_absolute(found[k], wanted[k])
		AreaIndex._remove_dir(tmp)
	var builder := builder_path()
	var env := {"TURF_MAP3D_OUT": base.path_join("map3d/island")}
	## 3. Meshes
	if _stop:
		return ""
	_at(2, 0.0, "starting")
	var code := _exec(builder, ["--cwd", base, "--map-3d", "--island", "--ingest-only", game, sixng, BATCH], base, env,
		func(line: String):
			## "ingest: batch 12/117 done, ... 340s elapsed, ~2900s left"
			var m := RegEx.create_from_string("batch (\\d+)/(\\d+) done.*~(\\d+)s left").search(line)
			if m:
				var left := int(m.get_string(3))
				_at(2, float(m.get_string(1)) / maxf(1.0, float(m.get_string(2))),
					"about %d min left" % maxi(1, ceili(left / 60.0))))
	if code != 0:
		return "" if _stop else "The map builder stopped while pulling meshes (exit %d)." % code
	## 4. Bake
	if _stop:
		return ""
	_at(3, 0.0)
	code = _exec(builder, ["--cwd", base, "--map-3d", "--island", "--tree"], base, env,
		func(line: String):
			var m := RegEx.create_from_string("(\\d+)/(\\d+)").search(line)
			if m and int(m.get_string(2)) > 0:
				_at(3, float(m.get_string(1)) / float(m.get_string(2)), ""))
	if code != 0:
		return "" if _stop else "The map builder stopped while baking (exit %d)." % code
	## 5. Trees: this same TURF.exe runs its tree script headless.
	if _stop:
		return ""
	_at(4, 0.0)
	code = _exec(OS.get_executable_path(), ["--headless", "--", "--turf-foliage", game, sixng,
		work, "--src", base.path_join("build/map/foliage-src"), "--out", base.path_join("map3d/island/foliage.bin")], base)
	if code != 0:
		return "" if _stop else "TURF stopped while making the trees (exit %d). The map works without them." % code
	_at(4, 1.0)
	return ""


## Runs a helper, reading its output line by line (both pipes drained, so it never stalls).
func _exec(exe: String, args: Array, cwd: String, env := {}, on_line := Callable()) -> int:
	for k in env:
		OS.set_environment(k, env[k])
	var p := OS.execute_with_pipe(exe, PackedStringArray(args), false)
	for k in env:
		OS.unset_environment(k)
	if p.is_empty():
		return -1
	_pid = int(p.pid)
	var out: FileAccess = p.stdio
	var errp: FileAccess = p.stderr
	var log := FileAccess.open(cwd.path_join("build/map/map-build.log"), FileAccess.READ_WRITE)
	if log == null:
		DirAccess.make_dir_recursive_absolute(cwd.path_join("build/map"))
		log = FileAccess.open(cwd.path_join("build/map/map-build.log"), FileAccess.WRITE)
	if log:
		log.seek_end()
		log.store_line("== %s %s" % [exe.get_file(), " ".join(args)])
	var buf := ""
	while true:
		var running := OS.is_process_running(_pid)
		var got := false
		for pipe in [out, errp]:
			var chunk: PackedByteArray = pipe.get_buffer(65536)
			if chunk.size() > 0:
				got = true
				var text := chunk.get_string_from_utf8()
				if log:
					log.store_string(text)
				if pipe == out:
					buf += text
					var lines := buf.split("\n")
					buf = lines[lines.size() - 1]
					for i in lines.size() - 1:
						if on_line.is_valid():
							on_line.call(lines[i].strip_edges())
		if not running and not got:
			break
		if not got:
			OS.delay_msec(200)
	out.close()
	errp.close()
	if log:
		log.close()
	var code := OS.get_process_exit_code(_pid)
	_pid = -1
	return code


static func _find(dir: String, names: Array, found: Dictionary) -> void:
	for f in DirAccess.get_files_at(dir):
		if names.has(f) and not found.has(f):
			found[f] = dir.path_join(f)
	for d in DirAccess.get_directories_at(dir):
		_find(dir.path_join(d), names, found)
