# 音声

衝突処理と発音を分けている。`SoundCue` は利用元の機能フォルダに配置し、球の命中音は `ball_hit_cue.tres`、バンパーの衝突音は `bumper_hit_cue.tres`、敵の撃破音は `enemy_death_cue.tres` に分ける。敵との接触が続く間は[命中](combat.md)を繰り返さず、命中音も重ねて要求しない。

`WorldSoundOutput` は `request()` で `SoundRequest` を受け取る。集約した要求は各要求のワールド座標を平均した位置からまとめて再生する。発音数の上限を再生時に判定するため、衝突が成立しても発音を省略することがある。
