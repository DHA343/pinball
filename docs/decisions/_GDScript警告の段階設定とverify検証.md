# GDScript警告の段階設定とverify検証

実行が成立する警告（型注釈漏れや動的アクセス等）は Warn に留めて `tools/verify.py` で検出し、静かに誤動作しやすい項目のみ Error に設定した。`addons/` は厳格化の対象外とした。

## 理由・制約

- すべてを Error にすると、`@tool` スクリプトのプレビューや編集途中の試行錯誤が止まりやすかった。
- 自作アドオンは `Variant` を返すエディタ API を多用するため、`res://addons` 除外を維持した。
- Godot 4.8 の `godot --headless --script` は通常モードでは Warn を出力しないため、`--debug --ignore-error-breaks` を付与して検出し、エラー時のデバッガ入力待ちも回避した。
- Godot 4.8 では `int`・`range()`・`Array[T]`・`Dictionary[K, V]` などの反復対象からループ変数の型が自動推論されるため、`untyped_declaration` を有効にしても推論可能な `for` ループには警告が出ない。

## 不採用とした案

- **`unsafe_call_argument` の有効化**: 型付き辞書でも `Dictionary.get()` や `Callable.call()` の戻り値が `Variant` になり、偽陽性に対する抑止効果が低かった。
- **シェーダーの `treat_warnings_as_errors` 有効化**: 共通 `.gdshaderinc` の一部関数を使わないシェーダーで `unused_function` により即座にコンパイル不能になった。
- **`unsafe_cast`・`inferred_declaration`・`return_value_discarded` の有効化**: 前 2 者は `docs/guidelines/gdscript.md` の規約（`as` キャストおよび `:=`）と衝突し、後者は偽陽性が増えやすかった。
- **検出対象を Error のみに寄せる方針**: 編集途中の実行や `@tool` プレビューが止まりやすいため、Warn を `verify.py` で検出する構成を採った。

## 当時の前提

- Godot 4.8 のヘッドレス警告出力仕様と型推論仕様に基づいて設定した。
