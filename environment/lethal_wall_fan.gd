## Lethal rotating industrial wall fan hazard that kills the player on blade contact.
class_name LethalWallFan
extends Node3D

## Emitted once fan blades finish spinning down to a full stop.
signal fan_stopped

@export_group("Fan Components")
## Child [RotatorComponent] driving continuous blade rotation around X axis.
@export var rotator: RotatorComponent = null

## Lethal [Area3D] volume killing non-noclip players while blades spin.
@export var blade_kill_zone: Area3D = null

## Linked status plaques updated to OFF/ON when the fan stops or starts.
@export var status_plaques: Array[Node3D] = []

@export_group("Hazard Tuning")
## Deceleration duration in seconds when stopping the fan.
@export var decel_duration: float = 1.8

## Fatal damage applied to players touching active spinning blades.
@export var kill_damage: int = 9999

## True while fan blades are powered and lethal.
var _is_spinning: bool = true


## Caches child components and connects lethal kill zone and rotator signals.
func _ready() -> void:
	set_process(false)
	set_physics_process(false)

	if not is_instance_valid(rotator):
		rotator = get_node_or_null("RotatorComponent") as RotatorComponent
	if not is_instance_valid(blade_kill_zone):
		blade_kill_zone = get_node_or_null("BladeKillZone") as Area3D

	if is_instance_valid(rotator):
		_is_spinning = rotator.is_running
		Utilities.safe_connect(rotator.rotation_stopped, _on_rotator_rotation_stopped)

	if is_instance_valid(blade_kill_zone):
		blade_kill_zone.monitoring = _is_spinning
		Utilities.safe_connect(blade_kill_zone.body_entered, _on_blade_kill_zone_body_entered)


## Spins down the fan over [param decel_sec], disables kill zone, and updates plaques.
func stop_fan(decel_sec: float = 1.8) -> void:
	if not _is_spinning:
		return
	print("LethalWallFan: Stopping fan ", name, " over ", decel_sec, "s.")
	_is_spinning = false

	if is_instance_valid(blade_kill_zone):
		blade_kill_zone.set_deferred(&"monitoring", false)

	_update_status_plaques(false)

	if is_instance_valid(rotator):
		rotator.stop_rotation(decel_sec)
	else:
		fan_stopped.emit()


## Powers off the fan smoothly using [member decel_duration].
func power_off() -> void:
	stop_fan(decel_duration)


## Powers on the fan, re-arming rotation, lethal kill zone, and status plaques.
func power_on() -> void:
	if _is_spinning:
		return
	print("LethalWallFan: Powering on fan ", name)
	_is_spinning = true

	if is_instance_valid(blade_kill_zone):
		blade_kill_zone.set_deferred(&"monitoring", true)

	_update_status_plaques(true)

	if is_instance_valid(rotator):
		rotator.power_on()


## Returns true while the fan blades remain spinning and hazardous.
func is_fan_spinning() -> bool:
	return _is_spinning


## Kills any entering player body unless noclip flying mode is active.
func _on_blade_kill_zone_body_entered(body: Node3D) -> void:
	if not _is_spinning or not is_instance_valid(body):
		return

	var sys_menu_val: Variant = body.get(&"system_menu")
	if sys_menu_val is Object:
		var flying_val: Variant = (sys_menu_val as Object).get(&"flying")
		if flying_val is bool and bool(flying_val):
			return

	print("LethalWallFan: Player ", body.name, " struck spinning blades on ", name)
	if body.has_method(&"take_damage"):
		body.call(&"take_damage", kill_damage)


## Updates all linked [member status_plaques] to reflect active state [param active].
func _update_status_plaques(active: bool) -> void:
	for plaque: Node3D in status_plaques:
		if not is_instance_valid(plaque):
			continue
		if plaque.has_method(&"set_ventilator_on"):
			plaque.call(&"set_ventilator_on", active)
		elif active and plaque.has_method(&"power_on"):
			plaque.call(&"power_on")
		elif not active and plaque.has_method(&"power_off"):
			plaque.call(&"power_off")


## Forwards [signal RotatorComponent.rotation_stopped] to [signal fan_stopped].
func _on_rotator_rotation_stopped() -> void:
	fan_stopped.emit()
