# 盤面

`Main` は [Playfield](../../pinball/playfield/playfield.tscn) をワールド座標 (960, 6) に置く。盤面のローカル原点は上壁の中央で、左右対称軸は X=0。編集操作と設定項目は [Playfield Editor](../../addons/playfield_workbench/README.md) を参照。

## プレイエリアと退出

`Playfield` 直下の `Boundary` が閉じた輪郭を定義する。外周がなければ暗黙の領域は作らない。独立した壁やバンパーは移動を遮るが、プレイエリアを切り抜かない。

| 外周の区間 | 衝突と退出の扱い |
| --- | --- |
| Wall | 固定壁で反射する。 |
| Passage | 固定壁がなく、内側から外側への通過を正常退出として扱う。 |
| Gap | 物理的には通れるが、正常退出にはならない。 |
| Flipper | `Boundary` がフリッパーを生成する。領域の基準は静止時の打球面で、回転には追従しない。 |

球や敵はフリッパーの回転で一時的に領域の外に出る。このため、中心が実際の移動で Passage を横切ったかを調べる。位置回復や再配置は通過に含めない。異常退出の判定には、プレイエリアとフリッパーの全可動範囲を囲む矩形を各辺 120 px 広げた範囲を使う。

## 外周の取得と変更

`Playfield.get_boundary()` は外周が未設置、重複、または直下にない場合に `null` を返す。外周の `play_area()` は盤面ローカルのポリゴン、`contains_point(point)` は内外判定を返す。無効な場合はそれぞれ空配列と `false`。変更は `area_changed` で通知する。

ポリゴンの点 i から次の点（末尾なら先頭）までの線分は `section_for_segment(i)` で元の区間に対応する。衝突時は Boundary に `restitution_for_shape(hit.get_collider_shape_index())` で問い合わせる。Shape 番号は再生成で変わり得るため保存しない。区間ごとの反射速度の計算は利用側が担う。

`Outline` の配列全体を差し替えると変更が通知される。区間の辞書などを直接変更する場合は、編集後に `emit_changed()` を呼ぶ。

## フリッパーの回転と接触

外周フリッパーと自由配置フリッパーは、描画・衝突・接触予測で同じ凸多角形と回転軸を使う。[球の物理更新](pinball.md#物理更新とサブステップ) では、`Main` が姿勢の更新前に記録した回転を `Ball` に渡す。

`Playfield.get_flippers()` は、その時点でこの盤面に所属するフリッパーの一覧を返す。外周の生成物を含み、入れ子の盤面のフリッパーは含まない。入力の取得と更新順は呼び出し側が決める。

- `plan_motion(pressed)` で更新前の回転情報を `Swing` に保存し、`apply_motion(delta, swing)` で姿勢を更新する。`Swing.angle_at(time)` と `velocity_at(time)` はティック開始からの秒数に対応する角度と角速度を返す。
- `sweep_motion(swing, center, velocity, radius, elapsed, duration)` は、ティック開始から `elapsed` 秒後の位置を起点に `duration` 秒間を調べる。結果の `time` はこの区間の開始からの秒数。
- `overlaps_motion(center, radius)` は現在の姿勢を変えず、静止姿勢から上昇端までのどこかで円に接触するかを調べる。
- `Flipper.sweep(center, velocity, radius, duration, pressed)` は更新前に呼ぶ。入力が一定で円が等速直線運動する間の最初の接触を予測する。途中で入力が切り替わる場合は区間を分ける。
- `advance(delta, pressed)` で個別に回転を進める。`contact_at(center, radius)` は現在の姿勢での円との接触を調べる。
- 接触がなければ空の辞書を返す。接触時は対象、開始からの秒数、ワールド座標の姿勢・接触位置・外向き法線・表面速度、重なりの深さ、根元からの位置比率を返す。位置や速度への反映は呼び出し側で行う。

接触の許容幅は 0.0001 px。開始時にすでに重なっていれば離れる途中でも時刻 0 の接触を返す。回転が止まった時点の表面速度はゼロ。更新終了時に停止していても、それ以前の接触には回転中の速度が入る。

## 反発速度

外周の `PhysicsMaterial.bounce` は固定壁の基本値だけを持つ。区間別の反発係数は `Boundary.restitution_for_shape()`、独立した壁とフリッパーの係数は `restitution` から取得する。係数の異なる固定壁を丸めた場合は円弧の中央で係数が切り替わる。

衝突を検出した側が、反発前の速度とバンパーから外向きの単位法線を渡し、`velocity = bumper.rebound_velocity(velocity, normal)` で結果を適用する。Godot の標準衝突応答だけでは加速しない。最高速度の制限は移動する側が担う。
