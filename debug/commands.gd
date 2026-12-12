@tool
extends RefCounted

enum CollisionMode {
	NORMAL,
	OVERLAY,
	COLLISION_ONLY,
}

const SET_COLLISION_MODE: String = "set_collision_mode"
const SET_ENEMY_PLACEMENT: String = "set_enemy_placement"
