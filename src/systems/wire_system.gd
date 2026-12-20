class_name WireSystem
extends Node3D

class WireEdge extends RefCounted:
	var wire_id: int = -1
	var part_a: int = -1
	var part_b: int = -1
	var mesh: MeshInstance3D = null


@export var registry: WorldRegistry
@export var max_wire_length: float = 8.5

var pending_part_id: int = -1
var preview_end_world: Vector3 = Vector3.ZERO

var _next_wire_id: int = 1
var _wires: Dictionary[int, WireEdge] = {}
var _adj: Dictionary[int, PackedInt32Array] = {}
var _powered_parts: Dictionary[int, bool] = {}

var _mat_off: StandardMaterial3D = null
var _mat_on: StandardMaterial3D = null
var _mat_preview: StandardMaterial3D = null
var _preview_mesh: MeshInstance3D = null


func _ready() -> void:
	_mat_off = _make_wire_mat(Color(0.18, 0.22, 0.26))
	_mat_on = _make_wire_mat(Color(0.22, 0.96, 0.90))
	_mat_preview = _make_wire_mat(Color(1.0, 0.88, 0.24))
	_preview_mesh = _make_cylinder(_mat_preview)
	_preview_mesh.visible = false
	add_child(_preview_mesh)


func _process(_delta: float) -> void:
	if registry == null:
		return
	var stale: PackedInt32Array = PackedInt32Array()
	for wid: int in _wires.keys():
		var w: WireEdge = _wires[wid]
		var ba: ContraptionBody = registry.get_body_for_part(w.part_a)
		var bb: ContraptionBody = registry.get_body_for_part(w.part_b)
		if ba == null or bb == null:
			stale.append(wid)
			continue
		var pa: Vector3 = ba.get_part_world_xform(w.part_a).origin
		var pb: Vector3 = bb.get_part_world_xform(w.part_b).origin
		if pa.distance_to(pb) > max_wire_length:
			stale.append(wid)
			continue
		var energized: bool = _powered_parts.has(w.part_a) and _powered_parts.has(w.part_b)
		w.mesh.material_override = _mat_on if energized else _mat_off
		_orient_cylinder(w.mesh, pa, pb)

	for wid: int in stale:
		remove_wire(wid)

	if pending_part_id > 0:
		var bp: ContraptionBody = registry.get_body_for_part(pending_part_id)
		if bp != null:
			_preview_mesh.visible = true
			_orient_cylinder(_preview_mesh, bp.get_part_world_xform(pending_part_id).origin, preview_end_world)
		else:
			pending_part_id = -1
			_preview_mesh.visible = false
	else:
		_preview_mesh.visible = false


func add_wire(part_a: int, part_b: int) -> bool:
	if registry == null or part_a <= 0 or part_b <= 0 or part_a == part_b:
		return false
	if has_wire_between(part_a, part_b):
		return false
	var ba: ContraptionBody = registry.get_body_for_part(part_a)
	var bb: ContraptionBody = registry.get_body_for_part(part_b)
	if ba == null or bb == null:
		return false
	var pa: Vector3 = ba.get_part_world_xform(part_a).origin
	var pb: Vector3 = bb.get_part_world_xform(part_b).origin
	if pa.distance_to(pb) > max_wire_length:
		return false

	var wid: int = _next_wire_id
	_next_wire_id += 1
	var w: WireEdge = WireEdge.new()
	w.wire_id = wid
	w.part_a = part_a
	w.part_b = part_b
	w.mesh = _make_cylinder(_mat_off)
	add_child(w.mesh)
	_wires[wid] = w
	_append_adj(part_a, wid)
	_append_adj(part_b, wid)
	return true


func remove_wire(wire_id: int) -> void:
	if not _wires.has(wire_id):
		return
	var w: WireEdge = _wires[wire_id]
	_wires.erase(wire_id)
	_remove_adj(w.part_a, wire_id)
	_remove_adj(w.part_b, wire_id)
	if w.mesh != null and is_instance_valid(w.mesh):
		w.mesh.queue_free()


func remove_wires_for_part(part_id: int) -> int:
	if not _adj.has(part_id):
		return 0
	var list: PackedInt32Array = _adj[part_id].duplicate()
	for wid: int in list:
		remove_wire(wid)
	return list.size()


func has_wire_between(part_a: int, part_b: int) -> bool:
	if not _adj.has(part_a):
		return false
	var list: PackedInt32Array = _adj[part_a]
	for wid: int in list:
		if _wires.has(wid):
			var w: WireEdge = _wires[wid]
			if (w.part_a == part_a and w.part_b == part_b) or (w.part_a == part_b and w.part_b == part_a):
				return true
	return false


func get_neighbors(part_id: int) -> PackedInt32Array:
	var out: PackedInt32Array = PackedInt32Array()
	if not _adj.has(part_id):
		return out
	var list: PackedInt32Array = _adj[part_id]
	for wid: int in list:
		if _wires.has(wid):
			var w: WireEdge = _wires[wid]
			out.append(w.part_b if w.part_a == part_id else w.part_a)
	return out


func set_powered_parts(powered_map: Dictionary[int, bool]) -> void:
	_powered_parts = powered_map


func _append_adj(part_id: int, wire_id: int) -> void:
	if not _adj.has(part_id):
		_adj[part_id] = PackedInt32Array()
	var list: PackedInt32Array = _adj[part_id]
	list.append(wire_id)
	_adj[part_id] = list


func _remove_adj(part_id: int, wire_id: int) -> void:
	if not _adj.has(part_id):
		return
	var list: PackedInt32Array = _adj[part_id]
	var idx: int = list.find(wire_id)
	if idx >= 0:
		list.remove_at(idx)
		_adj[part_id] = list


func _orient_cylinder(node: MeshInstance3D, a: Vector3, b: Vector3) -> void:
	var diff: Vector3 = b - a
	var length: float = diff.length()
	if length < 0.02:
		node.visible = false
		return
	node.visible = true
	var dir: Vector3 = diff / length
	var up_ref: Vector3 = Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
	var right: Vector3 = up_ref.cross(dir).normalized()
	var fwd: Vector3 = dir.cross(right).normalized()
	node.global_transform = Transform3D(Basis(right, dir, fwd), (a + b) * 0.5)
	node.scale = Vector3(1.0, length, 1.0)


func _make_cylinder(mat: StandardMaterial3D) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	var cm: CylinderMesh = CylinderMesh.new()
	cm.top_radius = 0.026
	cm.bottom_radius = 0.026
	cm.height = 1.0
	mi.mesh = cm
	mi.material_override = mat
	return mi


func _make_wire_mat(col: Color) -> StandardMaterial3D:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = col
	return m