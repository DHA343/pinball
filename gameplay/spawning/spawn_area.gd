@tool
class_name SpawnArea
extends Node2D

## 矩形の配置はプレイフィールドと独立して設定する。座標は矩形の中心を示す。
@export var size: Vector2 = Vector2(600.0, 96.0):
	set(value):
		size = value.max(Vector2.ZERO)
		queue_redraw()
@export var editor_color: Color = Color(0.25, 0.7, 0.45):
	set(value):
		editor_color = value
		queue_redraw()


func _draw() -> void:
	if Engine.is_editor_hint():
		var rectangle := Rect2(-size * 0.5, size)
		draw_rect(rectangle, Color(editor_color, 0.08))
		draw_rect(rectangle, Color(editor_color, 0.7), false, 3.0)


func fits(radius: float) -> bool:
	return radius >= 0.0 and minf(size.x, size.y) >= radius * 2.0


func random_point(radius: float) -> Vector2:
	var clamped := maxf(radius, 0.0)
	var half := (size * 0.5 - Vector2.ONE * clamped).max(Vector2.ZERO)
	return to_global(Vector2(randf_range(-half.x, half.x), randf_range(-half.y, half.y)))


func find_point(
	radius: float,
	can_place: Callable = Callable(),
	max_attempts: int = 16,
) -> SampleResult:
	if not fits(radius) or max_attempts <= 0:
		return SampleResult.new(false, Vector2.ZERO)
	for _attempt in max_attempts:
		var point := random_point(radius)
		if can_place.is_valid() and not can_place.call(point, radius):
			continue
		return SampleResult.new(true, point)
	return SampleResult.new(false, Vector2.ZERO)


class SampleResult:
	var found: bool
	var point: Vector2

	func _init(did_find: bool, sample_point: Vector2) -> void:
		found = did_find
		point = sample_point
