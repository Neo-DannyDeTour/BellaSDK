## One-time emergency stop button shutting down linked fans and status plaques.
@tool
class_name EmergencyVentButton
extends StaticBody3D

## Emitted once when the emergency button is pressed.
signal pressed

## Optional mechanical button click audio stream path resolved at runtime.
const CLICK_SFX_PATH: String = "res://assets/sounds/Button.mp3"

## Local -Z travel distance (meters) when depressing the button cap.
const CAP_DEPRESS_OFFSET: float = 0.025

## Indicator light emission energy when ready (green) vs triggered (red).
const READY_LIGHT_ENERGY: float = 2.0
## Indicator light emission energy after trigger.
const PRESSED_LIGHT_ENERGY: float = 1.4
## Node name used when auto-creating the persistent state indicator badge.
const STATE_INDICATOR_NODE_NAME: String = StateIndicatorBadge.DEFAULT_NODE_NAME
## Persistent non-color symbol text displayed while the button is armed and ready.
const STATE_TEXT_READY: String = "[O] READY"
## Persistent non-color symbol text displayed after the button has been pressed.
const STATE_TEXT_PRESSED: String = "[X] PRESSED"
## Default local offset placing the persistent badge cleanly above [member label_interact].
const STATE_BADGE_OFFSET: Vector3 = Vector3(0.0, 0.42, 0.12)

@export_category("Button Behavior")
## When true, the button latches permanently red after the first press.
@export var one_time_use: bool = true

## Node targets receiving [method stop_fan] or [method power_off] on press.
@export var targets: Array[Node3D] = []:
	set(value):
		targets = value
		_sync_transmitter()

## Status plaque nodes receiving [method set_ventilator_on] with false on press.
@export var plaque_targets: Array[Node3D] = []

@export_category("Visual & Audio References")
## Pressable cap node depressed along local -Z when triggered.
@export var pressable_part: Node3D = null

## Indicator [OmniLight3D] glowing green when ready and red once pressed.
@export var indicator_light: OmniLight3D = null

## Audio player playing the click sound on activation.
@export var click_sound: AudioStreamPlayer3D = null

## Local [OutputTransmitter3D] relaying power-off state to targets.
@export var transmitter: OutputTransmitter3D = null

## Glow color applied while button is ready to press.
@export var ready_color: Color = Color(0.15, 1.0, 0.25, 1.0)

## Glow color applied permanently after button has been pressed.
@export var pressed_color: Color = Color(1.0, 0.12, 0.12, 1.0)

## Persistent high-contrast label displaying non-color ready/pressed state symbols.
@export var state_indicator_label: Label3D = null

## True once the button has been activated.
var has_been_pressed: bool = false

## Runtime guard preventing overlapping press animations.
var _can_press: bool = true

## Active tween animating button cap depression.
var _press_tween: Tween = null

## Resting local Z coordinate of [member pressable_part].
var _cap_rest_z: float = 0.0

## Runtime material applied to the button cap for emissive state feedback.
var _cap_material: StandardMaterial3D = null

## Cached [InteractComponent] child handling player reticle focus and press.
@onready var interact_component: InteractComponent = (
	get_node_or_null("InteractComponent") as InteractComponent
)

## Cached [HighlightComponent] child handling focus outline.
@onready var highlight_component: HighlightComponent = (
	get_node_or_null("HighlightComponent") as HighlightComponent
)

## Cached optional 3D interaction prompt label.
@onready var label_interact: Label3D = get_node_or_null("LabelInteract") as Label3D


## Resolves child references, connects interaction signals, and applies green ready glow.
func _ready() -> void:
	set_process(false)
	set_physics_process(false)
	_resolve_nodes()
	_sync_transmitter()

	if is_instance_valid(pressable_part):
		_cap_rest_z = pressable_part.position.z
		_init_cap_material()

	_apply_indicator_state(false)

	if is_instance_valid(label_interact):
		label_interact.hide()

	if Engine.is_editor_hint():
		return

	_ensure_state_indicator_label()
	_update_state_indicator(has_been_pressed)

	if is_instance_valid(interact_component):
		Utilities.safe_connect(interact_component.focused, _on_focus)
		Utilities.safe_connect(interact_component.unfocused, _on_unfocus)
		Utilities.safe_connect(interact_component.interacted, _on_interact)


## Kills active press tweens when removed from the scene tree.
func _exit_tree() -> void:
	Utilities.safe_kill_tween(_press_tween)


## Triggers the emergency stop sequence directly (from [InteractComponent] or tests).
func press_button() -> void:
	_on_interact(null)


## Returns true if the button is still armed and ready for interaction.
func is_ready() -> bool:
	return _can_press and not (one_time_use and has_been_pressed)


## Resolves default child nodes when exported references are left unassigned.
func _resolve_nodes() -> void:
	if not is_instance_valid(pressable_part):
		pressable_part = get_node_or_null("Model/button_cap") as Node3D
	if not is_instance_valid(indicator_light):
		indicator_light = get_node_or_null("IndicatorLight") as OmniLight3D
	if not is_instance_valid(click_sound):
		click_sound = get_node_or_null("AudioStreamPlayer3D") as AudioStreamPlayer3D
	if is_instance_valid(click_sound) and click_sound.stream == null:
		click_sound.stream = AssetResolver.get_audio(CLICK_SFX_PATH, &"interactables_audio")
	if not is_instance_valid(transmitter):
		transmitter = get_node_or_null("OutputTransmitter3D") as OutputTransmitter3D


## Mirrors [member targets] into the local [OutputTransmitter3D] component.
func _sync_transmitter() -> void:
	if is_instance_valid(transmitter):
		transmitter.targets = targets


## Creates a dedicated emissive material on the button cap mesh if available.
func _init_cap_material() -> void:
	if not (pressable_part is MeshInstance3D):
		return
	var cap_mesh: MeshInstance3D = pressable_part as MeshInstance3D
	_cap_material = StandardMaterial3D.new()
	_cap_material.albedo_color = ready_color
	_cap_material.roughness = 0.35
	_cap_material.metallic = 0.1
	_cap_material.emission_enabled = true
	_cap_material.emission = ready_color
	_cap_material.emission_energy_multiplier = 2.0
	cap_mesh.material_override = _cap_material


## Updates [member indicator_light] and cap material to green (ready) or red (pressed).
func _apply_indicator_state(is_pressed_state: bool) -> void:
	var target_color: Color = pressed_color if is_pressed_state else ready_color
	var target_energy: float = PRESSED_LIGHT_ENERGY if is_pressed_state else READY_LIGHT_ENERGY
	if is_instance_valid(indicator_light):
		indicator_light.light_color = target_color
		indicator_light.light_energy = target_energy
	if is_instance_valid(_cap_material):
		_cap_material.albedo_color = target_color
		_cap_material.emission = target_color
		_cap_material.emission_energy_multiplier = target_energy
	_update_state_indicator(is_pressed_state)


## Resolves or creates the persistent non-color state indicator badge.
func _ensure_state_indicator_label() -> void:
	state_indicator_label = StateIndicatorBadge.ensure_on(
		self, state_indicator_label, STATE_BADGE_OFFSET, STATE_INDICATOR_NODE_NAME
	)


## Updates the persistent non-color state indicator badge for ready or pressed state.
func _update_state_indicator(is_pressed_state: bool) -> void:
	var symbol_text: String = STATE_TEXT_PRESSED if is_pressed_state else STATE_TEXT_READY
	StateIndicatorBadge.update_label(state_indicator_label, symbol_text, true)


## Displays prompt label when player crosshair focuses the button.
func _on_focus() -> void:
	if is_ready() and is_instance_valid(label_interact):
		label_interact.show()


## Hides prompt label when player crosshair leaves the button.
func _on_unfocus() -> void:
	if is_instance_valid(label_interact):
		label_interact.hide()


## Executes physical press animation, audio, red indicator latch, and target shutdowns.
func _on_interact(_player: CharacterBody3D) -> void:
	if not is_ready():
		return

	print("EmergencyVentButton: Pressed ", name, " -> shutting down targets.")
	has_been_pressed = true
	_can_press = false

	if is_instance_valid(click_sound):
		if is_instance_valid(AudioManager):
			AudioManager.play_player_with_caption(click_sound)
		else:
			click_sound.play()

	if is_instance_valid(label_interact):
		label_interact.hide()

	if one_time_use:
		if is_instance_valid(interact_component):
			interact_component.is_enabled = false
		if is_instance_valid(highlight_component):
			highlight_component.suppress(true)
		_apply_indicator_state(true)
	else:
		_apply_indicator_state(true)

	if is_instance_valid(pressable_part) and is_inside_tree():
		_press_tween = Utilities.reset_tween(self, _press_tween)
		if is_instance_valid(_press_tween):
			(
				_press_tween
				. tween_property(
					pressable_part, "position:z", _cap_rest_z - CAP_DEPRESS_OFFSET, 0.12
				)
				. set_trans(Tween.TRANS_CUBIC)
				. set_ease(Tween.EASE_OUT)
			)
			if not one_time_use:
				(
					_press_tween
					. tween_property(pressable_part, "position:z", _cap_rest_z, 0.15)
					. set_trans(Tween.TRANS_CUBIC)
					. set_ease(Tween.EASE_IN_OUT)
				)
				_press_tween.tween_callback(_on_reusable_reset)

	_dispatch_shutdown()
	pressed.emit()


## Invokes fan shutdowns, transmitter deactivation, and plaque updates.
func _dispatch_shutdown() -> void:
	for target: Node3D in targets:
		if not is_instance_valid(target):
			continue
		if target.has_method(&"stop_fan"):
			target.call(&"stop_fan")
		elif target.has_method(&"power_off"):
			target.call(&"power_off")

	if is_instance_valid(transmitter):
		transmitter.is_active = true
		transmitter.power_off()

	for plaque: Node3D in plaque_targets:
		if not is_instance_valid(plaque):
			continue
		if plaque.has_method(&"set_ventilator_on"):
			plaque.call(&"set_ventilator_on", false)
		elif plaque.has_method(&"power_off"):
			plaque.call(&"power_off")


## Restores reusable interaction if [member one_time_use] is false.
func _on_reusable_reset() -> void:
	_can_press = true
	_apply_indicator_state(false)
