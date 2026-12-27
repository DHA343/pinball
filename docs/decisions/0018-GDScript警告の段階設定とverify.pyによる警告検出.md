---
paths:
  - ./
  - tools/
---

# GDScript 警告の段階設定と `verify.py` による警告検出

## 決定内容

- `project.godot` の `[debug]` セクションに以下を設定する。
  - レベル `1`（Warn）: `untyped_declaration`、`unsafe_method_access`、`unsafe_property_access`
  - レベル `2`（Error）: `missing_await`、`missing_tool`、`confusable_capture_reassignment`、`confusable_temporary_modification`
  - デバッグ時コールスタック追跡: `settings/gdscript/always_track_call_stacks.debug = true`
  - 対象ディレクトリ: 既定の `directory_rules = { "res://addons": 0 }` を維持し、`addons/` 配下は厳格化対象外とする。
- `tools/verify.py` はヘッドレス検証時に `--debug --ignore-error-breaks` を付けて実行し、`res://` 配下（除外ディレクトリ以外）の GDScript 警告（レベル `1`）も失敗扱いとして検出する。

## 理由

- 違反しても実行自体が成立する項目（型注釈漏れ、動的アクセス等）はレベル `1` に留めることで、41 本ある `@tool` スクリプトのプレビューやデバッグ途中の試行錯誤を止めずに、`verify.py` の完了前検証で解消を強制できる。
- 一方、実行してもエラーにならず静かに誤動作しやすい 4 項目（`missing_await`、`missing_tool`、`confusable_capture_reassignment`、`confusable_temporary_modification`）は作業途中で意図せず踏む可能性が低いため、エディタ上で即座に気づけるレベル `2` とした。
- 自作アドオン（`addons/debug_dock`、`addons/playfield_editor`）はエディタ拡張が主体で `Variant` を返すエディタ API を多用するため、既定どおり `res://addons` 除外を維持する。構文エラーや読み込み不能は `verify.py` のロード検査で引き続き検出する。

## 棄却した案

- **`unsafe_call_argument` の有効化**: Godot 4 では型付き辞書でも `Dictionary.get()` や `Callable.call()` の戻り値が `Variant` になり、偽陽性に対する抑止効果が低いため `0` を維持した。
- **`debug/shader_language/warnings/treat_warnings_as_errors` の有効化**: 共通 `.gdshaderinc`（`crt_mask_geometry.gdshaderinc`）の一部関数を使わないシェーダー（`crt_phosphor_cells.gdshader`）で `unused_function` により即座にコンパイル不能となるため `false` を維持した。
- **`unsafe_cast`・`inferred_declaration`・`return_value_discarded` の有効化**: 前 2 者は `docs/guidelines/gdscript.md` の規約（`as` キャストおよびローカル変数の `:=`）と衝突し、後者は偽陽性が増えやすいため `0` を維持した。
- **検証対象をレベル `2` のみに寄せる方針**: 完了前検証で防ぎたい項目をすべて `2` にすると編集途中の実行や `@tool` プレビューが止まりやすくなるため、`verify.py` 側を改修して `1` を検出する構成を選んだ。

## 技術的な制約・確認事項

- Godot 4.8 の `godot --headless --script` は通常モード（`--verbose` 併用時を含む）ではレベル `1` の GDScript 警告を出力しない。`--debug --ignore-error-breaks` を付与することで `WARNING: ... at: GDScript::reload (res://...:line)` として出力され、エラー時のデバッガ入力待ちによる停止も回避できる。
- Godot 4.8 では `int`・`range()`・`Array[T]`・`Dictionary[K, V]` などの反復対象からループ変数の型が自動推論されるため、`untyped_declaration` を有効にしても推論可能な `for` ループには警告が出ず、`Variant` になる箇所のみが検出される。
