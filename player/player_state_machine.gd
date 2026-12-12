## Player locomotion state machine extending [StateMachine] with player injection.
class_name PlayerStateMachine
extends StateMachine

## Cached reference to controlling [CharacterBody3D] player instance.
var player: CharacterBody3D = null


## Injects player dependencies into child states and enters initial state.
func _ready() -> void:
	print("PlayerStateMachine: Initializing player state machine on: ", name)
	_collect_states()

	if owner != null:
		if not owner.is_node_ready():
			await owner.ready
		player = owner as CharacterBody3D

	for child: Node in get_children():
		if &"player" in child:
			child.set(&"player", player)

	# Start the state machine now that player is guaranteed to be injected:
	if is_instance_valid(initial_state):
		change_state(initial_state.name)
	elif not _states.is_empty():
		var fallback_state: State = _states.values()[0] if _states.values()[0] is State else null
		change_state(fallback_state.name)
