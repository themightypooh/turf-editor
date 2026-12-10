## Shared by the island window checks: from the first frame after the island
## map window opens, the view must already be on the start spot (never the
## zoomed-out island) and the loading cover must stay up for as long as
## anything is still loading. Then the spot must settle, for a full second
## of frames (the window's viewport reaches its real size a few frames after
## it opens, and the wanted set only stabilises after that), and the cover
## must lift. Returns "" on success, else what went wrong.
extends RefCounted


static func settled(map) -> bool:
	var r: Array = map._stream.residency()
	return r[0] == r[1] and r[2] == r[3] and r[4] == r[5] and map._stream._jobs.is_empty()


static func watch(tree: SceneTree, map, settle_ms: int) -> String:
	var start := Time.get_ticks_msec()
	var stable := 0
	var lifted := false
	var spot := Vector2(map.START_CENTER.x - map._origin.x, map._origin.y - map.START_CENTER.y)
	while Time.get_ticks_msec() - start < settle_ms:
		if map._zoom < map.START_ZOOM * 0.99 or map._center.distance_to(spot) > 1.0:
			return "map did not open on the start spot (zoom %.3f)" % map._zoom
		if map._stream.loading() and not map.is_loading():
			return "map visible while still loading"
		lifted = not map.is_loading()
		stable = stable + 1 if settled(map) and lifted else 0
		if stable >= 30:
			return ""
		await tree.process_frame
	if not settled(map):
		return "the start spot did not finish streaming in %d ms (residency %s, jobs %d)" % [
			settle_ms, str(map._stream.residency()), map._stream._jobs.size()]
	return "the loading cover did not lift"
