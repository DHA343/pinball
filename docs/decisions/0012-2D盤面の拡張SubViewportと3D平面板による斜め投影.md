---
paths:
  - rendering/perspective/
  - gameplay/session/
---

# 2D盤面の拡張SubViewportと3D平面板による斜め投影

## 決定

- 2D 物理およびゲームロジックは平面のまま維持し、描画だけを `PerspectiveView`（拡張 `SubViewport` ＋ 3D 平面板 ＋ `Camera3D`）で斜め下から覗き込む視点へ投影する。
- `PerspectiveView` の出力用 `CanvasLayer`（`OutputLayer`）は既定レイヤーを `1`（`RenderLayers.LAYER_1` の直後、`LAYER_1_EFFECTS` より前）とし、後段の `PostProcessing`（`ColorGrading`・`CRT`・Bloom・`Vignette`）の入力にする。
- `DamageNumbers` は `CanvasLayer` から通常の `Node2D`（`z_index = 50`）へ移し、盤面と一緒に斜め投影されつつ `PostProcessing` の影響も受ける構成にする。
- `PerspectiveView` は `RenderLayers` などのプロジェクト固有依存を持たない汎用基盤とし、静的なリソース設定（`Environment`・`QuadMesh`・`StandardMaterial3D`）は `.tscn` 側、実行時バインディングと動的計算は `.gd` 側へ分離する。
- 斜め投影は実行時のみ有効化し、エディタ上は真上の 2D 表示を維持して `PlayfieldEditor` などの盤面編集を妨げないようにする。

## 棄却した案

- **2D 画面シェーダー単体による透視変換**: 現在のビューポート描画結果（`screen_texture`）だけを入力にするため、奥へ倒した際に左右上の描画外領域が見切れる。見切れを隠すためにズームすると手前側の実効解像度が低下するため棄却した。
- **盤面の物理形状を台形にする案・完全 3D 化**: 物理形状の変形は反射角や衝突判定が破綻する。完全 3D 化は既存の 2D 物理、サブステップ自前補間、`PlayfieldEditor` 資産を破棄することになり、10〜20 度程度の軽い傾斜という目的に対して過剰なため棄却した。
- **`OutputLayer` を `RenderLayers.LAYER_1_EFFECTS`（50）に配置する案**: `PostProcessing` の `layer_1_effects` とレイヤー番号が衝突し、描画順がノード配置順に依存するため棄却した。

## 制約と前提

- 1 枚の平面板へ描画した映像を傾ける方式のため、盤面パーツの高さによる立体感や厳密な前後遮蔽は出ない。想定範囲は 10〜20 度程度の軽い傾斜とし、25 度以上の深い角度や本格的な立体感が必要になった場合は 2D 物理維持＋3D 描画への移行を検討する。
- 現在のカメラ振動（`ImpactCamera`）は 2D 側の `canvas_transform` 経由で `BoardViewport` へ追従するため、厳密には視点ではなく盤面が平面に沿って揺れる挙動となる。当面はこのまま運用する。
- 既存の `0005`（`PostProcessing` の拡大後 CRT 適用および Bloom の同フレーム再描画）の前提とは整合しており、`OutputLayer`（layer 1）は `layer < 150` としてそのまま Bloom の入力に取り込まれる。
