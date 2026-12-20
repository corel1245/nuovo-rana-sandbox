class_name BondVisuals
extends Node3D

@export var registry: WorldRegistry
@export var joint_radius: float = 0.075
@export var hot_threshold: float = 0.50
@export var nail_color: Color = Color(0.85, 0.62, 0.20, 1.0)
@export var hot_color: Color = Color(1.0, 0.32, 0.05, 1.0)


class BondVisual extends RefCounted:
	var body_id: int = -1
	var bond_id: int = -1
	var part_a: int = -1
	var part_b: int = -1
	var def: BondDef = null
	var mesh: MeshInstance3D = null
	var mat: StandardMaterial3D = null


var _visuals: Array[BondVisual] = []
var _dirty: bool = true
var _pulse_time: float = 0.0


func _ready() -> void:
	_connect_registry()


func setup(p_registry: WorldRegistry) -> void:
	registry = p_registry
	_connect_registry()
	_dirty = true


func _connect_registry() -> void:
	if registry == null:
		return
	if not registry.body_merged.is_connected(_on_body_merged):
		registry.body_merged.connect(_on_body_merged)
	if not registry.body_split.is_connected(_on_body_split):
		registry.body_split.connect(_on_body_split)
	if not registry.body_removed.is_connected(_on_body_removed):
		registry.body_removed.connect(_on_body_removed)
	if not registry.bond_changed.is_connected(_on_bond_changed):
		registry.bond_changed.connect(_on_bond_changed)


func _on_body_merged(_survivor: ContraptionBody, _absorbed_id: int) -> void:
	_dirty = true


func _on_body_split(_source: ContraptionBody, _spawned: Array[ContraptionBody]) -> void:
	_dirty = true


func _on_body_removed(_removed_id: int) -> void:
	_dirty = true


func _on_bond_changed(_body_id: int) -> void:
	_dirty = true


func _process(delta: float) -> void:
	if registry == null:
		return
	if _dirty:
		_dirty = false
		_rebuild()
	_pulse_time += delta
	var pulse_sin: float = sin(_pulse_time * 9.0)
	for v: BondVisual in _visuals:
		if v.mesh == null or not is_instance_valid(v.mesh):
			_dirty = true
			continue
		var body: ContraptionBody = registry.get_body(v.body_id)
		if body == null or not body.has_part(v.part_a) or not body.has_part(v.part_b):
			_dirty = true
			continue
		var pa: Transform3D = body.get_part_world_xform(v.part_a)
		var pb: Transform3D = body.get_part_world_xform(v.part_b)
		v.mesh.global_position = (pa.origin + pb.origin) * 0.5

		if v.def == null or v.def.melt_temp_c <= 0.0:
			if v.mat != null:
				v.mat.albedo_color = nail_color
				v.mat.emission = nail_color
				v.mat.emission_energy_multiplier = 0.25
				v.mat.metallic = 0.7
				v.mat.roughness = 0.35
			v.mesh.scale = Vector3.ONE
			continue

		var part_a: PartUnit = body.get_part(v.part_a)
		var part_b: PartUnit = body.get_part(v.part_b)
		var ta: float = part_a.temperature_c if part_a != null else 20.0
		var tb: float = part_b.temperature_c if part_b != null else 20.0
		var ratio: float = clampf((maxf(ta, tb) - 20.0) / maxf(v.def.melt_temp_c - 20.0, 1.0), 0.0, 1.0)
		if ratio > hot_threshold:
			var t: float = clampf((ratio - hot_threshold) / maxf(1.0 - hot_threshold, 0.001), 0.0, 1.0)
			var col: Color = v.def.preview_color.lerp(hot_color, t)
			if v.mat != null:
				v.mat.albedo_color = col
				v.mat.emission = col
				v.mat.emission_energy_multiplier = lerpf(0.35, 2.4, t) * (0.88 + 0.12 * pulse_sin)
				v.mat.metallic = 0.0
				v.mat.roughness = 0.4
			var pulse: float = 1.0 + 0.22 * t * (0.5 + 0.5 * sin(_pulse_time * 10.0 + float(v.bond_id)))
			v.mesh.scale = Vector3.ONE * pulse
		else:
			if v.mat != null:
				v.mat.albedo_color = v.def.preview_color
				v.mat.emission = v.def.preview_color
				v.mat.emission_energy_multiplier = 0.35
				v.mat.metallic = 0.0
				v.mat.roughness = 0.45
			v.mesh.scale = Vector3.ONE


func _rebuild() -> void:
	_clear_visuals()
	if registry == null:
		return
	for body: ContraptionBody in registry.get_all_bodies():
		if not is_instance_valid(body):
			continue
		for edge: AssemblyGraph.BondEdge in body.graph.get_all_bonds():
			var v: BondVisual = BondVisual.new()
			v.body_id = body.body_id
			v.bond_id = edge.bond_id
			v.part_a = edge.part_a
			v.part_b = edge.part_b
			v.def = edge.def

			var mat: StandardMaterial3D = StandardMaterial3D.new()
			mat.albedo_color = nail_color if (edge.def != null and edge.def.kind == BondDef.Kind.NAIL) else (edge.def.preview_color if edge.def != null else Color.WHITE)
			mat.emission_enabled = true
			mat.emission = mat.albedo_color
			mat.emission_energy_multiplier = 0.3
			v.mat = mat

			var mi: MeshInstance3D = MeshInstance3D.new()
			var sm: SphereMesh = SphereMesh.new()
			sm.radius = joint_radius
			sm.height = joint_radius * 2.0
			mi.mesh = sm
			mi.material_override = mat
			add_child(mi)
			v.mesh = mi
			_visuals.append(v)


func _clear_visuals() -> void:
	for v: BondVisual in _visuals:
		if v.mesh != null and is_instance_valid(v.mesh):
			if v.mesh.get_parent() == self:
				remove_child(v.mesh)
			v.mesh.queue_free()
	_visuals.clear()


func _exit_tree() -> void:
	_clear_visuals()
