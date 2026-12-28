---
paths:
  - gameplay/attacks/
  - gameplay/combat/
  - gameplay/enemies/
  - gameplay/pickups/
  - gameplay/session/
---

# 更新方式の分離と Hitbox・Node Group による自律化

## 決定

`0001` の命中判定方針および `0015` の `Array[Hurtbox]` 入力統一を見直し、シミュレーション更新と被弾判定・対象探索を各要素の自律処理へ分離する。

- **更新方式の線引き**: サブステップ分割と厳密な更新順が必要な `Playfield`（`Flipper` など）と `Ball` 関連（`BallCombat`・リスポーン待機）のみ `GameSession.advance()` で一括制御し、`EnemyCrowd`・`EnemySpawner`・`PickupSpawner`・`Shockwave`・`Projectile`（`Seeker`）は各ノードの `_physics_process()` で自律更新する。
- **`Hitbox`（`Area2D`）と `CircleSweep` の棲み分け**: 通常の攻撃（`Projectile` / `Seeker` / `Shockwave`）は薄い検出器 `Hitbox`（`area_entered` → `hurtbox_detected`）で自律的に接触を検知し、ヒット規則は各攻撃側が持つ。高速かつ 1 フレーム内にサブステップ折れ線移動を行う `BallCombat` のみ、`CircleSweep` による連続掃引を維持する。
- **Node Group による自律参照**: `GameSession` からの `Array[Enemy]` / `Array[Hurtbox]` 配布を廃止し、`Enemy.GROUP_NAME`（`&"enemies"`）と `Hurtbox.GROUP_NAME`（`&"hurtboxes"`）を導入して `Enemy.get_active()`・`Hurtbox.get_active()` でアクティブ個体を取得する。
- **`Hurtbox.monitorable` と `active` の同期**: `Hurtbox` は `monitorable = true` で物理空間に参加し、`active` 変更時に `set_deferred(&"monitorable", active)` で同期する。出現中無敵のように重なりを維持しつつ被弾を拒否する状態は、`0001` と同じく `active = true` のままゲーム側（`can_receive_hit()`）で制御する。

## 理由と前提

- 全要素を `GameSession.advance()` に集約するとセッションの責務が肥大化し、攻撃や敵の追加ごとに上位の更新ループと依存を増やすことになる。
- `Area2D.area_entered` は重なり継続中に再発火しないため、「出現中の敵など被弾を拒否した相手に対して重なりが続く限り再試行しない」仕様（`0001`）を専用状態なしで満たせる。
- 更新分離と `Area2D` 化に伴い、以下の挙動差は前提として許容する。
  - 敵移動（既定 `30.0 px/s`）と判定の 1 物理フレーム差（`process_physics_priority` 等の暗黙な優先度制御は導入しない）。
  - 極端な高速設定や極小の敵に対する `Projectile` / `Seeker` の 1 物理フレームすり抜け可能性。
  - `Shockwave` が終了フレームで拡大した最終半径の物理反映が次フレームになる同期差。
