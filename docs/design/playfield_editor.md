# Playfield Editor

## 役割

Playfield Editor は Godot 4.8 の2Dエディターで、シーンルートが Playfield の盤面を編集するツールプラグイン。形状、オブジェクト配置、ミラー設定は盤面シーンに保存する。表示設定とスナップ設定はエディターのプロジェクトメタデータに保存する。

## スクリプト構成

| スクリプト | 役割 |
| --- | --- |
| [plugin.gd](../../addons/playfield_editor/plugin.gd) | EditorPlugin のライフサイクル、Godotからの入力、キャンバスオーバーレイの接続 |
| [canvas.gd](../../addons/playfield_editor/canvas.gd) | キャンバス入力、ハンドル操作、単体・複数オブジェクトのドラッグと回転 |
| [selection.gd](../../addons/playfield_editor/selection.gd) | 選択オブジェクト、頂点、辺、編集可能な選択対象 |
| [editing.gd](../../addons/playfield_editor/editing.gd) | 編集状態の取得と適用、プレビュー、確定、取消、Undo/Redo登録 |
| [mirror_sync.gd](../../addons/playfield_editor/mirror_sync.gd) | 盤面オブジェクトの索引、ミラーペアの検証と同期 |
| [placement.gd](../../addons/playfield_editor/placement.gd) | Boundary、Wall、Flipper、Bumper の配置、Wall の延長 |
| [wall_edit.gd](../../addons/playfield_editor/wall_edit.gd) | Wall と Boundary の頂点、円弧、区間の編集 |
| [snapping.gd](../../addons/playfield_editor/snapping.gd) | 座標変換、位置・角度スナップ、端点候補の検索 |
| [menus.gd](../../addons/playfield_editor/menus.gd) | Add とコンテキストメニュー、キャンバス上のツールバー接続 |
| [settings.gd](../../addons/playfield_editor/settings.gd) | プロジェクト設定の読み込み、検証、旧設定の移行 |
| [inspector.gd](../../addons/playfield_editor/inspector.gd) | Godot のインスペクターへの連携 |
| [inspector_panel.gd](../../addons/playfield_editor/inspector_panel.gd) | Boundary、Wall、Flipper、Bumper の編集項目 |
| [toolbar.gd](../../addons/playfield_editor/toolbar.gd) | スナップと表示設定の操作 |
| [grid.gd](../../addons/playfield_editor/grid.gd) | グリッド設定と描画 |
| [guides.gd](../../addons/playfield_editor/guides.gd) | 外周、形状、ハンドル、回転範囲の補助表示 |
| [mirrors.gd](../../addons/playfield_editor/mirrors.gd) | ミラー識別子と、反転対象プロパティの定義。対称形状の処理を継承 |
| [transforms.gd](../../addons/playfield_editor/transforms.gd) | 変形の検出、編集可能な Transform の検証 |

## 編集処理の流れ

キャンバスとインスペクターは、共通の編集状態を使ってプレビューと履歴登録を行う。wall_edit.gd と placement.gd も同じ編集状態を通してシーンを変更する。

canvas.gd、inspector_panel.gd、wall_edit.gd、placement.gd が editing.gd に編集操作を渡す。editing.gd が mirror_sync.gd にミラーを考慮した状態の生成を依頼し、対象ノードの状態と Undo/Redo 操作を登録する。スライダーの状態は inspector_panel.gd が管理する。

## 保存されるデータ

- 盤面形状、区間設定、オブジェクト配置、ミラー関係はシーンに保存する。
- グリッド間隔、角度刻み、スナップ切り替え、表示切り替えはエディターのプロジェクトメタデータに保存する。
- グリッドの濃さと表示密度は Godot のエディター設定に登録する。
- 旧 playfield_workbench の設定値は、新しい playfield_editor の設定を初期化するときに引き継ぐ。

## 索引・ミラー検証と制約

- 兄弟順の変更：`mirror_sync.gd` は管理対象オブジェクトから `Playfield` までの各親ノードの `child_order_changed` を監視し、ノード追加・削除を伴わない並べ替えでも再索引して選択順と描画順を更新する。
- メタデータの変更：シーン履歴（Undo/Redo および変更確定）を契機に `_playfield_pairs` に加えて各オブジェクトの `_playfield_id` と `_playfield_half` の変化を検知し、再索引する。Undo/Redo を経由しないスクリプト等からの直接 `set_meta()` は、ノード構成変更または保存時まで反映されない。
- ミラー併存の検証：`_playfield_half` を持つ `Wall` を含むオブジェクトペアは読み込み時も含めて不正ペア扱いとし、同期対象から外す。併存状態ではインスペクターに不正ペアの警告を表示し、`Unlink Mirror` では不正なオブジェクトペア側の解除を優先して内部ミラーを保護する。
- 階層オブジェクトの複製：`editing.gd` は複製元と複製先を並行走査し、複製元で盤面所有（`owner == field`）だった子孫に対してのみ `owner` の再設定・`_playfield_id` の除去・`Wall` 輪郭の独立コピーを行い、サブシーンインスタンス内部ノードの所有関係は維持する。

## 操作確認

Godot 4.8 の playfield_sample.tscn で次を手動確認した。

- バンパーの移動とオブジェクトミラーの同期、移動の Undo/Redo
- 複製したバンパーのミラーペアからの独立
- 矢印キーによる移動
- Wall の配置、既存端点への吸着、Enter による確定、円弧ハンドルのドラッグ
- Sagitta スライダーの変更と Undo
- グリッド間隔の変更
- オブジェクトミラーと内部ミラーの解除および Undo

加えて、Godot 4.8 のヘッドレスエディター上で次を再現確認・修正後確認した。

- シーンツリーの兄弟順変更後の選択順更新
- `_playfield_id` の直接変更と別ノードへの再割り当て、標準複製時の識別子剥離
- Internal Mirror と Object Mirror を併せ持つシーンの読み込み検証と `Unlink Mirror` の段階解除
- シーンリロード時の `mirror_sync.field` 参照エラー解消

上記確認中にスクリプトエラーは観測していない。複数選択、回転、Boundary の再作図、頂点の挿入・削除、階層化したオブジェクトの複製・削除、および今回修正項目の実エディター UI 上での最終確認は未確認。自動テストは物理挙動の検証が中心で、エディター操作全体を網羅するテストはない。

操作確認の経緯と対象範囲は [開発記録](../logs/2026/12/2026-12-20-playfield-editor-review.md) に記録した。
