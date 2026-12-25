## Unit tests for [CameraController] validating wolf mode idle jitter, blends, and accessibility.
class_name TestCameraController
extends GutTest

## The [CameraController] instance under test.
var _controller: CameraController = null

## Mock eyes node tracking transforms.
var _eyes: Node3D = null

## Mock camera node.
var _camera: Camera3D = null

## Mock player body.
var _body: CharacterBody3D = null

## Mock head node.
var _head: Node3D = null


## Prepares test hierarchy before each test execution.
func before_each() -> void:
	print("TestCameraController: Setting up test environment.")
	_body = CharacterBody3D.new()
	_head = Node3D.new()
	_eyes = Node3D.new()
	_camera = Camera3D.new()
	_controller = CameraController.new()

	_body.add_child(_head)
	_head.add_child(_eyes)
	_eyes.add_child(_camera)
	_head.add_child(_controller)

	_controller.player_body = _body
	_controller.head = _head
	_controller.eyes = _eyes
	_controller.camera = _camera

	add_child_autoqfree(_body)


## Clears local instance references after each test execution.
func after_each() -> void:
	print("TestCameraController: Tearing down test environment.")
	_controller = null
	_eyes = null
	_camera = null
	_body = null
	_head = null


## Verifies that wolf mode toggle updates internal state via event bus.
func test_wolf_mode_event_toggle() -> void:
	print("TestCameraController: test_wolf_mode_event_toggle() executing.")
	var is_wolf_mode: bool = str(_controller.get(&"_is_wolf_mode")) == "true"
	assert_false(is_wolf_mode, "Wolf mode should be false by default.")

	Events.wolf_mode_toggled.emit(true)
	is_wolf_mode = str(_controller.get(&"_is_wolf_mode")) == "true"
	assert_true(is_wolf_mode, "Wolf mode should be true after signal.")

	Events.wolf_mode_toggled.emit(false)
	is_wolf_mode = str(_controller.get(&"_is_wolf_mode")) == "true"
	assert_false(is_wolf_mode, "Wolf mode should return to false.")


## Verifies idle in wolf mode blends in jitter on position and rotation.
func test_wolf_mode_idle_jitter_active() -> void:
	print("TestCameraController: test_wolf_mode_idle_jitter_active() executing.")
	Events.wolf_mode_toggled.emit(true)

	for index: int in 30:
		_controller.update_camera(0.016, Vector2.ZERO, false, false, true, 0.0)

	var blend: float = str(_controller.get(&"_wolf_idle_blend")).to_float()
	assert_gt(blend, 0.5, "Wolf idle blend weight should ramp up when stationary.")

	var has_rotation_jitter: bool = (
		absf(_eyes.rotation.x) > 0.00001
		or absf(_eyes.rotation.y) > 0.00001
		or absf(_eyes.rotation.z) > 0.00001
	)
	assert_true(has_rotation_jitter, "Eyes rotation should have active jitter when idle.")


## Verifies movement suppresses wolf idle jitter and resets rotation.
func test_movement_suppresses_wolf_idle_jitter() -> void:
	print("TestCameraController: test_movement_suppresses_wolf_idle_jitter() executing.")
	Events.wolf_mode_toggled.emit(true)

	for index: int in 30:
		_controller.update_camera(0.016, Vector2.ZERO, false, false, true, 0.0)

	for index: int in 40:
		_controller.update_camera(0.016, Vector2.UP, false, false, true, 5.0)

	var blend: float = str(_controller.get(&"_wolf_idle_blend")).to_float()
	assert_eq(blend, 0.0, "Wolf idle blend weight should decay to 0 when moving.")
	assert_eq(_eyes.rotation.x, 0.0, "Eyes pitch rotation should be zeroed when moving.")
	assert_eq(_eyes.rotation.y, 0.0, "Eyes yaw rotation should be zeroed when moving.")


## Verifies reduce_motion setting disables wolf idle jitter completely.
func test_reduce_motion_disables_wolf_idle_jitter() -> void:
	print("TestCameraController: test_reduce_motion_disables_wolf_idle_jitter() executing.")
	Events.wolf_mode_toggled.emit(true)
	_controller.reduce_motion = true

	for index: int in 30:
		_controller.update_camera(0.016, Vector2.ZERO, false, false, true, 0.0)

	var blend: float = str(_controller.get(&"_wolf_idle_blend")).to_float()
	assert_eq(blend, 0.0, "Wolf idle blend weight should remain 0 when reduce_motion is true.")
	assert_eq(_eyes.rotation.x, 0.0, "Eyes pitch rotation should remain 0.")
	assert_eq(_eyes.rotation.y, 0.0, "Eyes yaw rotation should remain 0.")


## Verifies aim assist scans are throttled to 20 Hz and reset immediately on mode change.
func test_aim_assist_scans_throttled_to_20hz() -> void:
	print("TestCameraController: test_aim_assist_scans_throttled_to_20hz() executing.")
	_controller.aim_assist_mode = 2
	_camera.current = true

	var enemy: Node3D = Node3D.new()
	enemy.add_to_group(&"enemy")
	enemy.position = Vector3(0.0, 0.0, -10.0)
	add_child_autoqfree(enemy)

	var dt: float = 1.0 / 60.0
	for _tick: int in 60:
		_controller.update_camera(dt, Vector2.ZERO, false, false, true, 0.0)

	var camera_scans: int = int(_controller.get(&"_total_scan_count"))
	assert_eq(camera_scans, 20, "60 ticks at 60 Hz should execute exactly 20 aim assist scans.")

	for _tick: int in 60:
		_controller.update_noclip_camera(dt, Vector2.ZERO, false)

	var noclip_scans: int = int(_controller.get(&"_total_scan_count")) - camera_scans
	assert_eq(noclip_scans, 20, "Noclip camera should also throttle aim assist scans to 20 Hz.")

	# Disabling and re-enabling aim assist must reset the timer for immediate acquisition.
	Events.aim_assist_mode_changed.emit(0)
	assert_false(
		bool(_controller.get(&"_has_acquired_target")),
		"Disabling aim assist should clear acquired target state."
	)
	var scans_before_reenable: int = int(_controller.get(&"_total_scan_count"))
	Events.aim_assist_mode_changed.emit(2)
	_controller.update_camera(0.001, Vector2.ZERO, false, false, true, 0.0)
	assert_eq(
		int(_controller.get(&"_total_scan_count")),
		scans_before_reenable + 1,
		"Re-enabling aim assist should trigger an immediate scan on the next tick."
	)
	assert_true(
		bool(_controller.get(&"_has_acquired_target")),
		"Target should be acquired immediately after re-enabling aim assist."
	)


## Verifies raycasts are capped at MAX_AIM_ASSIST_RAYCASTS and stop on first unoccluded hit.
func test_aim_assist_raycasts_capped_and_short_circuited() -> void:
	print("TestCameraController: test_aim_assist_raycasts_capped_and_short_circuited() executing.")
	_controller.aim_assist_mode = 2
	_camera.current = true

	for index: int in 10:
		var enemy: Node3D = Node3D.new()
		enemy.add_to_group(&"enemy")
		var offset_x: float = ((index % 5) - 2.0) * 0.2
		enemy.position = Vector3(offset_x, 0.0, -15.0 - float(index) * 0.5)
		add_child_autoqfree(enemy)

	var wall: StaticBody3D = StaticBody3D.new()
	wall.collision_layer = CollisionLayers.MASK_SOLID_WORLD
	var shape_node: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(20.0, 20.0, 1.0)
	shape_node.shape = box
	wall.add_child(shape_node)
	wall.position = Vector3(0.0, 0.0, -5.0)
	add_child_autoqfree(wall)

	await wait_physics_frames(2)

	var occluded_result: Dictionary = _controller.find_best_aim_assist_target(deg_to_rad(8.0))
	assert_true(occluded_result.is_empty(), "Occluded enemies should not be acquired.")
	assert_eq(
		int(_controller.get(&"_last_scan_raycast_count")),
		CameraController.MAX_AIM_ASSIST_RAYCASTS,
		"Raycasts per scan must be capped at MAX_AIM_ASSIST_RAYCASTS (4)."
	)

	wall.position = Vector3(0.0, 0.0, 50.0)
	await wait_physics_frames(2)

	var clear_result: Dictionary = _controller.find_best_aim_assist_target(deg_to_rad(8.0))
	assert_false(clear_result.is_empty(), "Unoccluded top-ranked enemy should be acquired.")
	assert_eq(
		int(_controller.get(&"_last_scan_raycast_count")),
		1,
		"Raycast loop should stop at the first unoccluded top-ranked candidate."
	)


## Verifies invalid or freed targets are cleared immediately between 20 Hz scans.
func test_aim_assist_clears_invalid_target_between_scans() -> void:
	print("TestCameraController: test_aim_assist_clears_invalid_target_between_scans() executing.")
	_controller.aim_assist_mode = 2
	_camera.current = true

	var enemy: Node3D = Node3D.new()
	enemy.add_to_group(&"enemy")
	enemy.position = Vector3(0.0, 0.0, -10.0)
	add_child(enemy)

	_controller.update_camera(1.0 / 60.0, Vector2.ZERO, false, false, true, 0.0)
	assert_true(
		bool(_controller.get(&"_has_acquired_target")),
		"Initial scan should lock onto the valid enemy."
	)
	var scans_after_lock: int = int(_controller.get(&"_total_scan_count"))

	var emitted_events: Array[Array] = []
	var listener: Callable = func(has_target: bool, screen_pos: Vector2) -> void:
		emitted_events.append([has_target, screen_pos])
	Events.aim_assist_target_acquired.connect(listener)

	enemy.queue_free()
	_controller.update_camera(0.016, Vector2.ZERO, false, false, true, 0.0)

	Events.aim_assist_target_acquired.disconnect(listener)

	assert_eq(
		int(_controller.get(&"_total_scan_count")),
		scans_after_lock,
		"Non-scan tick should not run a full enemy scan."
	)
	assert_false(
		bool(_controller.get(&"_has_acquired_target")),
		"Queued-for-deletion target should be cleared immediately between scans."
	)
	var cached_data: Dictionary = _controller.get(&"_cached_target_data")
	assert_true(
		cached_data.is_empty(), "Cached target data should be cleared immediately between scans."
	)
	assert_eq(emitted_events.size(), 1, "Clearing invalid target should emit unlock signal once.")
	assert_false(bool(emitted_events[0][0]), "Unlock signal should report has_target=false.")
	assert_eq(
		emitted_events[0][1], Vector2.ZERO, "Unlock signal should report Vector2.ZERO screen_pos."
	)


## Verifies aim assist HUD signals are deduplicated and CrosshairHUD stops processing on settle.
func test_aim_assist_signal_deduplicated_and_crosshair_converges() -> void:
	print("TestCameraController: test_aim_assist_signal_deduplicated_and_crosshair_converges()")
	_controller.aim_assist_mode = 2
	_controller.reduce_motion = true
	_camera.current = true

	var enemy: Node3D = Node3D.new()
	enemy.add_to_group(&"enemy")
	enemy.position = Vector3(0.0, 0.0, -10.0)
	add_child_autoqfree(enemy)

	var signal_events: Array[Vector2] = []
	var listener: Callable = func(_has_target: bool, screen_pos: Vector2) -> void:
		signal_events.append(screen_pos)
	Events.aim_assist_target_acquired.connect(listener)

	var dt: float = 1.0 / 60.0
	for _tick: int in 60:
		_controller.update_camera(dt, Vector2.ZERO, false, false, true, 0.0)

	assert_eq(
		signal_events.size(),
		1,
		"Stationary locked target should emit aim_assist_target_acquired only once over 60 ticks."
	)

	enemy.position = Vector3(0.5, 0.0, -10.0)
	_controller.update_camera(dt, Vector2.ZERO, false, false, true, 0.0)
	assert_eq(
		signal_events.size(),
		2,
		"Moving target >= 1.0 px in screen space should re-emit aim_assist_target_acquired."
	)

	Events.aim_assist_target_acquired.disconnect(listener)

	var hud: CrosshairHUD = CrosshairHUD.new()
	var dot: TextureRect = TextureRect.new()
	dot.name = "CenterDot"
	var zoom_outer: TextureRect = TextureRect.new()
	zoom_outer.name = "UICircleZoom"
	var zoom_inner: TextureRect = TextureRect.new()
	zoom_inner.name = "UICircleZoomInner"
	hud.add_child(dot)
	hud.add_child(zoom_outer)
	hud.add_child(zoom_inner)
	add_child_autoqfree(hud)

	var target_screen: Vector2 = hud.get_viewport_rect().size * 0.5 + Vector2(40.0, 0.0)
	hud._on_aim_assist_target_acquired(true, target_screen)
	assert_true(
		hud.is_processing(),
		"CrosshairHUD should enable _process() when a new assist target offset is set."
	)

	for _step: int in 60:
		if not hud.is_processing():
			break
		hud._process(0.05)

	assert_false(
		hud.is_processing(),
		"CrosshairHUD should stop _process() once offset converges within 0.05 squared pixels."
	)

	hud._on_aim_assist_target_acquired(true, target_screen)
	assert_false(
		hud.is_processing(),
		"Redundant signal with unchanged settled offset should not re-enable _process()."
	)


## Verifies right-stick radial deadzone and nonlinear response curve math.
func test_stick_deadzone_and_nonlinear_curve() -> void:
	var inside_dz: Vector2 = CameraController.evaluate_stick_vector(Vector2(0.1, 0.05))
	assert_eq(inside_dz, Vector2.ZERO, "Input inside radial deadzone must return ZERO.")

	var mid_stick: Vector2 = CameraController.evaluate_stick_vector(Vector2(0.575, 0.0))
	assert_almost_eq(
		mid_stick.x, 0.25, 0.01, "Halfway past deadzone should follow quadratic curve."
	)
	assert_almost_eq(mid_stick.y, 0.0, 0.001)

	var full_stick: Vector2 = CameraController.evaluate_stick_vector(Vector2(1.0, 0.0))
	assert_almost_eq(full_stick.x, 1.0, 0.001, "Full deflection should reach 1.0 magnitude.")


## Verifies right-stick look rotates camera, respects invert_y, terminal scaling, and clamps.
func test_handle_stick_input_rotation_invert_y_and_clamps() -> void:
	_controller.aim_assist_mode = 0
	_controller.invert_y = false
	_controller.gamepad_look_sensitivity = 100.0

	_controller.handle_stick_input(Vector2(1.0, 1.0), 0.1, false, false, 0.0)
	var expected_rad: float = deg_to_rad(10.0 * (1.0 / sqrt(2.0)))
	assert_almost_eq(_body.rotation.y, -expected_rad, 0.005, "Positive X should rotate yaw right.")
	assert_almost_eq(_head.rotation.x, -expected_rad, 0.005, "Positive Y should pitch down.")

	# Invert Y flips pitch direction.
	_body.rotation.y = 0.0
	_head.rotation.x = 0.0
	_controller.invert_y = true
	_controller.handle_stick_input(Vector2(0.0, 1.0), 0.1, false, false, 0.0)
	assert_almost_eq(_head.rotation.x, deg_to_rad(10.0), 0.005, "invert_y must flip stick pitch.")

	# Terminal mode halves angular speed.
	_body.rotation.y = 0.0
	_controller.invert_y = false
	_controller.handle_stick_input(Vector2(1.0, 0.0), 0.1, true, false, 0.0)
	assert_almost_eq(
		_body.rotation.y, -deg_to_rad(5.0), 0.005, "Terminal mode must halve stick yaw."
	)

	# Heavy lifting clamps head yaw to +-15 deg and pitch to [-15, 89] deg.
	_head.rotation = Vector3.ZERO
	_controller.handle_stick_input(Vector2(1.0, 1.0), 1.0, false, true, 0.0)
	assert_almost_eq(_head.rotation.y, deg_to_rad(-15.0), 0.005)
	assert_almost_eq(_head.rotation.x, deg_to_rad(-15.0), 0.005)


## Verifies right-stick look applies aim assist friction and adhesion identically to mouse look.
func test_stick_and_mouse_aim_assist_parity() -> void:
	_controller.aim_assist_mode = 2
	_controller.aim_assist_amount = 0.8
	_controller.invert_y = false
	_controller.set_mouse_sensitivity(1.0)
	_controller.gamepad_look_sensitivity = 100.0
	_camera.current = true

	var enemy: Node3D = Node3D.new()
	enemy.add_to_group(&"enemy")
	enemy.position = Vector3(0.4, 0.0, -10.0)
	add_child_autoqfree(enemy)

	_controller.update_camera(0.05, Vector2.ZERO, false, false, true, 0.0)
	assert_true(bool(_controller.get(&"_has_acquired_target")), "Enemy should be acquired.")

	# Measure mouse look delta of 5.0 deg yaw, 2.0 deg pitch.
	_body.rotation = Vector3.ZERO
	_head.rotation = Vector3.ZERO
	var mouse_ev: InputEventMouseMotion = InputEventMouseMotion.new()
	mouse_ev.relative = Vector2(5.0, 2.0)
	_controller.handle_mouse_input(mouse_ev, false, false, 0.0)
	var mouse_yaw: float = _body.rotation.y
	var mouse_pitch: float = _head.rotation.x

	# Apply identical 5.0 deg yaw, 2.0 deg pitch via stick look (unit vector * 5.38516 deg).
	_body.rotation = Vector3.ZERO
	_head.rotation = Vector3.ZERO
	var dir: Vector2 = Vector2(5.0, 2.0).normalized()
	var delta_for_exact_deg: float = Vector2(5.0, 2.0).length() / 100.0
	_controller.handle_stick_input(dir, delta_for_exact_deg, false, false, 0.0)
	var stick_yaw: float = _body.rotation.y
	var stick_pitch: float = _head.rotation.x

	assert_almost_eq(
		stick_yaw, mouse_yaw, 0.001, "Stick yaw must match mouse yaw under Full aim assist."
	)
	assert_almost_eq(
		stick_pitch, mouse_pitch, 0.001, "Stick pitch must match mouse pitch under Full aim assist."
	)
	assert_lt(
		absf(stick_yaw),
		deg_to_rad(5.0),
		"Aim assist friction should slow stick yaw relative to raw unassisted input."
	)


## Verifies FallbackPlayer and PlayerDrone rotate camera with right-stick and honor invert_y.
func test_fallback_player_and_drone_stick_look() -> void:
	var fallback: FallbackPlayer = FallbackPlayer.new()
	var fb_head: Node3D = Node3D.new()
	fb_head.name = "Head"
	var fb_cam: Camera3D = Camera3D.new()
	fb_cam.name = "Camera3D"
	fb_head.add_child(fb_cam)
	fallback.add_child(fb_head)
	add_child_autoqfree(fallback)

	fallback.invert_y = false
	fallback.apply_stick_look(Vector2(0.05, 0.05), 0.1)
	assert_almost_eq(fallback.rotation.y, 0.0, 0.0001, "FallbackPlayer must ignore deadzone input.")

	fallback.apply_stick_look(Vector2(1.0, 0.0), 0.1)
	assert_lt(fallback.rotation.y, -0.1, "FallbackPlayer must rotate yaw on right-stick X.")

	fallback.invert_y = true
	fallback.apply_stick_look(Vector2(0.0, 1.0), 0.1)
	assert_gt(fb_head.rotation.x, 0.1, "FallbackPlayer must honor invert_y on right-stick Y.")

	var drone: PlayerDrone = PlayerDrone.new()
	var pivot: Node3D = Node3D.new()
	pivot.name = "TiltPivot"
	var drone_cam: Camera3D = Camera3D.new()
	drone_cam.name = "DroneCamera"
	pivot.add_child(drone_cam)
	drone.add_child(pivot)
	var drone_hud: CanvasLayer = CanvasLayer.new()
	drone_hud.name = "DroneHUD"
	drone.add_child(drone_hud)
	var interact_comp: InteractComponent = InteractComponent.new()
	interact_comp.name = "InteractComponent"
	drone.add_child(interact_comp)
	add_child_autoqfree(drone)

	drone.invert_y = false
	drone.apply_stick_look(Vector2(0.05, 0.05), 0.1)
	assert_almost_eq(drone.rotation.y, 0.0, 0.0001, "PlayerDrone must ignore deadzone input.")

	drone.apply_stick_look(Vector2(1.0, 0.0), 0.1)
	assert_lt(drone.rotation.y, -0.1, "PlayerDrone must rotate yaw on right-stick X.")

	drone.invert_y = true
	drone.apply_stick_look(Vector2(0.0, 1.0), 0.1)
	assert_gt(drone.camera_pitch, 0.1, "PlayerDrone must honor invert_y on right-stick Y.")


## Verifies deadzone clamping and live GlobalSettings updates across all three camera controllers.
func test_gamepad_sensitivity_and_deadzone_live_updates_and_clamping() -> void:
	var saved_sens: float = GlobalSettings.get_setting_float(
		SettingsSchema.SECTION_CONTROLS,
		SettingsSchema.KEY_GAMEPAD_SENSITIVITY,
		SettingsSchema.DEFAULT_GAMEPAD_SENSITIVITY
	)
	var saved_dz: float = GlobalSettings.get_setting_float(
		SettingsSchema.SECTION_CONTROLS,
		SettingsSchema.KEY_GAMEPAD_DEADZONE,
		SettingsSchema.DEFAULT_GAMEPAD_DEADZONE
	)

	# Out-of-bounds deadzones must clamp to [0.05, 0.50] on load and live updates.
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_CONTROLS, SettingsSchema.KEY_GAMEPAD_SENSITIVITY, 2.0
	)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_CONTROLS, SettingsSchema.KEY_GAMEPAD_DEADZONE, 0.95
	)

	var fallback: FallbackPlayer = FallbackPlayer.new()
	var fb_head: Node3D = Node3D.new()
	fb_head.name = "Head"
	var fb_cam: Camera3D = Camera3D.new()
	fb_cam.name = "Camera3D"
	fb_head.add_child(fb_cam)
	fallback.add_child(fb_head)
	add_child_autoqfree(fallback)

	var drone: PlayerDrone = PlayerDrone.new()
	var pivot: Node3D = Node3D.new()
	pivot.name = "TiltPivot"
	var drone_cam: Camera3D = Camera3D.new()
	drone_cam.name = "DroneCamera"
	pivot.add_child(drone_cam)
	drone.add_child(pivot)
	var drone_hud: CanvasLayer = CanvasLayer.new()
	drone_hud.name = "DroneHUD"
	drone.add_child(drone_hud)
	var interact_comp: InteractComponent = InteractComponent.new()
	interact_comp.name = "InteractComponent"
	drone.add_child(interact_comp)
	add_child_autoqfree(drone)

	assert_almost_eq(
		_controller.gamepad_sensitivity_multiplier, 2.0, 0.001, "CameraController live sens update."
	)
	assert_almost_eq(
		_controller.gamepad_deadzone,
		SettingsSchema.MAX_GAMEPAD_DEADZONE,
		0.001,
		"CameraController must clamp deadzone upper bound to 0.50."
	)
	assert_almost_eq(
		fallback.gamepad_sensitivity_multiplier, 2.0, 0.001, "FallbackPlayer loads sensitivity."
	)
	assert_almost_eq(
		fallback.gamepad_deadzone,
		SettingsSchema.MAX_GAMEPAD_DEADZONE,
		0.001,
		"FallbackPlayer clamps loaded deadzone to 0.50."
	)
	assert_almost_eq(
		drone.gamepad_sensitivity_multiplier, 2.0, 0.001, "PlayerDrone loads sensitivity."
	)
	assert_almost_eq(
		drone.gamepad_deadzone,
		SettingsSchema.MAX_GAMEPAD_DEADZONE,
		0.001,
		"PlayerDrone clamps loaded deadzone to 0.50."
	)

	# Stick deflection of 0.40 is ignored under 0.50 deadzone on all three controllers.
	_controller.aim_assist_mode = 0
	_body.rotation = Vector3.ZERO
	_controller.handle_stick_input(Vector2(0.40, 0.0), 0.1, false, false, 0.0)
	assert_almost_eq(_body.rotation.y, 0.0, 0.0001)

	fallback.rotation = Vector3.ZERO
	fallback.apply_stick_look(Vector2(0.40, 0.0), 0.1)
	assert_almost_eq(fallback.rotation.y, 0.0, 0.0001)

	drone.rotation = Vector3.ZERO
	drone.apply_stick_look(Vector2(0.40, 0.0), 0.1)
	assert_almost_eq(drone.rotation.y, 0.0, 0.0001)

	# Lower-bound clamp to 0.05 and sensitivity scaling to 1.5x via live GlobalSettings update.
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_CONTROLS, SettingsSchema.KEY_GAMEPAD_DEADZONE, 0.01
	)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_CONTROLS, SettingsSchema.KEY_GAMEPAD_SENSITIVITY, 1.5
	)

	assert_almost_eq(
		_controller.gamepad_deadzone,
		SettingsSchema.MIN_GAMEPAD_DEADZONE,
		0.001,
		"CameraController clamps deadzone lower bound to 0.05."
	)
	assert_almost_eq(
		fallback.gamepad_deadzone,
		SettingsSchema.MIN_GAMEPAD_DEADZONE,
		0.001,
		"FallbackPlayer clamps deadzone lower bound to 0.05."
	)
	assert_almost_eq(
		drone.gamepad_deadzone,
		SettingsSchema.MIN_GAMEPAD_DEADZONE,
		0.001,
		"PlayerDrone clamps deadzone lower bound to 0.05."
	)

	# Verify sensitivity scaling at full deflection on all three controllers.
	_controller.gamepad_look_sensitivity = CameraController.GAMEPAD_LOOK_SPEED_DEG
	_body.rotation = Vector3.ZERO
	_controller.handle_stick_input(Vector2(1.0, 0.0), 0.1, false, false, 0.0)
	assert_almost_eq(
		_body.rotation.y,
		-deg_to_rad(CameraController.GAMEPAD_LOOK_SPEED_DEG * 1.5 * 0.1),
		0.005,
		"CameraController must scale 150 deg/s by sensitivity multiplier."
	)

	fallback.rotation = Vector3.ZERO
	fallback.apply_stick_look(Vector2(1.0, 0.0), 0.1)
	assert_almost_eq(
		fallback.rotation.y,
		-(2.5 * 1.5 * 0.1),
		0.005,
		"FallbackPlayer must scale 2.5 rad/s by sensitivity multiplier."
	)

	drone.rotation = Vector3.ZERO
	drone.apply_stick_look(Vector2(1.0, 0.0), 0.1)
	assert_almost_eq(
		drone.rotation.y,
		-(2.5 * 1.5 * 0.1),
		0.005,
		"PlayerDrone must scale 2.5 rad/s by sensitivity multiplier."
	)

	GlobalSettings.save_setting(
		SettingsSchema.SECTION_CONTROLS, SettingsSchema.KEY_GAMEPAD_SENSITIVITY, saved_sens
	)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_CONTROLS, SettingsSchema.KEY_GAMEPAD_DEADZONE, saved_dz
	)
