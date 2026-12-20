class_name FluidDef
extends Resource

@export var fluid_id: StringName = &""
@export var display_name: String = "Fluido"
@export var density: float = 1.0
@export var is_flammable: bool = false
@export var conducts_electricity: bool = false
@export var color: Color = Color(0.22, 0.62, 0.96, 0.85)
@export var base_temp_c: float = 20.0
@export var boil_temp_c: float = 100.0
@export var cooling_power: float = 1.0
