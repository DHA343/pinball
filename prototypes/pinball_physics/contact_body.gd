## 静的パーツ共通の接触受け口。ShapeOwner ごとに接触ハンドラを登録する。
extends StaticBody2D

const BallVelocityScript = preload("ball_velocity.gd")

var _handlers: Dictionary[int, Callable] = {}


## 単一の形状と接触ハンドラ (velocity, point, normal) を登録する。
func register_shape(shape: Shape2D, handler: Callable) -> void:
	assert(shape != null, "shape must not be null.")
	assert(handler.is_valid(), "handler must be valid.")
	var owner_id := create_shape_owner(self)
	shape_owner_add_shape(owner_id, shape)
	_handlers[owner_id] = handler


## 複数の形状に共通の接触ハンドラ (velocity, point, normal) を登録する。
func register_shapes(shapes: Array[Shape2D], handler: Callable) -> void:
	assert(handler.is_valid(), "handler must be valid.")
	if shapes.is_empty():
		return

	var owner_id := create_shape_owner(self)
	for shape in shapes:
		assert(shape != null, "shape must not be null.")
		shape_owner_add_shape(owner_id, shape)
	_handlers[owner_id] = handler


func clear_shapes() -> void:
	for owner_id: int in _handlers.keys():
		remove_shape_owner(owner_id)
	_handlers.clear()


func handle_contact(
	shape_index: int,
	velocity: BallVelocityScript,
	point: Vector2,
	normal: Vector2,
) -> void:
	var owner_id := shape_find_owner(shape_index)
	assert(_handlers.has(owner_id), "No contact handler registered for shape index.")
	_handlers[owner_id].call(velocity, point, normal)
