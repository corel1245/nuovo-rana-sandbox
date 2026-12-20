class_name FluidBlob
extends RigidBody3D

# Globo macroscopico di fluido versato: ZERO mesh, la grafica e delegata a FluidRenderer.
var blob_id: int = -1
var fluid_def: FluidDef = null
var volume_l: float = 1.5
var temp_c: float = 20.0
var is_burning: bool = false
var age_sec: float = 0.0
var burn_timer: float = 0.0

var _shape: SphereShape3D = null


func _init() -> void:
	collision_layer = PhysicsLayers.MASK_FLUID
	collision_mask = PhysicsLayers.MASK_WORLD | PhysicsLayers.MASK_PARTS | PhysicsLayers.MASK_FLUID
	mass = 2.0
	continuous_cd = false
	contact_monitor = true
	max_contacts_reported = 4


func _ready() -> void:
	collision_layer = PhysicsLayers.MASK_FLUID
	collision_mask = PhysicsLayers.MASK_WORLD | PhysicsLayers.MASK_PARTS | PhysicsLayers.MASK_FLUID
	continuous_cd = false
	contact_monitor = true
	max_contacts_reported = 4
	if _shape == null:
		_shape = SphereShape3D.new()
	if get_node_or_null("Shape") == null:
		var cs: CollisionShape3D = CollisionShape3D.new()
		cs.name = "Shape"
		cs.shape = _shape
		add_child(cs)
	get_radius()


func setup(p_blob_id: int, p_def: FluidDef, p_volume_l: float, p_temp_c: float) -> void:
	blob_id = p_blob_id
	fluid_def = p_def
	volume_l = maxf(p_volume_l, 0.2)
	temp_c = p_temp_c
	if fluid_def != null:
		mass = maxf(fluid_def.density * volume_l, 0.3)
	get_radius()


func get_radius() -> float:
	var r: float = clampf(0.18 * pow(maxf(volume_l, 0.2), 0.3333), 0.14, 0.38)
	if _shape == null:
		_shape = SphereShape3D.new()
	_shape.radius = r
	return r
