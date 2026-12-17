class_name SurfSpotConfig
extends Resource

## Defines one of Dawn Patrol's 3 distinct surf areas: concave wave physics, ocean shader palette,
## coastal environment colors, lighting/fog mood, and sparse lineup hazard weights.

@export var spot_id: String = "DAWN_REEF"
@export var display_name: String = "Dawn Reef"
@export var subtitle: String = "Hollow Offshore Barrels"
@export var difficulty_label: String = "PRO REEF"

@export_group("Wave Physics")
@export var base_height: float = 5.4
@export var face_width: float = 8.4
@export var peel_speed: float = 11.8
@export var lip_throw_x: float = 4.2
@export var lip_drop_y: float = 3.2
## Lip throw the barrel-zone test uses (gameplay); see WaveSurface.barrel_zone_lip_throw_x.
@export var barrel_zone_lip_throw_x: float = 4.2
@export var open_shoulder_length: float = 34.0
@export var closeout_length: float = 16.0
@export var wave_complexity: float = 1.0
@export var chop_amplitude: float = 0.08
@export var backwash_amplitude: float = 0.24
@export var wind_strength: float = -0.22

@export_group("Ocean Shader Palette")
@export var deep_trough_color: Color = Color(0.012, 0.085, 0.21)
@export var mid_face_color: Color = Color(0.022, 0.36, 0.46)
@export var hollow_slab_color: Color = Color(0.012, 0.22, 0.34)
@export var offshore_deep_color: Color = Color(0.008, 0.055, 0.16)
@export var sss_turquoise: Color = Color(0.10, 0.88, 0.78)
@export var golden_glint_color: Color = Color(1.0, 0.90, 0.72)

@export_group("Coastal Environment & Lighting")
@export var sun_color: Color = Color(1.0, 0.92, 0.80)
@export var sun_energy: float = 1.38
@export var sun_pitch_deg: float = -32.0
@export var sky_energy: float = 1.08
@export var fog_color: Color = Color(0.88, 0.84, 0.78)
@export var fog_density: float = 0.0014
@export var beach_color: Color = Color(0.84, 0.72, 0.52)
@export var headland_color: Color = Color(0.18, 0.32, 0.20)
@export var palm_crown_color: Color = Color(0.16, 0.38, 0.16)

@export_group("Sparse Lineup Hazards")
@export var hazard_spacing_m: float = 46.0
## Relative spawn weights for [REEF_ROCK, OTHER_SURFER, BOOGIE_BOARDER, CHANNEL_BUOY, DRIFTWOOD]
@export var hazard_weights: PackedFloat32Array = PackedFloat32Array([0.32, 0.26, 0.14, 0.12, 0.16])


static func get_all_spots() -> Array[SurfSpotConfig]:
	return [
		_make_dawn_reef(),
		_make_emerald_point(),
		_make_sunset_slab(),
	]


static func get_spot(id: String) -> SurfSpotConfig:
	var key := id.to_upper()
	for s in get_all_spots():
		if s.spot_id == key:
			return s
	return _make_dawn_reef()


static func get_daily_spot_for_seed(day_seed: int) -> SurfSpotConfig:
	var spots := get_all_spots()
	var idx := absi(day_seed) % spots.size()
	return spots[idx]


static func _make_dawn_reef() -> SurfSpotConfig:
	var s := SurfSpotConfig.new()
	s.spot_id = "DAWN_REEF"
	s.display_name = "Dawn Reef"
	s.subtitle = "Hollow Barrels & Glassy Morning Face"
	s.difficulty_label = "BARREL REEF"
	s.base_height = 5.4
	s.face_width = 8.4
	s.peel_speed = 11.8
	s.lip_throw_x = 4.2
	s.lip_drop_y = 3.2
	s.barrel_zone_lip_throw_x = 4.2
	s.open_shoulder_length = 34.0
	s.closeout_length = 16.0
	s.wave_complexity = 1.0
	s.chop_amplitude = 0.08
	s.backwash_amplitude = 0.24
	s.wind_strength = -0.22
	s.deep_trough_color = Color(0.012, 0.085, 0.21)
	s.mid_face_color = Color(0.022, 0.36, 0.46)
	s.hollow_slab_color = Color(0.012, 0.22, 0.34)
	s.offshore_deep_color = Color(0.008, 0.055, 0.16)
	s.sss_turquoise = Color(0.10, 0.88, 0.78)
	s.golden_glint_color = Color(1.0, 0.90, 0.72)
	s.sun_color = Color(1.0, 0.92, 0.80)
	s.sun_energy = 1.38
	s.sun_pitch_deg = -32.0
	s.sky_energy = 1.08
	s.fog_color = Color(0.88, 0.84, 0.78)
	s.fog_density = 0.0014
	s.beach_color = Color(0.84, 0.72, 0.52)
	s.headland_color = Color(0.18, 0.32, 0.20)
	s.palm_crown_color = Color(0.16, 0.38, 0.16)
	s.hazard_spacing_m = 46.0
	s.hazard_weights = PackedFloat32Array([0.34, 0.26, 0.14, 0.10, 0.16])
	return s


static func _make_emerald_point() -> SurfSpotConfig:
	var s := SurfSpotConfig.new()
	s.spot_id = "EMERALD_POINT"
	s.display_name = "Emerald Point"
	s.subtitle = "Long Open-Shoulder Carve & Air Wall"
	s.difficulty_label = "CARVE & AIR"
	s.base_height = 4.3
	s.face_width = 9.2
	s.peel_speed = 10.6
	# Was 3.2: Emerald's wide face puts the rider ~2.9 m out from the crest in the tube, so a 3.2 m lip
	# didn't cover them and the curtain hid the rider from the tube cam (issue #4). The barrel zone
	# still uses 3.2 (barrel_zone_lip_throw_x) so when you get barrelled here is unchanged.
	s.lip_throw_x = 4.2
	s.lip_drop_y = 2.5
	s.barrel_zone_lip_throw_x = 3.2
	s.open_shoulder_length = 40.0
	s.closeout_length = 14.0
	s.wave_complexity = 0.88
	s.chop_amplitude = 0.05
	s.backwash_amplitude = 0.16
	s.wind_strength = -0.12
	s.deep_trough_color = Color(0.018, 0.13, 0.28)
	s.mid_face_color = Color(0.030, 0.48, 0.54)
	s.hollow_slab_color = Color(0.020, 0.30, 0.42)
	s.offshore_deep_color = Color(0.012, 0.08, 0.22)
	s.sss_turquoise = Color(0.16, 0.94, 0.84)
	s.golden_glint_color = Color(1.0, 0.96, 0.84)
	s.sun_color = Color(1.0, 0.97, 0.90)
	s.sun_energy = 1.48
	s.sun_pitch_deg = -44.0
	s.sky_energy = 1.18
	s.fog_color = Color(0.82, 0.90, 0.94)
	s.fog_density = 0.0011
	s.beach_color = Color(0.88, 0.80, 0.62)
	s.headland_color = Color(0.32, 0.34, 0.24)
	s.palm_crown_color = Color(0.20, 0.42, 0.18)
	s.hazard_spacing_m = 42.0
	s.hazard_weights = PackedFloat32Array([0.12, 0.32, 0.26, 0.18, 0.12])
	return s


static func _make_sunset_slab() -> SurfSpotConfig:
	var s := SurfSpotConfig.new()
	s.spot_id = "SUNSET_SLAB"
	s.display_name = "Sunset Slab"
	s.subtitle = "Heavy Pitching Reef & Spit Boost Tubes"
	s.difficulty_label = "HEAVY SLAB"
	s.base_height = 6.6
	s.face_width = 8.2
	s.peel_speed = 12.8
	s.lip_throw_x = 5.2
	s.lip_drop_y = 3.9
	s.barrel_zone_lip_throw_x = 5.2
	s.open_shoulder_length = 30.0
	s.closeout_length = 18.0
	s.wave_complexity = 1.15
	s.chop_amplitude = 0.11
	s.backwash_amplitude = 0.34
	s.wind_strength = -0.32
	s.deep_trough_color = Color(0.014, 0.06, 0.16)
	s.mid_face_color = Color(0.018, 0.28, 0.38)
	s.hollow_slab_color = Color(0.010, 0.16, 0.26)
	s.offshore_deep_color = Color(0.008, 0.04, 0.12)
	s.sss_turquoise = Color(0.14, 0.78, 0.72)
	s.golden_glint_color = Color(1.0, 0.70, 0.42)
	s.sun_color = Color(1.0, 0.76, 0.52)
	s.sun_energy = 1.32
	s.sun_pitch_deg = -19.0
	s.sky_energy = 0.92
	s.fog_color = Color(0.88, 0.68, 0.56)
	s.fog_density = 0.0017
	s.beach_color = Color(0.74, 0.58, 0.42)
	s.headland_color = Color(0.14, 0.20, 0.18)
	s.palm_crown_color = Color(0.12, 0.26, 0.14)
	s.hazard_spacing_m = 40.0
	s.hazard_weights = PackedFloat32Array([0.42, 0.16, 0.08, 0.14, 0.20])
	return s
