## Generate tab: fills a room (or a drawn area) with props from a template, avoiding structure, doors and
## props it keeps, then assigns the result to slots (spares, plus the props it cleared from the area).
## The game file can't grow, so every placement needs a slot.
class_name GenPanel
extends ScrollContainer

const SHELL_RE := "(?i)(_shl|_shell|_occl|_shadow|_proxy|_pxy|_lp)(_|$)"

# [name, desc, roles [[role, label, regex or ""]], params {key: [default, min, max, step, label] | [bool, label] | [option, label]}]
const TEMPLATES := {
	"rows": ["Rows", "Aisles of one prop, back to back", [["item", "Prop", "cabinet|shelf|rack"]],
		{"spacing": [0.1, 0, 2, 0.05, "Gap in a row (m)"], "aisle": [1.6, 0.6, 5, 0.1, "Aisle width (m)"], "pairs": [true, "Back to back"], "axis": ["auto", "Rows run along"]}],
	"walls": ["Along walls", "Line the walls, facing in", [["item", "Prop", "shelf|cabinet|rack|locker|counter"]],
		{"spacing": [0.2, 0, 3, 0.05, "Gap (m)"], "corners": [true, "Skip corners"]}],
	"tables": ["Table sets", "Tables with chairs around", [["table", "Table", "table|desk"], ["chair", "Chair", "chair|stool"]],
		{"chairs": [4, 0, 8, 1, "Chairs per table"], "gap": [1.2, 0.4, 4, 0.1, "Space between sets (m)"]}],
	"scatter": ["Scatter", "Loose clutter, random turns", [["a", "Prop 1", "box|crate|clutter"], ["b", "Prop 2", "box|crate|basket|bin"], ["c", "Prop 3", ""]],
		{"count": [12, 1, 80, 1, "How many"], "spacing": [0.4, 0, 3, 0.05, "Min gap (m)"], "turn": ["90", "Turns"]}],
}
const STARTERS := [
	["Diner", "tables", {"table": "diner|cafe|restaurant|table", "chair": "diner|cafe|stool|chair"}, {"chairs": 2, "gap": 1.1}],
	["Stockroom", "walls", {"item": "shelf|rack|locker"}, {"spacing": 0.35, "corners": true}],
	["Workshop clutter", "scatter", {"a": "toolbox|tool_box|crate", "b": "bucket|bin|basket"}, {"count": 8, "spacing": 0.45}],
]
const COMMON := {"wall": [0.35, 0, 2, 0.05, "Wall gap (m)"], "door": [1.0, 0, 3, 0.1, "Keep clear of doors (m)"], "clear": [false, "Clear existing props in the area"], "flip": [false, "Flip facing"]}

var ui
var ed: Editor
var doc: RoomDoc
var tpl := "rows"
var chosen := {}       # tpl+role -> model or null
var params := {}
var common := {}
var seed_v := 1
var room := -2
var plan_region := -1
var area = null
var preview: Array = []
var brush_points := PackedVector2Array()
var brush_radius := 0.75
var R := {}
var cleared: Array = []
var box: VBoxContainer
var _sum: RichTextLabel
var _apply: Button
var _timer: Timer
var _re_shell := RegEx.create_from_string(SHELL_RE)
var _waiting := {}


func setup(owner_ui, editor: Editor) -> void:
	ui = owner_ui
	ed = editor
	doc = ed.doc
	horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box = UITheme.col(8)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(UITheme.margin(box))
	for k in TEMPLATES:
		params[k] = {}
		for p in TEMPLATES[k][3]:
			params[k][p] = TEMPLATES[k][3][p][0]
	for p in COMMON:
		common[p] = COMMON[p][0]
	_timer = Timer.new()
	_timer.one_shot = true
	_timer.timeout.connect(run)
	add_child(_timer)
	ed.models.model_ready.connect(func(m): if _waiting.has(m): _waiting.erase(m); schedule())
	ui.thumbs.thumb_ready.connect(func(_m, _t): if is_instance_valid(self) and is_visible_in_tree(): _refresh_thumbs())
	# leaving the Generate tab drops its preview: ghosts left behind look like real props
	visibility_changed.connect(func():
		if not is_visible_in_tree():
			_timer.stop()
			ui.plan.cancel_plan_tool()
			if not preview.is_empty() or not ed.ghosts.is_empty():
				clear()
				# the ghosts vanished with the tab: say so, or the preview looks lost
				ui.toast("The Generate preview was cleared when you left the tab. Choose Generate preview to bring it back.", "", 4600))


func refresh() -> void:
	if not is_visible_in_tree():
		return
	if area == null and ed.room_sel >= doc.first and ed.room_sel >= 0:
		room = ed.room_sel
	if room < 0 and area == null:
		room = biggest_room()
	var t: Array = TEMPLATES[tpl]
	for r in t[2]:
		if not chosen.has(tpl + r[0]):
			chosen[tpl + r[0]] = guess(r[2])
	for c in box.get_children():
		c.queue_free()
	# area
	box.add_child(UITheme.h2("Area"))
	var ar := UITheme.row()
	var rs := OptionButton.new()
	rs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if area != null:
		rs.add_item("Drawn area", -1)
	for i in doc.rooms.size():
		if i < doc.first:
			continue
		var bb: Array = doc.rooms[i].bbox
		rs.add_item("%s · %d×%d m" % [doc.room_name(i), roundi(bb[1][0] - bb[0][0]), roundi(bb[1][1] - bb[0][1])], i)
	if ed.active_floor == 0 and ed.plan_rooms.size() > 1:
		for i in ed.plan_rooms.size():
			rs.add_item("Room %d · %d m²" % [i + 1, ed.plan_rooms[i].cells.size() * 16], 10000 + i)
	var region_id := 10000 + plan_region if plan_region >= 0 and ed.active_floor == 0 else room
	rs.select(rs.get_item_index(-1 if area != null else region_id))
	rs.item_selected.connect(func(k):
		var v := rs.get_item_id(k)
		if v >= 10000:
			area = null
			plan_region = v - 10000
			ui.plan.gen_area = null
		elif v >= 0:
			area = null
			plan_region = -1
			room = v
			ui.plan.gen_area = null
			ed.set_room(v)
		refresh())
	ar.add_child(rs)
	var dr := UITheme.button("Draw…", "Small", "Drag a rectangle in the floor plan")
	dr.pressed.connect(func():
		ui.set_view("plan")
		ui.toast("Drag a rectangle in the floor plan.", "", 2500)
		ui.plan.draw_area(func(a):
			if a != null and a[2] - a[0] > 0.3 and a[3] - a[1] > 0.3:
				area = a
				plan_region = -1
				room = -1
			refresh()))
	ar.add_child(dr)
	box.add_child(ar)
	# template
	box.add_child(UITheme.h2("Template"))
	var starters := OptionButton.new()
	starters.add_item("Starter arrangements…")
	for starter in STARTERS:
		starters.add_item(starter[0])
	starters.item_selected.connect(func(index):
		if index > 0:
			_use_starter(index - 1))
	box.add_child(starters)
	var tg := GridContainer.new()
	tg.columns = 2
	var tgrp := ButtonGroup.new()
	tg.add_theme_constant_override("h_separation", 6)
	tg.add_theme_constant_override("v_separation", 6)
	for k in TEMPLATES:
		var b := UITheme.button(TEMPLATES[k][0], "", TEMPLATES[k][1])
		b.toggle_mode = true
		b.button_group = tgrp
		b.button_pressed = k == tpl
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		var key: String = k
		b.pressed.connect(func(): tpl = key; refresh())
		tg.add_child(b)
	box.add_child(tg)
	box.add_child(UITheme.note(t[1]))
	if tpl == "scatter":
		var brush_row := UITheme.row(6)
		var paint := UITheme.button("Paint stroke", "Small", "Drag where clutter may be placed in Plan")
		paint.pressed.connect(func():
			ui.set_view("plan")
			ui.plan.draw_brush(brush_radius, func(points):
				brush_points = points
				schedule(0.0))
			ui.toast("Drag a clutter stroke in Plan. Apply to layout places the preview.", "", 3300))
		brush_row.add_child(paint)
		var reset := UITheme.button("Reset stroke", "Small", "Scatter across the full area again")
		reset.pressed.connect(func(): brush_points.clear(); schedule(0.0))
		brush_row.add_child(reset)
		box.add_child(brush_row)
		var radius := SpinBox.new()
		radius.min_value = 0.2
		radius.max_value = 4.0
		radius.step = 0.05
		radius.value = brush_radius
		radius.suffix = " m brush radius"
		radius.value_changed.connect(func(value): brush_radius = value; schedule())
		box.add_child(radius)
	# props
	box.add_child(UITheme.h2("Props"))
	for r in t[2]:
		var role: String = r[0]
		var m = chosen.get(tpl + role)
		var l := Label.new()
		l.text = r[1]
		l.theme_type_variation = "Dim"
		box.add_child(l)
		var pr := UITheme.row(4)
		var pb := UITheme.button(doc.label_of(m) if m else "none – click to pick", "", "Pick from the Library")
		pb.alignment = HORIZONTAL_ALIGNMENT_LEFT
		pb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pb.expand_icon = false
		pb.set_meta("thumb", m)
		if m:
			pb.icon = _small(ui.thumbs.get_thumb(m))
		pb.pressed.connect(func(): ui.library.pick(func(mm): chosen[tpl + role] = mm; refresh()))
		pr.add_child(pb)
		if m and role == "c":
			var x := UITheme.button("✕", "Ghost", "No third prop")
			x.pressed.connect(func(): chosen[tpl + role] = null; refresh())
			pr.add_child(x)
		box.add_child(pr)
	# layout
	box.add_child(UITheme.h2("Layout"))
	var P: Dictionary = params[tpl]
	for k in t[3]:
		_param(k, t[3][k], P, P[k])
	for k in ["wall", "door", "clear", "flip"]:
		_param(k, COMMON[k], common, common[k])
	var br := UITheme.row()
	var sh := UITheme.button("Shuffle", "", "Another random variation")
	sh.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sh.pressed.connect(func(): seed_v = (seed_v * 7919 + 13) % 100000; schedule(0.0))
	br.add_child(sh)
	var cl := UITheme.button("Clear preview", "", "Remove the preview (Esc)")
	cl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cl.pressed.connect(clear)
	br.add_child(cl)
	box.add_child(br)
	_sum = UITheme.note("Working…")
	box.add_child(_sum)
	_apply = UITheme.button("Apply to layout", "Primary")
	_apply.disabled = true
	_apply.pressed.connect(apply)
	box.add_child(_apply)
	box.add_child(UITheme.note("Every prop needs a slot: the generator uses spare (hidden) slots and, with [i]Clear existing props[/i], the floor props it removes from the area. Wall fixtures (switches, lights, signs, doors) are never touched. [b]Flip facing[/b] if props face the wrong way."))
	ui.plan.gen_area = area
	schedule(0.0)


func _use_starter(index: int) -> void:
	var starter: Array = STARTERS[index]
	tpl = starter[1]
	for role in starter[2]:
		chosen[tpl + role] = guess(starter[2][role])
	for setting in starter[3]:
		params[tpl][setting] = starter[3][setting]
	common.clear = false
	brush_points.clear()
	refresh()


func _small(t: Texture2D) -> Texture2D:
	if t == null:
		return null
	var img := t.get_image()
	if img == null:
		return null
	img = img.duplicate()
	img.resize(40, 30, Image.INTERPOLATE_BILINEAR)
	return ImageTexture.create_from_image(img)


func _refresh_thumbs() -> void:
	for b in box.find_children("*", "Button", true, false):
		var m = b.get_meta("thumb", null)
		if m and b.icon == null:
			var t = ui.thumbs.get_thumb(m)
			if t:
				b.icon = _small(t)


func _param(key: String, spec: Array, tgt: Dictionary, val: Variant) -> void:
	if typeof(spec[0]) == TYPE_BOOL:
		var c := CheckBox.new()
		c.text = spec[1]
		c.button_pressed = val
		c.toggled.connect(func(on): tgt[key] = on; schedule())
		box.add_child(c)
		return
	var l := Label.new()
	l.text = spec[1] if spec.size() == 2 else spec[4]
	l.theme_type_variation = "Dim"
	box.add_child(l)
	if key == "axis" or key == "turn":
		var o := OptionButton.new()
		var opts := [["auto", "the long side"], ["x", "X (left–right)"], ["y", "Y (up–down)"]] if key == "axis" else [["0", "All the same"], ["90", "Quarter turns"], ["free", "Any angle"]]
		for p in opts:
			o.add_item(p[1])
			o.set_item_metadata(o.item_count - 1, p[0])
			if p[0] == val:
				o.select(o.item_count - 1)
		o.item_selected.connect(func(k): tgt[key] = o.get_item_metadata(k); schedule())
		box.add_child(o)
		return
	var r := UITheme.row(10)
	var s := HSlider.new()
	s.min_value = spec[1]
	s.max_value = spec[2]
	s.step = spec[3]
	s.value = val
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var out := Label.new()
	out.custom_minimum_size.x = 38
	out.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	out.text = str(val)
	s.value_changed.connect(func(v):
		tgt[key] = int(v) if spec[3] == 1 else v
		out.text = str(tgt[key])
		schedule())
	r.add_child(s)
	r.add_child(out)
	box.add_child(r)


func schedule(sec := 0.12) -> void:
	if _timer.is_inside_tree():
		_timer.start(maxf(sec, 0.01))


func biggest_room() -> int:
	var best := doc.first
	var a := 0.0
	for i in doc.rooms.size():
		if i < doc.first:
			continue
		var bb: Array = doc.rooms[i].bbox
		var ar: float = (bb[1][0] - bb[0][0]) * (bb[1][1] - bb[0][1])
		if ar > a:
			a = ar
			best = i
	return best


func guess(pattern: String) -> Variant:
	if pattern == "":
		return null
	var re := RegEx.create_from_string("(?i)" + pattern)
	var in_use := {}
	for i in doc.n:
		var m: String = doc.state(i).model
		if re.search(m) and not doc.is_locked_model(m):
			in_use[m] = in_use.get(m, 0) + 1
	var best = null
	var n := 0
	for m in in_use:
		if in_use[m] > n:
			n = in_use[m]
			best = m
	if best != null:
		return best
	for m in ui.library.models_all:
		if re.search(m):
			return m
	return null


func clear() -> void:
	preview = []
	ed.ghosts = []
	ui.view3d.set_ghosts([])
	ui.plan.queue_redraw()
	if is_instance_valid(_sum):
		_sum.text = "Preview cleared."
	if is_instance_valid(_apply):
		_apply.disabled = true


# ---------------------------------------------------------------- generation
func _within_stroke(point: Vector2) -> bool:
	if brush_points.is_empty():
		return true
	if point.distance_to(brush_points[0]) <= brush_radius:
		return true
	for i in range(1, brush_points.size()):
		var near := Geometry2D.get_closest_point_to_segment(point, brush_points[i - 1], brush_points[i])
		if point.distance_to(near) <= brush_radius:
			return true
	return false


func _rect() -> Dictionary:
	var w: float = common.wall
	var o: Array
	if area != null:
		o = area
	elif ed.active_floor == 0 and plan_region >= 0 and plan_region < ed.plan_rooms.size():
		var rect: Rect2 = ed.plan_rooms[plan_region].bounds
		o = [rect.position.x, rect.position.y, rect.end.x, rect.end.y]
	else:
		var bb: Array = doc.rooms[room].bbox
		o = [bb[0][0], bb[0][1], bb[1][0], bb[1][1]]
	var c := [(o[0] + o[2]) / 2.0, (o[1] + o[3]) / 2.0]
	var rm := doc.room_at(c[0], c[1]) if area != null else room
	if rm < 0:
		rm = biggest_room()
	return {"x0": o[0] + w, "y0": o[1] + w, "x1": o[2] - w, "y1": o[3] - w, "outer": o, "room": rm, "z": ed.floor_height(doc.floor_z(rm))}


func _zone_contains(x: float, y: float) -> bool:
	if area != null or ed.active_floor != 0 or plan_region < 0 or plan_region >= ed.plan_rooms.size():
		return true
	var cell := Vector2i(roundi(x / 4.0), floori(y / 4.0))
	return ed.plan_rooms[plan_region].cells.has(cell)


func _clearable(r: Dictionary) -> Array:
	var out := []
	var o: Array = r.outer
	for i in doc.n:
		var st := doc.state(i)
		if st.hidden or st.locked or not ed.on_active_floor(i) or doc.re_fixture.search(st.model):
			continue
		var p := ed.objs[i].position
		if p.x < o[0] or p.x > o[2] or p.y < o[1] or p.y > o[3]:
			continue
		if absf(p.z - r.z) > 1.2 or not _zone_contains(p.x, p.y):
			continue
		out.append(i)
	return out


func _obstacles(r: Dictionary, clr: Array) -> Array:
	var out := []
	var skip := {}
	for i in clr:
		skip[i] = true
	var o: Array = r.outer
	for i in doc.n:
		if skip.has(i) or not ed.on_active_floor(i):
			continue
		var st := doc.state(i)
		if st.hidden or _re_shell.search(st.model):
			continue
		var f := ed.footprint(i)
		if f.z0 > r.z + 1.2 or f.z1 < r.z + 0.08:
			continue
		var lo := Vector2(INF, INF)
		var hi := Vector2(-INF, -INF)
		for p in f.pts:
			lo = lo.min(p)
			hi = hi.max(p)
		if (hi.x - lo.x) * (hi.y - lo.y) > 25:
			continue
		if hi.x < o[0] - 2 or lo.x > o[2] + 2 or hi.y < o[1] - 2 or lo.y > o[3] + 2:
			continue
		var pad: float = common.door if str(st.model).to_lower().contains("door") else 0.05
		out.append([lo.x - pad, lo.y - pad, hi.x + pad, hi.y + pad])
	return out


func _size(m: String) -> Dictionary:
	var b := ed.models.box(m)
	return {"w": b.size.x, "d": b.size.y, "cx": b.get_center().x, "cy": b.get_center().y}


func _aabb(m: String, x: float, y: float, yaw: float) -> Array:
	var s := _size(m)
	var c := absf(cos(yaw))
	var sn := absf(sin(yaw))
	var hw: float = (s.w * c + s.d * sn) / 2
	var hd: float = (s.w * sn + s.d * c) / 2
	return [x - hw, y - hd, x + hw, y + hd]


func _item(m: String, x: float, y: float, yaw: float, z: float) -> Dictionary:
	var s := _size(m)
	var c := cos(yaw)
	var sn := sin(yaw)
	return {"model": m, "x": x - (s.cx * c - s.cy * sn), "y": y - (s.cx * sn + s.cy * c), "z": z, "yaw": yaw, "box": _aabb(m, x, y, yaw)}


static func _yaw_facing(dx: float, dy: float) -> float:
	return atan2(-dx, dy)


func run() -> void:
	if not is_visible_in_tree():
		return
	if not is_instance_valid(_sum):
		return
	var t: Array = TEMPLATES[tpl]
	var P: Dictionary = params[tpl]
	var use := []
	for r in t[2]:
		var m = chosen.get(tpl + r[0])
		if m:
			use.append(m)
	if use.is_empty():
		_sum.text = "Pick the props to use."
		return
	var missing := false
	for m in use:
		if not ed.models.has(m):
			_waiting[m] = true
			ed.models.request(m)
			missing = true
	if missing:
		_sum.text = "Loading the props…"
		return
	R = _rect()
	if R.x1 - R.x0 < 0.3 or R.y1 - R.y0 < 0.3:
		_sum.text = "The area is too small."
		return
	cleared = _clearable(R) if common.clear else []
	var obs := _obstacles(R, cleared)
	var placed: Array = []
	var st := {"skipped": 0}
	var free := func(b: Array, gap: float) -> bool:
		if b[0] < R.x0 - 1e-6 or b[1] < R.y0 - 1e-6 or b[2] > R.x1 + 1e-6 or b[3] > R.y1 + 1e-6:
			return false
		for corner in [Vector2(b[0], b[1]), Vector2(b[0], b[3]), Vector2(b[2], b[1]), Vector2(b[2], b[3])]:
			if not ed.floor_allows_anchor(corner.x, corner.y) or not _zone_contains(corner.x, corner.y):
				return false
		for o in obs:
			if b[0] < o[2] and b[2] > o[0] and b[1] < o[3] and b[3] > o[1]:
				return false
		for p in placed:
			if b[0] < p.box[2] + gap and b[2] > p.box[0] - gap and b[1] < p.box[3] + gap and b[3] > p.box[1] - gap:
				return false
		return true
	var try_put := func(it: Dictionary, gap: float) -> bool:
		if free.call(it.box, gap):
			placed.append(it)
			return true
		st.skipped += 1
		return false
	var flip := PI if common.flip else 0.0
	var role := func(r: String): return chosen.get(tpl + r)

	var rows := func(A: Dictionary, model: String, spacing: float, aisle: float, pairs: bool, axis: String) -> void:
		var s := _size(model)
		var W: float = A.x1 - A.x0
		var H: float = A.y1 - A.y0
		var along_x := axis == "x" or (axis != "y" and W >= H)
		var len := W if along_x else H
		var depth := H if along_x else W
		var n := maxi(0, floori((len + spacing) / (s.w + spacing)))
		if n == 0:
			return
		var block: float = 2 * s.d + aisle if pairs else s.d + aisle
		var blocks := maxi(1, floori((depth + aisle) / block))
		var used := blocks * block - aisle
		var off0 := (depth - used) / 2
		var run_len: float = n * s.w + (n - 1) * spacing
		var run0: float = (len - run_len) / 2 + s.w / 2
		for b in blocks:
			var here := [[0, -1], [1, 1]] if pairs else [[0, -1]]
			for kf in here:
				var d: float = off0 + b * block + kf[0] * s.d + s.d / 2
				if d + s.d / 2 > depth + 1e-6:
					continue
				for j in n:
					var a: float = run0 + j * (s.w + spacing)
					var x: float = A.x0 + a if along_x else A.x0 + d
					var y: float = A.y0 + d if along_x else A.y0 + a
					var yaw := (_yaw_facing(0, kf[1]) if along_x else _yaw_facing(kf[1], 0)) + flip
					try_put.call(_item(model, x, y, yaw, R.z), minf(spacing, 0.02))

	var tables := func(A: Dictionary, table: String, chair, n_chairs: int, gap: float) -> void:
		var ts := _size(table)
		var cs := _size(chair) if chair else {"w": 0.0, "d": 0.0}
		var rx: float = ts.w / 2 + (cs.d / 2 + 0.12 if chair else 0.0)
		var ry: float = ts.d / 2 + (cs.d / 2 + 0.12 if chair else 0.0)
		var set_w: float = 2 * rx + (cs.w if chair else 0.0)
		var set_d: float = 2 * ry + (cs.w if chair else 0.0)
		var W: float = A.x1 - A.x0
		var H: float = A.y1 - A.y0
		var nx := maxi(0, floori((W + gap) / (set_w + gap)))
		var ny := maxi(0, floori((H + gap) / (set_d + gap)))
		var ox: float = A.x0 + (W - (nx * set_w + (nx - 1) * gap)) / 2 + set_w / 2
		var oy: float = A.y0 + (H - (ny * set_d + (ny - 1) * gap)) / 2 + set_d / 2
		for a in nx:
			for b in ny:
				var x := ox + a * (set_w + gap)
				var y := oy + b * (set_d + gap)
				if not try_put.call(_item(table, x, y, flip, R.z), 0.1):
					continue
				if not chair:
					continue
				for c in n_chairs:
					var th := PI / 2 + c * TAU / n_chairs
					var px := x + cos(th) * rx
					var py := y + sin(th) * ry
					try_put.call(_item(chair, px, py, _yaw_facing(x - px, y - py) + flip, R.z), 0.02)

	match tpl:
		"rows":
			rows.call(R, role.call("item"), P.spacing, P.aisle, P.pairs, P.axis)
		"walls":
			var m: String = role.call("item")
			var s := _size(m)
			var cut: float = s.d if P.corners else 0.0
			var sides := [[R.x0, R.y1 - s.d / 2, R.x1, R.y1 - s.d / 2, 0, -1], [R.x0, R.y0 + s.d / 2, R.x1, R.y0 + s.d / 2, 0, 1],
					[R.x0 + s.d / 2, R.y0, R.x0 + s.d / 2, R.y1, 1, 0], [R.x1 - s.d / 2, R.y0, R.x1 - s.d / 2, R.y1, -1, 0]]
			for sd in sides:
				var full := Vector2(sd[2] - sd[0], sd[3] - sd[1]).length()
				var L: float = full - 2 * cut
				var n := maxi(0, floori((L + P.spacing) / (s.w + P.spacing)))
				var u := Vector2(sd[2] - sd[0], sd[3] - sd[1]) / full
				var start: float = cut + (L - (n * s.w + (n - 1) * P.spacing)) / 2 + s.w / 2
				for j in n:
					var a: float = start + j * (s.w + P.spacing)
					try_put.call(_item(m, sd[0] + u.x * a, sd[1] + u.y * a, _yaw_facing(sd[4], sd[5]) + flip, R.z), 0.01)
		"tables":
			tables.call(R, role.call("table"), role.call("chair"), P.chairs, P.gap)
		"scatter":
			var list := ["a", "b", "c"].map(func(r): return role.call(r)).filter(func(m): return m != null)
			var rnd := RandomNumberGenerator.new()
			rnd.seed = seed_v * 2654435761
			var tries := 0
			while placed.size() < P.count and tries < P.count * 80:
				tries += 1
				var m: String = list[rnd.randi() % list.size()]
				var yaw: float = rnd.randf() * TAU if P.turn == "free" else (float(rnd.randi() % 4) * PI / 2 if P.turn == "90" else flip)
				var point := Vector2(rnd.randf_range(R.x0, R.x1), rnd.randf_range(R.y0, R.y1))
				if not brush_points.is_empty():
					var base := brush_points[rnd.randi_range(0, brush_points.size() - 1)]
					point = base + Vector2.from_angle(rnd.randf() * TAU) * sqrt(rnd.randf()) * brush_radius
				var it := _item(m, point.x, point.y, yaw, R.z)
				if _within_stroke(Vector2(it.x, it.y)) and free.call(it.box, P.spacing):
					placed.append(it)
			st.skipped = maxi(0, P.count - placed.size())
	var spare := doc.spares()
	var have := cleared.size() + spare.size()
	for k in placed.size():
		placed[k]["ok"] = k < have
	preview = placed
	ed.ghosts = placed
	ui.view3d.set_ghosts(placed)
	ui.plan.queue_redraw()
	var need := placed.size()
	if need:
		var counts := {}
		for p in placed:
			counts[p.model] = counts.get(p.model, 0) + 1
		var parts := []
		for m in counts:
			parts.append("%d× %s" % [counts[m], doc.label_of(m)])
		var t2 := "[color=#e9ebf0][b]%d[/b] prop%s: %s[/color]\nSlots: [b]%d[/b] available (%d cleared from the area + %d spare)" % [need, "s" if need > 1 else "", ", ".join(parts), have, cleared.size(), spare.size()]
		if need > have:
			t2 += "\n[color=#f5b041]%d slots short. Delete props elsewhere or lower the count.[/color]" % (need - have)
		if not cleared.is_empty():
			t2 += "\n%d existing prop%s in the area will be cleared%s." % [cleared.size(), "s" if cleared.size() > 1 else "", (" (%d become spare)" % (cleared.size() - mini(need, cleared.size()))) if cleared.size() > need else ""]
		if st.skipped and tpl != "scatter":
			t2 += "\n[color=#5e6572]%d spot%s skipped: blocked by structure, doors or kept props.[/color]" % [st.skipped, "s" if st.skipped > 1 else ""]
		_sum.text = t2
	else:
		_sum.text = "Nothing fits here with these settings. Try a smaller gap or aisle, or a smaller prop."
	_apply.disabled = need == 0 or need > have


func apply() -> void:
	var placed := preview.duplicate()
	if placed.is_empty():
		return
	var pool := cleared.duplicate()
	for i in doc.spares():
		if not cleared.has(i):
			pool.append(i)
	if placed.size() > pool.size():
		ui.toast("The slot budget changed. Refresh the preview and lower the count.", "warn", 5000)
		return
	ed.begin("Generate %d props" % placed.size())
	for i in cleared:
		doc.set_edit(i, {"hidden": true})
	var used := []
	for p in placed:
		var rm := doc.room_at(p.x, p.y, p.z)
		var k := -1
		for j in pool.size():
			if int(doc.slots[pool[j]].room) == rm:
				k = j
				break
		if k < 0:
			k = 0
		if pool.is_empty():
			break
		var i: int = pool[k]
		pool.remove_at(k)
		doc.set_edit(i, {"model": p.model, "position": RoomDoc.round_arr([p.x, p.y, p.z]), "rotation": RoomDoc.yaw_q(p.yaw), "scale": [1.0, 1.0], "hidden": false})
		used.append(i)
	var touched := {}
	for i in cleared + used:
		touched[i] = true
	for i in touched:
		ed.refresh(i)
	ed.after_edit(touched.keys())
	preview = []
	ed.ghosts = []
	ui.view3d.set_ghosts([])
	ed.select(used)
	ed.record_placed_models(placed.map(func(prop): return prop.model))
	ui.toast("Generated [b]%d[/b] props%s. Ctrl+Z undoes it all." % [used.size(), (", cleared %d" % cleared.size()) if not cleared.is_empty() else ""], "ok", 5000)
	_sum.text = "Applied %d props. Change a setting or press Shuffle to generate again." % used.size()
	_apply.disabled = true
