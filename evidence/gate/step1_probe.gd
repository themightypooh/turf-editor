extends RefCounted
## Step-1 gate, run inside the packaged exe via the main.gd hook:
##   TURF.exe -- --turf-probe <this> <outdir> [reps]
## Zoom path overview->0.7->3->6->8->street->out, then cold z8 jumps, N reps.
## Holes are measured on PIXELS: the background is set to magenta, and every
## frame a downsampled copy of the image is scanned for magenta where the
## camera ray lands inside the island's root grid. Each settle also does a
## full-resolution scan. A final rep without scanning gives frame timings.
const IslandWindow := preload("res://app/map3d_window.gd")
const DOWNTOWN := Vector2(-475.27, -293.47)
const AIRPORT := Vector2(-2557.449, -558.764)
const SENTINEL := Color(1.0, 0.0, 1.0)
var _tree: SceneTree
var _map
var _out := ""
var _grid := Rect2()
var _scan := true
var _last_hits: Array = []
var _hole_shots := 0

func _frame() -> void:
	await _tree.process_frame

## Magenta pixels whose ground point lies inside the grid (inset 64 m).
func _hole_pixels(step: int) -> int:
	var vp: Viewport = _map.get_viewport()
	var img := vp.get_texture().get_image()
	var cam: Camera3D = _map._camera
	var size := img.get_size()
	var scale := Vector2(vp.get_visible_rect().size) / Vector2(size)
	var inner := _grid.grow(-64.0)
	var count := 0
	_last_hits = []
	for y in range(0, size.y, step):
		for x in range(0, size.x, step):
			var c := img.get_pixel(x, y)
			if c.r < 0.9 or c.g > 0.1 or c.b < 0.9:
				continue
			var p := Vector2(x, y) * scale
			var o := cam.project_ray_origin(p)
			var d := cam.project_ray_normal(p)
			if absf(d.y) < 1e-4:
				continue
			var t := -o.y / d.y
			if t < 0.0:
				continue
			var hit := o + d * t
			if inner.has_point(Vector2(hit.x, hit.z)):
				count += 1
				if _last_hits.size() < 8:
					_last_hits.append([x, y, snappedf(hit.x, 0.1), snappedf(hit.z, 0.1)])
	return count

func _watch(max_ms: int) -> Dictionary:
	var s = _map._stream
	var start := Time.get_ticks_msec()
	var stable := 0
	var hole_frames := 0
	var max_hole_px := 0
	var max_tree_holes := 0
	var fallback_frames := 0
	var frame_ms: Array = []
	var pops0: int = s.pops
	var prev := Time.get_ticks_usec()
	while stable < 20 and Time.get_ticks_msec() - start < max_ms:
		await _frame()
		var now := Time.get_ticks_usec()
		frame_ms.append(float(now - prev) / 1000.0)
		max_tree_holes = maxi(max_tree_holes, s.holes)
		fallback_frames += int(s.fallback_nodes > 0)
		if _scan:
			var px := _hole_pixels(8)
			hole_frames += int(px > 0)
			if px > 0 and _hole_shots < 6:
				_hole_shots += 1
				_shot("hole_%d" % _hole_shots)
				print("HOLE shot=%d zoom=%.3f persp=%s hits=%s" % [_hole_shots, _map._zoom, str(_map._camera.projection == Camera3D.PROJECTION_PERSPECTIVE), str(_last_hits)])
			max_hole_px = maxi(max_hole_px, px)
		prev = Time.get_ticks_usec()
		var moving: bool = absf(_map._zoom - _map._next_zoom) > 0.0005 or _map._center.distance_to(_map._next_center) > 0.05
		stable = 0 if moving or s.busy() else stable + 1
	frame_ms.sort()
	var p95 := 0.0
	if not frame_ms.is_empty():
		p95 = frame_ms[mini(frame_ms.size() - 1, int(frame_ms.size() * 0.95))]
	var settle_px := _hole_pixels(1) if _scan else -1
	return {"settled": stable >= 20, "ms": Time.get_ticks_msec() - start, "frames": frame_ms.size(),
		"hole_frames": hole_frames, "max_hole_px8": max_hole_px, "settle_hole_px": settle_px,
		"tree_holes": max_tree_holes, "fallback_frames": fallback_frames,
		"frame_p95_ms": snappedf(p95, 0.01), "frame_max_ms": snappedf(frame_ms[-1] if not frame_ms.is_empty() else 0.0, 0.01),
		"pops": s.pops - pops0, "drawn": s.drawn_levels(), "resident": s.resident_nodes, "triangles": s.resident_triangles}

func _shot(name: String) -> void:
	_map.get_viewport().get_texture().get_image().save_png("%s/%s.png" % [_out, name])

func _glide(zoom: float, center: Vector2) -> void:
	_map._next_zoom = clampf(zoom, _map.min_zoom, _map.MAX_ZOOM)
	_map._next_center = Vector2(center.x - _map._origin.x, _map._origin.y - center.y)

func run(main: Node, args: PackedStringArray) -> int:
	_tree = main.get_tree()
	_out = args[0]
	var reps := int(args[1]) if args.size() > 1 and args[1].is_valid_int() else 5
	DirAccess.make_dir_recursive_absolute(_out)
	var started := Time.get_ticks_msec()
	var w: Window = IslandWindow.new()
	_tree.root.add_child(w)
	await _frame()
	_map = w._map
	if _map == null or not _map.ready_to_view or _map._stream == null:
		printerr("STEP1 map not ready")
		return 1
	_map._environment.background_color = SENTINEL
	for r in _map._stream._roots:
		var rect := Rect2(r.corner, Vector2.ONE * r.size)
		_grid = rect if _grid.size == Vector2.ZERO else _grid.merge(rect)
	while _map.is_loading() and Time.get_ticks_msec() - started < 180000:
		await _frame()
	var log := {"exe": OS.get_executable_path(), "data": _map.data_root(), "cover_ms": Time.get_ticks_msec() - started,
		"cover_lifted": not _map.is_loading(), "grid": [_grid.position.x, _grid.position.y, _grid.size.x, _grid.size.y], "path": [], "cold": []}
	_map._environment.background_color = SENTINEL
	print("STEP1 cover lifted=%s after %d ms resident=%d tri=%d vram_mb=%d" % [str(log.cover_lifted), log.cover_ms, _map._stream.resident_nodes, _map._stream.resident_triangles, int(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0)])
	var open_px := _hole_pixels(1)
	log["open_hole_px"] = open_px
	_shot("open")
	var path := [["overview", 0.02, DOWNTOWN], ["z0.7", 0.7, DOWNTOWN], ["z3", 3.0, DOWNTOWN],
		["z6", 6.0, DOWNTOWN], ["z8", 8.0, DOWNTOWN], ["street", 8.0, DOWNTOWN + Vector2(160.0, -90.0)],
		["out_z2", 2.0, DOWNTOWN], ["out_overview", 0.02, DOWNTOWN]]
	var jumps := [["cold_airport_z8", 8.0, AIRPORT], ["cold_downtown_z8", 8.0, DOWNTOWN], ["cold_overview", 0.02, DOWNTOWN]]
	for rep in reps + 1:
		_scan = rep < reps
		for step in path:
			_glide(step[1], step[2])
			var r := await _watch(40000)
			r["rep"] = rep
			r["step"] = step[0]
			log.path.append(r)
			print("PATH rep=%d %-12s settled=%s ms=%d holeF=%d px8=%d settlePx=%d treeH=%d fbF=%d pops=%d p95=%.1f max=%.1f drawn=%s res=%d tri=%d" % [rep, step[0], str(r.settled), r.ms, r.hole_frames, r.max_hole_px8, r.settle_hole_px, r.tree_holes, r.fallback_frames, r.pops, r.frame_p95_ms, r.frame_max_ms, str(r.drawn), r.resident, r.triangles])
			if rep == 0:
				_shot("path_" + step[0])
		for jump in jumps:
			_map.show_view(0.0, jump[1], jump[2])
			var r := await _watch(40000)
			r["rep"] = rep
			r["step"] = jump[0]
			log.cold.append(r)
			print("COLD rep=%d %-16s settled=%s ms=%d holeF=%d px8=%d settlePx=%d treeH=%d fbF=%d p95=%.1f drawn=%s" % [rep, jump[0], str(r.settled), r.ms, r.hole_frames, r.max_hole_px8, r.settle_hole_px, r.tree_holes, r.fallback_frames, r.frame_p95_ms, str(r.drawn)])
			if rep == 0:
				_shot(jump[0])
	var hole_frames := 0
	var settle_px := 0
	var unsettled := 0
	var pops := 0
	var fb := 0
	for r in log.path + log.cold:
		hole_frames += r.hole_frames
		settle_px += maxi(0, r.settle_hole_px)
		unsettled += int(not r.settled)
		pops += r.pops
		fb += r.fallback_frames
	log["hole_frames_total"] = hole_frames
	log["settle_hole_px_total"] = settle_px
	log["unsettled"] = unsettled
	var f := FileAccess.open(_out + "/step1_log.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(log, "  "))
	f.close()
	print("STEP1 DONE hole_frames=%d settle_px=%d open_px=%d unsettled=%d cover_ms=%d pops=%d fallback_frames=%d" % [hole_frames, settle_px, open_px, unsettled, log.cover_ms, pops, fb])
	return 0 if hole_frames == 0 and settle_px == 0 and open_px == 0 and unsettled == 0 and log.cover_lifted else 4
