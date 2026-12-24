class_name OpenEdge
extends RefCounted
## Boundary に設定された壁がない辺の端点と外向き法線を表す幾何データ。

var start: Vector2
var end: Vector2
var outward_normal: Vector2


func _init(
	edge_start: Vector2 = Vector2.ZERO,
	edge_end: Vector2 = Vector2.ZERO,
	normal: Vector2 = Vector2.ZERO,
) -> void:
	start = edge_start
	end = edge_end
	outward_normal = normal


## 指定した剛体変換を適用した新しい OpenEdge を返す。
func transformed(xform: Transform2D) -> OpenEdge:
	return (
		OpenEdge
		. new(
			xform * start,
			xform * end,
			xform.basis_xform(outward_normal).normalized(),
		)
	)
