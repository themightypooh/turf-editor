## Streams the tiled Leonida map (res://map, built by tools/airport-map --map-build).
## Tiles are WebP files named .tile so Godot neither imports nor duplicates them; the export
## packs them through the preset's include filter. Decoding runs on WorkerThreadPool threads;
## the main thread only uploads finished images, a few per frame, and evicts least recently
## used textures. Pick tiles (height above base + placement id per pixel) resolve clicks.
class_name MapTiles
extends RefCounted

const ROOT := "res://map"
const MAX_TEXTURES := 220
const UPLOAD_BUDGET_USEC := 2500
const MAX_PICK_TILES := 24

var ok := false
var manifest := {}
var zmax := 7
var tile_px := 512
var bounds := Rect2()          # game metres: position = (west, south)
var ocean := Color("1b4f67")
var _present: Array = []       # per level: Dictionary "x_y" -> true
var _tex := {}                 # "z/x_y" -> [Texture2D, last_used_frame]
var _pending := {}             # "z/x_y" -> WorkerThreadPool task id
var _ready: Array = []         # [key, Image] filled by workers
var _lock := Mutex.new()
var _picks := {}               # "x_y" -> [Dictionary, last_used]
var _frame := 0
## Load latency samples in microseconds (request -> texture ready), for the perf test.
var latencies: PackedInt64Array = []
var _requested_at := {}


func _init() -> void:
	var text := FileAccess.get_file_as_string(ROOT.path_join("manifest.json"))
	var m = JSON.parse_string(text) if text != "" else null
	if typeof(m) != TYPE_DICTIONARY:
		return
	manifest = m
	zmax = int(m.get("zmax", 7))
	tile_px = int(m.get("tile_px", 512))
	var b: Array = m.get("bounds", [])
	if b.size() == 4:
		bounds = Rect2(float(b[0]), float(b[1]), float(b[2]) - float(b[0]), float(b[3]) - float(b[1]))
	var o: Array = m.get("ocean_rgb", [27, 79, 103])
	ocean = Color8(int(o[0]), int(o[1]), int(o[2]))
	_present.resize(zmax + 1)
	for i in zmax + 1:
		_present[i] = {}
	for level in m.get("levels", []):
		var z := int(level.get("z", -1))
		if z < 0 or z > zmax:
			continue
		for t in level.get("tiles", []):
			_present[z]["%d_%d" % [int(t[0]), int(t[1])]] = true
	ok = bounds.has_area() and (not _present[0].is_empty() or not _present[zmax].is_empty())


## Archive size and timestamp are shared by the renderer and AreaIndex.
func build_differs(index: Dictionary) -> bool:
	var built: Dictionary = manifest.get("game_build", {})
	if built.is_empty() or index.is_empty():
		return false
	return (int(built.get("levels_size", -1)) != int(index.get("levels_size", -1))
		or int(built.get("levels_mtime", -1)) != int(index.get("levels_mtime", -1)))


## Keep the coarsest tiles ready before the first draw, including on a cold launch.
func prime_overview() -> void:
	if not ok:
		return
	for tile in _present[0]:
		var key := "0/" + str(tile)
		if _tex.has(key):
			continue
		var image := _load_image(key)
		if image != null:
			_tex[key] = [ImageTexture.create_from_image(image), _frame]


func tile_metres(z: int) -> float:
	return 0.5 * float(1 << (zmax - z)) * tile_px


func metres_per_px(z: int) -> float:
	return 0.5 * float(1 << (zmax - z))


## Sharpest level whose pixels are no smaller than half a screen pixel.
func level_for(metres_per_screen_px: float) -> int:
	var ratio := maxf(metres_per_screen_px, 0.5) / 0.5
	return clampi(zmax - int(floor(log(ratio) / log(2.0))), 0, zmax)


## Game-metre rectangle of a tile (position = south-west corner).
func tile_rect(z: int, x: int, y: int) -> Rect2:
	var m := tile_metres(z)
	var west := bounds.position.x + x * m
	var north := bounds.end.y - y * m
	return Rect2(west, north - m, m, m)


func has_tile(z: int, x: int, y: int) -> bool:
	return z >= 0 and z <= zmax and _present[z].has("%d_%d" % [x, y])


## Tiles of level z touching a game-metre rectangle.
func tiles_in(z: int, r: Rect2) -> Array:
	var m := tile_metres(z)
	var x0 := maxi(0, int(floor((r.position.x - bounds.position.x) / m)))
	var x1 := int(floor((r.end.x - bounds.position.x) / m))
	var y0 := maxi(0, int(floor((bounds.end.y - r.end.y) / m)))
	var y1 := int(floor((bounds.end.y - r.position.y) / m))
	var cols := int(ceil(bounds.size.x / m))
	var rows := int(ceil(bounds.size.y / m))
	var out := []
	for y in range(y0, mini(y1, rows - 1) + 1):
		for x in range(x0, mini(x1, cols - 1) + 1):
			out.append(Vector2i(x, y))
	return out


func texture(z: int, x: int, y: int) -> Texture2D:
	var key := "%d/%d_%d" % [z, x, y]
	var hit = _tex.get(key)
	if hit == null:
		return null
	hit[1] = _frame
	return hit[0]


func request(z: int, x: int, y: int, high := false) -> void:
	if not has_tile(z, x, y):
		return
	var key := "%d/%d_%d" % [z, x, y]
	if _tex.has(key) or _pending.has(key):
		return
	_requested_at[key] = Time.get_ticks_usec()
	_pending[key] = WorkerThreadPool.add_task(_decode.bind(key), high, "map tile")


func _load_image(key: String) -> Image:
	var bytes := FileAccess.get_file_as_bytes(ROOT.path_join("t").path_join(key + ".tile"))
	var img := Image.new()
	return img if not bytes.is_empty() and img.load_webp_from_buffer(bytes) == OK else null


func _decode(key: String) -> void:
	var img := _load_image(key)
	_lock.lock()
	_ready.append([key, img])
	_lock.unlock()


## Upload decoded tiles within a small time budget. Returns true when something new can be drawn.
func poll() -> bool:
	_frame += 1
	_lock.lock()
	var batch := _ready
	_ready = []
	_lock.unlock()
	var changed := false
	var t0 := Time.get_ticks_usec()
	var leftover := []
	for item in batch:
		if Time.get_ticks_usec() - t0 > UPLOAD_BUDGET_USEC:
			leftover.append(item)
			continue
		var key: String = item[0]
		var task = _pending.get(key)
		if task != null:
			WorkerThreadPool.wait_for_task_completion(task)
			_pending.erase(key)
		if item[1] != null:
			_tex[key] = [ImageTexture.create_from_image(item[1]), _frame]
			changed = true
			if _requested_at.has(key):
				latencies.append(Time.get_ticks_usec() - int(_requested_at[key]))
		_requested_at.erase(key)
	if not leftover.is_empty():
		_lock.lock()
		_ready = leftover + _ready
		_lock.unlock()
	if _tex.size() > MAX_TEXTURES:
		_evict()
	return changed


func busy() -> bool:
	return not _pending.is_empty()


func _evict() -> void:
	var keys := _tex.keys()
	keys.sort_custom(func(a, b): return int(_tex[a][1]) < int(_tex[b][1]))
	var drop := _tex.size() - MAX_TEXTURES * 3 / 4
	for i in drop:
		var k: String = keys[i]
		## Keep the island-wide levels resident: they are the fallback under everything.
		if k.begins_with("0/") or k.begins_with("1/") or k.begins_with("2/"):
			continue
		if int(_tex[k][1]) >= _frame - 1:
			continue
		_tex.erase(k)


## Drain workers before the owner goes away.
func shutdown() -> void:
	for key in _pending:
		WorkerThreadPool.wait_for_task_completion(_pending[key])
	_pending.clear()


## ------------------------------------------------------------------ picking
## Height above its base (metres) and placement id at a map-plane game point, from the
## full-resolution pick tile. {} where no pick data exists (open ocean).
func pick(game: Vector2) -> Dictionary:
	if not ok:
		return {}
	var m := tile_metres(zmax)
	var fx := (game.x - bounds.position.x) / m
	var fy := (bounds.end.y - game.y) / m
	var tx := int(floor(fx))
	var ty := int(floor(fy))
	var key := "%d_%d" % [tx, ty]
	var tile = _picks.get(key)
	if tile == null:
		tile = [_read_pick(key), _frame]
		_picks[key] = tile
		if _picks.size() > MAX_PICK_TILES:
			var oldest := ""
			for k in _picks:
				if oldest == "" or int(_picks[k][1]) < int(_picks[oldest][1]):
					oldest = k
			_picks.erase(oldest)
	tile[1] = _frame
	var data: Dictionary = tile[0]
	if data.is_empty():
		return {}
	var w := int(data.w)
	var h := int(data.h)
	var px := clampi(int((fx - tx) * w), 0, w - 1)
	var py := clampi(int((fy - ty) * h), 0, h - 1)
	var i := py * w + px
	var raw: PackedByteArray = data.raw
	var height := raw.decode_u16(int(data.h_at) + i * 2) / 100.0
	var index := raw.decode_u16(int(data.i_at) + i * 2)
	var palette: PackedInt64Array = data.palette
	return {"height": height, "id": int(palette[index]) if index < palette.size() else 0}


func _read_pick(key: String) -> Dictionary:
	var bytes := FileAccess.get_file_as_bytes(ROOT.path_join("p").path_join(key + ".tpk"))
	if bytes.size() < 8 or bytes.slice(0, 4).get_string_from_ascii() != "TPK1":
		return {}
	var size := bytes.decode_u32(4)
	var raw := bytes.slice(8).decompress(size, FileAccess.COMPRESSION_ZSTD)
	if raw.size() != size:
		return {}
	var w := raw.decode_u16(0)
	var h := raw.decode_u16(2)
	var n := raw.decode_u32(4)
	var palette := PackedInt64Array()
	for i in n:
		palette.append(raw.decode_u32(8 + i * 4))
	var h_at := 8 + n * 4
	return {"w": w, "h": h, "palette": palette, "raw": raw, "h_at": h_at, "i_at": h_at + w * h * 2}
