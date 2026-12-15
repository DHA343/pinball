# AGENTS.md

## 前提

- ゲームエンジン: Godot 4.7
- スクリプト言語: GDScript
- シェーダー言語: Godot Shader Language

### プラグイン

- [Godot AI](https://github.com/hi-godot/godot-ai)

## ドキュメント

| ドキュメント | 参照条件 |
| --- | --- |
| [GDScript](docs/gdscript.md) | GDScript関連の作業を行う場合 |
| [Shader](docs/shader.md) | Shader関連の作業を行う場合 |
| [Godot AI](docs/godot-ai.md) | Godot AIを使用する場合 |
| [Codex実行ログ](docs/codex-logs.md) | ログの提出・分析を求められた場合 |

- 設計資料は、関連するフォルダに置く。必ずしも作成する必要はない。
- 関連する作業の前に参照し、必要であれば変更に合わせて更新する。
- コードや設定だけでは分からない仕様や判断理由を簡潔に記載する。

## 基本方針

実装は指示がない限り、承認を得てから行う。

### 命名

命名は次に従う。

- 抽象的になりすぎない範囲でシンプルな名前をつける。
- 機能を機械的に説明するような名前ではなく、役割に基づいた名前をつける。


## 操作手段

- 内容がファイル上で明確で、Godot Editorの現在の状態やGodot側のAPIを介した処理を必要としない変更は、直接編集を優先する。
- Godot EditorやRuntimeの現在の状態を扱う場合、Godot側で解釈されたScene・Node・Resourceの構造を確認する場合、またはGodot Editor APIを介した操作が変更の安全性や正確性に必要な場合は、Godot AIを使用する。
- Godot CLIで確認可能な機械的検証は、Godot CLIを優先する。

## 検証

変更内容に応じて、必要な範囲のみ検証する。

- 機械的な検証には、Godot CLIを使用する。
- Godot Editorや実行時の確認には、Godot AIを使用する。
