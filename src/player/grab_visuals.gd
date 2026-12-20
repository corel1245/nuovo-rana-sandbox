class_name GrabVisuals
extends Node3D

@export_group("Aspetto Pinza")
@export var beam_color: Color = Color(0.28, 0.96, 0.72, 1.0)
@export var blocked_color: Color = Color(1.0, 0.52, 0.14, 1.0)
@export var glue_color: Color = Color(0.24, 0.94, 0.62, 1.0)
@export var nail_color: Color = Color(0.95, 0.72, 0.25, 1.0)
@export_range(0.0, 1.0, 0.01) var ghost_alpha: float = 0.28
@export var beam_radius: float = 0.024
@export var snap_dot_radius: float = 0.065

var grab_controller: GrabController = null
var player: PlayerController = null

var _beam: MeshInstance3D = null
var _link: MeshInstance3D = null
var _dot_a: MeshInstance3D = null
var _dot_b: MeshInstance3D = null
var _ghost: MeshInstance3D = null

var _beam_mat: StandardMaterial3D = null
var _snap_mat: StandardMaterial3D = null
var _ghost_mat: StandardMaterial3D = null


func setup(p_grab: GrabController, p_player: PlayerController) -> void:
	grab_controller = p_grab
	player = p_player
	_beam_mat = _unshaded_mat(beam_color, 1.0)
	_snap_mat = _unshaded_mat(glue_color, 1.0)
	_ghost_mat = _unshaded_mat(glue_color, ghost_alpha)

	_beam = _make_cylinder(beam_radius, _beam_mat)
	_link = _make_cylinder(beam_radius * 0.83, _snap_mat)
	_dot_a = _make_sphere(snap_dot_radius, _snap_mat)
	_dot_b = _make_sphere(snap_dot_radius, _snap_mat)
	_ghost = MeshInstance3D.new()
	_ghost.material_override = _ghost_mat
	add_child(_beam)
	add_child(_link)
	add_child(_dot_a)
	add_child(_dot_b)
	add_child(_ghost)
	_hide_all()


func _process(_delta: float) -> void:
	if grab_controller == null or player == null:
		return
	var held: ContraptionBody = grab_controller.held_body
	if held == null:
		_hide_all()
		return

	var start_pos: Vector3 = player.get_claw_muzzle_world()
	var end_pos: Vector3 = held.get_world_center_of_mass()
	_beam.visible = true
	_beam_mat.albedo_color = blocked_color if grab_controller.blocked_warning != "" else beam_color
	_orient_cylinder(_beam, start_pos, end_pos)

	var snap: SnapSolver.SnapCandidate = grab_controller.snap_candidate
	if snap.valid:
		var col: Color = nail_color if grab_controller.active_mode == GrabController.ToolMode.NAIL else glue_color
		_snap_mat.albedo_color = col
		_ghost_mat.albedo_color = Color(col.r, col.g, col.b, ghost_alpha)
		_dot_a.visible = true
		_dot_b.visible = true
		_link.visible = true
		_ghost.visible = true
		_dot_a.global_position = snap.point_held_world
		_dot_b.global_position = snap.point_target_world
		_orient_cylinder(_link, snap.point_held_world, snap.point_target_world)
		var held_part: PartUnit = held.get_part(snap.held_part_id)
		if held_part != null:
			_ghost.mesh = held_part.item_data.create_placeholder_mesh()
			_ghost.global_transform = snap.snapped_held_xform
	else:
		_dot_a.visible = false
		_dot_b.visible = false
		_link.visible = false
		_ghost.visible = false


func _hide_all() -> void:
	_beam.visible = false
	_link.visible = false
	_dot_a.visible = false
	_dot_b.visible = false
	_ghost.visible = false


func _orient_cylinder(node: MeshInstance3D, a: Vector3, b: Vector3) -> void:
	var diff: Vector3 = b - a
	var length: float = diff.length()
	if length < 0.01:
		node.visible = false
		return
	var dir: Vector3 = diff / length
	var up_ref: Vector3 = Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
	var right: Vector3 = up_ref.cross(dir).normalized()
	var fwd: Vector3 = dir.cross(right).normalized()
	node.global_transform = Transform3D(Basis(right, dir, fwd), (a + b) * 0.5)
	node.scale = Vector3(1.0, length, 1.0)


func _make_cylinder(rad: float, mat: StandardMaterial3D) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	var cm: CylinderMesh = CylinderMesh.new()
	cm.top_radius = rad
	cm.bottom_radius = rad
	cm.height = 1.0
	mi.mesh = cm
	mi.material_override = mat
	return mi


func _make_sphere(rad: float, mat: StandardMaterial3D) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	var sm: SphereMesh = SphereMesh.new()
	sm.radius = rad
	sm.height = rad * 2.0
	mi.mesh = sm
	mi.material_override = mat
	return mi


func _unshaded_mat(col: Color, alpha: float) -> StandardMaterial3D:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(col.r, col.g, col.b, alpha)
	if alpha < 0.99:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return m