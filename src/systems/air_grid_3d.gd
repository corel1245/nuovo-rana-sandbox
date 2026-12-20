class_name AirGrid3D
extends Node3D

@export var cell_size: float = 1.5
@export var ambient_temp_c: float = 20.0
@export var max_active_cells: int = 260
@export var debug_visible: bool = false
@export var player: PlayerController

var cells: Dictionary[Vector3i, AirGridMath.AirCell] = {}

var _ray_query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.new()
var _ray_hit: PhysicsIntersectRayResult3D = PhysicsIntersectRayResult3D.new()
var _debug_pool: Array[MeshInstance3D] = []
var _debug_initialized: bool = false


func _ready() -> void:
	_ray_query.collision_mask = PhysicsLayers.RAY_AIM_MASK
	_update_exclude()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"toggle_air_debug"):
		toggle_air_debug()


func toggle_air_debug() -> void:
	debug_visible = not debug_visible
	if not debug_visible:
		_hide_debug_pool()


func step_air(all_parts: Array[PartUnit], part_pos: Dictionary[int, Vector3], active_fans: Array[PartUnit], dt: float) -> void:
	_update_exclude()
	_inject_sources(all_parts, part_pos, dt)
	_update_blocked_masks()
	_advect_fans(active_fans, dt)
	AirGridMath.step_cells(cells, ambient_temp_c, dt, max_active_cells)
	_enforce_limit()
	_exchange_with_parts(all_parts, part_pos, dt)
	_update_debug_view()


func sample_air_temp_at(world_pos: Vector3) -> float:
	var coord: Vector3i = AirGridMath.world_to_cell(world_pos, cell_size)
	if cells.has(coord):
		return cells[coord].temp_c
	return ambient_temp_c


func _update_exclude() -> void:
	var excl: Array[RID] = []
	if player != null and is_instance_valid(player):
		excl.append(player.get_rid())
	_ray_query.exclude = excl


func _get_or_create(coord: Vector3i) -> AirGridMath.AirCell:
	if cells.has(coord):
		return cells[coord]
	if cells.size() >= max_active_cells:
		return null
	var cell: AirGridMath.AirCell = AirGridMath.AirCell.new()
	cell.temp_c = ambient_temp_c
	cells[coord] = cell
	return cell


func _inject_sources(all_parts: Array[PartUnit], part_pos: Dictionary[int, Vector3], dt: float) -> void:
	for p: PartUnit in all_parts:
		if not is_instance_valid(p) or p.item_data == null:
			continue
		var is_hot: bool = p.is_burning or p.item_data.heat_output_w > 0.0 or p.item_data.part_role == ItemData.PartRole.HEAT_SOURCE
		var is_cold: bool = (not is_hot) and p.item_data.heat_output_w < 0.0 and p.temperature_c < 10.0
		if not is_hot and not is_cold:
			continue
		var pos: Vector3 = part_pos[p.part_id] if part_pos.has(p.part_id) else p.global_position
		var cell: AirGridMath.AirCell = _get_or_create(AirGridMath.world_to_cell(pos, cell_size))
		if cell == null:
			continue
		if is_hot:
			var hot_target: float = clampf(maxf(p.item_data.base_temp_c, 220.0), ambient_temp_c, 320.0)
			cell.temp_c = AirGridMath.asymptotic_step(cell.temp_c, hot_target, 3.2, dt)
		else:
			var cold_target: float = minf(p.item_data.base_temp_c, ambient_temp_c)
			cell.temp_c = AirGridMath.asymptotic_step(cell.temp_c, cold_target, 3.2, dt)


func _advect_fans(active_fans: Array[PartUnit], dt: float) -> void:
	if not is_inside_tree() or get_world_3d() == null:
		return
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	for fan: PartUnit in active_fans:
		if not is_instance_valid(fan) or fan.fan_power <= 0.05:
			continue
		var origin: Vector3 = fan.global_position
		var dir: Vector3 = -fan.global_transform.basis.z.normalized()

		# Campiona cella ventola, retro (aspirazione) e sotto (fuoco/ghiaccio sotto la ventola).
		var intake_temp: float = _pick_strongest_intake_temp(origin, dir)
		if absf(intake_temp - ambient_temp_c) < 3.0:
			continue

		var prev_pos: Vector3 = origin
		var max_steps: int = 4
		for step_i: int in range(1, max_steps + 1):
			var sample_pos: Vector3 = origin + dir * (cell_size * float(step_i))
			_ray_query.from = prev_pos
			_ray_query.to = sample_pos
			if space.intersect_ray_into(_ray_query, _ray_hit):
				if _is_sealing_hit(_ray_hit.get_collider(), _ray_hit.get_collider_shape(), prev_pos):
					break
			var coord: Vector3i = AirGridMath.world_to_cell(sample_pos, cell_size)
			var cell: AirGridMath.AirCell = _get_or_create(coord)
			if cell == null:
				break
			var falloff: float = 1.0 - 0.16 * float(step_i - 1)
			var push_rate: float = clampf(3.8 * fan.fan_power * falloff, 0.3, 6.0)
			var target_temp: float = lerpf(ambient_temp_c, intake_temp, falloff)
			cell.temp_c = AirGridMath.asymptotic_step(cell.temp_c, target_temp, push_rate, dt)
			prev_pos = sample_pos


func _pick_strongest_intake_temp(origin: Vector3, dir: Vector3) -> float:
	var samples: Array[Vector3] = [
		origin,
		origin - dir * (cell_size * 0.9),
		origin - dir * (cell_size * 1.5),
		origin + Vector3.DOWN * (cell_size * 0.7),
		origin + dir * (cell_size * 0.45),
	]
	var best_t: float = ambient_temp_c
	var best_dev: float = 0.0
	for sp: Vector3 in samples:
		var t: float = sample_air_temp_at(sp)
		var dev: float = absf(t - ambient_temp_c)
		if dev > best_dev:
			best_dev = dev
			best_t = t
	return best_t


func _enforce_limit() -> void:
	while cells.size() > max_active_cells:
		var worst: Vector3i = Vector3i.ZERO
		var worst_dev: float = INF
		var first: bool = true
		for c: Vector3i in cells.keys():
			var dev: float = absf(cells[c].temp_c - ambient_temp_c)
			if first or dev < worst_dev:
				worst_dev = dev
				worst = c
				first = false
		cells.erase(worst)


func _update_blocked_masks() -> void:
	if not is_inside_tree() or get_world_3d() == null:
		return
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	for c: Vector3i in cells.keys():
		var cell: AirGridMath.AirCell = cells[c]
		var center: Vector3 = AirGridMath.cell_to_world(c, cell_size)
		var mask: int = 0
		for i: int in range(6):
			var d_i: Vector3i = AirGridMath.DIRS[i]
			var dir: Vector3 = Vector3(float(d_i.x), float(d_i.y), float(d_i.z))
			_ray_query.from = center
			_ray_query.to = center + dir * (cell_size * 0.90)
			if space.intersect_ray_into(_ray_query, _ray_hit):
				if _is_sealing_hit(_ray_hit.get_collider(), _ray_hit.get_collider_shape(), center):
					mask |= (1 << i)
		cell.blocked_mask = mask


func _is_sealing_hit(col: Object, shape_idx: int, cell_center: Vector3) -> bool:
	if col is StaticBody3D:
		return true
	if col is ContraptionBody:
		var cb: ContraptionBody = col as ContraptionBody
		var part: PartUnit = cb.get_part_by_shape_index(shape_idx)
		if part == null or part.item_data == null:
			return false
		var role: ItemData.PartRole = part.item_data.part_role
		if role != ItemData.PartRole.NONE and role != ItemData.PartRole.CARGO:
			return false
		var sz: Vector3 = part.item_data.size
		var max_area: float = maxf(sz.x * sz.y, maxf(sz.x * sz.z, sz.y * sz.z))
		if max_area < 0.85:
			return false
		var is_panel: bool = minf(sz.x, minf(sz.y, sz.z)) <= 0.45
		if not is_panel and part.global_position.distance_to(cell_center) < cell_size * 0.35:
			return false
		return true
	return false


func _exchange_with_parts(all_parts: Array[PartUnit], part_pos: Dictionary[int, Vector3], dt: float) -> void:
	var rate: float = clampf(0.10 * dt * 8.0, 0.0, 1.0)
	for p: PartUnit in all_parts:
		if not is_instance_valid(p) or p.item_data == null:
			continue
		var pos: Vector3 = part_pos[p.part_id] if part_pos.has(p.part_id) else p.global_position
		var h: Vector3 = p.item_data.size * 0.46
		var basis: Basis = p.global_transform.basis
		var probe_points: Array[Vector3] = [
			pos,
			pos + basis.x * h.x,
			pos - basis.x * h.x,
			pos + basis.y * h.y,
			pos - basis.y * h.y,
			pos + basis.z * h.z,
			pos - basis.z * h.z,
		]
		var sum_t: float = 0.0
		var extreme_t: float = ambient_temp_c
		var extreme_dev: float = 0.0
		for pt: Vector3 in probe_points:
			var t: float = sample_air_temp_at(pt)
			sum_t += t
			var dev: float = absf(t - ambient_temp_c)
			if dev > extreme_dev:
				extreme_dev = dev
				extreme_t = t
		var mean_t: float = sum_t / float(probe_points.size())
		var air_t: float = lerpf(mean_t, extreme_t, 0.40)

		var diff: float = air_t - p.temperature_c
		if absf(diff) < 0.25:
			continue
		# Le sorgenti attive scambiano poco con l'aria: la ventola non spegne il ghiaccio in un attimo.
		var is_active_source: bool = p.item_data.part_role == ItemData.PartRole.HEAT_SOURCE or p.is_burning
		if not is_active_source and p.item_data.heat_output_w < 0.0 and p.temperature_c < 10.0:
			is_active_source = true
		var eff_rate: float = rate * 0.12 if is_active_source else rate
		p.temperature_c = clampf(p.temperature_c + diff * eff_rate, -40.0, 320.0)
		var center_coord: Vector3i = AirGridMath.world_to_cell(pos, cell_size)
		if cells.has(center_coord):
			cells[center_coord].temp_c -= diff * eff_rate * 0.12


func _ensure_debug_pool() -> void:
	if _debug_initialized:
		return
	_debug_initialized = true
	var bm: BoxMesh = BoxMesh.new()
	bm.size = Vector3(cell_size * 0.92, cell_size * 0.92, cell_size * 0.92)
	for i: int in range(max_active_cells):
		var mi: MeshInstance3D = MeshInstance3D.new()
		mi.mesh = bm
		var mat: StandardMaterial3D = StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_color = Color(1.0, 0.5, 0.1, 0.2)
		mi.material_override = mat
		mi.visible = false
		add_child(mi)
		_debug_pool.append(mi)


func _hide_debug_pool() -> void:
	for mi: MeshInstance3D in _debug_pool:
		if is_instance_valid(mi):
			mi.visible = false


func _update_debug_view() -> void:
	if not debug_visible:
		return
	_ensure_debug_pool()
	var idx: int = 0
	for c: Vector3i in cells.keys():
		if idx >= _debug_pool.size():
			break
		var mi: MeshInstance3D = _debug_pool[idx]
		idx += 1
		var cell: AirGridMath.AirCell = cells[c]
		var t: float = cell.temp_c
		if t > 27.0:
			var hot_t: float = clampf((t - 27.0) / 70.0, 0.0, 1.0)
			var col_hot: Color = Color(1.0, 0.72, 0.16).lerp(Color(1.0, 0.20, 0.06), hot_t)
			mi.visible = true
			mi.global_position = AirGridMath.cell_to_world(c, cell_size)
			var mat_h: StandardMaterial3D = mi.material_override as StandardMaterial3D
			if mat_h != null:
				mat_h.albedo_color = Color(col_hot.r, col_hot.g, col_hot.b, 0.14 + 0.18 * hot_t)
		elif t < 14.0:
			var cold_t: float = clampf((14.0 - t) / 30.0, 0.0, 1.0)
			var col_cold: Color = Color(0.32, 0.76, 1.0).lerp(Color(0.10, 0.36, 1.0), cold_t)
			mi.visible = true
			mi.global_position = AirGridMath.cell_to_world(c, cell_size)
			var mat_c: StandardMaterial3D = mi.material_override as StandardMaterial3D
			if mat_c != null:
				mat_c.albedo_color = Color(col_cold.r, col_cold.g, col_cold.b, 0.16 + 0.20 * cold_t)
		else:
			mi.visible = false
	for i: int in range(idx, _debug_pool.size()):
		_debug_pool[i].visible = false