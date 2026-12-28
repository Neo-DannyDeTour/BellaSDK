## Unit tests for FallbackStarterBanner layer ordering, pause visibility,
## cursor-gated actions, dismiss hotkey, dynamic InputHelper hints, and cancel copy.
class_name TestFallbackBanner
extends GutTest

const SDK_STARTER_SCENE_PATH: String = "res://levels/sdk_starter.tscn"
const FALLBACK_BLOCKOUT_SCENE_PATH: String = "res://levels/fallback_blockout.tscn"
const MAIN_MENU_SCENE_PATH: String = "res://ui/main_menu.tscn"

var _initial_paused: bool = false
var _initial_mouse_mode: Input.MouseMode = Input.MOUSE_MODE_VISIBLE
var _initial_current_scene: Node = null
var _root_test_nodes: Array[Node] = []
var _saved_actions: Dictionary[StringName, Array] = {}


## Subclass of [MainMenu] overriding asset detection and external URL opening for tests.
class MockAssetMainMenu:
	extends MainMenu

	var simulate_full_assets: bool = false
	var opened_urls: Array[String] = []

	func _has_full_production_assets() -> bool:
		return simulate_full_assets

	func _open_external_url(url: String) -> Error:
		opened_urls.append(url)
		return OK


## Subclass of [FallbackPlayer] simulating captured mouse mode deterministically in headless tests.
class MockCursorFallbackPlayer:
	extends FallbackPlayer

	var simulated_mouse_mode: Input.MouseMode = Input.MOUSE_MODE_CAPTURED

	func _get_mouse_mode() -> Input.MouseMode:
		return simulated_mouse_mode

	func _set_mouse_mode(mode: Input.MouseMode) -> void:
		simulated_mouse_mode = mode
		Input.mouse_mode = mode


## Subclass of SceneTransition overriding asset detection and external URL opening for tests.
class MockAssetSceneTransition:
	extends "res://core/scene_transition.gd"

	var simulate_full_assets: bool = false
	var opened_urls: Array[String] = []

	func _has_full_production_assets() -> bool:
		return simulate_full_assets

	func _open_external_url(url: String) -> Error:
		opened_urls.append(url)
		return OK


func before_each() -> void:
	_initial_paused = get_tree().paused
	_initial_mouse_mode = Input.mouse_mode
	_initial_current_scene = get_tree().current_scene
	_root_test_nodes.clear()
	_saved_actions.clear()
	SceneTransition.dismiss_error_overlay()
	SceneTransition.dismiss_escape_overlay(false)
	LoadingScreen.is_transition_active = false
	get_tree().paused = false


func after_each() -> void:
	SceneTransition.dismiss_error_overlay()
	SceneTransition.dismiss_escape_overlay(false)
	LoadingScreen.is_transition_active = false
	for action: StringName in _saved_actions.keys():
		if InputMap.has_action(action):
			InputMap.action_erase_events(action)
			var events: Array = _saved_actions[action]
			for ev: Variant in events:
				if ev is InputEvent:
					InputMap.action_add_event(action, ev as InputEvent)
	_saved_actions.clear()
	get_tree().paused = _initial_paused
	get_tree().current_scene = _initial_current_scene
	for node: Node in _root_test_nodes:
		if is_instance_valid(node):
			node.queue_free()
	_root_test_nodes.clear()
	Input.mouse_mode = _initial_mouse_mode


func _mount_as_current_scene(node: Node) -> void:
	get_tree().root.add_child(node)
	_root_test_nodes.append(node)
	get_tree().current_scene = node


func _backup_action(action: StringName) -> void:
	if _saved_actions.has(action):
		return
	if InputMap.has_action(action):
		_saved_actions[action] = InputMap.action_get_events(action).duplicate()


func _rebind_action_to_key(action: StringName, keycode: Key) -> void:
	_backup_action(action)
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	InputMap.action_erase_events(action)
	var ev: InputEventKey = InputEventKey.new()
	ev.keycode = keycode
	ev.physical_keycode = keycode
	InputMap.action_add_event(action, ev)


func _create_banner() -> FallbackStarterBanner:
	var banner: FallbackStarterBanner = FallbackStarterBanner.new()
	add_child_autofree(banner)
	return banner


## Verifies layer sits above gameplay HUD and below MainMenu (layer 100) with PROCESS_MODE_ALWAYS.
func test_layer_ordering_and_process_mode() -> void:
	var banner: FallbackStarterBanner = _create_banner()
	assert_eq(banner.layer, 10, "FallbackStarterBanner should use layer 10.")
	assert_lt(banner.layer, 100, "FallbackStarterBanner must draw below MainMenu (layer 100).")
	assert_gt(banner.layer, 0, "FallbackStarterBanner must draw above default gameplay HUD.")
	assert_eq(
		banner.process_mode,
		Node.PROCESS_MODE_ALWAYS,
		"FallbackStarterBanner must keep PROCESS_MODE_ALWAYS to react to pause changes.",
	)


## Verifies BannerMargin hides on pause, reappears on unpause, and stays hidden if dismissed first.
func test_pause_visibility_and_dismissal_persistence() -> void:
	var banner: FallbackStarterBanner = _create_banner()
	var margin: MarginContainer = banner.get_node("BannerMargin") as MarginContainer
	assert_not_null(margin, "BannerMargin child must exist.")
	assert_true(margin.visible, "BannerMargin should be visible initially while unpaused.")

	get_tree().paused = true
	banner._process(0.0)
	assert_false(margin.visible, "BannerMargin must hide while SceneTree is paused.")

	get_tree().paused = false
	banner._process(0.0)
	assert_true(margin.visible, "BannerMargin should reappear on unpause when not dismissed.")

	# Dismiss before pausing and confirm unpausing keeps the banner hidden.
	var hide_buttons: Array[Node] = banner.find_children("", "Button", true, false)
	var clicked: bool = false
	for btn_node: Node in hide_buttons:
		var btn: Button = btn_node as Button
		if btn != null and btn.text == "Hide":
			btn.pressed.emit()
			clicked = true
			break
	assert_true(clicked, "Hide button should exist inside FallbackStarterBanner.")
	assert_true(banner.is_dismissed(), "Clicking Hide should mark banner as dismissed.")
	assert_false(margin.visible, "Clicking Hide should hide BannerMargin.")

	get_tree().paused = true
	banner._process(0.0)
	assert_false(margin.visible, "Dismissed banner must stay hidden during pause.")

	get_tree().paused = false
	banner._process(0.0)
	assert_false(
		margin.visible,
		"Dismissed banner must remain hidden after resuming gameplay until toggled again.",
	)


## Verifies ActionsRow is only shown when Input.mouse_mode is MOUSE_MODE_VISIBLE.
func test_actions_row_gated_on_cursor_visibility() -> void:
	var banner: FallbackStarterBanner = _create_banner()
	var actions_row: HBoxContainer = banner.find_child("ActionsRow", true, false) as HBoxContainer
	assert_not_null(actions_row, "ActionsRow child must exist.")

	banner.update_actions_visibility(Input.MOUSE_MODE_CAPTURED)
	assert_false(
		actions_row.visible,
		"ActionsRow must be hidden while mouse is captured so buttons are not unclickable.",
	)

	banner.update_actions_visibility(Input.MOUSE_MODE_CONFINED_HIDDEN)
	assert_false(
		actions_row.visible,
		"ActionsRow must stay hidden when cursor is not MOUSE_MODE_VISIBLE.",
	)

	banner.update_actions_visibility(Input.MOUSE_MODE_VISIBLE)
	assert_true(
		actions_row.visible,
		"ActionsRow must be visible when mouse cursor is MOUSE_MODE_VISIBLE.",
	)


## Verifies dismiss_key toggles visibility when unpaused and is ignored while paused.
func test_dismiss_key_toggle_and_pause_guard() -> void:
	var banner: FallbackStarterBanner = _create_banner()
	var margin: MarginContainer = banner.get_node("BannerMargin") as MarginContainer
	assert_eq(banner.dismiss_key, KEY_H, "Default dismiss_key should be KEY_H.")

	var key_event: InputEventKey = InputEventKey.new()
	key_event.pressed = true
	key_event.keycode = KEY_H

	# Pressing dismiss_key while paused must not toggle dismissal.
	get_tree().paused = true
	banner._process(0.0)
	banner._unhandled_input(key_event)
	assert_false(
		banner.is_dismissed(),
		"dismiss_key must not toggle dismissal while paused.",
	)

	get_tree().paused = false
	banner._process(0.0)
	assert_true(margin.visible, "BannerMargin should be visible after unpausing.")

	# Pressing dismiss_key while unpaused hides the banner.
	banner._unhandled_input(key_event)
	assert_true(banner.is_dismissed(), "dismiss_key should dismiss banner while unpaused.")
	assert_false(margin.visible, "BannerMargin should hide after dismiss_key press.")

	# Pressing dismiss_key again restores the banner.
	banner._unhandled_input(key_event)
	assert_false(banner.is_dismissed(), "Second dismiss_key press should restore banner.")
	assert_true(margin.visible, "BannerMargin should reappear after second dismiss_key press.")


## Verifies dynamic InputHelper labels, unbound/missing fallbacks, device signal, and unpause sync.
func test_dynamic_input_helper_labels_and_fallbacks() -> void:
	_rebind_action_to_key(&"forward", KEY_Z)
	_rebind_action_to_key(&"left", KEY_Q)
	_rebind_action_to_key(&"backward", KEY_S)
	_rebind_action_to_key(&"right", KEY_D)
	_rebind_action_to_key(&"jump", KEY_J)
	_rebind_action_to_key(&"sprint", KEY_K)
	_rebind_action_to_key(&"crouch", KEY_C)
	_rebind_action_to_key(&"ui_cancel", KEY_TAB)

	var banner: FallbackStarterBanner = _create_banner()
	var controls_label: Label = banner.find_child("ControlsLabel", true, false) as Label
	assert_not_null(controls_label, "ControlsLabel child must exist.")
	assert_string_contains(controls_label.text, "Move: ZQSD")
	assert_string_contains(controls_label.text, "Jump: J")
	assert_string_contains(controls_label.text, "Sprint: K")
	assert_string_contains(controls_label.text, "Crouch: C")
	assert_string_contains(controls_label.text, "Pause: Tab")
	assert_string_contains(controls_label.text, "Hide: H")

	# Rebind jump while paused and verify unpausing refreshes the hint text.
	get_tree().paused = true
	banner._process(0.0)
	_rebind_action_to_key(&"jump", KEY_B)
	get_tree().paused = false
	banner._process(0.0)
	assert_string_contains(
		controls_label.text,
		"Jump: B",
		"Unpausing should refresh control hints from InputHelper.",
	)

	# Rebind sprint and emit InputHelper.active_device_changed to verify live signal refresh.
	_rebind_action_to_key(&"sprint", KEY_V)
	InputHelper.active_device_changed.emit(InputHelper.InputDeviceType.KEYBOARD_MOUSE, 0)
	assert_string_contains(
		controls_label.text,
		"Sprint: V",
		"InputHelper.active_device_changed should refresh control hints.",
	)

	# Erase an action binding and confirm fallback label is used rather than an empty string.
	InputMap.action_erase_events(&"crouch")
	banner.refresh_controls_hint()
	assert_string_contains(
		controls_label.text,
		"Crouch: Ctrl",
		"Unbound action should fall back cleanly to default key label.",
	)

	# Unavailable InputHelper (null) should fall back cleanly to default key labels.
	var fallback_text: String = banner.build_controls_hint(null)
	assert_string_contains(fallback_text, "Move: WASD")
	assert_string_contains(fallback_text, "Jump: Space")
	assert_string_contains(fallback_text, "Sprint: Shift")
	assert_string_contains(fallback_text, "Crouch: Ctrl")
	assert_string_contains(fallback_text, "Pause: Esc")
	assert_string_contains(fallback_text, "Hide: H")


## Verifies cancel_action_label default ("Pause") and scene override ("Cursor") in fallback scenes.
func test_cancel_action_label_override_and_scene_config() -> void:
	var banner: FallbackStarterBanner = _create_banner()
	var controls_label: Label = banner.find_child("ControlsLabel", true, false) as Label
	assert_eq(banner.cancel_action_label, "Pause")
	assert_string_contains(controls_label.text, "Pause:")

	banner.cancel_action_label = "Cursor"
	assert_string_contains(controls_label.text, "Cursor:")
	assert_false(controls_label.text.contains("Pause:"))

	assert_eq(
		_get_scene_banner_cancel_label(SDK_STARTER_SCENE_PATH),
		"Pause",
		"sdk_starter.tscn FallbackBanner should label ui_cancel as Pause.",
	)
	assert_eq(
		_get_scene_banner_cancel_label(FALLBACK_BLOCKOUT_SCENE_PATH),
		"Cursor",
		"fallback_blockout.tscn FallbackBanner should label ui_cancel as Cursor.",
	)


func _get_scene_banner_cancel_label(scene_path: String) -> String:
	var packed: PackedScene = load(scene_path) as PackedScene
	assert_not_null(packed, "Expected fallback scene to load: %s" % scene_path)
	if packed == null:
		return ""
	var state: SceneState = packed.get_state()
	for node_idx: int in range(state.get_node_count()):
		if state.get_node_name(node_idx) != &"FallbackBanner":
			continue
		for prop_idx: int in range(state.get_node_property_count(node_idx)):
			if state.get_node_property_name(node_idx, prop_idx) == &"cancel_action_label":
				return str(state.get_node_property_value(node_idx, prop_idx))
		return "Pause"
	return ""


## Verifies FallbackStarterBanner reuses AssetAvailability.FULL_ASSETS_URL as single source.
func test_shared_full_assets_url_single_source_of_truth() -> void:
	assert_false(
		AssetAvailability.FULL_ASSETS_URL.is_empty(),
		"AssetAvailability.FULL_ASSETS_URL must be defined.",
	)
	assert_eq(
		FallbackStarterBanner.FULL_ASSETS_URL,
		AssetAvailability.FULL_ASSETS_URL,
		"FallbackStarterBanner.FULL_ASSETS_URL must alias AssetAvailability.FULL_ASSETS_URL.",
	)
	var banner: FallbackStarterBanner = _create_banner()
	var link_buttons: Array[Node] = banner.find_children("", "LinkButton", true, false)
	assert_eq(link_buttons.size(), 1, "FallbackStarterBanner should contain one LinkButton.")
	if link_buttons.size() == 1:
		var link_btn: LinkButton = link_buttons[0] as LinkButton
		assert_eq(
			link_btn.uri,
			AssetAvailability.FULL_ASSETS_URL,
			"FallbackStarterBanner LinkButton must point to AssetAvailability.FULL_ASSETS_URL.",
		)


## Verifies MainMenu shows DownloadAssetPack only on clean clones and opens the shared URL.
func test_main_menu_download_assets_button_gating_and_action() -> void:
	var clean_menu: MockAssetMainMenu = _create_mock_main_menu(false)
	assert_not_null(clean_menu.download_assets_button)
	assert_true(
		clean_menu.download_assets_button.visible,
		"MainMenu title screen must show DownloadAssetPack when full assets are absent.",
	)
	clean_menu.download_assets_button.pressed.emit()
	assert_eq(
		clean_menu.opened_urls,
		[AssetAvailability.FULL_ASSETS_URL],
		"Clicking DownloadAssetPack in MainMenu must open AssetAvailability.FULL_ASSETS_URL.",
	)

	var full_menu: MockAssetMainMenu = _create_mock_main_menu(true)
	assert_not_null(full_menu.download_assets_button)
	assert_false(
		full_menu.download_assets_button.visible,
		"MainMenu must hide DownloadAssetPack when full production assets are installed.",
	)


## Verifies sdk_starter.tscn pause flow hides banner and exposes download in MainMenu.
func test_sdk_starter_pause_flow_exposes_download_button_in_main_menu() -> void:
	var starter_packed: PackedScene = load(SDK_STARTER_SCENE_PATH) as PackedScene
	assert_not_null(starter_packed, "sdk_starter.tscn must load cleanly.")
	if starter_packed == null:
		return
	var starter: Node3D = starter_packed.instantiate() as Node3D
	assert_not_null(starter, "sdk_starter.tscn must instantiate.")
	if starter == null:
		return
	_mount_as_current_scene(starter)

	var banner: FallbackStarterBanner = (
		starter.get_node_or_null("FallbackBanner") as FallbackStarterBanner
	)
	assert_not_null(banner, "sdk_starter.tscn must mount FallbackBanner.")
	var sys_ctrl: SystemMenuController = (
		starter.find_child("SystemMenuController", true, false) as SystemMenuController
	)
	assert_not_null(sys_ctrl, "sdk_starter.tscn Player must own SystemMenuController.")
	if banner == null or sys_ctrl == null:
		return

	var banner_margin: MarginContainer = banner.get_node("BannerMargin") as MarginContainer
	var hint_label: Label = banner.find_child("PauseDownloadHintLabel", true, false) as Label
	assert_not_null(hint_label, "FallbackStarterBanner must contain PauseDownloadHintLabel.")
	assert_false(
		banner.pause_download_hint.strip_edges().is_empty(),
		"sdk_starter.tscn FallbackBanner should explain that download is in the Pause menu.",
	)

	# Simulate captured gameplay: banner visible with pause hint, actions row hidden.
	banner.update_actions_visibility(Input.MOUSE_MODE_CAPTURED)
	assert_true(banner_margin.visible)
	assert_true(hint_label.visible, "Pause download hint should show while cursor is captured.")

	# Pause via SystemMenuController (same path triggered by Esc in sdk_starter.tscn).
	sys_ctrl.toggle_pause()
	banner._process(0.0)

	assert_true(get_tree().paused, "Pausing sdk_starter.tscn must pause the SceneTree.")
	assert_eq(
		Input.mouse_mode,
		Input.MOUSE_MODE_VISIBLE,
		"Pausing sdk_starter.tscn must unlock the cursor.",
	)
	assert_false(
		banner_margin.visible,
		"FallbackStarterBanner must stay hidden while sdk_starter.tscn is paused.",
	)
	assert_true(
		is_instance_valid(sys_ctrl.menu_instance) and sys_ctrl.menu_instance is MainMenu,
		"SystemMenuController must open MainMenu on pause.",
	)
	var pause_menu: MainMenu = sys_ctrl.menu_instance as MainMenu
	assert_true(pause_menu.visible, "MainMenu must be visible while paused.")
	assert_not_null(
		pause_menu.download_assets_button,
		"MainMenu scene must include DownloadAssetPack button.",
	)
	assert_eq(
		pause_menu.download_assets_button.visible,
		not AssetAvailability.has_full_production_assets(),
		"Pause menu DownloadAssetPack visibility must match clean-clone asset status.",
	)
	assert_eq(
		pause_menu.download_assets_button.focus_mode,
		Control.FOCUS_ALL,
		"DownloadAssetPack must remain focusable for keyboard and gamepad navigation.",
	)

	# Unpause to leave scene tree clean.
	sys_ctrl.toggle_pause()
	banner._process(0.0)
	assert_false(get_tree().paused)
	assert_true(banner_margin.visible)


## Verifies fallback_blockout.tscn two-step Esc flow: first unlocks cursor, second opens overlay.
func test_fallback_blockout_two_step_escape_flow_and_overlay_download_button() -> void:
	var blockout_packed: PackedScene = load(FALLBACK_BLOCKOUT_SCENE_PATH) as PackedScene
	assert_not_null(blockout_packed, "fallback_blockout.tscn must load cleanly.")
	if blockout_packed == null:
		return
	var blockout: Node3D = blockout_packed.instantiate() as Node3D
	assert_not_null(blockout, "fallback_blockout.tscn must instantiate.")
	if blockout == null:
		return
	_mount_as_current_scene(blockout)

	var banner: FallbackStarterBanner = (
		blockout.get_node_or_null("FallbackBanner") as FallbackStarterBanner
	)
	var real_player: FallbackPlayer = blockout.get_node_or_null("Player") as FallbackPlayer
	assert_not_null(banner, "fallback_blockout.tscn must mount FallbackBanner.")
	assert_not_null(real_player, "fallback_blockout.tscn must mount FallbackPlayer.")
	if banner == null or real_player == null:
		return

	# Replace with MockCursorFallbackPlayer to deterministically test captured->visible in headless.
	real_player.free()
	var mock_player: MockCursorFallbackPlayer = MockCursorFallbackPlayer.new()
	mock_player.name = "Player"
	mock_player.simulated_mouse_mode = Input.MOUSE_MODE_CAPTURED
	blockout.add_child(mock_player)

	var banner_margin: MarginContainer = banner.get_node("BannerMargin") as MarginContainer
	var actions_row: HBoxContainer = banner.find_child("ActionsRow", true, false) as HBoxContainer
	banner.update_actions_visibility(mock_player.simulated_mouse_mode)
	assert_true(banner_margin.visible)
	assert_false(actions_row.visible)

	# Step 1: First Esc while captured unlocks cursor and marks input handled without pausing.
	var esc_event: InputEventAction = InputEventAction.new()
	esc_event.action = &"ui_cancel"
	esc_event.pressed = true
	var viewport: Viewport = get_viewport()
	viewport.push_input(esc_event)
	assert_eq(
		mock_player.simulated_mouse_mode,
		Input.MOUSE_MODE_VISIBLE,
		"First Esc in FallbackPlayer must unlock a captured cursor.",
	)
	assert_true(
		viewport.is_input_handled(),
		"First Esc unlocking captured cursor must call set_input_as_handled().",
	)
	assert_false(
		SceneTransition.is_escape_overlay_visible(),
		"First Esc must not open EscapeFallbackOverlay.",
	)
	assert_false(get_tree().paused, "First Esc must not pause fallback_blockout.tscn.")

	banner.update_actions_visibility(mock_player.simulated_mouse_mode)
	assert_true(banner_margin.visible, "Banner must stay visible after unlocking cursor.")
	assert_true(
		actions_row.visible,
		"Banner ActionsRow buttons must become clickable after first Esc unlocks cursor.",
	)

	# Step 2: Second Esc while cursor is visible propagates to SceneTransition and opens overlay.
	assert_true(
		SceneTransition.can_trigger_escape_guard(),
		"fallback_blockout.tscn must remain eligible for SceneTransition escape guard.",
	)
	viewport.push_input(esc_event)
	banner._process(0.0)

	assert_true(
		SceneTransition.is_escape_overlay_visible(),
		"Second Esc must open EscapeFallbackOverlay.",
	)
	assert_true(get_tree().paused, "EscapeFallbackOverlay must pause the SceneTree.")
	assert_false(
		banner_margin.visible,
		"FallbackStarterBanner must hide while EscapeFallbackOverlay is open.",
	)

	var overlay: Control = SceneTransition.get_node_or_null("EscapeFallbackOverlay") as Control
	assert_not_null(overlay)
	var download_btn: Button = overlay.find_child("DownloadAssetsButton", true, false) as Button
	assert_not_null(
		download_btn,
		"EscapeFallbackOverlay must contain DownloadAssetsButton.",
	)
	assert_eq(
		download_btn.visible,
		not AssetAvailability.has_full_production_assets(),
		"EscapeFallbackOverlay DownloadAssetsButton visibility must match clean-clone asset status.",
	)
	assert_eq(
		download_btn.focus_mode,
		Control.FOCUS_ALL,
		"EscapeFallbackOverlay DownloadAssetsButton must support keyboard/gamepad focus.",
	)


## Verifies EscapeFallbackOverlay hides DownloadAssetsButton when full assets exist.
func test_escape_overlay_download_button_gating_and_action() -> void:
	var clean_transition: MockAssetSceneTransition = MockAssetSceneTransition.new()
	clean_transition.simulate_full_assets = false
	add_child_autofree(clean_transition)
	clean_transition.show_escape_overlay()

	var clean_overlay: Control = (
		clean_transition.get_node_or_null("EscapeFallbackOverlay") as Control
	)
	assert_not_null(clean_overlay)
	var clean_btn: Button = clean_overlay.find_child("DownloadAssetsButton", true, false) as Button
	assert_not_null(clean_btn)
	assert_true(
		clean_btn.visible,
		"EscapeFallbackOverlay must show DownloadAssetsButton on clean clones.",
	)
	clean_btn.pressed.emit()
	assert_eq(
		clean_transition.opened_urls,
		[AssetAvailability.FULL_ASSETS_URL],
		"Clicking DownloadAssetsButton must open AssetAvailability.FULL_ASSETS_URL.",
	)
	clean_transition.dismiss_escape_overlay(true)

	# Full-asset mode must hide DownloadAssetsButton.
	clean_transition.simulate_full_assets = true
	clean_transition.show_escape_overlay()
	assert_false(
		clean_btn.visible,
		"EscapeFallbackOverlay must hide DownloadAssetsButton when full production assets exist.",
	)
	clean_transition.dismiss_escape_overlay(true)


## Helper building a minimal [MockAssetMainMenu] with a DownloadAssetPack button.
func _create_mock_main_menu(simulate_full_assets: bool) -> MockAssetMainMenu:
	var menu: MockAssetMainMenu = MockAssetMainMenu.new()
	menu.simulate_full_assets = simulate_full_assets

	var game_label: Label = Label.new()
	game_label.name = "GameNameLabel"
	menu.add_child(game_label)
	game_label.owner = menu
	game_label.unique_name_in_owner = true

	var plate_center: CenterContainer = CenterContainer.new()
	plate_center.name = "PlateCenterContainer"
	menu.add_child(plate_center)
	plate_center.owner = menu
	plate_center.unique_name_in_owner = true

	var main_btns: VBoxContainer = VBoxContainer.new()
	main_btns.name = "MainButtons"
	plate_center.add_child(main_btns)
	main_btns.owner = menu
	main_btns.unique_name_in_owner = true

	for btn_name: String in [
		"Continue",
		"NewGame",
		"RestartGame",
		"SaveGame",
		"LoadGame",
		"Options",
		"DownloadAssetPack",
		"Exit",
	]:
		var btn: Button = Button.new()
		btn.name = btn_name
		main_btns.add_child(btn)
		btn.owner = menu
		btn.unique_name_in_owner = true

	var options_center: Control = Control.new()
	options_center.name = "CenterContainer"
	options_center.visible = false
	menu.add_child(options_center)
	options_center.owner = menu
	options_center.unique_name_in_owner = true

	var save_panel: Panel = Panel.new()
	save_panel.name = "SaveLoadPanel"
	save_panel.visible = false
	menu.add_child(save_panel)

	add_child_autofree(menu)
	return menu
