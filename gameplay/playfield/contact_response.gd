class_name ContactResponse
extends RefCounted
## 盤面パーツがボールへ返す純粋な接触作用データ。

enum Mode {
	BOUNCE,
	LAUNCH,
}

var mode: Mode = Mode.BOUNCE
var restitution: float = 0.0
var min_normal_speed: float = 0.0
var surface_velocity: Vector2 = Vector2.ZERO
var launch_velocity: Vector2 = Vector2.ZERO
var ignore_after_contact: bool = false
var is_active_strike: bool = false
