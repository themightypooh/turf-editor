## Export the named models again through AreaIndex.export_models (the Open-area path).
## Run: Godot_console.exe --headless --path . --script res://tests/area-reexport.gd -- <names file>
extends SceneTree


func _initialize() -> void:
	var names := FileAccess.get_file_as_string(OS.get_cmdline_user_args()[0]).replace("\r", "").split("\n", false)
	var res := AreaIndex.export_models(Array(names), func(t: String): print("EXPORT ", t))
	print("REEXPORT ", res)
	quit(0 if (res.missing as Array).is_empty() else 1)
