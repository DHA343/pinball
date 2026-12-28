---
paths:
  - gameplay/attacks/
  - gameplay/attacks/projectiles/
  - gameplay/attacks/shockwaves/
  - gameplay/playfield/bumpers/
  - gameplay/session/
  - rendering/
---

# 攻撃発動基盤と Projectile コンポジション化・Attacks 導入

## 決定

`0002`・`0015`・`0019` の方針に沿って、バンパーと攻撃の接続を `GameSession` から切り離し、飛翔体本体・演出・発動側・配置先を分離する。

- **ワールド側の受け皿ノード（`Attacks`）**: `GameSession` 直下の `$Shockwaves` を Node Group（`&"attacks"`）登録付きの `$Attacks`（`Attacks`）へ置き換える。生成してワールドへ放つ攻撃インスタンスはフォールバックを設けずすべてここへ追加し、`rebuild_playfield()` 時に `clear()` で一括破棄する。発射元に追従して寿命を共にする攻撃（近接・付随判定など）は従来どおり発射元の子ノードに持つ。
- **継承を使わない攻撃発動ノード**: 単発生成を担う `AttackEmitter` と連射制御を担う `ProjectileEmitter` を別々の `Node2D` として用意し、どちらも同じ呼び出し口 `trigger()` で `Bumper.hit` などのシグナルから明示接続できるようにする（引数を持つシグナルへ繋ぐ場合は接続側で `unbinds` を指定する）。`ProjectileEmitter` は連射中の再トリガーを残弾キュー加算で処理し、発射基準方向は発動ノード自身の `global_rotation` の上向き（`Vector2.UP`）とする。
- **`Projectile` のコンポジション化**: `Projectile` ルートを寿命・操舵委譲・`Hitbox` 命中管理・シグナル発信（`launched`・`stepped`・`impacted`・`finished`）に絞り、追尾・離脱旋回・追尾開始前の直線減速（`0003`）は操舵子ノード `SeekerSteering`（`ProjectileSteering` 派生）へ分離する。`ProjectileVisual` は `tint` を引き取り、`EnemyVisual`（`0015`）と同じく親のシグナルを購読する一方向依存とする。
- **描画順の統一と `Bumper` の揺れ移譲**: `RenderLayers.LAYER_1_ATTACKS`（`15`）を導入し、`Shockwave`・`Projectile`・`ProjectileVisual` のすべてに `z_as_relative = false` と同一の `z_index` を適用して、退避後の残像を含め `Actors` より手前へ描画する。バンパー衝突時のカメラ揺れ（`hit_shake`）は `hit_sound` と並べて `Bumper` 側へ移す。

## 棄却した案と理由

- **攻撃インスタンスを発動ノードの子に `top_level = true` で置く**: バンパーのような静的要素では成立するが、移動キャラクターの撃破や武器の動的付け替え時に飛行中の弾や残像パーティクルまで道連れで消滅するため不採用とした。
- **受け皿未検出時のフォールバック配置**: テスト時と本番時で親ノードと寿命が変わる二重の挙動を生むため不採用とした。
- **`Seeker` を `Projectile` からの継承のまま維持する**: 追尾以外の弾種や軌道・見た目・命中効果の組み合わせを増やす際に基底クラスが肥大化するため、`Enemy`（`0015`）と同じコンポジション構成へ統一した。
