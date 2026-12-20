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
	return Vector3(
		(float(cell.x) + 0.5) * cell_size,
		(float(cell.y) + 0.5) * cell_size,
		(float(cell.z) + 0.5) * cell_size
	)


static func asymptotic_step(current_c: float, target_c: float, rate: float, dt: float) -> float:
	var delta: float = target_c - current_c
	if absf(delta) < 1e-5:
		return target_c
	var r: float = clampf(rate * dt, 0.0, 1.0)
	var next_val: float = current_c + delta * r
	if delta > 0.0:
		return minf(next_val, target_c)
	return maxf(next_val, target_c)


static func step_cells(cells: Dictionary[Vector3i, AirCell], ambient_c: float, dt: float, max_cells: int = 260) -> void:
	if cells.is_empty() or dt <= 0.0:
		return

	# 1. Espansione controllata verso celle vicine aperte per propagare davvero caldo e freddo.
	var initial_keys: Array[Vector3i] = []
	for c: Vector3i in cells.keys():
		initial_keys.append(c)

	var to_spawn: Array[Vector3i] = []
	var spawn_seen: Dictionary[Vector3i, bool] = {}
	for c: Vector3i in initial_keys:
		var cell: AirCell = cells[c]
		if absf(cell.temp_c - ambient_c) < 5.0:
			continue
		for i: int in range(6):
			if ((cell.blocked_mask >> i) & 1) != 0:
				continue
			var nb_coord: Vector3i = c + DIRS[i]
			if cells.has(nb_coord) or spawn_seen.has(nb_coord):
				continue
			if cells.size() + to_spawn.size() >= max_cells:
				break
			spawn_seen[nb_coord] = true
			to_spawn.append(nb_coord)

	for nc: Vector3i in to_spawn:
		var fresh: AirCell = AirCell.new()
		fresh.temp_c = ambient_c
		cells[nc] = fresh

	# 2. Diffusione simmetrica CFL-stabile (senza mai superare gli estremi locali).
	var keys: Array[Vector3i] = []
	for c: Vector3i in cells.keys():
		keys.append(c)

	var deltas: Dictionary[Vector3i, float] = {}
	var local_min: Dictionary[Vector3i, float] = {}
	var local_max: Dictionary[Vector3i, float] = {}
	for c: Vector3i in keys:
		deltas[c] = 0.0
		var t0: float = cells[c].temp_c
		local_min[c] = minf(t0, ambient_c)
		local_max[c] = maxf(t0, ambient_c)

	for c: Vector3i in keys:
		var cell_a: AirCell = cells[c]
		var closed_sides: int = 0
		for i: int in range(6):
			var blocked_a: bool = ((cell_a.blocked_mask >> i) & 1) != 0
			if blocked_a:
				closed_sides += 1
			# Processa ogni coppia di celle adiacenti una sola volta (direzioni pari: +X, +Y, +Z).
			var nb_coord: Vector3i = c + DIRS[i]
			if not cells.has(nb_coord):
				if not blocked_a:
					deltas[c] += (ambient_c - cell_a.temp_c) * 0.22 * dt
				continue
			if (i & 1) != 0:
				continue
			var cell_b: AirCell = cells[nb_coord]
			var blocked_b: bool = ((cell_b.blocked_mask >> (i ^ 1)) & 1) != 0
			var cond: float = 0.03 if (blocked_a or blocked_b) else 0.42
			if not blocked_a and not blocked_b:
				# Convezione verticale: aria calda sale leggermente meglio (+Y), aria fredda scende.
				if i == 2 and cell_a.temp_c > cell_b.temp_c + 2.0:
					cond = 0.62
				elif i == 2 and cell_b.temp_c < cell_a.temp_c - 2.0:
					cond = 0.56
			var flow: float = (cell_b.temp_c - cell_a.temp_c) * cond * dt
			deltas[c] += flow
			deltas[nb_coord] -= flow
			local_min[c] = minf(local_min[c], cell_b.temp_c)
			local_max[c] = maxf(local_max[c], cell_b.temp_c)
			local_min[nb_coord] = minf(local_min[nb_coord], cell_a.temp_c)
			local_max[nb_coord] = maxf(local_max[nb_coord], cell_a.temp_c)

		var open_sides: int = 6 - closed_sides
		var disp_rate: float = clampf(0.012 + 0.068 * float(open_sides) / 6.0, 0.012, 0.08)
		deltas[c] += (ambient_c - cell_a.temp_c) * disp_rate * dt

	for c: Vector3i in keys:
		var cell_u: AirCell = cells[c]
		cell_u.temp_c = clampf(cell_u.temp_c + deltas[c], local_min[c], local_max[c])

	var stale: Array[Vector3i] = []
	for c: Vector3i in keys:
		var cell_s: AirCell = cells[c]
		if cell_s.blocked_mask == 0 and absf(cell_s.temp_c - ambient_c) < 0.7:
			stale.append(c)
	for c: Vector3i in stale:
		cells.erase(c)