extends SceneTree

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var path := "C:/Users/themi/Projects/mod-platform/rooms/nm01b-shop/custom/ground_00_shell.glb"
	var n := ModelCache.load_glb(path)
	if n == null:
		print("LOAD FAIL")
		quit(1)
		return
	var bb := AABB()
	var any := false
	for mi in n.find_children("*", "MeshInstance3D", true, false):
		var b: AABB = mi.get_aabb()
		b = mi.transform * b
		bb = b if not any else bb.merge(b)
		any = true
	print("ANY ", any)
	print("POS ", bb.position)
	print("END ", bb.end)
	print("SIZE ", bb.size)
	quit(0)
