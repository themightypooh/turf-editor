## Which game models are placeable props, and which load group each belongs to (the choices on
## the "What should T.U.R.F. load?" screen). Names only: nothing here comes from the game files.
class_name PropGroups
extends RefCounted

## [id, label, what is in it]
const GROUPS := [
	["home", "Furniture & home", "Chairs, sofas, tables, beds, bathrooms, shelves and storage"],
	["kitchen", "Kitchen, food & electronics", "Appliances, food and drink, TVs, computers, phones"],
	["decor", "Decor & small items", "Posters, pictures, plants in pots, clocks, rugs, clutter"],
	["lights", "Lights", "Lamps, ceiling lights, street lights, fixtures"],
	["signs", "Signs", "Shop signs, neon, billboards, street signs"],
	["street", "Street & outdoor", "Fences, barriers, awnings, bins, crates, street furniture"],
	["utility", "Pipes, power & utilities", "Pipes, vents, AC units, electric boxes, cameras"],
	["doors", "Doors", "Doors and gates"],
	["plants", "Trees & plants", "Trees, bushes, palms, flowers and grass"],
	["shop", "Shop, office & workshop", "Tools, shop stock and displays, clothes, office and barber items"],
	["build", "Building bits", "Wall and floor pieces, stairs, pillars, roof tiles, railings, windows"],
	["other", "Everything else", "Props that fit none of the groups above"],
]

## Props: game model names that are meant to be placed on their own.
const PROP_RE := "^(prop_|prefab_|mint_|veg_)"
## Not placeable on their own: level-of-detail copies, batched/merged versions, collision, shadow and shell pieces.
const SKIP_RE := "(?i)(^|_)(s?lod\\d*|batch\\w*|proxy|pxy|occl|shadow|shl|shell|lp|dtdlc|rsflx|utllx|decals?)(_|$)|lod(_|$)|_lod"
const PLANT_RE := "(?i)^veg_|(^|_)(tree|trees|bush|bushes|shrub|palm|palms|hedge|flower|flowers|grass|fern|cactus|ivy|vine|leaves|foliage)(_|$)"

## Each room category (RoomDoc.CATS) -> load group
const CAT_GROUP := {
	"Seating": "home", "Tables & Desks": "home", "Beds & Bedroom": "home", "Bathroom": "home", "Storage": "home",
	"Kitchen & Appliances": "kitchen", "Electronics": "kitchen",
	"Decor": "decor",
	"Lighting": "lights",
	"Signs": "signs",
	"Street & Exterior": "street", "Alley & Trash": "street",
	"Power & Utility": "utility",
	"Doors": "doors",
}

static var _prop: RegEx
static var _skip: RegEx
static var _plant: RegEx
static var _cats: Array = []


static func _compile() -> void:
	if _prop != null:
		return
	_prop = RegEx.create_from_string(PROP_RE)
	_skip = RegEx.create_from_string(SKIP_RE)
	_plant = RegEx.create_from_string(PLANT_RE)
	for c in RoomDoc.CATS:
		if CAT_GROUP.has(c[0]):
			_cats.append([CAT_GROUP[c[0]], RegEx.create_from_string("(?i)" + c[1])])
	# the extra kitchen words the Asset Browser knows (food, drink...)
	_cats.append(["kitchen", RegEx.create_from_string("(?i)food|drink|snack|candy|beer|bottle|(^|_)cup(_|$)|bbq|grill|sandwich|soda|cake|cooler|burger|pizza|grocery|fruit|can_")])
	_cats.append(["decor", RegEx.create_from_string("(?i)book|magazine|paper|toy|ornament|trophy|pot_|plant")])
	_cats.append(["street", RegEx.create_from_string("(?i)barrier|cone|crate|pallet|bench|bin_|skip|fence|bollard|tyre|tire|road|traffic|parking")])
	_cats.append(["home", RegEx.create_from_string("(?i)seating|sofa|cushion|lounger")])
	_cats.append(["kitchen", RegEx.create_from_string("(?i)fryer|waffle|cutlery|sugar|chiller|plate|tray|napkin|mug|glass_|cooking|pan_|pot_cook|blender|mixer|cereal|chips|crisps|meat|bread|sauce|condiment")])
	_cats.append(["utility", RegEx.create_from_string("(?i)electricbox|cables?(_|$)|hose|crane|hoist|gantry|conduit|wire|pump|tank|compressor")])
	_cats.append(["shop", RegEx.create_from_string("(?i)tool|welder|engine|barber|hair|widget|stock|pricelist|menu|card|folder|desktop|vape|cloth|memorabilia|clipboard|pen_|cash|till|register|mannequin|rack|stand|display|case_|bag|bottle|jar|book|file|binder|pallet|ammo|gun|weapon|shoe|hat|shirt|jacket|bucket|paint|spray|mop|broom")])
	_cats.append(["build", RegEx.create_from_string("(?i)wall|floor|stair|step|partition|pillar|column|beam|window|balustrade|railing|ramp|fakeint|fake_int|ceiling|roof|tile|kerb|curb|platform|frame|glass|brick|concrete|plank|pier|bridge|walkway|scaffold")])


static func is_prop(name: String) -> bool:
	_compile()
	return _prop.search(name) != null and _skip.search(name) == null


static func group_of(name: String) -> String:
	_compile()
	if _plant.search(name):
		return "plants"
	for c in _cats:
		if (c[1] as RegEx).search(name):
			return c[0]
	return "other"


static func label_of(id: String) -> String:
	for g in GROUPS:
		if g[0] == id:
			return g[1]
	return id
