## Shared Build Kit: fixed catalog of 99 procedural GLB pieces (walls, posts, counters, islands,
## platforms, columns, and 3 m / 4 m shared building shell + 45° diagonal corner pieces).
##
## Pivot convention (game Z-up space):
##   - Origin (0, 0, 0) is at the bottom-centre of every piece (z = 0 sits on the floor).
##   - Wall, counter and island lengths are centred in X ([-L/2, +L/2]) and extend along local +X.
##   - Thickness / depth is centred in Y ([-T/2, +T/2]), with wall exterior facing -Y and interior +Y.
##   - Height extends upward along +Z ([0, H]).
##   - Diagonal floor/roof triangles (kit_bld_floor_tri, kit_bld_roof_tri_3m/4m) occupy the NW half
##     of a 4 m cell ([-2, +2]^2) with the SE corner cut at 45° (outward normal (+1, -1)/sqrt(2)),
##     rotated by 0 / 90 / 180 / -90 deg for se / ne / nw / sw.
class_name BuildKit
extends RefCounted

const BuildKitArch := preload("res://app/kit_arch.gd")
const BuildKitShop := preload("res://app/kit_shop.gd")
const BuildKitArchetypes := preload("res://app/kit_archetypes.gd")
const BuildKitArchetypesV2 := preload("res://app/kit_archetypes_v2.gd")
const BuildKitArchetypesV3 := preload("res://app/kit_archetypes_v3.gd")
const BuildKitArchetypesV4 := preload("res://app/kit_archetypes_v4.gd")
const BuildKitArchetypesV5 := preload("res://app/kit_archetypes_v5.gd")
const BuildKitSurfaces := preload("res://app/kit_surfaces.gd")
const BuildKitDetails := preload("res://app/kit_details.gd")
const BuildKitRoof := preload("res://app/kit_roof.gd")

const WALL_LENGTHS := [
	["05", 0.5],
	["1m", 1.0],
	["2m", 2.0],
	["4m", 4.0],
]
const WALL_HEIGHTS := [
	["3m", 3.0, "Full (3 m)"],
	["4m", 4.0, "Full (4 m)"],
	["half", 1.1, "Half (1.1 m)"],
	["rail", 0.9, "Railing (0.9 m)"],
]
const FINISHES := ["plaster", "wood", "concrete"]
const COUNTER_LENGTHS := [["1m", 1.0], ["2m", 2.0], ["3m", 3.0]]
const ISLAND_LENGTHS := [["2m", 2.0], ["3m", 3.0]]
const COUNTER_FINISHES := ["wood", "tile"]
const PLAT_SIZES := [["1x1", 1.0], ["2x2", 2.0], ["4x4", 4.0]]
const PLAT_HEIGHTS := [["02", 0.2], ["04", 0.4], ["06", 0.6]]
const COL_HEIGHTS := [["3m", 3.0], ["4m", 4.0]]

const ATLAS := 1024
const INSET := 4
const KIT_REGIONS := {
	"plaster": [0, 0, 512, 512],
	"wood": [512, 0, 1024, 512],
	"tile": [0, 512, 512, 768],
	"concrete": [512, 512, 768, 768],
	"rail_top": [768, 512, 1024, 768],
	"stone": [0, 768, 512, 1024],
	"trim": [512, 768, 1024, 1024],
}


static func kit_dir() -> String:
	return RoomDoc.project_dir().path_join("models").path_join("kit")


static func is_kit_model(m: String) -> bool:
	return m.begins_with("kit_")


static func is_shell_kit(m: String) -> bool:
	return m.begins_with("kit_bld_")


static func height_for_building(h: float) -> String:
	if is_equal_approx(h, 3.0):
		return "3m"
	if is_equal_approx(h, 4.0):
		return "4m"
	return ""


static func height_value(height_key: String) -> float:
	for h in WALL_HEIGHTS:
		if str(h[0]) == height_key:
			return float(h[1])
	return 3.0


static func wall_model(length: float, height_key: String, finish: String) -> String:
	var ltag := "05"
	for p in WALL_LENGTHS:
		if is_equal_approx(length, float(p[1])):
			ltag = str(p[0])
			break
	return "kit_wall_%s_%s_%s" % [ltag, height_key, finish]


static func post_model(height_key: String, finish: String) -> String:
	return "kit_post_%s_%s" % [height_key, finish]


const FAMILY_VERSIONS := {
	"core": 1,
	"ext_walls_a": 2,
	"ext_walls_b": 2,
	"ext_walls_c": 1,
	"ext_windows": 3,
	"ext_trims": 3,
	"ext_balconies": 3,
	"ext_roofs": 4,
	"ext_decor": 3,
	"ext_letters": 2,
	"ext_arch": 2,
	"ext_surfaces": 2,
	"ext_details": 2,
	"ext_roofs2": 12,
	"ext_shop": 3,
	"ext_arch_t": 1,
	"ext_arch_v2": 2,
	"ext_arch_v3": 1,
	"ext_arch_v4": 1,
	"ext_arch_v5": 1,
}
const EXT_FAMILIES := [
	"ext_walls_a", "ext_walls_b", "ext_walls_c", "ext_windows",
	"ext_trims", "ext_balconies", "ext_roofs", "ext_decor",
]


static func _ext_models_by_prefix(want_shell: bool) -> PackedStringArray:
	var out := PackedStringArray()
	for fam in EXT_FAMILIES:
		for nm in BuildKitExt.family_model_names(fam):
			var is_sh := nm.begins_with("kit_bld_")
			if is_sh == want_shell:
				out.append(nm)
	return out


static func library_models() -> PackedStringArray:
	var out := PackedStringArray()
	for f in COUNTER_FINISHES:
		for l in COUNTER_LENGTHS:
			out.append("kit_counter_%s_%s" % [l[0], f])
	for f in COUNTER_FINISHES:
		for l in ISLAND_LENGTHS:
			out.append("kit_island_%s_%s" % [l[0], f])
	for sz in PLAT_SIZES:
		for h in PLAT_HEIGHTS:
			out.append("kit_plat_%s_%s_concrete" % [sz[0], h[0]])
	for f in FINISHES:
		for h in COL_HEIGHTS:
			out.append("kit_col_04_%s_%s" % [h[0], f])
	for f in FINISHES:
		for h in WALL_HEIGHTS:
			out.append(post_model(str(h[0]), f))
	out.append_array(_ext_models_by_prefix(false))
	out.append_array(BuildKitArch.all_models())
	out.append_array(BuildKitSurfaces.all_models())
	out.append_array(BuildKitDetails.all_models())
	if ResourceLoader.exists("res://app/kit_letters.gd"):
		var kl: GDScript = load("res://app/kit_letters.gd")
		if kl != null and kl.has_method("all_models"):
			var lmods: PackedStringArray = kl.call("all_models")
			out.append_array(lmods)
	return out


static func core_shell_models() -> PackedStringArray:
	return PackedStringArray([
		"kit_bld_floor_4m",
		"kit_bld_floor_tri",
		"kit_bld_fl_2m",
		"kit_bld_fl_1m",
		"kit_bld_fl_05m",
		"kit_bld_roof_3m",
		"kit_bld_roof_4m",
		"kit_bld_roof_tri_3m",
		"kit_bld_roof_tri_4m",
		"kit_bld_rf_2m",
		"kit_bld_rf_1m",
		"kit_bld_rf_05m",
		"kit_bld_wall_3m",
		"kit_bld_wall_4m",
		"kit_bld_w2_3m",
		"kit_bld_w1_3m",
		"kit_bld_w05_3m",
		"kit_bld_w025_3m",
		"kit_bld_w2_4m",
		"kit_bld_w1_4m",
		"kit_bld_w05_4m",
		"kit_bld_w025_4m",
		"kit_bld_wall_door_3m",
		"kit_bld_wall_door_4m",
		"kit_bld_wall_door2_3m",
		"kit_bld_wall_door2_4m",
		"kit_bld_wall_diag_3m",
		"kit_bld_wall_diag_4m",
		"kit_bld_corner_3m",
		"kit_bld_corner_4m",
		"kit_bld_joint_3m",
		"kit_bld_joint_4m",
	])


static func shell_models() -> PackedStringArray:
	var out := core_shell_models()
	out.append_array(_ext_models_by_prefix(true))
	out.append_array(BuildKitRoof.all_models())
	out.append_array(BuildKitShop.all_models())
	out.append_array(BuildKitArchetypes.all_models())
	out.append_array(BuildKitArchetypesV2.all_models())
	out.append_array(BuildKitArchetypesV3.all_models())
	out.append_array(BuildKitArchetypesV4.all_models())
	out.append_array(BuildKitArchetypesV5.all_models())
	return out


static func all_models() -> PackedStringArray:
	var out := PackedStringArray()
	for f in FINISHES:
		for h in WALL_HEIGHTS:
			for l in WALL_LENGTHS:
				out.append("kit_wall_%s_%s_%s" % [l[0], h[0], f])
	out.append_array(library_models())
	out.append_array(shell_models())
	return out


## Readable words for the short codes inside kit piece names.
const _CODE_WORDS := {
	"sgl": "Single", "tal": "Tall", "prt": "Porthole", "par": "Paired", "bnd": "Ribbon", "shp": "Storefront",
	"dor": "Door", "gar": "Garage", "door": "Door",
	"wht": "White", "blk": "Black", "wod": "Wood", "grn": "Green", "blu": "Blue",
	"stn": "Stone", "drk": "Dark", "ter": "Terracotta", "cnc": "Concrete", "irn": "Iron", "gls": "Glass",
	"bal": "Balusters", "cbl": "Cable", "tle": "Tile", "rbr": "Rubber", "shg": "Shingle", "mtl": "Metal",
	"slt": "Slate", "cop": "Copper", "thc": "Wood shake",
	"cor": "Cornice", "pln": "Plinth", "cap": "Parapet cap", "ldg": "Ledge", "spt": "Spanish tile", "lin": "Lintel",
}


const _FINISH_WORDS := {
	"plsc": "Cream Plaster",
	"plsw": "White Plaster",
	"plsp": "Pastel Pink",
	"plsm": "Mint Plaster",
	"plsb": "Sky Blue",
	"brkr": "Red Brick",
	"brkw": "Whitewash Brick",
	"brkd": "Dark Brick",
	"conc": "Raw Concrete",
	"stuc": "Sand Stucco",
	"sidw": "White Clapboard",
	"metl": "Ribbed Metal",
	"stnb": "Brown Stone",
	"tilm": "Mosaic Tile",
	"cglb": "Blue Curtain Glass",
	"cglg": "Green Curtain Glass",
	"plsd": "Charcoal Plaster",
	"brkg": "Grey Brick",
	"stnw": "Limestone",
	"conp": "Precast Concrete",
	"bloc": "CMU Block",
	"metr": "Corrugated Metal",
	"mur1": "Palm Sunset Mural",
	"mur2": "Art Deco Mural",
	"terc": "Terracotta Plaster",
	"sage": "Sage Plaster",
	"ochr": "Ochre Stucco",
	"brky": "Yellow Buff Brick",
	"brkt": "Painted Teal Brick",
	"stnc": "Cobble Fieldstone",
	"stns": "Ashlar Slate Stone",
	"trvt": "Veined Travertine",
	"wood": "Cedar Shingles",
	"wdhr": "Horizontal Teak",
	"wddk": "Charred Timber",
	"tile": "White Subway Tile",
	"tlgr": "Emerald Deco Tile",
	"copr": "Patina Copper",
	"cglk": "Bronze Curtain Glass",
	"brtl": "Board-Formed Concrete",
	"wave": "Wave Cladding",
	"chev": "Chevron Boards",
	"gld": "Gold",
	"crm": "Cream",
}


static func _word(code: String) -> String:
	if _CODE_WORDS.has(code):
		return _CODE_WORDS[code]
	if _FINISH_WORDS.has(code):
		return _FINISH_WORDS[code]
	return code.capitalize()


static func _m(code: String) -> String:
	return code.replace("05", "0.5").replace("025", "0.25") + " m"


## Names for the coded facade, balcony, roof and fixture pieces ("kit_bld_wb1_sgl_3" ->
## "Window bay 1 m · Single · 3 m wall"). "" when the name is not one of them.
static func _decoded_label(m: String) -> String:
	var bld := m.begins_with("kit_bld_")
	var x := m.begins_with("kit_x_")
	if not bld and not x:
		return ""
	var p := m.trim_prefix("kit_bld_" if bld else "kit_x_").split("_")
	if p.is_empty():
		return ""
	var h: String = p[0]
	var n := p.size()
	if x:
		match h:
			"bar":
				return "Window bars · %s" % _word(p[1]) if n >= 2 else "Window bars"
			"ldr":
				return "Wall ladder · %s high" % _m(p[1]) if n >= 2 else "Wall ladder"
			"stf":
				return "Outdoor stair flight · %s rise" % _m(p[1]) if n >= 2 else "Outdoor stair flight"
			"rsf":
				return "Roof sign frame · %s" % _m(p[1]) if n >= 2 else "Roof sign frame"
			"cn":
				return "Canopy %s · %s" % [_m(p[1]), _word(p[2])] if n >= 3 else "Canopy"
			"lmp":
				return "Wall lamp · style %s" % p[1].to_upper() if n >= 2 else "Wall lamp"
			"dp":
				return "Downpipe · %s" % _m(p[1]) if n >= 2 else "Downpipe"
			"gt":
				return "Gutter · %s" % _m(p[1]) if n >= 2 else "Gutter"
			"rsb":
				return "Mounting rail · %s" % _m(p[1]) if n >= 2 else "Mounting rail"
		return ""
	# kit_bld_*
	if "shop_door" in m:
		return "Shopfront opening · %s wall" % _m(p[p.size() - 1])
	if h.begins_with("pr") and n >= 3:
		return "Shop pier · %s high · %s" % [_m(p[1]), _word(p[2])]
	if h.begins_with("uc") and n >= 3:
		return "Shop upper cladding · %s high · %s" % [_m(p[1]), _word(p[2])]
	if h.begins_with("fs") and n >= 3:
		return "Shop sign band · %s" % _word(p[2])
	if h.begins_with("mf"):
		return "Shopfront frame"
	if h.begins_with("sdl"):
		return "Shop door leaf"
	if h.begins_with("sds"):
		return "Shop door"
	if h.begins_with("wb") and n >= 3:
		var w := h.trim_prefix("wb")
		if p[1] == "door":
			return "Door bay 2 m · %s wall" % _m(p[2])
		return "Window bay %s · %s · %s wall" % [_m(w), _word(p[1]), _m(p[2])]
	if h.begins_with("kb") and n >= 4:
		return "Window bay %s · %s · %s wall · %s" % [_m(h.trim_prefix("kb")), _word(p[1]), _m(p[2]), _word(p[3])]
	match h:
		"sk":
			if n >= 4:
				return "Wall facing %s · %s high · %s" % [_m(p[1]), _m(p[2]), _word(p[3])]
		"wf":
			if n >= 3:
				return "Window frame · %s · %s" % [_word(p[1]), _word(p[2])]
		"gp":
			return "Window glass · %s" % _word(p[1]) if n >= 2 else "Window glass"
		"gl":
			return "Window glass, see-through · %s" % _word(p[1]) if n >= 2 else "Window glass"
		"wn":
			if n >= 3:
				return "Solid window · %s · %s" % [_word(p[1]), _word(p[2])]
		"sh":
			if n >= 3:
				return "Shutters · %s · %s" % [_word(p[1]), _word(p[2])]
		"wx":
			return "Window box · %s" % _word(p[1]) if n >= 2 else "Window box"
		"tr":
			if n >= 4:
				if p[1] == "lin":
					return "Lintel trim · %s window · %s" % [_word(p[2]), _word(p[3])]
				return "%s trim %s · %s" % [_word(p[1]), _m(p[2]), _word(p[3])]
		"tc":
			if n >= 4:
				return "%s trim corner %s° · %s" % [_word(p[1]), p[2], _word(p[3])]
		"qn":
			if n >= 3:
				return "Corner quoins · %s · %s" % [_m(p[1]), _word(p[2])]
		"pl":
			if n >= 3:
				return "Pilaster · %s · %s" % [_m(p[1]), _word(p[2])]
		"bc":
			if n >= 4:
				return "Balcony slab %s × %s m · %s" % [_m(p[1]), p[2].insert(1, ".") if p[2].length() == 2 else p[2], _word(p[3])]
		"bcc":
			if n >= 3:
				return "Balcony corner slab · %s" % _word(p[2])
		"rl":
			if n >= 3:
				return "Railing %s · %s" % [_m(p[2]), _word(p[1])]
		"rp":
			return "Railing post · %s" % _word(p[1]) if n >= 2 else "Railing post"
		"fel":
			return "Fire escape landing · %s" % _m(p[1]) if n >= 2 else "Fire escape landing"
		"fes":
			return "Fire escape stairs · %s" % _m(p[1]) if n >= 2 else "Fire escape stairs"
		"fed":
			return "Fire escape drop ladder"
		"feb":
			return "Fire escape bracket"
		"rfh":
			return "Roof access hatch · %s" % _m(p[1]) if n >= 2 else "Roof access hatch"
		"rd":
			if n >= 3:
				return "Roof deck %s · %s" % [_m(p[1]), _word(p[2])]
		"rbk":
			return "Rooftop stair hut"
		"rh":
			if n >= 3:
				return "Hip roof end %s span · %s (old)" % [_m(p[1]), _word(p[2])]
	return ""


## True when a decoded label still looks like raw model-id fragments: a token with
## digits glued to letters ("track14"), or a long run of plain words with no separator.
static func _label_is_garbage(s: String) -> bool:
	var plain := 0
	for w in s.split(" ", false):
		if w in ["\u00b7", "-", "/", "\u2013"]:
			continue
		plain += 1
		var t := w.to_lower()
		var has_d := false
		var has_l := false
		for ch in t:
			if ch >= "0" and ch <= "9":
				has_d = true
			elif ch >= "a" and ch <= "z":
				has_l = true
		if has_d and has_l and t.length() > 2 and not t.ends_with("m"):
			return true
	return plain > 7 and not s.contains("\u00b7")


## Last-resort readable name: the model's last plain word, with a "Metro" lead when
## the id says so ("..._dn_track14_railing" -> "Metro rail").
static func _readable_fallback(m: String) -> String:
	var words := []
	for t in m.to_lower().split("_", false):
		if t.length() < 3:
			continue
		var alpha := true
		for ch in t:
			if ch < "a" or ch > "z":
				alpha = false
				break
		if not alpha:
			continue
		if t in ["kit", "bld", "prop", "mint"]:
			continue
		words.append(t)
	if words.is_empty():
		return "Prop"
	var noun := str(words[words.size() - 1])
	if noun == "railing":
		noun = "rail"
	var lead := ""
	for w in words:
		if str(w).begins_with("metro"):
			lead = "Metro "
			break
	var out := lead + noun
	return out.substr(0, 1).to_upper() + out.substr(1)


static func _readable_or(m: String, s: String) -> String:
	return _readable_fallback(m) if _label_is_garbage(s) else s


static func label_of(m: String) -> String:
	var dec := _decoded_label(m)
	if dec != "":
		return dec
	var parts := m.split("_")
	if m.begins_with("kit_wall_") and parts.size() >= 5:
		var len_s := "0.5 m" if parts[2] == "05" else parts[2].replace("m", " m")
		var h_map := {"3m": "Wall", "4m": "Tall wall", "half": "Half wall", "rail": "Railing"}
		return "%s %s · %s" % [h_map.get(parts[3], "Wall"), len_s, parts[4].capitalize()]
	if m.begins_with("kit_post_") and parts.size() >= 4:
		var h_map := {"3m": "3 m", "4m": "4 m", "half": "Half", "rail": "Rail"}
		return "Wall post %s · %s" % [h_map.get(parts[2], parts[2]), parts[3].capitalize()]
	if m.begins_with("kit_counter_") and parts.size() >= 4:
		return "Counter %s · %s" % [parts[2].replace("m", " m"), parts[3].capitalize()]
	if m.begins_with("kit_island_") and parts.size() >= 4:
		return "Island %s · %s" % [parts[2].replace("m", " m"), parts[3].capitalize()]
	if m.begins_with("kit_plat_") and parts.size() >= 5:
		var hs := "0." + parts[3].trim_prefix("0") + " m"
		return "Platform %s · %s" % [parts[2].replace("x", "×"), hs]
	if m.begins_with("kit_col_04_") and parts.size() >= 5:
		return "Column %s · %s" % [parts[3].replace("m", " m"), parts[4].capitalize()]
	if m.begins_with("kit_bld_"):
		var rl := BuildKitRoof.label_of(m)
		if rl != "":
			return rl
		var old_roof := _old_roof_label(m)
		if old_roof != "":
			return old_roof
		if m.begins_with("kit_bld_fl_"):
			return "Floor " + m.trim_prefix("kit_bld_fl_").replace("05m", "0.5 m").replace("m", " m")
		if m.begins_with("kit_bld_rf_"):
			return "Roof " + m.trim_prefix("kit_bld_rf_").replace("05m", "0.5 m").replace("m", " m")
		if m.begins_with("kit_bld_joint_"):
			return "Joint " + m.trim_prefix("kit_bld_joint_").replace("m", " m")
		if m.begins_with("kit_bld_wall_door2_"):
			return "Door wall 2 m · " + m.trim_prefix("kit_bld_wall_door2_").replace("m", " m")
		if m.begins_with("kit_bld_w025_"):
			return "Wall 0.25 m · " + m.trim_prefix("kit_bld_w025_").replace("m", " m")
		if m.begins_with("kit_bld_w05_"):
			return "Wall 0.5 m · " + m.trim_prefix("kit_bld_w05_").replace("m", " m")
		if m.begins_with("kit_bld_w1_"):
			return "Wall 1 m · " + m.trim_prefix("kit_bld_w1_").replace("m", " m")
		if m.begins_with("kit_bld_w2_"):
			return "Wall 2 m · " + m.trim_prefix("kit_bld_w2_").replace("m", " m")
		return _readable_or(m, m.trim_prefix("kit_bld_").replace("_", " ").capitalize())
	if m.begins_with("kit_x_"):
		var rest := m.trim_prefix("kit_x_")
		var exact := {
			"wtk": "Water tank", "ac": "AC unit", "flg": "Flagpole", "mbx": "Mailbox",
			"num": "House number", "ant": "Antenna", "sat": "Satellite dish",
			"sol": "Solar panel", "sky": "Skylight", "ven": "Roof vent",
			"ac_w": "Wall AC unit", "ex_d": "Exhaust duct", "fe_drop": "Fire escape drop ladder",
			"rt_hvac": "Rooftop HVAC chiller", "rt_bill_4": "Rooftop billboard frame · 4 m", "rt_hel": "Rooftop exhaust stacks",
			"ld_4_cnc": "Loading dock · 4 m", "sf_4_irn": "Scaffolding bay · 4 m",
			"st_lp_irn": "Streetlamp · Iron", "st_lp_mod": "Streetlamp · Modern",
			"pi_vlv": "Pipe shutoff valve", "pi_sp_4": "Fire sprinkler pipe · 4 m",
			"wr_tr_4": "Cable tray · 4 m",
			"el_box_s": "Breaker box · Small", "el_box_l": "Breaker box · Large",
			"el_mtr": "Electric meter bank", "el_xfm": "Utility transformer",
			"el_gen": "Backup generator", "el_sw": "Safety knife switch",
			"hv_el": "HVAC duct elbow", "hv_vnt_s": "Louver vent · Small",
			"hv_vnt_l": "Louver vent · Large", "hv_fan": "Exhaust fan box",
			"hv_ac_2": "Twin AC condensers", "hv_ch": "Grease exhaust stack · 4 m",
			"ur_cam": "CCTV security camera", "ur_alm": "Alarm bell & strobe",
			"ur_int": "Entry intercom", "ur_fex": "Fire extinguisher",
			"ur_fhy": "Fire hydrant", "ur_sdh": "Satellite dish",
			"ur_ant": "TV mast antenna", "ur_fl_w": "Security floodlight",
			"ur_em_l": "Emergency exit sign", "ur_dmp": "Alley dumpster",
			"ur_gas": "Gas meter assembly", "ur_pip_b": "Boiler pipe manifold · 2 m",
			"dr_roll_4": "Roll-up garage door · 4 m", "dr_dbl_2": "Double glass door · 2 m",
			"dr_rev": "Revolving door", "dr_sec": "Steel security door",
			"rt_cell": "5G telecom mast", "rt_hel_p": "Rooftop helipad · 4×4 m",
			"rt_grn_4": "Rooftop greenhouse · 4 m",
			"st_atm": "Exterior ATM kiosk", "st_vnm": "Vending / news box",
			"st_phn": "Street phone booth", "st_bus": "Bus stop shelter · 4 m",
			"st_fnt": "Courtyard fountain", "st_trsh": "Street trash bin",
			"st_hyd_c": "Convex traffic mirror",
			"in_chnd": "Ceiling chandelier", "in_trkl_4": "Track lighting rail · 4 m",
			"in_neon_4": "Suspended linear light · 4 m",
		}
		if exact.has(rest):
			return exact[rest]
		var mat_names := {"irn": "Iron", "cnc": "Concrete", "wod": "Wood", "stn": "Stone", "wht": "White", "blk": "Black", "drk": "Dark steel", "ter": "Terracotta", "brk": "Brick", "gls": "Glass", "stl": "Steel", "cop": "Copper"}
		if rest.begins_with("rt_sol_"):
			return "Solar panel rack · %s m" % rest.trim_prefix("rt_sol_")
		if rest.begins_with("st_brk_"):
			return "Bike rack · %s m" % rest.trim_prefix("st_brk_")
		if rest.begins_with("in_crn_"):
			return "Crown molding · %s m" % rest.trim_prefix("in_crn_")
		if rest.begins_with("in_bsb_"):
			return "Baseboard trim · %s m" % rest.trim_prefix("in_bsb_")
		if rest.begins_with("in_bar_"):
			return "Bar / reception counter · %s m" % rest.trim_prefix("in_bar_")
		if rest.begins_with("in_shl_"):
			return "Built-in shelving · %s m" % rest.trim_prefix("in_shl_")
		if rest.begins_with("in_gls_"):
			return "Glass partition wall · %s m" % rest.trim_prefix("in_gls_")
		if rest.begins_with("pi_h"):
			var p := rest.split("_")
			return "Pipe run %s m · %s" % [p[1].trim_prefix("h"), mat_names.get(p[2], p[2].capitalize())]
		if rest.begins_with("pi_el_"):
			var p := rest.split("_")
			return "Pipe elbow · %s" % mat_names.get(p[2], p[2].capitalize())
		if rest.begins_with("pi_v"):
			return "Twin pipe riser · %s m" % rest.trim_prefix("pi_v").trim_suffix("_dbl")
		if rest.begins_with("pi_gsp_"):
			return "Downspout · %s m" % rest.trim_prefix("pi_gsp_")
		if rest.begins_with("wr_") and rest.ends_with("_sag"):
			var p := rest.split("_")
			return "Sagging wires · %s m" % p[1]
		if rest.begins_with("wr_h"):
			return "Cable bundle · %s m" % rest.trim_prefix("wr_h")
		if rest.begins_with("wr_v"):
			return "Service mast conduit · %s m" % rest.trim_prefix("wr_v")
		if rest.begins_with("hv_d"):
			return "HVAC rect duct · %s m" % rest.trim_prefix("hv_d")
		if rest.begins_with("hv_r"):
			return "HVAC spiral duct · %s m" % rest.trim_prefix("hv_r")
		if rest.begins_with("ur_rad_"):
			return "Steam radiator · %s m" % rest.trim_prefix("ur_rad_")
		if rest.begins_with("ur_sh_"):
			return "Security shutter · %s m" % rest.trim_prefix("ur_sh_")
		if rest.begins_with("rt_chm_"):
			var p := rest.split("_")
			return "Chimney stack · %s" % mat_names.get(p[2], p[2].capitalize())
		if rest.begins_with("rt_pgh_"):
			var p := rest.split("_")
			return "Roof bulkhead · %s" % mat_names.get(p[2], p[2].capitalize())
		if rest.begins_with("rt_sky_"):
			return "Pitched skylight · %s m" % rest.trim_prefix("rt_sky_")
		if rest.begins_with("rt_cup_"):
			var p := rest.split("_")
			return "Roof cupola · %s" % mat_names.get(p[2], p[2].capitalize())
		if rest.begins_with("dm_"):
			var p := rest.split("_")
			return "Roof dormer · %s" % mat_names.get(p[1], p[1].capitalize())
		if rest.begins_with("pd_"):
			var p := rest.split("_")
			return "Pediment %s m · %s" % [p[1], mat_names.get(p[2], p[2].capitalize())]
		if rest.begins_with("lv_"):
			var p := rest.split("_")
			return "Sun louver %s m · %s" % [p[1], mat_names.get(p[2], p[2].capitalize())]
		if rest.begins_with("sc_"):
			var p := rest.split("_")
			return "Privacy screen %s m · %s" % [p[1], mat_names.get(p[2], p[2].capitalize())]
		if rest.begins_with("fl_"):
			var p := rest.split("_")
			return "Facade fins %s m · %s" % [p[1], mat_names.get(p[2], p[2].capitalize())]
		if rest.begins_with("br_"):
			var p := rest.split("_")
			return "Skybridge %s m · %s" % [p[1], mat_names.get(p[2], p[2].capitalize())]
		if rest.begins_with("vr_"):
			var p := rest.split("_")
			return "Veranda porch %s m · %s" % [p[1], mat_names.get(p[2], p[2].capitalize())]
		if rest.begins_with("rm_"):
			var p := rest.split("_")
			return "Access ramp %s m · %s" % [p[1], mat_names.get(p[2], p[2].capitalize())]
		if rest.begins_with("mz_"):
			var p := rest.split("_")
			return "Mezzanine loft %s m · %s" % [p[1], mat_names.get(p[2], p[2].capitalize())]
		if rest.begins_with("sp_"):
			var p := rest.split("_")
			return "Spiral stairs %s m · %s" % [p[1], mat_names.get(p[2], p[2].capitalize())]
		if rest.begins_with("co_"):
			var p := rest.split("_")
			return "Coffered ceiling %s m · %s" % [p[1], mat_names.get(p[2], p[2].capitalize())]
		if rest.begins_with("fp_"):
			var p := rest.split("_")
			return "Fireplace · %s" % mat_names.get(p[1], p[1].capitalize())
		if rest.begins_with("in_ar_"):
			var p := rest.split("_")
			return "Arched niche · %s" % mat_names.get(p[2], p[2].capitalize())
		if rest.begins_with("gz_"):
			var p := rest.split("_")
			return "Gazebo %s m · %s" % [p[1], mat_names.get(p[2], p[2].capitalize())]
		if rest.begins_with("fn_"):
			var p := rest.split("_")
			if p[1] == "g":
				return "Iron gate · %s" % mat_names.get(p[2], p[2].capitalize())
			return "Fence %s m · %s" % [p[1], mat_names.get(p[2], p[2].capitalize())]
		if rest.begins_with("bl_"):
			var p := rest.split("_")
			return "Bollards · %s" % mat_names.get(p[1], p[1].capitalize())
		if rest.begins_with("tr_"):
			var p := rest.split("_")
			return "Vine trellis %s m · %s" % [p[1], mat_names.get(p[2], p[2].capitalize())]
		if rest.begins_with("bn_"):
			var p := rest.split("_")
			return "Bench %s m · %s" % [p[1], mat_names.get(p[2], p[2].capitalize())]
		if rest.begins_with("wp_") or rest.begins_with("wp4_"):
			var wp_names := {
				"flr": "Floral Damask", "str": "Classic Stripe", "dec": "Art Deco Fan", "bot": "Botanical Palm",
				"geo": "Mid-Century Geo", "pln": "Cream Linen", "blh": "Blush Velvet", "nvy": "Midnight Navy",
				"sge": "Olive Sage", "ter": "Warm Clay", "wnw": "White Wainscot", "wnd": "Oak Wainscot",
				"slt": "Wood Slats", "brk": "Loft Brick", "mrb": "Carrara Marble", "til": "Subway Tile",
			}
			var p := rest.split("_")
			if rest.begins_with("wp4_"):
				return "Wallpaper 4×4 m · %s" % wp_names.get(p[1], p[1].capitalize())
			return "Wallpaper %s m · %s" % [p[1], wp_names.get(p[2], p[2].capitalize())]
		if rest.begins_with("clg_"):
			var clg_names := {
				"tin": "Pressed Tin", "wod": "Wood Plank", "wdd": "Dark Walnut", "aco": "Acoustic Grid",
				"pls": "Molded Plaster", "cnc": "Raw Concrete", "slt": "Slatted Wood", "str": "Starry Theater",
			}
			var p := rest.split("_")
			return "Ceiling 4×4 m · %s" % clg_names.get(p[2], p[2].capitalize())
		if rest.begins_with("rfp_"):
			var rfp_names := {
				"grv": "Gravel Roof", "mem": "White Membrane", "pvr": "Concrete Pavers", "grs": "Green Roof Turf",
				"dck": "Teak Roof Deck", "til": "Terracotta Tile", "chk": "Checkered Tile", "hrg": "Herringbone Oak",
			}
			var p := rest.split("_")
			return "Roof/Floor 4×4 m · %s" % rfp_names.get(p[2], p[2].capitalize())
		if rest.begins_with("wk_"):
			var p := rest.split("_")
			var sz := "Corner" if p[1] == "c" else p[1] + " m"
			return "Walkway %s · %s" % [sz, mat_names.get(p[2], p[2].capitalize())]
		if rest.begins_with("ov_"):
			var p := rest.split("_")
			return "Overhang %s m · %s" % [p[1], mat_names.get(p[2], p[2].capitalize())]
		if rest.begins_with("pt_"):
			var p := rest.split("_")
			return ("%s %s m" % ["Marquee" if p[2] == "drk" else "Portico", p[1]]) + (" · Stone" if p[2] == "stn" else " · Dark")
		if rest.begins_with("pg_"):
			var p := rest.split("_")
			return "Pergola %s m · %s" % [p[1], mat_names.get(p[2], p[2].capitalize())]
		if rest.begins_with("ar_"):
			var p := rest.split("_")
			return "Archway %s m · %s" % [p[1], mat_names.get(p[2], p[2].capitalize())]
		if rest.begins_with("at_"):
			var p := rest.split("_")
			return "Arch trim %s m · %s" % [p[1], mat_names.get(p[2], p[2].capitalize())]
		if rest.begins_with("fe_full"):
			return "Fire escape full · %s m" % rest.trim_prefix("fe_full")
		if rest.begins_with("fe_l"):
			return "Fire escape landing · %s m" % rest.trim_prefix("fe_l")
		if rest.begins_with("fe_s"):
			return "Fire escape stairs · %s m" % rest.trim_prefix("fe_s")
		if rest.begins_with("st_"):
			var p := rest.split("_")
			if p[1] == "s":
				return "Stoop stairs · %s" % mat_names.get(p[2], p[2].capitalize())
			return "Stairs %s m · %s" % [p[1], mat_names.get(p[2], p[2].capitalize())]
		if rest.begins_with("rl_"):
			var p := rest.split("_")
			return "Railing %s m · %s" % [p[1], mat_names.get(p[2], p[2].capitalize())]
		if rest.begins_with("bw_"):
			var p := rest.split("_")
			return "Bay window %s m · %s" % [p[1], mat_names.get(p[2], p[2].capitalize())]
		if rest.begins_with("jb_"):
			var p := rest.split("_")
			return "Juliet balcony %s m · %s" % [p[1], mat_names.get(p[2], p[2].capitalize())]
		if rest.begins_with("cl_"):
			var p := rest.split("_")
			return "Column %s m · %s" % [p[1], mat_names.get(p[2], p[2].capitalize())]
		if rest.begins_with("cb_"):
			var p := rest.split("_")
			return "Corbel bracket · %s" % mat_names.get(p[1], p[1].capitalize())
		if rest.begins_with("bt_"):
			var p := rest.split("_")
			return "Wall buttress %s m · %s" % [p[1], mat_names.get(p[2], p[2].capitalize())]
		if rest.begins_with("bm_"):
			var p := rest.split("_")
			return "Ceiling beam %s m · %s" % [p[1], mat_names.get(p[2], p[2].capitalize())]
		if rest.begins_with("pl_"):
			var p := rest.split("_")
			return "Planter box %s m · %s" % [p[1], mat_names.get(p[2], p[2].capitalize())]
		if rest.begins_with("pp_v"):
			return "Wall pipe %s m" % rest.trim_prefix("pp_v")
		if rest.begins_with("ps_"):
			return "Stripe " + rest.trim_prefix("ps_").replace("_", " ")
		if rest.begins_with("aw_"):
			return "Awning " + rest.trim_prefix("aw_").replace("_", " ")
		if rest.begins_with("lt_"):
			return _letter_label(rest.trim_prefix("lt_"))
		if rest.begins_with("sb_"):
			var sbp := rest.split("_")
			if sbp.size() >= 3:
				return "Sign backboard %s m · %s" % [sbp[1], {"blk": "Black", "wht": "White", "red": "Red", "blu": "Blue"}.get(sbp[2], sbp[2])]
		if rest.begins_with("dc_"):
			return "Decal " + rest.trim_prefix("dc_").replace("_", " ")
		if rest.begins_with("dl_"):
			return "Decal " + rest.trim_prefix("dl_").replace("_", " ")
		return _readable_or(m, rest.replace("_", " ").capitalize())
	return _readable_or(m, m.trim_prefix("kit_").replace("_", " ").capitalize())


# ---------------------------------------------------------------- procedural kit atlas
static func _tex_plaster(size := 512) -> Image:
	var im := Image.create(size, size, false, Image.FORMAT_RGB8)
	im.fill(Color8(226, 222, 214))
	RoomCreator._fill_rect(im, 0, size - 48, size, size, Color8(188, 182, 172))
	RoomCreator._fill_rect(im, 0, size - 52, size, size - 48, Color8(160, 154, 144))
	var n1 := RoomCreator._noise_grid(size, size, 4.5, 101, 2)
	var n2 := RoomCreator._noise_grid(size, size, 3.0, 102, 14)
	var comb := PackedFloat32Array()
	comb.resize(size * size)
	for i in size * size:
		comb[i] = n1[i] + n2[i]
	RoomCreator._add_noise(im, comb)
	return im


static func _tex_wood(size := 512) -> Image:
	var im := Image.create(size, size, false, Image.FORMAT_RGB8)
	im.fill(Color8(122, 82, 52))
	var rnd := RandomNumberGenerator.new()
	rnd.seed = 202
	var plank := 64
	for x in range(0, size, plank):
		var tone := rnd.randi_range(-10, 10)
		var col := Color8(clampi(124 + tone, 0, 255), clampi(84 + tone, 0, 255), clampi(54 + tone / 2, 0, 255))
		RoomCreator._fill_rect(im, x, 0, x + plank - 2, size, col)
		RoomCreator._fill_rect(im, x + plank - 2, 0, x + plank, size, Color8(72, 46, 28))
	RoomCreator._add_noise(im, RoomCreator._noise_grid(size, size, 5.0, 203, 2))
	return im


static func _tex_tile(w := 512, h := 256) -> Image:
	var im := Image.create(w, h, false, Image.FORMAT_RGB8)
	im.fill(Color8(194, 198, 202))
	var step := 64
	for y in range(0, h, step):
		for x in range(0, w, step):
			RoomCreator._fill_rect(im, x + 2, y + 2, x + step - 2, y + step - 2, Color8(214, 218, 222))
			RoomCreator._stroke_rect(im, x + 2, y + 2, x + step - 2, y + step - 2, Color8(168, 174, 180), 1)
	RoomCreator._add_noise(im, RoomCreator._noise_grid(w, h, 3.0, 303, 2))
	return im


static func _tex_stone(w := 512, h := 256) -> Image:
	var im := Image.create(w, h, false, Image.FORMAT_RGB8)
	im.fill(Color8(230, 226, 218))
	var n1 := RoomCreator._noise_grid(w, h, 6.0, 404, 3)
	var n2 := RoomCreator._noise_grid(w, h, 4.0, 405, 16)
	var comb := PackedFloat32Array()
	comb.resize(w * h)
	for i in w * h:
		comb[i] = n1[i] + n2[i]
	RoomCreator._add_noise(im, comb)
	return im


static func _tex_rail_top(w := 256, h := 256) -> Image:
	var im := Image.create(w, h, false, Image.FORMAT_RGB8)
	im.fill(Color8(54, 58, 66))
	RoomCreator._add_noise(im, RoomCreator._noise_grid(w, h, 3.0, 505, 2))
	return im


static func _tex_trim(w := 512, h := 256) -> Image:
	var im := Image.create(w, h, false, Image.FORMAT_RGB8)
	im.fill(Color8(168, 164, 158))
	RoomCreator._add_noise(im, RoomCreator._noise_grid(w, h, 4.0, 606, 2))
	return im


static func write_kit_atlas(path: String) -> PackedByteArray:
	var im := Image.create(ATLAS, ATLAS, false, Image.FORMAT_RGB8)
	var parts := {
		"plaster": _tex_plaster(512),
		"wood": _tex_wood(512),
		"tile": _tex_tile(512, 256),
		"concrete": RoomCreator.tex_concrete(256),
		"rail_top": _tex_rail_top(256, 256),
		"stone": _tex_stone(512, 256),
		"trim": _tex_trim(512, 256),
	}
	for k in KIT_REGIONS:
		var r: Array = KIT_REGIONS[k]
		var rw := int(r[2]) - int(r[0])
		var rh := int(r[3]) - int(r[1])
		var part: Image = parts[k]
		if part.get_width() != rw or part.get_height() != rh:
			part.resize(rw, rh, Image.INTERPOLATE_LANCZOS)
		im.blit_rect(part, Rect2i(0, 0, rw, rh), Vector2i(int(r[0]), int(r[1])))
	im.save_png(path)
	return im.save_png_to_buffer()


# ---------------------------------------------------------------- mesh builders
static func _kbox(x0: float, x1: float, y0: float, y1: float, z0: float, z1: float, faces: Dictionary) -> Dictionary:
	var pos := PackedVector3Array()
	var nrm := PackedVector3Array()
	var uv := PackedVector2Array()
	var idx := PackedInt32Array()
	for fname in ["+z", "-z", "-y", "+y", "-x", "+x"]:
		var spec = faces.get(fname)
		if spec == null:
			continue
		var region := str(spec[0])
		var frame = spec[1]
		var f := RoomCreator._face_quad(fname, x0, x1, y0, y1, z0, z1)
		var n: Vector3 = f[0]
		var quad: Array = f[1]
		var ua := int(f[2])
		var va := int(f[3])
		var lo := Vector3(INF, INF, INF)
		var hi := Vector3(-INF, -INF, -INF)
		for c in quad:
			lo = lo.min(c)
			hi = hi.max(c)
		if frame != null:
			lo = frame[0]
			hi = frame[1]
		var reg: Array = KIT_REGIONS[region]
		var rx0 := float(int(reg[0]) + INSET)
		var ry0 := float(int(reg[1]) + INSET)
		var rx1 := float(int(reg[2]) - INSET)
		var ry1 := float(int(reg[3]) - INSET)
		var base := pos.size()
		for c in quad:
			var u := clampf((c[ua] - lo[ua]) / maxf(hi[ua] - lo[ua], 1e-6), 0.0, 1.0)
			var v := clampf(1.0 - (c[va] - lo[va]) / maxf(hi[va] - lo[va], 1e-6), 0.0, 1.0)
			pos.append(c)
			nrm.append(n)
			uv.append(Vector2((rx0 + u * (rx1 - rx0)) / float(ATLAS), (ry0 + v * (ry1 - ry0)) / float(ATLAS)))
		idx.append_array([base, base + 1, base + 2, base, base + 2, base + 3])
	return {"pos": pos, "nrm": nrm, "uv": uv, "idx": idx}


static func _kbox_all(x0: float, x1: float, y0: float, y1: float, z0: float, z1: float, region: String, top_region := "", cap_region := "") -> Dictionary:
	var top_r := top_region if top_region != "" else region
	var bot_r := cap_region if cap_region != "" else region
	return _kbox(x0, x1, y0, y1, z0, z1, {
		"+z": [top_r, null],
		"-z": [bot_r, null],
		"-y": [region, null],
		"+y": [region, null],
		"-x": [cap_region if cap_region != "" else region, null],
		"+x": [cap_region if cap_region != "" else region, null],
	})


static func _wall_segment_mesh(length: float, h_key: String, finish: String) -> Dictionary:
	var hx := length / 2.0
	if h_key != "rail":
		var h := height_value(h_key)
		return _kbox_all(-hx, hx, -0.1, 0.1, 0.0, h, finish, "trim", finish)
	# Railing (0.9 m high): bottom curb, top handrail, end + intermediate posts, thin mid panel.
	var parts: Array = []
	parts.append(_kbox_all(-hx, hx, -0.05, 0.05, 0.0, 0.06, finish, finish, finish))
	parts.append(_kbox_all(-hx, hx, -0.04, 0.04, 0.82, 0.90, "rail_top", "rail_top", "rail_top"))
	parts.append(_kbox_all(-hx + 0.02, hx - 0.02, -0.02, 0.02, 0.06, 0.78, finish, finish, finish))
	var n_posts := maxi(2, roundi(length) + 1)
	for k in n_posts:
		var t := float(k) / float(n_posts - 1)
		var px := lerpf(-hx + 0.04, hx - 0.04, t)
		parts.append(_kbox_all(px - 0.04, px + 0.04, -0.045, 0.045, 0.06, 0.82, finish, finish, finish))
	return RoomCreator.merge_meshes(parts)


static func _post_mesh(h_key: String, finish: String) -> Dictionary:
	if h_key == "rail":
		return RoomCreator.merge_meshes([
			_kbox_all(-0.05, 0.05, -0.05, 0.05, 0.0, 0.82, finish),
			_kbox_all(-0.055, 0.055, -0.055, 0.055, 0.82, 0.90, "rail_top"),
		])
	var h := height_value(h_key)
	return _kbox_all(-0.1, 0.1, -0.1, 0.1, 0.0, h, finish, "trim", finish)


static func _counter_mesh(length: float, depth: float, finish: String) -> Dictionary:
	var hx := length / 2.0
	var hy := depth / 2.0
	return RoomCreator.merge_meshes([
		_kbox_all(-hx + 0.02, hx - 0.02, -hy + 0.04, hy - 0.02, 0.0, 0.10, "rail_top"),
		_kbox_all(-hx, hx, -hy, hy, 0.10, 0.84, finish),
		_kbox_all(-hx - 0.015, hx + 0.015, -hy - 0.02, hy + 0.02, 0.84, 0.90, "stone"),
	])


static func _platform_mesh(size_m: float, h: float) -> Dictionary:
	var hs := size_m / 2.0
	var tread := minf(0.05, h * 0.3)
	return RoomCreator.merge_meshes([
		_kbox_all(-hs, hs, -hs, hs, 0.0, h - tread, "concrete"),
		_kbox_all(-hs, hs, -hs, hs, h - tread, h, "stone"),
	])


static func _column_mesh(h: float, finish: String) -> Dictionary:
	return RoomCreator.merge_meshes([
		_kbox_all(-0.22, 0.22, -0.22, 0.22, 0.0, 0.14, "trim"),
		_kbox_all(-0.20, 0.20, -0.20, 0.20, 0.14, h - 0.14, finish),
		_kbox_all(-0.22, 0.22, -0.22, 0.22, h - 0.14, h, "trim"),
	])


# ---------------------------------------------------------------- diagonal shell meshes (RoomCreator atlas)
static func _shell_uv(c: Vector3, lo: Vector3, hi: Vector3, ua: int, va: int, region: String) -> Vector2:
	var reg: Array = RoomCreator.REGIONS[region]
	var rx0 := float(int(reg[0]) + RoomCreator.INSET)
	var ry0 := float(int(reg[1]) + RoomCreator.INSET)
	var rx1 := float(int(reg[2]) - RoomCreator.INSET)
	var ry1 := float(int(reg[3]) - RoomCreator.INSET)
	var u := clampf((c[ua] - lo[ua]) / maxf(hi[ua] - lo[ua], 1e-6), 0.0, 1.0)
	var v := clampf(1.0 - (c[va] - lo[va]) / maxf(hi[va] - lo[va], 1e-6), 0.0, 1.0)
	return Vector2((rx0 + u * (rx1 - rx0)) / float(RoomCreator.ATLAS), (ry0 + v * (ry1 - ry0)) / float(RoomCreator.ATLAS))


static func _tri_prism_mesh(z0: float, z1: float, top_reg: String, bot_reg: String, side_reg: String) -> Dictionary:
	var h := RoomCreator.TILE / 2.0
	var pts := [Vector2(-h, -h), Vector2(h, h), Vector2(-h, h)]
	var lo := Vector3(-h, -h, z0)
	var hi := Vector3(h, h, z1)
	var pos := PackedVector3Array()
	var nrm := PackedVector3Array()
	var uv := PackedVector2Array()
	var idx := PackedInt32Array()

	# Top (+Z, CCW)
	var b := pos.size()
	for p in pts:
		var v := Vector3(p.x, p.y, z1)
		pos.append(v)
		nrm.append(Vector3(0, 0, 1))
		uv.append(_shell_uv(v, lo, hi, 0, 1, top_reg))
	idx.append_array([b, b + 1, b + 2])

	# Bottom (-Z, CW from +Z)
	b = pos.size()
	for p in [pts[0], pts[2], pts[1]]:
		var v := Vector3(p.x, p.y, z0)
		pos.append(v)
		nrm.append(Vector3(0, 0, -1))
		uv.append(_shell_uv(v, lo, hi, 0, 1, bot_reg))
	idx.append_array([b, b + 1, b + 2])

	# 3 side quads
	for k in 3:
		var p: Vector2 = pts[k]
		var q: Vector2 = pts[(k + 1) % 3]
		var edge := q - p
		var n := Vector3(edge.y, -edge.x, 0.0).normalized()
		var quad := [Vector3(p.x, p.y, z0), Vector3(q.x, q.y, z0), Vector3(q.x, q.y, z1), Vector3(p.x, p.y, z1)]
		var ua := 0 if absf(edge.x) >= absf(edge.y) else 1
		var elo := Vector3(minf(p.x, q.x), minf(p.y, q.y), z0)
		var ehi := Vector3(maxf(p.x, q.x), maxf(p.y, q.y), z1)
		b = pos.size()
		for c in quad:
			pos.append(c)
			nrm.append(n)
			uv.append(_shell_uv(c, elo, ehi, ua, 2, side_reg))
		idx.append_array([b, b + 1, b + 2, b, b + 2, b + 3])

	return {"pos": pos, "nrm": nrm, "uv": uv, "idx": idx}


static func _shell_wall_mesh(L: float, H: float, door := false) -> Dictionary:
	var hx := L / 2.0
	var t := RoomCreator.WALL_T / 2.0
	var R := H + RoomCreator.SLAB
	var top := R + RoomCreator.PARAPET
	var fac := [Vector3(-hx, -t, -RoomCreator.SLAB), Vector3(hx, t, R)]
	var inn := [Vector3(-hx, -t, 0.0), Vector3(hx, t, H)]
	var par := [Vector3(-hx, -t, R), Vector3(hx, t, top)]
	var band := func(xa: float, xb: float, za: float, zb: float, inside: Array, outside: Array, topface: Variant = "parapet", bottom: Variant = null) -> Dictionary:
		return RoomCreator.abox(xa, xb, -t, t, za, zb, {
			"-y": outside, "+y": inside, "-x": ["concrete", null], "+x": ["concrete", null],
			"+z": [topface, null] if topface != null else null,
			"-z": [bottom, null] if bottom != null else null,
		})
	var parts := [
		band.call(-hx, hx, -RoomCreator.SLAB, 0.0, ["concrete", null], ["facade", fac], null, "concrete"),
		band.call(-hx, hx, H, R, ["ceiling", null], ["facade", fac], null),
		band.call(-hx, hx, R, top, ["parapet", par], ["parapet", par]),
	]
	if door:
		var a := -RoomCreator.DOOR_W / 2.0
		var b := RoomCreator.DOOR_W / 2.0
		parts.append(band.call(-hx, a, 0.0, H, ["wallin", inn], ["facade", fac], null))
		parts.append(band.call(b, hx, 0.0, H, ["wallin", inn], ["facade", fac], null))
		parts.append(band.call(a, b, RoomCreator.DOOR_H, H, ["wallin", inn], ["facade", fac], null, "concrete"))
		parts.append(RoomCreator.abox(a, b, -t, t, -0.02, 0.0, {"+z": ["concrete", null]}))
	else:
		parts.append(band.call(-hx, hx, 0.0, H, ["wallin", inn], ["facade", fac], null))
	return RoomCreator.merge_meshes(parts)


static func _shell_joint_mesh(H: float) -> Dictionary:
	var r := 0.098
	var sides := 12
	var R := H + RoomCreator.SLAB
	var top := R + RoomCreator.PARAPET
	var pos := PackedVector3Array()
	var nrm := PackedVector3Array()
	var uv := PackedVector2Array()
	var idx := PackedInt32Array()
	var shell_uv := func(u: float, v: float, reg_name: String) -> Vector2:
		var reg: Array = RoomCreator.REGIONS[reg_name]
		var rx0 := float(reg[0] + RoomCreator.INSET)
		var ry0 := float(reg[1] + RoomCreator.INSET)
		var rx1 := float(reg[2] - RoomCreator.INSET)
		var ry1 := float(reg[3] - RoomCreator.INSET)
		return Vector2((rx0 + clampf(u, 0.0, 1.0) * (rx1 - rx0)) / float(RoomCreator.ATLAS),
				(ry0 + clampf(v, 0.0, 1.0) * (ry1 - ry0)) / float(RoomCreator.ATLAS))
	var add_ring_band := func(za: float, zb: float, reg_name: String, zlo: float, zhi: float) -> void:
		var v0 := clampf(1.0 - (za - zlo) / maxf(zhi - zlo, 1e-6), 0.0, 1.0)
		var v1 := clampf(1.0 - (zb - zlo) / maxf(zhi - zlo, 1e-6), 0.0, 1.0)
		for k in sides:
			var a0 := TAU * float(k) / float(sides)
			var a1 := TAU * float(k + 1) / float(sides)
			var p0 := Vector2(cos(a0) * r, sin(a0) * r)
			var p1 := Vector2(cos(a1) * r, sin(a1) * r)
			var n := Vector3((p0.x + p1.x) * 0.5, (p0.y + p1.y) * 0.5, 0.0).normalized()
			var b := pos.size()
			pos.append_array([
				Vector3(p0.x, p0.y, za), Vector3(p1.x, p1.y, za),
				Vector3(p1.x, p1.y, zb), Vector3(p0.x, p0.y, zb),
			])
			nrm.append_array([n, n, n, n])
			var u0 := float(k) / float(sides)
			var u1 := float(k + 1) / float(sides)
			uv.append_array([
				shell_uv.call(u0, v0, reg_name), shell_uv.call(u1, v0, reg_name),
				shell_uv.call(u1, v1, reg_name), shell_uv.call(u0, v1, reg_name),
			])
			idx.append_array([b, b + 1, b + 2, b, b + 2, b + 3])
	add_ring_band.call(-RoomCreator.SLAB, 0.0, "concrete", -RoomCreator.SLAB, 0.0)
	add_ring_band.call(0.0, R, "facade", -RoomCreator.SLAB, R)
	add_ring_band.call(R, top, "parapet", R, top)
	# Top cap (+Z) & bottom cap (-Z)
	var b_top := pos.size()
	pos.append(Vector3(0.0, 0.0, top))
	nrm.append(Vector3(0.0, 0.0, 1.0))
	uv.append(shell_uv.call(0.5, 0.5, "parapet"))
	for k in sides:
		var a := TAU * float(k) / float(sides)
		pos.append(Vector3(cos(a) * r, sin(a) * r, top))
		nrm.append(Vector3(0.0, 0.0, 1.0))
		uv.append(shell_uv.call(0.5 + cos(a) * 0.4, 0.5 + sin(a) * 0.4, "parapet"))
	for k in sides:
		idx.append_array([b_top, b_top + 1 + k, b_top + 1 + ((k + 1) % sides)])
	var b_bot := pos.size()
	pos.append(Vector3(0.0, 0.0, -RoomCreator.SLAB))
	nrm.append(Vector3(0.0, 0.0, -1.0))
	uv.append(shell_uv.call(0.5, 0.5, "concrete"))
	for k in sides:
		var a := TAU * float(k) / float(sides)
		pos.append(Vector3(cos(a) * r, sin(a) * r, -RoomCreator.SLAB))
		nrm.append(Vector3(0.0, 0.0, -1.0))
		uv.append(shell_uv.call(0.5 + cos(a) * 0.4, 0.5 + sin(a) * 0.4, "concrete"))
	for k in sides:
		idx.append_array([b_bot, b_bot + 1 + ((k + 1) % sides), b_bot + 1 + k])
	return {"pos": pos, "nrm": nrm, "uv": uv, "idx": idx}


static func _slab_mesh(sz: float, z0: float, z1: float, top_reg: String, bot_reg: String) -> Dictionary:
	var h := sz / 2.0
	return RoomCreator.abox(-h, h, -h, h, z0, z1, RoomCreator._all_faces("concrete", null, {
		"+z": [top_reg, null],
		"-z": [bot_reg, null],
	}))


static func _diag_wall_mesh(H: float) -> Dictionary:
	var dl := RoomCreator.TILE * sqrt(2.0)
	var hx := dl / 2.0
	var t := RoomCreator.WALL_T / 2.0
	var R := H + RoomCreator.SLAB
	var top := R + RoomCreator.PARAPET
	var fac := [Vector3(-hx, -t, -RoomCreator.SLAB), Vector3(hx, t, R)]
	var inn := [Vector3(-hx, -t, 0.0), Vector3(hx, t, H)]
	var par := [Vector3(-hx, -t, R), Vector3(hx, t, top)]
	var band := func(za: float, zb: float, inside: Array, outside: Array, topface: Variant, bottom: Variant) -> Dictionary:
		return RoomCreator.abox(-hx, hx, -t, t, za, zb, {
			"-y": outside, "+y": inside, "-x": ["concrete", null], "+x": ["concrete", null],
			"+z": [topface, null] if topface != null else null,
			"-z": [bottom, null] if bottom != null else null,
		})
	return RoomCreator.merge_meshes([
		band.call(-RoomCreator.SLAB, 0.0, ["concrete", null], ["facade", fac], null, "concrete"),
		band.call(0.0, H, ["wallin", inn], ["facade", fac], null, null),
		band.call(H, R, ["ceiling", null], ["facade", fac], null, null),
		band.call(R, top, ["parapet", par], ["parapet", par], "parapet", null),
	])


# ---------------------------------------------------------------- generation & per-family cache
static func _read_manifest(dir: String) -> Dictionary:
	var mp := dir.path_join(".kit_manifest.json")
	if not FileAccess.file_exists(mp):
		return {}
	var txt := FileAccess.get_file_as_string(mp)
	var parsed: Variant = JSON.parse_string(txt)
	return parsed if parsed is Dictionary else {}


static func _write_manifest(dir: String, manifest: Dictionary) -> void:
	var f := FileAccess.open(dir.path_join(".kit_manifest.json"), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(manifest, "\t"))
		f.close()


static func _family_cached_ok(dir: String, manifest: Dictionary, fam: String) -> bool:
	var entry: Variant = manifest.get(fam)
	if not (entry is Dictionary):
		return false
	var ed: Dictionary = entry
	if int(ed.get("version", 0)) != int(FAMILY_VERSIONS.get(fam, -1)):
		return false
	var mods: Variant = ed.get("models", [])
	if not (mods is Array) or (mods as Array).is_empty():
		return false
	for nm in (mods as Array):
		if not FileAccess.file_exists(dir.path_join(str(nm) + ".glb")):
			return false
	return true


static func _load_or_build_png(path: String, builder: Callable, force := false) -> PackedByteArray:
	if not force and FileAccess.file_exists(path):
		var bytes := FileAccess.get_file_as_bytes(path)
		if not bytes.is_empty():
			return bytes
	return builder.call(path)


static func _generate_core_family(dir: String, kit_png: PackedByteArray, shell_png: PackedByteArray) -> Dictionary:
	var meshes := {}
	for f in FINISHES:
		for h in WALL_HEIGHTS:
			var hk := str(h[0])
			for l in WALL_LENGTHS:
				meshes[wall_model(float(l[1]), hk, f)] = [_wall_segment_mesh(float(l[1]), hk, f), kit_png, 0.85]
			meshes[post_model(hk, f)] = [_post_mesh(hk, f), kit_png, 0.85]
	for f in COUNTER_FINISHES:
		for l in COUNTER_LENGTHS:
			meshes["kit_counter_%s_%s" % [l[0], f]] = [_counter_mesh(float(l[1]), 0.6, f), kit_png, 0.8]
		for l in ISLAND_LENGTHS:
			meshes["kit_island_%s_%s" % [l[0], f]] = [_counter_mesh(float(l[1]), 1.2, f), kit_png, 0.8]
	for sz in PLAT_SIZES:
		for h in PLAT_HEIGHTS:
			meshes["kit_plat_%s_%s_concrete" % [sz[0], h[0]]] = [_platform_mesh(float(sz[1]), float(h[1])), kit_png, 0.9]
	for f in FINISHES:
		for h in COL_HEIGHTS:
			meshes["kit_col_04_%s_%s" % [h[0], f]] = [_column_mesh(float(h[1]), f), kit_png, 0.85]
	meshes["kit_bld_floor_4m"] = [RoomCreator.floor_mesh(), shell_png, 0.9]
	meshes["kit_bld_floor_tri"] = [_tri_prism_mesh(-RoomCreator.SLAB, 0.0, "carpet", "concrete", "concrete"), shell_png, 0.9]
	for sl in [["2m", 2.0], ["1m", 1.0], ["05m", 0.5]]:
		meshes["kit_bld_fl_%s" % sl[0]] = [_slab_mesh(float(sl[1]), -RoomCreator.SLAB, 0.0, "carpet", "concrete"), shell_png, 0.9]
		meshes["kit_bld_rf_%s" % sl[0]] = [_slab_mesh(float(sl[1]), 0.0, RoomCreator.SLAB, "roof", "ceiling"), shell_png, 0.9]
	for h in [3.0, 4.0]:
		var hk := "%dm" % int(h)
		meshes["kit_bld_roof_%s" % hk] = [RoomCreator.roof_mesh(h), shell_png, 0.9]
		meshes["kit_bld_roof_tri_%s" % hk] = [_tri_prism_mesh(h, h + RoomCreator.SLAB, "roof", "ceiling", "concrete"), shell_png, 0.9]
		meshes["kit_bld_wall_%s" % hk] = [RoomCreator.wall_mesh(h, false), shell_png, 0.9]
		for wl in [["w2", 2.0], ["w1", 1.0], ["w05", 0.5], ["w025", 0.25]]:
			meshes["kit_bld_%s_%s" % [wl[0], hk]] = [_shell_wall_mesh(float(wl[1]), h, false), shell_png, 0.9]
		meshes["kit_bld_wall_door_%s" % hk] = [RoomCreator.wall_mesh(h, true), shell_png, 0.9]
		meshes["kit_bld_wall_door2_%s" % hk] = [_shell_wall_mesh(2.0, h, true), shell_png, 0.9]
		meshes["kit_bld_wall_diag_%s" % hk] = [_diag_wall_mesh(h), shell_png, 0.9]
		meshes["kit_bld_corner_%s" % hk] = [RoomCreator.corner_mesh(h), shell_png, 0.9]
		meshes["kit_bld_joint_%s" % hk] = [_shell_joint_mesh(h), shell_png, 0.9]
	var written := PackedStringArray()
	var keys := meshes.keys()
	keys.sort()
	for nm in keys:
		if str(nm).length() > 25:
			return {"ok": false, "models": written, "err": "Kit name exceeds 25 chars: %s" % nm}
		var spec: Array = meshes[nm]
		var e := RoomCreator.write_glb(dir.path_join(str(nm) + ".glb"), spec[0], spec[1], str(nm), float(spec[2]))
		if e != OK:
			return {"ok": false, "models": written, "err": "Could not write %s.glb (%s)" % [nm, error_string(e)]}
		written.append(str(nm))
	return {"ok": true, "models": written, "err": ""}


static func ensure_generated(force := false, print_list := false) -> Dictionary:
	var dir := kit_dir()
	var err := DirAccess.make_dir_recursive_absolute(dir)
	if err != OK:
		return {"ok": false, "generated": 0, "total": 0, "dir": dir, "models": PackedStringArray(), "err": error_string(err)}

	var manifest := _read_manifest(dir)
	var dirty: Array[String] = []
	for fam in FAMILY_VERSIONS:
		if fam == "ext_letters" and not ResourceLoader.exists("res://app/kit_letters.gd"):
			continue
		if force or not _family_cached_ok(dir, manifest, fam):
			dirty.append(fam)

	if dirty.is_empty():
		var cached_names := all_models()
		if print_list:
			print("BuildKit: %d pieces ready in %s" % [cached_names.size(), dir])
		return {"ok": true, "generated": 0, "total": cached_names.size(), "dir": dir, "models": cached_names, "err": ""}

	var kit_png := _load_or_build_png(dir.path_join("kit_atlas_d.png"), func(p: String) -> PackedByteArray: return write_kit_atlas(p), force or dirty.has("core"))
	var shell_png := _load_or_build_png(dir.path_join("kit_shell_atlas_d.png"), func(p: String) -> PackedByteArray: return RoomCreator.write_atlas(p, 4.0), force or dirty.has("core"))
	var atlases := {
		"shell": shell_png,
		"wall_a": _load_or_build_png(dir.path_join("kit_ext_wall_a_d.png"), func(p: String) -> PackedByteArray: return BuildKitExtTex.write_wall_a_atlas(p), force or dirty.has("ext_walls_a")),
		"wall_b": _load_or_build_png(dir.path_join("kit_ext_wall_b_d.png"), func(p: String) -> PackedByteArray: return BuildKitExtTex.write_wall_b_atlas(p), force or dirty.has("ext_walls_b")),
		"wall_c": _load_or_build_png(dir.path_join("kit_ext_wall_c_d.png"), func(p: String) -> PackedByteArray: return BuildKitExtTex.write_wall_c_atlas(p), force or dirty.has("ext_walls_c")),
		"detail": _load_or_build_png(dir.path_join("kit_ext_detail_d.png"), func(p: String) -> PackedByteArray: return BuildKitExtTex.write_detail_atlas(p), force or dirty.has("ext_roofs")),
		"sign": _load_or_build_png(dir.path_join("kit_ext_sign_d.png"), func(p: String) -> PackedByteArray: return BuildKitExtTex.write_sign_atlas(p), force),
		"alpha": _load_or_build_png(dir.path_join("kit_ext_alpha_d.png"), func(p: String) -> PackedByteArray: return BuildKitExtTex.write_alpha_atlas(p), force),
	}

	var gen_count := 0
	var counts := {}
	for fam in dirty:
		var res := {}
		if fam == "core":
			res = _generate_core_family(dir, kit_png, shell_png)
		elif fam == "ext_letters":
			var kl: GDScript = load("res://app/kit_letters.gd")
			if kl != null:
				res = kl.call("generate_family", dir, atlases["sign"])
			else:
				continue
		elif fam == "ext_arch":
			res = BuildKitArch.generate_family(dir, atlases)
		elif fam == "ext_surfaces":
			res = BuildKitSurfaces.generate_family(dir, force)
		elif fam == "ext_details":
			res = BuildKitDetails.generate_family(dir, atlases)
		elif fam == "ext_roofs2":
			res = BuildKitRoof.generate_family(dir, atlases)
		elif fam == "ext_shop":
			res = BuildKitShop.generate_family(dir, atlases)
		elif fam == "ext_arch_t":
			res = BuildKitArchetypes.generate_family(dir, atlases)
		elif fam == "ext_arch_v2":
			res = BuildKitArchetypesV2.generate_family(dir, atlases)
		elif fam == "ext_arch_v3":
			res = BuildKitArchetypesV3.generate_family(dir, atlases)
		elif fam == "ext_arch_v4":
			res = BuildKitArchetypesV4.generate_family(dir, atlases)
		elif fam == "ext_arch_v5":
			res = BuildKitArchetypesV5.generate_family(dir, atlases)
		else:
			res = BuildKitExt.generate_family(fam, dir, atlases)

		if not bool(res.get("ok", false)):
			return {"ok": false, "generated": gen_count, "total": 0, "dir": dir, "models": PackedStringArray(), "err": str(res.get("err", "Family generation failed: " + fam))}
		var fmods: PackedStringArray = res.get("models", PackedStringArray())
		var arr: Array = []
		for nm in fmods:
			arr.append(nm)
		manifest[fam] = {"version": FAMILY_VERSIONS[fam], "models": arr}
		counts[fam] = fmods.size()
		gen_count += fmods.size()

	_write_manifest(dir, manifest)
	var names := all_models()
	if print_list:
		print("BuildKit: generated %d pieces (%d total) in %s -> %s" % [gen_count, names.size(), dir, str(counts)])
	return {"ok": true, "generated": gen_count, "total": names.size(), "dir": dir, "models": names, "counts": counts, "err": ""}


static func generate_all(print_list := true) -> Dictionary:
	return ensure_generated(true, print_list)



## "Sign letter C · Neon pink · 0.6 m" from a letter code like "dn6p_C".
static func _letter_label(code: String) -> String:
	var parts := code.split("_")
	if parts.size() < 2 or parts[0].length() < 4:
		return "Sign letter"
	var head: String = parts[0]
	var ch: String = parts[1]
	var syms := {"amp": "&", "apo": "'", "dsh": "-", "dot": ".", "exc": "!", "qst": "?", "dlr": "$", "hsh": "#"}
	ch = syms.get(ch, ch)
	var n := head.length()
	var col := head.substr(n - 1, 1)
	var sz := head.substr(n - 2, 1)
	var st := head.substr(n - 3, 1)
	var style: String = {"n": "Neon", "c": "Channel", "p": "Painted"}.get(st, "")
	var cols := {"p": "pink", "c": "cyan", "y": "yellow", "g": "green", "o": "orange", "w": "white", "r": "red", "b": "blue", "k": "black"}
	var cname: String = cols.get(col, "")
	if st == "p" and col == "g":
		cname = "gold"
	var size_s: String = {"6": "0.6 m", "1": "1 m", "4": "0.4 m"}.get(sz, "")
	var bits := PackedStringArray()
	if style != "":
		bits.append((style + " " + cname).strip_edges())
	if size_s != "":
		bits.append(size_s)
	return "Sign letter “%s” · %s" % [ch, " · ".join(bits)] if not bits.is_empty() else "Sign letter “%s”" % ch


## Readable names for the first-generation roof pieces (kit_bld_rs_4_shg -> "Roof slope 4 m · Shingle").
static func _old_roof_label(m: String) -> String:
	var mats := {"ter": "Terracotta", "shg": "Shingle", "mtl": "Metal", "slt": "Slate", "cop": "Copper", "thc": "Wood shake",
		"sidw": "Clapboard", "plsw": "Plaster", "stuc": "Stucco", "brkr": "Brick"}
	var p := m.trim_prefix("kit_bld_").split("_")
	if p.size() < 2:
		return ""
	var last: String = p[p.size() - 1]
	var mat: String = mats.get(last, "")
	if mat == "":
		return ""
	var lens := {"4": "4 m", "2": "2 m", "1": "1 m", "05": "0.5 m", "025": "0.25 m"}
	match p[0]:
		"rs":
			return "Roof slope %s · %s" % [lens.get(p[1], p[1]), mat]
		"rr":
			return "Roof ridge %s · %s" % [lens.get(p[1], p[1]), mat]
		"re":
			return "Roof eave %s · %s" % [lens.get(p[1], p[1]), mat]
		"rc":
			return "Roof hip corner · %s" % mat
		"rg":
			return "Gable end %s m · %s" % [p[1], mat]
		"rw":
			return "Shed roof end %s m · %s" % [p[1], mat]
	return ""
