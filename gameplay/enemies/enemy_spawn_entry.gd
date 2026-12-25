class_name EnemySpawnEntry
extends Resource

@export var enabled: bool = true
@export var enemy_scene: PackedScene
## 複数エントリ間の相対的な抽選重み。0 以下は定期生成の対象外となる。
@export_range(0.0, 100.0, 0.1) var weight: float = 1.0
