class_name PhysicsLayers
extends Object

const PLAYFIELD_BIT: int = 1
const FLIPPER_BIT: int = 2
const HURTBOX_BIT: int = 3
const BALL_BIT: int = 4
const ENEMY_BIT: int = 5
const PICKUP_BIT: int = 6

const PLAYFIELD: int = 1 << (PLAYFIELD_BIT - 1)
const FLIPPER: int = 1 << (FLIPPER_BIT - 1)
const HURTBOX: int = 1 << (HURTBOX_BIT - 1)
const BALL: int = 1 << (BALL_BIT - 1)
const ENEMY: int = 1 << (ENEMY_BIT - 1)
const PICKUP: int = 1 << (PICKUP_BIT - 1)
