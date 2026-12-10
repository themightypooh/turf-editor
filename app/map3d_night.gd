## Illuminates the procedural scene at light and sign positions from the game.
## The same light pool follows the camera, with no shadow maps per fixture.
extends Node3D

const MAX_LIGHTS := 132
const LIGHTS_PER_BLOCK := 5
const TILE_METRES := 256.0
const NEON_SHADER := """
shader_type spatial;
render_mode unshaded, shadows_disabled, cull_disabled;
void fragment() {
	ALBEDO = COLOR.rgb;
	EMISSION = COLOR.rgb * 2.3;
}
"""

var _lights: Array[OmniLight3D] = []
var _tiles: Dictionary = {}
var _corner := Vector2.ZERO
var _center := Vector2.INF
var _zoom := 0.0
var _night := 0.0
var _strips: MeshInstance3D
var _neon_style: ShaderMaterial


func setup(path: String, corner: Vector2) -> void:
	_corner = corner
	if FileAccess.file_exists(path):
		var data = JSON.parse_string(FileAccess.get_file_as_string(path))
		if data is Dictionary and int(data.get("version", 0)) == 1:
			_tiles = data.tiles
	if _tiles.is_empty():
		return
	_neon_style = ShaderMaterial.new()
	var shader := Shader.new()
	shader.code = NEON_SHADER
	_neon_style.shader = shader
	_strips = MeshInstance3D.new()
	_strips.material_override = _neon_style
	_strips.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_strips)


func set_amount(amount: float) -> void:
	var was_dark := _night > 0.025
	_night = amount
	visible = amount > 0.025
	if visible != was_dark:
		_center = Vector2.INF
	if not visible:
		return
	for lamp in _lights:
		if lamp.visible:
			lamp.light_energy = float(lamp.get_meta("base_energy")) * amount


func update_view(center: Vector2, zoom: float, size: Vector2) -> void:
	if not visible or _tiles.is_empty():
		return
	if center.distance_squared_to(_center) < 28.0 * 28.0 and absf(zoom - _zoom) <= zoom * 0.09:
		return
	_center = center
	_zoom = zoom
	var half_width := size.x / (2.0 * zoom)
	if zoom < 0.7:
		_hide_from(0)
		_strips.visible = false
		return
	var radius := minf(half_width * 1.16, 1100.0)
	var lo := Vector2i(((center - _corner - Vector2.ONE * radius) / TILE_METRES).floor())
	var hi := Vector2i(((center - _corner + Vector2.ONE * radius) / TILE_METRES).floor())
	var nearby: Array = []
	for y in range(lo.y, hi.y + 1):
		for x in range(lo.x, hi.x + 1):
			var key := "%d_%d" % [x,y]
			var tile_corner := _corner + Vector2(x,y) * TILE_METRES
			for row: Array in _tiles.get(key, []):
				var point := tile_corner + Vector2(float(row[0]), float(row[2]))
				var distance := point.distance_squared_to(center)
				if distance < radius * radius:
					# Architectural emitters stay eligible across the whole
					# visible district, even in a streetlight-dense block.
					var saturation := maxf(row[3], maxf(row[4], row[5])) - minf(row[3], minf(row[4], row[5]))
					var weight := 1.0 - 0.37 * (saturation / 255.0)
					var cool: bool = row[5] > row[3] + 45 or row[4] > row[3] + 45
					var pink: bool = row[3] > row[4] + 72 and row[5] > row[4] + 32
					if cool or pink:
						weight *= 0.55
					var score := (distance + 7000.0) * weight / (0.8 + float(row[7]) * 0.35)
					if float(row[8]) > 0.0:
						score *= 0.23
					nearby.append([score, point, row])
	nearby.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var spread: Dictionary = {}
	var selected: Array = []
	for light: Array in nearby:
		var point: Vector2 = light[1]
		var block := Vector2i((point / 58.0).floor())
		var used := int(spread.get(block, 0))
		if used >= LIGHTS_PER_BLOCK:
			continue
		spread[block] = used + 1
		selected.append(light)
		if selected.size() >= MAX_LIGHTS:
			break
	var count := selected.size()
	var neon := SurfaceTool.new()
	neon.begin(Mesh.PRIMITIVE_TRIANGLES)
	var strips := 0
	for i in count:
		var point: Vector2 = selected[i][1]
		var row: Array = selected[i][2]
		var world := Vector3(point.x, float(row[1]), point.y)
		var colour := Color8(int(row[3]), int(row[4]), int(row[5]))
		var lamp := _light_at(i)
		lamp.position = world
		lamp.light_color = colour
		lamp.omni_range = minf(float(row[6]) * 1.42, 38.0)
		lamp.omni_attenuation = 1.74
		var energy := float(row[7]) * 2.65
		lamp.light_energy = energy * _night
		lamp.set_meta("base_energy", energy)
		lamp.visible = true
		var length := float(row[8])
		if length > 0.0:
			var axis := Vector3(cos(float(row[9])), 0.0, -sin(float(row[9])))
			_strip(neon, world, axis * length * 0.5, colour.srgb_to_linear())
			strips += 1
	_hide_from(count)
	_strips.visible = strips > 0
	if strips > 0:
		_strips.mesh = neon.commit()


func _light_at(index: int) -> OmniLight3D:
	if index == _lights.size():
		var lamp := OmniLight3D.new()
		lamp.light_specular = 0.28
		add_child(lamp)
		_lights.append(lamp)
	return _lights[index]


func _hide_from(index: int) -> void:
	for i in range(index, _lights.size()):
		_lights[i].visible = false


static func _strip(mesh: SurfaceTool, center: Vector3, along: Vector3, colour: Color) -> void:
	var side := along.normalized().cross(Vector3.UP) * 0.065
	var up := Vector3.UP * 0.11
	# A narrow double-sided light bar at the sign's measured origin.
	var quad := [center - along - up, center + along - up, center + along + up, center - along + up]
	for i in [0, 1, 2, 0, 2, 3]:
		mesh.set_color(colour)
		mesh.add_vertex(quad[i] + side)
