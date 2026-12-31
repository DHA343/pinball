@tool
class_name ContactBody
extends StaticBody2D
## 盤面要素が所有する静的衝突ボディ。ShapeOwner ごとに接触ハンドラを保持する。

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


## 登録済みの全衝突形状と接触ハンドラを削除する。
func clear_shapes() -> void:
	for owner_id in get_shape_owners():
		remove_shape_owner(owner_id)
	_handlers.clear()


## 衝突した形状インデックスに対応する接触ハンドラを実行する。
func handle_contact(
	shape_index: int,
	velocity: BallVelocity,
	point: Vector2,
	normal: Vector2,
) -> void:
	var owner_id := shape_find_owner(shape_index)
	assert(_handlers.has(owner_id), "No contact handler registered for shape index.")
	_handlers[owner_id].call(velocity, point, normal)
