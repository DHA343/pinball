---
paths:
  - gameplay/attacks/
  - gameplay/combat/
  - gameplay/enemies/
---

# Hurtbox の最小化と出現中無敵の active 統一

## 決定

`0001` の出現中無敵に対する接触維持・拒否方針、`0015` の `Hurtbox` 追尾・座標取得 API、および `0019` の出現中無敵の扱いを見直し、`Hurtbox` を最小限の被弾窓口へ整理する。

- **`Hurtbox` の責務を最小化**: `trackable`・`is_trackable()`・`get_target_position()` を廃止し、`Hurtbox` は被弾形状（`CollisionShape2D`）・`active` 状態・`receive_hit()` の受付窓口のみを持つ。
- **出現中無敵を `Hurtbox.active = false` に統一**: `Enemy` の出現中無敵など被弾対象外とする間は `Hurtbox.active = false`（`monitorable = false`）とし、「`Hurtbox.is_active()` ＝ 攻撃・追尾の対象」に一本化する。これに伴い `Enemy.can_be_tracked()` を廃止する。
- **`Hurtbox` の中心配置前提**: `Hurtbox` ノード自体を当たり判定形状の中心へ配置し、子ノードの `CollisionShape2D` にローカルオフセットを持たせない前提とする。追尾弾・衝撃波の基準位置には `hurtbox.global_position` を参照し、前提違反は `Hurtbox._ready()` の `assert` で検出する。
- **無効 `Hurtbox` の入口ガードと受理ベース記録**: `Hitbox` は `hurtbox.is_active()` を確認してから `hurtbox_detected` を発行し、`set_deferred(&"monitorable", active)` 反映前の通知を防ぐ。`Shockwave` も `Projectile` と同じく `hurtbox.receive_hit()` が受理された対象のみを記録する（`_hit_ids`）。

## 理由と前提

- 「攻撃は当たるが追尾はされない対象」を想定していないため、`trackable` を廃止して `&"hurtboxes"` グループ（`Hurtbox.get_active()`）からそのまま追尾対象を探す方が単純になる。
- 出現中無敵を `Hurtbox.active = false` に統一することで、攻撃側や将来の追加効果（ヒット時発動スキルなど）が無敵敵への空振りを個別に考慮せずに済む。出現中の敵に重なり続けていた攻撃が無敵解除の瞬間に命中する挙動は許容する。
- 接触点や演出座標の決定は薄い検出器 `Hitbox` ではなく各攻撃側・演出側が自分の目的に応じて行う。
