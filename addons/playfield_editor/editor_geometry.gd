@tool
extends RefCounted
## PlayfieldEditor 専用の円弧・bulge 補助計算。


## 弦の両端と通過点から円弧の bulge（-1.0〜1.0）を算出する。
static func bulge_through_point(a: Vector2, b: Vector2, point: Vector2) -> float:
	var chord := b - a
	if chord.is_zero_approx():
		return 0.0
	return clampf(chord.cross(point - a) * 2.0 / chord.length_squared(), -1.0, 1.0)


## 弦の両端と bulge で定義される円弧上の補間点（t: 0.0〜1.0）を返す。
static func arc_point(a: Vector2, b: Vector2, bulge: float, t: float) -> Vector2:
	if absf(bulge) < PlayfieldGeometry.ARC_EPSILON or a.is_equal_approx(b) or t <= 0.0 or t >= 1.0:
		return a.lerp(b, clampf(t, 0.0, 1.0))
	var origin := PlayfieldGeometry.arc_center(a, b, bulge)
	return origin + (a - origin).rotated(-4.0 * atan(bulge) * t)


## 円弧を比率 t で分割した部分円弧の bulge を返す。
static func split_bulge(bulge: float, t: float) -> float:
	return tan(atan(bulge) * t)
