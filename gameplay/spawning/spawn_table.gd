class_name SpawnTable
extends RefCounted

var _entries: Array[SpawnEntry] = []
var _weights: PackedFloat32Array = PackedFloat32Array()
var _total_weight: float = 0.0


func rebuild(entries: Array[SpawnEntry]) -> void:
	_entries.clear()
	_weights.clear()
	_total_weight = 0.0
	for entry: SpawnEntry in entries:
		if entry == null or not entry.enabled or entry.scene == null:
			continue
		var entry_weight := maxf(entry.weight, 0.0)
		_entries.append(entry)
		_weights.append(entry_weight)
		_total_weight += entry_weight


func is_empty() -> bool:
	return _entries.is_empty()


func has_weighted_entries() -> bool:
	return _total_weight > 0.0


func get_entries() -> Array[SpawnEntry]:
	return _entries.duplicate()


func pick_weighted() -> SpawnEntry:
	if _entries.is_empty() or _total_weight <= 0.0:
		return null
	var roll := randf() * _total_weight
	var accumulated := 0.0
	for index in _entries.size():
		var entry_weight := _weights[index]
		if entry_weight <= 0.0:
			continue
		accumulated += entry_weight
		if roll <= accumulated:
			return _entries[index]
	for index in range(_entries.size() - 1, -1, -1):
		if _weights[index] > 0.0:
			return _entries[index]
	return null


## index は有効エントリ一覧の添字。
## 負の場合は重み付き抽選（すべて重み 0 の場合は先頭有効エントリ）を返し、正の範囲外は null を返す。
func resolve(index: int = -1) -> SpawnEntry:
	if _entries.is_empty():
		return null
	if index >= 0:
		return _entries[index] if index < _entries.size() else null
	else:
		var picked := pick_weighted()
		return picked if picked != null else _entries[0]
