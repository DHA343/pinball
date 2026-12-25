@tool
extends RefCounted
## Playfield Editor が使用する EditorSettings の4項目を登録・参照する設定管理クラス。

enum BypassKey {
	ALT = 0,
	SHIFT = 1,
	CTRL = 2,
}

const KEY_DIM_OPACITY: String = "playfield_editor/overlay/dim_opacity"
const KEY_SNAP_DISTANCE: String = "playfield_editor/snapping/snap_distance"
const KEY_SNAP_BYPASS_KEY: String = "playfield_editor/snapping/snap_bypass_key"
const KEY_VERTEX_GRID_STEP: String = "playfield_editor/snapping/vertex_grid_step"

const DEFAULT_DIM_OPACITY: float = 0.45
const DEFAULT_SNAP_DISTANCE: float = 14.0
const DEFAULT_SNAP_BYPASS_KEY: int = BypassKey.ALT
const DEFAULT_VERTEX_GRID_STEP: int = 8

const LEGACY_KEYS: Array[String] = [
	"playfield_editor/display/major_grid_opacity",
	"playfield_editor/display/minor_grid_opacity_ratio",
	"playfield_editor/display/minimum_grid_spacing",
	"playfield_workbench/display/major_grid_opacity",
	"playfield_workbench/display/minor_grid_opacity_ratio",
	"playfield_workbench/display/minimum_grid_spacing",
	"playfield_editor/ui/boundary_editor_location",
]

var dim_opacity: float = DEFAULT_DIM_OPACITY
var snap_distance: float = DEFAULT_SNAP_DISTANCE
var snap_bypass_key: BypassKey = BypassKey.ALT
var vertex_grid_step: int = DEFAULT_VERTEX_GRID_STEP


## EditorSettings へ4つの設定項目を登録し、現在値を読み込む。
func register(settings: EditorSettings) -> void:
	if settings == null:
		return
	for legacy_key in LEGACY_KEYS:
		if settings.has_setting(legacy_key):
			settings.erase(legacy_key)
	_register_setting(
		settings,
		KEY_DIM_OPACITY,
		DEFAULT_DIM_OPACITY,
		TYPE_FLOAT,
		PROPERTY_HINT_RANGE,
		"0.0,1.0,0.05",
	)
	_register_setting(
		settings,
		KEY_SNAP_DISTANCE,
		DEFAULT_SNAP_DISTANCE,
		TYPE_FLOAT,
		PROPERTY_HINT_RANGE,
		"4.0,64.0,1.0,suffix:px",
	)
	_register_setting(
		settings,
		KEY_SNAP_BYPASS_KEY,
		DEFAULT_SNAP_BYPASS_KEY,
		TYPE_INT,
		PROPERTY_HINT_ENUM,
		"Alt,Shift,Ctrl",
	)
	_register_setting(
		settings,
		KEY_VERTEX_GRID_STEP,
		DEFAULT_VERTEX_GRID_STEP,
		TYPE_INT,
		PROPERTY_HINT_RANGE,
		"0,128,1,suffix:px",
	)
	read(settings)


## EditorSettings から現在値を読み取って内部キャッシュを更新する。
func read(settings: EditorSettings) -> void:
	if settings == null:
		return
	if settings.has_setting(KEY_DIM_OPACITY):
		dim_opacity = clampf(float(settings.get_setting(KEY_DIM_OPACITY)), 0.0, 1.0)
	if settings.has_setting(KEY_SNAP_DISTANCE):
		snap_distance = maxf(1.0, float(settings.get_setting(KEY_SNAP_DISTANCE)))
	if settings.has_setting(KEY_SNAP_BYPASS_KEY):
		var raw: Variant = settings.get_setting(KEY_SNAP_BYPASS_KEY)
		if raw is String:
			match (raw as String).to_lower():
				"shift":
					snap_bypass_key = BypassKey.SHIFT
				"ctrl", "control":
					snap_bypass_key = BypassKey.CTRL
				_:
					snap_bypass_key = BypassKey.ALT
		else:
			var index := clampi(int(raw), BypassKey.ALT, BypassKey.CTRL)
			snap_bypass_key = index as BypassKey
	if settings.has_setting(KEY_VERTEX_GRID_STEP):
		vertex_grid_step = maxi(0, int(roundi(float(settings.get_setting(KEY_VERTEX_GRID_STEP)))))


## スナップ一時無効キーが現在押下されているかを返す。
func is_bypass_pressed(event: InputEvent = null) -> bool:
	var mod := event as InputEventWithModifiers
	if mod != null:
		match snap_bypass_key:
			BypassKey.SHIFT:
				return mod.shift_pressed
			BypassKey.CTRL:
				return mod.ctrl_pressed
			_:
				return mod.alt_pressed

	match snap_bypass_key:
		BypassKey.SHIFT:
			return Input.is_key_pressed(KEY_SHIFT)
		BypassKey.CTRL:
			return Input.is_key_pressed(KEY_CTRL)
		_:
			return Input.is_key_pressed(KEY_ALT)


## エディタの UI スケールを反映した画面上のスナップ吸着距離（px）を返す。
func get_scaled_snap_distance() -> float:
	return snap_distance * EditorInterface.get_editor_scale()


## 頂点用グリッド間隔（整数 px）が有効な場合に座標をグリッドへ丸めて返す。
func snap_vertex_to_grid(point: Vector2, bypass: bool) -> Vector2:
	if bypass or vertex_grid_step <= 0:
		return point
	return point.snapped(Vector2.ONE * float(vertex_grid_step))


func _register_setting(
	settings: EditorSettings,
	key: String,
	default_value: Variant,
	value_type: int,
	hint: int,
	hint_string: String,
) -> void:
	if not settings.has_setting(key):
		settings.set_setting(key, default_value)
	else:
		var existing: Variant = settings.get_setting(key)
		if typeof(existing) != value_type:
			settings.set_setting(key, default_value)
	settings.set_initial_value(key, default_value, false)
	(
		settings
		. add_property_info(
			{
				"name": key,
				"type": value_type,
				"hint": hint,
				"hint_string": hint_string,
			}
		)
	)
