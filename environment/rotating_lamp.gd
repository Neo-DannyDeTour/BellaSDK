## Rotating hazard lamp that spins its rotor and projects spot lighting.
@tool
class_name RotatingLamp
extends Node3D

# --------------------------------------
# EXPORTS
# --------------------------------------
## Defines how fast the rotor spins in radians per second.
@export var rotation_speed: float = 3.14

## Determines spotlight and glowing mesh emission color.
@export var lamp_color: Color = Color(1.0, 0.0, 0.0):
	set(value):
		lamp_color = value
		_update_lamp_visuals()

## Controls brightness intensity of spotlight and glowing mesh.
@export var lamp_energy: float = 5.0:
	set(value):
		lamp_energy = value
		_update_lamp_visuals()

## Toggles whether lamp is actively spinning and emitting light.
@export var is_active: bool = true

# --------------------------------------
# NODE REFERENCES
# --------------------------------------
## Rotor node rotating the attached spotlight and visual mesh.
@onready var rotor: Node3D = $Rotor

## Spotlight component projecting directional cone light.
@onready var spot_light: SpotLight3D = $Rotor/SpotLight3D

## Visual mesh instance representing glowing lamp bulb.
@onready var light_mesh: MeshInstance3D = $Rotor/LightMesh

# --------------------------------------
# RUNTIME STATE
# --------------------------------------
## Runtime standard material driving bulb color and emission.
var _lamp_material: StandardMaterial3D

## Visibility gate pausing off-screen rotor spin updates.
var _vis_gate: VisibilityGateComponent = null


## Initializes runtime bulb material and applies visual settings.
func _ready() -> void:
	print("RotatingLamp: Initializing lamp on: ", name)
	_lamp_material = StandardMaterial3D.new()
	if is_instance_valid(light_mesh):
		light_mesh.set_surface_override_material(0, _lamp_material)
	_update_lamp_visuals()
	if not Engine.is_editor_hint():
		set_process(false)
		_vis_gate = (
			VisibilityGateComponent
			. attach(
				self,
				AABB(Vector3(-2.0, -2.0, -2.0), Vector3(4.0, 4.0, 4.0)),
				&"LampVisibilityNotifier",
			)
		)
		Utilities.safe_connect(_vis_gate.visibility_changed, _on_visibility_changed)
		if is_instance_valid(Events):
			Utilities.safe_connect(Events.photosensitivity_mode_toggled, _on_visual_safety_changed)
			Utilities.safe_connect(Events.reduce_motion_toggled, _on_visual_safety_changed)
		_sync_process_state()


## Disconnects visual safety event listeners when leaving the scene tree.
func _exit_tree() -> void:
	if Engine.is_editor_hint() or not is_instance_valid(Events):
		return
	if Events.photosensitivity_mode_toggled.is_connected(_on_visual_safety_changed):
		Events.photosensitivity_mode_toggled.disconnect(_on_visual_safety_changed)
	if Events.reduce_motion_toggled.is_connected(_on_visual_safety_changed):
		Events.reduce_motion_toggled.disconnect(_on_visual_safety_changed)


## Rotates lamp rotor node around Y-axis during gameplay.
func _process(delta: float) -> void:
	if is_active and not Engine.is_editor_hint() and _is_spin_allowed():
		if is_instance_valid(rotor):
			rotor.rotate_y(rotation_speed * delta)


## Toggles the lamp's active state on or off when called by player.
func toggle_lamp() -> void:
	is_active = not is_active
	if is_instance_valid(spot_light):
		spot_light.visible = is_active

	if is_active:
		print("RotatingLamp: Lamp activated by player.")
	else:
		print("RotatingLamp: Lamp deactivated by player.")
	if not Engine.is_editor_hint():
		_sync_process_state()


## Updates spotlight energy and material emission values.
func _update_lamp_visuals() -> void:
	var effective_energy: float = _get_effective_energy()
	if is_instance_valid(spot_light):
		spot_light.light_color = lamp_color
		spot_light.light_energy = effective_energy
		spot_light.shadow_enabled = false

	if is_instance_valid(_lamp_material):
		_lamp_material.albedo_color = lamp_color
		_lamp_material.emission_enabled = true
		_lamp_material.emission = lamp_color
		_lamp_material.emission_energy_multiplier = effective_energy


## Updates rotor spin processing when camera frustum visibility changes.
func _on_visibility_changed(_on_screen: bool) -> void:
	_sync_process_state()


## Updates rotor spin and clamped lamp energy when accessibility flags toggle live.
func _on_visual_safety_changed(_enabled: bool) -> void:
	_update_lamp_visuals()
	_sync_process_state()


## Synchronizes [method Node.set_process] with lamp state, visibility, and visual safety policy.
func _sync_process_state() -> void:
	if Engine.is_editor_hint():
		return
	var on_screen: bool = is_instance_valid(_vis_gate) and _vis_gate.is_on_screen
	set_process(is_active and on_screen and _is_spin_allowed())


## Returns true when rotor rotation is permitted by [VisualSafetyManager].
func _is_spin_allowed() -> bool:
	if Engine.is_editor_hint():
		return false
	if not is_instance_valid(VisualSafetyManager):
		return true
	return (
		VisualSafetyManager.is_strobe_allowed()
		and not VisualSafetyManager.is_reduce_motion_active()
	)


## Returns clamped lamp energy at runtime under photosensitivity mode, or raw energy in editor.
func _get_effective_energy() -> float:
	if Engine.is_editor_hint() or not is_instance_valid(VisualSafetyManager):
		return lamp_energy
	return VisualSafetyManager.clamp_flash_energy(lamp_energy)
