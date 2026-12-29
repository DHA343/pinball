# 盤面のデバッグ操作

[Debug Dock](../addons/debug_dock/README.md) から実行中の盤面を操作する。プラグインの導入と通信仕様はリンク先にまとめている。

1. Godot エディターで `GameSession`（`gameplay/session/game_session.tscn`）を実行する。
2. 右下の「Debug」ドックを開く。
   - 閉じた場合は「エディター」のドック一覧から開ける。
3. 複数のゲームを実行中なら、ドックの先頭で操作対象を選ぶ。

## 衝突判定を表示する

「衝突判定」で「通常」「重ね表示」「判定のみ」を切り替える。「判定のみ」では盤面と背景を隠す。表示対象は壁、フリッパー、バンパー、ボール、敵の Body と Hurtbox。

## 敵を配置する

1. 「敵を配置」を押す。
2. ゲーム画面で配置先を左クリックする。
   - クリックごとに通常の敵を1体配置する。定期生成の時計や出現位置の検査から独立している。
3. ゲーム画面を右クリックするか、ドックの「配置を終了」を押す。

## 盤面とドックの接続

エディター側のドックシーンは `project.godot` の `[debug_dock]` に指定し、ゲーム側の `debug_session.gd` はデバッグ対象のシーン末尾に直接配置する。

- `debug_dock.tscn` と `debug_dock.gd` に操作項目を置き、ゲームとドックで共有する操作名は `debug_commands.gd` に定義する。
- `debug_session.gd` は `@export` で `CollisionOverlay`、`EnemySpawner`、`PerspectiveView` を受け取る。クリックによる敵配置は `PerspectiveView.unproject_screen_to_world()` を通して盤面上の座標へ変換し、`EnemySpawner.spawn_at()` に渡す。盤面固有の描画は `debug_collision_overlay.gd` が担当する。
- `debug_session.gd` の `_receive()` で操作を処理し、`_get_state()` で操作可否と現在値を返す。通信と実行対象の管理は [Debug Dock](../addons/debug_dock/README.md) が担当する。
