## A room workspace (rooms\<name>\): the files the browser editor's server read and wrote, handled here
## directly. Same formats, same validation, same backups, so a room opens the same in either editor.
class_name RoomDoc
extends RefCounted

const HISTORY_KEEP := 40
const HISTORY_EVERY := 60.0
const DOOR_W := 1.3
const DOOR_H := 2.4
const DOOR_MODEL := "prop_am_door_comind_01a_r"
const DOOR_MODELS := {
	"prop_am_door_comind_01a_r": 1.25, "prop_am_door_comind_01a_l": 1.25,
	"mint_door_40a_1m1_sr_r": 1.1, "mint_door_40a_1m1_sr_l": 1.1, "mint_door_40x_1m1_xx_b": 1.1,
}
const ROOM_COLORS := ["#6b7280", "#ff3ea5", "#3ec6ff", "#8a5cff", "#3ecf8e", "#f5b041", "#ff7a59", "#5ad1c4", "#c084fc", "#facc15"]
const CATS := [
	["Sign Letters", "^kit_x_lt_"],
	["Power & Utility", "breaker|fuse|junction|switchgear|lightswitch|power_?strip|switch_power|cabletray|cables_elec|board_elec|transformer|generator|substation|utilitypole|elec_cupboard|powerbox|aircon|hvac|(?:^|_)vent(?:_|$)|duct|exhaust|standpipe|hydrant|sprinkler|boiler|waterheater|heater|valve|gutter|downpipe|(?:^|_)pipe(?:s)?(?:_|$)|(?:^|_)socket(?:_|$)|(?:^|_)outlet(?:_|$)|(?:^|_)meter(?:_|$)|cctv|camera|alarm|intercom|extinguisher|satdish|satellite|antenna|solar|^kit_x_(dp|gt|wtk|ac|ac_w|ex_d|pp|ven|sol|ant|sat|pi|wr|el|hv|ur_gas|ur_sdh|ur_ant|ur_cam|ur_alm|ur_int|ur_fex|ur_fhy|ur_pip|rt_sol|rt_cell)(_|$)"],
	["Alley & Trash", "dumpster|trash|garbage|rubbish|recycle|(?:^|_)bin(?:_|$)|binbag|cardboard|debris|pallet|barrel|drum|crate|tarp|sack|(?:^|_)skip(?:_|$)|^kit_x_(ur_dmp|st_trsh)$"],
	["Architecture", "^kit_x_(wk|ov|pt|pg|ar|at|fe|st(?!_lp_|_atm|_vnm|_phn|_bus|_fnt|_brk|_trsh|_hyd)|rl|bw|jb|cl|cb|bt|bm|pl|rt(?!_sol|_cell)|dm|pd|lv|sc|fl|br|ld|vr|rm|mz|sp|co|fp|in(?!_chnd|_trkl|_neon)|gz|fn|bl|tr|sf|bn|ur_sh|ur_rad)(_|$)"],
	["Wallpapers & Surfaces", "^kit_x_(wp|wp4|clg|rfp)_"],
	["Street & Exterior", "bollard|fence|gate_|streetlight|lamppost|mailbox|postbox|scaffold|ladder|fireescape|balcony|railing|awning|canopy|parasol|umbrella|planter|palm|flag_|_ext_|exterior|^kit_x_(aw|cn|flg|mbx|ldr|bar|stf|rsf|st_atm|st_vnm|st_phn|st_bus|st_fnt|st_brk|st_hyd)(_|$)"],
	["Lighting", "(?:^|_)light(?:s)?(?:_|$)|(?:^|_)lamp(?:s)?(?:_|$)|fluoro|bulb|chandelier|sconce|^kit_x_lmp_|^kit_x_st_lp_|^kit_x_ur_(fl_w|em_l)$|^kit_x_in_(chnd|trkl_4|neon_4)$"],
	["Signs", "(?:^|_)sign(?:s|age)?(?:_|$)|(?:^|_)neon(?:s)?(?:_|$)|billboard|^kit_x_(sb|rsb)_|^kit_x_dc_(opn|cls|npk|arr|plq)"],
	["Seating", "sofa|couch|armchair|recliner|ottoman|chair|stool|bench|(?:^|_)seat(?:_|$)"],
	["Tables & Desks", "(?:^|_)table(?:s)?(?:_|$)|(?:^|_)desk(?:s)?(?:_|$)|counter|workbench|nightstand"],
	["Beds & Bedroom", "(?:^|_)bed(?:s|head)?(?:_|$)|mattress|bunkbed|crib|dresser|wardrobe|pillow"],
	["Kitchen & Appliances", "fridge|freezer|stove|oven|microwave|toaster|kettle|coffee|dishwasher|kitchen|washer|dryer|laundry"],
	["Bathroom", "toilet|bathtub|(?:^|_)bath(?:_|$)|shower|(?:^|_)sink(?:_|$)|basin|vanity|urinal|towel"],
	["Storage", "shelf|shelving|bookcase|bookshelf|(?:^|_)rack(?:_|$)|cabinet|cupboard|locker|(?:^|_)box(?:_|$)|basket|drawer|tank|(?:^|_)bag(?:_|$)"],
	["Electronics", "(?:^|_)tv(?:_|$)|television|monitor|computer|laptop|printer|speaker|stereo|jukebox|radio|phone|arcade"],
	["Decor", "poster|calendar|2d_|picture|painting|(?:^|_)frame(?:s)?(?:_|$)|plant|clock|(?:^|_)rug(?:s)?(?:_|$)|carpet|(?:^|_)mat(?:_|$)|curtain|blind|mirror|vase|candle|sculpture|^kit_x_(dc|dl|ps|num)(_|$)"],
	["Doors", "(?:^|_)door(?:s)?(?:_|$)|^kit_x_dr_"],
]

var work := ""
var name := ""
var kind := ""            # "building", "sky" or "" (a game interior)
var slots: Array = []     # [{slot, model, position[3], rotation[4], scale[2], room}]
var rooms: Array = []     # [{name, bbox[[3],[3]], label?}]
var edits: Dictionary = {}  # int slot -> {model?, position?, rotation?, scale?, hidden?}
var editor_settings: Dictionary = {}
var source: Dictionary = {}
var catalog: Array = []   # [{label, model}]
var customs := {}         # model -> true
var kit_models := {}      # model -> true (shared BuildKit models)
var model_index := {}     # model -> model.glb path (exported game models)
var shared_from := {}     # model -> shared library root it came from (thumbs live there too)
var n := 0
var first := 0            # room 0 is the game's limbo room when there are several

var re_locked := RegEx.create_from_string("(?i)^(bld_|kit_bld_)|(_shl|_shell|_lp|_branding|_decals?|_dtdlc|_rsflx|_utllx|_proxy|_pxy|doorframe|_occl|_shadow|_cables?)(_|$)")
var re_fixture := RegEx.create_from_string("(?i)(socket|switch|alarm|sprinkler|vent|cctv|camera|fire_|extinguisher|light|lamp|fluoro|sign|poster|calendar|_2d_|door|pipe|cable|clock|frame|decal|plug|thermostat|speaker|mirror|towel|dispenser|hook|rail)")
var re_shell := RegEx.create_from_string("(?i)^(bld_|kit_bld_)|(_shl|_shell|_occl|_shadow|_proxy|_pxy|_lp)(_|$)")
var re_hex := RegEx.create_from_string("^[0-9a-fA-F]{8}$")
var re_model := RegEx.create_from_string("^[A-Za-z0-9_]{1,64}$")
var _cats: Array = []
var _floor_cache := {}
var _locked_cache := {}
var _ipref := ""
var _iname := ""
var _source_mtime := 0
var recovered := ""       # what open_dir had to repair from .history (the UI says so)


static func project_dir() -> String:
	var exe_dir := OS.get_executable_path().get_base_dir()
	if not OS.has_feature("editor"):
		# Portable installs create their own rooms and library beside the executable.
		# A development export in this repo's build folder shares the repo's rooms and library.
		var parent := exe_dir.get_base_dir()
		if exe_dir.get_file() == "build" and FileAccess.file_exists(parent.path_join("project.godot")):
			return parent
		return exe_dir
	# Editor and script runs: the TURF repo itself (library/, rooms/ and library.cfg are git-ignored).
	return ProjectSettings.globalize_path("res://").trim_suffix("/")


static func rooms_dir() -> String:
	return project_dir().path_join("rooms")


static func list_rooms() -> PackedStringArray:
	var out := PackedStringArray()
	var d := DirAccess.open(rooms_dir())
	if d == null:
		return out
	for sub in d.get_directories():
		if FileAccess.file_exists(rooms_dir().path_join(sub).path_join("interior.json")):
			out.append(sub)
	out.sort()
	return out


static func read_json(path: String, fallback: Variant = null) -> Variant:
	if not FileAccess.file_exists(path):
		return fallback
	var t := FileAccess.get_file_as_string(path)
	var j := JSON.new()
	if j.parse(t) != OK:
		push_error("%s: %s (line %d)" % [path, j.get_error_message(), j.get_error_line()])
		return fallback
	return j.data


## Atomic write: a temp file, then a rename over the old one.
static func write_json(path: String, value: Variant) -> Error:
	var tmp := "%s.%d.tmp" % [path, OS.get_process_id()]
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(JSON.stringify(value, " ", false))
	f.close()
	return DirAccess.rename_absolute(tmp, path)


func open_dir(dir: String) -> String:
	work = dir
	var it = read_json(work.path_join("interior.json"))
	if typeof(it) != TYPE_DICTIONARY:
		return "No room at %s (interior.json is missing or broken)." % work
	name = str(it.get("interior", work.get_file()))
	kind = str(it.get("kind", ""))
	slots = it.get("slots", [])
	rooms = it.get("rooms", [])
	n = slots.size()
	first = 1 if rooms.size() > 1 else 0
	recovered = ""
	source = _load_guarded("source.json", {})
	_source_mtime = FileAccess.get_modified_time(work.path_join("source.json")) if FileAccess.file_exists(work.path_join("source.json")) else 0
	if kind == "":
		kind = str(source.get("kind", ""))
	var lay = _load_guarded("layout.json", {"edits": {}})
	edits = {}
	for k in lay.get("edits", {}):
		edits[int(k)] = lay["edits"][k]
	var settings: Variant = read_json(work.path_join("editor-settings.json"), {})
	editor_settings = settings if settings is Dictionary else {}
	catalog = read_json(work.path_join("catalog.json"), [])
	_scan_customs()
	_scan_kit()
	_scan_models()
	_iname = name.to_lower()
	_ipref = _iname.trim_suffix("_gf").trim_suffix("_int")
	for c in CATS:
		_cats.append([c[0], RegEx.create_from_string("(?i)" + c[1])])
	# the biggest unnamed room is the main hall
	var best := -1
	var best_n := -1
	for i in rooms.size():
		var cnt := 0
		for s in slots:
			if int(s.room) == i:
				cnt += 1
		if i > 0 and cnt > best_n and re_hex.search(str(rooms[i].name)):
			best_n = cnt
			best = i
	if best > 0:
		rooms[best]["label"] = "Main hall"
	if kind == "area":
		ensure_area_spares()
	return ""


## An area holds only the game's own placements, so a new prop had no slot to go into ("No free slots
## left"). Areas get AREA_SPARES empty "sky_spare" slots appended to interior.json (never in the game file):
## Build writes what is put in them to spawns.json for the mod to spawn. Topped up on every open.
const AREA_SPARES := 256
func ensure_area_spares() -> void:
	for i in n:
		if str(slots[i].model) == "sky_spare" and not edits.has(i):
			edits[i] = {"hidden": true}
	var need := AREA_SPARES - spares().size()
	if need <= 0:
		return
	var center: Array = source.get("center", [0.0, 0.0, 0.0])
	var at := [float(center[0]), float(center[1]), float(center[2]) if center.size() > 2 else 0.0]
	for k in need:
		slots.append({"slot": slots.size(), "model": "sky_spare", "position": at.duplicate(),
				"rotation": [0.0, 0.0, 0.0, 1.0], "scale": [1.0, 1.0], "room": 0, "spare": true})
		edits[slots.size() - 1] = {"hidden": true}
	n = slots.size()
	var f := work.path_join("interior.json")
	var it = read_json(f)
	if typeof(it) == TYPE_DICTIONARY:
		it["slots"] = slots
		write_json(f, it)


## A slot the area added for new props (not one of the game's own placements).
func is_added(i: int) -> bool:
	return str(slots[i].get("resource", "")) == ""


## A room file read so a damaged one never costs work: when it doesn't parse, it's set aside in
## .history and the newest good backup takes its place (recovered says what happened).
func _load_guarded(fname: String, fallback: Variant) -> Variant:
	var p := work.path_join(fname)
	if not FileAccess.file_exists(p):
		return fallback
	var j := JSON.new()
	if j.parse(FileAccess.get_file_as_string(p)) == OK and typeof(j.data) == typeof(fallback):
		return j.data
	var hdir := work.path_join(".history")
	DirAccess.make_dir_recursive_absolute(hdir)
	var t := Time.get_datetime_dict_from_system()
	var stamp := "%04d%02d%02d-%02d%02d%02d" % [t.year, t.month, t.day, t.hour, t.minute, t.second]
	DirAccess.copy_absolute(p, hdir.path_join("damaged-%s-%s" % [stamp, fname]))
	for f in history_files(fname):
		var b := JSON.new()
		if b.parse(FileAccess.get_file_as_string(hdir.path_join(f))) == OK and typeof(b.data) == typeof(fallback):
			write_json(p, b.data)
			recovered += "%s was damaged. Restored the backup from %s.\n" % [fname, history_label(f)]
			return b.data
	recovered += "%s was damaged and has no backup, so it starts empty. The damaged file is kept in .history.\n" % fname
	return fallback


## Backups of a room file in .history, newest first.
func history_files(fname := "layout.json") -> Array:
	var pre := fname.get_basename() + "-"
	var out := []
	var d := DirAccess.open(work.path_join(".history"))
	if d == null:
		return out
	for f in d.get_files():
		if f.begins_with(pre) and f.ends_with(".json"):
			out.append(f)
	out.sort()
	out.reverse()
	return out


## "layout-20261206-224110.json" -> "6 Dec 22:41"
static func history_label(f: String) -> String:
	var m := RegEx.create_from_string("(\\d{4})(\\d{2})(\\d{2})-(\\d{2})(\\d{2})(\\d{2})").search(f)
	if m == null:
		return f
	var months := ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
	return "%d %s %s:%s" % [m.get_string(3).to_int(), months[clampi(m.get_string(2).to_int() - 1, 0, 11)], m.get_string(4), m.get_string(5)]


func _scan_customs() -> void:
	customs = {}
	var d := DirAccess.open(work.path_join("custom"))
	if d:
		for f in d.get_files():
			if f.ends_with(".glb"):
				customs[f.get_basename()] = true


func _scan_kit() -> void:
	kit_models = {}
	var dir := BuildKit.kit_dir()
	if not DirAccess.dir_exists_absolute(dir):
		BuildKit.ensure_generated()
	var d := DirAccess.open(dir)
	if d:
		for f in d.get_files():
			if f.ends_with(".glb"):
				kit_models[f.get_basename()] = true


func _scan_models() -> void:
	model_index = {}
	shared_from = {}
	_scan_root(work.path_join("assets"))
	# the shared prop library (game props exported once for every room), after the room's own
	for root in shared_roots():
		var before := model_index.size()
		_scan_root(root)
		for m in model_index.keys().slice(before):
			shared_from[m] = root


## Model folders written by sixng: <root>/models/<archive>/<name>_<offset>/model.glb
func _scan_root(root: String) -> void:
	var base := root.path_join("models")
	var d := DirAccess.open(base)
	if d == null:
		return
	for arch in d.get_directories():
		var d2 := DirAccess.open(base.path_join(arch))
		if d2 == null:
			continue
		for sub in d2.get_directories():
			var m := sub.substr(0, sub.rfind("_")) if sub.rfind("_") > 0 else sub
			if model_index.has(m):
				continue
			var f := base.path_join(arch).path_join(sub).path_join("model.glb")
			if FileAccess.file_exists(f):
				model_index[m] = f


## Shared prop libraries: library.cfg [library] props = "D:/POOH6-mods/props" (several joined with ;).
static func shared_roots() -> Array:
	var cf := ConfigFile.new()
	if cf.load(ModelLoad.cfg_path()) != OK:
		return []
	var out := []
	for r in str(cf.get_value("library", "props", "")).split(";", false):
		var p := r.strip_edges()
		if p != "" and DirAccess.dir_exists_absolute(p.path_join("models")):
			out.append(p)
	## Buildings, ground and props exported for opened areas live here, whether or not library.cfg lists it.
	var meshes := ModelLoad.game_mesh_root()
	if not out.has(meshes) and DirAccess.dir_exists_absolute(meshes.path_join("models")):
		out.append(meshes)
	return out


## Where a model's .glb is: the room's own custom model, shared Build kit, exported game model, or stand-in.
func model_path(model: String) -> String:
	if customs.has(model):
		return work.path_join("custom").path_join(model + ".glb")
	if kit_models.has(model) or BuildKit.is_kit_model(model):
		var kp := BuildKit.kit_dir().path_join(model + ".glb")
		if FileAccess.file_exists(kp):
			return kp
	if model_index.has(model):
		return model_index[model]
	var stand := project_dir().path_join("standins").path_join(model + ".glb")
	if FileAccess.file_exists(stand):
		return stand
	return ""


# ---------------------------------------------------------------- names
func nice(model: String) -> String:
	if model == "":
		return ""
	var s := model.to_lower()
	if re_hex.search(s):
		return "Unknown model " + s
	for p in [_ipref + "_", _iname + "_", "prop_", "mint_", "v_", "p_", "am_", "ind_", "int_", "des_", "hei_", "xm_"]:
		if s.begins_with(p):
			s = s.substr(p.length())
	s = " ".join(s.replace("_", " ").split(" ", false))
	return s.substr(0, 1).to_upper() + s.substr(1)


## Friendly names for the door styles (their model ids say little).
static func door_label(model: String, with_side := true) -> String:
	var side := ""
	if with_side:
		side = " (right hinge)" if model.ends_with("_r") else (" (left hinge)" if model.ends_with("_l") else "")
	if model.begins_with("prop_am_door_comind"):
		return "Steel door" + side
	if model.begins_with("mint_door_40x"):
		return "Double door"
	if model.begins_with("mint_door"):
		return "Wood door" + side
	return ""


func label_of(model: String) -> String:
	if DOOR_MODELS.has(model):
		return door_label(model)
	if BuildKit.is_kit_model(model):
		return BuildKit.label_of(model)
	for c in catalog:
		if c.get("model") == model and str(c.get("label", "")) != "":
			var cl := str(c.label)
			return BuildKit._readable_fallback(model) if BuildKit._label_is_garbage(cl) else cl
	var s := nice(model)
	return BuildKit._readable_fallback(model) if BuildKit._label_is_garbage(s) else s


func room_name(i: int) -> String:
	if i < 0 or i >= rooms.size():
		return "no room"
	var r: Dictionary = rooms[i]
	if r.has("label"):
		return str(r.label)
	if i == 0 and first == 1:
		return "Outside / limbo"
	var nm := str(r.name)
	if not re_hex.search(nm):
		return nm.replace("_", " ").capitalize()
	return "Room %d" % i


func room_size(i: int) -> String:
	var b: Array = rooms[i].bbox
	return "%d × %d m" % [roundi(absf(b[1][0] - b[0][0])), roundi(absf(b[1][1] - b[0][1]))]


func is_fav(model: String) -> bool:
	for c in catalog:
		if c.get("model") == model:
			return true
	return false


func cat_of(model: String) -> String:
	if BuildKit.is_kit_model(model) and not BuildKit.is_shell_kit(model) and not model.begins_with("kit_x_"):
		return "Build kit"
	if customs.has(model):
		return "Custom"
	for c in _cats:
		if c[1].search(model):
			return c[0]
	return "Other"


func is_locked_model(model: String) -> bool:
	if not _locked_cache.has(model):
		_locked_cache[model] = re_locked.search(model) != null
	return _locked_cache[model]


# ---------------------------------------------------------------- slot state
func state(i: int) -> Dictionary:
	var s: Dictionary = slots[i]
	var e: Dictionary = edits.get(i, {})
	return {
		"model": str(e.get("model", s.model)), "position": e.get("position", s.position),
		"rotation": e.get("rotation", s.rotation), "scale": e.get("scale", s.get("scale", [1.0, 1.0])),
		"hidden": bool(e.get("hidden", false)), "locked": is_locked_model(str(s.model)),
		"user_locked": bool(e.get("locked", false)),
	}


func movable(i: int) -> bool:
	return not is_locked_model(str(slots[i].model))


func set_edit(i: int, patch: Dictionary) -> void:
	var s: Dictionary = slots[i]
	var e: Dictionary = edits.get(i, {}).duplicate()
	for k in patch:
		e[k] = patch[k]
	if e.get("model") == s.model:
		e.erase("model")
	if e.has("position") and _same(e.position, s.position, 1e-4):
		e.erase("position")
	if e.has("rotation") and _same(e.rotation, s.rotation, 1e-5):
		e.erase("rotation")
	if e.has("scale") and _same(e.scale, s.get("scale", [1.0, 1.0]), 1e-4):
		e.erase("scale")
	if not e.get("hidden", false):
		e.erase("hidden")
	else:
		e.erase("group")
	if str(e.get("group", "")) == "":
		e.erase("group")
	if not e.get("locked", false):
		e.erase("locked")
	if e.is_empty():
		edits.erase(i)
	else:
		edits[i] = e


func _same(a: Array, b: Array, eps: float) -> bool:
	if a.size() != b.size():
		return false
	for k in a.size():
		if absf(float(a[k]) - float(b[k])) >= eps:
			return false
	return true


func spares() -> Array:
	var out := []
	for i in n:
		var e: Dictionary = edits.get(i, {})
		if e.get("hidden", false) and movable(i):
			out.append(i)
	return out


func room_at(x: float, y: float, z: Variant = null) -> int:
	var best := -1
	var area := INF
	for i in rooms.size():
		if i < first:
			continue
		var b: Array = rooms[i].bbox
		if x < b[0][0] or x > b[1][0] or y < b[0][1] or y > b[1][1]:
			continue
		if z != null and (float(z) < b[0][2] - 0.6 or float(z) > b[1][2]):
			continue
		var ar: float = (b[1][0] - b[0][0]) * (b[1][1] - b[0][1])
		if ar < area:
			area = ar
			best = i
	return best


## A room's floor height: the most common base height of its floor-standing props.
func upper_floor_z() -> float:
	return float(source.get("upper_floor_z", 0.0)) if kind == "building" else 0.0


func floor_z(room: int) -> float:
	if _floor_cache.has(room):
		return _floor_cache[room]
	if room < 0 or room >= rooms.size():
		return 0.0
	# An open area's bounds dip below the street. The ground is the height most props share.
	if kind == "area":
		var counts := {}
		for s in slots:
			if int(s.room) != room:
				continue
			var z: float = roundf(float(s.position[2]) * 20.0) / 20.0
			counts[z] = int(counts.get(z, 0)) + 1
		var z0 := 0.0
		var best := 0
		for k in counts:
			if int(counts[k]) > best:
				best = int(counts[k])
				z0 = float(k)
		_floor_cache[room] = z0
		return z0
	var r: Dictionary = rooms[room]
	var counts := {}
	for s in slots:
		if int(s.room) != room or is_locked_model(str(s.model)) or re_fixture.search(str(s.model)):
			continue
		var z: float = roundf(float(s.position[2]) * 20.0) / 20.0
		if z < r.bbox[0][2] - 0.2 or z > r.bbox[0][2] + 1.5:
			continue
		counts[z] = counts.get(z, 0) + 1
	var z0: float = r.bbox[0][2]
	var best := 0
	for k in counts:
		if counts[k] > best:
			best = counts[k]
			z0 = k
	_floor_cache[room] = z0
	return z0


func interior_bounds() -> Array:
	var rs := rooms.slice(first)
	if rs.is_empty():
		return [[-5.0, -5.0, 0.0], [5.0, 5.0, 3.0]]
	var lo := [INF, INF, INF]
	var hi := [-INF, -INF, -INF]
	for r in rs:
		for k in 3:
			lo[k] = minf(lo[k], r.bbox[0][k])
			hi[k] = maxf(hi[k], r.bbox[1][k])
	return [lo, hi]


# ---------------------------------------------------------------- saving
func edits_json() -> Dictionary:
	var out := {}
	var keys := edits.keys()
	keys.sort()
	for k in keys:
		out[str(k)] = edits[k]
	return out


## "" if the layout can be reopened, else a readable reason.
func validate() -> String:
	for k in edits:
		var e: Dictionary = edits[k]
		if int(k) < 0 or int(k) >= n:
			return "edit %s: this room has slots 0-%d" % [k, n - 1]
		for f in e:
			if not f in ["model", "position", "rotation", "scale", "hidden", "group", "glows_night", "sign_meta", "locked"]:
				return "slot %s: unknown field %s" % [k, f]
		if e.has("locked") and typeof(e.locked) != TYPE_BOOL:
			return "slot %s: locked must be true or false" % k
		if e.has("model") and not re_model.search(str(e.model)):
			return "slot %s: model name must be 1-64 letters, digits or _" % k
		if e.has("position"):
			if typeof(e.position) != TYPE_ARRAY or e.position.size() != 3 or not _finite_all(e.position, -1e5, 1e5):
				return "slot %s: position must be 3 finite numbers (|x| <= 100000)" % k
		if e.has("rotation"):
			var q = e.rotation
			if typeof(q) != TYPE_ARRAY or q.size() != 4 or not _finite_all(q, -1.01, 1.01):
				return "slot %s: rotation must be a unit quaternion" % k
			var l := 0.0
			for v in q:
				l += float(v) * float(v)
			if l <= 0.9 or l >= 1.1:
				return "slot %s: rotation must be a unit quaternion" % k
		if e.has("scale"):
			if typeof(e.scale) != TYPE_ARRAY or e.scale.size() != 2 or not _finite_all(e.scale, 0.01, 100):
				return "slot %s: scale must be 2 numbers between 0.01 and 100" % k
	return ""


func _finite_all(a: Array, lo: float, hi: float) -> bool:
	for v in a:
		if typeof(v) != TYPE_FLOAT and typeof(v) != TYPE_INT:
			return false
		if is_nan(float(v)) or is_inf(float(v)) or float(v) < lo or float(v) > hi:
			return false
	return true


## Saves layout.json; "" on success, else why not. Keeps a rotating backup in .history (one a minute, 20 kept).
func save_layout() -> String:
	var why := validate()
	if why != "":
		return why
	_backup("layout.json")
	var err := write_json(work.path_join("layout.json"), {"edits": edits_json()})
	return "" if err == OK else "could not write layout.json (%s)" % error_string(err)


func save_source() -> Error:
	_backup("source.json")
	var err := write_json(work.path_join("source.json"), source)
	if err == OK:
		_source_mtime = FileAccess.get_modified_time(work.path_join("source.json"))
	return err


func _backup(fname: String) -> void:
	var p := work.path_join(fname)
	if not FileAccess.file_exists(p):
		return
	var pre := fname.get_basename() + "-"
	var hdir := work.path_join(".history")
	DirAccess.make_dir_recursive_absolute(hdir)
	var have := []
	var d := DirAccess.open(hdir)
	for f in d.get_files():
		if f.begins_with(pre) and f.ends_with(".json"):
			have.append(f)
	have.sort()
	if not have.is_empty():
		var last := FileAccess.get_modified_time(hdir.path_join(have[-1]))
		if Time.get_unix_time_from_system() - last < HISTORY_EVERY:
			return
	var t := Time.get_datetime_dict_from_system()
	var nm := pre + "%04d%02d%02d-%02d%02d%02d.json" % [t.year, t.month, t.day, t.hour, t.minute, t.second]
	DirAccess.copy_absolute(p, hdir.path_join(nm))
	have.append(nm)
	have.sort()
	for f in have.slice(0, maxi(0, have.size() - HISTORY_KEEP)):
		DirAccess.remove_absolute(hdir.path_join(f))


func save_editor_settings() -> Error:
	if work.is_empty():
		return ERR_UNCONFIGURED
	return write_json(work.path_join("editor-settings.json"), editor_settings)


func save_catalog() -> void:
	write_json(work.path_join("catalog.json"), catalog)


func toggle_fav(model: String) -> void:
	for k in catalog.size():
		if catalog[k].get("model") == model:
			catalog.remove_at(k)
			save_catalog()
			return
	catalog.append({"label": nice(model), "model": model})
	save_catalog()


## Re-read source.json if it changed on disk (the in-game placement tool saves the anchor there).
## True when it changed.
func reload_source() -> bool:
	var p := work.path_join("source.json")
	if not FileAccess.file_exists(p):
		return false
	var t := FileAccess.get_modified_time(p)
	if t == _source_mtime:
		return false
	_source_mtime = t
	var s = read_json(p, null)
	if typeof(s) != TYPE_DICTIONARY:
		return false
	source = s
	return true


## A building's anchor and door; "" or why not.
func save_entrance(anchor: Variant, doorway: Variant) -> String:
	if kind != "building":
		return "only buildings of our own have an anchor and a door"
	var src: Dictionary = _load_guarded("source.json", source.duplicate(true))
	if anchor != null:
		var o: Array = anchor.origin
		if o.size() != 3 or not _finite_all(o, -20000, 20000):
			return "origin must be x, y, z within the map (|v| <= 20000)"
		if not (float(o[2]) > -2000 and float(o[2]) < 3000):
			return "origin z must be the ground height (between -2000 and 3000)"
		if not _finite_all([anchor.yaw_deg], -720, 720):
			return "heading must be a number of degrees"
		var a: Dictionary = {"origin": [float(o[0]), float(o[1]), float(o[2])], "yaw_deg": fposmod(float(anchor.yaw_deg), 360.0)}
		src["anchor"] = a
	if doorway != null:
		var ds = doorway.get("door_slot")
		if ds != null and (int(ds) < 0 or int(ds) >= n):
			return "door_slot must be a slot number of this room"
		var dm := str(doorway.get("door_model", DOOR_MODEL))
		if not re_model.search(dm):
			return "door_model must be a model name"
		src["doorway"] = {"door_slot": ds, "door_model": dm}
	_backup("source.json")
	var err := write_json(work.path_join("source.json"), src)
	if err != OK:
		return "could not write source.json"
	source = src
	_source_mtime = FileAccess.get_modified_time(work.path_join("source.json"))
	return ""


## Adds a .glb to the room's custom models; "" or why not.
func import_glb(path: String, model: String) -> String:
	var re := RegEx.create_from_string("^[a-z][a-z0-9_]{2,47}$")
	if not re.search(model):
		return "name: lowercase letters, digits and _ (3-48), starting with a letter"
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null or f.get_buffer(4).get_string_from_ascii() != "glTF":
		return "not a .glb file (export glTF Binary from Blender)"
	var cdir := work.path_join("custom")
	DirAccess.make_dir_recursive_absolute(cdir)
	var tmp := cdir.path_join(model + ".glb.tmp")
	var err := DirAccess.copy_absolute(path, tmp)
	if err != OK:
		return "could not copy the file (%s)" % error_string(err)
	DirAccess.rename_absolute(tmp, cdir.path_join(model + ".glb"))
	var th := thumb_path(model)
	if FileAccess.file_exists(th):
		DirAccess.remove_absolute(th)
	customs[model] = true
	return ""


func thumb_path(model: String) -> String:
	if BuildKit.is_kit_model(model):
		return BuildKit.kit_dir().path_join("thumbs").path_join(model + ".webp")
	if shared_from.has(model):
		return str(shared_from[model]).path_join("thumbs").path_join(model + ".webp")
	return work.path_join("assets").path_join("thumbs").path_join(model + ".webp")


# ---------------------------------------------------------------- math shared by the views
static func to_world_q(q: Array) -> Quaternion:
	return Quaternion(-float(q[0]), -float(q[1]), -float(q[2]), float(q[3]))   # stored rotation is the inverse


static func to_stored_q(q: Quaternion) -> Array:
	return [snappedf(-q.x, 1e-7), snappedf(-q.y, 1e-7), snappedf(-q.z, 1e-7), snappedf(q.w, 1e-7)]


static func yaw_q(yaw: float) -> Array:
	return [0.0, 0.0, snappedf(-sin(yaw / 2.0), 1e-7), snappedf(cos(yaw / 2.0), 1e-7)]


static func yaw_of_q(q: Quaternion) -> float:
	return q.get_euler(EULER_ORDER_ZYX).z


static func round_arr(a: Array, step := 1e-4) -> Array:
	var out := []
	for v in a:
		out.append(snappedf(float(v), step))
	return out
