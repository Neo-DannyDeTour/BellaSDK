## Headless smoke test executed by the exported Linux binary to verify shipped runtime health.
extends SceneTree

## Exit code returned when any exported build verification check fails.
const EXIT_FAILURE: int = 1

## Core runtime GDScripts that must load and compile cleanly inside BellaSDK.pck.
const CORE_RUNTIME_SCRIPTS: PackedStringArray = [
	"res://player/player.gd",
	"res://scenes/ghost_girl_face_preview.gd",
	"res://triggers/event_sequence_trigger.gd",
	"res://triggers/event_step.gd",
	"res://triggers/event_condition.gd",
	"res://ui/dev_hologram_tool.gd",
	"res://scenes/dev_cylinder.gd",
]

## Self-contained core scenes that must load and instantiate cleanly without excluded paths.
const CORE_SCENES: PackedStringArray = [
	"res://levels/map_loader.tscn",
	"res://ui/main_menu.tscn",
	"res://player/player.tscn",
	"res://triggers/event_sequence_trigger.tscn",
	"res://prefabs/architecture/arch_column_cut_4m.tscn",
]

## Playable starter level mounted into the SceneTree for full _ready() verification.
const STARTER_LEVEL_PATH: String = "res://levels/sdk_starter.tscn"

## Tracks whether the post-ready verification frame has already run.
var _verified: bool = false

## Reference to the mounted starter level awaiting _ready() completion.
var _starter_node: Node = null


## Verifies core scripts, scenes, and mounts levels/sdk_starter.tscn inside the exported binary.
func _initialize() -> void:
	var errors: PackedStringArray = PackedStringArray()
	if FileAccess.file_exists("res://addons/molotok/molotok_playtest_request.gd"):
		errors.append("Excluded addon path visible in res://; not isolated to BellaSDK.pck.")
	_verify_core_scripts(errors)
	_verify_core_scenes(errors)

	var starter_packed: PackedScene = ResourceLoader.load(STARTER_LEVEL_PATH) as PackedScene
	if starter_packed == null:
		errors.append("Failed to load exported starter level: " + STARTER_LEVEL_PATH)
	else:
		_starter_node = starter_packed.instantiate()
		if _starter_node == null:
			errors.append("Failed to instantiate exported starter level: " + STARTER_LEVEL_PATH)
		else:
			root.add_child(_starter_node)

	if not errors.is_empty():
		_verified = true
		for err_msg: String in errors:
			push_error("ExportedBuildSmokeTest: " + err_msg)
		quit(EXIT_FAILURE)
		return


## Runs post-ready checks on levels/sdk_starter.tscn on the first frame, then exits cleanly.
func _process(_delta: float) -> bool:
	if _verified:
		return true
	_verified = true

	var errors: PackedStringArray = PackedStringArray()
	_verify_starter_level_nodes(errors)

	if is_instance_valid(_starter_node):
		_starter_node.queue_free()

	if not errors.is_empty():
		for err_msg: String in errors:
			push_error("ExportedBuildSmokeTest: " + err_msg)
		quit(EXIT_FAILURE)
		return true

	print("ExportedBuildSmokeTest: All exported Linux binary boot and scene checks passed.")
	quit(0)
	return true


## Verifies every script in [constant CORE_RUNTIME_SCRIPTS] loads and compiles cleanly.
func _verify_core_scripts(errors: PackedStringArray) -> void:
	for script_path: String in CORE_RUNTIME_SCRIPTS:
		var loaded: Resource = ResourceLoader.load(script_path)
		if not (loaded is GDScript):
			errors.append("Failed to load runtime GDScript: " + script_path)
			continue
		var gd_script: GDScript = loaded as GDScript
		if not gd_script.can_instantiate():
			errors.append("Runtime GDScript failed to compile cleanly: " + script_path)


## Verifies every scene in [constant CORE_SCENES] loads and instantiates cleanly.
func _verify_core_scenes(errors: PackedStringArray) -> void:
	for scene_path: String in CORE_SCENES:
		var packed: PackedScene = ResourceLoader.load(scene_path) as PackedScene
		if packed == null:
			errors.append("Failed to load exported scene: " + scene_path)
			continue
		var instance: Node = packed.instantiate()
		if instance == null:
			errors.append("Failed to instantiate exported scene: " + scene_path)
			continue
		instance.free()


## Verifies key gameplay nodes in levels/sdk_starter.tscn initialized without missing scripts.
func _verify_starter_level_nodes(errors: PackedStringArray) -> void:
	if not is_instance_valid(_starter_node):
		errors.append("Starter level node is invalid after _ready().")
		return

	var player_node: Node = _starter_node.get_node_or_null("Player")
	var player_script: Script = player_node.get_script() as Script if player_node != null else null
	if player_script == null or player_script.resource_path != "res://player/player.gd":
		errors.append("sdk_starter.tscn Player node is missing res://player/player.gd.")

	var trigger_node: Node = _starter_node.get_node_or_null("DoorApproachTrigger")
	var trigger_script: Script = (
		trigger_node.get_script() as Script if trigger_node != null else null
	)
	if (
		trigger_script == null
		or trigger_script.resource_path != "res://triggers/event_sequence_trigger.gd"
	):
		errors.append("sdk_starter.tscn DoorApproachTrigger is missing event_sequence_trigger.gd.")

	var brush_platform: Node = _starter_node.get_node_or_null(
		"MolotokSection/BrushShowcasePlatform"
	)
	if not (brush_platform is StaticBody3D):
		errors.append("sdk_starter.tscn MolotokSection/BrushShowcasePlatform is missing.")
	elif brush_platform.get_node_or_null("BrushMesh") == null:
		errors.append("sdk_starter.tscn BrushShowcasePlatform is missing baked BrushMesh child.")
