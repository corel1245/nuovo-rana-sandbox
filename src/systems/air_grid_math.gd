class_name AirGridMath
extends RefCounted

class AirCell extends RefCounted:
	var temp_c: float = 20.0
	# Bit per faccia: 0=+X, 1=-X, 2=+Y, 3=-Y, 4=+Z, 5=-Z.
	var blocked_mask: int = 0


const DIRS: Array[Vector3i] = [
	Vector3i(1, 0, 0),
	Vector3i(-1, 0, 0),
	Vector3i(0, 1, 0),
	Vector3i(0, -1, 0),
	Vector3i(0, 0, 1),
	Vector3i(0, 0, -1),
]


static func world_to_cell(pos: Vector3, cell_size: float) -> Vector3i:
	var cs: float = maxf(cell_size, 0.01)
	return Vector3i(floori(pos.x / cs), floori(pos.y / cs), floori(pos.z / cs))


static func cell_to_world(cell: Vector3i, cell_size: float) -> Vector3:
	return Vector3((float(cell.x) + 0.5) * cell_size, (float(cell.y) + 0.5) * cell_size, (float(cell.z) + 0.5) * cell_size)


static func asymptotic_step(current_c: float, target_c: float, rate: float, dt: float) -> float:
	var delta: float = target_c - current_c
	if absf(delta) < 1e-5:
		return target_c
	var r: float = clampf(rate * dt, 0.0, 1.0)
	var next_val: float = current_c + delta * r
	if delta > 0.0:
		return minf(next_val, target_c)
	return maxf(next_val, target_c)


static func step_cells(cells: Dictionary[Vector3i, AirCell], ambient_c: float, dt: float) -> void:
	if cells.is_empty() or dt <= 0.0:
		return
	var keys: Array[Vector3i] = []
	for c: Vector3i in cells.keys():
		keys.append(c)
	var deltas: Dictionary[Vector3i, float] = {}
	for c: Vector3i in keys:
		var cell: AirCell = cells[c]
		var closed_sides: int = 0
		var delta_sum: float = 0.0
		for i: int in range(6):
			var blocked: bool = ((cell.blocked_mask >> i) & 1) != 0
			if blocked:
				closed_sides += 1
			var nb_coord: Vector3i = c + DIRS[i]
			if not cells.has(nb_coord):
				if not blocked:
					delta_sum += (ambient_c - cell.temp_c) * 0.48
				continue
			var nb: AirCell = cells[nb_coord]
			var nb_blocked: bool = ((nb.blocked_mask >> (i ^ 1)) & 1) != 0
			if blocked or nb_blocked:
				delta_sum += (nb.temp_c - cell.temp_c) * 0.035
			else:
				var cond: float = 0.48
				if i == 2 and cell.temp_c > ambient_c + 2.0:
					cond = 0.75
				delta_sum += (nb.temp_c - cell.temp_c) * cond
		var open_sides: int = 6 - closed_sides
		var disp_rate: float = clampf(0.015 + 0.065 * float(open_sides) / 6.0, 0.015, 0.08)
		delta_sum += (ambient_c - cell.temp_c) * disp_rate
		deltas[c] = delta_sum * dt

	for c: Vector3i in keys:
		var cell2: AirCell = cells[c]
		cell2.temp_c += deltas[c]

	var stale: Array[Vector3i] = []
	for c: Vector3i in keys:
		var cell3: AirCell = cells[c]
		if cell3.blocked_mask == 0 and absf(cell3.temp_c - ambient_c) < 0.6:
			stale.append(c)
	for c: Vector3i in stale:
		cells.erase(c)
