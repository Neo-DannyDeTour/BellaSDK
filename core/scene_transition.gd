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

## Default player-facing message shown when a scene cannot be loaded.
const DEFAULT_ERROR_MESSAGE: String = (
	"We couldn't open that area right now. " + "Please try again or return to the main menu."
)

## Current lifecycle state of the transition manager.
var _state: TransitionState = TransitionState.IDLE

## Full-screen color rectangle overlay for transition fades.
var _rect: ColorRect = null

## Inline recovery overlay displayed when a transition fails.
var _error_overlay: Control = null

## Label displaying the player-facing error message inside the recovery overlay.
var _error_message_label: Label = null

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


## Returns the current transition lifecycle state.
func get_state() -> TransitionState:
	return _state


## Dismisses the inline error overlay and returns the transition manager to IDLE.
func dismiss_error_overlay() -> void:
	if is_instance_valid(_error_overlay):
		_error_overlay.visible = false
	if is_instance_valid(_rect):
		_rect.color.a = 0.0
		_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_state = TransitionState.IDLE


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

	var backdrop: ColorRect = ColorRect.new()
	backdrop.name = "ErrorRecoveryOverlay"
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color(0.05, 0.05, 0.07, 0.85)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	backdrop.visible = false

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.add_child(center)

	var panel: PanelContainer = PanelContainer.new()
	panel.custom_minimum_size = Vector2(460.0, 0.0)
	center.add_child(panel)

	var margin: MarginContainer = MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 24)
	margin.add_theme_constant_override("margin_top", 24)
	margin.add_theme_constant_override("margin_right", 24)
	margin.add_theme_constant_override("margin_bottom", 24)
	panel.add_child(margin)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 16)
	margin.add_child(vbox)

	var title_label: Label = Label.new()
	title_label.name = "ErrorTitleLabel"
	title_label.text = "Unable to Load Scene"
	title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title_label)

	var msg_label: Label = Label.new()
	msg_label.name = "ErrorMessageLabel"
	msg_label.text = DEFAULT_ERROR_MESSAGE
	msg_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	msg_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(msg_label)
	_error_message_label = msg_label

	var buttons_row: HBoxContainer = HBoxContainer.new()
	buttons_row.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons_row.add_theme_constant_override("separation", 12)
	vbox.add_child(buttons_row)

	var retry_button: Button = Button.new()
	retry_button.name = "RetryButton"
	retry_button.text = "Retry"
	retry_button.pressed.connect(_on_retry_pressed)
	buttons_row.add_child(retry_button)

	var menu_button: Button = Button.new()
	menu_button.name = "ReturnToMenuButton"
	menu_button.text = "Return to Main Menu"
	menu_button.pressed.connect(_on_return_to_menu_pressed)
	buttons_row.add_child(menu_button)

	add_child(backdrop)
	_error_overlay = backdrop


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
			"The requested area could not be found. Please try again or return to the main menu.",
			"[SceneTransition] Target scene path does not exist: " + target_path
		)
		return

	if is_instance_valid(_error_overlay):
		_error_overlay.visible = false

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

	MaterialCache.clear_cache()
	await get_tree().process_frame
	print("[SceneTransition] Swapped active scene to: ", swapped_path)
	scene_swapped.emit(swapped_path)
	_fade_in_overlay(0.4)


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

	_ensure_error_overlay()
	if is_instance_valid(_error_message_label):
		_error_message_label.text = user_message
	if is_instance_valid(_error_overlay):
		_error_overlay.visible = true

	_fade_out_blackout_for_error(0.3)
	transition_failed.emit(target_path, user_message)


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
