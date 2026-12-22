extends SceneTree

const TARGETS_PREFIX := "--targets-file="
const UID_PREFIX := "UID:"


func _initialize() -> void:
	var targets_file := _get_targets_file()
	if targets_file.is_empty():
		printerr("[verify_project] ERROR: Missing --targets-file=<path> argument.")
		quit(2)
		return

	var file := FileAccess.open(targets_file, FileAccess.READ)
	if file == null:
		printerr("[verify_project] ERROR: Cannot open targets file: " + targets_file)
		quit(2)
		return

	var failed := 0
	var checked := 0

	while not file.eof_reached():
		var line := file.get_line().strip_edges()
		if line.is_empty():
			continue

		if line.begins_with(UID_PREFIX):
			var spec := line.substr(UID_PREFIX.length())
			var sep := spec.find("=")
			var label := spec.substr(0, sep) if sep >= 0 else "uid"
			var uid_str := spec.substr(sep + 1) if sep >= 0 else spec
			if not ResourceLoader.exists(uid_str):
				printerr("[verify_project] ERROR: Unresolved UID for " + label + ": " + uid_str)
				failed += 1
			continue

		checked += 1
		var res := ResourceLoader.load(line)
		if res == null:
			printerr("[verify_project] ERROR: Failed to load: " + line)
			failed += 1

	file.close()
	print("[verify_project] Checked=%d Failed=%d" % [checked, failed])
	quit(1 if failed > 0 else 0)


func _get_targets_file() -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with(TARGETS_PREFIX):
			return arg.substr(TARGETS_PREFIX.length())
	return ""
