@tool
class_name Playfield
extends Node2D

signal boundaries_changed

const Flipper = preload("res://experiments/playfield/flippers/flipper.gd")

var _boundaries: Array[Node2D] = []
var _flippers: Array[Flipper] = []


func register_flipper(item: Flipper) -> void:
	_flippers.append(item)


func unregister_flipper(item: Flipper) -> void:
	_flippers.erase(item)


func get_flippers() -> Array[Flipper]:
	return _flippers.duplicate()


func register_boundary(node: Node2D) -> void:
	_boundaries.append(node)
	boundaries_changed.emit()


func unregister_boundary(node: Node2D) -> void:
	_boundaries.erase(node)
	boundaries_changed.emit()


func has_boundary() -> bool:
	return not _boundaries.is_empty()


func get_boundary() -> Node2D:
	if _boundaries.size() != 1 or _boundaries[0].get_parent() != self:
		return null
	return _boundaries[0]
