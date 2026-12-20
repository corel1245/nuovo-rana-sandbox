class_name ItemData
extends Resource

enum ShapeKind {
	BOX,
	SPHERE,
	CYLINDER,
	CAPSULE,
}

enum PartRole {
	NONE,
	HEAT_SOURCE,
	FAN,
	BATTERY,
	SWITCH,
	CARGO,
	THERMAL_SWITCH,
	FLUID_TANK,
}

@export_group("Identita")
@export var item_id: StringName = &""
@export var display_name: String = "Oggetto"
@export var short_desc: String = ""
@export var part_role: PartRole = PartRole.NONE
@export var switch_starts_on: bool = false
@export var trigger_temp_c: float = 55.0
@export var wind_force_n: float = 165.0
@export var tank_capacity_l: float = 12.0
@export var default_fluid: FluidDef

@export_group("Geometria e Massa")
@export var shape_kind: ShapeKind = ShapeKind.BOX
@export var size: Vector3 = Vector3.ONE
@export var mass_kg: float = 10.0
@export var custom_scene: PackedScene

@export_group("Fisica per Contatto")
@export_range(0.0, 2.0, 0.01) var friction: float = 0.65
@export_range(0.0, 1.0, 0.01) var bounce: float = 0.05
@export_range(0.0, 1.0, 0.01) var impact_damping: float = 0.0
@export var is_fragile: bool = false
@export var break_impulse: float = 250.0
@export var allow_anchor: bool = true

@export_group("Termodinamica")
@export var base_temp_c: float = 20.0
@export var thermal_conductivity: float = 0.15
@export var heat_capacity: float = 100.0
@export var ignition_temp_c: float = -1.0
@export var melt_temp_c: float = -1.0
@export var heat_output_w: float = 0.0

@export_group("Elettricita")
@export_range(0.0, 1.0, 0.01) var electrical_conductivity: float = 0.0
@export var voltage_output: float = 0.0
@export var power_draw_w: float = 0.0

@export_group("Aspetto Placeholder")
@export var albedo_color: Color = Color(0.68, 0.50, 0.34, 1.0)
@export_range(0.0, 1.0, 0.01) var roughness: float = 0.72
@export_range(0.0, 1.0, 0.01) var metallic: float = 0.0
@export_range(0.05, 1.0, 0.01) var opacity: float = 1.0


func create_collision_shape() -> Shape3D:
	match shape_kind:
		ShapeKind.SPHERE:
			var sphere: SphereShape3D = SphereShape3D.new()
			sphere.radius = size.x * 0.5
			return sphere
		ShapeKind.CYLINDER:
			var cyl: CylinderShape3D = CylinderShape3D.new()
			cyl.radius = size.x * 0.5
			cyl.height = size.y
			return cyl
		ShapeKind.CAPSULE:
			var cap: CapsuleShape3D = CapsuleShape3D.new()
			cap.radius = size.x * 0.5
			cap.height = maxf(size.y, size.x)
			return cap
		_:
			var box: BoxShape3D = BoxShape3D.new()
			box.size = size
			return box


func create_placeholder_mesh() -> Mesh:
	match shape_kind:
		ShapeKind.SPHERE:
			var sphere: SphereMesh = SphereMesh.new()
			sphere.radius = size.x * 0.5
			sphere.height = size.x
			return sphere
		ShapeKind.CYLINDER:
			var cyl: CylinderMesh = CylinderMesh.new()
			cyl.top_radius = size.x * 0.5
			cyl.bottom_radius = size.x * 0.5
			cyl.height = size.y
			return cyl
		ShapeKind.CAPSULE:
			var cap: CapsuleMesh = CapsuleMesh.new()
			cap.radius = size.x * 0.5
			cap.height = maxf(size.y, size.x)
			return cap
		_:
			var box: BoxMesh = BoxMesh.new()
			box.size = size
			return box


func create_placeholder_material() -> StandardMaterial3D:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = Color(albedo_color.r, albedo_color.g, albedo_color.b, opacity)
	mat.roughness = roughness
	mat.metallic = metallic
	if opacity < 0.99:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return mat