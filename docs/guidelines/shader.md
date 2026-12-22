# Godot Shader Language

## 書式・命名

- インデントにはタブを使用する。
- ファイル名・`uniform`・関数・変数は `snake_case`、定数は `CONSTANT_CASE` とする。
- Godot Shader Language の予約語、組み込み変数、組み込み関数、uniform ヒントを識別子に使用しない。

## エントリ関数の制約

`vertex()`、`fragment()`、`light()` は、Godot が呼び出す `void` のエントリ関数である。

- エントリ関数内で早期 `return` を使用しない。Godot Shader Language ではコンパイルエラーになる。
- 条件によって処理を打ち切りたい場合は、`if / else` で分岐し、各分岐で出力変数を代入する。

```glsl
void fragment() {
	if (is_outside_screen) {
		COLOR = vec4(0.0, 0.0, 0.0, 1.0);
	} else {
		COLOR = texture(screen_texture, SCREEN_UV);
	}
}
```
