class_name BallCombat
extends Node
## Ball が公開する経由点列と接触イベントを参照し、敵への被弾判定・ノックバック状態・ヒット音を処理する。

signal knockback_active_changed(active: bool)

@export_range(0.0, 2.0, 0.01, "suffix:s") var flip_knockback_duration: float = 0.38
@export_range(0.0, 100.0, 1.0) var damage: float = 20.0
## 座標の3倍化で衝突速度も3倍になるため、速度あたりのダメージは1/3にする。
@export_range(0.0, 0.033333, 0.000333) var damage_per_speed: float = 0.005 / 3.0
@export_range(0.0, 3000.0, 30.0, "suffix:px/s") var knockback: float = 300.0
@export_range(0.0, 2.0, 0.05) var knockback_per_speed: float = 0.2
@export var hit_sound: SoundCue

var _ball: Ball
var _sweep: CircleSweep = CircleSweep.new()
var _step_contacts: Array[BallContact] = []
var _physics_time: float = 0.0
var _knockback_expires_at: float = -INF
var _knockback_active: bool = false


func _exit_tree() -> void:
	_disconnect_ball()


## 監視対象の Ball を接続し、被弾履歴とノックバック状態を初期化する。
func setup(target_ball: Ball) -> void:
	_disconnect_ball()
	_ball = target_ball
	if _ball != null:
		_ball.collided.connect(_on_ball_collided)
		_ball.repositioned.connect(reset)
		_ball.despawned.connect(reset)
	reset()


## 接触追跡履歴と打球ノックバック状態を初期化する。
func reset() -> void:
	_sweep.clear()
	_step_contacts.clear()
	_physics_time = 0.0
	_knockback_expires_at = -INF
	_sync_knockback_state()


## 当該物理フレームの Ball 経由点列に沿って有効な Hurtbox 群とのスイープ被弾判定を行う。
func resolve_step(frame_delta: float) -> void:
	if _ball == null or not _ball.is_active or frame_delta <= 0.0:
		_step_contacts.clear()
		_sync_knockback_state()
		return

	var hurtboxes := Hurtbox.get_active(get_tree())
	var waypoints := _ball.get_waypoints()
	var contact_cursor := 0

	for seg_index in range(waypoints.size() - 1):
		var start_wp := waypoints[seg_index]
		var end_wp := waypoints[seg_index + 1]

		while (
			contact_cursor < _step_contacts.size()
			and _step_contacts[contact_cursor].time_ratio <= start_wp.time_ratio + 0.000001
		):
			_apply_contact_event(_step_contacts[contact_cursor], frame_delta)
			contact_cursor += 1

		var segment_vector := end_wp.position - start_wp.position
		var duration_ratio := end_wp.time_ratio - start_wp.time_ratio
		var impact_speed := (
			segment_vector.length() / (duration_ratio * frame_delta)
			if duration_ratio > 0.000001
			else _ball.velocity.length()
		)
		var fallback_dir := (
			segment_vector.normalized()
			if not segment_vector.is_zero_approx()
			else _ball.velocity.normalized()
		)

		for hit: CircleSweep.Contact in (
			_sweep
			. detect(
				start_wp.position,
				end_wp.position,
				_ball.radius,
				hurtboxes,
			)
		):
			if not is_instance_valid(hit.hurtbox):
				continue
			var hit_ratio := lerpf(start_wp.time_ratio, end_wp.time_ratio, hit.fraction)
			var hit_time := _physics_time + hit_ratio * frame_delta
			var reaction := (
				HitData.Reaction.KNOCKBACK
				if hit_time < _knockback_expires_at
				else HitData.Reaction.STAGGER
			)
			var direction := -hit.normal if hit.normal != Vector2.ZERO else fallback_dir
			var impulse := direction * (knockback + impact_speed * knockback_per_speed)
			var hit_data := (
				HitData
				. new(
					_ball,
					damage + impact_speed * damage_per_speed,
					hit.point,
					reaction,
					impulse,
				)
			)
			if hit.hurtbox.receive_hit(hit_data) and hit_sound != null:
				Sound.request(SoundRequest.new(hit_sound, hit.point, _ball))

	while contact_cursor < _step_contacts.size():
		_apply_contact_event(_step_contacts[contact_cursor], frame_delta)
		contact_cursor += 1

	_step_contacts.clear()
	_physics_time += frame_delta
	_sync_knockback_state()


func _on_ball_collided(contact: BallContact) -> void:
	_step_contacts.append(contact)


func _apply_contact_event(contact: BallContact, frame_delta: float) -> void:
	if contact.is_active_strike:
		_knockback_expires_at = (
			_physics_time + contact.time_ratio * frame_delta + flip_knockback_duration
		)
	else:
		_knockback_expires_at = -INF


func _sync_knockback_state() -> void:
	var active := _ball != null and _ball.is_active and _physics_time < _knockback_expires_at
	if _knockback_active == active:
		return
	_knockback_active = active
	knockback_active_changed.emit(_knockback_active)


func _disconnect_ball() -> void:
	if is_instance_valid(_ball):
		_ball.collided.disconnect(_on_ball_collided)
		_ball.repositioned.disconnect(reset)
		_ball.despawned.disconnect(reset)
	_ball = null
