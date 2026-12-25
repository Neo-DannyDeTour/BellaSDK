## Central service locator caching global autoload references for zero-allocation access.
class_name SystemLocator
extends Node

## Cached reference to global Text-To-Speech manager node.
static var _tts_manager: Node = null

## Cached reference to global keycard inventory manager node.
static var _keycard_system: Node = null

## Cached reference to global graphics settings and benchmark manager node.
static var _graphics_manager: Node = null

## Generic registry storing dynamic service references by [StringName].
static var _services: Dictionary[StringName, Node] = {}

## Optional root window override used to isolate tests from engine autoloads.
static var root_override: Window = null


## Initializes the service locator, pre-caches root singletons, and binds scene reset.
func _ready() -> void:
	print("SystemLocator: Initializing service locator singleton.")
	resolve_all_systems()
	var tree: SceneTree = get_tree()
	if is_instance_valid(tree):
		Utilities.safe_connect(tree.scene_changed, _on_scene_changed)


## Disconnects global [SceneTree] signals when exiting the tree.
func _exit_tree() -> void:
	var tree: SceneTree = get_tree()
	if is_instance_valid(tree) and tree.scene_changed.is_connected(_on_scene_changed):
		tree.scene_changed.disconnect(_on_scene_changed)


## Clears stale dynamic scene references from [member _services] on scene transition.
func _on_scene_changed() -> void:
	prune_stale_services()


## Removes non-autoload or invalid entries from [member _services], preserving root autoloads.
static func prune_stale_services() -> void:
	var root: Window = _get_root_window()
	var keys_to_remove: Array[StringName] = []
	for service_name: StringName in _services.keys():
		var raw_service: Variant = _services.get(service_name, null)
		var service: Node = (
			raw_service as Node if is_instance_valid(raw_service) and raw_service is Node else null
		)
		var is_valid_autoload: bool = (
			is_instance_valid(service)
			and not service.is_queued_for_deletion()
			and is_instance_valid(root)
			and service.get_parent() == root
			and ProjectSettings.has_setting("autoload/" + str(service.name))
		)
		if not is_valid_autoload:
			keys_to_remove.append(service_name)
	for key: StringName in keys_to_remove:
		_services.erase(key)


## Pre-caches known engine singletons from scene tree root.
static func resolve_all_systems() -> void:
	print("SystemLocator: Pre-caching core root singletons.")
	get_tts_manager()
	get_keycard_system()
	get_graphics_manager()


## Registers a custom service [param service_instance] under [param service_name].
static func register_service(service_name: StringName, service_instance: Node) -> void:
	print("SystemLocator: Registering service -> ", service_name)
	_services[service_name] = service_instance


## Returns the registered service [Node] mapped to [param service_name].
static func get_service(service_name: StringName) -> Node:
	var raw_service: Variant = _services.get(service_name, null)
	var service: Node = (
		raw_service as Node if is_instance_valid(raw_service) and raw_service is Node else null
	)
	if not is_instance_valid(service):
		var root: Window = _get_root_window()
		if is_instance_valid(root) and root.has_node(NodePath(service_name)):
			service = root.get_node(NodePath(service_name))
			_services[service_name] = service
	return service


## Returns the cached [TTSManager] node or null if unavailable.
static func get_tts_manager() -> Node:
	if is_instance_valid(_tts_manager):
		return _tts_manager
	print("SystemLocator: Resolving TTSManager instance.")
	var root: Window = _get_root_window()
	if is_instance_valid(root) and root.has_node("TTSManager"):
		_tts_manager = root.get_node("TTSManager")
	return _tts_manager


## Returns the cached [KeycardSystem] node or null if unavailable.
static func get_keycard_system() -> Node:
	if is_instance_valid(_keycard_system):
		return _keycard_system
	print("SystemLocator: Resolving KeycardSystem instance.")
	var root: Window = _get_root_window()
	if is_instance_valid(root) and root.has_node("KeycardSystem"):
		_keycard_system = root.get_node("KeycardSystem")
	return _keycard_system


## Returns the cached [GraphicsManager] node or null if unavailable.
static func get_graphics_manager() -> Node:
	if is_instance_valid(_graphics_manager):
		return _graphics_manager
	print("SystemLocator: Resolving GraphicsManager instance.")
	var root: Window = _get_root_window()
	if is_instance_valid(root) and root.has_node("GraphicsManager"):
		_graphics_manager = root.get_node("GraphicsManager")
	return _graphics_manager


## Clears all cached singleton and dynamic service references.
static func clear_cache() -> void:
	print("SystemLocator: Clearing all cached system references.")
	_tts_manager = null
	_keycard_system = null
	_graphics_manager = null
	_services.clear()
	root_override = null


## Helper resolving root [Window] safely across static scopes.
static func _get_root_window() -> Window:
	if is_instance_valid(root_override):
		return root_override
	var main_loop: MainLoop = Engine.get_main_loop()
	if main_loop is SceneTree:
		return (main_loop as SceneTree).root
	return null
