## Live link to the running game, so you edit beside it instead of restarting it.
##
## Talks to ViceHook's console (the script hook every supported host loads from its mods folder):
## a batch of console lines goes into ViceConsole.run, ViceHook runs it on the next change, and every
## command and its result lands in ViceConsole.log. This is src\run\vconsole.py in GDScript, but it
## never blocks: one batch is in flight at a time, the log is polled from _process.
##
## On top of that it mirrors the open building into the game (LiveLink.follow): each edit respawns,
## moves or hides only the pieces that changed. Hidden pieces are kept and reused (the console can't
## delete), so editing for an hour does not pile up objects.
##
## What needs a game restart (and what doesn't) is spelled out in docs\LIVE-EDITING.md.
class_name LiveLink
extends Node

signal state_changed               # state / text changed
signal player_moved                # player / heading updated
signal sync_done(text: String, kind: String)

static var inst: LiveLink
static var dir_override := ""      # tests: talk to this folder only

const SETTINGS := "user://live.json"
const PING_EVERY := 2.5            # s between "where is the player" checks
const SCAN_EVERY := 4.0            # s between looks for the mods folder / a new game run
const POLL_EVERY := 0.06
const PING_TIMEOUT := 5.0
const BATCH_TIMEOUT := 45.0
const CHUNK := 16                  # spawns per batch
const SYNC_DELAY := 0.25           # s after the last edit before it goes to the game
const HIDE_AT := "0 0 -200"

## off: no ViceHook in any mods folder; waiting: ViceHook is there, the game doesn't answer; live
var state := "off"
var text := "Looking for the game..."
var mods_dir := ""
var player := Vector3.ZERO
var heading := 0.0
var have_player := false
var enabled := true                # the user can pause live sync

var _n := 0
var _queue: Array = []             # [{cmds, cb, timeout, ping}]
var _cur := {}                     # the batch in flight
var _poll := 0.0
var _ping := 0.0
var _scan := 0.0
var _session := ""                 # ViceHook.log's first line: a new game run means new $refs

# mirror of the followed building
var _doc: RoomDoc
var _ents := {}                    # slot -> {ref, key, pos: Vector3, h, door}
var _pool := {}                    # key -> [refs]: hidden pieces to reuse
var _missing := {}                 # key -> model: not in this game run (needs Build & install + restart)
var _want := false
var _want_t := 0.0
var _syncing := false
var _sync_cbs: Array = []


func _enter_tree() -> void:
	inst = self


func _exit_tree() -> void:
	if inst == self:
		inst = null


func _ready() -> void:
	_n = int(Time.get_unix_time_from_system()) % 1000000 * 10
	var s = RoomDoc.read_json(SETTINGS, {})
	if typeof(s) == TYPE_DICTIONARY:
		enabled = bool(s.get("enabled", true))
	_find_game()


func is_live() -> bool:
	return state == "live"


func set_enabled(on: bool) -> void:
	enabled = on
	RoomDoc.write_json(SETTINGS, {"enabled": on, "mods_dir": mods_dir})
	if on:
		request_sync()
	_set_state(state, text)


# ------------------------------------------------------------------ finding the game
## Mods folders that have ViceHook (the console), newest log first.
static func console_dirs() -> Array[String]:
	var cands: Array[String] = []
	if dir_override != "":
		return [dir_override] as Array[String]
	var s = RoomDoc.read_json(SETTINGS, {})
	if typeof(s) == TYPE_DICTIONARY and str(s.get("mods_dir", "")) != "":
		cands.append(str(s.mods_dir))
	cands.append_array(host_mods_dirs())
	var out: Array[String] = []
	var seen := {}
	for c in cands:
		var k := c.replace("\\", "/").trim_suffix("/").to_lower()
		if seen.has(k) or not FileAccess.file_exists(c.path_join("ViceHook.dll")):
			continue
		seen[k] = true
		out.append(c)
	out.sort_custom(func(a: String, b: String) -> bool: return _age(a) > _age(b))
	return out


## Mods folders of the hosts this machine has (Darner, LARP, Victory/MiniVI, MiniXS/MiniVI downloads),
## whether or not ViceHook is in them yet; console_dirs keeps only the ones that have it.
static func host_mods_dirs() -> Array[String]:
	var out: Array[String] = []
	var local_app := OS.get_environment("LOCALAPPDATA")
	if local_app != "":
		for host in ["darner", "larp", "victory"]:
			if DirAccess.dir_exists_absolute(local_app.path_join(host)):
				out.append(local_app.path_join(host).path_join("mods"))
	for env in ["DARNER_HOME", "VICTORY_HOME"]:
		var home := OS.get_environment(env)
		if home != "":
			out.append(home.path_join("mods"))
	var profile := OS.get_environment("USERPROFILE")
	if profile != "":
		var dl := profile.path_join("Downloads")
		var d := DirAccess.open(dl)
		if d != null:
			for sub in d.get_directories():
				var low := sub.to_lower()
				if low.begins_with("minivi-") or low.begins_with("minixs-") or low.begins_with("larp-"):
					out.append(dl.path_join(sub).path_join("mods"))
	return out


static func _age(dir: String) -> int:
	var t := 0
	for f in ["ViceHook.log", "ViceConsole.log"]:
		var p := dir.path_join(f)
		if FileAccess.file_exists(p):
			t = maxi(t, FileAccess.get_modified_time(p))
	return t


func _find_game() -> void:
	var dirs := console_dirs()
	if dirs.is_empty():
		mods_dir = ""
		_set_state("off", "No ViceHook found. Put ViceHook.dll in your game's mods folder, then start the game.")
		return
	if dirs[0] != mods_dir:
		mods_dir = dirs[0]
		_session = ""
	var first := _first_line(mods_dir.path_join("ViceHook.log"))
	if first != _session:
		if _session != "":
			_forget_game("The game was restarted: the building goes back in.")
		_session = first
	if state == "off":
		_set_state("waiting", "Start the game. The editor connects by itself.")


static func _first_line(p: String) -> String:
	var f := FileAccess.open(p, FileAccess.READ)
	if f == null:
		return ""
	return f.get_line()


## The game's console session ended: every $ref is gone.
func _forget_game(why := "") -> void:
	_ents.clear()
	_pool.clear()
	_missing.clear()
	have_player = false
	if _doc != null:
		_want = true
	if why != "":
		sync_done.emit(why, "")


# ------------------------------------------------------------------ batches
## Queue console lines as one batch. cb(entries) gets [{cmd, out: [lines], ref}] or null (no answer).
func run(cmds: Array, cb: Callable = Callable(), timeout := BATCH_TIMEOUT) -> void:
	_queue.append({"cmds": cmds, "cb": cb, "timeout": timeout, "ping": false})


func busy() -> bool:
	return not _cur.is_empty() or not _queue.is_empty()


func _process(dt: float) -> void:
	_scan -= dt
	if _scan <= 0.0:
		_scan = SCAN_EVERY
		_find_game()
	if mods_dir == "":
		return
	if not _cur.is_empty():
		_poll -= dt
		if _poll <= 0.0:
			_poll = POLL_EVERY
			_check()
		return
	if not _queue.is_empty():
		_send(_queue.pop_front())
		return
	if _want and enabled and is_live():
		_want_t -= dt
		if _want_t <= 0.0 and not _syncing:
			_want = false
			_sync()
			return
	_ping -= dt
	if _ping <= 0.0:
		_ping = PING_EVERY
		_send({"cmds": ["GET_ENTITY_COORDS me false", "GET_ENTITY_HEADING me"], "cb": _on_ping,
				"timeout": PING_TIMEOUT, "ping": true})


func _send(b: Dictionary) -> void:
	_n += 1
	var tag := "# vc %d" % _n
	var run_p := mods_dir.path_join("ViceConsole.run")
	var log_p := mods_dir.path_join("ViceConsole.log")
	var lines: Array = [tag]
	lines.append_array(b.cmds)
	lines.append("# vc end %d" % _n)
	var tmp := run_p + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		_done(b, null)
		return
	f.store_string("\r\n".join(PackedStringArray(lines)) + "\r\n")
	f.close()
	if DirAccess.rename_absolute(tmp, run_p) != OK:
		DirAccess.remove_absolute(run_p)
		if DirAccess.rename_absolute(tmp, run_p) != OK:
			_done(b, null)
			return
	b["tag"] = tag
	b["end"] = "> # vc end %d" % _n
	b["start"] = _size(log_p)
	b["t0"] = Time.get_ticks_msec()
	_cur = b
	_poll = POLL_EVERY


static func _size(p: String) -> int:
	var f := FileAccess.open(p, FileAccess.READ)
	return 0 if f == null else f.get_length()


func _check() -> void:
	var b := _cur
	var f := FileAccess.open(mods_dir.path_join("ViceConsole.log"), FileAccess.READ)
	var txt := ""
	if f != null:
		var n := f.get_length()
		if n < int(b.start):
			b.start = 0             # the log was started again (new game run)
		f.seek(int(b.start))
		txt = f.get_buffer(n - int(b.start)).get_string_from_utf8()
	if txt.contains(b.end):
		_cur = {}
		# a spawn batch left in the run file would spawn again when the game next starts
		if (b.cmds as Array).any(func(c): return str(c).begins_with("spawn")):
			_defuse()
		_done(b, parse(txt, b.tag))
		return
	if Time.get_ticks_msec() - int(b.t0) > float(b.timeout) * 1000.0:
		_cur = {}
		_defuse()                    # a batch nobody ran must not fire later (next game start)
		_done(b, null)


func _defuse() -> void:
	var rf := FileAccess.open(mods_dir.path_join("ViceConsole.run"), FileAccess.WRITE)
	if rf:
		rf.store_string("# idle\r\n")


func _done(b: Dictionary, entries: Variant) -> void:
	if entries == null:
		if is_live():
			_set_state("waiting", "The game stopped answering (loading, paused, or closed).")
	elif not is_live():
		_set_state("live", "Connected to the game.")
	var cb: Callable = b.cb
	if cb.is_valid():
		cb.call(entries)


## Log text after a batch was sent -> one entry per command of the batch tagged `tag`.
static func parse(txt: String, tag: String) -> Array:
	var stamp := RegEx.create_from_string("^\\[[^\\]]*\\] ")
	var refre := RegEx.create_from_string("^(\\$\\d+) = ")
	var lines := []
	for l in txt.split("\n"):
		lines.append(stamp.sub(l.strip_edges(false, true), ""))
	var at := -1
	for i in lines.size():
		if str(lines[i]).strip_edges() == "> " + tag:
			at = i
	if at < 0:
		return []
	var out := []
	var cur = null
	for i in range(at + 1, lines.size()):
		var l: String = lines[i]
		if l.begins_with("> # vc end"):
			break
		if l.begins_with("> "):
			cur = {"cmd": l.substr(2), "out": [], "ref": null}
			if not l.begins_with("> #"):
				out.append(cur)
		elif cur != null:
			cur.out.append(l)
			var m := refre.search(l)
			if m:
				cur.ref = m.get_string(1)
	return out


static func vec_of(e: Dictionary) -> Variant:
	var re := RegEx.create_from_string("\\(([-\\d.]+), ([-\\d.]+), ([-\\d.]+)\\)")
	for l in e.out:
		var m := re.search(l)
		if m:
			return Vector3(m.get_string(1).to_float(), m.get_string(2).to_float(), m.get_string(3).to_float())
	return null


static func value_of(e: Dictionary) -> String:
	var re := RegEx.create_from_string("^\\$\\d+ = (.*)$")
	for l in e.out:
		var m := re.search(l)
		if m:
			return m.get_string(1)
	return ""


func _on_ping(entries: Variant) -> void:
	if entries == null or entries.size() < 2:
		return
	var p = vec_of(entries[0])
	if p == null:
		return
	player = p
	heading = value_of(entries[1]).to_float()
	have_player = true
	player_moved.emit()


func _set_state(s: String, t: String) -> void:
	if s == state and t == text:
		return
	state = s
	text = t
	if s == "live" and _doc != null and _ents.is_empty():
		_want = true
	state_changed.emit()


# ------------------------------------------------------------------ the followed building
## Mirror this room in the game while it's open (buildings and sky rooms; game interiors need a reload).
func follow(doc: RoomDoc) -> void:
	if _doc == doc:
		return
	if _doc != null and doc != null and _doc.work == doc.work:
		_doc = doc                   # the same room opened again (after a reshape): keep its pieces
		request_sync()
		return
	unfollow()
	_doc = doc
	if doc != null and doc.kind in ["building", "sky"]:
		request_sync()


## Stop mirroring: the pieces are hidden (and kept for reuse).
func unfollow() -> void:
	if _ents.is_empty():
		_doc = null
		return
	var cmds := []
	for slot in _ents.keys():
		cmds.append_array(_hide_cmds(_ents[slot]))
	_ents.clear()
	_doc = null
	if is_live() and not cmds.is_empty():
		run(cmds)


func following() -> RoomDoc:
	return _doc


func request_sync(cb: Callable = Callable()) -> void:
	if _doc == null or not (_doc.kind in ["building", "sky"]):
		return
	_want = true
	_want_t = SYNC_DELAY
	if cb.is_valid():
		_sync_cbs.append(cb)


## Number of pieces in the game for the followed room.
func live_count() -> int:
	return _ents.size()


func missing_models() -> Array:
	return _missing.values()


func _hide_cmds(e: Dictionary) -> Array:
	var key: String = e.key
	if not _pool.has(key):
		_pool[key] = []
	_pool[key].append(e.ref)
	return ["FREEZE_ENTITY_POSITION %s true" % e.ref,
			"SET_ENTITY_COORDS %s %s false false false false -1.0" % [e.ref, HIDE_AT],
			"SET_ENTITY_VISIBLE %s false false" % e.ref]


func _place_cmds(ref: String, w: Dictionary, show: bool) -> Array:
	var c := []
	if show:
		c.append("SET_ENTITY_VISIBLE %s true false" % ref)
	c.append("FREEZE_ENTITY_POSITION %s true" % ref)
	c.append("SET_ENTITY_COORDS %s %.3f %.3f %.3f false false false false -1.0" % [ref, w.pos.x, w.pos.y, w.pos.z])
	if w.get("rot", []).is_empty():
		c.append("SET_ENTITY_HEADING %s %.2f" % [ref, w.h])
	else:   # tilted piece: full rotation, radians, order 2 (pitch roll yaw)
		var r: Array = w.rot
		c.append("SET_ENTITY_ROTATION %s %.6f %.6f %.6f 2 false" % [ref, deg_to_rad(r[0]), deg_to_rad(r[1]), deg_to_rad(r[2])])
	if w.door:
		c.append("FREEZE_ENTITY_POSITION %s false" % ref)
	return c


## What the game should show: slot -> {key, model, pos, h, rot, door}. rot is [pitch, roll, yaw] degrees
## for tilted pieces, [] for pieces a heading places. Empty when the room has no spot yet.
func wanted() -> Dictionary:
	var out := {}
	if _doc == null:
		return out
	var d: Dictionary = RoomBuild.spawns_doc(_doc)[0]
	if not d.get("placed", false):
		return out
	for s in d.spawns:
		var w: Array = s.world
		out[int(s.slot)] = {"key": str(s.key), "model": str(s.model), "pos": Vector3(w[0], w[1], w[2]),
				"h": float(s.heading_deg), "door": bool(s.get("door", false)), "rot": _tilt_of(s)}
	return out


static func _tilt_of(s: Dictionary) -> Array:
	var q: Array = s.get("rotation_local", [0, 0, 0, 1])
	if absf(float(q[0])) < 1e-4 and absf(float(q[1])) < 1e-4:
		return []
	return s.get("rotation_deg", [])


static func _same_rot(a: Array, b: Array) -> bool:
	if a.size() != b.size():
		return false
	for k in a.size():
		if absf(angle_difference(deg_to_rad(float(a[k])), deg_to_rad(float(b[k])))) > 0.001:
			return false
	return true


func _sync() -> void:
	if _doc == null:
		return
	var want := wanted()
	var cmds := []
	var spawn := []                  # slots that need a new object
	for slot in _ents.keys():
		var e: Dictionary = _ents[slot]
		if not want.has(slot) or want[slot].key != e.key:
			cmds.append_array(_hide_cmds(e))
			_ents.erase(slot)
	for slot in want.keys():
		var w: Dictionary = want[slot]
		if _missing.has(w.key):
			continue
		if _ents.has(slot):
			var e: Dictionary = _ents[slot]
			if e.pos.distance_to(w.pos) > 0.002 or absf(angle_difference(deg_to_rad(e.h), deg_to_rad(w.h))) > 0.001 or not _same_rot(e.get("rot", []), w.rot) or e.door != w.door:
				cmds.append_array(_place_cmds(e.ref, w, false))
				e.pos = w.pos
				e.h = w.h
				e.rot = w.rot
				e.door = w.door
			continue
		var pool: Array = _pool.get(w.key, [])
		if not pool.is_empty():
			var ref: String = pool.pop_back()
			cmds.append_array(_place_cmds(ref, w, true))
			_ents[slot] = {"ref": ref, "key": w.key, "pos": w.pos, "h": w.h, "rot": w.rot, "door": w.door}
		else:
			spawn.append(slot)
	_syncing = true
	var stats := {"moved": cmds.size(), "spawned": 0, "missing": 0, "total": want.size()}
	if want.is_empty() and _doc.kind == "building" and not RoomBuild.frame(_doc).placed:
		stats["unplaced"] = true
	if not cmds.is_empty():
		run(cmds)
	_spawn_next(spawn, want, stats)


func _spawn_next(rest: Array, want: Dictionary, stats: Dictionary) -> void:
	if rest.is_empty() or _doc == null:
		_sync_finished(stats)
		return
	var part := rest.slice(0, CHUNK)
	var later := rest.slice(CHUNK)
	var cmds := []
	for slot in part:
		cmds.append("spawn object 0x%s" % str(want[slot].key).trim_prefix("0x").to_upper())
	run(cmds, func(entries: Variant) -> void:
		if entries == null:
			_syncing = false
			_want = true
			_want_t = 3.0
			_sync_report("The game didn't answer. Trying again...", "warn")
			return
		var place := []
		for k in part.size():
			var slot: int = part[k]
			var w: Dictionary = want[slot]
			var ref = entries[k].ref if k < entries.size() else null
			if ref == null or not str(entries[k].out).contains("entity"):
				_missing[w.key] = w.model
				stats.missing += 1
				continue
			if not _doc_is(want):
				_pool.get_or_add(w.key, []).append(ref)
				continue
			_ents[slot] = {"ref": ref, "key": w.key, "pos": w.pos, "h": w.h, "rot": w.rot, "door": w.door}
			place.append_array(_place_cmds(ref, w, false))
			stats.spawned += 1
		if not place.is_empty():
			run(place)
		_spawn_next(later, want, stats))


func _doc_is(_want_snapshot: Dictionary) -> bool:
	return _doc != null


func _sync_finished(stats: Dictionary) -> void:
	_syncing = false
	var t := ""
	var kind := "ok"
	if stats.get("unplaced", false):
		t = "Set the building's location first (Location: \"Put it where I'm standing\")."
		kind = "warn"
	elif stats.missing > 0 or not _missing.is_empty():
		var has_kit := false
		for m in _missing.values():
			if str(m).begins_with("kit_"):
				has_kit = true
				break
		if has_kit:
			t = "%d pieces are in the game. %d Build kit models aren't in this game run yet: Build & install, then restart the game once (one restart covers the whole Build kit)." % [_ents.size(), _missing.size()]
		else:
			t = "%d pieces are in the game. %d models aren't in this game run yet: Build & install, then restart the game once." % [_ents.size(), _missing.size()]
		kind = "warn"
	elif stats.spawned > 0 or stats.moved > 0:
		t = "In game: %d pieces." % _ents.size()
	_sync_report(t, kind)


func _sync_report(t: String, kind: String) -> void:
	var cbs := _sync_cbs.duplicate()
	_sync_cbs.clear()
	if t != "":
		sync_done.emit(t, kind)
	for cb in cbs:
		if cb.is_valid():
			cb.call()


## Forget the "not in this game run" list (after Build & install + game restart it's cleared anyway).
func retry_missing() -> void:
	_missing.clear()
	request_sync()


# ------------------------------------------------------------------ player helpers
## Teleport the player to the followed building's front door, looking in.
## Let the game settle these slots on the real terrain, then read back where they ended up.
## cb(heights) gets slot -> world z for each slot that's in the game. "" or why it can't.
func drop_to_ground(slots: Array, cb: Callable) -> String:
	if not is_live():
		return "Start the game first: the real ground height comes from the game."
	var have := slots.filter(func(s): return _ents.has(s))
	if have.is_empty():
		return "Those props aren't in the game yet. Wait a moment for them to appear."
	var cmds := []
	for s in have:
		var ref: String = _ents[s].ref
		cmds.append("FREEZE_ENTITY_POSITION %s false" % ref)
		cmds.append("PLACE_OBJECT_ON_GROUND_PROPERLY %s" % ref)
		cmds.append("GET_ENTITY_COORDS %s false" % ref)
		cmds.append("FREEZE_ENTITY_POSITION %s true" % ref)
	run(cmds, func(entries: Variant) -> void:
		var out := {}
		if entries != null:
			for s in have:
				var ref: String = _ents[s].ref if _ents.has(s) else ""
				for e in entries:
					if str(e.cmd) == "GET_ENTITY_COORDS %s false" % ref:
						var v = vec_of(e)
						if v != null and absf(v.z) > 0.001:
							out[s] = v.z
							_ents[s].pos = v       # the game already has it there
		cb.call(out))
	return ""


func go_inside(cb: Callable = Callable()) -> String:
	if _doc == null:
		return "Open a building first."
	var d: Dictionary = RoomBuild.spawns_doc(_doc)[0]
	if not d.get("placed", false):
		return "The building has no location yet."
	var p := Vector3.ZERO
	var h := 0.0
	if d.has("doorway"):
		var w: Array = d.doorway.world
		h = float(d.doorway.heading_in_deg)
		var r := deg_to_rad(h)
		p = Vector3(w[0], w[1], w[2]) + Vector3(-sin(r), cos(r), 0.0) * 1.2
	else:
		var o: Array = d.origin
		p = Vector3(o[0], o[1], o[2])
		h = float(d.yaw_deg)
	run(["NEW_LOAD_SCENE_START_SPHERE %.2f %.2f %.2f 60.0 0" % [p.x, p.y, p.z],
		"REQUEST_COLLISION_AT_COORD %.2f %.2f %.2f" % [p.x, p.y, p.z],
		"SET_ENTITY_COORDS me %.2f %.2f %.2f false false false false -1.0" % [p.x, p.y, p.z + 1.05],
		"SET_ENTITY_HEADING me %.1f" % h], func(_e): if cb.is_valid(): cb.call())
	return ""


## The anchor that puts the followed building's front door at the player's feet, facing the way they look.
func anchor_at_player() -> Variant:
	if _doc == null or not have_player:
		return null
	var dw = RoomBuild.find_doorway(_doc)
	var feet := player - Vector3(0, 0, 1.0)
	if dw == null:
		return {"origin": [snappedf(feet.x, 0.001), snappedf(feet.y, 0.001), snappedf(feet.z, 0.001)], "yaw_deg": snappedf(fposmod(heading, 360.0), 0.01)}
	# heading_in with yaw 0, then turn so it matches the player's heading
	var h0 := RoomBuild.heading_of({"yaw_deg": 0.0}, [-float(dw.normal[0]), -float(dw.normal[1])])
	var yaw := fposmod(heading - h0, 360.0)
	var c := cos(deg_to_rad(yaw))
	var s := sin(deg_to_rad(yaw))
	var l: Array = dw.local
	var ox := feet.x - (float(l[0]) * c - float(l[1]) * s)
	var oy := feet.y - (float(l[0]) * s + float(l[1]) * c)
	return {"origin": [snappedf(ox, 0.001), snappedf(oy, 0.001), snappedf(feet.z, 0.001)], "yaw_deg": snappedf(yaw, 0.01)}
