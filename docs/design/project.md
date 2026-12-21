# ゲーム全体の構成

`GameSession` では、左右のフリッパーで球を打ち、出口へ向かう敵にダメージを与える。球は敵を通過し、壁やフリッパー、バンパーで反射する。バンパーに当たると周囲の敵に衝撃波が届く。

## 盤面と物理更新

本番盤面の `Playfield` が外周と障害物を提供する。

`Ball` は衝突形状、球の描画、軌跡、影をまとめた独立シーンで、`GameSession` の `Actors/Ball` に配置する。

`GameSession.advance()` が物理ティックごとに経路と退出判定を更新し、次の順で処理する。

フリッパーの回転 → 敵の進行方向と群れの補正 → 敵の移動 → 球の移動または再出現の待機 → 敵の退出処理 → 敵の生成 → 衝撃波

`GameSession` は移動中に敵の一覧が変わるのを防ぐため、退出した敵を記録し、全員の移動後に一覧から外す。球の命中判定には移動後の敵の位置を使う。

## ディレクトリ構成と配置方針

機能単位でシーン・スクリプト・シェーダー・専用リソースを同じフォルダへ配置し、最上位を大きな責務で分ける。

| フォルダ | 役割 |
| --- | --- |
| `app/` | （将来）起動、画面遷移、設定、セーブ管理 |
| `gameplay/` | 1プレイの仕組みとルール（`session/`, `balls/`, `shot_guide/`, `playfield/`, `enemies/`, `attacks/`, `combat/`。将来 `stages/`, `upgrades/`, `enemies/types/` を追加） |
| `ui/` | （将来）画面、HUD、共通部品、テーマ（`screens/`, `hud/`, `components/`, `themes/`） |
| `audio/` | 音声再生システムとバス設定 |
| `rendering/` | 描画と視点制御（`camera/`, `post_processing/`, `drop_shadow/`, `render_layers.gd`） |
| `vfx/` | 汎用的な一過性の視覚演出（`damage_number/` 等） |
| `assets/` | 複数箇所から参照する生素材（`audio/sfx/` 等、将来 `fonts/`, `textures/`） |
| `debug/` | 実行時のデバッグ補助 |
| `tests/` | （将来）自動テスト |
| `addons/` | エディタープラグイン |
| `docs/` | 設計資料、ガイドライン、開発記録（`.gdignore` でインポート対象外） |
| `.dev/` | 開発・検証専用データ（`.gdignore` でインポート対象外） |

### 命名とリソース配置の基準

- **フォルダの単数・複数**: 同種のバリエーションや一覧を収めるカテゴリ（複数追加を前提とするもの）は複数形（`balls/`, `bumpers/`, `flippers/`, `walls/`, `projectiles/`, `shockwaves/`, `effects/` 等）、単一の仕組みや部品のまとまりは単数形（`playfield/`, `shot_guide/`, `damage_number/`, `drop_shadow/` 等）とする。
- **ファイル名**: ファイル単体で役割が判別できるよう、必要に応じて親領域の接頭辞や役割の接尾辞を付ける。
- **設定リソースと生素材**: `SoundCue` などの機能固有リソース（`.tres`）は利用元の機能フォルダに配置する。`assets/` 配下の生素材ファイルは `snake_case` を基本とする（仮素材を除く）。

## 機能別の設計

| 資料 | 内容 |
| --- | --- |
| [盤面](playfield.md) | プレイエリア、外周の区間、回転中の接触判定 |
| [Playfield Editor](playfield_editor.md) | エディター連携、スクリプト構成、確認済み操作と未解決事項 |
| [ピンボール](pinball.md) | 打球、球の移動と再出現、予測線、軌跡 |
| [敵](enemies.md) | 生成、経路探索、群れの移動、被弾と退場 |
| [衝突と命中](combat.md) | 接触の記録、命中の受理、被弾形状 |
| [攻撃](attacks.md) | 飛翔体（Seeker）、衝撃波、貫通と離脱旋回 |
| [音声](audio.md) | 衝突音の集約と発音制限 |
| [ポストプロセス](post_processing.md) | 拡大と CRT の適用順、Bloom の再描画 |

## 開発用の操作

[Playfield Editor](../../addons/playfield_editor/README.md) で盤面を編集し、[盤面のデバッグ操作](../../debug/README.md) で実行中の衝突形状や敵の配置を確認できる。

## データ管理

ゲームに使用するデータは `user://` に保存する。開発中のデータがエクスポートしたゲームに影響しないよう、`project.godot` で保存先を分ける。

開発・検証専用のデータは `res://.dev/` に保存する。一時データは `.dev/temp/` 配下に作業単位で保存し、作業終了時に削除する。
