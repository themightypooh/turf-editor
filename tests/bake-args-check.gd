## The three sixng export paths with this sixng: --bake-res only when supported, and a real export each.
## Run: Godot_console.exe --headless --path src/roomeditor-native --script res://tests/bake-args-check.gd
extends SceneTree

const OUT := "C:/Users/themi/AIScratch/mod-platform/bake-args-check"


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var exe := ModelLoad.find_sixng()
	var game := ModelLoad.saved_game()
	var work := ModelLoad.work_dir()
	var bake := ModelLoad.bake_args(exe)
	print("SIXNG ", exe, " bake_args=", bake)
	var errors := 0
	## 1. Game mesh search (Library → game meshes): the real static function.
	var r: Dictionary = preload("res://app/game_mesh_search.gd")._extract_mesh(exe, game, work, OUT.path_join("search"), {"name": "prop_am_bench_01a_batch_slod", "id": "levels.rpf@fbb10b010"})
	print("SEARCH_EXPORT ", r)
	if r.has("error"):
		errors += 1
	## 2. Prop loader batch: the same argument list prop_loader.gd builds.
	DirAccess.make_dir_recursive_absolute(OUT)
	var list := OUT.path_join("ids.txt")
	var f := FileAccess.open(list, FileAccess.WRITE)
	f.store_line("levels.rpf@fbb10c010")
	f.close()
	var root := OUT.path_join("batch")
	var out: Array = []
	var rc := OS.execute(exe, PackedStringArray(["--game", game, "--work", work, "--quiet", "extract",
			"--kind", "rageobj", "--rtype", "dr,ft", "--id-file", list, "--lod", "0"] + bake + ["-o", root, ModelLoad.ARCHIVE]), out, true)
	var glb := root.path_join("models/levels/prop_am_bench_02a_batch_slod_fbb10c010/model.glb")
	print("BATCH_EXPORT rc=%d glb=%s" % [rc, FileAccess.file_exists(glb)])
	if rc != 0 or not FileAccess.file_exists(glb):
		errors += 1
		print("\n".join(out).left(400))
	print("BAKE-ARGS-CHECK ", "PASS" if errors == 0 else "FAIL")
	quit(1 if errors else 0)
