@tool
class_name BakeLevelCulling
extends EditorScript
## Deterministic distance-culling and fade baker callable from both the Godot Editor
## and headless [SceneTree] CLI runners.
##
## Assigns AABB-tiered [member GeometryInstance3D.visibility_range_end],
## disables shadow casting on small decorative meshes below a configurable extent
## threshold, and enables [member Decal.distance_fade_enabled] /
## [member Light3D.distance_fade_enabled] on decals and local lights while
## preserving structural architecture, landmarks, interactive hero props,
## author-set overrides, scene UIDs, and [NodePath] references.

## Maximum world-space AABB extent (meters) for small decorative clutter.
const SMALL_EXTENT_MAX: float = 1.5

## Maximum world-space AABB extent (meters) for medium props.
const MEDIUM_EXTENT_MAX: float = 4.5

## Maximum world-space AABB extent (meters) for large non-landmark props.
const LARGE_EXTENT_MAX: float = 12.0

## Default AABB extent threshold (meters) below which decorative meshes disable shadows.
const DEFAULT_SHADOW_DISABLE_MAX_EXTENT: float = 1.5

## Visibility cull range (meters) for small props (matches testbed.tscn baseline).
const TIER_SMALL_RANGE: float = 30.0
## Visibility fade margin (meters) for small props.
const TIER_SMALL_MARGIN: float = 5.0

## Visibility cull range (meters) for medium props (matches testbed.tscn baseline).
const TIER_MEDIUM_RANGE: float = 55.0
## Visibility fade margin (meters) for medium props.
const TIER_MEDIUM_MARGIN: float = 8.0

## Visibility cull range (meters) for large non-landmark props (matches testbed.tscn baseline).
const TIER_LARGE_RANGE: float = 100.0
## Visibility fade margin (meters) for large non-landmark props.
const TIER_LARGE_MARGIN: float = 12.0

## Groups that opt a node (and its descendants) out of automatic culling and fade.
const CULL_EXEMPT_GROUPS: Array[StringName] = [
	&"no_auto_cull",
	&"ignore_auto_culling",
	&"culling_exempt",
]

## Groups that opt a mesh out of automatic shadow-casting disablement.
const SHADOW_EXEMPT_GROUPS: Array[StringName] = [
	&"keep_shadows",
	&"no_auto_cull",
	&"ignore_auto_culling",
	&"culling_exempt",
	&"dynamic_shadow_casters",
]

## Lowercase tokens identifying structural architecture or landmark meshes that must not be culled.
const STRUCTURAL_NAME_TOKENS: Array[String] = [
	"floor",
	"wall",
	"ceiling",
	"roof",
	"ground",
	"terrain",
	"silo",
	"shaft",
	"vault",
	"arch",
	"bridge",
	"stair",
	"ramp",
	"tunnel",
	"road",
	"slab",
	"shell",
	"deck",
	"foundation",
	"building",
	"structure",
	"sky",
	"water",
	"ocean",
	"corridor",
	"hallway",
	"arena",
	"room",
	"pillar",
	"column",
]

## Lowercase tokens identifying interactive, hero, or character nodes that must not be culled.
const INTERACTIVE_NAME_TOKENS: Array[String] = [
	"player",
	"npc",
	"enemy",
	"weapon",
	"door",
	"elevator",
	"mirror",
	"monitor",
	"screen",
	"button",
	"lever",
	"valve",
	"switch",
	"recharger",
	"pickable",
	"pickup",
	"trigger",
	"checkpoint",
	"camera",
]

## Sub-scene resource path prefixes whose internals are interactive or character rigs.
const PROTECTED_SCENE_PREFIXES: Array[String] = [
	"res://player/",
	"res://interactables/",
	"res://enemies/",
	"res://npcs/",
	"res://weapons/",
	"res://triggers/",
	"res://ui/",
]


## Executes distance-culling and fade baking on the active scene in the Godot Editor.
func _run() -> void:
	var ei: Object = Engine.get_singleton(&"EditorInterface")
	if ei == null:
		push_error("BakeLevelCulling: EditorInterface singleton unavailable.")
		return
	var root: Node = ei.call(&"get_edited_scene_root") as Node
	if root == null:
		push_error("BakeLevelCulling: No active scene open in the editor.")
		return

	var stats: Dictionary[StringName, int] = bake_scene_root(root)
	if stats.get(&"total_modified", 0) > 0:
		ei.call(&"mark_scene_as_unsaved")
	print(_format_stats("Editor Scene", stats))


## Loads [param scene_path], applies deterministic culling and fade settings, and saves back
## while preserving scene UIDs, external resource UIDs, and [NodePath] references.
static func bake_scene_file(scene_path: String, options: Dictionary = {}) -> Error:
	if not ResourceLoader.exists(scene_path):
		push_error("BakeLevelCulling: Scene file not found: " + scene_path)
		return ERR_FILE_NOT_FOUND

	var original_uid: String = SceneBakeUtils.extract_scene_uid(scene_path)
	var original_ext_uids: Dictionary[String, String] = SceneBakeUtils.extract_ext_resource_uids(
		scene_path
	)

	var packed_src: PackedScene = (
		ResourceLoader.load(scene_path, "PackedScene", ResourceLoader.CACHE_MODE_REPLACE)
		as PackedScene
	)
	if packed_src == null:
		push_error("BakeLevelCulling: Failed to load PackedScene: " + scene_path)
		return ERR_CANT_OPEN

	var root: Node = packed_src.instantiate(PackedScene.GEN_EDIT_STATE_MAIN)
	if root == null:
		push_error("BakeLevelCulling: Failed to instantiate scene: " + scene_path)
		return ERR_CANT_CREATE

	var links: Array[Dictionary] = SceneBakeUtils.capture_nodepath_references(root)
	var stats: Dictionary[StringName, int] = bake_scene_root(root, options)
	var dry_run: bool = bool(options.get("dry_run", false))

	if dry_run or stats.get(&"total_modified", 0) == 0:
		root.free()
		print(_format_stats(scene_path + (" [dry-run]" if dry_run else " [up-to-date]"), stats))
		return OK

	SceneBakeUtils.restore_nodepath_references(links)
	SceneBakeUtils.strip_all_subscene_persistent_signals(root, root)
	var pack_err: Error = packed_src.pack(root)
	root.free()
	if pack_err != OK:
		push_error("BakeLevelCulling: Failed to pack scene: " + scene_path)
		return pack_err

	var save_err: Error = ResourceSaver.save(packed_src, scene_path)
	if save_err != OK:
		push_error("BakeLevelCulling: Failed to save scene: " + scene_path)
		return save_err
	if not original_uid.is_empty():
		SceneBakeUtils.preserve_scene_uid(scene_path, original_uid)
	if not original_ext_uids.is_empty():
		SceneBakeUtils.preserve_ext_resource_uids(scene_path, original_ext_uids)

	print(_format_stats(scene_path, stats))
	return OK


## Applies deterministic distance culling, small-prop shadow gating, and decal/light fade
## across [param root] and returns modification counts.
static func bake_scene_root(root: Node, options: Dictionary = {}) -> Dictionary[StringName, int]:
	var stats: Dictionary[StringName, int] = {
		&"meshes_culled": 0,
		&"shadows_disabled": 0,
		&"decals_faded": 0,
		&"lights_faded": 0,
		&"skipped_exempt": 0,
		&"total_modified": 0,
	}
	if not is_instance_valid(root):
		return stats

	var decals_only: bool = bool(options.get("decals_only", false))
	var shadow_threshold: float = float(
		options.get("shadow_disable_max_extent", DEFAULT_SHADOW_DISABLE_MAX_EXTENT)
	)
	_visit_node(root, root, Vector3.ONE, decals_only, shadow_threshold, 0, stats)
	stats[&"total_modified"] = (
		stats[&"meshes_culled"]
		+ stats[&"shadows_disabled"]
		+ stats[&"decals_faded"]
		+ stats[&"lights_faded"]
	)
	return stats


## Computes the deterministic visibility range tier `[end, margin]` for [param max_extent],
## or `Vector2.ZERO` when the mesh is a large landmark that should not be culled.
static func resolve_visibility_tier(max_extent: float) -> Vector2:
	if max_extent <= 0.0 or max_extent > LARGE_EXTENT_MAX:
		return Vector2.ZERO
	if max_extent <= SMALL_EXTENT_MAX:
		return Vector2(TIER_SMALL_RANGE, TIER_SMALL_MARGIN)
	if max_extent <= MEDIUM_EXTENT_MAX:
		return Vector2(TIER_MEDIUM_RANGE, TIER_MEDIUM_MARGIN)
	return Vector2(TIER_LARGE_RANGE, TIER_LARGE_MARGIN)


## Computes deterministic decal fade parameters `[begin, length]` from planar [param decal_size].
static func resolve_decal_fade(decal_size: Vector3) -> Vector2:
	var max_planar: float = maxf(absf(decal_size.x), absf(decal_size.z))
	if max_planar <= 1.0:
		return Vector2(20.0, 6.0)
	if max_planar <= 3.0:
		return Vector2(30.0, 8.0)
	return Vector2(45.0, 10.0)


## Computes deterministic local light fade `[begin, length]` from [param light_range].
static func resolve_light_fade(light_range: float) -> Vector2:
	var begin_dist: float = clampf(maxf(25.0, light_range * 1.5), 25.0, 60.0)
	return Vector2(begin_dist, 10.0)


## Recursively traverses [param node] accumulating scale and applying culling/fade rules.
static func _visit_node(
	node: Node,
	root: Node,
	parent_scale: Vector3,
	decals_only: bool,
	shadow_threshold: float,
	subscene_depth: int,
	stats: Dictionary[StringName, int],
) -> void:
	var next_depth: int = subscene_depth
	if node != root and not node.scene_file_path.is_empty():
		next_depth += 1
		if next_depth > 1:
			return
	if node != root and _is_cull_exempt(node):
		stats[&"skipped_exempt"] += 1
		return
	if node != root and _is_protected_subtree(node):
		stats[&"skipped_exempt"] += 1
		return

	var current_scale: Vector3 = parent_scale
	if node is Node3D:
		var local_scale: Vector3 = (node as Node3D).transform.basis.get_scale()
		current_scale = Vector3(
			absf(parent_scale.x * local_scale.x),
			absf(parent_scale.y * local_scale.y),
			absf(parent_scale.z * local_scale.z),
		)

	if node is Decal:
		_apply_decal_fade(node as Decal, root, stats)
	elif not decals_only:
		if node is OmniLight3D or node is SpotLight3D:
			_apply_local_light_fade(node as Light3D, root, stats)
		elif node is MeshInstance3D:
			_apply_mesh_culling(
				node as MeshInstance3D, root, current_scale, shadow_threshold, stats
			)

	for child: Node in node.get_children():
		_visit_node(child, root, current_scale, decals_only, shadow_threshold, next_depth, stats)


## Enables deterministic distance fade on [param decal] if not already enabled.
static func _apply_decal_fade(decal: Decal, root: Node, stats: Dictionary[StringName, int]) -> void:
	if decal.distance_fade_enabled:
		return
	var fade: Vector2 = resolve_decal_fade(decal.size)
	decal.distance_fade_enabled = true
	decal.distance_fade_begin = fade.x
	decal.distance_fade_length = fade.y
	_mark_owner_instance_editable(decal, root)
	stats[&"decals_faded"] += 1


## Enables deterministic distance fade on a non-directional [Light3D] unless opted out.
static func _apply_local_light_fade(
	light: Light3D, root: Node, stats: Dictionary[StringName, int]
) -> void:
	if light is DirectionalLight3D:
		return
	if light.is_in_group(&"ignore_global_video_settings"):
		stats[&"skipped_exempt"] += 1
		return
	if light.distance_fade_enabled:
		return

	var light_range: float = 10.0
	if light is OmniLight3D:
		light_range = (light as OmniLight3D).omni_range
	elif light is SpotLight3D:
		light_range = (light as SpotLight3D).spot_range

	var fade: Vector2 = resolve_light_fade(light_range)
	light.distance_fade_enabled = true
	light.distance_fade_begin = fade.x
	light.distance_fade_length = fade.y
	if light.shadow_enabled:
		light.distance_fade_shadow = clampf(fade.x, 25.0, 50.0)
	_mark_owner_instance_editable(light, root)
	stats[&"lights_faded"] += 1


## Applies AABB-tiered visibility culling and small-prop shadow gating to [param mesh_inst].
static func _apply_mesh_culling(
	mesh_inst: MeshInstance3D,
	root: Node,
	world_scale: Vector3,
	shadow_threshold: float,
	stats: Dictionary[StringName, int],
) -> void:
	if mesh_inst.mesh == null:
		return
	if _is_structural_or_interactive(mesh_inst, root):
		stats[&"skipped_exempt"] += 1
		return

	var local_aabb: AABB = mesh_inst.mesh.get_aabb()
	var world_size: Vector3 = Vector3(
		absf(local_aabb.size.x * world_scale.x),
		absf(local_aabb.size.y * world_scale.y),
		absf(local_aabb.size.z * world_scale.z),
	)
	var max_extent: float = maxf(world_size.x, maxf(world_size.y, world_size.z))
	var tier: Vector2 = resolve_visibility_tier(max_extent)
	if tier == Vector2.ZERO:
		stats[&"skipped_exempt"] += 1
		return

	var modified: bool = false
	if mesh_inst.visibility_range_end <= 0.0:
		mesh_inst.visibility_range_end = tier.x
		mesh_inst.visibility_range_end_margin = tier.y
		mesh_inst.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		stats[&"meshes_culled"] += 1
		modified = true

	if (
		max_extent <= shadow_threshold
		and not _is_shadow_exempt(mesh_inst, root)
		and mesh_inst.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	):
		mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		stats[&"shadows_disabled"] += 1
		modified = true

	if modified:
		_mark_owner_instance_editable(mesh_inst, root)


## Marks any owning instanced sub-scene under [param root] editable so [PackedScene.pack]
## serializes property overrides applied to [param node].
static func _mark_owner_instance_editable(node: Node, root: Node) -> void:
	if node == root or node.owner == root:
		return
	var cursor: Node = node
	while cursor != null and cursor != root:
		if not cursor.scene_file_path.is_empty() and cursor.owner == root:
			root.set_editable_instance(cursor, true)
			return
		cursor = cursor.get_parent()


## Returns true if [param node] opts out of automatic culling via group or metadata.
static func _is_cull_exempt(node: Node) -> bool:
	for grp: StringName in CULL_EXEMPT_GROUPS:
		if node.is_in_group(grp):
			return true
	if node.has_meta(&"no_auto_cull") and bool(node.get_meta(&"no_auto_cull", false)):
		return true
	return false


## Returns true if [param node] or an ancestor opts out of automatic shadow disablement.
static func _is_shadow_exempt(node: Node, root: Node) -> bool:
	var cursor: Node = node
	while cursor != null:
		for grp: StringName in SHADOW_EXEMPT_GROUPS:
			if cursor.is_in_group(grp):
				return true
		if cursor.has_meta(&"keep_shadows") and bool(cursor.get_meta(&"keep_shadows", false)):
			return true
		if cursor == root:
			break
		cursor = cursor.get_parent()
	return false


## Returns true if [param node] roots a protected dynamic/interactive/character subtree.
static func _is_protected_subtree(node: Node) -> bool:
	if node is CharacterBody3D or node is RigidBody3D or node is VehicleBody3D:
		return true
	if node is SubViewport or node is Camera3D:
		return true
	if not node.scene_file_path.is_empty():
		for prefix: String in PROTECTED_SCENE_PREFIXES:
			if node.scene_file_path.begins_with(prefix):
				return true
	return false


## Returns true if [param mesh_inst] belongs to structural architecture or an interactive prop.
static func _is_structural_or_interactive(mesh_inst: MeshInstance3D, root: Node) -> bool:
	var cursor: Node = mesh_inst
	while cursor != null and cursor != root:
		var lower_name: String = String(cursor.name).to_lower()
		for token: String in INTERACTIVE_NAME_TOKENS:
			if lower_name.contains(token):
				return true
		for token: String in STRUCTURAL_NAME_TOKENS:
			if lower_name.contains(token):
				return true
		if not cursor.scene_file_path.is_empty():
			var lower_scene: String = cursor.scene_file_path.to_lower()
			for token: String in STRUCTURAL_NAME_TOKENS:
				if lower_scene.contains(token):
					return true
		cursor = cursor.get_parent()
	return false


## Formats a human-readable summary line for [param label] and [param stats].
static func _format_stats(label: String, stats: Dictionary[StringName, int]) -> String:
	return (
		(
			"BakeLevelCulling [%s] | Meshes Culled: %d | Shadows Off: %d"
			+ " | Decals Faded: %d | Lights Faded: %d | Exempt: %d"
		)
		% [
			label,
			stats.get(&"meshes_culled", 0),
			stats.get(&"shadows_disabled", 0),
			stats.get(&"decals_faded", 0),
			stats.get(&"lights_faded", 0),
			stats.get(&"skipped_exempt", 0),
		]
	)
