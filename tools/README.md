# Tools

開発・検証用のスクリプト群。`tools/.gdignore` により Godot のインポート対象から除外している。

## 前提環境

| ツール | 用途 | 指定・配置先 |
| --- | --- | --- |
| Python 3 | 全スクリプトの実行 | `PATH` 上の `python` |
| Godot コンソール実行ファイル | `verify.py` のヘッドレス検証 | `--godot` → 環境変数 `GODOT_BIN` → `PATH`（Windows はコンソール版を優先） |
| `gdtoolkit`（v4 系） | `lint.py`（`gdformat`・`gdlint` を提供） | プロジェクト直下の `.venv` |

`gdtoolkit` はプロジェクト直下の `.venv` に導入して使用する。

```powershell
python -m venv .venv
.venv\Scripts\pip install "gdtoolkit>=4,<5"
```

## `verify.py`

プロジェクトの静的検査と、ヘッドレス Godot（`--debug --ignore-error-breaks`、内部で `verify_project.gd` を使用）による一括ロード検証を行う。

### 検査内容

- `project.godot` の `main_scene`・`autoload`・有効プラグインの参照先と `uid://` の解決
- `.gdshader` / `.gdshaderinc` の `#include` パスの存在確認
- `.gd` / `.tscn` / `.tres` の読み込みと、エラー・GDScript 警告の検出
- `.tscn` / `.tres` 内のヘッダおよび `ext_resource` の UID 整合性（未登録・`path` との不一致・重複、および `invalid UID` 警告の検出。`uid` の省略は許可）

### 対象外と境界

- `.` で始まるディレクトリ、`.gdignore` があるディレクトリ、`addons/godot_ai` は走査対象外とする。
- GDScript 警告の検出対象は `project.godot` の設定に従う（`addons/` 配下はロード検証のみ対象）。
- 静的検査とリソース読み込みまでが対象であり、シーンのインスタンス化やゲーム実行時の挙動までは検証しない。

### 使い方

```powershell
python tools/verify.py
python tools/verify.py --import
```

- `--import`: 検証前に Godot の `--import` を実行する（エディタ非接続時向け）。同一プロジェクトを開いた Godot エディタを検出した場合は衝突防止のため中断する。
- `--godot <path>`: 使用する Godot 実行ファイルのパスまたはコマンド名を指定する。
- `--project <dir>`: 検証対象のプロジェクトルートを指定する（既定は `tools/` の親ディレクトリ）。

エディタ接続時・非接続時の使い分けは `docs/guidelines/verification.md` を参照する。

## `lint.py`

GDScript ファイルに対して `gdtoolkit` の `gdformat`（既定は `--check`）と `gdlint` を実行する。ルールはプロジェクトルートの `.gdformatrc` と `.gdlintrc` に従う。

### 使い方

```powershell
python tools/lint.py [paths ...]
python tools/lint.py --fix [paths ...]
```

- `paths`: 対象の `.gd` ファイルまたはディレクトリ。省略時はプロジェクト全体の `.gd` ファイルを対象とする（`.` 始まり、`.gdignore` 設置ディレクトリ、`addons/godot_ai` は除外）。
- `--fix`: `gdformat` で対象ファイルを直接整形する。
- `--project <dir>`: プロジェクトルートを指定する（既定は `tools/` の親ディレクトリ）。

## `update_decisions_index.py`

`docs/decisions/` 直下の記録（`NNNN-*.md`）から YAML frontmatter の `paths` を読み取り、`docs/decisions/INDEX.md` を再生成する。Python 標準ライブラリのみで動作する。

`docs/decisions/archive/` を含めた番号の重複、`paths` の記述不備、存在しないディレクトリやプロジェクト外パスの指定がある場合はエラーで終了する。

```powershell
python tools/update_decisions_index.py
```
