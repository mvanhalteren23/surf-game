class_name CoastalBackdrop
extends Node3D

## Stylized 3D shoreward coastline: golden sandy beach, coastal headlands, distant mountain ridge,
## and single-draw-call instanced tropical palms (MultiMeshInstance3D).
## Gently follows surfer Z with subtle parallax so the beach never runs out during long rides.

@export var follow_target: Node3D
@export var shore_distance_x: float = 162.0
@export var parallax_factor: float = 0.85

var _anchor_z: float = 0.0
var _beach_mat: StandardMaterial3D
var _headland_mat: StandardMaterial3D
var _palm_crown_mat: StandardMaterial3D


func _ready() -> void:
	_build_golden_beach()
	_build_coastal_headlands()
	_build_instanced_palms()


func apply_spot_theme(spot: SurfSpotConfig) -> void:
	if spot == null:
		return
	if _beach_mat != null:
		_beach_mat.albedo_color = spot.beach_color
	if _headland_mat != null:
		_headland_mat.albedo_color = spot.headland_color
	if _palm_crown_mat != null:
		_palm_crown_mat.albedo_color = spot.palm_crown_color


func _process(_delta: float) -> void:
	if follow_target == null:
		return
	# Parallax tracking keeps the coastline organically paced alongside the offshore break
	var target_z := follow_target.global_position.z * parallax_factor
	_anchor_z = lerpf(_anchor_z, target_z, 0.08)
	global_position.z = _anchor_z


func _build_golden_beach() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var z_segs := 48
	var x_segs := 8
	var z_half := 340.0
	var width_x := 68.0

	var pts: Array[Array] = []
	for iz in range(z_segs + 1):
		var zf := float(iz) / float(z_segs)
		var z := lerpf(-z_half, z_half, zf)
		var cove_curve := sin(z * 0.011) * 18.0 + cos(z * 0.023) * 7.0
		var row: Array[Vector3] = []
		for ix in range(x_segs + 1):
			var xf := float(ix) / float(x_segs)
			var x := shore_distance_x + cove_curve + xf * width_x
			var y := lerpf(-0.45, 5.2, pow(xf, 1.35)) + sin(z * 0.04 + xf * 4.0) * 0.35 * xf
			row.append(Vector3(x, y, z))
		pts.append(row)

	for iz in range(z_segs):
		for ix in range(x_segs):
			var a: Vector3 = pts[iz][ix]
			var b: Vector3 = pts[iz + 1][ix]
			var c: Vector3 = pts[iz + 1][ix + 1]
			var d: Vector3 = pts[iz][ix + 1]
			st.add_vertex(a)
			st.add_vertex(c)
			st.add_vertex(b)
			st.add_vertex(a)
			st.add_vertex(d)
			st.add_vertex(c)

	st.generate_normals()
	var beach := MeshInstance3D.new()
	beach.name = "GoldenBeach"
	beach.mesh = st.commit()
	_beach_mat = StandardMaterial3D.new()
	_beach_mat.albedo_color = Color(0.84, 0.72, 0.52)
	_beach_mat.roughness = 0.88
	beach.material_override = _beach_mat
	add_child(beach)


func _build_coastal_headlands() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var z_segs := 56
	var x_segs := 10
	var z_half := 420.0
	var start_x := shore_distance_x + 48.0
	var depth_x := 135.0

	var pts: Array[Array] = []
	for iz in range(z_segs + 1):
		var zf := float(iz) / float(z_segs)
		var z := lerpf(-z_half, z_half, zf)
		var row: Array[Vector3] = []
		for ix in range(x_segs + 1):
			var xf := float(ix) / float(x_segs)
			var x := start_x + xf * depth_x
			var ridge_env := sin(xf * PI)
			var peak := (
				22.0 * absf(sin(z * 0.0085 + 0.6))
				+ 14.0 * absf(cos(z * 0.019 - 0.3))
				+ 7.0 * sin(z * 0.043 + xf * 3.0)
			)
			var y := lerpf(2.8, 3.0 + peak, ridge_env) + xf * 12.0
			row.append(Vector3(x, y, z))
		pts.append(row)

	for iz in range(z_segs):
		for ix in range(x_segs):
			var a: Vector3 = pts[iz][ix]
			var b: Vector3 = pts[iz + 1][ix]
			var c: Vector3 = pts[iz + 1][ix + 1]
			var d: Vector3 = pts[iz][ix + 1]
			st.add_vertex(a)
			st.add_vertex(c)
			st.add_vertex(b)
			st.add_vertex(a)
			st.add_vertex(d)
			st.add_vertex(c)

	st.generate_normals()
	var ridge := MeshInstance3D.new()
	ridge.name = "CoastalHeadlands"
	ridge.mesh = st.commit()
	_headland_mat = StandardMaterial3D.new()
	_headland_mat.albedo_color = Color(0.18, 0.32, 0.20)
	_headland_mat.roughness = 0.94
	ridge.material_override = _headland_mat
	add_child(ridge)


func _build_instanced_palms() -> void:
	# 1 draw call for all palm trunks + 1 draw call for all frond crowns via MultiMeshInstance3D
	var palm_count := 46
	var trunk_mesh := CylinderMesh.new()
	trunk_mesh.top_radius = 0.22
	trunk_mesh.bottom_radius = 0.44
	trunk_mesh.height = 10.5
	trunk_mesh.radial_segments = 6

	var trunk_mat := StandardMaterial3D.new()
	trunk_mat.albedo_color = Color(0.36, 0.26, 0.18)
	trunk_mat.roughness = 0.92
	trunk_mesh.material = trunk_mat

	var crown_mesh := SphereMesh.new()
	crown_mesh.radius = 3.2
	crown_mesh.height = 2.6
	crown_mesh.radial_segments = 8
	crown_mesh.rings = 4
	_palm_crown_mat = StandardMaterial3D.new()
	_palm_crown_mat.albedo_color = Color(0.16, 0.38, 0.16)
	_palm_crown_mat.roughness = 0.85
	crown_mesh.material = _palm_crown_mat

	var trunk_mm := MultiMesh.new()
	trunk_mm.transform_format = MultiMesh.TRANSFORM_3D
	trunk_mm.mesh = trunk_mesh
	trunk_mm.instance_count = palm_count

	var crown_mm := MultiMesh.new()
	crown_mm.transform_format = MultiMesh.TRANSFORM_3D
	crown_mm.mesh = crown_mesh
	crown_mm.instance_count = palm_count

	var rng := RandomNumberGenerator.new()
	rng.seed = 90421

	for i in range(palm_count):
		var z := lerpf(-280.0, 280.0, float(i) / float(palm_count - 1)) + rng.randf_range(-4.0, 4.0)
		var cove_curve := sin(z * 0.011) * 18.0 + cos(z * 0.023) * 7.0
		var x := shore_distance_x + cove_curve + rng.randf_range(26.0, 56.0)
		var h_scale := rng.randf_range(0.85, 1.35)
		var lean_z := rng.randf_range(-0.18, 0.18)
		var lean_x := rng.randf_range(-0.24, -0.05) # lean seaward toward the ocean
		var base_y := 2.4

		var t_basis := Basis().rotated(Vector3.FORWARD, lean_x).rotated(Vector3.RIGHT, lean_z).scaled(Vector3(1.0, h_scale, 1.0))
		var trunk_pos := Vector3(x, base_y + 5.0 * h_scale, z)
		trunk_mm.set_instance_transform(i, Transform3D(t_basis, trunk_pos))

		var crown_pos := trunk_pos + t_basis.y * 5.2
		var c_basis := Basis().scaled(Vector3(rng.randf_range(0.9, 1.25), 0.72, rng.randf_range(0.9, 1.25)))
		crown_mm.set_instance_transform(i, Transform3D(c_basis, crown_pos))

	var trunk_inst := MultiMeshInstance3D.new()
	trunk_inst.name = "PalmTrunks"
	trunk_inst.multimesh = trunk_mm
	add_child(trunk_inst)

	var crown_inst := MultiMeshInstance3D.new()
	crown_inst.name = "PalmCrowns"
	crown_inst.multimesh = crown_mm
	add_child(crown_inst)
