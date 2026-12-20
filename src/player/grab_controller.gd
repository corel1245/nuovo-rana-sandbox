class_name GrabController
extends Node

enum ToolMode {
	GRAB,
	NAIL,
	WIRE,
	PIPE,
}

@export_group("Limiti Pinza")
@export var MAX_GRAB_RANGE: float = 6.2
@export var MAX_CARRY_MASS_KG: float = 120.0
@export var MIN_HOLD_DIST: float = 1.9
@export var MAX_HOLD_DIST: float = 5.4
@export var MAX_HOLD_STRETCH: float = 4.6
@export var SNAP_DIST_MAGNETIC: float = 0.85
@export var SNAP_DIST_FREE: float = 0.45

@export_group("Guadagni PD")
@export var LIN_KP: float = 52.0
@export var LIN_KD: float = 14.5
@export var ANG_KP: float = 34.0
@export var ANG_KD: float = 10.5
@export var MAX_PULL_FORCE: float = 2800.0
@export var MAX_TORQUE: float = 420.0

@export var wire_system: WireSystem
@export var fluid_system: FluidSystem

var player: PlayerController = null
var registry: WorldRegistry = null

var active_mode: ToolMode = ToolMode.GRAB
var auto_orient: bool = true
var free_surface: bool = false

var held_body: ContraptionBody = null
var held_part_id: int = -1
var held_dist: float = 3.2
var target_basis: Basis = Basis.IDENTITY

var aimed_body: ContraptionBody = null
var aimed_part: PartUnit = null
var snap_candidate: SnapSolver.SnapCandidate = SnapSolver.SnapCandidate.new()
var blocked_warning: String = ""
var blocked_timer: float = 0.0

var _ray_query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.new()
var _ray_hit: PhysicsIntersectRayResult3D = PhysicsIntersectRayResult3D.new()
var _aim_did_hit: bool = false


func setup(p_player: PlayerController, p_registry: WorldRegistry, p_wire: WireSystem = null) -> void:
	player = p_player
	registry = p_registry
	if p_wire != null:
		wire_system = p_wire
	_ray_query.collision_mask = PhysicsLayers.RAY_AIM_MASK
	registry.body_merged.connect(_on_body_merged)
	registry.body_removed.connect(_on_body_removed)
	registry.body_split.connect(_on_body_split)


func _unhandled_input(event: InputEvent) -> void:
	if player == null or registry == null:
		return
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return

	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.pressed:
			if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
				held_dist = clampf(held_dist + 0.35, MIN_HOLD_DIST, MAX_HOLD_DIST)
				return
			if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				held_dist = clampf(held_dist - 0.35, MIN_HOLD_DIST, MAX_HOLD_DIST)
				return

	if event.is_action_pressed(&"cycle_mode"):
		active_mode = ((int(active_mode) + 1) % 4) as ToolMode
		if wire_system != null:
			wire_system.pending_part_id = -1
		if fluid_system != null:
			fluid_system.pending_part_id = -1
		return
	if event.is_action_pressed(&"snap_toggle_orient"):
		auto_orient = not auto_orient
		return
	if event.is_action_pressed(&"snap_toggle_free"):
		free_surface = not free_surface
		return
	if event.is_action_pressed(&"rotate_piece") and held_body != null:
		var axis: Vector3 = Vector3.RIGHT if Input.is_key_pressed(KEY_SHIFT) else Vector3.UP
		target_basis = (Basis(axis, deg_to_rad(45.0)) * target_basis).orthonormalized()
		return
	if event.is_action_pressed(&"anchor_quick"):
		_try_anchor_aimed_or_held()
		return
	if event.is_action_pressed(&"primary_action"):
		_handle_primary()
		return
	if event.is_action_pressed(&"secondary_action"):
		_handle_secondary()


func handle_free_rotate_mouse(relative: Vector2) -> bool:
	if held_body == null or not Input.is_action_pressed(&"free_rotate"):
		return false
	var yaw_rot: Basis = Basis(Vector3.UP, -relative.x * 0.008)
	var pitch_rot: Basis = Basis(player.global_transform.basis.x, -relative.y * 0.008)
	target_basis = (yaw_rot * pitch_rot * target_basis).orthonormalized()
	return true


func _physics_process(delta: float) -> void:
	if player == null or registry == null:
		return
	if blocked_timer > 0.0:
		blocked_timer = maxf(0.0, blocked_timer - delta)
		if blocked_timer == 0.0:
			blocked_warning = ""

	_update_aim()
	if wire_system != null and wire_system.pending_part_id > 0:
		if _aim_did_hit:
			wire_system.preview_end_world = _ray_hit.get_position()
		else:
			wire_system.preview_end_world = player.get_aim_origin() + player.get_aim_direction() * 4.5
	if fluid_system != null and fluid_system.pending_part_id > 0:
		if _aim_did_hit:
			fluid_system.preview_end_world = _ray_hit.get_position()
		else:
			fluid_system.preview_end_world = player.get_aim_origin() + player.get_aim_direction() * 4.5
	if held_body != null and not is_instance_valid(held_body):
		release_held()
	if held_body != null:
		_drive_held_body(delta)
	if held_body != null:
		_update_snap_preview()
	else:
		snap_candidate = SnapSolver.SnapCandidate.new()


func _update_aim() -> void:
	aimed_body = null
	aimed_part = null
	_aim_did_hit = false
	var origin: Vector3 = player.get_aim_origin()
	var dir: Vector3 = player.get_aim_direction()
	_ray_query.from = origin
	_ray_query.to = origin + dir * MAX_GRAB_RANGE
	var excl: Array[RID] = [player.get_rid()]
	if held_body != null:
		excl.append(held_body.get_rid())
	_ray_query.exclude = excl

	var space: PhysicsDirectSpaceState3D = player.get_world_3d().direct_space_state
	if not space.intersect_ray_into(_ray_query, _ray_hit):
		return
	_aim_did_hit = true
	var obj: Object = _ray_hit.get_collider()
	if obj is ContraptionBody:
		var cb: ContraptionBody = obj as ContraptionBody
		aimed_body = cb
		aimed_part = cb.get_part_by_shape_index(_ray_hit.get_collider_shape())


func _handle_primary() -> void:
	if active_mode == ToolMode.WIRE:
		if wire_system == null:
			return
		if aimed_part == null:
			wire_system.pending_part_id = -1
			return
		if wire_system.pending_part_id <= 0:
			wire_system.pending_part_id = aimed_part.part_id
			return
		if wire_system.pending_part_id == aimed_part.part_id:
			wire_system.pending_part_id = -1
			return
		var connected: bool = wire_system.add_wire(wire_system.pending_part_id, aimed_part.part_id)
		wire_system.pending_part_id = -1
		if connected:
			_flash_block("Cavo collegato")
		else:
			_flash_block("Troppo lontano / gia collegato")
		return
	if active_mode == ToolMode.PIPE:
		if fluid_system == null:
			return
		if aimed_part == null or aimed_part.item_data == null or aimed_part.item_data.part_role != ItemData.PartRole.FLUID_TANK:
			fluid_system.pending_part_id = -1
			return
		if fluid_system.pending_part_id <= 0:
			fluid_system.pending_part_id = aimed_part.part_id
			return
		if fluid_system.pending_part_id == aimed_part.part_id:
			fluid_system.pending_part_id = -1
			return
		var pipe_ok: bool = fluid_system.add_pipe(fluid_system.pending_part_id, aimed_part.part_id)
		fluid_system.pending_part_id = -1
		if pipe_ok:
			_flash_block("Tubo collegato A->B")
		else:
			_flash_block("Troppo lontano / gia collegato")
		return
	if held_body != null:
		release_held()
		return
	if aimed_body == null or aimed_part == null:
		return
	if aimed_body.is_any_part_anchored():
		_flash_block("Ancorato — sblocca prima [G / Click Dx]")
		return
	if aimed_body.mass > MAX_CARRY_MASS_KG:
		_flash_block("Troppo pesante (%.0f kg)" % aimed_body.mass)
		return
	if player.is_standing_on_body(aimed_body.body_id):
		_flash_block("Bloccato: ci sei sopra!")
		return

	held_body = aimed_body
	held_part_id = aimed_part.part_id
	held_body.set_held_state(true)
	if not player.is_on_floor():
		var m_p: float = player.get_body_mass_kg()
		var m_o: float = maxf(held_body.mass, 0.1)
		var v_sys: Vector3 = (player.velocity * m_p + held_body.linear_velocity * m_o) / (m_p + m_o)
		if player.velocity.y > 0.0:
			player.velocity.y = minf(player.velocity.y, v_sys.y)
		player.velocity.x = lerpf(player.velocity.x, v_sys.x, 0.55)
		player.velocity.z = lerpf(player.velocity.z, v_sys.z, 0.55)
		held_body.linear_velocity.y = maxf(held_body.linear_velocity.y, v_sys.y * 0.4)
	held_dist = clampf(player.get_aim_origin().distance_to(held_body.get_world_center_of_mass()), MIN_HOLD_DIST, MAX_HOLD_DIST)
	target_basis = held_body.global_transform.basis.orthonormalized()


func _handle_secondary() -> void:
	if held_body == null and aimed_part != null and aimed_part.item_data != null and aimed_part.item_data.part_role == ItemData.PartRole.SWITCH:
		aimed_part.is_switch_on = not aimed_part.is_switch_on
		aimed_part.apply_state_visuals()
		return
	if active_mode == ToolMode.PIPE and aimed_part != null and fluid_system != null:
		if aimed_part.item_data != null and aimed_part.item_data.part_role == ItemData.PartRole.FLUID_TANK:
			var removed: int = fluid_system.remove_pipes_for_part(aimed_part.part_id)
			if removed > 0:
				_flash_block("Tubi rimossi: %d" % removed)
				return
			if fluid_system.pour_from_tank(aimed_part.part_id):
				_flash_block("Fluido versato")
		return
	if active_mode == ToolMode.GRAB and held_body == null and aimed_part != null and fluid_system != null:
		if aimed_part.item_data != null and aimed_part.item_data.part_role == ItemData.PartRole.FLUID_TANK:
			if fluid_system.pour_from_tank(aimed_part.part_id):
				_flash_block("Fluido versato")
			return
	if active_mode == ToolMode.WIRE and aimed_part != null and wire_system != null:
		wire_system.remove_wires_for_part(aimed_part.part_id)
		return
	if active_mode == ToolMode.NAIL and held_body == null:
		_try_anchor_aimed_or_held()
		return
	if held_body != null and snap_candidate.valid:
		var bond: BondDef = registry.nail_def if active_mode == ToolMode.NAIL else registry.glue_def
		var t_body_id: int = snap_candidate.target_body_id
		var t_part_id: int = snap_candidate.target_part_id
		var h_body_id: int = held_body.body_id
		var h_part_id: int = snap_candidate.held_part_id
		var snap_xf: Transform3D = snap_candidate.snapped_held_xform
		release_held()
		registry.request_merge(t_body_id, t_part_id, h_body_id, h_part_id, snap_xf, bond)
		return
	if aimed_body != null and aimed_part != null and aimed_body.part_count() > 1:
		registry.request_detach_part(aimed_body.body_id, aimed_part.part_id)


func _try_anchor_aimed_or_held() -> void:
	if held_body != null:
		var bid: int = held_body.body_id
		var pid: int = held_part_id
		release_held()
		registry.request_toggle_anchor(bid, pid)
		return
	if aimed_body != null and aimed_part != null:
		registry.request_toggle_anchor(aimed_body.body_id, aimed_part.part_id)


func _drive_held_body(delta: float) -> void:
	if held_body.is_any_part_anchored():
		release_held()
		return
	if player.is_standing_on_body(held_body.body_id):
		_flash_block("Bloccato: scendi dal pezzo!")
		release_held()
		return

	var target_com: Vector3 = player.get_aim_origin() + player.get_aim_direction() * held_dist
	var cur_com: Vector3 = held_body.get_world_center_of_mass()
	var pos_err: Vector3 = target_com - cur_com
	if pos_err.length() > MAX_HOLD_STRETCH:
		release_held()
		return

	var grav: Vector3 = Vector3(0.0, -9.8, 0.0)
	var lin_accel: Vector3 = pos_err * LIN_KP - held_body.linear_velocity * LIN_KD - grav
	var lin_force: Vector3 = (lin_accel * held_body.mass).limit_length(MAX_PULL_FORCE)
	held_body.apply_central_force(lin_force)

	# In volo: 3a legge di Newton esatta 1:1 (impossibile sollevare ferro sopra la parabola comune).
	if not player.is_on_floor():
		player.apply_reaction_impulse(-lin_force * delta)
	elif held_body.mass > 32.0:
		var horiz_react: Vector3 = Vector3(-lin_force.x, 0.0, -lin_force.z) * delta * 0.25
		player.apply_reaction_impulse(horiz_react)

	var cur_q: Quaternion = held_body.global_transform.basis.orthonormalized().get_rotation_quaternion()
	var tgt_q: Quaternion = target_basis.orthonormalized().get_rotation_quaternion()
	var q_err: Quaternion = (tgt_q * cur_q.inverse()).normalized()
	if q_err.w < 0.0:
		q_err = -q_err
	var ang: float = q_err.get_angle()
	var ang_err: Vector3 = q_err.get_axis() * ang if ang > 1e-4 else Vector3.ZERO
	var approx_inertia: float = maxf(held_body.mass * 0.38 * sqrt(float(held_body.part_count())), 1.0)
	var ang_torque: Vector3 = ((ang_err * ANG_KP - held_body.angular_velocity * ANG_KD) * approx_inertia).limit_length(MAX_TORQUE)
	held_body.apply_torque(ang_torque)


func _update_snap_preview() -> void:
	if held_body == null or not is_instance_valid(held_body):
		snap_candidate = SnapSolver.SnapCandidate.new()
		return
	var best: SnapSolver.SnapCandidate = SnapSolver.SnapCandidate.new()
	var max_dist: float = SNAP_DIST_FREE if free_surface else SNAP_DIST_MAGNETIC
	var held_parts: Array[PartUnit] = held_body.get_all_parts()
	var held_com: Vector3 = held_body.get_world_center_of_mass()

	for other: ContraptionBody in registry.get_all_bodies():
		if other == held_body:
			continue
		if other.get_world_center_of_mass().distance_to(held_com) > 6.5:
			continue
		for hp: PartUnit in held_parts:
			var h_xf: Transform3D = held_body.get_part_world_xform(hp.part_id)
			for tp: PartUnit in other.get_all_parts():
				var t_xf: Transform3D = other.get_part_world_xform(tp.part_id)
				var cand: SnapSolver.SnapCandidate = SnapSolver.solve_part_pair(
					hp.part_id, h_xf, hp.item_data.shape_kind, hp.item_data.size,
					other.body_id, tp.part_id, t_xf, tp.item_data.shape_kind, tp.item_data.size,
					max_dist, auto_orient, free_surface
				)
				if cand.valid and cand.distance < best.distance:
					best = cand
	snap_candidate = best


func notify_player_jump_impulse(jump_dv: Vector3) -> void:
	if held_body != null and is_instance_valid(held_body):
		held_body.apply_central_impulse(jump_dv * held_body.mass * 0.4)


func release_held() -> void:
	if held_body != null and is_instance_valid(held_body):
		held_body.set_held_state(false)
	held_body = null
	held_part_id = -1
	snap_candidate = SnapSolver.SnapCandidate.new()


func get_carried_mass_kg() -> float:
	if held_body == null:
		return 0.0
	return held_body.mass


func get_mode_label() -> String:
	match active_mode:
		ToolMode.NAIL:
			return "CHIODO"
		ToolMode.WIRE:
			return "CAVO (Slice 2)"
		ToolMode.PIPE:
			return "TUBO"
		_:
			return "PINZA"


func get_prompt_text() -> String:
	if blocked_warning != "":
		return blocked_warning
	if held_body != null:
		var verb: String = "INCHIOVA" if active_mode == ToolMode.NAIL else "INCOLLA"
		var snap_hint: String = (" | [Dx/F] %s" % verb) if snap_candidate.valid else ""
		return "%.0f kg | [Sx/E] Lascia%s | [R] Ruota 45 | [Alt] Libero | [G] Ancora" % [held_body.mass, snap_hint]
	if active_mode == ToolMode.WIRE:
		if aimed_body != null and aimed_part != null:
			var wsuffix: String = aimed_part.get_status_suffix()
			var pending_txt: String = ""
			if wire_system != null and wire_system.pending_part_id > 0:
				pending_txt = " [A: %d]" % wire_system.pending_part_id
			return "%s%s%s | [Sx/E] Collega A->B | [Dx/F] Interruttore/Togli cavi" % [aimed_part.get_display_title(), wsuffix, pending_txt]
		return "[Sx/E] Collega A->B | [Dx/F] Interruttore/Togli cavi"
	if active_mode == ToolMode.PIPE:
		if aimed_body != null and aimed_part != null:
			var psuffix: String = aimed_part.get_status_suffix()
			var ppending: String = ""
			if fluid_system != null and fluid_system.pending_part_id > 0:
				ppending = " [A: %d]" % fluid_system.pending_part_id
			return "%s%s%s | [Sx/E] Tubo A->B | [Dx/F] Togli tubi/Versa" % [aimed_part.get_display_title(), psuffix, ppending]
		return "[Sx/E] Tubo A->B | [Dx/F] Togli tubi/Versa"
	if aimed_body != null and aimed_part != null:
		var suffix: String = aimed_part.get_status_suffix()
		var extra: String = " (%d pz)" % aimed_body.part_count() if aimed_body.part_count() > 1 else ""
		var detach_hint: String = " | [Dx/F] Stacca" if aimed_body.part_count() > 1 else ""
		var switch_hint: String = ""
		if aimed_part.item_data != null and aimed_part.item_data.part_role == ItemData.PartRole.SWITCH:
			switch_hint = " | [Dx/F] Commuta"
		var pour_hint: String = ""
		if aimed_part.item_data != null and aimed_part.item_data.part_role == ItemData.PartRole.FLUID_TANK and fluid_system != null:
			pour_hint = " | [Dx/F] Versa"
		if aimed_body.is_any_part_anchored():
			return "%s%s%s [Ancorato] | [G/Dx] Sblocca%s%s" % [aimed_part.get_display_title(), extra, suffix, switch_hint, pour_hint]
		return "%s%s%s (%.0f kg) | [Sx/E] Afferra%s | [G] Ancora%s%s" % [aimed_part.get_display_title(), extra, suffix, aimed_body.mass, detach_hint, switch_hint, pour_hint]
	return ""


func flash_message(msg: String) -> void:
	_flash_block(msg)


func _flash_block(msg: String) -> void:
	blocked_warning = msg
	blocked_timer = 1.4


func _on_body_merged(_survivor: ContraptionBody, absorbed_id: int) -> void:
	if held_body != null and held_body.body_id == absorbed_id:
		release_held()


func _on_body_removed(removed_id: int) -> void:
	if held_body != null and held_body.body_id == removed_id:
		release_held()


func _on_body_split(source: ContraptionBody, _spawned: Array[ContraptionBody]) -> void:
	if held_body == source and not source.has_part(held_part_id):
		release_held()
