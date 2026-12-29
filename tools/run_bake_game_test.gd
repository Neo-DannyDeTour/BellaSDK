class_name RunBakeGameTest
extends SceneTree
## Headless CLI runner executing the hierarchy-preserving CSG baker on game_test.tscn.

## Resource path to the reusable hierarchy-preserving CSG baker script.
const BAKER_SCRIPT_PATH: String = "res://tools/bake_level_csg.gd"

## Default target scene path to bake in place.
const DEFAULT_SCENE_PATH: String = "res://levels/game_test.tscn"

## Default output directory for deterministic compressed baked CSG `.res` assets.
const DEFAULT_OUTPUT_DIR: String = "res://levels/baked_csg/game_test/"

## Unused / empty legacy CSG subtrees removed during the game_test bake.
const DEFAULT_REMOVE_PATHS: Array[String] = [
	"Roof/recharger_seq/CSG_Backup_Offset",
	"wall_fan_episode/CSGCombiner3D",
]


## Initializes headless CLI baking and exits with status 0 on success or 1 on failure.
func _initialize() -> void:
	var baker_script: GDScript = ResourceLoader.load(BAKER_SCRIPT_PATH) as GDScript
	if baker_script == null:
		push_error("RunBakeGameTest: Failed to load ", BAKER_SCRIPT_PATH)
		quit(1)
		return

	var scene_path: String = DEFAULT_SCENE_PATH
	var output_dir: String = DEFAULT_OUTPUT_DIR
	var remove_paths: Array[String] = DEFAULT_REMOVE_PATHS.duplicate()
	var bake_procedural: bool = false

	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--scene="):
			scene_path = arg.trim_prefix("--scene=")
			if scene_path != DEFAULT_SCENE_PATH:
				remove_paths.clear()
		elif arg.begins_with("--out="):
			output_dir = arg.trim_prefix("--out=")
		elif arg == "--bake-procedural":
			bake_procedural = true

	var err: Variant = await baker_script.call(
		&"bake_scene_file", self, scene_path, output_dir, remove_paths, bake_procedural
	)
	if not (err is int) or err != OK:
		push_error("RunBakeGameTest: Bake failed with error ", err)
		quit(1)
		return

	print("RunBakeGameTest: Bake completed successfully.")
	quit(0)
