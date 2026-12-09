## Rebuild the area index (library/area-cache) from the game through sixng, headless.
## Run: Godot_console.exe --headless --path . --script res://tests/area-reindex.gd
extends SceneTree


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var t0 := Time.get_ticks_msec()
	var last := 0
	var err := AreaIndex.ensure_index(func(text: String, _d: int, _n: int):
		var now := Time.get_ticks_msec()
		if now - last > 5000:
			last = now
			print("INDEX ", text))
	if err != "":
		print("INDEX FAIL ", err)
		quit(1)
		return
	print("INDEX READY ", AreaIndex.load_index().size(), " placements in ", (Time.get_ticks_msec() - t0) / 1000, " s")
	quit(0)
