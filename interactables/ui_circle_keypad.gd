## 2D circle timing minigame matching keys with radial cues.
class_name UICircleTimingKeypad
extends Control

## Emitted when puzzle is fully cleared.
signal code_entered(code: String)

## Emitted on key press during minigame.
signal button_clicked(button_name: String)

## Emitted to trigger viewport redraw.
signal display_updated

## Emitted on failure lockout with damage payload.
signal puzzle_failed(damage: int)

## Maps canonical direction codes to [InputMap] movement actions.
const DIRECTION_ACTIONS: Dictionary[String, StringName] = {
	"W": &"forward",
	"A": &"left",
	"S": &"backward",
	"D": &"right",
}

## Maps [InputMap] movement action names back to canonical direction codes.
const ACTION_TO_DIRECTION: Dictionary[String, String] = {
	"FORWARD": "W",
	"LEFT": "A",
	"BACKWARD": "S",
	"RIGHT": "D",
}

## Target stages required to solve puzzle.
@export var required_stages: int = 3

## Maximum attempts allowed before reset.
@export var max_tries: int = 5

## Overload damage dealt to player on reset.
@export var fail_damage: int = 20

## Health restored to player on flawless victory.
@export var perfect_heal_amount: int = 25

## Radius pixel tolerance for a successful match.
@export var hit_tolerance: float = 14.0

## Period length in seconds for circle cycle.
@export var cycle_duration: float = 2.4

## Outline color of static target circle.
@export var target_color: Color = Color.WHITE

## Outline color of animated pulse circle.
@export var pulse_color: Color = Color.DEEP_SKY_BLUE

## Remaining tries before lockout reset.
var tries_remaining: int = 5

## Count of stages cleared in current attempt.
var current_stage: int = 0

## True if completed without misses or late hits.
var is_flawless: bool = true

## True while minigame is actively processing.
var is_active: bool = false

## Target circle radius in pixels.
var target_radius: float = 80.0

## Current animated circle radius.
var current_radius: float = 25.0

## Minimum radius of expanding circle.
var min_radius: float = 30.0

## Maximum radius of expanding circle.
var max_radius: float = 180.0

## Elapsed time within active pulse cycle.
var cycle_timer: float = 0.0

## Current active WASD key required.
var active_key: String = "W"

## Input lock flag during transitions.
var is_locked: bool = false

## Interacting player reference for health updates.
var linked_player: CharacterBody3D = null

## Key candidates for challenge pool.
var key_candidates: Array[String] = ["W", "A", "S", "D"]

## One-shot timer restarting the puzzle after an overload lockout.
var _overload_timer: Timer = null

## Canvas control drawing timing circles.
@onready var circle_canvas: Control = $CircleCanvas

## Icon display for active key prompt.
@onready var prompt_icon: TextureRect = $CenterContainer/PromptIcon

## Fallback label for active key prompt.
@onready var prompt_label: Label = $CenterContainer/PromptLabel

## Status label displaying tries and stages.
@onready var status_label: Label = $StatusLabel


## Connects draw signals, modality updates, and hides initial cues.
func _ready() -> void:
	print("UICircleTimingKeypad: Initializing timing minigame in dormant state.")
	set_process(false)
	if is_instance_valid(circle_canvas):
		circle_canvas.draw.connect(_on_canvas_draw)
	if is_instance_valid(UIFocusManager):
		if not UIFocusManager.input_modality_changed.is_connected(_on_input_modality_changed):
			UIFocusManager.input_modality_changed.connect(_on_input_modality_changed)
	_hide_challenge_elements()


## Stops overload timers, clears lockout state, and disconnects modality signal on tree exit.
func _exit_tree() -> void:
	if is_instance_valid(_overload_timer):
		_overload_timer.stop()
	is_locked = false
	if is_instance_valid(UIFocusManager):
		if UIFocusManager.input_modality_changed.is_connected(_on_input_modality_changed):
			UIFocusManager.input_modality_changed.disconnect(_on_input_modality_changed)


## Animates circle pulse and detects cycle timeout.
func _process(delta: float) -> void:
	if not is_active or is_locked:
		return

	cycle_timer += delta
	if cycle_timer >= cycle_duration:
		# print("UICircleTimingKeypad: Full cycle elapsed without matching key.")
		cycle_timer = 0.0
		_handle_failure()
		return

	var progress: float = cycle_timer / cycle_duration
	var wave: float = sin(progress * PI)
	current_radius = lerpf(min_radius, max_radius, wave)

	if is_instance_valid(circle_canvas):
		circle_canvas.queue_redraw()
	display_updated.emit()


## Draws target and animated circles on canvas.
func _on_canvas_draw() -> void:
	if not is_active:
		return
	var center: Vector2 = circle_canvas.size * 0.5
	circle_canvas.draw_arc(center, target_radius, 0.0, TAU, 64, target_color, 4.0, true)
	circle_canvas.draw_arc(center, current_radius, 0.0, TAU, 64, pulse_color, 3.0, true)


## Starts puzzle loop and resets attempt values.
func start_puzzle() -> void:
	if is_queued_for_deletion():
		return
	if is_instance_valid(_overload_timer):
		_overload_timer.stop()
	print("UICircleTimingKeypad: Activating minigame loop.")
	is_active = true
	is_flawless = true
	current_stage = 0
	tries_remaining = max_tries
	is_locked = false
	cycle_timer = 0.0
	set_process(true)
	_pick_random_challenge()
	_update_status_ui()


## Stops puzzle loop and clears visual prompts.
func stop_puzzle() -> void:
	print("UICircleTimingKeypad: Deactivating minigame loop.")
	if is_instance_valid(_overload_timer):
		_overload_timer.stop()
	is_active = false
	set_process(false)
	_hide_challenge_elements()
	if is_instance_valid(circle_canvas):
		circle_canvas.queue_redraw()
	display_updated.emit()


## Binds interacting player [CharacterBody3D] reference.
func set_player_reference(player: CharacterBody3D) -> void:
	print("UICircleTimingKeypad: Player reference bound -> ", player)
	linked_player = player


## Selects random radius and updates key prompt.
func _pick_random_challenge() -> void:
	target_radius = randf_range(min_radius + 25.0, max_radius - 25.0)
	active_key = key_candidates.pick_random()
	print("UICircleTimingKeypad: Target: ", target_radius, " Key: ", active_key)
	_refresh_prompt_display()


## Refreshes prompt icon and fallback label from [InputHelper] for the active input modality.
func _refresh_prompt_display() -> void:
	var action_name: StringName = DIRECTION_ACTIONS.get(active_key, &"forward")
	var prefer_gamepad: bool = (
		is_instance_valid(UIFocusManager) and UIFocusManager.is_using_gamepad()
	)
	var found_tex: Texture2D = null
	var fallback_label: String = active_key

	if is_instance_valid(InputHelper):
		found_tex = InputHelper.get_action_icon_for_modality(action_name, prefer_gamepad)
		fallback_label = InputHelper.get_action_label_for_modality(
			action_name, prefer_gamepad, active_key
		)

	if is_instance_valid(prompt_label):
		prompt_label.text = fallback_label

	if found_tex != null:
		if is_instance_valid(prompt_icon):
			prompt_icon.texture = found_tex
			prompt_icon.visible = true
		if is_instance_valid(prompt_label):
			prompt_label.visible = false
	else:
		if is_instance_valid(prompt_label):
			prompt_label.visible = true
		if is_instance_valid(prompt_icon):
			prompt_icon.visible = false

	display_updated.emit()


## Updates active prompt visuals immediately when input modality switches.
func _on_input_modality_changed(_modality: int) -> void:
	if is_active and not is_locked:
		_refresh_prompt_display()


## Validates key input, radius timing, and flawless state.
func handle_key_input(key_name: String) -> void:
	if not is_active or is_locked:
		return

	var raw_key: String = key_name.to_upper()
	var pressed_key: String = ACTION_TO_DIRECTION.get(raw_key, raw_key)
	print("UICircleTimingKeypad: Key received -> ", pressed_key)
	button_clicked.emit(pressed_key)

	var diff: float = absf(current_radius - target_radius)
	var is_radius_matched: bool = diff <= hit_tolerance
	var is_key_matched: bool = pressed_key == active_key

	if is_radius_matched and is_key_matched:
		var is_expanding: bool = cycle_timer <= (cycle_duration * 0.5)
		var hit_before_larger: bool = is_expanding and (current_radius <= target_radius)

		if not hit_before_larger:
			print("UICircleTimingKeypad: Hit registered after target size. Flawless forfeited.")
			is_flawless = false

		current_stage += 1
		print("UICircleTimingKeypad: Stage cleared -> ", current_stage, "/", required_stages)
		if current_stage >= required_stages:
			_complete_puzzle()
		else:
			cycle_timer = 0.0
			_pick_random_challenge()
			_update_status_ui()
	else:
		print("UICircleTimingKeypad: Failed match. Diff: ", diff)
		is_flawless = false
		_handle_failure()


## Awards heal on flawless run and emits [signal code_entered].
func _complete_puzzle() -> void:
	print("UICircleTimingKeypad: All stages completed.")
	is_locked = true
	set_process(false)

	if is_flawless and perfect_heal_amount > 0:
		print("UICircleTimingKeypad: Flawless run! Healing player: ", perfect_heal_amount)
		if is_instance_valid(linked_player):
			var health_comp: HealthComponent = (
				NodeQuery.find_first_child_of_type(linked_player, HealthComponent)
				as HealthComponent
			)
			if is_instance_valid(health_comp):
				health_comp.heal(perfect_heal_amount)
			elif linked_player.has_method(&"heal"):
				linked_player.call(&"heal", perfect_heal_amount)
		if is_instance_valid(status_label):
			status_label.text = "PERFECT OVERRIDE! (+%d HP)" % perfect_heal_amount
			status_label.add_theme_color_override("font_color", Color.CYAN)
	else:
		if is_instance_valid(status_label):
			status_label.text = "SYSTEM OVERRIDE ACCEPTED"
			status_label.add_theme_color_override("font_color", Color.SPRING_GREEN)

	_hide_challenge_elements()
	if is_instance_valid(circle_canvas):
		circle_canvas.queue_redraw()
	display_updated.emit()
	code_entered.emit(active_key)


## Deducts tries, applies damage on zero tries, and resets.
func _handle_failure() -> void:
	current_stage = 0
	if max_tries > 0:
		tries_remaining -= 1
		print("UICircleTimingKeypad: Attempts left -> ", tries_remaining)

	if max_tries > 0 and tries_remaining <= 0:
		print("UICircleTimingKeypad: Attempts exhausted. Triggering overload.")
		is_locked = true
		set_process(false)
		display_result(false)

		if is_instance_valid(linked_player):
			var health_comp: HealthComponent = (
				NodeQuery.find_first_child_of_type(linked_player, HealthComponent)
				as HealthComponent
			)
			if is_instance_valid(health_comp):
				print("UICircleTimingKeypad: Applying overload damage: ", fail_damage)
				health_comp.take_damage(fail_damage)
			elif linked_player.has_method(&"take_damage"):
				print("UICircleTimingKeypad: Applying overload damage: ", fail_damage)
				linked_player.call(&"take_damage", fail_damage)

		puzzle_failed.emit(fail_damage)
		if is_inside_tree() and not is_queued_for_deletion():
			var timer: Timer = _ensure_overload_timer()
			timer.start(1.6)
	else:
		cycle_timer = 0.0
		_update_status_ui()
		_pick_random_challenge()


## Lazily creates and attaches the one-shot child [Timer] governing overload recovery.
func _ensure_overload_timer() -> Timer:
	if not is_instance_valid(_overload_timer):
		_overload_timer = Timer.new()
		_overload_timer.name = "OverloadTimer"
		_overload_timer.one_shot = true
		_overload_timer.process_mode = Node.PROCESS_MODE_ALWAYS
		add_child(_overload_timer)
		Utilities.safe_connect(_overload_timer.timeout, _on_overload_timer_timeout)
	return _overload_timer


## Restarts the puzzle when [member _overload_timer] expires while still in the scene tree.
func _on_overload_timer_timeout() -> void:
	if not is_inside_tree() or is_queued_for_deletion():
		return
	start_puzzle()


## Hides key icon and label prompts.
func _hide_challenge_elements() -> void:
	if is_instance_valid(prompt_icon):
		prompt_icon.visible = false
	if is_instance_valid(prompt_label):
		prompt_label.visible = false


## Updates stage and remaining attempt labels.
func _update_status_ui() -> void:
	var tries_text: String = "INF" if max_tries <= 0 else str(tries_remaining)
	if is_instance_valid(status_label):
		status_label.text = (
			"STAGE: %d/%d  |  TRIES: %s" % [current_stage, required_stages, tries_text]
		)
		status_label.remove_theme_color_override("font_color")
	display_updated.emit()


## Updates status label on validation failure.
func display_result(is_correct: bool) -> void:
	print("UICircleTimingKeypad: Displaying validation result -> ", is_correct)
	if not is_correct and is_instance_valid(status_label):
		status_label.text = "OVERLOAD DETECTED"
		status_label.add_theme_color_override("font_color", Color.ORANGE_RED)
	display_updated.emit()
