## Builds the shopfront kit and renders one 4 m store wall from the street.
## Godot_console.exe --path . --script res://tests/shopfront_shot.gd
extends SceneTree

const OUT := "C:/Users/themi/AIScratch/mod-platform/shopfront"


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	DirAccess.make_dir_recursive_absolute(OUT)
	var names := BuildKitShop.all_models()
	var bad := 0
	for nm in names:
		var n := str(nm)
		if n.length() > 25 or (n.begins_with("kit_bld_gl_") and n.length() > 18):
			print("LONG ", n)
			bad += 1
	var need := [
		"kit_bld_wb4_shop_door_4", "kit_bld_pr4_4_chev", "kit_bld_uc4_4_wave",
		"kit_bld_fs4_4_wht", "kit_bld_mf44s_w", "kit_bld_gl_d44", "kit_bld_gl_t44",
		"kit_bld_gl_s44", "kit_bld_sdl_4", "kit_bld_sk_4_4_wave", "kit_bld_sk_4_4_chev",
	]
	for nm in need:
		if not names.has(nm):
			print("MISSING ", nm)
			bad += 1
	print("shop models ", names.size(), " name problems ", bad)
	if bad > 0:
		quit(1)
		return
	var gen := BuildKit.ensure_generated(false, true)
	print("GEN ", gen)
	if not bool(gen.get("ok", false)):
		quit(1)
		return
	var dir := BuildKit.kit_dir()
	for nm in need:
		if not FileAccess.file_exists(dir.path_join(nm + ".glb")):
			print("NO FILE ", nm)
			bad += 1
	if bad > 0:
		quit(1)
		return
	await _render()
	quit(0)


func _place(world: Node3D, model: String, x: float, yaw_deg: float) -> void:
	var path := BuildKit.kit_dir().path_join(model + ".glb")
	var n := ModelCache.load_glb(path)
	if n == null:
		print("LOAD FAIL ", model)
		return
	n.position = Vector3(x, 0.0, 0.0)
	n.rotation.z = deg_to_rad(yaw_deg)
	world.add_child(n)


func _render() -> void:
	root.size = Vector2i(1280, 800)
	var env_n := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.62, 0.68, 0.74)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.75, 0.75, 0.78)
	env.ambient_light_energy = 0.55
	env_n.environment = env
	root.add_child(env_n)
	var sun := DirectionalLight3D.new()
	sun.light_energy = 1.3
	sun.shadow_enabled = true
	root.add_child(sun)
	sun.look_at_from_position(Vector3(-4.0, -6.0, 7.0), Vector3(0.0, 0.0, 2.0), Vector3(0.0, 0.0, 1.0))
	var world := Node3D.new()
	root.add_child(world)
	var inside := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(2.4, 0.4, 1.8)
	inside.mesh = box
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.85, 0.45, 0.32)
	inside.material_override = mat
	inside.position = Vector3(0.0, 0.8, 1.3)
	world.add_child(inside)
	var ground := MeshInstance3D.new()
	var gmesh := BoxMesh.new()
	gmesh.size = Vector3(8.0, 6.0, 0.08)
	ground.mesh = gmesh
	var gmat := StandardMaterial3D.new()
	gmat.albedo_color = Color(0.62, 0.62, 0.64)
	ground.material_override = gmat
	ground.position = Vector3(0.0, -1.2, 0.02)
	world.add_child(ground)
	_place(world, "kit_bld_wb4_shop_door_4", 0.0, 0.0)
	_place(world, "kit_bld_pr4_4_chev", -1.79, 0.0)
	_place(world, "kit_bld_pr4_4_chev", 1.79, 0.0)
	_place(world, "kit_bld_uc4_4_wave", 0.0, 0.0)
	_place(world, "kit_bld_fs4_4_wht", 0.0, 0.0)
	_place(world, "kit_bld_mf44s_w", 0.0, 0.0)
	_place(world, "kit_bld_gl_d44", 0.0, 0.0)
	_place(world, "kit_bld_gl_d44", 0.0, 180.0)
	_place(world, "kit_bld_gl_t44", 0.0, 0.0)
	_place(world, "kit_bld_sdl_4", 0.012, 0.0)
	_place(world, "kit_bld_sdl_4", -0.012, 180.0)
	var word := "CALLUS"
	var advance := 0.26
	var x0 := -float(word.length() - 1) * advance * 0.5
	for i in word.length():
		var ch := word.substr(i, 1)
		var letter := ModelCache.load_glb(BuildKit.kit_dir().path_join(BuildKitLetters.model_name("b", "p", "4", "g", ch) + ".glb"))
		if letter == null:
			print("LOAD FAIL letter ", ch)
			continue
		letter.position = Vector3(x0 + float(i) * advance, -0.21, 2.53)
		world.add_child(letter)
	var cam := Camera3D.new()
	cam.fov = 38.0
	root.add_child(cam)
	cam.current = true
	cam.look_at_from_position(Vector3(0.2, -8.2, 1.7), Vector3(0.0, 0.2, 1.9), Vector3(0.0, 0.0, 1.0))
	await process_frame
	await process_frame
	await process_frame
	var front := OUT.path_join("shopfront-front.png")
	root.get_texture().get_image().save_png(front)
	print("SHOT ", front)
	cam.look_at_from_position(Vector3(4.6, -6.4, 2.0), Vector3(0.0, 0.0, 1.8), Vector3(0.0, 0.0, 1.0))
	await process_frame
	await process_frame
	var angle := OUT.path_join("shopfront-angle.png")
	root.get_texture().get_image().save_png(angle)
	print("SHOT ", angle)
