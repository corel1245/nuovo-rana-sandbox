class_name FluidRenderer
extends Node3D

# Visuale sostituibile (domani Metaball): legge solo lo stato dei FluidBlob.
var _visuals: Dictionary[int, MeshInstance3D] = {}
var _mats: Dictionary[int, StandardMaterial3D] = {}
var _base_mesh: SphereMesh = null


func sync_blobs(blobs: Array[FluidBlob]) -> void:
	var alive: Dictionary[int, bool] = {}
	for b: FluidBlob in blobs:
		if not is_instance_valid(b):
			continue
		var key: int = b.get_instance_id()
		alive[key] = true
		var mi: MeshInstance3D = null
		if _visuals.has(key) and is_instance_valid(_visuals[key]):
			mi = _visuals[key]
		else:
			mi = _make_visual(key)
		var r: float = b.get_radius()
		mi.global_position = b.global_position
		mi.scale = Vector3(r * 1.06, r * 1.06, r * 1.06)
		_update_material(_mats[key], b)

	var stale: Array[int] = []
	for key: int in _visuals.keys():
		if not alive.has(key):
			stale.append(key)
	for key: int in stale:
		var old_mi: MeshInstance3D = _visuals[key]
		if is_instance_valid(old_mi):
			old_mi.queue_free()
		_visuals.erase(key)
		_mats.erase(key)


func _make_visual(key: int) -> MeshInstance3D:
	if _base_mesh == null:
		_base_mesh = SphereMesh.new()
		_base_mesh.radius = 1.0
		_base_mesh.height = 2.0
		_base_mesh.radial_segments = 16
		_base_mesh.rings = 8
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.mesh = _base_mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.roughness = 0.10
	mat.metallic = 0.0
	mat.albedo_color = Color(0.30, 0.70, 0.95, 0.85)
	mat.emission_enabled = false
	mi.material_override = mat
	add_child(mi)
	_visuals[key] = mi
	_mats[key] = mat
	return mi


func _update_material(mat: StandardMaterial3D, b: FluidBlob) -> void:
	if mat == null:
		return
	var col: Color = Color(0.55, 0.70, 0.85, 0.85)
	var boil: float = 100.0
	if b.fluid_def != null:
		col = b.fluid_def.color
		boil = b.fluid_def.boil_temp_c
	var boil_t: float = clampf((b.temp_c - (boil - 15.0)) / 25.0, 0.0, 1.0)
	if boil_t > 0.0:
		col = col.lerp(Color(0.94, 0.96, 1.0, col.a * 0.55), boil_t * 0.65)
	if b.is_burning:
		col = col.lerp(Color(1.0, 0.45, 0.08, 0.95), 0.65)
		mat.emission_enabled = true
		mat.emission = Color(1.0, 0.42, 0.06)
		mat.emission_energy_multiplier = 2.2
	else:
		mat.emission_enabled = false
	mat.albedo_color = Color(col.r, col.g, col.b, clampf(col.a, 0.25, 0.95))
