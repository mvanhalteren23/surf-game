extends SceneTree

## Renders a standard set of review screenshots so a PR can show what changed:
##   menu.png         title screen
##   ride_wide.png    normal follow camera mid-carve
##   ride_close.png   close crop on the board, wake and waterline
##   tube.png         inside the barrel (tube cam, balance needle, lean gauge)
##   howto.png        HOW TO RIDE page (with PLAY THE GUIDED WAVE)
##   guided_paddle.png  guided first wave, step 1 card while paddling in
##   guided_stall.png   guided first wave, step 4 card while riding
##   guided_done.png    guided first wave, completion card
## Usage (from repo root, after tools/agent_setup.sh):
##   xvfb-run -a -s "-screen 0 1280x720x24" godot --rendering-driver vulkan --resolution 1280x720 \
##     --script tools/capture/shots.gd -- <out_dir> [SPOT_ID]
## Use --rendering-driver opengl3 to see what the web build (Compatibility renderer) draws.

const DT := 1.0 / 60.0
var _frame := 0
var _inst: Node
var _out := "build/shots"
var _spot := "EMERALD_POINT"
var _phase := "menu"
var _phase_frame := 0
var _barrel_frames := 0


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		_out = args[0]
	if args.size() > 1:
		_spot = args[1]
	DirAccess.make_dir_recursive_absolute(_out)
	_inst = (load("res://scenes/main_greybox.tscn") as PackedScene).instantiate()
	root.add_child(_inst)


func _snap(name: String, crop_around: Vector3 = Vector3.INF, cam: Camera3D = null) -> void:
	var img := root.get_texture().get_image()
	if crop_around != Vector3.INF and cam != null:
		var sp := cam.unproject_position(crop_around)
		var sc := Vector2(img.get_width(), img.get_height()) / Vector2(root.get_visible_rect().size)
		var cx := int(clampf(sp.x * sc.x - 300, 0, img.get_width() - 600))
		var cy := int(clampf(sp.y * sc.y - 190, 0, img.get_height() - 380))
		img = img.get_region(Rect2i(cx, cy, 600, 380))
	img.save_png("%s/%s.png" % [_out, name])
	print("saved %s/%s.png" % [_out, name])


func _nodes() -> Array:
	return [_inst.get_node("WaveSurface"), _inst.get_node("SurferController"), _inst.get_node("SurfCamera"),
		_inst.get_node("HazardManager"), _inst.get_node("GhostRecorder")]


func _start_ride(loop: GameLoop, wave: WaveSurface, surfer: SurferController, z_ahead: float) -> void:
	for n in _nodes():
		n.set_physics_process(false)
	(_inst.get_node("HazardManager") as HazardManager).enabled = false
	loop.apply_surf_spot(_spot, false)
	wave.set_wave_build(1.0)
	wave.reset_time()
	surfer.screen_relative_steering = false
	surfer.state = SurferController.State.CARVE
	surfer.trick_system.reset_wave()
	surfer.trick_system.w_stood_up = true
	surfer.wave_z = wave.get_break_z() + z_ahead
	surfer.wave_s = 0.42
	surfer.speed_z = wave.peel_speed * 0.95
	surfer.s_vel = 0.0


func _process(_d: float) -> bool:
	_frame += 1
	_phase_frame += 1
	var loop := _inst as GameLoop
	var surfer := _inst.get_node("SurferController") as SurferController
	var wave := _inst.get_node("WaveSurface") as WaveSurface
	var cam := _inst.get_node("SurfCamera") as SurfCamera
	var touch := _inst.get_node("TouchLayer/TouchControls") as TouchControls
	if _phase != "menu":
		for n in _nodes():
			n._physics_process(DT)

	match _phase:
		"menu":
			if _frame == 5 and not loop.in_start_menu:
				# A fresh profile launches into the guided wave; open the menu for the shot.
				loop.show_start_menu()
			if _frame == 20:
				if loop.in_start_menu:
					_snap("menu")
					loop.start_menu._show_howto(true)
			if _frame == 26:
				if loop.in_start_menu:
					_snap("howto")
				loop.start_guided_wave()
				# Tick the guide in lockstep with the rider (slow software rendering runs extra physics steps).
				loop.guided_wave.set_physics_process(false)
				(_inst.get_node("HazardManager") as HazardManager).enabled = false
				_phase = "guided"
				_phase_frame = 0
		"guided":
			loop.guided_wave.tick(DT)
			if _phase_frame == 30:
				surfer.skip_intro()
			if surfer.state == SurferController.State.PADDLE and _phase_frame % 28 == 0:
				surfer.paddle_stroke()
			if _phase_frame == 120:
				_snap("guided_paddle")
				surfer.skip_intro()
				_start_ride(loop, wave, surfer, 20.0)
				loop.guided_wave._set_step(GuidedWave.Step.STALL)
				_phase = "guided_ride"
				_phase_frame = 0
		"guided_ride":
			loop.guided_wave.tick(DT)
			touch.lean_input = -0.8 if _phase_frame > 40 else 0.0
			if _phase_frame == 40:
				_snap("guided_stall")
			if _phase_frame == 100:
				_snap("guided_done")
				loop._cancel_guided_wave()
				_start_ride(loop, wave, surfer, 20.0)
				_phase = "ride"
				_phase_frame = 0
		"ride":
			touch.lean_input = 0.3
			touch.steer_input = Vector2(0.0, 0.8 * sin(_phase_frame * 0.045))
			if _phase_frame == 60:
				_snap("ride_wide")
				_snap("ride_close", surfer.global_position, cam)
				_start_ride(loop, wave, surfer, 10.0)
				_phase = "tube"
				_phase_frame = 0
		"tube":
			if surfer.state == SurferController.State.CARVE:
				touch.lean_input = -1.0
				touch.steer_input = Vector2.ZERO
			elif surfer.state == SurferController.State.BARREL:
				_barrel_frames += 1
				touch.lean_input = -0.2
				touch.steer_input = Vector2(0.0, clampf(-surfer.tube_balance * 1.6 - surfer.tube_balance_vel * 0.5, -1.0, 1.0))
				if _barrel_frames == 60:
					_snap("tube")
					quit()
			elif _phase_frame > 30:
				print("tube shot skipped: rider left the tube (%s)" % SurferController.State.keys()[surfer.state])
				quit()
	if _frame > 900:
		quit()
	return false
