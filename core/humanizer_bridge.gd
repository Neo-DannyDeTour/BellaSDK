## Runtime adapter isolating optional third-party Humanizer addon scripts from static typing.
class_name HumanizerBridge
extends RefCounted

# --------------------------------------
# CONSTANTS
# --------------------------------------
## Base directory for the optional Humanizer addon.
const ADDON_ROOT: String = "res://addons/humanizer/"

## Path to the Humanizer API autoload scene.
const API_SCENE_PATH: String = ADDON_ROOT + "scenes/humanizer_api.tscn"

## Default script path for HumanizerRegistry.
const REGISTRY_SCRIPT_PATH: String = ADDON_ROOT + "scripts/services/registry.gd"

## Default script path for HumanizerTargetService.
const TARGET_SERVICE_SCRIPT_PATH: String = ADDON_ROOT + "scripts/services/target.gd"

## Default script path for HumanConfig.
const HUMAN_CONFIG_SCRIPT_PATH: String = ADDON_ROOT + "scripts/resources/human_config.gd"

## Default script path for HumanizerEquipment.
const EQUIPMENT_SCRIPT_PATH: String = ADDON_ROOT + "scripts/resources/equipment.gd"

## Default script path for HumanizerEquipmentType.
const EQUIPMENT_TYPE_SCRIPT_PATH: String = ADDON_ROOT + "scripts/resources/equipment_type.gd"

## Default script path for Humanizer core builder.
const HUMANIZER_SCRIPT_PATH: String = ADDON_ROOT + "scripts/core/humanizer.gd"

## Default script path for MHCLO resource parser.
const MHCLO_SCRIPT_PATH: String = ADDON_ROOT + "scripts/resources/mhclo.gd"

## Default script path for HumanizerRig resource.
const RIG_SCRIPT_PATH: String = ADDON_ROOT + "scripts/resources/humanizer_rig.gd"

## Default script path for HumanizerPhysicalSkeleton utility.
const PHYSICAL_SKELETON_SCRIPT_PATH: String = ADDON_ROOT + "scripts/utils/physical_skeleton.gd"


# --------------------------------------
# PUBLIC STATIC METHODS
# --------------------------------------
## Returns true when core Humanizer addon scripts are present in the project.
static func is_available() -> bool:
	return (
		not _resolve_script_path(&"HumanizerRegistry", REGISTRY_SCRIPT_PATH).is_empty()
		and not _resolve_script_path(&"Humanizer", HUMANIZER_SCRIPT_PATH).is_empty()
		and not _resolve_script_path(&"HumanConfig", HUMAN_CONFIG_SCRIPT_PATH).is_empty()
	)


## Returns true when the HumanizerAPI scene exists and Humanizer scripts are installed.
static func has_api_scene() -> bool:
	return is_available() and ResourceLoader.exists(API_SCENE_PATH)


## Loads the HumanizerAPI [PackedScene] when installed, or returns null when absent.
static func load_api_scene() -> PackedScene:
	if not has_api_scene():
		return null
	return ResourceLoader.load(API_SCENE_PATH) as PackedScene


## Loads a Humanizer [GDScript] dynamically by global class name and fallback resource path.
static func load_script(class_id: StringName, fallback_path: String) -> GDScript:
	var resolved_path: String = _resolve_script_path(class_id, fallback_path)
	if resolved_path.is_empty():
		return null
	return ResourceLoader.load(resolved_path) as GDScript


## Loads Humanizer rigs via HumanizerRegistry._get_rigs(); returns false when unavailable.
static func load_rigs() -> bool:
	var reg_script: GDScript = load_script(&"HumanizerRegistry", REGISTRY_SCRIPT_PATH)
	if not is_instance_valid(reg_script):
		return false
	reg_script.call(&"_get_rigs")
	return true


## Ensures HumanizerRegistry rigs, equipment, and targets are populated when installed.
static func ensure_registry_loaded(target_key: String = "", required_equip_id: String = "") -> bool:
	var reg_script: GDScript = load_script(&"HumanizerRegistry", REGISTRY_SCRIPT_PATH)
	if not is_instance_valid(reg_script):
		return false

	var rigs: Dictionary = get_rigs()
	if rigs.is_empty():
		reg_script.call(&"_get_rigs")

	var equip: Dictionary = get_equipment()
	var needs_load: bool = equip.is_empty()
	if not required_equip_id.is_empty() and not equip.has(required_equip_id):
		needs_load = true
	if not target_key.is_empty() and not has_target(target_key):
		needs_load = true

	if needs_load:
		reg_script.call(&"load_all")
	return true


## Returns the registered Humanizer rigs dictionary, or an empty dictionary when absent.
static func get_rigs() -> Dictionary:
	var reg_script: GDScript = load_script(&"HumanizerRegistry", REGISTRY_SCRIPT_PATH)
	if not is_instance_valid(reg_script):
		return {}
	var raw: Variant = reg_script.get(&"rigs")
	return raw as Dictionary if raw is Dictionary else {}


## Returns the registered Humanizer equipment dictionary, or an empty dictionary when absent.
static func get_equipment() -> Dictionary:
	var reg_script: GDScript = load_script(&"HumanizerRegistry", REGISTRY_SCRIPT_PATH)
	if not is_instance_valid(reg_script):
		return {}
	var raw: Variant = reg_script.get(&"equipment")
	return raw as Dictionary if raw is Dictionary else {}


## Returns the registered HumanizerTargetService data dictionary, or empty when absent.
static func get_targets() -> Dictionary:
	var target_script: GDScript = load_script(&"HumanizerTargetService", TARGET_SERVICE_SCRIPT_PATH)
	if not is_instance_valid(target_script):
		return {}
	var raw: Variant = target_script.get(&"data")
	return raw as Dictionary if raw is Dictionary else {}


## Returns true if [param rig_name] is registered in HumanizerRegistry.rigs.
static func has_rig(rig_name: String) -> bool:
	return get_rigs().has(rig_name)


## Returns true if [param equip_id] is registered in HumanizerRegistry.equipment.
static func has_equipment(equip_id: String) -> bool:
	return get_equipment().has(equip_id)


## Returns true if [param target_key] is registered in HumanizerTargetService.data.
static func has_target(target_key: String) -> bool:
	return get_targets().has(target_key)


## Returns true when [param value] is an instance of the HumanizerRig script.
static func is_rig_instance(value: Variant) -> bool:
	if not (value is Object):
		return false
	var rig_script: GDScript = load_script(&"HumanizerRig", RIG_SCRIPT_PATH)
	if not is_instance_valid(rig_script):
		return false
	var obj: Object = value as Object
	return obj.get_script() == rig_script


## Instantiates a HumanConfig [Resource] populated with rig, colors, targets, and equipment.
static func create_config(
	rig_name: String,
	skin_color: Color,
	hair_color: Color,
	targets: Dictionary,
	body_skin_material: String,
	equipment_ids: Array[String],
	skip_missing_equipment: bool = false,
) -> Resource:
	var config_script: GDScript = load_script(&"HumanConfig", HUMAN_CONFIG_SCRIPT_PATH)
	var equip_script: GDScript = load_script(&"HumanizerEquipment", EQUIPMENT_SCRIPT_PATH)
	if not is_instance_valid(config_script) or not is_instance_valid(equip_script):
		return null

	var config_raw: Variant = config_script.call(&"new")
	if not (config_raw is Resource):
		return null
	var config: Resource = config_raw as Resource
	config.set(&"rig", rig_name)
	config.set(&"skin_color", skin_color)
	config.set(&"hair_color", hair_color)
	config.call(&"set_targets", targets)

	var body_equip: Variant = equip_script.call(&"new", "Body-Default", body_skin_material)
	config.call(&"add_equipment", body_equip)

	var registered_equip: Dictionary = get_equipment() if skip_missing_equipment else {}
	for equip_id: String in equipment_ids:
		if skip_missing_equipment and not registered_equip.has(equip_id):
			continue
		var equip: Variant = equip_script.call(&"new", equip_id, equip_id)
		config.call(&"add_equipment", equip)

	return config


## Instantiates a new Humanizer builder [Resource], or returns null when unavailable.
static func create_humanizer() -> Resource:
	var hum_script: GDScript = load_script(&"Humanizer", HUMANIZER_SCRIPT_PATH)
	if not is_instance_valid(hum_script):
		return null
	var hum_raw: Variant = hum_script.call(&"new")
	return hum_raw as Resource if hum_raw is Resource else null


## Builds a [CharacterBody3D] synchronously from [param config] via Humanizer.
static func build_character_body_sync(config: Resource, baked: bool = false) -> CharacterBody3D:
	if not is_instance_valid(config):
		return null
	var humanizer: Resource = create_humanizer()
	if not is_instance_valid(humanizer):
		return null
	humanizer.call(&"load_config_async", config)
	var body_raw: Variant = humanizer.call(&"get_CharacterBody3D", baked)
	return body_raw as CharacterBody3D if body_raw is CharacterBody3D else null


## Builds a [CharacterBody3D] awaiting load_config_async on [param config] via Humanizer.
static func build_character_body_async(config: Resource, baked: bool = false) -> CharacterBody3D:
	if not is_instance_valid(config):
		return null
	var humanizer: Resource = create_humanizer()
	if not is_instance_valid(humanizer):
		return null
	await humanizer.call(&"load_config_async", config)
	var body_raw: Variant = humanizer.call(&"get_CharacterBody3D", baked)
	return body_raw as CharacterBody3D if body_raw is CharacterBody3D else null


## Instantiates an MHCLO [Resource] when Humanizer is installed, or returns null.
static func create_mhclo() -> Resource:
	var mhclo_script: GDScript = load_script(&"MHCLO", MHCLO_SCRIPT_PATH)
	if not is_instance_valid(mhclo_script):
		return null
	var raw: Variant = mhclo_script.call(&"new")
	return raw as Resource if raw is Resource else null


## Instantiates a HumanizerEquipmentType [Resource] when Humanizer is installed, or returns null.
static func create_equipment_type() -> Resource:
	var equip_type_script: GDScript = load_script(
		&"HumanizerEquipmentType", EQUIPMENT_TYPE_SCRIPT_PATH
	)
	if not is_instance_valid(equip_type_script):
		return null
	var raw: Variant = equip_type_script.call(&"new")
	return raw as Resource if raw is Resource else null


## Instantiates a HumanizerPhysicalSkeleton builder [Object], or returns null when absent.
static func create_physical_skeleton(
	skeleton: Skeleton3D, helper_vertices: Array, layers: int, mask: int
) -> Object:
	var phys_script: GDScript = load_script(
		&"HumanizerPhysicalSkeleton", PHYSICAL_SKELETON_SCRIPT_PATH
	)
	if not is_instance_valid(phys_script):
		return null
	var raw: Variant = phys_script.call(&"new", skeleton, helper_vertices, layers, mask)
	return raw as Object if raw is Object else null


# --------------------------------------
# PRIVATE STATIC METHODS
# --------------------------------------
## Resolves a Humanizer script path using [param fallback_path] or global class registry lookup.
static func _resolve_script_path(class_id: StringName, fallback_path: String) -> String:
	if ResourceLoader.exists(fallback_path):
		return fallback_path
	for entry: Dictionary in ProjectSettings.get_global_class_list():
		if entry.get(&"class") == class_id:
			var path_var: Variant = entry.get(&"path", "")
			if path_var is String:
				var found_path: String = path_var as String
				if not found_path.is_empty() and ResourceLoader.exists(found_path):
					return found_path
	return ""
