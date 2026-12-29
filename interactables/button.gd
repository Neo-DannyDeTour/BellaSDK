@tool
## An interactable button that players can press to send power signals globally or locally.
##
## Animates a physical depression, plays sound, and relays state via an [OutputTransmitter3D].
## Can also broadcast global events across scenes.
class_name LogicButton
extends StaticBody3D

## Operational and visual state of the industrial wall button.
enum ButtonState { READY, BLOCKED, DISABLED_NO_CAP, DISABLED_SPARKING }

const _PARAM_GLOW_COLOR: StringName = &"glow_color"
const _PARAM_GLOW_ENERGY: StringName = &"glow_energy"
const _PARAM_PULSE_SPEED: StringName = &"pulse_speed"

const _READY_GLOW_COLOR: Color = Color(0.1, 1.0, 0.35, 1.0)
const _BLOCKED_GLOW_COLOR: Color = Color(1.0, 0.12, 0.1, 1.0)
const _DISABLED_GLOW_COLOR: Color = Color(0.18, 0.2, 0.22, 1.0)
const _READY_GLOW_ENERGY: float = 2.0
const _BLOCKED_GLOW_ENERGY: float = 2.8
const _BLOCKED_PULSE_SPEED: float = 4.5

@export_category("Button State")

## Current functional and visual state of this button.
@export var button_state: ButtonState = ButtonState.READY:
	set = set_button_state

@export_category("Button References")

## The visual part of the button that moves down when pressed.
@export var pressable_part: Node3D

## Optional spark particles emitted in [enum ButtonState.DISABLED_SPARKING].
@export var spark_particles: GPUParticles3D

## Static base housing mesh targeted by [HighlightComponent].
@export var base_mesh: MeshInstance3D

## Legacy optional mesh reference retained for external callers and unit tests.
@export var mesh_to_highlight: MeshInstance3D

## Legacy optional overlay material retained for external callers and unit tests.
@export var outline_material: ShaderMaterial

## If populated, this button will broadcast this string to the Event Bus across all scenes.
@export_category("Global Architecture")
@export var global_event_name: String = ""

## The component used to send signals to local targets.
@export_category("Local Connections")
@export var transmitter: OutputTransmitter3D:
	set(value):
		transmitter = value
		_sync_transmitter()

## List of target nodes to activate when the button is pressed.
@export var targets: Array[Node3D] = []:
	set(value):
		targets = value
		_sync_transmitter()

## The audio player for the mechanical click sound.
@export var click_sound: AudioStreamPlayer3D

## Internal tween handling the physical button press animation.
var press_tween: Tween
## State flag indicating if the button is currently available to be pressed.
var can_press: bool = true

## Reference to the internal interaction handler.
@onready var interact_component: InteractComponent = (
	get_node_or_null("InteractComponent") as InteractComponent
)
## Reference to the internal highlighting handler.
@onready var highlight_component: HighlightComponent = (
	get_node_or_null("HighlightComponent") as HighlightComponent
)
## Reference to the 3D label displaying interaction prompts.
@onready var label_interact: Label3D = (
	get_node_or_null("LabelInteract") if get_node_or_null("LabelInteract") is Label3D else null
)


## Initializes the button, synchronizes local targets, and connects interaction signals.
func _ready() -> void:
	_sync_transmitter()
	_apply_button_state()

	if is_instance_valid(interact_component) and not Engine.is_editor_hint():
		if not interact_component.focused.is_connected(_on_focus):
			interact_component.focused.connect(_on_focus)
		if not interact_component.unfocused.is_connected(_on_unfocus):
			interact_component.unfocused.connect(_on_unfocus)
		if not interact_component.interacted.is_connected(_on_interact):
			interact_component.interacted.connect(_on_interact)

	if is_instance_valid(label_interact):
		label_interact.hide()


## Restores press availability and highlight state when leaving the scene tree.
func _exit_tree() -> void:
	can_press = true
	if is_instance_valid(highlight_component):
		highlight_component.suppress(false)


## Updates [member button_state] and refreshes visuals, sparks, and interactability.
func set_button_state(value: ButtonState) -> void:
	button_state = value
	if is_inside_tree():
		_apply_button_state()


## Pushes the assigned targets list to the connected transmitter.
func _sync_transmitter() -> void:
	if is_instance_valid(transmitter):
		transmitter.targets = targets


## Applies cap visibility, glow instance parameters, sparks, and highlight suppression.
func _apply_button_state() -> void:
	var cap_visible: bool = button_state != ButtonState.DISABLED_NO_CAP
	var sparks_on: bool = button_state == ButtonState.DISABLED_SPARKING
	var is_disabled: bool = (
		button_state == ButtonState.DISABLED_NO_CAP or button_state == ButtonState.DISABLED_SPARKING
	)

	if is_instance_valid(pressable_part):
		pressable_part.visible = cap_visible
		var cap_mesh: MeshInstance3D = _resolve_cap_mesh()
		if is_instance_valid(cap_mesh):
			match button_state:
				ButtonState.READY:
					cap_mesh.set_instance_shader_parameter(_PARAM_GLOW_COLOR, _READY_GLOW_COLOR)
					cap_mesh.set_instance_shader_parameter(_PARAM_GLOW_ENERGY, _READY_GLOW_ENERGY)
					cap_mesh.set_instance_shader_parameter(_PARAM_PULSE_SPEED, 0.0)
				ButtonState.BLOCKED:
					cap_mesh.set_instance_shader_parameter(_PARAM_GLOW_COLOR, _BLOCKED_GLOW_COLOR)
					cap_mesh.set_instance_shader_parameter(_PARAM_GLOW_ENERGY, _BLOCKED_GLOW_ENERGY)
					cap_mesh.set_instance_shader_parameter(_PARAM_PULSE_SPEED, _BLOCKED_PULSE_SPEED)
				ButtonState.DISABLED_NO_CAP, ButtonState.DISABLED_SPARKING:
					cap_mesh.set_instance_shader_parameter(_PARAM_GLOW_COLOR, _DISABLED_GLOW_COLOR)
					cap_mesh.set_instance_shader_parameter(_PARAM_GLOW_ENERGY, 0.0)
					cap_mesh.set_instance_shader_parameter(_PARAM_PULSE_SPEED, 0.0)

	if is_instance_valid(spark_particles):
		spark_particles.emitting = sparks_on

	if is_instance_valid(highlight_component):
		highlight_component.suppress(is_disabled)


## Finds the [MeshInstance3D] under [member pressable_part] receiving dome glow parameters.
func _resolve_cap_mesh() -> MeshInstance3D:
	if pressable_part is MeshInstance3D:
		return pressable_part as MeshInstance3D
	return NodeQuery.find_first_child_of_type(pressable_part, MeshInstance3D) as MeshInstance3D


## Displays interact label when focused (ignores disabled states).
func _on_focus() -> void:
	if button_state == ButtonState.DISABLED_NO_CAP or button_state == ButtonState.DISABLED_SPARKING:
		return

	var label: Label3D = (
		label_interact if is_instance_valid(label_interact) else get_node_or_null("LabelInteract")
		as Label3D
	)
	if is_instance_valid(label):
		label.show()
	if is_instance_valid(mesh_to_highlight) and is_instance_valid(outline_material):
		mesh_to_highlight.material_overlay = outline_material


## Hides interact label when unfocused.
func _on_unfocus() -> void:
	var label: Label3D = (
		label_interact if is_instance_valid(label_interact) else get_node_or_null("LabelInteract")
		as Label3D
	)
	if is_instance_valid(label):
		label.hide()
	if is_instance_valid(mesh_to_highlight):
		mesh_to_highlight.material_overlay = null


## Receives interaction from the player and toggles the button state when ready.
func _on_interact(_player: CharacterBody3D) -> void:
	if not is_instance_valid(pressable_part) or not can_press:
		return
	if button_state == ButtonState.DISABLED_NO_CAP or button_state == ButtonState.DISABLED_SPARKING:
		return

	if button_state == ButtonState.BLOCKED:
		_play_blocked_feedback()
		return

	print("Button pressed: Initiating sequence.")
	can_press = false

	if is_instance_valid(click_sound):
		if is_instance_valid(AudioManager):
			AudioManager.play_player_with_caption(click_sound)
		else:
			click_sound.play()

	if is_instance_valid(highlight_component):
		highlight_component.suppress(true)

	press_tween = Utilities.reset_tween(self, press_tween)

	var base_z: float = pressable_part.position.z
	if press_tween != null:
		(
			press_tween
			. tween_property(pressable_part, "position:z", base_z + 0.018, 0.1)
			. set_trans(Tween.TRANS_CUBIC)
			. set_ease(Tween.EASE_OUT)
		)
		(
			press_tween
			. tween_property(pressable_part, "position:z", base_z, 0.15)
			. set_trans(Tween.TRANS_CUBIC)
			. set_ease(Tween.EASE_IN_OUT)
		)

	var is_turning_on: bool = true

	# 1. Local Legacy Trigger
	if is_instance_valid(transmitter):
		print("Button executing: Toggling local transmitter state.")
		if transmitter.is_active:
			is_turning_on = false
			transmitter.power_off()
		else:
			is_turning_on = true
			transmitter.power_on()
	else:
		print("Button executing: No local transmitter assigned.")

	# 2. Global Event Bus Trigger (Cross-Scene Decoupling)
	if global_event_name != "":
		print("Button executing: Broadcasting global event -> ", global_event_name)
		if is_instance_valid(Events):
			Events.level_event_triggered.emit(global_event_name, is_turning_on)

	if not is_inside_tree() or is_queued_for_deletion():
		can_press = true
		if is_instance_valid(highlight_component):
			highlight_component.suppress(false)
		return

	await get_tree().create_timer(1.0).timeout
	if not is_instance_valid(self) or not is_inside_tree() or is_queued_for_deletion():
		return
	can_press = true

	if is_instance_valid(highlight_component):
		var is_disabled: bool = (
			button_state == ButtonState.DISABLED_NO_CAP
			or button_state == ButtonState.DISABLED_SPARKING
		)
		highlight_component.suppress(is_disabled)


## Plays short tactile click feedback when a [enum ButtonState.BLOCKED] button is pressed.
func _play_blocked_feedback() -> void:
	can_press = false
	var orig_pitch: float = 1.0
	var restored_sound: bool = false
	if is_instance_valid(click_sound):
		orig_pitch = click_sound.pitch_scale
		click_sound.pitch_scale = 0.65
		click_sound.play()
		restored_sound = true

	press_tween = Utilities.reset_tween(self, press_tween)
	var base_z: float = pressable_part.position.z
	if press_tween != null:
		(
			press_tween
			. tween_property(pressable_part, "position:z", base_z + 0.006, 0.06)
			. set_trans(Tween.TRANS_CUBIC)
			. set_ease(Tween.EASE_OUT)
		)
		(
			press_tween
			. tween_property(pressable_part, "position:z", base_z, 0.09)
			. set_trans(Tween.TRANS_CUBIC)
			. set_ease(Tween.EASE_IN_OUT)
		)

	if not is_inside_tree() or is_queued_for_deletion():
		if restored_sound and is_instance_valid(click_sound):
			click_sound.pitch_scale = orig_pitch
		can_press = true
		return

	await get_tree().create_timer(0.35).timeout
	if not is_instance_valid(self) or not is_inside_tree() or is_queued_for_deletion():
		return
	if restored_sound and is_instance_valid(click_sound):
		click_sound.pitch_scale = orig_pitch
	can_press = true
