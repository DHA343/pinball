---
paths:
  - gameplay/balls/
  - gameplay/playfield/
  - gameplay/playfield/flippers/
  - gameplay/combat/
  - gameplay/session/
---

# ContactResponseによるボール接触応答の分離とFlipperレイヤー独立

## 決定

`0008` を置き換え、盤面要素側から `Ball` への逆依存とフレームごとの衝突例外付け外しを廃止する。

- **純粋作用データ `ContactResponse` による接触応答**: 盤面要素は `Ball` や `BallMotion` を直接操作せず、`ContactResponse`（`BOUNCE` の反発係数・最小法線速度・表面速度、または `LAUNCH` の打ち出し速度、衝突後除外フラグ）を返す。静的要素は子ノード `ContactBody` の `ShapeOwner` ごとに `ContactResponse` を登録し、`BallMotion` が取得して `Ball.apply_contact_response()` で速度へ適用する。`ContactBody` は接触時に `contacted` シグナルで親要素へ通知する。
- **`Flipper` の専用物理レイヤー `flipper`（Layer 3）分離**: `Flipper/Body (AnimatableBody2D)` を Layer 3 に配置し、`Ball`（`collision_mask = 1`）からは通常クエリで自動的に除外する一方、`Enemy` と敵出現判定は `collision_mask = 5`（Layer 1 + Layer 3）で衝突させる。これにより `BallMotion` での毎フレーム衝突例外の付け外しを廃止する。
- **`Flipper` の自前掃引・`CUSTOM` 打球・1 回同期の継続**: 静止中を含む全サブステップのボール衝突は `Flipper` の自前掃引と `create_contact_response()` で解決し（`0004` の指定打球後除外を継続）、`CUSTOM` モードの打ち出し角度補正は打面法線基準で算出する。ステップ確定時に `Body.force_update_transform()` を 1 回だけ呼んで物理空間へ同期する。
- **初期 60 Hz＋サブステップ分割・自前補間・打球予測の一旦削除**: 60 Hz 物理更新・サブステップ分割・`Ball` 折れ線補間・`Flipper` 2 区間角度補間・`BallCombat` の外部被弾分離（`0001`）を維持する。打球予測（`gameplay/shot_guide/`）は不要な仮計画 API の温床となっていたため一旦削除する。

## 棄却した案と理由

- **盤面要素の単一接触窓口から `Ball` のメソッドを直接呼び出す**: `Boundary`・`Block`・`Bumper`・`PlayfieldSurface` が `Ball` へ依存し、純粋な盤面パーツとしての独立性が損なわれるため棄却。
- **`Flipper` を Layer 1 に置いたままフレーム単位で衝突例外を付け外しする**: レイヤー分離だけで同等の除外が静的に保証でき、例外配列の管理や復帰漏れリスクを排除できるため棄却。
