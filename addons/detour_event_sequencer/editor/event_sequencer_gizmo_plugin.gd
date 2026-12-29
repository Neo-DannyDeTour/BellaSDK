## Editor 3D gizmo drawing directional arrows from [EventSequenceTrigger] to target nodes.
@tool
class_name EventSequencerGizmoPlugin
extends EditorNode3DGizmoPlugin

## Material key for action step target lines (Amber).
const MAT_STEP: String = "step_line"
## Material key for gate condition target lines (Cyan).
const MAT_COND: String = "cond_line"
## Material key for node parameter argument lines (Magenta).
const MAT_PARAM: String = "param_line"
## Material key for signal source input lines (Green).
const MAT_SOURCE: String = "source_line"
## Material key for broken or unresolved link markers and lines (Red).
const MAT_BROKEN: String = "broken_line"
## Material key for incoming connection arrows on a selected target node (Teal).
const MAT_INCOMING: String = "incoming_line"
## Length of 3D arrowhead fins in meters.
const ARROW_SIZE: float = 0.35
## Half-width spread of 3D arrowhead fins in meters.
const ARROW_SPREAD: float = 0.14
## Half-size of the 3D red warning cross marker in meters.
const BROKEN_MARKER_SIZE: float = 0.32

## Currently selected target node displaying incoming connection arrows.
var _selected_target: Node3D = null
## Cached incoming source nodes pointing to [member _selected_target].
var _incoming_sources: Array[Node3D] = []


## Registers unshaded line materials for step, condition, parameter, source, broken, and incoming links.
func _init() -> void:
	create_material(MAT_STEP, Color(1.0, 0.75, 0.15, 0.95), false, true)
	create_material(MAT_COND, Color(0.2, 0.85, 1.0, 0.95), false, true)
	create_material(MAT_PARAM, Color(0.95, 0.3, 0.9, 0.95), false, true)
	create_material(MAT_SOURCE, Color(0.25, 0.95, 0.45, 0.95), false, true)
	create_material(MAT_BROKEN, Color(1.0, 0.18, 0.18, 1.0), false, true)
	create_material(MAT_INCOMING, Color(0.2, 0.95, 0.85, 0.95), false, true)


## Updates the selected target node and its cached incoming source nodes on selection/edit changes.
func set_selected_target_links(target: Node3D, sources: Array[Node3D]) -> void:
	var prev_target: Node3D = _selected_target
	_selected_target = target
	_incoming_sources = sources.duplicate()
	if is_instance_valid(prev_target) and prev_target != _selected_target:
		prev_target.update_gizmos()
	if is_instance_valid(_selected_target):
		_selected_target.update_gizmos()


## Returns true for any [Node3D] so triggers draw outgoing links and selected targets draw incoming links.
func _has_gizmo(for_node_3d: Node3D) -> bool:
	return for_node_3d is Node3D


## Returns the display name of this gizmo in the Godot Editor 3D View menu.
func _get_gizmo_name() -> String:
	return "EventSequenceTriggerLinks"


## Rebuilds 3D connection lines, broken-link markers, and incoming arrows for [param gizmo].
func _redraw(gizmo: EditorNode3DGizmo) -> void:
	gizmo.clear()

	var node_3d: Node3D = gizmo.get_node_3d()
	if not is_instance_valid(node_3d) or not node_3d.is_inside_tree():
		return

	var inv_xform: Transform3D = node_3d.global_transform.affine_inverse()

	if node_3d is EventSequenceTrigger:
		_redraw_trigger(gizmo, node_3d as EventSequenceTrigger, inv_xform)

	if node_3d == _selected_target and not _incoming_sources.is_empty():
		var incoming_lines: PackedVector3Array = PackedVector3Array()
		for src_node: Node3D in _incoming_sources:
			if is_instance_valid(src_node) and src_node.is_inside_tree() and src_node != node_3d:
				var start_local: Vector3 = inv_xform * src_node.global_position
				_append_arrow(incoming_lines, start_local, Vector3.ZERO)
		if not incoming_lines.is_empty():
			gizmo.add_lines(incoming_lines, get_material(MAT_INCOMING, gizmo), false)


## Draws outgoing links and red warning markers for an [EventSequenceTrigger].
func _redraw_trigger(
	gizmo: EditorNode3DGizmo, trigger: EventSequenceTrigger, inv_xform: Transform3D
) -> void:
	var broken_lines: PackedVector3Array = PackedVector3Array()
	var has_broken_link: bool = false

	if trigger.trigger_mode == EventSequenceTrigger.TriggerMode.NODE_SIGNAL:
		if trigger.signal_source_path.is_empty():
			has_broken_link = true
		else:
			var src_node: Node = trigger.get_node_or_null(trigger.signal_source_path)
			if not is_instance_valid(src_node):
				has_broken_link = true
			else:
				var sig_valid: bool = (
					not trigger.trigger_signal_name.is_empty()
					and src_node.has_signal(trigger.trigger_signal_name)
				)
				if not sig_valid:
					has_broken_link = true
				if src_node is Node3D:
					var start_local: Vector3 = inv_xform * (src_node as Node3D).global_position
					if sig_valid:
						var source_lines: PackedVector3Array = PackedVector3Array()
						_append_arrow(source_lines, start_local, Vector3.ZERO)
						if not source_lines.is_empty():
							gizmo.add_lines(source_lines, get_material(MAT_SOURCE, gizmo), false)
					else:
						_append_arrow(broken_lines, start_local, Vector3.ZERO)

	var cond_lines: PackedVector3Array = PackedVector3Array()
	for cond: EventCondition in trigger.conditions:
		if cond == null or cond.cond_type == EventCondition.CondType.VOLUME_HAS_LAYER:
			continue
		if cond.target_is_activator:
			if (
				cond.cond_type == EventCondition.CondType.PROPERTY_COMPARE
				and cond.property_name.is_empty()
			):
				has_broken_link = true
			continue
		if cond.target_path.is_empty():
			has_broken_link = true
			continue
		var target_node: Node = trigger.get_node_or_null(cond.target_path)
		if not is_instance_valid(target_node):
			has_broken_link = true
			continue
		var cond_valid: bool = true
		if cond.cond_type == EventCondition.CondType.PROPERTY_COMPARE:
			cond_valid = (
				not cond.property_name.is_empty()
				and EventStep._target_has_property(target_node, cond.property_name)
			)
		if not cond_valid:
			has_broken_link = true
		if target_node is Node3D:
			var end_local: Vector3 = inv_xform * (target_node as Node3D).global_position
			if cond_valid:
				_append_arrow(cond_lines, Vector3.ZERO, end_local)
			else:
				_append_arrow(broken_lines, Vector3.ZERO, end_local)

	if not cond_lines.is_empty():
		gizmo.add_lines(cond_lines, get_material(MAT_COND, gizmo), false)

	var step_lines: PackedVector3Array = PackedVector3Array()
	var param_lines: PackedVector3Array = PackedVector3Array()

	for step: EventStep in trigger.steps:
		if step == null:
			continue
		var step_requires_target: bool = _step_requires_target(step)
		if (
			not step.target_is_activator
			and (step_requires_target or not step.target_path.is_empty())
		):
			if step.target_path.is_empty():
				has_broken_link = true
			else:
				var resolved_list: Array[Node] = step.resolve_targets(trigger, null)
				if resolved_list.is_empty():
					has_broken_link = true
				else:
					var member_ok: bool = _step_member_valid(step, resolved_list)
					if not member_ok:
						has_broken_link = true
					for resolved: Node in resolved_list:
						var step_target: Node3D = resolved as Node3D
						if is_instance_valid(step_target):
							var end_local: Vector3 = inv_xform * step_target.global_position
							if member_ok:
								_append_arrow(step_lines, Vector3.ZERO, end_local)
							else:
								_append_arrow(broken_lines, Vector3.ZERO, end_local)

		var clean_param: String = step.parameter.strip_edges()
		if not clean_param.is_empty() and clean_param.contains("/"):
			var param_node: Node = trigger.get_node_or_null(NodePath(clean_param))
			if is_instance_valid(param_node):
				if param_node is Node3D:
					var end_local: Vector3 = inv_xform * (param_node as Node3D).global_position
					_append_arrow(param_lines, Vector3.ZERO, end_local)
			else:
				has_broken_link = true

	if not step_lines.is_empty():
		gizmo.add_lines(step_lines, get_material(MAT_STEP, gizmo), false)
	if not param_lines.is_empty():
		gizmo.add_lines(param_lines, get_material(MAT_PARAM, gizmo), false)
	if has_broken_link:
		_append_broken_marker(broken_lines, Vector3(0.0, 0.85, 0.0))
	if not broken_lines.is_empty():
		gizmo.add_lines(broken_lines, get_material(MAT_BROKEN, gizmo), false)


## Returns true if [param step] requires a resolved target node to execute.
static func _step_requires_target(step: EventStep) -> bool:
	return (
		step.step_type
		in [
			EventStep.StepType.CALL_METHOD,
			EventStep.StepType.SET_PROPERTY,
			EventStep.StepType.LOOK_AT,
			EventStep.StepType.MOVE_TOWARDS,
			EventStep.StepType.MOVE_OFFSET,
			EventStep.StepType.NPC_FOLLOW,
		]
	)


## Returns true if [param step]'s method, property, and awaited signal exist on [param targets].
static func _step_member_valid(step: EventStep, targets: Array[Node]) -> bool:
	if targets.is_empty():
		return false
	if step.step_type == EventStep.StepType.CALL_METHOD:
		if step.method_name.is_empty():
			return false
		for t: Node in targets:
			if is_instance_valid(t) and not t.has_method(step.method_name):
				return false
	elif step.step_type == EventStep.StepType.SET_PROPERTY:
		if step.method_name.is_empty():
			return false
		for t: Node in targets:
			if is_instance_valid(t) and not EventStep._target_has_property(t, step.method_name):
				return false
	if step.exec_mode == EventStep.ExecMode.WAIT_SIGNAL:
		if step.signal_name.is_empty() or not targets[0].has_signal(step.signal_name):
			return false
	return true


## Appends a 3D red warning cross + vertical stem marker at [param center].
func _append_broken_marker(lines: PackedVector3Array, center: Vector3) -> void:
	var s: float = BROKEN_MARKER_SIZE
	# Vertical stem from trigger origin to warning cross
	lines.append(Vector3.ZERO)
	lines.append(center)
	# 3D cross (X in XY and ZY planes)
	lines.append(center + Vector3(-s, -s, 0.0))
	lines.append(center + Vector3(s, s, 0.0))
	lines.append(center + Vector3(-s, s, 0.0))
	lines.append(center + Vector3(s, -s, 0.0))
	lines.append(center + Vector3(0.0, -s, -s))
	lines.append(center + Vector3(0.0, s, s))
	lines.append(center + Vector3(0.0, s, -s))
	lines.append(center + Vector3(0.0, -s, s))


## Appends a line segment and a 4-fin 3D arrowhead from [param from_pos] to [param to_pos].
func _append_arrow(lines: PackedVector3Array, from_pos: Vector3, to_pos: Vector3) -> void:
	var diff: Vector3 = to_pos - from_pos
	var dist_sq: float = diff.length_squared()
	if dist_sq < 0.001:
		return

	lines.append(from_pos)
	lines.append(to_pos)

	var dir: Vector3 = diff / sqrt(dist_sq)
	var up_ref: Vector3 = Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
	var side: Vector3 = dir.cross(up_ref).normalized()
	var ortho_up: Vector3 = side.cross(dir).normalized()
	var base_pt: Vector3 = to_pos - (dir * ARROW_SIZE)

	lines.append(to_pos)
	lines.append(base_pt + side * ARROW_SPREAD)
	lines.append(to_pos)
	lines.append(base_pt - side * ARROW_SPREAD)
	lines.append(to_pos)
	lines.append(base_pt + ortho_up * ARROW_SPREAD)
	lines.append(to_pos)
	lines.append(base_pt - ortho_up * ARROW_SPREAD)
