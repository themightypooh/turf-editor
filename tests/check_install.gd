## Headless test: verify ModInstall.dll_source_path, discover_hosts, and install_to into a scratch host folder.
extends SceneTree


func _init() -> void:
	var scratch := "C:/Users/themi/AIScratch/mod-platform/test-install"
	_rmdir(scratch)
	var bad := 0

	var dll_src := ModInstall.dll_source_path()
	print("dll_source_path = ", dll_src)
	if dll_src == "" or not FileAccess.file_exists(dll_src):
		print("FAIL missing mod_platform_universal.dll")
		bad += 1

	var hosts := ModInstall.discover_hosts()
	print("discovered hosts: ", hosts.size())
	for h in hosts:
		print("  ", h.label, " -> ", h.mods_dir, " (exists=", h.exists, ")")

	var assets_src := scratch.path_join("assets-src")
	DirAccess.make_dir_recursive_absolute(assets_src)
	var marker := assets_src.path_join("marker.txt")
	var mf := FileAccess.open(marker, FileAccess.WRITE)
	mf.store_string("ok")
	mf.close()

	var target_mods := scratch.path_join("host/mods")
	var res := ModInstall.install_to([target_mods], assets_src)
	print("install_to: ", res)
	if not res.ok:
		bad += 1
	if not FileAccess.file_exists(target_mods.path_join(ModInstall.DLL_NAME)):
		print("FAIL DLL not copied")
		bad += 1
	if not FileAccess.file_exists(target_mods.path_join("assets/marker.txt")):
		print("FAIL assets junction not working")
		bad += 1

	_rmdir(scratch)
	print("RESULT: ", "PASS" if bad == 0 else "FAIL (%d)" % bad)
	quit(0 if bad == 0 else 1)


static func _rmdir(path: String) -> void:
	if DirAccess.dir_exists_absolute(path):
		OS.execute("cmd", ["/c", "rmdir", "/s", "/q", path.replace("/", "\\")])
