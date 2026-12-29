@tool
class_name MolotokExportPlugin
extends EditorExportPlugin
## Strips nodes assigned to Exclude from Export Selection Sets during project export.


## Returns the unique name required by Godot's EditorExportPlugin interface.
func _get_name() -> String:
	return "MolotokSelectionSetExportPlugin"


## Enables per-scene customization during project export.
func _begin_customize_scenes(_platform: EditorExportPlatform, _features: PackedStringArray) -> bool:
	return true


## Strips excluded Selection Set nodes from the exported scene copy without altering source files.
func _customize_scene(scene: Node, _path: String) -> Node:
	return customize_scene_for_export(scene)


## Static export-customization helper callable both by EditorExportPlugin and headless tests.
static func customize_scene_for_export(scene: Node) -> Node:
	if is_instance_valid(scene):
		MolotokSelectionSets.strip_excluded_nodes_for_export(scene)
	return scene
