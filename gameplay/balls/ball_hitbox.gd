class_name BallHitbox
extends Node
## Ball の経由点列に沿って Hurtbox を連続掃引検出し、接触イベントを通知する。

signal hurtbox_detected(attacker: Ball, contact: CircleSweep.Contact, impact_speed: float)

var _ball: Ball
var _sweep: CircleSweep = CircleSweep.new()


## 監視対象の Ball を関連付け、接触追跡履歴を初期化する。
func configure(owner_ball: Ball) -> void:
	_ball = owner_ball
	reset()


## 接触追跡履歴を初期化する。
func reset() -> void:
	_sweep.clear()


## 当該物理フレームの経由点列に沿って有効な Hurtbox 群との掃引検出を行う。
func resolve_step(waypoints: Array[BallWaypoint], frame_delta: float) -> void:
	if _ball == null or not _ball.is_active or frame_delta <= 0.0:
		return

	var hurtboxes := Hurtbox.get_active(get_tree())
	for seg_index in range(waypoints.size() - 1):
		var start_wp := waypoints[seg_index]
		var end_wp := waypoints[seg_index + 1]
		var segment_vector := end_wp.position - start_wp.position
		var duration_ratio := end_wp.time_ratio - start_wp.time_ratio
		var impact_speed := (
			segment_vector.length() / (duration_ratio * frame_delta)
			if duration_ratio > 0.000001
			else _ball.velocity.length()
		)

		for contact in _sweep.detect(start_wp.position, end_wp.position, _ball.radius, hurtboxes):
			if not is_instance_valid(contact.hurtbox):
				continue
			hurtbox_detected.emit(_ball, contact, impact_speed)
