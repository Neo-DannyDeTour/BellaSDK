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


## Configures sleep and collision masks, disables frame loops, and starts the auto-delete timer.
func _ready() -> void:
	set_process(false)
	set_physics_process(false)
	can_sleep = true
	collision_layer = CollisionLayers.MASK_INTERACTIVE
	collision_mask = PROJECTILE_COLLISION_MASK
	var timer: SceneTreeTimer = get_tree().create_timer(lifespan)
	timer.timeout.connect(_on_lifespan_timeout)


## Callback triggered when the lifespan timer expires. Queues the projectile for deletion.
func _on_lifespan_timeout() -> void:
	print("Poker projectile hit its lifespan limit and is queueing free.")
	queue_free()
