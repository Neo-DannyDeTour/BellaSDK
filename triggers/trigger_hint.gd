@tool
## Physics trigger displaying key-binding hints and notifying [TTSManager].
class_name HintTrigger
extends BaseTriggerArea3D

## Predefined action types mapped to dynamic input hints.
enum HintType { CUSTOM, INTERACT, JUMP, CROUCH, SPRINT, FLASHLIGHT, ZOOM, MOVE_HEAVY }

@export_category("Hint Settings")
## Select predefined message from dropdown or choose CUSTOM.
@export var hint_type: HintType = HintType.INTERACT

## Text displayed when [member hint_type] is CUSTOM. Use [interact].
@export_multiline var custom_message: String = ""

## Duration in seconds that hint remains visible on screen.
@export var duration: float = 3.0

## Broadcasts formatted hint message to screen UI via Events.
@export var show_on_screen: bool = true


## Initializes default trigger text label for editor visualizer.
func _ready() -> void:
	if trigger_text == "TRIGGER":
		trigger_text = "HINT"
	if trigger_color == Color(0.9, 0.5, 0.1, 0.25):
		trigger_color = Color(0.2, 0.6, 1.0, 0.25)
	if outline_color == Color(1.0, 0.8, 0.3, 0.9):
		outline_color = Color(0.4, 0.8, 1.0, 0.9)
	super._ready()


## Evaluates player entry, formats template tokens, and fires hints.
func _on_player_entered(player_node: Node3D) -> void:
	var raw_message: String = _get_raw_message()
	var formatted_message: String = _format_message_with_keys(raw_message)

	print(
		"HintTrigger: Activated by ",
		player_node.name,
		" | Emitting: '",
		formatted_message,
		"' | Screen: ",
		show_on_screen
	)

	if show_on_screen and is_instance_valid(Events):
		Events.hint_requested.emit(formatted_message, duration)

	_dispatch_tts(formatted_message)


## Dispatches speech synthesis requests safely to [TTSManager].
func _dispatch_tts(message: String) -> void:
	print("HintTrigger: Forwarding message to TTSManager autoload.")
	if not has_node("/root/TTSManager"):
		return

	var tts_node: Node = get_node("/root/TTSManager")
	if is_instance_valid(tts_node) and tts_node.has_method(&"speak"):
		tts_node.call(&"speak", message, self)


## Resolves template prompt text matching assigned [member hint_type].
func _get_raw_message() -> String:
	match hint_type:
		HintType.INTERACT:
			return tr("Press [interact] to interact.")
		HintType.JUMP:
			return tr("Press [jump] to jump.")
		HintType.CROUCH:
			return tr("Press [crouch] to crouch.")
		HintType.SPRINT:
			return tr("Press [sprint] to sprint.")
		HintType.FLASHLIGHT:
			return tr("Press [flashlight] to toggle flashlight.")
		HintType.ZOOM:
			return tr("Press [zoom] to zoom in.")
		HintType.MOVE_HEAVY:
			return tr("Press [interact] to move heavy objects.")
		HintType.CUSTOM:
			return tr(custom_message)
		_:
			return ""


## Replaces bracket action tokens with key strings from [InputMap].
func _format_message_with_keys(text: String) -> String:
	print("HintTrigger: Formatting action tokens with InputMap keys.")
	var final_text: String = text
	var actions: Array[String] = [
		"forward",
		"backward",
		"left",
		"right",
		"jump",
		"crouch",
		"sprint",
		"interact",
		"flashlight",
		"zoom"
	]

	var input_helper: Node = get_node_or_null("/root/InputHelper") if is_inside_tree() else null
	for action: String in actions:
		var bracket_action: String = "[" + action + "]"
		if final_text.contains(bracket_action):
			var fallback_label: String = tr("Unassigned")
			var key_name: String = fallback_label
			if is_instance_valid(input_helper) and input_helper.has_method(&"get_action_key_label"):
				key_name = str(
					input_helper.call(&"get_action_key_label", StringName(action), fallback_label)
				)
			final_text = final_text.replace(bracket_action, key_name)

	return final_text
