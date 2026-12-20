class_name QuestZone
extends Area3D

signal quest_completed(title: String)

@export var quest_title: String = "Porta il Carico intatto nell'area verde"
@export var required_role: ItemData.PartRole = ItemData.PartRole.CARGO
@export var required_count: int = 1
@export var max_allowed_temp_c: float = 85.0
@export var zone_mesh: MeshInstance3D

var completed: bool = false
var status_text: String = ""
var _check_accum: float = 0.0


func _ready() -> void:
	collision_layer = PhysicsLayers.MASK_SENSORS
	collision_mask = PhysicsLayers.MASK_PARTS
	monitoring = true
	monitorable = false
	status_text = quest_title


func _process(delta: float) -> void:
	if completed:
		return
	_check_accum += delta
	if _check_accum < 0.25:
		return
	_check_accum = 0.0
	_evaluate()


func _evaluate() -> void:
	var valid_count: int = 0
	var overheated: bool = false
	for body: Node3D in get_overlapping_bodies():
		if not (body is ContraptionBody):
			continue
		var cb: ContraptionBody = body as ContraptionBody
		for part: PartUnit in cb.get_all_parts():
			if part.item_data.part_role != required_role:
				continue
			if part.is_burning or part.temperature_c >= max_allowed_temp_c:
				overheated = true
			else:
				valid_count += 1

	if valid_count >= required_count:
		completed = true
		status_text = "COMPLETATA: %s" % quest_title
		if zone_mesh != null and zone_mesh.material_override is StandardMaterial3D:
			var m: StandardMaterial3D = zone_mesh.material_override as StandardMaterial3D
			m.albedo_color = Color(0.22, 0.96, 0.45, 0.38)
		quest_completed.emit(quest_title)
	elif overheated:
		status_text = "%s (ATTENZIONE: carico troppo caldo!)" % quest_title
	else:
		status_text = "%s (%d/%d)" % [quest_title, valid_count, required_count]