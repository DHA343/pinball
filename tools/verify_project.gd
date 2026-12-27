extends SceneTree

const TARGETS_PREFIX := "--targets-file="
const UID_PREFIX := "UID:"

var _uid_regex: RegEx = RegEx.create_from_string('\\buid="([^"]*)"')
var _path_regex: RegEx = RegEx.create_from_string('\\bpath="([^"]*)"')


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
		if _is_text_resource(line):
			failed += _verify_text_resource_uids(line)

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


func _is_text_resource(res_path: String) -> bool:
	return res_path.ends_with(".tscn") or res_path.ends_with(".tres")


func _verify_text_resource_uids(res_path: String) -> int:
	var file := FileAccess.open(res_path, FileAccess.READ)
	if file == null:
		return 0

	var errors := 0
	var line_no := 0
	while not file.eof_reached():
		var line := file.get_line().strip_edges()
		line_no += 1

		if line.begins_with("[gd_scene") or line.begins_with("[gd_resource"):
			errors += _verify_header_uid(res_path, line_no, line)
		elif line.begins_with("[ext_resource"):
			errors += _verify_ext_resource_uid(res_path, line_no, line)
		elif (
			line.begins_with("[sub_resource")
			or line.begins_with("[node")
			or line.begins_with("[resource]")
			or line.begins_with("[connection")
		):
			break

	file.close()
	return errors


func _verify_header_uid(res_path: String, line_no: int, line: String) -> int:
	var uid_match := _uid_regex.search(line)
	if uid_match == null:
		return 0

	var uid_str := uid_match.get_string(1)
	var uid_id := ResourceUID.text_to_id(uid_str)
	if uid_id == ResourceUID.INVALID_ID or not ResourceUID.has_id(uid_id):
		printerr(
			(
				"[verify_project] ERROR: Unresolved header UID in %s:%d: '%s'"
				% [res_path, line_no, uid_str]
			)
		)
		return 1

	var resolved_path := ResourceUID.get_id_path(uid_id)
	if resolved_path != res_path:
		printerr(
			(
				"[verify_project] ERROR: Conflicting header UID in %s:%d: '%s' resolves to '%s'"
				% [res_path, line_no, uid_str, resolved_path]
			)
		)
		return 1

	return 0


func _verify_ext_resource_uid(res_path: String, line_no: int, line: String) -> int:
	var uid_match := _uid_regex.search(line)
	if uid_match == null:
		return 0

	var uid_str := uid_match.get_string(1)
	var path_match := _path_regex.search(line)
	var expected_path := path_match.get_string(1) if path_match != null else ""

	var uid_id := ResourceUID.text_to_id(uid_str)
	if uid_id == ResourceUID.INVALID_ID or not ResourceUID.has_id(uid_id):
		printerr(
			(
				"[verify_project] ERROR: Unresolved ext_resource UID in %s:%d: '%s' (path='%s')"
				% [res_path, line_no, uid_str, expected_path]
			)
		)
		return 1

	var resolved_path := ResourceUID.get_id_path(uid_id)
	if not expected_path.is_empty() and resolved_path != expected_path:
		printerr(
			(
				(
					"[verify_project] ERROR: Mismatched ext_resource UID in %s:%d: "
					+ "'%s' resolves to '%s', expected '%s'"
				)
				% [res_path, line_no, uid_str, resolved_path, expected_path]
			)
		)
		return 1

	return 0
