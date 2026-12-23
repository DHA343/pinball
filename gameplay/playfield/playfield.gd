@tool
class_name Playfield
extends Node2D

signal boundaries_changed
signal bumper_hit(bumper: StaticBody2D, point: Vector2)

const Flipper = preload("res://gameplay/playfield/flippers/flipper.gd")

var layout_revision: int = 0
var _boundaries: Array[Node2D] = []
var _flippers: Array[Flipper] = []
var _bumpers: Array[StaticBody2D] = []
var _walls: Array[StaticBody2D] = []


func register_flipper(item: Flipper) -> void:
	_flippers.append(item)
	if Engine.is_editor_hint():
		item.edited.connect(_mark_layout_changed)
	_mark_layout_changed()


func unregister_flipper(item: Flipper) -> void:
	if item.edited.is_connected(_mark_layout_changed):
		item.edited.disconnect(_mark_layout_changed)
	_flippers.erase(item)
	_mark_layout_changed()


func get_flippers() -> Array[Flipper]:
	return _flippers.duplicate()


func register_bumper(item: StaticBody2D) -> void:
	_bumpers.append(item)
	if Engine.is_editor_hint():
		item.edited.connect(_mark_layout_changed)
	item.hit.connect(_on_bumper_hit.bind(item))
	_mark_layout_changed()


func unregister_bumper(item: StaticBody2D) -> void:
	if item.edited.is_connected(_mark_layout_changed):
		item.edited.disconnect(_mark_layout_changed)
	var handler := _on_bumper_hit.bind(item)
	if item.hit.is_connected(handler):
		item.hit.disconnect(handler)
	_bumpers.erase(item)
	_mark_layout_changed()


func get_bumpers() -> Array[StaticBody2D]:
	return _bumpers.duplicate()


func register_wall(item: StaticBody2D) -> void:
	_walls.append(item)
	if Engine.is_editor_hint():
		item.edited.connect(_mark_layout_changed)
	_mark_layout_changed()


func unregister_wall(item: StaticBody2D) -> void:
	if item.edited.is_connected(_mark_layout_changed):
		item.edited.disconnect(_mark_layout_changed)
	_walls.erase(item)
	_mark_layout_changed()


func get_walls() -> Array[StaticBody2D]:
	return _walls.duplicate()


func register_boundary(node: Node2D) -> void:
	_boundaries.append(node)
	if node.has_signal(&"area_changed"):
		node.area_changed.connect(_mark_layout_changed)
	_mark_layout_changed()
	boundaries_changed.emit()


func unregister_boundary(node: Node2D) -> void:
	if node.has_signal(&"area_changed") and node.area_changed.is_connected(_mark_layout_changed):
		node.area_changed.disconnect(_mark_layout_changed)
	_boundaries.erase(node)
	_mark_layout_changed()
	boundaries_changed.emit()


func has_boundary() -> bool:
	return not _boundaries.is_empty()


func get_boundary() -> Node2D:
	if _boundaries.size() != 1 or _boundaries[0].get_parent() != self:
		return null
	return _boundaries[0]


func _on_bumper_hit(point: Vector2, bumper: StaticBody2D) -> void:
	bumper_hit.emit(bumper, point)


func _mark_layout_changed() -> void:
	layout_revision += 1
