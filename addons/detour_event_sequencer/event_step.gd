## Single sequence step executing method calls, property assignments, or cinematic commands.
@tool
class_name EventStep
extends Resource

## Action operation type for this step.
enum StepType {
	CALL_METHOD,
	SET_PROPERTY,
	PLAYER_LOCK,
	LOOK_AT,
	MOVE_TOWARDS,
	MOVE_OFFSET,
	CAMERA_TILT,
	CAMERA_FOV,
	SCREEN_DRUNK,
	SCREEN_ROAR,
	SCREEN_FADE,
	PLAY_AUDIO,
	TELEPORT_PLAYER,
	NPC_FOLLOW,
	PUSH_PLAYER,
}

## Flow control mode determining whether the sequence waits or continues immediately.
enum ExecMode {
	SEQUENTIAL,
	PARALLEL,
	WAIT_SIGNAL,
	WAIT_LOOK,
}

## Operation performed when this step runs.
@export var step_type: StepType = StepType.CALL_METHOD

## Concurrency and completion awaiting mode for this step.
@export var exec_mode: ExecMode = ExecMode.SEQUENTIAL

## If true, targets the entering body instead of [member target_path].
@export var target_is_activator: bool = false

## Target [NodePath] relative to the owning [EventSequenceTrigger].
@export var target_path: NodePath = NodePath()

## Method name (for CALL_METHOD) or property name (for SET_PROPERTY).
@export var method_name: StringName = &""

## Signal name awaited on target when [member exec_mode] is WAIT_SIGNAL.
@export var signal_name: StringName = &""

## Required continuous gaze duration in seconds when [member exec_mode] is WAIT_LOOK.
@export var look_time: float = 1.0

## Cosine dot threshold for gaze accuracy when [member exec_mode] is WAIT_LOOK.
@export_range(0.0, 1.0) var look_tolerance: float = 0.95

## Serialized parameter passed to method call or property assignment.
@export var parameter: String = ""

## Duration in seconds for tweened cinematic steps or effect transitions.
@export var duration: float = 1.0

## Distance in meters for [constant StepType.MOVE_TOWARDS] steps.
@export var distance: float = 3.0

## World-space displacement vector for [constant StepType.MOVE_OFFSET] steps.
@export var offset_vector: Vector3 = Vector3(0.0, 3.7, 0.0)

## Target angle in degrees for [constant StepType.CAMERA_TILT] or [constant StepType.CAMERA_FOV].
@export var angle_deg: float = 20.0

## Normalized effect strength for [constant StepType.SCREEN_DRUNK] in range [0.0, 1.0].
@export_range(0.0, 1.0, 0.05) var effect_intensity: float = 1.0

## Sustain hold duration in seconds for [constant StepType.SCREEN_FADE].
@export var fade_hold_duration: float = 0.5

## Fade-out recovery duration in seconds for [constant StepType.SCREEN_FADE].
@export var fade_out_duration: float = 0.8

## Target color overlay for [constant StepType.SCREEN_FADE].
@export var fade_color: Color = Color.BLACK

## Audio resource played when [member step_type] is [constant StepType.PLAY_AUDIO].
@export var audio_stream: AudioStream = null

## Playback start offset in seconds for [constant StepType.PLAY_AUDIO].
@export var audio_start_offset: float = 0.0

## Delay in seconds before this step executes its action.
@export var delay: float = 0.0

## If true, step executes only once per level session.
@export var fire_once: bool = false

## Legacy runtime flag retained for backward compatibility; firing is tracked per trigger instance.
var has_fired: bool = false


## Returns true when [constant StepType.NPC_FOLLOW] enables player following.
func is_follow_enabled() -> bool:
	return parameter.strip_edges().to_lower() != "false"


## Returns concise action summary text for [constant StepType.NPC_FOLLOW].
func get_npc_follow_summary() -> String:
	return "Follow Player" if is_follow_enabled() else "Stop Following"


## Returns true when [member target_path] contains Hammer-style wildcards (* or ?).
func has_wildcard_target() -> bool:
	var raw: String = str(target_path)
	return raw.contains("*") or raw.contains("?")


## Resolves all matching target [Node]s using [param activator] or [member target_path].
func resolve_targets(caller: Node, activator: Node3D) -> Array[Node]:
	var results: Array[Node] = []
	if target_is_activator:
		if is_instance_valid(activator):
			results.append(activator)
		return results
	if not is_instance_valid(caller) or target_path.is_empty():
		return results

	var raw: String = str(target_path)
	if not (raw.contains("*") or raw.contains("?")):
		var single: Node = caller.get_node_or_null(target_path)
		if is_instance_valid(single):
			results.append(single)
		return results

	if raw.contains("/"):
		var slash_idx: int = raw.rfind("/")
		var dir_str: String = raw.substr(0, slash_idx)
		var leaf_pattern: String = raw.substr(slash_idx + 1)
		var base: Node = caller.get_node_or_null(NodePath(dir_str))
		if is_instance_valid(base):
			for child: Node in base.get_children():
				if String(child.name).matchn(leaf_pattern):
					results.append(child)
		return results

	var parent_node: Node = caller.get_parent()
	if is_instance_valid(parent_node):
		for child: Node in parent_node.get_children():
			if String(child.name).matchn(raw):
				results.append(child)

	if results.is_empty() and caller.is_inside_tree():
		var search_root: Node = caller.get_tree().current_scene
		if not is_instance_valid(search_root):
			search_root = caller.owner
		if not is_instance_valid(search_root):
			search_root = parent_node
		_collect_matching_descendants(search_root, raw, results)

	return results


## Resolves primary target [Node] using either [param activator] or [member target_path].
func resolve_target(caller: Node, activator: Node3D) -> Node:
	var targets: Array[Node] = resolve_targets(caller, activator)
	return targets[0] if not targets.is_empty() else null


## Executes method call or property assignment on all resolved target nodes.
func execute(caller: Node, activator: Node3D) -> void:
	var targets: Array[Node] = resolve_targets(caller, activator)
	if targets.is_empty():
		var source_name: String = str(caller.name) if is_instance_valid(caller) else "<unknown>"
		var target_desc: String = "[Activator]" if target_is_activator else str(target_path)
		push_warning(
			(
				"EventStep: Source '%s' could not resolve target '%s' for member '%s'."
				% [source_name, target_desc, method_name]
			)
		)
		return

	if method_name.is_empty():
		return

	var clean_param: String = parameter.strip_edges()
	if clean_param == '""' or clean_param == "''":
		clean_param = ""

	for target: Node in targets:
		if not is_instance_valid(target):
			continue
		match step_type:
			StepType.CALL_METHOD:
				_execute_method(caller, target, clean_param)
			StepType.SET_PROPERTY:
				_execute_property(caller, target, clean_param)


## Recursively collects descendants of [param root] whose name matches [param pattern].
func _collect_matching_descendants(root: Node, pattern: String, out: Array[Node]) -> void:
	if not is_instance_valid(root):
		return
	for child: Node in root.get_children():
		if String(child.name).matchn(pattern):
			out.append(child)
		_collect_matching_descendants(child, pattern, out)


## Invokes [member method_name] on [param target] with zero or one resolved argument.
func _execute_method(caller: Node, target: Node, clean_param: String) -> void:
	if not target.has_method(method_name):
		var source_name: String = str(caller.name) if is_instance_valid(caller) else "<unknown>"
		var target_desc: String = "[Activator]" if target_is_activator else str(target_path)
		push_warning(
			(
				"EventStep: Source '%s' target '%s' (path '%s') is missing method '%s'."
				% [source_name, target.name, target_desc, method_name]
			)
		)
		return

	print("EventStep: Calling ", method_name, " on ", target.name)
	var arg_count: int = 0
	for m: Dictionary in target.get_method_list():
		var raw_name: Variant = m.get("name")
		if raw_name is String and StringName(str(raw_name)) == method_name:
			var raw_args: Variant = m.get("args")
			if raw_args is Array:
				var args_array: Array = raw_args
				arg_count = args_array.size()
			break

	if clean_param.is_empty() or arg_count == 0:
		target.call(method_name)
	else:
		var resolved_arg: Variant = _resolve_parameter(caller, clean_param)
		target.call(method_name, resolved_arg)


## Assigns [member method_name] property on [param target] to resolved [param clean_param].
func _execute_property(caller: Node, target: Node, clean_param: String) -> void:
	if not _target_has_property(target, method_name):
		var source_name: String = str(caller.name) if is_instance_valid(caller) else "<unknown>"
		var target_desc: String = "[Activator]" if target_is_activator else str(target_path)
		push_warning(
			(
				"EventStep: Source '%s' target '%s' (path '%s') is missing property '%s'."
				% [source_name, target.name, target_desc, method_name]
			)
		)
		return

	var resolved_val: Variant = _resolve_parameter(caller, clean_param)
	print("EventStep: Setting ", method_name, " = ", resolved_val, " on ", target.name)
	target.set(method_name, resolved_val)


## Returns true if [param target] declares a property matching [param prop_name].
static func _target_has_property(target: Node, prop_name: StringName) -> bool:
	if not is_instance_valid(target) or prop_name.is_empty():
		return false
	for p: Dictionary in target.get_property_list():
		var raw_name: Variant = p.get("name")
		if raw_name is String and StringName(str(raw_name)) == prop_name:
			return true
	return false


## Converts raw parameter string into [bool], [int], [float], [Node], or [String].
func _resolve_parameter(caller: Node, raw_param: String) -> Variant:
	var lower: String = raw_param.to_lower()
	if lower == "true":
		return true
	if lower == "false":
		return false
	if raw_param.is_valid_int():
		return raw_param.to_int()
	if raw_param.is_valid_float():
		return raw_param.to_float()

	if is_instance_valid(caller) and not raw_param.is_empty():
		var node_lookup: Node = caller.get_node_or_null(NodePath(raw_param))
		if not is_instance_valid(node_lookup) and caller.is_inside_tree():
			node_lookup = caller.get_tree().get_root().find_child(raw_param, true, false)
		if is_instance_valid(node_lookup):
			return node_lookup

	return raw_param
