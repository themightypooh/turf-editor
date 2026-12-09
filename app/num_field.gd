## A numeric field in the editor's style: a 28 px input with a coloured axis chip inside it.
## Type a value (exact, no rounding to a step), Up/Down nudges by `arrow_step` (Shift ×10, Alt ×0.1),
## drag the chip left/right to scrub. Use: preload("res://app/num_field.gd").make("X", color, 3, 0.05)
extends PanelContainer

signal committed(value: float)      # typed + Enter / focus out, or an arrow nudge
signal scrub_started
signal scrubbed(value: float)       # live while the chip is dragged
signal scrub_ended(value: float)

const BG := Color("20242c")
const BG_FOCUS := Color("191c22")
const BORDER := Color("262a33")
const BORDER_HOVER := Color("6b7282")
const ACCENT := Color("ff3ea5")
const TEXT := Color("eceef2")
const TEXT3 := Color("5f6673")

var value := 0.0
var decimals := 3
var arrow_step := 0.05
var scrub_per_px := 0.01
var min_value := -100000.0
var max_value := 100000.0
var suffix := ""
var _committed_text := ""   # text as of the last successful commit or display refresh
var chip: Label
var edit: LineEdit
var _scrub := false
var _scrub_x := 0.0
var _scrub_v := 0.0
var _sb: UITheme.Bevel
var _sb_focus: UITheme.Bevel
static var _tnum: FontVariation


static func make(axis: String, color: Color, dec := 3, step := 0.05, tip := ""):
	var f = load("res://app/num_field.gd").new()
	f.decimals = dec
	f.arrow_step = step
	f.scrub_per_px = step / 5.0
	f._build(axis, color, tip)
	return f


static func _box(bg: Color, border: Color) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(1)
	s.set_corner_radius_all(0)
	s.content_margin_left = 3
	s.content_margin_right = 6
	s.content_margin_top = 0
	s.content_margin_bottom = 0
	return s


func _build(axis: String, color: Color, tip: String) -> void:
	custom_minimum_size.y = 28
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_sb = UITheme.bevel(Color("15171e"), false, Vector4(3, 0, 6, 0), 1, UITheme.OUTLINE)
	_sb_focus = UITheme.bevel(Color("15171e"), false, Vector4(3, 0, 6, 0), 1, ACCENT)
	add_theme_stylebox_override("panel", _sb)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 6)
	add_child(h)
	chip = Label.new()
	chip.text = axis
	chip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	chip.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	chip.custom_minimum_size = Vector2(maxf(20, 8 + 7 * axis.length()), 20)
	chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	chip.add_theme_font_size_override("font_size", 11)
	chip.add_theme_color_override("font_color", color.lerp(Color.WHITE, 0.15))
	var cs := UITheme.bevel(Color(color.darkened(0.55), 1.0), true, Vector4(0, 0, 0, 0), 1, Color(0, 0, 0, 0), Color(color, 0.8), UITheme.LO)
	chip.add_theme_stylebox_override("normal", cs)
	chip.mouse_filter = Control.MOUSE_FILTER_STOP
	chip.mouse_default_cursor_shape = Control.CURSOR_HSIZE
	chip.tooltip_text = (tip + "\n" if tip != "" else "") + "Drag left/right to scrub (Shift: fine, Ctrl: coarse)"
	chip.gui_input.connect(_chip_input)
	h.add_child(chip)
	edit = LineEdit.new()
	edit.flat = true
	edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	edit.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	edit.select_all_on_focus = true
	edit.context_menu_enabled = false
	edit.add_theme_constant_override("minimum_character_width", 2)
	edit.add_theme_font_size_override("font_size", 12)
	edit.add_theme_color_override("font_color", TEXT)
	var empty := StyleBoxEmpty.new()
	for k in ["normal", "focus", "read_only"]:
		edit.add_theme_stylebox_override(k, empty)
	var f := _tabular(edit)
	if f:
		edit.add_theme_font_override("font", f)
	edit.text_submitted.connect(func(_t): _commit_text(); edit.release_focus())
	edit.focus_entered.connect(func(): add_theme_stylebox_override("panel", _sb_focus))
	edit.focus_exited.connect(func(): add_theme_stylebox_override("panel", _sb); _commit_text())
	edit.gui_input.connect(_edit_input)
	if tip != "":
		edit.tooltip_text = tip
	h.add_child(edit)
	mouse_entered.connect(func(): if not edit.has_focus(): _sb.outline = BORDER_HOVER; queue_redraw())
	mouse_exited.connect(func(): _sb.outline = UITheme.OUTLINE; queue_redraw())
	_show()


static func _tabular(c: Control) -> Font:
	if _tnum == null:
		var base := c.get_theme_default_font()
		if base == null:
			base = ThemeDB.fallback_font
		_tnum = FontVariation.new()
		_tnum.base_font = base
		var ts := TextServerManager.get_primary_interface()
		_tnum.opentype_features = {ts.name_to_tag("tnum"): 1}
	return _tnum


func set_value(v: float) -> void:
	value = clampf(v, min_value, max_value)
	if not edit.has_focus() or _scrub:
		_show()


func fmt(v: float) -> String:
	var s := String.num(v, decimals)
	if decimals > 0 and not s.contains("."):
		s += "." + "0".repeat(decimals)
	elif decimals > 0:
		var have := s.length() - s.find(".") - 1
		if have < decimals:
			s += "0".repeat(decimals - have)
	if s == "-0" or s.begins_with("-0.") and float(s) == 0.0:
		s = s.substr(1)
	return s + suffix


func _show() -> void:
	edit.text = fmt(value)
	_committed_text = edit.text


## Typed text -> value. Strict: plain floats and simple two-operand arithmetic
## ("2+3", "90/4", "-2*1.5") only — no Expression eval, so typed text can never
## run code.
static func _parse_typed(t: String) -> float:
	if t.is_valid_float():
		return float(t)
	var s := t.replace(" ", "")
	# First binary operator after position 0 (so "-2+3" keeps its sign).
	for i in range(1, s.length()):
		var c := s[i]
		if c != "+" and c != "-" and c != "*" and c != "/":
			continue
		var a := s.substr(0, i)
		var b := s.substr(i + 1)
		if not (a.is_valid_float() and b.is_valid_float()):
			return NAN
		match c:
			"+":
				return float(a) + float(b)
			"-":
				return float(a) - float(b)
			"*":
				return float(a) * float(b)
			"/":
				return float(a) / float(b) if float(b) != 0.0 else NAN
		break
	return NAN


## Typed + Enter / focus out: commit once, only when the text actually changed.
func _commit_text() -> void:
	var t := edit.text.strip_edges().trim_suffix(suffix).strip_edges().replace(",", ".")
	# Unchanged text must never re-commit: the node's float32 value can differ
	# from the displayed rounding in the last digit, and re-committing the
	# display text is what silently corrupted typed values.
	if t == _committed_text.trim_suffix(suffix).strip_edges():
		_show()
		return
	var v := _parse_typed(t)
	if is_nan(v):
		# Invalid or empty input: keep the current value, flash, restore text.
		_flash_err()
		_show()
		return
	value = clampf(v, min_value, max_value)
	_show()
	committed.emit(value)


func _flash_err() -> void:
	self_modulate = Color(1.0, 0.45, 0.45)
	var tw := create_tween()
	tw.tween_property(self, "self_modulate", Color.WHITE, 0.6)


func _edit_input(ev: InputEvent) -> void:
	if ev is InputEventKey and ev.pressed and (ev.keycode == KEY_UP or ev.keycode == KEY_DOWN):
		var m := 10.0 if ev.shift_pressed else (0.1 if ev.alt_pressed else 1.0)
		var t := edit.text.strip_edges().trim_suffix(suffix)
		var base := float(t) if t.is_valid_float() else value
		value = clampf(base + arrow_step * m * (1 if ev.keycode == KEY_UP else -1), min_value, max_value)
		value = snappedf(value, pow(10.0, -decimals))
		_show()
		edit.select_all()
		committed.emit(value)
		edit.accept_event()


func _chip_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT:
		if ev.pressed:
			_scrub = true
			_scrub_x = ev.global_position.x
			_scrub_v = value
			if edit.has_focus():
				edit.release_focus()
			scrub_started.emit()
		elif _scrub:
			_scrub = false
			scrub_ended.emit(value)
		chip.accept_event()
	elif ev is InputEventMouseMotion and _scrub:
		var m := 0.1 if ev.shift_pressed else (10.0 if ev.ctrl_pressed else 1.0)
		var v: float = _scrub_v + (ev.global_position.x - _scrub_x) * scrub_per_px * m
		v = snappedf(v, arrow_step * 0.1 * m if ev.shift_pressed else arrow_step * m / 5.0)
		v = clampf(v, min_value, max_value)
		if absf(v - value) > 1e-9:
			value = v
			_show()
			scrubbed.emit(value)
		chip.accept_event()
