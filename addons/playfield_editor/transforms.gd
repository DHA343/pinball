@tool
extends RefCounted

const Boundary = preload("res://gameplay/playfield/boundary/playfield_boundary.gd")


class State:
	var accepted: Transform2D
	var has_accepted := false
	var repairs: Array[Transform2D] = []
	var problem_id := 0


var _states: Dictionary[int, State]


static func rigid(value: Transform2D) -> bool:
	return (
		value.is_finite()
		and value.x.is_normalized()
		and (value.y.is_equal_approx(Vector2(-value.x.y, value.x.x)))
	)


static func valid(item: Node2D) -> bool:
	if item is Boundary:
		return not item.top_level and item.transform.is_equal_approx(Transform2D.IDENTITY)
	return rigid(item.transform)


static func problem(node: CanvasItem) -> CanvasItem:
	while node:
		if node is Boundary and not valid(node):
			return node
		if not rigid(node.get_transform()):
			return node
		if node.is_set_as_top_level():
			break
		node = node.get_parent() as CanvasItem
	return null


func register(items: Array[Node2D]) -> void:
	var current: Dictionary[int, State]
	for item in items:
		var id := item.get_instance_id()
		if _states.has(id):
			current[id] = _states[id]
		else:
			var state := State.new()
			if not valid(item):
				state.repairs.append(item.transform)
			current[id] = state
	_states = current


func accept(item: Node2D) -> void:
	var state := _states.get(item.get_instance_id()) as State
	if state and valid(item):
		state.accepted = item.transform
		state.has_accepted = true


func history_changed(item: Node2D, undoing: bool) -> void:
	var state := _states.get(item.get_instance_id()) as State
	if not state:
		return
	if valid(item):
		accept(item)
		return
	# scale と skew を別々に直す場合、途中の状態にも Undo で戻れるようにする。
	if undoing:
		for previous in state.repairs:
			if item.transform.is_equal_approx(previous):
				state.has_accepted = false
				return
	elif not state.has_accepted and not state.repairs.has(item.transform):
		state.repairs.append(item.transform)


func check(item: Node2D) -> String:
	var state := _states[item.get_instance_id()]
	if valid(item):
		accept(item)
	elif state.has_accepted and (item is not Boundary or not item.top_level):
		item.apply_transform(state.accepted)
		if item is Boundary:
			return "外周の Transform は固定。頂点を編集して位置を変更する"
		return "%s の拡大縮小・せん断を取り消した。寸法は形状から変更する" % item.name
	var issue := problem(item)
	var id := issue.get_instance_id() if issue else 0
	var changed := state.problem_id != id
	state.problem_id = id
	if issue and changed:
		return "%s の変形により編集とミラー同期を停止" % issue.get_path()
	return ""
