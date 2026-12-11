## The 3D view: a studio-lit viewport with a fading floor grid, exact picking, slide / box-select with the
## mouse, a solid move / rotate gizmo that works on one or many props, pixel outlines for the selection and
## hover, the building cutaway, room outlines, generator ghosts, the front-door marker, a placement ghost
## for the library (drag-and-drop or click-to-place), and glass chrome: an orientation widget top right,
## the scale and cursor readout bottom left.
##
## Mouse: LMB click selects, LMB drag on a prop moves it (Alt+drag clones it, Ctrl while dragging = no snap),
## LMB drag on empty space box-selects (Shift adds). Alt+LMB or MMB orbits around the selection or the point
## under the cursor, Shift+MMB / Ctrl+MMB pans, RMB-hold + WASD/QE flies (the wheel sets fly speed while held),
## the wheel zooms toward the cursor.
class_name View3D
extends Control

signal hover_tip(text: String, at: Vector2)
signal context_requested(pos: Vector2, slot: int)
## Click-to-place (begin_place_ghost) finished: placed = a prop was put down, false = cancelled.
signal placement_ended(placed: bool)

const PINK := Color("ff3ea5")
const CYAN := Color("3ec6ff")
const GREEN := Color("3ecf8e")
const RED := Color("ff5a5f")
const HOT := Color("ffd43b")
const AX_COL := [Color("ff4d5e"), Color("5ee07a"), Color("4d8dff")]
const TEXT := Color("eceef2")
const TEXT2 := Color("9aa1ad")
const TEXT3 := Color("5f6673")
const GLASS := Color("16181ee6")
const GLASS_LINE := Color("ffffff14")

const G_PX := 110.0           # gizmo arm length on screen
const G_PRESS_PX := 20.0      # a press this close to the gizmo grabs it (never orbits)
const G_HOVER_PX := 11.0
# gizmo handles: 0..2 axes, 3 rotate ring, 4 XY plane, 5 XZ plane, 6 YZ plane, 7 centre (screen plane)
const G_RING := 3
const G_CENTRE := 7

const AXW_R := 34.0           # orientation widget radius
const FLY_KEYS := [KEY_W, KEY_A, KEY_S, KEY_D, KEY_Q, KEY_E]

var ed: Editor
var container: SubViewportContainer
var _drop_catch: Control
var vp: SubViewport
var cam: Camera3D
var world_root: Node3D       # the interior space root (turned -90° about X: interior z = world y)
var overlay: Control
var outside := false
var show_rooms := true
## Bare editor: no scale / cursor readout strip and no "This building is empty" card over the view.
## The orientation widget (click an axis to look along it) stays: it is a camera control.
var bare := false

var target := Vector3(2, 1, 0)   # world space
var yaw := 0.7
var pitch := -0.6
var dist := 26.0
var fly_speed := 4.0
var _fly: Tween

var _env: Environment
var _key: DirectionalLight3D
var _sun: DirectionalLight3D
var _grid: MeshInstance3D
var _grid_mat: ShaderMaterial
var _floor_h := 0.0
var _lines_rooms: MeshInstance3D
var _lines_sel: MeshInstance3D
var _fill_sel: MeshInstance3D
var _lines_door: MeshInstance3D
var _door_arrow: MeshInstance3D
var _door_label: Label3D
var _door_shown := false
var _ghosts: Node3D
var _line_mat: StandardMaterial3D
var _line_mat_top: StandardMaterial3D
var _fill_mat: StandardMaterial3D
var _ghost_mat: StandardMaterial3D
var _bad_mat: StandardMaterial3D
var _ol_sel: ShaderMaterial
var _ol_hov: ShaderMaterial
var _ol_ghost: ShaderMaterial
var _ol_refuse: ShaderMaterial
var _ol_sel2: ShaderMaterial      # the other items of a multi-selection (the first one gets _ol_sel)
var _outlined := {}             # slot -> overlay material
var allow_roof_place: bool = true
var move_mode: String = "grid"
var ext_click_cb: Callable = Callable()
var ext_move_cb: Callable = Callable()
var asset_drop_target_cb: Callable
var asset_drop_commit_cb: Callable
var asset_drop_end_cb: Callable
var _ext_outlines := {}

var _giz: Node3D
var _giz_parts := {}            # handle id -> [MeshInstance3D, base colour]
var _giz_shown_mode := ""

var _drag := {}
var _hover := -1
var _hover_pos := Vector2.ZERO
var _hover_due := false
var _cut_timer := 0.0
var _gizmo_axis := -1
var _marquee := Rect2()
var _cursor = null              # interior point under the mouse (readout) or null
var _flash_text := ""
var _flash_until := 0
var _axw_hover := -1            # orientation widget: 0..5 (+X,+Y,+Z,-X,-Y,-Z)
var _empty_hint := false
var _empty_due := true

var sampling_prop := false
var wall_tool: WallTool
var _wall_ghosts: Node3D
var _free_placement := false
var _placement_cursor := Vector2.ZERO
var _place := {}                # placement ghost: {model, yaw, mode ("drag"/"click"), node, seen, pos, box_only}

var _font: Font
var _font_num: FontVariation
var _glass: StyleBoxFlat


func setup(editor: Editor) -> void:
	ed = editor
	ed.root = world_root
	ed.selection_changed.connect(func(): _redraw_sel(); _apply_outlines())
	ed.slots_changed.connect(func(_l):
		_redraw_sel()
		_redraw_door()
		_apply_outlines()
		_empty_due = true
		if not _place.is_empty() and _place.has("ok") and bool(_place.ok) != (ed.doc.spares().size() >= _placement_cost()):
			_build_place_node()
	)
	ed.room_changed.connect(_redraw_rooms)
	ed.focus_requested.connect(func(l): if ed.mode == "3d": focus(l))
	if ed.models and ed.models.has_signal("model_ready"):
		ed.models.model_ready.connect(_on_model_ready)
	if ed.doc.rooms.size() > ed.doc.first:
		_floor_h = ed.doc.floor_z(ed.doc.first)
	_grid.position.y = _floor_h - 0.004
	# A city block is outdoors. The interior exposure washes the street out to white.
	if ed.doc.kind == "area":
		_daylight()
	_font = get_theme_default_font()
	_font_num = FontVariation.new()
	_font_num.base_font = _font
	_font_num.opentype_features = {TextServerManager.get_primary_interface().name_to_tag("tnum"): 1}


func _init() -> void:
	clip_contents = true
	container = SubViewportContainer.new()
	container.mouse_target = true
	container.stretch = true
	container.set_anchors_preset(Control.PRESET_FULL_RECT)
	container.mouse_filter = Control.MOUSE_FILTER_STOP
	container.focus_mode = Control.FOCUS_ALL
	add_child(container)
	vp = SubViewport.new()
	vp.msaa_3d = Viewport.MSAA_4X
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
	vp.anisotropic_filtering_level = Viewport.ANISOTROPY_4X
	vp.own_world_3d = true
	vp.handle_input_locally = false
	container.add_child(vp)
	overlay = Control.new()
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.draw.connect(_draw_overlay)
	add_child(overlay)
	container.gui_input.connect(_input_3d)
	container.mouse_exited.connect(_on_mouse_exit)
	container.set_drag_forwarding(Callable(), _can_drop, _drop)
	# Godot never offers a GUI drag to the SubViewportContainer, so an Asset Browser tile dragged over the
	# view did nothing. This see-through catcher sits on top and takes the mouse only while a drag is on.
	_drop_catch = Control.new()
	_drop_catch.name = "DropCatch"
	_drop_catch.set_anchors_preset(Control.PRESET_FULL_RECT)
	_drop_catch.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_drop_catch.set_drag_forwarding(Callable(), _can_drop, _drop)
	add_child(_drop_catch)
	_glass = StyleBoxFlat.new()
	_glass.bg_color = GLASS
	_glass.border_color = UITheme.OUTLINE
	_glass.set_border_width_all(1)
	_glass.set_corner_radius_all(0)
	_glass.anti_aliasing = false
	_glass.shadow_color = Color(0, 0, 0, 0.5)
	_glass.shadow_size = 1
	_glass.shadow_offset = Vector2(3, 3)
	_build_world()


## Open areas are outdoors: a daylight sky, a strong warm afternoon sun with shadows over the whole circle,
## sky-blue fill with a warm bounce from the ground, and a light haze for depth. No camera-following light.
func _daylight() -> void:
	(_env.sky.sky_material as ShaderMaterial).set_shader_parameter("outdoor", true)
	_env.sky.radiance_size = Sky.RADIANCE_SIZE_256
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	_env.ambient_light_energy = 0.3
	_env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	_env.tonemap_mode = Environment.TONE_MAPPER_AGX
	_env.tonemap_exposure = 0.8
	_env.tonemap_white = 6.0
	_env.ssao_enabled = true
	_env.ssao_radius = 1.5
	_env.ssao_intensity = 1.6
	_env.glow_enabled = true
	_env.glow_intensity = 0.05
	_env.glow_bloom = 0.0
	_env.fog_enabled = true
	_env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	_env.fog_density = 0.0004
	_env.fog_sky_affect = 0.0
	_env.fog_aerial_perspective = 0.2
	_env.fog_light_color = Color(0.74, 0.82, 0.90)
	if _sun:
		_sun.light_color = Color("fff0d8")
		_sun.light_energy = 1.7
		_sun.rotation = Vector3(deg_to_rad(-48), deg_to_rad(-35), 0)
		_sun.shadow_enabled = true
		_sun.shadow_blur = 1.0
		_sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
		_sun.directional_shadow_max_distance = 260.0
		_sun.directional_shadow_blend_splits = true
	if _key:
		_key.visible = false
	_env.adjustment_enabled = true
	_env.adjustment_contrast = 1.12
	_env.adjustment_saturation = 1.1


func _build_world() -> void:
	_env = Environment.new()
	_env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sm := ShaderMaterial.new()
	sm.shader = load("res://app/shaders/sky.gdshader")
	sky.sky_material = sm
	sky.radiance_size = Sky.RADIANCE_SIZE_128
	_env.sky = sky
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	_env.ambient_light_energy = 0.85
	_env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	_env.tonemap_mode = Environment.TONE_MAPPER_AGX
	_env.tonemap_exposure = 1.1
	_env.ssao_enabled = true
	_env.ssao_radius = 0.8
	_env.ssao_intensity = 1.3
	_env.glow_enabled = true
	_env.glow_intensity = 0.3
	_env.glow_bloom = 0.03
	var we := WorldEnvironment.new()
	we.environment = _env
	vp.add_child(we)
	var sun := DirectionalLight3D.new()
	_sun = sun
	sun.light_color = Color("fff4e6")
	sun.light_energy = 1.15
	sun.shadow_enabled = true
	sun.shadow_blur = 1.5
	sun.directional_shadow_max_distance = 80.0
	sun.rotation = Vector3(deg_to_rad(-55), deg_to_rad(35), 0)
	vp.add_child(sun)
	# a soft key light that follows the camera, from its upper left
	_key = DirectionalLight3D.new()
	_key.light_color = Color("f2f4ff")
	_key.light_energy = 0.55
	_key.light_specular = 0.35
	vp.add_child(_key)
	cam = Camera3D.new()
	cam.fov = 50
	cam.near = 0.05
	cam.far = 800
	vp.add_child(cam)
	# the floor grid (world space)
	_grid = MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(400, 400)
	_grid.mesh = pm
	_grid_mat = ShaderMaterial.new()
	_grid_mat.shader = load("res://app/shaders/grid.gdshader")
	_grid_mat.render_priority = -10
	_grid.material_override = _grid_mat
	_grid.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	vp.add_child(_grid)
	world_root = Node3D.new()
	world_root.name = "interior"
	world_root.rotation.x = -PI / 2.0
	vp.add_child(world_root)
	_line_mat = StandardMaterial3D.new()
	_line_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_line_mat.vertex_color_use_as_albedo = true
	_line_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_line_mat_top = _line_mat.duplicate()
	_line_mat_top.no_depth_test = true
	_line_mat_top.render_priority = 10
	_fill_mat = _line_mat.duplicate()
	_fill_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_fill_mat.render_priority = 5
	_ghost_mat = StandardMaterial3D.new()
	_ghost_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ghost_mat.albedo_color = Color(CYAN, 0.18)
	_ghost_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS
	_ghost_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_bad_mat = _ghost_mat.duplicate()
	_bad_mat.albedo_color = Color(RED, 0.22)
	var osh: Shader = load("res://app/shaders/outline.gdshader")
	_ol_sel = ShaderMaterial.new()
	_ol_sel.shader = osh
	_ol_sel.set_shader_parameter("color", PINK)
	_ol_sel.set_shader_parameter("width", 2.0)
	_ol_hov = ShaderMaterial.new()
	_ol_hov.shader = osh
	_ol_hov.set_shader_parameter("color", Color(1, 1, 1, 0.35))
	_ol_hov.set_shader_parameter("width", 1.5)
	# Selection reads from any angle: outline rim plus a see-through tint (select_fill).
	var fsh: Shader = load("res://app/shaders/select_fill.gdshader")
	_ol_sel.set_shader_parameter("width", 3.0)
	_ol_sel.next_pass = _mk_fill(fsh, Color(PINK, 0.16), 0.5)
	_ol_sel2 = ShaderMaterial.new()
	_ol_sel2.shader = osh
	_ol_sel2.set_shader_parameter("color", Color(PINK, 0.85))
	_ol_sel2.set_shader_parameter("width", 2.0)
	_ol_sel2.next_pass = _mk_fill(fsh, Color(PINK, 0.09), 0.35)
	## Hover is a hint, not a selection: a faint thin rim, no fill (in an open area it is often a whole building).
	_ol_hov.set_shader_parameter("color", Color(1, 1, 1, 0.22))
	_ol_hov.set_shader_parameter("width", 1.0)
	_ol_ghost = ShaderMaterial.new()
	_ol_ghost.shader = osh
	_ol_ghost.set_shader_parameter("color", Color(CYAN, 0.7))
	_ol_ghost.set_shader_parameter("width", 1.0)
	_ol_refuse = ShaderMaterial.new()
	_ol_refuse.shader = osh
	_ol_refuse.set_shader_parameter("color", Color("#ff4757", 0.85))
	_ol_refuse.set_shader_parameter("width", 2.0)
	_lines_rooms = _mk_lines(_line_mat)
	_fill_sel = _mk_lines(_fill_mat)
	_lines_sel = _mk_lines(_line_mat_top)
	_lines_door = _mk_lines(_line_mat)
	_door_arrow = MeshInstance3D.new()
	_door_arrow.mesh = ImmediateMesh.new()
	var am := _fill_mat.duplicate() as StandardMaterial3D
	am.render_priority = 4
	_door_arrow.material_override = am
	_door_arrow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	world_root.add_child(_door_arrow)
	_door_label = Label3D.new()
	_door_label.text = "Front door"
	_door_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_door_label.fixed_size = true
	_door_label.pixel_size = 0.0011
	_door_label.font_size = 12
	_door_label.outline_size = 2
	_door_label.modulate = UITheme.ACCENT
	_door_label.outline_modulate = Color("040508")
	_door_label.no_depth_test = true
	_door_label.render_priority = 20
	_door_label.visible = false
	var f := load("res://fonts/InterVariable.ttf") as Font
	if f:
		_door_label.font = f
	world_root.add_child(_door_label)
	_ghosts = Node3D.new()
	world_root.add_child(_ghosts)
	_wall_ghosts = Node3D.new()
	world_root.add_child(_wall_ghosts)
	_build_gizmo()
	_update_cam()


func _mk_lines(mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = ImmediateMesh.new()
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	world_root.add_child(mi)
	return mi


func _snap_m() -> float:
	var s = ed.get("snap_step") if ed else null
	return float(s) if s != null and float(s) > 0.0 else 0.25


func _snap_deg() -> float:
	var s = ed.get("snap_deg") if ed else null
	return float(s) if s != null and float(s) > 0.0 else 15.0


# ---------------------------------------------------------------- camera
func _update_cam() -> void:
	pitch = clampf(pitch, -1.55, 1.2)
	dist = clampf(dist, 0.6, 400.0)
	var dir := Vector3(cos(pitch) * sin(yaw), -sin(pitch), cos(pitch) * cos(yaw))
	cam.look_at_from_position(target + dir * dist, target, Vector3.UP if absf(pitch) < 1.54 else Vector3.FORWARD)
	# key light: from the camera's upper left
	var fwd := -cam.transform.basis.z
	var flat := Vector3(fwd.x, 0, fwd.z)
	if flat.length() < 1e-3:
		flat = Vector3(0, 0, -1)
	flat = flat.normalized().rotated(Vector3.UP, 0.55)
	var ldir := (flat + Vector3(0, -0.9, 0)).normalized()
	_key.transform = Transform3D(Basis.looking_at(ldir, Vector3.UP if absf(ldir.y) < 0.99 else Vector3.FORWARD), Vector3.ZERO)
	if _grid_mat:
		_grid_mat.set_shader_parameter("fade_far", clampf(dist * 2.4, 25.0, 250.0))
	_cut_timer = 0.08
	overlay.queue_redraw()


func to_world(p: Vector3) -> Vector3:
	return world_root.transform * p


func to_interior(w: Vector3) -> Vector3:
	return world_root.transform.affine_inverse() * w


func _set_from_cam(cpos: Vector3, tgt: Vector3) -> void:
	var d := cpos - tgt
	dist = maxf(0.01, d.length())
	var dir := d / dist
	pitch = -asin(clampf(dir.y, -1.0, 1.0))
	yaw = atan2(dir.x, dir.z)
	target = tgt


func fly_to(t: Vector3, d: float, dir := Vector3.ZERO, instant := false) -> void:
	var to_yaw := yaw
	var to_pitch := pitch
	if dir != Vector3.ZERO:
		dir = dir.normalized()
		to_pitch = -asin(dir.y)
		to_yaw = atan2(dir.x, dir.z)
		# take the short way round
		while to_yaw - yaw > PI:
			to_yaw -= TAU
		while to_yaw - yaw < -PI:
			to_yaw += TAU
	if _fly:
		_fly.kill()
	if instant:
		target = t
		dist = d
		yaw = to_yaw
		pitch = to_pitch
		_update_cam()
		return
	_fly = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT).set_parallel()
	_fly.tween_property(self, "target", t, 0.45)
	_fly.tween_property(self, "dist", d, 0.45)
	_fly.tween_property(self, "yaw", to_yaw, 0.45)
	_fly.tween_property(self, "pitch", to_pitch, 0.45)
	_fly.tween_method(func(_v): _update_cam(), 0.0, 1.0, 0.45)


func focus(list: Array) -> void:
	var b := AABB()
	var any := false
	for i in list:
		var a := ed.box_of(i)
		b = a if not any else b.merge(a)
		any = true
	if not any:
		return
	fly_to(to_world(b.get_center()), maxf(2.5, b.size.length() / 2.0 * 2.6))


func frame_box(bb: Array, instant := false) -> void:
	var a := to_world(Vector3(bb[0][0], bb[0][1], bb[0][2]))
	var b := to_world(Vector3(bb[1][0], bb[1][1], bb[1][2]))
	fly_to((a + b) / 2.0, maxf(4.0, a.distance_to(b) / 2.0 * 1.6), Vector3(0.55, 0.75, 0.6), instant)


func frame(instant := false) -> void:
	var bb = ed.doc.rooms[ed.room_sel].bbox if ed.room_sel >= ed.doc.first and ed.room_sel < ed.doc.rooms.size() else ed.doc.interior_bounds()
	frame_box(bb, instant)


func snap_frame() -> void:
	frame(true)


func top_view() -> void:
	var c := target
	if ed.room_sel >= ed.doc.first and ed.room_sel >= 0:
		var r: Array = ed.doc.rooms[ed.room_sel].bbox
		c = to_world(Vector3((r[0][0] + r[1][0]) / 2, (r[0][1] + r[1][1]) / 2, (r[0][2] + r[1][2]) / 2))
	fly_to(c, 26.0, Vector3(0.001, 1, 0.02))


func frame_roof() -> void:
	var bb: Array = ed.doc.interior_bounds()
	var a := Vector3(bb[0][0], bb[0][1], bb[0][2])
	var b := Vector3(bb[1][0], bb[1][1], bb[1][2])
	var centre := Vector3((a.x + b.x) / 2.0, (a.y + b.y) / 2.0, b.z)
	fly_to(to_world(centre), maxf(8.0, a.distance_to(b) * 1.35), Vector3(0.25, 1.0, 0.35), true)


func camera_bookmark() -> Array:
	return [target.x, target.y, target.z, yaw, pitch, dist]


func restore_bookmark(state: Array) -> void:
	if state.size() != 6:
		return
	if _fly:
		_fly.kill()
	target = Vector3(state[0], state[1], state[2])
	yaw = float(state[3])
	pitch = float(state[4])
	dist = float(state[5])
	_update_cam()


func switch_floor(index: int) -> void:
	var previous := _floor_h
	ed.set_building_floor(index, outside)
	_floor_h = ed.floor_height(ed.doc.floor_z(ed.doc.first))
	_grid.position.y = _floor_h - 0.004
	if _fly:
		_fly.kill()
	target.y += _floor_h - previous
	_update_cam()
	refresh_all()


func set_outside(on: bool, reframe := true) -> void:
	outside = on
	if ed.doc.upper_floor_z() > 0:
		ed.set_building_floor(ed.active_floor, on)
	ed.update_cutaway(to_interior(cam.position), outside)
	if not reframe:
		return
	if on:
		if ed.doc.rooms.is_empty():
			return
		var r: Array = ed.doc.rooms[0].bbox
		var t := to_world(Vector3((r[0][0] + r[1][0]) / 2, (r[0][1] + r[1][1]) / 2, maxf(r[1][2], 4.0) / 2))
		var span := maxf(maxf(r[1][0] - r[0][0], r[1][1] - r[0][1]), 8.0)
		fly_to(t, span * 1.9, Vector3(0.35, 0.42, 1))
	else:
		frame()


## The outside view framed on the front door (first open of a building). Falls back to the whole building.
## The caller turns the Outside toggle on (this only moves the camera and the cutaway).
func preview_arrival() -> bool:
	var doorway = RoomBuild.find_doorway(ed.doc)
	if doorway == null:
		return false
	if _fly:
		_fly.kill()
	var outward := Vector3(doorway.normal[0], doorway.normal[1], 0).normalized()
	var threshold := Vector3(doorway.local[0], doorway.local[1], doorway.local[2])
	var eye := threshold + outward * 1.4 + Vector3(0, 0, 1.65)
	var look := threshold - outward + Vector3(0, 0, 1.65)
	_set_from_cam(to_world(eye), to_world(look))
	_update_cam()
	return true


func frame_front_door(instant := false) -> void:
	outside = true
	ed.update_cutaway(to_interior(cam.position), true)
	var dw = RoomBuild.find_doorway(ed.doc) if ed.doc.kind == "building" else null
	if dw == null or ed.doc.rooms.is_empty():
		set_outside(true)
		return
	var r: Array = ed.doc.rooms[0].bbox
	var span := maxf(maxf(r[1][0] - r[0][0], r[1][1] - r[0][1]), 8.0)
	var n := Vector3(dw.normal[0], dw.normal[1], 0).normalized()
	var yawr := deg_to_rad(dw.yaw)
	var along := Vector3(cos(yawr), sin(yawr), 0)
	var q := Vector3(dw.local[0], dw.local[1], _floor_h + minf(2.2, maxf(1.2, r[1][2] * 0.35)))
	var dir_i := (n + along * 0.42 + Vector3(0, 0, 0.5)).normalized()
	var dir_w := world_root.transform.basis * dir_i
	fly_to(to_world(q), clampf(span * 1.15, 9.0, 45.0), dir_w, instant)


func _process(dt: float) -> void:
	if ed == null:
		return
	if _cut_timer > 0:
		_cut_timer -= dt
		if _cut_timer <= 0:
			ed.update_cutaway(to_interior(cam.position), outside)
	if _hover_due and _drag.is_empty():
		_hover_due = false
		_do_hover()
	if _drag.get("type", "") == "fly":
		_fly_step(dt)
	if not _place.is_empty() and _place.mode == "drag" and Time.get_ticks_msec() - int(_place.seen) > 150:
		_end_place(false)
	if _empty_due:
		_empty_due = false
		_update_empty_hint()
	if _flash_text != "" and Time.get_ticks_msec() > _flash_until:
		_flash_text = ""
		overlay.queue_redraw()
	if _door_label and _door_shown:
		_door_label.visible = _door_label_wanted()
	_redraw_gizmo()


# ---------------------------------------------------------------- picking
func _ray(pos: Vector2) -> Array:
	var o := cam.project_ray_origin(pos)
	var d := cam.project_ray_normal(pos)
	return [o, d]


func placing_on_visible_roof() -> bool:
	return ed.doc.kind == "building" and outside and ed.show_roof and allow_roof_place


## The closest slot under the mouse: {slot, point (world), normal (world)} or {}.
## Selection favours props. Exterior placement respects occlusion by the displayed building.
func pick(pos: Vector2, structure := true, placing := false) -> Dictionary:
	var r := _ray(pos)
	var io := to_interior(r[0])
	var idir: Vector3 = (world_root.transform.basis.inverse() * r[1]).normalized()
	var cand := []
	var respect_structure := placing and placing_on_visible_roof()
	for i in ed.doc.n:
		if not ed.objs[i].visible or not ed.objs[i].get_meta("loaded", false) or ed.is_ghost(i):
			continue
		var st := ed.doc.state(i)
		if placing and not respect_structure and st.locked and Editor.is_roof(str(st.model)):
			continue
		var hit = ed.box_of(i).intersects_ray(io, idir)
		if hit != null:
			cand.append([io.distance_to(hit), i])
	cand.sort_custom(func(a, b): return a[0] < b[0])
	for locked in ([null] if respect_structure and structure else [false, true]):
		if locked and not structure:
			break
		var best := {}
		for c in cand:
			var i: int = c[1]
			if locked != null and ed.doc.state(i).locked != locked:
				continue
			if not best.is_empty() and c[0] > best.d:
				break
			var h := _exact(i, r[0], r[1])
			if not h.is_empty() and (best.is_empty() or h.d < best.d):
				best = h
				best["slot"] = i
		if not best.is_empty():
			return best
	return {}


func _exact(i: int, o: Vector3, d: Vector3) -> Dictionary:
	var best := {}
	for mi in ed.objs[i].find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null or not mi.is_visible_in_tree():
			continue
		var inv: Transform3D = mi.global_transform.affine_inverse()
		var lo := inv * o
		var ld := (inv.basis * d).normalized()
		var tm := ed.models.tri(mi.mesh)
		if tm == null:
			continue
		var h: Dictionary = tm.intersect_ray(lo, ld) if tm.has_method("intersect_ray") else {}
		if h.is_empty():
			continue
		var wp: Vector3 = mi.global_transform * h.position
		if wp.y > (ed.floor_height(0.0) + ed.cut if ed.cut < 8.0 else 1e6) + 1e-3:
			continue
		var dd := o.distance_to(wp)
		if best.is_empty() or dd < best.d:
			best = {"d": dd, "point": wp, "normal": (mi.global_transform.basis.inverse().transposed() * h.normal).normalized()}
	return best


## Where on the floor or a surface the mouse points (interior space).
func surface_at(pos: Vector2) -> Variant:
	return _surface_point(pos, pick(pos, true, true))


func _roof_support(hit: Dictionary) -> bool:
	if not placing_on_visible_roof() or hit.is_empty() or hit.normal.y <= 0.6:
		return false
	var st := ed.doc.state(int(hit.slot))
	return st.locked and Editor.is_roof(str(st.model))


func _surface_point(pos: Vector2, h: Dictionary) -> Variant:
	if not h.is_empty():
		var p := to_interior(h.point)
		var fz := ed.floor_height(0.0)
		if _roof_support(h):
			return p
		# Use the floor under wall tops and other elevated structural pieces.
		if h.normal.y > 0.6 and ed.doc.state(int(h.slot)).locked and p.z > fz + 0.3:
			var on_floor = _plane_hit(pos, fz)
			return on_floor if on_floor != null else p
		if h.normal.y > 0.6:
			return p
		var rm := ed.doc.room_at(p.x, p.y)
		p.z = ed.floor_height(ed.doc.floor_z(rm if rm >= 0 else ed.doc.first))
		return p
	var r := _ray(pos)
	var w = Plane(Vector3.UP, _floor_h).intersects_ray(r[0], r[1])
	return to_interior(w) if w != null else null


## Exact upward-facing mesh hits used by Plan placement. The current prop visibility rules still apply.
func overhead_supports(at: Vector3) -> Array:
	var results := []
	for i in ed.doc.n:
		var obj := ed.objs[i]
		if not obj.visible or not ed.on_active_floor(i) or not obj.get_meta("loaded", false) or ed.doc.state(i).locked:
			continue
		var box := ed.box_of(i)
		if at.x < box.position.x or at.x > box.end.x or at.y < box.position.y or at.y > box.end.y:
			continue
		var from := to_world(Vector3(at.x, at.y, box.end.z + 0.1))
		var hit := _exact(i, from, Vector3.DOWN)
		if hit.is_empty() or hit.normal.y <= 0.6:
			continue
		var z := to_interior(hit.point).z
		if z > at.z + 0.03:
			results.append({"z": z, "label": ed.display_name(i)})
	results.sort_custom(func(a, b): return a.z > b.z)
	return results


func _plane_hit(pos: Vector2, z: float) -> Variant:
	var r := _ray(pos)
	var w = Plane(Vector3.UP, z).intersects_ray(r[0], r[1])   # interior z = world y
	return to_interior(w) if w != null else null


## Mouse ray against any plane (interior space).
func _ray_plane(pos: Vector2, origin: Vector3, n: Vector3) -> Variant:
	var r := _ray(pos)
	var ro := to_interior(r[0])
	var rd: Vector3 = (world_root.transform.basis.inverse() * r[1]).normalized()
	var den := n.dot(rd)
	if absf(den) < 1e-5:
		return null
	var t := n.dot(origin - ro) / den
	if t < 0:
		return null
	return ro + rd * t


func _sp(p: Vector3) -> Vector2:
	return cam.unproject_position(to_world(p))


func _behind(p: Vector3) -> bool:
	return cam.is_position_behind(to_world(p))


# ---------------------------------------------------------------- input
func _input(e: InputEvent) -> void:
	if ed == null or not is_visible_in_tree():
		return
	if e is InputEventKey:
		var k := e as InputEventKey
		if _drag.get("type", "") == "fly" and (k.physical_keycode in FLY_KEYS or k.keycode in FLY_KEYS):
			get_viewport().set_input_as_handled()      # read in _fly_step; keeps W/E from switching gizmo
			return
		if k.keycode == KEY_ALT and not _place.is_empty():
			_free_placement = k.pressed
			if _place.get("visible", false):
				_update_place(_placement_cursor)
		if not _place.is_empty() and k.pressed and not k.echo:
			if k.keycode == KEY_R:
				_place.yaw = float(_place.yaw) + (-PI / 2.0 if k.shift_pressed else PI / 2.0)
				if _place.has("aligned_yaw"):
					_update_place(_placement_cursor)
				else:
					_update_place_node()
				get_viewport().set_input_as_handled()
			elif k.keycode == KEY_ESCAPE and _place.mode == "click":
				_end_place(false)
				get_viewport().set_input_as_handled()
	elif e is InputEventMouseButton and not _place.is_empty() and _place.get("visible", false):
		var mb := e as InputEventMouseButton
		if mb.pressed and (mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN):
			var stp := deg_to_rad(1.0 if _free_placement else _snap_deg())
			_place.yaw = float(_place.yaw) + (stp if mb.button_index == MOUSE_BUTTON_WHEEL_UP else -stp)
			if _place.has("aligned_yaw"):
				_update_place(_placement_cursor)
			else:
				_update_place_node()
			get_viewport().set_input_as_handled()


func _input_3d(e: InputEvent) -> void:
	if e is InputEventMouseButton:
		var mb := e as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			if mb.pressed:
				var zin := mb.button_index == MOUSE_BUTTON_WHEEL_UP
				if _drag.get("type", "") == "fly":
					fly_speed = clampf(fly_speed * (1.25 if zin else 0.8), 0.5, 60.0)
					_flash("Fly speed %.1f m/s" % fly_speed)
				elif _drag.get("type", "") == "slide":
					if not _drag.moving:
						_drag.moving = true
						ed.begin("Move")
						if _drag.clone:
							_clone_for_drag()
						for i in _drag.from:
							ed.dragging[i] = true
					_drag["vert"] = true
					var eff := _effective_move_mode(mb.shift_pressed, mb.ctrl_pressed)
					var step_z := 0.01 if eff == "precision" else (_snap_m() if eff == "grid" else 0.1)
					_drag["z_delta"] = float(_drag.get("z_delta", 0.0)) + (step_z if zin else -step_z)
					var dz: float = float(_drag["z_delta"])
					for i in _drag.from:
						var o: Vector3 = _drag.from[i]
						ed.objs[i].position.z = o.z + dz
					var prim := int(_drag.slot)
					var cur_z: float = ed.objs[prim].position.z if prim >= 0 and prim < ed.objs.size() else dz
					hover_tip.emit("Z: %.2f m (%+.2f m)" % [cur_z, dz], mb.position)
					_redraw_sel()
					overlay.queue_redraw()
					ed.slots_changed.emit([])
				else:
					_zoom_at(mb.position, 0.85 if zin else 1.0 / 0.85)
			container.accept_event()
			return
		if mb.pressed:
			container.grab_focus()
			_down(mb)
		else:
			_up(mb)
		container.accept_event()
	elif e is InputEventMouseMotion:
		_move(e as InputEventMouseMotion)


func _zoom_at(pos: Vector2, f: float) -> void:
	if _fly:
		_fly.kill()
	var p = null
	var h := pick(pos)
	if not h.is_empty():
		p = h.point
	else:
		var r := _ray(pos)
		p = Plane(Vector3.UP, _floor_h).intersects_ray(r[0], r[1])
		if p != null and (p as Vector3).distance_to(cam.position) > dist * 6.0:
			p = null
	var cpos := cam.position
	var ray: Vector3 = _ray(pos)[1]
	var zin := f < 1.0
	# how far the thing under the mouse is: steps are big far away, fine close up
	var hd: float = (p as Vector3).distance_to(cpos) if p != null else dist
	var step := clampf(hd * 0.18, 0.3, 25.0)
	if zin and (p == null or hd - step < 0.8 or dist * f < 1.0):
		# nothing close to stop at: travel on along the mouse ray, through walls, no limit;
		# the orbit point travels along, so turning still feels right
		_set_from_cam(cpos + ray * step, target + ray * step)
		_update_cam()
		return
	if not zin and p == null:
		_set_from_cam(cpos - ray * step, target - ray * step)
		_update_cam()
		return
	var nd := dist * f
	if nd > 400.0:
		return
	var c2: Vector3 = p + (cpos - p) * f
	var t2: Vector3 = p + (target - p) * f
	_set_from_cam(c2, t2)
	_update_cam()


func _flash(t: String, ms := 1400) -> void:
	_flash_text = t
	_flash_until = Time.get_ticks_msec() + ms
	overlay.queue_redraw()


func _down(mb: InputEventMouseButton) -> void:
	var pos := mb.position
	if _fly:
		_fly.kill()
	if sampling_prop and mb.button_index == MOUSE_BUTTON_LEFT:
		var slot := int(pick(pos, false).get("slot", -1))
		if slot >= 0:
			var prop := ed.doc.state(slot)
			begin_place_ghost(prop.model, ed.yaw_of(slot), Vector2(prop.scale[0], prop.scale[1]), true)
			_update_place(container.get_local_mouse_position())
		return
	if sampling_prop and mb.button_index == MOUSE_BUTTON_RIGHT:
		set_eyedropper(false)
		return
	# the orientation widget
	if mb.button_index == MOUSE_BUTTON_LEFT:
		var ax := _axw_hit(pos)
		if ax >= 0:
			_view_along(ax)
			return
	# click-to-place
	if not _place.is_empty() and _place.mode == "click":
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_update_place(pos)
			var placed := _commit_place()
			# one click = one prop, unless Keep placing is on or Shift is held; a missed click
			# keeps a library placement armed so you can try again
			if placed and not (mb.shift_pressed or ed.keep_placing):
				_end_place(true)
			elif not placed and not (_place.get("repeat", false) or ed.keep_placing):
				_end_place(false)
			return
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			_end_place(false)
			return
	if mb.double_click and mb.button_index == MOUSE_BUTTON_LEFT and not mb.alt_pressed and not (wall_tool and wall_tool.active):
		var h := pick(pos)
		if not h.is_empty():
			ed.select([h.slot])
			focus([h.slot])
		return
	if wall_tool and wall_tool.active:
		if mb.button_index == MOUSE_BUTTON_LEFT:
			var p = _plane_hit(pos, wall_tool.z)
			if p != null:
				wall_tool.update_hover(Vector2(p.x, p.y), mb.shift_pressed, mb.ctrl_pressed)
				if wall_tool.cursor_info.has("point"):
					if mb.double_click and wall_tool.points.size() >= 1:
						var pt: Vector2 = wall_tool.cursor_info.point
						if wall_tool.points[-1].distance_to(pt) >= 0.25:
							wall_tool.add_point(pt)
						finish_wall_tool()
					else:
						wall_tool.add_point(wall_tool.cursor_info.point)
						wall_tool.update_hover(wall_tool.cursor_info.point, mb.shift_pressed, mb.ctrl_pressed)
				refresh_wall_ghost()
			return
		elif mb.button_index == MOUSE_BUTTON_RIGHT:
			if not wall_tool.pop_point():
				wall_tool.cancel()
			refresh_wall_ghost()
			return
	if mb.button_index == MOUSE_BUTTON_MIDDLE:
		if mb.shift_pressed or mb.ctrl_pressed:
			_drag = {"type": "pan", "last": pos}
		else:
			_drag = {"type": "orbit", "last": pos, "pivot": _orbit_pivot(pos)}
		return
	if mb.button_index == MOUSE_BUTTON_RIGHT:
		_drag = {"type": "fly", "last": pos, "x0": pos}
		return
	if mb.button_index == MOUSE_BUTTON_LEFT and not mb.alt_pressed and ext_click_cb.is_valid():
		if ext_click_cb.call(pos, mb):
			return
	if mb.button_index != MOUSE_BUTTON_LEFT:
		return
	# the gizmo first: anything within G_PRESS_PX grabs it (never orbits) — but a click on
	# a prop's own mesh beats the gizmo's slack: over a prop only a handle tight enough to
	# hover-highlight grabs, so a middle-grab on a small prop moves the prop, not the axis
	var gh := _gizmo_hit(pos, G_PRESS_PX)
	if gh >= 0:
		var grab := gh
		var under := pick(pos, false)
		if not under.is_empty() and ed.doc.movable(int(under.slot)):
			grab = _gizmo_hit(pos, G_HOVER_PX)
		if grab >= 0:
			_start_gizmo(grab, pos)
			return
	var add := mb.shift_pressed or mb.ctrl_pressed
	var hit := pick(pos, false)
	if mb.alt_pressed and (hit.is_empty() or not ed.doc.movable(hit.slot)):
		_drag = {"type": "orbit", "last": pos, "pivot": _orbit_pivot(pos)}
		return
	if not hit.is_empty() and ed.doc.movable(hit.slot) and not ed.is_user_locked(hit.slot) and not ed.is_map_protected(hit.slot):
		var was := ed.is_sel(hit.slot)
		if not was:
			ed.select_slot_or_group(hit.slot, "add" if add else "set", mb.alt_pressed)
		var z := to_interior(hit.point).z
		var from := {}
		for i in ed.movable_sel():
			from[i] = ed.objs[i].position
		var is_hang := ed.mounting_style(str(ed.doc.state(hit.slot).model)) == "hang"
		_drag = {"type": "slide", "x0": pos, "last_pos": pos, "slot": hit.slot, "toggle": add and was, "z": z,
				"start": _plane_hit(pos, z), "from": from, "moving": false, "clone": mb.alt_pressed,
				"hang": is_hang, "yaw": ed.yaw_of(hit.slot), "vert": Input.is_key_pressed(KEY_V), "z_delta": 0.0}
		return
	if hit.is_empty():
		hit = pick(pos)          # structure (walls, floor): select on click, box-select on drag
	_drag = {"type": "click", "x0": pos, "hit": hit, "add": add}


func _orbit_pivot(pos: Vector2) -> Vector3:
	var list := ed.movable_sel() if ed else []
	if not list.is_empty():
		return to_world(ed.centre(list))
	var h := pick(pos)
	if not h.is_empty():
		return h.point
	return target


func _move(mm: InputEventMouseMotion) -> void:
	var pos := mm.position
	_hover_pos = pos
	if _drag.is_empty():
		var ah := _axw_hit(pos)
		if ah != _axw_hover:
			_axw_hover = ah
			overlay.queue_redraw()
		if wall_tool and wall_tool.active:
			var p = _plane_hit(pos, wall_tool.z)
			if p != null:
				wall_tool.update_hover(Vector2(p.x, p.y), mm.shift_pressed, mm.ctrl_pressed)
				refresh_wall_ghost()
			return
		_gizmo_axis = _gizmo_hit(pos, G_HOVER_PX)
		if ext_move_cb.is_valid() and ext_move_cb.call(pos, mm):
			return
		if not _place.is_empty() and _place.mode == "click":
			_update_place(pos)
		_hover_due = true
		return
	match _drag.type:
		"pan":
			var d: Vector2 = pos - _drag.last
			_drag.last = pos
			var k := dist * 0.0016
			target += (-cam.global_transform.basis.x * d.x + cam.global_transform.basis.y * d.y) * k
			_update_cam()
		"click":
			if pos.distance_to(_drag.x0) > 4:
				_drag = {"type": "marquee", "x0": _drag.x0, "add": _drag.add}
				_marquee = Rect2(_drag.x0, Vector2.ZERO).expand(pos)
				overlay.queue_redraw()
		"orbit":
			var d: Vector2 = pos - _drag.last
			_drag.last = pos
			_orbit(d, _drag.pivot)
		"fly":
			var d: Vector2 = pos - _drag.last
			_drag.last = pos
			# a nudge under 4 px counts as a click, not a look: the menu opens on release
			if not _drag.get("looked", false) and pos.distance_to(_drag.x0) > 4.0:
				_drag["looked"] = true
			if _drag.get("looked", false) and d != Vector2.ZERO:
				var cpos := cam.position
				yaw -= d.x * 0.0045
				pitch = clampf(pitch - d.y * 0.0045, -1.55, 1.2)
				var dir := Vector3(cos(pitch) * sin(yaw), -sin(pitch), cos(pitch) * cos(yaw))
				target = cpos - dir * dist
				_update_cam()
		"marquee":
			_marquee = Rect2(_drag.x0, Vector2.ZERO).expand(pos)
			overlay.queue_redraw()
		"slide":
			if not _drag.moving and pos.distance_to(_drag.x0) < 4:
				return
			if not _drag.moving:
				_drag.moving = true
				ed.begin("Move")
				if _drag.clone:
					_clone_for_drag()
				for i in _drag.from:
					ed.dragging[i] = true
				# edge snapping: the group's box where the drag began, and what it can snap to
				_drag["snap_box0"] = ed.group_box(_drag.from.keys())
				_drag["snap_targets"] = ed.snap_targets(_drag.from.keys())
				_drag["outlines_before"] = _ext_outlines.duplicate()
			var eff := _effective_move_mode(mm.shift_pressed, mm.ctrl_pressed)
			var vert_on: bool = _drag.get("vert", false) or Input.is_key_pressed(KEY_V)
			if vert_on:
				var sens := 0.004 if eff == "precision" else 0.02
				var dy_px: float = pos.y - float(_drag.get("last_pos", pos).y)
				_drag["last_pos"] = pos
				_drag["z_delta"] = float(_drag.get("z_delta", 0.0)) - dy_px * sens
				var dz: float = float(_drag["z_delta"])
				var o0: Vector3 = _drag.from.get(_drag.slot, _drag.from.values()[0])
				if eff == "grid":
					dz = snappedf(o0.z + dz, _snap_m()) - o0.z
				elif eff == "precision":
					dz = snappedf(o0.z + dz, 0.01) - o0.z
				var zsnap := _edge_snap(Vector3(0, 0, dz), Vector3(0, 0, 1), eff, mm.alt_pressed)
				dz += zsnap.shift.z
				for i in _drag.from:
					var o: Vector3 = _drag.from[i]
					ed.objs[i].position = Vector3(o.x, o.y, o.z + dz)
				hover_tip.emit("Z: %.2f m (%+.2f m)%s" % [o0.z + dz, dz, _snap_note(zsnap)], pos)
				_redraw_sel()
				overlay.queue_redraw()
				ed.slots_changed.emit([])
				return
			_drag["last_pos"] = pos
			if _drag.get("hang", false) and not mm.alt_pressed and _drag.start != null:
				var yr := deg_to_rad(float(_drag.get("yaw", 0.0)))
				var wn := Vector3(sin(yr), -cos(yr), 0.0).normalized()
				var sp: Vector3 = _drag.start
				var wp = _ray_plane(pos, Vector3(sp.x, sp.y, _drag.from.get(_drag.slot, _drag.from.values()[0]).z), wn)
				if wp == null:
					return
				var o0: Vector3 = _drag.from.get(_drag.slot, _drag.from.values()[0])
				var dlt: Vector3 = wp - Vector3(sp.x, sp.y, o0.z)
				if eff == "precision":
					dlt *= 0.2
					dlt = Vector3(snappedf(dlt.x, 0.01), snappedf(dlt.y, 0.01), snappedf(dlt.z, 0.01))
				elif eff == "grid":
					var s := _snap_m()
					dlt = Vector3(snappedf(o0.x + dlt.x, s) - o0.x, snappedf(o0.y + dlt.y, s) - o0.y, snappedf(o0.z + dlt.z, s) - o0.z)
				for i in _drag.from:
					var o: Vector3 = _drag.from[i]
					ed.objs[i].position = o + dlt
				hover_tip.emit("Wall Δ %.2f, %.2f, %.2f m" % [dlt.x, dlt.y, dlt.z], pos)
				_redraw_sel()
				ed.slots_changed.emit([])
				return
			var p = _plane_hit(pos, _drag.z)
			if p == null or _drag.start == null:
				return
			var dx: float = p.x - _drag.start.x
			var dy: float = p.y - _drag.start.y
			var o_lead: Vector3 = _drag.from.get(_drag.slot, _drag.from.values()[0])
			if eff == "precision":
				dx = snappedf(dx * 0.2, 0.01)
				dy = snappedf(dy * 0.2, 0.01)
				hover_tip.emit("Δ %+.2f, %+.2f m" % [dx, dy], pos)
			elif eff == "grid":
				var s := _snap_m()
				dx = snappedf(o_lead.x + dx, s) - o_lead.x
				dy = snappedf(o_lead.y + dy, s) - o_lead.y
			var xysnap := _edge_snap(Vector3(dx, dy, 0), Vector3(1, 1, 0), eff, mm.alt_pressed)
			dx += xysnap.shift.x
			dy += xysnap.shift.y
			if not xysnap.hits.is_empty():
				hover_tip.emit(_snap_note(xysnap).trim_prefix(" · "), pos)
			elif eff != "precision":
				hover_tip.emit("", pos)
			for i in _drag.from:
				var o: Vector3 = _drag.from[i]
				ed.objs[i].position = Vector3(o.x + dx, o.y + dy, o.z)
			_redraw_sel()
			ed.slots_changed.emit([])
		"gizmo":
			_drag_gizmo(pos, mm.ctrl_pressed)


## Edge snapping for a drag: the extra shift that lands the moved group flush with or in line with a
## neighbour. Off with Alt or Shift (precision) or when Editor.edge_snap is off. Outlines what it met.
func _edge_snap(delta: Vector3, axes: Vector3, eff: String, alt: bool) -> Dictionary:
	var none := {"shift": Vector3.ZERO, "hits": [], "axes": []}
	if not ed.edge_snap or alt or eff == "precision" or not _drag.has("snap_box0"):
		_show_snap_hits([])
		return none
	var box: AABB = _drag.snap_box0
	box.position += delta
	var res := ed.edge_snap_shift(box, _drag.get("snap_targets", []), axes)
	_show_snap_hits(res.hits)
	return res


func _show_snap_hits(hits: Array) -> void:
	var key := str(hits)
	if str(_drag.get("snap_shown", "[]")) == key:
		return
	_drag["snap_shown"] = key
	var modes: Dictionary = (_drag.get("outlines_before", {}) as Dictionary).duplicate()
	for k in hits:
		modes[int(k)] = "ghost"
	_drag["snap_outlined"] = true
	set_ext_outlines(modes)


func _snap_note(res: Dictionary) -> String:
	if res.hits.is_empty():
		return ""
	var names := {}
	for k in res.hits:
		names[ed.display_name(int(k))] = true
	return " · Snapped to %s · Alt: free" % ", ".join(names.keys())


## Turn the camera around a pivot (world) without re-centring the view.
func _orbit(d: Vector2, piv: Vector3) -> void:
	var cpos := cam.position
	var right := cam.global_transform.basis.x
	var ry := Basis(Vector3.UP, -d.x * 0.006)
	var rp := Basis(right, -d.y * 0.006)
	var c2 := piv + ry * rp * (cpos - piv)
	var t2 := piv + ry * rp * (target - piv)
	var dir := (c2 - t2).normalized()
	var np := -asin(clampf(dir.y, -1.0, 1.0))
	if np < -1.55 or np > 1.2:
		c2 = piv + ry * (cpos - piv)
		t2 = piv + ry * (target - piv)
	_set_from_cam(c2, t2)
	_update_cam()


func _fly_step(dt: float) -> void:
	var v := Vector3.ZERO
	var b := cam.global_transform.basis
	if Input.is_physical_key_pressed(KEY_W):
		v -= b.z
	if Input.is_physical_key_pressed(KEY_S):
		v += b.z
	if Input.is_physical_key_pressed(KEY_A):
		v -= b.x
	if Input.is_physical_key_pressed(KEY_D):
		v += b.x
	if Input.is_physical_key_pressed(KEY_E):
		v += Vector3.UP
	if Input.is_physical_key_pressed(KEY_Q):
		v -= Vector3.UP
	if v == Vector3.ZERO:
		return
	_drag["looked"] = true
	var sp := fly_speed * (3.0 if Input.is_key_pressed(KEY_SHIFT) else 1.0)
	target += v.normalized() * sp * dt
	_update_cam()


func _up(mb: InputEventMouseButton) -> void:
	var d := _drag
	_drag = {}
	if d.is_empty():
		return
	match d.type:
		"marquee":
			var r := Rect2(d.x0, Vector2.ZERO).expand(mb.position)
			_marquee = Rect2()
			overlay.queue_redraw()
			ed.select(_in_rect(r), "add" if d.add else "set")
		"slide":
			hover_tip.emit("", Vector2.ZERO)
			overlay.queue_redraw()
			if d.has("snap_outlined"):
				set_ext_outlines(d.get("outlines_before", {}))
			if d.moving:
				ed.dragging.clear()
				ed.commit_nodes(d.from.keys())
				ed.select(d.from.keys() if d.clone else ed.sel.duplicate())
			elif d.toggle:
				ed.select([d.slot], "remove")
			elif not (mb.shift_pressed or mb.ctrl_pressed) and ed.sel.size() > 1:
				ed.select([d.slot])
		"click":
			if d.hit.is_empty():
				if not d.add:
					ed.select([])
			else:
				ed.select_slot_or_group(d.hit.slot, "toggle" if d.add else "set", mb.alt_pressed)
		"gizmo":
			hover_tip.emit("", Vector2.ZERO)
			if d.moving:
				ed.dragging.clear()
				ed.commit_nodes(d.from.keys())
				ed.select(ed.sel.duplicate())
		"fly":
			# a right-click that never looked around opens the prop / empty-space menu
			if not d.get("looked", false) and mb.position.distance_to(d.x0) < 4.0:
				var slot := int(pick(mb.position, false).get("slot", -1))
				context_requested.emit(mb.position, slot)


## Box select: the same rule as the plan: movable, shown, below the cut, wholly inside the box.
func _in_rect(r: Rect2) -> Array:
	var hits := []
	for i in ed.doc.n:
		if not ed.objs[i].visible or not ed.doc.movable(i) or ed.is_ghost(i) or ed.is_user_locked(i):
			continue
		var f := ed.footprint(i)
		if f.z0 > ed.cut:
			continue
		var b := ed.box_of(i)
		var inside := true
		for k in 8:
			var c := b.get_endpoint(k)
			if _behind(c) or not r.has_point(_sp(c)):
				inside = false
				break
		if inside:
			hits.append(i)
	return hits


## Alt+drag: copy the selection into spare slots where it stands, then drag the copies.
func _clone_for_drag() -> void:
	var used := {}
	var from := {}
	var lead := -1
	for i in _drag.from:
		var g := ed.objs[i]
		var p := [g.position.x, g.position.y, g.position.z]
		var j := ed.take_spare(p, used)
		if j < 0:
			break
		used[j] = true
		var sc := g.transform.basis.get_scale()
		ed.doc.set_edit(j, {"model": ed.doc.state(i).model, "position": RoomDoc.round_arr(p),
				"rotation": RoomDoc.to_stored_q(g.transform.basis.get_rotation_quaternion()), "scale": [sc.x, sc.z], "hidden": false})
		ed.refresh(j)
		from[j] = ed.objs[j].position
		if i == _drag.slot:
			lead = j
	if from.is_empty():
		ed.toast.emit("No spare slots left to copy into. Delete props you don't need to free slots.", "warn", 5000, false)
		_drag.clone = false
		return
	_drag.from = from
	_drag.slot = lead if lead >= 0 else from.keys()[0]
	ed.select(from.keys())
	_flash("Copying %d" % from.size())


func _do_hover() -> void:
	var h := pick(_hover_pos)
	if not h.is_empty():
		_cursor = to_interior(h.point)
	else:
		_cursor = _plane_hit(_hover_pos, _floor_h)
	overlay.queue_redraw()
	var i: int = h.get("slot", -1)
	if i >= 0 and ed.is_sel(i):
		i = -1
	if i != _hover:
		_hover = i
		_apply_outlines()
	if i >= 0:
		var st := ed.doc.state(i)
		var how := "Click to select · Ctrl+click to add · drag to move"
		if ed.is_user_locked(i):
			how = "Locked: unlock it in the props list to move it"
		elif st.locked:
			how = "Click to select this wall · Ctrl+click to add more" if _is_wall_slot(i) else "Part of the building"
		hover_tip.emit("%s\n%s" % [ed.display_name(i) if ed.has_method("display_name") else ed.doc.label_of(st.model), how], _hover_pos)
	else:
		hover_tip.emit("", Vector2.ZERO)


func _on_mouse_exit() -> void:
	if not _drag.is_empty():
		return
	_cursor = null
	_axw_hover = -1
	_gizmo_axis = -1
	if _hover >= 0:
		_hover = -1
		_apply_outlines()
	hover_tip.emit("", Vector2.ZERO)
	if not _place.is_empty() and _place.mode == "click" and _place.node:
		_place.node.visible = false
		_place["visible"] = false
	overlay.queue_redraw()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_free_placement = false
	if what == NOTIFICATION_EXIT_TREE:
		reset_interaction()
	elif what == NOTIFICATION_VISIBILITY_CHANGED and not is_visible_in_tree():
		reset_interaction()         # a mid-drag 3D<->Plan flip: the mouse-up never arrives here
	elif what == NOTIFICATION_MOUSE_EXIT:
		_on_mouse_exit()
	elif what == NOTIFICATION_DRAG_BEGIN and _drop_catch:
		_drop_catch.mouse_filter = Control.MOUSE_FILTER_STOP
	elif what == NOTIFICATION_DRAG_END and _drop_catch:
		_drop_catch.mouse_filter = Control.MOUSE_FILTER_IGNORE
	elif what == NOTIFICATION_DRAG_END:
		if asset_drop_end_cb.is_valid():
			asset_drop_end_cb.call()
		if not _place.is_empty() and _place.mode == "drag":
			_end_place(false)


## Drop every half-finished interaction: an in-flight drag whose mouse-up the view never
## saw (the view was hidden or the mode flipped mid-drag), the marquee, hover highlights
## and any placement ghost. Called when the view is hidden or leaves the tree; safe to
## call any time (editor_ui may call it after swapping views too).
func reset_interaction() -> void:
	var d := _drag
	_drag = {}
	_marquee = Rect2()
	_gizmo_axis = -1
	_axw_hover = -1
	_hover = -1
	_cursor = null
	hover_tip.emit("", Vector2.ZERO)
	# a drag whose mouse-up never arrived: settle it where it stands, the way _up would
	if ed != null and d.get("moving", false) and d.has("from"):
		ed.dragging.clear()
		ed.commit_nodes(d.from.keys())
		ed.select(d.from.keys() if d.get("clone", false) else ed.sel.duplicate())
	if not _place.is_empty():
		_end_place(false)
	if ed != null:
		_apply_outlines()
	overlay.queue_redraw()


# ---------------------------------------------------------------- outlines
func _set_overlay(i: int, m: Material) -> void:
	for mi in ed.objs[i].find_children("*", "MeshInstance3D", true, false):
		if not mi.has_meta("no_outline"):
			(mi as MeshInstance3D).material_overlay = m


func _effective_move_mode(shift_held: bool, ctrl_held: bool) -> String:
	if shift_held:
		return "precision"
	if ctrl_held:
		return "normal" if move_mode == "grid" else "grid"
	return move_mode


func _is_wall_slot(i: int) -> bool:
	var m := str(ed.doc.state(i).model)
	return ed.doc.kind == "building" and (m.begins_with("kit_bld_wall") or m.begins_with("kit_bld_w2") or m.begins_with("kit_bld_w1") or m.begins_with("kit_bld_w05") or m.begins_with("kit_bld_w025") or m.begins_with("kit_bld_sk"))


func set_ext_outlines(slot_modes: Dictionary) -> void:
	_ext_outlines = slot_modes
	_apply_outlines()


func clear_ext_outlines() -> void:
	if _ext_outlines.is_empty():
		return
	_ext_outlines.clear()
	_apply_outlines()


func sync_exterior_slots() -> void:
	if ed == null or ed.doc == null:
		return
	while ed.objs.size() < ed.doc.slots.size():
		var idx := ed.objs.size()
		var g := Node3D.new()
		g.name = "slot_%d" % idx
		g.set_meta("slot", idx)
		ed.root.add_child(g)
		ed.objs.append(g)


func _mk_fill(sh: Shader, c: Color, rim: float) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = sh
	m.set_shader_parameter("color", c)
	m.set_shader_parameter("rim", rim)
	m.render_priority = 20
	return m


func _apply_outlines() -> void:
	if ed == null:
		return
	var want := {}
	if ed.mode == "3d":
		var first := true
		for i in ed.sel:
			if i >= 0 and i < ed.objs.size():
				want[i] = _ol_sel if first or ed.sel.size() == 1 else _ol_sel2
				first = false
		var n_sel := 0
		for i in _ext_outlines:
			if str(_ext_outlines[i]) == "sel":
				n_sel += 1
		for i in _ext_outlines:
			var idx := int(i)
			if idx >= 0 and idx < ed.objs.size():
				var md := str(_ext_outlines[i])
				match md:
					"refuse":
						want[idx] = _ol_refuse
					"ghost":
						want[idx] = _ol_ghost
					"sel":
						want[idx] = _ol_sel
					"sel2":
						want[idx] = _ol_sel2
					_:
						want[idx] = _ol_hov
		if _hover >= 0 and _hover < ed.objs.size() and not want.has(_hover) and (not ed.doc.state(_hover).locked or _is_wall_slot(_hover)):
			want[_hover] = _ol_hov
	for i in _outlined:
		if not want.has(i):
			_set_overlay(i, null)
	for i in want:
		_set_overlay(i, want[i])
	_outlined = want


func _on_model_ready(model: String) -> void:
	if not _place.is_empty() and _place.get("box_only", false) and (
			_place.model == model or _place.get("members", []).any(func(member): return member.model == model)):
		_build_place_node()


# ---------------------------------------------------------------- gizmo
func _mk_gmat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = c
	m.no_depth_test = true
	m.render_priority = 120
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


func _gpart(id: int, mesh: Mesh, xf: Transform3D, c: Color) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.transform = xf
	mi.material_override = _mk_gmat(c)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_giz.add_child(mi)
	if not _giz_parts.has(id):
		_giz_parts[id] = []
	_giz_parts[id].append([mi, c])


func _build_gizmo() -> void:
	_giz = Node3D.new()
	_giz.name = "gizmo"
	_giz.visible = false
	vp.add_child(_giz)
	var to_axis := [Basis(Vector3(0, 0, 1), -PI / 2.0), Basis.IDENTITY, Basis(Vector3(1, 0, 0), PI / 2.0)]
	for a in 3:
		var shaft := CylinderMesh.new()
		shaft.top_radius = 0.032
		shaft.bottom_radius = 0.032
		shaft.height = 0.66
		shaft.radial_segments = 12
		shaft.rings = 1
		_gpart(a, shaft, Transform3D(to_axis[a], to_axis[a] * Vector3(0, 0.47, 0)), AX_COL[a])
		var cone := CylinderMesh.new()
		cone.top_radius = 0.0
		cone.bottom_radius = 0.09
		cone.height = 0.22
		cone.radial_segments = 16
		cone.rings = 1
		_gpart(a, cone, Transform3D(to_axis[a], to_axis[a] * Vector3(0, 0.89, 0)), AX_COL[a])
	# plane handles, coloured by the axis they're square to
	var q := QuadMesh.new()
	q.size = Vector2(0.18, 0.18)
	_gpart(4, q, Transform3D(Basis.IDENTITY, Vector3(0.32, 0.32, 0)), Color(AX_COL[2], 0.5))
	_gpart(5, q, Transform3D(Basis(Vector3(1, 0, 0), PI / 2.0), Vector3(0.32, 0, 0.32)), Color(AX_COL[1], 0.5))
	_gpart(6, q, Transform3D(Basis(Vector3(0, 1, 0), -PI / 2.0), Vector3(0, 0.32, 0.32)), Color(AX_COL[0], 0.5))
	var c := SphereMesh.new()
	c.radius = 0.075
	c.height = 0.15
	c.radial_segments = 16
	c.rings = 8
	_gpart(G_CENTRE, c, Transform3D(), Color(TEXT, 0.9))
	var tor := TorusMesh.new()
	tor.inner_radius = 0.955
	tor.outer_radius = 1.0
	tor.rings = 72
	tor.ring_segments = 8
	_gpart(G_RING, tor, Transform3D(Basis(Vector3(1, 0, 0), PI / 2.0), Vector3.ZERO), AX_COL[2])
	var tick := CylinderMesh.new()
	tick.top_radius = 0.0
	tick.bottom_radius = 0.06
	tick.height = 0.16
	tick.radial_segments = 12
	tick.rings = 1
	_gpart(G_RING, tick, Transform3D(Basis(Vector3(0, 0, 1), PI), Vector3(0, 0.86, 0)), AX_COL[2])


## The props the gizmo moves: the shown, movable selection (3D only).
func _gizmo_list() -> Array:
	if ed == null or ed.mode != "3d" or not is_visible_in_tree():
		return []
	return ed.movable_sel().filter(func(i): return ed.objs[i].visible)


## Kept for scripts that test one prop: the selected slot when exactly one, else -1.
func _gizmo_slot() -> int:
	var l := _gizmo_list()
	return l[0] if l.size() == 1 else -1


## Interior-space axes of the gizmo: a single prop's own turn, else the room's axes.
func _gizmo_basis(list: Array) -> Basis:
	if list.size() == 1:
		var b := ed.objs[list[0]].transform.basis.orthonormalized()
		var x := Vector3(b.x.x, b.x.y, 0)
		if x.length() < 0.1:
			x = Vector3(1, 0, 0)
		x = x.normalized()
		return Basis(x, Vector3(0, 0, 1).cross(x), Vector3(0, 0, 1))
	return Basis.IDENTITY


func _axis_dir(i: int, a: int) -> Vector3:
	var b := _gizmo_basis([i])
	return b.x if a == 0 else (b.y if a == 1 else b.z)


func _pivot(list: Array) -> Vector3:
	return ed.centre(list)


func _len_at(p: Vector3) -> float:
	var h := maxf(1.0, container.size.y)
	var d := to_world(p).distance_to(cam.position)
	return d * 2.0 * tan(deg_to_rad(cam.fov) / 2.0) / h * G_PX


func _gizmo_len(i: int) -> float:
	return _len_at(ed.objs[i].position)


## Closest point on an axis line (interior space) to the mouse ray: its parameter along the axis.
func _axis_param(pos: Vector2, origin: Vector3, dir: Vector3) -> float:
	var r := _ray(pos)
	var ro := to_interior(r[0])
	var rd: Vector3 = (world_root.transform.basis.inverse() * r[1]).normalized()
	var w := origin - ro
	var b := dir.dot(rd)
	var dd := dir.dot(w)
	var e := rd.dot(w)
	var den := 1.0 - b * b
	if absf(den) < 1e-6:
		return 0.0
	return (b * e - dd) / den


## Which gizmo handle is within `px` pixels of the mouse (the nearest), or -1.
func _gizmo_hit(pos: Vector2, px := G_HOVER_PX) -> int:
	var list := _gizmo_list()
	if list.is_empty():
		return -1
	var p := _pivot(list)
	if _behind(p):
		return -1
	var B := _gizmo_basis(list)
	var L := _len_at(p)
	var o := _sp(p)
	if ed.gizmo_mode != "rotate":
		if o.distance_to(pos) < maxf(9.0, px * 0.6):
			return G_CENTRE
		var planes := [[B.x, B.y, 4], [B.x, B.z, 5], [B.y, B.z, 6]]
		for pl in planes:
			var u: Vector3 = pl[0]
			var v: Vector3 = pl[1]
			var poly := PackedVector2Array([_sp(p + (u * 0.22 + v * 0.22) * L), _sp(p + (u * 0.42 + v * 0.22) * L),
					_sp(p + (u * 0.42 + v * 0.42) * L), _sp(p + (u * 0.22 + v * 0.42) * L)])
			if Geometry2D.is_point_in_polygon(pos, poly):
				return pl[2]
		var best := -1
		var bd := px
		for a in 3:
			var d3: Vector3 = B[a]
			var s := _sp(p + d3 * L * 0.12)
			var t := _sp(p + d3 * L)
			var d := Geometry2D.get_closest_point_to_segment(pos, s, t).distance_to(pos)
			if d < bd:
				bd = d
				best = a
		if best < 0 and o.distance_to(pos) < px:
			return G_CENTRE
		return best
	var prev := Vector2.ZERO
	var bdr := INF
	for k in 65:
		var ang := TAU * k / 64.0
		var q := _sp(p + (B.x * cos(ang) + B.y * sin(ang)) * L)
		if k > 0:
			bdr = minf(bdr, Geometry2D.get_closest_point_to_segment(pos, prev, q).distance_to(pos))
		prev = q
	return G_RING if bdr < px else -1


func _start_gizmo(h: int, pos: Vector2) -> void:
	var list := _gizmo_list()
	var from := {}
	for i in list:
		from[i] = ed.objs[i].transform
	var p := _pivot(list)
	var B := _gizmo_basis(list)
	_gizmo_axis = h
	_drag = {"type": "gizmo", "axis": h, "from": from, "pivot": p, "basis": B, "x0": pos, "moving": false}
	if h < 3:
		_drag["t0"] = _axis_param(pos, p, B[h])
	elif h == G_RING:
		var q = _plane_hit(pos, p.z)
		_drag["a0"] = atan2(q.y - p.y, q.x - p.x) if q != null else 0.0
	else:
		var n: Vector3
		if h == 4:
			n = B.z
		elif h == 5:
			n = B.y
		elif h == 6:
			n = B.x
		else:
			n = (world_root.transform.basis.inverse() * cam.global_transform.basis.z).normalized()
		_drag["n"] = n
		_drag["h0"] = _ray_plane(pos, p, n)


func _drag_gizmo(pos: Vector2, free: bool) -> void:
	if not _drag.moving:
		if pos.distance_to(_drag.x0) < 2:
			return
		_drag.moving = true
		ed.begin("Turn" if _drag.axis == G_RING else "Move")
		for i in _drag.from:
			ed.dragging[i] = true
	var p: Vector3 = _drag.pivot
	var B: Basis = _drag.basis
	var h: int = _drag.axis
	var eff := _effective_move_mode(Input.is_key_pressed(KEY_SHIFT), free)
	var snap: bool = (eff == "grid")
	var s := 0.01 if eff == "precision" else _snap_m()
	var deg_step := 1.0 if eff == "precision" else _snap_deg()
	if h == G_RING:
		var q = _plane_hit(pos, p.z)
		if q == null:
			return
		var a: float = atan2(q.y - p.y, q.x - p.x) - _drag.a0
		a = wrapf(a, -PI, PI)
		if eff == "precision":
			a = snappedf(a * 0.2, deg_to_rad(1.0))
		elif snap:
			a = snappedf(a, deg_to_rad(deg_step))
		var R := Basis(Vector3(0, 0, 1), a)
		for i in _drag.from:
			var xf: Transform3D = _drag.from[i]
			ed.objs[i].position = p + R * (xf.origin - p)
			ed.objs[i].transform.basis = R * xf.basis
		hover_tip.emit("%+d°" % roundi(rad_to_deg(a)), pos)
	else:
		var delta := Vector3.ZERO
		if h < 3:
			var t: float = _axis_param(pos, p, B[h]) - _drag.t0
			if eff == "precision":
				t = snappedf(t * 0.2, 0.01)
			elif snap:
				t = snappedf(t, s)
			delta = B[h] * t
			hover_tip.emit("%+.2f m" % t, pos)
		else:
			if _drag.h0 == null:
				return
			var hit = _ray_plane(pos, p, _drag.n)
			if hit == null:
				return
			delta = hit - _drag.h0
			if eff == "precision":
				delta = Vector3(snappedf(delta.x * 0.2, 0.01), snappedf(delta.y * 0.2, 0.01), snappedf(delta.z * 0.2, 0.01))
			elif snap:
				var dx := snappedf(delta.dot(B.x), s)
				var dy := snappedf(delta.dot(B.y), s)
				var dz := snappedf(delta.dot(B.z), s)
				delta = B.x * dx + B.y * dy + B.z * dz
			hover_tip.emit("%+.2f  %+.2f  %+.2f m" % [delta.x, delta.y, delta.z], pos)
		for i in _drag.from:
			var xf: Transform3D = _drag.from[i]
			ed.objs[i].position = xf.origin + delta
	_redraw_sel()
	ed.slots_changed.emit([])


## Place the gizmo meshes (each frame: they keep a fixed size on screen). Hidden without a selection.
func _redraw_gizmo() -> void:
	if _giz == null:
		return
	var list := _gizmo_list()
	if list.is_empty() or (_drag.get("type", "") == "slide" and _drag.get("moving", false)):
		_giz.visible = false
		return
	var p: Vector3 = _drag.pivot if _drag.get("type", "") == "gizmo" else _pivot(list)
	if _drag.get("type", "") == "gizmo":
		# follow the props while dragging
		p = _pivot(list)
	var B: Basis = _drag.basis if _drag.get("type", "") == "gizmo" else _gizmo_basis(list)
	if _drag.get("type", "") == "gizmo" and _drag.axis == G_RING and list.size() == 1:
		B = _gizmo_basis(list)
	var L := _len_at(p)
	_giz.visible = true
	_giz.global_transform = Transform3D((world_root.transform.basis * B).scaled_local(Vector3(L, L, L)), to_world(p))
	var rot := ed.gizmo_mode == "rotate"
	var active: int = _drag.axis if _drag.get("type", "") == "gizmo" else _gizmo_axis
	for id in _giz_parts:
		var show: bool = (id == G_RING) == rot
		for part in _giz_parts[id]:
			var mi: MeshInstance3D = part[0]
			mi.visible = show
			var c: Color = part[1]
			var m := mi.material_override as StandardMaterial3D
			m.albedo_color = Color(HOT, maxf(c.a, 0.75)) if id == active else c


# ---------------------------------------------------------------- lines
func _box_lines(m: ImmediateMesh, b: AABB, c: Color) -> void:
	m.surface_set_color(c)
	var p := b.position
	var e := b.end
	var cs := [Vector3(p.x, p.y, p.z), Vector3(e.x, p.y, p.z), Vector3(e.x, e.y, p.z), Vector3(p.x, e.y, p.z),
			Vector3(p.x, p.y, e.z), Vector3(e.x, p.y, e.z), Vector3(e.x, e.y, e.z), Vector3(p.x, e.y, e.z)]
	for pr in [[0, 1], [1, 2], [2, 3], [3, 0], [4, 5], [5, 6], [6, 7], [7, 4], [0, 4], [1, 5], [2, 6], [3, 7]]:
		m.surface_add_vertex(cs[pr[0]])
		m.surface_add_vertex(cs[pr[1]])


## Selection: a 10% footprint fill under each prop; props that can't show their outline (cut away, above the
## ceiling cut, hidden by the dollhouse cutaway: the roof, walls) get a pink box instead.
func _redraw_sel() -> void:
	var m := _lines_sel.mesh as ImmediateMesh
	var fm := _fill_sel.mesh as ImmediateMesh
	m.clear_surfaces()
	fm.clear_surfaces()
	if ed.mode != "3d":
		return
	var lines := false
	var fills := false
	var cut_z: float = ed.cut if ed.cut < 8.0 else INF
	for i in ed.sel:
		if i < 0 or i >= ed.objs.size() or ed.doc.state(i).hidden:
			continue
		var b := ed.box_of(i)
		var f := ed.footprint(i)
		var shown := ed.objs[i].visible
		if not shown or b.end.z > cut_z + 0.05 or not ed.objs[i].get_meta("loaded", false):
			if not lines:
				m.surface_begin(Mesh.PRIMITIVE_LINES)
				lines = true
			_box_lines(m, b, Color(PINK, 0.95 if shown else 0.7))
		if f.w * f.d < 80.0:
			if not fills:
				fm.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
				fills = true
			fm.surface_set_color(Color(PINK, 0.10))
			var z: float = f.z0 + 0.012
			var pts: Array = f.pts
			for t in [[0, 1, 2], [0, 2, 3]]:
				for k in t:
					fm.surface_add_vertex(Vector3(pts[k].x, pts[k].y, z))
	if lines:
		m.surface_end()
	if fills:
		fm.surface_end()


func _redraw_hover() -> void:
	_apply_outlines()


func _redraw_rooms() -> void:
	var m := _lines_rooms.mesh as ImmediateMesh
	m.clear_surfaces()
	if not show_rooms:
		return
	var any := false
	for i in ed.doc.rooms.size():
		if i < ed.doc.first:
			continue
		var bb: Array = ed.doc.rooms[i].bbox
		var on := i == ed.room_sel
		var col := Color(RoomDoc.ROOM_COLORS[i % RoomDoc.ROOM_COLORS.size()]) if on else Color("8a93a6")
		col.a = 0.9 if on else (0.10 if ed.room_sel >= 0 else 0.22)
		if not any:
			m.surface_begin(Mesh.PRIMITIVE_LINES)
			any = true
		_box_lines(m, AABB(Vector3(bb[0][0], bb[0][1], bb[0][2]), Vector3(bb[1][0] - bb[0][0], bb[1][1] - bb[0][1], bb[1][2] - bb[0][2])), col)
	if any:
		m.surface_end()


## The label hides while a prop is selected or the camera is close (under 6 m).
func _door_label_wanted() -> bool:
	if ed == null or not ed.sel.is_empty():
		return false
	return cam.position.distance_to(target) >= 6.0


## The door opening, and an arrow on the floor outside it pointing in, labelled "Front door" (buildings).
func _redraw_door() -> void:
	var m := _lines_door.mesh as ImmediateMesh
	var am := _door_arrow.mesh as ImmediateMesh
	m.clear_surfaces()
	am.clear_surfaces()
	_door_label.visible = false
	_door_shown = false
	if ed.doc.kind != "building":
		return
	var dw = RoomBuild.find_doorway(ed.doc)
	if dw == null:
		return
	var wall: Array = ed.doc.state(dw.slot).position
	var yawr := deg_to_rad(dw.yaw)
	var along := Vector3(cos(yawr), sin(yawr), 0)
	var n := Vector3(dw.normal[0], dw.normal[1], 0).normalized()
	var fz := _floor_h
	var q := Vector3(wall[0], wall[1], fz) - n * 0.11
	var w := RoomDoc.DOOR_W
	var h := RoomDoc.DOOR_H
	m.surface_begin(Mesh.PRIMITIVE_LINES)
	m.surface_set_color(Color(UITheme.ACCENT, 0.9))
	for seg in [[-w / 2, 0, -w / 2, h], [-w / 2, h, w / 2, h], [w / 2, h, w / 2, 0]]:
		m.surface_add_vertex(q + along * seg[0] + Vector3(0, 0, seg[1]))
		m.surface_add_vertex(q + along * seg[2] + Vector3(0, 0, seg[3]))
	m.surface_end()
	# a flat arrow on the ground outside, pointing in through the door
	var c := Vector3(dw.local[0], dw.local[1], fz + 0.025)
	var tail := c + n * 2.6
	var tip := c + n * 0.35
	var neck := c + n * 1.05
	var sw := 0.16
	var hw := 0.48
	am.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	am.surface_set_color(Color(UITheme.ACCENT, 0.85))
	var tri := [[tail - along * sw, tail + along * sw, neck + along * sw], [tail - along * sw, neck + along * sw, neck - along * sw],
			[neck - along * hw, neck + along * hw, tip]]
	for t in tri:
		for v in t:
			am.surface_add_vertex(v)
	am.surface_end()
	_door_label.position = tail + n * 0.9 + Vector3(0, 0, 0.08)
	_door_shown = true
	_door_label.visible = _door_label_wanted()


# ---------------------------------------------------------------- generator ghosts
## Generator preview: [{model, x, y, z, yaw, ok}] drawn as cyan see-through models (red when not valid).
func set_ghosts(list: Array) -> void:
	for c in _ghosts.get_children():
		c.queue_free()
	for p in list:
		var holder := _ghost_node(p.model, p.get("ok", true))
		holder.position = Vector3(p.x, p.y, p.z)
		holder.rotation.z = p.yaw
		_ghosts.add_child(holder)


## Remove every generator ghost from the 3D view (call when leaving the Generate tab).
func clear_ghosts() -> void:
	set_ghosts([])


func _ghost_node(model: String, ok := true) -> Node3D:
	var holder := Node3D.new()
	var mat := _ghost_mat if ok else _bad_mat
	var t = ed.models.templates.get(model) if ed.models.get("templates") != null else null
	if t != null:
		var inst: Node = t.duplicate()
		holder.add_child(inst)
		for mi in inst.find_children("*", "MeshInstance3D", true, false):
			(mi as MeshInstance3D).material_override = mat
			(mi as MeshInstance3D).material_overlay = _ol_ghost if ok else null
			(mi as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		holder.set_meta("box_only", false)
	else:
		var b := ed.models.box(model)
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(maxf(0.05, b.size.x), maxf(0.05, b.size.y), maxf(0.05, b.size.z))
		mi.mesh = bm
		mi.material_override = mat
		mi.position = b.get_center()
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		holder.add_child(mi)
		holder.set_meta("box_only", true)
	return holder


func refresh_all() -> void:
	_redraw_rooms()
	_redraw_sel()
	_redraw_door()
	_apply_outlines()
	_empty_due = true


# ---------------------------------------------------------------- placement ghost (library)
## Click-to-place: a ghost of `model` follows the mouse; a left click puts it down and
## disarms the ghost (one click = one prop; Shift+click keeps placing), R / the wheel
## turn it first, Esc or a right click cancels. Emits placement_ended.
func begin_place_ghost(model: String, yaw := 0.0, model_scale := Vector2.ONE, repeat := false) -> void:
	if model == "":
		return
	set_eyedropper(false)
	_end_place(false, false)
	_free_placement = Input.is_key_pressed(KEY_ALT)
	_place = {"model": model, "yaw": yaw, "scale": model_scale, "repeat": repeat, "mode": "click", "node": null, "seen": Time.get_ticks_msec(), "pos": null, "visible": false}
	_build_place_node()
	container.grab_focus()


## Cancel click-to-place / the drag ghost.
func begin_set_ghost(label: String, members: Array) -> void:
	if members.is_empty():
		return
	begin_place_ghost(members[0].model)
	_place["set_label"] = label
	_place["members"] = members
	for member in members:
		if not ed.models.has(member.model):
			ed.models.request(member.model)
	_build_place_node()


func _placement_cost() -> int:
	return _place.get("members", [null]).size()


func set_eyedropper(enabled: bool) -> void:
	sampling_prop = enabled
	container.mouse_default_cursor_shape = Control.CURSOR_CROSS if enabled else Control.CURSOR_ARROW
	if enabled:
		_end_place(false)


func cancel_place_ghost() -> void:
	set_eyedropper(false)
	_end_place(false)


func is_placing() -> bool:
	return not _place.is_empty()


func _build_place_node() -> void:
	if _place.is_empty():
		return
	if _place.node:
		_place.node.queue_free()
	var ok := ed.doc.spares().size() >= _placement_cost()
	var n: Node3D
	if _place.has("members"):
		n = Node3D.new()
		var box_only := false
		for member in _place.members:
			var piece := _ghost_node(member.model, ok)
			piece.position = Editor.furnishing_offset(member, 0.0)
			piece.rotation.z = float(member.yaw)
			piece.scale = Vector3(member.scale[0], member.scale[0], member.scale[1])
			n.add_child(piece)
			box_only = box_only or piece.get_meta("box_only", false)
		n.set_meta("box_only", box_only)
	else:
		if not ed.models.has(_place.model):
			ed.models.request(_place.model)
		n = _ghost_node(_place.model, ok)
	_place.node = n
	_place["box_only"] = n.get_meta("box_only", true)
	_place["ok"] = ok
	n.visible = _place.get("visible", false)
	world_root.add_child(n)
	_update_place_node()


static func _flush_wall_offset(bounds: AABB, normal: Vector3, yaw: float, scale_xy: float) -> float:
	var ln := normal.rotated(Vector3.BACK, -yaw)
	var min_x := bounds.position.x if ln.x >= 0.0 else bounds.end.x
	var min_y := bounds.position.y if ln.y >= 0.0 else bounds.end.y
	var min_proj := (min_x * ln.x + min_y * ln.y) * scale_xy
	return 0.01 - min_proj


func _update_place(pos: Vector2) -> void:
	_placement_cursor = pos
	var hit := pick(pos, true, true)
	var roof := _roof_support(hit)
	var p = _surface_point(pos, hit)
	var support_slot := -1
	_place.erase("aligned_yaw")
	_place.erase("support")
	var model: String = _place.model
	var model_scale: Vector2 = _place.get("scale", Vector2.ONE)
	var is_set: bool = _place.has("members")
	if roof:
		_place["support"] = "Roof"
		support_slot = int(hit.slot)
		if not is_set:
			p.z -= ed.placement_bottom(model, model_scale)
	elif p != null and not is_set:
		var style := ed.mounting_style(model) if not _free_placement else ""
		var hit_wall: bool = not hit.is_empty() and (ed.doc.state(hit.slot).locked or str(ed.doc.state(hit.slot).model).begins_with("kit_wall_"))
		if not _free_placement and style == "ceil":
			var bounds := ed.models.box(model)
			var room := ed.doc.room_at(p.x, p.y)
			var fz := ed.floor_height(ed.doc.floor_z(room if room >= 0 else ed.doc.first))
			var sz: Array = ed.doc.source.get("size", [])
			var ceil_h := float(sz[2]) if sz.size() >= 3 and float(sz[2]) > 0.5 else 3.0
			p.z = fz + ceil_h - bounds.end.z * model_scale.y
			if ed.snap:
				p.x = snappedf(p.x, _snap_m())
				p.y = snappedf(p.y, _snap_m())
			_place["support"] = "Ceiling mount · Alt free"
		elif not _free_placement and hit_wall and absf(hit.normal.y) < 0.12:
			var normal: Vector3 = world_root.transform.basis.inverse() * hit.normal
			var ray_dir: Vector3 = (world_root.transform.basis.inverse() * _ray(pos)[1]).normalized()
			if normal.dot(ray_dir) > 0.0:
				normal = -normal
			normal.z = 0.0
			normal = normal.normalized()
			var along_wall := Vector3(normal.y, -normal.x, 0).normalized()
			var contact := to_interior(hit.point)
			var bounds := ed.models.box(model)
			if ed.snap:
				contact += along_wall * (snappedf(contact.dot(along_wall), _snap_m()) - contact.dot(along_wall))
			var room := ed.doc.room_at(contact.x + normal.x * 0.2, contact.y + normal.y * 0.2)
			var fz := ed.floor_height(ed.doc.floor_z(room if room >= 0 else ed.doc.first))
			var is_hang := style == "hang"
			if is_hang:
				var z := snappedf(contact.z, _snap_m()) if ed.snap else contact.z
				contact.z = maxf(fz - ed.placement_bottom(model, model_scale), z - bounds.get_center().z * model_scale.y)
			else:
				contact.z = fz - ed.placement_bottom(model, model_scale)
			var base_yaw := atan2(normal.x, -normal.y) if ed.front_faces_neg_y(model) else atan2(-normal.x, normal.y)
			var final_yaw := base_yaw + float(_place.yaw)
			p = contact + normal * _flush_wall_offset(bounds, normal, final_yaw, model_scale.x)
			_place["aligned_yaw"] = final_yaw
			_place["support"] = "Wall mount · Alt free" if is_hang else "Against wall · Alt free"
		elif not _free_placement:
			p.z -= ed.placement_bottom(model, model_scale)
			if not hit.is_empty() and hit.normal.y > 0.6 and not ed.doc.state(hit.slot).locked:
				_place["support"] = ed.display_name(hit.slot)
				support_slot = int(hit.slot)
	var allow_ext: bool = roof or _free_placement or _place.has("aligned_yaw") or model.begins_with("kit_x_")
	if p == null or (not allow_ext and not ed.floor_allows_anchor(p.x, p.y)):
		if _place.node:
			_place.node.visible = false
		_place["visible"] = false
		overlay.queue_redraw()
		return
	if ed.snap and not _free_placement and not _place.has("aligned_yaw"):
		var snapped_xy := Vector2(snappedf(p.x, _snap_m()), snappedf(p.y, _snap_m()))
		if support_slot >= 0:
			var from := to_world(Vector3(snapped_xy.x, snapped_xy.y, ed.box_of(support_slot).end.z + 0.05))
			var contact := _exact(support_slot, from, Vector3.DOWN)
			if not contact.is_empty() and contact.normal.y > 0.6:
				p.x = snapped_xy.x
				p.y = snapped_xy.y
				p.z = to_interior(contact.point).z
				if not is_set:
					p.z -= ed.placement_bottom(model, model_scale)
		else:
			p.x = snapped_xy.x
			p.y = snapped_xy.y
	# Edge snapping moves the piece sideways after its height was found, so it is skipped on roofs,
	# where the height follows the slope under the exact point.
	if ed.edge_snap and not roof and not _free_placement and not is_set and not _place.has("aligned_yaw"):
		if not _place.has("snap_targets"):
			_place["snap_targets"] = ed.snap_targets([])
		var gb := _ghost_box(model, float(_place.yaw), model_scale, p)
		var res := ed.edge_snap_shift(gb, _place.snap_targets, Vector3(1, 1, 0))
		if not res.hits.is_empty():
			p.x += res.shift.x
			p.y += res.shift.y
			_place["support"] = (str(_place.support) + " · " if _place.has("support") else "") + "Snapped to " + ed.display_name(int(res.hits[0]))
	if not allow_ext and not ed.floor_allows_anchor(p.x, p.y):
		_place.node.visible = false
		_place["visible"] = false
		overlay.queue_redraw()
		return
	_place.pos = p
	_place["visible"] = true
	_update_place_node()
	overlay.queue_redraw()


## Where a placement ghost's model box would sit (interior space), turned by `yaw`, scaled, at `p`.
func _ghost_box(model: String, yaw: float, model_scale: Vector2, p: Vector3) -> AABB:
	var b := ed.models.box(model)
	var xf := Transform3D(Basis(Vector3(0, 0, 1), yaw).scaled(Vector3(model_scale.x, model_scale.x, model_scale.y)), p)
	return xf * b


func _update_place_node() -> void:
	if _place.is_empty() or _place.node == null:
		return
	if _place.pos != null:
		_place.node.position = _place.pos
	_place.node.rotation.z = float(_place.get("aligned_yaw", _place.yaw))
	var model_scale: Vector2 = _place.get("scale", Vector2.ONE)
	_place.node.scale = Vector3(model_scale.x, model_scale.x, model_scale.y)
	_place.node.visible = _place.get("visible", false)


func _commit_place() -> bool:
	if _place.is_empty() or _place.pos == null or not _place.get("visible", false):
		return false
	_place.erase("snap_targets")   # the new piece becomes something the next one can snap to
	if _place.has("members"):
		return ed.stamp_furnishing_set(_place.set_label, _place.members, _place.pos, float(_place.yaw))
	return place_with_yaw(ed, _place.model, _place.pos, float(_place.get("aligned_yaw", _place.yaw)), _place.get("scale", Vector2.ONE), false) >= 0


func _end_place(placed: bool, notify := true) -> void:
	if _place.is_empty():
		return
	var was_click: bool = _place.mode == "click"
	if _place.node:
		_place.node.queue_free()
	_place = {}
	_free_placement = false
	overlay.queue_redraw()
	if notify and was_click:
		placement_ended.emit(placed)


## Put a library model down at an interior point, turned `yaw` radians (one undo step). Returns the slot or -1.
## The placing logic itself lives in EditorOps (app/editor_ops.gd); this name stays for existing callers.
static func place_with_yaw(e: Editor, model: String, p: Vector3, yaw: float, model_scale := Vector2.ONE, snap_position := true) -> int:
	return EditorOps.place_with_yaw(e, model, p, yaw, model_scale, snap_position)


# ---------------------------------------------------------------- drop from the library
func _can_drop(at: Vector2, data: Variant) -> bool:
	if data is Dictionary and asset_drop_target_cb.is_valid():
		var target: Dictionary = asset_drop_target_cb.call(at, data)
		if not target.is_empty():
			if not _place.is_empty() and _place.mode == "drag":
				_end_place(false, false)
			return str(target.get("error", "")).is_empty()
	if typeof(data) != TYPE_DICTIONARY or not data.has("model"):
		return false
	if sampling_prop:
		set_eyedropper(false)
	if _place.is_empty() or _place.model != data.model or _place.mode != "drag":
		_end_place(false, false)
		_place = {"model": data.model, "yaw": 0.0, "mode": "drag", "node": null, "seen": Time.get_ticks_msec(), "pos": null, "visible": false}
		_build_place_node()
	_free_placement = Input.is_key_pressed(KEY_ALT)
	_place.seen = Time.get_ticks_msec()
	_hover_pos = at
	_update_place(at)
	return true


func _drop(at: Vector2, data: Variant) -> void:
	if data is Dictionary and asset_drop_target_cb.is_valid():
		var target: Dictionary = asset_drop_target_cb.call(at, data)
		if not target.is_empty():
			if str(target.get("error", "")).is_empty() and asset_drop_commit_cb.is_valid():
				asset_drop_commit_cb.call(target, data)
			return
	if _can_drop(at, data):
		_commit_place()
		_end_place(false, false)


# ---------------------------------------------------------------- empty building card
func _update_empty_hint() -> void:
	var was := _empty_hint
	_empty_hint = false
	if ed.doc.kind == "building":
		_empty_hint = true
		for i in ed.doc.n:
			var st := ed.doc.state(i)
			if not st.locked and not st.hidden:
				_empty_hint = false
				break
	if was != _empty_hint:
		overlay.queue_redraw()


# ---------------------------------------------------------------- orientation widget
## Width covered by the floating Inspector card on the right: the orientation widget sits left of it.
var axw_inset := 0.0:
	set(v):
		if not is_equal_approx(v, axw_inset):
			axw_inset = v
			if overlay:
				overlay.queue_redraw()


func _axw_centre() -> Vector2:
	return Vector2(size.x - 12 - axw_inset - AXW_R - 6, 12 + AXW_R + 6)


## Screen points of the 6 axis ends: [[pos, depth, id]] (+X, +Y, +Z, -X, -Y, -Z).
func _axw_points() -> Array:
	var c := _axw_centre()
	var inv := cam.global_transform.basis.inverse()
	var out := []
	for id in 6:
		var a := id % 3
		var v := Vector3.ZERO
		v[a] = 1.0 if id < 3 else -1.0
		var w := world_root.transform.basis * v
		var cv := inv * w
		out.append([c + Vector2(cv.x, -cv.y) * (AXW_R - 9.0), cv.z, id])
	return out


func _axw_hit(pos: Vector2) -> int:
	if pos.distance_to(_axw_centre()) > AXW_R + 6:
		return -1
	var best := -1
	var bd := 10.0
	for e in _axw_points():
		var d: float = (e[0] as Vector2).distance_to(pos)
		if d < bd:
			bd = d
			best = e[2]
	return best


## Look along an axis: the camera moves to that side of the target.
func _view_along(id: int) -> void:
	var a := id % 3
	var v := Vector3.ZERO
	v[a] = 1.0 if id < 3 else -1.0
	var w := world_root.transform.basis * v
	if absf(w.y) > 0.99:
		w = Vector3(0.001, signf(w.y), 0.02)
	fly_to(target, dist, w)


# ---------------------------------------------------------------- overlay (marquee, chrome)
func _txt(s: String, at: Vector2, col: Color, fs := 11, num := false) -> void:
	overlay.draw_string(_font_num if num else _font, at, s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)


func _tw(s: String, fs := 11, num := false) -> float:
	return (_font_num if num else _font).get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x


func _draw_overlay() -> void:
	if _drag.get("type", "") == "slide" and _drag.get("moving", false) and (_drag.get("vert", false) or Input.is_key_pressed(KEY_V)):
		var prim := int(_drag.get("slot", -1))
		if prim >= 0 and prim < ed.objs.size():
			var p3: Vector3 = ed.objs[prim].position
			var gz: float = ed.ground_at(prim)
			var top_w := to_world(p3)
			var bot_w := to_world(Vector3(p3.x, p3.y, gz))
			if not _behind(top_w) and not _behind(bot_w):
				var sa := _sp(top_w)
				var sb := _sp(bot_w)
				overlay.draw_line(sa, sb, CYAN, 1.5, true)
				overlay.draw_arc(sb, 6.0, 0.0, TAU, 16, CYAN, 1.5, true)
	if _marquee.size != Vector2.ZERO:
		overlay.draw_rect(_marquee, Color(PINK, 0.08))
		overlay.draw_rect(_marquee, PINK, false, 1.0)
	if _font == null or ed == null:
		return
	_draw_axis_widget()
	if not bare:
		_draw_readout()
	if wall_tool and wall_tool.active:
		var w_pieces := wall_tool.preview_pieces()
		var ok := ed.doc.spares().size() >= w_pieces.size()
		var pts := wall_tool.preview_points()
		if pts.size() >= 2:
			for k in range(pts.size() - 1):
				var a3 := Vector3(pts[k].x, pts[k].y, wall_tool.z + 0.04)
				var b3 := Vector3(pts[k + 1].x, pts[k + 1].y, wall_tool.z + 0.04)
				if not _behind(a3) and not _behind(b3):
					overlay.draw_line(_sp(a3), _sp(b3), CYAN if ok else RED, 2.0, true)
		for pt in pts:
			var p3 := Vector3(pt.x, pt.y, wall_tool.z + 0.04)
			if not _behind(p3):
				overlay.draw_circle(_sp(p3), 4.0, PINK)
		if wall_tool.cursor_info.has("point"):
			var cp: Vector2 = wall_tool.cursor_info.point
			var c3 := Vector3(cp.x, cp.y, wall_tool.z + 0.04)
			if not _behind(c3):
				var sp_cp := _sp(c3)
				if wall_tool.cursor_info.get("snapped_end", false):
					overlay.draw_arc(sp_cp, 8.0, 0.0, TAU, 20, GREEN, 2.0, true)
				if float(wall_tool.cursor_info.get("length", 0.0)) > 0.0:
					var ang := float(wall_tool.cursor_info.get("angle_deg", 0.0))
					_draw_pill("%.1f m · %d° · %d pcs" % [float(wall_tool.cursor_info.length), roundi(ang), w_pieces.size()], sp_cp + Vector2(0, -24))
	if _place.get("visible", false) and _place.pos != null:
		var at := cam.unproject_position(to_world(_place.pos))
		var label := ed.slot_budget(_placement_cost()) + (" · Free" if _free_placement else "")
		if ed.doc.upper_floor_z() > 0.0 and _place.get("support", "") != "Roof":
			label = ("Upper floor" if ed.active_floor == 1 else "Ground floor") + " · " + label
		if _place.has("support"):
			label = str(_place.support) + " · " + label
		var label_y := minf(at.y + 20.0, size.y - (56.0 if _place.mode == "click" else 26.0))
		_draw_pill(label, Vector2(at.x, label_y))
		if _place.mode == "click":
			_draw_pill(("Keep placing on · click to place · R turn · Esc stop" if ed.keep_placing else "Click place · Shift+click repeat · R turn · Esc cancel"), Vector2(at.x, label_y + 24.0))
	if _empty_hint and ed.mode == "3d" and not bare:
		_draw_empty_card()


func refresh_wall_ghost() -> void:
	if _wall_ghosts == null:
		return
	for c in _wall_ghosts.get_children():
		c.queue_free()
	if not wall_tool or not wall_tool.active:
		overlay.queue_redraw()
		return
	var pieces := wall_tool.preview_pieces()
	var ok := ed.doc.spares().size() >= pieces.size()
	for pc in pieces:
		var m := str(pc.model)
		if not ed.models.has(m):
			ed.models.request(m)
		var holder := _ghost_node(m, ok)
		holder.position = Vector3(float(pc.x), float(pc.y), float(pc.z))
		holder.rotation.z = float(pc.yaw)
		_wall_ghosts.add_child(holder)
	overlay.queue_redraw()


func finish_wall_tool() -> bool:
	if not wall_tool or not wall_tool.active:
		return false
	var res := WallTool.commit(ed, wall_tool.points, wall_tool.height_key, wall_tool.finish, wall_tool.z)
	if res.ok:
		wall_tool.cancel()
		refresh_wall_ghost()
		return true
	if wall_tool.points.size() < 2:
		ed.toast.emit("Click at least two points to place a wall, or press Esc to cancel.", "warn", 3200, false)
	return false


func _draw_axis_widget() -> void:
	var c := _axw_centre()
	var r := Rect2(c - Vector2(AXW_R, AXW_R), Vector2(AXW_R, AXW_R) * 2)
	var sb := _glass.duplicate() as StyleBoxFlat
	sb.set_corner_radius_all(0)
	overlay.draw_style_box(sb, r)
	var pts := _axw_points()
	pts.sort_custom(func(a, b): return a[1] > b[1])     # far first
	for e in pts:
		var id: int = e[2]
		var p: Vector2 = e[0]
		var col: Color = AX_COL[id % 3]
		var hot := id == _axw_hover
		if id < 3:
			overlay.draw_line(c, p, Color(col, 0.9), 2.0, true)
			overlay.draw_circle(p, 8.0 if hot else 7.0, col.lightened(0.25) if hot else col)
			var l: String = ["X", "Y", "Z"][id]
			var fs := 10
			var tw := _tw(l, fs)
			_txt(l, p + Vector2(-tw / 2.0, 3.5), Color("0b0c10"), fs)
			if id == 1:
				_txt("N", p + Vector2(-_tw("N", fs) / 2.0, -11.0), UITheme.TEXT2, fs)
		else:
			overlay.draw_circle(p, 6.0 if hot else 5.0, Color(col, 0.55 if hot else 0.28))
			overlay.draw_arc(p, 5.0, 0, TAU, 20, Color(col, 0.7), 1.0, true)


func _nice_len(px_per_m: float) -> float:
	for m in [0.05, 0.1, 0.25, 0.5, 1.0, 2.0, 5.0, 10.0, 20.0, 50.0, 100.0]:
		if m * px_per_m >= 48.0:
			return m
	return 100.0


func _draw_pill(label: String, at: Vector2) -> void:
	var box := _font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12)
	var left := clampf(at.x - box.x * 0.5, 8, maxf(8, size.x - box.x - 8))
	var top := clampf(at.y, 8, maxf(8, size.y - box.y - 8))
	var draw_at := Vector2(left, top)
	overlay.draw_rect(Rect2(draw_at - Vector2(5, 3), box + Vector2(10, 6)), Color("151820ee"))
	overlay.draw_string(_font, draw_at + Vector2(0, _font.get_ascent(12)), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color.WHITE)


func _draw_readout() -> void:
	var h := maxf(1.0, container.size.y)
	var d := cam.position.distance_to(target)
	var px_per_m := h / (d * 2.0 * tan(deg_to_rad(cam.fov) / 2.0))
	var m := _nice_len(px_per_m)
	var bar := m * px_per_m
	var lbl := ("%d m" % int(m)) if m >= 1.0 else ("%d cm" % int(roundf(m * 100.0)))
	var parts := []                 # [text, colour]
	if _flash_text != "":
		parts = [[_flash_text, TEXT]]
	elif _cursor != null:
		var p: Vector3 = _cursor
		parts = [["X", AX_COL[0]], ["%.2f" % p.x, TEXT], ["Y", AX_COL[1]], ["%.2f" % p.y, TEXT], ["Z", AX_COL[2]], ["%.2f" % p.z, TEXT]]
	var fs := 11
	var w := 12.0 + bar + 8.0 + _tw(lbl, fs, true) + 12.0
	var tw_parts := 0.0
	for k in parts.size():
		tw_parts += _tw(parts[k][0], fs, true) + (4.0 if k % 2 == 0 else 10.0)
	if not parts.is_empty():
		w += 1.0 + 12.0 + tw_parts
	var r := Rect2(12, size.y - 12 - 28, w, 28)
	overlay.draw_style_box(_glass, r)
	var y := r.position.y + 14
	var x := r.position.x + 12
	overlay.draw_line(Vector2(x, y + 3), Vector2(x + bar, y + 3), TEXT2, 1.5)
	overlay.draw_line(Vector2(x, y - 1), Vector2(x, y + 5), TEXT2, 1.5)
	overlay.draw_line(Vector2(x + bar, y - 1), Vector2(x + bar, y + 5), TEXT2, 1.5)
	x += bar + 8
	_txt(lbl, Vector2(x, y + 4), TEXT2, fs, true)
	x += _tw(lbl, fs, true) + 12
	if parts.is_empty():
		return
	overlay.draw_line(Vector2(x, r.position.y + 7), Vector2(x, r.end.y - 7), GLASS_LINE, 1.0)
	x += 13
	for k in parts.size():
		var t: String = parts[k][0]
		_txt(t, Vector2(x, y + 4), parts[k][1], fs, true)
		x += _tw(t, fs, true) + (4.0 if k % 2 == 0 else 10.0)


func _draw_empty_card() -> void:
	var title := "This building is empty"
	var body := "Drag props in from the Library, or use Generate to fill a room."
	var w := maxf(_tw(title, 16), _tw(body, 13)) + 48
	var r := Rect2(Vector2((size.x - w) / 2.0, size.y * 0.5 - 44), Vector2(w, 84))
	var sb := _glass.duplicate() as StyleBoxFlat
	sb.shadow_size = 1
	overlay.draw_style_box(sb, r)
	overlay.draw_rect(Rect2(r.position + Vector2(24, 22), Vector2(3, 16)), PINK)
	_txt(title, r.position + Vector2(34, 36), TEXT, 16)
	_txt(body, r.position + Vector2(24, 64), TEXT2, 13)
