## A standalone terminal that allows playtesters to submit feedback via an external web browser.
##
## Animates floating icons when looked at by the player, confirms external browser launches while
## pausing gameplay and freeing the cursor, and displays localized recovery UI on invalid links or
## browser launch failures.
class_name FeedbackStation
extends StaticBody3D

## Reusable pause-safe confirmation dialog scene for confirming external browser launches.
const MENU_CONFIRM_DIALOG_SCENE: PackedScene = preload("res://ui/menu_confirm_dialog.tscn")

## Localized 3D label text displayed above the feedback station.
const LABEL_TEXT_KEY: String = "Leave Feedback"

## Localized title key for the external feedback link confirmation dialog.
const CONFIRM_TITLE_KEY: String = "Open Feedback Form?"

## Localized body key explaining that an external browser window will open to [member form_url].
const CONFIRM_BODY_KEY: String = "This will open an external feedback form in your web browser: %s"

## Localized confirm button key for opening the external feedback URL.
const CONFIRM_ACTION_KEY: String = "Open Link"

## Localized title key displayed when [member form_url] fails scheme validation.
const INVALID_URL_TITLE_KEY: String = "Invalid Feedback Link"

## Localized body key explaining why an invalid non-HTTPS URL was blocked.
const INVALID_URL_BODY_KEY: String = (
	"This feedback link is invalid and cannot be opened. "
	+ "Only secure https:// links are allowed."
)

## Localized title key displayed when the system web browser cannot be launched.
const OPEN_FAILED_TITLE_KEY: String = "Unable to Open Browser"

## Localized body key displayed when the system web browser fails to launch.
const OPEN_FAILED_BODY_KEY: String = (
	"Could not open your web browser automatically. " + "Copy this link to open it manually: %s"
)

## Localized button key for copying the feedback URL to the system clipboard.
const COPY_URL_ACTION_KEY: String = "Copy URL"

## Localized button key shown after copying the feedback URL to the clipboard.
const URL_COPIED_ACTION_KEY: String = "URL Copied"

## Localized button key for closing the error recovery dialog.
const CLOSE_ACTION_KEY: String = "Close"

## Custom AcceptDialog action identifier for copying [member form_url].
const COPY_URL_CUSTOM_ACTION: String = "copy_url"

@export_category("Configuration")
## The secure web address opened when the player interacts with the station.
@export var form_url: String = "https://forms.gle/JnrmTWLiLv5Mhzfg8"

@export_category("Node References")
## Interaction component bound to the station's collision mesh.
@export var interact_comp: InteractComponent
## Floating 3D text describing the terminal.
@export var label: Label3D
## Floating 2D icon providing visual focus feedback.
@export var sprite: Sprite3D

## Caches the starting height of the sprite to allow smooth looping bounce animations.
var _sprite_initial_y: float = 0.0
## Active tween controller for managing hover animations.
var _hover_tween: Tween = null
## Pause-safe confirmation dialog shown before opening the external browser.
var _confirm_dialog: MenuConfirmDialog = null
## Pause-safe error dialog shown for invalid links or failed browser launches.
var _error_dialog: AcceptDialog = null
## Custom Copy URL button embedded in [member _error_dialog] for browser launch failures.
var _copy_url_button: Button = null
## Whether [member _saved_tree_paused] and [member _saved_mouse_mode] currently hold saved state.
var _has_saved_gameplay_state: bool = false
## Prior SceneTree paused flag captured before opening a feedback dialog.
var _saved_tree_paused: bool = false
## Prior mouse mode captured before opening a feedback dialog.
var _saved_mouse_mode: Input.MouseMode = Input.MOUSE_MODE_VISIBLE
## Tracks whether the confirmation dialog was accepted to avoid premature state restore on hide.
var _confirm_accepted: bool = false


## Stores initial coordinates, localizes the 3D label, and binds interaction signals.
func _ready() -> void:
	print("FeedbackStation: Initializing scene.")
	_refresh_label_localization()

	if is_instance_valid(sprite):
		_sprite_initial_y = sprite.position.y

	if is_instance_valid(interact_comp):
		# Connect to the signals emitted by your custom InteractComponent
		interact_comp.interacted.connect(_on_interacted)
		interact_comp.focused.connect(_on_focused)
		interact_comp.unfocused.connect(_on_unfocused)
	else:
		print("FeedbackStation: ERROR - InteractComponent is missing or not assigned!")


## Refreshes localized 3D label and dialog strings when the active locale changes.
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED:
		_refresh_label_localization()
		if is_instance_valid(_error_dialog):
			SettingsControlHelpers.refresh_localized_modal(_error_dialog)


## Restores saved pause and cursor state if the station exits the scene tree while a dialog is open.
func _exit_tree() -> void:
	_restore_gameplay_state()


## Returns true when either the confirmation or error dialog is currently visible.
func is_dialog_open() -> bool:
	var confirm_visible: bool = is_instance_valid(_confirm_dialog) and _confirm_dialog.visible
	var error_visible: bool = is_instance_valid(_error_dialog) and _error_dialog.visible
	return confirm_visible or error_visible


## Returns the active confirmation dialog instance, if created.
func get_confirm_dialog() -> MenuConfirmDialog:
	return _confirm_dialog


## Returns the active error dialog instance, if created.
func get_error_dialog() -> AcceptDialog:
	return _error_dialog


## Validates the configured URL scheme and opens a pause-safe confirmation or error dialog.
## [param _character]: The player character initiating the interaction.
func _on_interacted(_character: CharacterBody3D) -> void:
	if is_dialog_open():
		return

	print("FeedbackStation: Player interacted. Preparing external feedback link: ", form_url)

	if not form_url.begins_with("https://"):
		var error_msg: String = (
			"FeedbackStation ERROR: URL must begin with 'https://'. Blocked: " + form_url
		)
		print(error_msg)
		# Node path, not autoload identifier: identifier resolves on loader threads -> errors.
		# dynamic-autoload-lookup: ignore -- InGameConsole is a .tscn autoload (loader-thread safe)
		var console: Node = get_node_or_null(^"/root/InGameConsole")
		if is_instance_valid(console):
			console.call(&"log_error", error_msg)
		_enter_dialog_state()
		_show_error_dialog(INVALID_URL_TITLE_KEY, INVALID_URL_BODY_KEY, [], false)
		return

	var dlg: MenuConfirmDialog = _ensure_confirm_dialog()
	if not is_instance_valid(dlg):
		return

	_enter_dialog_state()
	_confirm_accepted = false
	(
		dlg
		. open_prompt(
			CONFIRM_TITLE_KEY,
			CONFIRM_BODY_KEY,
			CONFIRM_ACTION_KEY,
			_on_confirm_open_feedback,
			null,
			null,
			MenuConfirmDialog.DEFAULT_CANCEL_KEY,
			[form_url],
		)
	)


## Opens [param url] in the system web browser. Overridable for unit tests.
func _open_external_url(url: String) -> Error:
	return OS.shell_open(url)


## Returns the current mouse mode. Overridable for headless unit tests.
func _get_mouse_mode() -> Input.MouseMode:
	return Input.mouse_mode


## Updates [member Input.mouse_mode] unless running under the headless display server.
func _set_mouse_mode(mode: Input.MouseMode) -> void:
	if DisplayServer.get_name() == "headless":
		return
	Input.mouse_mode = mode


## Copies [param url] to the system clipboard unless running headless.
func _copy_url_to_clipboard(url: String) -> bool:
	if DisplayServer.get_name() == "headless":
		return false
	DisplayServer.clipboard_set(url)
	return true


## Reapplies localized text to [member label].
func _refresh_label_localization() -> void:
	if is_instance_valid(label):
		label.text = tr(LABEL_TEXT_KEY)


## Captures current pause and mouse state, pauses gameplay, and reveals the mouse cursor.
func _enter_dialog_state() -> void:
	if not _has_saved_gameplay_state:
		var tree: SceneTree = get_tree()
		_saved_tree_paused = tree.paused if is_instance_valid(tree) else false
		_saved_mouse_mode = _get_mouse_mode()
		_has_saved_gameplay_state = true

	var active_tree: SceneTree = get_tree()
	if is_instance_valid(active_tree):
		active_tree.paused = true
	_set_mouse_mode(Input.MOUSE_MODE_VISIBLE)


## Restores the saved pause state and mouse mode without unpausing pre-paused sessions.
func _restore_gameplay_state() -> void:
	if not _has_saved_gameplay_state:
		return
	var prior_paused: bool = _saved_tree_paused
	var prior_mouse_mode: Input.MouseMode = _saved_mouse_mode
	_has_saved_gameplay_state = false

	var tree: SceneTree = get_tree()
	if is_instance_valid(tree):
		tree.paused = prior_paused
	_set_mouse_mode(prior_mouse_mode)


## Lazily creates and attaches the pause-safe [MenuConfirmDialog].
func _ensure_confirm_dialog() -> MenuConfirmDialog:
	if is_instance_valid(_confirm_dialog):
		return _confirm_dialog
	var raw_dialog: Node = MENU_CONFIRM_DIALOG_SCENE.instantiate()
	var dlg: MenuConfirmDialog = raw_dialog as MenuConfirmDialog
	if not is_instance_valid(dlg):
		if is_instance_valid(raw_dialog):
			raw_dialog.queue_free()
		return null
	dlg.name = "FeedbackConfirmDialog"
	dlg.confirmed.connect(_on_confirm_dialog_accepted)
	dlg.canceled.connect(_on_confirm_dialog_dismissed)
	dlg.close_requested.connect(_on_confirm_dialog_dismissed)
	dlg.visibility_changed.connect(_on_confirm_dialog_visibility_changed)
	add_child(dlg)
	_confirm_dialog = dlg
	return _confirm_dialog


## Lazily creates and attaches the pause-safe error recovery [AcceptDialog].
func _ensure_error_dialog() -> AcceptDialog:
	if is_instance_valid(_error_dialog):
		return _error_dialog
	var dlg: AcceptDialog = AcceptDialog.new()
	dlg.name = "FeedbackErrorDialog"
	dlg.process_mode = Node.PROCESS_MODE_ALWAYS
	dlg.initial_position = Window.WINDOW_INITIAL_POSITION_CENTER_MAIN_WINDOW_SCREEN
	dlg.min_size = MenuConfirmDialog.DEFAULT_MIN_SIZE
	_copy_url_button = dlg.add_button(tr(COPY_URL_ACTION_KEY), false, COPY_URL_CUSTOM_ACTION)
	dlg.confirmed.connect(_on_error_dialog_dismissed)
	dlg.canceled.connect(_on_error_dialog_dismissed)
	dlg.close_requested.connect(_on_error_dialog_dismissed)
	dlg.custom_action.connect(_on_error_dialog_custom_action)
	dlg.visibility_changed.connect(_on_error_dialog_visibility_changed)
	dlg.window_input.connect(_on_error_dialog_window_input)
	add_child(dlg)
	dlg.hide()
	_error_dialog = dlg
	return _error_dialog


## Displays the pause-safe localized error dialog with optional Copy URL action.
func _show_error_dialog(
	title_key: String,
	body_key: String,
	body_args: Array = [],
	show_copy_button: bool = false,
) -> void:
	var dlg: AcceptDialog = _ensure_error_dialog()
	if not is_instance_valid(dlg):
		_restore_gameplay_state()
		return

	var custom_buttons: Array[Dictionary] = []
	if is_instance_valid(_copy_url_button):
		_copy_url_button.visible = show_copy_button
		custom_buttons.append({"button": _copy_url_button, "key": COPY_URL_ACTION_KEY})

	SettingsControlHelpers.register_localized_modal(
		dlg, title_key, CLOSE_ACTION_KEY, "", body_key, custom_buttons
	)
	if not body_args.is_empty():
		SettingsControlHelpers.set_localized_modal_body(dlg, body_key, body_args)

	var lbl: Label = dlg.get_label()
	if is_instance_valid(lbl):
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lbl.custom_minimum_size = Vector2(MenuConfirmDialog.DEFAULT_LABEL_MIN_WIDTH, 0.0)

	dlg.reset_size()
	dlg.size = Vector2i(
		maxi(dlg.size.x, MenuConfirmDialog.DEFAULT_MIN_SIZE.x),
		maxi(dlg.size.y, MenuConfirmDialog.DEFAULT_MIN_SIZE.y),
	)
	dlg.popup_centered()
	var ok_btn: Button = dlg.get_ok_button()
	if is_instance_valid(ok_btn) and ok_btn.is_visible_in_tree():
		ok_btn.grab_focus()


## Marks confirmation acceptance before [MenuConfirmDialog] hides and invokes the confirm callback.
func _on_confirm_dialog_accepted() -> void:
	_confirm_accepted = true


## Opens [member form_url] after explicit player confirmation, showing recovery UI on failure.
func _on_confirm_open_feedback() -> void:
	_confirm_accepted = false
	var err: Error = _open_external_url(form_url)
	if err == OK:
		_restore_gameplay_state()
		return

	print("FeedbackStation: ERROR opening URL. Code: ", err)
	_show_error_dialog(OPEN_FAILED_TITLE_KEY, OPEN_FAILED_BODY_KEY, [form_url], true)


## Restores gameplay state when the confirmation dialog is canceled or closed.
func _on_confirm_dialog_dismissed() -> void:
	_confirm_accepted = false
	_restore_gameplay_state()


## Restores gameplay state when the confirmation dialog hides without confirmation.
func _on_confirm_dialog_visibility_changed() -> void:
	if is_instance_valid(_confirm_dialog) and not _confirm_dialog.visible and not _confirm_accepted:
		_restore_gameplay_state()


## Copies [member form_url] to the clipboard when the player triggers the Copy URL button.
func _on_error_dialog_custom_action(action: StringName) -> void:
	if action != StringName(COPY_URL_CUSTOM_ACTION):
		return
	var copied: bool = _copy_url_to_clipboard(form_url)
	if copied and is_instance_valid(_copy_url_button):
		_copy_url_button.text = tr(URL_COPIED_ACTION_KEY)


## Restores gameplay state when the error dialog is closed.
func _on_error_dialog_dismissed() -> void:
	if is_instance_valid(_error_dialog) and _error_dialog.visible:
		_error_dialog.hide()
	_restore_gameplay_state()


## Restores gameplay state if the error dialog is hidden directly.
func _on_error_dialog_visibility_changed() -> void:
	if is_instance_valid(_error_dialog) and not _error_dialog.visible:
		_restore_gameplay_state()


## Dismisses the error dialog on Gamepad B presses.
func _on_error_dialog_window_input(event: InputEvent) -> void:
	if not is_instance_valid(_error_dialog) or not _error_dialog.visible:
		return
	if event is InputEventJoypadButton:
		var joy_btn: InputEventJoypadButton = event as InputEventJoypadButton
		if joy_btn.is_pressed() and joy_btn.button_index == JOY_BUTTON_B:
			_on_error_dialog_dismissed()
			_error_dialog.set_input_as_handled()


## Activates highlight colors and begins the looping bobbing animation when looked at.
func _on_focused() -> void:
	print("FeedbackStation: Player focused on the station. Starting animation.")

	# Provide visual sugar when the player looks at it
	if is_instance_valid(label):
		label.modulate = Color(0.2, 1.0, 0.2)  # Highlight green

	if is_instance_valid(sprite):
		sprite.modulate = Color(0.2, 1.0, 0.2)

		# Kill the previous tween if it's currently running
		if is_instance_valid(_hover_tween):
			_hover_tween.kill()

		# Create a looping animation
		_hover_tween = create_tween()
		_hover_tween.set_loops()

		# Bounce up
		(
			_hover_tween
			. tween_property(sprite, "position:y", _sprite_initial_y + 0.15, 0.4)
			. set_trans(Tween.TRANS_SINE)
			. set_ease(Tween.EASE_IN_OUT)
		)

		# Bounce down
		(
			_hover_tween
			. tween_property(sprite, "position:y", _sprite_initial_y, 0.4)
			. set_trans(Tween.TRANS_SINE)
			. set_ease(Tween.EASE_IN_OUT)
		)


## Reverts colors and smooths the floating icon back to its original resting height.
func _on_unfocused() -> void:
	print("FeedbackStation: Player unfocused from the station. Stopping animation.")

	# Return to normal colors when looking away
	if is_instance_valid(label):
		label.modulate = Color.WHITE

	if is_instance_valid(sprite):
		sprite.modulate = Color.WHITE

		# Kill the bouncing loop
		if is_instance_valid(_hover_tween):
			_hover_tween.kill()

		# Smoothly return the sprite back to its exact starting height
		_hover_tween = create_tween()
		(
			_hover_tween
			. tween_property(sprite, "position:y", _sprite_initial_y, 0.2)
			. set_trans(Tween.TRANS_QUAD)
			. set_ease(Tween.EASE_OUT)
		)
