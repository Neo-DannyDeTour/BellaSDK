## Unit tests verifying action-driven input routing and focus integration across interactive flows.
class_name TestInteractiveInputRouting
extends GutTest

const MACHINE_LOCK_SCENE: PackedScene = preload("res://ui/machine_lock_ui.tscn")
const UI_KEYPAD_SCENE: PackedScene = preload("res://interactables/ui_keypad.tscn")
const UI_CIRCLE_KEYPAD_SCENE: PackedScene = preload("res://interactables/ui_circle_keypad.tscn")


## Resets shared input modality and focus history before each test.
func before_each() -> void:
	if is_instance_valid(UIFocusManager):
		UIFocusManager.clear_history()
		UIFocusManager.set_input_modality(UIFocusManager.InputModality.MOUSE)
	var vp: Viewport = get_viewport()
	if is_instance_valid(vp):
		var focus_owner: Control = vp.gui_get_focus_owner()
		if is_instance_valid(focus_owner):
			focus_owner.release_focus()


## Cleans up shared focus history after each test.
func after_each() -> void:
	if is_instance_valid(UIFocusManager):
		UIFocusManager.clear_history()
		UIFocusManager.set_input_modality(UIFocusManager.InputModality.MOUSE)


## Verifies pressing E in letter-mode MachineLockUI types E while cancel/gamepad abort.
func test_machine_lock_ui_letter_e_types_instead_of_abort() -> void:
	var lock_ui: MachineLockUI = MACHINE_LOCK_SCENE.instantiate() as MachineLockUI
	add_child_autofree(lock_ui)
	lock_ui.setup(true)
	watch_signals(lock_ui)

	var key_e: InputEventKey = InputEventKey.new()
	key_e.physical_keycode = KEY_E
	key_e.keycode = KEY_E
	key_e.pressed = true
	lock_ui._input(key_e)

	assert_signal_not_emitted(
		lock_ui, "aborted", "Pressing E in letter mode must not emit aborted."
	)
	assert_eq(lock_ui.labels[0].text, "E", "Pressing E in letter mode must enter E on wheel 0.")
	assert_eq(lock_ui.active_wheel, 1, "Typing E must advance active_wheel to wheel 1.")

	var joy_interact: InputEventJoypadButton = InputEventJoypadButton.new()
	joy_interact.button_index = JOY_BUTTON_X
	joy_interact.pressed = true
	lock_ui._input(joy_interact)
	assert_signal_emitted(
		lock_ui, "aborted", "Gamepad interact must continue to abort MachineLockUI."
	)


## Verifies LoadingScreen._abort_transition() focuses RetryButton and links neighbors.
func test_loading_screen_recovery_overlay_focus_and_neighbors() -> void:
	var loading: LoadingScreen = LoadingScreen.new()
	var visual_root: Control = Control.new()
	visual_root.name = "VisualRoot"
	var center: CenterContainer = CenterContainer.new()
	center.name = "CenterContainer"
	var anchor: Control = Control.new()
	anchor.name = "SpriteAnchor"
	var anim: AnimatedSprite2D = AnimatedSprite2D.new()
	anim.name = "AnimatedSprite2D"
	var bar: ProgressBar = ProgressBar.new()
	bar.name = "ProgressBar"
	var splash: TextureRect = TextureRect.new()
	splash.name = "StaticSplash"
	var audio: AudioStreamPlayer = AudioStreamPlayer.new()
	audio.name = "AudioStreamPlayer"

	anchor.add_child(anim)
	anchor.add_child(bar)
	center.add_child(anchor)
	visual_root.add_child(splash)
	visual_root.add_child(center)
	visual_root.add_child(audio)
	loading.add_child(visual_root)
	add_child_autofree(loading)

	loading._abort_transition("Simulated failure")
	assert_push_error_count(2, "LoadingScreen ready and abort should emit expected push_errors.")

	assert_not_null(loading._recovery_overlay, "Recovery overlay must be created on abort.")
	assert_true(loading._recovery_overlay.visible, "Recovery overlay must be visible on abort.")
	assert_not_null(loading._recovery_retry_button, "RetryButton must be tracked.")
	assert_not_null(loading._recovery_menu_button, "ReturnToMenuButton must be tracked.")
	assert_eq(
		get_viewport().gui_get_focus_owner(),
		loading._recovery_retry_button,
		"RetryButton must receive focus immediately on abort."
	)
	assert_eq(
		loading._recovery_retry_button.get_node(
			loading._recovery_retry_button.focus_neighbor_right
		),
		loading._recovery_menu_button,
		"RetryButton right focus neighbor must link to ReturnToMenuButton."
	)
	assert_eq(
		loading._recovery_menu_button.get_node(loading._recovery_menu_button.focus_neighbor_left),
		loading._recovery_retry_button,
		"ReturnToMenuButton left focus neighbor must link to RetryButton."
	)


## Verifies SceneTransition error overlay wires FOCUS_ALL, neighbors, and focuses RetryButton.
func test_scene_transition_error_overlay_focus_and_neighbors() -> void:
	var bad_path: String = "res://ui/does_not_exist_scene_focus_test.tscn"
	SceneTransition.change_scene_to_file(bad_path, 0.05)
	assert_push_error_count(1, "Missing scene path should emit expected push_error.")

	var overlay: Control = SceneTransition.get(&"_error_overlay") as Control
	var retry_btn: Button = SceneTransition.get(&"_error_retry_button") as Button
	var menu_btn: Button = SceneTransition.get(&"_error_return_button") as Button

	assert_not_null(overlay, "Error recovery overlay must be created on scene load failure.")
	assert_true(overlay.visible, "Error recovery overlay must be visible on failure.")
	assert_not_null(retry_btn, "RetryButton must be tracked on SceneTransition.")
	assert_not_null(menu_btn, "ReturnToMenuButton must be tracked on SceneTransition.")
	assert_eq(retry_btn.focus_mode, Control.FOCUS_ALL, "RetryButton must use FOCUS_ALL.")
	assert_eq(menu_btn.focus_mode, Control.FOCUS_ALL, "ReturnToMenuButton must use FOCUS_ALL.")
	assert_eq(
		get_viewport().gui_get_focus_owner(),
		retry_btn,
		"RetryButton must receive focus immediately via UIFocusManager on error."
	)
	assert_eq(
		retry_btn.get_node(retry_btn.focus_neighbor_right),
		menu_btn,
		"RetryButton right focus neighbor must link to ReturnToMenuButton."
	)
	assert_eq(
		retry_btn.get_node(retry_btn.focus_neighbor_left),
		menu_btn,
		"RetryButton left focus neighbor must link to ReturnToMenuButton."
	)
	assert_eq(
		menu_btn.get_node(menu_btn.focus_neighbor_left),
		retry_btn,
		"ReturnToMenuButton left focus neighbor must link to RetryButton."
	)
	assert_eq(
		menu_btn.get_node(menu_btn.focus_neighbor_right),
		retry_btn,
		"ReturnToMenuButton right focus neighbor must link to RetryButton."
	)

	SceneTransition.dismiss_error_overlay()


## Verifies UIKeypad FOCUS_ALL, digits/Backspace/Enter, and DoorKeypad SubViewport forwarding.
func test_ui_keypad_focus_digits_and_door_keypad_forwarding() -> void:
	var door_keypad: DoorKeypad = DoorKeypad.new()
	var sub_vp: SubViewport = SubViewport.new()
	sub_vp.name = "DoorKeypadSubViewport"
	sub_vp.size = Vector2i(512, 512)
	var mesh: MeshInstance3D = MeshInstance3D.new()
	mesh.name = "MeshInstance3D"
	var interact_comp: InteractComponent = InteractComponent.new()
	interact_comp.name = "InteractComponent"
	var audio: AudioStreamPlayer3D = AudioStreamPlayer3D.new()
	audio.name = "KeypadAudio"
	var transmitter: OutputTransmitter3D = OutputTransmitter3D.new()
	transmitter.name = "OutputTransmitter3D"

	door_keypad.add_child(mesh)
	door_keypad.add_child(sub_vp)
	door_keypad.add_child(interact_comp)
	door_keypad.add_child(audio)
	door_keypad.add_child(transmitter)
	door_keypad.ui_scene = UI_KEYPAD_SCENE
	door_keypad.valid_code = "1234"
	add_child_autofree(door_keypad)

	var keypad: UIKeypad = door_keypad.current_ui as UIKeypad
	assert_not_null(keypad, "DoorKeypad must instantiate UIKeypad inside SubViewport.")
	for child: Node in keypad.grid_container.get_children():
		if child is Button:
			var btn: Button = child as Button
			assert_eq(
				btn.focus_mode,
				Control.FOCUS_ALL,
				"UIKeypad button '%s' must keep FOCUS_ALL." % btn.name
			)

	var dummy_player: CharacterBody3D = CharacterBody3D.new()
	add_child_autofree(dummy_player)
	door_keypad._on_player_interacted(dummy_player)

	var first_btn: Button = keypad.grid_container.get_node("1") as Button
	var second_btn: Button = keypad.grid_container.get_node("2") as Button
	assert_eq(
		sub_vp.gui_get_focus_owner(),
		first_btn,
		"Interacting with DoorKeypad must focus button 1 inside SubViewport."
	)

	# Forward directional focus navigation (ui_right) into SubViewport
	var nav_right: InputEventAction = InputEventAction.new()
	nav_right.action = &"ui_right"
	nav_right.pressed = true
	door_keypad._unhandled_input(nav_right)
	assert_eq(
		sub_vp.gui_get_focus_owner(),
		second_btn,
		"Forwarding ui_right through DoorKeypad must move SubViewport focus to button 2."
	)

	watch_signals(keypad)
	watch_signals(door_keypad)

	# Forward digit keys 1, 2, 9, Backspace, 3, 4, Enter via DoorKeypad._unhandled_input
	for key_code: Key in [KEY_1, KEY_2, KEY_9, KEY_BACKSPACE, KEY_3, KEY_4]:
		var ev: InputEventKey = InputEventKey.new()
		ev.physical_keycode = key_code
		ev.keycode = key_code
		ev.pressed = true
		door_keypad._unhandled_input(ev)

	assert_eq(keypad.entered_code, "1234", "Forwarded digits and Backspace must produce '1234'.")

	var enter_ev: InputEventKey = InputEventKey.new()
	enter_ev.physical_keycode = KEY_ENTER
	enter_ev.keycode = KEY_ENTER
	enter_ev.pressed = true
	door_keypad._unhandled_input(enter_ev)

	assert_signal_emitted_with_parameters(keypad, "code_entered", ["1234"])
	assert_signal_emitted(door_keypad, "code_accepted")


## Verifies DoorKeypad remapped InputMap actions and gamepad stick edges for circle keypad.
func test_circle_timing_keypad_remapped_actions_gamepad_and_prompts() -> void:
	var original_forward: Array[InputEvent] = InputMap.action_get_events(&"forward")
	var remapped_i: InputEventKey = InputEventKey.new()
	remapped_i.physical_keycode = KEY_I
	remapped_i.keycode = KEY_I
	var pad_up: InputEventJoypadMotion = InputEventJoypadMotion.new()
	pad_up.axis = JOY_AXIS_LEFT_Y
	pad_up.axis_value = -1.0

	InputMap.action_erase_events(&"forward")
	InputMap.action_add_event(&"forward", remapped_i)
	InputMap.action_add_event(&"forward", pad_up)

	var door_keypad: DoorKeypad = DoorKeypad.new()
	var sub_vp: SubViewport = SubViewport.new()
	sub_vp.name = "DoorKeypadSubViewport"
	var mesh: MeshInstance3D = MeshInstance3D.new()
	mesh.name = "MeshInstance3D"
	var interact_comp: InteractComponent = InteractComponent.new()
	interact_comp.name = "InteractComponent"
	var audio: AudioStreamPlayer3D = AudioStreamPlayer3D.new()
	audio.name = "KeypadAudio"
	var transmitter: OutputTransmitter3D = OutputTransmitter3D.new()
	transmitter.name = "OutputTransmitter3D"

	door_keypad.add_child(mesh)
	door_keypad.add_child(sub_vp)
	door_keypad.add_child(interact_comp)
	door_keypad.add_child(audio)
	door_keypad.add_child(transmitter)
	door_keypad.ui_scene = UI_CIRCLE_KEYPAD_SCENE
	add_child_autofree(door_keypad)

	var circle_ui: UICircleTimingKeypad = door_keypad.current_ui as UICircleTimingKeypad
	assert_not_null(circle_ui, "DoorKeypad must instantiate UICircleTimingKeypad.")

	var dummy_player: CharacterBody3D = CharacterBody3D.new()
	add_child_autofree(dummy_player)
	door_keypad._on_player_interacted(dummy_player)

	# Force deterministic target and active_key = "W" (forward)
	circle_ui.active_key = "W"
	circle_ui.current_radius = circle_ui.target_radius
	circle_ui._refresh_prompt_display()

	# In keyboard mode, InputHelper resolves remapped key "I"
	var kb_label: String = InputHelper.get_action_label_for_modality(&"forward", false)
	assert_eq(kb_label, "I", "InputHelper must resolve remapped forward key to 'I'.")

	# Press remapped key I -> clears stage 1
	var press_i: InputEventKey = InputEventKey.new()
	press_i.physical_keycode = KEY_I
	press_i.keycode = KEY_I
	press_i.pressed = true
	door_keypad._unhandled_input(press_i)
	assert_eq(circle_ui.current_stage, 1, "Remapped forward key I must register timing hit.")

	# Switch modality to gamepad and verify prompt updates to gamepad label
	var joy_btn: InputEventJoypadButton = InputEventJoypadButton.new()
	joy_btn.button_index = JOY_BUTTON_A
	joy_btn.pressed = true
	UIFocusManager._input(joy_btn)

	circle_ui.active_key = "W"
	circle_ui.current_radius = circle_ui.target_radius
	circle_ui._refresh_prompt_display()
	assert_true(circle_ui.prompt_icon.visible, "Gamepad prompt must display procedural badge icon.")
	assert_not_null(
		circle_ui.prompt_icon.texture, "Gamepad prompt icon must have a procedural badge texture."
	)
	assert_eq(circle_ui.prompt_label.text, "L-Stick Up", "Gamepad prompt must show L-Stick Up.")

	# Analog stick edge detection: first deflection triggers hit, held deflection does not double-fire
	var stick_up: InputEventJoypadMotion = InputEventJoypadMotion.new()
	stick_up.axis = JOY_AXIS_LEFT_Y
	stick_up.axis_value = -0.8
	door_keypad._unhandled_input(stick_up)
	assert_eq(circle_ui.current_stage, 2, "Gamepad left stick up edge must register timing hit.")

	var stage_before_hold: int = circle_ui.current_stage
	door_keypad._unhandled_input(stick_up)
	assert_eq(
		circle_ui.current_stage,
		stage_before_hold,
		"Held analog stick must not trigger duplicate edges before release."
	)

	# Restore original InputMap binding for forward
	InputMap.action_erase_events(&"forward")
	for ev: InputEvent in original_forward:
		InputMap.action_add_event(&"forward", ev)


## Verifies NoteReader zoom action, scaling, reset, invert, and modality instructions.
func test_note_reader_non_mouse_controls_and_instructions() -> void:
	var reader: NoteReader = NoteReader.new()
	add_child_autofree(reader)

	var dummy_note: Node3D = Node3D.new()
	add_child_autofree(dummy_note)
	var dummy_player: CharacterBody3D = CharacterBody3D.new()
	add_child_autofree(dummy_player)

	reader.open_note(dummy_note, "Test note text", dummy_player)
	assert_false(reader._is_glass_active, "Magnifying glass should start inactive.")

	# Toggle magnification using zoom action (gamepad R3 / action event)
	var zoom_ev: InputEventAction = InputEventAction.new()
	zoom_ev.action = &"zoom"
	zoom_ev.pressed = true
	reader._input(zoom_ev)
	assert_true(reader._is_glass_active, "zoom action must activate 3D magnifying glass.")

	# Scale zoom via gamepad RB and LB
	var initial_zoom: float = reader._current_zoom
	var rb_ev: InputEventJoypadButton = InputEventJoypadButton.new()
	rb_ev.button_index = JOY_BUTTON_RIGHT_SHOULDER
	rb_ev.pressed = true
	reader._input(rb_ev)
	assert_gt(reader._current_zoom, initial_zoom, "RB must increase NoteReader zoom.")

	var lb_ev: InputEventJoypadButton = InputEventJoypadButton.new()
	lb_ev.button_index = JOY_BUTTON_LEFT_SHOULDER
	lb_ev.pressed = true
	reader._input(lb_ev)
	assert_almost_eq(reader._current_zoom, initial_zoom, 0.001, "LB must decrease NoteReader zoom.")

	# Reset rotation via KEY_R and invert axes via KEY_I
	reader._target_rot = Vector2(1.0, 1.0)
	var key_r: InputEventKey = InputEventKey.new()
	key_r.physical_keycode = KEY_R
	key_r.keycode = KEY_R
	key_r.pressed = true
	reader._input(key_r)
	assert_eq(reader._target_rot, Vector2.ZERO, "KEY_R must reset note rotation.")

	var key_i: InputEventKey = InputEventKey.new()
	key_i.physical_keycode = KEY_I
	key_i.keycode = KEY_I
	key_i.pressed = true
	reader._input(key_i)
	assert_true(reader._is_inverted, "KEY_I must toggle axis inversion.")

	# Verify gamepad instruction text omits mouse-only prompts
	var joy_ev: InputEventJoypadButton = InputEventJoypadButton.new()
	joy_ev.button_index = JOY_BUTTON_A
	joy_ev.pressed = true
	UIFocusManager._input(joy_ev)
	reader._update_instruction_text()
	assert_false(
		reader._instruction_label.text.contains("Double L-Click"),
		"Gamepad instructions must not show mouse-only double-click hints."
	)
	assert_true(
		reader._instruction_label.text.contains("L-Stick"),
		"Gamepad instructions must reference controller controls."
	)

	reader.close_note()


## Verifies NoteReader uses zoom action and keyboard +/- scaling for its 3D magnifying glass.
func test_note_reader_zoom_action_and_keyboard_scaling() -> void:
	var reader: NoteReader = NoteReader.new()
	add_child_autofree(reader)

	var dummy_note: Node3D = Node3D.new()
	add_child_autofree(dummy_note)
	var dummy_player: CharacterBody3D = CharacterBody3D.new()
	add_child_autofree(dummy_player)

	reader.open_note(dummy_note, "note", dummy_player)
	var zoom_ev: InputEventAction = InputEventAction.new()
	zoom_ev.action = &"zoom"
	zoom_ev.pressed = true
	reader._input(zoom_ev)
	assert_true(reader._is_glass_active, "zoom action must activate NoteReader magnifying glass.")
	assert_true(reader._zoomed_mesh_instance.visible, "Zoomed mesh must show when glass activates.")

	var start_zoom: float = reader._current_zoom
	var start_radius: float = reader._current_radius
	var key_plus: InputEventKey = InputEventKey.new()
	key_plus.physical_keycode = KEY_EQUAL
	key_plus.keycode = KEY_EQUAL
	key_plus.pressed = true
	reader._input(key_plus)
	assert_gt(reader._current_zoom, start_zoom, "KEY_EQUAL must scale NoteReader zoom in.")
	assert_gt(reader._current_radius, start_radius, "KEY_EQUAL must grow NoteReader aperture.")

	var key_minus: InputEventKey = InputEventKey.new()
	key_minus.physical_keycode = KEY_MINUS
	key_minus.keycode = KEY_MINUS
	key_minus.pressed = true
	reader._input(key_minus)
	assert_almost_eq(
		reader._current_zoom, start_zoom, 0.001, "KEY_MINUS must scale NoteReader zoom out."
	)
	assert_almost_eq(
		reader._current_radius, start_radius, 0.001, "KEY_MINUS must shrink NoteReader aperture."
	)

	reader.close_note()


## Verifies CCTV accepts keyboard and gamepad zoom-in/zoom-out inputs alongside mouse wheel.
func test_cctv_keyboard_and_gamepad_zoom() -> void:
	var cctv: CCTV = CCTV.new()
	var screen_mesh: MeshInstance3D = MeshInstance3D.new()
	screen_mesh.name = "ScreenMesh"
	screen_mesh.mesh = QuadMesh.new()
	var interact_comp: Node = Node.new()
	interact_comp.name = "InteractComponent"
	var vp: SubViewport = SubViewport.new()
	vp.name = "CCTVViewport"
	var cam: Camera3D = Camera3D.new()
	cam.name = "CCTVCamera"
	var canvas: CanvasLayer = CanvasLayer.new()
	canvas.name = "CanvasLayer"
	var margin: MarginContainer = MarginContainer.new()
	margin.name = "MarginContainer"
	var tut_label: Label = Label.new()
	tut_label.name = "TutorialLabel"

	margin.add_child(tut_label)
	canvas.add_child(margin)
	vp.add_child(cam)
	vp.add_child(canvas)
	cctv.add_child(screen_mesh)
	cctv.add_child(interact_comp)
	cctv.add_child(vp)
	add_child_autofree(cctv)

	cctv.is_controlling = true
	cctv.target_fov = 60.0

	var key_in: InputEventKey = InputEventKey.new()
	key_in.physical_keycode = KEY_EQUAL
	key_in.keycode = KEY_EQUAL
	key_in.pressed = true
	cctv._input(key_in)
	assert_lt(cctv.target_fov, 60.0, "Keyboard zoom-in must decrease CCTV target_fov.")

	var rb_in: InputEventJoypadButton = InputEventJoypadButton.new()
	rb_in.button_index = JOY_BUTTON_RIGHT_SHOULDER
	rb_in.pressed = true
	var fov_after_kb: float = cctv.target_fov
	cctv._input(rb_in)
	assert_lt(cctv.target_fov, fov_after_kb, "Gamepad RB must decrease CCTV target_fov.")

	var lb_out: InputEventJoypadButton = InputEventJoypadButton.new()
	lb_out.button_index = JOY_BUTTON_LEFT_SHOULDER
	lb_out.pressed = true
	cctv._input(lb_out)
	assert_almost_eq(
		cctv.target_fov, fov_after_kb, 0.001, "Gamepad LB must increase CCTV target_fov."
	)


## Verifies non-echo ui_cancel closes NoteReader without opening pause and preserves interact exit.
func test_note_reader_ui_cancel_closes_and_blocks_pause() -> void:
	var saved_mouse_mode: Input.MouseMode = Input.mouse_mode
	var menu_controller: SystemMenuController = SystemMenuController.new()
	menu_controller.menu_scene = null
	add_child_autofree(menu_controller)

	var reader: NoteReader = NoteReader.new()
	add_child_autofree(reader)

	var dummy_note: Node3D = Node3D.new()
	add_child_autofree(dummy_note)
	var dummy_player: CharacterBody3D = CharacterBody3D.new()
	add_child_autofree(dummy_player)

	reader.open_note(dummy_note, "Test note", dummy_player)
	assert_true(reader._is_reading, "NoteReader should be actively reading.")

	var echo_esc: InputEventKey = InputEventKey.new()
	echo_esc.physical_keycode = KEY_ESCAPE
	echo_esc.keycode = KEY_ESCAPE
	echo_esc.pressed = true
	echo_esc.echo = true
	get_viewport().push_input(echo_esc)
	assert_true(reader._is_reading, "Echo ui_cancel must not close NoteReader.")
	assert_false(menu_controller.is_paused, "Echo ui_cancel must not open pause menu.")

	var esc_ev: InputEventKey = InputEventKey.new()
	esc_ev.physical_keycode = KEY_ESCAPE
	esc_ev.keycode = KEY_ESCAPE
	esc_ev.pressed = true
	get_viewport().push_input(esc_ev)
	assert_false(reader._is_reading, "Escape must close NoteReader.")
	assert_false(menu_controller.is_paused, "Closing NoteReader with Escape must not pause game.")
	assert_false(get_tree().paused, "Scene tree must remain unpaused after closing note.")

	reader.open_note(dummy_note, "Test note 2", dummy_player)
	var cancel_action_ev: InputEventAction = InputEventAction.new()
	cancel_action_ev.action = &"ui_cancel"
	cancel_action_ev.pressed = true
	get_viewport().push_input(cancel_action_ev)
	assert_false(reader._is_reading, "ui_cancel action must close NoteReader.")
	assert_false(
		menu_controller.is_paused, "Closing NoteReader with ui_cancel action must not pause."
	)

	reader.open_note(dummy_note, "Test note 3", dummy_player)
	var interact_ev: InputEventAction = InputEventAction.new()
	interact_ev.action = &"interact"
	interact_ev.pressed = true
	get_viewport().push_input(interact_ev)
	assert_false(reader._is_reading, "Interact action must continue to close NoteReader.")
	Input.mouse_mode = saved_mouse_mode


## Verifies non-echo ui_cancel disconnects CCTV without opening pause even during cooldown.
func test_cctv_ui_cancel_disconnects_and_blocks_pause() -> void:
	var saved_mouse_mode: Input.MouseMode = Input.mouse_mode
	var menu_controller: SystemMenuController = SystemMenuController.new()
	menu_controller.menu_scene = null
	add_child_autofree(menu_controller)

	var cctv: CCTV = CCTV.new()
	var screen_mesh: MeshInstance3D = MeshInstance3D.new()
	screen_mesh.name = "ScreenMesh"
	screen_mesh.mesh = QuadMesh.new()
	var interact_comp: Node = Node.new()
	interact_comp.name = "InteractComponent"
	var vp: SubViewport = SubViewport.new()
	vp.name = "CCTVViewport"
	var cam: Camera3D = Camera3D.new()
	cam.name = "CCTVCamera"
	var canvas: CanvasLayer = CanvasLayer.new()
	canvas.name = "CanvasLayer"
	var margin: MarginContainer = MarginContainer.new()
	margin.name = "MarginContainer"
	var tut_label: Label = Label.new()
	tut_label.name = "TutorialLabel"

	margin.add_child(tut_label)
	canvas.add_child(margin)
	vp.add_child(cam)
	vp.add_child(canvas)
	cctv.add_child(screen_mesh)
	cctv.add_child(interact_comp)
	cctv.add_child(vp)
	add_child_autofree(cctv)

	cctv.is_controlling = true
	cctv._interaction_cooldown = 0.3

	var echo_esc: InputEventKey = InputEventKey.new()
	echo_esc.physical_keycode = KEY_ESCAPE
	echo_esc.keycode = KEY_ESCAPE
	echo_esc.pressed = true
	echo_esc.echo = true
	get_viewport().push_input(echo_esc)
	assert_true(cctv.is_controlling, "Echo ui_cancel must not disconnect CCTV.")
	assert_false(menu_controller.is_paused, "Echo ui_cancel must not open pause menu.")

	var esc_ev: InputEventKey = InputEventKey.new()
	esc_ev.physical_keycode = KEY_ESCAPE
	esc_ev.keycode = KEY_ESCAPE
	esc_ev.pressed = true
	get_viewport().push_input(esc_ev)
	assert_false(cctv.is_controlling, "Escape must disconnect from CCTV.")
	assert_false(menu_controller.is_paused, "Disconnecting CCTV with Escape must not pause game.")
	assert_false(get_tree().paused, "Scene tree must remain unpaused after exiting CCTV.")

	cctv.is_controlling = true
	var cancel_action_ev: InputEventAction = InputEventAction.new()
	cancel_action_ev.action = &"ui_cancel"
	cancel_action_ev.pressed = true
	get_viewport().push_input(cancel_action_ev)
	assert_false(cctv.is_controlling, "ui_cancel action must disconnect from CCTV.")
	assert_false(
		menu_controller.is_paused, "Disconnecting CCTV with ui_cancel action must not pause."
	)
	Input.mouse_mode = saved_mouse_mode


## Verifies non-echo exit exits PlayerDrone cleanly without opening pause, while Gamepad B does not.
func test_player_drone_exit_action_exits_and_gamepad_b_stays_possessed() -> void:
	var saved_mouse_mode: Input.MouseMode = Input.mouse_mode
	var saved_exit_events: Array[InputEvent] = InputMap.action_get_events(&"exit").duplicate()
	var menu_controller: SystemMenuController = SystemMenuController.new()
	menu_controller.menu_scene = null
	add_child_autofree(menu_controller)

	var drone: PlayerDrone = PlayerDrone.new()
	var tilt_pivot: Node3D = Node3D.new()
	tilt_pivot.name = "TiltPivot"
	var drone_cam: Camera3D = Camera3D.new()
	drone_cam.name = "DroneCamera"
	tilt_pivot.add_child(drone_cam)
	var interact_comp: InteractComponent = InteractComponent.new()
	interact_comp.name = "InteractComponent"
	var hud: CanvasLayer = CanvasLayer.new()
	hud.name = "DroneHUD"
	drone.add_child(tilt_pivot)
	drone.add_child(interact_comp)
	drone.add_child(hud)
	add_child_autofree(drone)

	drone.possess_drone()
	assert_true(drone.is_possessed, "Drone should be possessed.")
	assert_true(drone.camera.current, "Drone camera should be active while possessed.")

	# Gamepad B (crouch/descend) and ui_cancel must neither exit the drone nor pause.
	var joy_b: InputEventJoypadButton = InputEventJoypadButton.new()
	joy_b.button_index = JOY_BUTTON_B
	joy_b.pressed = true
	get_viewport().push_input(joy_b)
	assert_true(drone.is_possessed, "Gamepad B descent press must not exit PlayerDrone.")
	assert_false(menu_controller.is_paused, "Gamepad B in PlayerDrone must not open pause menu.")

	var cancel_action_ev: InputEventAction = InputEventAction.new()
	cancel_action_ev.action = &"ui_cancel"
	cancel_action_ev.pressed = true
	get_viewport().push_input(cancel_action_ev)
	assert_true(drone.is_possessed, "ui_cancel action must not exit PlayerDrone.")
	assert_false(menu_controller.is_paused, "ui_cancel in PlayerDrone must not open pause menu.")

	var echo_esc: InputEventKey = InputEventKey.new()
	echo_esc.physical_keycode = KEY_ESCAPE
	echo_esc.keycode = KEY_ESCAPE
	echo_esc.pressed = true
	echo_esc.echo = true
	get_viewport().push_input(echo_esc)
	assert_true(drone.is_possessed, "Echo exit must not exit PlayerDrone.")
	assert_false(menu_controller.is_paused, "Echo exit must not open pause menu.")

	var esc_ev: InputEventKey = InputEventKey.new()
	esc_ev.physical_keycode = KEY_ESCAPE
	esc_ev.keycode = KEY_ESCAPE
	esc_ev.pressed = true
	get_viewport().push_input(esc_ev)
	assert_false(drone.is_possessed, "Escape must exit PlayerDrone.")
	assert_false(drone.camera.current, "Drone camera must be deactivated on exit.")
	assert_false(drone.drone_hud.visible, "Drone HUD must hide on exit.")
	assert_false(menu_controller.is_paused, "Exiting drone with Escape must not pause game.")
	assert_false(get_tree().paused, "Scene tree must remain unpaused after exiting drone.")

	drone.possess_drone()
	var joy_start: InputEventJoypadButton = InputEventJoypadButton.new()
	joy_start.button_index = JOY_BUTTON_START
	joy_start.pressed = true
	get_viewport().push_input(joy_start)
	assert_false(drone.is_possessed, "Gamepad Start must exit PlayerDrone.")
	assert_false(menu_controller.is_paused, "Exiting drone with Gamepad Start must not pause.")

	# Custom remapped exit key exits the drone without pausing; unbound Escape does not.
	InputMap.action_erase_events(&"exit")
	var custom_key: InputEventKey = InputEventKey.new()
	custom_key.physical_keycode = KEY_P
	custom_key.keycode = KEY_P
	InputMap.action_add_event(&"exit", custom_key)

	drone.possess_drone()
	get_viewport().push_input(esc_ev)
	assert_true(drone.is_possessed, "Unbound Escape must not exit PlayerDrone after remap.")

	var custom_press: InputEventKey = InputEventKey.new()
	custom_press.physical_keycode = KEY_P
	custom_press.keycode = KEY_P
	custom_press.pressed = true
	get_viewport().push_input(custom_press)
	assert_false(drone.is_possessed, "Custom remapped exit key must exit PlayerDrone.")
	assert_false(
		menu_controller.is_paused, "Exiting drone with custom remapped exit must not pause."
	)

	InputMap.action_erase_events(&"exit")
	for ev: InputEvent in saved_exit_events:
		InputMap.action_add_event(&"exit", ev)
	Input.mouse_mode = saved_mouse_mode


## Verifies remapped exit closes modal overlays cleanly without opening pause underneath.
func test_modal_overlays_consume_remapped_exit_without_pausing() -> void:
	var saved_mouse_mode: Input.MouseMode = Input.mouse_mode
	var saved_exit_events: Array[InputEvent] = InputMap.action_get_events(&"exit").duplicate()
	InputMap.action_erase_events(&"exit")
	var custom_key: InputEventKey = InputEventKey.new()
	custom_key.physical_keycode = KEY_P
	custom_key.keycode = KEY_P
	InputMap.action_add_event(&"exit", custom_key)

	var menu_controller: SystemMenuController = SystemMenuController.new()
	menu_controller.menu_scene = null
	add_child_autofree(menu_controller)

	var custom_press: InputEventKey = InputEventKey.new()
	custom_press.physical_keycode = KEY_P
	custom_press.keycode = KEY_P
	custom_press.pressed = true

	# 1. NoteReader
	var reader: NoteReader = NoteReader.new()
	add_child_autofree(reader)
	var dummy_note: Node3D = Node3D.new()
	add_child_autofree(dummy_note)
	var dummy_player: CharacterBody3D = CharacterBody3D.new()
	add_child_autofree(dummy_player)
	reader.open_note(dummy_note, "Remap note", dummy_player)
	get_viewport().push_input(custom_press)
	assert_false(reader._is_reading, "Remapped exit key must close NoteReader.")
	assert_false(menu_controller.is_paused, "Closing NoteReader with remapped exit must not pause.")

	# 2. CCTV
	var cctv: CCTV = CCTV.new()
	var screen_mesh: MeshInstance3D = MeshInstance3D.new()
	screen_mesh.name = "ScreenMesh"
	screen_mesh.mesh = QuadMesh.new()
	var interact_comp: Node = Node.new()
	interact_comp.name = "InteractComponent"
	var vp: SubViewport = SubViewport.new()
	vp.name = "CCTVViewport"
	var cam: Camera3D = Camera3D.new()
	cam.name = "CCTVCamera"
	var canvas: CanvasLayer = CanvasLayer.new()
	canvas.name = "CanvasLayer"
	var margin: MarginContainer = MarginContainer.new()
	margin.name = "MarginContainer"
	var tut_label: Label = Label.new()
	tut_label.name = "TutorialLabel"
	margin.add_child(tut_label)
	canvas.add_child(margin)
	vp.add_child(cam)
	vp.add_child(canvas)
	cctv.add_child(screen_mesh)
	cctv.add_child(interact_comp)
	cctv.add_child(vp)
	add_child_autofree(cctv)
	cctv.is_controlling = true
	get_viewport().push_input(custom_press)
	assert_false(cctv.is_controlling, "Remapped exit key must disconnect CCTV.")
	assert_false(menu_controller.is_paused, "Disconnecting CCTV with remapped exit must not pause.")

	# 3. MachineLockUI
	var lock_ui: MachineLockUI = MachineLockUI.new()
	add_child_autofree(lock_ui)
	watch_signals(lock_ui)
	get_viewport().push_input(custom_press)
	assert_signal_emitted(lock_ui, "aborted", "Remapped exit key must abort MachineLockUI.")
	assert_false(
		menu_controller.is_paused, "Aborting MachineLockUI with remapped exit must not pause."
	)
	lock_ui.set_process_input(false)

	# 4. InGameConsole
	var saved_console_visible: bool = InGameConsole.visible
	InGameConsole.visible = true
	get_viewport().push_input(custom_press)
	assert_false(InGameConsole.visible, "Remapped exit key must close InGameConsole.")
	assert_false(
		menu_controller.is_paused, "Closing InGameConsole with remapped exit must not pause."
	)
	InGameConsole.visible = saved_console_visible

	InputMap.action_erase_events(&"exit")
	for ev: InputEvent in saved_exit_events:
		InputMap.action_add_event(&"exit", ev)
	Input.mouse_mode = saved_mouse_mode
