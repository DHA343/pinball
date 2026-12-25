@tool
class_name PlayfieldElement
extends Node2D
## Playfield 直下に配置される盤面要素の共通基底クラス。


## 衝突形状や内部幾何データを構築する。
func build() -> void:
	pass


## 構築済みの形状・設定が有効な状態であるかを返す。
func is_valid() -> bool:
	return true
