extends Node3D

@export var registry: WorldRegistry
@export var player: PlayerController
@export var grab_controller: GrabController
@export var grab_visuals: GrabVisuals
@export var hud: MinimalHud
@export var props: Node3D
@export var sled_setup: Node3D
@export var wire_system: WireSystem
@export var quest_zone: QuestZone
@export var air_grid: AirGrid3D
@export var chassis_mounts: ChassisMounts
@export var fluid_renderer: FluidRenderer
@export var fluid_system: FluidSystem


func _enter_tree() -> void:
	InputBootstrap.ensure_actions()


func _ready() -> void:
	if player == null or registry == null:
		return
	if chassis_mounts == null:
		chassis_mounts = player.chassis_mounts
	if chassis_mounts != null:
		chassis_mounts.registry = registry
	if air_grid != null:
		air_grid.player = player
	if fluid_system != null:
		fluid_system.registry = registry
		fluid_system.renderer = fluid_renderer
	if grab_controller == null:
		grab_controller = player.grab_controller
	if grab_controller != null:
		if fluid_system != null:
			grab_controller.fluid_system = fluid_system
		grab_controller.setup(player, registry, wire_system)
	if grab_visuals != null and grab_controller != null:
		grab_visuals.setup(grab_controller, player)
	if hud != null:
		hud.setup(player, grab_controller, quest_zone)
	_spawn_markers(props)
	_spawn_sled()


func _spawn_markers(container: Node3D) -> void:
	if container == null:
		return
	for child: Node in container.get_children():
		if not (child is PartMarker):
			continue
		var marker: PartMarker = child as PartMarker
		if marker.item_data == null:
			continue
		registry.spawn_part(marker.item_data, marker.global_transform, marker.start_anchored)


func _spawn_sled() -> void:
	if sled_setup == null:
		return
	var markers: Array[PartMarker] = []
	for child: Node in sled_setup.get_children():
		if not (child is PartMarker):
			continue
		var marker: PartMarker = child as PartMarker
		if marker.item_data != null:
			markers.append(marker)
	if markers.is_empty():
		return
	var base: ContraptionBody = registry.spawn_part(markers[0].item_data, markers[0].global_transform, markers[0].start_anchored)
	var base_parts: Array[PartUnit] = base.get_all_parts()
	if base_parts.is_empty():
		return
	var base_pid: int = base_parts[0].part_id
	for i: int in range(1, markers.size()):
		var donor: ContraptionBody = registry.spawn_part(markers[i].item_data, markers[i].global_transform, markers[i].start_anchored)
		var donor_parts: Array[PartUnit] = donor.get_all_parts()
		if donor_parts.is_empty():
			continue
		var donor_pid: int = donor_parts[0].part_id
		registry.request_merge(base.body_id, base_pid, donor.body_id, donor_pid, markers[i].global_transform, registry.glue_def)
	registry.commit_topology_changes()
