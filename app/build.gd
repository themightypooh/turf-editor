## "Build mod": a room's mod output, produced in the app (no Python, no vicerpf).
##  - a building or sky room of our own -> spawns.json (everything the mod spawns, world space, 64-bit keys)
##  - one of the game's interiors -> the interior file patched in place (same size) -> mod\<archive path>
class_name RoomBuild
extends RefCounted

const ENTITY := 0xCE501483
const MLO := 0x10506455
const ROOM := 0x0B1811F1
const F_POSITION_NAME := "position"
const F_ARCHETYPE := 0xE6E17F14
const F_SCALEXY := 0x9CA32637
const F_SCALEZ := 0x10FB7C42
const F_ENT_ARCHETYPE := 0xA023A02C
const F_ENT_ASSET := 0x1B60404D
const F_ENTITIES := 0xCCAB9307
const WALL_T := 0.2
const BuildingShape := preload("res://app/shape.gd")
## Why an unplaced building is held back from Build (shown in the build checks).
const NOT_PLACED_HINT := "The building isn't placed in the world yet, so the game would spawn it at 0, 0, 0. Set its spot in the Building tab first."


# ---------------------------------------------------------------- hashes (64-bit, wrapping)
const M32 := 0xFFFFFFFF


## Low 64 bits of a * b. GDScript ints are signed 64-bit; this works in 16-bit limbs so nothing overflows.
static func mul64(a: int, b: int) -> int:
	var al := [a & 0xFFFF, (a >> 16) & 0xFFFF, (a >> 32) & 0xFFFF, (a >> 48) & 0xFFFF]
	var bl := [b & 0xFFFF, (b >> 16) & 0xFFFF, (b >> 32) & 0xFFFF, (b >> 48) & 0xFFFF]
	var r := [0, 0, 0, 0]
	for i in 4:
		for j in 4 - i:
			r[i + j] += al[i] * bl[j]
	var out := 0
	var carry := 0
	for k in 4:
		var v: int = r[k] + carry
		out |= (v & 0xFFFF) << (16 * k)
		carry = v >> 16
	return out


## A 64-bit constant from its two halves (GDScript ints are signed: 0x8000000000000000 and up can't be written).
static func u64(hi: int, lo: int) -> int:
	return (hi << 32) | lo


static func add64(a: int, b: int) -> int:
	var lo := (a & M32) + (b & M32)
	var hi := (((a >> 32) & M32) + ((b >> 32) & M32) + (lo >> 32)) & M32
	return (hi << 32) | (lo & M32)


static func shr64(x: int, r: int) -> int:
	return (x >> r) & ((1 << (64 - r)) - 1) if r > 0 else x


static func rotl64(x: int, r: int) -> int:
	return (x << r) | shr64(x, 64 - r)


static func _fmix(k: int) -> int:
	k ^= shr64(k, 33)
	k = mul64(k, u64(0xff51afd7, 0xed558ccd))
	k ^= shr64(k, 33)
	k = mul64(k, u64(0xc4ceb9fe, 0x1a85ec53))
	k ^= shr64(k, 33)
	return k


static func _word(b: PackedByteArray, at: int, n: int) -> int:
	var v := 0
	for i in n:
		v |= b[at + i] << (8 * i)
	return v


## name64 / asset id: MurmurHash3 x64 128 (seed 0), low 64 bits, of the lower-case name (checked against vicerpf).
static func name64(s: String) -> int:
	var key := s.to_lower().to_utf8_buffer()
	var c1 := u64(0x87c37b91, 0x114253d5)
	var c2 := 0x4cf5ad432745937f
	var h1 := 0
	var h2 := 0
	var nb := key.size() / 16
	for i in nb:
		var k1 := mul64(rotl64(mul64(_word(key, i * 16, 8), c1), 31), c2)
		h1 ^= k1
		h1 = add64(mul64(add64(rotl64(h1, 27), h2), 5), 0x52dce729)
		var k2 := mul64(rotl64(mul64(_word(key, i * 16 + 8, 8), c2), 33), c1)
		h2 ^= k2
		h2 = add64(mul64(add64(rotl64(h2, 31), h1), 5), 0x38495ab5)
	var t := key.size() - nb * 16
	if t > 8:
		h2 ^= mul64(rotl64(mul64(_word(key, nb * 16 + 8, t - 8), c2), 33), c1)
	if t > 0:
		h1 ^= mul64(rotl64(mul64(_word(key, nb * 16, mini(t, 8)), c1), 31), c2)
	h1 ^= key.size()
	h2 ^= key.size()
	h1 = add64(h1, h2)
	h2 = add64(h2, h1)
	h1 = _fmix(h1)
	h2 = _fmix(h2)
	return add64(h1, h2)


static func hex64(v: int) -> String:
	return "0x%08X%08X" % [shr64(v, 32), v & M32]


static func joaat(s: String) -> int:
	var h := 0
	for c in s.to_lower().to_utf8_buffer():
		h = (h + c) & M32
		h = (h + (h << 10)) & M32
		h ^= h >> 6
	h = (h + (h << 3)) & M32
	h ^= h >> 11
	return (h + (h << 15)) & M32


# ---------------------------------------------------------------- frames (frame / to_world)
static func yaw_deg_of(q: Array) -> float:
	return -rad_to_deg(2.0 * atan2(float(q[2]), float(q[3])))


## World rotation of a piece: the anchor's yaw about Z applied after the node's own (real, not stored) rotation.
static func world_q(anchor_yaw_deg: float, stored: Array) -> Quaternion:
	return (Quaternion(Vector3(0, 0, 1), deg_to_rad(anchor_yaw_deg)) * RoomDoc.to_world_q(stored)).normalized()


## Quaternion -> [pitch, roll, yaw] radians for SET_ENTITY_ROTATION order 2 (R = Rz(yaw)·Ry(roll)·Rx(pitch)).
## Ported from poker-mod q_to_euler_zyx (proven by read-back in game).
static func q_to_euler_zyx(q: Quaternion) -> Array:
	var x := q.x
	var y := q.y
	var z := q.z
	var w := q.w
	var ry := asin(clampf(-2.0 * (x * z - y * w), -1.0, 1.0))
	if absf(cos(ry)) > 1e-6:
		return [atan2(2.0 * (y * z + x * w), 1.0 - 2.0 * (x * x + y * y)), ry,
				atan2(2.0 * (x * y + z * w), 1.0 - 2.0 * (y * y + z * z))]
	return [atan2(2.0 * (y * z - x * w), 1.0 - 2.0 * (x * x + z * z)), ry, 0.0]


## True when a stored rotation is a pure turn about Z (heading alone places it).
static func is_pure_yaw(stored: Array) -> bool:
	return absf(float(stored[0])) < 1e-4 and absf(float(stored[1])) < 1e-4


static func find_doorway(doc: RoomDoc) -> Variant:
	var preferred := int(doc.source.get("doorway", {}).get("wall_slot", -1))
	var options := [preferred] if preferred >= 0 and preferred < doc.n else range(doc.n)
	for i in options:
		var st := doc.state(i)
		if st.hidden or (st.model != "bld_wall_door_4m" and not st.model.begins_with("kit_bld_wall_door")):
			continue
		var yaw := yaw_deg_of(st.rotation)
		var nrm := [snappedf(sin(deg_to_rad(yaw)), 1e-6), snappedf(-cos(deg_to_rad(yaw)), 1e-6)]
		var p: Array = st.position
		return {"slot": i, "local": [snappedf(p[0] - nrm[0] * WALL_T / 2, 1e-4), snappedf(p[1] - nrm[1] * WALL_T / 2, 1e-4), 0.0],
				"normal": nrm, "yaw": yaw}
	return null


static func frame(doc: RoomDoc) -> Dictionary:
	if str(doc.source.get("kind", "")) == "building":
		var a: Dictionary = doc.source.get("anchor", {})
		return {"origin": a.get("origin", [0.0, 0.0, 0.0]), "yaw_deg": float(a.get("yaw_deg", 0.0)),
				"placed": a.has("origin") and not a.get("placeholder", false), "doorway": find_doorway(doc)}
	var w: Dictionary = doc.source.get("world", {"origin": [-3600.0, -7200.0, 900.0], "yaw_deg": 0.0})
	return {"origin": w.origin, "yaw_deg": float(w.yaw_deg), "placed": true, "doorway": null}


static func to_world(fr: Dictionary, p: Array) -> Array:
	var c := cos(deg_to_rad(fr.yaw_deg))
	var s := sin(deg_to_rad(fr.yaw_deg))
	var o: Array = fr.origin
	return [snappedf(o[0] + p[0] * c - p[1] * s, 1e-4), snappedf(o[1] + p[0] * s + p[1] * c, 1e-4), snappedf(o[2] + p[2], 1e-4)]


static func heading_of(fr: Dictionary, d: Array) -> float:
	var c := cos(deg_to_rad(fr.yaw_deg))
	var s := sin(deg_to_rad(fr.yaw_deg))
	var dx: float = d[0] * c - d[1] * s
	var dy: float = d[0] * s + d[1] * c
	return snappedf(fposmod(rad_to_deg(atan2(-dx, dy)), 360.0), 1e-3)


static func is_piece(model: String) -> bool:
	return model.ends_with("_shell") or model.begins_with("bld_") or model.begins_with("kit_bld_")


# ---------------------------------------------------------------- build
## Where Build writes its result: spawns.json for our own rooms, the patched interior file for a game one.
static func output_path(doc: RoomDoc) -> String:
	if doc.kind == "area":
		return doc.work.path_join("mod")
	if doc.kind in ["building", "sky"]:
		return doc.work.path_join("spawns.json")
	var arch := str(doc.source.get("archive", ""))
	if arch == "":
		return ""
	return doc.work.path_join("mod").path_join(arch.replace("\\", "/"))


## What stands between this room and a good build: [{level: "warn"/"err", code, text, action}].
## action is a tab key the UI can open ("building", "library"), or "".
static func preflight(doc: RoomDoc) -> Array:
	var out := []
	var invalid := doc.validate()
	if not invalid.is_empty():
		out.append({"level": "err", "code": "invalid_layout", "action": "", "text": invalid})
	if doc.kind == "building":
		var fr := frame(doc)
		if doc.upper_floor_z() > 0:
			out.append({"level": "warn", "code": "upper_access", "action": "shape",
				"text": "Verify a walkable stair or ramp and clear landings in game. Floor openings alone do not connect storeys."})
		if not fr.placed:
			out.append({"level": "warn", "code": "not_placed", "action": "building",
					"text": NOT_PLACED_HINT})
		if fr.doorway == null:
			out.append({"level": "warn", "code": "no_door_wall", "action": "building", "text": "No front wall with a door opening: you couldn't walk in."})
		else:
			var ds = doc.source.get("doorway", {}).get("door_slot")
			if ds == null or int(ds) < 0 or int(ds) >= doc.n or doc.state(int(ds)).hidden:
				out.append({"level": "warn", "code": "no_door", "action": "building", "text": "There's no door in the opening. Pick a door style in the Building tab."})
			var door: Dictionary = fr.doorway
			var centre := Vector2(door.local[0], door.local[1])
			var normal := Vector2(door.normal[0], door.normal[1])
			if str(doc.source.get("shape_mode", "")) == "polygon":
				var poly := BuildingShape.polygon_from_doc(doc)
				if not poly.is_empty() and (BuildingShape.point_in_poly(poly, centre + normal * 0.6)
						or not BuildingShape.point_in_poly(poly, centre - normal * 0.6)):
					out.append({"level": "warn", "code": "door_direction", "action": "building",
						"slot": door.slot, "text": "The front door does not face out from the drawn footprint."})
			else:
				var cells := BuildingShape.cells_from_doc(doc)
				var diagonals := BuildingShape.diagonals_from_doc(doc)
				if not cells.is_empty() and (BuildingShape.inside(cells, centre + normal * 0.6, diagonals)
						or not BuildingShape.inside(cells, centre - normal * 0.6, diagonals)):
					out.append({"level": "warn", "code": "door_direction", "action": "building",
						"slot": door.slot, "text": "The front door does not face out from the painted footprint."})
			if ds != null and int(ds) >= 0 and int(ds) < doc.n and not doc.state(int(ds)).hidden:
				var leaf: Array = doc.state(int(ds)).position
				if centre.distance_to(Vector2(leaf[0], leaf[1])) > RoomDoc.DOOR_W:
					out.append({"level": "warn", "code": "door_offset", "action": "furnish", "slot": int(ds),
						"text": "The door model is away from its opening."})
	elif doc.kind == "":
		if not FileAccess.file_exists(doc.work.path_join("original.bin")) or not doc.source.has("archive"):
			out.append({"level": "err", "code": "no_original", "action": "", "text": "This room has no original game file to patch."})
	var kit_checked := false
	var scaled := []
	for i in doc.n:
		var state := doc.state(i)
		if state.hidden:
			continue
		var model: String = state.model
		var generated := doc.kind in ["building", "sky"]
		if BuildKit.is_kit_model(model) and not kit_checked:
			kit_checked = true
			if not FileAccess.file_exists(doc.model_path(model)):
				BuildKit.ensure_generated()
		if generated and (is_piece(model) or doc.customs.has(model) or BuildKit.is_kit_model(model)) and not FileAccess.file_exists(doc.model_path(model)):
			out.append({"level": "err", "code": "missing_mesh", "slot": i, "action": "furnish",
				"text": "Missing mesh for %s (slot %d)." % [model, i]})
		elif doc.edits.get(i, {}).has("model") and not BuildKit.is_kit_model(model) and doc.model_path(model).is_empty():
			out.append({"level": "warn", "code": "unverified_model", "slot": i, "action": "furnish",
				"text": "No local preview for %s (slot %d). Verify the game has this model." % [model, i]})
		if generated and not state.locked and (not is_equal_approx(float(state.scale[0]), 1.0)
				or not is_equal_approx(float(state.scale[1]), 1.0)):
			scaled.append(i)
	if not scaled.is_empty():
		var names := []
		for i in scaled.slice(0, 4):
			names.append("%s (slot %d)" % [doc.label_of(doc.state(i).model), i])
		if scaled.size() > 4:
			names.append("%d more" % (scaled.size() - 4))
		out.append({"level": "err", "code": "scale_not_supported", "slot": scaled[0], "action": "furnish",
			"text": "The game spawns props at their model's original size, so these would come out the wrong size: %s. Set Size back to 1.00, or use a different model." % ", ".join(names)})
	if doc.kind in ["building", "sky"]:
		var lights := Exterior.lights_for_spawns(doc)
		if not lights.is_empty():
			out.append({"level": "warn", "code": "lights_not_spawned", "action": "",
				"text": "%d night light%s (neon letters, lit windows) are saved in spawns.json, but the in-game spawner doesn't place lights yet. The building will be dark at night." % [lights.size(), "" if lights.size() == 1 else "s"]})
	return out


## Build with the checks: {ok, blocked, code, title, text, out_path, summary, warnings[], action}.
## blocked = not built because of a preflight warning (pass force = true to build anyway).
static func build_info(doc: RoomDoc, force := false, extra_checks := []) -> Dictionary:
	var pre := preflight(doc) + extra_checks
	var res := {"ok": false, "blocked": false, "code": "", "title": "", "text": "", "out_path": output_path(doc),
			"summary": "", "warnings": pre, "action": ""}
	for w in pre:
		if w.level == "err" or (not force and w.code == "not_placed"):
			res.blocked = true
			res.code = w.code
			res.title = "Not built: the building isn't placed" if w.code == "not_placed" else "Not built"
			res.text = w.text
			res.action = w.action
			return res
	var r := build(doc)
	res.ok = r[0]
	res.summary = r[1]
	res.title = "Mod built" if r[0] else "Build failed"
	res.text = r[1]
	res.code = "built" if r[0] else "failed"
	return res


## Returns [ok, log text].
static func build(doc: RoomDoc) -> Array:
	var why := doc.save_layout()
	if why != "":
		return [false, "Not built: the layout could not be saved (%s)." % why]
	for i in doc.n:
		var st := doc.state(i)
		if not st.hidden and BuildKit.is_kit_model(st.model):
			BuildKit.ensure_generated()
			break
	if doc.kind in ["building", "sky"]:
		return _spawns(doc)
	if doc.kind == "area":
		return _patch_area(doc)
	return _patch_interior(doc)


static func _spawns(doc: RoomDoc) -> Array:
	var r := spawns_doc(doc)
	var err := RoomDoc.write_json(doc.work.path_join("spawns.json"), r[0])
	if err != OK:
		return [false, "Could not write spawns.json (%s)." % error_string(err)]
	return [true, r[1]]


## [spawns.json document, summary line]
static func spawns_doc(doc: RoomDoc) -> Array:
	var fr := frame(doc)
	var door_slot = doc.source.get("doorway", {}).get("door_slot")
	var out := []
	var shells := 0
	for i in doc.n:
		var st := doc.state(i)
		if st.hidden:
			continue
		var p: Array = st.position
		var o := {"slot": i, "model": st.model, "shell": is_piece(st.model), "local": [p[0], p[1], p[2]],
				"world": to_world(fr, p), "heading_deg": snappedf(fposmod(fr.yaw_deg + yaw_deg_of(st.rotation), 360.0), 1e-4),
				"key": hex64(name64(st.model))}
		var rot: Array = st.rotation
		var nq := RoomDoc.to_world_q(rot).normalized()
		o["rotation_local"] = [snappedf(nq.x, 1e-6), snappedf(nq.y, 1e-6), snappedf(nq.z, 1e-6), snappedf(nq.w, 1e-6)]
		var e := q_to_euler_zyx(world_q(fr.yaw_deg, rot))
		o["rotation_deg"] = [snappedf(rad_to_deg(e[0]), 1e-4), snappedf(rad_to_deg(e[1]), 1e-4), snappedf(fposmod(rad_to_deg(e[2]), 360.0), 1e-4)]
		if not is_equal_approx(float(st.scale[0]), 1.0) or not is_equal_approx(float(st.scale[1]), 1.0):
			o["scale"] = [float(st.scale[0]), float(st.scale[1])]
		if door_slot != null and i == int(door_slot) and not is_piece(st.model):
			o["door"] = true
		if o.shell:
			shells += 1
		out.append(o)
	var d := {"room": doc.name, "kind": str(doc.source.get("kind", "sky")), "origin": fr.origin, "yaw_deg": fr.yaw_deg, "placed": fr.placed, "shell_first": true}
	if doc.kind == "building":
		d["anchor"] = {"origin": fr.origin, "yaw_deg": fr.yaw_deg}
		var dw = fr.doorway
		if dw != null:
			var nrm: Array = dw.normal
			d["doorway"] = {"wall_slot": dw.slot, "local": dw.local, "world": to_world(fr, dw.local),
					"heading_out_deg": heading_of(fr, nrm), "heading_in_deg": heading_of(fr, [-nrm[0], -nrm[1]]),
					"width": RoomDoc.DOOR_W, "height": RoomDoc.DOOR_H, "door_slot": door_slot}
	d["spawns"] = out
	var lights := Exterior.lights_for_spawns(doc)
	if not lights.is_empty():
		d["lights"] = lights
	var line := "%d objects (%d pieces%s) -> spawns.json" % [out.size(), shells, ", door slot %d" % int(door_slot) if door_slot != null else ""]
	if not fr.placed:
		line += "\nNOT PLACED YET: the anchor is a placeholder. Place it in game or type it in the Building tab."
	return [d, line]


# ---------------------------------------------------------------- game interiors (meta 0DRPz 0x7a, patched in place)
class Meta:
	var d: PackedByteArray
	var structs := {}   # hash -> [size, {member hash -> [offset, type]}]
	var blocks := []    # [hash, size, file offset or -1]

	func _init(data: PackedByteArray) -> void:
		d = data

	func ok() -> bool:
		return d.size() > 0x50 and d.slice(0x10, 0x15).get_string_from_ascii() == "0DRPz"

	func u32(o: int) -> int:
		return d.decode_u32(o)

	func u64(o: int) -> int:
		return d.decode_u64(o)

	static func sys(p: int) -> int:
		return p - 0x50000000 if p >= 0x50000000 and p < 0x60000000 else -1

	func parse() -> void:
		var nst := d.decode_u16(0x48)
		var nbl := d.decode_u16(0x4C)
		var st := sys(u64(0x28))
		for i in nst:
			var o := st + 32 * i
			var h := u32(o)
			var mp := sys(u64(o + 0x10))
			var size := u32(o + 0x18)
			var mc := d.decode_u16(o + 0x1E)
			var members := {}
			for k in mc:
				var m := mp + 16 * k
				members[u32(m)] = [u32(m + 4), d[m + 8]]
			structs[h] = [size, members]
		var it := sys(u64(0x38))
		for i in nbl:
			var o := it + 16 * i
			blocks.append([u32(o), u32(o + 4), sys(u64(o + 8))])

	func ptr(v: int) -> int:
		var bi := v & 0xFFF
		var off := v >> 20
		if bi >= 1 and bi <= blocks.size():
			var b: Array = blocks[bi - 1]
			if b[2] >= 0 and off < b[1]:
				return b[2] + off
		return sys(v)

	func member(sh: int, mh: int) -> int:
		var m = structs.get(sh, [0, {}])[1].get(mh)
		return -1 if m == null else int(m[0])

	func objects(sh: int) -> Array:
		var size: int = structs[sh][0]
		var out := []
		for b in blocks:
			if b[0] == sh and b[2] >= 0:
				for k in b[1] / size:
					out.append(b[2] + k * size)
		return out

	func array(at: int) -> Array:
		var base := ptr(u64(at))
		return [base, d.decode_u16(at + 8)] if base >= 0 else [-1, 0]

	## Entity offsets of the interior named `want` (joaat), in file order.
	func interior_entities(want: int) -> Array:
		for mo in objects(MLO):
			if u32(mo + member(MLO, F_ARCHETYPE)) != want:
				continue
			var a := array(mo + member(MLO, F_ENTITIES))
			var out := []
			for i in a[1]:
				out.append(ptr(u64(a[0] + 8 * i)))
			return out
		return []

	func set_f32s(o: int, vals: Array) -> void:
		for k in vals.size():
			d.encode_float(o + 4 * k, float(vals[k]))

	func set_entity(o: int, model: Variant, position: Variant, rotation: Variant, sxy: Variant, sz: Variant) -> void:
		if model != null:
			d.encode_u32(o + member(ENTITY, F_ENT_ARCHETYPE), RoomBuild.joaat(model))
			d.encode_u64(o + member(ENTITY, F_ENT_ASSET), RoomBuild.name64(model))
		if position != null:
			set_f32s(o + member(ENTITY, RoomBuild.joaat("position")), position)
		if rotation != null:
			set_f32s(o + member(ENTITY, RoomBuild.joaat("rotation")), rotation)
		if sxy != null and member(ENTITY, F_SCALEXY) >= 0:
			d.encode_float(o + member(ENTITY, F_SCALEXY), float(sxy))
		if sz != null and member(ENTITY, F_SCALEZ) >= 0:
			d.encode_float(o + member(ENTITY, F_SCALEZ), float(sz))

	func position_of(o: int) -> Array:
		var at := o + member(ENTITY, RoomBuild.joaat("position"))
		return [d.decode_float(at), d.decode_float(at + 4), d.decode_float(at + 8)]


static func _patch_interior(doc: RoomDoc) -> Array:
	var src := doc.source
	var orig := doc.work.path_join("original.bin")
	if not FileAccess.file_exists(orig) or not src.has("interior") or not src.has("archive"):
		return [false, "This room has no original.bin / source.json archive: nothing to patch."]
	var data := FileAccess.get_file_as_bytes(orig)
	var size := data.size()
	var m := Meta.new(data)
	if not m.ok():
		return [false, "original.bin is not a 0DRPz metadata resource."]
	m.parse()
	var ents := m.interior_entities(joaat(str(src.interior)))
	if ents.is_empty():
		return [false, "interior %s is not in original.bin." % src.interior]
	var spawns := []
	var edited := 0
	for k in doc.edits:
		var ed: Dictionary = doc.edits[k]
		var o: int = ents[int(k)]
		if doc.customs.has(str(ed.get("model", ""))) and not ed.get("hidden", false):
			# a custom model is not an archetype the interior can name: hide the slot, the mod spawns the model there
			spawns.append({"slot": int(k), "model": ed.model, "position": ed.get("position", m.position_of(o)),
					"rotation": ed.get("rotation", [0, 0, 0, 1])})
			ed = {"hidden": true}
		if ed.get("hidden", false):
			# hidden in place, shrunk to 1 %: moving ~500 entities under the floor hung the game (2026-12-05)
			m.set_entity(o, null, ed.get("position", m.position_of(o)), null, 0.01, 0.01)
		else:
			var sc = ed.get("scale")
			m.set_entity(o, ed.get("model"), ed.get("position"), ed.get("rotation"),
					sc[0] if sc != null else null, sc[1] if sc != null else null)
		edited += 1
	if m.d.size() != size:
		return [false, "internal error: the file size changed."]
	var out := doc.work.path_join("mod").path_join(str(src.archive).replace("\\", "/"))
	DirAccess.make_dir_recursive_absolute(out.get_base_dir())
	var f := FileAccess.open(out, FileAccess.WRITE)
	if f == null:
		return [false, "Could not write %s." % out]
	f.store_buffer(m.d)
	f.close()
	# custom models in a game interior: placed at runtime (world space needs source.json "world")
	var w = src.get("world")
	for s in spawns:
		var q: Array = s.rotation
		var yaw_local := rad_to_deg(2.0 * atan2(float(q[2]), float(q[3])))
		if w != null:
			var c := cos(deg_to_rad(w.yaw_deg))
			var sn := sin(deg_to_rad(w.yaw_deg))
			var p: Array = s.position
			s["world"] = [w.origin[0] + p[0] * c - p[1] * sn, w.origin[1] + p[0] * sn + p[1] * c, w.origin[2] + p[2]]
			s["heading_deg"] = fposmod(w.yaw_deg + yaw_local, 360.0)
		s["key"] = hex64(name64(s.model))
	RoomDoc.write_json(doc.work.path_join("spawns.json"), {"interior": src.interior, "spawns": spawns})
	return [true, "%d slots edited -> %s\n%d custom models -> spawns.json" % [edited, out, spawns.size()]]


## Patch original world placements from the room's copied metadata. One resource file
## per changed record. Y and Z stay the file's own floats unless the edit actually moved them.
static func _patch_area(doc: RoomDoc) -> Array:
	var by := {}
	var added := []
	for i in doc.n:
		var res := str(doc.slots[i].get("resource", ""))
		if res == "":
			if not doc.state(i).hidden and str(doc.state(i).model) != "sky_spare":
				added.append(i)
			continue
		if not by.has(res):
			by[res] = []
		by[res].append(i)
	var resources: Dictionary = doc.source.get("resources", {})
	var written: Array = []
	var changed := 0
	var review: Array = []
	var unknown: Array = []
	for res in by:
		var info: Dictionary = resources.get(res, {})
		var orig_rel := str(info.get("file", ""))
		var orig_path := doc.work.path_join(orig_rel)
		if orig_rel == "" or not FileAccess.file_exists(orig_path):
			return [false, "Missing the original metadata for %s." % res]
		var data := FileAccess.get_file_as_bytes(orig_path)
		var size := data.size()
		var m := Meta.new(data)
		if not m.ok():
			return [false, "%s is not a metadata resource." % res]
		m.parse()
		var touched := false
		var here := 0
		for i in by[res]:
			var s: Dictionary = doc.slots[i]
			var st := doc.state(i)
			var o := int(s.get("offset", -1))
			if o < 0:
				review.append({"id": str(s.get("placement_id", "")), "why": "no offset"})
				continue
			var arch_at := m.member(ENTITY, F_ENT_ARCHETYPE)
			if arch_at < 0 or m.u32(o + arch_at) != int(s.get("archetype", -1)):
				review.append({"id": str(s.get("placement_id", "")), "why": "archetype mismatch", "resource": res, "index": int(s.get("index", -1))})
				continue
			var file_pos := m.position_of(o)
			var orig: Array = s.position
			if absf(float(file_pos[0]) - float(orig[0])) > 0.001 or absf(float(file_pos[1]) - float(orig[1])) > 0.001 or absf(float(file_pos[2]) - float(orig[2])) > 0.001:
				review.append({"id": str(s.get("placement_id", "")), "why": "original position mismatch", "file": file_pos, "expected": orig})
				continue
			var editp: Array = st.position
			var newp := [file_pos[0], file_pos[1], file_pos[2]]
			var moved := false
			for k in 3:
				if absf(float(editp[k]) - float(orig[k])) > 0.0001:
					newp[k] = float(editp[k])
					moved = true
			# rotation is read raw from the file (Area._read_entities), so it is written back raw
			var rot = st.rotation if not _same4(st.rotation, s.rotation) else null
			if st.hidden:
				# deleted: shrunk to 1 % in place (the file can't lose a record; same as game interiors)
				m.set_entity(o, null, null, null, 0.01, 0.01)
			elif moved or rot != null:
				m.set_entity(o, null, newp if moved else null, rot, null, null)
			else:
				continue
			touched = true
			here += 1
		if not touched:
			continue
		if m.d.size() != size:
			return [false, "internal error: %s changed size." % res]
		var entry := str(info.get("archive", ""))
		if entry == "":
			unknown.append(res)   # no game path yet: these edits are kept but can't be written
			continue
		var out := doc.work.path_join("mod").path_join(entry)
		DirAccess.make_dir_recursive_absolute(out.get_base_dir())
		var f := FileAccess.open(out, FileAccess.WRITE)
		if f == null:
			return [false, "Could not write %s." % out]
		f.store_buffer(m.d)
		f.close()
		written.append(entry)
		changed += here
	# new props: not records the game file has, so the mod spawns them (world space, Z-up, like the slots)
	var spawns := []
	for i in added:
		var st := doc.state(i)
		var p: Array = st.position
		var o := {"slot": i, "model": st.model, "world": [float(p[0]), float(p[1]), float(p[2])],
				"heading_deg": snappedf(fposmod(yaw_deg_of(st.rotation), 360.0), 1e-4), "key": hex64(name64(st.model))}
		var e := q_to_euler_zyx(world_q(0.0, st.rotation))
		o["rotation_deg"] = [snappedf(rad_to_deg(e[0]), 1e-4), snappedf(rad_to_deg(e[1]), 1e-4), snappedf(fposmod(rad_to_deg(e[2]), 360.0), 1e-4)]
		if not is_equal_approx(float(st.scale[0]), 1.0) or not is_equal_approx(float(st.scale[1]), 1.0):
			o["scale"] = [float(st.scale[0]), float(st.scale[1])]
		spawns.append(o)
	var sp_path := doc.work.path_join("spawns.json")
	if spawns.is_empty():
		DirAccess.remove_absolute(sp_path)
	elif RoomDoc.write_json(sp_path, {"area": doc.name, "kind": "area", "spawns": spawns}) != OK:
		return [false, "Could not write spawns.json."]
	if not review.is_empty():
		RoomDoc.write_json(doc.work.path_join("review.json"), {"version": 1, "items": review})
		if changed == 0 and spawns.is_empty():
			return [false, "The edit was kept, but %d record(s) no longer match the game file. See review.json." % review.size()]
	var line := "%d placement(s) changed in %d file(s), %d new prop(s) -> spawns.json." % [changed, written.size(), spawns.size()]
	if not unknown.is_empty():
		var why := "Changes to the game's own objects here can't be installed yet: T.U.R.F. doesn't know the game file path of %s. Your edits are kept." % ", ".join(unknown)
		if spawns.is_empty() and written.is_empty():
			return [false, why]
		line += " " + why
	elif written.is_empty() and spawns.is_empty():
		line = "Nothing changed, so nothing was written."
	return [true, line]


static func _same4(a: Array, b: Array) -> bool:
	for k in 4:
		if absf(float(a[k]) - float(b[k])) > 1e-5:
			return false
	return true
