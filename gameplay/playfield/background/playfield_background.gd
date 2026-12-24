@tool
extends CanvasLayer
## Playfield が公開する内側ポリゴンと境界外接矩形を参照して盤面内外の背景を描画する。

@export var playfield: Playfield

@export_group("Appearance")
@export var checker_material: ShaderMaterial
@export var outside_material: ShaderMaterial

var _cached_bounds: Rect2

@onready var _outside: ColorRect = $Outside
@onready var _inside: Polygon2D = $Inside


func _ready() -> void:
	_inside.material = checker_material
	_outside.material = outside_material
	_outside.color = Color.WHITE
	if not _outside.resized.is_connected(_update_outside_shader):
		_outside.resized.connect(_update_outside_shader)
	if Engine.is_editor_hint() and playfield != null:
		_refresh_once_in_editor.call_deferred()


## 指定した構築済み Playfield の空間データを読み取って背景表示を更新する。
func refresh(target_field: Playfield = playfield) -> void:
	playfield = target_field
	if playfield == null:
		_inside.polygon = PackedVector2Array()
		_cached_bounds = Rect2()
		return

	var interior := playfield.get_interior_polygon()
	_inside.transform = Transform2D.IDENTITY
	_inside.polygon = interior
	_cached_bounds = playfield.get_boundary_bounds()
	_update_outside_shader()


func _refresh_once_in_editor() -> void:
	if not is_inside_tree() or playfield == null:
		return
	playfield.build()
	refresh(playfield)


func _update_outside_shader() -> void:
	if not _cached_bounds.has_area() or _outside == null:
		return
	var view := _outside.get_rect()
	_outside.set_instance_shader_parameter("half_width", _cached_bounds.size.x * 0.5)
	(
		_outside
		. set_instance_shader_parameter(
			"view_left",
			view.position.x - _cached_bounds.get_center().x,
		)
	)
	_outside.set_instance_shader_parameter("view_width", view.size.x)
