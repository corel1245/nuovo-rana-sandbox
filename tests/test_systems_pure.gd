extends SceneTree

var _failures: int = 0


func _initialize() -> void:
	_test_asymptotic_step_bounds()
	_test_blocked_vs_open_cell()
	_test_open_cell_cold_source()
	if _failures == 0:
		print("[PASS] Tutti i test sistemi superati.")
		quit(0)
	else:
		push_error("[FAIL] %d asserzioni fallite." % _failures)
		quit(1)


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_failures += 1
		push_error("ASSERT FAIL: " + msg)


func _test_asymptotic_step_bounds() -> void:
	var cold: float = 20.0
	for i: int in range(200):
		cold = AirGridMath.asymptotic_step(cold, -18.0, 0.6, 0.125)
	_check(cold >= -18.0, "asymptotic_step non deve scendere sotto -18C (cold=%.3f)" % cold)
	_check(cold < -17.9, "asymptotic_step deve convergere verso -18C (cold=%.3f)" % cold)

	var hot: float = 20.0
	for i: int in range(200):
		hot = AirGridMath.asymptotic_step(hot, 220.0, 0.6, 0.125)
	_check(hot <= 220.0, "asymptotic_step non deve salire sopra 220C (hot=%.3f)" % hot)
	_check(hot > 219.9, "asymptotic_step deve convergere verso 220C (hot=%.3f)" % hot)


func _test_blocked_vs_open_cell() -> void:
	var dt: float = 0.125
	var ambient: float = 20.0
	var cells_blocked: Dictionary[Vector3i, AirGridMath.AirCell] = {}
	var blocked_cell: AirGridMath.AirCell = AirGridMath.AirCell.new()
	blocked_cell.temp_c = 120.0
	blocked_cell.blocked_mask = 63
	cells_blocked[Vector3i(0, 0, 0)] = blocked_cell
	var cells_open: Dictionary[Vector3i, AirGridMath.AirCell] = {}
	var open_cell: AirGridMath.AirCell = AirGridMath.AirCell.new()
	open_cell.temp_c = 120.0
	open_cell.blocked_mask = 0
	cells_open[Vector3i(0, 0, 0)] = open_cell
	for i: int in range(10):
		AirGridMath.step_cells(cells_blocked, ambient, dt)
		AirGridMath.step_cells(cells_open, ambient, dt)
	var blocked_temp: float = blocked_cell.temp_c
	var open_temp: float = open_cell.temp_c
	_check(blocked_temp > open_temp + 20.0, "cella bloccata (%.2f) deve perdere molto meno di cella aperta (%.2f)" % [blocked_temp, open_temp])
	_check(blocked_temp > 110.0, "cella bloccata deve trattenere il calore (%.2f)" % blocked_temp)


func _test_open_cell_cold_source() -> void:
	var dt: float = 0.125
	var ambient: float = 20.0
	var cells: Dictionary[Vector3i, AirGridMath.AirCell] = {}
	var cell: AirGridMath.AirCell = AirGridMath.AirCell.new()
	cell.temp_c = ambient
	cells[Vector3i(0, 0, 0)] = cell
	var min_seen: float = ambient
	for i: int in range(40):
		cell.temp_c = AirGridMath.asymptotic_step(cell.temp_c, -18.0, 0.5, dt)
		AirGridMath.step_cells(cells, ambient, dt)
		min_seen = minf(min_seen, cell.temp_c)
		if not cells.has(Vector3i(0, 0, 0)):
			cell = AirGridMath.AirCell.new()
			cell.temp_c = min_seen
			cells[Vector3i(0, 0, 0)] = cell
		else:
			cell = cells[Vector3i(0, 0, 0)]
	_check(min_seen > -40.0, "cella aperta con sorgente -18C non deve toccare -40C (min=%.2f)" % min_seen)
	_check(min_seen >= -18.01, "cella aperta non deve scendere sotto la sorgente -18C (min=%.2f)" % min_seen)
	_check(cell.temp_c < ambient, "cella aperta deve raffreddarsi sotto la temperatura ambiente (temp=%.2f)" % cell.temp_c)
