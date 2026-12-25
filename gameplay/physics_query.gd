class_name PhysicsQuery
extends Object


static func is_circle_clear(
	world: World2D,
	center: Vector2,
	radius: float,
	collision_mask: int,
	exclude: Array[RID] = [],
) -> bool:
	if world == null or radius <= 0.0:
		return false
	var shape := CircleShape2D.new()
	shape.radius = radius
	var query := PhysicsShapeQueryParameters2D.new()
	query.shape = shape
	query.transform = Transform2D(0.0, center)
	query.collision_mask = collision_mask
	if not exclude.is_empty():
		query.exclude = exclude
	return world.direct_space_state.intersect_shape(query, 1).is_empty()
