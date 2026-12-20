class_name BondDef
extends Resource

enum Kind {
	GLUE,
	NAIL,
	ROPE,
}

@export var bond_id: StringName = &"glue"
@export var display_name: String = "Colla"
@export var kind: Kind = Kind.GLUE
@export var rigid_weld: bool = true
@export var max_linear_impulse: float = 220.0
@export var max_torque_impulse: float = 160.0
@export var melt_temp_c: float = 85.0
@export var conducts_heat: bool = true
@export var conducts_electricity: bool = false
@export var preview_color: Color = Color(0.24, 0.94, 0.62, 1.0)