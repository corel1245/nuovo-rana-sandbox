class_name AirGrid3D
extends Node3D

@export var cell_size: float = 1.5
@export var ambient_temp_c: float = 20.0
@export var max_active_cells: int = 180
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
	_advect_fans(active_fans, dt)
	AirGridMath.step_cells(cells, ambient_temp_c, dt)
	_enforce_limit()
	_update_blocked_masks()
	_exchange_with_parts(all_parts, part_pos, dt)
	_update_debug_view()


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
		var coord: Vector3i = Vector3i.ZERO
		if part_pos.has(p.part_id):
			coord = AirGridMath.world_to_cell(part_pos[p.part_id], cell_size)
		else:
			coord = AirGridMath.world_to_cell(p.global_position, cell_size)
		var cell: AirGridMath.AirCell = _get_or_create(coord)
		if cell == null:
			continue
		if p.is_burning or p.item_data.heat_output_w > 0.0 or p.item_data.part_role == ItemData.PartRole.HEAT_SOURCE:
			var hot_target: float = clampf(maxf(p.item_data.base_temp_c, 180.0), ambient_temp_c, 320.0)
			cell.temp_c = AirGridMath.asymptotic_step(cell.temp_c, hot_target, 0.6, dt)
		elif p.item_data.heat_output_w < 0.0 and p.temperature_c < 10.0:
			var cold_target: float = minf(p.item_data.base_temp_c, ambient_temp_c)
			cell.temp_c = AirGridMath.asymptotic_step(cell.temp_c, cold_target, 0.5, dt)


func _advect_fans(active_fans: Array[PartUnit], dt: float) -> void:
	for fan: PartUnit in active_fans:
		if not is_instance_valid(fan) or fan.fan_power <= 0.05:
			continue
		var origin: Vector3 = fan.global_position
		var dir: Vector3 = -fan.global_transform.basis.z.normalized()
		var src_coord: Vector3i = AirGridMath.world_to_cell(origin, cell_size)
		var src_temp: float = ambient_temp_c
		if cells.has(src_coord):
			src_temp = cells[src_coord].temp_c
		var push_rate: float = clampf(0.75 * fan.fan_power, 0.0, 1.0)
		for step_i: int in range(1, 4):
			var coord: Vector3i = AirGridMath.world_to_cell(origin + dir * (cell_size * float(step_i)), cell_size)
			var cell: AirGridMath.AirCell = _get_or_create(coord)
			if cell == null:
				continue
			var target_temp: float = src_temp
			if step_i <= 2:
				var behind_coord: Vector3i = AirGridMath.world_to_cell(origin - dir * (cell_size * float(step_i - 1)), cell_size)
				if cells.has(behind_coord):
					target_temp = cells[behind_coord].temp_c
			cell.temp_c = AirGridMath.asymptotic_step(cell.temp_c, target_temp, push_rate, dt)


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
			var dir: Vector3 = Vector3(float(AirGridMath.DIRS[i].x), float(AirGridMath.DIRS[i].y), float(AirGridMath.DIRS[i].z))
			_ray_query.from = center
			_ray_query.to = center + dir * (cell_size * 0.55)
			if space.intersect_ray_into(_ray_query, _ray_hit):
				mask |= (1 << i)
		cell.blocked_mask = mask


func _exchange_with_parts(all_parts: Array[PartUnit], part_pos: Dictionary[int, Vector3], dt: float) -> void:
	var rate: float = clampf(0.08 * dt * 8.0, 0.0, 1.0)
	for p: PartUnit in all_parts:
		if not is_instance_valid(p):
			continue
		var coord: Vector3i = Vector3i.ZERO
		if part_pos.has(p.part_id):
			coord = AirGridMath.world_to_cell(part_pos[p.part_id], cell_size)
		else:
			coord = AirGridMath.world_to_cell(p.global_position, cell_size)
		if not cells.has(coord):
			continue
		var cell: AirGridMath.AirCell = cells[coord]
		var diff: float = cell.temp_c - p.temperature_c
		p.temperature_c = clampf(p.temperature_c + diff * rate, -40.0, 320.0)
		cell.temp_c -= diff * rate * 0.5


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
			var hot_t: float = clampf((t - 27.0) / 60.0, 0.0, 1.0)
			var col_hot: Color = Color(1.0, 0.72, 0.16).lerp(Color(1.0, 0.22, 0.08), hot_t)
			mi.visible = true
			mi.global_position = AirGridMath.cell_to_world(c, cell_size)
			var mat_h: StandardMaterial3D = mi.material_override as StandardMaterial3D
			if mat_h != null:
				mat_h.albedo_color = Color(col_hot.r, col_hot.g, col_hot.b, 0.20 + 0.15 * hot_t)
		elif t < 14.0:
			var cold_t: float = clampf((14.0 - t) / 30.0, 0.0, 1.0)
			mi.visible = true
			mi.global_position = AirGridMath.cell_to_world(c, cell_size)
			var mat_c: StandardMaterial3D = mi.material_override as StandardMaterial3D
			if mat_c != null:
				mat_c.albedo_color = Color(0.22, 0.52, 1.0, 0.20 + 0.15 * cold_t)
		else:
			mi.visible = false
	for i: int in range(idx, _debug_pool.size()):
		_debug_pool[i].visible = false
