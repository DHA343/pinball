---
paths:
  - gameplay/pickups/
  - gameplay/balls/
  - gameplay/session/
---

# 拾えるオブジェクト基盤とPickupArea・pickupレイヤーの導入

## 決定

盤面上で拾えるオブジェクトの汎用基盤として `gameplay/pickups/` を導入し、既存アクターへの依存を抑えた構成で `GameSession` へ組み込む。

- **物理レイヤー 6 番 `pickup` の追加**: `0014` の物理レイヤー構成に続けて Layer 6 に `pickup` を追加し、`PhysicsLayers.PICKUP` として定義する。大量配置時の監視負荷を抑えるため、拾われる `Pickup` 側を `monitoring = false`・`monitorable = true`、拾う側の `PickupArea` を `monitoring = true`・`monitorable = false` とし、各コリジョン設定は `.tscn` 側で管理する。
- **`PickupArea` による `Ball` 非依存の検知と一方向依存**: `Ball` 本体のスクリプトへ手を加えず、独立シーン `pickup_area.tscn` を子インスタンスとして配置し、`Ball` の `despawned` / `repositioned` シグナルで監視を切り替える。`PickupArea` が `detect_radius`（`CircleShape2D` は `resource_local_to_scene = true`）・`collect_radius`・`attract_target`（`Ball` では補間後座標を持つ `Visual`）を保持し、`Pickup.collect(target, collect_radius)` を呼んで `Pickup.collected` シグナルを購読する一方向依存（`PickupArea → Pickup`）とする。
- **スカラ速度の連続加速による回収演出**: 範囲進入時点で `monitorable` を無効化して取得を確定し、壁衝突を持たずに負の初速から正方向へ連続加速するスカラ速度で目標座標を追従する。1 フレーム移動距離が残り距離以上となった時点での即到達によるオーバーシュート防止、`collect_during_recoil` による反動中即回収の切替、初速・加速度それぞれの個別ランダム幅を備える。
- **形状・見た目演出・データ連携の分離**: `Pickup` 本体は判定サイズやスケール演出を持たず、形状と見た目は子ノード側へ委ねる。データ受け渡しや UI 連携の仕組みは先回りして作らず、`Pickup.collected` および `PickupArea.collected` シグナルの通知口のみを用意する。
- **`PickupSpawner` の最小組み込み**: `0016` の方針に従い、`SpawnArea`・`SpawnEntry`・`SpawnTable` を使った定期生成専用の薄いスポーナー `PickupSpawner` を `GameSession` へ組み込む。

## 棄却した案と理由

- **`Ball` の物理衝突ボディで直接検知する / 取得範囲強化時に `Pickup` 側の判定を大きくする**: 物理衝突と取得範囲を独立して拡張できず、オブジェクト側拡大では既存オブジェクト全体への反映と複数取得主体ごとの範囲差が破綻するため棄却。
- **時間補間（固定始点からの `lerp`）・2 段階イージング・目標移動量の直接加算**: 高速移動するボールに対して横滑り、反動頂点でのもたつき、接触直後にくっついて並走する違和感が生じたため棄却し、スカラ速度の連続加速へ一本化した。
- **`Pickup` から拾う側の通知メソッドを逆呼び出しする相互参照**: `Pickup` が拾う側の具象クラスへ依存するため棄却し、`Pickup.collected` シグナル購読による一方向依存へ整理した。
