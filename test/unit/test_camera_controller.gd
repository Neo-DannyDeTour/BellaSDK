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
