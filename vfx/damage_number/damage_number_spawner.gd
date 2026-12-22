class_name DamageNumberSpawner
extends Node2D

const CAPACITY: int = 100
const WARNING_COOLDOWN_MSEC: int = 5000

@export var damage_number_scene: PackedScene

var _available: Array[DamageNumber] = []
## 表示を開始した順に保持する。
var _active: Array[DamageNumber] = []
var _replacements: int = 0
var _unreported_replacements: int = 0
var _next_warning_msec: int = 0


func _ready() -> void:
	set_process(false)
	if damage_number_scene == null:
		push_error("damage_number_scene is not assigned.")
		return

	for _index in CAPACITY:
		var instance := damage_number_scene.instantiate()
		var number := instance as DamageNumber
		if number == null:
			push_error("damage_number_scene must have a DamageNumber root node.")
			if instance != null:
				instance.free()
			return
		number.finished.connect(_on_number_finished.bind(number))
		add_child(number)
		_available.append(number)


func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	if now >= _next_warning_msec:
		_warn_replacements(now)


func spawn(damage: float, hit_position: Vector2, knockback_velocity: Vector2) -> void:
	if damage <= 0.0 or (_available.is_empty() and _active.is_empty()):
		return

	var replaces_oldest := _available.is_empty()
	var number: DamageNumber = _active.pop_front() if replaces_oldest else _available.pop_back()
	_active.append(number)
	number.global_position = hit_position
	number.launch(damage, knockback_velocity)
	if replaces_oldest:
		_record_replacement()


func _on_number_finished(number: DamageNumber) -> void:
	_active.erase(number)
	_available.append(number)


func _record_replacement() -> void:
	_replacements += 1
	_unreported_replacements += 1
	var now := Time.get_ticks_msec()
	if now >= _next_warning_msec:
		_warn_replacements(now)
	else:
		set_process(true)


func _warn_replacements(now: int) -> void:
	var unreported := _unreported_replacements
	_unreported_replacements = 0
	_next_warning_msec = now + WARNING_COOLDOWN_MSEC
	set_process(false)
	push_warning(
		(
			"Damage number pool overflow (capacity %d): %d replacement(s) since the last warning, %d total."
			% [CAPACITY, unreported, _replacements]
		)
	)
