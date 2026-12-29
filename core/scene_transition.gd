#class_name SceneTransition
extends CanvasLayer
## Manages threaded background scene loading with full-screen CanvasLayer visual transitions.

## Emitted when scene fade-out completes and background loading begins.
@warning_ignore("unused_signal")
signal transition_halfway

## Emitted when background scene loading and screen fade-in finish.
@warning_ignore("unused_signal")
signal transition_completed

## Emitted after the new scene is mounted and before the overlay fades back in.
@warning_ignore("unused_signal")
signal scene_swapped(target_path: String)

## Emitted when scene loading progress updates. Passes [param progress_0_to_1].
@warning_ignore("unused_signal")
signal loading_progress_updated(progress_0_to_1: float)

## Emitted when a scene transition fails to start, load, or swap.
signal transition_failed(target_path: String, reason: String)

## Explicit lifecycle states for scene transitions.
enum TransitionState {
	IDLE,
	FADING_OUT,
	LOADING,
	FADING_IN,
	ERROR,
}

## Fallback main menu scene path used by the inline error recovery prompt.
const MAIN_MENU_SCENE_PATH: String = "res://ui/main_menu.tscn"

## Entry and menu scene paths where the global escape fallback overlay must not trigger.
const ESCAPE_GUARD_EXEMPT_SCENES: PackedStringArray = [
	"res://ui/main_menu.tscn",
	"res://ui/start_screen.tscn",
	"res://ui/splash_screen.tscn",
]

## Default player-facing message shown when a scene cannot be loaded.
const DEFAULT_ERROR_MESSAGE: String = (
	"We couldn't open that area right now. " + "Please try again or return to the main menu."
)

## Player-facing message shown when the requested scene file cannot be found.
const MISSING_SCENE_ERROR_MESSAGE: String = (
	"The requested area could not be found. " + "Please try again or return to the main menu."
)

## Localized error message shown when launching the browser fails after copying the URL.
const DOWNLOAD_LINK_ERROR_COPIED_KEY: String = (
	"Could not open your web browser. " + "Link copied to clipboard: %s"
)

## Localized error message shown when launching the browser fails without clipboard access.
const DOWNLOAD_LINK_ERROR_MANUAL_KEY: String = (
	"Could not open your web browser. " + "Open this link manually: %s"
)

## Current lifecycle state of the transition manager.
var _state: TransitionState = TransitionState.IDLE

## Full-screen color rectangle overlay for transition fades.
var _rect: ColorRect = null

## Inline recovery overlay displayed when a transition fails.
var _error_overlay: SceneLoadRecoveryOverlay = null

## Title label inside the inline error recovery overlay.
var _error_title_label: Label = null

## Label displaying the player-facing error message inside the recovery overlay.
var _error_message_label: Label = null

## Retry button inside the inline error recovery overlay.
var _error_retry_button: Button = null

## Return to Main Menu button inside the inline error recovery overlay.
var _error_return_button: Button = null

## Canonical translation key for the most recently displayed error overlay message.
var _error_message_key: String = DEFAULT_ERROR_MESSAGE

## Global escape fallback overlay displayed for non-player scenes without a pause menu.
var _escape_overlay: Control = null

## Title label inside the global escape fallback overlay.
var _escape_title_label: Label = null

## Resume button inside the global escape fallback overlay.
var _escape_resume_button: Button = null

## Optional download button inside the global escape fallback overlay on clean clones.
var _escape_download_assets_button: Button = null

## Return to Main Menu button inside the global escape fallback overlay.
var _escape_return_button: Button = null

## Inline error banner inside the global escape fallback overlay for browser launch failures.
var _escape_status_banner: MenuStatusBanner = null

## Tracks whether the scene tree was already paused before opening the escape overlay.
var _escape_previous_paused: bool = false

## Tracks the mouse mode active before opening the escape overlay so Resume restores it.
var _escape_previous_mouse_mode: Input.MouseMode = Input.MOUSE_MODE_VISIBLE

## Active tween managing overlay alpha fades.
var _fade_tween: Tween = null

## Target scene path currently being loaded in the background.
var _loading_target_path: String = ""

## Last fade duration requested so Retry can reuse it.
var _last_fade_duration: float = 0.4

## Array capturing threaded load progress fractions.
var _progress_array: Array[float] = []


## Lifecycle setup creating the overlay rect and setting persistent processing.
func _ready() -> void:
	print("[SceneTransition] SceneTransition Autoload initialized on Layer 100.")
	layer = 100
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(false)
	_setup_overlay_rect()


## Re-translates persistent pause and error overlays when the active locale changes.
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED:
		_refresh_localized_overlays()


## Updates all cached labels and buttons on the pause and error overlays for the active locale.
func _refresh_localized_overlays() -> void:
	if is_instance_valid(_escape_title_label):
		_escape_title_label.text = tr("Paused")
	if is_instance_valid(_escape_resume_button):
		_escape_resume_button.text = tr("Resume")
	if is_instance_valid(_escape_download_assets_button):
		_escape_download_assets_button.text = tr("Download Full Assets")
	if is_instance_valid(_escape_return_button):
		_escape_return_button.text = tr("Return to Main Menu")
	if is_instance_valid(_error_overlay):
		_error_overlay.set_message_key(_error_message_key, _translate_error_message)


## Translates a canonical scene error message key into the active locale.
func _translate_error_message(message_key: String) -> String:
	if message_key == DEFAULT_ERROR_MESSAGE:
		return tr(
			(
				"We couldn't open that area right now. "
				+ "Please try again or return to the main menu."
			)
		)
	if message_key == MISSING_SCENE_ERROR_MESSAGE:
		return tr(
			(
				"The requested area could not be found. "
				+ "Please try again or return to the main menu."
			)
		)
	return tr(message_key)


## Returns the current transition lifecycle state.
func get_state() -> TransitionState:
	return _state


## Dismisses the inline error overlay and returns the transition manager to IDLE.
func dismiss_error_overlay() -> void:
	if is_instance_valid(_error_overlay):
		_error_overlay.dismiss()
	if is_instance_valid(_rect):
		_rect.color.a = 0.0
		_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_state = TransitionState.IDLE


## Returns true when the global escape fallback overlay is currently visible.
func is_escape_overlay_visible() -> bool:
	return is_instance_valid(_escape_overlay) and _escape_overlay.visible


## Catches unhandled ui_cancel events in non-player scenes to provide a safe exit to the main menu.
func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed(&"ui_cancel"):
		return

	if is_escape_overlay_visible():
		dismiss_escape_overlay()
		var escape_viewport: Viewport = get_viewport()
		if is_instance_valid(escape_viewport):
			escape_viewport.set_input_as_handled()
		return

	if not can_trigger_escape_guard():
		return

	show_escape_overlay()
	var viewport: Viewport = get_viewport()
	if is_instance_valid(viewport):
		viewport.set_input_as_handled()


## Returns true when the active scene is eligible for the global escape fallback overlay.
func can_trigger_escape_guard() -> bool:
	if _state != TransitionState.IDLE:
		return false
	if FastLevelLoader.is_loading() or LoadingScreen.is_transition_active:
		return false
	# dynamic-autoload-lookup: ignore -- InGameConsole is a .tscn autoload (loader-thread safe)
	var console_layer: CanvasLayer = get_node_or_null("/root/InGameConsole") as CanvasLayer
	if is_instance_valid(console_layer) and console_layer.visible:
		return false
	if is_instance_valid(ChapterScreen.active_instance):
		return false

	var tree: SceneTree = get_tree()
	if not is_instance_valid(tree):
		return false
	var current_scene: Node = tree.current_scene
	if not is_instance_valid(current_scene):
		return false
	if current_scene is MainMenu:
		return false
	var scene_path: String = current_scene.scene_file_path
	if ESCAPE_GUARD_EXEMPT_SCENES.has(scene_path):
		return false
	if _scene_has_system_menu_controller(current_scene):
		return false
	return true


## Displays the global escape fallback overlay, pausing the tree and restoring the cursor.
func show_escape_overlay() -> void:
	if is_escape_overlay_visible():
		return
	var tree: SceneTree = get_tree()
	_escape_previous_paused = tree.paused if is_instance_valid(tree) else false
	_escape_previous_mouse_mode = Input.mouse_mode
	_ensure_escape_overlay()
	_update_escape_download_button_visibility()
	if is_instance_valid(_escape_status_banner):
		_escape_status_banner.clear_status()
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	if is_instance_valid(tree):
		tree.paused = true
	if is_instance_valid(_escape_overlay):
		_escape_overlay.visible = true
	if is_instance_valid(_escape_resume_button):
		_escape_resume_button.grab_focus()


## Hides the global escape fallback overlay and restores prior pause and cursor states.
func dismiss_escape_overlay(restore_state: bool = true) -> void:
	var was_visible: bool = is_escape_overlay_visible()
	if is_instance_valid(_escape_status_banner):
		_escape_status_banner.clear_status()
	if is_instance_valid(_escape_overlay):
		_escape_overlay.visible = false
	if not was_visible or not restore_state:
		return
	var tree: SceneTree = get_tree()
	if is_instance_valid(tree):
		tree.paused = _escape_previous_paused
	Input.set_mouse_mode(_escape_previous_mouse_mode)


## Recursively checks whether [param root_node] owns an active [SystemMenuController].
func _scene_has_system_menu_controller(root_node: Node) -> bool:
	if root_node is SystemMenuController:
		return true
	for child: Node in root_node.get_children():
		if _scene_has_system_menu_controller(child):
			return true
	return false


## Lazily builds the global escape fallback overlay with Resume and Return to Main Menu controls.
func _ensure_escape_overlay() -> void:
	if is_instance_valid(_escape_overlay):
		return

	var backdrop: ColorRect = ColorRect.new()
	backdrop.name = "EscapeFallbackOverlay"
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color(0.05, 0.05, 0.07, 0.78)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	backdrop.visible = false

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.add_child(center)

	var panel: PanelContainer = PanelContainer.new()
	panel.custom_minimum_size = Vector2(360.0, 0.0)
	center.add_child(panel)

	var margin: MarginContainer = MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 24)
	margin.add_theme_constant_override("margin_top", 24)
	margin.add_theme_constant_override("margin_right", 24)
	margin.add_theme_constant_override("margin_bottom", 24)
	panel.add_child(margin)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 14)
	margin.add_child(vbox)

	var title_label: Label = Label.new()
	title_label.name = "EscapeTitleLabel"
	title_label.text = tr("Paused")
	title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title_label)
	_escape_title_label = title_label

	var resume_button: Button = Button.new()
	resume_button.name = "ResumeButton"
	resume_button.text = tr("Resume")
	resume_button.pressed.connect(_on_escape_resume_pressed)
	vbox.add_child(resume_button)
	_escape_resume_button = resume_button

	var download_button: Button = Button.new()
	download_button.name = "DownloadAssetsButton"
	download_button.text = tr("Download Full Assets")
	download_button.visible = not _has_full_production_assets()
	download_button.pressed.connect(_on_escape_download_assets_pressed)
	vbox.add_child(download_button)
	_escape_download_assets_button = download_button

	var menu_button: Button = Button.new()
	menu_button.name = "ReturnToMenuButton"
	menu_button.text = tr("Return to Main Menu")
	menu_button.pressed.connect(_on_escape_return_to_menu_pressed)
	vbox.add_child(menu_button)
	_escape_return_button = menu_button

	var status_banner: MenuStatusBanner = MenuStatusBanner.new()
	status_banner.name = "EscapeStatusBanner"
	vbox.add_child(status_banner)
	_escape_status_banner = status_banner

	add_child(backdrop)
	_escape_overlay = backdrop


## Resumes the current scene from the global escape fallback overlay.
func _on_escape_resume_pressed() -> void:
	dismiss_escape_overlay(true)


## Returns true when the optional full production asset archive is installed.
func _has_full_production_assets() -> bool:
	return AssetAvailability.has_full_production_assets()


## Updates optional full asset pack button visibility inside the escape fallback overlay.
func _update_escape_download_button_visibility() -> void:
	if is_instance_valid(_escape_download_assets_button):
		_escape_download_assets_button.visible = not _has_full_production_assets()


## Opens the optional full asset pack download URL from the escape fallback overlay.
func _on_escape_download_assets_pressed() -> void:
	var url: String = AssetAvailability.FULL_ASSETS_URL
	var err: Error = _open_external_url(url)
	if err == OK:
		if is_instance_valid(_escape_status_banner):
			_escape_status_banner.clear_status()
		return

	print("[SceneTransition] ERROR opening Download Full Assets URL. Code: ", err)
	var copied: bool = _copy_url_to_clipboard(url)
	if is_instance_valid(_escape_status_banner):
		var msg_key: String = (
			DOWNLOAD_LINK_ERROR_COPIED_KEY if copied else DOWNLOAD_LINK_ERROR_MANUAL_KEY
		)
		_escape_status_banner.show_error(msg_key, [url])


## Opens [param url] in the system web browser.
func _open_external_url(url: String) -> Error:
	return OS.shell_open(url)


## Copies [param url] to the system clipboard unless running headless.
func _copy_url_to_clipboard(url: String) -> bool:
	if DisplayServer.get_name() == "headless":
		return false
	DisplayServer.clipboard_set(url)
	return true


## Exits the current scene back to the main menu from the global escape fallback overlay.
func _on_escape_return_to_menu_pressed() -> void:
	dismiss_escape_overlay(false)
	var tree: SceneTree = get_tree()
	if is_instance_valid(tree):
		tree.paused = false
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	change_scene_to_file(MAIN_MENU_SCENE_PATH, 0.3)


## Frame polling checking background loading status at 60 FPS.
func _process(_delta: float) -> void:
	if _state != TransitionState.LOADING:
		return
	var status: ResourceLoader.ThreadLoadStatus = ResourceLoader.load_threaded_get_status(
		_loading_target_path, _progress_array
	)
	var current_progress: float = 0.0
	if not _progress_array.is_empty():
		var raw_val: Variant = _progress_array[0]
		if raw_val is float:
			current_progress = raw_val
		elif raw_val is int:
			var int_val: int = raw_val
			current_progress = float(int_val)
	loading_progress_updated.emit(current_progress)

	match status:
		ResourceLoader.THREAD_LOAD_LOADED:
			set_process(false)
			_finalize_scene_swap()
		ResourceLoader.THREAD_LOAD_FAILED, ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
			set_process(false)
			_enter_error_state(
				_loading_target_path,
				DEFAULT_ERROR_MESSAGE,
				"[SceneTransition] Threaded load failed for: " + _loading_target_path
			)


## Constructs and anchors the full-screen blackout ColorRect.
func _setup_overlay_rect() -> void:
	_rect = ColorRect.new()
	_rect.name = "TransitionOverlay"
	_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_rect.color = Color(0.0, 0.0, 0.0, 0.0)
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_rect)
	print("[SceneTransition] Full-screen overlay rect initialized.")


## Lazily builds the inline recovery overlay with Retry and Return to Main Menu controls.
func _ensure_error_overlay() -> void:
	if is_instance_valid(_error_overlay):
		return

	var overlay: SceneLoadRecoveryOverlay = SceneLoadRecoveryOverlay.new(
		"Unable to Load Scene", true, "ErrorRecoveryOverlay", "ErrorTitleLabel", "ErrorMessageLabel"
	)
	overlay.retry_requested.connect(_on_retry_pressed)
	overlay.return_to_menu_requested.connect(_on_return_to_menu_pressed)
	add_child(overlay)

	_error_overlay = overlay
	_error_title_label = overlay.title_label
	_error_message_label = overlay.message_label
	_error_retry_button = overlay.retry_button
	_error_return_button = overlay.return_to_menu_button
	_error_overlay.set_message_key(_error_message_key, _translate_error_message)


## Starts fade-out and queues asynchronous scene loading for [param target_path].
func change_scene_to_file(target_path: String, fade_duration: float = 0.4) -> void:
	if _state != TransitionState.IDLE:
		push_warning("[SceneTransition] Scene transition already in progress.")
		return

	_loading_target_path = target_path
	_last_fade_duration = maxf(fade_duration, 0.0)

	if target_path.is_empty() or not ResourceLoader.exists(target_path):
		_enter_error_state(
			target_path,
			MISSING_SCENE_ERROR_MESSAGE,
			"[SceneTransition] Target scene path does not exist: " + target_path
		)
		return

	if is_instance_valid(_error_overlay):
		_error_overlay.dismiss()
	if is_escape_overlay_visible():
		dismiss_escape_overlay(false)
		var tree: SceneTree = get_tree()
		if is_instance_valid(tree):
			tree.paused = false

	print("[SceneTransition] Starting scene transition to: ", target_path)
	_state = TransitionState.FADING_OUT
	_rect.mouse_filter = Control.MOUSE_FILTER_STOP

	_fade_tween = Utilities.reset_tween(self, _fade_tween)
	if not is_instance_valid(_fade_tween):
		_on_fade_out_finished()
		return
	_fade_tween.set_trans(Tween.TRANS_CUBIC)
	_fade_tween.set_ease(Tween.EASE_IN_OUT)
	_fade_tween.tween_property(_rect, "color:a", 1.0, _last_fade_duration)
	_fade_tween.finished.connect(_on_fade_out_finished)


## Handles completion of fade-out and triggers background resource loading.
func _on_fade_out_finished() -> void:
	if _state != TransitionState.FADING_OUT:
		return
	transition_halfway.emit()
	var err: Error = ResourceLoader.load_threaded_request(_loading_target_path, "PackedScene")
	if err != OK:
		_enter_error_state(
			_loading_target_path,
			DEFAULT_ERROR_MESSAGE,
			"[SceneTransition] Threaded request failed with code: " + str(err)
		)
		return
	_state = TransitionState.LOADING
	set_process(true)


## Instantiates loaded [PackedScene], emits [signal scene_swapped], and fades back in.
func _finalize_scene_swap() -> void:
	var swapped_path: String = _loading_target_path
	var packed_scene: PackedScene = ResourceLoader.load_threaded_get(swapped_path) as PackedScene
	if not is_instance_valid(packed_scene):
		_enter_error_state(
			swapped_path,
			DEFAULT_ERROR_MESSAGE,
			"[SceneTransition] Loaded resource is not a valid PackedScene: " + swapped_path
		)
		return

	var swap_err: Error = get_tree().change_scene_to_packed(packed_scene)
	if swap_err != OK:
		_enter_error_state(
			swapped_path,
			DEFAULT_ERROR_MESSAGE,
			"[SceneTransition] change_scene_to_packed failed with code: " + str(swap_err)
		)
		return

	await get_tree().process_frame
	print("[SceneTransition] Swapped active scene to: ", swapped_path)
	scene_swapped.emit(swapped_path)
	_fade_in_overlay(0.4)
	_trigger_transition_autosave(swapped_path)


## Writes a rolling autosave for playable level transitions when not loading an existing save.
func _trigger_transition_autosave(swapped_path: String) -> void:
	if not is_instance_valid(SaveManager):
		return
	if SaveManager.is_loading_save():
		return
	if not SaveManager.is_autosave_eligible_level(swapped_path):
		return
	var level_label: String = swapped_path.get_file().get_basename().replace("_", " ").capitalize()
	SaveManager.autosave(level_label)


## Fades overlay back to transparent and restores input control on success.
func _fade_in_overlay(duration: float) -> void:
	_state = TransitionState.FADING_IN
	_fade_tween = Utilities.reset_tween(self, _fade_tween)
	if not is_instance_valid(_fade_tween):
		_rect.color.a = 0.0
		_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_state = TransitionState.IDLE
		transition_completed.emit()
		return
	_fade_tween.set_trans(Tween.TRANS_CUBIC)
	_fade_tween.set_ease(Tween.EASE_IN_OUT)
	_fade_tween.tween_property(_rect, "color:a", 0.0, duration)
	_fade_tween.finished.connect(
		func() -> void:
			_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_state = TransitionState.IDLE
			transition_completed.emit()
			print("[SceneTransition] Transition sequence fully completed.")
	)


## Transitions into ERROR state, clears blackout, restores cursor, and shows recovery UI.
func _enter_error_state(target_path: String, user_message: String, internal_detail: String) -> void:
	push_error(internal_detail)
	set_process(false)
	_state = TransitionState.ERROR
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

	_error_message_key = user_message
	var localized_message: String = _translate_error_message(user_message)
	_ensure_error_overlay()
	if is_instance_valid(_error_overlay):
		_error_overlay.present(user_message, _translate_error_message)

	_fade_out_blackout_for_error(0.3)
	transition_failed.emit(target_path, localized_message)


## Fades the blackout ColorRect to transparent on error without emitting transition_completed.
func _fade_out_blackout_for_error(duration: float) -> void:
	if not is_instance_valid(_rect):
		return
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _rect.color.a <= 0.001:
		_rect.color.a = 0.0
		Utilities.safe_kill_tween(_fade_tween)
		_fade_tween = null
		return
	_fade_tween = Utilities.reset_tween(self, _fade_tween)
	if not is_instance_valid(_fade_tween):
		_rect.color.a = 0.0
		return
	_fade_tween.set_trans(Tween.TRANS_CUBIC)
	_fade_tween.set_ease(Tween.EASE_OUT)
	_fade_tween.tween_property(_rect, "color:a", 0.0, duration)


## Retries loading the previously failed target scene.
func _on_retry_pressed() -> void:
	var retry_path: String = _loading_target_path
	dismiss_error_overlay()
	change_scene_to_file(retry_path, _last_fade_duration)


## Routes back to the main menu from the inline error recovery prompt.
func _on_return_to_menu_pressed() -> void:
	dismiss_error_overlay()
	change_scene_to_file(MAIN_MENU_SCENE_PATH, 0.3)
