## Sub-groups for the asset browser's left tree: each top category (a library quick filter) is split into
## groups, and big groups into sub-groups ("Seating/Chairs"). Rules match the model id (labels are often
## just the id's last word); the first matching rule wins, anything left lands in "More".
class_name AssetGroups
extends RefCounted

const MORE := "More"

## Interior: the room category (RoomDoc.CATS) -> its group in the tree.
const INTERIOR_GROUP := {
	"Seating": "Seating", "Tables & Desks": "Tables & desks", "Beds & Bedroom": "Beds & bedroom",
	"Kitchen & Appliances": "Kitchen", "Bathroom": "Bathroom", "Storage": "Storage",
	"Electronics": "Electronics", "Decor": "Decor",
}

## Second pass for real game props missed by RoomDoc.CATS. Ordered from specific to broad;
## this keeps food, shop fittings and utility boxes out of the catch-all category.
const CATEGORY_RULES := [
	["Signs", "sign|signage|billboard|placard|advertsign|(?:^|_)neon"],
	["Power & Utility", "electricbox|switchgear|junction|transformer|generator|powerbox|electrical|(?:^|_)atm|(?:^|_)utility|aircon|hvac|ventilation|pipeins|extpipe|pipe|valve|boiler|hydrant|sprinkler|extinguisher|(?:^|_)meter|antenna|satellite|solar|(?:^|_)cable"],
	["Alley & Trash", "dumpster|trash|garbage|rubbish|recycle|binbag|cardboard|debris|pallet|barrel|(?:^|_)drum|crate|tarp|sack|(?:^|_)skip"],
	["Street & Exterior", "streetlight|lamppost|mailbox|postbox|scaffold|ladder|fire_?escape|balcon(?:y|ies)|railing|awning|canopy|parasol|umbrella|planter|bollard|barrier|traffic|(?:^|_)cone|fence|shutter|prefab.*cabin"],
	["Lighting", "light|lamp|fluoro|bulb|chandelier|sconce|(?:^|_)spot"],
	["Beds & Bedroom", "sunbed|(?:^|_)bed|mattress|bunk|crib|dresser|wardrobe|pillow"],
	["Seating", "sofa|couch|armchair|recliner|ottoman|chair|stool|bench|(?:^|_)seat"],
	["Tables & Desks", "table|desk|counter|workbench|nightstand"],
	["Kitchen & Appliances", "fridge|freezer|stove|oven|microwave|toaster|kettle|coffee|dishwasher|kitchen|washer|dryer|laundry|food|drink|snack|candy|beer|bottle|(?:^|_)cup|bbq|grill|sandwich|soda|cake|cooler|proteinbar"],
	["Bathroom", "toilet|bathtub|(?:^|_)bath|shower|sink|basin|vanity|urinal|towel"],
	["Electronics", "(?:^|_)tv|television|monitor|screen|computer|laptop|printer|speaker|stereo|jukebox|radio|phone|arcade|pinball|console"],
	["Storage", "shelf|shelving|bookcase|bookshelf|rack|cabinet|cupboard|locker|basket|drawer|(?:^|_)box|(?:^|_)bag"],
	["Decor", "poster|calendar|picture|painting|frame|plant|clock|rug|carpet|(?:^|_)mat|curtain|blind|mirror|vase|candle|sculpture|statue|easel|display|menu"],
]

## Top category -> ordered [path, regex on the model id]. A path starting with "@" takes its group from
## the room's own category (cat_of), e.g. "@" -> "Seating".
const RULES := {
	"Interior": [
		["Shop & retail/Checkout & ATMs", "atm|cash|till|checkout|register|money"],
		["Shop & retail/Displays & stands", "display|menu|stand|easel|kiosk"],
		["Kitchen/Food & snacks", "food|snack|candy|sandwich|cake|proteinbar|chicken|burger|pizza|grocery"],
		["Shop & retail/Bar & restaurant", "(?:^|_)bar(?:_|$)|beer|bottle|drink|shisha|pump"],
		["Garage & workshop/Tools & equipment", "tool|clamp|drill|saw|vice|dynamometer|axle|jack|welder"],
		["Garage & workshop/Workshop clutter", "parts|engine|tyre|tire|oil|grease|paint|toolbox"],
		["Leisure & fitness", "gym|dynamo|exercise|weights|dumbbell|pool|lounger|(?:^|_)ball|inflatable|balloon|piano"],
		["Seating/Sofas & armchairs", "sofa|couch|armchair|recliner|ottoman|lounger|loveseat|beanbag|(?:^|_)arm_?chair|chair_arm"],
		["Seating/Benches", "bench"],
		["Seating/Stools", "stool"],
		["Seating/Chairs", "chair|(?:^|_)seat"],
		["Tables & desks/Dining tables", "dining|dinner"],
		["Tables & desks/Coffee & side tables", "coffee_?table|side_?table|end_?table|low_?table|nightstand|bedside|(?:^|_)side(?:_|$)|(?:^|_)low(?:_|$)"],
		["Tables & desks/Desks", "desk|office|workstation"],
		["Tables & desks/Counters & workbenches", "counter|workbench|(?:^|_)bar(?:_|$)|island"],
		["Tables & desks/Tables", "table"],
		["Beds & bedroom/Beds", "(?:^|_)bed(?:s|head)?(?:_|$)|bunkbed|crib|mattress"],
		["Beds & bedroom/Wardrobes & dressers", "wardrobe|dresser|chest_?of"],
		["Beds & bedroom/Bedding", "pillow|duvet|blanket|sheet"],
		["Kitchen/Fridges & freezers", "fridge|freezer|cooler"],
		["Kitchen/Cooking", "stove|oven|microwave|toaster|grill|hob|cooker|fryer"],
		["Kitchen/Coffee & drinks", "coffee|kettle|espresso|drink|soda|beer|bottle|(?:^|_)cup"],
		["Kitchen/Food & snacks", "food|snack|candy|sandwich|cake|proteinbar|chicken|burger|pizza|grocery"],
		["Kitchen/Laundry", "washer|dryer|laundry|washing"],
		["Kitchen/Kitchen units & clutter", "kitchen|dishwasher|sink|cupboard|utensil|pan|pot|plate"],
		["Bathroom/Toilets & urinals", "toilet(?!roll|ries)|urinal|(?:^|_)stall"],
		["Bathroom/Sinks & vanities", "sink|basin|vanity"],
		["Bathroom/Showers & baths", "shower|bathtub|(?:^|_)bath(?:_|$)|tub"],
		["Bathroom/Towels & toiletries", "towel|toiletroll|toiletries|soap|toothbrush"],
		["Storage/Shelves & racks", "shelf|shelving|bookcase|bookshelf|(?:^|_)rack"],
		["Storage/Cabinets & lockers", "cabinet|cupboard|locker|drawer|unit"],
		["Storage/Boxes, bags & baskets", "(?:^|_)box|basket|(?:^|_)bag|tank|crate"],
		["Electronics/TVs & monitors", "(?:^|_)tv(?:_|$)|television|monitor|screen"],
		["Electronics/Computers & office", "computer|laptop|printer|keyboard|desktop|tablet|console"],
		["Electronics/Audio", "speaker|stereo|radio|jukebox|amp(?:_|$)|turntable|dj"],
		["Electronics/Phones", "phone"],
		["Electronics/Arcade & games", "arcade|pinball|slot|game"],
		["Decor/Mirrors", "mirror"],
		["Decor/Rugs & mats", "(?:^|_)rug|carpet|(?:^|_)mat(?:_|$)"],
		["Decor/Curtains & blinds", "curtain|blind"],
		["Decor/Art & posters", "painting|poster|picture|photo|(?:^|_)frame|sculpture|statue|easel|canvas|art(?:_|$)"],
		["Decor/Plants & vases", "plant|vase|flower|pot(?:_|$)|tree|palm"],
		["Decor/Candles & clocks", "candle|clock"],
		["Decor/Menus & boards", "menu|board|calendar"],
		["Decor/Stripes & decals", "^kit_x_(ps|dc|dl|num)_"],
	],
	"Outside": [
		["Flags/Nations", "flag.*nation|nation.*flag"],
		["Flags/Other flags", "flag"],
		["Fences, gates & railings/Fences", "fence|chainlink|wire"],
		["Fences, gates & railings/Gates", "gate"],
		["Fences, gates & railings/Railings", "railing|(?:^|_)rail(?:s)?(?:_|$)|handrail|^dn_rail"],
		["Fences, gates & railings/Bollards & barriers", "bollard|barrier|trafficdrum|cone"],
		["Street furniture/Street lights", "streetlight|lamppost|^kit_x_st_lp_"],
		["Street furniture/Parasols & canopies", "parasol|umbrella|canopy|awning"],
		["Street furniture/Mailboxes & kiosks", "mailbox|postbox|kiosk|atm|vending|phone|bus"],
		["Street furniture/Planters & benches", "planter|bench|table|chair|seat"],
		["Scaffolding & ladders", "scaffold|ladder|stepladder|fire_?escape"],
		["Crates, pallets & barrels/Produce crates", "produce|fruit|vegetable|lemon|orange|apple|banana"],
		["Crates, pallets & barrels/Crates", "crate"],
		["Crates, pallets & barrels/Pallets", "pallet"],
		["Crates, pallets & barrels/Barrels & drums", "barrel|(?:^|_)drum"],
		["Boxes & cardboard", "cardboard|(?:^|_)box"],
		["Bins & dumpsters", "dumpster|(?:^|_)bin|recycle|trash|skip|wheelie"],
		["Junk & rubbish/Tarps & covers", "tarp|cover|sheet"],
		["Junk & rubbish/Rubbish & bags", "rubbish|garbage|binbag|(?:^|_)bag|sack|rag"],
		["Junk & rubbish/Scrap & piles", "junk|scrap|pile|debris|rubble|plank|wood|foam|tyre|tire"],
		["Building parts", "^kit_|^dn_"],
	],
	"Utilities": [
		["Air con & vents/Air con units", "aircon|^kit_x_ac_"],
		["Air con & vents/Vents & ducts", "vent|duct|exhaust|diffuser|hvac|(?:^|_)fan"],
		["Fire safety", "extinguisher|sprinkler|hydrant|fire|alarm_?bell|standpipe|nozzle"],
		["Pipes, tanks & boilers", "pipe|valve|boiler|water|tank|^kit_x_pi_"],
		["Security", "cctv|camera|alarm|intercom|security|keypad"],
		["Electrical/Breakers & boxes", "breaker|fuse|junction|switchgear|elec|powerbox|(?:^|_)box|panel|meter"],
		["Electrical/Switches & sockets", "switch|socket|outlet|plug|power_?strip|extension"],
		["Electrical/Cables & poles", "cable|wire|utilitypole|(?:^|_)pole"],
		["Electrical/Generators & transformers", "generator|transformer|substation|subs(?:_|$)"],
		["Roof gear/Antennas & dishes", "antenna|satellite|dish|radio|^kit_x_(ant|sat)_"],
		["Roof gear/Solar", "solar|^kit_x_sol_"],
		["Roof gear/Stacks & chimneys", "stack|chimney|roof"],
	],
	"Lights": [
		["Neon", "neon"],
		["Ceiling/Pendants & chandeliers", "pendant|chandelier|chnd|hanging|drum|shade|orb|bowl"],
		["Ceiling/Flush & recessed", "flush|semiflush|recessed|ceiling|(?:^|_)panel|diff"],
		["Ceiling/Tubes & strips", "fluoro|tube|strip|highbay|trkl|track|led"],
		["Wall lights", "sconce|wall|vanity|mount|picture"],
		["Lamps/Floor lamps", "floor|torchiere|standing"],
		["Lamps/Table & desk lamps", "table|desk|task|lamp"],
		["Outdoor/Street lights", "streetlight|lamppost|^kit_x_st_lp_"],
		["Outdoor/Flood & work lights", "flood|worklight|utility|helipad|airport|runway|approach|tower|stad"],
		["Outdoor/Lanterns & string lights", "lantern|fairy|string|festoon|canopy"],
		["Stage & club", "club|stage|rig|studio|spot|disco|par(?:_|$)"],
	],
	"Signs": [
		["Neon signs", "neon"],
		["Vehicle signs", "sign_mesh|_mesh_|taxi|truck"],
		["Road & traffic/Ramps", "ramp"],
		["Road & traffic/Exits", "exit"],
		["Road & traffic/Routes & lanes", "route|tpk|turnpike|pullthru|lane|merge|ahead|highway|road|bridge|dest|toll|divided"],
		["Road & traffic/Speed & regulatory", "speed|reg(?:_|$)|stop|yield|noentry|one_?way|turn|left|right"],
		["Road & traffic/Parking", "parking|valet|reserved"],
		["Road & traffic/Bike & walk", "bicycle|bike|pedestrian|crossing|walk"],
		["Warning & safety", "warning|caution|danger|construction|hazard|fire|keep|no_|police|biohazard"],
		["Shop & business/A-frames", "aframe"],
		["Shop & business/Open, sale & offers", "open|sale|offer|closed|forsale"],
		["Shop & business/Shop & bar signs", "shop|store|bar|cafe|restaurant|motel|hotel|club|logo|mall"],
		["Wayfinding", "toilet|restroom|entrance|escalator|elevator|lift|floor|airport|metro|hospital|gate|terminal|port|way"],
		["Billboards & boards", "billboard|board|plaque|banner|poster"],
		["Protest & handmade", "protest|joke|placard|handmade|cardboard"],
		["Backboards & frames", "^kit_x_(sb|rsb|rsf)_"],
		["Plaques & wall signs", "plaque|plq|wall|^kit_x_dc_"],
		["Hanging signs", "hanging|swing"],
		["Park & info signs", "info|park|ranger|beach|camp|welcome|tourist|rules|nocamping|noswimming|trespass|beware|church|direction|water|coast|trail|farm|logging|landfill"],
		["Ads & elections", "advert|election|mascot|promo|campaign"],
		["Business & places/{az}", "^prop_am_sign_|^mint_sign_|^prefab_am_sign_"],
	],
	"Decals": [
		["Stripes", "^kit_x_ps_"],
		["Posters", "^kit_x_dc_pst"],
		["Shapes & numbers", ""],
	],
	"Architecture": [
		["Structure/Walkways & overhangs", "^kit_x_(wk|ov|pt|pg)_"],
		["Structure/Arches & entrances", "^kit_x_(ar|at)_|^kit_x_in_ar_"],
		["Structure/Stairs & fire escapes", "^kit_x_(st|fe)_|^dn_.*stair"],
		["Structure/Railings & balconies", "^kit_x_(rl|bw|jb)_|railing|balcon"],
		["Structure/Columns & beams", "^kit_x_(cl|cb|bt|bm)_"],
		["Structure/Planters", "^kit_x_pl_"],
		["Structure/Roofs & roof gear", "^kit_x_(rt|rfp)_"],
		["Structure/Walls, floors & trim", "^kit_|^dn_|prefab|(?:^|_)wall|floor|corner|shutter"],
		["Materials/Wood", "_wod|wood"],
		["Materials/Iron & metal", "_irn|_stl|metal|iron"],
		["Materials/Stone & concrete", "_stn|_cnc|_ter|stone|concrete"],
		["Materials/Brick", "_brk|brick"],
		["Materials/Glass", "_gls|glass"],
		["Materials/Painted", "_(wht|drk|blk|grn|red|blu)"],
	],
	"Surfaces": [
		["Wallpapers", "^kit_x_wp4?_"],
		["Ceilings", "^kit_x_clg_"],
		["Roof panels", "^kit_x_rfp_"],
	],
	"Awnings": [
		["Canopies", "^kit_x_cn_"],
		["Awnings", ""],
	],
	"MoreProps": [
		["Electric boxes", "electricbox|utilitypipe|pipeins|extpipe|plug"],
		["Food & drink", "coke|snack|candy|champagne|(?:^|_)cup|proteinbar|bbq|cooler|drink|food|beer|bottle|grill|sandwich|soda|cake"],
		["Cash, drugs & safes", "cash|atm|safe|drug|till|money|wallet"],
		["Stands, displays & menus", "stand|display|menu|rack|counter|kiosk"],
		["Vehicles, planes & boats", "plane|jet|callsign|car(?:_|$)|ship|cargo|boat|tail|flatbed|trolley|dock|heli"],
		["Leisure & events", "pool|lounger|(?:^|_)ball|inflatable|balloon|piano|fountain|statue|event|racing|golf|toy"],
		["Barriers & posts", "barrier|concrete|(?:^|_)post|flagpole|signals|bollard"],
		["Medical & lab", "medical|hospital|lab|surgical|wheelchair|stretcher|firstaid"],
		["Clothes & personal", "clothes|clothing|shirt|shoe|hat|bag|jewel|watch|suitcase"],
		["Animals & nature", "animal|bird|dog|cat|fish|rock|stone|tree|plant|flower"],
		["Building pieces", "prefab|wall|floor|room|corner|tile|plaster|shutter|(?:^|_)col|cabin|^kit_|door"],
	],
}

static var _compiled := {}
static var _category_compiled := []


static func infer_category(model: String, current: String) -> String:
	if current not in ["Other", "Custom"]:
		return current
	if _category_compiled.is_empty():
		for r in CATEGORY_RULES:
			_category_compiled.append([r[0], RegEx.create_from_string("(?i)" + r[1])])
	for r in _category_compiled:
		if r[1].search(model):
			return r[0]
	return current


static func _rules(top: String) -> Array:
	if not _compiled.has(top):
		var out := []
		for r in RULES.get(top, []):
			out.append([r[0], RegEx.create_from_string("(?i)" + r[1]) if r[1] != "" else null])
		_compiled[top] = out
	return _compiled[top]


## The group path of a model inside a top category ("" when that category has no groups).
## `cat` is the model's room category, `label` its display label (letters group by style and colour).
static func path_of(top: String, model: String, cat: String, label: String) -> String:
	match top:
		"All":
			return cat
		"Letters":
			return _letter_path(label)
		"Interior":
			# A known room category picks its parent (a bathroom sink stays in Bathroom). For an
			# unknown category, try every rule instead of dumping recognizable props in Building parts.
			var g: String = INTERIOR_GROUP.get(cat, "")
			var any := false
			for r in _rules(top):
				var p: String = r[0]
				if g != "" and not p.begins_with(g + "/") and not p.begins_with("Shop & retail/"):
					continue
				any = true
				var rx: RegEx = r[1]
				if rx == null or rx.search(model):
					return p
			return g + "/" + MORE if any and g != "" else (g if g != "" else MORE)
	if not RULES.has(top):
		return ""
	for r in _rules(top):
		var rx: RegEx = r[1]
		if rx == null or rx.search(model):
			if r[0] == "@":
				return cat
			return _az(r[0], label)
	return MORE


## "{az}" in a path becomes the label's alphabet bucket, for long lists of one-off names.
static func _az(p: String, label: String) -> String:
	if not p.contains("{az}"):
		return p
	var c := label.strip_edges().substr(0, 1).to_upper()
	var bucket := "0–9"
	for b in ["A–E", "F–K", "L–R", "S–Z"]:
		if c >= b[0] and c <= b[2]:
			bucket = b
	return p.replace("{az}", bucket)


## "Sign letter “A” · Neon pink · 0.6 m" -> "Neon/Pink".
static func _letter_path(label: String) -> String:
	var parts := label.split(" · ")
	if parts.size() < 2:
		return MORE
	var words := parts[1].split(" ", false)
	if words.is_empty():
		return MORE
	var style := words[0].capitalize()
	var colour := " ".join(words.slice(1)).capitalize()
	return style if colour == "" else "%s/%s" % [style, colour]
