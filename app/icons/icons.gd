## Hand-authored line icons (24 viewBox, 1.5 stroke, square caps, snapped to whole pixels), rendered from SVG strings
## with Image.load_svg_from_string so they work in the exported exe (no .svg import needed).
## Usage:  const Icons := preload("res://app/icons/icons.gd")
##         button.icon = Icons.tex("move", 18, Color("#eceef2"))
extends RefCounted

const _P := {
	"move": '<path d="M12 2v20M2 12h20"/><path d="m9 5 3-3 3 3M9 19l3 3 3-3M5 9l-3 3 3 3M19 9l3 3-3 3"/>',
	"rotate": '<path d="M20.5 12a8.5 8.5 0 1 1-2.5-6"/><path d="M20 3.5V8h-4.5"/>',
	"snap": '<path d="M5 4h4.5v7a2.5 2.5 0 0 0 5 0V4H19v7a7 7 0 0 1-14 0z"/><path d="M5 8h4.5M14.5 8H19"/>',
	"frame": '<path d="M3 8V5a2 2 0 0 1 2-2h3M16 3h3a2 2 0 0 1 2 2v3M21 16v3a2 2 0 0 1-2 2h-3M8 21H5a2 2 0 0 1-2-2v-3"/><circle cx="12" cy="12" r="3"/>',
	"top": '<path d="M2.5 16 12 11l9.5 5-9.5 5z"/><path d="M12 2v6.5M9 5.5l3 3 3-3"/>',
	"outside": '<path d="M3 10.5 12 3l9 7.5"/><path d="M5 9v11.5h14V9"/><path d="M10 20.5V15h4v5.5"/>',
	"building": '<rect x="4.5" y="2.5" width="15" height="19" rx="1.5"/><path d="M10 21.5V18h4v3.5"/><path d="M8.5 6.5h.01M12 6.5h.01M15.5 6.5h.01M8.5 10.5h.01M12 10.5h.01M15.5 10.5h.01M8.5 14.5h.01M12 14.5h.01M15.5 14.5h.01"/>',
	"eye": '<path d="M2 12s3.5-7 10-7 10 7 10 7-3.5 7-10 7S2 12 2 12z"/><circle cx="12" cy="12" r="3"/>',
	"eye-off": '<path d="M9.9 5.2A10 10 0 0 1 12 5c6.5 0 10 7 10 7a17 17 0 0 1-2.2 3.2"/><path d="M6.6 6.6A17 17 0 0 0 2 12s3.5 7 10 7a9.7 9.7 0 0 0 5.4-1.6"/><path d="M9.9 9.9a3 3 0 0 0 4.2 4.2"/><path d="m3 3 18 18"/>',
	"help": '<circle cx="12" cy="12" r="9.5"/><path d="M9.2 9.2a2.9 2.9 0 0 1 5.6 1c0 1.9-2.8 2.7-2.8 2.7"/><path d="M12 17h.01"/>',
	"undo": '<path d="M9 14 4 9l5-5"/><path d="M4 9h10.5a5.5 5.5 0 0 1 0 11H11"/>',
	"redo": '<path d="m15 14 5-5-5-5"/><path d="M20 9H9.5a5.5 5.5 0 0 0 0 11H13"/>',
	"build": '<path d="m13.5 10.5-9 9a1.6 1.6 0 0 0 2.3 2.3l9-9"/><path d="M12 7.5 15.5 4a3 3 0 0 1 4.2 0l.3.3-3.6 3.6 2.5 2.5L22 7.3"/><path d="m11 8.5 4.5 4.5"/>',
	"install": '<path d="M12 3v12"/><path d="m7 10 5 5 5-5"/><path d="M4 17v2.5a1.5 1.5 0 0 0 1.5 1.5h13a1.5 1.5 0 0 0 1.5-1.5V17"/>',
	"library": '<path d="M4.5 4h3.5v16H4.5zM10 4h3.5v16H10z"/><path d="m15.6 5.2 3.3-.9 3.6 14.6-3.3.9z"/>',
	"generate": '<path d="M11 3.5 12.9 9l5.6 1.9-5.6 1.9L11 18.5l-1.9-5.7-5.6-1.9L9.1 9z"/><path d="M19 3v4M17 5h4M5 17.5v3.5M3.25 19.25h3.5"/>',
	"inspector": '<path d="M4 6h9M17 6h3M4 12h3M11 12h9M4 18h11M19 18h1"/><circle cx="15" cy="6" r="2"/><circle cx="9" cy="12" r="2"/><circle cx="17" cy="18" r="2"/>',
	"search": '<circle cx="11" cy="11" r="7"/><path d="m20.5 20.5-4.5-4.5"/>',
	"plus": '<path d="M12 5v14M5 12h14"/>',
	"minus": '<path d="M5 12h14"/>',
	"trash": '<path d="M3.5 6h17"/><path d="M8.5 6V4.5a1 1 0 0 1 1-1h5a1 1 0 0 1 1 1V6"/><path d="m6 6 1 13.6a1.5 1.5 0 0 0 1.5 1.4h7a1.5 1.5 0 0 0 1.5-1.4L18 6"/><path d="M10 10.5v6M14 10.5v6"/>',
	"copy": '<rect x="8.5" y="8.5" width="12.5" height="12.5" rx="2"/><path d="M15.5 8.5V5a2 2 0 0 0-2-2H5a2 2 0 0 0-2 2v8.5a2 2 0 0 0 2 2h3.5"/>',
	"check": '<path d="M20 6 9 17l-5-5"/>',
	"check-circle": '<circle cx="12" cy="12" r="9.5"/><path d="m8 12.5 2.7 2.7L16.5 9.5"/>',
	"warn": '<path d="M10.3 3.9 1.9 18.2a2 2 0 0 0 1.7 2.8h16.8a2 2 0 0 0 1.7-2.8L13.7 3.9a2 2 0 0 0-3.4 0z"/><path d="M12 9.5v4M12 17.25h.01"/>',
	"err": '<circle cx="12" cy="12" r="9.5"/><path d="M12 7.5v5M12 16.25h.01"/>',
	"info": '<circle cx="12" cy="12" r="9.5"/><path d="M12 16v-4.5M12 8h.01"/>',
	"door": '<path d="M13 4.2h3.5a1.5 1.5 0 0 1 1.5 1.5V20"/><path d="M2.5 20.5h3M13 20.5h8.5"/><path d="M13 4.6v16.1a.9.9 0 0 1-1.1.9L5 20.2V5.7a1.5 1.5 0 0 1 1.1-1.4l5.2-1.5A1.4 1.4 0 0 1 13 4.2z"/><path d="M10 12.5v.01"/>',
	"cube": '<path d="M21 7.5 12 2.5 3 7.5v9l9 5 9-5z"/><path d="m3 7.5 9 5 9-5M12 12.5v9"/>',
	"layers": '<path d="m12 2.5 9.5 4.8-9.5 4.8-9.5-4.8z"/><path d="m2.5 12 9.5 4.8 9.5-4.8"/><path d="m2.5 16.7 9.5 4.8 9.5-4.8"/>',
	"grid": '<rect x="3" y="3" width="18" height="18" rx="2"/><path d="M3 9h18M3 15h18M9 3v18M15 3v18"/>',
	"chevron-down": '<path d="m6 9 6 6 6-6"/>',
	"chevron-right": '<path d="m9 6 6 6-6 6"/>',
	"chevron-left": '<path d="m15 6-6 6 6 6"/>',
	"x": '<path d="M18 6 6 18M6 6l12 12"/>',
	"home": '<path d="M3 10.5 12 3l9 7.5V20a1 1 0 0 1-1 1h-5v-6.5H9V21H4a1 1 0 0 1-1-1z"/>',
	"arrow-left": '<path d="M19 12H5M11 18l-6-6 6-6"/>',
	"arrow-right": '<path d="M5 12h14M13 6l6 6-6 6"/>',
	"play": '<path d="M7 4.5v15l12-7.5z"/>',
	"rocket": '<path d="M4.5 16.5c-1.5 1.3-2 5-2 5s3.7-.5 5-2c.7-.8.7-2.1-.1-2.9a2.2 2.2 0 0 0-2.9-.1z"/><path d="m12 15-3-3a22 22 0 0 1 2-3.9A12.9 12.9 0 0 1 22 2c0 2.7-.8 7.5-6 11a22.4 22.4 0 0 1-4 2z"/><path d="M9 12H4s.6-3 2-4c1.6-1.1 5 0 5 0M12 15v5s3-.6 4-2c1.1-1.6 0-5 0-5"/>',
	"lock": '<rect x="4.5" y="11" width="15" height="10" rx="2"/><path d="M8 11V7.5a4 4 0 0 1 8 0V11"/>',
	"save": '<path d="M5 3h11.5L21 7.5V19a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2z"/><path d="M7 3v5h8V3M7 21v-7h10v7"/>',
	"cut": '<path d="M2.5 9h19"/><path d="M4 13.5h16v6a1.5 1.5 0 0 1-1.5 1.5h-13A1.5 1.5 0 0 1 4 19.5z" stroke-dasharray="2 2.5"/><path d="M12 2.5v4.5M9.5 5l2.5 2.5L14.5 5"/>',
	"walls": '<rect x="3" y="4" width="18" height="16" rx="1.5"/><path d="M3 9.3h18M3 14.7h18M9 4v5.3M15 4v5.3M12 9.3v5.4M6 9.3v5.4M18 9.3v5.4M9 14.7V20M15 14.7V20"/>',
	"rooms": '<path d="M3 4.5A1.5 1.5 0 0 1 4.5 3h15A1.5 1.5 0 0 1 21 4.5v15a1.5 1.5 0 0 1-1.5 1.5h-15A1.5 1.5 0 0 1 3 19.5z" stroke-dasharray="3 2.5"/><path d="M3 12h9v9M12 3v5"/>',
	"view": '<rect x="2.5" y="4" width="19" height="14" rx="2"/><path d="M8 21h8M12 18v3"/>',
	"map-pin": '<path d="M19.5 10c0 5.5-7.5 11.5-7.5 11.5S4.5 15.5 4.5 10a7.5 7.5 0 0 1 15 0z"/><circle cx="12" cy="10" r="2.75"/>',
	"folder": '<path d="M3 6.5A1.5 1.5 0 0 1 4.5 5h4.6l2 2.5h8.4A1.5 1.5 0 0 1 21 9v9.5a1.5 1.5 0 0 1-1.5 1.5h-15A1.5 1.5 0 0 1 3 18.5z"/>',
	"more": '<rect x="4" y="10.5" width="3" height="3" fill="currentColor" stroke="none"/><rect x="10.5" y="10.5" width="3" height="3" fill="currentColor" stroke="none"/><rect x="17" y="10.5" width="3" height="3" fill="currentColor" stroke="none"/>',
	"keyboard": '<rect x="2.5" y="5.5" width="19" height="13" rx="2"/><path d="M6.5 9.5h.01M10 9.5h.01M14 9.5h.01M17.5 9.5h.01M6.5 13h.01M17.5 13h.01M10 13h4M8 16h8"/>',
	"box-select": '<path d="M5 3a2 2 0 0 0-2 2M19 3a2 2 0 0 1 2 2M21 19a2 2 0 0 1-2 2M5 21a2 2 0 0 1-2-2M9 3h1.5M13.5 3H15M9 21h1.5M13.5 21H15M3 9v1.5M3 13.5V15M21 9v1.5M21 13.5V15"/>',
	"sparkle": '<path d="M12 3.5 13.9 10l6.6 2-6.6 2L12 20.5 10.1 14l-6.6-2 6.6-2z"/>',
	"pencil": '<path d="M16.8 3.7a2.3 2.3 0 0 1 3.3 3.3L7.5 19.6 3 21l1.4-4.5z"/><path d="m14.5 6 3.5 3.5"/>',
	"external": '<path d="M14 3.5h6.5V10M20.5 3.5 11 13"/><path d="M18 14v5a1.5 1.5 0 0 1-1.5 1.5h-11A1.5 1.5 0 0 1 4 19V8a1.5 1.5 0 0 1 1.5-1.5H10"/>',
	"dot": '<circle cx="12" cy="12" r="4" fill="currentColor"/>',
	"brush": '<path d="M9.1 14.9 18.6 5.4a1.9 1.9 0 0 1 2.7 2.7l-9.5 9.5"/><path d="M7.5 13.6c-2 0-3.5 1.6-3.5 3.6 0 1.2-.7 2.3-1.5 2.8 1 .6 2.3 1 3.5 1 2.6 0 4.6-2 4.6-4.4 0-1.7-1.4-3-3.1-3z"/>',
	"eraser": '<path d="m7 20.5-3.9-3.9a2 2 0 0 1 0-2.8L13.2 3.6a2 2 0 0 1 2.8 0l4.4 4.4a2 2 0 0 1 0 2.8L11 20.5"/><path d="M20.5 20.5H7M8.5 8.4l7 7"/>',
	"square": '<rect x="4" y="4" width="16" height="16" rx="2"/>',
	"shape": '<path d="M4 4h9v6h7v10H4z"/><path d="M4 12h9M13 10v10"/>',
	"diagonal": '<path d="M4 4h10l6 6v10H4z"/><path d="M14 4v6h6" stroke-dasharray="2 2"/>',
	"wall-line": '<path d="M4 18 11 7l9 6"/><circle cx="4" cy="18" r="2"/><circle cx="11" cy="7" r="2"/><circle cx="20" cy="13" r="2"/>',
	"window": '<rect x="4" y="3.5" width="16" height="17" rx="1.5"/><path d="M12 3.5v17M4 12h16M3 20.5h18"/>',
	"trim": '<path d="M3 5.5h18M4.5 9.5h15M3 13.5h18M6 17.5h12"/>',
	"balcony": '<path d="M3 14.5h18v2.5H3zM5 8v6.5M9.5 8v6.5M14.5 8v6.5M19 8v6.5M4 8h16M6 17v3.5M18 17v3.5"/>',
	"roof": '<path d="M2.5 13 12 4.5 21.5 13"/><path d="M5 11v8.5h14V11"/><path d="M15.5 7.5V5h2.5v4.8"/>',
	"sign": '<path d="M4 6.5h16M7 6.5V4M17 6.5V4"/><rect x="4" y="6.5" width="16" height="11" rx="1.5"/><path d="M8 10.5h8M9.5 14h5"/>',
	"lightbulb": '<path d="M9 18h6M10 21h4"/><path d="M12 3a6 6 0 0 0-3.8 10.6c.7.6 1.3 1.5 1.5 2.4h4.6c.2-.9.8-1.8 1.5-2.4A6 6 0 0 0 12 3z"/>',
	"stripe": '<path d="M4 20 20 4M4 13l9-9M11 20l9-9"/>',
	"panel-left": '<rect x="3" y="4" width="18" height="16" rx="2.5"/><path d="M9 4v16"/>',
	"panel-right": '<rect x="3" y="4" width="18" height="16" rx="2.5"/><path d="M15 4v16"/>',
	"panel-bottom": '<rect x="3" y="4" width="18" height="16" rx="2.5"/><path d="M3 14.5h18"/>',
	"gamepad": '<path d="M7.5 7.5h9a4.5 4.5 0 0 1 4.4 5.5l-.8 3.6a2.3 2.3 0 0 1-3.9 1L14.5 16h-5l-1.7 1.6a2.3 2.3 0 0 1-3.9-1L3.1 13a4.5 4.5 0 0 1 4.4-5.5z"/><path d="M8 10.5v3M6.5 12h3"/><path d="M15.5 11.5h.01M17.5 13h.01"/>',
	"stairs": '<path d="M3 20.5h5v-5h5v-5h5v-5h3"/><path d="M3 20.5h18"/>',
	"arrow-up": '<path d="M12 19.5v-15"/><path d="m6 10.5 6-6 6 6"/>',
	"arrow-down": '<path d="M12 4.5v15"/><path d="m6 13.5 6 6 6-6"/>',
	"chevron-up": '<path d="m6 15 6-6 6 6"/>',
	"command": '<path d="M9 6v12M15 6v12M6 9h12M6 15h12"/><path d="M9 6a3 3 0 1 0-3 3M15 6a3 3 0 1 1 3 3M9 18a3 3 0 1 1-3-3M15 18a3 3 0 1 0 3-3"/>',
	"flag": '<path d="M5 21.5V4"/><path d="M5 4.5c4.5-2.5 7.5 2.5 14 0v9c-6.5 2.5-9.5-2.5-14 0"/>',
	"circle": '<circle cx="12" cy="12" r="8.5"/>',
	"door-plus": '<path d="M12 20.5H4.5V4.5a1.5 1.5 0 0 1 1.5-1.5h7a1.5 1.5 0 0 1 1.5 1.5V11"/><path d="M10.5 12h.01"/><path d="M18.5 14.5v6M15.5 17.5h6"/>',
	"arrow-down-floor": '<path d="M12 3v12"/><path d="m7 10 5 5 5-5"/><path d="M4 20.5h16"/>',
	"star": '<path d="m12 3.5 2.6 5.3 5.9.9-4.3 4.1 1 5.8L12 16.9l-5.2 2.7 1-5.8-4.3-4.1 5.9-.9z"/>',
	"replace": '<path d="M4 9a8 8 0 0 1 14-3.5L20 7.5"/><path d="M20 3.5v4h-4"/><path d="M20 15a8 8 0 0 1-14 3.5L4 16.5"/><path d="M4 20.5v-4h4"/>',
	"eyedropper": '<path d="m14.5 5.5 4 4L9 19H5v-4z"/><path d="m12.5 7.5 4-4a1.8 1.8 0 0 1 2.5 2.5l-4 4"/>',
}

static var _cache := {}


## Icon names available.
static func names() -> Array:
	return _P.keys()


static func has(icon_name: String) -> bool:
	return _P.has(icon_name)


## Raw SVG source for an icon (stroke colour baked in).
static func svg(icon_name: String, color := Color("#eceef2"), stroke := 1.5) -> String:
	var body: String = _P.get(icon_name, _P["x"])
	var hex := "#" + color.to_html(false)
	body = body.replace("currentColor", hex)
	return ('<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="%s" stroke-opacity="%.3f" stroke-width="%.2f" stroke-linecap="square" stroke-linejoin="miter">%s</svg>'
		% [hex, color.a, stroke, body])


## Texture for an icon at `size` px, tinted `color`. Cached per (name, size, colour).
static func tex(icon_name: String, size := 20, color := Color("#eceef2")) -> Texture2D:
	var key := "%s|%d|%s" % [icon_name, size, color.to_html(true)]
	if _cache.has(key):
		return _cache[key]
	var img := Image.new()
	# keep the stroke ~1.5 px at small sizes, a touch heavier visually at larger ones
	var err := img.load_svg_from_string(svg(icon_name, color), float(size) / 24.0)
	if err != OK:
		img = Image.create(size, size, false, Image.FORMAT_RGBA8)
	else:
		_pixelate(img, color)
	var t := ImageTexture.create_from_image(img)
	_cache[key] = t
	return t


## Pixel-crisp: every pixel is either fully on (the icon colour) or off, like a Workbench icon.
static func _pixelate(img: Image, color: Color) -> void:
	img.convert(Image.FORMAT_RGBA8)
	var full := Color(color, color.a)
	for y in img.get_height():
		for x in img.get_width():
			var a := img.get_pixel(x, y).a
			img.set_pixel(x, y, full if a >= 0.3 * color.a else Color(0, 0, 0, 0))


## The app logo: a pink rounded tile with a white room-plan mark.
static func logo(size := 28) -> Texture2D:
	return Brand.logo(size)
