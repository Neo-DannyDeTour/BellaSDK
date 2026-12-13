## Drops onto the main menu to trigger [LoadingScreen] transitions to a testbed.
class_name DevTestbedLoader
extends Node

## Fallback path to the loading screen scene resource.
const DEFAULT_LOADING_SCREEN_PATH: String = "res://ui/loading_screen_anim.tscn"

## Preloaded fallback [LoadingScreen] scene resource.
const DEFAULT_LOADING_SCREEN_SCENE: PackedScene = preload(DEFAULT_LOADING_SCREEN_PATH)

## Scene template for the [LoadingScreen] interface.
@export var loading_screen_scene: PackedScene

## Scene file path of the testbed level to load.
@export_file("*.tscn", "*.scn") var testbed_path: String = "res://levels/testbed.tscn"

## If true, automatically loads the testbed when running in debug mode.
@export var auto_launch_in_debug: bool = true

## If true, skips [LoadingScreen] and jumps directly into [member testbed_path].
@export var bypass_loading_screen: bool = true

## Keyboard shortcut used to trigger the testbed load manually.
@export var quick_load_key: Key = KEY_F1


## Evaluates debug mode or main-scene launch and schedules auto-launch if configured.
func _ready() -> void:
	var tree: SceneTree = get_tree()
	var is_main_scene: bool = is_instance_valid(tree) and tree.current_scene == self
	if not OS.is_debug_build() and not is_main_scene:
		return

	if (
		(OS.is_debug_build() and auto_launch_in_debug)
		or (not OS.is_debug_build() and is_main_scene)
	):
		print("DevTestbedLoader: Auto-launching testbed.")
		launch_testbed.call_deferred()


## Listens for [member quick_load_key] to start transition.
func _unhandled_input(event: InputEvent) -> void:
	var tree: SceneTree = get_tree()
	var is_main_scene: bool = is_instance_valid(tree) and tree.current_scene == self
	if not OS.is_debug_build() and not is_main_scene:
		return

	if event is InputEventKey:
		var key_event: InputEventKey = event as InputEventKey
		if key_event.pressed and not key_event.echo and key_event.keycode == quick_load_key:
			print("DevTestbedLoader: Quick load shortcut triggered.")
			launch_testbed()


## Spawns [LoadingScreen] or loads [member testbed_path] directly when bypassed.
func launch_testbed() -> void:
	if not is_inside_tree() or is_queued_for_deletion():
		return

	if testbed_path.is_empty():
		push_error("DevTestbedLoader: No testbed_path configured!")
		return

	if bypass_loading_screen:
		print("DevTestbedLoader: Bypassing LoadingScreen, loading testbed directly.")
		GraphicsManager.set_diorama_mode(false)
		var err: Error = get_tree().change_scene_to_file(testbed_path)
		if err != OK:
			push_error("DevTestbedLoader: Failed to change scene to ", testbed_path)
			return
		GraphicsManager.call_deferred(&"commit_gameplay_pipeline")
		return

	print("DevTestbedLoader: Launching testbed via LoadingScreen.")
	if LoadingScreen.is_transition_active:
		push_warning("DevTestbedLoader: Transition already active.")
		return

	var target_scene: PackedScene = loading_screen_scene
	if not is_instance_valid(target_scene):
		target_scene = DEFAULT_LOADING_SCREEN_SCENE

	if not is_instance_valid(target_scene):
		push_error("DevTestbedLoader: No loading_screen_scene assigned or found at default path!")
		return

	var raw_instance: Node = target_scene.instantiate()
	var loader_instance: LoadingScreen = raw_instance as LoadingScreen
	if not is_instance_valid(loader_instance):
		if is_instance_valid(raw_instance):
			raw_instance.queue_free()
		push_error("DevTestbedLoader: Failed to cast instantiated scene to LoadingScreen!")
		return

	loader_instance.level_scene_path = testbed_path
	get_tree().root.add_child(loader_instance)
