## Drops onto the main menu to trigger [LoadingScreen] transitions to a testbed.
class_name DevTestbedLoader
extends Node

## Fallback path to the loading screen scene resource.
const DEFAULT_LOADING_SCREEN_PATH: String = "res://ui/loading_screen_anim.tscn"

## Self-contained CSG starter scene used when the optional full asset pack is absent.
const DEFAULT_FALLBACK_SCENE_PATH: String = "res://levels/sdk_starter.tscn"

## Main menu scene launched when running an exported release build as the main scene.
const DEFAULT_RELEASE_SCENE_PATH: String = "res://ui/main_menu.tscn"

## Local gitignored ledger written by [code]tools/scripts/setup_assets.py --mode stubs[/code].
const STUB_LEDGER_PATH: String = "res://assets/.bellasdk_stub_state.json"

## SHA-256 hex digest of the synthetic [code]DUMMY_WAV[/code] placeholder from setup_assets.py.
const DUMMY_WAV_SHA256: String = "3cdd176f8914da7c3d9d298ea2c4793d4d43bf3ce3e7c6cdf1bbe749a0f2f5c9"

## SHA-256 hex digest of the synthetic [code]DUMMY_GLB[/code] placeholder from setup_assets.py.
const DUMMY_GLB_SHA256: String = "eda47e6f1c7979c42270d417d8c2504dda431eefe221b91862be6c63685660aa"

## Root node declaration emitted by [code]setup_assets.py[/code] for synthetic scene stubs.
const DUMMY_TSCN_MARKER: String = '[node name="DummySubScene" type="Node3D"]'

## Maximum byte size inspected when checking whether a scene file is a synthetic stub.
const DUMMY_TSCN_MAX_BYTES: int = 256

## Sentinel gitignored production assets required for [code]levels/game_test.tscn[/code].
const FULL_ASSET_SENTINEL_PATHS: PackedStringArray = [
	"res://assets/sounds/ConcreteFS_1.wav",
	"res://assets/weapons/wolf_hands.tscn",
	"res://assets/models/chain_link_fence_kit/fence_door_bay_4m.glb",
	"res://npcs/bella/bella_player.tscn",
]

## Command-line flags that opt into testbed auto-launch in debug builds.
const DEBUG_AUTO_LAUNCH_FLAGS: PackedStringArray = [
	"--testbed",
	"--auto-launch-testbed",
]

## Scene template for the [LoadingScreen] interface.
@export var loading_screen_scene: PackedScene

## Scene file path of the testbed level to load when full production assets exist.
@export_file("*.tscn", "*.scn") var testbed_path: String = "res://levels/testbed.tscn"

## Self-contained fallback scene path launched when full production assets are absent.
@export_file("*.tscn", "*.scn") var fallback_scene_path: String = DEFAULT_FALLBACK_SCENE_PATH

## Main menu scene path launched when running as the main scene in exported release builds.
@export_file("*.tscn", "*.scn") var release_scene_path: String = DEFAULT_RELEASE_SCENE_PATH

## If true, automatically loads the testbed when running in debug mode.
@export var auto_launch_in_debug: bool = true

## If true, skips [LoadingScreen] and jumps directly into [member testbed_path].
@export var bypass_loading_screen: bool = true

## Keyboard shortcut used to trigger the testbed load manually.
@export var quick_load_key: Key = KEY_F1

## Guards pending deferred launch callbacks once this loader exits the scene tree.
var _launch_cancelled: bool = false

## Weak reference to a [LoadingScreen] spawned by this loader for threaded-load reporting.
var _active_loading_screen_ref: WeakRef = null


## Returns true when any opt-in debug testbed auto-launch flag is present in CLI arguments.
static func has_debug_auto_launch_flag(
	cmdline_args: PackedStringArray = OS.get_cmdline_args(),
	user_args: PackedStringArray = OS.get_cmdline_user_args(),
) -> bool:
	for flag: String in DEBUG_AUTO_LAUNCH_FLAGS:
		if cmdline_args.has(flag) or user_args.has(flag):
			return true
	return false


## Loads the active stub entries dictionary from [param ledger_path], or returns empty if absent.
static func _load_active_stub_entries(ledger_path: String = STUB_LEDGER_PATH) -> Dictionary:
	if ledger_path.is_empty() or not FileAccess.file_exists(ledger_path):
		return {}
	var ledger_file: FileAccess = FileAccess.open(ledger_path, FileAccess.READ)
	if ledger_file == null:
		return {}
	var parsed: Variant = JSON.parse_string(ledger_file.get_as_text())
	if parsed is Dictionary:
		var parsed_dict: Dictionary = parsed as Dictionary
		var files: Variant = parsed_dict.get("files", {})
		if files is Dictionary:
			return files as Dictionary
	return {}


## Returns true if [param asset_path] is recorded as an unmodified active stub in [param stubs].
static func _is_active_stub_asset(asset_path: String, stubs: Dictionary) -> bool:
	if stubs.is_empty():
		return false
	var rel_path: String = asset_path.trim_prefix("res://")
	var entry: Variant = null
	if stubs.has(rel_path):
		entry = stubs[rel_path]
	elif stubs.has(asset_path):
		entry = stubs[asset_path]
	else:
		return false

	var recorded_sha256: String = ""
	if entry is Dictionary:
		recorded_sha256 = String((entry as Dictionary).get("sha256", "")).to_lower()
	elif entry is String:
		recorded_sha256 = String(entry).to_lower()

	if recorded_sha256.is_empty():
		return true

	var actual_sha256: String = FileAccess.get_sha256(asset_path).to_lower()
	if actual_sha256.is_empty():
		return true
	return actual_sha256 == recorded_sha256


## Returns true if [param asset_path] matches a synthetic dummy stub payload from setup_assets.py.
static func _is_dummy_stub_payload(asset_path: String) -> bool:
	var ext: String = asset_path.get_extension().to_lower()
	if ext == "wav" or ext == "glb":
		var actual_sha256: String = FileAccess.get_sha256(asset_path).to_lower()
		if ext == "wav" and actual_sha256 == DUMMY_WAV_SHA256:
			return true
		if ext == "glb" and actual_sha256 == DUMMY_GLB_SHA256:
			return true
		return false

	if ext == "tscn" or ext == "scn":
		var scene_file: FileAccess = FileAccess.open(asset_path, FileAccess.READ)
		if scene_file == null:
			return false
		var byte_len: int = scene_file.get_length()
		if byte_len <= 0 or byte_len > DUMMY_TSCN_MAX_BYTES:
			return false
		var text: String = scene_file.get_as_text()
		return text.contains(DUMMY_TSCN_MARKER)

	return false


## Returns true when all sentinel production assets from the full archive are installed.
static func has_full_production_assets(
	sentinel_paths: PackedStringArray = FULL_ASSET_SENTINEL_PATHS,
	ledger_path: String = STUB_LEDGER_PATH,
) -> bool:
	var active_stubs: Dictionary = _load_active_stub_entries(ledger_path)
	for asset_path: String in sentinel_paths:
		if not FileAccess.file_exists(asset_path):
			return false
		if _is_active_stub_asset(asset_path, active_stubs):
			return false
		if _is_dummy_stub_payload(asset_path):
			return false
	return true


## Resolves the target level scene path based on whether full production assets are installed.
func resolve_launch_scene_path() -> String:
	if has_full_production_assets() and not testbed_path.is_empty():
		return testbed_path
	return fallback_scene_path


## Resolves the boot target scene for debug runs or exported release builds.
func resolve_boot_scene_path(is_debug_build: bool = OS.is_debug_build()) -> String:
	if not is_debug_build:
		return (
			release_scene_path if not release_scene_path.is_empty() else DEFAULT_RELEASE_SCENE_PATH
		)
	return resolve_launch_scene_path()


## Returns true when this loader is running as the direct current scene of the [SceneTree].
func _is_direct_main_scene() -> bool:
	var tree: SceneTree = get_tree()
	return is_instance_valid(tree) and tree.current_scene == self


## Returns true when auto-launch is permitted (debug builds only, direct launch or opt-in flag).
func should_auto_launch(
	is_debug: bool = OS.is_debug_build(),
	is_direct_launch: bool = _is_direct_main_scene(),
	has_flag: bool = has_debug_auto_launch_flag(),
) -> bool:
	if not is_debug or not auto_launch_in_debug:
		return false
	return is_direct_launch or has_flag


## Evaluates debug mode or main-scene launch and schedules auto-launch if configured.
func _ready() -> void:
	_launch_cancelled = false
	var is_main_scene: bool = _is_direct_main_scene()
	if should_auto_launch(OS.is_debug_build(), is_main_scene, has_debug_auto_launch_flag()):
		print("DevTestbedLoader: Auto-launching testbed.")
		launch_testbed.call_deferred()
	elif not OS.is_debug_build() and is_main_scene:
		print("DevTestbedLoader: Routing release build to main menu.")
		launch_release_menu.call_deferred()


## Cancels any pending deferred launch callbacks when the loader exits the scene tree.
func _exit_tree() -> void:
	_launch_cancelled = true


## Returns any in-flight threaded load paths exposed by a spawned [LoadingScreen].
func get_threaded_load_paths() -> Array[String]:
	if _active_loading_screen_ref == null:
		return []
	var loader_obj: Variant = _active_loading_screen_ref.get_ref()
	if loader_obj is LoadingScreen and is_instance_valid(loader_obj):
		return (loader_obj as LoadingScreen).get_threaded_load_paths()
	return []


## Routes exported release builds directly to [member release_scene_path].
func launch_release_menu() -> void:
	if _launch_cancelled or not is_inside_tree() or is_queued_for_deletion():
		return

	var target_path: String = resolve_boot_scene_path(false)
	if target_path.is_empty():
		push_error("DevTestbedLoader: No release menu scene path configured!")
		return

	_launch_scene_directly(target_path)


## Listens for [member quick_load_key] to start transition in debug builds.
func _unhandled_input(event: InputEvent) -> void:
	if not OS.is_debug_build():
		return

	if event is InputEventKey:
		var key_event: InputEventKey = event as InputEventKey
		if key_event.pressed and not key_event.echo and key_event.keycode == quick_load_key:
			print("DevTestbedLoader: Quick load shortcut triggered.")
			launch_testbed()


## Spawns [LoadingScreen] or loads the resolved scene directly when bypassed or in fallback mode.
func launch_testbed() -> void:
	if _launch_cancelled or not is_inside_tree() or is_queued_for_deletion():
		return

	var use_full_assets: bool = has_full_production_assets()
	var resolved_path: String = resolve_launch_scene_path()
	if resolved_path.is_empty():
		push_error("DevTestbedLoader: No launch scene path configured!")
		return

	if not use_full_assets:
		print(
			"DevTestbedLoader: Full production assets not detected; launching fallback scene: ",
			resolved_path,
		)
		_launch_scene_directly(resolved_path)
		return

	if bypass_loading_screen:
		print("DevTestbedLoader: Bypassing LoadingScreen, loading testbed directly.")
		_launch_scene_directly(resolved_path)
		return

	print("DevTestbedLoader: Launching testbed via LoadingScreen.")
	if LoadingScreen.is_transition_active:
		push_warning("DevTestbedLoader: Transition already active.")
		return

	var target_scene: PackedScene = loading_screen_scene
	if not is_instance_valid(target_scene) and ResourceLoader.exists(DEFAULT_LOADING_SCREEN_PATH):
		target_scene = load(DEFAULT_LOADING_SCREEN_PATH) as PackedScene

	if not is_instance_valid(target_scene):
		push_warning(
			"DevTestbedLoader: LoadingScreen unavailable; falling back to direct scene load."
		)
		_launch_scene_directly(resolved_path)
		return

	var raw_instance: Node = target_scene.instantiate()
	var loader_instance: LoadingScreen = raw_instance as LoadingScreen
	if not is_instance_valid(loader_instance):
		if is_instance_valid(raw_instance):
			raw_instance.queue_free()
		push_error("DevTestbedLoader: Failed to cast instantiated scene to LoadingScreen!")
		return

	loader_instance.level_scene_path = resolved_path
	_active_loading_screen_ref = weakref(loader_instance)
	get_tree().root.add_child(loader_instance)


## Loads [param scene_path] directly via [SceneTree] while notifying [GraphicsManager] if available.
func _launch_scene_directly(scene_path: String) -> void:
	var graphics_mgr: Node = get_node_or_null("/root/GraphicsManager")
	if is_instance_valid(graphics_mgr) and graphics_mgr.has_method(&"set_diorama_mode"):
		graphics_mgr.call(&"set_diorama_mode", false)

	var err: Error = get_tree().change_scene_to_file(scene_path)
	if err != OK:
		push_error("DevTestbedLoader: Failed to change scene to ", scene_path)
		return

	if is_instance_valid(graphics_mgr) and graphics_mgr.has_method(&"commit_gameplay_pipeline"):
		Callable(graphics_mgr, &"commit_gameplay_pipeline").call_deferred()
