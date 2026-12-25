## Finite state machine executing lifecycle hooks and typed transitions.
class_name StateMachine
extends Node

# --------------------------------------
# SIGNALS
# --------------------------------------
## Emitted when active state changes, passing old and new [State] nodes.
signal state_changed(old_state: State, new_state: State)

## Default maximum number of queued re-entrant transitions drained per outer call.
const MAX_TRANSITION_DRAIN_DEPTH: int = 16

# --------------------------------------
# EXPORTS
# --------------------------------------
## Initial active [State] set upon state machine initialization.
@export var initial_state: State

## Tracks whether state transitions are currently locked.
@export var is_locked: bool = false

## Maximum number of queued re-entrant transitions processed per outer call.
@export var max_transition_depth: int = MAX_TRANSITION_DRAIN_DEPTH

# --------------------------------------
# RUNTIME STATE
# --------------------------------------
## Currently active [State] instance processing frame updates.
var current_state: State = null

## Internal dictionary mapping state names to [State] child nodes.
var _states: Dictionary[StringName, State] = {}

## Guards against unguarded nested transitions during enter(), exit(), or signal emission.
var _is_transitioning: bool = false

## Lightweight FIFO queue of pending target state names for re-entrant transitions.
var _pending_targets: Array[StringName] = []

## Parallel FIFO queue of transition payloads matching [member _pending_targets].
var _pending_messages: Array[Dictionary] = []

## Read cursor into [member _pending_targets] to avoid O(n) front removals.
var _pending_head: int = 0


## Collects child states, binds transitions, and enters initial state.
func _ready() -> void:
	print("StateMachine: Initializing state machine: ", name)
	_collect_states()

	if is_instance_valid(initial_state):
		change_state(initial_state.name)
	elif not _states.is_empty():
		var first_val: Variant = _states.values()[0]
		var fallback_state: State = first_val as State if first_val is State else null
		if is_instance_valid(fallback_state):
			change_state(fallback_state.name)
	else:
		push_warning("StateMachine: No states configured on: " + name)


## Scans child nodes and registers all valid child [State] instances.
func _collect_states() -> void:
	print("StateMachine: Collecting child states on: ", name)
	_states.clear()

	for child: Node in get_children():
		if child is State:
			var state_node: State = child as State
			state_node.state_machine = self
			if not state_node.transition_requested.is_connected(_on_transition_requested):
				state_node.transition_requested.connect(_on_transition_requested)
			_states[state_node.name] = state_node
			#print("StateMachine: Registered state: ", state_node.name)


## Forwards process frame tick to active [State] update hook.
func _process(delta: float) -> void:
	if is_instance_valid(current_state):
		current_state.update(delta)


## Forwards physics tick to active [State] physics update hook.
func _physics_process(delta: float) -> void:
	if is_instance_valid(current_state):
		current_state.physics_update(delta)


## Forwards unhandled input events to active [State] input hook.
func _unhandled_input(event: InputEvent) -> void:
	if is_instance_valid(current_state):
		current_state.handle_input(event)


## Transitions active state to [param target_state_name] with payload.
## Re-entrant calls made during enter(), exit(), or state_changed listeners are queued FIFO.
func change_state(target_state_name: StringName, message: Dictionary = {}) -> bool:
	print("StateMachine: Transition requested to: ", target_state_name)
	if is_locked:
		print("StateMachine: Transition rejected, state machine is locked.")
		return false

	var depth_limit: int = maxi(1, max_transition_depth)

	if _is_transitioning:
		var queued_raw: Variant = _states.get(target_state_name)
		var queued_target: State = queued_raw as State if queued_raw is State else null
		if not is_instance_valid(queued_target):
			push_warning("StateMachine: Target state not found: " + str(target_state_name))
			return false
		if (_pending_targets.size() - _pending_head) >= depth_limit:
			push_warning(
				(
					"StateMachine: Transition queue depth limit ("
					+ str(depth_limit)
					+ ") exceeded on: "
					+ name
				)
			)
			return false
		_pending_targets.append(target_state_name)
		_pending_messages.append(message.duplicate())
		return true

	_is_transitioning = true
	var initial_succeeded: bool = _execute_single_transition(target_state_name, message)
	var drain_steps: int = 0

	while _pending_head < _pending_targets.size():
		if drain_steps >= depth_limit:
			push_warning(
				(
					"StateMachine: Re-entrant transition cycle exceeded max depth ("
					+ str(depth_limit)
					+ ") on: "
					+ name
				)
			)
			break
		var next_target: StringName = _pending_targets[_pending_head]
		var next_message: Dictionary = _pending_messages[_pending_head]
		_pending_head += 1
		drain_steps += 1
		_execute_single_transition(next_target, next_message)

	_pending_targets.clear()
	_pending_messages.clear()
	_pending_head = 0
	_is_transitioning = false
	return initial_succeeded


## Executes one non-nested state transition step and emits [signal state_changed].
func _execute_single_transition(target_state_name: StringName, message: Dictionary) -> bool:
	if is_locked:
		print("StateMachine: Transition rejected, state machine is locked.")
		return false

	var raw_state: Variant = _states.get(target_state_name)
	var target_state: State = raw_state as State if raw_state is State else null
	if not is_instance_valid(target_state):
		push_warning("StateMachine: Target state not found: " + str(target_state_name))
		return false

	if target_state == current_state:
		return false

	var old_state: State = current_state

	if is_instance_valid(current_state):
		current_state.exit()

	current_state = target_state
	current_state.enter(message)

	state_changed.emit(old_state, target_state)
	return true


## Alias forwarding transition requests to [method change_state].
func transition_to(target_state_name: StringName, message: Dictionary = {}) -> bool:
	return change_state(target_state_name, message)


## Callback receiving transition signals from individual state nodes.
func _on_transition_requested(target_state_name: StringName, message: Dictionary = {}) -> void:
	print("StateMachine: Received transition signal to: ", target_state_name)
	change_state(target_state_name, message)


## Returns currently active [State] instance.
func get_current_state() -> State:
	return current_state


## Checks whether given state name matches currently active state.
func is_in_state(state_name: StringName) -> bool:
	if not is_instance_valid(current_state):
		return false
	return current_state.name == state_name
