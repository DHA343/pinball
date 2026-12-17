# 音声

衝突処理と発音を分けている。球が敵に命中したときとバンパーに当たったときは同じ [hit.tres](../../pinball/hit.tres) を使う。敵との接触が続く間は[命中](combat.md)を繰り返さず、命中音も重ねて要求しない。

[WorldSoundOutput](../../presentation/audio/world_sound_output.gd) は `request()` で `SoundRequest` を受け取る。集約した要求は各要求のワールド座標を平均した位置からまとめて再生する。発音数の上限を再生時に判定するため、衝突が成立しても発音を省略することがある。
