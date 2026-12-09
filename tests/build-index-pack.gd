## Build build\TURF-index.zip from this machine's indexes (sixng's and the area index), for the release zip.
## Run: Godot_console.exe --headless --path . --script res://tests/build-index-pack.gd
extends SceneTree


func _initialize() -> void:
	var game := ModelLoad.saved_game()
	var out := RoomDoc.project_dir().path_join("build").path_join(IndexPack.FILE)
	var t0 := Time.get_ticks_msec()
	## Args: -- <quick index dir> <full index dir>, the shipped sixng's own (default: this machine's).
	var a := OS.get_cmdline_user_args()
	var err := IndexPack.build(game, out, a[0] if a.size() > 0 else "", a[1] if a.size() > 1 else "")
	if err != "":
		print("INDEX-PACK FAIL ", err)
		quit(1)
		return
	print("INDEX-PACK ", out, " ", FileAccess.get_size(out) / 1000000, " MB in ", (Time.get_ticks_msec() - t0) / 1000, " s")
	print("INDEX-PACK matches this game: ", IndexPack.matches(game))
	quit(0)
