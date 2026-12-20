class_name FluidSystem
extends Node3D

# Fluidi "giocattolo": nei serbatoi e tubi girano SOLO numeri (FluidGraphMath.TankState).
# I FluidBlob Jolt esistono solo per versamenti/ribaltamenti, con cap max_blobs.

class PipeEdge extends RefCounted:
	var pipe_id: int = -1
	var part_a: int = -1
	var part_b: int = -1
	var mesh: MeshInstance3D = null


const REACTION_HZ: float = 8.0
const COOL_RADIUS_M: float = 0.95
const IGNITE_RADIUS_M: float = 0.95
const MERGE_DIST_M: float = 0.48
const MERGE_MAX_VOLUME_L: float = 4.0
const MERGE_MAX_SPEED: float = 0.30
const BUOYANCY_DIST_M: float = 0.65
const REENTRY_DELAY_SEC: float = 0.65
const BURN_DURATION_SEC: float = 4.0

@export var registry: WorldRegistry
@export var renderer: FluidRenderer
@export var max_blobs: int = 36
@export var max_pipe_length: float = 8.5
@export var flow_rate_l_per_s: float = 4.0
@export var pour_interval_sec: float = 0.38
@export var tilt_pour_dot: float = 0.42
@export var ambient_temp_c: float = 20.0

var tanks: Dictionary[int, FluidGraphMath.TankState] = {}
var pending_part_id: int = -1
var preview_end_world: Vector3 = Vector3.ZERO
var blobs: Array[FluidBlob] = []

var _pipes: Dictionary[int, PipeEdge] = {}
var _adj: Dictionary[int, PackedInt32Array] = {}
var _next_pipe_id: int = 1
var _next_blob_id: int = 1
var _pour_timers: Dictionary[int, float] = {}
var _react_accum: float = 0.0

var _mat_pipe_water: StandardMaterial3D = null
var _mat_pipe_oil: StandardMaterial3D = null
var _mat_pipe_off: StandardMaterial3D = null
var _mat_preview: StandardMaterial3D = null
var _preview_mesh: MeshInstance3D = null


func _ready() -> void:
	_mat_pipe_water = _make_pipe_mat(Color(0.30, 0.85, 0.98, 0.80))
	_mat_pipe_oil = _make_pipe_mat(Color(0.95, 0.66, 0.18, 0.85))
	_mat_pipe_off = _make_pipe_mat(Color(0.55, 0.58, 0.62, 0.55))
	_mat_preview = _make_pipe_mat(Color(1.0, 0.88, 0.24, 0.9))
	_preview_mesh = _make_cylinder(_mat_preview)
	_preview_mesh.visible = false
	add_child(_preview_mesh)
	if registry != null:
		_sync_tanks()


func _physics_process(delta: float) -> void:
	if registry == null:
		return
	_sync_tanks()
	_cleanup_pipes()
	_step_pipes(delta)
	_step_tilt_pour(delta)
	for b: FluidBlob in blobs:
		if is_instance_valid(b):
			b.age_sec += delta
	_prune_blobs()
	_react_accum += delta
	var step_dt: float = 1.0 / REACTION_HZ
	if _react_accum >= step_dt:
		_react_accum = minf(_react_accum - step_dt, step_dt)
		_step_blob_reactions(step_dt)
	_update_tank_visuals()


func _process(_delta: float) -> void:
	_update_pipe_visuals()
	_update_preview()
	if renderer != null:
		renderer.sync_blobs(blobs)


func pour_from_tank(part_id: int, amount_l: float = 1.5) -> bool:
	if registry == null or not tanks.has(part_id):
		return false
	var st: FluidGraphMath.TankState = tanks[part_id]
	if st.amount_l <= 0.05 or st.fluid == null or amount_l <= 0.0:
		return false
	var body: ContraptionBody = registry.get_body_for_part(part_id)
	if body == null:
		return false
	var p: PartUnit = body.get_part(part_id)
	if p == null or p.item_data == null:
		return false
	if blobs.size() >= max_blobs:
		_recycle_oldest_blob()
	if blobs.size() >= max_blobs:
		return false
	var pour: float = minf(amount_l, st.amount_l)
	st.amount_l = maxf(st.amount_l - pour, 0.0)
	var xf: Transform3D = body.get_part_world_xform(part_id)
	var up: Vector3 = xf.basis.y.normalized()
	var fwd: Vector3 = xf.basis.z.normalized()
	var spout: Vector3 = xf.origin + up * (p.item_data.size.y * 0.55 + 0.30) + fwd * 0.20
	var blob_id: int = _next_blob_id
	_next_blob_id += 1
	var blob: FluidBlob = FluidBlob.new()
	blob.name = "FluidBlob_%d" % blob_id
	add_child(blob)
	blob.setup(blob_id, st.fluid, pour, st.temp_c)
	blob.global_position = spout
	blob.linear_velocity = fwd * 1.3 + Vector3.UP * 0.5
	blobs.append(blob)
	return true


func add_pipe(part_a: int, part_b: int) -> bool:
	if registry == null or part_a <= 0 or part_b <= 0 or part_a == part_b:
		return false
	if not tanks.has(part_a) or not tanks.has(part_b):
		return false
	if has_pipe_between(part_a, part_b):
		return false
	var ba: ContraptionBody = registry.get_body_for_part(part_a)
	var bb: ContraptionBody = registry.get_body_for_part(part_b)
	if ba == null or bb == null:
		return false
	var pa: Vector3 = ba.get_part_world_xform(part_a).origin
	var pb: Vector3 = bb.get_part_world_xform(part_b).origin
	if pa.distance_to(pb) > max_pipe_length:
		return false
	var pipe_id: int = _next_pipe_id
	_next_pipe_id += 1
	var pipe: PipeEdge = PipeEdge.new()
	pipe.pipe_id = pipe_id
	pipe.part_a = part_a
	pipe.part_b = part_b
	pipe.mesh = _make_cylinder(_mat_pipe_off)
	add_child(pipe.mesh)
	_pipes[pipe_id] = pipe
	_append_adj(part_a, pipe_id)
	_append_adj(part_b, pipe_id)
	return true


func remove_pipe(pipe_id: int) -> void:
	if not _pipes.has(pipe_id):
		return
	var pipe: PipeEdge = _pipes[pipe_id]
	_pipes.erase(pipe_id)
	_remove_adj(pipe.part_a, pipe_id)
	_remove_adj(pipe.part_b, pipe_id)
	if pipe.mesh != null and is_instance_valid(pipe.mesh):
		pipe.mesh.queue_free()


func remove_pipes_for_part(part_id: int) -> int:
	if not _adj.has(part_id):
		return 0
	var list: PackedInt32Array = _adj[part_id].duplicate()
	for pipe_id: int in list:
		remove_pipe(pipe_id)
	return list.size()


func has_pipe_between(part_a: int, part_b: int) -> bool:
	if not _adj.has(part_a):
		return false
	var list: PackedInt32Array = _adj[part_a]
	for pipe_id: int in list:
		if _pipes.has(pipe_id):
			var pipe: PipeEdge = _pipes[pipe_id]
			if (pipe.part_a == part_a and pipe.part_b == part_b) or (pipe.part_a == part_b and pipe.part_b == part_a):
				return true
	return false


func _sync_tanks() -> void:
	if registry == null:
		return
	for body: ContraptionBody in registry.get_all_bodies():
		if not is_instance_valid(body):
			continue
		for p: PartUnit in body.get_all_parts():
			if p.item_data == null or p.item_data.part_role != ItemData.PartRole.FLUID_TANK:
				continue
			var st: FluidGraphMath.TankState = null
			if tanks.has(p.part_id):
				st = tanks[p.part_id]
			if st == null:
				st = FluidGraphMath.TankState.new()
				st.fluid = p.item_data.default_fluid
				st.capacity_l = maxf(p.item_data.tank_capacity_l, 0.1)
				st.amount_l = st.capacity_l
				st.temp_c = st.fluid.base_temp_c if st.fluid != null else ambient_temp_c
				tanks[p.part_id] = st
			st.world_y = body.get_part_world_xform(p.part_id).origin.y
	var stale: PackedInt32Array = PackedInt32Array()
	for pid: int in tanks.keys():
		if registry.get_body_for_part(pid) == null:
			stale.append(pid)
	for pid: int in stale:
		tanks.erase(pid)
		_pour_timers.erase(pid)
		remove_pipes_for_part(pid)
		if pending_part_id == pid:
			pending_part_id = -1


func _cleanup_pipes() -> void:
	var stale: PackedInt32Array = PackedInt32Array()
	for pipe_id: int in _pipes.keys():
		var pipe: PipeEdge = _pipes[pipe_id]
		var ba: ContraptionBody = registry.get_body_for_part(pipe.part_a)
		var bb: ContraptionBody = registry.get_body_for_part(pipe.part_b)
		if ba == null or bb == null or not tanks.has(pipe.part_a) or not tanks.has(pipe.part_b):
			stale.append(pipe_id)
			continue
		var pa: Vector3 = ba.get_part_world_xform(pipe.part_a).origin
		var pb: Vector3 = bb.get_part_world_xform(pipe.part_b).origin
		if pa.distance_to(pb) > max_pipe_length:
			stale.append(pipe_id)
	for pipe_id: int in stale:
		remove_pipe(pipe_id)


func _step_pipes(dt: float) -> void:
	for pipe_id: int in _pipes.keys():
		var pipe: PipeEdge = _pipes[pipe_id]
		if not tanks.has(pipe.part_a) or not tanks.has(pipe.part_b):
			continue
		var a: FluidGraphMath.TankState = tanks[pipe.part_a]
		var b: FluidGraphMath.TankState = tanks[pipe.part_b]
		FluidGraphMath.transfer_pair(a, b, flow_rate_l_per_s, dt)


func _step_tilt_pour(delta: float) -> void:
	for pid: int in tanks.keys():
		var st: FluidGraphMath.TankState = tanks[pid]
		if st.amount_l <= 0.05:
			_pour_timers[pid] = 0.0
			continue
		var body: ContraptionBody = registry.get_body_for_part(pid)
		if body == null:
			continue
		var xf: Transform3D = body.get_part_world_xform(pid)
		var up: Vector3 = xf.basis.y.normalized()
		if up.dot(Vector3.UP) < tilt_pour_dot:
			var t: float = _pour_timers.get(pid, 0.0) + delta
			if t >= pour_interval_sec:
				t = 0.0
				pour_from_tank(pid, 1.5)
			_pour_timers[pid] = t
		else:
			_pour_timers[pid] = 0.0


func _update_tank_visuals() -> void:
	if registry == null:
		return
	for pid: int in tanks.keys():
		var body: ContraptionBody = registry.get_body_for_part(pid)
		if body == null:
			continue
		var p: PartUnit = body.get_part(pid)
		if p == null:
			continue
		var st: FluidGraphMath.TankState = tanks[pid]
		var ratio: float = clampf(st.amount_l / maxf(st.capacity_l, 0.001), 0.0, 1.0)
		var col: Color = Color(0.6, 0.6, 0.6, 0.8)
		var txt: String = ""
		if st.fluid != null:
			col = st.fluid.color
			txt = "%s %.0f/%.0fL" % [st.fluid.display_name, st.amount_l, st.capacity_l]
		p.set_fluid_visual(col, ratio, txt)


func _step_blob_reactions(dt: float) -> void:
	var all_parts: Array[PartUnit] = _collect_all_parts()
	var snapshot: Array[FluidBlob] = blobs.duplicate()
	for b: FluidBlob in snapshot:
		if not is_instance_valid(b) or not blobs.has(b):
			continue
		_reaction_single_blob(b, all_parts, dt)
	var alive: Array[FluidBlob] = []
	for b: FluidBlob in blobs:
		if is_instance_valid(b):
			alive.append(b)
	for i: int in range(alive.size()):
		var a: FluidBlob = alive[i]
		if not is_instance_valid(a) or not blobs.has(a):
			continue
		for j: int in range(i + 1, alive.size()):
			var c: FluidBlob = alive[j]
			if not is_instance_valid(c) or not blobs.has(c):
				continue
			_pair_blobs(a, c)


func _reaction_single_blob(b: FluidBlob, all_parts: Array[PartUnit], dt: float) -> void:
	if b.fluid_def == null:
		return
	var fid: StringName = b.fluid_def.fluid_id
	var bpos: Vector3 = b.global_position
	b.temp_c += (ambient_temp_c - b.temp_c) * 0.05 * dt

	# Acqua: raffredda rapidamente pezzi caldi/in fiamme e spegne sotto 100C; evapora al punto di ebollizione.
	if fid == &"water":
		for p: PartUnit in all_parts:
			if not is_instance_valid(p) or p.item_data == null:
				continue
			if p.global_position.distance_to(bpos) > COOL_RADIUS_M:
				continue
			if not p.is_burning and p.temperature_c <= 50.0:
				continue
			var before: float = p.temperature_c
			var cool: float = (70.0 * b.fluid_def.cooling_power + 30.0) * dt
			p.temperature_c = clampf(p.temperature_c - cool, -40.0, 320.0)
			b.temp_c += minf((before - p.temperature_c) * 0.35, 30.0 * dt)
			if p.is_burning and p.temperature_c < 100.0:
				p.is_burning = false
			p.apply_state_visuals()
		if b.temp_c >= b.fluid_def.boil_temp_c:
			_remove_blob(b)
			return

	# Olio: prende fuoco vicino a HEAT_SOURCE o pezzi >= 140C, brucia per 4s e si consuma.
	if b.fluid_def.is_flammable:
		if not b.is_burning:
			for p: PartUnit in all_parts:
				if not is_instance_valid(p) or p.item_data == null:
					continue
				if p.global_position.distance_to(bpos) > IGNITE_RADIUS_M:
					continue
				if p.item_data.part_role == ItemData.PartRole.HEAT_SOURCE or p.temperature_c >= 140.0 or p.is_burning:
					b.is_burning = true
					b.burn_timer = BURN_DURATION_SEC
					break
		if b.is_burning:
			b.burn_timer -= dt
			for p: PartUnit in all_parts:
				if not is_instance_valid(p) or p.item_data == null:
					continue
				if p.global_position.distance_to(bpos) > IGNITE_RADIUS_M:
					continue
				p.temperature_c = clampf(p.temperature_c + 110.0 * dt, -40.0, 320.0)
				if not p.is_burning and p.item_data.ignition_temp_c >= 0.0 and p.temperature_c >= p.item_data.ignition_temp_c:
					p.is_burning = true
				p.apply_state_visuals()
			if b.burn_timer <= 0.0:
				_remove_blob(b)
				return

	# Rientro in un serbatoio dello stesso fluido non pieno.
	if b.age_sec > REENTRY_DELAY_SEC and b.volume_l > 0.05:
		for col: Node3D in b.get_colliding_bodies():
			if not (col is ContraptionBody):
				continue
			var cb: ContraptionBody = col as ContraptionBody
			var absorbed: bool = false
			for p: PartUnit in cb.get_all_parts():
				if p.item_data == null or p.item_data.part_role != ItemData.PartRole.FLUID_TANK:
					continue
				if not tanks.has(p.part_id):
					continue
				var st: FluidGraphMath.TankState = tanks[p.part_id]
				if st.fluid == null or st.fluid.fluid_id != fid:
					continue
				var space: float = st.capacity_l - st.amount_l
				if space <= 0.05:
					continue
				var absorb: float = minf(b.volume_l, space)
				var total: float = st.amount_l + absorb
				st.temp_c = (st.temp_c * st.amount_l + b.temp_c * absorb) / maxf(total, 0.001)
				st.amount_l = clampf(st.amount_l + absorb, 0.0, st.capacity_l)
				b.volume_l -= absorb
				if b.volume_l <= 0.05:
					_remove_blob(b)
					return
				b.get_radius()
				absorbed = true
				break
			if absorbed:
				break


func _pair_blobs(a: FluidBlob, c: FluidBlob) -> void:
	if a.fluid_def == null or c.fluid_def == null:
		return
	var dist: float = a.global_position.distance_to(c.global_position)
	# Spinta di galleggiamento semplice: fluido piu leggero sotto uno piu pesante viene spinto su.
	if dist < BUOYANCY_DIST_M:
		if a.fluid_def.density < c.fluid_def.density - 0.05 and a.global_position.y < c.global_position.y - 0.02:
			a.apply_central_force(Vector3.UP * 9.8 * a.mass * 0.55)
			a.sleeping = false
		elif c.fluid_def.density < a.fluid_def.density - 0.05 and c.global_position.y < a.global_position.y - 0.02:
			c.apply_central_force(Vector3.UP * 9.8 * c.mass * 0.55)
			c.sleeping = false
	# Fusione a riposo di globi identici.
	if a.fluid_def.fluid_id != c.fluid_def.fluid_id or a.is_burning != c.is_burning:
		return
	if dist >= MERGE_DIST_M:
		return
	if a.linear_velocity.length() >= MERGE_MAX_SPEED or c.linear_velocity.length() >= MERGE_MAX_SPEED:
		return
	var total: float = a.volume_l + c.volume_l
	if total > MERGE_MAX_VOLUME_L:
		return
	var vel: Vector3 = (a.linear_velocity * a.volume_l + c.linear_velocity * c.volume_l) / maxf(total, 0.001)
	a.temp_c = (a.temp_c * a.volume_l + c.temp_c * c.volume_l) / maxf(total, 0.001)
	a.volume_l = total
	a.linear_velocity = vel
	a.burn_timer = maxf(a.burn_timer, c.burn_timer)
	a.get_radius()
	_remove_blob(c)


func _collect_all_parts() -> Array[PartUnit]:
	var out: Array[PartUnit] = []
	if registry == null:
		return out
	for body: ContraptionBody in registry.get_all_bodies():
		if not is_instance_valid(body):
			continue
		for p: PartUnit in body.get_all_parts():
			out.append(p)
	return out


func _remove_blob(b: FluidBlob) -> void:
	blobs.erase(b)
	if is_instance_valid(b):
		b.queue_free()


func _recycle_oldest_blob() -> void:
	var oldest: FluidBlob = null
	var best_age: float = -1.0
	for b: FluidBlob in blobs:
		if is_instance_valid(b) and b.age_sec > best_age:
			best_age = b.age_sec
			oldest = b
	if oldest != null:
		_remove_blob(oldest)
	else:
		_prune_blobs()


func _prune_blobs() -> void:
	var keep: Array[FluidBlob] = []
	for b: FluidBlob in blobs:
		if is_instance_valid(b):
			keep.append(b)
	if keep.size() != blobs.size():
		blobs = keep


func _update_pipe_visuals() -> void:
	if registry == null:
		return
	for pipe_id: int in _pipes.keys():
		var pipe: PipeEdge = _pipes[pipe_id]
		var ba: ContraptionBody = registry.get_body_for_part(pipe.part_a)
		var bb: ContraptionBody = registry.get_body_for_part(pipe.part_b)
		if ba == null or bb == null or pipe.mesh == null or not is_instance_valid(pipe.mesh):
			continue
		var pa: Vector3 = ba.get_part_world_xform(pipe.part_a).origin
		var pb: Vector3 = bb.get_part_world_xform(pipe.part_b).origin
		_orient_cylinder(pipe.mesh, pa, pb)
		var mat: StandardMaterial3D = _mat_pipe_off
		var fluid: FluidDef = null
		if tanks.has(pipe.part_b):
			var sb: FluidGraphMath.TankState = tanks[pipe.part_b]
			if sb.amount_l > 0.05:
				fluid = sb.fluid
		if fluid == null and tanks.has(pipe.part_a):
			var sa: FluidGraphMath.TankState = tanks[pipe.part_a]
			if sa.amount_l > 0.05:
				fluid = sa.fluid
		if fluid != null:
			if fluid.fluid_id == &"water":
				mat = _mat_pipe_water
			elif fluid.fluid_id == &"oil":
				mat = _mat_pipe_oil
		pipe.mesh.material_override = mat


func _update_preview() -> void:
	if _preview_mesh == null or registry == null:
		return
	if pending_part_id > 0:
		var body: ContraptionBody = registry.get_body_for_part(pending_part_id)
		if body != null:
			_preview_mesh.visible = true
			_orient_cylinder(_preview_mesh, body.get_part_world_xform(pending_part_id).origin, preview_end_world)
		else:
			pending_part_id = -1
			_preview_mesh.visible = false
	else:
		_preview_mesh.visible = false


func _append_adj(part_id: int, pipe_id: int) -> void:
	if not _adj.has(part_id):
		_adj[part_id] = PackedInt32Array()
	var list: PackedInt32Array = _adj[part_id]
	list.append(pipe_id)
	_adj[part_id] = list


func _remove_adj(part_id: int, pipe_id: int) -> void:
	if not _adj.has(part_id):
		return
	var list: PackedInt32Array = _adj[part_id]
	var idx: int = list.find(pipe_id)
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
	cm.top_radius = 0.055
	cm.bottom_radius = 0.055
	cm.height = 1.0
	mi.mesh = cm
	mi.material_override = mat
	return mi


func _make_pipe_mat(col: Color) -> StandardMaterial3D:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = col
	return m
