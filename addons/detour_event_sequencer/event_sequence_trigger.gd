## Area3D trigger evaluating gate conditions and executing sequential or parallel [EventStep]s.
@tool
class_name EventSequenceTrigger
extends BaseTriggerArea3D

## Emitted when all non-parallel steps in the sequence complete execution.
signal sequence_completed

## Activation mode determining whether this trigger fires on volume entry or an external signal.
enum TriggerMode {
	VOLUME_ENTRY,
	NODE_SIGNAL,
}

## Default physics collision mask bit for Player (Layer 2 = bit value 2).
const DEFAULT_ACTIVATOR_MASK: int = 2
## Attack duration of [RoarScreenEffect] in seconds.
const ROAR_ATTACK_TIME: float = 0.1
## Decay duration of [RoarScreenEffect] in seconds.
const ROAR_DECAY_TIME: float = 0.3

@export_group("Trigger Filter")
## Selects whether sequence fires on Area3D body entry or a connected node signal.
@export var trigger_mode: TriggerMode = TriggerMode.VOLUME_ENTRY:
	set(value):
		trigger_mode = value
		if is_inside_tree():
			_apply_trigger_mode()

## Target node emitting [member trigger_signal_name] when [member trigger_mode] is NODE_SIGNAL.
@export var signal_source_path: NodePath = NodePath():
	set(value):
		signal_source_path = value
		if is_inside_tree() and not Engine.is_editor_hint():
			_apply_trigger_mode()

## Signal name listened to on [member signal_source_path] when [member trigger_mode] is NODE_SIGNAL.
@export var trigger_signal_name: StringName = &"":
	set(value):
		trigger_signal_name = value
		if is_inside_tree() and not Engine.is_editor_hint():
			_apply_trigger_mode()

## Physics layers permitted to activate this trigger (L2=2, L3=4, L4=8, L5=16).
@export_flags_3d_physics var activator_mask: int = DEFAULT_ACTIVATOR_MASK:
	set(value):
		activator_mask = value
		if trigger_mode == TriggerMode.VOLUME_ENTRY:
			collision_mask = value

@export_group("Sequence Data")
## Gate conditions that must all evaluate to true on entry before steps run.
@export var conditions: Array[EventCondition] = []

## Ordered list of [EventStep] actions executed when conditions pass.
@export var steps: Array[EventStep] = []


## Lightweight one-shot gate resolving when any awaited signal or tree-exit fires first.
class _SignalWaitGate:
	extends RefCounted

	## Emitted once when the awaited signal or tree-exit guard triggers.
	signal completed

	## Prevents duplicate completion emissions.
	var is_done: bool = false

	## Resolves the gate on first invocation.
	func resolve() -> void:
		if is_done:
			return
		is_done = true
		completed.emit()


## Flag preventing overlapping sequential executions while running.
var _is_running: bool = false

## Instance-local set of fired [EventStep] IDs for reload-safe [member EventStep.fire_once].
var _fired_steps: Dictionary = {}

## Player node locked by an active [constant EventStep.StepType.PLAYER_LOCK] step.
var _locked_player: Node3D = null

## Tracks whether this trigger currently holds an active [constant EventStep.StepType.PLAYER_LOCK].
var _has_active_player_lock: bool = false

## Current activator node driving sequence execution.
var _active_activator: Node3D = null

## Tracks whether active activator is currently inside trigger bounds.
var _activator_inside: bool = false

## Captured world position of the activator when entering the trigger.
var _activator_entry_pos: Vector3 = Vector3.ZERO

## Node currently connected as the external signal source in NODE_SIGNAL mode.
var _connected_signal_source: Node = null

## Signal name currently connected on [member _connected_signal_source].
var _connected_signal_name: StringName = &""

## Bound callable connected to [member _connected_signal_source].
var _signal_callable: Callable = Callable()

## Player node locked by an active [constant EventStep.StepType.PUSH_PLAYER] step.
var _locked_player_during_push: Node3D = null

## Active [DrunkEffect] instances paused by running camera steps on this trigger.
var _paused_drunk_effects: Array[Node] = []

## Tracks whether this trigger is currently exiting the scene tree to abort awaiting coroutines.
var _is_exiting_tree: bool = false


## Resets tree-exit abort guard whenever this trigger enters the scene tree.
func _enter_tree() -> void:
	_is_exiting_tree = false


## Configures collision layers, default visualizer text, and runtime listeners.
func _ready() -> void:
	auto_consume_on_entry = false
	if trigger_text == "TRIGGER":
		trigger_text = "EVENT SEQUENCE"
	super._ready()
	set_process(false)
	set_physics_process(false)
	collision_layer = CollisionLayers.MASK_NONE
	_apply_trigger_mode()
	if Engine.is_editor_hint():
		return
	print("EventSequenceTrigger: Ready -> ", name)


## Disconnects external signal listener and guarantees player unlock on tree exit.
func _exit_tree() -> void:
	_is_exiting_tree = true
	_disconnect_source_signal()
	_is_running = false
	if is_instance_valid(_locked_player_during_push):
		_unlock_pushed_player()
	if _has_active_player_lock or is_instance_valid(_locked_player):
		_unlock_cinematic_player()
	_resume_all_drunk_camera_overrides()


## Disables further trigger activations without freeing or interrupting running steps.
func disable_trigger() -> void:
	_has_triggered = true
	set_deferred(&"monitoring", false)
	set_deferred(&"monitorable", false)
	_disconnect_source_signal()


## Evaluates all configured [member conditions] against [param activator].
func are_conditions_met(activator: Node3D) -> bool:
	for cond: EventCondition in conditions:
		if cond == null:
			continue
		if not cond.evaluate(self, activator):
			return false
	return true


## Runs all [member steps] using their configured delay and concurrency modes.
func trigger_sequence(activator: Node3D = null) -> void:
	print("EventSequenceTrigger: Starting sequence on ", name)
	_is_running = true
	if is_instance_valid(activator):
		_active_activator = activator
		_activator_inside = true
		_activator_entry_pos = activator.global_position

	for i: int in range(steps.size()):
		if (
			not is_instance_valid(self)
			or not is_inside_tree()
			or _is_exiting_tree
			or is_queued_for_deletion()
		):
			_is_running = false
			return
		var step: EventStep = steps[i]
		if step == null:
			continue
		if step.fire_once and _fired_steps.has(step.get_instance_id()):
			continue

		match step.exec_mode:
			EventStep.ExecMode.PARALLEL:
				_run_parallel_step(step, activator)
			EventStep.ExecMode.SEQUENTIAL:
				await _run_step_action(step, activator, true)
			EventStep.ExecMode.WAIT_SIGNAL:
				await _run_step_action(step, activator, false)
				await _await_step_signal(step, activator)
			EventStep.ExecMode.WAIT_LOOK:
				await _run_step_action(step, activator, false)
				await _await_step_look(step, activator)

		if (
			not is_instance_valid(self)
			or not is_inside_tree()
			or _is_exiting_tree
			or is_queued_for_deletion()
		):
			_is_running = false
			return

	_is_running = false
	sequence_completed.emit()
	print("EventSequenceTrigger: Sequence completed on ", name)


## Entry callback verifying activator eligibility and gate conditions.
func _on_body_entered(body: Node3D) -> void:
	if Engine.is_editor_hint():
		return
	if trigger_mode != TriggerMode.VOLUME_ENTRY:
		return
	if _has_triggered and trigger_once:
		return
	if _is_running:
		return
	if not are_conditions_met(body):
		print("EventSequenceTrigger: Conditions not met for ", body.name)
		return

	print("EventSequenceTrigger: Activated by ", body.name)
	_has_triggered = true
	_active_activator = body
	_activator_inside = true
	_activator_entry_pos = body.global_position
	player_entered.emit(body)
	trigger_sequence(body)


## Applies Area3D monitoring and external signal subscription for [member trigger_mode].
func _apply_trigger_mode() -> void:
	_disconnect_source_signal()
	if trigger_mode == TriggerMode.NODE_SIGNAL:
		set_deferred(&"monitoring", false)
		set_deferred(&"monitorable", false)
		collision_mask = CollisionLayers.MASK_NONE
		if not Engine.is_editor_hint():
			_connect_source_signal()
	else:
		set_deferred(&"monitoring", true)
		collision_mask = activator_mask


## Subscribes to [member trigger_signal_name] on [member signal_source_path] with arity matching.
func _connect_source_signal() -> void:
	if signal_source_path.is_empty() or trigger_signal_name.is_empty():
		return
	var source: Node = get_node_or_null(signal_source_path)
	if not is_instance_valid(source):
		push_warning(
			"EventSequenceTrigger '%s': Signal source path '%s' could not be resolved (signal '%s')."
			% [name, signal_source_path, trigger_signal_name]
		)
		return
	if not source.has_signal(trigger_signal_name):
		push_warning(
			"EventSequenceTrigger '%s': Signal source '%s' (path '%s') is missing signal '%s'."
			% [name, source.name, signal_source_path, trigger_signal_name]
		)
		return

	var arg_count: int = 0
	for sig: Dictionary in source.get_signal_list():
		var raw_name: Variant = sig.get("name")
		if raw_name is String and StringName(str(raw_name)) == trigger_signal_name:
			var raw_args: Variant = sig.get("args")
			if raw_args is Array:
				var args_arr: Array = raw_args
				arg_count = args_arr.size()
			break

	_signal_callable = (
		_on_source_signal_emitted.unbind(arg_count) if arg_count > 0 else _on_source_signal_emitted
	)
	if not source.is_connected(trigger_signal_name, _signal_callable):
		source.connect(trigger_signal_name, _signal_callable)
	_connected_signal_source = source
	_connected_signal_name = trigger_signal_name
	print(
		"EventSequenceTrigger: Listening to ", source.name, ".", trigger_signal_name, " on ", name
	)


## Disconnects any active external signal listener safely.
func _disconnect_source_signal() -> void:
	if (
		is_instance_valid(_connected_signal_source)
		and not _connected_signal_name.is_empty()
		and _signal_callable.is_valid()
		and _connected_signal_source.is_connected(_connected_signal_name, _signal_callable)
	):
		_connected_signal_source.disconnect(_connected_signal_name, _signal_callable)
	_connected_signal_source = null
	_connected_signal_name = &""
	_signal_callable = Callable()


## Fires sequence when the configured external signal emits and gate conditions pass.
func _on_source_signal_emitted() -> void:
	if Engine.is_editor_hint():
		return
	if _has_triggered and trigger_once:
		return
	if _is_running:
		return

	var activator: Node3D = _resolve_player_node(null)
	if not are_conditions_met(activator):
		print("EventSequenceTrigger: Signal conditions not met on ", name)
		return

	print("EventSequenceTrigger: Activated by signal ", _connected_signal_name, " on ", name)
	_has_triggered = true
	_active_activator = activator
	if is_instance_valid(activator):
		_activator_entry_pos = activator.global_position
		player_entered.emit(activator)
	trigger_sequence(activator)


## Exit callback tracking when activator leaves volume bounds.
func _on_body_exited(body: Node3D) -> void:
	if Engine.is_editor_hint():
		return
	if body == _active_activator:
		print("EventSequenceTrigger: Activator exited volume -> ", body.name)
		_activator_inside = false
		player_exited.emit(body)


## Waits for step delay and executes step action or cinematic coroutine.
func _run_step_action(step: EventStep, activator: Node3D, await_completion: bool = true) -> void:
	if step.delay > 0.0 and is_inside_tree():
		await get_tree().create_timer(step.delay).timeout
	if not is_instance_valid(self) or not is_inside_tree():
		return

	if step.fire_once:
		_fired_steps[step.get_instance_id()] = true
	match step.step_type:
		EventStep.StepType.CALL_METHOD, EventStep.StepType.SET_PROPERTY:
			step.execute(self, activator)
		EventStep.StepType.PLAYER_LOCK:
			_exec_player_lock(step, activator)
		EventStep.StepType.LOOK_AT:
			await _exec_look_at(step, activator, await_completion)
		EventStep.StepType.MOVE_TOWARDS:
			await _exec_move_towards(step, activator, await_completion)
		EventStep.StepType.MOVE_OFFSET:
			await _exec_move_offset(step, activator, await_completion)
		EventStep.StepType.CAMERA_TILT:
			await _exec_camera_tilt(step, activator, await_completion)
		EventStep.StepType.CAMERA_FOV:
			await _exec_camera_fov(step, activator, await_completion)
		EventStep.StepType.SCREEN_DRUNK:
			await _exec_screen_drunk(step, activator, await_completion)
		EventStep.StepType.SCREEN_ROAR:
			await _exec_screen_roar(step, await_completion)
		EventStep.StepType.SCREEN_FADE:
			await _exec_screen_fade(step, await_completion)
		EventStep.StepType.PLAY_AUDIO:
			await _exec_play_audio(step, activator, await_completion)
		EventStep.StepType.TELEPORT_PLAYER:
			_exec_teleport_player(step, activator)
		EventStep.StepType.NPC_FOLLOW:
			_exec_npc_follow(step, activator)
		EventStep.StepType.PUSH_PLAYER:
			await _exec_push_player(step, activator, await_completion)


## Spawns detached coroutine for parallel step execution without blocking sequence.
func _run_parallel_step(step: EventStep, activator: Node3D) -> void:
	await _run_step_action(step, activator, false)


## Toggles cinematic movement and camera look lock on the player.
func _exec_player_lock(step: EventStep, activator: Node3D) -> void:
	var is_locked: bool = step.parameter.strip_edges().to_lower() != "false"
	print("EventSequenceTrigger: PLAYER_LOCK -> ", is_locked)
	var player_node: Node3D = _resolve_player_node(activator)
	if is_locked:
		_has_active_player_lock = true
		_locked_player = player_node
	else:
		_has_active_player_lock = false
		_locked_player = null
	if is_instance_valid(Events) and Events.has_signal(&"player_cinematic_lock_requested"):
		Events.player_cinematic_lock_requested.emit(is_locked)
	if is_instance_valid(player_node) and &"is_cinematic_locked" in player_node:
		player_node.set(&"is_cinematic_locked", is_locked)


## Releases an active [constant EventStep.StepType.PLAYER_LOCK] if the trigger leaves the tree.
func _unlock_cinematic_player() -> void:
	var locked_player: Node3D = _locked_player
	var had_lock: bool = _has_active_player_lock
	_locked_player = null
	_has_active_player_lock = false
	if not had_lock and not is_instance_valid(locked_player):
		return
	if is_instance_valid(locked_player) and &"is_cinematic_locked" in locked_player:
		locked_player.set(&"is_cinematic_locked", false)
	if is_instance_valid(Events) and Events.has_signal(&"player_cinematic_lock_requested"):
		Events.player_cinematic_lock_requested.emit(false)


## Rotates player body yaw and head pitch to look at the resolved target node.
func _exec_look_at(step: EventStep, activator: Node3D, await_completion: bool) -> void:
	var target: Node = step.resolve_target(self, activator)
	if not (target is Node3D):
		print("EventSequenceTrigger: LOOK_AT target is not Node3D.")
		return
	var target_3d: Node3D = target as Node3D
	var player_node: Node3D = _resolve_player_node(activator)
	var cam: Camera3D = _resolve_camera(player_node)
	var head: Node3D = (
		player_node.get_node_or_null("Head") as Node3D if is_instance_valid(player_node) else null
	)

	var eye_pos: Vector3 = (
		cam.global_position
		if is_instance_valid(cam)
		else (
			player_node.global_position + Vector3(0.0, 1.52, 0.0)
			if is_instance_valid(player_node)
			else global_position
		)
	)
	var diff: Vector3 = target_3d.global_position - eye_pos
	if diff.length_squared() < 0.0001:
		return

	var target_yaw: float = atan2(-diff.x, -diff.z)
	var horiz_dist: float = Vector2(diff.x, diff.z).length()
	var target_pitch: float = clampf(atan2(diff.y, horiz_dist), deg_to_rad(-89.0), deg_to_rad(89.0))
	print("EventSequenceTrigger: LOOK_AT -> ", target_3d.name, " over ", step.duration, "s")

	if is_instance_valid(player_node) and is_instance_valid(head):
		var start_yaw: float = player_node.global_rotation.y
		var end_yaw: float = start_yaw + angle_difference(start_yaw, target_yaw)
		if step.duration <= 0.0:
			player_node.global_rotation.y = end_yaw
			head.rotation.x = target_pitch
			return
		var tw: Tween = create_tween().set_parallel(true)
		tw.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		tw.tween_property(player_node, "global_rotation:y", end_yaw, step.duration)
		tw.tween_property(head, "rotation:x", target_pitch, step.duration)
		if await_completion:
			await _await_tween_or_exit(tw)
	elif is_instance_valid(cam):
		cam.look_at(target_3d.global_position, Vector3.UP)


## Moves player horizontally toward the resolved target node by [member EventStep.distance].
func _exec_move_towards(step: EventStep, activator: Node3D, await_completion: bool) -> void:
	var target: Node = step.resolve_target(self, activator)
	if not (target is Node3D):
		print("EventSequenceTrigger: MOVE_TOWARDS target is not Node3D.")
		return
	var target_3d: Node3D = target as Node3D
	var actor: Node3D = _resolve_player_node(activator)
	if not is_instance_valid(actor):
		return

	var to_target: Vector3 = target_3d.global_position - actor.global_position
	var planar_dir: Vector3 = Vector3(to_target.x, 0.0, to_target.z)
	if planar_dir.length_squared() < 0.0001:
		planar_dir = -actor.global_transform.basis.z
		planar_dir.y = 0.0
	planar_dir = planar_dir.normalized()

	var end_pos: Vector3 = actor.global_position + (planar_dir * step.distance)
	print(
		"EventSequenceTrigger: MOVE_TOWARDS -> ",
		target_3d.name,
		" dist=",
		step.distance,
		"m over ",
		step.duration,
		"s"
	)
	if step.duration <= 0.0:
		actor.global_position = end_pos
		return
	var tw: Tween = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_property(actor, "global_position", end_pos, step.duration)
	if await_completion:
		await _await_tween_or_exit(tw)


## Translates all resolved target nodes by [member EventStep.offset_vector] over duration.
func _exec_move_offset(step: EventStep, activator: Node3D, await_completion: bool) -> void:
	var targets: Array[Node] = step.resolve_targets(self, activator)
	var nodes_3d: Array[Node3D] = []
	for t: Node in targets:
		if t is Node3D and is_instance_valid(t):
			nodes_3d.append(t as Node3D)
	if nodes_3d.is_empty():
		print("EventSequenceTrigger: MOVE_OFFSET target is not Node3D.")
		return

	if step.duration <= 0.0:
		for target_3d: Node3D in nodes_3d:
			target_3d.global_position = target_3d.global_position + step.offset_vector
		return

	var tw: Tween = create_tween().set_parallel(true)
	tw.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	for target_3d: Node3D in nodes_3d:
		var end_pos: Vector3 = target_3d.global_position + step.offset_vector
		print(
			"EventSequenceTrigger: MOVE_OFFSET on ",
			target_3d.name,
			" offset=",
			step.offset_vector,
			" over ",
			step.duration,
			"s"
		)
		tw.tween_property(target_3d, "global_position", end_pos, step.duration)
	if await_completion:
		await _await_tween_or_exit(tw)


## Tilts the active player camera roll (Dutch angle) to [member EventStep.angle_deg].
func _exec_camera_tilt(step: EventStep, activator: Node3D, await_completion: bool) -> void:
	var player_node: Node3D = _resolve_player_node(activator)
	var cam: Camera3D = _resolve_camera(player_node)
	if not is_instance_valid(cam):
		return
	var drunk_layer: Node = _pause_drunk_camera_override(player_node)
	var target_rad: float = deg_to_rad(step.angle_deg)
	print("EventSequenceTrigger: CAMERA_TILT -> ", step.angle_deg, " deg over ", step.duration, "s")
	if step.duration <= 0.0:
		cam.rotation.z = target_rad
		_resume_drunk_camera_override(drunk_layer)
		return
	var tw: Tween = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_property(cam, "rotation:z", target_rad, step.duration)
	if await_completion:
		await _await_tween_or_exit(tw)
		_resume_drunk_camera_override(drunk_layer)
	elif is_instance_valid(drunk_layer):
		tw.finished.connect(_resume_drunk_camera_override.bind(drunk_layer), CONNECT_ONE_SHOT)


## Transitions active camera field of view to [member EventStep.angle_deg] for Jaws dolly zoom.
func _exec_camera_fov(step: EventStep, activator: Node3D, await_completion: bool) -> void:
	var player_node: Node3D = _resolve_player_node(activator)
	var cam: Camera3D = _resolve_camera(player_node)
	if not is_instance_valid(cam):
		return
	var drunk_layer: Node = _pause_drunk_camera_override(player_node)
	var target_fov: float = clampf(step.angle_deg, 10.0, 160.0)
	print("EventSequenceTrigger: CAMERA_FOV -> ", target_fov, " deg over ", step.duration, "s")
	if step.duration <= 0.0:
		cam.fov = target_fov
		_resume_drunk_camera_override(drunk_layer)
		return
	var tw: Tween = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_property(cam, "fov", target_fov, step.duration)
	if await_completion:
		await _await_tween_or_exit(tw)
		_resume_drunk_camera_override(drunk_layer)
	elif is_instance_valid(drunk_layer):
		tw.finished.connect(_resume_drunk_camera_override.bind(drunk_layer), CONNECT_ONE_SHOT)


## Transitions screen drunk distortion and sway intensity via [Events] or player controller.
func _exec_screen_drunk(step: EventStep, activator: Node3D, await_completion: bool) -> void:
	var player_node: Node3D = _resolve_player_node(activator)
	print(
		"EventSequenceTrigger: SCREEN_DRUNK -> intensity=",
		step.effect_intensity,
		" duration=",
		step.duration
	)
	if is_instance_valid(player_node) and player_node.has_method(&"set_drunk_intensity"):
		player_node.call(&"set_drunk_intensity", step.effect_intensity, step.duration)
	elif is_instance_valid(Events) and Events.has_signal(&"drunk_intensity_changed"):
		Events.drunk_intensity_changed.emit(step.effect_intensity, step.duration)
	if await_completion and step.duration > 0.0 and is_inside_tree():
		await get_tree().create_timer(step.duration).timeout


## Emits [signal Events.monster_roared] to trigger radial shockwave blur.
func _exec_screen_roar(step: EventStep, await_completion: bool) -> void:
	print("EventSequenceTrigger: SCREEN_ROAR -> sustain=", step.duration, "s")
	if is_instance_valid(Events) and Events.has_signal(&"monster_roared"):
		Events.monster_roared.emit(step.duration)
	var total_roar_time: float = ROAR_ATTACK_TIME + maxf(0.0, step.duration) + ROAR_DECAY_TIME
	if await_completion and total_roar_time > 0.0 and is_inside_tree():
		await get_tree().create_timer(total_roar_time).timeout


## Dispatches fullscreen fade transition to [ScreenEffectsManager].
func _exec_screen_fade(step: EventStep, await_completion: bool) -> void:
	print(
		"EventSequenceTrigger: SCREEN_FADE -> in=",
		step.duration,
		" hold=",
		step.fade_hold_duration,
		" out=",
		step.fade_out_duration
	)
	if is_instance_valid(Events) and Events.has_signal(&"screen_fade_requested"):
		Events.screen_fade_requested.emit(
			step.fade_color,
			step.duration,
			step.fade_hold_duration,
			step.fade_out_duration,
			false,
			0.0,
			false,
			0
		)
	if await_completion and step.duration > 0.0 and is_inside_tree():
		await get_tree().create_timer(step.duration).timeout


## Plays configured [member EventStep.audio_stream] via [AudioPool] (2D or 3D at target).
func _exec_play_audio(step: EventStep, activator: Node3D, await_completion: bool) -> void:
	if step.audio_stream == null:
		print("EventSequenceTrigger: PLAY_AUDIO has no audio_stream assigned.")
		return
	var target: Node = step.resolve_target(self, activator)
	var start_sec: float = maxf(0.0, step.audio_start_offset)
	if target is Node3D and not step.target_path.is_empty():
		var target_3d: Node3D = target as Node3D
		print("EventSequenceTrigger: PLAY_AUDIO 3D at ", target_3d.name, " offset=", start_sec, "s")
		var player_3d: AudioStreamPlayer3D = AudioPool.play_sfx_3d(
			step.audio_stream, target_3d.global_position
		)
		if is_instance_valid(player_3d) and start_sec > 0.0:
			player_3d.seek(start_sec)
	else:
		print("EventSequenceTrigger: PLAY_AUDIO 2D offset=", start_sec, "s")
		var player_2d: AudioStreamPlayer = AudioPool.play_sfx_2d(step.audio_stream)
		if is_instance_valid(player_2d) and start_sec > 0.0:
			player_2d.seek(start_sec)

	if await_completion and is_inside_tree():
		var wait_len: float = step.duration
		if wait_len <= 0.0:
			wait_len = maxf(0.0, step.audio_stream.get_length() - start_sec)
		if wait_len > 0.0:
			await get_tree().create_timer(wait_len).timeout


## Teleports player to target node position or back to trigger entry position.
func _exec_teleport_player(step: EventStep, activator: Node3D) -> void:
	var player_node: Node3D = _resolve_player_node(activator)
	if not is_instance_valid(player_node):
		return

	var dest_pos: Vector3 = _activator_entry_pos
	if not step.target_is_activator and not step.target_path.is_empty():
		var target: Node = step.resolve_target(self, activator)
		if target is Node3D:
			var target_3d: Node3D = target as Node3D
			dest_pos = target_3d.global_position
	elif dest_pos == Vector3.ZERO:
		dest_pos = global_position

	print("EventSequenceTrigger: TELEPORT_PLAYER -> ", dest_pos)
	if player_node.has_method(&"teleport_to"):
		player_node.call(&"teleport_to", dest_pos, 0.0)
	else:
		player_node.global_position = dest_pos


## Enables or disables player following on all resolved target NPC nodes.
func _exec_npc_follow(step: EventStep, activator: Node3D) -> void:
	var targets: Array[Node] = step.resolve_targets(self, activator)
	if targets.is_empty():
		print("EventSequenceTrigger: NPC_FOLLOW target invalid -> ", step.target_path)
		return
	var enable_follow: bool = step.is_follow_enabled()
	var method_sym: StringName = &"start_following" if enable_follow else &"stop_following"
	for target: Node in targets:
		if not is_instance_valid(target):
			continue
		if not target.has_method(method_sym):
			print("EventSequenceTrigger: NPC_FOLLOW target ", target.name, " missing ", method_sym)
			continue
		print("EventSequenceTrigger: NPC_FOLLOW -> ", target.name, " ", method_sym)
		var arg_count: int = 0
		for m: Dictionary in target.get_method_list():
			var raw_name: Variant = m.get("name")
			var m_name: String = raw_name if raw_name is String else ""
			if StringName(m_name) == method_sym:
				var raw_args: Variant = m.get("args")
				if raw_args is Array:
					var args_arr: Array = raw_args
					arg_count = args_arr.size()
				break
		if arg_count > 0:
			target.call(method_sym, "")
		else:
			target.call(method_sym)


## Launches player on a parabolic psychic push toward resolved targets, breaking crates on impact.
func _exec_push_player(step: EventStep, activator: Node3D, _await_completion: bool) -> void:
	var player_node: Node3D = _resolve_player_node(activator)
	if not is_instance_valid(player_node):
		return

	var targets: Array[Node] = step.resolve_targets(self, activator)
	var hit_nodes: Array[Node3D] = []
	var centroid: Vector3 = Vector3.ZERO
	for t: Node in targets:
		if t is Node3D and is_instance_valid(t):
			var target_3d: Node3D = t as Node3D
			hit_nodes.append(target_3d)
			centroid += target_3d.global_position

	if not hit_nodes.is_empty():
		centroid /= float(hit_nodes.size())
	else:
		var player_fwd: Vector3 = -player_node.global_transform.basis.z
		player_fwd.y = 0.0
		if player_fwd.length_squared() < 0.0001:
			player_fwd = Vector3.FORWARD
		else:
			player_fwd = player_fwd.normalized()
		centroid = player_node.global_position - player_fwd * maxf(step.distance, 3.0)

	var caster: Node3D = null
	var raw_caster: String = step.parameter.strip_edges()
	if not raw_caster.is_empty():
		var caster_node: Node = get_node_or_null(NodePath(raw_caster))
		if not is_instance_valid(caster_node) and is_inside_tree():
			caster_node = get_tree().get_root().find_child(raw_caster, true, false)
		if caster_node is Node3D and is_instance_valid(caster_node):
			caster = caster_node as Node3D

	_locked_player_during_push = player_node
	if &"is_cinematic_locked" in player_node:
		player_node.set(&"is_cinematic_locked", true)
	if is_instance_valid(Events) and Events.has_signal(&"player_cinematic_lock_requested"):
		Events.player_cinematic_lock_requested.emit(true)
	if player_node is CharacterBody3D:
		(player_node as CharacterBody3D).velocity = Vector3.ZERO
	var drunk_layer: Node = _pause_drunk_camera_override(player_node)

	if is_instance_valid(caster) and player_node.has_method(&"trigger_psychic_pulse_from"):
		player_node.call(&"trigger_psychic_pulse_from", caster)
	elif player_node.has_method(&"trigger_psychic_pulse"):
		player_node.call(&"trigger_psychic_pulse", 1.6)

	if is_instance_valid(Events) and Events.has_signal(&"monster_roared"):
		Events.monster_roared.emit(0.35)

	if player_node.has_method(&"set_psychic_brace_active"):
		player_node.call(&"set_psychic_brace_active", true)

	var start_pos: Vector3 = player_node.global_position
	var to_centroid: Vector3 = centroid - start_pos
	var total_dist: float = to_centroid.length()
	var push_dir: Vector3 = to_centroid / total_dist if total_dist > 0.001 else Vector3.BACK
	var end_pos: Vector3 = centroid - push_dir * 0.45 if total_dist > 0.45 else start_pos

	var flight_dur: float = maxf(step.duration, 0.25)
	var arc_h: float = clampf(step.distance, 0.2, 4.0)
	var dutch_deg: float = step.angle_deg if not is_zero_approx(step.angle_deg) else 22.0
	var target_roll: float = deg_to_rad(dutch_deg)
	var cam: Camera3D = _resolve_camera(player_node)

	print(
		"EventSequenceTrigger: PUSH_PLAYER -> targets=",
		hit_nodes.size(),
		" dur=",
		flight_dur,
		" arc=",
		arc_h
	)

	var tw_flight: Tween = create_tween().set_parallel(true)
	(
		tw_flight
		. tween_method(
			func(t: float) -> void:
				if is_instance_valid(player_node):
					var arc_pos: Vector3 = start_pos.lerp(end_pos, t)
					arc_pos.y += 4.0 * arc_h * t * (1.0 - t)
					player_node.global_position = arc_pos,
			0.0,
			1.0,
			flight_dur
		)
		. set_trans(Tween.TRANS_QUAD)
		. set_ease(Tween.EASE_OUT)
	)
	if is_instance_valid(cam):
		(
			tw_flight
			. tween_property(cam, "rotation:z", target_roll, flight_dur)
			. set_trans(Tween.TRANS_CUBIC)
			. set_ease(Tween.EASE_OUT)
		)

	var flight_completed: bool = await _await_tween_or_exit(tw_flight)
	if (
		not flight_completed
		or not is_instance_valid(self)
		or not is_inside_tree()
		or _is_exiting_tree
	):
		_unlock_pushed_player()
		_resume_drunk_camera_override(drunk_layer)
		return

	var impact_pos: Vector3 = (
		player_node.global_position if is_instance_valid(player_node) else end_pos
	)
	for target_3d: Node3D in hit_nodes:
		if not is_instance_valid(target_3d):
			continue
		if target_3d.has_method(&"break_crate"):
			target_3d.call(&"break_crate")
		elif target_3d.has_method(&"take_damage"):
			target_3d.call(&"take_damage", 9999.0, impact_pos, push_dir * 8.0)

	var lock_dur: float = maxf(0.0, step.fade_hold_duration)
	if lock_dur > 0.0:
		var recover_completed: bool = true
		if is_instance_valid(cam):
			var tw_recover: Tween = create_tween().set_trans(Tween.TRANS_SINE).set_ease(
				Tween.EASE_IN_OUT
			)
			tw_recover.tween_property(cam, "rotation:z", 0.0, lock_dur)
			recover_completed = await _await_tween_or_exit(tw_recover)
		else:
			await get_tree().create_timer(lock_dur).timeout
		if (
			not recover_completed
			or not is_instance_valid(self)
			or not is_inside_tree()
			or _is_exiting_tree
		):
			_unlock_pushed_player()
			_resume_drunk_camera_override(drunk_layer)
			return

	_unlock_pushed_player()
	_resume_drunk_camera_override(drunk_layer)


## Restores player locomotion, psychic brace pose, and camera roll after a push step.
func _unlock_pushed_player() -> void:
	var locked_player: Node3D = _locked_player_during_push
	_locked_player_during_push = null
	if is_instance_valid(locked_player):
		if locked_player.has_method(&"set_psychic_brace_active"):
			locked_player.call(&"set_psychic_brace_active", false)
		if not _has_active_player_lock and &"is_cinematic_locked" in locked_player:
			locked_player.set(&"is_cinematic_locked", false)
		var cam: Camera3D = _resolve_camera(locked_player)
		if is_instance_valid(cam):
			cam.rotation.z = 0.0
	if (
		not _has_active_player_lock
		and is_instance_valid(Events)
		and Events.has_signal(&"player_cinematic_lock_requested")
	):
		Events.player_cinematic_lock_requested.emit(false)


## Resolves the active player [Node3D] from [param activator] or scene group.
func _resolve_player_node(activator: Node3D) -> Node3D:
	if is_instance_valid(activator):
		return activator
	if is_instance_valid(_active_activator):
		return _active_activator
	if is_inside_tree():
		var players: Array[Node] = get_tree().get_nodes_in_group(&"player")
		for node: Node in players:
			if node is CharacterBody3D:
				return node as Node3D
	return null


## Resolves the active [Camera3D] from [param player_node] or current viewport.
func _resolve_camera(player_node: Node3D) -> Camera3D:
	if is_instance_valid(player_node):
		var cam_child: Node = player_node.find_child("Camera3D", true, false)
		if cam_child is Camera3D:
			return cam_child as Camera3D
	if is_inside_tree():
		var vp: Viewport = get_viewport()
		if is_instance_valid(vp):
			return vp.get_camera_3d()
	return null


## Pauses [DrunkEffect] per-frame camera sway before explicit camera tweens.
func _pause_drunk_camera_override(player_node: Node3D) -> Node:
	if not is_instance_valid(player_node):
		return null
	var drunk_layer: Node = player_node.get_node_or_null("DrunkEffect")
	if not is_instance_valid(drunk_layer):
		return null
	if drunk_layer.has_method(&"pause_camera_sway"):
		drunk_layer.call(&"pause_camera_sway")
		_paused_drunk_effects.append(drunk_layer)
	else:
		drunk_layer.set_process(false)
	return drunk_layer


## Resumes one paused [DrunkEffect] camera sway guard previously acquired by this trigger.
func _resume_drunk_camera_override(drunk_layer: Node) -> void:
	if drunk_layer == null:
		return
	var idx: int = _paused_drunk_effects.find(drunk_layer)
	if idx == -1:
		return
	_paused_drunk_effects.remove_at(idx)
	if is_instance_valid(drunk_layer) and drunk_layer.has_method(&"resume_camera_sway"):
		drunk_layer.call(&"resume_camera_sway")


## Resumes all [DrunkEffect] camera sway guards still held by this trigger on teardown.
func _resume_all_drunk_camera_overrides() -> void:
	var paused: Array[Node] = _paused_drunk_effects.duplicate()
	_paused_drunk_effects.clear()
	for drunk_layer: Node in paused:
		if is_instance_valid(drunk_layer) and drunk_layer.has_method(&"resume_camera_sway"):
			drunk_layer.call(&"resume_camera_sway")


## Awaits [param tw] completion or wakes cleanly if this trigger exits the scene tree first.
## Returns true when [param tw] finished normally, or false if aborted by tree exit.
func _await_tween_or_exit(tw: Tween) -> bool:
	if not is_instance_valid(tw) or not tw.is_valid():
		return false
	if not is_inside_tree() or _is_exiting_tree:
		return false

	var gate: _SignalWaitGate = _SignalWaitGate.new()
	var completed_normally: Array[bool] = [false]
	var finish_cb: Callable = func() -> void:
		if not gate.is_done:
			completed_normally[0] = true
		gate.resolve()
	var exit_cb: Callable = func() -> void:
		_is_exiting_tree = true
		gate.resolve()
	tw.finished.connect(finish_cb, CONNECT_ONE_SHOT)
	tree_exiting.connect(exit_cb, CONNECT_ONE_SHOT)

	await gate.completed

	if is_instance_valid(tw) and tw.finished.is_connected(finish_cb):
		tw.finished.disconnect(finish_cb)
	if is_instance_valid(self) and tree_exiting.is_connected(exit_cb):
		tree_exiting.disconnect(exit_cb)
	if not completed_normally[0] and is_instance_valid(tw) and tw.is_valid():
		tw.kill()
	return completed_normally[0]


## Awaits configured completion signal on the step target node, aborting on tree exit.
func _await_step_signal(step: EventStep, activator: Node3D) -> void:
	if not is_inside_tree():
		return
	var target: Node = step.resolve_target(self, activator)
	if not is_instance_valid(target):
		return
	if step.signal_name.is_empty() or not target.has_signal(step.signal_name):
		push_warning(
			"EventSequenceTrigger '%s': Target '%s' (path '%s') is missing awaited signal '%s'."
			% [name, target.name, step.target_path, step.signal_name]
		)
		return

	var arg_count: int = 0
	for sig: Dictionary in target.get_signal_list():
		var raw_name: Variant = sig.get("name")
		if raw_name is String and StringName(str(raw_name)) == step.signal_name:
			var raw_args: Variant = sig.get("args")
			if raw_args is Array:
				var args_arr: Array = raw_args
				arg_count = args_arr.size()
			break

	var gate: _SignalWaitGate = _SignalWaitGate.new()
	var sig_cb: Callable = gate.resolve.unbind(arg_count) if arg_count > 0 else gate.resolve
	var exit_cb: Callable = gate.resolve

	print("EventSequenceTrigger: Awaiting signal ", step.signal_name, " on ", target.name)
	target.connect(step.signal_name, sig_cb, CONNECT_ONE_SHOT)
	if target.is_inside_tree() and step.signal_name != &"tree_exiting":
		target.tree_exiting.connect(exit_cb, CONNECT_ONE_SHOT)
	if target != self and is_inside_tree():
		tree_exiting.connect(exit_cb, CONNECT_ONE_SHOT)

	await gate.completed

	if is_instance_valid(target):
		if target.is_connected(step.signal_name, sig_cb):
			target.disconnect(step.signal_name, sig_cb)
		if target.tree_exiting.is_connected(exit_cb):
			target.tree_exiting.disconnect(exit_cb)
	if is_instance_valid(self) and tree_exiting.is_connected(exit_cb):
		tree_exiting.disconnect(exit_cb)


## Awaits continuous player camera gaze alignment toward step target node.
func _await_step_look(step: EventStep, activator: Node3D) -> void:
	var target: Node = step.resolve_target(self, activator)
	if not (target is Node3D):
		print("EventSequenceTrigger: Target not Node3D for WAIT_LOOK on ", name)
		return

	var target_3d: Node3D = target as Node3D
	var accumulated_time: float = 0.0
	print("EventSequenceTrigger: Awaiting gaze on ", target_3d.name)

	while is_inside_tree() and is_instance_valid(self):
		await get_tree().process_frame
		if not is_instance_valid(self) or not is_inside_tree() or not is_instance_valid(target_3d):
			return

		if is_instance_valid(_active_activator) and not _activator_inside:
			accumulated_time = 0.0
			continue

		var vp: Viewport = get_viewport()
		if not is_instance_valid(vp):
			continue
		var cam: Camera3D = vp.get_camera_3d()
		if not is_instance_valid(cam):
			continue

		var dir_to_target: Vector3 = cam.global_position.direction_to(target_3d.global_position)
		var camera_forward: Vector3 = -cam.global_transform.basis.z.normalized()
		var dot_product: float = camera_forward.dot(dir_to_target)

		var delta: float = get_process_delta_time()
		if delta <= 0.0:
			delta = 1.0 / 60.0

		if dot_product >= step.look_tolerance:
			accumulated_time += delta
			if accumulated_time >= step.look_time:
				print("EventSequenceTrigger: Gaze threshold met for ", target_3d.name)
				return
		else:
			accumulated_time = 0.0
