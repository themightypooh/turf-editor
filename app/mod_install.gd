## Discovers mod host folders (Darner, LARP, Vigilante, MiniVI/Victory, custom) and installs
## mod_platform_universal.dll + an optional assets directory junction (never copying big packs).
class_name ModInstall
extends RefCounted

const DLL_NAME := "mod_platform_universal.dll"
const CUSTOM_FILE := "user://install_targets.json"


static func dll_source_path() -> String:
	var exe_dir := OS.get_executable_path().get_base_dir()
	var proj := RoomDoc.project_dir()
	for p in [
		exe_dir.path_join(DLL_NAME),
		proj.path_join("build").path_join(DLL_NAME),
		proj.path_join("deliver").path_join(DLL_NAME),
	]:
		if FileAccess.file_exists(p):
			return p
	return ""


## ViceHook (MIT, Ethan Aldrich): the console the editor's live link talks to. Shipped next to the exe.
const HOOK_NAME := "ViceHook.dll"


static func hook_source_path() -> String:
	var exe_dir := OS.get_executable_path().get_base_dir()
	var proj := RoomDoc.project_dir()
	for p in [
		exe_dir.path_join(HOOK_NAME),
		exe_dir.path_join("vicehook").path_join(HOOK_NAME),
		proj.path_join("src").path_join("third_party").path_join("vicehook").path_join(HOOK_NAME),
	]:
		if FileAccess.file_exists(p):
			return p
	return ""


static func load_custom_targets() -> Array[String]:
	var out: Array[String] = []
	var d = RoomDoc.read_json(CUSTOM_FILE, [])
	if typeof(d) == TYPE_ARRAY:
		for v in d:
			var s := str(v).strip_edges()
			if s != "":
				out.append(s)
	return out


static func save_custom_target(mods_dir: String) -> void:
	var cur := load_custom_targets()
	var norm := mods_dir.replace("\\", "/").trim_suffix("/")
	for c in cur:
		if c.replace("\\", "/").trim_suffix("/").nocasecmp_to(norm) == 0:
			return
	cur.append(mods_dir)
	RoomDoc.write_json(CUSTOM_FILE, cur)


static func discover_hosts() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var seen := {}
	## heuristic: found by name in Downloads rather than an actual install on disk. The dialog
	## ticks only verified hosts (an existing mods folder), so confirming with the defaults
	## can never create mod folders inside Downloads.
	var add := func(label: String, mods_dir: String, heuristic := false) -> void:
		var key := mods_dir.replace("\\", "/").trim_suffix("/").to_lower()
		if key == "" or seen.has(key):
			return
		seen[key] = true
		var exists := DirAccess.dir_exists_absolute(mods_dir)
		out.append({
			"label": label,
			"name": label.get_slice(" (", 0),   # friendly game name for the Install dialog
			"mods_dir": mods_dir,
			"exists": exists,
			"installed": FileAccess.file_exists(mods_dir.path_join(DLL_NAME)),
			"verified": exists,
			"auto_tick": exists,
			"tip": "" if exists else ("Found by name in Downloads only — no mods folder exists here yet, so it starts unticked. Tick it to create one and install there."
					if heuristic else "No mods folder exists here yet. Tick it to create one and install there."),
		})

	var local_app := OS.get_environment("LOCALAPPDATA")
	if local_app != "":
		var darner := local_app.path_join("darner")
		if DirAccess.dir_exists_absolute(darner):
			add.call("Darner (%LOCALAPPDATA%\\darner\\mods)", darner.path_join("mods"))
		var larp := local_app.path_join("larp")
		if DirAccess.dir_exists_absolute(larp) or _has_downloads_larp():
			add.call("LARP (%LOCALAPPDATA%\\larp\\mods)", larp.path_join("mods"), not DirAccess.dir_exists_absolute(larp))
		var victory := local_app.path_join("victory")
		if DirAccess.dir_exists_absolute(victory):
			add.call("Victory / MiniVI (%LOCALAPPDATA%\\victory\\mods)", victory.path_join("mods"))

	var darner_home := OS.get_environment("DARNER_HOME")
	if darner_home != "":
		add.call("Darner (%DARNER_HOME%\\mods)", darner_home.path_join("mods"))

	var vic_home := OS.get_environment("VICTORY_HOME")
	if vic_home != "":
		add.call("Victory (%VICTORY_HOME%\\mods)", vic_home.path_join("mods"))

	for dl_host in _discover_downloads_hosts():
		add.call(dl_host["label"], dl_host["mods_dir"], true)

	for c in load_custom_targets():
		add.call("Custom folder (%s)" % c, c)
	return out


static func _discover_downloads_hosts() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var home := OS.get_environment("USERPROFILE")
	if home == "":
		return out
	var dl := home.path_join("Downloads")
	var d := DirAccess.open(dl)
	if d == null:
		return out
	for sub in d.get_directories():
		var low := sub.to_lower()
		if low.begins_with("minivi-") or low.begins_with("minixs-"):
			var full := dl.path_join(sub)
			out.append({
				"label": "%s (%s\\mods)" % [sub, full],
				"mods_dir": full.path_join("mods"),
			})
	return out


static func _has_downloads_larp() -> bool:
	var home := OS.get_environment("USERPROFILE")
	if home == "":
		return false
	var dl := home.path_join("Downloads")
	var d := DirAccess.open(dl)
	if d == null:
		return false
	for sub in d.get_directories():
		if sub.to_lower().begins_with("larp-"):
			return true
	return false


static func default_assets_dir(doc: RoomDoc) -> String:
	if doc != null:
		var m := doc.work.path_join("mod")
		if DirAccess.dir_exists_absolute(m):
			return m
	if DirAccess.dir_exists_absolute("D:/POOH6-mods/override"):
		return "D:/POOH6-mods/override"
	return ""


## What the Install dialog shows at the top about the room it would install:
## {line, warn, reason, can_install}. warn and reason are "" when nothing is wrong;
## reason doubles as the Install button's tooltip while it is disabled (same wording
## as the build warning in RoomBuild.NOT_PLACED_HINT).
static func room_status(doc: RoomDoc) -> Dictionary:
	if doc == null or doc.name == "":
		return {"line": "", "warn": "", "reason": "", "can_install": false}
	if doc.kind == "building":
		if RoomBuild.frame(doc).placed:
			return {"line": "%s — placed in the game world." % doc.name, "warn": "", "reason": "", "can_install": true}
		return {"line": "%s — not placed yet." % doc.name,
				"warn": "Will spawn at 0, 0, 0 — set its spot first.",
				"reason": RoomBuild.NOT_PLACED_HINT, "can_install": false}
	if doc.kind == "sky":
		return {"line": "%s — spawns at its fixed spot in the open sky." % doc.name, "warn": "", "reason": "", "can_install": true}
	return {"line": "%s — a game interior, patched in place." % doc.name, "warn": "", "reason": "", "can_install": true}


static func install_to(mods_dirs: Array[String], assets_src := "") -> Dictionary:
	var src_dll := dll_source_path()
	if src_dll == "":
		return {"ok": false, "installed": [], "errors": ["Could not find %s in build\\ or next to TURF.exe." % DLL_NAME]}

	var installed: Array[String] = []
	var errors: Array[String] = []
	var has_assets := assets_src != "" and DirAccess.dir_exists_absolute(assets_src)

	for mdir in mods_dirs:
		var err := DirAccess.make_dir_recursive_absolute(mdir)
		if err != OK:
			errors.append("%s: could not create folder (%s)" % [mdir, error_string(err)])
			continue
		var dst_dll := mdir.path_join(DLL_NAME)
		var tmp := dst_dll + ".tmp"
		err = DirAccess.copy_absolute(src_dll, tmp)
		if err != OK:
			errors.append("%s: could not copy %s (%s)" % [mdir, DLL_NAME, error_string(err)])
			continue
		DirAccess.rename_absolute(tmp, dst_dll)

		# the live link: ViceHook, unless the folder has one already (a player's own copy stays)
		var hook := hook_source_path()
		if hook != "" and not FileAccess.file_exists(mdir.path_join(HOOK_NAME)):
			var htmp := mdir.path_join(HOOK_NAME + ".tmp")
			if DirAccess.copy_absolute(hook, htmp) == OK:
				DirAccess.rename_absolute(htmp, mdir.path_join(HOOK_NAME))
			else:
				errors.append("%s: could not copy %s (live editing won't connect)" % [mdir, HOOK_NAME])

		if has_assets:
			var dst_assets := mdir.path_join("assets")
			if not DirAccess.dir_exists_absolute(dst_assets):
				var out := []
				var rc := OS.execute("cmd", ["/c", "mklink", "/J", dst_assets.replace("/", "\\"), assets_src.replace("/", "\\")], out, true)
				if rc != 0:
					errors.append("%s: junction failed (%s)" % [dst_assets, "\n".join(out)])
					continue
		installed.append(mdir)

	return {"ok": errors.is_empty() and not installed.is_empty(), "installed": installed, "errors": errors}
