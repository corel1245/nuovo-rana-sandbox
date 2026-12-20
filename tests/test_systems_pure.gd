extends SceneTree

var _failures: int = 0


func _initialize() -> void:
	_test_asymptotic_step_bounds()
	_test_blocked_vs_open_cell()
	_test_open_cell_cold_source()
	_test_ice_minus_32_converges()
	_test_fluid_transfer_pair()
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


func _test_ice_minus_32_converges() -> void:
	var dt: float = 0.125
	var ambient: float = 20.0
	var target: float = -32.0
	var cells: Dictionary[Vector3i, AirGridMath.AirCell] = {}
	var cell: AirGridMath.AirCell = AirGridMath.AirCell.new()
	cell.temp_c = ambient
	cells[Vector3i(0, 0, 0)] = cell
	var min_seen: float = ambient
	for i: int in range(80):
		cell.temp_c = AirGridMath.asymptotic_step(cell.temp_c, target, 3.2, dt)
		AirGridMath.step_cells(cells, ambient, dt)
		min_seen = minf(min_seen, cell.temp_c)
		if not cells.has(Vector3i(0, 0, 0)):
			cell = AirGridMath.AirCell.new()
			cell.temp_c = min_seen
			cells[Vector3i(0, 0, 0)] = cell
		else:
			cell = cells[Vector3i(0, 0, 0)]
	_check(min_seen >= -32.01, "ghiaccio -32C: la cella non deve scendere sotto -32C (min=%.3f)" % min_seen)
	_check(min_seen < 0.0, "ghiaccio -32C: la cella deve raffreddarsi sotto 0C (min=%.3f)" % min_seen)
	_check(cell.temp_c < ambient, "ghiaccio -32C: la cella resta sotto l'ambiente (temp=%.2f)" % cell.temp_c)

	# Senza dispersioni la sorgente -32C converge esattamente senza overshoot.
	var direct: float = ambient
	var direct_min: float = ambient
	for i: int in range(120):
		direct = AirGridMath.asymptotic_step(direct, target, 3.2, dt)
		direct_min = minf(direct_min, direct)
	_check(direct_min >= -32.01, "ghiaccio -32C: asymptotic_step non deve scendere sotto -32C (min=%.3f)" % direct_min)
	_check(direct <= -31.99, "ghiaccio -32C: asymptotic_step deve convergere a -32C (val=%.3f)" % direct)


func _test_fluid_transfer_pair() -> void:
	var water: FluidDef = FluidDef.new()
	water.fluid_id = &"water"
	water.density = 1.0
	var oil: FluidDef = FluidDef.new()
	oil.fluid_id = &"oil"
	oil.density = 0.8
	var dt: float = 0.125

	# Serbatoio alto drena verso quello basso; volume totale conservato.
	var high: FluidGraphMath.TankState = FluidGraphMath.TankState.new()
	high.fluid = water
	high.capacity_l = 12.0
	high.amount_l = 9.0
	high.temp_c = 20.0
	high.world_y = 3.0
	var low: FluidGraphMath.TankState = FluidGraphMath.TankState.new()
	low.fluid = water
	low.capacity_l = 10.0
	low.amount_l = 2.0
	low.temp_c = 20.0
	low.world_y = 0.0
	var total_before: float = high.amount_l + low.amount_l
	var first_move: float = FluidGraphMath.transfer_pair(high, low, 4.0, dt)
	_check(first_move > 0.0, "transfer_pair: il serbatoio alto deve drenare verso il basso (moved=%.4f)" % first_move)
	_check(absf((high.amount_l + low.amount_l) - total_before) < 1e-4, "transfer_pair: volume totale conservato al primo passo")
	for i: int in range(300):
		FluidGraphMath.transfer_pair(high, low, 4.0, dt)
		_check(high.amount_l >= 0.0 and high.amount_l <= high.capacity_l, "transfer_pair: high fuori capacita (%.3f)" % high.amount_l)
		_check(low.amount_l >= 0.0 and low.amount_l <= low.capacity_l, "transfer_pair: low fuori capacita (%.3f)" % low.amount_l)
	_check(absf((high.amount_l + low.amount_l) - total_before) < 1e-4, "transfer_pair: volume totale conservato (%.4f vs %.4f)" % [high.amount_l + low.amount_l, total_before])
	_check(absf(low.amount_l - 10.0) < 1e-3, "transfer_pair: il basso si riempie fino alla capacita (%.3f)" % low.amount_l)
	_check(absf(high.amount_l - 1.0) < 1e-3, "transfer_pair: l'alto trattiene il resto (%.3f)" % high.amount_l)

	# Rifiuta di mischiare acqua e olio.
	var tw: FluidGraphMath.TankState = FluidGraphMath.TankState.new()
	tw.fluid = water
	tw.capacity_l = 10.0
	tw.amount_l = 5.0
	tw.world_y = 4.0
	var to: FluidGraphMath.TankState = FluidGraphMath.TankState.new()
	to.fluid = oil
	to.capacity_l = 10.0
	to.amount_l = 5.0
	to.world_y = 0.0
	var mixed_move: float = FluidGraphMath.transfer_pair(tw, to, 4.0, dt)
	_check(mixed_move == 0.0, "transfer_pair: niente miscele acqua/olio (moved=%.4f)" % mixed_move)
	_check(absf(tw.amount_l - 5.0) < 1e-6 and absf(to.amount_l - 5.0) < 1e-6, "transfer_pair: volumi invariati su fluidi diversi")

	# Media pesata della temperatura sul fluido trasferito.
	var warm: FluidGraphMath.TankState = FluidGraphMath.TankState.new()
	warm.fluid = water
	warm.capacity_l = 12.0
	warm.amount_l = 6.0
	warm.temp_c = 80.0
	warm.world_y = 2.0
	var cool: FluidGraphMath.TankState = FluidGraphMath.TankState.new()
	cool.fluid = water
	cool.capacity_l = 12.0
	cool.amount_l = 2.0
	cool.temp_c = 20.0
	cool.world_y = 0.0
	var moved_t: float = FluidGraphMath.transfer_pair(warm, cool, 4.0, dt)
	_check(moved_t > 0.05, "transfer_pair: trasferimento termico atteso (moved=%.4f)" % moved_t)
	var expected_t: float = (20.0 * 2.0 + 80.0 * moved_t) / (2.0 + moved_t)
	_check(absf(cool.temp_c - expected_t) < 1e-3, "transfer_pair: media pesata temperatura (%.3f vs %.3f)" % [cool.temp_c, expected_t])
	_check(absf((warm.amount_l + cool.amount_l) - 8.0) < 1e-4, "transfer_pair: volume conservato con temperature diverse")

	# Sorgente piu in alto ma destinazione piena: nessun movimento, nessun valore fuori capacita.
	var src_tank: FluidGraphMath.TankState = FluidGraphMath.TankState.new()
	src_tank.fluid = water
	src_tank.capacity_l = 8.0
	src_tank.amount_l = 4.0
	src_tank.world_y = 4.0
	var full_dst: FluidGraphMath.TankState = FluidGraphMath.TankState.new()
	full_dst.fluid = water
	full_dst.capacity_l = 8.0
	full_dst.amount_l = 8.0
	full_dst.world_y = 0.0
	var none_move: float = FluidGraphMath.transfer_pair(src_tank, full_dst, 4.0, dt)
	_check(none_move == 0.0, "transfer_pair: nessun movimento se la destinazione e piena (moved=%.4f)" % none_move)
	_check(src_tank.amount_l >= 0.0 and src_tank.amount_l <= src_tank.capacity_l, "transfer_pair: sorgente nei limiti (%.3f)" % src_tank.amount_l)
	_check(full_dst.amount_l >= 0.0 and full_dst.amount_l <= full_dst.capacity_l, "transfer_pair: destinazione nei limiti (%.3f)" % full_dst.amount_l)
