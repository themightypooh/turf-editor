extends RefCounted
## Trees-and-props probe: TURF.exe -- --turf-probe <this> <outdir>
## The shape probe's offscreen setup at hour 13; per view it also logs the
## stream's vegetation triangles and nodes per plant level of detail
## (quadtree foliage_stats: close, mid, far), so a build without trees
## shows as FOLIAGE n/a.
const IslandMap := preload("res://app/map3d.gd")
var _tree: SceneTree
var _map
var _vp: SubViewport
var _out := ""
var _logf: FileAccess

# name, heading deg, zoom, centre (game x, y), pitch deg
# Task 2 (trees and props back in the quadtree stream): the downtown park
# view (zoom 2, heading 120, as probe_rot's park shots), closer downtown,
# and Seashell, which only has trees once a Seashell patch is baked.
const VIEWS := [
	["park_z1.5", 120.0, 1.5, Vector2(-475.27, -293.47), 55.0],
	["park_z3", 120.0, 3.0, Vector2(-475.27, -293.47), 55.0],
	["shell_z1", 0.0, 1.0, Vector2(1917.964, 455.931), 55.0],
]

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

func run(main: Node, args: PackedStringArray) -> int:
	_tree = main.get_tree()
	_out = args[0]
	DirAccess.make_dir_recursive_absolute(_out)
	_logf = FileAccess.open("%s/trees_probe.log" % _out, FileAccess.WRITE)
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
		_say("TREES map not ready")
		return 1
	if _map._load_panel != null:
		_map._load_panel.queue_free()
		_map._load_panel = null
	for v in VIEWS:
		_map.set_hour(13.0)
		_map._pitch = sin(deg_to_rad(v[4]))
		_map._next_pitch = _map._pitch
		_map.show_view(v[1], v[2], v[3])
		var ok := await _settle(60000)
		for i in 20:
			await _frame()
		await RenderingServer.frame_post_draw
		_vp.get_texture().get_image().save_png("%s/%s.png" % [_out, v[0]])
		_say("SHOT %s settled=%s" % [v[0], str(ok)])
		if _map._stream.has_method("foliage_stats"):
			var stats: Array = _map._stream.foliage_stats()
			var lv := [0, 0, 0]; var sc := [0, 0, 0]; var el := [0, 0, 0]
			for n in _map._stream._drawn:
				lv[n.level] += 1
				if n.scenery != null: sc[n.level] += 1
				var kids := 0
				for c in n.children:
					kids += c.scenery_count
				if n.scenery_count > 0 or kids > 0: el[n.level] += 1
			_say("FOLIAGE %s tris=%d close=%d mid=%d far=%d drawn=%s with_trees=%s should_have=%s" % [v[0], int(stats[0]), int(stats[1][0]), int(stats[1][1]), int(stats[1][2]), str(lv), str(sc), str(el)])
		else:
			_say("FOLIAGE %s n/a" % v[0])
		var F = preload("res://app/map3d_foliage.gd")
		var fo = _map._stream._scenery._foliage
		if v == VIEWS[0]:
			for f in F.FORMS:
				_say("FORM %d %s tris=%d/%d/%d" % [f, F.SPECIES[f][2], fo.triangles(f, 0), fo.triangles(f, 1), fo.triangles(f, 2)])
		var mmi := 0; var inst := 0; var canopy := 0; var shown := 0; var tris_all_far := 0
		for n in _map._stream._drawn:
			if n.scenery == null: continue
			for c in n.scenery.get_children():
				if not c.has_meta("foliage_form"): continue
				mmi += 1
				var mm = c.multimesh
				inst += mm.instance_count
				canopy += int(c.get_meta("canopy_count"))
				shown += mm.instance_count if mm.visible_instance_count < 0 else mm.visible_instance_count
				tris_all_far += mm.instance_count * fo.triangles(int(c.get_meta("foliage_form")), 2)
		_say("COUNT %s foliage_mmi=%d instances=%d canopy=%d shown=%d all_at_far_tris=%d far_density=%.3f" % [v[0], mmi, inst, canopy, shown, tris_all_far, _map._stream._far_density])

	_say("TREES DONE")
	return 0


