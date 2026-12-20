## Breakable 5-plank wooden shelf prop.
##
## Operates as a single [RigidBody3D] on the Interactive physics layer until broken
## by [method take_damage] or high-velocity impact, then wakes 5 pre-allocated
## child [RigidBody3D] planks on the Debris layer and fades them out.
# class_name BreakableShelf
extends BreakableGibProp3D

## Seconds debris stays opaque before fading.
const FADE_DELAY_SEC: float = 4.0
## Seconds the debris fade-out lasts.
const FADE_DURATION_SEC: float = 1.0
## Expected number of pre-allocated plank gibs.
const EXPECTED_GIB_COUNT: int = 5


## Initializes shelf-specific export defaults before scene overrides are applied.
func _init() -> void:
	max_health = 20.0
	impact_velocity_sq_threshold = 16.0
	burst_impulse = 2.2
	_health = max_health


## Returns the expected 5 pre-allocated shelf plank gibs.
func _get_expected_gib_count() -> int:
	return EXPECTED_GIB_COUNT


## Returns shelf debris fade delay in seconds.
func _get_fade_delay_sec() -> float:
	return FADE_DELAY_SEC


## Returns shelf debris fade duration in seconds.
func _get_fade_duration_sec() -> float:
	return FADE_DURATION_SEC


## Inherits parent shelf velocity and applies inverse-distance burst impulse to each plank.
func _apply_gib_break_physics(gib: RigidBody3D, hit_pos: Vector3, impulse: Vector3) -> void:
	gib.linear_velocity = linear_velocity
	gib.angular_velocity = angular_velocity
	var offset: Vector3 = gib.global_position - hit_pos
	var dist_sq: float = maxf(offset.length_squared(), 0.04)
	var dir: Vector3 = offset.normalized() if dist_sq > 0.0001 else Vector3.UP
	gib.apply_central_impulse(dir * (burst_impulse / dist_sq) + impulse * 0.25)


## Returns the shelf log prefix.
func _get_log_prefix() -> String:
	return "BreakableShelf"
