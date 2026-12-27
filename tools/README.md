# Tools

開発・検証用のスクリプト群。

## `verify.py`

シェーダーの `#include` パス検査と、ヘッドレス Godot（`--debug --ignore-error-breaks`）による `.gd` / `.tscn` / `.tres` の読み込み検証および GDScript 警告の検出を行う。内部で `verify_project.gd` を使用する。

```powershell
python tools/verify.py
python tools/verify.py --import
```

- `--import`: 検証前に Godot の `--import` を実行する（エディター非接続時向け）。
- `--godot`: 使用する Godot 実行ファイルのパスまたはコマンド名を指定する。

## `lint.py`

GDScript ファイルに対して `gdformat`（デフォルトは `--check`）と `gdlint` を実行する。引数を省略するとプロジェクト全体の `.gd` ファイルを対象にする。

```powershell
python tools/lint.py [paths ...]
python tools/lint.py --fix [paths ...]
```

- `--fix`: `gdformat` で対象ファイルを直接整形する。

## `update_decisions_index.py`

`docs/decisions/` 直下の記録から YAML frontmatter の `paths` を読み取り、`docs/decisions/INDEX.md` を再生成する。存在しないディレクトリが指定されている場合はエラーで終了する。

```powershell
python tools/update_decisions_index.py
```
