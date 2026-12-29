## Dynamically registers optional gitignored addons as root singletons when present.
class_name OptionalAddonBootstrapper
extends Node

## Candidate resource paths checked in order when mounting the optional HumanizerAPI singleton.
const HUMANIZER_API_PATHS: PackedStringArray = [
	"res://addons/humanizer/scenes/humanizer_api.tscn",
]

## Candidate resource paths checked in order when mounting the debug/editor-only ARKitSingleton.
const ARKIT_SINGLETON_PATHS: PackedStringArray = [
	"res://addons/godot_arkit/arkit_autoload.gd",
]

## Candidate resource paths checked in order when mounting the debug/editor-only
## GodotAntigravityRuntime bridge.
const GODOT_ANTIGRAVITY_RUNTIME_PATHS: PackedStringArray = [
	"res://addons/godot_antigravity_mcp/runtime/runtime_bridge.gd",
]

## Tracks optional singletons successfully mounted during this session.
var _registered_addons: Dictionary[StringName, Node] = {}


## Scans optional addon paths at startup and registers available singletons under /root.
func _ready() -> void:
	bootstrap_optional_addons()


## Returns true when editor- or debug-only optional addons should be mounted.
static func should_register_debug_addons(
	is_editor_hint: bool = Engine.is_editor_hint(),
	is_debug_build: bool = OS.is_debug_build(),
) -> bool:
	return is_editor_hint or is_debug_build


## Attempts to register all supported optional addons if their files exist on disk.
func bootstrap_optional_addons(
	target_root: Node = null,
	is_editor_hint: bool = Engine.is_editor_hint(),
	is_debug_build: bool = OS.is_debug_build(),
) -> void:
	register_optional_addon(&"HumanizerAPI", HUMANIZER_API_PATHS, target_root)
	if should_register_debug_addons(is_editor_hint, is_debug_build):
		register_optional_addon(&"ARKitSingleton", ARKIT_SINGLETON_PATHS, target_root)
		register_optional_addon(
			&"GodotAntigravityRuntime",
			GODOT_ANTIGRAVITY_RUNTIME_PATHS,
			target_root,
		)


## Registers [param singleton_name] under [param target_root] from the first existing path.
func register_optional_addon(
	singleton_name: StringName,
	candidate_paths: PackedStringArray,
	target_root: Node = null,
) -> Node:
	var root_node: Node = target_root
	if not is_instance_valid(root_node):
		var tree: SceneTree = get_tree()
		if is_instance_valid(tree):
			root_node = tree.root
	if not is_instance_valid(root_node):
		return null

	var node_path: NodePath = NodePath(String(singleton_name))
	if root_node.has_node(node_path):
		var existing: Node = root_node.get_node(node_path)
		_registered_addons[singleton_name] = existing
		return existing

	var resolved_path: String = _find_existing_path(candidate_paths)
	if resolved_path.is_empty():
		return null

	var instance: Node = _instantiate_resource(resolved_path)
	if not is_instance_valid(instance):
		push_warning(
			(
				"OptionalAddonBootstrap: Failed to instantiate %s from %s."
				% [String(singleton_name), resolved_path]
			)
		)
		return null

	instance.name = singleton_name
	root_node.add_child.call_deferred(instance)
	_registered_addons[singleton_name] = instance
	print(
		(
			"OptionalAddonBootstrap: Registered optional addon %s from %s."
			% [String(singleton_name), resolved_path]
		)
	)
	return instance


## Returns true if [param singleton_name] was registered by this bootstrapper.
func is_addon_registered(singleton_name: StringName) -> bool:
	var raw_node: Variant = _registered_addons.get(singleton_name, null)
	return raw_node is Node and is_instance_valid(raw_node as Node)


## Returns the first existing resource path from [param candidate_paths], or empty string.
static func _find_existing_path(candidate_paths: PackedStringArray) -> String:
	for path: String in candidate_paths:
		if FileAccess.file_exists(path):
			return path
	return ""


## Instantiates a [PackedScene] or [Script] resource into a [Node] instance.
static func _instantiate_resource(resource_path: String) -> Node:
	var loaded: Resource = load(resource_path)
	if loaded is PackedScene:
		return (loaded as PackedScene).instantiate()
	if loaded is Script:
		var script_res: Script = loaded as Script
		if script_res.can_instantiate():
			var raw_obj: Variant = script_res.call(&"new")
			if raw_obj is Node:
				return raw_obj as Node
	return null
