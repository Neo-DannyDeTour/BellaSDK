## Dependency-free pickup prompt helper for GlobalSettings reads, InputHelper lookups, and UI state.
class_name PickupPromptHelper
extends RefCounted

# --------------------------------------
# CONSTANTS
# --------------------------------------
## Default interaction key label used when InputHelper is unavailable.
const DEFAULT_INTERACT_KEY: String = "E"

## InputMap action queried for pickup prompts and hardware button icons.
const INTERACT_ACTION: StringName = &"interact"

# --------------------------------------
# PRIVATE VARIABLES
# --------------------------------------
## Owning scene node used to resolve autoload singletons in the scene tree.
var _owner: Node = null

## Cached Events autoload node used to safely disconnect on teardown.
var _events_node: Node = null

## Cached InputHelper autoload node used to safely disconnect device listener on teardown.
var _input_helper_node: Node = null

## Tracks whether the owning interactable prompt is currently focused and displayed.
var _is_focused: bool = false

## Cached override text from the most recent focus call for dynamic device refreshes.
var _last_override_text: String = ""

## Floating 3D label rendering grab instructions.
var _label: Label3D = null

## Sprite display rendering hardware button prompt icon.
var _prompt_icon: Sprite3D = null

## Toggle state governing item text prompt visibility.
var _show_text_prompts: bool = true

## Enables legacy floating 3D prompt nodes instead of relying solely on the unified HUD prompt.
var use_legacy_3d_prompt: bool = false


# --------------------------------------
# STATIC METHODS
# --------------------------------------
## Formats grab prompt text, honoring an optional full-stack override or icon placeholder.
static func format_prompt_text(
	key_name: String, has_icon: bool, override_text: String = ""
) -> String:
	if not override_text.is_empty():
		return override_text
	if has_icon:
		return "Press    to grab"
	return "Press [%s] to grab" % key_name


# --------------------------------------
# PUBLIC METHODS
# --------------------------------------
## Initializes prompt references, hides prompts, reads GlobalSettings, and wires toggle signal.
func setup(owner_node: Node, label_node: Label3D, icon_node: Sprite3D) -> void:
	_owner = owner_node
	_label = label_node
	_prompt_icon = icon_node

	hide_prompts(label_node, icon_node)

	if not is_instance_valid(_owner) or not _owner.is_inside_tree():
		return

	var settings_node: Node = _owner.get_node_or_null("/root/GlobalSettings")
	if is_instance_valid(settings_node) and settings_node.has_method(&"get_setting"):
		var prompt_setting: Variant = settings_node.call(
			&"get_setting", "Gameplay", "show_item_prompts", true
		)
		if prompt_setting is bool:
			_show_text_prompts = prompt_setting

	_events_node = _owner.get_node_or_null("/root/Events")
	if is_instance_valid(_events_node) and _events_node.has_signal(&"item_prompts_toggled"):
		var toggle_sig: Signal = Signal(_events_node, &"item_prompts_toggled")
		if not toggle_sig.is_connected(_on_item_prompts_toggled):
			toggle_sig.connect(_on_item_prompts_toggled)

	_input_helper_node = _owner.get_node_or_null("/root/InputHelper")
	if (
		is_instance_valid(_input_helper_node)
		and _input_helper_node.has_signal(&"active_device_changed")
	):
		var dev_sig: Signal = Signal(_input_helper_node, &"active_device_changed")
		if not dev_sig.is_connected(_on_active_device_changed):
			dev_sig.connect(_on_active_device_changed)


## Disconnects global prompt toggle listener and clears cached node references.
func teardown() -> void:
	var events_node: Node = _events_node
	if not is_instance_valid(events_node) and is_instance_valid(_owner) and _owner.is_inside_tree():
		events_node = _owner.get_node_or_null("/root/Events")

	if is_instance_valid(events_node) and events_node.has_signal(&"item_prompts_toggled"):
		var toggle_sig: Signal = Signal(events_node, &"item_prompts_toggled")
		if toggle_sig.is_connected(_on_item_prompts_toggled):
			toggle_sig.disconnect(_on_item_prompts_toggled)

	var helper_node: Node = _input_helper_node
	if not is_instance_valid(helper_node) and is_instance_valid(_owner) and _owner.is_inside_tree():
		helper_node = _owner.get_node_or_null("/root/InputHelper")

	if is_instance_valid(helper_node) and helper_node.has_signal(&"active_device_changed"):
		var dev_sig: Signal = Signal(helper_node, &"active_device_changed")
		if dev_sig.is_connected(_on_active_device_changed):
			dev_sig.disconnect(_on_active_device_changed)

	_events_node = null
	_input_helper_node = null
	_is_focused = false
	_last_override_text = ""
	_owner = null
	_label = null
	_prompt_icon = null


## Returns whether text item prompts are currently enabled.
func is_text_prompts_enabled() -> bool:
	return _show_text_prompts


## Refreshes prompt text and icon from InputHelper and shows enabled prompt visuals on focus.
func show_focused(label_node: Label3D, icon_node: Sprite3D, override_text: String = "") -> void:
	_is_focused = true
	_last_override_text = override_text
	update_prompt(label_node, icon_node, override_text)

	if not use_legacy_3d_prompt:
		if is_instance_valid(_label):
			_label.hide()
		if is_instance_valid(_prompt_icon):
			_prompt_icon.hide()
		return

	if is_instance_valid(_label) and _show_text_prompts:
		_label.show()
	if (
		override_text.is_empty()
		and is_instance_valid(_prompt_icon)
		and _prompt_icon.texture != null
	):
		_prompt_icon.show()


## Hides prompt label and hardware icon nodes if valid.
func hide_prompts(label_node: Label3D = null, icon_node: Sprite3D = null) -> void:
	_is_focused = false
	var target_label: Label3D = label_node if is_instance_valid(label_node) else _label
	var target_icon: Sprite3D = icon_node if is_instance_valid(icon_node) else _prompt_icon

	if is_instance_valid(target_label):
		target_label.hide()
	if is_instance_valid(target_icon):
		target_icon.hide()


## Queries InputHelper for interact binding/icon and updates label text and icon placement.
func update_prompt(label_node: Label3D, icon_node: Sprite3D, override_text: String = "") -> void:
	_label = label_node
	_prompt_icon = icon_node

	var key_name: String = DEFAULT_INTERACT_KEY
	var icon_tex: Texture2D = null

	var input_helper_node: Node = null
	if is_instance_valid(_owner) and _owner.is_inside_tree():
		input_helper_node = _owner.get_node_or_null("/root/InputHelper")

	if is_instance_valid(input_helper_node):
		if input_helper_node.has_method(&"get_action_key_label"):
			var raw_key: Variant = input_helper_node.call(&"get_action_key_label", INTERACT_ACTION)
			if raw_key is String:
				var parsed_key: String = raw_key
				if not parsed_key.is_empty():
					key_name = parsed_key

		var primary_ev: InputEvent = null
		if input_helper_node.has_method(&"get_primary_action_event"):
			var raw_ev: Variant = input_helper_node.call(
				&"get_primary_action_event", INTERACT_ACTION
			)
			if raw_ev is InputEvent:
				primary_ev = raw_ev as InputEvent
		if primary_ev == null:
			var events: Array[InputEvent] = InputMap.action_get_events(INTERACT_ACTION)
			if not events.is_empty():
				primary_ev = events[0]
		if primary_ev != null and input_helper_node.has_method(&"get_event_icon"):
			var icon_val: Variant = input_helper_node.call(&"get_event_icon", primary_ev)
			if icon_val is Texture2D:
				icon_tex = icon_val

	if is_instance_valid(_prompt_icon):
		_prompt_icon.texture = icon_tex
		_prompt_icon.visible = (icon_tex != null)

	if is_instance_valid(_label):
		var has_icon: bool = icon_tex != null and is_instance_valid(_prompt_icon)
		_label.text = format_prompt_text(key_name, has_icon, override_text)
		if not override_text.is_empty():
			if is_instance_valid(_prompt_icon):
				_prompt_icon.hide()
		elif has_icon:
			_prompt_icon.position.x = 0.0
			_prompt_icon.position.y = _label.position.y
		_label.position.x = 0.0


# --------------------------------------
# PRIVATE METHODS
# --------------------------------------
## Updates prompt visibility when menu setting is modified.
func _on_item_prompts_toggled(enabled: bool) -> void:
	_show_text_prompts = enabled
	if not _show_text_prompts and is_instance_valid(_label):
		_label.hide()


## Refreshes focused pickup prompt text and icon when the active input device switches.
func _on_active_device_changed(_device_type: int, _joypad_id: int) -> void:
	if _is_focused:
		show_focused(_label, _prompt_icon, _last_override_text)
