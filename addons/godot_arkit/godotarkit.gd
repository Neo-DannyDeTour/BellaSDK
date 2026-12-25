@tool
## Editor plugin registering the GodotARKit bottom panel and editor-only ARKit singleton.
extends EditorPlugin

## Singleton node name mounted under the editor root while the plugin is active.
const ARKIT_AUTOLOAD_NAME: String = "ARKitSingleton"
## Resource path to the ARKit autoload script.
const ARKIT_AUTOLOAD_PATH: String = "res://addons/godot_arkit/arkit_autoload.gd"
## Preloaded bottom-panel scene for managing the ARKit UDP server and facial recording.
const ARKIT_MENU_SCENE: PackedScene = preload("res://addons/godot_arkit/arkit_menu.tscn")

## Instantiated bottom-panel control managed across plugin enter and exit lifecycle.
var control: Control = null
## Editor-only ARKitSingleton node attached to the editor tree without mutating project.godot.
var _editor_singleton: Node = null


## Mounts the editor-only singleton and attaches the GodotARKit bottom panel on editor startup.
func _enter_tree() -> void:
	_setup_editor_singleton()
	_setup_ui()


## Removes and frees the GodotARKit bottom panel and editor singleton on tree exit.
func _exit_tree() -> void:
	_teardown_ui()
	_teardown_editor_singleton()


## Initializes the editor-only singleton and bottom panel UI without editing project.godot.
func _enable_plugin() -> void:
	_setup_editor_singleton()
	_setup_ui()


## Removes the bottom panel UI, tears down the editor singleton, and cleans any legacy autoload.
func _disable_plugin() -> void:
	_teardown_ui()
	_teardown_editor_singleton()
	if ProjectSettings.has_setting("autoload/" + ARKIT_AUTOLOAD_NAME):
		remove_autoload_singleton(ARKIT_AUTOLOAD_NAME)


## Mounts an editor-only [code]ARKitSingleton[/code] on the editor root without mutating settings.
func _setup_editor_singleton() -> void:
	if is_instance_valid(_editor_singleton):
		return
	var tree: SceneTree = get_tree()
	if not is_instance_valid(tree) or not is_instance_valid(tree.root):
		return
	if tree.root.has_node(NodePath(ARKIT_AUTOLOAD_NAME)):
		return
	var loaded: Resource = load(ARKIT_AUTOLOAD_PATH)
	if not (loaded is Script):
		return
	var script_res: Script = loaded as Script
	if not script_res.can_instantiate():
		return
	var raw_node: Variant = script_res.call(&"new")
	if not (raw_node is Node):
		return
	_editor_singleton = raw_node as Node
	_editor_singleton.name = ARKIT_AUTOLOAD_NAME
	tree.root.add_child(_editor_singleton)


## Frees the editor-only [code]ARKitSingleton[/code] node if it was created by this plugin.
func _teardown_editor_singleton() -> void:
	if is_instance_valid(_editor_singleton):
		_editor_singleton.queue_free()
		_editor_singleton = null


## Instantiates [constant ARKIT_MENU_SCENE] and adds it to the editor bottom panel if not present.
func _setup_ui() -> void:
	if is_instance_valid(control):
		return
	var instance: Node = ARKIT_MENU_SCENE.instantiate()
	if instance is Control:
		control = instance as Control
		add_control_to_bottom_panel(control, "GodotARKit")


## Removes [member control] from the editor bottom panel and frees it safely.
func _teardown_ui() -> void:
	if is_instance_valid(control):
		remove_control_from_bottom_panel(control)
		control.queue_free()
		control = null
