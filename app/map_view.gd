## How the Open-area map is looked at: the only place that converts between game metres, the
## north-up map plane and the screen. Heading, pitch and roof shift come from the map manifest
## (tools/airport-map pyramid/grid.rs writes them), so the picker and the tiles cannot disagree.
##
## Map plane: game metres with y flipped, so north is up. The view turns the plane by the heading,
## squashes it by the pitch, then scales by zoom (screen px per metre) and offsets by origin.
## A roof h metres up is drawn at its footprint + roof_shift * h, which the view shows straight up;
## ground_at() undoes that shift with the pick tiles.
class_name MapView
extends RefCounted

const LEONIDA := Rect2(-10240, -8704, 13824, 18944)   # game metres; position = (west, south)
const MAX_ZOOM := 4.0                                  # screen px per metre (2x the finest tiles)
## Below this zoom a roof's shift is under a pixel, so picks take the plane point.
const PICK_SHIFT_MIN_ZOOM := 0.5

var heading_deg := -23.0
var pitch_scale := 0.68
var roof_shift := Vector2(0.4213, 0.9925)
var zoom := 0.05
var origin := Vector2.ZERO        # projected plane point at the screen's top-left
var _p := Transform2D.IDENTITY
var _inv := Transform2D.IDENTITY


func _init(manifest: Dictionary = {}) -> void:
	heading_deg = float(manifest.get("heading_deg", heading_deg))
	pitch_scale = float(manifest.get("pitch_scale", pitch_scale))
	var rs: Array = manifest.get("roof_shift", [roof_shift.x, roof_shift.y])
	roof_shift = Vector2(float(rs[0]), float(rs[1]))
	var a := deg_to_rad(heading_deg)
	_p = Transform2D(Vector2(cos(a), sin(a) * pitch_scale), Vector2(-sin(a), cos(a) * pitch_scale), Vector2.ZERO)
	_inv = _p.affine_inverse()


static func plane(game: Vector2) -> Vector2:
	return Vector2(game.x, -game.y)


## A game-metre rectangle as a map-plane rectangle.
static func plane_rect(r: Rect2) -> Rect2:
	return Rect2(Vector2(r.position.x, -r.end.y), r.size)


func plane_to_screen(p: Vector2) -> Vector2:
	return (_p * p - origin) * zoom


func to_screen(game: Vector2) -> Vector2:
	return plane_to_screen(plane(game))


func to_game(screen: Vector2) -> Vector2:
	var p := _inv * (screen / zoom + origin)
	return Vector2(p.x, -p.y)


## Canvas transform that draws map-plane coordinates where to_screen puts them.
func canvas() -> Transform2D:
	return Transform2D(_p.x * zoom, _p.y * zoom, -origin * zoom)


func fit_zoom(view: Vector2) -> float:
	var r: Rect2 = _p * plane_rect(LEONIDA)
	return minf(view.x / r.size.x, view.y / r.size.y) if view.x >= 1.0 and view.y >= 1.0 else 0.05


func clamp_zoom(z: float, view: Vector2) -> float:
	return clampf(z, fit_zoom(view) * 0.8, MAX_ZOOM)


func center_on(game: Vector2, view: Vector2) -> void:
	origin = _p * plane(game) - view * 0.5 / zoom


## Centre on a game point at an absolute zoom (screen px per metre).
func show_at(game: Vector2, z: float, viewport_size: Vector2) -> void:
	zoom = clamp_zoom(z, viewport_size)
	center_on(game, viewport_size)


## Change zoom keeping the game point under a screen point still.
func zoom_about(screen: Vector2, z: float, view: Vector2) -> void:
	var keep := to_game(screen)
	zoom = clamp_zoom(z, view)
	origin = _p * plane(keep) - screen / zoom


func pan(screen_delta: Vector2) -> void:
	origin -= screen_delta / zoom


## Screen px per metre along the screen's x axis (for the scale bar).
func px_per_metre_x() -> float:
	return zoom / _inv.x.length()


## Game box covering the screen, grown by a few pixels.
func visible_game_rect(view: Vector2) -> Rect2:
	var r := Rect2(to_game(Vector2.ZERO), Vector2.ZERO)
	for s in [Vector2(view.x, 0), Vector2(0, view.y), view]:
		r = r.expand(to_game(s))
	return r.grow(8.0 / maxf(zoom, 1e-4))


## The ground under what is drawn at a screen point: a roof resolves to its footprint.
func ground_at(screen: Vector2, tiles: MapTiles) -> Vector2:
	var game := to_game(screen)
	if zoom < PICK_SHIFT_MIN_ZOOM:
		return game
	var hit := tiles.pick(game)
	return game if hit.is_empty() else game - roof_shift * float(hit.height)
