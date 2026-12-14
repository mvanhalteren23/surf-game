extends SceneTree

## Headless verification test suite for Dawn Patrol (Godot 4.7+).
## Run via: godot --headless -s res://tests/run_smoke_tests.gd

var _failures: Array[String] = []


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		_failures.append(msg)
		printerr("[FAIL] " + msg)
	else:
		print("[PASS] " + msg)


var _ran: bool = false


func _process(_delta: float) -> bool:
	if _ran:
		return true
	_ran = true
	print("=== Dawn Patrol Headless Verification Suite ===")
	_test_wave_determinism_and_build()
	_test_trick_system_and_special_meter()
	_test_main_scene_boot_and_air_cap()

	if _failures.is_empty():
		print("=== ALL TESTS PASSED ===")
		quit(0)
	else:
		printerr("=== %d TEST(S) FAILED ===" % _failures.size())
		quit(1)
	return true


func _test_wave_determinism_and_build() -> void:
	var w1 := WaveSurface.new()
	var w2 := WaveSurface.new()
	w1.set_swell_seed(20261214)
	w2.set_swell_seed(20261214)

	w1.set_wave_build(0.0)
	w2.set_wave_build(0.0)
	var flat1 := w1.sample(20.0, 0.78, 2.0)
	var flat2 := w2.sample(20.0, 0.78, 2.0)
	_assert(flat1["position"].is_equal_approx(flat2["position"]), "WaveSurface is deterministic at build=0.0")
	_assert(flat1["position"].y < 0.75, "Flat ocean start at wave_build=0.0 (y=%.2f)" % flat1["position"].y)
	_assert(flat1["curl_amount"] < 0.01, "Zero curl at wave_build=0.0")

	w1.set_wave_build(1.0)
	w2.set_wave_build(1.0)
	var full1 := w1.sample(20.0, 0.78, 2.0)
	var full2 := w2.sample(20.0, 0.78, 2.0)
	_assert(full1["position"].is_equal_approx(full2["position"]), "WaveSurface is deterministic at build=1.0")
	_assert(full1["position"].y > 3.5, "Full breaking wave rises realistically at wave_build=1.0 (y=%.2f)" % full1["position"].y)
	_assert(w1.get_shader_uniforms().has("u_wave_build"), "WaveSurface exposes GPU shader uniforms")

	w1.free()
	w2.free()


func _test_trick_system_and_special_meter() -> void:
	var ts := TrickSystem.new()
	ts.reset_heat()
	ts.w_stood_up = true

	var r1 := ts.register_maneuver("ROUNDHOUSE_CUTBACK", 1.0)
	_assert(int(r1["points"]) > 0, "Face maneuver awards positive score (%d pts)" % int(r1["points"]))
	_assert(ts.special_meter > 0.0, "Clean maneuver fills Special Meter (%.2f)" % ts.special_meter)

	# Chain enough varied tricks to trigger Special Mode
	for t_id in ["VERTICAL_SNAP", "LIP_FLOATER", "INDY_GRAB", "TAIL_GRAB", "METHOD_AIR", "ALLEY_OOP"]:
		ts.register_maneuver(t_id, 1.0)
	_assert(ts.special_active, "Linking clean maneuvers activates Special Mode")

	var sig := ts.register_maneuver("CHRIST_AIR", 1.0)
	_assert(int(sig["points"]) >= 1000, "Signature CHRIST AIR scores high under Special Mode (%d pts)" % int(sig["points"]))

	ts.reset_special()
	_assert(not ts.special_active and ts.special_meter == 0.0, "Wipeout resets Special Meter cleanly")


func _test_main_scene_boot_and_air_cap() -> void:
	var packed := load("res://scenes/main_greybox.tscn") as PackedScene
	_assert(packed != null, "main_greybox.tscn loads cleanly")
	if packed == null:
		return

	var inst := packed.instantiate()
	root.add_child(inst)

	var wave_surf := inst.get_node_or_null("WaveSurface") as WaveSurface
	var wave_mesh := inst.get_node_or_null("WaveMesh") as WaveMesh
	var surfer := inst.get_node_or_null("SurferController") as SurferController
	var cam := inst.get_node_or_null("SurfCamera") as SurfCamera
	var coast := inst.get_node_or_null("CoastalBackdrop") as CoastalBackdrop

	_assert(wave_surf != null and wave_mesh != null and surfer != null and cam != null and coast != null,
		"All core scene nodes (WaveSurface, WaveMesh, SurferController, SurfCamera, CoastalBackdrop) exist")

	_assert(surfer.state == SurferController.State.INTRO_BEACH, "Run starts in 8s INTRO_BEACH state")
	_assert(is_equal_approx(surfer.intro_duration, 8.0), "Intro duration is 8.0 seconds")
	_assert(wave_mesh.mesh != null and wave_mesh.mesh.get_surface_count() == 1, "Static GPU WaveMesh initialized")

	# Step through 8s building wave intro deterministically
	var dt := 1.0 / 60.0
	for _i in range(490):
		wave_surf._physics_process(dt)
		surfer._physics_process(dt)
		cam._physics_process(dt)
	_assert(surfer.state == SurferController.State.PADDLE, "8s intro transitions cleanly into PADDLE state")
	_assert(wave_surf.wave_build >= 0.99, "Wave reaches full wave_build=1.0 after 8s intro")

	# Switch outfits & boards
	for outfit in [SurferRig.OutfitType.DAWN_PATROL_WETSUIT, SurferRig.OutfitType.TROPICAL_BOARDSHORTS, SurferRig.OutfitType.PRO_CONTEST_JERSEY]:
		surfer.set_outfit_type(outfit)
	_assert(surfer.get_outfit_name() == "Pro Contest Jersey", "Surfer outfit switching works across all 3 outfits")

	# Test grounded 8ft (2.44m) air apex cap under maximum launch conditions
	surfer.state = SurferController.State.CARVE
	surfer.wave_z = wave_surf.get_break_z() + 8.0
	surfer.wave_s = 0.78
	surfer.speed_z = surfer.max_speed_z
	surfer.s_vel = 0.85
	surfer.bottom_turn_charge = 1.0
	var launch_sample := wave_surf.sample(surfer.wave_z, surfer.wave_s)
	surfer._launch_air(launch_sample)
	_assert(surfer.state == SurferController.State.AIR, "Lip launch enters AIR state")

	var peak_above_lip := 0.0
	for _i in range(180):
		wave_surf._physics_process(dt)
		surfer._physics_process(dt)
		peak_above_lip = maxf(peak_above_lip, surfer.current_air_height_above_lip)
		if surfer.state != SurferController.State.AIR:
			break
	_assert(peak_above_lip > 0.5 and peak_above_lip <= surfer.max_air_height_above_lip_m + 0.05,
		"Air apex grounded within 8 ft cap (peak=%.2fm / %.1fft)" % [peak_above_lip, peak_above_lip * 3.28084])

	inst.free()
