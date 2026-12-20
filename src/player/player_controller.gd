class_name PlayerController
extends CharacterBody3D

@export_group("Movimento Rana")
@export var frog_mass_kg: float = 25.0
@export var walk_speed: float = 6.5
@export var charge_speed_factor: float = 0.55
@export var ground_accel: float = 42.0
@export var ground_decel: float = 36.0
@export var air_accel: float = 22.0
@export var air_decel: float = 6.0
@export var min_jump_speed: float = 6.2
@export var max_jump_speed: float = 12.6
@export var min_micro_hop_speed: float = 2.4
@export var charge_duration: float = 0.45
@export var forward_hop_boost: float = 2.0
@export var coyote_time: float = 0.14
@export var gravity: float = 18.5
@export var push_strength: float = 5.5
@export var mouse_sensitivity: float = 0.0024

@export_group("Riferimenti Scena")
@export var visual_rig: Node3D
@export var foot_left: Node3D
@export var foot_right: Node3D
@export var head_pivot: Node3D
@export var fp_cam: Camera3D
@export var tp_arm: SpringArm3D
@export var tp_cam: Camera3D
@export var fp_claw: Node3D
@export var claw_muzzle: Marker3D
@export var grab_controller: GrabController
@export var chassis_mounts: ChassisMounts

var _yaw: float = 0.0
var _pitch: float = 0.0
var _first_person: bool = true
var _coyote_timer: float = 0.0
var _charging: bool = false
var _charge_ratio: float = 0.0
var _walk_phase: float = 0.0
var _foot_l_base: Vector3 = Vector3.ZERO
var _foot_r_base: Vector3 = Vector3.ZERO
var _claw_base: Vector3 = Vector3.ZERO
var _standing_body_id: int = -1
var _standing_grace: float = 0.0
var _pending_reaction: Vector3 = Vector3.ZERO

var _floor_query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.new()
var _floor_hit: PhysicsIntersectRayResult3D = PhysicsIntersectRayResult3D.new()


func _ready() -> void:
	collision_layer = PhysicsLayers.MASK_PLAYER
	collision_mask = PhysicsLayers.PLAYER_MASK
	platform_on_leave = CharacterBody3D.PLATFORM_ON_LEAVE_DO_NOTHING
	floor_snap_length = 0.14
	safe_margin = 0.008
	_floor_query.collision_mask = PhysicsLayers.RAY_AIM_MASK
	_floor_query.exclude = [get_rid()]
	if foot_left != null:
		_foot_l_base = foot_left.position
	if foot_right != null:
		_foot_r_base = foot_right.position
	if fp_claw != null:
		_claw_base = fp_claw.position
	_yaw = rotation.y
	if head_pivot != null:
		_pitch = head_pivot.rotation.x
	_set_camera_mode(true)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"toggle_mouse"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED else Input.MOUSE_MODE_CAPTURED
		return
	if event.is_action_pressed(&"toggle_camera"):
		_set_camera_mode(not _first_person)
		return
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var mm: InputEventMouseMotion = event as InputEventMouseMotion
		if grab_controller != null and grab_controller.handle_free_rotate_mouse(mm.relative):
			return
		_yaw -= mm.relative.x * mouse_sensitivity
		_pitch = clampf(_pitch - mm.relative.y * mouse_sensitivity, deg_to_rad(-82.0), deg_to_rad(82.0))
		rotation.y = _yaw
		if head_pivot != null:
			head_pivot.rotation.x = _pitch


func _physics_process(delta: float) -> void:
	if is_on_floor():
		_coyote_timer = coyote_time
	else:
		_coyote_timer = maxf(_coyote_timer - delta, 0.0)
		velocity.y -= gravity * delta

	var carried: float = grab_controller.get_carried_mass_kg() if grab_controller != null else 0.0
	if chassis_mounts != null:
		carried += chassis_mounts.get_total_mounted_mass_kg()
	var total_mass: float = maxf(frog_mass_kg + carried, 1.0)
	var mass_ratio: float = clampf(frog_mass_kg / total_mass, 0.08, 1.0)
	var speed_mult: float = sqrt(mass_ratio)
	var jump_scale: float = pow(mass_ratio, 0.7)
	var eff_min_jump: float = maxf(min_jump_speed * jump_scale, min_micro_hop_speed)
	var eff_max_jump: float = maxf(max_jump_speed * jump_scale, eff_min_jump)
	var max_charge_allowed: float = 0.0 if eff_max_jump <= eff_min_jump + 0.15 else 1.0

	var in_vec: Vector2 = Input.get_vector(&"move_left", &"move_right", &"move_forward", &"move_back")
	var wish_dir: Vector3 = (transform.basis * Vector3(in_vec.x, 0.0, in_vec.y)).normalized()

	_handle_jump_input(delta, wish_dir, eff_min_jump, eff_max_jump, mass_ratio, max_charge_allowed)

	var floor_friction: float = 1.0
	if is_on_floor():
		var sampled_mat: ItemData = _sample_floor_item()
		if sampled_mat != null:
			floor_friction = sampled_mat.friction

	var max_spd: float = walk_speed * speed_mult * (charge_speed_factor if _charging else 1.0)
	var accel: float = _pick_accel(wish_dir, floor_friction)
	velocity.x = move_toward(velocity.x, wish_dir.x * max_spd, accel * delta)
	velocity.z = move_toward(velocity.z, wish_dir.z * max_spd, accel * delta)

	if _pending_reaction.length_squared() > 1e-6:
		velocity += _pending_reaction.limit_length(140.0) / frog_mass_kg
		_pending_reaction = Vector3.ZERO

	var pre_move_vy: float = velocity.y
	move_and_slide()
	_push_away_rigid_bodies(delta)
	_handle_floor_bounce_and_standing(delta, pre_move_vy)
	_update_visuals(delta)


func _handle_jump_input(delta: float, wish_dir: Vector3, eff_min: float, eff_max: float, mass_ratio: float, max_charge: float) -> void:
	var can_jump: bool = is_on_floor() or _coyote_timer > 0.0
	if Input.is_action_just_pressed(&"jump") and can_jump:
		if max_charge <= 0.05:
			_charge_ratio = 0.0
			_perform_jump(wish_dir, eff_min, eff_max, mass_ratio)
			return
		_charging = true
		_charge_ratio = 0.0
	if not _charging:
		return
	if Input.is_action_pressed(&"jump") and can_jump:
		_charge_ratio = minf(_charge_ratio + delta / charge_duration, max_charge)
		return
	if can_jump:
		_perform_jump(wish_dir, eff_min, eff_max, mass_ratio)
	_charging = false
	_charge_ratio = 0.0


func _perform_jump(wish_dir: Vector3, eff_min: float, eff_max: float, mass_ratio: float) -> void:
	var prev_vel: Vector3 = velocity
	velocity.y = lerpf(eff_min, eff_max, _charge_ratio)
	if wish_dir != Vector3.ZERO:
		var hop: float = lerpf(0.0, forward_hop_boost * mass_ratio, _charge_ratio)
		velocity.x += wish_dir.x * hop
		velocity.z += wish_dir.z * hop
	_coyote_timer = 0.0
	if grab_controller != null:
		grab_controller.notify_player_jump_impulse(velocity - prev_vel)
	if visual_rig != null:
		visual_rig.scale = Vector3(0.88, 1.18, 0.88)


func _pick_accel(wish_dir: Vector3, floor_friction: float) -> float:
	if is_on_floor():
		if wish_dir != Vector3.ZERO:
			return ground_accel * clampf(floor_friction * 2.0, 0.18, 1.0)
		return ground_decel * clampf(floor_friction * 1.5, 0.04, 1.0)
	return air_accel if wish_dir != Vector3.ZERO else air_decel


func _push_away_rigid_bodies(delta: float) -> void:
	for i: int in range(get_slide_collision_count()):
		var col: KinematicCollision3D = get_slide_collision(i)
		var obj: Object = col.get_collider()
		if not (obj is ContraptionBody):
			continue
		var cb: ContraptionBody = obj as ContraptionBody
		if cb.freeze or cb.is_player_stepping_off() or (grab_controller != null and grab_controller.held_body == cb):
			continue
		var normal: Vector3 = col.get_normal()
		# Mai applicare spinta su contatti pavimento/soffitto (niente rotolamento scendendo dal bordo).
		if absf(normal.y) > 0.35:
			continue
		var push_dir: Vector3 = Vector3(-normal.x, 0.0, -normal.z).normalized()
		if push_dir.length_squared() < 0.01:
			continue
		var vel_diff: float = maxf(velocity.dot(push_dir) - cb.linear_velocity.dot(push_dir), 0.0)
		if vel_diff <= 0.02:
			continue
		var push_ratio: float = clampf(frog_mass_kg / maxf(cb.mass, 0.1), 0.05, 1.2)
		if push_ratio < 0.15:
			continue
		cb.apply_central_impulse(push_dir * (vel_diff * cb.mass * push_ratio * push_strength * delta))


func _handle_floor_bounce_and_standing(delta: float, pre_move_vy: float) -> void:
	var hit_body: ContraptionBody = _sample_floor_body()
	if hit_body != null:
		_standing_body_id = hit_body.body_id
		_standing_grace = 0.45
		hit_body.notify_player_on_top(0.24)
	elif _standing_grace > 0.0:
		_standing_grace -= delta
		if _standing_grace <= 0.0:
			_standing_body_id = -1

	if is_on_floor() and pre_move_vy < -1.8:
		var land_item: ItemData = _sample_floor_item()
		if land_item != null and land_item.bounce >= 0.45:
			var bounce_vy: float = absf(pre_move_vy) * land_item.bounce
			if Input.is_action_pressed(&"jump"):
				bounce_vy = maxf(bounce_vy * 1.12, 7.2)
			if bounce_vy >= 2.2:
				velocity.y = minf(bounce_vy, 11.5)
				_coyote_timer = 0.0
				_charging = false
				_charge_ratio = 0.0
				if hit_body != null:
					hit_body.notify_player_bounce(0.18)


func _sample_floor_body() -> ContraptionBody:
	if is_on_floor():
		for i: int in range(get_slide_collision_count()):
			var col: KinematicCollision3D = get_slide_collision(i)
			if col.get_normal().y > 0.65 and col.get_collider() is ContraptionBody:
				return col.get_collider() as ContraptionBody
	_floor_query.from = global_position + Vector3(0.0, 0.25, 0.0)
	_floor_query.to = global_position + Vector3(0.0, -0.25, 0.0)
	if get_world_3d().direct_space_state.intersect_ray_into(_floor_query, _floor_hit):
		if _floor_hit.get_collider() is ContraptionBody:
			return _floor_hit.get_collider() as ContraptionBody
	return null


func _sample_floor_item() -> ItemData:
	for i: int in range(get_slide_collision_count()):
		var col: KinematicCollision3D = get_slide_collision(i)
		if col.get_normal().y > 0.65 and col.get_collider() is ContraptionBody:
			var cb: ContraptionBody = col.get_collider() as ContraptionBody
			var p: PartUnit = cb.get_part_by_shape_index(col.get_collider_shape_index())
			if p != null:
				return p.item_data
	_floor_query.from = global_position + Vector3(0.0, 0.25, 0.0)
	_floor_query.to = global_position + Vector3(0.0, -0.25, 0.0)
	if get_world_3d().direct_space_state.intersect_ray_into(_floor_query, _floor_hit):
		if _floor_hit.get_collider() is ContraptionBody:
			var cb2: ContraptionBody = _floor_hit.get_collider() as ContraptionBody
			var p2: PartUnit = cb2.get_part_by_shape_index(_floor_hit.get_collider_shape())
			if p2 != null:
				return p2.item_data
	return null


func _update_visuals(delta: float) -> void:
	if visual_rig != null:
		var target_scale: Vector3 = Vector3.ONE
		if _charging:
			target_scale = Vector3(1.0 + 0.16 * _charge_ratio, 1.0 - 0.30 * _charge_ratio, 1.0 + 0.16 * _charge_ratio)
		visual_rig.scale = visual_rig.scale.lerp(target_scale, minf(delta * 14.0, 1.0))

	var horiz_speed: float = Vector2(velocity.x, velocity.z).length()
	if foot_left != null and foot_right != null:
		if is_on_floor() and horiz_speed > 0.2:
			_walk_phase += delta * horiz_speed * 2.4
			foot_left.position = _foot_l_base + Vector3(0.0, maxf(sin(_walk_phase), 0.0) * 0.1, cos(_walk_phase) * 0.12)
			foot_right.position = _foot_r_base + Vector3(0.0, maxf(sin(_walk_phase + PI), 0.0) * 0.1, cos(_walk_phase + PI) * 0.12)
		elif not is_on_floor():
			var tuck: Vector3 = Vector3(0.0, 0.08, 0.08)
			foot_left.position = foot_left.position.lerp(_foot_l_base + tuck, minf(delta * 10.0, 1.0))
			foot_right.position = foot_right.position.lerp(_foot_r_base + tuck, minf(delta * 10.0, 1.0))
		else:
			foot_left.position = foot_left.position.lerp(_foot_l_base, minf(delta * 14.0, 1.0))
			foot_right.position = foot_right.position.lerp(_foot_r_base, minf(delta * 14.0, 1.0))

	if fp_claw != null:
		var off: Vector3 = Vector3.ZERO
		if _charging:
			off = Vector3(0.0, -0.09 * _charge_ratio, 0.04 * _charge_ratio)
		elif grab_controller != null and grab_controller.held_body != null:
			off.z = -0.1
		if is_on_floor() and horiz_speed > 0.2:
			off.y += sin(_walk_phase * 2.0) * 0.015
			off.x += cos(_walk_phase) * 0.015
		fp_claw.position = fp_claw.position.lerp(_claw_base + off, minf(delta * 14.0, 1.0))


func apply_reaction_impulse(impulse_world: Vector3) -> void:
	_pending_reaction += impulse_world


func get_body_mass_kg() -> float:
	return frog_mass_kg


func get_aim_origin() -> Vector3:
	return head_pivot.global_position if head_pivot != null else global_position


func get_aim_direction() -> Vector3:
	return -head_pivot.global_transform.basis.z.normalized() if head_pivot != null else -global_transform.basis.z.normalized()


func get_claw_muzzle_world() -> Vector3:
	return claw_muzzle.global_position if claw_muzzle != null else get_aim_origin()


func is_standing_on_body(body_id: int) -> bool:
	return body_id > 0 and _standing_body_id == body_id and _standing_grace > 0.0


func is_first_person() -> bool:
	return _first_person


func get_jump_charge_ratio() -> float:
	return _charge_ratio if _charging else 0.0


func _set_camera_mode(fp: bool) -> void:
	_first_person = fp
	if fp_cam != null:
		fp_cam.current = fp
	if tp_cam != null:
		tp_cam.current = not fp
	if visual_rig != null:
		visual_rig.visible = not fp