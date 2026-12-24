# Playfield Editor

`Playfield` 配下の要素（`Boundary`・`Block`・`Flipper`・`Bumper`）および単体要素シーンの編集を補助する 2D エディタプラグイン。プラグインを無効にしてもシーンの開閉とゲーム実行は単体で動作する。

## 対象と配置

- `Playfield` をルートとするシーンでは、`Playfield` 直下に配置された要素のみを編集補助の対象とする。単体 `.tscn` のルートとして開いた要素も対象になる。
- 要素の新規追加・移動・回転・複製・削除は Godot 標準のシーンツリーおよび 2D エディタツールで行う。

## ガイド表示

- 物理・輪郭ノード（`Boundary`・`Block`・`Flipper`・`Bumper`）を選択中、または 2D エディタ上部ツールバーの **Guides** トグルが ON のとき、2D オーバーレイ全面に半透明の暗幕を敷き、輪郭線・切れ目（破線と外向き法線）・頂点ハンドル・可動域ガイドを重ねて表示する。
- `Visual` 子ノードを選択中（**Guides** OFF 時）や未選択時は暗幕・ガイドを描画せず、本番の色味や発光をそのまま確認できる。

## 機能

### 1. `Boundary`・`Block` の頂点編集

- **`Boundary`**:
  - 頂点サークルハンドルのドラッグで移動、0〜2 頂点時はキャンバスクリックで末尾追加、辺のダブルクリックで頂点挿入、頂点選択中の `Delete` / `Backspace`（または下部バーの **Remove Vertex**）で削除する。
  - 選択中の壁あり辺の中点ダイヤモンドハンドルのドラッグで円弧の膨らみ（`Bulge`）を調整する。
  - `Boundary` 選択中は 2D ビューポート直下に 1 行の専用編集バーを表示する。
    - **頂点選択中（`Vertex <N>`）**: `Corner Radius`（両隣が同じ実効表面設定の壁あり直線辺である頂点のみ有効）
    - **辺選択中（`Edge <N>`）**: `Bulge`、`Open`（壁なしの切れ目切替）、`Surface`（上書き用の `PlayfieldSurface`）
  - 幾何制約に違反する変更（`Open` を ON、非ゼロ `Bulge`、隣接と異なる実効 `Surface` への変更）は関連する値のリセットとまとめて 1 回の Undo 操作として記録される。
- **`Block`**:
  - 2D ビューポート上で頂点のドラッグ移動・追加（3 頂点未満時クリック、または辺のダブルクリック挿入）・削除（頂点選択中の `Delete` / `Backspace`）を行える。回転や `mirrored` を踏まえて正規データへ書き戻される。
  - `corner_radius`・`surface`・`mirrored` はインスペクタで編集する。

### 2. フリッパーの壁接続スナップ（`Edge Snap`）

- `Playfield` 直下の `Flipper` をドラッグして `Boundary` の壁辺（角丸なし端点）または `Block` の直線辺（角丸適用後の直線終端）へ近づけると接続プレビューを表示し、離した瞬間に回転軸位置（`position`）・静止角（`rotation`）・左右反転（`mirrored`）を接線連続条件へスナップする（`length` は変更しない）。

### 3. 左右対称の位置合わせ補助（`Symmetry Snap`）

- `Boundary` の頂点、または `Playfield` 直下の要素をドラッグしている間のみ、反対側にある同種の頂点・兄弟要素を `X = 0` で折り返した位置に目印を表示し、近づくと吸着する。

## スナップ優先順位とエディタ設定

- 優先順位は **フリッパー壁接続スナップ → 左右対称スナップ → グリッドスナップ**。
- ノード本体のグリッド移動は Godot 標準の 2D グリッドスナップを使用し、頂点ハンドルの移動は `Vertex Grid Step` で丸める。
- **エディター設定 → Playfield Editor** で以下の 4 項目を調整できる。

| 設定キー | 既定値 | 内容 |
| --- | --- | --- |
| `playfield_editor/overlay/dim_opacity` | `0.45` | 2D オーバーレイ全面へ敷く半透明暗幕の不透明度（`0.0〜1.0`） |
| `playfield_editor/snapping/snap_distance` | `14 px` | `Edge Snap`・`Symmetry Snap` が反応する画面上の吸着距離 |
| `playfield_editor/snapping/snap_bypass_key` | `Alt` | 押下中にプラグイン側の全スナップを一時無効化する修飾キー |
| `playfield_editor/snapping/vertex_grid_step` | `8 px` | `Boundary`・`Block` の頂点ドラッグ時に適用するグリッド間隔（`0` で無効） |
