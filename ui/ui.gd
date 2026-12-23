## Root coordinator managing high-level UI visibility, inputs, and routing.
class_name UIController
extends CanvasLayer

## Action name for toggling the metrics panel via chord.
const ACTION_DEBUG_METRICS: StringName = &"debug_toggle_metrics"

## Action name for toggling UI visibility via chord.
const ACTION_DEBUG_UI: StringName = &"debug_toggle_ui"

## Action name for toggling render diagnostics via chord.
const ACTION_DEBUG_DIAGNOSTICS: StringName = &"debug_toggle_diagnostics"

## Action name for opening the developer console.
const ACTION_CONSOLE: StringName = &"console"

## Action name for opening the debug menu.
const ACTION_DEBUG_MENU: StringName = &"debug_menu"

## Tracks whether the user interface is currently hidden for clean screenshots.
var is_ui_hidden: bool = false

## Tracks whether the render diagnostics panel is currently open.
var _is_diagnostics_open: bool = false

## Security variable: Indicates if debug commands are allowed via input or events.
var is_debug_allowed: bool = OS.has_feature("debug")

## Tracks whether a chord combination was triggered while Tilde was held down.
var _tilde_chord_used: bool = false

## Tracks whether the Tilde/console key is currently held down.
var _tilde_held: bool = false

## Reference to the screen post-processing manager [ScreenEffectsManager].
@onready var screen_effects: ScreenEffectsManager = $ScreenEffectsManager

## Reference to the center reticle HUD [CrosshairHUD].
@onready var crosshair_hud: CrosshairHUD = $CrosshairHUD

## Reference to the player health and debuff status indicators.
@onready var player_status_hud: PlayerStatusHUD = $PlayerStatusHUD

## Reference to the notification and note reading overlay manager.
@onready var notification_hud: NotificationHUD = $NotificationHUD

## Reference to the developer debug tools overlay [DebugOverlay].
@onready var debug_overlay: DebugOverlay = $DebugOverlay

## Reference to the performance metrics panel.
@onready var metrics_panel: PanelContainer = $MetricsPanel

## Reference to the frame time graph visualizer.
@onready var frame_graph: ColorRect = $FrameGraph

## Reference to the render diagnostics panel [RenderDiagnosticsPanel].
@onready var diagnostics_panel: RenderDiagnosticsPanel = %DiagnosticsPanel


## Initializes UI processing modes, connects signals, and checks testbed status.
func _ready() -> void:
	print("UIController: _ready() called. Initializing UI coordinator.")
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().paused = false

	if is_instance_valid(metrics_panel):
		metrics_panel.hide()
	if is_instance_valid(frame_graph):
		frame_graph.hide()

	_connect_signals()
	_refresh_debug_toggle_labels()
	_check_if_testbed.call_deferred()


## Disconnects global signals when exiting the scene tree.
func _exit_tree() -> void:
	if is_instance_valid(Events):
		if Events.player_damaged.is_connected(_on_player_damaged):
			Events.player_damaged.disconnect(_on_player_damaged)
		if Events.player_healed.is_connected(_on_player_healed):
			Events.player_healed.disconnect(_on_player_healed)
		if Events.ui_visibility_toggle_requested.is_connected(_toggle_ui_elements):
			Events.ui_visibility_toggle_requested.disconnect(_toggle_ui_elements)
		if Events.metrics_panel_toggle_requested.is_connected(_toggle_metrics_panel):
			Events.metrics_panel_toggle_requested.disconnect(_toggle_metrics_panel)
		if Events.render_diagnostics_toggle_requested.is_connected(_toggle_diagnostics_panel):
			Events.render_diagnostics_toggle_requested.disconnect(_toggle_diagnostics_panel)
	if (
		is_instance_valid(GestureInputManager)
		and GestureInputManager.action_triggered.is_connected(_on_gesture_action_triggered)
	):
		GestureInputManager.action_triggered.disconnect(_on_gesture_action_triggered)


## Binds top-level event bus listeners to handle UI and gameplay state changes.
func _connect_signals() -> void:
	print("UIController: Connecting top-level event bus signals.")
	if not Events.player_damaged.is_connected(_on_player_damaged):
		Events.player_damaged.connect(_on_player_damaged)
	if not Events.player_healed.is_connected(_on_player_healed):
		Events.player_healed.connect(_on_player_healed)
	if not Events.ui_visibility_toggle_requested.is_connected(_toggle_ui_elements):
		Events.ui_visibility_toggle_requested.connect(_toggle_ui_elements)
	if not Events.metrics_panel_toggle_requested.is_connected(_toggle_metrics_panel):
		Events.metrics_panel_toggle_requested.connect(_toggle_metrics_panel)
	if not Events.render_diagnostics_toggle_requested.is_connected(_toggle_diagnostics_panel):
		Events.render_diagnostics_toggle_requested.connect(_toggle_diagnostics_panel)
	if (
		is_instance_valid(GestureInputManager)
		and not GestureInputManager.action_triggered.is_connected(_on_gesture_action_triggered)
	):
		GestureInputManager.action_triggered.connect(_on_gesture_action_triggered)


## Intercepts global debug hotkeys and blocked movement inputs.
## [param event] The [InputEvent] received from the engine.
func _input(event: InputEvent) -> void:
	if _handle_console_and_debug_hotkeys(event):
		return

	if event is InputEventKey and event.is_pressed() and not event.is_echo():
		if is_instance_valid(player_status_hud) and player_status_hud.is_immobilized:
			if (
				event.is_action_pressed(&"forward")
				or event.is_action_pressed(&"backward")
				or event.is_action_pressed(&"left")
				or event.is_action_pressed(&"right")
				or event.is_action_pressed(&"jump")
				or event.is_action_pressed(&"sprint")
			):
				if is_instance_valid(notification_hud):
					notification_hud.show_warning_message("Can't move!", 2.0)
		elif is_instance_valid(player_status_hud) and player_status_hud.is_sprint_blocked:
			if event.is_action_pressed(&"sprint"):
				if is_instance_valid(notification_hud):
					notification_hud.show_warning_message("Can't sprint", 2.0)


## Dispatches console toggle on unchorded Tilde release so Tilde+1..9 chords can fire.
func _handle_console_and_debug_hotkeys(event: InputEvent) -> bool:
	var is_tilde_event: bool = false
	var is_pressed: bool = false
	if event is InputEventKey:
		var key_ev: InputEventKey = event as InputEventKey
		if key_ev.is_echo():
			return false
		if (
			key_ev.physical_keycode in [KEY_QUOTELEFT, KEY_ASCIITILDE]
			or key_ev.keycode in [KEY_QUOTELEFT, KEY_ASCIITILDE]
		):
			is_tilde_event = true
			is_pressed = key_ev.is_pressed()
		elif InputMap.has_action(ACTION_CONSOLE) and event.is_action(ACTION_CONSOLE):
			is_tilde_event = true
			is_pressed = event.is_pressed()

	if is_tilde_event:
		# Let press pass through to GestureInputManager so _held_keys tracks Tilde.
		if is_pressed:
			_tilde_held = true
			_tilde_chord_used = false
			return false

		# On release: open/close console only if no chord was triggered while held.
		var should_toggle_console: bool = _tilde_held and not _tilde_chord_used
		_tilde_held = false
		_tilde_chord_used = false
		if should_toggle_console and is_debug_allowed:
			print("UIController: Unchorded console key released. Toggling console.")
			Events.console_toggle_requested.emit()
			get_viewport().set_input_as_handled()
			return true
		return false

	if not is_debug_allowed:
		return false

	var is_f3_or_debug_menu: bool = false
	if InputMap.has_action(ACTION_DEBUG_MENU) and event.is_action_pressed(ACTION_DEBUG_MENU):
		is_f3_or_debug_menu = true
	elif event is InputEventKey:
		var k_ev: InputEventKey = event as InputEventKey
		if k_ev.is_pressed() and not k_ev.is_echo() and k_ev.keycode == KEY_F3:
			is_f3_or_debug_menu = true

	if is_f3_or_debug_menu:
		print("UIController: Debug menu key pressed. Emitting console_toggle_requested.")
		Events.console_toggle_requested.emit()
		get_viewport().set_input_as_handled()
		return true

	return false


## Routes debug actions and marks chord consumption when triggered via [GestureInputManager].
func _on_gesture_action_triggered(action: String, gesture: String) -> void:
	if gesture in ["chord", "ordered_chord"] and _tilde_held:
		_tilde_chord_used = true

	match action:
		"debug_toggle_metrics":
			_tilde_chord_used = true
			print("UIController: Chord triggered -> debug_toggle_metrics")
			Events.metrics_panel_toggle_requested.emit()
		"debug_toggle_ui":
			_tilde_chord_used = true
			print("UIController: Chord triggered -> debug_toggle_ui")
			Events.ui_visibility_toggle_requested.emit()
		"debug_toggle_diagnostics":
			_tilde_chord_used = true
			print("UIController: Chord triggered -> debug_toggle_diagnostics")
			Events.render_diagnostics_toggle_requested.emit()
		"debug_toggle_4", "debug_toggle_5", "debug_toggle_6":
			_tilde_chord_used = true
			print("UIController: Chord triggered -> ", action, " (unassigned)")
		"debug_toggle_7", "debug_toggle_8", "debug_toggle_9":
			_tilde_chord_used = true
			print("UIController: Chord triggered -> ", action, " (unassigned)")


## Handles damage signals by triggering the screen pain flash effect.
## [param amount] Total damage taken by the player.
func _on_player_damaged(amount: int) -> void:
	print("UIController: _on_player_damaged() -> Took ", amount, " damage.")
	if is_instance_valid(screen_effects):
		screen_effects.trigger_pain_effect()


## Handles healing signals by pulsing the green recovery vignette.
## [param amount] Total health restored to the player.
func _on_player_healed(amount: int) -> void:
	print("UIController: _on_player_healed() -> Healed ", amount, " points.")
	if is_instance_valid(screen_effects):
		screen_effects.trigger_heal_effect()


## Refreshes localized debug button labels owned by [UIController] on locale change.
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED:
		_refresh_debug_toggle_labels()


## Synchronizes localized toggle labels on [member debug_overlay] buttons.
func _refresh_debug_toggle_labels() -> void:
	if not is_instance_valid(debug_overlay):
		return
	if is_instance_valid(debug_overlay.hide_ui_button):
		var hide_text: String = tr("Show UI") if is_ui_hidden else tr("Hide UI")
		debug_overlay.hide_ui_button.text = hide_text
		debug_overlay.hide_ui_button.tooltip_text = hide_text
	if is_instance_valid(debug_overlay.metrics_button):
		var metrics_open: bool = is_instance_valid(metrics_panel) and metrics_panel.visible
		var metrics_text: String = tr("Metrics ON") if metrics_open else tr("Metrics OFF")
		debug_overlay.metrics_button.text = metrics_text
		debug_overlay.metrics_button.tooltip_text = metrics_text
	if is_instance_valid(debug_overlay.render_diagnostic_button):
		var diag_text: String = (
			tr("Diagnostics ON") if _is_diagnostics_open else tr("Render Diagnostics")
		)
		debug_overlay.render_diagnostic_button.text = diag_text
		debug_overlay.render_diagnostic_button.tooltip_text = diag_text


## Toggles gameplay HUD visibility for clean screenshots or immersion.
func _toggle_ui_elements() -> void:
	is_ui_hidden = !is_ui_hidden
	var visibility: bool = !is_ui_hidden
	print("UIController: UI visibility toggled -> ", visibility)

	if is_instance_valid(crosshair_hud):
		crosshair_hud.visible = visibility
	if is_instance_valid(player_status_hud):
		player_status_hud.visible = visibility
	if is_instance_valid(screen_effects):
		screen_effects.visible = visibility

	if is_instance_valid(debug_overlay) and is_instance_valid(debug_overlay.hide_ui_button):
		var hide_text: String = tr("Show UI") if is_ui_hidden else tr("Hide UI")
		debug_overlay.hide_ui_button.text = hide_text
		debug_overlay.hide_ui_button.tooltip_text = hide_text


## Toggles metrics panel and frame graph visibility.
func _toggle_metrics_panel() -> void:
	print("UIController: Toggling metrics panel.")
	if is_instance_valid(metrics_panel) and metrics_panel.has_method(&"toggle_window"):
		metrics_panel.call(&"toggle_window")

		if is_instance_valid(frame_graph):
			frame_graph.visible = metrics_panel.visible

		if is_instance_valid(debug_overlay) and is_instance_valid(debug_overlay.metrics_button):
			var metrics_text: String = (
				tr("Metrics ON") if metrics_panel.visible else tr("Metrics OFF")
			)
			debug_overlay.metrics_button.text = metrics_text
			debug_overlay.metrics_button.tooltip_text = metrics_text


## Toggles the render diagnostics panel visibility.
func _toggle_diagnostics_panel() -> void:
	print("UIController: Toggling diagnostics panel.")
	if is_instance_valid(diagnostics_panel) and diagnostics_panel.has_method(&"toggle_window"):
		var toggle_result: Variant = diagnostics_panel.call(&"toggle_window")
		_is_diagnostics_open = toggle_result == true
		if (
			is_instance_valid(debug_overlay)
			and is_instance_valid(debug_overlay.render_diagnostic_button)
		):
			var diag_text: String = (
				tr("Diagnostics ON") if _is_diagnostics_open else tr("Render Diagnostics")
			)
			debug_overlay.render_diagnostic_button.text = diag_text
			debug_overlay.render_diagnostic_button.tooltip_text = diag_text


## Checks if current scene is a testbed or visual test level to show metrics.
func _check_if_testbed() -> void:
	print("UIController: Checking if current scene is TestbedMap or VisTest.")
	var current_scene: Node = get_tree().current_scene

	if not is_instance_valid(current_scene):
		return

	var scene_path: String = current_scene.scene_file_path.to_lower()
	if "testbed" in scene_path or "vistest_game" in scene_path:
		_toggle_metrics_panel()
