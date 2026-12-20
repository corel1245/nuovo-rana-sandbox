@tool
class_name PartMarker
extends Marker3D

@export var item_data: ItemData:
	set(value):
		item_data = value
		_refresh_preview()

@export var start_anchored: bool = false:
	set(value):
		start_anchored = value
		_refresh_preview()

var _preview_root: Node3D = null


func _ready() -> void:
	_refresh_preview()


func _exit_tree() -> void:
	_clear_preview()


func _refresh_preview() -> void:
	if not Engine.is_editor_hint():
		_clear_preview()
		return
	_clear_preview()
	if item_data == null or not is_inside_tree():
		return
	var root: Node3D = Node3D.new()
	root.name = "__EditorPreview"
	add_child(root)
	_preview_root = root

	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.mesh = _make_base_mesh()
	mi.material_override = _make_base_material()
	root.add_child(mi)

	if item_data.part_role == ItemData.PartRole.FAN:
		_build_fan_indicator(root)
	elif item_data.part_role == ItemData.PartRole.HEAT_SOURCE:
		_build_flame_indicator(root)


func _make_base_mesh() -> Mesh:
	var sz: Vector3 = item_data.size
	match item_data.shape_kind:
		ItemData.ShapeKind.SPHERE:
			var sphere: SphereMesh = SphereMesh.new()
			sphere.radius = sz.x * 0.5
			sphere.height = sz.x
			return sphere
		ItemData.ShapeKind.CYLINDER:
			var cyl: CylinderMesh = CylinderMesh.new()
			cyl.top_radius = sz.x * 0.5
			cyl.bottom_radius = sz.x * 0.5
			cyl.height = sz.y
			return cyl
		ItemData.ShapeKind.CAPSULE:
			var cap: CapsuleMesh = CapsuleMesh.new()
			cap.radius = sz.x * 0.5
			cap.height = maxf(sz.y, sz.x)
			return cap
		_:
			var box: BoxMesh = BoxMesh.new()
			box.size = sz
			return box


func _make_base_material() -> StandardMaterial3D:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	var col: Color = item_data.albedo_color
	mat.albedo_color = Color(col.r, col.g, col.b, item_data.opacity)
	mat.roughness = item_data.roughness
	mat.metallic = item_data.metallic
	if item_data.opacity < 0.99:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return mat


func _build_fan_indicator(root: Node3D) -> void:
	var blade_mat: StandardMaterial3D = _unshaded(Color(0.92, 0.94, 0.98, 0.9))
	var arrow_mat: StandardMaterial3D = _unshaded(Color(0.35, 0.85, 1.0, 0.85))
	var blade_len: float = item_data.size.x * 1.15
	var z_off: float = -item_data.size.z * 0.56

	# Pale stilizzate davanti alla ventola.
	for i: int in range(2):
		var blade: MeshInstance3D = MeshInstance3D.new()
		var bm: BoxMesh = BoxMesh.new()
		bm.size = Vector3(blade_len, 0.14, 0.05)
		blade.mesh = bm
		blade.material_override = blade_mat
		blade.position = Vector3(0.0, 0.0, z_off)
		blade.rotation.z = float(i) * PI * 0.5
		root.add_child(blade)

	# Freccia direzione flusso: la ventola soffia verso -Z locale.
	var front_z: float = -item_data.size.z * 0.5
	var shaft: MeshInstance3D = MeshInstance3D.new()
	var sm: CylinderMesh = CylinderMesh.new()
	sm.top_radius = 0.03
	sm.bottom_radius = 0.03
	sm.height = 0.6
	shaft.mesh = sm
	shaft.material_override = arrow_mat
	shaft.rotation.x = -PI * 0.5
	shaft.position = Vector3(0.0, 0.0, front_z - 0.44)
	root.add_child(shaft)

	var tip: MeshInstance3D = MeshInstance3D.new()
	var tm: CylinderMesh = CylinderMesh.new()
	tm.top_radius = 0.0
	tm.bottom_radius = 0.09
	tm.height = 0.2
	tip.mesh = tm
	tip.material_override = arrow_mat
	tip.rotation.x = -PI * 0.5
	tip.position = Vector3(0.0, 0.0, front_z - 0.84)
	root.add_child(tip)


func _build_flame_indicator(root: Node3D) -> void:
	var flame_mat: StandardMaterial3D = StandardMaterial3D.new()
	flame_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	flame_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	flame_mat.albedo_color = Color(1.0, 0.48, 0.08, 0.85)

	var flame: MeshInstance3D = MeshInstance3D.new()
	var fm: CylinderMesh = CylinderMesh.new()
	fm.top_radius = 0.03
	fm.bottom_radius = maxf(item_data.size.x * 0.30, 0.22)
	fm.height = 0.65
	flame.mesh = fm
	flame.material_override = flame_mat
	flame.position = Vector3(0.0, item_data.size.y * 0.5 + 0.32, 0.0)
	root.add_child(flame)


func _unshaded(col: Color) -> StandardMaterial3D:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = col
	return m


func _clear_preview() -> void:
	if _preview_root != null and is_instance_valid(_preview_root):
		if _preview_root.get_parent() == self:
			remove_child(_preview_root)
		_preview_root.free()
	_preview_root = null
