@tool
class_name PassSourceContext
extends RefCounted
## パスの入力ソースは、PostProcessing が再構築されるかシーンツリーを離れるまで有効。
## 先行パスは実行順に並び、入力ソースと同じ CanvasLayer に属するものだけを含む。

var main_viewport: Viewport
var layer_index: int
var preceding_passes: Array[Pass]

var _enabled_check: Callable


func _init(
	viewport: Viewport,
	layer: int,
	passes: Array[Pass],
	enabled_check: Callable,
) -> void:
	main_viewport = viewport
	layer_index = layer
	preceding_passes = passes
	preceding_passes.make_read_only()
	_enabled_check = enabled_check


func is_enabled() -> bool:
	return _enabled_check.is_valid() and _enabled_check.call()


class Pass:
	extends RefCounted
	## マテリアルを共有し、パラメーターの変更を入力ソースの再描画にも反映する。
	var material: ShaderMaterial

	var _enabled_check: Callable


	func _init(pass_material: ShaderMaterial, enabled_check: Callable) -> void:
		material = pass_material
		_enabled_check = enabled_check


	func is_enabled() -> bool:
		return _enabled_check.is_valid() and _enabled_check.call()
