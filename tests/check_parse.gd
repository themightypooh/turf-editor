## Headless: compile every script under res://app and report which fail.
extends SceneTree


func _init() -> void:
	var bad := 0
	for f in DirAccess.get_files_at("res://app"):
		if not f.ends_with(".gd"):
			continue
		var s := ResourceLoader.load("res://app/" + f, "", ResourceLoader.CACHE_MODE_IGNORE) as GDScript
		if s == null or not s.can_instantiate():
			print("FAIL ", f)
			bad += 1
		else:
			print("ok ", f)
	print("RESULT: ", "PASS" if bad == 0 else "FAIL")
	quit(0 if bad == 0 else 1)
