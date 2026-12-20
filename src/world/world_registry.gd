class_name WorldRegistry
extends Node3D

signal body_spawned(body: ContraptionBody)
signal body_removed(body_id: int)
signal body_merged(survivor: ContraptionBody, absorbed_body_id: int)
signal body_split(source: ContraptionBody, spawned_bodies: Array[ContraptionBody])
signal bond_changed(body_id: int)

class MergeRequest extends RefCounted:
	var body_a_id: int = -1
	var part_a_id: int = -1
	var body_b_id: int = -1
	var part_b_id: int = -1
	var snap_xform_b_part: Transform3D = Transform3D.IDENTITY
	var bond_def: BondDef = null


class DetachRequest extends RefCounted:
	var body_id: int = -1
	var part_id: int = -1


class BreakBondRequest extends RefCounted:
	var body_id: int = -1
	var bond_id: int = -1


var id_pool: IdPool = IdPool.new()
var glue_def: BondDef = null
var nail_def: BondDef = null

var _bodies: Dictionary[int, ContraptionBody] = {}
var _part_to_body: Dictionary[int, ContraptionBody] = {}
var _pending_merges: Array[MergeRequest] = []
var _pending_detaches: Array[DetachRequest] = []
var _pending_breaks: Array[BreakBondRequest] = []
var _pending_anchors: PackedInt32Array = PackedInt32Array()


func _ready() -> void:
	process_physics_priority = 10
	if glue_def == null:
		glue_def = BondDef.new()
		glue_def.bond_id = &"glue"
		glue_def.display_name = "Colla"
		glue_def.kind = BondDef.Kind.GLUE
		glue_def.max_linear_impulse = 220.0
		glue_def.melt_temp_c = 85.0
	if nail_def == null:
		nail_def = BondDef.new()
		nail_def.bond_id = &"nail"
		nail_def.display_name = "Chiodo"
		nail_def.kind = BondDef.Kind.NAIL
		nail_def.max_linear_impulse = 750.0
		nail_def.melt_temp_c = -1.0
		nail_def.conducts_electricity = true
		nail_def.preview_color = Color(0.95, 0.72, 0.25, 1.0)


func _physics_process(_delta: float) -> void:
	commit_topology_changes()


func spawn_part(data: ItemData, world_xform: Transform3D, start_anchored: bool = false) -> ContraptionBody:
	var body: ContraptionBody = ContraptionBody.new()
	var bid: int = id_pool.alloc_body_id()
	var pid: int = id_pool.alloc_part_id()
	body.configure_id(bid)
	body.transform = world_xform

	var part: PartUnit = PartUnit.new()
	part.setup(pid, data)
	part.is_anchored = start_anchored
	body.add_part_node(part, Transform3D.IDENTITY, true)
	body.recompute_properties()
	part.apply_state_visuals()

	add_child(body)
	_bodies[bid] = body
	_part_to_body[pid] = body
	body_spawned.emit(body)
	return body


func get_body(body_id: int) -> ContraptionBody:
	if not _bodies.has(body_id):
		return null
	return _bodies[body_id]


func get_all_bodies() -> Array[ContraptionBody]:
	var out: Array[ContraptionBody] = []
	for bid: int in _bodies.keys():
		out.append(_bodies[bid])
	return out


func get_body_for_part(part_id: int) -> ContraptionBody:
	if not _part_to_body.has(part_id):
		return null
	return _part_to_body[part_id]


func request_merge(
	body_a_id: int,
	part_a_id: int,
	body_b_id: int,
	part_b_id: int,
	snap_xform_b_part: Transform3D,
	bond_def: BondDef
) -> void:
	if body_a_id == body_b_id or bond_def == null:
		return
	var req: MergeRequest = MergeRequest.new()
	req.body_a_id = body_a_id
	req.part_a_id = part_a_id
	req.body_b_id = body_b_id
	req.part_b_id = part_b_id
	req.snap_xform_b_part = snap_xform_b_part
	req.bond_def = bond_def
	_pending_merges.append(req)


func request_detach_part(body_id: int, part_id: int) -> void:
	var req: DetachRequest = DetachRequest.new()
	req.body_id = body_id
	req.part_id = part_id
	_pending_detaches.append(req)


func request_break_bond(body_id: int, bond_id: int) -> void:
	var req: BreakBondRequest = BreakBondRequest.new()
	req.body_id = body_id
	req.bond_id = bond_id
	_pending_breaks.append(req)


func request_toggle_anchor(body_id: int, part_id: int) -> void:
	_pending_anchors.append(body_id)
	_pending_anchors.append(part_id)


func commit_topology_changes() -> void:
	if _pending_merges.is_empty() and _pending_detaches.is_empty() and _pending_breaks.is_empty() and _pending_anchors.is_empty():
		return

	var merges: Array[MergeRequest] = _pending_merges.duplicate()
	var detaches: Array[DetachRequest] = _pending_detaches.duplicate()
	var breaks: Array[BreakBondRequest] = _pending_breaks.duplicate()
	var anchors: PackedInt32Array = _pending_anchors.duplicate()
	_pending_merges.clear()
	_pending_detaches.clear()
	_pending_breaks.clear()
	_pending_anchors.clear()

	for m: MergeRequest in merges:
		_execute_merge(m)

	var dirty_bodies: Dictionary[int, bool] = {}
	for br: BreakBondRequest in breaks:
		var body: ContraptionBody = get_body(br.body_id)
		if body != null and body.graph.remove_bond(br.bond_id) != null:
			dirty_bodies[br.body_id] = true

	for d: DetachRequest in detaches:
		var body: ContraptionBody = get_body(d.body_id)
		if body != null and body.has_part(d.part_id):
			var edges: Array[AssemblyGraph.BondEdge] = body.graph.get_bonds_for_part(d.part_id)
			for e: AssemblyGraph.BondEdge in edges:
				body.graph.remove_bond(e.bond_id)
			if not edges.is_empty():
				dirty_bodies[d.body_id] = true

	for bid: int in dirty_bodies.keys():
		_split_body_if_needed(bid)

	var idx: int = 0
	while idx + 1 < anchors.size():
		var bid: int = anchors[idx]
		var pid: int = anchors[idx + 1]
		idx += 2
		var b: ContraptionBody = get_body(bid)
		if b == null:
			continue
		var part: PartUnit = b.get_part(pid)
		if part == null or not part.item_data.allow_anchor:
			continue
		part.is_anchored = not part.is_anchored
		part.apply_state_visuals()
		b.recompute_properties()
		bond_changed.emit(bid)


func _execute_merge(req: MergeRequest) -> void:
	var body_a: ContraptionBody = get_body(req.body_a_id)
	var body_b: ContraptionBody = get_body(req.body_b_id)
	if body_a == null or body_b == null or body_a == body_b:
		return
	if not body_a.has_part(req.part_a_id) or not body_b.has_part(req.part_b_id):
		return

	# Mantiene fermo il corpo ancorato o piu pesante come survivor.
	var a_anchored: bool = body_a.is_any_part_anchored()
	var b_anchored: bool = body_b.is_any_part_anchored()
	var survivor: ContraptionBody = body_a
	var donor: ContraptionBody = body_b
	var donor_ref_part_id: int = req.part_b_id
	var donor_ref_target_xf: Transform3D = req.snap_xform_b_part

	if b_anchored and not a_anchored:
		survivor = body_b
		donor = body_a
		var b_part_world: Transform3D = body_b.get_part_world_xform(req.part_b_id)
		var delta_b: Transform3D = b_part_world * req.snap_xform_b_part.affine_inverse()
		donor_ref_part_id = req.part_a_id
		donor_ref_target_xf = delta_b * body_a.get_part_world_xform(req.part_a_id)

	var donor_ref_part: PartUnit = donor.get_part(donor_ref_part_id)
	var donor_new_world_xf: Transform3D = donor_ref_target_xf * donor_ref_part.transform.affine_inverse()
	var survivor_inv: Transform3D = survivor.global_transform.affine_inverse()

	# Silenzia subito il donor su Jolt prima del trasferimento.
	var donor_id: int = donor.body_id
	donor.collision_layer = 0
	donor.collision_mask = 0
	donor.freeze = true

	var moved_parts: Array[PartUnit] = donor.get_all_parts()
	var local_xforms: Dictionary[int, Transform3D] = {}
	for part: PartUnit in moved_parts:
		var part_world_after: Transform3D = donor_new_world_xf * part.transform
		local_xforms[part.part_id] = survivor_inv * part_world_after

	var bridge_id: int = id_pool.alloc_bond_id()
	if not survivor.graph.merge_from(donor.graph, bridge_id, req.part_a_id, req.part_b_id, req.bond_def):
		push_warning("Merge fallito tra body %d e %d" % [survivor.body_id, donor_id])
		return

	for part: PartUnit in moved_parts:
		donor.detach_part_nodes(part.part_id)
		survivor.add_part_node(part, local_xforms[part.part_id], false)
		_part_to_body[part.part_id] = survivor

	survivor.recompute_properties()
	_bodies.erase(donor_id)
	donor.queue_free()

	if OS.is_debug_build():
		var errs: PackedStringArray = survivor.debug_validate_integrity()
		for e: String in errs:
			push_error(e)

	body_removed.emit(donor_id)
	body_merged.emit(survivor, donor_id)
	bond_changed.emit(survivor.body_id)


func _split_body_if_needed(body_id: int) -> void:
	var source: ContraptionBody = get_body(body_id)
	if source == null:
		return
	var islands: Array[PackedInt32Array] = source.graph.compute_islands()
	if islands.size() <= 1:
		bond_changed.emit(body_id)
		return

	# L'isola ancorata (o la piu grande) resta sul corpo sorgente senza muoverne la transform.
	var keep_idx: int = 0
	var best_score: int = -1
	for i: int in range(islands.size()):
		var score: int = islands[i].size()
		for pid: int in islands[i]:
			var p: PartUnit = source.get_part(pid)
			if p != null and p.is_anchored:
				score += 10000
		if score > best_score:
			best_score = score
			keep_idx = i

	var src_lin_vel: Vector3 = source.linear_velocity
	var src_ang_vel: Vector3 = source.angular_velocity
	var src_com_world: Vector3 = source.get_world_center_of_mass()
	var spawned: Array[ContraptionBody] = []

	for i: int in range(islands.size()):
		if i == keep_idx:
			continue
		var island: PackedInt32Array = islands[i]
		var sub_graph: AssemblyGraph = source.graph.extract_subgraph(island)
		var new_body: ContraptionBody = _build_split_body(source, island, sub_graph, src_lin_vel, src_ang_vel, src_com_world)
		spawned.append(new_body)

	source.recompute_properties()
	if OS.is_debug_build():
		var src_errs: PackedStringArray = source.debug_validate_integrity()
		for e: String in src_errs:
			push_error(e)

	body_split.emit(source, spawned)
	bond_changed.emit(source.body_id)


func _build_split_body(
	source: ContraptionBody,
	island: PackedInt32Array,
	sub_graph: AssemblyGraph,
	src_lin_vel: Vector3,
	src_ang_vel: Vector3,
	src_com_world: Vector3
) -> ContraptionBody:
	var total_mass: float = 0.0
	var com_world: Vector3 = Vector3.ZERO
	var world_xforms: Dictionary[int, Transform3D] = {}

	for pid: int in island:
		var part: PartUnit = source.get_part(pid)
		var pw: Transform3D = source.get_part_world_xform(pid)
		world_xforms[pid] = pw
		var m: float = maxf(part.item_data.mass_kg, 0.05)
		total_mass += m
		com_world += pw.origin * m

	if total_mass > 0.0:
		com_world /= total_mass

	# Nuovo corpo centrato direttamente sul CoM mondiale dell'isola.
	var new_xf: Transform3D = Transform3D(source.global_transform.basis.orthonormalized(), com_world)
	var new_inv: Transform3D = new_xf.affine_inverse()
	var new_body: ContraptionBody = ContraptionBody.new()
	var new_id: int = id_pool.alloc_body_id()
	new_body.configure_id(new_id)
	new_body.graph = sub_graph
	new_body.transform = new_xf

	for pid: int in island:
		var part: PartUnit = source.detach_part_nodes(pid)
		var local_xf: Transform3D = new_inv * world_xforms[pid]
		new_body.add_part_node(part, local_xf, false)
		_part_to_body[pid] = new_body

	new_body.recompute_properties()
	if not new_body.freeze:
		var r: Vector3 = com_world - src_com_world
		new_body.linear_velocity = src_lin_vel + src_ang_vel.cross(r)
		new_body.angular_velocity = src_ang_vel

	add_child(new_body)
	_bodies[new_id] = new_body

	if OS.is_debug_build():
		var errs: PackedStringArray = new_body.debug_validate_integrity()
		for e: String in errs:
			push_error(e)

	body_spawned.emit(new_body)
	return new_body