## Central user interface coordinator orchestrating title navigation,
## pause states, music themes, and sub-menu transitions.
class_name MainMenu
extends CanvasLayer

## Default fallback sensitivity multiplier.
const DEFAULT_SENSITIVITY: float = 0.5

## Scene path loaded on demand for chapter view display.
const CHAPTER_SCREEN_PATH: String = "res://ui/menu_chapter_screen.tscn"

## Scene path loaded on demand for background level streaming.
const LOADING_SCREEN_SCENE_PATH: String = "res://ui/loading_screen_anim.tscn"

## Scene path loaded on demand for the save/load overlay panel.
const SAVE_LOAD_PANEL_SCENE_PATH: String = "res://ui/save_load_panel.tscn"

## Optional production key art texture path applied to the menu background.
const BACKGROUND_ART_PATH: String = "res://assets/images/Concept/Key_art.PNG"

## Optional production metal plate texture path displayed behind main buttons.
const METAL_PLATE_PATH: String = "res://assets/images/MainMenuPlate.png"

## Fallback color for the metal plate backdrop when optional textures are absent.
const FALLBACK_PLATE_COLOR: Color = Color(0.08, 0.08, 0.1, 0.88)

## Audio stream player configured for main theme playback.
@export var main_theme_player: AudioStreamPlayer

## Options menu router coordinating sub-tabs.
@onready var options_router: OptionsRouter = get_node_or_null("%OptionsMenu") as OptionsRouter

## Settings search component coordinator.
@onready
var settings_search: SettingsSearch = get_node_or_null("%SearchBarContainer") as SettingsSearch

## Background panel displaying optional production key art or clean fallback fill.
@onready var background_panel: Panel = get_node_or_null("%Background") as Panel

## Optional decorative metal plate texture behind the root navigation buttons.
@onready var metal_plate: TextureRect = get_node_or_null("%MetalPlate") as TextureRect

## Primary game title label.
@onready var game_name_label: Label = %GameNameLabel

## Center container wrapping the metal plate and root navigation buttons.
@onready var plate_center_container: CenterContainer = %PlateCenterContainer

## Vertical container grouping root buttons.
@onready var main_buttons: VBoxContainer = %MainButtons

## Center container wrapping the options menu overlay.
@onready var options_menu_container: Control = %CenterContainer

## Panel dedicated to managing game save slots, instantiated lazily on first open.
@onready var save_load_panel: Panel = get_node_or_null("SaveLoadPanel") as Panel

## Horror glow border and interior mouse spotlight coordinator.
@onready var highlighter: UniversalSettingHighlighter = (
	get_node_or_null("%SettingRowHighlighter") as UniversalSettingHighlighter
)

# Navigation Buttons

## Button to unpause and resume active session.
@onready var continue_button: Button = %Continue

## Button to launch a new game run.
@onready var new_game_button: Button = %NewGame

## Button to restart current scene.
@onready var restart_button: Button = %RestartGame

## Button to commit save states to disk.
@onready var save_button: Button = %SaveGame

## Button to view load game menu.
@onready var load_button: Button = %LoadGame

## Button opening settings options overlay.
@onready var options_button: Button = %Options

## Button terminating application process.
@onready var exit_button: Button = %Exit

## Tracks whether automatic mouse speed bucket calibration has run.
var has_calibrated: bool = false

## Records maximum recorded mouse speed during title view.
var max_mouse_speed: float = 0.0

## Tracks whether the settings search index has been built on demand.
var _is_search_index_built: bool = false

## Tracks whether the save/load panel close button has been connected.
var _is_save_load_close_connected: bool = false


## Lifecycle method configuring layers, signals, and context states.
func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	layer = 100
	process_mode = Node.PROCESS_MODE_ALWAYS
	print("UI: MainMenu coordinator initialized.")

	var tree: SceneTree = get_tree()
	if (
		OS.is_debug_build()
		and is_instance_valid(tree)
		and tree.current_scene == self
		and AssetAvailability.has_debug_auto_launch_flag()
	):
		print("UI: Debug testbed CLI flag detected; routing to map_loader.tscn.")
		tree.change_scene_to_file.call_deferred("res://levels/map_loader.tscn")
		return

	_disable_active_grading_volumes()
	_apply_optional_production_art()
	_connect_primary_buttons()
	_connect_subcomponents()
	_check_game_context()
	visibility_changed.connect(_on_visibility_changed)
	_return_to_main_buttons()

	# Sleep diorama rendering on boot until options are opened
	_set_diorama_mode(false)


## Returns true when the optional full production asset archive is installed.
func _has_full_production_assets() -> bool:
	return AssetAvailability.has_full_production_assets()


## Applies optional production background and metal plate textures when full assets exist,
## keeping tracked fallback styling and a cached procedural plate texture on clean clones.
func _apply_optional_production_art() -> void:
	if not _has_full_production_assets():
		if is_instance_valid(metal_plate):
			metal_plate.texture = (
				AssetResolver
				. get_texture(
					"",
					&"main_menu",
					FALLBACK_PLATE_COLOR,
					Vector2i(16, 16),
				)
			)
		return

	var bg_tex: Texture2D = AssetResolver.try_load(BACKGROUND_ART_PATH, &"main_menu") as Texture2D
	if is_instance_valid(bg_tex) and is_instance_valid(background_panel):
		var style: StyleBoxTexture = StyleBoxTexture.new()
		style.texture = bg_tex
		background_panel.add_theme_stylebox_override(&"panel", style)

	if is_instance_valid(metal_plate):
		metal_plate.texture = (
			AssetResolver
			. get_texture(
				METAL_PLATE_PATH,
				&"main_menu",
				FALLBACK_PLATE_COLOR,
				Vector2i(16, 16),
			)
		)
		metal_plate.visible = true


## Establishes focus when the menu layer becomes visible (e.g. pause toggle).
func _on_visibility_changed() -> void:
	if not visible or not is_inside_tree():
		return
	if (
		is_instance_valid(main_buttons)
		and main_buttons.visible
		and is_instance_valid(UIFocusManager)
	):
		UIFocusManager.focus_first_valid(main_buttons)


## Delegates diorama rendering toggle to [GraphicsManager].
func _set_diorama_mode(active: bool) -> void:
	GraphicsManager.set_diorama_mode(active)


## Registers a newly instantiated options panel with the highlight controller.
func _on_options_panel_instantiated(panel: Panel) -> void:
	if is_instance_valid(highlighter) and is_instance_valid(panel):
		highlighter.register_panel(panel)


## Builds the settings search index once on first search interaction.
func _ensure_search_index() -> void:
	if _is_search_index_built:
		return
	if not is_instance_valid(settings_search) or not is_instance_valid(options_router):
		return
	_is_search_index_built = true
	settings_search.build_index(
		options_router.get_all_panels(), options_router.get_all_tab_buttons()
	)


## Lazily builds the settings search index when the search field receives focus.
func _on_search_bar_focused() -> void:
	if _is_search_index_built:
		return
	_ensure_search_index()
	if (
		is_instance_valid(settings_search)
		and is_instance_valid(settings_search.search_bar)
		and not settings_search.search_bar.text.strip_edges().is_empty()
	):
		settings_search._on_search_text_changed(settings_search.search_bar.text)


## Lazily builds the settings search index on direct text input before focus.
func _on_search_bar_text_changed(new_text: String) -> void:
	if _is_search_index_built:
		return
	_ensure_search_index()
	if is_instance_valid(settings_search) and not new_text.strip_edges().is_empty():
		settings_search._on_search_text_changed(new_text)


## Connects the save/load panel close button once when the panel exists.
func _connect_save_load_close_button() -> void:
	if _is_save_load_close_connected or not is_instance_valid(save_load_panel):
		return
	var close_save_btn: Button = (
		save_load_panel.find_child("CloseSaveMenuButton", true, false) as Button
	)
	if is_instance_valid(close_save_btn):
		if not close_save_btn.pressed.is_connected(_return_to_main_buttons):
			close_save_btn.pressed.connect(_return_to_main_buttons)
		_is_save_load_close_connected = true


## Lazily instantiates [member save_load_panel] on first Save or Load click.
func _ensure_save_load_panel() -> Panel:
	if not is_instance_valid(save_load_panel):
		var panel_scene: PackedScene = (
			ResourceLoader.load(SAVE_LOAD_PANEL_SCENE_PATH) as PackedScene
		)
		if not is_instance_valid(panel_scene):
			push_error("UI: Failed to load save/load panel scene at " + SAVE_LOAD_PANEL_SCENE_PATH)
			return null
		var panel_node: Node = panel_scene.instantiate()
		save_load_panel = panel_node as Panel
		if not is_instance_valid(save_load_panel):
			push_error("UI: SaveLoadPanel scene root is not a Panel.")
			if is_instance_valid(panel_node):
				panel_node.queue_free()
			return null
		save_load_panel.name = &"SaveLoadPanel"
		save_load_panel.visible = false
		add_child(save_load_panel)
	_connect_save_load_close_button()
	return save_load_panel


## Connects all root navigation buttons to their respective callbacks.
func _connect_primary_buttons() -> void:
	print("UI: Connecting main menu buttons.")
	if is_instance_valid(continue_button):
		continue_button.pressed.connect(_on_resume_pressed)
	if is_instance_valid(new_game_button):
		new_game_button.pressed.connect(_on_new_game_pressed)
	if is_instance_valid(restart_button):
		restart_button.pressed.connect(_on_start_game_pressed)
	if is_instance_valid(options_button):
		options_button.pressed.connect(_on_options_pressed)
	if is_instance_valid(save_button):
		save_button.pressed.connect(_on_save_pressed)
	if is_instance_valid(load_button):
		load_button.pressed.connect(_on_load_pressed)
	if is_instance_valid(exit_button):
		exit_button.pressed.connect(_on_exit_pressed)


## Binds subcomponent signals between router and search controllers.
func _connect_subcomponents() -> void:
	if is_instance_valid(options_router):
		options_router.back_requested.connect(_return_to_main_buttons)
		options_router.panel_instantiated.connect(_on_options_panel_instantiated)
		if is_instance_valid(highlighter):
			for panel: Control in options_router.get_instantiated_panels():
				if is_instance_valid(panel):
					highlighter.register_panel(panel)

	if is_instance_valid(save_load_panel):
		_connect_save_load_close_button()

	if is_instance_valid(settings_search) and is_instance_valid(options_router):
		settings_search.setting_navigated.connect(_on_setting_navigated)
		if is_instance_valid(settings_search.search_bar):
			settings_search.search_bar.focus_entered.connect(_on_search_bar_focused)
			settings_search.search_bar.text_changed.connect(_on_search_bar_text_changed)


## Routes search result navigation events to the options controller.
## [param tab_idx] Tab category index.
## [param target] Target control widget.
func _on_setting_navigated(tab_idx: int, target: Control) -> void:
	print("UI: Routing player from search result to tab ", tab_idx)
	if is_instance_valid(options_menu_container) and not options_menu_container.visible:
		_on_options_pressed()

	if is_instance_valid(options_router):
		options_router.focus_setting_target(tab_idx, target)
	elif is_instance_valid(target) and is_instance_valid(UIFocusManager):
		UIFocusManager.reveal_and_focus(target)


## Disables active grading volume nodes across the scene tree.
func _disable_active_grading_volumes() -> void:
	print("UI: Resetting scene tree ColorGradingVolume3D nodes.")
	get_tree().call_group_flags(
		SceneTree.GROUP_CALL_DEFERRED, "color_grading_volumes", "reset_to_default"
	)


## Checks save availability and pause availability.
func _check_game_context() -> void:
	print("UI: Evaluating game execution context.")
	if SaveManager.has_method("has_saves"):
		var saves_exist: bool = SaveManager.has_saves()
		if is_instance_valid(load_button):
			load_button.visible = saves_exist

	var parent: Node = get_parent()
	if is_instance_valid(parent) and parent.has_method("toggle_pause"):
		if is_instance_valid(continue_button):
			continue_button.show()
		if is_instance_valid(restart_button):
			restart_button.show()
		if is_instance_valid(save_button):
			save_button.show()
		if is_instance_valid(new_game_button):
			new_game_button.show()
	else:
		if is_instance_valid(continue_button):
			continue_button.hide()
		if is_instance_valid(restart_button):
			restart_button.hide()
		if is_instance_valid(save_button):
			save_button.hide()
		_play_main_theme()


## Begins main theme audio playback.
func _play_main_theme() -> void:
	if is_instance_valid(main_theme_player) and not main_theme_player.playing:
		print("Audio: Starting main theme playback.")
		main_theme_player.play()


## Halts main theme audio playback.
func _stop_main_theme() -> void:
	if is_instance_valid(main_theme_player) and main_theme_player.playing:
		print("Audio: Stopping main theme playback.")
		main_theme_player.stop()


## Sets visibility of the root title label, metal plate container, and main buttons.
## [param is_menu_visible] Whether the root main menu controls should be visible.
func _set_main_menu_visible(is_menu_visible: bool) -> void:
	if is_instance_valid(game_name_label):
		game_name_label.visible = is_menu_visible
	if is_instance_valid(plate_center_container):
		plate_center_container.visible = is_menu_visible
	if is_instance_valid(main_buttons):
		main_buttons.visible = is_menu_visible


## Restores the primary navigation view and closes overlays.
func _return_to_main_buttons() -> void:
	print("UI: Restoring root menu view.")
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_set_diorama_mode(false)
	if is_instance_valid(highlighter):
		highlighter.clear_highlight()
	_set_main_menu_visible(true)
	if is_instance_valid(options_menu_container):
		options_menu_container.visible = false
	if is_instance_valid(save_load_panel):
		save_load_panel.visible = false
	if is_instance_valid(settings_search):
		settings_search.hide_search_results()
	if visible and is_instance_valid(main_buttons) and is_instance_valid(UIFocusManager):
		UIFocusManager.restore_previous_focus(main_buttons)


## Unpauses game session and closes title interface.
func _on_resume_pressed() -> void:
	print("UI: Player clicked Resume.")
	await prepare_for_level_transition()
	var parent: Node = get_parent()
	if is_instance_valid(parent):
		var player: Node = parent.find_child("Player", true, false)
		if is_instance_valid(player) and player.has_method("activate_gameplay_camera"):
			player.call("activate_gameplay_camera")
		if parent.has_method("toggle_pause"):
			parent.call("toggle_pause")


## Opens chapter selection screen for starting a new session.
func _on_new_game_pressed() -> void:
	print("UI: Player clicked New Game.")
	_stop_main_theme()
	GraphicsManager.set_diorama_mode(false)
	if is_instance_valid(options_router):
		options_router.teardown_diorama()
	if not has_calibrated:
		_apply_bucket_calibration()

	if is_instance_valid(UIFocusManager):
		UIFocusManager.push_current_focus(new_game_button)

	_set_main_menu_visible(false)

	var chapter_scene: PackedScene = ResourceLoader.load(CHAPTER_SCREEN_PATH) as PackedScene
	if not is_instance_valid(chapter_scene):
		push_error("UI: Failed to load chapter screen scene at " + CHAPTER_SCREEN_PATH)
		_return_to_main_buttons()
		return

	var chapter_window: Node = chapter_scene.instantiate()
	if is_instance_valid(chapter_window):
		chapter_window.tree_exited.connect(_on_chapter_screen_closed)
		add_child(chapter_window)
	else:
		_return_to_main_buttons()


## Restores main menu visibility when the chapter selection screen closes.
func _on_chapter_screen_closed() -> void:
	if is_inside_tree() and not is_queued_for_deletion():
		_return_to_main_buttons()


## Prepares the scene tree and GPU state before switching to a level or resuming.
func prepare_for_level_transition() -> void:
	print("UI: Preparing main menu for level transition.")
	_stop_main_theme()
	GraphicsManager.set_diorama_mode(false)

	if is_instance_valid(options_router):
		options_router.teardown_diorama()

	# Allow one full frame for Vulkan pipelines to drain and stop referencing diorama buffers
	await get_tree().process_frame

	var tree: SceneTree = get_tree()
	if is_instance_valid(tree) and is_instance_valid(tree.root):
		tree.root.disable_3d = false
	if is_instance_valid(tree) and is_instance_valid(tree.current_scene):
		tree.current_scene.process_mode = Node.PROCESS_MODE_INHERIT


## Reloads active level using [LoadingScreen] on start button trigger.
func _on_start_game_pressed() -> void:
	print("UI: Player clicked Restart Game. Initiating safe reload.")
	if not has_calibrated:
		_apply_bucket_calibration()

	get_tree().paused = false
	var parent: Node = get_parent()
	if is_instance_valid(parent) and parent.has_method("toggle_pause"):
		await prepare_for_level_transition()
		if is_instance_valid(FastLevelLoader):
			FastLevelLoader.restart_current_level()
		else:
			get_tree().reload_current_scene()


## Opens the options menu overlay and awakens diorama rendering.
func _on_options_pressed() -> void:
	print("UI: Player clicked Options.")
	if is_instance_valid(UIFocusManager):
		UIFocusManager.push_current_focus(options_button)
	_set_main_menu_visible(false)
	if is_instance_valid(save_load_panel):
		save_load_panel.visible = false
	if is_instance_valid(options_menu_container):
		options_menu_container.visible = true

	if is_instance_valid(options_router):
		options_router.select_tab_by_index(0)

	var diorama_available: bool = (
		is_instance_valid(options_router) and options_router.is_diorama_available()
	)
	GraphicsManager.set_diorama_mode(diorama_available)


## Opens the save/load menu overlay for saving.
func _on_save_pressed() -> void:
	print("UI: Player clicked Save Game.")
	_open_save_load_panel(save_button, true)


## Opens the save/load menu overlay.
func _on_load_pressed() -> void:
	print("UI: Player clicked Load Game.")
	_open_save_load_panel(load_button, false)


## Transitions to the save/load panel while recording [param trigger_button] in focus history.
func _open_save_load_panel(trigger_button: Control, is_saving: bool = false) -> void:
	if is_instance_valid(UIFocusManager):
		UIFocusManager.push_current_focus(trigger_button)
	_set_main_menu_visible(false)
	if is_instance_valid(options_menu_container):
		options_menu_container.visible = false
	var panel: Panel = _ensure_save_load_panel()
	if is_instance_valid(panel):
		if panel.has_method(&"set_mode"):
			panel.call(&"set_mode", is_saving)
		panel.visible = true


## Flushes pending preferences to disk and cleanly terminates the application.
func _on_exit_pressed() -> void:
	print("UI: Player clicked Exit. Flushing settings and terminating.")
	GlobalSettings.flush_to_disk()
	get_tree().quit()


## Applies heuristic sensitivity calibration preset based on peak velocity.
func _apply_bucket_calibration() -> void:
	print("System: Running mouse sensitivity calibration.")
	var saved_sens: Variant = GlobalSettings.get_setting("Controls", "mouse_sensitivity", null)
	if saved_sens != null:
		has_calibrated = true
		return

	has_calibrated = true
	var auto_sens: float = DEFAULT_SENSITIVITY

	if max_mouse_speed > 6500.0:
		auto_sens = 0.70
	elif max_mouse_speed > 5000.0:
		auto_sens = 0.50
	elif max_mouse_speed > 4000.0:
		auto_sens = 0.40
	elif max_mouse_speed > 3000.0:
		auto_sens = 0.30
	elif max_mouse_speed > 2000.0:
		auto_sens = 0.20
	elif max_mouse_speed > 1000.0:
		auto_sens = 0.10
	else:
		auto_sens = 0.05

	print("System: Calibrated mouse sensitivity preset -> ", auto_sens)
	GlobalSettings.save_setting("Controls", "mouse_sensitivity", auto_sens)


## Handles peak mouse velocity sampling and UI cancel input delegation.
## [param event] Viewport input event.
func _input(event: InputEvent) -> void:
	if not has_calibrated and event is InputEventMouseMotion:
		var motion: InputEventMouseMotion = event if event is InputEventMouseMotion else null
		var current_speed: float = motion.velocity.length()
		if current_speed > max_mouse_speed:
			max_mouse_speed = current_speed

	var is_joy_b_cancel: bool = _is_joypad_b_pressed(event)
	if event.is_action_pressed("ui_cancel") or is_joy_b_cancel:
		if not visible:
			return

		if is_instance_valid(GraphicsManager) and GraphicsManager.has_pending_display_transaction():
			print("UI: Cancel input caught -> Rolling back unconfirmed display changes.")
			GraphicsManager.rollback_display_transaction()
			if get_viewport() != null:
				get_viewport().set_input_as_handled()
			return

		if is_instance_valid(options_router) and options_router.is_controls_remapping():
			if is_joy_b_cancel:
				return
			print("UI: Cancel input caught -> Canceling active control remapping.")
			options_router.cancel_controls_remapping()
			if get_viewport() != null:
				get_viewport().set_input_as_handled()
			return

		if is_instance_valid(settings_search):
			if (
				is_instance_valid(settings_search.search_results_panel)
				and settings_search.search_results_panel.visible
			):
				print("UI: Cancel input caught -> Hiding search popup.")
				settings_search.hide_search_results()
				get_viewport().set_input_as_handled()
				return

		if (
			is_instance_valid(options_menu_container)
			and options_menu_container.visible
			and is_instance_valid(options_router)
			and options_router.close_active_dialog()
		):
			print("UI: Cancel input caught -> Closing active OptionsRouter dialog.")
			if get_viewport() != null:
				get_viewport().set_input_as_handled()
			return

		if (
			is_instance_valid(save_load_panel)
			and save_load_panel.visible
			and save_load_panel.has_method(&"close_active_dialog")
			and bool(save_load_panel.call(&"close_active_dialog"))
		):
			print("UI: Cancel input caught -> Closing active SaveLoadPanel dialog.")
			get_viewport().set_input_as_handled()
			return

		var is_options_visible: bool = (
			is_instance_valid(options_menu_container) and options_menu_container.visible
		)
		var is_save_load_visible: bool = (
			is_instance_valid(save_load_panel) and save_load_panel.visible
		)
		if is_options_visible or is_save_load_visible:
			print("UI: Cancel input caught -> Returning to main view.")
			_return_to_main_buttons()
			get_viewport().set_input_as_handled()
		elif main_buttons.visible and get_parent().has_method("toggle_pause"):
			print("UI: Cancel input caught -> Resuming game session.")
			_on_resume_pressed()
			get_viewport().set_input_as_handled()


## Returns true when [param event] is a Gamepad B button press.
func _is_joypad_b_pressed(event: InputEvent) -> bool:
	if event is InputEventJoypadButton:
		var joy_btn: InputEventJoypadButton = event
		return joy_btn.is_pressed() and joy_btn.button_index == JOY_BUTTON_B
	return false
