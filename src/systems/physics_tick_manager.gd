class_name PhysicsTickManager
extends Node

@export var registry: WorldRegistry
@export var wire_system: WireSystem
@export var player: PlayerController
@export var air_grid: AirGrid3D
@export var tick_hz: float = 8.0
@export var ambient_temp_c: float = 20.0
@export var wind_range: float = 6.8
@export var wind_radius: float = 1.65

var _accum: float = 0.0
var _active_fans: Array[PartUnit] = []


func _physics_process(delta: float) -> void:
	if registry == null:
		return
	_apply_fan_wind(delta)

	var step_dt: float = 1.0 / maxf(tick_hz, 1.0)
	_accum += delta
	if _accum >= step_dt:
		_accum = minf(_accum - step_dt, step_dt)
		_run_tick(step_dt)


func _run_tick(dt: float) -> void:
	var bodies: Array[ContraptionBody] = registry.get_all_bodies()
	var all_parts: Array[PartUnit] = []
	var part_pos: Dictionary[int, Vector3] = {}
	var part_body: Dictionary[int, ContraptionBody] = {}
	var part_map: Dictionary[int, PartUnit] = {}

	for body: ContraptionBody in bodies:
		for p: PartUnit in body.get_all_parts():
			all_parts.append(p)
			part_map[p.part_id] = p
			part_body[p.part_id] = body
			part_pos[p.part_id] = body.get_part_world_xform(p.part_id).origin

	var heat_plume: Dictionary[int, float] = _step_thermal(bodies, all_parts, part_map, part_pos, dt)
	# Sensori termici con isteresi 5C, prima del calcolo elettrico.
	for p: PartUnit in all_parts:
		if p.item_data.part_role == ItemData.PartRole.THERMAL_SWITCH:
			var trigger: float = p.item_data.trigger_temp_c
			if not p.is_switch_on and p.temperature_c >= trigger:
				p.is_switch_on = true
			elif p.is_switch_on and p.temperature_c < trigger - 5.0:
				p.is_switch_on = false
	var powered_map: Dictionary[int, bool] = _step_electric(bodies, all_parts, part_map, part_pos, part_body)
	if wire_system != null:
		wire_system.set_powered_parts(powered_map)

	_active_fans.clear()
	for p: PartUnit in all_parts:
		if p.item_data.part_role == ItemData.PartRole.FAN:
			var plume: float = heat_plume[p.part_id] if heat_plume.has(p.part_id) else 0.0
			var elec: float = 1.0 if powered_map.has(p.part_id) else 0.0
			var thermal_drive: float = 0.0
			if plume >= 0.10:
				thermal_drive = clampf(plume * 0.45, 0.15, 0.45)
				if air_grid != null:
					var fan_air_t: float = air_grid.sample_air_temp_at(p.global_position)
					if fan_air_t >= ambient_temp_c + 20.0:
						thermal_drive = maxf(thermal_drive, 0.25)
			p.fan_power = clampf(elec + thermal_drive, 0.0, 1.35)
			if p.fan_power > 0.05:
				_active_fans.append(p)
		p.apply_state_visuals()

	if air_grid != null:
		air_grid.step_air(all_parts, part_pos, _active_fans, dt)

	_step_impacts(bodies)


func _step_thermal(
	bodies: Array[ContraptionBody],
	all_parts: Array[PartUnit],
	part_map: Dictionary[int, PartUnit],
	part_pos: Dictionary[int, Vector3],
	dt: float
) -> Dictionary[int, float]:
	var heat_plume: Dictionary[int, float] = {}
	var deltas: Dictionary[int, float] = {}

	for p: PartUnit in all_parts:
		deltas[p.part_id] = (ambient_temp_c - p.temperature_c) * 0.07 * dt

	# Sorgenti calde: convergono verso source_target e scaldano solo chi e piu freddo della sorgente.
	for p: PartUnit in all_parts:
		if p.item_data.heat_output_w > 0.0 or p.is_burning:
			var out_w: float = maxf(p.item_data.heat_output_w, 120.0 if p.is_burning else 0.0)
			var source_target: float = maxf(p.item_data.base_temp_c, 180.0)
			var src_rate: float = clampf(0.12 + out_w * 0.0008, 0.05, 0.45)
			deltas[p.part_id] += (source_target - p.temperature_c) * src_rate * dt
			var heat_rate: float = clampf(out_w * 0.0012, 0.02, 0.45)
			var src_pos: Vector3 = part_pos[p.part_id]
			for other: PartUnit in all_parts:
				if other == p:
					continue
				if other.temperature_c >= p.temperature_c:
					continue
				var diff: Vector3 = part_pos[other.part_id] - src_pos
				var dist: float = diff.length()
				if dist < 2.8:
					var falloff: float = clampf(1.0 - dist / 2.8, 0.0, 1.0)
					deltas[other.part_id] += (p.temperature_c - other.temperature_c) * heat_rate * falloff * dt
				# Convezione verticale verso ventole/pezzi sopra il fuoco (regola 20%).
				var horiz: float = Vector2(diff.x, diff.z).length()
				if diff.y > 0.2 and diff.y < 4.0 and horiz < 1.25:
					var up_t: float = clampf(1.0 - diff.y / 4.0, 0.25, 1.0)
					deltas[other.part_id] += (p.temperature_c - other.temperature_c) * heat_rate * 0.45 * up_t * dt
					var prev_p: float = heat_plume[other.part_id] if heat_plume.has(other.part_id) else 0.0
					heat_plume[other.part_id] = maxf(prev_p, up_t)

	# Sorgenti fredde (ghiaccio): convergono verso base_temp_c e raffreddano i vicini piu caldi.
	for p: PartUnit in all_parts:
		if p.item_data.heat_output_w >= 0.0 or p.is_burning or p.temperature_c >= 10.0:
			continue
		deltas[p.part_id] += (p.item_data.base_temp_c - p.temperature_c) * 0.85 * dt
		var abs_cool_w: float = absf(p.item_data.heat_output_w)
		var chill_pos: Vector3 = part_pos[p.part_id]
		for other: PartUnit in all_parts:
			if other == p:
				continue
			if other.temperature_c <= p.temperature_c:
				continue
			var c_diff: Vector3 = part_pos[other.part_id] - chill_pos
			var c_dist: float = c_diff.length()
			if c_dist < 2.4:
				var c_falloff: float = clampf(1.0 - c_dist / 2.4, 0.0, 1.0)
				var cool_rate: float = abs_cool_w * 0.008 * c_falloff
				deltas[other.part_id] += (p.temperature_c - other.temperature_c) * cool_rate * dt

	# Conduzione lungo legami termici del grafo di assemblaggio.
	for body: ContraptionBody in bodies:
		for edge: AssemblyGraph.BondEdge in body.graph.get_all_bonds():
			if not edge.def.conducts_heat:
				continue
			if not part_map.has(edge.part_a) or not part_map.has(edge.part_b):
				continue
			var pa: PartUnit = part_map[edge.part_a]
			var pb: PartUnit = part_map[edge.part_b]
			var k: float = minf(pa.item_data.thermal_conductivity, pb.item_data.thermal_conductivity)
			var flow: float = (pa.temperature_c - pb.temperature_c) * (k * 0.55 + 0.04) * dt
			deltas[pa.part_id] -= flow
			deltas[pb.part_id] += flow

	for p: PartUnit in all_parts:
		p.temperature_c = clampf(p.temperature_c + deltas[p.part_id], -40.0, 320.0)
		if not p.is_burning and p.item_data.ignition_temp_c >= 0.0 and p.temperature_c >= p.item_data.ignition_temp_c:
			p.is_burning = true

	# Rottura batch della colla sciolta dal calore.
	for body: ContraptionBody in bodies:
		var temps: Dictionary[int, float] = {}
		for p: PartUnit in body.get_all_parts():
			temps[p.part_id] = p.temperature_c
		var melted: PackedInt32Array = body.graph.collect_failed_bonds_for_temp(temps)
		for bid: int in melted:
			registry.request_break_bond(body.body_id, bid)

	return heat_plume


func _step_impacts(bodies: Array[ContraptionBody]) -> void:
	for body: ContraptionBody in bodies:
		if not is_instance_valid(body) or body.is_grabbed or body.graph.bond_count() <= 0:
			continue
		var imp_map: Dictionary[int, float] = {}
		for edge: AssemblyGraph.BondEdge in body.graph.get_all_bonds():
			var pa: PartUnit = body.get_part(edge.part_a)
			var pb: PartUnit = body.get_part(edge.part_b)
			var ia: float = pa.last_impact_impulse if pa != null else 0.0
			var ib: float = pb.last_impact_impulse if pb != null else 0.0
			imp_map[edge.bond_id] = maxf(ia, ib)
		var failed: PackedInt32Array = body.graph.collect_failed_bonds_for_impulse(imp_map)
		for bid: int in failed:
			registry.request_break_bond(body.body_id, bid)
	# Azzera su TUTTE le parti (anche corpi tenuti o a 1 pezzo) per non rompere incollaggi futuri.
	for body: ContraptionBody in bodies:
		if not is_instance_valid(body):
			continue
		for p: PartUnit in body.get_all_parts():
			p.last_impact_impulse = 0.0


func _step_electric(
	bodies: Array[ContraptionBody],
	all_parts: Array[PartUnit],
	part_map: Dictionary[int, PartUnit],
	part_pos: Dictionary[int, Vector3],
	part_body: Dictionary[int, ContraptionBody]
) -> Dictionary[int, bool]:
	var powered: Dictionary[int, bool] = {}
	var queue: PackedInt32Array = PackedInt32Array()

	for p: PartUnit in all_parts:
		p.is_powered = false
		p.voltage_v = 0.0
		if p.item_data.part_role == ItemData.PartRole.BATTERY and p.item_data.voltage_output > 0.0:
			powered[p.part_id] = true
			p.is_powered = true
			p.voltage_v = p.item_data.voltage_output
			queue.append(p.part_id)

	var head: int = 0
	while head < queue.size():
		var curr_id: int = queue[head]
		head += 1
		var curr: PartUnit = part_map[curr_id]
		var curr_role: ItemData.PartRole = curr.item_data.part_role
		if (curr_role == ItemData.PartRole.SWITCH or curr_role == ItemData.PartRole.THERMAL_SWITCH) and not curr.is_switch_on:
			continue

		var neighbors: PackedInt32Array = PackedInt32Array()
		if wire_system != null:
			for wid: int in wire_system.get_neighbors(curr_id):
				neighbors.append(wid)

		var curr_body: ContraptionBody = part_body[curr_id]
		for edge: AssemblyGraph.BondEdge in curr_body.graph.get_bonds_for_part(curr_id):
			if not edge.def.conducts_electricity:
				continue
			var other_id: int = edge.other(curr_id)
			if part_map.has(other_id):
				var op: PartUnit = part_map[other_id]
				if curr.item_data.electrical_conductivity >= 0.5 and op.item_data.electrical_conductivity >= 0.5:
					neighbors.append(other_id)

		# Contatto fisico tra pezzi conduttivi (es. blocco di ferro appoggiato tra batteria e ventola).
		if curr.item_data.electrical_conductivity >= 0.5:
			var cpos: Vector3 = part_pos[curr_id]
			var cr: float = curr.item_data.size.length() * 0.42
			for other: PartUnit in all_parts:
				if other.part_id == curr_id or powered.has(other.part_id):
					continue
				if other.item_data.electrical_conductivity < 0.5:
					continue
				var orad: float = other.item_data.size.length() * 0.42
				if cpos.distance_to(part_pos[other.part_id]) <= cr + orad + 0.14:
					neighbors.append(other.part_id)

		for nb_id: int in neighbors:
			if powered.has(nb_id) or not part_map.has(nb_id):
				continue
			powered[nb_id] = true
			var nb: PartUnit = part_map[nb_id]
			nb.is_powered = true
			nb.voltage_v = curr.voltage_v
			queue.append(nb_id)

	return powered


func _apply_fan_wind(delta: float) -> void:
	if _active_fans.is_empty():
		return
	var bodies: Array[ContraptionBody] = registry.get_all_bodies()
	for fan: PartUnit in _active_fans:
		if not is_instance_valid(fan):
			continue
		var origin: Vector3 = fan.global_position
		var dir: Vector3 = -fan.global_transform.basis.z.normalized()
		var strength: float = fan.item_data.wind_force_n * fan.fan_power

		for body: ContraptionBody in bodies:
			if body.freeze:
				continue
			var to_b: Vector3 = body.get_world_center_of_mass() - origin
			var along: float = to_b.dot(dir)
			if along < 0.35 or along > wind_range:
				continue
			var perp: float = (to_b - dir * along).length()
			if perp > wind_radius:
				continue
			var falloff: float = clampf(1.0 - along / wind_range, 0.2, 1.0)
			body.apply_central_force(dir * (strength * falloff))
			body.sleeping = false

		if player != null:
			var to_p: Vector3 = (player.global_position + Vector3(0.0, 0.65, 0.0)) - origin
			var along_p: float = to_p.dot(dir)
			if along_p >= 0.35 and along_p <= wind_range:
				var perp_p: float = (to_p - dir * along_p).length()
				if perp_p <= wind_radius:
					var falloff_p: float = clampf(1.0 - along_p / wind_range, 0.2, 1.0)
					player.apply_reaction_impulse(dir * (strength * falloff_p * delta * 0.55))