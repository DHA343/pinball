@tool
extends RefCounted

const Boundary = preload("res://gameplay/playfield/boundary/playfield_boundary.gd")
const Wall = preload("res://gameplay/playfield/walls/wall.gd")
const Outline = preload("res://gameplay/playfield/playfield_outline.gd")
const PlayfieldObject = preload("res://gameplay/playfield/playfield_object.gd")
const Mirrors = preload("res://addons/playfield_editor/mirrors.gd")
const Transforms = preload("res://addons/playfield_editor/transforms.gd")
const Editing = preload("res://addons/playfield_editor/editing.gd")

var plugin: EditorPlugin
var editing: Editing
var objects: Array[Node2D] = []
var field: Playfield:
	get:
		return (
			plugin.field if is_instance_valid(plugin) and is_instance_valid(plugin.field) else null
		)

var _index: Dictionary[String, Node2D]
var _targets: Dictionary[String, Node2D]
var _sources: Dictionary[String, Node2D]
var _invalid: Dictionary[String, bool]
var _known: Dictionary[String, int]
var _pending: Dictionary
var _synced: Dictionary
var _transforms: Transforms = Transforms.new()
var _last_notice: int = -2000
var _members: Dictionary[Node, bool]
var _parents: Dictionary[int, bool]
var _ids: Dictionary[int, String]
var _halves: Dictionary[int, bool]
var _pairs: Dictionary
var _queued_index: bool = false
var _busy: bool = false


func clear() -> void:
	_queued_index = false
	_disconnect_parents()
	_members.clear()
	_ids.clear()
	_halves.clear()
	_pairs.clear()
	_disconnect_objects()
	_index.clear()
	_targets.clear()
	_sources.clear()
	_invalid.clear()
	_known.clear()
	_pending.clear()
	_synced.clear()


func accept(item: Node2D) -> void:
	_transforms.accept(item)


func history_changed(undoing: bool) -> void:
	for item in _pending.values():
		if is_instance_valid(item):
			_transforms.history_changed(item, undoing)
	check_pair_changes()


func has_relation(item: Node2D) -> bool:
	return (
		not half_for(item).is_empty()
		or has_invalid_pair(item)
		or target_for(item) != null
		or source_for(item) != null
	)


func half_for(item: Node2D) -> Dictionary:
	if item is Boundary and not item.mirror_readable():
		return {}
	return item.get_meta(Mirrors.HALF, {})


func target_for(item: Node2D) -> Node2D:
	return _targets.get(_identity(item))


func source_for(item: Node2D) -> Node2D:
	return _sources.get(_identity(item))


func has_invalid_pair(item: Node2D) -> bool:
	return _invalid.has(_identity(item))


func remove_relations(pairs: Dictionary, items: Array[Node2D]) -> void:
	var removed: Dictionary[String, bool]
	for item in items:
		var id := _identity(item)
		if not id.is_empty():
			removed[id] = true
	for id in pairs.keys():
		if removed.has(id) or removed.has(pairs[id]):
			pairs.erase(id)


func transform_problem(item: Node2D) -> CanvasItem:
	var issue := Transforms.problem(item)
	if issue:
		return issue
	var peer := target_for(item)
	if not peer:
		peer = source_for(item)
	if peer:
		issue = Transforms.problem(peer)
		if issue:
			return issue
	# top_level でも盤面座標への変換にはルートの逆変換を使う。
	return Transforms.problem(field)


func notify_invalid(item: Node2D) -> void:
	if item is Boundary:
		EditorInterface.get_editor_toaster().push_toast("外周の形状または内部ミラーが成立しないため変更を取り消した")
		return
	EditorInterface.get_editor_toaster().push_toast("%s：内部ミラーの形状を維持できない" % item.name)


func contains(node: Node) -> bool:
	return _members.has(node)


func check_pair_changes() -> void:
	if not is_instance_valid(field):
		return
	if _pairs != field.get_meta(Mirrors.PAIRS, {}) or _metadata_changed():
		queue_reindex()


func queue_reindex() -> void:
	if is_instance_valid(field) and not _queued_index:
		_queued_index = true
		_run_queued_index.call_deferred()


func reindex() -> void:
	_queued_index = false
	if not is_instance_valid(field):
		return
	var all: Array[Node2D] = []
	var members: Dictionary[Node, bool]
	var ids: Dictionary[int, String]
	var halves: Dictionary[int, bool]
	var outlines: Dictionary
	for id in _synced.keys():
		if not is_instance_id_valid(id):
			_synced.erase(id)
	for identity in _known.keys():
		var owner_id: int = _known[identity]
		if not is_instance_id_valid(owner_id):
			_known.erase(identity)
			continue
		var owner_node := instance_from_id(owner_id) as Node2D
		if (
			not owner_node
			or not owner_node.is_inside_tree()
			or owner_node.owner != field
			or owner_node.get_playfield() != field
			or String(owner_node.get_meta(Mirrors.ID, "")) != identity
		):
			_known.erase(identity)
	for existing in objects:
		if is_instance_valid(existing) and existing is Wall and existing.owner == field:
			_remember_outlines(existing, outlines)
	_index.clear()
	for node in field.find_children("*", "StaticBody2D"):
		if node is not PlayfieldObject or node.owner != field or node.get_playfield() != field:
			continue
		var item := node as PlayfieldObject
		item.editor_outline = plugin.canvas_active
		all.append(item)
		members[item] = true
		var item_id := item.get_instance_id()
		var identity := String(item.get_meta(Mirrors.ID, ""))
		if not identity.is_empty():
			var previous_id: int = _known.get(identity, 0)
			if is_instance_id_valid(previous_id) and previous_id != item_id:
				# Godot のノード複製はメタデータもコピーする。関係は元のノードに残す。
				item.remove_meta(Mirrors.ID)
				identity = ""
			else:
				_known[identity] = item_id
				_index[identity] = item
		ids[item_id] = identity
		halves[item_id] = not half_for(item).is_empty()
		if not _members.has(item):
			if item is Wall:
				_isolate_outlines(item, outlines)
			item.edited.connect(_on_object_edited.bind(item))
			item.renamed.connect(plugin.refresh)
	for object in objects:
		if is_instance_valid(object) and not members.has(object):
			(object as PlayfieldObject).editor_outline = false
			(object as PlayfieldObject).edited.disconnect(_on_object_edited.bind(object))
			object.renamed.disconnect(plugin.refresh)
			_synced.erase(object.get_instance_id())
	objects = all
	_members = members
	_ids = ids
	_halves = halves
	_sync_parents(all)
	_index_pairs()
	_transforms.register(objects)
	for item in objects:
		if not editing.is_previewing(item):
			_check_transform(item)
	# 構成変更時は参照を解決し直す。同じ入力のままなら反転形状を再計算しない。
	for item in objects:
		if not source_for(item):
			_synchronize(item)
	plugin.refresh()


func flush_changes() -> void:
	if _pending.is_empty():
		return
	var changed := _pending.values()
	_pending.clear()
	if not is_instance_valid(field):
		return
	for item in changed:
		if is_instance_valid(item) and _members.has(item) and not editing.is_previewing(item):
			_check_transform(item)
	for item in changed:
		if is_instance_valid(item) and _members.has(item):
			_synchronize(item)
	plugin.refresh()


func materialize(item: Node2D, state: Dictionary) -> Dictionary:
	if transform_problem(item) or not Transforms.rigid(state.transform):
		return {}
	var half: Variant = state.get(Mirrors.HALF)
	if item is Boundary:
		if item != field.get_boundary():
			return {}
		if not state.transform.is_equal_approx(Transform2D.IDENTITY) or not state.closed:
			return {}
	if not half:
		return _validated(item, state)
	var local := Mirrors.relative(field, item, state.transform)
	var side := 0.0
	if item is Boundary and not half_for(item).is_empty():
		side = Mirrors.half_side(half_for(item), local)
	var previous: Array = _synced.get(item.get_instance_id(), [])
	if not previous.is_empty() and previous[0].get(Mirrors.HALF) and not half_for(item).is_empty():
		if state.closed != previous[0].closed:
			return {}
		side = Mirrors.half_side(previous[0][Mirrors.HALF], previous[1])
	if not local.is_finite() or not Mirrors.valid_half(half, state.closed, local, side):
		return {}
	var outline := half.outline as Outline
	var first := Mirrors.on_axis(outline.points[0], local) if half.first else outline.points[0]
	var last := Mirrors.on_axis(outline.points[-1], local) if half.last else outline.points[-1]
	if not first.is_equal_approx(outline.points[0]) or not last.is_equal_approx(outline.points[-1]):
		half = half.duplicate()
		outline = outline.copy() as Outline
		outline.points[0] = first
		outline.points[-1] = last
		half.outline = outline
		state[Mirrors.HALF] = half
	state.outline = Mirrors.compose(half, state.closed, local)
	return _validated(item, state)


func create_pair(source: Node2D) -> void:
	if source is Boundary or not plugin.can_edit_canvas(source) or has_relation(source):
		return
	if not plugin.can_place(source.get_parent()):
		return
	var target: Node2D = plugin.new_item(plugin.mode_for(source))
	target.name = String(source.name) + "Mirror"
	var history := plugin.get_undo_redo()
	var previous: Variant = field.get_meta(Mirrors.PAIRS) if field.has_meta(Mirrors.PAIRS) else null
	var pairs: Dictionary = previous.duplicate() if previous else {}
	history.create_action("Object Mirror", UndoRedo.MERGE_DISABLE, field)
	editing.record_add(history, source.get_parent(), target)
	var origin := _record_id(history, source)
	var copy := _record_id(history, target)
	pairs[origin] = copy
	history.add_do_method(field, &"set_meta", Mirrors.PAIRS, pairs)
	history.add_undo_method(field, &"set_meta", Mirrors.PAIRS, previous)
	history.commit_action()
	reindex()


func create_internal(wall: Wall) -> void:
	if not plugin.can_edit_canvas(wall) or has_relation(wall):
		return
	var local := Mirrors.relative(field, wall, wall.transform)
	var half := Mirrors.new_half(wall.outline, wall.closed, local)
	if half.is_empty():
		EditorInterface.get_editor_toaster().push_toast("壁内部のミラーには、対称軸の片側にある壁を選ぶ。共有頂点は接続側の端に置く。")
		return
	editing.commit_edit("Internal Mirror", wall, {Mirrors.HALF: half})


func unlink(item: Node2D) -> void:
	if transform_problem(item):
		return
	if not has_invalid_pair(item) and item.has_meta(Mirrors.HALF):
		editing.commit_edit("Unlink Internal Mirror", item, {Mirrors.HALF: null})
		EditorInterface.edit_node(item)
		return
	if not has_relation(item):
		return
	var before: Dictionary = field.get_meta(Mirrors.PAIRS, {})
	var after := before.duplicate()
	remove_relations(after, [item])
	var history := plugin.get_undo_redo()
	history.create_action("Unlink Mirror", UndoRedo.MERGE_DISABLE, field)
	history.add_do_method(field, &"set_meta", Mirrors.PAIRS, after)
	history.add_undo_method(field, &"set_meta", Mirrors.PAIRS, before)
	history.commit_action()
	reindex()
	EditorInterface.edit_node(item)


func _identity(item: Node2D) -> String:
	if not is_instance_valid(item):
		return ""
	var id := String(item.get_meta(Mirrors.ID, ""))
	return id if _index.get(id) == item else ""


func _compatible(source: Node2D, target: Node2D) -> bool:
	return (
		source is not Boundary
		and plugin.mode_for(source) == plugin.mode_for(target)
		and not source.is_ancestor_of(target)
		and not target.is_ancestor_of(source)
		and half_for(source).is_empty()
		and half_for(target).is_empty()
	)


func _index_pairs() -> void:
	_targets.clear()
	_sources.clear()
	_invalid.clear()
	var pairs: Dictionary = field.get_meta(Mirrors.PAIRS, {})
	_pairs = pairs.duplicate()
	var counts: Dictionary[String, int]
	for id in pairs:
		var target := String(pairs[id])
		counts[target] = counts.get(target, 0) + 1
	# 編集元と反転先を兼ねるノードを含む組はすべて同期対象から外す。
	for id: String in pairs:
		var target := String(pairs[id])
		if (
			not _index.has(id)
			or not _index.has(target)
			or counts.has(id)
			or pairs.has(target)
			or counts[target] != 1
			or not _compatible(_index[id], _index[target])
		):
			if _index.has(id):
				_invalid[id] = true
			if _index.has(target):
				_invalid[target] = true
			continue
		_targets[id] = _index[target]
		_sources[target] = _index[id]


func _run_queued_index() -> void:
	if _queued_index:
		reindex()


func _on_object_edited(item: Node2D) -> void:
	if not _busy and not editing.is_applying() and is_instance_valid(field):
		if not editing.is_previewing(item):
			_transforms.accept(item)
		if _pending.is_empty():
			flush_changes.call_deferred()
		_pending[item.get_instance_id()] = item


func _isolate_outlines(wall: Wall, known: Dictionary) -> void:
	if wall.outline and known.has(wall.outline):
		wall.outline = wall.outline.copy() as Outline
	var half := half_for(wall)
	if half and half.get("outline") is Outline and known.has(half.outline):
		half = half.duplicate()
		half.outline = half.outline.copy()
		wall.set_meta(Mirrors.HALF, half)
	_remember_outlines(wall, known)


func _remember_outlines(wall: Wall, known: Dictionary) -> void:
	known[wall.outline] = true
	var half := half_for(wall)
	if half and half.get("outline") is Outline:
		known[half.outline] = true


func _disconnect_objects() -> void:
	for item in objects:
		if is_instance_valid(item):
			(item as PlayfieldObject).editor_outline = false
			(item as PlayfieldObject).edited.disconnect(_on_object_edited.bind(item))
			item.renamed.disconnect(plugin.refresh)
	objects.clear()
	_transforms.register([])


func _metadata_changed() -> bool:
	for item in objects:
		if not is_instance_valid(item):
			return true
		var item_id := item.get_instance_id()
		if (
			String(item.get_meta(Mirrors.ID, "")) != _ids.get(item_id, "")
			or (not half_for(item).is_empty()) != _halves.get(item_id, false)
		):
			return true
	return false


func _sync_parents(items: Array[Node2D]) -> void:
	var parents: Dictionary[int, bool]
	for item in items:
		var parent := item.get_parent()
		while parent:
			parents[parent.get_instance_id()] = true
			if parent == field:
				break
			parent = parent.get_parent()
	for parent_id in _parents:
		if is_instance_id_valid(parent_id) and not parents.has(parent_id):
			var parent := instance_from_id(parent_id) as Node
			if parent:
				parent.child_order_changed.disconnect(queue_reindex)
	for parent_id in parents:
		if not _parents.has(parent_id) and is_instance_id_valid(parent_id):
			var parent := instance_from_id(parent_id) as Node
			if parent:
				parent.child_order_changed.connect(queue_reindex)
	_parents = parents


func _disconnect_parents() -> void:
	for parent_id in _parents:
		if is_instance_id_valid(parent_id):
			var parent := instance_from_id(parent_id) as Node
			if parent:
				parent.child_order_changed.disconnect(queue_reindex)
	_parents.clear()


func _check_transform(item: Node2D) -> void:
	_busy = true
	var warning := _transforms.check(item)
	_busy = false
	if not warning.is_empty() and Time.get_ticks_msec() - _last_notice > 1500:
		_last_notice = Time.get_ticks_msec()
		EditorInterface.get_editor_toaster().push_toast(warning)


func _synchronize(item: Node2D, force := false) -> void:
	if item is Boundary:
		item.refresh_validity()
		return
	if _busy or has_invalid_pair(item) or editing.is_previewing(item) or transform_problem(item):
		return
	var source := source_for(item)
	if source:
		_synchronize(source, true)
		return
	var target := target_for(item)
	if not target and half_for(item).is_empty():
		_synced.erase(item.get_instance_id())
		return
	var input := Editing.snapshot(item)
	var relative := Mirrors.relative(field, item, item.transform)
	var signature := [
		input,
		relative,
		target.get_instance_id() if target else 0,
		Mirrors.parent_transform(target) if target else Transform2D.IDENTITY,
	]
	var identity := item.get_instance_id()
	var previous: Array = _synced.get(identity, [])
	if not force and previous == signature:
		return
	var state := materialize(item, input.duplicate())
	if state.is_empty():
		if previous.is_empty():
			return
		var old: Dictionary = previous[0]
		# 標準ツールを経由した変更にも、直前に成立した盤面上の配置を使う。
		var parent := Mirrors.relative(field, item, Transform2D.IDENTITY)
		if absf(parent.determinant()) < 0.000001:
			return
		state = old.duplicate()
		state.transform = parent.affine_inverse() * previous[1]
		if materialize(item, state).is_empty():
			return
		notify_invalid(item)
	_busy = true
	Editing.apply(item, state)
	_transforms.accept(item)
	if target:
		var target_state := Mirrors.object_state(field, target, item, state)
		if Transforms.rigid(target_state.transform):
			Editing.apply(target, target_state)
			_transforms.accept(target)
	_synced[identity] = [
		Editing.snapshot(item),
		Mirrors.relative(field, item, item.transform),
		signature[2],
		signature[3],
	]
	_busy = false


func _validated(item: Node2D, state: Dictionary) -> Dictionary:
	if item is Boundary and not item.prepare(state.outline).is_empty():
		return {}
	return state


func _record_id(history: EditorUndoRedoManager, item: Node2D) -> String:
	var identity := String(item.get_meta(Mirrors.ID, ""))
	if identity.is_empty():
		identity = Crypto.new().generate_random_bytes(12).hex_encode()
		history.add_do_method(item, &"set_meta", Mirrors.ID, identity)
		history.add_undo_method(item, &"remove_meta", Mirrors.ID)
	return identity
