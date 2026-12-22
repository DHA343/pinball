@tool
extends RefCounted

const Settings = preload("res://addons/playfield_editor/settings.gd")
const TINT := Color("#82b0cc")


func draw(overlay: Control, view: Transform2D, preferences: Settings) -> void:
	var interval := float(preferences.interval)
	if (
		preferences.major_alpha == 0.0
		or not view.is_finite()
		or absf(view.determinant()) < 0.000001
	):
		return
	var scale := EditorInterface.get_editor_scale()
	var zoom := absf(view.determinant()) / maxf(view.x.length(), view.y.length())
	var minimum := preferences.spacing * scale / zoom
	var step := interval
	while step < minimum:
		step *= 2.0
	var lattice := Transform2D(view.x * step, view.y * step, view.origin)
	var bounds := lattice.affine_inverse() * Rect2(Vector2.ZERO, overlay.size)
	var lines := PackedColorArray()
	var minor_alpha := preferences.major_alpha * preferences.minor_ratio
	# 奇数・2の倍数・4の倍数に分け、同じ盤面座標の濃さをズーム前後で連続させる。
	for stride in [1, 2, 4]:
		var distance: float = step * stride
		var fade := smoothstep(1.0, 1.6, distance / minimum)
		var major := smoothstep(2.0, 4.0, distance / maxf(interval, minimum))
		var alpha := fade * lerpf(minor_alpha, preferences.major_alpha, major)
		lines.append(Color(TINT, alpha))
	for dim in 2:
		var start := lattice[1 - dim] * bounds.position[1 - dim]
		var end := lattice[1 - dim] * bounds.end[1 - dim]
		for index in range(ceili(bounds.position[dim]), floori(bounds.end[dim]) + 1):
			var color := lines[_level(index)]
			if color.a == 0 or (preferences.show_axes and index == 0):
				continue
			var base := lattice.origin + index * lattice[dim]
			overlay.draw_line(base + start, base + end, color)


static func _level(index: int) -> int:
	if index % 4 == 0:
		return 2
	return 1 if index % 2 == 0 else 0
