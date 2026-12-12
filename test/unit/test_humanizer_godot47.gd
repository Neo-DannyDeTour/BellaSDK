## Unit tests verifying Humanizer Godot 4.7.1 compatibility and PhysicalBoneSimulator3D.
class_name TestHumanizerGodot47
extends GutTest

## Directory path where the optional Humanizer addon is installed.
const HUMANIZER_ADDON_DIR: String = "res://addons/humanizer"
## Path to the HumanizerAPI scene.
const HUMANIZER_API_SCENE_PATH: String = "res://addons/humanizer/scenes/humanizer_api.tscn"
## Default retargeted rig identifier.
const DEFAULT_RETARGETED_RIG: String = "default-RETARGETED"
## Game engine retargeted rig identifier.
const GAME_ENGINE_RETARGETED_RIG: String = "game_engine-RETARGETED"


## Returns true when the optional Humanizer addon directory and API scene are installed.
func _is_humanizer_installed() -> bool:
	return (
		DirAccess.dir_exists_absolute(HUMANIZER_ADDON_DIR)
		and FileAccess.file_exists(HUMANIZER_API_SCENE_PATH)
	)


## Resolves a global GDScript class [Script] by [param target_class_name] if registered.
static func _load_global_class_script(target_class_name: String) -> Script:
	var class_list: Array[Dictionary] = ProjectSettings.get_global_class_list()
	for entry: Dictionary in class_list:
		var raw_name: Variant = entry.get("class", "")
		if raw_name is String and (raw_name as String) == target_class_name:
			var raw_path: Variant = entry.get("path", "")
			if raw_path is String and FileAccess.file_exists(raw_path as String):
				return load(raw_path as String) as Script
	return null


## Verifies HumanizerAPI scene loads and instantiates cleanly with ViewportTextures child.
func test_humanizer_api_scene_instantiates_cleanly() -> void:
	if not _is_humanizer_installed():
		pending("Optional Humanizer addon is not installed under addons/humanizer/.")
		return

	print("TestHumanizerGodot47: Verifying humanizer_api.tscn instantiation.")
	var packed_scene: PackedScene = load(HUMANIZER_API_SCENE_PATH) as PackedScene
	assert_not_null(packed_scene, "humanizer_api.tscn should load as PackedScene.")
	if packed_scene == null:
		return

	var api_node: Node = packed_scene.instantiate()
	assert_not_null(api_node, "HumanizerAPI scene should instantiate.")
	if api_node == null:
		return
	add_child_autofree(api_node)

	var viewport_textures: Node = api_node.get_node_or_null("ViewportTextures")
	assert_not_null(viewport_textures, "HumanizerAPI should contain ViewportTextures child.")


## Verifies HumanizerRegistry loads default-RETARGETED and game_engine-RETARGETED rigs.
func test_humanizer_registry_loads_rigs() -> void:
	if not _is_humanizer_installed():
		pending("Optional Humanizer addon is not installed under addons/humanizer/.")
		return

	print("TestHumanizerGodot47: Verifying HumanizerRegistry._get_rigs().")
	var registry_script: Script = _load_global_class_script("HumanizerRegistry")
	assert_not_null(registry_script, "HumanizerRegistry script should be registered.")
	if registry_script == null:
		return

	registry_script.call(&"_get_rigs")
	var raw_rigs: Variant = registry_script.get(&"rigs")
	var rigs: Dictionary = raw_rigs if raw_rigs is Dictionary else {}
	assert_true(
		rigs.has(DEFAULT_RETARGETED_RIG), "HumanizerRegistry should contain default-RETARGETED rig."
	)
	assert_true(
		rigs.has(GAME_ENGINE_RETARGETED_RIG),
		"HumanizerRegistry should contain game_engine-RETARGETED rig."
	)

	var raw_default: Variant = rigs.get(DEFAULT_RETARGETED_RIG)
	assert_not_null(raw_default, "default-RETARGETED should be a valid HumanizerRig.")

	var raw_game_engine: Variant = rigs.get(GAME_ENGINE_RETARGETED_RIG)
	assert_not_null(raw_game_engine, "game_engine-RETARGETED should be a valid HumanizerRig.")


## Verifies HumanizerPhysicalSkeleton builds PhysicalBoneSimulator3D with PhysicalBone3D children.
func test_physical_skeleton_builds_simulator_and_bones() -> void:
	if not _is_humanizer_installed():
		pending("Optional Humanizer addon is not installed under addons/humanizer/.")
		return

	print("TestHumanizerGodot47: Verifying HumanizerPhysicalSkeleton uses PhysicalBoneSimulator3D.")
	var phys_script: Script = _load_global_class_script("HumanizerPhysicalSkeleton")
	assert_not_null(phys_script, "HumanizerPhysicalSkeleton script should be registered.")
	if phys_script == null:
		return

	var skeleton: Skeleton3D = Skeleton3D.new()
	skeleton.name = "GeneralSkeleton"
	add_child_autofree(skeleton)

	var hips_idx: int = skeleton.add_bone("Hips")
	var chest_idx: int = skeleton.add_bone("UpperChest")
	var neck_idx: int = skeleton.add_bone("Neck")
	var head_idx: int = skeleton.add_bone("Head")
	var head_top_idx: int = skeleton.add_bone("HeadTop")

	skeleton.set_bone_parent(chest_idx, hips_idx)
	skeleton.set_bone_parent(neck_idx, chest_idx)
	skeleton.set_bone_parent(head_idx, neck_idx)
	skeleton.set_bone_parent(head_top_idx, head_idx)

	skeleton.set_bone_rest(hips_idx, Transform3D(Basis.IDENTITY, Vector3(0.0, 1.0, 0.0)))
	skeleton.set_bone_rest(chest_idx, Transform3D(Basis.IDENTITY, Vector3(0.0, 0.3, 0.0)))
	skeleton.set_bone_rest(neck_idx, Transform3D(Basis.IDENTITY, Vector3(0.0, 0.2, 0.0)))
	skeleton.set_bone_rest(head_idx, Transform3D(Basis.IDENTITY, Vector3(0.0, 0.1, 0.0)))
	skeleton.set_bone_rest(head_top_idx, Transform3D(Basis.IDENTITY, Vector3(0.0, 0.15, 0.0)))
	skeleton.reset_bone_poses()

	var helper_vertices: Array = []
	var raw_builder: Variant = phys_script.call(&"new", skeleton, helper_vertices, 1, 1)
	assert_true(raw_builder is Object, "HumanizerPhysicalSkeleton should instantiate.")
	if not (raw_builder is Object):
		return
	var phys_builder: Object = raw_builder as Object
	phys_builder.call(&"run")

	var simulator: PhysicalBoneSimulator3D = null
	var direct_phys_bones: int = 0
	for child: Node in skeleton.get_children():
		if child is PhysicalBoneSimulator3D:
			simulator = child as PhysicalBoneSimulator3D
		elif child is PhysicalBone3D:
			direct_phys_bones += 1

	assert_not_null(
		simulator, "Skeleton3D should have a PhysicalBoneSimulator3D child in Godot 4.7."
	)
	assert_eq(
		direct_phys_bones, 0, "PhysicalBone3D nodes should not be direct children of Skeleton3D."
	)
	if simulator == null:
		return

	var bone_count: int = 0
	for sim_child: Node in simulator.get_children():
		if sim_child is PhysicalBone3D:
			bone_count += 1

	assert_gt(
		bone_count, 0, "PhysicalBoneSimulator3D should contain created PhysicalBone3D children."
	)
