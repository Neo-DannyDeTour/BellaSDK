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

## Visibility notifier gating off-screen rotor spin updates.
var _vis_notifier: VisibleOnScreenNotifier3D = null

## Tracks whether the lamp is currently inside the active camera frustum.
var _is_on_screen: bool = false


## Initializes runtime bulb material and applies visual settings.
func _ready() -> void:
	print("RotatingLamp: Initializing lamp on: ", name)
	_lamp_material = StandardMaterial3D.new()
	if is_instance_valid(light_mesh):
		light_mesh.set_surface_override_material(0, _lamp_material)
	_update_lamp_visuals()
	if not Engine.is_editor_hint():
		set_process(false)
		_setup_visibility_gating()


## Rotates lamp rotor node around Y-axis during gameplay.
func _process(delta: float) -> void:
	if is_active and not Engine.is_editor_hint():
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
		set_process(is_active and _is_on_screen)


## Updates spotlight energy and material emission values.
func _update_lamp_visuals() -> void:
	if is_instance_valid(spot_light):
		spot_light.light_color = lamp_color
		spot_light.light_energy = lamp_energy
		spot_light.shadow_enabled = false

	if is_instance_valid(_lamp_material):
		_lamp_material.albedo_color = lamp_color
		_lamp_material.emission_enabled = true
		_lamp_material.emission = lamp_color
		_lamp_material.emission_energy_multiplier = lamp_energy


## Configures [VisibleOnScreenNotifier3D] to pause off-screen rotor rotation.
func _setup_visibility_gating() -> void:
	var existing: Node = NodeQuery.find_first_child_of_type(self, VisibleOnScreenNotifier3D)
	if existing is VisibleOnScreenNotifier3D:
		_vis_notifier = existing as VisibleOnScreenNotifier3D
	else:
		_vis_notifier = VisibleOnScreenNotifier3D.new()
		_vis_notifier.name = "LampVisibilityNotifier"
		_vis_notifier.aabb = AABB(Vector3(-2.0, -2.0, -2.0), Vector3(4.0, 4.0, 4.0))
		add_child(_vis_notifier)

	Utilities.safe_connect(_vis_notifier.screen_entered, _on_screen_entered)
	Utilities.safe_connect(_vis_notifier.screen_exited, _on_screen_exited)
	_is_on_screen = _vis_notifier.is_on_screen()
	set_process(is_active and _is_on_screen)


## Wakes rotor spin when entering the camera frustum.
func _on_screen_entered() -> void:
	_is_on_screen = true
	set_process(is_active)


## Sleeps rotor spin when leaving the camera frustum.
func _on_screen_exited() -> void:
	_is_on_screen = false
	set_process(false)
