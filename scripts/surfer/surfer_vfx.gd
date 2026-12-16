class_name SurferVFX
extends Node3D

## Manages rail spray, splash bursts, compressed-mist Tube Spit Boost, carve wake ribbon,
## and optional training beacons for the surfer.

const MAX_WAKE_PTS: int = 36

var _spray_particles: CPUParticles3D
var _burst_particles: CPUParticles3D
var _spit_particles: CPUParticles3D
var _takeoff_beacon: MeshInstance3D
var _lip_beacon: MeshInstance3D
var _wake_mesh_instance: MeshInstance3D
var _wake_mesh: ImmediateMesh
var _wake_pos: PackedVector3Array = PackedVector3Array()
var _wake_right: PackedVector3Array = PackedVector3Array()
var _wake_life: PackedFloat32Array = PackedFloat32Array()
var _wake_count: int = 0


func setup() -> void:
	_wake_pos.resize(MAX_WAKE_PTS)
	_wake_right.resize(MAX_WAKE_PTS)
	_wake_life.resize(MAX_WAKE_PTS)
	_wake_count = 0
	_build_spray_particles()
	_build_beacons()
	_build_wake_ribbon()


func clear_wake() -> void:
	_wake_count = 0
	if _wake_mesh != null:
		_wake_mesh.clear_surfaces()


func emit_burst(count: int) -> void:
	if _burst_particles == null:
		return
	_burst_particles.amount = maxi(count, 8)
	_burst_particles.restart()
	_burst_particles.emitting = true


func emit_barrel_spit(intensity: float = 1.0) -> void:
	if _spit_particles == null:
		return
	_spit_particles.amount = clampi(int(roundf(42.0 * intensity)), 24, 72)
	_spit_particles.initial_velocity_min = 14.0 * intensity
	_spit_particles.initial_velocity_max = 26.0 * intensity
	_spit_particles.restart()
	_spit_particles.emitting = true


func update_fx(
	delta: float,
	surfer_pos: Vector3,
	surfer_basis: Basis,
	state_id: int,
	speed_z: float,
	s_vel: float,
	is_fin_drifting: bool,
	wave_surface: WaveSurface,
	wave_z: float,
	min_air_speed_z: float,
	show_training_guides: bool,
	wave_s: float = 0.0
) -> void:
	_update_spray(state_id, speed_z, s_vel, is_fin_drifting)
	_update_wake_ribbon(delta, surfer_pos, surfer_basis, state_id, s_vel, is_fin_drifting, wave_surface, wave_z, wave_s)
	_update_beacons(wave_surface, state_id, wave_z, speed_z, min_air_speed_z, show_training_guides)


func _update_spray(state_id: int, speed_z: float, s_vel: float, is_fin_drifting: bool) -> void:
	if _spray_particles == null:
		return
	var active := (state_id == 3 or state_id == 4) and speed_z > 6.5
	_spray_particles.emitting = active
	if active:
		var drift_boost := 1.45 if is_fin_drifting else 1.0
		var carve_power := clampf((absf(s_vel) * 1.4 + (speed_z - 6.5) / 14.0) * drift_boost, 0.25, 2.0)
		_spray_particles.initial_velocity_min = 2.4 * carve_power
		_spray_particles.initial_velocity_max = 6.5 * carve_power


func _update_wake_ribbon(delta: float, surfer_pos: Vector3, surfer_basis: Basis, state_id: int, s_vel: float, is_fin_drifting: bool, wave_surface: WaveSurface = null, wave_z: float = 0.0, wave_s: float = 0.0) -> void:
	if _wake_mesh == null:
		return
	if _wake_pos.size() < MAX_WAKE_PTS:
		_wake_pos.resize(MAX_WAKE_PTS)
		_wake_right.resize(MAX_WAKE_PTS)
		_wake_life.resize(MAX_WAKE_PTS)

	# Wake points live in wave coordinates (z along the line, s up the face) in _wake_pos.x/.y, with the
	# half width in .z. They are re-projected onto the moving face every frame, so the trail stays
	# painted on the water instead of being left hanging in the air or buried as the wave grows.
	if state_id == 3 or state_id == 4:
		var new_count := mini(_wake_count + 1, MAX_WAKE_PTS)
		for i in range(new_count - 1, 0, -1):
			_wake_pos[i] = _wake_pos[i - 1]
			_wake_life[i] = _wake_life[i - 1]
		var drift_w := 0.22 if is_fin_drifting else 0.0
		var half_w := clampf(0.26 + absf(s_vel) * 0.60 + drift_w, 0.24, 1.0)
		if wave_surface != null:
			# Start the trail at the tail of the board.
			var tail := surfer_pos - surfer_basis.z * 0.85
			_wake_pos[0] = Vector3(wave_z - (surfer_pos.z - tail.z), wave_s, half_w)
		else:
			_wake_pos[0] = Vector3(surfer_pos.z, 0.0, half_w)
		_wake_life[0] = 1.0
		_wake_count = new_count

	var alive := 0
	# In the tube the camera rides right behind on the line: keep the wake short so it doesn't
	# streak past the lens.
	var decay := delta * (5.0 if state_id == 4 else 1.05)
	for i in range(_wake_count):
		var life := _wake_life[i] - decay
		if life > 0.0:
			_wake_life[i] = life
			alive = i + 1
		else:
			break
	_wake_count = alive

	_wake_mesh.clear_surfaces()
	if _wake_count < 2 or wave_surface == null:
		return

	var pts := PackedVector3Array()
	var nrms := PackedVector3Array()
	pts.resize(_wake_count)
	nrms.resize(_wake_count)
	for i in range(_wake_count):
		var wp: Vector3 = _wake_pos[i]
		var smp := wave_surface.sample(wp.x, clampf(wp.y, 0.02, 0.9))
		var n: Vector3 = smp["normal"]
		nrms[i] = n
		pts[i] = (smp["position"] as Vector3) + n * 0.035

	# One strip, three columns (left edge, centre, right edge). UV.x = across (0..1),
	# UV.y = metres along the trail so the foam lace texture stays put on the water.
	var dist := 0.0
	var rows: Array = []
	for i in range(_wake_count):
		var life := clampf(_wake_life[i], 0.0, 1.0)
		var along: Vector3 = (pts[maxi(i - 1, 0)] - pts[mini(i + 1, _wake_count - 1)])
		if along.length_squared() < 0.0001:
			along = Vector3(0, 0, 1)
		var right := along.cross(nrms[i]).normalized()
		if i > 0:
			dist += pts[i].distance_to(pts[i - 1])
		# The wake spreads out and fades as it ages; brightest right off the tail.
		var w: float = _wake_pos[i].z * (0.6 + (1.0 - life) * 1.1)
		rows.append([pts[i], right * w, Color(1.0, 1.0, 1.0, pow(life, 0.9)), dist])
	for side in [0, 1]:
		_wake_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
		for r in rows:
			var p0: Vector3 = r[0]
			var rv: Vector3 = r[1]
			var col: Color = r[2]
			var d: float = r[3]
			var a_pt := p0 - rv if side == 0 else p0
			var b_pt := p0 if side == 0 else p0 + rv
			_wake_mesh.surface_set_color(col)
			_wake_mesh.surface_set_uv(Vector2(0.0 if side == 0 else 0.5, d * 0.35))
			_wake_mesh.surface_add_vertex(a_pt)
			_wake_mesh.surface_set_color(col)
			_wake_mesh.surface_set_uv(Vector2(0.5 if side == 0 else 1.0, d * 0.35))
			_wake_mesh.surface_add_vertex(b_pt)
		_wake_mesh.surface_end()


func _update_beacons(
	wave_surface: WaveSurface,
	state_id: int,
	wave_z: float,
	speed_z: float,
	min_air_speed_z: float,
	show_training_guides: bool
) -> void:
	if wave_surface == null:
		return
	if _takeoff_beacon != null:
		var show_takeoff := show_training_guides and (state_id == 0 or state_id == 1)
		_takeoff_beacon.visible = show_takeoff
		if show_takeoff:
			var target_z := wave_surface.get_break_z() + 8.0
			var sample := wave_surface.sample(target_z, 0.60)
			_takeoff_beacon.global_position = sample["position"] + sample["normal"] * 0.25

	if _lip_beacon != null:
		var show_lip := show_training_guides and state_id == 3 and speed_z >= min_air_speed_z * 0.9
		_lip_beacon.visible = show_lip
		if show_lip:
			var lip_z := wave_z + 5.0
			var lip_sample := wave_surface.sample(lip_z, 0.78)
			_lip_beacon.global_position = lip_sample["position"] + lip_sample["normal"] * 0.28


func _build_spray_particles() -> void:
	var drop_mesh := SphereMesh.new()
	drop_mesh.radius = 0.10
	drop_mesh.height = 0.20
	drop_mesh.radial_segments = 6
	drop_mesh.rings = 4

	var drop_mat := StandardMaterial3D.new()
	drop_mat.albedo_color = Color(0.95, 0.99, 1.0, 0.82)
	drop_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	drop_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	drop_mesh.material = drop_mat

	_spray_particles = CPUParticles3D.new()
	_spray_particles.name = "RailSpray"
	_spray_particles.mesh = drop_mesh
	_spray_particles.amount = 28
	_spray_particles.lifetime = 0.45
	_spray_particles.local_coords = false
	_spray_particles.direction = Vector3(0.4, 0.85, -0.6)
	_spray_particles.spread = 32.0
	_spray_particles.gravity = Vector3(0.0, -11.0, 0.0)
	_spray_particles.scale_amount_min = 0.55
	_spray_particles.scale_amount_max = 1.4
	_spray_particles.position = Vector3(0.0, 0.1, 0.85)
	add_child(_spray_particles)

	_burst_particles = CPUParticles3D.new()
	_burst_particles.name = "SplashBurst"
	_burst_particles.mesh = drop_mesh
	_burst_particles.amount = 24
	_burst_particles.lifetime = 0.60
	_burst_particles.one_shot = true
	_burst_particles.explosiveness = 0.92
	_burst_particles.local_coords = false
	_burst_particles.direction = Vector3(0.2, 1.0, -0.3)
	_burst_particles.spread = 65.0
	_burst_particles.initial_velocity_min = 4.5
	_burst_particles.initial_velocity_max = 10.5
	_burst_particles.gravity = Vector3(0.0, -14.0, 0.0)
	_burst_particles.emitting = false
	add_child(_burst_particles)

	# Compressed-mist Tube Spit Boost jet
	var mist_mesh := SphereMesh.new()
	mist_mesh.radius = 0.24
	mist_mesh.height = 0.48
	mist_mesh.radial_segments = 6
	mist_mesh.rings = 4
	var mist_mat := StandardMaterial3D.new()
	mist_mat.albedo_color = Color(0.92, 0.98, 1.0, 0.55)
	mist_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mist_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mist_mesh.material = mist_mat

	_spit_particles = CPUParticles3D.new()
	_spit_particles.name = "TubeSpitMist"
	_spit_particles.mesh = mist_mesh
	_spit_particles.amount = 48
	_spit_particles.lifetime = 0.65
	_spit_particles.one_shot = true
	_spit_particles.explosiveness = 0.84
	_spit_particles.local_coords = false
	_spit_particles.direction = Vector3(0.15, 0.22, 1.0)
	_spit_particles.spread = 22.0
	_spit_particles.initial_velocity_min = 14.0
	_spit_particles.initial_velocity_max = 26.0
	_spit_particles.gravity = Vector3(0.0, -4.5, 0.0)
	_spit_particles.scale_amount_min = 0.9
	_spit_particles.scale_amount_max = 2.6
	_spit_particles.emitting = false
	add_child(_spit_particles)


func _build_beacons() -> void:
	_takeoff_beacon = MeshInstance3D.new()
	_takeoff_beacon.name = "TakeoffSweetSpotBeacon"
	_takeoff_beacon.top_level = true
	_takeoff_beacon.visible = false
	var torus := TorusMesh.new()
	torus.inner_radius = 1.4
	torus.outer_radius = 1.75
	torus.rings = 24
	torus.ring_segments = 10
	_takeoff_beacon.mesh = torus

	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.85, 0.96, 1.0, 0.38)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_takeoff_beacon.material_override = mat
	add_child(_takeoff_beacon)

	_lip_beacon = MeshInstance3D.new()
	_lip_beacon.name = "LipLaunchBeacon"
	_lip_beacon.top_level = true
	_lip_beacon.visible = false
	var lip_mesh := TorusMesh.new()
	lip_mesh.inner_radius = 0.85
	lip_mesh.outer_radius = 1.12
	lip_mesh.rings = 18
	lip_mesh.ring_segments = 8
	_lip_beacon.mesh = lip_mesh

	var lip_mat := StandardMaterial3D.new()
	lip_mat.albedo_color = Color(1.0, 0.92, 0.65, 0.38)
	lip_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	lip_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_lip_beacon.material_override = lip_mat
	add_child(_lip_beacon)


func _build_wake_ribbon() -> void:
	_wake_mesh = ImmediateMesh.new()
	_wake_mesh_instance = MeshInstance3D.new()
	_wake_mesh_instance.name = "CarveWakeRibbon"
	_wake_mesh_instance.top_level = true
	_wake_mesh_instance.mesh = _wake_mesh

	# Foamy whitewater trail: the foam lace texture's red channel breaks the trail into lacy foam,
	# alpha feathers to the edges, and vertex alpha fades it with age.
	var sh := Shader.new()
	sh.code = """shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;
uniform sampler2D lace_tex : filter_linear_mipmap, repeat_enable;
void fragment() {
	float across = abs(UV.x - 0.5) * 2.0;
	float edge = 1.0 - smoothstep(0.35, 1.0, across);
	float lace = texture(lace_tex, vec2(UV.x * 0.9, UV.y)).r;
	float lace2 = texture(lace_tex, vec2(UV.x * 0.6 + 0.37, UV.y * 0.6 + 0.21)).r;
	float foam = clamp(lace * 0.75 + lace2 * 0.45 + (1.0 - across) * 0.35, 0.0, 1.0);
	ALBEDO = vec3(0.95, 0.99, 1.0);
	ALPHA = COLOR.a * edge * foam * 0.85;
}
"""
	var mat := ShaderMaterial.new()
	mat.shader = sh
	var lace := load("res://assets/textures/water/foam_lace.png") as Texture2D
	if lace != null:
		mat.set_shader_parameter("lace_tex", lace)
	# Draw after the water so the transparent water never hides the trail.
	mat.render_priority = 2
	_wake_mesh_instance.material_override = mat
	_wake_mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_wake_mesh_instance)
