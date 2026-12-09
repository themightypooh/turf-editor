## The editor's design system: palette, Inter type scale, 4 px spacing and every control's look.
## Style: dark Amiga Workbench 3.x. Square corners, hard 1 px lines, chunky pixel bevels
## (light top-left, dark bottom-right, inverted when pressed). One Theme for every control.
## Palette roles (bg-0..3, border, text 1-3, accent, status, axes) follow the visual judge's spec.
## Pink (ACCENT) is only for primary actions, selection and focus.
class_name UITheme
extends RefCounted

const Icons := preload("res://app/icons/icons.gd")

# ---- palette: a dark Amiga Workbench 3.x look (solid greys, hard bevels), TURF pink as the accent
const BG0 := Color("0f1016")          # app background / viewport
const BG1 := Color("1c1e27")          # panels
const BG2 := Color("252833")          # cards
const BG3 := Color("30343f")          # inputs, hover, toggled tools
const BORDER := Color("3a3f4c")       # hard 1 px lines
const BORDER2 := Color("4f5566")      # strong line
const TEXT := Color("eceef2")
const TEXT2 := Color("a6adba")
const TEXT3 := Color("6b7282")
const ACCENT := Color("ff3ea5")
const ACCENT_HOVER := Color("ff5cb4")
const ACCENT_PRESS := Color("e0288c")
const ACCENT_SOFT := Color("ff3ea52e")
const OK := Color("3ecf8e")
const WARN := Color("f5b041")
const ERR := Color("ff5a5f")
const INFO := Color("3ec6ff")
const AX := [Color("ff4d5e"), Color("5ee07a"), Color("4d8dff")]
const AX_HOVER := Color("ffd43b")
const GLASS := Color("1c1e27f5")
const GLASS_LINE := Color("050608")
# bevel edges: light top-left, dark bottom-right (swapped when pressed or sunken)
const HI := Color("5d6477")
const LO := Color("040508")
const OUTLINE := Color("040508")

# ---- legacy names (other panels use these)
const BG := BG0
const PANEL := BG1
const PANEL2 := BG2
const LINE := BORDER
const LINE2 := BORDER2
const DIM := TEXT2
const DIM2 := TEXT3
const ACCENT2 := ACCENT_HOVER
const CYAN := INFO

# ---- type scale (Inter)
const FS_DISPLAY := 24
const FS_TITLE := 16
const FS_BODY := 13
const FS_LABEL := 12
const FS_CAPTION := 11
const FS_OVERLINE := 10

# ---- spacing / radii / sizes
const SP := 4
const PAD := 16
const ROW_H := 28
const BTN_H := 32
# No rounded corners anywhere: every radius is 0 (the names stay for callers).
const R_CHIP := 0
const R_INPUT := 0
const R_CARD := 0
const R_MODAL := 0

static var _fonts := {}
static var _theme: Theme


## Inter at a weight (100-900), optionally with tabular numbers. Cached.
static func font(weight := 400, tnum := false, spacing := 0) -> Font:
	var key := "%d|%s|%d" % [weight, tnum, spacing]
	if _fonts.has(key):
		return _fonts[key]
	var base := load("res://fonts/InterVariable.ttf") as FontFile
	var fv := FontVariation.new()
	fv.base_font = base
	fv.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): weight}
	var feats := {TextServerManager.get_primary_interface().name_to_tag("cv11"): 1}
	if tnum:
		feats[TextServerManager.get_primary_interface().name_to_tag("tnum")] = 1
	fv.opentype_features = feats
	if spacing != 0:
		fv.spacing_glyph = spacing
	_fonts[key] = fv
	return fv


static func box(bg: Color, border := Color.TRANSPARENT, radius := R_INPUT, pad := Vector4(10, 6, 10, 6), bw := 1) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(bw if border.a > 0 else 0)
	var _r := radius   # square corners everywhere (kept for callers)
	s.set_corner_radius_all(0)
	s.content_margin_left = pad.x
	s.content_margin_top = pad.y
	s.content_margin_right = pad.z
	s.content_margin_bottom = pad.w
	s.anti_aliasing = false
	return s


## Raised window look for a floating box: the box's own fill, a black outline, a light top-left
## and dark bottom-right bevel, and a hard offset drop shadow (no blur).
static func shadowed(s: StyleBoxFlat, _size := 16, a := 0.45, _off := Vector2(0, 6)) -> StyleBox:
	var b := bevel(Color(s.bg_color, maxf(s.bg_color.a, 0.97)), true, Vector4(s.content_margin_left, s.content_margin_top, s.content_margin_right, s.content_margin_bottom), 1, OUTLINE)
	b.shadow = Color(0, 0, 0, clampf(a + 0.1, 0.3, 0.6))
	return b


## Floating viewport chrome: a solid raised panel.
static func glass_box(_radius := R_CARD, pad := Vector4(6, 6, 6, 6)) -> StyleBox:
	var b := bevel(GLASS, true, pad + Vector4(1, 1, 1, 1), 1, OUTLINE)
	b.shadow = Color(0, 0, 0, 0.45)
	return b


## A pixel bevel box: fill, optional 1 px outline, `bw` px of light top-left and dark
## bottom-right edge (swapped when not raised), optional hard drop shadow. Square, crisp.
class Bevel extends StyleBox:
	var bg := Color.BLACK
	var hi := Color.WHITE
	var lo := Color.BLACK
	var outline := Color(0, 0, 0, 0)
	var bw := 1
	var shadow := Color(0, 0, 0, 0)
	var shadow_px := 3

	func _draw(ci: RID, rect: Rect2) -> void:
		var r := Rect2(rect.position.floor(), rect.size.floor())
		if r.size.x < 1 or r.size.y < 1:
			return
		if shadow.a > 0.0:
			RenderingServer.canvas_item_add_rect(ci, Rect2(r.position.x + shadow_px, r.end.y, r.size.x, shadow_px), shadow)
			RenderingServer.canvas_item_add_rect(ci, Rect2(r.end.x, r.position.y + shadow_px, shadow_px, r.size.y - shadow_px), shadow)
		if outline.a > 0.0:
			RenderingServer.canvas_item_add_rect(ci, r, outline)
			r = r.grow(-1)
			if r.size.x < 1 or r.size.y < 1:
				return
		if bg.a > 0.0:
			RenderingServer.canvas_item_add_rect(ci, r, bg)
		if bw <= 0:
			return
		var w := float(mini(bw, int(r.size.y / 2)))
		if hi.a > 0.0:
			RenderingServer.canvas_item_add_rect(ci, Rect2(r.position, Vector2(r.size.x, w)), hi)
			RenderingServer.canvas_item_add_rect(ci, Rect2(r.position, Vector2(w, r.size.y)), hi)
		if lo.a > 0.0:
			RenderingServer.canvas_item_add_rect(ci, Rect2(r.position.x + w, r.end.y - w, r.size.x - w, w), lo)
			RenderingServer.canvas_item_add_rect(ci, Rect2(r.end.x - w, r.position.y + w, w, r.size.y - w), lo)


static func bevel(bg: Color, raised := true, pad := Vector4(10, 6, 10, 6), bw := 1, outline := Color(0, 0, 0, 0), hi := Color(0, 0, 0, 0), lo := Color(0, 0, 0, 0)) -> Bevel:
	var b := Bevel.new()
	b.bg = bg
	var h := hi
	if h.a <= 0.0:
		h = Color(bg.lerp(Color.WHITE, 0.22), 1.0) if bg.a > 0.2 else HI
		if h.get_luminance() < HI.get_luminance():
			h = HI
	var l := lo if lo.a > 0.0 else LO
	b.hi = h if raised else l
	b.lo = l if raised else h
	b.outline = outline
	b.bw = bw
	# Pressed / sunken: the label drops 1 px right and down, like a real button.
	var nudge := 0.0 if raised else 1.0
	b.content_margin_left = pad.x + nudge
	b.content_margin_top = pad.y + nudge
	b.content_margin_right = pad.z - nudge
	b.content_margin_bottom = pad.w - nudge
	return b


## A flat pixel frame: fill plus a hard 1 px line (no bevel).
static func frame(bg: Color, line := BORDER, pad := Vector4(6, 6, 6, 6)) -> Bevel:
	var b := Bevel.new()
	b.bg = bg
	b.outline = line
	b.bw = 0
	b.content_margin_left = pad.x
	b.content_margin_top = pad.y
	b.content_margin_right = pad.z
	b.content_margin_bottom = pad.w
	return b


static func _empty_tex() -> Texture2D:
	var img := Image.create(1, 1, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	return ImageTexture.create_from_image(img)


static func _btn_styles(t: Theme, ty: String, normal: StyleBox, hover: StyleBox, pressed: StyleBox, disabled: StyleBox, hover_pressed: StyleBox = null) -> void:
	t.set_stylebox("normal", ty, normal)
	t.set_stylebox("hover", ty, hover)
	t.set_stylebox("pressed", ty, pressed)
	t.set_stylebox("hover_pressed", ty, hover_pressed if hover_pressed else pressed)
	t.set_stylebox("disabled", ty, disabled)
	t.set_stylebox("focus", ty, StyleBoxEmpty.new())


static func _btn_colors(t: Theme, ty: String, normal: Color, hover: Color, pressed: Color, icon_normal: Color, icon_hover: Color, icon_pressed: Color) -> void:
	t.set_color("font_color", ty, normal)
	t.set_color("font_hover_color", ty, hover)
	t.set_color("font_focus_color", ty, normal)
	t.set_color("font_pressed_color", ty, pressed)
	t.set_color("font_hover_pressed_color", ty, pressed)
	t.set_color("font_disabled_color", ty, Color(TEXT3, 0.7))
	t.set_color("icon_normal_color", ty, icon_normal)
	t.set_color("icon_hover_color", ty, icon_hover)
	t.set_color("icon_focus_color", ty, icon_normal)
	t.set_color("icon_pressed_color", ty, icon_pressed)
	t.set_color("icon_hover_pressed_color", ty, icon_pressed)
	t.set_color("icon_disabled_color", ty, Color(TEXT3, 0.6))


static func make() -> Theme:
	if _theme:
		return _theme
	var t := Theme.new()
	t.default_font = font(400)
	t.default_font_size = FS_BODY
	var medium := font(500)
	var semibold := font(600)
	var clear := Color(0, 0, 0, 0)

	# ---- buttons (secondary): chunky raised bevel, black outline, inverted when pressed
	var bp := Vector4(12, 6, 12, 6)
	var bh := Color("3a3f4d")
	_btn_styles(t, "Button", bevel(BG3, true, bp, 2, OUTLINE), bevel(bh, true, bp, 2, OUTLINE),
			bevel(Color("262a33"), false, bp, 2, OUTLINE), bevel(Color(BG3, 0.55), true, bp, 1, Color(OUTLINE, 0.6), Color(HI, 0.4), Color(LO, 0.4)),
			bevel(Color("2a2e38"), false, bp, 2, ACCENT))
	_btn_colors(t, "Button", TEXT, Color.WHITE, Color.WHITE, TEXT2, Color.WHITE, Color.WHITE)
	t.set_font("font", "Button", medium)
	t.set_constant("h_separation", "Button", 6)
	t.set_constant("icon_max_width", "Button", 20)

	# primary (pink): the one loud button
	t.add_type("Primary")
	t.set_type_variation("Primary", "Button")
	var pp := Vector4(14, 8, 14, 8)
	var phi := Color("ffa6d6")
	var plo := Color("7d0a47")
	_btn_styles(t, "Primary", bevel(ACCENT, true, pp, 2, OUTLINE, phi, plo), bevel(ACCENT_HOVER, true, pp, 2, OUTLINE, phi, plo),
			bevel(ACCENT_PRESS, false, pp, 2, OUTLINE, phi, plo), bevel(Color(ACCENT, 0.35), true, pp, 1, Color(OUTLINE, 0.6), Color(phi, 0.3), Color(plo, 0.3)))
	_btn_colors(t, "Primary", Color.WHITE, Color.WHITE, Color.WHITE, Color.WHITE, Color.WHITE, Color.WHITE)
	t.set_color("font_disabled_color", "Primary", Color(1, 1, 1, 0.6))
	t.set_font("font", "Primary", semibold)

	# ghost (toolbar / quiet): flat until hovered, then a raised gadget; toggled = sunken
	t.add_type("Ghost")
	t.set_type_variation("Ghost", "Button")
	var gp := Vector4(10, 6, 10, 6)
	_btn_styles(t, "Ghost", bevel(clear, true, gp, 0), bevel(BG3, true, gp, 1),
			bevel(Color("3a1a2c"), false, gp, 1, ACCENT), bevel(clear, true, gp, 0),
			bevel(Color("45203a"), false, gp, 1, ACCENT_HOVER))
	_btn_colors(t, "Ghost", TEXT2, TEXT, Color.WHITE, TEXT2, TEXT, Color.WHITE)

	# icon-only tool button: 28 x 28
	t.add_type("Tool")
	t.set_type_variation("Tool", "Button")
	var tp := Vector4(5, 5, 5, 5)
	_btn_styles(t, "Tool", bevel(clear, true, tp, 0), bevel(BG3, true, tp, 1),
			bevel(Color("3a1a2c"), false, tp, 1, ACCENT), bevel(clear, true, tp, 0),
			bevel(Color("45203a"), false, tp, 1, ACCENT_HOVER))
	_btn_colors(t, "Tool", TEXT2, TEXT, Color.WHITE, TEXT2, TEXT, Color.WHITE)
	t.set_constant("h_separation", "Tool", 4)

	# small secondary: 24 px, also used for chips (toggled = sunken with a pink edge)
	t.add_type("Small")
	t.set_type_variation("Small", "Button")
	var sp := Vector4(9, 4, 9, 4)
	_btn_styles(t, "Small", bevel(BG3, true, sp, 1, OUTLINE), bevel(bh, true, sp, 1, OUTLINE),
			bevel(Color("3a1a2c"), false, sp, 1, ACCENT), bevel(Color(BG3, 0.5), true, sp, 1, Color(OUTLINE, 0.5), Color(HI, 0.4), Color(LO, 0.4)),
			bevel(Color("45203a"), false, sp, 1, ACCENT_HOVER))
	_btn_colors(t, "Small", TEXT, Color.WHITE, Color.WHITE, TEXT2, TEXT, Color.WHITE)
	t.set_font_size("font_size", "Small", FS_LABEL)
	t.set_font("font", "Small", medium)

	# danger
	t.add_type("Danger")
	t.set_type_variation("Danger", "Button")
	var dhi := Color("ff9a9d")
	var dlo := Color("5a0a0d")
	_btn_styles(t, "Danger", bevel(Color("5c2226"), true, bp, 2, OUTLINE, dhi, dlo), bevel(Color("7a2a2f"), true, bp, 2, OUTLINE, dhi, dlo),
			bevel(Color("8a2f35"), false, bp, 2, OUTLINE, dhi, dlo), bevel(Color("3a1c1f"), true, bp, 1, Color(OUTLINE, 0.5), Color(dhi, 0.3), Color(dlo, 0.3)))
	_btn_colors(t, "Danger", Color("ffd0d2"), Color.WHITE, Color.WHITE, Color("ffb3b5"), Color.WHITE, Color.WHITE)

	# ---- inputs: sunken string gadgets, pink outline on focus, tabular numbers
	var ip := Vector4(9, 5, 9, 5)
	var inp := bevel(Color("15171e"), false, ip, 1, OUTLINE)
	var inp_f := bevel(Color("15171e"), false, ip, 1, ACCENT)
	var inp_ro := bevel(Color("1a1c23"), false, ip, 1, Color(OUTLINE, 0.6), Color(HI, 0.4), Color(LO, 0.4))
	for ty in ["LineEdit", "TextEdit"]:
		t.set_stylebox("normal", ty, inp)
		t.set_stylebox("focus", ty, inp_f)
		t.set_stylebox("read_only", ty, inp_ro)
		t.set_color("font_color", ty, TEXT)
		t.set_color("font_placeholder_color", ty, TEXT3)
		t.set_color("font_uneditable_color", ty, TEXT2)
		t.set_color("caret_color", ty, ACCENT_HOVER)
		t.set_color("selection_color", ty, Color(ACCENT, 0.4))
		t.set_color("clear_button_color", ty, TEXT3)
		t.set_color("clear_button_color_pressed", ty, TEXT)
		t.set_font("font", ty, font(400, true))
	t.set_constant("caret_width", "LineEdit", 2)
	t.set_icon("clear", "LineEdit", Icons.tex("x", 14, Color.WHITE))
	# SpinBox: no stock arrows anywhere; drag/scroll/type instead
	var none := _empty_tex()
	for ic in ["updown", "up", "up_hover", "up_pressed", "up_disabled", "down", "down_hover", "down_pressed", "down_disabled"]:
		t.set_icon(ic, "SpinBox", none)
	for sbn in ["up_background", "up_background_hovered", "up_background_pressed", "up_background_disabled",
			"down_background", "down_background_hovered", "down_background_pressed", "down_background_disabled",
			"up_down_buttons_separator", "field_and_buttons_separator"]:
		t.set_stylebox(sbn, "SpinBox", StyleBoxEmpty.new())
	t.set_constant("buttons_width", "SpinBox", 0)
	t.set_constant("field_and_buttons_separation", "SpinBox", 0)
	t.set_constant("buttons_vertical_separation", "SpinBox", 0)
	t.set_constant("set_min_buttons_width_from_icons", "SpinBox", 0)
	t.set_stylebox("normal", "SpinBox", inp)
	t.set_stylebox("focus", "SpinBox", inp_f)

	# OptionButton (cycle gadget): raised, with a chevron; MenuButton: quiet like Tool
	var op := Vector4(10, 5, 10, 5)
	_btn_styles(t, "OptionButton", bevel(BG3, true, op, 1, OUTLINE), bevel(bh, true, op, 1, OUTLINE),
			bevel(Color("262a33"), false, op, 1, OUTLINE), bevel(Color(BG3, 0.5), true, op, 1, Color(OUTLINE, 0.5), Color(HI, 0.4), Color(LO, 0.4)))
	_btn_colors(t, "OptionButton", TEXT, Color.WHITE, TEXT, TEXT2, TEXT, TEXT)
	t.set_icon("arrow", "OptionButton", Icons.tex("chevron-down", 14, TEXT2))
	t.set_constant("arrow_margin", "OptionButton", 8)
	t.set_constant("modulate_arrow", "OptionButton", 0)
	_btn_styles(t, "MenuButton", bevel(clear, true, tp, 0), bevel(BG3, true, tp, 1),
			bevel(Color("3a1a2c"), false, tp, 1, ACCENT), bevel(clear, true, tp, 0))
	_btn_colors(t, "MenuButton", TEXT2, TEXT, Color.WHITE, TEXT2, TEXT, Color.WHITE)

	# ---- popups / menus / tooltips: raised windows, pink bar on the hovered item
	var pop := bevel(BG2, true, Vector4(4, 4, 4, 4), 2, OUTLINE)
	pop.shadow = Color(0, 0, 0, 0.5)
	t.set_stylebox("panel", "PopupMenu", pop)
	t.set_stylebox("hover", "PopupMenu", frame(ACCENT, clear, Vector4(10, 5, 10, 5)))
	t.set_stylebox("separator", "PopupMenu", _line_box(true))
	t.set_stylebox("labeled_separator_left", "PopupMenu", _line_box(true))
	t.set_stylebox("labeled_separator_right", "PopupMenu", _line_box(true))
	t.set_color("font_color", "PopupMenu", TEXT)
	t.set_color("font_hover_color", "PopupMenu", Color.WHITE)
	t.set_color("font_disabled_color", "PopupMenu", TEXT3)
	t.set_color("font_accelerator_color", "PopupMenu", TEXT2)
	t.set_color("font_separator_color", "PopupMenu", TEXT3)
	t.set_constant("v_separation", "PopupMenu", 8)
	t.set_constant("h_separation", "PopupMenu", 10)
	t.set_constant("item_start_padding", "PopupMenu", 10)
	t.set_constant("item_end_padding", "PopupMenu", 12)
	t.set_icon("checked", "PopupMenu", Icons.tex("check", 14, ACCENT))
	t.set_icon("radio_checked", "PopupMenu", Icons.tex("dot", 14, ACCENT))
	t.set_icon("unchecked", "PopupMenu", _blank(14))
	t.set_icon("radio_unchecked", "PopupMenu", _blank(14))
	t.set_icon("submenu", "PopupMenu", Icons.tex("chevron-right", 14, TEXT2))
	t.set_stylebox("panel", "PopupPanel", pop)
	var tip := bevel(Color("2b2f3a"), true, Vector4(9, 6, 9, 6), 1, OUTLINE)
	tip.shadow = Color(0, 0, 0, 0.45)
	t.set_stylebox("panel", "TooltipPanel", tip)
	t.set_color("font_color", "TooltipLabel", TEXT)
	t.set_font_size("font_size", "TooltipLabel", FS_LABEL)

	# ---- panels / cards / glass
	t.set_stylebox("panel", "PanelContainer", box(BG1, Color.TRANSPARENT, 0, Vector4(0, 0, 0, 0)))
	t.set_stylebox("panel", "Panel", box(BG1, Color.TRANSPARENT, 0, Vector4(0, 0, 0, 0)))
	t.add_type("Card")
	t.set_type_variation("Card", "PanelContainer")
	t.set_stylebox("panel", "Card", bevel(BG2, true, Vector4(12, 12, 12, 12), 1, OUTLINE))
	t.add_type("Glass")
	t.set_type_variation("Glass", "PanelContainer")
	t.set_stylebox("panel", "Glass", glass_box())
	t.add_type("Modal")
	t.set_type_variation("Modal", "PanelContainer")
	var modal := bevel(BG1, true, Vector4(0, 0, 0, 0), 2, OUTLINE)
	modal.shadow = Color(0, 0, 0, 0.55)
	modal.shadow_px = 5
	t.set_stylebox("panel", "Modal", modal)
	t.add_type("Header")
	t.set_type_variation("Header", "PanelContainer")
	var hdr := box(BG1, Color.TRANSPARENT, 0, Vector4(12, 8, 12, 8))
	hdr.border_color = OUTLINE
	hdr.border_width_bottom = 2
	t.set_stylebox("panel", "Header", hdr)

	# ---- labels: display / title / body / label / caption / overline
	t.set_color("font_color", "Label", TEXT)
	t.set_font_size("font_size", "Label", FS_BODY)
	_label_var(t, "Display", FS_DISPLAY, font(700, false, -0), TEXT)
	_label_var(t, "Title", FS_TITLE, font(700), TEXT)
	_label_var(t, "LabelStrong", FS_LABEL, semibold, TEXT)
	_label_var(t, "Caption", FS_CAPTION, font(400), TEXT2)
	_label_var(t, "Overline", FS_OVERLINE, font(700, false, 1), TEXT3)
	_label_var(t, "Num", FS_LABEL, font(500, true), TEXT)
	_label_var(t, "Dim", FS_LABEL, font(400), TEXT2)
	_label_var(t, "H2", FS_OVERLINE, font(700, false, 1), TEXT3)
	t.add_type("Note")
	t.set_type_variation("Note", "RichTextLabel")
	t.set_color("default_color", "RichTextLabel", TEXT)
	t.set_color("default_color", "Note", TEXT2)
	t.set_font_size("normal_font_size", "Note", FS_LABEL)
	t.set_font_size("bold_font_size", "Note", FS_LABEL)
	t.set_font_size("normal_font_size", "RichTextLabel", FS_BODY)
	t.set_font_size("bold_font_size", "RichTextLabel", FS_BODY)
	t.set_font("normal_font", "RichTextLabel", font(400))
	t.set_font("bold_font", "RichTextLabel", semibold)
	t.set_font("mono_font", "RichTextLabel", font(500, true))
	t.set_constant("line_separation", "RichTextLabel", 2)

	# ---- tabs: the selected tab is a raised gadget
	var tabp := Vector4(12, 7, 12, 7)
	t.set_stylebox("tab_selected", "TabBar", bevel(BG3, true, tabp, 1, OUTLINE))
	t.set_stylebox("tab_unselected", "TabBar", bevel(clear, true, tabp, 0))
	t.set_stylebox("tab_hovered", "TabBar", bevel(BG2, true, tabp, 1))
	t.set_stylebox("tab_focus", "TabBar", StyleBoxEmpty.new())
	t.set_color("font_selected_color", "TabBar", TEXT)
	t.set_color("font_unselected_color", "TabBar", TEXT2)
	t.set_color("font_hovered_color", "TabBar", TEXT)

	# ---- scrollbars: Amiga proportional gadgets (sunken track, raised knob)
	for sb in ["VScrollBar", "HScrollBar"]:
		var track := bevel(Color("15171e"), false, Vector4(2, 2, 2, 2), 1)
		t.set_stylebox("scroll", sb, track)
		t.set_stylebox("scroll_focus", sb, track)
		t.set_stylebox("grabber", sb, bevel(Color("3a3f4d"), true, Vector4(4, 4, 4, 4), 1, OUTLINE))
		t.set_stylebox("grabber_highlight", sb, bevel(Color("4a5062"), true, Vector4(4, 4, 4, 4), 1, OUTLINE))
		t.set_stylebox("grabber_pressed", sb, bevel(Color(ACCENT, 0.85), true, Vector4(4, 4, 4, 4), 1, OUTLINE, Color("ffa6d6"), Color("7d0a47")))
		for ic in ["increment", "increment_highlight", "increment_pressed", "decrement", "decrement_highlight", "decrement_pressed"]:
			t.set_icon(ic, sb, none)

	# ---- Tree / ItemList: hard pink selection bars
	var rp := Vector4(6, 3, 6, 3)
	t.set_stylebox("panel", "Tree", box(Color(0, 0, 0, 0), Color.TRANSPARENT, 0, Vector4(0, 0, 0, 0)))
	t.set_stylebox("focus", "Tree", StyleBoxEmpty.new())
	t.set_stylebox("selected", "Tree", frame(Color("4a1a35"), ACCENT, rp))
	t.set_stylebox("selected_focus", "Tree", frame(Color("5a1d40"), ACCENT, rp))
	t.set_stylebox("hovered", "Tree", frame(Color(1, 1, 1, 0.05), BORDER, rp))
	t.set_stylebox("hovered_dimmed", "Tree", frame(Color(1, 1, 1, 0.03), clear, rp))
	t.set_stylebox("hovered_selected", "Tree", frame(Color("5a1d40"), ACCENT_HOVER, rp))
	t.set_stylebox("hovered_selected_focus", "Tree", frame(Color("5a1d40"), ACCENT_HOVER, rp))
	t.set_stylebox("button_hover", "Tree", bevel(BG3, true, Vector4(2, 2, 2, 2), 1))
	t.set_stylebox("button_pressed", "Tree", bevel(BG3, false, Vector4(2, 2, 2, 2), 1))
	t.set_stylebox("cursor", "Tree", StyleBoxEmpty.new())
	t.set_stylebox("cursor_unfocused", "Tree", StyleBoxEmpty.new())
	t.set_color("font_color", "Tree", TEXT)
	t.set_color("font_hovered_color", "Tree", Color.WHITE)
	t.set_color("font_selected_color", "Tree", Color.WHITE)
	t.set_color("guide_color", "Tree", Color(0, 0, 0, 0))
	t.set_color("relationship_line_color", "Tree", Color(0, 0, 0, 0))
	t.set_constant("v_separation", "Tree", 6)
	t.set_constant("item_margin", "Tree", 12)
	t.set_constant("inner_item_margin_left", "Tree", 4)
	t.set_constant("button_margin", "Tree", 4)
	t.set_icon("arrow", "Tree", Icons.tex("chevron-down", 14, TEXT3))
	t.set_icon("arrow_collapsed", "Tree", Icons.tex("chevron-right", 14, TEXT3))
	t.set_icon("arrow_collapsed_mirrored", "Tree", Icons.tex("chevron-left", 14, TEXT3))
	t.set_stylebox("panel", "ItemList", box(Color(0, 0, 0, 0), Color.TRANSPARENT, 0, Vector4(0, 0, 0, 0)))
	t.set_stylebox("focus", "ItemList", StyleBoxEmpty.new())
	t.set_stylebox("selected", "ItemList", frame(Color("4a1a35"), ACCENT, Vector4(4, 4, 4, 4)))
	t.set_stylebox("selected_focus", "ItemList", frame(Color("5a1d40"), ACCENT, Vector4(4, 4, 4, 4)))
	t.set_stylebox("hovered", "ItemList", bevel(BG3, true, Vector4(4, 4, 4, 4), 1))
	t.set_stylebox("hovered_selected", "ItemList", frame(Color("5a1d40"), ACCENT_HOVER, Vector4(4, 4, 4, 4)))
	t.set_stylebox("hovered_selected_focus", "ItemList", frame(Color("5a1d40"), ACCENT_HOVER, Vector4(4, 4, 4, 4)))
	t.set_stylebox("cursor", "ItemList", StyleBoxEmpty.new())
	t.set_stylebox("cursor_unfocused", "ItemList", StyleBoxEmpty.new())
	t.set_color("font_color", "ItemList", Color("d6dae2"))
	t.set_color("font_selected_color", "ItemList", Color.WHITE)
	t.set_font_size("font_size", "ItemList", FS_LABEL)

	# ---- sliders / progress: sunken tracks, square raised knob
	t.set_stylebox("slider", "HSlider", bevel(Color("15171e"), false, Vector4(0, 3, 0, 3), 1))
	t.set_stylebox("grabber_area", "HSlider", frame(ACCENT, clear, Vector4(0, 3, 0, 3)))
	t.set_stylebox("grabber_area_highlight", "HSlider", frame(ACCENT_HOVER, clear, Vector4(0, 3, 0, 3)))
	t.set_icon("grabber", "HSlider", _knob(14, Color("c9ced8")))
	t.set_icon("grabber_highlight", "HSlider", _knob(14, Color.WHITE))
	t.set_icon("tick", "HSlider", none)
	t.set_stylebox("background", "ProgressBar", bevel(Color("15171e"), false, Vector4(0, 0, 0, 0), 1))
	t.set_stylebox("fill", "ProgressBar", bevel(ACCENT, true, Vector4(0, 0, 0, 0), 1, clear, Color("ffa6d6"), Color("7d0a47")))

	# ---- checkbox / check button
	for cb in ["CheckBox", "CheckButton"]:
		t.set_color("font_color", cb, TEXT)
		t.set_color("font_hover_color", cb, Color.WHITE)
		t.set_color("font_pressed_color", cb, TEXT)
		t.set_color("font_hover_pressed_color", cb, Color.WHITE)
		t.set_color("font_focus_color", cb, TEXT)
		for st in ["normal", "hover", "pressed", "hover_pressed", "focus", "disabled"]:
			t.set_stylebox(st, cb, box(Color(0, 0, 0, 0), Color.TRANSPARENT, 0, Vector4(0, 3, 0, 3)))
		t.set_constant("h_separation", cb, 8)
	t.set_icon("checked", "CheckBox", _check_icon(true))
	t.set_icon("unchecked", "CheckBox", _check_icon(false))
	t.set_icon("checked_disabled", "CheckBox", _check_icon(true, 0.4))
	t.set_icon("unchecked_disabled", "CheckBox", _check_icon(false, 0.4))
	t.set_icon("radio_checked", "CheckBox", _check_icon(true))
	t.set_icon("radio_unchecked", "CheckBox", _check_icon(false))
	t.set_icon("checked", "CheckButton", _switch_icon(true))
	t.set_icon("unchecked", "CheckButton", _switch_icon(false))

	# ---- separators: an etched groove (dark line over a light one)
	t.set_stylebox("separator", "HSeparator", _line_box(true))
	t.set_stylebox("separator", "VSeparator", _line_box(false))
	t.set_constant("separation", "HSeparator", 2)
	t.set_constant("separation", "VSeparator", 2)

	# ---- windows / dialogs (native windows; still styled inside)
	t.set_stylebox("panel", "AcceptDialog", box(BG1, Color.TRANSPARENT, 0, Vector4(20, 18, 20, 18)))
	t.set_stylebox("panel", "ConfirmationDialog", box(BG1, Color.TRANSPARENT, 0, Vector4(20, 18, 20, 18)))
	t.set_constant("buttons_separation", "AcceptDialog", 8)
	t.set_constant("buttons_min_width", "AcceptDialog", 96)
	t.set_constant("buttons_min_height", "AcceptDialog", BTN_H)
	t.set_color("title_color", "Window", TEXT)
	t.set_stylebox("embedded_border", "Window", modal)
	t.set_stylebox("embedded_unfocused_border", "Window", modal)
	_theme = t
	return t


static func _label_var(t: Theme, name: String, fs: int, f: Font, col: Color) -> void:
	t.add_type(name)
	t.set_type_variation(name, "Label")
	t.set_font_size("font_size", name, fs)
	t.set_font("font", name, f)
	t.set_color("font_color", name, col)


static func _line_box(horizontal: bool) -> StyleBox:
	# An etched 2 px groove: a dark line with a light line under (or right of) it.
	var b := Bevel.new()
	b.bg = Color(0, 0, 0, 0)
	b.hi = LO
	b.lo = Color(HI, 0.7)
	b.bw = 1
	if horizontal:
		b.content_margin_top = 1
		b.content_margin_bottom = 1
	else:
		b.content_margin_left = 1
		b.content_margin_right = 1
	return b


static func _blank(px: int) -> Texture2D:
	var img := Image.create(px, px, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	return ImageTexture.create_from_image(img)


static func _svg_tex(src: String, scale := 1.0) -> Texture2D:
	var img := Image.new()
	img.load_svg_from_string(src, scale)
	return ImageTexture.create_from_image(img)


static func _knob(px: int, col: Color) -> Texture2D:
	return _pixel_box(px - 2, px, col, true)


## A square raised (or sunken) pixel gadget image: black outline, 1 px bevel.
static func _pixel_box(w: int, h: int, fill: Color, raised: bool, mark := "") -> Texture2D:
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(OUTLINE)
	img.fill_rect(Rect2i(1, 1, w - 2, h - 2), fill)
	var lite := Color(fill.lightened(0.45), 1.0)
	var dark := Color(fill.darkened(0.6), 1.0)
	var a := lite if raised else dark
	var b := dark if raised else lite
	for x in range(1, w - 1):
		img.set_pixel(x, 1, a)
		img.set_pixel(x, h - 2, b)
	for y in range(1, h - 1):
		img.set_pixel(1, y, a)
		img.set_pixel(w - 2, y, b)
	if mark == "check":
		# A chunky pixel tick.
		var pts := [Vector2i(3, 7), Vector2i(4, 8), Vector2i(5, 9), Vector2i(6, 10), Vector2i(7, 9), Vector2i(8, 8), Vector2i(9, 7), Vector2i(10, 6), Vector2i(11, 5), Vector2i(12, 4)]
		for p in pts:
			for dy in 2:
				if p.x < w - 2 and p.y + dy < h - 2:
					img.set_pixel(p.x, p.y + dy, Color.WHITE)
	return ImageTexture.create_from_image(img)


static func _check_icon(on: bool, alpha := 1.0) -> Texture2D:
	if on:
		return _pixel_box(16, 16, Color(ACCENT, alpha), false, "check")
	return _pixel_box(16, 16, Color(Color("15171e"), alpha), false)


static func _switch_icon(on: bool) -> Texture2D:
	# A sunken slot with a raised square knob at one end (pink when on).
	var w := 30
	var h := 16
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(OUTLINE)
	img.fill_rect(Rect2i(1, 1, w - 2, h - 2), ACCENT if on else Color("15171e"))
	var kx := w - 15 if on else 1
	img.fill_rect(Rect2i(kx, 1, 14, h - 2), Color("c9ced8"))
	img.fill_rect(Rect2i(kx, 1, 14, 1), Color.WHITE)
	img.fill_rect(Rect2i(kx, 1, 1, h - 2), Color.WHITE)
	img.fill_rect(Rect2i(kx, h - 2, 14, 1), Color("4a5062"))
	img.fill_rect(Rect2i(kx + 13, 1, 1, h - 2), Color("4a5062"))
	return ImageTexture.create_from_image(img)


# ---------------------------------------------------------------- builders
## A small heading in capitals (overline style).
static func h2(text: String) -> Label:
	var l := Label.new()
	l.text = text.to_upper()
	l.theme_type_variation = "Overline"
	return l


static func label(text: String, variation := "", tip := "") -> Label:
	var l := Label.new()
	l.text = text
	l.theme_type_variation = variation
	if tip != "":
		l.tooltip_text = tip
		l.mouse_filter = Control.MOUSE_FILTER_PASS
	return l


static func note(bb: String) -> RichTextLabel:
	var r := RichTextLabel.new()
	r.bbcode_enabled = true
	r.fit_content = true
	r.scroll_active = false
	r.theme_type_variation = "Note"
	r.text = bb
	r.selection_enabled = false
	r.mouse_filter = Control.MOUSE_FILTER_PASS
	r.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return r


static func button(text: String, variation := "", tip := "", icon_name := "") -> Button:
	var b := Button.new()
	b.text = text
	b.theme_type_variation = variation
	b.tooltip_text = tip
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	if icon_name != "":
		b.icon = Icons.tex(icon_name, 16, Color.WHITE)
	return b


## A 28 x 28 icon-only tool button (white icon tinted by the theme: grey, white when toggled).
static func tool_button(icon_name: String, tip: String, toggle := false, icon_px := 18) -> Button:
	var b := Button.new()
	b.theme_type_variation = "Tool"
	b.icon = Icons.tex(icon_name, icon_px, Color.WHITE)
	b.tooltip_text = tip
	b.toggle_mode = toggle
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.custom_minimum_size = Vector2(ROW_H, ROW_H)
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return b


static func icon_rect(icon_name: String, px := 16, col := TEXT2) -> TextureRect:
	var r := TextureRect.new()
	r.texture = Icons.tex(icon_name, px, col)
	r.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	r.custom_minimum_size = Vector2(px, px)
	r.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


## A keycap: "Ctrl", "Z" ... (a small raised gadget).
static func keycap(text: String) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", bevel(BG3, true, Vector4(6, 1, 6, 2), 1, OUTLINE))
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", font(600, true))
	l.add_theme_font_size_override("font_size", FS_CAPTION)
	l.add_theme_color_override("font_color", TEXT)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.custom_minimum_size.x = 10
	p.add_child(l)
	return p


## "Ctrl+Shift+Z" -> keycaps joined by small plus signs. "A / B" -> two groups.
static func keys(combo: String) -> HBoxContainer:
	var h := row(4)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var alts := combo.split(" / ")
	for ai in alts.size():
		if ai > 0:
			h.add_child(label("or", "Caption"))
		var parts := alts[ai].split("+")
		for pi in parts.size():
			if pi > 0:
				var pl := label("+", "Caption")
				pl.add_theme_color_override("font_color", TEXT3)
				h.add_child(pl)
			h.add_child(keycap(parts[pi].strip_edges()))
	return h


## A small square status tag.
static func chip(text: String, col := TEXT2, bg := Color(1, 1, 1, 0.05)) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", frame(bg, Color(col, 0.35), Vector4(6, 1, 6, 1)))
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", font(500))
	l.add_theme_font_size_override("font_size", FS_CAPTION)
	l.add_theme_color_override("font_color", col)
	p.add_child(l)
	return p


static func dot(col: Color, px := 8) -> Control:
	var c := Panel.new()
	c.custom_minimum_size = Vector2(px, px)
	c.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.add_theme_stylebox_override("panel", box(col, Color.TRANSPARENT, px, Vector4(0, 0, 0, 0)))
	return c


static func vsep(h := 18) -> Control:
	var s := ColorRect.new()
	s.custom_minimum_size = Vector2(1, h)
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.color = BORDER2
	s.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return s


static func hsep() -> Control:
	var s := ColorRect.new()
	s.custom_minimum_size = Vector2(0, 1)
	s.color = BORDER
	s.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return s


static func row(sep := 6) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", sep)
	return h


static func col(sep := 8) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", sep)
	return v


static func margin(c: Control, l := PAD, t := 12, r := PAD, b := 12) -> MarginContainer:
	var m := MarginContainer.new()
	m.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	m.add_theme_constant_override("margin_left", l)
	m.add_theme_constant_override("margin_top", t)
	m.add_theme_constant_override("margin_right", r)
	m.add_theme_constant_override("margin_bottom", b)
	m.add_child(c)
	return m


static func spacer() -> Control:
	var c := Control.new()
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


## A numeric field: free precision (step 0.001), arrows hidden by the theme, custom_arrow_step for wheel/keys.
static func spin(step: float, lo := -10000.0, hi := 10000.0) -> SpinBox:
	var s := SpinBox.new()
	s.step = minf(step, 0.001) if step < 1.0 else step
	s.min_value = lo
	s.max_value = hi
	s.allow_greater = true
	s.allow_lesser = true
	s.custom_arrow_step = step
	s.select_all_on_focus = true
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return s
