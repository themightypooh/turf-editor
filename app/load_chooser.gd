## "What should T.U.R.F. load?": pick which groups of game props to load from your own copy of the
## game, with the count, time and disk space each needs. Shown before the first load and from the
## Asset Browser's menu (Load more game props).
class_name LoadChooser
extends ConfirmationDialog

signal chosen(groups: Array, keep_full: bool)

const PRESETS := {
	"Starter": ["home", "lights", "decor"],
	"Recommended": ["home", "kitchen", "decor", "lights", "signs", "street", "utility", "doors", "shop"],
}

var _boxes := {}          # group id -> CheckBox
var _full: CheckBox
var _sum: Label
var _counts := {}
var _loaded: Array = []


func _ready() -> void:
	title = "What should T.U.R.F. load?"
	min_size = Vector2i(620, 560)
	dialog_hide_on_ok = true
	var v := UITheme.col(10)
	add_child(v)
	var intro := UITheme.label("Props come from your own copy of the game and stay on this PC. Everything you pick is loaded with its preview, so the Asset Browser opens instantly. You can add more later from the Asset Browser's ··· menu.")
	intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	intro.custom_minimum_size.x = 580
	v.add_child(intro)
	var presets := UITheme.row(6)
	v.add_child(presets)
	presets.add_child(UITheme.label("Quick pick:", "Dim"))
	for p in ["Starter", "Recommended", "Everything", "None"]:
		var b := UITheme.button(p, "Ghost")
		b.pressed.connect(_preset.bind(p))
		presets.add_child(b)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(580, 300)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(scroll)
	var list := UITheme.col(4)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)
	for g in PropGroups.GROUPS:
		var row := UITheme.col(0)
		list.add_child(row)
		var cb := CheckBox.new()
		cb.toggled.connect(func(_on): _update())
		row.add_child(cb)
		_boxes[g[0]] = cb
		var d := UITheme.label("      " + str(g[2]), "Dim")
		d.add_theme_font_size_override("font_size", UITheme.FS_CAPTION)
		row.add_child(d)
	_full = CheckBox.new()
	_full.text = "Keep full-size textures too (about 11× the disk space; only sharper up close)"
	_full.toggled.connect(func(_on): _update())
	v.add_child(_full)
	_sum = UITheme.label("")
	_sum.add_theme_font_size_override("font_size", UITheme.FS_BODY)
	v.add_child(_sum)
	confirmed.connect(_on_ok)


## Open with fresh counts: the user's own index when it is ready, built-in estimates before.
func open() -> void:
	_counts = PropLoader.real_counts()
	_loaded = PropLoader.chosen_groups()
	var ld := PropLoader.current()
	if ld and ld.busy():
		for g in ld.groups:
			if not _loaded.has(g):
				_loaded.append(g)
	for g in PropGroups.GROUPS:
		var cb: CheckBox = _boxes[g[0]]
		var n := int(_counts.get(g[0], PropLoader.GROUP_EST.get(g[0], 0)))
		var have := _loaded.has(g[0])
		cb.text = "%s  ·  %s props%s" % [g[1], _fmt(n) if not _counts.is_empty() else "about " + _fmt(n), "  ·  loaded" if have else ""]
		cb.disabled = have
		cb.button_pressed = have or (_loaded.is_empty() and PRESETS["Recommended"].has(g[0]))
	_full.button_pressed = bool(ModelLoad.load_cfg().get_value("library", "keep_full_textures", false))
	_update()
	popup_centered()


func _preset(p: String) -> void:
	for id in _boxes:
		var cb: CheckBox = _boxes[id]
		if cb.disabled:
			continue
		match p:
			"Everything":
				cb.button_pressed = true
			"None":
				cb.button_pressed = false
			_:
				cb.button_pressed = PRESETS[p].has(id)
	_update()


func _picked() -> Array:
	var out := []
	for id in _boxes:
		if (_boxes[id] as CheckBox).button_pressed and not _loaded.has(id):
			out.append(id)
	return out


func _update() -> void:
	var pick := _picked()
	var n := PropLoader.count_of(pick, _counts)
	var est := PropLoader.estimate(pick, _full.button_pressed, _counts)
	var secs: int = est[0]
	if PropLoader.real_counts().is_empty() and not ModelLoad.coverage_ready(ModelLoad.saved_game()):
		secs = maxi(secs, PropLoader.FULL_INDEX_SEC)   # the first full read of the game sets the floor
	get_ok_button().disabled = pick.is_empty()
	get_ok_button().text = "Load %s props" % _fmt(n) if not pick.is_empty() else "Pick something to load"
	if pick.is_empty():
		_sum.text = "Nothing new picked." if not _loaded.is_empty() else "Pick at least one group."
		return
	_sum.text = "%s props · about %s · about %s on disk. You can keep building while it loads." % [_fmt(n), _time(secs), _disk(est[1])]


func _on_ok() -> void:
	var pick := _picked()
	if not pick.is_empty():
		chosen.emit(pick, _full.button_pressed)


static func _time(s: int) -> String:
	if s < 90:
		return "1 minute"
	if s < 3600:
		return "%d minutes" % int(round(s / 60.0))
	return "%.1f hours" % (s / 3600.0)


static func _disk(mb: int) -> String:
	return "%d MB" % mb if mb < 1000 else "%.1f GB" % (mb / 1000.0)


static func _fmt(n: int) -> String:
	var s := str(n)
	var out := ""
	while s.length() > 3:
		out = "," + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return s + out
