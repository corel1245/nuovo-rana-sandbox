class_name PartUnit
extends Node3D

var part_id: int = -1
var item_data: ItemData = null
var shape_node: CollisionShape3D = null
var mesh_node: MeshInstance3D = null

var is_anchored: bool = false
var temperature_c: float = 20.0
var is_burning: bool = false
var is_powered: bool = false
var is_switch_on: bool = false
var voltage_v: float = 0.0
var fan_power: float = 0.0
var health_ratio: float = 1.0
var last_impact_impulse: float = 0.0

var _base_material: StandardMaterial3D = null
var _blade_pivot: Node3D = null
var _flame_mesh: MeshInstance3D = null
var _fluid_mesh: MeshInstance3D = null
var _fluid_mat: StandardMaterial3D = null
var _fluid_ratio: float = 0.0
var _fluid_text: String = ""


func setup(p_part_id: int, p_data: ItemData) -> void:
	part_id = p_part_id
	item_data = p_data
	name = "Part_%d_%s" % [part_id, String(item_data.item_id)]
	temperature_c = item_data.base_temp_c
	is_switch_on = item_data.switch_starts_on

	shape_node = CollisionShape3D.new()
	shape_node.name = "Shape_%d" % part_id
	shape_node.shape = item_data.create_collision_shape()

	mesh_node = MeshInstance3D.new()
	mesh_node.name = "Mesh_%d" % part_id
	if item_data.custom_scene != null:
		var custom_inst: Node = item_data.custom_scene.instantiate()
		add_child(custom_inst)
	else:
		mesh_node.mesh = item_data.create_placeholder_mesh()
		_base_material = item_data.create_placeholder_material()
		mesh_node.material_override = _base_material
		add_child(mesh_node)
	_setup_role_visuals()


func _setup_role_visuals() -> void:
	if item_data.part_role == ItemData.PartRole.FLUID_TANK:
		_setup_tank_visual()
	if item_data.part_role == ItemData.PartRole.FAN:
		_blade_pivot = Node3D.new()
		_blade_pivot.position = Vector3(0.0, 0.0, -item_data.size.z * 0.56)
		add_child(_blade_pivot)
		var mat: StandardMaterial3D = StandardMaterial3D.new()
		mat.albedo_color = Color(0.92, 0.94, 0.98)
		mat.roughness = 0.35
		for i: int in range(2):
			var blade: MeshInstance3D = MeshInstance3D.new()
			var bm: BoxMesh = BoxMesh.new()
			bm.size = Vector3(item_data.size.x * 1.15, 0.14, 0.05)
			blade.mesh = bm
			blade.material_override = mat
			blade.rotation.z = float(i) * PI * 0.5
			_blade_pivot.add_child(blade)
	_flame_mesh = MeshInstance3D.new()
	var cm: CylinderMesh = CylinderMesh.new()
	cm.top_radius = 0.03
	cm.bottom_radius = maxf(item_data.size.x * 0.30, 0.22)
	cm.height = 0.65
	_flame_mesh.mesh = cm
	_flame_mesh.position = Vector3(0.0, item_data.size.y * 0.5 + 0.32, 0.0)
	var fm: StandardMaterial3D = StandardMaterial3D.new()
	fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fm.albedo_color = Color(1.0, 0.48, 0.08, 0.85)
	_flame_mesh.material_override = fm
	_flame_mesh.visible = (item_data.part_role == ItemData.PartRole.HEAT_SOURCE)
	add_child(_flame_mesh)


func _setup_tank_visual() -> void:
	_fluid_mesh = MeshInstance3D.new()
	var cm: CylinderMesh = CylinderMesh.new()
	cm.top_radius = item_data.size.x * 0.34
	cm.bottom_radius = item_data.size.x * 0.34
	cm.height = 1.0
	_fluid_mesh.mesh = cm
	_fluid_mat = StandardMaterial3D.new()
	_fluid_mat.albedo_color = Color(0.22, 0.62, 0.96, 0.9)
	_fluid_mat.roughness = 0.25
	_fluid_mat.emission_enabled = true
	_fluid_mat.emission = Color(0.15, 0.4, 0.6)
	_fluid_mat.emission_energy_multiplier = 0.25
	_fluid_mesh.material_override = _fluid_mat
	_fluid_mesh.visible = false
	add_child(_fluid_mesh)


func set_fluid_visual(color: Color, ratio: float, text: String) -> void:
	_fluid_ratio = clampf(ratio, 0.0, 1.0)
	_fluid_text = text
	if _fluid_mat != null:
		_fluid_mat.albedo_color = Color(color.r, color.g, color.b, maxf(color.a, 0.65))
	if _fluid_mesh != null and item_data != null:
		var inner_h: float = maxf(item_data.size.y * 0.82, 0.05)
		var r: float = clampf(_fluid_ratio, 0.02, 1.0)
		_fluid_mesh.visible = _fluid_ratio > 0.01
		_fluid_mesh.scale = Vector3(1.0, inner_h * r, 1.0)
		_fluid_mesh.position = Vector3(0.0, -item_data.size.y * 0.41 + inner_h * r * 0.5, 0.0)


func _process(delta: float) -> void:
	if _blade_pivot != null and fan_power > 0.01:
		_blade_pivot.rotate_z(-fan_power * 13.0 * delta)
	if _flame_mesh != null:
		var hot: bool = is_burning or (item_data != null and item_data.part_role == ItemData.PartRole.HEAT_SOURCE)
		_flame_mesh.visible = hot
		if hot:
			var pulse: float = 0.92 + sin(float(Time.get_ticks_msec()) * 0.018 + float(part_id)) * 0.14
			_flame_mesh.scale = Vector3(pulse, pulse, pulse)


func apply_state_visuals() -> void:
	if _base_material == null or item_data == null:
		return
	var base: Color = item_data.albedo_color
	var tint: Color = base
	var emit_col: Color = Color.BLACK
	var emit_energy: float = 0.0

	if is_burning:
		tint = base.lerp(Color(1.0, 0.35, 0.06), 0.55)
		emit_col = Color(1.0, 0.42, 0.08)
		emit_energy = 1.6
	elif temperature_c > 50.0:
		var heat_t: float = clampf((temperature_c - 50.0) / 140.0, 0.0, 1.0)
		tint = base.lerp(Color(1.0, 0.38, 0.16), heat_t * 0.65)
		emit_col = Color(1.0, 0.28, 0.05)
		emit_energy = heat_t * 0.9
	elif temperature_c < 0.0:
		var cold_t: float = clampf(-temperature_c / 40.0, 0.0, 1.0)
		tint = base.lerp(Color(0.55, 0.88, 1.0), cold_t * 0.5)

	if item_data.part_role == ItemData.PartRole.SWITCH:
		tint = Color(0.22, 0.88, 0.52) if is_switch_on else Color(0.32, 0.34, 0.38)
	elif item_data.part_role == ItemData.PartRole.THERMAL_SWITCH:
		if is_switch_on:
			tint = Color(0.72, 0.80, 0.30)
			emit_col = Color(1.0, 0.58, 0.16)
			emit_energy = maxf(emit_energy, 0.55)
		else:
			tint = Color(0.42, 0.30, 0.18)
	elif is_powered:
		emit_col = emit_col.lerp(Color(0.25, 0.95, 0.92), 0.65)
		emit_energy = maxf(emit_energy, 0.85)

	if is_anchored:
		tint = tint.darkened(0.22)

	_base_material.albedo_color = Color(tint.r, tint.g, tint.b, item_data.opacity)
	_base_material.emission_enabled = emit_energy > 0.01
	_base_material.emission = emit_col
	_base_material.emission_energy_multiplier = emit_energy


func get_display_title() -> String:
	if item_data == null:
		return "Pezzo"
	return item_data.display_name


func get_status_suffix() -> String:
	var tags: PackedStringArray = PackedStringArray()
	if is_burning:
		tags.append("IN FIAMME %.0fC" % temperature_c)
	elif absf(temperature_c - 20.0) >= 12.0:
		tags.append("%.0fC" % temperature_c)
	if item_data != null:
		match item_data.part_role:
			ItemData.PartRole.SWITCH:
				tags.append("ON" if is_switch_on else "OFF")
			ItemData.PartRole.THERMAL_SWITCH:
				if is_switch_on:
					tags.append("SENS ON (>=%.0fC)" % item_data.trigger_temp_c)
				else:
					tags.append("SENS OFF (<%.0fC)" % item_data.trigger_temp_c)
			ItemData.PartRole.BATTERY:
				tags.append("%.0fV" % item_data.voltage_output)
			ItemData.PartRole.FAN:
				tags.append("Ventola %d%%" % roundi(fan_power * 100.0))
			ItemData.PartRole.CARGO:
				tags.append("CARICO")
			ItemData.PartRole.FLUID_TANK:
				if _fluid_text != "":
					tags.append(_fluid_text)
		if is_powered and item_data.part_role != ItemData.PartRole.BATTERY:
			tags.append("ALIM.")
	if tags.is_empty():
		return ""
	return " | " + " | ".join(tags)