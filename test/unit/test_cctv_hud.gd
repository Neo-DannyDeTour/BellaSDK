## Unit tests for CCTV status HUD, active camera indicator, exit prompt,
## live input modality refresh, and zero-camera NO SIGNAL behavior.
extends GutTest

const CCTV_SCENE: PackedScene = preload("res://ui/CCTV.tscn")

var _saved_show_tutorials: bool = true
var _saved_modality: UIFocusManager.InputModality = UIFocusManager.InputModality.MOUSE
var _saved_last_was_gamepad: bool = false


func before_each() -> void:
	_saved_show_tutorials = GlobalSettings.get_setting_bool(
		SettingsSchema.SECTION_GAMEPLAY,
		SettingsSchema.KEY_SHOW_TUTORIALS,
		SettingsSchema.DEFAULT_SHOW_TUTORIALS
	)
	if is_instance_valid(UIFocusManager):
		_saved_modality = UIFocusManager.current_modality
		_saved_last_was_gamepad = UIFocusManager._last_input_was_gamepad
		UIFocusManager._last_input_was_gamepad = false
		UIFocusManager.set_input_modality(UIFocusManager.InputModality.MOUSE)


func after_each() -> void:
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_SHOW_TUTORIALS, _saved_show_tutorials
	)
	if is_instance_valid(UIFocusManager):
		UIFocusManager._last_input_was_gamepad = _saved_last_was_gamepad
		UIFocusManager.set_input_modality(_saved_modality)


func _create_camera_marker(marker_name: String, pos: Vector3) -> Node3D:
	var marker: Node3D = Node3D.new()
	marker.name = marker_name
	marker.position = pos
	add_child_autofree(marker)
	return marker


## Verifies active 1-based camera index updates across _cycle_camera() and skips null/freed entries.
func test_cctv_status_label_updates_active_camera_index_on_cycle() -> void:
	var cctv: CCTV = CCTV_SCENE.instantiate() as CCTV
	assert_not_null(cctv)

	var cam_a: Node3D = _create_camera_marker("CamA", Vector3(1.0, 2.0, 3.0))
	var cam_b: Node3D = _create_camera_marker("CamB", Vector3(4.0, 5.0, 6.0))
	var cam_freed: Node3D = Node3D.new()

	cctv.camera_locations = [cam_a, null, cam_freed, cam_b]
	cam_freed.free()
	add_child_autofree(cctv)

	assert_not_null(cctv.status_label)
	assert_eq(cctv.active_cam_idx, 0)
	assert_true(cctv.status_label.text.contains("CAM 1 / 2"))
	assert_true(cctv.tutorial_label.text.contains("Cameras Connected: 2"))

	cctv._cycle_camera()
	assert_eq(cctv.active_cam_idx, 3)
	assert_true(cctv.status_label.text.contains("CAM 2 / 2"))

	cctv._cycle_camera()
	assert_eq(cctv.active_cam_idx, 0)
	assert_true(cctv.status_label.text.contains("CAM 1 / 2"))

	# Out-of-bounds active_cam_idx is clamped safely to valid 1-based range.
	cctv.active_cam_idx = 99
	cctv._update_status_text()
	assert_true(cctv.status_label.text.contains("CAM 2 / 2"))


## Verifies both status_label and tutorial_label show the modality-aware interact exit keybind.
func test_cctv_exit_prompt_formatting_matches_input_helper() -> void:
	var cctv: CCTV = CCTV_SCENE.instantiate() as CCTV
	assert_not_null(cctv)
	var cam_a: Node3D = _create_camera_marker("CamExit", Vector3.ZERO)
	cctv.camera_locations = [cam_a]
	add_child_autofree(cctv)

	var expected_kb_exit: String = InputHelper.get_action_label_for_modality(
		&"interact", false, "E"
	)
	assert_true(
		cctv.status_label.text.contains("%s - Exit" % expected_kb_exit),
		"StatusLabel should include keyboard exit keybind."
	)
	assert_true(
		cctv.tutorial_label.text.contains("%s - Exit Terminal" % expected_kb_exit),
		"TutorialLabel should include keyboard exit keybind."
	)


## Verifies live UIFocusManager.input_modality_changed updates prompts and triggers viewport render.
func test_cctv_live_modality_change_updates_hud_and_viewport() -> void:
	var cctv: CCTV = CCTV_SCENE.instantiate() as CCTV
	assert_not_null(cctv)
	var cam_a: Node3D = _create_camera_marker("CamModality", Vector3.ZERO)
	cctv.camera_locations = [cam_a]
	add_child_autofree(cctv)

	assert_true(
		UIFocusManager.input_modality_changed.is_connected(cctv._on_input_modality_changed),
		"CCTV should subscribe to UIFocusManager.input_modality_changed on _ready()."
	)

	cctv.is_controlling = true
	cctv.camera_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED

	UIFocusManager._last_input_was_gamepad = true
	UIFocusManager.set_input_modality(UIFocusManager.InputModality.KEYBOARD_OR_GAMEPAD)

	var expected_pad_exit: String = InputHelper.get_action_label_for_modality(
		&"interact", true, "X"
	)
	assert_true(
		cctv.status_label.text.contains("%s - Exit" % expected_pad_exit),
		"StatusLabel should refresh to gamepad exit prompt live."
	)
	assert_true(
		cctv.tutorial_label.text.contains("%s - Exit Terminal" % expected_pad_exit),
		"TutorialLabel should refresh to gamepad exit prompt live."
	)
	assert_true(
		cctv.tutorial_label.text.contains("L-Stick - Move Camera"),
		"TutorialLabel should refresh move hint to gamepad live."
	)
	assert_eq(
		cctv.camera_vp.render_target_update_mode,
		SubViewport.UPDATE_ONCE,
		"Modality change while controlling should schedule immediate SubViewport redraw."
	)

	# Switch back to mouse/keyboard modality live.
	cctv.camera_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	UIFocusManager.set_input_modality(UIFocusManager.InputModality.MOUSE)
	var expected_kb_exit: String = InputHelper.get_action_label_for_modality(
		&"interact", false, "E"
	)
	assert_true(cctv.status_label.text.contains("%s - Exit" % expected_kb_exit))
	assert_true(cctv.tutorial_label.text.contains("WASD - Move Camera"))
	assert_eq(cctv.camera_vp.render_target_update_mode, SubViewport.UPDATE_ONCE)


## Verifies zero-camera terminals display NO SIGNAL with exit prompt, skip pan/zoom, and allow exit.
func test_cctv_zero_cameras_shows_no_signal_skips_pan_zoom_and_allows_exit() -> void:
	var cctv: CCTV = CCTV_SCENE.instantiate() as CCTV
	assert_not_null(cctv)
	cctv.camera_locations = []
	add_child_autofree(cctv)

	var expected_kb_exit: String = InputHelper.get_action_label_for_modality(
		&"interact", false, "E"
	)
	assert_true(cctv.status_label.text.contains("NO SIGNAL"))
	assert_true(cctv.status_label.text.contains(expected_kb_exit))

	cctv.is_controlling = true
	cctv._interaction_cooldown = 0.0
	cctv._sync_status_label_visibility()
	cctv._sync_tutorial_label_visibility()
	assert_true(cctv.status_label.visible)

	# Verify _process skips _handle_zoom when camera_locations is empty.
	var initial_fov: float = cctv.cctv_camera.fov
	cctv.target_fov = cctv.min_fov
	cctv._process(0.1)
	assert_almost_eq(
		cctv.cctv_camera.fov,
		initial_fov,
		0.001,
		"CCTV should skip zoom interpolation when no cameras are connected."
	)

	# Verify interact action still disconnects cleanly.
	var interact_ev: InputEventAction = InputEventAction.new()
	interact_ev.action = &"interact"
	interact_ev.pressed = true
	cctv._input(interact_ev)
	assert_false(cctv.is_controlling, "interact action must exit zero-camera CCTV terminal.")
	assert_false(cctv.status_label.visible, "StatusLabel must hide after exiting terminal.")


## Verifies status_label stays visible when Gameplay/show_tutorials is false while tutorial hides.
func test_cctv_status_label_independent_of_show_tutorials_setting() -> void:
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_SHOW_TUTORIALS, false
	)
	var cctv: CCTV = CCTV_SCENE.instantiate() as CCTV
	assert_not_null(cctv)
	var cam_a: Node3D = _create_camera_marker("CamVis", Vector3.ZERO)
	cctv.camera_locations = [cam_a]
	add_child_autofree(cctv)

	assert_false(cctv.status_label.visible)
	assert_false(cctv.tutorial_label.visible)

	cctv.is_controlling = true
	cctv._sync_status_label_visibility()
	cctv._sync_tutorial_label_visibility()
	assert_true(
		cctv.status_label.visible,
		"StatusLabel must stay visible when Gameplay/show_tutorials is false."
	)
	assert_false(
		cctv.tutorial_label.visible,
		"TutorialLabel must stay hidden when Gameplay/show_tutorials is false."
	)

	GlobalSettings.save_setting(
		SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_SHOW_TUTORIALS, true
	)
	assert_true(cctv.status_label.visible)
	assert_true(cctv.tutorial_label.visible)

	GlobalSettings.save_setting(
		SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_SHOW_TUTORIALS, false
	)
	assert_true(cctv.status_label.visible)
	assert_false(cctv.tutorial_label.visible)
