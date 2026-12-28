---
paths:
  - gameplay/balls/
  - gameplay/combat/
  - gameplay/playfield/
  - gameplay/session/
---

# Ball のコンポジション化と GameSession 仲介の解消

## 決定

`0019` で残っていた `GameSession` による `BallCombat` と `Ball` の仲介を廃止し、`Ball` を `Enemy` と同じ親発見型の子ノードコンポジション構成へ再編する。

- **シーン構成の整理（`gameplay/balls/`）**: `Ball` 配下を `Motion`（`BallMotion`）・`Hitbox`（`BallHitbox`）・`Visual`・`PickupArea` の 4 領域に整理し、`Hitbox` の子として `ImpactAttack`（`BallImpactAttack`）を配置する。`Ball` が `_ready()` で子ノードを型によって発見して協調する。
- **`BallMotion` の子ノード化**: `BallMotion` を `Node` 化し、`gravity`・`max_speed` の `@export` を `BallMotion` 側へ移す。ツリー固有機能には依存させず、軽量化が必要になれば後から `RefCounted` へ戻せる構造を保つ。
- **`BallCombat` の廃止とシグナル購読型の命中処理**: `gameplay/combat/ball_combat.gd` を廃止し、`gameplay/combat/` を汎用基盤のみにする。`BallHitbox` は連続掃引で `Hurtbox` を検出して `hurtbox_detected` シグナルを発行する薄い検出器とし、`BallImpactAttack` は親 `BallHitbox` のシグナルを購読して単体ダメージ・硬直（`STAGGER`）・ヒット音を適用する。
- **暫定の強打状態・未使用の衝突通知の削除**: 暫定実装だったフリップ後のノックバック強化状態、ハイライト連動、および参照元が無くなった `ContactResponse.is_active_strike`・`Ball.collided`・`BallContact` を削除し、今ある仕様のみで簡潔な構成にする。
- **`GameSession` からの仲介削除**: `GameSession` から `BallCombat` の配置・`setup(ball)`・ハイライト接続・`resolve_step(delta)` 呼び出しを削除し、`Ball.commit_step(frame_delta)` 内で掃引検出を完結させる。

## 理由と前提

- `Ball` 固有の攻撃機能を `ball.tscn` 内で完結させることで、別シーンでの再利用や将来のマルチボール対応時に上位セッション側のペア管理を不要にする。
- `BallHitbox` を通常の `Hitbox` と同じシグナル発行型の薄い検出器に揃えることで、共通基底クラスを増やさず、将来的に爆発や状態異常などの効果ノードを子として追加・購読するだけで拡張できる。
- `Ball` のハイライトや強打状態・盤面衝突通知が必要になった段階で、改めて設計・追加する。
