class_name TargetSteering
extends EnemySteering

const HEAD_ON_DOT_THRESHOLD: float = 0.98

@export_range(0.0, 600.0, 15.0, "suffix:px/s") var move_speed: float = 120.0


func compute_desired_velocity(_delta: float) -> Vector2:
	if move_speed <= 0.0 or _enemy == null or not is_instance_valid(_target):
		return Vector2.ZERO
	var to_target := _target.global_position - _enemy.center_position
	if to_target.length_squared() < 0.0001:
		return Vector2.ZERO
	var desired_dir := to_target.normalized()
	var contact_normal := _enemy.get_last_contact_normal()
	if (
		not contact_normal.is_zero_approx()
		and desired_dir.dot(contact_normal) < -HEAD_ON_DOT_THRESHOLD
	):
		# 円形障害物などへの正面衝突でスライド成分が消えて停止するのを避ける（水平面の迂回は対象外）。
		var slid := desired_dir.slide(contact_normal)
		var tangent := Vector2(-contact_normal.y, contact_normal.x)
		var tangent_proj := slid.dot(tangent)
		var side: float
		if not is_zero_approx(tangent_proj):
			side = signf(tangent_proj)
		else:
			side = 1.0 if (_enemy.get_instance_id() & 1) == 0 else -1.0
		desired_dir = tangent * side
	return desired_dir * move_speed


func get_max_speed() -> float:
	return move_speed
