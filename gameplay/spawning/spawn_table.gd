class_name SpawnTable
extends RefCounted

var _entries: Array[SpawnEntry] = []
var _total_weight: float = 0.0


func rebuild(entries: Array[SpawnEntry]) -> void:
	_entries.clear()
	_total_weight = 0.0
	for entry: SpawnEntry in entries:
		if entry == null or not entry.enabled or entry.scene == null:
			continue
		_entries.append(entry)
		_total_weight += maxf(entry.weight, 0.0)


func is_empty() -> bool:
	return _entries.is_empty()


func get_entries() -> Array[SpawnEntry]:
	return _entries.duplicate()


func pick_weighted() -> SpawnEntry:
	if _entries.is_empty() or _total_weight <= 0.0:
		return null
	var roll := randf() * _total_weight
	var accumulated := 0.0
	for entry: SpawnEntry in _entries:
		var entry_weight := maxf(entry.weight, 0.0)
		if entry_weight <= 0.0:
			continue
		accumulated += entry_weight
		if roll <= accumulated:
			return entry
	for index in range(_entries.size() - 1, -1, -1):
		if _entries[index].weight > 0.0:
			return _entries[index]
	return null


func resolve(index: int = -1) -> SpawnEntry:
	if _entries.is_empty():
		return null
	if index >= 0 and index < _entries.size():
		return _entries[index]
	var picked := pick_weighted()
	return picked if picked != null else _entries[0]
