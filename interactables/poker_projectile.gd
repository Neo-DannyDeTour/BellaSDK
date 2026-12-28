## A physical projectile used for interacting with physics objects at a distance.
##
## This object is spawned, applies physical force to other [RigidBody3D] nodes upon collision,
## and deletes itself after a brief lifespan.
class_name PokerProjectile
extends RigidBody3D

## Physics mask targeting environment, interactables, debris, and enemies while excluding player.
const PROJECTILE_COLLISION_MASK: int = (
	CollisionLayers.MASK_SOLID_WORLD | CollisionLayers.MASK_DEBRIS | CollisionLayers.MASK_ENEMIES
)

## The amount of time in seconds before the projectile deletes itself.
@export var lifespan: float = 0.2

## One-shot child timer governing projectile lifespan teardown.
var _lifespan_timer: Timer = null


## Configures sleep and collision masks, disables frame loops, and starts the auto-delete timer.
func _ready() -> void:
	set_process(false)
	set_physics_process(false)
	can_sleep = true
	collision_layer = CollisionLayers.MASK_INTERACTIVE
	collision_mask = PROJECTILE_COLLISION_MASK
	_lifespan_timer = Timer.new()
	_lifespan_timer.name = "LifespanTimer"
	_lifespan_timer.one_shot = true
	_lifespan_timer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_lifespan_timer)
	Utilities.safe_connect(_lifespan_timer.timeout, _on_lifespan_timeout)
	_lifespan_timer.start(maxf(lifespan, 0.001))


## Stops the lifespan timer when leaving the scene tree.
func _exit_tree() -> void:
	if is_instance_valid(_lifespan_timer):
		_lifespan_timer.stop()


## Callback triggered when the lifespan timer expires. Queues the projectile for deletion.
func _on_lifespan_timeout() -> void:
	if not is_inside_tree() or is_queued_for_deletion():
		return
	print("Poker projectile hit its lifespan limit and is queueing free.")
	queue_free()
