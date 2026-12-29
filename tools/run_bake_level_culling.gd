class_name RunBakeLevelCulling
extends SceneTree
## Headless CLI runner executing [BakeLevelCulling] across one or more target level scenes.

## Resource path to the reusable level culling baker script.
const BAKER_SCRIPT_PATH: String = "res://tools/bake_level_culling.gd"

## Default playable level scenes baked when no `--scene=` argument is supplied.
const DEFAULT_SCENE_PATHS: Array[String] = [
	"res://levels/game_test.tscn",
	"res://levels/vistest_game.tscn",
]


## Parses CLI arguments, runs [BakeLevelCulling.bake_scene_file] on each target scene,
## and exits with status 0 on success or 1 on any error.
func _initialize() -> void:
	var baker_script: GDScript = ResourceLoader.load(BAKER_SCRIPT_PATH) as GDScript
	if baker_script == null:
		push_error("RunBakeLevelCulling: Failed to load " + BAKER_SCRIPT_PATH)
		quit(1)
		return

	var scene_paths: Array[String] = []
	var options: Dictionary = {}

	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--scene="):
			var path_val: String = arg.trim_prefix("--scene=")
			if not path_val.is_empty():
				scene_paths.append(path_val)
		elif arg == "--decals-only":
			options["decals_only"] = true
		elif arg == "--dry-run":
			options["dry_run"] = true
		elif arg.begins_with("--shadow-threshold="):
			options["shadow_disable_max_extent"] = float(arg.trim_prefix("--shadow-threshold="))

	if scene_paths.is_empty():
		scene_paths = DEFAULT_SCENE_PATHS.duplicate()

	for scene_path: String in scene_paths:
		var err: Variant = baker_script.call(&"bake_scene_file", scene_path, options)
		if not (err is int) or err != OK:
			push_error(
				"RunBakeLevelCulling: Bake failed for %s with error %s" % [scene_path, str(err)]
			)
			quit(1)
			return

	print("RunBakeLevelCulling: All target scenes baked successfully.")
	quit(0)
