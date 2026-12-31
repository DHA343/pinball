# Architecture

プロジェクト全体の構成と共通方針を記載する。個別機能の仕様や設計経緯は含めず、全体に関わる変更があったときに更新する。

## ディレクトリ構成

ファイルの種類ではなく、機能単位でまとめる。

| フォルダ | 役割 |
| --- | --- |
| `addons/` | プラグイン |
| `assets/` | 効果音や画像などの外部素材 |
| `audio/` | サウンドの再生と管理 |
| `debug/` | デバッグ機能 |
| `docs/` | プロジェクトのドキュメント |
| `gameplay/` | ゲームプレイ全般 |
| `prototypes/` | 試作・実験・仮実装 |
| `rendering/` | 描画、カメラ、ポストプロセス |
| `tools/` | 開発・検証用スクリプト |
| `vfx/` | VFX |

## 配置と命名

- 外部素材は `assets/` に置き、`SoundCue` などの機能固有リソースは利用元のフォルダに置く。
- 試作・実験や仮の見た目・シーン・スポーナーなどは `prototypes/` に隔離し、本番スクリプトから `prototypes/` へ依存しない。
- 同種の要素を複数収めるフォルダは複数形、単一の仕組みを収めるフォルダは単数形とする。
- ファイル単体で役割が判別できるよう、必要に応じて親領域の接頭辞や役割の接尾辞を付ける。
- `assets/` 配下の素材ファイル名は `snake_case` を基本とする。

## 物理更新と物理補間

- 物理更新は `delta` ベースのレート非依存とし、60 Hz を基準に自前サブステップ分割を行わず 1 ステップ反復連続掃引で解決する（必要時はプロジェクト設定の物理レート引き上げで対応する）。
- フリッパー計画 → ボール移動 → フリッパー確定の 3 段階進行は独立ノード `PinballStepper` の `_physics_process()` で自律実行し、`GameSession` はリスポーン待機・盤面管理・イベント中継に専念する。その他の自律要素（敵群・攻撃・スポナーなど）も各ノードの `_physics_process()` で更新する。
- プロジェクト設定の標準 2D 物理補間は無効とし、`Engine.get_physics_interpolation_fraction()` を用いた自前補間を行う。`Ball` の `Visual` 子ノードが `bounced` / `moved` / `placed` / `despawned` シグナルを一括購読して折れ線補間を算出し、`Trail`・`Sphere`・追従要素への単一補間座標ソースとなる。`Flipper` は前ステップ角と現ステップ角の 2 点間角度補間（`get_interpolated_offset()`）を `Visual` 子ノードへ提供する。
- 将来 `Enemy` など他の移動ノードで標準物理補間が必要になった場合はプロジェクト設定を有効化し、シーンのルート（`GameSession`）で `physics_interpolation_mode` を無効にしたうえで対象ノードのみ個別に有効化する（瞬間移動・再配置時は `reset_physics_interpolation()` を呼ぶ）。

## 描画

- 基準解像度は 1920×1080、ストレッチモードは `canvas_items`、デフォルトのテクスチャフィルタは Nearest。
- 2D HDR は有効。
- 論理上の描画順は `rendering/render_layers.gd` の `RenderLayers` 定数で管理する。
- 実行時は Layer 0 の 2D 盤面を `PerspectiveView`（拡張 `SubViewport` ＋ 3D 平面板）で斜め視点へ投影して Layer 1 へ出力し、その後段で `PostProcessing` を適用する。エディタ上は真上の 2D 表示を維持する。
