@tool
extends RefCounted

signal preview_finished

const Boundary = preload("res://gameplay/playfield/boundary/playfield_boundary.gd")
const Wall = preload("res://gameplay/playfield/walls/wall.gd")
const Flipper = preload("res://gameplay/playfield/flippers/flipper.gd")
const Outline = preload("res://gameplay/playfield/playfield_outline.gd")
const Mirrors = preload("res://addons/playfield_editor/mirrors.gd")

const WALL_PROPERTIES: Array[StringName] = [
	&"closed", &"outline", &"restitution", &"line_color", &"line_width"
]
const FLIPPER_PROPERTIES: Array[StringName] = [
	&"length",
	&"root_diameter",
	&"tip_diameter",
	&"travel",
	&"restitution",
	&"raise_speed",
	&"return_speed",
	&"direction",
	&"input_side",
	&"body_above_edge",
	&"shot_mode",
	&"root_speed",
	&"tip_speed",
	&"root_offset",
	&"tip_offset",
]
const BUMPER_PROPERTIES: Array[StringName] = [&"radius", &"min_rebound_speed"]

var plugin: EditorPlugin
var _applying: bool = false
var _preview_start: Dictionary
var _preview_last: Dictionary
var _preview_invalid: Node2D
var _scene_history: UndoRedo
var _history_version: int


static func snapshot(node: Node2D) -> Dictionary:
	var state := {&"transform": node.transform}
	var properties := BUMPER_PROPERTIES
	if node is Wall:
		state[Mirrors.HALF] = node.get_meta(Mirrors.HALF) if node.has_meta(Mirrors.HALF) else null
		properties = WALL_PROPERTIES
	elif node is Flipper:
		properties = FLIPPER_PROPERTIES
	for property in properties:
		state[property] = node.get(property)
	return state


static func value(node: Node2D, key: StringName) -> Variant:
	if key == Mirrors.HALF:
		return node.get_meta(Mirrors.HALF) if node.has_meta(Mirrors.HALF) else null
	return node.get(key)


static func apply(node: Node2D, state: Dictionary) -> void:
	if node is Boundary and state.has(Mirrors.HALF) and state.has("outline"):
		if (
			not equal(value(node, Mirrors.HALF), state[Mirrors.HALF])
			or not equal(node.outline, state.outline)
		):
			node.apply_shape(state.outline, state[Mirrors.HALF])
	for key: StringName in state:
		var target: Variant = state[key]
		if equal(value(node, key), target):
			continue
		if key == Mirrors.HALF:
			node.set_meta(key, target)
		elif key == &"transform":
			node.apply_transform(target)
		else:
			node.set(key, target)


static func equal(a: Variant, b: Variant) -> bool:
	if a is Outline and b is Outline:
		return a.matches(b)
	if a is Transform2D and b is Transform2D:
		return a.is_equal_approx(b)
	if a is Dictionary and b is Dictionary and a.has("outline") and b.has("outline"):
		if (
			not a.has_all(["first", "last", "begin", "end"])
			or not b.has_all(["first", "last", "begin", "end"])
		):
			return false
		return (
			a.first == b.first
			and a.last == b.last
			and a.begin == b.begin
			and a.end == b.end
			and a.get("begin_section") == b.get("begin_section")
			and equal(a.outline, b.outline)
		)
	return a == b


func is_previewing(item: Node2D) -> bool:
	return _preview_start.has(item)


func is_applying() -> bool:
	return _applying


func edit_segment(title: String, wall: Wall, state: Dictionary) -> void:
	if is_previewing(wall):
		preview(wall, state)
	else:
		commit_edit(title, wall, state)


func valid_edit(item: Node2D, delta: Dictionary) -> bool:
	var state := snapshot(item)
	state.merge(delta, true)
	return not plugin.mirror_sync.materialize(item, state).is_empty()


func reset_boundary_transform(item: Boundary) -> void:
	var before := {&"transform": item.transform, &"top_level": item.top_level}
	var after := {&"transform": Transform2D.IDENTITY, &"top_level": false}
	_commit_states("Reset Boundary Transform", {item: before}, {item: after})
	plugin.mirror_sync.queue_reindex()


func has_preview() -> bool:
	return not _preview_start.is_empty()


func begin_preview(items: Array[Node2D]) -> bool:
	if has_preview() or items.is_empty():
		return false
	_preview_invalid = null
	for item in items:
		_preview_start[item] = snapshot(item)
		var target: Node2D = plugin.mirror_sync.target_for(item)
		if target:
			_preview_start[target] = snapshot(target)
	return true


func preview_start(item: Node2D) -> Dictionary:
	return _preview_start[item]


func preview(item: Node2D, delta: Dictionary) -> bool:
	return preview_many({item: delta})


func preview_many(deltas: Dictionary) -> bool:
	var states: Dictionary
	for item: Node2D in deltas:
		var state := _preview_start[item].duplicate() as Dictionary
		state.merge(deltas[item], true)
		state = plugin.mirror_sync.materialize(item, state)
		if state.is_empty():
			_preview_invalid = item
			return false
		states[item] = state
		var target: Node2D = plugin.mirror_sync.target_for(item)
		if target:
			states[target] = Mirrors.object_state(plugin.field, target, item, state)
	_preview_invalid = null
	_applying = true
	for item: Node2D in states:
		apply(item, states[item])
	_preview_last = states
	_applying = false
	plugin.refresh()
	return true


func finish_preview(commit: bool) -> void:
	if _preview_start.is_empty():
		return
	for item in _preview_start:
		if not is_instance_valid(item) or plugin.mirror_sync.transform_problem(item):
			commit = false
	var before := _preview_start
	var invalid := _preview_invalid
	if is_instance_valid(invalid) and invalid is Boundary:
		commit = false
		plugin.mirror_sync.notify_invalid(invalid)
	_preview_start = {}
	_preview_last = {}
	_preview_invalid = null
	preview_finished.emit()
	if commit:
		var after: Dictionary
		for item: Node2D in before:
			if is_instance_valid(item):
				after[item] = snapshot(item)
				plugin.mirror_sync.accept(item)
		_commit_states("Edit Playfield", before, after, false)
		if is_instance_valid(invalid):
			plugin.mirror_sync.notify_invalid(invalid)
	else:
		_applying = true
		for item: Node2D in before:
			if is_instance_valid(item):
				apply(item, before[item])
		_applying = false
	plugin.refresh()


func commit_edit(title: String, item: Node2D, delta: Dictionary) -> bool:
	if (
		has_preview()
		or item.owner != plugin.field
		or plugin.mirror_sync.source_for(item)
		or plugin.mirror_sync.transform_problem(item)
	):
		return false
	var before := snapshot(item)
	var state := before.duplicate()
	state.merge(delta, true)
	state = plugin.mirror_sync.materialize(item, state)
	if state.is_empty():
		plugin.mirror_sync.notify_invalid(item)
		plugin.refresh()
		return false
	var old := {item: before}
	var next := {item: state}
	var target: Node2D = plugin.mirror_sync.target_for(item)
	if target:
		old[target] = snapshot(target)
		next[target] = Mirrors.object_state(plugin.field, target, item, state)
	_commit_states(title, old, next)
	plugin.refresh()
	return true


func duplicate_selection() -> void:
	var items: Array[Node2D] = plugin.selection.editable()
	if items.is_empty():
		return
	var copies: Array[Node2D] = []
	var history := plugin.get_undo_redo()
	history.create_action("Duplicate Object", UndoRedo.MERGE_DISABLE, plugin.field)
	for item in items:
		var copy := item.duplicate() as Node2D
		_prepare_duplicate(item, copy)
		record_add(history, item.get_parent(), copy)
		_record_duplicate_owners(history, item, copy)
		copies.append(copy)
	history.commit_action()
	plugin.mirror_sync.reindex()
	for index in copies.size():
		plugin.select_object(copies[index], index > 0)


func delete_selection() -> void:
	var items: Array[Node2D] = plugin.selection.editable(true)
	if items.is_empty():
		return
	var before: Dictionary = plugin.field.get_meta(Mirrors.PAIRS, {})
	var after := before.duplicate()
	# 子孫の編集元に対応する反転先も、同じ履歴で削除する。
	var removed: Array[Node2D] = []
	var pending: Array[Node] = []
	pending.append_array(items)
	var visited: Dictionary[Node, bool]
	while not pending.is_empty():
		var node: Node = pending.pop_back()
		if visited.has(node):
			continue
		visited[node] = true
		pending.append_array(node.get_children())
		if node is not Node2D:
			continue
		removed.append(node)
		var target: Node2D = plugin.mirror_sync.target_for(node)
		if (
			not target
			or items.any(func(root: Node2D): return root == target or root.is_ancestor_of(target))
		):
			continue
		if not plugin.can_edit_canvas(target):
			return
		items = items.filter(func(root: Node2D): return not target.is_ancestor_of(root))
		items.append(target)
		pending.append(target)
	plugin.mirror_sync.remove_relations(after, removed)
	# Undo 時に元の兄弟順で再挿入する。
	items.sort_custom(func(a: Node, b: Node): return b.is_greater_than(a))
	var history := plugin.get_undo_redo()
	history.create_action("Delete Object", UndoRedo.MERGE_DISABLE, plugin.field)
	if before != after:
		history.add_do_method(plugin.field, &"set_meta", Mirrors.PAIRS, after)
		history.add_undo_method(plugin.field, &"set_meta", Mirrors.PAIRS, before)
	for item in items:
		var parent := item.get_parent()
		history.add_do_method(parent, &"remove_child", item)
		history.add_undo_method(parent, &"add_child", item)
		history.add_undo_method(parent, &"move_child", item, item.get_index())
		_record_owners(history, item, item)
		history.add_undo_reference(item)
	plugin.select_object(null)
	history.commit_action()
	plugin.mirror_sync.reindex()


func watch_history(root: Node) -> void:
	if is_instance_valid(_scene_history):
		_scene_history.version_changed.disconnect(_on_scene_version_changed)
	_scene_history = null
	if root:
		var manager := plugin.get_undo_redo()
		_scene_history = manager.get_history_undo_redo(manager.get_object_history_id(root))
		_history_version = _scene_history.get_version()
		_scene_history.version_changed.connect(_on_scene_version_changed)


func record_add(history: EditorUndoRedoManager, parent: Node, item: Node) -> void:
	history.add_do_method(parent, &"add_child", item, true)
	history.add_do_method(item, &"set_owner", plugin.field)
	history.add_undo_method(parent, &"remove_child", item)
	history.add_do_reference(item)


func add_object(item: Node2D, label: String, transform: Transform2D) -> void:
	item.name = label
	item.apply_transform(transform)
	var history := plugin.get_undo_redo()
	history.create_action("Add Object", UndoRedo.MERGE_DISABLE, plugin.field)
	record_add(history, plugin.field, item)
	history.commit_action()
	plugin.mirror_sync.reindex()
	plugin.select_object(item)


func _on_scene_version_changed() -> void:
	var version := _scene_history.get_version()
	var undoing := version < _history_version
	_history_version = version
	if not _preview_start.is_empty():
		_cancel_preview_for_history()
	plugin.mirror_sync.history_changed(undoing)


func _commit_states(title: String, before: Dictionary, after: Dictionary, execute := true) -> void:
	var changed := false
	for item: Node2D in after:
		for key: StringName in after[item]:
			if not equal(before[item][key], after[item][key]):
				changed = true
				break
	if not changed:
		return
	var history := plugin.get_undo_redo()
	history.create_action(title, UndoRedo.MERGE_DISABLE, plugin.field)
	for item: Node2D in after:
		_record(history, item, before[item], after[item])
	history.commit_action(execute)


func _record_owners(history: EditorUndoRedoManager, root: Node, node: Node) -> void:
	# remove_child で外れるのは、削除する枝の外側を所有者に持つノードだけ。
	if node.owner and node.owner != root and not root.is_ancestor_of(node.owner):
		history.add_undo_method(node, &"set_owner", node.owner)
	for child in node.get_children():
		_record_owners(history, root, child)


func _prepare_duplicate(source: Node, copy: Node) -> void:
	if source.owner == plugin.field:
		if copy.has_meta(Mirrors.ID):
			copy.remove_meta(Mirrors.ID)
		if source is Wall and copy is Wall:
			copy.outline = source.outline.copy()
			var half: Dictionary = plugin.mirror_sync.half_for(source).duplicate()
			if half:
				if half.get("outline") is Outline:
					half.outline = half.outline.copy()
				copy.set_meta(Mirrors.HALF, half)
	for index in mini(source.get_child_count(), copy.get_child_count()):
		_prepare_duplicate(source.get_child(index), copy.get_child(index))


func _record_duplicate_owners(history: EditorUndoRedoManager, source: Node, copy: Node) -> void:
	for index in mini(source.get_child_count(), copy.get_child_count()):
		var source_child := source.get_child(index)
		var copy_child := copy.get_child(index)
		if source_child.owner == plugin.field:
			history.add_do_method(copy_child, &"set_owner", plugin.field)
		_record_duplicate_owners(history, source_child, copy_child)


func _cancel_preview_for_history() -> void:
	# メニュー等から履歴が先に適用された場合、プレビューのままの値だけを戻す。
	for item in _preview_start:
		if not is_instance_valid(item):
			continue
		var original: Dictionary = _preview_start[item]
		var last: Dictionary = _preview_last.get(item, {})
		for key in original.keys():
			if not last.has(key) or not equal(value(item, key), last[key]):
				original.erase(key)
	plugin.cancel_operation()


func _record(
	history: EditorUndoRedoManager, item: Node2D, before: Dictionary, after: Dictionary
) -> void:
	if (
		item is Boundary
		and after.has(Mirrors.HALF)
		and (
			not equal(before.outline, after.outline)
			or not equal(before[Mirrors.HALF], after[Mirrors.HALF])
		)
	):
		history.add_do_method(item, &"apply_shape", after.outline, after[Mirrors.HALF])
		history.add_undo_method(item, &"apply_shape", before.outline, before[Mirrors.HALF])
	for key: StringName in after:
		if item is Boundary and key in [Mirrors.HALF, &"outline"]:
			continue
		if equal(before[key], after[key]):
			continue
		if key == Mirrors.HALF:
			history.add_do_method(item, &"set_meta", key, after[key])
			history.add_undo_method(item, &"set_meta", key, before[key])
		elif key == &"transform":
			history.add_do_method(item, &"apply_transform", after[key])
			history.add_undo_method(item, &"apply_transform", before[key])
		else:
			history.add_do_property(item, key, after[key])
			history.add_undo_property(item, key, before[key])
