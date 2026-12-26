class_name BallContact
extends RefCounted
## 1回の衝突解決につき1回通知される純粋な物理事実データ。

var collider: Object
var point: Vector2
var normal: Vector2
var velocity_before: Vector2
var velocity_after: Vector2
var time_ratio: float
var is_active_strike: bool


func _init(
	hit_collider: Object,
	hit_point: Vector2,
	hit_normal: Vector2,
	before: Vector2,
	after: Vector2,
	ratio: float,
	active_strike: bool = false,
) -> void:
	collider = hit_collider
	point = hit_point
	normal = hit_normal
	velocity_before = before
	velocity_after = after
	time_ratio = ratio
	is_active_strike = active_strike
