---
paths:
  - gameplay/playfield/
  - gameplay/playfield/boundary/
  - gameplay/playfield/blocks/
  - gameplay/playfield/flippers/
  - gameplay/playfield/bumpers/
  - gameplay/playfield/drains/
  - gameplay/playfield/background/
---

# 盤面要素の物理ボディ子分離と複数Boundary・Drain導入

## 決定

`0007` を置き換え、`gameplay/playfield/` の責務を「盤面パーツの配置・幾何構築・純粋な空間データ提供」に限定する。

- **`PlayfieldElement` の `Node2D` 化と物理ボディの子分離**: 盤面要素の共通基底 `PlayfieldElement` を `Node2D` とし、静的要素（`Boundary`・`Block`・`Bumper`）は子ノード `Body (ContactBody : StaticBody2D)`、可動要素（`Flipper`）は子ノード `Body (AnimatableBody2D)` へ物理ボディを分離する。非物理要素（`Drain`）は `Body` を持たず、`*Visual` 子ノードは引き続き `get_parent()` で親を参照する。
- **複数 `Boundary` の許可と `boundary.tscn` 化**: `Boundary` をシーン化し、`Playfield` 直下に複数配置可能とする。`Playfield` はワールド座標・時計回り正規化済みの内側ポリゴン群（`get_interior_polygons()`）、全 `Boundary` を統合した外接矩形（`get_boundary_bounds()`）、直下の全有効 `PlayfieldElement` 一覧（`get_elements()`）のみを公開する。
- **排出口 `Drain` の独立と `OpenEdge`・障害物集約 API の廃止**: 壁の切れ目（`open = true`）から脱出・排出の意味を切り離し、排出口・脱出口を表す独立要素 `Drain` を導入する。`OpenEdge`・`get_open_edges()`・`get_static_obstacle_polygons()`・`PlayfieldExitCheck` を廃止し、敵経路探索は `Drain` と各要素の `Body` 衝突形状から障害物アウトラインを自前構築する。
- **エディタ専用幾何処理のプラグイン側移設**: `PlayfieldGeometry` からエディタ補助専用の円弧計算や直線辺データ構造を分離し、`addons/playfield_editor/` 側で算出する。
- **盤面背景のワールド座標化**: `PlayfieldBackground` を `CanvasLayer` から `Node2D` へ変更し、複数 `Boundary` の内側ポリゴン群と `VERTEX` ベースの外側グラデーションシェーダーで描画する。

## 棄却した案と理由

- **親要素自身を `StaticBody2D` として残す**: 非物理要素（`Drain`）や可動ボディ（`Flipper`）との階層統一ができず、要素と物理レイヤー・接触応答の責務が混在するため棄却。
- **`Boundary` の `open` 辺をそのまま出口・排出線として兼用する**: フリッパーに覆われる壁の切れ目と実際の排出口が混同され、利用側でフリッパー重複除外の補正が必要になるため、`Drain` 要素として明示分離した。
- **`Playfield` に敵ナビゲーション用の障害物ポリゴン集約やエディタ用直線辺 API を持たせる**: 利用側の都合が盤面本体へ逆流し API が肥大化するため棄却。
