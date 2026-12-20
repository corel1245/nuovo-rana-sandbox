class_name FluidGraphMath
extends RefCounted


class TankState extends RefCounted:
	var fluid: FluidDef = null
	var amount_l: float = 0.0
	var capacity_l: float = 12.0
	var temp_c: float = 20.0
	var world_y: float = 0.0


# Trasferisce fluido tra due serbatoi ugualizzando il carico idrostatico.
# Ritorna il volume spostato: positivo = da a verso b, negativo = da b verso a.
static func transfer_pair(a: TankState, b: TankState, flow_rate_l_per_s: float, dt: float) -> float:
	if a == null or b == null:
		return 0.0
	if a.capacity_l <= 0.0 or b.capacity_l <= 0.0:
		return 0.0
	if flow_rate_l_per_s <= 0.0 or dt <= 0.0:
		return 0.0
	# Niente miscele: se entrambi contengono fluidi diversi non passa nulla.
	if a.amount_l > 0.05 and b.amount_l > 0.05:
		if a.fluid == null or b.fluid == null or a.fluid.fluid_id != b.fluid.fluid_id:
			return 0.0
	a.amount_l = clampf(a.amount_l, 0.0, a.capacity_l)
	b.amount_l = clampf(b.amount_l, 0.0, b.capacity_l)

	var ratio_a: float = a.amount_l / a.capacity_l
	var ratio_b: float = b.amount_l / b.capacity_l
	var head_a: float = a.world_y + ratio_a * 0.8
	var head_b: float = b.world_y + ratio_b * 0.8
	var head_diff: float = head_a - head_b
	if absf(head_diff) < 1e-4:
		return 0.0

	var from_a: bool = head_diff > 0.0
	var src: TankState = a if from_a else b
	var dst: TankState = b if from_a else a
	if src.amount_l <= 0.0 or src.fluid == null:
		return 0.0
	var free_space: float = maxf(dst.capacity_l - dst.amount_l, 0.0)
	if free_space <= 0.0:
		return 0.0

	var drive: float = clampf(absf(head_diff) * 4.0, 0.15, 1.0)
	var desired: float = flow_rate_l_per_s * dt * drive
	var moved: float = minf(desired, minf(src.amount_l, free_space))
	if moved <= 0.0:
		return 0.0

	# Temperatura: media pesata sul volume; se il destinatario e vuoto eredita il fluido.
	if dst.amount_l <= 0.05:
		dst.fluid = src.fluid
		dst.temp_c = src.temp_c
	else:
		var total: float = dst.amount_l + moved
		dst.temp_c = (dst.temp_c * dst.amount_l + src.temp_c * moved) / total
	src.amount_l = maxf(src.amount_l - moved, 0.0)
	if src.amount_l <= 0.001:
		src.amount_l = 0.0
	dst.amount_l = clampf(dst.amount_l + moved, 0.0, dst.capacity_l)
	return moved if from_a else -moved
