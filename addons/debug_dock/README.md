# Debug Dock

Godot エディターのドックと実行中のゲームを接続する。プラグインは実行セッションの選択と通信を担当し、操作名・引数・状態の内容はプロジェクト側で決める。

## 別プロジェクトへの導入

1. このフォルダを `res://addons/debug_dock/` にコピーする。
2. `dock_base.gd` を継承する `@tool` の `EditorDock` シーンを作る。
   - 複数実行の切り替えには `session_selector` に `OptionButton` を指定する。省略時は最初の実行を選ぶ。
   - `state_changed` に表示更新を接続してから `super._ready()` を呼ぶ。
3. `runtime.gd` を継承するゲーム側のスクリプトを作り、デバッグ対象のシーンに配置する。
   - `_ready()` や `_exit_tree()` を上書きする場合は親の処理も呼ぶ。
   - 1 つの実行プロセス内で同時に存在できるランタイムノードは 1 つまで。
4. `project.godot` の `[debug_dock]` に `dock_scene` のパスを設定する。
5. プロジェクト設定で Debug Dock を有効にする。
   - 接続先を変更した場合はプラグインを再起動する。

## 通信

ドックが `send(command, data)` を呼ぶと、選択中のゲームの `_receive(command, data)` に届く。処理した場合は `true` を返す。プラグインが `_get_state()` の辞書を返送し、ドックは `state_changed` を受けて `get_state()` で読む。空の辞書は初回応答待ちを表す。

ゲーム内で状態が変わった場合はゲーム側が `send_state()` を呼ぶ。実行対象を切り替える直前にはドックの `_before_session_change()` から旧セッションに送信できる。プラグイン終了時にはゲーム側の `_reset()` で操作を解除する。`get_state`、`reset`、`state` は通信用の予約名。
