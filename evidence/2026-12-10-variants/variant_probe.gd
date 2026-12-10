extends RefCounted
## Variant sheets probe (exe): TURF.exe -- --turf-probe <this> <outdir>
## Runtime shader-code swaps on the live island map, hour 13, one camera per sheet,
## four variants A-D per sheet. Same offscreen setup as check-20261210/check_probe.gd.
const IslandMap := preload("res://app/map3d.gd")
var _tree: SceneTree
var _map
var _vp: SubViewport
var _out := ""
var _logf: FileAccess
var _blocks: Shader
var _ground: Shader
var _blocks0 := ""
var _ground0 := ""
var _glass0 := ""

func _say(m: String) -> void:
	print(m)
	if _logf: _logf.store_line(m); _logf.flush()

func _frame() -> void:
	await _tree.process_frame

func _view_ready() -> bool:
	var s = _map._stream
	if not s._leaving.is_empty():
		return false
	for n in s._drawn:
		if n.fade < 1.0:
			return false
	for n in s._all:
		if n.wanted and n.state != 3:
			return false
	return true

func _settle(max_ms: int) -> bool:
	var start := Time.get_ticks_msec()
	var stable := 0
	while stable < 25 and Time.get_ticks_msec() - start < max_ms:
		await _frame()
		var moving: bool = absf(_map._zoom - _map._next_zoom) > 0.0005 or _map._center.distance_to(_map._next_center) > 0.05
		stable = 0 if moving or not _view_ready() else stable + 1
	return stable >= 25

func _shot(name: String) -> void:
	for i in 30:   # shader recompiles + a few clean frames
		await _frame()
	await RenderingServer.frame_post_draw
	var img: Image = _vp.get_texture().get_image()
	img.save_png("%s/%s.png" % [_out, name])
	_say("SHOT " + name)

func _view(zoom: float, centre: Vector2) -> void:
	_map.set_hour(13.0)
	_map.show_view(0.0, zoom, centre)
	var ok := await _settle(60000)
	_say("VIEW z=%s c=%s settled=%s" % [str(zoom), str(centre), str(ok)])

# ---------------- building colour (blocks shader) ----------------
const CLAY_LINE := "vec3 c = paint_mode == 1 ? paint.rgb : mix(vec3(0.76, 0.75, 0.72), paint.rgb, 0.75);"
const BUILD := {
	"A": "return n.y > 0.7 ? vec3(0.82, 0.74, 0.60) : vec3(0.78, 0.78, 0.77);",
	"B": "return n.y > 0.7 ? vec3(0.87, 0.85, 0.80) : vec3(0.55, 0.59, 0.64);",
	"C": "float l = clamp(dot(p, vec3(0.299, 0.587, 0.114)), 0.0, 1.0);\n\tvec3 base = n.y > 0.7 ? vec3(0.87, 0.87, 0.85) : vec3(0.70, 0.70, 0.69);\n\treturn base * (0.86 + 0.28 * l);",
	"D": "return clay_color;",
}
const BUILD2 := {
	"E": "return mix(vec3(0.76, 0.75, 0.72), p, 0.5);",
	"F": "return p;",
	"G": "vec2 cell = floor(w.xz / 28.0);\n\tfloat h = fract(sin(dot(cell, vec2(127.1, 311.7))) * 43758.5453);\n\tvec3 wall = h < 0.25 ? vec3(0.88, 0.84, 0.74) : h < 0.5 ? vec3(0.84, 0.76, 0.62) : h < 0.75 ? vec3(0.74, 0.78, 0.82) : vec3(0.84, 0.70, 0.62);\n\treturn n.y > 0.7 ? mix(wall, vec3(0.92), 0.5) : wall;",
	"H": "float lp = max(dot(p, vec3(0.299, 0.587, 0.114)), 0.02);\n\treturn clamp(clay_color * mix(vec3(1.0), p / lp, 0.6), 0.0, 1.0);",
}

func _blocks_code(body: String) -> String:
	var fn := "vec3 clay_pick(vec3 w, vec3 n, vec3 p) {\n\t%s\n}\n" % body
	var c := _blocks0.replace("void vertex() {", fn + "void vertex() {")
	c = c.replace(CLAY_LINE, "vec3 c = paint_mode == 1 ? paint.rgb : clay_pick(world, normalize(facing), paint.rgb);")
	return c

# ---------------- ground + water (ground shader) ----------------
const NOISE := """
float gv_hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float gv_noise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(gv_hash(i), gv_hash(i + vec2(1, 0)), f.x), mix(gv_hash(i + vec2(0, 1)), gv_hash(i + vec2(1, 1)), f.x), f.y);
}
"""
## gv(colour, sea, shallow, world_xz, t, r0) runs after deep-water detection, before ALBEDO.
const GROUND := {
	"A": "return col;",
	"B": "float grass = (1.0 - sea) * smoothstep(0.015, 0.05, col.g - max(col.r, col.b));\n\tfloat n = gv_noise(w / 22.0) * 0.65 + gv_noise(w / 6.0) * 0.35;\n\treturn col * (1.0 + (n - 0.5) * (0.16 * grass + 0.06 * (1.0 - grass) * (1.0 - sea)));",
	"C": "float grass = (1.0 - sea) * smoothstep(0.015, 0.05, col.g - max(col.r, col.b));\n\tfloat l = dot(col, vec3(0.299, 0.587, 0.114));\n\tvec3 g = mix(vec3(l), col, 1.18) * 0.92;\n\tvec3 pv = col * 1.05;\n\treturn mix(mix(col, pv, (1.0 - sea)), g, grass);",
	"D": "float grass = (1.0 - sea) * smoothstep(0.015, 0.05, col.g - max(col.r, col.b));\n\tfloat n = gv_noise(w / 22.0) * 0.65 + gv_noise(w / 6.0) * 0.35;\n\tfloat l = dot(col, vec3(0.299, 0.587, 0.114));\n\tvec3 g = mix(vec3(l), col, 1.18) * 0.92 * (1.0 + (n - 0.5) * 0.16);\n\tvec3 pv = col * 1.05 * (1.0 + (n - 0.5) * 0.06);\n\treturn mix(mix(col, pv, (1.0 - sea)), g, grass);",
}
const WATER := {
	"A": "return col;",
	# depth bands: shore-side water lighter turquoise, deeper side darker blue
	"B": "float shore = sea * smoothstep(0.20, 0.56, r0);\n\tvec3 deepc = col * vec3(0.78, 0.88, 0.95);\n\tvec3 shallowc = col * vec3(1.02, 1.12, 1.10) + vec3(0.0, 0.03, 0.03);\n\treturn mix(col, mix(deepc, shallowc, shore), sea);",
	# B + subtle beach waves: thin foam lines rolling in along the shore
	"C": "float shore = sea * smoothstep(0.20, 0.56, r0);\n\tvec3 deepc = col * vec3(0.78, 0.88, 0.95);\n\tvec3 shallowc = col * vec3(1.02, 1.12, 1.10) + vec3(0.0, 0.03, 0.03);\n\tvec3 o = mix(col, mix(deepc, shallowc, shore), sea);\n\tfloat band = smoothstep(0.42, 0.58, r0) * sea;\n\tfloat wave = sin(r0 * 70.0 - t * 1.3 + gv_noise(w / 14.0) * 2.5);\n\tfloat foam = smoothstep(0.86, 0.98, wave) * band;\n\tfloat lip = smoothstep(0.53, 0.58, r0) * sea * (0.55 + 0.45 * sin(t * 0.9 + gv_noise(w / 9.0) * 6.0));\n\treturn mix(o, vec3(0.93, 0.95, 0.93), clamp(foam * 0.55 + lip * 0.45, 0.0, 0.8));",
	# calm: flat clean bands only, no ripple glints, one soft shore line
	"D": "float shore = sea * smoothstep(0.20, 0.56, r0);\n\tvec3 deepc = vec3(0.30, 0.47, 0.55);\n\tvec3 shallowc = vec3(0.50, 0.70, 0.70);\n\tvec3 o = mix(col, mix(deepc, shallowc, floor(shore * 4.0 + 0.5) / 4.0), sea * 0.85);\n\tfloat lip = smoothstep(0.53, 0.58, r0) * sea;\n\treturn mix(o, vec3(0.90, 0.93, 0.90), lip * 0.5);",
}

func _ground_code(g: String, w: String) -> String:
	var fn := NOISE + "vec3 gv_land(vec3 col, float sea, vec2 w) {\n\t%s\n}\nvec3 gv_water(vec3 col, float sea, float r0, vec2 w, float t) {\n\t%s\n}\n" % [g, w]
	var c := _ground0.replace("void vertex() {", fn + "void vertex() {")
	c = c.replace("\tvec3 colour = texture(ground, UV).rgb;", "\tvec3 colour = texture(ground, UV).rgb;\n\tfloat r0 = colour.r;")
	c = c.replace("\tALBEDO = colour * (1.0 - deep);", "\tcolour = gv_water(gv_land(colour, sea, world_xz), sea * (1.0 - deep), r0, world_xz, TIME);\n\tALBEDO = colour * (1.0 - deep);")
	return c

# ---------------- glass (new, from scratch) ----------------
## [rgb sRGB, alpha, roughness, specular, mullions(0/1), sky-fresnel strength]
const GLASS := {
	"A": [Color(0.46, 0.56, 0.64), 1.0, 0.08, 0.9, 0, 0.35],   # sky blue-grey, plain
	"B": [Color(0.15, 0.21, 0.24), 1.0, 0.05, 1.0, 1, 0.30],   # dark teal + mullions
	"C": [Color(0.64, 0.76, 0.78), 1.0, 0.15, 0.7, 1, 0.20],   # pale aqua + mullions
	"D": [Color(0.42, 0.35, 0.26), 1.0, 0.10, 0.9, 0, 0.25],   # warm bronze, plain
}
const GLASS_EXTRA := """
	float fres = pow(1.0 - clamp(dot(normalize(NORMAL), VIEW), 0.0, 1.0), 3.0);
	EMISSION += vec3(0.55, 0.68, 0.80) * fres * sky_fresnel;
	if (mullions > 0.5 && abs(facing.y) < 0.15) {
		vec2 g = vec2(dot(world.xz, normalize(vec2(facing.z, -facing.x))) / 1.6, world.y / 3.25);
		vec2 e = abs(fract(g) - 0.5);
		float wpx = max(fwidth(g.x), fwidth(g.y));
		float line = 1.0 - smoothstep(0.5 - 0.04 - wpx, 0.5 - 0.04, max(e.x, e.y));
		ALBEDO = mix(ALBEDO, vec3(0.62, 0.63, 0.62), line);
		ROUGHNESS = mix(ROUGHNESS, 1.0, line);
	}
"""

func _glass_material(v: Array) -> ShaderMaterial:
	var sh := Shader.new()
	var c := _glass0.replace("uniform float glass_specular = 0.65;", "uniform float glass_specular = 0.65;\nuniform float mullions = 0.0;\nuniform float sky_fresnel = 0.0;")
	c = c.replace("\tEMISSION = albedo * fill * side;", "\tEMISSION = albedo * fill * side;" + GLASS_EXTRA)
	sh.code = c
	var base: ShaderMaterial = _map._glass_styles[0]
	var m: ShaderMaterial = base.duplicate()
	m.shader = sh
	for p in ["night", "sun_dir", "fill"]:
		m.set_shader_parameter(p, base.get_shader_parameter(p))
	var col: Color = v[0]
	col.a = v[1]
	m.set_shader_parameter("glass_color", col)
	m.set_shader_parameter("glass_roughness", v[2])
	m.set_shader_parameter("glass_specular", v[3])
	m.set_shader_parameter("mullions", float(v[4]))
	m.set_shader_parameter("sky_fresnel", v[5])
	return m

func run(main: Node, args: PackedStringArray) -> int:
	_tree = main.get_tree()
	_out = args[0]
	var only := args[1] if args.size() > 1 and args[1] in ["build", "build2", "ground", "glass", "water"] else "all"
	DirAccess.make_dir_recursive_absolute(_out)
	_logf = FileAccess.open("%s/variant_probe.log" % _out, FileAccess.WRITE)
	DisplayServer.window_set_position(Vector2i(-6000, -6000))
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 120
	_vp = SubViewport.new()
	_vp.own_world_3d = true
	_vp.msaa_3d = Viewport.MSAA_4X
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_vp.size = Vector2i(1280, 880)
	main.add_child(_vp)
	_map = IslandMap.new()
	_map.island = true
	_map.interactive = false
	_vp.add_child(_map)
	await _frame()
	if _map == null or not _map.ready_to_view or _map._stream == null:
		_say("VARIANT map not ready")
		return 1
	if _map._load_panel != null:
		_map._load_panel.queue_free()
		_map._load_panel = null
	_blocks = load("res://app/map3d_blocks.gdshader")
	_ground = load("res://app/map3d_ground.gdshader")
	_blocks0 = _blocks.code
	_ground0 = _ground.code
	_glass0 = (load("res://app/map3d_glass.gdshader") as Shader).code
	var glass_orig: Material = _map._glass_styles[_map._glass_variant] if "_glass_variant" in _map else _map._glass_styles[0]
	if only in ["all", "build"]:
		await _view(4.0, Vector2(-475.27, -293.47))
		for k in BUILD:
			_blocks.code = _blocks_code(BUILD[k])
			await _shot("build_" + k)
		_blocks.code = _blocks0
	if only == "build2":
		for v in [[2.5, Vector2(-31.0, -918.0), "tower"], [4.0, Vector2(-475.27, -293.47), "downtown"]]:
			await _view(v[0], v[1])
			for k in BUILD2:
				_blocks.code = _blocks_code(BUILD2[k])
				await _shot("build2%s_%s" % [v[2], k])
		_blocks.code = _blocks0
	if only in ["all", "ground"]:
		await _view(2.5, Vector2(-420.0, -300.0))
		for k in GROUND:
			_ground.code = _ground_code(GROUND[k], WATER["A"])
			await _shot("ground_" + k)
		_ground.code = _ground0
	if only in ["all", "glass"]:
		await _view(2.5, Vector2(-31.0, -918.0))
		await _shot("glass_current")
		for k in GLASS:
			_map._stream.set_submesh_material(1, _glass_material(GLASS[k]))
			await _shot("glass_" + k)
		_map._stream.set_submesh_material(1, glass_orig)
	if only in ["all", "water"]:
		await _view(2.0, Vector2(340.0, -1950.0))
		for k in WATER:
			_ground.code = _ground_code(GROUND["A"], WATER[k])
			await _shot("water_" + k)
		_ground.code = _ground0
	_say("VARIANT DONE")
	return 0
