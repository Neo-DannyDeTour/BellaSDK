## Pickable tethered plug managing non-stretchable cable constraints and power states.
class_name TetheredPlug
extends PickableObject

## Emitted when the plug's energized circuit state changes.
signal power_state_changed(is_energized: bool)

## Shader instance parameter boosting phosphor-lume glow when energized.
const _PARAM_ENERGIZED_BOOST: StringName = &"energized_boost"

@export_category("Cable Physics")

## Elasticity ratio of the cable connecting both ends (0.0 = rigid non-stretchable tether).
@export_range(0.0, 1.0) var cable_elasticity: float = 0.0

## Extra distance past [member max_cable_length] before a taut held plug drops from hand.
@export_range(0.1, 3.0, 0.05) var taut_drop_margin: float = 0.85

## Reference [Marker3D] defining the alignment socket snap point.
@export var snap_marker: Marker3D

## Reference [Marker3D] at rear strain-relief boot where cable attaches.
@export var cable_attach_marker: Marker3D

## Subtle phosphor-lume strip mesh glowing brighter when energized.
@export var lume_mesh: MeshInstance3D

## Anchor [Node3D] origin point where the cable begins.
var anchor_point: Node3D

## Maximum allowed reach distance before tension stops the plug.
var max_cable_length: float = 0.0

## Connected partner plug instance on the opposite cable end.
var partner_plug: TetheredPlug = null

## Indicates whether current plug actively conducts energy.
var is_energized: bool = false

## Indicates if plug is pulled along behind player as trailing mass.
var is_trailing_mode: bool = false

## Cached base mass value to restore after trailing mode.
var _original_mass: float = 3.0

## Cached base physics material friction value.
var _original_friction: float = 1.0

## Cached base air linear damping value.
var _original_linear_damp: float = 0.0

## Cached base rotational angular damping value.
var _original_angular_damp: float = 0.0

## Cached base physics material restored when trailing mode ends.
var _original_physics_material: PhysicsMaterial = null

## Cached low-friction physics material used while dragging along floors.
var _trailing_physics_material: PhysicsMaterial = null


## Caches initial physics values, groups, and warms up shaders.
func _ready() -> void:
	_original_mass = mass
	_original_linear_damp = linear_damp
	_original_angular_damp = angular_damp

	_trailing_physics_material = PhysicsMaterial.new()
	_trailing_physics_material.friction = 0.05
	if is_instance_valid(physics_material_override):
		_original_physics_material = physics_material_override
		_original_friction = physics_material_override.friction
		_trailing_physics_material.bounce = physics_material_override.bounce

	add_to_group(&"plug")

	if not is_instance_valid(cable_attach_marker):
		var n_attach: Node = get_node_or_null("CableAttachMarker")
		cable_attach_marker = n_attach if n_attach is Marker3D else null

	if not is_instance_valid(lume_mesh):
		var n_lume: Node = get_node_or_null("Model/PlugLume")
		lume_mesh = n_lume if n_lume is MeshInstance3D else null

	if is_instance_valid(lume_mesh):
		lume_mesh.set_instance_shader_parameter(
			_PARAM_ENERGIZED_BOOST, 1.0 if is_energized else 0.0
		)

	if is_instance_valid(label):
		label.hide()

	if is_instance_valid(interact_comp):
		if not interact_comp.focused.is_connected(_on_focus):
			interact_comp.focused.connect(_on_focus)
		if not interact_comp.unfocused.is_connected(_on_unfocus):
			interact_comp.unfocused.connect(_on_unfocus)

	set_model_transparency(self, held_transparency)
	await get_tree().process_frame
	await get_tree().process_frame
	set_model_transparency(self, 0.0)


## Returns true if the opposite cable endpoint is fixed or frozen in a socket.
func is_opposite_end_anchored() -> bool:
	if not is_instance_valid(anchor_point):
		return false
	if is_instance_valid(partner_plug):
		return partner_plug.freeze
	if anchor_point is RigidBody3D:
		return (anchor_point as RigidBody3D).freeze
	return true


## Picks up this plug and notifies the partner plug to enter trailing mode.
func pick_up(target: Marker3D, player_node: Node3D) -> void:
	super.pick_up(target, player_node)
	if is_held:
		on_grabbed()


## Drops this plug and releases trailing mode on the partner plug.
func drop() -> void:
	super.drop()
	on_released()


## Clamps the held target position to [member max_cable_length] when the opposite end is anchored.
func _constrain_hold_target(desired_pos: Vector3) -> Vector3:
	if max_cable_length <= 0.0 or not is_opposite_end_anchored():
		return desired_pos

	var origin: Vector3 = anchor_point.global_position
	var offset: Vector3 = desired_pos - origin
	var dist: float = offset.length()
	if dist <= max_cable_length:
		return desired_pos

	var dir: Vector3 = offset / dist
	if is_held and dist > (max_cable_length + taut_drop_margin):
		drop.call_deferred()
	return origin + (dir * max_cable_length)


## Synchronizes highlight component and prompt label with lock state.
func _update_lock_state() -> void:
	if is_locked:
		if is_instance_valid(label):
			label.hide()
		if is_instance_valid(highlight_comp):
			highlight_comp.call(&"suppress", true)
	else:
		if is_instance_valid(highlight_comp):
			highlight_comp.call(&"suppress", false)


## Builds key prompt string and displays interact label on focus.
func _on_focus() -> void:
	if is_locked:
		return
	if not is_instance_valid(label):
		return
	var key_name: String = InputHelper.get_action_key_label(&"interact", "E")
	label.text = "Grab Plug [%s]" % key_name
	label.show()


## Hides interact label when aim focus leaves plug volume.
func _on_unfocus() -> void:
	if is_instance_valid(label):
		label.hide()


## Sets energized state and propagates update to partner plug.
func set_power_state(state: bool) -> void:
	if is_energized != state:
		is_energized = state
		if is_instance_valid(lume_mesh):
			lume_mesh.set_instance_shader_parameter(
				_PARAM_ENERGIZED_BOOST, 1.0 if is_energized else 0.0
			)
		power_state_changed.emit(is_energized)
		if is_instance_valid(partner_plug):
			partner_plug.set_power_state(state)


## Enforces hard non-stretchable tether distance relative to [member anchor_point].
func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	if max_cable_length <= 0.0 or not is_instance_valid(anchor_point):
		return
	if not is_trailing_mode and not is_opposite_end_anchored():
		return

	var to_anchor: Vector3 = anchor_point.global_position - state.transform.origin
	var dist: float = to_anchor.length()
	if dist <= max_cable_length:
		return

	var dir: Vector3 = to_anchor / dist
	var overshoot: float = dist - max_cable_length

	var outward_vel: float = state.linear_velocity.dot(-dir)
	if outward_vel > 0.0:
		state.linear_velocity += dir * outward_vel

	if cable_elasticity <= 0.01:
		state.transform.origin += dir * overshoot
	else:
		state.transform.origin += dir * (overshoot * 0.65)
		var spring_strength: float = lerpf(4.0, 18.0, cable_elasticity)
		state.linear_velocity += dir * (overshoot * spring_strength)


## Engages grounded trailing physics on partner plug upon being picked up.
func on_grabbed() -> void:
	if is_instance_valid(partner_plug) and not partner_plug.freeze:
		partner_plug.set_trailing_mode(true)


## Disengages trailing physics on partner plug when released.
func on_released() -> void:
	if is_instance_valid(partner_plug):
		partner_plug.set_trailing_mode(false)


## Toggles low-mass grounded low-friction state for dragging across floors and walls.
func set_trailing_mode(is_trailing: bool) -> void:
	is_trailing_mode = is_trailing

	if is_trailing:
		mass = 0.4
		gravity_scale = 1.0
		linear_damp = 0.8
		angular_damp = 1.5
		if is_instance_valid(_trailing_physics_material):
			physics_material_override = _trailing_physics_material
	else:
		mass = _original_mass
		gravity_scale = 1.0
		linear_damp = _original_linear_damp
		angular_damp = _original_angular_damp
		if is_instance_valid(_original_physics_material):
			physics_material_override = _original_physics_material
		elif is_instance_valid(physics_material_override):
			physics_material_override.friction = _original_friction
