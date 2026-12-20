class_name SnapSolver
extends RefCounted

class SurfaceSample extends RefCounted:
	var point: Vector3 = Vector3.ZERO
	var normal: Vector3 = Vector3.UP

	func _init(p_point: Vector3, p_normal: Vector3) -> void:
		point = p_point
		normal = p_normal


class SnapCandidate extends RefCounted:
	var valid: bool = false
	var held_part_id: int = -1
	var target_body_id: int = -1
	var target_part_id: int = -1
	var point_held_world: Vector3 = Vector3.ZERO
	var point_target_world: Vector3 = Vector3.ZERO
	var normal_held_world: Vector3 = Vector3.UP
	var normal_target_world: Vector3 = Vector3.UP
	var snapped_held_xform: Transform3D = Transform3D.IDENTITY
	var distance: float = INF


static func get_face_normals_local() -> PackedVector3Array:
	return PackedVector3Array([
		Vector3.RIGHT,
		Vector3.LEFT,
		Vector3.UP,
		Vector3.DOWN,
		Vector3.BACK,
		Vector3.FORWARD,
	])


static func get_box_face_centers_local(size: Vector3) -> PackedVector3Array:
	var h: Vector3 = size * 0.5
	return PackedVector3Array([
		Vector3(h.x, 0.0, 0.0),
		Vector3(-h.x, 0.0, 0.0),
		Vector3(0.0, h.y, 0.0),
		Vector3(0.0, -h.y, 0.0),
		Vector3(0.0, 0.0, h.z),
		Vector3(0.0, 0.0, -h.z),
	])


static func closest_surface_sample_local(p: Vector3, shape_kind: ItemData.ShapeKind, size: Vector3) -> SurfaceSample:
	if shape_kind == ItemData.ShapeKind.SPHERE:
		var r: float = size.x * 0.5
		var n: Vector3 = p.normalized() if p.length_squared() > 1e-8 else Vector3.UP
		return SurfaceSample.new(n * r, n)

	var h: Vector3 = size * 0.5
	var clamped: Vector3 = Vector3(
		clampf(p.x, -h.x, h.x),
		clampf(p.y, -h.y, h.y),
		clampf(p.z, -h.z, h.z)
	)
	var delta: Vector3 = p - clamped
	if delta.length_squared() > 1e-8:
		var ax: float = absf(delta.x)
		var ay: float = absf(delta.y)
		var az: float = absf(delta.z)
		if ax >= ay and ax >= az:
			return SurfaceSample.new(clamped, Vector3(signf(delta.x), 0.0, 0.0))
		if ay >= ax and ay >= az:
			return SurfaceSample.new(clamped, Vector3(0.0, signf(delta.y), 0.0))
		return SurfaceSample.new(clamped, Vector3(0.0, 0.0, signf(delta.z)))

	# Punto interno: proietta sulla faccia piu vicina.
	var dx: float = h.x - absf(p.x)
	var dy: float = h.y - absf(p.y)
	var dz: float = h.z - absf(p.z)
	if dx <= dy and dx <= dz:
		var sx: float = 1.0 if p.x >= 0.0 else -1.0
		return SurfaceSample.new(Vector3(sx * h.x, p.y, p.z), Vector3(sx, 0.0, 0.0))
	if dy <= dx and dy <= dz:
		var sy: float = 1.0 if p.y >= 0.0 else -1.0
		return SurfaceSample.new(Vector3(p.x, sy * h.y, p.z), Vector3(0.0, sy, 0.0))
	var sz: float = 1.0 if p.z >= 0.0 else -1.0
	return SurfaceSample.new(Vector3(p.x, p.y, sz * h.z), Vector3(0.0, 0.0, sz))


static func align_direction_quaternion(from_dir: Vector3, to_dir: Vector3) -> Quaternion:
	var a: Vector3 = from_dir.normalized()
	var b: Vector3 = to_dir.normalized()
	var dot_val: float = clampf(a.dot(b), -1.0, 1.0)
	if dot_val > 0.9999:
		return Quaternion.IDENTITY
	if dot_val < -0.9999:
		var fallback: Vector3 = Vector3.UP if absf(a.dot(Vector3.UP)) < 0.9 else Vector3.RIGHT
		var axis: Vector3 = a.cross(fallback).normalized()
		return Quaternion(axis, PI)
	var rot_axis: Vector3 = a.cross(b).normalized()
	var angle: float = acos(dot_val)
	return Quaternion(rot_axis, angle)


static func solve_part_pair(
	held_part_id: int,
	held_xform: Transform3D,
	held_shape: ItemData.ShapeKind,
	held_size: Vector3,
	target_body_id: int,
	target_part_id: int,
	target_xform: Transform3D,
	target_shape: ItemData.ShapeKind,
	target_size: Vector3,
	max_dist: float,
	auto_orient: bool,
	free_surface: bool
) -> SnapCandidate:
	if free_surface:
		return _solve_free_surface(
			held_part_id, held_xform, held_shape, held_size,
			target_body_id, target_part_id, target_xform, target_shape, target_size,
			max_dist, auto_orient
		)
	return _solve_magnetic_faces(
		held_part_id, held_xform, held_size,
		target_body_id, target_part_id, target_xform, target_size,
		max_dist, auto_orient
	)


static func _solve_magnetic_faces(
	held_part_id: int,
	held_xform: Transform3D,
	held_size: Vector3,
	target_body_id: int,
	target_part_id: int,
	target_xform: Transform3D,
	target_size: Vector3,
	max_dist: float,
	auto_orient: bool
) -> SnapCandidate:
	var best: SnapCandidate = SnapCandidate.new()
	var normals: PackedVector3Array = get_face_normals_local()
	var held_centers: PackedVector3Array = get_box_face_centers_local(held_size)
	var target_centers: PackedVector3Array = get_box_face_centers_local(target_size)
	var held_basis: Basis = held_xform.basis.orthonormalized()
	var target_basis: Basis = target_xform.basis.orthonormalized()

	var best_local_held_p: Vector3 = Vector3.ZERO
	var best_local_held_n: Vector3 = Vector3.UP

	for hi: int in range(held_centers.size()):
		var hp_w: Vector3 = held_xform * held_centers[hi]
		var hn_w: Vector3 = (held_basis * normals[hi]).normalized()
		for ti: int in range(target_centers.size()):
			var tp_w: Vector3 = target_xform * target_centers[ti]
			var tn_w: Vector3 = (target_basis * normals[ti]).normalized()
			var d: float = hp_w.distance_to(tp_w)
			if d <= max_dist and d < best.distance:
				best.valid = true
				best.distance = d
				best.held_part_id = held_part_id
				best.target_body_id = target_body_id
				best.target_part_id = target_part_id
				best.point_held_world = hp_w
				best.point_target_world = tp_w
				best.normal_held_world = hn_w
				best.normal_target_world = tn_w
				best_local_held_p = held_centers[hi]
				best_local_held_n = normals[hi]

	if not best.valid:
		return best

	var snapped_basis: Basis = held_basis
	if auto_orient:
		var q_align: Quaternion = align_direction_quaternion(best.normal_held_world, -best.normal_target_world)
		snapped_basis = (Basis(q_align) * held_basis).orthonormalized()
	var rotated_offset: Vector3 = snapped_basis * best_local_held_p
	best.snapped_held_xform = Transform3D(snapped_basis, best.point_target_world - rotated_offset)
	best.normal_held_world = (snapped_basis * best_local_held_n).normalized()
	return best


static func _solve_free_surface(
	held_part_id: int,
	held_xform: Transform3D,
	held_shape: ItemData.ShapeKind,
	held_size: Vector3,
	target_body_id: int,
	target_part_id: int,
	target_xform: Transform3D,
	target_shape: ItemData.ShapeKind,
	target_size: Vector3,
	max_dist: float,
	auto_orient: bool
) -> SnapCandidate:
	var best: SnapCandidate = SnapCandidate.new()
	var target_inv: Transform3D = target_xform.affine_inverse()
	var held_inv: Transform3D = held_xform.affine_inverse()
	var held_basis: Basis = held_xform.basis.orthonormalized()
	var target_basis: Basis = target_xform.basis.orthonormalized()

	var t_sample: SurfaceSample = closest_surface_sample_local(target_inv * held_xform.origin, target_shape, target_size)
	var tp_w: Vector3 = target_xform * t_sample.point
	var h_sample: SurfaceSample = closest_surface_sample_local(held_inv * tp_w, held_shape, held_size)
	var hp_w: Vector3 = held_xform * h_sample.point
	# Secondo passo per raffinare il punto sulla superficie bersaglio.
	t_sample = closest_surface_sample_local(target_inv * hp_w, target_shape, target_size)
	tp_w = target_xform * t_sample.point

	var d: float = hp_w.distance_to(tp_w)
	if d > max_dist:
		return best

	var hn_w: Vector3 = (held_basis * h_sample.normal).normalized()
	var tn_w: Vector3 = (target_basis * t_sample.normal).normalized()
	var snapped_basis: Basis = held_basis
	if auto_orient:
		var q_align: Quaternion = align_direction_quaternion(hn_w, -tn_w)
		snapped_basis = (Basis(q_align) * held_basis).orthonormalized()

	best.valid = true
	best.held_part_id = held_part_id
	best.target_body_id = target_body_id
	best.target_part_id = target_part_id
	best.point_held_world = hp_w
	best.point_target_world = tp_w
	best.normal_held_world = (snapped_basis * h_sample.normal).normalized()
	best.normal_target_world = tn_w
	best.distance = d
	best.snapped_held_xform = Transform3D(snapped_basis, tp_w - (snapped_basis * h_sample.point))
	return best