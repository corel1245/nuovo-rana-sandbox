class_name PhysicsLayers
extends RefCounted

const LAYER_WORLD: int = 1
const LAYER_PLAYER: int = 2
const LAYER_PARTS: int = 3
const LAYER_FLUID: int = 4
const LAYER_SENSORS: int = 5

const MASK_WORLD: int = 1 << (LAYER_WORLD - 1)
const MASK_PLAYER: int = 1 << (LAYER_PLAYER - 1)
const MASK_PARTS: int = 1 << (LAYER_PARTS - 1)
const MASK_FLUID: int = 1 << (LAYER_FLUID - 1)
const MASK_SENSORS: int = 1 << (LAYER_SENSORS - 1)

# Jolt valuta la collisione in modo simmetrico su entrambi i corpi.
const PLAYER_MASK: int = MASK_WORLD | MASK_PARTS
const PART_MASK_SOLID: int = MASK_WORLD | MASK_PARTS | MASK_PLAYER | MASK_FLUID
const RAY_AIM_MASK: int = MASK_WORLD | MASK_PARTS