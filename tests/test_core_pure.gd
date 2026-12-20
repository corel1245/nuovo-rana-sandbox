extends SceneTree

var _failures: int = 0


func _initialize() -> void:
	_test_assembly_graph_merge_and_split()
	_test_assembly_graph_failures()
	_test_snap_solver_magnetic()
	_test_snap_solver_free_surface()
	if _failures == 0:
		print("[PASS] Tutti i test puri superati.")
		quit(0)
	else:
		push_error("[FAIL] %d asserzioni fallite." % _failures)
		quit(1)


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_failures += 1
		push_error("ASSERT FAIL: " + msg)


func _make_bond_def(id: StringName, max_imp: float, melt_c: float) -> BondDef:
	var b: BondDef = BondDef.new()
	b.bond_id = id
	b.max_linear_impulse = max_imp
	b.melt_temp_c = melt_c
	return b


func _test_assembly_graph_merge_and_split() -> void:
	var glue: BondDef = _make_bond_def(&"glue", 200.0, 85.0)
	var g1: AssemblyGraph = AssemblyGraph.new()
	var g2: AssemblyGraph = AssemblyGraph.new()
	g1.add_part(1)
	g1.add_part(2)
	g1.add_bond(10, 1, 2, glue)
	g2.add_part(3)
	g2.add_part(4)
	g2.add_bond(11, 3, 4, glue)

	_check(g1.merge_from(g2, 12, 2, 3, glue), "merge_from deve riuscire")
	_check(g1.part_count() == 4, "merge deve avere 4 parti")
	_check(g1.bond_count() == 3, "merge deve avere 3 legami")
	_check(g2.part_count() == 0, "g2 deve risultare svuotato")
	_check(g1.validate_integrity().is_empty(), "integrita post-merge pulita")

	g1.remove_bond(12)
	var islands: Array[PackedInt32Array] = g1.compute_islands()
	_check(islands.size() == 2, "dopo rottura ponte devono esserci 2 isole")

	var detached: AssemblyGraph = g1.extract_subgraph(islands[1])
	_check(g1.part_count() == 2 and detached.part_count() == 2, "split 2+2 parti")
	_check(g1.bond_count() == 1 and detached.bond_count() == 1, "split 1+1 legami")
	_check(g1.validate_integrity().is_empty(), "integrita isola A pulita")
	_check(detached.validate_integrity().is_empty(), "integrita isola B pulita")


func _test_assembly_graph_failures() -> void:
	var glue: BondDef = _make_bond_def(&"glue", 150.0, 80.0)
	var nail: BondDef = _make_bond_def(&"nail", 500.0, -1.0)
	var g: AssemblyGraph = AssemblyGraph.new()
	g.add_part(1)
	g.add_part(2)
	g.add_part(3)
	g.add_bond(100, 1, 2, glue)
	g.add_bond(101, 2, 3, nail)

	var temps: Dictionary[int, float] = {1: 25.0, 2: 95.0, 3: 300.0}
	var melted: PackedInt32Array = g.collect_failed_bonds_for_temp(temps)
	_check(melted.size() == 1 and melted[0] == 100, "solo la colla deve fondere a 95C")

	var impulses: Dictionary[int, float] = {100: 120.0, 101: 600.0}
	var broken: PackedInt32Array = g.collect_failed_bonds_for_impulse(impulses)
	_check(broken.size() == 1 and broken[0] == 101, "solo il legame oltre soglia si rompe")


func _test_snap_solver_magnetic() -> void:
	var target_xf: Transform3D = Transform3D(Basis.IDENTITY, Vector3.ZERO)
	var held_rot: Basis = Basis(Vector3.UP, deg_to_rad(20.0))
	var held_xf: Transform3D = Transform3D(held_rot, Vector3(1.25, 0.05, 0.0))
	var c: SnapSolver.SnapCandidate = SnapSolver.solve_part_pair(
		2, held_xf, ItemData.ShapeKind.BOX, Vector3.ONE,
		99, 1, target_xf, ItemData.ShapeKind.BOX, Vector3.ONE,
		0.8, true, false
	)
	_check(c.valid, "snap magnetico deve essere valido")
	_check(c.snapped_held_xform.origin.distance_to(Vector3(1.0, 0.0, 0.0)) < 0.01, "cubo deve appoggiare a filo x=1.0")
	_check(c.normal_held_world.dot(-c.normal_target_world) > 0.999, "normali devono essere opposte")

	var too_far: SnapSolver.SnapCandidate = SnapSolver.solve_part_pair(
		2, Transform3D(Basis.IDENTITY, Vector3(3.0, 0.0, 0.0)), ItemData.ShapeKind.BOX, Vector3.ONE,
		99, 1, target_xf, ItemData.ShapeKind.BOX, Vector3.ONE,
		0.5, true, false
	)
	_check(not too_far.valid, "snap oltre max_dist deve fallire")


func _test_snap_solver_free_surface() -> void:
	var target_xf: Transform3D = Transform3D(Basis.IDENTITY, Vector3.ZERO)
	var plank_xf: Transform3D = Transform3D(Basis.IDENTITY, Vector3(1.2, 0.0, 0.8))
	var c: SnapSolver.SnapCandidate = SnapSolver.solve_part_pair(
		2, plank_xf, ItemData.ShapeKind.BOX, Vector3(1.0, 0.25, 2.0),
		99, 1, target_xf, ItemData.ShapeKind.BOX, Vector3.ONE,
		0.6, true, true
	)
	_check(c.valid, "snap libero deve essere valido")
	_check(absf(c.snapped_held_xform.origin.x - 1.0) < 0.01, "tavola deve toccare faccia x=0.5 col proprio lato -0.5")
