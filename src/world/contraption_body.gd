class_name ContraptionBody
extends RigidBody3D

signal high_impact(body_id: int, part_id: int, impulse_mag: float, world_pos: Vector3)

const STATIC_FRICTION_SPEED_EPS: float = 0.06
const BOUNCE_SPEED_THRESHOLD: float = 0.55
const MAX_SOFT_BOUNCE_SPEED: float = 11.0
const REST_LINEAR_DAMP: float = 0.04
const REST_ANGULAR_DAMP: float = 0.06

var body_id: int = -1
var graph: AssemblyGraph = AssemblyGraph.new()
var bond_impulses: Dictionary[int, float] = {}
var last_max_impact: float = 0.0
var is_grabbed: bool = false

var _parts: Dictionary[int, PartUnit] = {}
var _shape_id_to_part: Dictionary[int, PartUnit] = {}
var _use_custom_friction: bool = false
var _use_custom_bounce: bool = false
var _shared_phys_mat: PhysicsMaterial = PhysicsMaterial.new()
var _bounce_cooldown: float = 0.0
var _step_off_grace: float = 0.0
var _prev_lin_vel: Vector3 = Vector3.ZERO


func _init() -> void:
	collision_layer = PhysicsLayers.MASK_PARTS
	collision_mask = PhysicsLayers.PART_MASK_SOLID
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	continuous_cd = true
	linear_damp = REST_LINEAR_DAMP
	angular_damp = REST_ANGULAR_DAMP
	contact_monitor = true
	max_contacts_reported = 12
	can_sleep = true
	physics_material_override = _shared_phys_mat


func _physics_process(delta: float) -> void:
	if _bounce_cooldown > 0.0:
		_bounce_cooldown = maxf(0.0, _bounce_cooldown - delta)
	if _step_off_grace > 0.0:
		_step_off_grace = maxf(0.0, _step_off_grace - delta)
		if _step_off_grace <= 0.0 or is_grabbed:
			_step_off_grace = 0.0
			collision_mask = PhysicsLayers.PART_MASK_SOLID


func configure_id(p_body_id: int) -> void:
	body_id = p_body_id
	name = "Contraption_%d" % body_id


func set_held_state(held: bool) -> void:
	is_grabbed = held
	if held:
		_step_off_grace = 0.0
		collision_mask = PhysicsLayers.PART_MASK_SOLID
		linear_damp = 1.15
		angular_damp = 1.9
		_shared_phys_mat.bounce = 0.0
		sleeping = false
	else:
		linear_damp = REST_LINEAR_DAMP
		angular_damp = REST_ANGULAR_DAMP
		recompute_properties()


func notify_player_bounce(cooldown_sec: float = 0.16) -> void:
	_bounce_cooldown = maxf(_bounce_cooldown, cooldown_sec)


func notify_player_on_top(grace_sec: float = 0.24) -> void:
	if is_grabbed or freeze:
		return
	_step_off_grace = maxf(_step_off_grace, grace_sec)
	collision_mask = PhysicsLayers.PART_MASK_SOLID & ~PhysicsLayers.MASK_PLAYER


func is_player_stepping_off() -> bool:
	return _step_off_grace > 0.0


func has_part(part_id: int) -> bool:
	return _parts.has(part_id)


func get_part(part_id: int) -> PartUnit:
	if not _parts.has(part_id):
		return null
	return _parts[part_id]


func get_all_parts() -> Array[PartUnit]:
	var out: Array[PartUnit] = []
	for pid: int in _parts.keys():
		out.append(_parts[pid])
	return out


func part_count() -> int:
	return _parts.size()


func get_part_by_shape_index(shape_idx: int) -> PartUnit:
	var owner_id: int = shape_find_owner(shape_idx)
	if owner_id < 0:
		return null
	var owner_obj: Object = shape_owner_get_owner(owner_id)
	if owner_obj == null:
		return null
	var oid: int = owner_obj.get_instance_id()
	if not _shape_id_to_part.has(oid):
		return null
	return _shape_id_to_part[oid]


func add_part_node(part: PartUnit, local_xf: Transform3D, add_to_graph: bool = true) -> void:
	if part == null or part.item_data == null or part.shape_node == null:
		return
	if part.get_parent() != self:
		add_child(part)
	if part.shape_node.get_parent() != self:
		add_child(part.shape_node)
	set_part_local_xform(part, local_xf)
	_parts[part.part_id] = part
	_shape_id_to_part[part.shape_node.get_instance_id()] = part
	if add_to_graph:
		graph.add_part(part.part_id)


func detach_part_nodes(part_id: int) -> PartUnit:
	if not _parts.has(part_id):
		return null
	var part: PartUnit = _parts[part_id]
	_parts.erase(part_id)
	if part.shape_node != null:
		_shape_id_to_part.erase(part.shape_node.get_instance_id())
		if part.shape_node.get_parent() == self:
			remove_child(part.shape_node)
	if part.get_parent() == self:
		remove_child(part)
	return part


func set_part_local_xform(part: PartUnit, local_xf: Transform3D) -> void:
	part.transform = local_xf
	if part.shape_node != null:
		part.shape_node.transform = local_xf


func get_part_world_xform(part_id: int) -> Transform3D:
	if not _parts.has(part_id):
		return global_transform
	return global_transform * _parts[part_id].transform


func get_world_center_of_mass() -> Vector3:
	return global_transform * center_of_mass


func is_any_part_anchored() -> bool:
	for pid: int in _parts.keys():
		if _parts[pid].is_anchored:
			return true
	return false


func recompute_properties() -> void:
	var total_mass: float = 0.0
	var weighted_com: Vector3 = Vector3.ZERO
	var first_friction: float = -1.0
	var first_bounce: float = -1.0
	var mixed: bool = false
	var any_damping: bool = false
	var any_soft_bounce: bool = false
	var anchored: bool = false

	for pid: int in _parts.keys():
		var part: PartUnit = _parts[pid]
		var d: ItemData = part.item_data
		var m: float = maxf(d.mass_kg, 0.05)
		total_mass += m
		weighted_com += part.transform.origin * m
		if part.is_anchored:
			anchored = true
		if d.impact_damping >= 0.35:
			any_damping = true
		if d.bounce >= 0.30 and d.impact_damping < 0.50:
			any_soft_bounce = true
		if first_friction < 0.0:
			first_friction = d.friction
			first_bounce = d.bounce
		elif absf(d.friction - first_friction) > 0.02 or absf(d.bounce - first_bounce) > 0.02:
			mixed = true

	if total_mass <= 0.0:
		total_mass = 1.0
	mass = total_mass
	center_of_mass = weighted_com / total_mass
	inertia = Vector3.ZERO

	_use_custom_friction = mixed
	_use_custom_bounce = mixed or any_damping or any_soft_bounce
	_shared_phys_mat.friction = 0.0 if _use_custom_friction else maxf(first_friction, 0.0)
	_shared_phys_mat.bounce = 0.0 if (_use_custom_bounce or is_grabbed) else maxf(first_bounce, 0.0)

	if anchored:
		freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
		freeze = true
	else:
		freeze = false
		sleeping = false


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	last_max_impact = 0.0
	if is_grabbed or freeze:
		_prev_lin_vel = state.linear_velocity
		return
	var c_count: int = state.get_contact_count()
	if c_count <= 0:
		_prev_lin_vel = state.linear_velocity
		return

	var dt: float = state.step
	var com_world: Vector3 = state.transform.origin + state.center_of_mass
	var grav_len: float = state.total_gravity.length()
	var grav_dir: Vector3 = state.total_gravity / grav_len if grav_len > 1e-4 else Vector3.DOWN

	var max_damping: float = 0.0
	var best_v_into: float = 0.0
	var best_part: PartUnit = null
	var best_n: Vector3 = Vector3.UP
	var best_pos: Vector3 = Vector3.ZERO

	for i: int in range(c_count):
		var shape_idx: int = state.get_contact_local_shape(i)
		var part: PartUnit = get_part_by_shape_index(shape_idx)
		if part == null:
			continue

		var imp_mag: float = state.get_contact_impulse(i).length()
		var c_pos: Vector3 = state.get_contact_local_position(i)
		if imp_mag > last_max_impact:
			last_max_impact = imp_mag
		part.last_impact_impulse = maxf(part.last_impact_impulse, imp_mag)
		if imp_mag > 120.0:
			high_impact.emit(body_id, part.part_id, imp_mag, c_pos)

		if not _use_custom_friction and not _use_custom_bounce:
			continue

		var d: ItemData = part.item_data
		var n: Vector3 = state.get_contact_local_normal(i).normalized()
		if n.length_squared() < 0.5:
			continue
		if n.dot(com_world - c_pos) < 0.0:
			n = -n

		var v_self: Vector3 = state.get_contact_local_velocity_at_position(i)
		var v_other: Vector3 = state.get_contact_collider_velocity_at_position(i)
		var v_rel: Vector3 = v_self - v_other
		var v_n: float = v_rel.dot(n)

		if d.impact_damping >= 0.35:
			max_damping = maxf(max_damping, d.impact_damping)
		if _use_custom_bounce and d.bounce >= 0.30:
			var prev_into: float = maxf(0.0, -_prev_lin_vel.dot(n))
			var v_into: float = maxf(-v_n, prev_into)
			if v_into > best_v_into:
				best_v_into = v_into
				best_part = part
				best_n = n
				best_pos = c_pos

		if not _use_custom_friction:
			continue

		var r_com: Vector3 = c_pos - com_world
		var r_origin: Vector3 = c_pos - state.transform.origin
		var v_tan: Vector3 = v_rel - n * v_n
		var tan_speed: float = v_tan.length()
		if tan_speed < 1e-4 or d.friction <= 0.001:
			continue

		var t_dir: Vector3 = v_tan / tan_speed
		var rt: Vector3 = r_com.cross(t_dir)
		var eff_t: float = state.inverse_mass + rt.dot(state.inverse_inertia_tensor * rt)
		if eff_t < 1e-6:
			continue

		var grav_support: float = 0.0
		if n.dot(-grav_dir) > 0.15:
			grav_support = mass * grav_len * absf(n.dot(grav_dir)) * dt / float(c_count)
		var normal_imp: float = maxf(imp_mag, grav_support)
		var mu_eff: float = d.friction * (1.25 if tan_speed < STATIC_FRICTION_SPEED_EPS else 1.0)
		var j_fric: float = minf(tan_speed / eff_t, mu_eff * normal_imp)
		if j_fric > 0.0:
			state.apply_impulse(-t_dir * j_fric, r_origin)

	# Rimbalzo morbido "arrotondato" (max 1 volta per frame) + smorzamento spin/orizzontale indipendente.
	if _bounce_cooldown <= 0.0 and best_part != null and best_v_into > 0.75:
		var damp_val: float = best_part.item_data.impact_damping
		var desired_out: float = minf(best_v_into * best_part.item_data.bounce, 7.5)
		var up_blend: float = 0.72 if damp_val >= 0.35 else 0.35
		var center_blend: float = 0.90 if damp_val >= 0.35 else 0.78
		var n_soft: Vector3 = best_n.lerp(Vector3.UP, up_blend).normalized() if best_n.y > 0.55 else best_n
		var cur_out: float = maxf(0.0, state.linear_velocity.dot(n_soft))
		var delta_v: float = desired_out - cur_out
		if delta_v > 0.25:
			var part_center_w: Vector3 = state.transform * best_part.transform.origin
			var r_soft_com: Vector3 = (best_pos - com_world).lerp(part_center_w - com_world, center_blend)
			var r_soft_origin: Vector3 = (best_pos - state.transform.origin).lerp(part_center_w - state.transform.origin, center_blend)
			var rn: Vector3 = r_soft_com.cross(n_soft)
			var eff_n: float = state.inverse_mass + rn.dot(state.inverse_inertia_tensor * rn)
			if eff_n > 1e-6:
				state.apply_impulse(n_soft * (delta_v / eff_n), r_soft_origin)
				var max_spin: float = 2.8 if damp_val >= 0.35 else 4.2
				state.angular_velocity = state.angular_velocity.limit_length(max_spin)
				_bounce_cooldown = 0.11

	if max_damping >= 0.35:
		state.angular_velocity *= lerpf(1.0, 0.50, max_damping)
		if state.linear_velocity.y > 0.30:
			state.linear_velocity.x *= lerpf(1.0, 0.72, max_damping)
			state.linear_velocity.z *= lerpf(1.0, 0.72, max_damping)

	_prev_lin_vel = state.linear_velocity


func debug_validate_integrity() -> PackedStringArray:
	var errors: PackedStringArray = graph.validate_integrity()
	if _parts.size() != graph.part_count():
		errors.append("Body %d: parts=%d != graph=%d" % [body_id, _parts.size(), graph.part_count()])
	if _shape_id_to_part.size() != _parts.size():
		errors.append("Body %d: shapes=%d != parts=%d" % [body_id, _shape_id_to_part.size(), _parts.size()])
	return errors