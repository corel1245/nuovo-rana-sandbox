class_name AssemblyGraph
extends RefCounted

class BondEdge extends RefCounted:
	var bond_id: int = -1
	var part_a: int = -1
	var part_b: int = -1
	var def: BondDef = null

	func _init(p_bond_id: int, p_part_a: int, p_part_b: int, p_def: BondDef) -> void:
		bond_id = p_bond_id
		part_a = p_part_a
		part_b = p_part_b
		def = p_def

	func other(part_id: int) -> int:
		return part_b if part_id == part_a else part_a


var _parts: Dictionary[int, bool] = {}
var _bonds: Dictionary[int, BondEdge] = {}
var _adj: Dictionary[int, PackedInt32Array] = {}


func add_part(part_id: int) -> bool:
	if part_id <= 0 or _parts.has(part_id):
		return false
	_parts[part_id] = true
	_adj[part_id] = PackedInt32Array()
	return true


func has_part(part_id: int) -> bool:
	return _parts.has(part_id)


func part_count() -> int:
	return _parts.size()


func bond_count() -> int:
	return _bonds.size()


func get_parts() -> PackedInt32Array:
	var out: PackedInt32Array = PackedInt32Array()
	for part_id: int in _parts.keys():
		out.append(part_id)
	return out


func add_bond(bond_id: int, part_a: int, part_b: int, def: BondDef) -> bool:
	if bond_id <= 0 or def == null or part_a == part_b:
		return false
	if _bonds.has(bond_id) or not _parts.has(part_a) or not _parts.has(part_b):
		return false
	if find_bond_between(part_a, part_b) != null:
		return false
	var edge: BondEdge = BondEdge.new(bond_id, part_a, part_b, def)
	_bonds[bond_id] = edge
	_append_adj(part_a, bond_id)
	_append_adj(part_b, bond_id)
	return true


func remove_bond(bond_id: int) -> BondEdge:
	if not _bonds.has(bond_id):
		return null
	var edge: BondEdge = _bonds[bond_id]
	_bonds.erase(bond_id)
	_remove_adj(edge.part_a, bond_id)
	_remove_adj(edge.part_b, bond_id)
	return edge


func get_bond(bond_id: int) -> BondEdge:
	if not _bonds.has(bond_id):
		return null
	return _bonds[bond_id]


func get_all_bonds() -> Array[BondEdge]:
	var out: Array[BondEdge] = []
	for bond_id: int in _bonds.keys():
		out.append(_bonds[bond_id])
	return out


func get_bonds_for_part(part_id: int) -> Array[BondEdge]:
	var out: Array[BondEdge] = []
	if not _adj.has(part_id):
		return out
	var bond_ids: PackedInt32Array = _adj[part_id]
	for bond_id: int in bond_ids:
		if _bonds.has(bond_id):
			out.append(_bonds[bond_id])
	return out


func get_neighbors(part_id: int) -> PackedInt32Array:
	var out: PackedInt32Array = PackedInt32Array()
	if not _adj.has(part_id):
		return out
	var bond_ids: PackedInt32Array = _adj[part_id]
	for bond_id: int in bond_ids:
		if _bonds.has(bond_id):
			var edge: BondEdge = _bonds[bond_id]
			out.append(edge.other(part_id))
	return out


func find_bond_between(part_a: int, part_b: int) -> BondEdge:
	if not _adj.has(part_a):
		return null
	var bond_ids: PackedInt32Array = _adj[part_a]
	for bond_id: int in bond_ids:
		if _bonds.has(bond_id):
			var edge: BondEdge = _bonds[bond_id]
			if edge.other(part_a) == part_b:
				return edge
	return null


func merge_from(other: AssemblyGraph, bridge_bond_id: int, part_a: int, part_b: int, bridge_def: BondDef) -> bool:
	if other == null or other == self or bridge_def == null or bridge_bond_id <= 0:
		return false
	if _bonds.has(bridge_bond_id) or other._bonds.has(bridge_bond_id):
		return false
	for pid: int in other._parts.keys():
		if _parts.has(pid):
			return false
	for bid: int in other._bonds.keys():
		if _bonds.has(bid):
			return false
	var a_valid: bool = (_parts.has(part_a) and other._parts.has(part_b))
	var b_valid: bool = (_parts.has(part_b) and other._parts.has(part_a))
	if not a_valid and not b_valid:
		return false
	for pid: int in other._parts.keys():
		add_part(pid)
	for bid: int in other._bonds.keys():
		var edge: BondEdge = other._bonds[bid]
		add_bond(edge.bond_id, edge.part_a, edge.part_b, edge.def)
	other.clear()
	return add_bond(bridge_bond_id, part_a, part_b, bridge_def)


func compute_islands() -> Array[PackedInt32Array]:
	var visited: Dictionary[int, bool] = {}
	var islands: Array[PackedInt32Array] = []
	for start_id: int in _parts.keys():
		if visited.has(start_id):
			continue
		var island: PackedInt32Array = PackedInt32Array()
		var queue: PackedInt32Array = PackedInt32Array()
		queue.append(start_id)
		visited[start_id] = true
		var head: int = 0
		while head < queue.size():
			var curr: int = queue[head]
			head += 1
			island.append(curr)
			var neighbors: PackedInt32Array = get_neighbors(curr)
			for nb: int in neighbors:
				if not visited.has(nb):
					visited[nb] = true
					queue.append(nb)
		islands.append(island)
	return islands


func extract_subgraph(part_ids: PackedInt32Array) -> AssemblyGraph:
	var sub: AssemblyGraph = AssemblyGraph.new()
	var keep_set: Dictionary[int, bool] = {}
	for pid: int in part_ids:
		if _parts.has(pid):
			keep_set[pid] = true
			sub.add_part(pid)
	var bond_ids: PackedInt32Array = PackedInt32Array()
	for bid: int in _bonds.keys():
		bond_ids.append(bid)
	for bid: int in bond_ids:
		var edge: BondEdge = _bonds[bid]
		var a_in: bool = keep_set.has(edge.part_a)
		var b_in: bool = keep_set.has(edge.part_b)
		if a_in or b_in:
			remove_bond(bid)
			if a_in and b_in:
				sub.add_bond(edge.bond_id, edge.part_a, edge.part_b, edge.def)
	for pid: int in keep_set.keys():
		_parts.erase(pid)
		_adj.erase(pid)
	return sub


func collect_failed_bonds_for_temp(part_temps_c: Dictionary[int, float]) -> PackedInt32Array:
	var failed: PackedInt32Array = PackedInt32Array()
	for bid: int in _bonds.keys():
		var edge: BondEdge = _bonds[bid]
		if edge.def.melt_temp_c < 0.0:
			continue
		var ta: float = part_temps_c[edge.part_a] if part_temps_c.has(edge.part_a) else 20.0
		var tb: float = part_temps_c[edge.part_b] if part_temps_c.has(edge.part_b) else 20.0
		if maxf(ta, tb) >= edge.def.melt_temp_c:
			failed.append(bid)
	return failed


func collect_failed_bonds_for_impulse(bond_impulses: Dictionary[int, float]) -> PackedInt32Array:
	var failed: PackedInt32Array = PackedInt32Array()
	for bid: int in _bonds.keys():
		var edge: BondEdge = _bonds[bid]
		if not bond_impulses.has(bid):
			continue
		if bond_impulses[bid] >= edge.def.max_linear_impulse:
			failed.append(bid)
	return failed


func validate_integrity() -> PackedStringArray:
	var errors: PackedStringArray = PackedStringArray()
	for pid: int in _parts.keys():
		if not _adj.has(pid):
			errors.append("Manca adiacenza per part_id=%d" % pid)
	for pid: int in _adj.keys():
		if not _parts.has(pid):
			errors.append("Adiacenza orfana per part_id=%d" % pid)
		var list: PackedInt32Array = _adj[pid]
		for bid: int in list:
			if not _bonds.has(bid):
				errors.append("Bond orfano %d in adiacenza di part_id=%d" % [bid, pid])
	for bid: int in _bonds.keys():
		var edge: BondEdge = _bonds[bid]
		if not _parts.has(edge.part_a) or not _parts.has(edge.part_b):
			errors.append("Bond %d punta a parte inesistente (%d, %d)" % [bid, edge.part_a, edge.part_b])
		if not _adj_contains(edge.part_a, bid) or not _adj_contains(edge.part_b, bid):
			errors.append("Bond %d non simmetrico nelle adiacenze" % bid)
	return errors


func clear() -> void:
	_parts.clear()
	_bonds.clear()
	_adj.clear()


func _append_adj(part_id: int, bond_id: int) -> void:
	var list: PackedInt32Array = _adj[part_id]
	list.append(bond_id)
	_adj[part_id] = list


func _remove_adj(part_id: int, bond_id: int) -> void:
	if not _adj.has(part_id):
		return
	var list: PackedInt32Array = _adj[part_id]
	var idx: int = list.find(bond_id)
	if idx >= 0:
		list.remove_at(idx)
		_adj[part_id] = list


func _adj_contains(part_id: int, bond_id: int) -> bool:
	if not _adj.has(part_id):
		return false
	var list: PackedInt32Array = _adj[part_id]
	return list.find(bond_id) >= 0