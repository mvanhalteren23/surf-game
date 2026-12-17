class_name WaveMesh
extends MeshInstance3D

## Static GPU-displaced living ocean mesh (zero per-frame mesh rebuilds or CPU vertex loops).
## Combines 3 seamless water grids into a single ArrayMesh displaced in stylized_wave.gdshader:
##   0. Main breaking wave face + pitching lip (high resolution)
##   1. Shoreward ocean skirt + churning whitewater wash toward the golden beach
##   2. Wave backslope + offshore rolling groundswells toward the open ocean horizon

@export var wave_surface: WaveSurface
@export var follow_target: Node3D
@export var water_shader: Shader = preload("res://shaders/stylized_wave.gdshader")
@export var foam_lace_texture: Texture2D = preload("res://assets/textures/water/foam_lace.png")
@export var water_normal_texture: Texture2D = preload("res://assets/textures/water/water_normal.png")

@export_group("Static GPU Grid Resolution")
@export var face_z_segments: int = 112
@export var face_s_segments: int = 40
@export var skirt_z_segments: int = 44
@export var skirt_x_segments: int = 22
## Whitewash foam pile behind the curl (region 3).
@export var whitewash_z_segments: int = 48
@export var whitewash_v_segments: int = 16
@export var length_behind: float = 88.0
@export var length_ahead: float = 126.0

var _shader_mat: ShaderMaterial


func _ready() -> void:
	if wave_surface == null:
		wave_surface = get_parent().get_node_or_null("WaveSurface") as WaveSurface

	if OS.has_feature("web"):
		face_z_segments = mini(face_z_segments, 88)
		face_s_segments = mini(face_s_segments, 32)
		skirt_z_segments = mini(skirt_z_segments, 32)
		skirt_x_segments = mini(skirt_x_segments, 16)

	_shader_mat = ShaderMaterial.new()
	_shader_mat.shader = water_shader
	if foam_lace_texture != null:
		_shader_mat.set_shader_parameter(&"foam_lace_tex", foam_lace_texture)
	if water_normal_texture != null:
		_shader_mat.set_shader_parameter(&"water_normal_tex", water_normal_texture)
	material_override = _shader_mat

	# Build the static multi-zone ocean mesh ONCE; GPU vertex shader handles all motion & displacement
	mesh = _build_static_ocean_mesh()
	# Disable frustum culling because vertex shader displaces vertices dynamically around the surfer
	extra_cull_margin = 1000.0
	_sync_shader_uniforms()


func _process(_delta: float) -> void:
	if wave_surface == null or _shader_mat == null:
		return
	_sync_shader_uniforms()


func _sync_shader_uniforms() -> void:
	var center_z := (
		follow_target.global_position.z
		if follow_target != null
		else wave_surface.get_break_z()
	)
	_shader_mat.set_shader_parameter(&"u_center_z", center_z)
	_shader_mat.set_shader_parameter(&"u_length_behind", length_behind)
	_shader_mat.set_shader_parameter(&"u_length_ahead", length_ahead)

	# Interpolated wave time so the water matches the (physics-interpolated) surfer on 90/120 Hz screens.
	var t := wave_surface.get_render_time()
	_shader_mat.set_shader_parameter(&"u_time", t)
	_shader_mat.set_shader_parameter(&"u_wave_build", wave_surface.wave_build)
	_shader_mat.set_shader_parameter(&"u_break_z", wave_surface.get_break_z(t))
	_shader_mat.set_shader_parameter(&"u_base_height", wave_surface.base_height * wave_surface.set_size_multiplier)
	_shader_mat.set_shader_parameter(&"u_face_width", wave_surface.face_width)
	_shader_mat.set_shader_parameter(&"u_lip_throw_x", wave_surface.lip_throw_x)
	_shader_mat.set_shader_parameter(&"u_lip_drop_y", wave_surface.lip_drop_y)
	_shader_mat.set_shader_parameter(&"u_lip_curl_back", wave_surface.lip_curl_back)
	_shader_mat.set_shader_parameter(&"u_lip_hem_tuck", wave_surface.lip_hem_tuck)
	_shader_mat.set_shader_parameter(&"u_open_shoulder_len", wave_surface.open_shoulder_length)
	_shader_mat.set_shader_parameter(&"u_closeout_len", wave_surface.closeout_length)
	_shader_mat.set_shader_parameter(&"u_section_variation", wave_surface.section_variation)
	_shader_mat.set_shader_parameter(&"u_wave_complexity", wave_surface.wave_complexity)
	_shader_mat.set_shader_parameter(&"u_chop_amp", wave_surface.chop_amplitude)
	_shader_mat.set_shader_parameter(&"u_backwash_amp", wave_surface.backwash_amplitude)
	_shader_mat.set_shader_parameter(&"u_wind_strength", wave_surface.wind_strength)
	_shader_mat.set_shader_parameter(&"u_ww_len", wave_surface.whitewash_length_m)
	_shader_mat.set_shader_parameter(&"u_ww_height", wave_surface.whitewash_height * wave_surface.set_size_multiplier)
	_shader_mat.set_shader_parameter(&"u_ww_reach", wave_surface.whitewash_reach_m)
	_shader_mat.set_shader_parameter(&"u_phases", Vector4(
		wave_surface._phase_a,
		wave_surface._phase_b,
		wave_surface._phase_c,
		wave_surface._phase_d
	))


func apply_spot_palette(spot: SurfSpotConfig) -> void:
	if _shader_mat == null or spot == null:
		return
	_shader_mat.set_shader_parameter("deep_trough_color", spot.deep_trough_color)
	_shader_mat.set_shader_parameter("mid_face_color", spot.mid_face_color)
	_shader_mat.set_shader_parameter("hollow_slab_color", spot.hollow_slab_color)
	_shader_mat.set_shader_parameter("offshore_deep_color", spot.offshore_deep_color)
	_shader_mat.set_shader_parameter("sss_turquoise", spot.sss_turquoise)
	_shader_mat.set_shader_parameter("golden_glint_color", spot.golden_glint_color)


func _build_static_ocean_mesh() -> ArrayMesh:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var uv2s := PackedVector2Array()
	var indices := PackedInt32Array()

	# Grid 0: Main breaking wave face & pitching lip (region = 0.0)
	_append_grid(verts, normals, uvs, uv2s, indices, face_z_segments, face_s_segments, 0.0)
	# Grid 1: Shoreward ocean skirt extending toward the beach (region = 1.0)
	_append_grid(verts, normals, uvs, uv2s, indices, skirt_z_segments, skirt_x_segments, 1.0)
	# Grid 2: Wave backslope & offshore rolling swells (region = 2.0)
	_append_grid(verts, normals, uvs, uv2s, indices, skirt_z_segments, skirt_x_segments, 2.0)
	# Grid 3: Whitewash rolling behind the curl (region = 3.0)
	_append_grid(verts, normals, uvs, uv2s, indices, whitewash_z_segments, whitewash_v_segments, 3.0)

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_TEX_UV2] = uv2s
	arrays[Mesh.ARRAY_INDEX] = indices

	var arr_mesh := ArrayMesh.new()
	arr_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	# Wide custom AABB so Godot never frustum-culls the GPU-displaced ocean
	arr_mesh.custom_aabb = AABB(Vector3(-400.0, -20.0, -5000.0), Vector3(800.0, 80.0, 20000.0))
	return arr_mesh


func _append_grid(
	verts: PackedVector3Array,
	normals: PackedVector3Array,
	uvs: PackedVector2Array,
	uv2s: PackedVector2Array,
	indices: PackedInt32Array,
	z_segs: int,
	v_segs: int,
	region_id: float
) -> void:
	var base_v := verts.size()
	var stride := v_segs + 1
	for iz in range(z_segs + 1):
		var u := float(iz) / float(z_segs)
		for iv in range(v_segs + 1):
			var raw_v := float(iv) / float(v_segs)
			# Cluster extra rings along the steep upper wall and curling barrel lip for smooth tube framing
			var v := (1.0 - pow(1.0 - raw_v, 1.32)) if region_id < 0.5 else raw_v
			verts.append(Vector3(0.0, 0.0, 0.0))
			normals.append(Vector3.UP)
			uvs.append(Vector2(u, v))
			uv2s.append(Vector2(region_id, 0.0))

	for iz in range(z_segs):
		for iv in range(v_segs):
			var a := base_v + iz * stride + iv
			var b := base_v + (iz + 1) * stride + iv
			var c := base_v + (iz + 1) * stride + (iv + 1)
			var d := base_v + iz * stride + (iv + 1)
			indices.append(a)
			indices.append(b)
			indices.append(c)
			indices.append(a)
			indices.append(c)
			indices.append(d)
