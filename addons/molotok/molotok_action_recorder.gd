@tool
class_name MolotokActionRecorder
extends RefCounted
## Records the last committed Molotok brush action as a replayable delta descriptor.

## Supported replayable brush modeling action categories.
enum ActionType {
	NONE,
	CREATE_BRUSH,
	MOVE_VERTEX,
	MOVE_EDGE,
	EXTRUDE_FACE,
	INSET_FACE,
	SUBDIVIDE_EDGE,
	ARCH_EDGE,
	CLIP_BRUSH,
	WALL_ADD_CUT,
	WALL_EXTRUDE_CUT,
	WALL_ARCH_CUT,
}

var _last_type: ActionType = ActionType.NONE
var _last_label: String = ""
var _last_params: Dictionary = {}


## Records a committed brush action descriptor, replacing any previously stored action.
func record(action_type: ActionType, label: String, params: Dictionary = {}) -> void:
	if action_type == ActionType.NONE:
		clear()
		return
	_last_type = action_type
	_last_label = label
	_last_params = params.duplicate(true)


## Returns true if a replayable action is currently recorded.
func has_last_action() -> bool:
	return _last_type != ActionType.NONE


## Returns the [enum ActionType] of the last recorded action, or [constant ActionType.NONE].
func get_last_action_type() -> ActionType:
	return _last_type


## Returns a deep-duplicated descriptor dictionary for the last action, or empty if none.
func get_last_action() -> Dictionary:
	if not has_last_action():
		return {}
	return {
		"type": _last_type,
		"label": _last_label,
		"params": _last_params.duplicate(true),
	}


## Returns the human-readable label of the last recorded action, or empty string if none.
func get_last_action_label() -> String:
	if not has_last_action():
		return ""
	return _last_label


## Clears the recorded action state.
func clear() -> void:
	_last_type = ActionType.NONE
	_last_label = ""
	_last_params = {}
