## Breakable 8-piece tall wooden shipping crate.
##
## Operates as a single [RigidBody3D] on the Interactive physics layer until broken
## by [method take_damage] or high-velocity impact, then wakes 8 pre-allocated
## child [RigidBody3D] plank gibs on the Debris layer and fades them out.
# class_name BreakableTallCrate
extends BreakableGibProp3D

## Seconds debris stays opaque before fading.
const FADE_DELAY_SEC: float = 5.0
## Seconds the debris fade-out lasts.
const FADE_DURATION_SEC: float = 1.2
## Expected number of pre-allocated plank gibs.
const EXPECTED_GIB_COUNT: int = 8

## Optional fade-capable [ShaderMaterial] applied to plank gibs for smooth debris fade-out.
@export var gib_fade_material: ShaderMaterial = null


## Initializes tall-crate export defaults before scene overrides are applied.
func _init() -> void:
	max_health = 35.0
	impact_velocity_sq_threshold = 20.0
	burst_impulse = 2.6
	_health = max_health


## Breaks the crate immediately from scripted events or triggers.
func break_crate() -> void:
	_trigger_break(global_position + Vector3(0.0, 0.5, 0.0), Vector3(0.0, -2.5, 0.0))


## Locates the first nested [MeshInstance3D] inside an instanced gib visual.
func _find_gib_mesh(gib: RigidBody3D) -> MeshInstance3D:
	return _find_first_mesh(gib)


## Returns the optional crate fade [ShaderMaterial] override.
func _get_gib_fade_material() -> Material:
	return gib_fade_material


## Returns the expected 8 pre-allocated crate plank gibs.
func _get_expected_gib_count() -> int:
	return EXPECTED_GIB_COUNT


## Returns tall crate debris fade delay in seconds.
func _get_fade_delay_sec() -> float:
	return FADE_DELAY_SEC


## Returns tall crate debris fade duration in seconds.
func _get_fade_duration_sec() -> float:
	return FADE_DURATION_SEC


## Applies outward linear impulse and random spin torque to each crate plank gib.
func _apply_gib_break_physics(gib: RigidBody3D, hit_pos: Vector3, impulse: Vector3) -> void:
	var offset: Vector3 = gib.global_position - hit_pos
	var dir: Vector3 = offset.normalized() if offset.length_squared() > 0.0001 else Vector3.UP
	gib.apply_central_impulse(dir * burst_impulse + impulse * 0.45)
	gib.apply_torque_impulse(
		Vector3(randf_range(-1.8, 1.8), randf_range(-1.8, 1.8), randf_range(-1.8, 1.8))
	)


## Returns the tall crate log prefix.
func _get_log_prefix() -> String:
	return "BreakableTallCrate"


## Recursively locates the first [MeshInstance3D] under [param root].
func _find_first_mesh(root: Node) -> MeshInstance3D:
	if root is MeshInstance3D:
		return root as MeshInstance3D
	for child: Node in root.get_children():
		var found: MeshInstance3D = _find_first_mesh(child)
		if found != null:
			return found
	return null
