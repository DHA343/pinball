@tool
class_name ContactBody
extends StaticBody2D
## 盤面要素が所有する静的衝突ボディ。ShapeOwner ごとに ContactResponse を保持する。

signal contacted(point: Vector2)

var _responses: Dictionary[int, ContactResponse] = {}


## 登録済みの全衝突形状と ContactResponse を削除する。
func clear_shapes() -> void:
	for owner_id in get_shape_owners():
		remove_shape_owner(owner_id)
	_responses.clear()


## 単一形状と ContactResponse を新規 ShapeOwner へ登録して owner_id を返す。
func register_shape(shape: Shape2D, response: ContactResponse) -> int:
	var owner_id := create_shape_owner(self)
	shape_owner_add_shape(owner_id, shape)
	_responses[owner_id] = response
	return owner_id


## 複数形状と共通の ContactResponse を1つの ShapeOwner へ登録して owner_id を返す。
func register_shapes(shapes: Array[Shape2D], response: ContactResponse) -> int:
	var owner_id := create_shape_owner(self)
	for shape in shapes:
		shape_owner_add_shape(owner_id, shape)
	_responses[owner_id] = response
	return owner_id


## 衝突した形状インデックスに対応する ContactResponse を返し、contacted シグナルを発火する。
func on_contact(shape_index: int, point: Vector2) -> ContactResponse:
	var owner_id := shape_find_owner(shape_index)
	var response: ContactResponse = _responses.get(owner_id, null)
	contacted.emit(point)
	return response
