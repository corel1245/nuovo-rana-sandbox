class_name ChassisMounts
extends Node

@export var registry: WorldRegistry
@export var player: PlayerController
@export var grab_controller: GrabController
@export var slot_markers: Array[Marker3D] = []
@export var max_slot_mass_kg: float = 25.0

var _slot_body_ids: Array[int] = []


func _ready() -> void:
	_ensure_slots()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"mount_slot_1"):
		toggle_slot(0)
		return
	if event.is_action_pressed(&"mount_slot_2"):
		toggle_slot(1)


func _ensure_slots() -> void:
	while _slot_body_ids.size() < slot_markers.size():
		_slot_body_ids.append(-1)


func _physics_process(_delta: float) -> void:
	if registry == null:
		return
	_ensure_slots()
	for i: int in range(slot_markers.size()):
		var bid: int = _slot_body_ids[i]
		if bid <= 0:
			continue
		var body: ContraptionBody = registry.get_body(bid)
		if body == null or not is_instance_valid(body):
			_slot_body_ids[i] = -1
			continue
		var marker: Marker3D = slot_markers[i]
		if marker != null and is_instance_valid(marker):
			body.global_transform = marker.global_transform


func toggle_slot(slot_idx: int) -> void:
	_ensure_slots()
	if slot_idx < 0 or slot_idx >= slot_markers.size():
		return
	if registry == null or player == null:
		return
	var slot_marker: Marker3D = slot_markers[slot_idx]
	if slot_marker == null or not is_instance_valid(slot_marker):
		return

	var cur_id: int = _slot_body_ids[slot_idx]
	var cur_body: ContraptionBody = registry.get_body(cur_id) if cur_id > 0 else null
	if cur_body != null and is_instance_valid(cur_body):
		_unequip(slot_idx, cur_body)
		return
	_slot_body_ids[slot_idx] = -1

	var aimed: ContraptionBody = grab_controller.aimed_body if grab_controller != null else null
	var aimed_part: PartUnit = grab_controller.aimed_part if grab_controller != null else null
	if aimed == null or aimed_part == null or not is_instance_valid(aimed):
		_flash("Slot %d: mira un pezzo" % (slot_idx + 1))
		return
	if aimed.part_count() != 1:
		_flash("Slot %d: serve 1 solo pezzo" % (slot_idx + 1))
		return
	if aimed.mass > max_slot_mass_kg:
		_flash("Slot %d: troppo pesante (%.0f kg)" % [slot_idx + 1, aimed.mass])
		return
	if aimed.is_any_part_anchored():
		_flash("Slot %d: pezzo ancorato" % (slot_idx + 1))
		return
	if aimed_part.is_burning:
		_flash("Slot %d: in fiamme" % (slot_idx + 1))
		return
	for i: int in range(_slot_body_ids.size()):
		if _slot_body_ids[i] == aimed.body_id:
			_flash("Gia montato nello slot %d" % (i + 1))
			return
	if grab_controller != null and grab_controller.held_body == aimed:
		grab_controller.release_held()

	aimed.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	aimed.freeze = true
	aimed.collision_layer = 0
	aimed.collision_mask = 0
	aimed.sleeping = false
	aimed.global_transform = slot_marker.global_transform
	_slot_body_ids[slot_idx] = aimed.body_id
	_flash("Slot %d: %s montato" % [slot_idx + 1, aimed_part.get_display_title()])


func _unequip(slot_idx: int, body: ContraptionBody) -> void:
	_slot_body_ids[slot_idx] = -1
	var drop_pos: Vector3 = player.get_aim_origin() + player.get_aim_direction() * 1.6
	var min_y: float = player.global_position.y + 0.6
	drop_pos.y = maxf(drop_pos.y, min_y)
	var drop_basis: Basis = body.global_transform.basis.orthonormalized()
	body.freeze = false
	body.freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
	body.collision_layer = PhysicsLayers.MASK_PARTS
	body.collision_mask = PhysicsLayers.PART_MASK_SOLID
	body.sleeping = false
	body.linear_velocity = Vector3.ZERO
	body.angular_velocity = Vector3.ZERO
	body.global_transform = Transform3D(drop_basis, drop_pos)
	body.recompute_properties()
	body.sleeping = false
	_flash("Slot %d sganciato" % (slot_idx + 1))


func get_total_mounted_mass_kg() -> float:
	if registry == null:
		return 0.0
	_ensure_slots()
	var total: float = 0.0
	for i: int in range(_slot_body_ids.size()):
		var bid: int = _slot_body_ids[i]
		if bid <= 0:
			continue
		var body: ContraptionBody = registry.get_body(bid)
		if body != null and is_instance_valid(body):
			total += body.mass
	return total


func get_slots_summary() -> String:
	_ensure_slots()
	var parts: PackedStringArray = PackedStringArray()
	for i: int in range(slot_markers.size()):
		var bid: int = _slot_body_ids[i] if i < _slot_body_ids.size() else -1
		var body: ContraptionBody = registry.get_body(bid) if (registry != null and bid > 0) else null
		if body != null and is_instance_valid(body):
			var title: String = "Pezzo"
			var all_parts: Array[PartUnit] = body.get_all_parts()
			if not all_parts.is_empty():
				title = all_parts[0].get_display_title()
			parts.append("[%d] %s (%.0fkg)" % [i + 1, title, body.mass])
		else:
			parts.append("[%d] Vuoto" % [i + 1])
	return " | ".join(parts)


func _flash(msg: String) -> void:
	if grab_controller != null:
		grab_controller.flash_message(msg)
