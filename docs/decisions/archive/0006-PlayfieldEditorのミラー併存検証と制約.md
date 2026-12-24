---
paths:
  - addons/playfield_editor/
---

# PlayfieldEditorのミラー併存検証と制約

## 決定

- Internal Mirror（`_playfield_half`）を持つ `Wall` を含む Object Mirror ペアは、読み込み時も含めて不正ペア扱いとし、同期対象から外す。
- 併存状態で `Unlink Mirror` を実行したときは、不正なオブジェクトペア側の解除を優先して内部ミラーを保護する。
- 階層オブジェクトの複製時は、複製元で盤面所有（`owner == field`）だった子孫に対してのみ所有権再設定・`_playfield_id` 剥離・輪郭の独立コピーを行い、サブシーンインスタンス内部ノードの所有関係は維持する。

## 技術的な制約

- Undo/Redo を経由せずスクリプト等から直接 `set_meta()` で `_playfield_id` や `_playfield_half` を変更した場合、ミラー索引への反映はノード構成変更または保存時まで行われない。
- 兄弟順のみの変更はノードの追加・削除を伴わないため、`mirror_sync.gd` は対象オブジェクトから `Playfield` までの各親ノードの `child_order_changed` を監視して再索引する。
