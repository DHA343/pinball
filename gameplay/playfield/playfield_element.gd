@tool
class_name PlayfieldElement
extends StaticBody2D
## Playfield 直下に配置される物理要素の共通基底クラス。


## Transform2D が拡大縮小やせん断を含まない剛体変換であるかを判定する。
static func has_rigid_transform(xform: Transform2D) -> bool:
	return (
		xform.is_finite()
		and xform.x.is_normalized()
		and xform.y.is_equal_approx(Vector2(-xform.x.y, xform.x.x))
	)


## 衝突形状と内部幾何データを構築する。
func build() -> void:
	pass


## 構築済みの形状・設定が有効な状態であるかを返す。
func is_valid() -> bool:
	return true


## ボールとの接触時に呼び出される単一窓口。
func on_ball_contact(
	_ball: Ball,
	_point: Vector2,
	_normal: Vector2,
	_incoming_velocity: Vector2,
	_shape_index: int,
) -> void:
	pass


## ローカル座標系における静的占有ポリゴン配列を返す。静的障害物でない要素は空配列を返す。
func get_static_obstacle_polygons() -> Array[PackedVector2Array]:
	return []
