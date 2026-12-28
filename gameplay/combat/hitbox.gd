class_name Hitbox
extends Area2D
## Hurtbox への接触を検知してシグナルで通知する薄い検出器。

signal hurtbox_detected(hurtbox: Hurtbox)


func _ready() -> void:
	collision_layer = 0
	collision_mask = PhysicsLayers.HURTBOX
	monitorable = false
	area_entered.connect(_on_area_entered)


func _on_area_entered(area: Area2D) -> void:
	var hurtbox := area as Hurtbox
	if hurtbox != null and hurtbox.is_active():
		hurtbox_detected.emit(hurtbox)
