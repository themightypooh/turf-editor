## Floor plan: a fast 2D top-down editor. Rooms with their walls, prop footprints, distances to the walls,
## move / rotate / box-select, the front door, the generator's area and preview, and the library's
## placement ghost. Glass chrome: the scale and cursor readout bottom left.
##
## Mouse: LMB click selects, LMB drag on a prop moves it (Alt+drag clones it, Ctrl while dragging = no snap),
## LMB drag on empty space box-selects (Shift adds), MMB / RMB / Space+LMB / Alt+LMB on empty pans,
## the wheel zooms toward the cursor.
class_name PlanView
extends Control

signal hover_tip(text: String, at: Vector2)
## Click-to-place (begin_place_ghost) finished: placed = a prop was put down, false = cancelled.
signal placement_ended(placed: bool)

const SHELL_RE := "(?i)^(bld_|kit_bld_)|(_shl|_shell|_occl|_shadow|_proxy|_pxy|_lp)(_|$)"

const BG := Color("0b0c10")
const ROOM_FILL := Color("14161c")
const WALL := Color("2a2f3a")
const TEXT := Color("eceef2")
const TEXT2 := Color("9aa1ad")
const TEXT3 := Color("5f6673")
const PINK := Color("ff3ea5")
const CYAN := Color("3ec6ff")
const GREEN := Color("3ecf8e")
const AMBER := Color("f5b041")
const RED := Color("ff5a5f")
const AX_X := Color("ff4d5e")
const AX_Y := Color("5ee07a")
const GLASS := Color("16181ee6")
const GLASS_LINE := Color("ffffff14")
const PROP := Color("6b7486")

var ed: Editor
var support_query: Callable
var _support_index := 0
var _support_name := ""
var cx := 2.0
var cy := 0.0
var k := 30.0               # px per metre
var framed := false
var hover := -1
var drag := {}
var handle = null           # rotate handle (screen) or null
var area = null             # generator area [x0, y0, x1, y1] (drawn)
var gen_area = null         # the generator's current area
var on_brush: Callable
var brush_radius := 0.75
var measure_mode := false
var measure_points := PackedVector2Array()
var wall_tool: WallTool
var on_area: Callable       # set while drawing an area
var show_rooms := true
var space := false
var _re_shell := RegEx.create_from_string(SHELL_RE)
var _font: Font
var _font_num: FontVariation
var _glass: StyleBoxFlat
var _cursor = null          # Vector2 (metres) under the mouse, or null
var sampling_prop := false
var _free_placement := false
var _place := {}            # placement ghost: {model, yaw, mode, at (screen) or null, seen}
var _labels: Array[Rect2] = []


func setup(editor: Editor) -> void:
	ed = editor
	clip_contents = true
	focus_mode = Control.FOCUS_ALL
	mouse_filter = Control.MOUSE_FILTER_STOP
	_font = get_theme_default_font()
	_font_num = FontVariation.new()
	_font_num.base_font = _font
	_font_num.opentype_features = {TextServerManager.get_primary_interface().name_to_tag("tnum"): 1}
	_glass = StyleBoxFlat.new()
	_glass.bg_color = GLASS
	_glass.border_color = UITheme.OUTLINE
	_glass.set_border_width_all(1)
	_glass.set_corner_radius_all(0)
	_glass.anti_aliasing = false
	_glass.shadow_color = Color(0, 0, 0, 0.5)
	_glass.shadow_size = 1
	_glass.shadow_offset = Vector2(3, 3)
	for s in [ed.selection_changed, ed.room_changed, ed.lists_changed]:
		s.connect(queue_redraw)
	ed.slots_changed.connect(func(_l): queue_redraw())
	ed.focus_requested.connect(func(l): if ed.mode == "plan": focus(l))


func show_plan() -> void:
	if not framed:
		framed = true
		frame_box(bounds())
	queue_redraw()


func _snap_m() -> float:
	var s = ed.get("snap_step") if ed else null
	return float(s) if s != null and float(s) > 0.0 else 0.25


func _snap_deg() -> float:
	var s = ed.get("snap_deg") if ed else null
	return float(s) if s != null and float(s) > 0.0 else 15.0


# ---------------------------------------------------------------- view
func sx(x: float) -> float:
	return size.x / 2 + (x - cx) * k


func sy(y: float) -> float:
	return size.y / 2 - (y - cy) * k


func wx(px: float) -> float:
	return cx + (px - size.x / 2) / k


func wy(py: float) -> float:
	return cy - (py - size.y / 2) / k


func sp(p: Vector2) -> Vector2:
	return Vector2(sx(p.x), sy(p.y))


func to_world(at: Vector2) -> Vector3:
	var x := wx(at.x)
	var y := wy(at.y)
	var r := ed.doc.room_at(x, y)
	return Vector3(x, y, ed.floor_height(ed.doc.floor_z(r if r >= 0 else ed.doc.first)))


func bounds() -> Array:
	var rs := ed.doc.rooms.slice(ed.doc.first)
	if rs.is_empty():
		return [[-5, -5], [5, 5]]
	var a := [INF, INF]
	var b := [-INF, -INF]
	for r in rs:
		a = [minf(a[0], r.bbox[0][0]), minf(a[1], r.bbox[0][1])]
		b = [maxf(b[0], r.bbox[1][0]), maxf(b[1], r.bbox[1][1])]
	return [a, b]


func frame_box(bb: Array) -> void:
	var w := size.x if size.x > 10 else 900.0
	var h := size.y if size.y > 10 else 700.0
	var a: Array = bb[0]
	var b: Array = bb[1]
	cx = (a[0] + b[0]) / 2.0
	cy = (a[1] + b[1]) / 2.0
	k = clampf(minf((w - 120) / maxf(1, b[0] - a[0]), (h - 160) / maxf(1, b[1] - a[1])), 4, 400)
	queue_redraw()


func frame() -> void:
	if ed.room_sel >= ed.doc.first and ed.room_sel >= 0:
		var bb: Array = ed.doc.rooms[ed.room_sel].bbox
		frame_box([bb[0], bb[1]])
	else:
		frame_box(bounds())


func focus(list: Array) -> void:
	var pts := []
	for i in list:
		pts.append_array(ed.footprint(i).pts)
	if pts.is_empty():
		return
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for p in pts:
		lo = lo.min(p)
		hi = hi.max(p)
	frame_box([[lo.x - 1.5, lo.y - 1.5], [hi.x + 1.5, hi.y + 1.5]])


# ---------------------------------------------------------------- what's drawn
func items() -> Array:
	var out := []
	for i in ed.doc.n:
		if not ed.is_shown(i) or not ed.on_active_floor(i):
			continue
		var st := ed.doc.state(i)
		if _re_shell.search(st.model):
			continue
		var f := ed.footprint(i)
		if f.z0 > ed.floor_height(0.0) + ed.cut:
			continue
		var ar := absf(_poly_area(f.pts))
		if st.locked and ar > 25:
			continue
		var room := int(ed.doc.slots[i].room)
		var high: bool = not st.locked and f.z0 > ed.floor_height(ed.doc.floor_z(room if room >= 0 else ed.doc.first)) + 1.4
		out.append({"i": i, "f": f, "area": ar, "locked": st.locked, "user_locked": bool(st.get("user_locked", false)), "high": high, "room": room, "door": str(st.model).to_lower().contains("door")})
	out.sort_custom(func(a, b):
		if a.locked != b.locked:
			return a.locked
		if a.high != b.high:
			return not a.high
		if a.f.z0 != b.f.z0:
			return a.f.z0 < b.f.z0
		return a.area > b.area)
	return out


func hit(at: Vector2, movable_only := false) -> int:
	var x := wx(at.x)
	var y := wy(at.y)
	var p := Vector2(x, y)
	var best := -1
	var best_a := INF
	var best_locked := true
	var slack := 4.0 / k
	for it in items():
		if movable_only and (it.locked or it.user_locked):
			continue
		var inside: bool = Geometry2D.is_point_in_polygon(p, PackedVector2Array(it.f.pts)) or (it.area < 0.05 and p.distance_to(_centre(it.f.pts)) < slack + 0.12)
		if not inside:
			continue
		if (best_locked and not it.locked) or (it.locked == best_locked and it.area < best_a):
			best = it.i
			best_a = it.area
			best_locked = it.locked
	return best


# ---------------------------------------------------------------- drawing helpers
func _txt(s: String, at: Vector2, col: Color, fs := 11, align := HORIZONTAL_ALIGNMENT_LEFT, w := -1.0, num := false) -> void:
	draw_string(_font_num if num else _font, at, s, align, w, fs, col)


func _tw(s: String, fs := 11, num := false) -> float:
	return (_font_num if num else _font).get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x


## A pill centred on `c`. Every pill registers its rect in _labels for the rest of the frame;
## with `avoid` a pill that would overlap an earlier pill or the chrome is skipped (zero rect).
func _pill(t: String, c: Vector2, fg: Color, bg: Color, fs := 11, num := false, avoid := false) -> Rect2:
	var w := _tw(t, fs, num) + 12
	return _pill_rect(Rect2(c.x - w / 2.0, c.y - 9, w, 18), t, fg, bg, fs, num, avoid)


func _pill_rect(r: Rect2, t: String, fg: Color, bg: Color, fs := 11, num := false, avoid := false) -> Rect2:
	if avoid and not _rect_free(r):
		return Rect2()
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(0)
	sb.anti_aliasing = false
	draw_style_box(sb, r)
	_txt(t, Vector2(r.position.x + 6, r.position.y + 13), fg, fs, HORIZONTAL_ALIGNMENT_LEFT, -1, num)
	_labels.append(r)
	return r


func _rect_free(r: Rect2) -> bool:
	if _labels.any(func(o): return o.intersects(r)):
		return false
	return not _chrome_rects().any(func(o): return o.intersects(r))


## A 4-corner polygon with its corners rounded by `r` pixels (screen space).
static func _rounded(p: PackedVector2Array, r: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	var n := p.size()
	for j in n:
		var c := p[j]
		var a := p[(j - 1 + n) % n]
		var b := p[(j + 1) % n]
		var ra := minf(r, c.distance_to(a) / 2.0)
		var rb := minf(r, c.distance_to(b) / 2.0)
		var rr := minf(ra, rb)
		if rr < 0.5:
			out.append(c)
			continue
		var p0 := c + (a - c).normalized() * rr
		var p1 := c + (b - c).normalized() * rr
		for s in 5:
			var t := s / 4.0
			out.append(p0.lerp(c, t).lerp(c.lerp(p1, t), t))
	return out


func _chrome_rects() -> Array:
	return [Rect2(0, size.y - 52, 420, 52), Rect2(size.x - 100, 0, 100, 100)]


# ---------------------------------------------------------------- drawing
func _draw() -> void:
	if ed == null:
		return
	_labels.clear()
	draw_rect(Rect2(Vector2.ZERO, size), BG)
	_draw_grid()
	# rooms: a dark floor with 6 px wall bands
	for i in ed.doc.rooms.size():
		if i < ed.doc.first:
			continue
		var bb: Array = ed.doc.rooms[i].bbox
		var r := Rect2(sx(bb[0][0]), sy(bb[1][1]), (bb[1][0] - bb[0][0]) * k, (bb[1][1] - bb[0][1]) * k)
		draw_rect(r, ROOM_FILL)
	for i in ed.doc.rooms.size():
		if i < ed.doc.first:
			continue
		var bb: Array = ed.doc.rooms[i].bbox
		var on := ed.room_sel == i
		var r := Rect2(sx(bb[0][0]), sy(bb[1][1]), (bb[1][0] - bb[0][0]) * k, (bb[1][1] - bb[0][1]) * k)
		if show_rooms or on:
			draw_rect(r.grow(3), WALL, false, 6.0)
		if on:
			var col := Color(RoomDoc.ROOM_COLORS[i % RoomDoc.ROOM_COLORS.size()])
			draw_rect(r.grow(0.5), Color(col, 0.85), false, 1.0)
		if r.size.x > 70 and r.size.y > 34:
			var nm := ed.doc.room_name(i)
			_txt(nm, r.position + Vector2(10, 20), TEXT2 if not on else TEXT, 12, HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 20)
			var sz := "%.1f × %.1f m" % [bb[1][0] - bb[0][0], bb[1][1] - bb[0][1]]
			if bb[0][2] > 0.3:
				sz += " · floor %.1f m" % ed.doc.floor_z(i)
			_txt(sz, r.position + Vector2(10, 35), TEXT3, 11, HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 20, true)
	if ed.active_floor == 1:
		var open_cells: Array = ed.doc.source.get("upper_openings", [])
		for xy in ed.doc.source.get("upper_cells", []):
			var x := float(xy[0]) * 4.0
			var y := float(xy[1]) * 4.0
			var deck := Rect2(sp(Vector2(x - 2.0, y + 4.0)), Vector2(4.0 * k, 4.0 * k))
			draw_rect(deck.grow(-1.0), Color(CYAN, 0.05 if open_cells.has(xy) else 0.17))
			draw_rect(deck, Color(CYAN, 0.33), false, 1.0)
	if show_rooms and ed.active_floor == 0 and ed.plan_rooms.size() > 1:
		for i in ed.plan_rooms.size():
			var cell: Vector2i = ed.plan_rooms[i].cells.keys()[0]
			_pill("Room %d" % (i + 1), sp(Vector2(cell.x * 4.0, cell.y * 4.0 + 2.0)), TEXT2, GLASS, 11, true)
	_draw_door()
	# props
	var its := items()
	var label_list := []
	for it in its:
		var p := PackedVector2Array()
		for q in it.f.pts:
			p.append(sp(q))
		var on := ed.is_sel(it.i)
		var hov: bool = hover == it.i
		var base := Color("3a404c") if it.locked else (AMBER if it.door else _room_col(it.room))
		var rp := _rounded(p, 3.0)
		var closed := rp.duplicate()
		closed.append(rp[0])
		if it.high and not on:
			_dashed_poly(closed, Color(base, 0.45), 1.25)
			continue
		var fill := Color(PINK, 0.22) if on else (Color("1d2027") if it.locked else Color(base, 0.30 if ed.doc.edits.has(it.i) else 0.20))
		if absf(_poly_area_px(p)) > 0.5:
			draw_colored_polygon(rp, fill)
		var line := PINK if on else (Color(1, 1, 1, 0.55) if hov else (Color("4a5160") if it.locked else Color(base.lightened(0.15), 0.85)))
		draw_polyline(closed, line, 2.0 if on else (1.5 if hov else 1.0), true)
		if not it.locked and it.area * k * k > 160:
			var m := (p[2] + p[3]) / 2.0
			var c := _centre(p)
			draw_line(c + (m - c) * 0.6, m - (m - c).normalized() * 3.0, Color.WHITE if on else Color(base.lightened(0.3), 0.6), 1.5, true)
		if not it.locked and k > 28:
			var w := p[0].distance_to(p[1])
			var h := p[0].distance_to(p[3])
			if maxf(w, h) >= 40.0 and minf(w, h) >= 14.0:
				label_list.append([it, _centre(p), on, maxf(w, h)])
	# labels on pills, biggest first, never overlapping each other, other pills or the chrome
	label_list.sort_custom(func(a, b): return a[3] > b[3])
	for L in label_list:
		var name := ed.doc.label_of(ed.doc.state(L[0].i).model)
		var maxw: float = L[3] - 4.0
		if _tw(name, 11) + 12 > maxw:
			while name.length() > 3 and _tw(name + "…", 11) + 12 > maxw:
				name = name.left(-1)
			name = name.strip_edges() + "…"
		if _tw(name, 11) + 12 > maxw or name.length() < 4:
			continue
		if _pill(name, L[1], Color.WHITE if L[2] else TEXT, Color(PINK, 0.9) if L[2] else Color("0b0c10cc"), 11, false, true).size.x <= 0.0:
			continue
	# generator preview
	for g in ed.ghosts:
		_draw_ghost(g.model, Vector2(g.x, g.y), g.yaw, g.get("ok", true) != false)
	# wall tool preview
	if wall_tool and wall_tool.active:
		var w_pieces := wall_tool.preview_pieces()
		var ok := ed.doc.spares().size() >= w_pieces.size()
		for pc in w_pieces:
			_draw_ghost(str(pc.model), Vector2(float(pc.x), float(pc.y)), float(pc.yaw), ok)
		var pts := wall_tool.preview_points()
		if pts.size() >= 2:
			var sp_pts := PackedVector2Array()
			for pt in pts:
				sp_pts.append(sp(pt))
			draw_polyline(sp_pts, CYAN if ok else RED, 2.0, true)
		for pt in pts:
			draw_circle(sp(pt), 4.0, PINK)
		if wall_tool.cursor_info.has("point"):
			var cp: Vector2 = wall_tool.cursor_info.point
			if wall_tool.cursor_info.get("snapped_end", false):
				draw_arc(sp(cp), 8.0, 0.0, TAU, 20, GREEN, 2.0, true)
			if float(wall_tool.cursor_info.get("length", 0.0)) > 0.0:
				var ang := float(wall_tool.cursor_info.get("angle_deg", 0.0))
				var lbl := "%.1f m · %d° · %d pcs" % [float(wall_tool.cursor_info.length), roundi(ang), w_pieces.size()]
				_pill(lbl, sp(cp) + Vector2(0, -18), Color.WHITE, Color(PINK, 0.9) if ok else Color(RED, 0.9), 11, true)
	# placement ghost
	if not _place.is_empty() and _place.get("at") != null:
		var w3 := _placement_anchor(_place.at)
		var gp := Vector2(w3.x, w3.y)
		var ok := ed.doc.spares().size() >= _placement_cost() and ed.floor_allows_anchor(w3.x, w3.y)
		var yaw := float(_place.yaw)
		if _place.has("members"):
			for member in _place.members:
				var offset := Editor.furnishing_offset(member, yaw)
				_draw_ghost(member.model, gp + Vector2(offset.x, offset.y), yaw + float(member.yaw), ok, float(member.scale[0]))
		else:
			_draw_ghost(_place.model, gp, yaw, ok, _place.get("scale", Vector2.ONE).x)
		var target := " · Free" if _free_placement else (" · " + _support_name if not _support_name.is_empty() else "")
		_pill(ed.slot_budget(_placement_cost()) + target, sp(gp) + Vector2(0, 22), TEXT, GLASS, 11, true)
	_sync_surface_btn()
	# generator area
	var A = area if area != null else gen_area
	if A != null:
		var r := Rect2(sx(A[0]), sy(A[3]), (A[2] - A[0]) * k, (A[3] - A[1]) * k)
		draw_rect(r, Color(CYAN, 0.05))
		_dashed_poly(PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y), r.position]), CYAN, 1.5, 6, 4)
		_pill("%.2f × %.2f m" % [A[2] - A[0], A[3] - A[1]], r.position + Vector2(r.size.x / 2.0, -14), Color("0b0c10"), CYAN, 11, true)
	_draw_selection()
	# marquee / area being drawn
	if not drag.is_empty() and (drag.type == "marquee" or drag.type == "area") and drag.get("moving", false):
		var col := CYAN if drag.type == "area" else PINK
		var r := Rect2(drag.x0, Vector2.ZERO).expand(drag.x1)
		draw_rect(r, Color(col, 0.08))
		draw_rect(r, col, false, 1.0)
	if drag.get("type", "") == "brush":
		var points: PackedVector2Array = drag.points
		for i in range(1, points.size()):
			draw_line(sp(points[i - 1]), sp(points[i]), Color(CYAN, 0.13), brush_radius * k * 2.0, true)
		draw_circle(sp(points[-1]), brush_radius * k, Color(CYAN, 0.25))
		draw_arc(sp(points[-1]), brush_radius * k, 0, TAU, 28, CYAN, 1.0, true)
	if measure_mode and not measure_points.is_empty():
		var a := measure_points[0]
		var b := measure_points[1] if measure_points.size() == 2 else Vector2(_cursor if _cursor != null else a)
		if measure_points.size() == 1 and ed.snap and not Input.is_key_pressed(KEY_ALT):
			b = b.snapped(Vector2.ONE * _snap_m())
		draw_line(sp(a), sp(b), CYAN, 2.0, true)
		draw_circle(sp(a), 3.0, CYAN)
		draw_circle(sp(b), 3.0, CYAN)
		_pill("%.2f m" % a.distance_to(b), (sp(a) + sp(b)) * 0.5 + Vector2(0, -14), CYAN, GLASS, 12, true)
	_draw_readout()


func _room_col(room: int) -> Color:
	if room < 0:
		return PROP
	return Color(RoomDoc.ROOM_COLORS[room % RoomDoc.ROOM_COLORS.size()]).lerp(PROP, 0.35)


func _draw_grid() -> void:
	var levels := [[0.5, Color(0.62, 0.66, 0.74, 0.05)], [4.0, Color(0.62, 0.66, 0.74, 0.11)]]
	for lv in levels:
		var step: float = lv[0]
		var col: Color = lv[1]
		var px := step * k
		if px < 7.0:
			continue
		col.a *= clampf((px - 7.0) / 10.0, 0.0, 1.0)
		var x := floorf(wx(0) / step) * step
		while x <= wx(size.x):
			draw_line(Vector2(sx(x), 0), Vector2(sx(x), size.y), col)
			x += step
		var y := floorf(wy(size.y) / step) * step
		while y <= wy(0):
			draw_line(Vector2(0, sy(y)), Vector2(size.x, sy(y)), col)
			y += step
	draw_line(Vector2(sx(0), 0), Vector2(sx(0), size.y), Color(AX_Y, 0.45), 1.0)
	draw_line(Vector2(0, sy(0)), Vector2(size.x, sy(0)), Color(AX_X, 0.45), 1.0)


func _draw_ghost(model: String, at: Vector2, yaw: float, ok: bool, xy_scale := 1.0) -> void:
	var b := ed.models.box(model)
	var c := cos(yaw)
	var s := sin(yaw)
	var pts := PackedVector2Array()
	for q in [Vector2(b.position.x, b.position.y), Vector2(b.end.x, b.position.y), Vector2(b.end.x, b.end.y), Vector2(b.position.x, b.end.y)]:
		pts.append(sp(at + Vector2(q.x * c - q.y * s, q.x * s + q.y * c) * xy_scale))
	var col := CYAN if ok else RED
	var rp := _rounded(pts, 3.0)
	if absf(_poly_area_px(pts)) > 0.5:
		draw_colored_polygon(rp, Color(col, 0.18))
	var cl := rp.duplicate()
	cl.append(rp[0])
	draw_polyline(cl, Color(col, 0.9), 1.25, true)
	draw_line(_centre(pts), (pts[2] + pts[3]) / 2.0, Color(col, 0.9), 1.25, true)


func _draw_selection() -> void:
	handle = null
	if ed.sel.is_empty():
		return
	var pts := []
	for i in ed.sel:
		if ed.is_shown(i):
			pts.append_array(ed.footprint(i).pts)
	if pts.is_empty():
		return
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for p in pts:
		lo = lo.min(p)
		hi = hi.max(p)
	var X0 := sx(lo.x)
	var X1 := sx(hi.x)
	var Y0 := sy(hi.y)
	var Y1 := sy(lo.y)
	if ed.sel.size() > 1:
		var r := Rect2(X0 - 5, Y0 - 5, X1 - X0 + 10, Y1 - Y0 + 10)
		_dashed_poly(PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y), r.position]), Color(PINK, 0.7), 1.0, 4, 4)
	if not ed.movable_sel().is_empty():
		var hp := Vector2((X0 + X1) / 2, Y0 - 24)
		handle = hp
		draw_line(Vector2(hp.x, Y0 - 5), hp + Vector2(0, 9), Color(PINK, 0.8), 1.25, true)
		draw_circle(hp, 9, Color("16181e"))
		draw_arc(hp, 9, 0, TAU, 28, PINK, 1.5, true)
		draw_arc(hp, 4.5, -2.4, 1.6, 14, PINK, 1.5, true)
	# distances to the room's walls
	var c := (lo + hi) / 2.0
	var r := ed.doc.room_at(c.x, c.y)
	if r >= 0 and k > 12:
		var a: Array = ed.doc.rooms[r].bbox[0]
		var b: Array = ed.doc.rooms[r].bbox[1]
		_dim(Vector2(a[0], c.y), Vector2(lo.x, c.y), lo.x - a[0])
		_dim(Vector2(hi.x, c.y), Vector2(b[0], c.y), b[0] - hi.x)
		_dim(Vector2(c.x, a[1]), Vector2(c.x, lo.y), lo.y - a[1])
		_dim(Vector2(c.x, hi.y), Vector2(c.x, b[1]), b[1] - hi.y)
	if ed.sel.size() == 1:
		var f := ed.footprint(ed.sel[0])
		var t := "%.2f × %.2f m" % [f.w, f.d]
		var w := _tw(t, 11, true) + 12
		var pr := Rect2((X0 + X1) / 2.0 - w / 2.0, Y1 + 7, w, 18)
		# never on top of another pill (e.g. the Front door pill): stack 4 px below it instead
		if not _rect_free(pr):
			var below := pr
			for o in _labels:
				if o.intersects(below):
					below.position.y = o.end.y + 4.0
					break
			if _rect_free(below):
				pr = below
		_pill_rect(pr, t, Color.WHITE, Color(PINK, 0.85), 11, true, true)


func _dim(p1: Vector2, p2: Vector2, d: float) -> void:
	if d < 0.01:
		return
	var a := sp(p1)
	var b := sp(p2)
	draw_dashed_line(a, b, Color(CYAN, 0.6), 1.0, 3.0)
	# label sits just off the line, on the same side for every dimension, and yields to other pills
	var dir := (b - a).normalized()
	var off := Vector2(0, -14) if absf(dir.x) >= absf(dir.y) else Vector2(14, 0)
	_pill("%.2f m" % d, (a + b) / 2.0 + off, CYAN, Color("0b0c10e6"), 11, true, true)


func _draw_door() -> void:
	if ed.doc.kind != "building" or ed.active_floor == 1:
		return
	var dw = RoomBuild.find_doorway(ed.doc)
	if dw == null:
		return
	var yawr := deg_to_rad(dw.yaw)
	var along := Vector2(cos(yawr), sin(yawr))
	var n := Vector2(dw.normal[0], dw.normal[1]).normalized()
	var q := Vector2(dw.local[0], dw.local[1])
	# the opening, cut into the wall band
	draw_line(sp(q - along * RoomDoc.DOOR_W / 2.0), sp(q + along * RoomDoc.DOOR_W / 2.0), GREEN, 4.0)
	# an arrow outside pointing in
	var tail := sp(q + n * 2.6)
	var tip := sp(q + n * 0.35)
	draw_line(tail, tip, Color(GREEN, 0.9), 2.0, true)
	var a := (tip - tail).angle()
	draw_colored_polygon(PackedVector2Array([tip, tip - Vector2.from_angle(a - 0.5) * 11, tip - Vector2.from_angle(a + 0.5) * 11]), GREEN)
	var side := Vector2(along.x, -along.y)
	var lp := (tail + tip) / 2.0 + side * (_tw("Front door", 11) / 2.0 + 18.0)
	_pill("Front door", lp, Color("0b0c10"), UITheme.ACCENT, 11)


func _draw_readout() -> void:
	var m := 100.0
	for v in [0.1, 0.25, 0.5, 1.0, 2.0, 5.0, 10.0, 20.0, 50.0, 100.0]:
		if v * k >= 48.0:
			m = v
			break
	var bar := m * k
	var lbl := ("%d m" % int(m)) if m >= 1.0 else ("%d cm" % int(roundf(m * 100.0)))
	var parts := []
	if _cursor != null:
		parts = [["X", AX_X], ["%.2f" % _cursor.x, TEXT], ["Y", AX_Y], ["%.2f" % _cursor.y, TEXT]]
	var fs := 11
	var w := 12.0 + bar + 8.0 + _tw(lbl, fs, true) + 12.0
	var tp := 0.0
	for j in parts.size():
		tp += _tw(parts[j][0], fs, true) + (4.0 if j % 2 == 0 else 10.0)
	if not parts.is_empty():
		w += 13.0 + tp
	var r := Rect2(12, size.y - 12 - 28, w, 28)
	draw_style_box(_glass, r)
	var y := r.position.y + 14
	var x := r.position.x + 12
	draw_line(Vector2(x, y + 3), Vector2(x + bar, y + 3), TEXT2, 1.5)
	draw_line(Vector2(x, y - 1), Vector2(x, y + 5), TEXT2, 1.5)
	draw_line(Vector2(x + bar, y - 1), Vector2(x + bar, y + 5), TEXT2, 1.5)
	x += bar + 8
	_txt(lbl, Vector2(x, y + 4), TEXT2, fs, HORIZONTAL_ALIGNMENT_LEFT, -1, true)
	x += _tw(lbl, fs, true) + 12
	if parts.is_empty():
		return
	draw_line(Vector2(x, r.position.y + 7), Vector2(x, r.end.y - 7), GLASS_LINE, 1.0)
	x += 13
	for j in parts.size():
		_txt(parts[j][0], Vector2(x, y + 4), parts[j][1], fs, HORIZONTAL_ALIGNMENT_LEFT, -1, true)
		x += _tw(parts[j][0], fs, true) + (4.0 if j % 2 == 0 else 10.0)


func _dashed_poly(p: PackedVector2Array, col: Color, w: float, dash := 3.0, gap := 3.0) -> void:
	for j in p.size() - 1:
		draw_dashed_line(p[j], p[j + 1], col, w, dash, true)


static func _poly_area(p: Array) -> float:
	var a := 0.0
	for j in p.size():
		var p1: Vector2 = p[j]
		var p2: Vector2 = p[(j + 1) % p.size()]
		a += p1.x * p2.y - p2.x * p1.y
	return a / 2.0


static func _poly_area_px(p: PackedVector2Array) -> float:
	return _poly_area(Array(p))


static func _centre(p) -> Vector2:
	var c := Vector2.ZERO
	for q in p:
		c += q
	return c / maxf(1, p.size())


# ---------------------------------------------------------------- input
func _input(e: InputEvent) -> void:
	if ed == null or not is_visible_in_tree() or _place.is_empty():
		return
	if e is InputEventKey:
		var ke := e as InputEventKey
		if ke.keycode == KEY_ALT:
			_free_placement = ke.pressed
			queue_redraw()
		if not ke.pressed or ke.echo:
			return
		# Tab always switches 3D / Plan; N picks which surface the prop lands on (also the Surface button).
		if ke.keycode == KEY_N and not (ke.ctrl_pressed or ke.meta_pressed or ke.alt_pressed) and can_cycle_support():
			cycle_support(-1 if ke.shift_pressed else 1)
			get_viewport().set_input_as_handled()
		elif ke.keycode == KEY_R:
			_place.yaw = float(_place.yaw) + (-PI / 2.0 if ke.shift_pressed else PI / 2.0)
			queue_redraw()
			get_viewport().set_input_as_handled()
		elif ke.keycode == KEY_ESCAPE and _place.mode == "click":
			_end_place(false)
			get_viewport().set_input_as_handled()
	elif e is InputEventMouseButton and _place.get("at") != null:
		var mb := e as InputEventMouseButton
		if mb.pressed and (mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN):
			var stp := deg_to_rad(1.0 if _free_placement else _snap_deg())
			_place.yaw = float(_place.yaw) + (stp if mb.button_index == MOUSE_BUTTON_WHEEL_UP else -stp)
			queue_redraw()
			get_viewport().set_input_as_handled()


func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseButton:
		var mb := e as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			if mb.pressed:
				var x := wx(mb.position.x)
				var y := wy(mb.position.y)
				k = clampf(k * (1.15 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.15), 4, 400)
				cx = x - (mb.position.x - size.x / 2) / k
				cy = y + (mb.position.y - size.y / 2) / k
				queue_redraw()
			accept_event()
			return
		if mb.pressed:
			grab_focus()
			if mb.double_click and mb.button_index == MOUSE_BUTTON_LEFT and _place.is_empty() and not sampling_prop and not (wall_tool and wall_tool.active):
				var i := hit(mb.position)
				if i >= 0:
					ed.select([i])
					focus([i])
				return
			_down(mb)
		else:
			_up(mb)
		accept_event()
	elif e is InputEventMouseMotion:
		_move(e as InputEventMouseMotion)


func _down(mb: InputEventMouseButton) -> void:
	var at := mb.position
	if sampling_prop and mb.button_index == MOUSE_BUTTON_LEFT:
		var slot := hit(at, true)
		if slot >= 0:
			var prop := ed.doc.state(slot)
			begin_place_ghost(prop.model, ed.yaw_of(slot), Vector2(prop.scale[0], prop.scale[1]), true)
			_place.at = at
			queue_redraw()
		return
	if sampling_prop and mb.button_index == MOUSE_BUTTON_RIGHT:
		set_eyedropper(false)
		return
	if not _place.is_empty() and _place.mode == "click":
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_place.at = at
			var placed := _commit_place()
			# Same rule as the 3D view: one click = one prop unless Keep placing is on or Shift is held.
			if placed and not (mb.shift_pressed or ed.keep_placing):
				_end_place(true)
			elif not placed and not (_place.get("repeat", false) or ed.keep_placing):
				_end_place(false)
			return
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			_end_place(false)
			return
	if mb.button_index == MOUSE_BUTTON_RIGHT or mb.button_index == MOUSE_BUTTON_MIDDLE or (mb.button_index == MOUSE_BUTTON_LEFT and space):
		drag = {"type": "pan", "p": at, "cx": cx, "cy": cy}
		mouse_default_cursor_shape = Control.CURSOR_DRAG
		return
	if mb.button_index != MOUSE_BUTTON_LEFT:
		if wall_tool and wall_tool.active and mb.button_index == MOUSE_BUTTON_RIGHT:
			if not wall_tool.pop_point():
				wall_tool.cancel()
			queue_redraw()
		return
	if wall_tool and wall_tool.active:
		var w3 := to_world(at)
		wall_tool.update_hover(Vector2(w3.x, w3.y), mb.shift_pressed, mb.ctrl_pressed)
		if wall_tool.cursor_info.has("point"):
			if mb.double_click and wall_tool.points.size() >= 1:
				var pt: Vector2 = wall_tool.cursor_info.point
				if wall_tool.points[-1].distance_to(pt) >= 0.25:
					wall_tool.add_point(pt)
				finish_wall_tool()
			else:
				wall_tool.add_point(wall_tool.cursor_info.point)
				wall_tool.update_hover(wall_tool.cursor_info.point, mb.shift_pressed, mb.ctrl_pressed)
		queue_redraw()
		return
	if measure_mode:
		var point := Vector2(wx(at.x), wy(at.y))
		if ed.snap and not mb.alt_pressed:
			point = point.snapped(Vector2.ONE * _snap_m())
		if measure_points.size() >= 2:
			measure_points.clear()
		measure_points.append(point)
		queue_redraw()
		return
	if on_brush.is_valid():
		drag = {"type": "brush", "points": PackedVector2Array([Vector2(wx(at.x), wy(at.y))])}
		queue_redraw()
		return
	if on_area.is_valid():
		drag = {"type": "area", "x0": at, "x1": at}
		return
	if handle != null and at.distance_to(handle) < 12:
		var list := ed.movable_sel()
		var c := Vector2.ZERO
		for i in list:
			c += Vector2(ed.objs[i].position.x, ed.objs[i].position.y) / list.size()
		var from := {}
		for i in list:
			from[i] = ed.objs[i].transform
		drag = {"type": "rotate", "c": c, "a0": atan2(wy(at.y) - c.y, wx(at.x) - c.x), "list": list, "from": from}
		return
	var add := mb.shift_pressed or mb.ctrl_pressed
	var i := hit(at, true)
	if i >= 0:
		var was := ed.is_sel(i)
		if not was:
			ed.select_slot_or_group(i, "add" if add else "set", mb.alt_pressed)
		var from := {}
		for j in ed.movable_sel():
			from[j] = ed.objs[j].position
		drag = {"type": "move", "x0": at, "slot": i, "toggle": add and was, "from": from, "clone": mb.alt_pressed}
		return
	if mb.alt_pressed:
		drag = {"type": "pan", "p": at, "cx": cx, "cy": cy}
		mouse_default_cursor_shape = Control.CURSOR_DRAG
		return
	drag = {"type": "marquee", "x0": at, "x1": at, "add": add}


func _move(mm: InputEventMouseMotion) -> void:
	var at := mm.position
	_cursor = Vector2(wx(at.x), wy(at.y))
	if wall_tool and wall_tool.active:
		wall_tool.update_hover(_cursor, mm.shift_pressed, mm.ctrl_pressed)
		mouse_default_cursor_shape = Control.CURSOR_CROSS
		queue_redraw()
		return
	if not _place.is_empty() and _place.mode == "click":
		_place.at = at
	if drag.is_empty():
		var i := hit(at)
		if i != hover:
			hover = i
		queue_redraw()
		var on_handle: bool = handle != null and at.distance_to(handle) < 12
		mouse_default_cursor_shape = Control.CURSOR_CROSS if (measure_mode or sampling_prop or on_brush.is_valid() or on_area.is_valid() or not _place.is_empty()) else (Control.CURSOR_POINTING_HAND if on_handle else (Control.CURSOR_MOVE if i >= 0 and ed.doc.movable(i) and not ed.is_user_locked(i) else Control.CURSOR_ARROW))
		if i >= 0 and _place.is_empty() and not sampling_prop:
			var st := ed.doc.state(i)
			hover_tip.emit("%s\n%s" % [ed.doc.label_of(st.model), "Locked: unlock it in the props list to move it" if st.get("user_locked", false) else ("Part of the building" if st.locked else "Click to select · drag to move")], at)
		else:
			hover_tip.emit("", Vector2.ZERO)
		return
	hover_tip.emit("", Vector2.ZERO)
	match drag.type:
		"brush":
			var p := Vector2(wx(at.x), wy(at.y))
			var points: PackedVector2Array = drag.points
			if p.distance_to(points[-1]) >= 0.12:
				points.append(p)
				drag.points = points
			queue_redraw()
		"pan":
			cx = drag.cx - (at.x - drag.p.x) / k
			cy = drag.cy + (at.y - drag.p.y) / k
			queue_redraw()
		"marquee", "area":
			drag.x1 = at
			drag["moving"] = at.distance_to(drag.x0) > 4
			queue_redraw()
		"move":
			if not drag.get("moving", false) and at.distance_to(drag.x0) < 4:
				return
			if not drag.get("moving", false):
				drag["moving"] = true
				ed.begin("Move" if drag.from.size() == 1 else "Move %d props" % drag.from.size())
				if drag.clone:
					_clone_for_drag()
				for j in drag.from:
					ed.dragging[j] = true
			var dx: float = (at.x - drag.x0.x) / k
			var dy: float = -(at.y - drag.x0.y) / k
			if ed.snap and not mm.ctrl_pressed:
				var s := _snap_m()
				var o: Vector3 = drag.from.get(drag.slot, drag.from.values()[0])
				dx = snappedf(o.x + dx, s) - o.x
				dy = snappedf(o.y + dy, s) - o.y
			for j in drag.from:
				var o: Vector3 = drag.from[j]
				ed.objs[j].position = Vector3(o.x + dx, o.y + dy, o.z)
			ed.slots_changed.emit([])
			queue_redraw()
		"rotate":
			if not drag.get("moving", false):
				drag["moving"] = true
				ed.begin("Turn" if drag.from.size() == 1 else "Turn %d props" % drag.from.size())
			var a: float = atan2(wy(at.y) - drag.c.y, wx(at.x) - drag.c.x) - drag.a0
			a = wrapf(a, -PI, PI)
			if ed.snap and not mm.ctrl_pressed:
				a = snappedf(a, deg_to_rad(_snap_deg()))
			var q := Basis(Vector3(0, 0, 1), a)
			for j in drag.from:
				var xf: Transform3D = drag.from[j]
				var g := ed.objs[j]
				if drag.list.size() > 1:
					var rel := Vector3(xf.origin.x - drag.c.x, xf.origin.y - drag.c.y, 0)
					var r := q * rel
					g.position = Vector3(drag.c.x + r.x, drag.c.y + r.y, xf.origin.z)
				g.transform.basis = q * xf.basis
			hover_tip.emit("%+d°" % roundi(rad_to_deg(a)), at)
			ed.slots_changed.emit([])
			queue_redraw()


## Alt+drag: copy the selection into spare slots where it stands, then drag the copies.
func _clone_for_drag() -> void:
	var used := {}
	var from := {}
	var lead := -1
	for i in drag.from:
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
		if i == drag.slot:
			lead = j
	if from.is_empty():
		ed.toast.emit("No spare slots left to copy into. Delete props you don't need to free slots.", "warn", 5000, false)
		drag.clone = false
		return
	drag.from = from
	drag.slot = lead if lead >= 0 else from.keys()[0]
	ed.select(from.keys())


func _up(mb: InputEventMouseButton) -> void:
	var d := drag
	drag = {}
	mouse_default_cursor_shape = Control.CURSOR_ARROW
	if d.is_empty():
		return
	match d.type:
		"brush":
			var brush := on_brush
			on_brush = Callable()
			if brush.is_valid():
				brush.call(d.points)
		"area":
			var cb := on_area
			on_area = Callable()
			if d.get("moving", false):
				var r := Rect2(d.x0, Vector2.ZERO).expand(d.x1)
				var v := [wx(r.position.x), wy(r.end.y), wx(r.end.x), wy(r.position.y)]
				if ed.snap:
					var s := _snap_m()
					v = v.map(func(t): return snappedf(t, s))
				cb.call(v)
			else:
				cb.call(null)
		"marquee":
			if not d.get("moving", false):
				if not d.add:
					ed.select([])
			else:
				var r := Rect2(d.x0, Vector2.ZERO).expand(d.x1)
				var lo := Vector2(wx(r.position.x), wy(r.end.y))
				var hi := Vector2(wx(r.end.x), wy(r.position.y))
				var hits := []
				for it in items():
					if it.locked or it.user_locked or not ed.doc.movable(it.i):
						continue
					if it.f.pts.all(func(p): return p.x >= lo.x and p.x <= hi.x and p.y >= lo.y and p.y <= hi.y):
						hits.append(it.i)
				ed.select(hits, "add" if d.add else "set")
		"move":
			if d.get("moving", false):
				ed.dragging.clear()
				ed.commit_nodes(d.from.keys())
				ed.select(d.from.keys() if d.get("clone", false) else ed.sel.duplicate())
			elif d.toggle:
				ed.select([d.slot], "remove")
			elif not (mb.shift_pressed or mb.ctrl_pressed) and ed.sel.size() > 1:
				ed.select([d.slot])
		"rotate":
			hover_tip.emit("", Vector2.ZERO)
			if d.get("moving", false):
				ed.commit_nodes(d.from.keys())
	queue_redraw()


func finish_wall_tool() -> bool:
	if not wall_tool or not wall_tool.active:
		return false
	var res := WallTool.commit(ed, wall_tool.points, wall_tool.height_key, wall_tool.finish, wall_tool.z)
	if res.ok:
		wall_tool.cancel()
		queue_redraw()
		return true
	if wall_tool.points.size() < 2:
		ed.toast.emit("Click at least two points to place a wall, or press Esc to cancel.", "warn", 3200, false)
	return false


func begin_measure() -> void:
	cancel_place_ghost()
	cancel_plan_tool()
	measure_mode = true
	mouse_default_cursor_shape = Control.CURSOR_CROSS
	queue_redraw()


func draw_brush(radius: float, cb: Callable) -> void:
	cancel_place_ghost()
	cancel_plan_tool()
	brush_radius = radius
	on_brush = cb
	mouse_default_cursor_shape = Control.CURSOR_CROSS
	queue_redraw()


func cancel_plan_tool() -> bool:
	if not measure_mode and not on_brush.is_valid() and not on_area.is_valid():
		return false
	measure_mode = false
	measure_points.clear()
	on_area = Callable()
	on_brush = Callable()
	if drag.get("type", "") in ["area", "brush"]:
		drag.clear()
	mouse_default_cursor_shape = Control.CURSOR_ARROW
	queue_redraw()
	return true


func draw_area(cb: Callable) -> void:
	cancel_plan_tool()
	on_area = cb
	mouse_default_cursor_shape = Control.CURSOR_CROSS
	queue_redraw()


func _process(_dt: float) -> void:
	if not _place.is_empty() and _place.mode == "drag" and Time.get_ticks_msec() - int(_place.seen) > 150:
		_end_place(false, false)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_free_placement = false
	if what == NOTIFICATION_MOUSE_EXIT:
		_cursor = null
		hover_tip.emit("", Vector2.ZERO)
		if hover >= 0:
			hover = -1
		if not _place.is_empty() and _place.mode == "click":
			_place.at = null
		queue_redraw()
	elif what == NOTIFICATION_RESIZED:
		queue_redraw()
	elif what == NOTIFICATION_DRAG_END:
		if not _place.is_empty() and _place.mode == "drag":
			_end_place(false, false)


# ---------------------------------------------------------------- placement ghost (library)
## Click-to-place: a ghost footprint of `model` follows the mouse; a left click puts it down (Shift+click
## keeps placing), R / the wheel turn it, Esc or a right click cancels. Emits placement_ended.
func begin_place_ghost(model: String, yaw := 0.0, model_scale := Vector2.ONE, repeat := false) -> void:
	if model == "":
		return
	cancel_plan_tool()
	set_eyedropper(false)
	_end_place(false, false)
	_free_placement = Input.is_key_pressed(KEY_ALT)
	_place = {"model": model, "yaw": yaw, "scale": model_scale, "repeat": repeat, "mode": "click", "at": null, "seen": Time.get_ticks_msec()}
	if not ed.models.has(model):
		ed.models.request(model)
	grab_focus()
	queue_redraw()


func begin_set_ghost(label: String, members: Array) -> void:
	if members.is_empty():
		return
	begin_place_ghost(members[0].model)
	_place["set_label"] = label
	_place["members"] = members
	for member in members:
		if not ed.models.has(member.model):
			ed.models.request(member.model)
	queue_redraw()


func _placement_cost() -> int:
	return _place.get("members", [null]).size()


func set_eyedropper(enabled: bool) -> void:
	sampling_prop = enabled
	mouse_default_cursor_shape = Control.CURSOR_CROSS if enabled else Control.CURSOR_ARROW
	if enabled:
		_end_place(false)


func cancel_place_ghost() -> void:
	set_eyedropper(false)
	_end_place(false)


func can_cycle_support() -> bool:
	return _place.get("mode", "") == "click" and not _place.has("members")


var _support_count := 0
var _surface_btn: Button


## Step through the floor and the surfaces stacked under the cursor (N / Shift+N / the Surface button).
func cycle_support(step: int) -> void:
	_support_index += step
	queue_redraw()


## The docked Surface button: shown only while click-placing one model in Plan, naming where it lands.
func _sync_surface_btn() -> void:
	var show := can_cycle_support() and not _free_placement
	if _surface_btn == null:
		if not show:
			return
		_surface_btn = UITheme.button("", "Small", "Which surface the prop lands on here: the floor, or a prop or roof under the cursor.\nClick or press N for the next surface · Shift+N goes back.")
		_surface_btn.focus_mode = Control.FOCUS_NONE
		_surface_btn.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
		_surface_btn.position = Vector2(12, size.y - 44)
		_surface_btn.pressed.connect(func(): cycle_support(1))
		add_child(_surface_btn)
	_surface_btn.visible = show
	if not show:
		return
	_surface_btn.position = Vector2(12, size.y - _surface_btn.size.y - 12)
	var where := _support_name if not _support_name.is_empty() else "Floor"
	if _support_count == 0:
		_surface_btn.text = "Lands on: %s" % where
		_surface_btn.disabled = true
	else:
		var index := posmod(_support_index, _support_count + 1)
		_surface_btn.text = "Lands on: %s  (%d of %d) · N" % [where, index + 1, _support_count + 1]
		_surface_btn.disabled = false


func is_placing() -> bool:
	return not _place.is_empty()


func _placement_anchor(at: Vector2) -> Vector3:
	var anchor := to_world(at)
	_support_name = ""
	if _free_placement:
		return anchor
	if ed.snap:
		anchor.x = snappedf(anchor.x, _snap_m())
		anchor.y = snappedf(anchor.y, _snap_m())
	if _place.has("members"):
		return anchor
	_support_count = 0
	if support_query.is_valid():
		var supports: Array = support_query.call(anchor)
		_support_count = supports.size()
		var index := posmod(_support_index, supports.size() + 1)
		if index > 0:
			var surface: Dictionary = supports[index - 1]
			anchor.z = float(surface.z)
			_support_name = "%s · %.2f m" % [str(surface.label), anchor.z]
	anchor.z -= ed.placement_bottom(_place.model, _place.get("scale", Vector2.ONE))
	return anchor


func _commit_place() -> bool:
	if _place.is_empty() or _place.get("at") == null:
		return false
	var anchor := _placement_anchor(_place.at)
	if not ed.floor_allows_anchor(anchor.x, anchor.y):
		ed.toast.emit("This point has no upper floor tile.", "warn", 3000, false)
		return false
	if _place.has("members"):
		return ed.stamp_furnishing_set(_place.set_label, _place.members, anchor, float(_place.yaw))
	return View3D.place_with_yaw(ed, _place.model, anchor, float(_place.yaw), _place.get("scale", Vector2.ONE), false) >= 0


func _end_place(placed: bool, notify := true) -> void:
	if _place.is_empty():
		return
	var was_click: bool = _place.mode == "click"
	_place = {}
	_free_placement = false
	_support_index = 0
	queue_redraw()
	if notify and was_click:
		placement_ended.emit(placed)


# ---------------------------------------------------------------- drop from the library
func _can_drop_data(at: Vector2, data: Variant) -> bool:
	if typeof(data) != TYPE_DICTIONARY or not data.has("model"):
		return false
	if sampling_prop:
		set_eyedropper(false)
	if _place.is_empty() or _place.model != data.model or _place.mode != "drag":
		cancel_plan_tool()
		_end_place(false, false)
		_place = {"model": data.model, "yaw": 0.0, "mode": "drag", "at": at, "seen": Time.get_ticks_msec()}
	_free_placement = Input.is_key_pressed(KEY_ALT)
	_place.at = at
	_place.seen = Time.get_ticks_msec()
	queue_redraw()
	return true


func _drop_data(at: Vector2, data: Variant) -> void:
	if _can_drop_data(at, data):
		_commit_place()
		_end_place(false, false)
