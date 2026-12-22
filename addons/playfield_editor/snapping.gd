@tool
extends RefCounted

const Wall = preload("res://gameplay/playfield/walls/wall.gd")
const Mirrors = preload("res://addons/playfield_editor/mirrors.gd")
const Guides = preload("res://addons/playfield_editor/guides.gd")
const Settings = preload("res://addons/playfield_editor/settings.gd")
const MirrorSync = preload("res://addons/playfield_editor/mirror_sync.gd")

var plugin: EditorPlugin
var mirror_sync: MirrorSync
var preferences: Settings


func angle(radians: float, shift: bool) -> float:
	if preferences.angle_snap != shift:
		return snappedf(radians, deg_to_rad(preferences.angle_step))
	return radians


func step(shift: bool) -> float:
	return float(preferences.interval) if preferences.position_snap != shift else 1.0


func endpoints_enabled(shift: bool) -> bool:
	return preferences.endpoint_snap and not shift


func relative(node: Node2D) -> Transform2D:
	return Mirrors.relative(plugin.field, node, node.transform)


func field_point(screen: Vector2) -> Vector2:
	return Guides.projection(plugin.field).affine_inverse() * screen


func position(point: Vector2, shift: bool) -> Vector2:
	return (
		point.snapped(Vector2.ONE * preferences.interval)
		if preferences.position_snap != shift
		else point
	)


func pick_radius() -> float:
	return 9.0 * EditorInterface.get_editor_scale()


func near_endpoint(screen: Vector2, source: Node2D, accepts := Callable()) -> Dictionary:
	var best := 14.0 * EditorInterface.get_editor_scale()
	var match_point: Dictionary
	var target: Node2D = mirror_sync.target_for(source) if source else null
	for node: Node2D in mirror_sync.objects:
		if node == source or node == target or node is not Wall or not node.is_visible_in_tree():
			continue
		var wall := node as Wall
		if wall.closed or wall.outline.points.size() < 2 or mirror_sync.transform_problem(wall):
			continue
		var view := Guides.projection(wall)
		for index: int in [0, wall.outline.points.size() - 1]:
			var point := wall.outline.points[index]
			var distance := screen.distance_to(view * point)
			if distance < best:
				var option := {
					"screen": view * point,
					"position": plugin.field.to_local(wall.to_global(point)),
					"tangent": relative(wall).basis_xform(-wall.outline.inward_at(index)),
				}
				if not accepts.is_valid() or accepts.call(option):
					best = distance
					match_point = option
	return match_point
