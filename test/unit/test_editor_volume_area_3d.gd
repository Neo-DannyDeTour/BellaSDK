## Unit tests for [EditorVolumeArea3D], [TriggerVolumeSync], and all migrated volume scripts.
class_name TestEditorVolumeArea3D
extends GutTest

const HEALTH_MODIFIER_SCENE: PackedScene = preload("res://core/components/health_modifier.tscn")
const SCREENSHAKE_SCENE: PackedScene = preload("res://vfx/screenshake_effect.tscn")
const COLOR_GRADING_SCENE: PackedScene = preload("res://vfx/color_grading_volume.tscn")
const TARGET_VOLUME_SCENE: PackedScene = preload("res://environment/target_volume.tscn")
const SOUNDSCAPE_ZONE_SCENE: PackedScene = preload("res://environment/soundscape_zone.tscn")
const SMOKE_HAZARD_SCENE: PackedScene = preload("res://environment/smoke_hazard.tscn")
const CHECKPOINT_SCENE: PackedScene = preload("res://interactables/checkpoint.tscn")
const SPOOK_ENCOUNTER_SCENE: PackedScene = preload("res://enemies/spook_encounter.tscn")
const WAYPOINT_SCENE: PackedScene = preload("res://environment/waypoint_3d.tscn")


## Helper asserting BOX, SPHERE, and CYLINDER collision sync with resource_local_to_scene.
func _assert_all_shapes_and_local_to_scene(volume: EditorVolumeArea3D, label: String) -> void:
	var col: CollisionShape3D = volume._get_collision_shape()
	assert_not_null(col, "%s should have a CollisionShape3D child." % label)

	volume.shape_type = EditorTriggerVisualizer.ShapeType.BOX
	volume.trigger_size = Vector3(4.0, 6.0, 8.0)
	volume.trigger_offset = Vector3(1.0, 2.0, 3.0)
	var box: BoxShape3D = col.shape as BoxShape3D
	assert_not_null(box, "%s BOX shape should be BoxShape3D." % label)
	assert_true(box.resource_local_to_scene, "%s BOX shape must be local to scene." % label)
	assert_eq(box.size, Vector3(4.0, 6.0, 8.0), "%s BOX size should match." % label)
	assert_eq(col.position, Vector3(1.0, 2.0, 3.0), "%s offset should match." % label)

	volume.shape_type = EditorTriggerVisualizer.ShapeType.SPHERE
	volume.trigger_size = Vector3(10.0, 10.0, 10.0)
	var sphere: SphereShape3D = col.shape as SphereShape3D
	assert_not_null(sphere, "%s SPHERE shape should be SphereShape3D." % label)
	assert_true(sphere.resource_local_to_scene, "%s SPHERE shape must be local to scene." % label)

	volume.shape_type = EditorTriggerVisualizer.ShapeType.CYLINDER
	volume.trigger_size = Vector3(6.0, 9.0, 6.0)
	var cyl: CylinderShape3D = col.shape as CylinderShape3D
	assert_not_null(cyl, "%s CYLINDER shape should be CylinderShape3D." % label)
	assert_true(cyl.resource_local_to_scene, "%s CYLINDER shape must be local to scene." % label)
	assert_almost_eq(cyl.radius, 3.0, 0.001, "%s CYLINDER radius should match." % label)
	assert_almost_eq(cyl.height, 9.0, 0.001, "%s CYLINDER height should match." % label)


## Verifies sibling volume instances do not share mutated CollisionShape3D resources.
func test_sibling_shape_isolation() -> void:
	var vol_a: HealthModifier = HEALTH_MODIFIER_SCENE.instantiate() as HealthModifier
	var vol_b: HealthModifier = HEALTH_MODIFIER_SCENE.instantiate() as HealthModifier
	add_child_autofree(vol_a)
	add_child_autofree(vol_b)

	vol_a.trigger_size = Vector3(12.0, 4.0, 6.0)
	vol_b.trigger_size = Vector3(2.0, 2.0, 2.0)

	var box_a: BoxShape3D = vol_a._get_collision_shape().shape as BoxShape3D
	var box_b: BoxShape3D = vol_b._get_collision_shape().shape as BoxShape3D
	assert_ne(box_a, box_b, "Sibling instances must own distinct duplicated Shape3D resources.")
	assert_eq(box_a.size, Vector3(12.0, 4.0, 6.0))
	assert_eq(box_b.size, Vector3(2.0, 2.0, 2.0))


## Verifies HealthModifier extends EditorVolumeArea3D and supports all shapes.
func test_health_modifier_volume_contract() -> void:
	var mod: HealthModifier = HEALTH_MODIFIER_SCENE.instantiate() as HealthModifier
	add_child_autofree(mod)
	assert_true(mod is EditorVolumeArea3D)
	assert_false((mod as Node) is BaseTriggerArea3D)
	assert_eq(mod.trigger_text, "HEALTH MODIFIER")
	_assert_all_shapes_and_local_to_scene(mod, "HealthModifier")


## Verifies ScreenshakeEffect extends EditorVolumeArea3D and supports all shapes.
func test_screenshake_effect_volume_contract() -> void:
	var shake: ScreenshakeEffect = SCREENSHAKE_SCENE.instantiate() as ScreenshakeEffect
	add_child_autofree(shake)
	assert_true(shake is EditorVolumeArea3D)
	assert_eq(shake.trigger_text, "SCREENSHAKE")
	_assert_all_shapes_and_local_to_scene(shake, "ScreenshakeEffect")


## Verifies ColorGradingVolume3D extends EditorVolumeArea3D and syncs canonical properties.
func test_color_grading_volume_contract() -> void:
	var vol: ColorGradingVolume3D = COLOR_GRADING_SCENE.instantiate() as ColorGradingVolume3D
	add_child_autofree(vol)
	assert_true(vol is EditorVolumeArea3D)

	vol.trigger_size = Vector3(5.0, 3.0, 4.0)
	vol.trigger_offset = Vector3(0.0, 1.5, 0.0)
	vol.trigger_color = Color(0.1, 0.2, 0.3, 0.5)
	vol.trigger_text = "CUSTOM GRADE"
	var vis: EditorTriggerVisualizer = vol._get_visualizer()
	assert_not_null(vis)
	assert_eq(vis.trigger_size, Vector3(5.0, 3.0, 4.0))
	assert_eq(vis.position, Vector3(0.0, 1.5, 0.0))
	assert_eq(vis.trigger_color, Color(0.1, 0.2, 0.3, 0.5))
	assert_eq(vis.trigger_text, "CUSTOM GRADE")
	_assert_all_shapes_and_local_to_scene(vol, "ColorGradingVolume3D")


## Verifies TargetVolume extends EditorVolumeArea3D, keeps zero masks, and syncs properties.
func test_target_volume_contract() -> void:
	var vol: TargetVolume = TARGET_VOLUME_SCENE.instantiate() as TargetVolume
	add_child_autofree(vol)
	assert_true(vol is EditorVolumeArea3D)
	assert_false((vol as Node) is BaseTriggerArea3D)
	assert_eq(vol.collision_layer, 0)
	assert_eq(vol.collision_mask, 0)

	vol.trigger_size = Vector3(5.0, 4.0, 8.0)
	vol.trigger_color = Color(0.9, 0.1, 0.2, 0.4)
	vol.show_in_game = true
	vol.shape_type = EditorTriggerVisualizer.ShapeType.CYLINDER
	var vis: EditorTriggerVisualizer = vol._get_visualizer()
	assert_not_null(vis)
	assert_eq(vis.trigger_size, Vector3(5.0, 4.0, 8.0))
	assert_eq(vis.trigger_color, Color(0.9, 0.1, 0.2, 0.4))
	assert_true(vis.show_in_game)
	assert_eq(vis.shape_type, EditorTriggerVisualizer.ShapeType.CYLINDER)
	_assert_all_shapes_and_local_to_scene(vol, "TargetVolume")


## Verifies SoundscapeZone extends EditorVolumeArea3D, preserves trigger_size, and uses owner hook.
func test_soundscape_zone_contract() -> void:
	var zone: SoundscapeZone = SOUNDSCAPE_ZONE_SCENE.instantiate() as SoundscapeZone
	zone.trigger_size = Vector3(2.0, 2.0, 2.0)
	add_child_autofree(zone)
	assert_true(zone is EditorVolumeArea3D)
	assert_true(zone._should_assign_editor_owner())

	var box: BoxShape3D = zone._get_collision_shape().shape as BoxShape3D
	assert_not_null(box)
	assert_eq(
		box.size,
		Vector3(2.0, 2.0, 2.0),
		"trigger_size override of (2,2,2) must not be clobbered by default scene BoxShape3D."
	)
	_assert_all_shapes_and_local_to_scene(zone, "SoundscapeZone")


## Verifies SmokeHazard maps SPHERE radius to cloud_radius and syncs canonical properties.
func test_smoke_hazard_contract_and_sphere_hook() -> void:
	var hazard: SmokeHazard = SMOKE_HAZARD_SCENE.instantiate() as SmokeHazard
	add_child_autofree(hazard)
	assert_true(hazard is EditorVolumeArea3D)
	assert_false((hazard as Node) is BaseTriggerArea3D)
	assert_eq(hazard.trigger_size, Vector3(1.0, 2.0, 1.0))

	hazard.cloud_radius = 3.5
	hazard.shape_type = EditorTriggerVisualizer.ShapeType.SPHERE
	var sphere: SphereShape3D = hazard._get_collision_shape().shape as SphereShape3D
	assert_not_null(sphere)
	assert_almost_eq(sphere.radius, 3.5, 0.001, "SPHERE radius must match cloud_radius.")
	assert_eq(
		hazard._get_visualizer().trigger_size,
		Vector3(7.0, 7.0, 7.0),
		"SPHERE visualizer size must match cloud_radius * 2."
	)
	_assert_all_shapes_and_local_to_scene(hazard, "SmokeHazard")


## Verifies Checkpoint active/inactive visualizer hooks and _update_trigger_shape forwarder.
func test_checkpoint_contract_and_active_hooks() -> void:
	var prev_pos: Vector3 = SaveManager.last_checkpoint_pos
	var cp: Checkpoint = CHECKPOINT_SCENE.instantiate() as Checkpoint
	add_child_autofree(cp)
	assert_true(cp is EditorVolumeArea3D)

	var vis: EditorTriggerVisualizer = cp._get_visualizer()
	assert_not_null(vis)
	assert_eq(vis.trigger_text, cp.trigger_text)

	cp.activate_checkpoint()
	assert_eq(vis.trigger_color, cp.active_color)
	assert_eq(vis.outline_color, cp.active_outline_color)
	assert_eq(vis.trigger_text, cp.active_text)

	cp.deactivate_checkpoint()
	assert_eq(vis.trigger_color, cp.trigger_color)
	assert_eq(vis.outline_color, cp.outline_color)
	assert_eq(vis.trigger_text, cp.trigger_text)

	_assert_all_shapes_and_local_to_scene(cp, "Checkpoint")
	SaveManager.last_checkpoint_pos = prev_pos


## Verifies SpookEncounter delegates gizmo rendering to EditorTriggerVisualizer.
func test_spook_encounter_uses_visualizer_child() -> void:
	var spook: SpookEncounter = SPOOK_ENCOUNTER_SCENE.instantiate() as SpookEncounter
	add_child_autofree(spook)
	assert_true(spook is EditorVolumeArea3D)

	assert_null(spook.get_node_or_null("FillMesh"), "Inline FillMesh child must be removed.")
	assert_null(spook.get_node_or_null("Wireframe"), "Inline Wireframe child must be removed.")
	assert_null(
		spook.get_node_or_null("DirectionArrow"), "Inline DirectionArrow child must be removed."
	)
	assert_null(
		spook.get_node_or_null("VisualizerLabel"), "Inline VisualizerLabel child must be removed."
	)

	var vis: EditorTriggerVisualizer = spook._get_visualizer()
	assert_not_null(vis, "SpookEncounter must use EditorTriggerVisualizer child.")
	assert_eq(vis.trigger_text, "SPOOK TRIGGER")
	assert_eq(vis.trigger_size, Vector3(4.0, 2.5, 4.0))

	spook.show_in_game = true
	assert_true(spook.show_in_game)
	assert_true(vis.show_in_game)

	_assert_all_shapes_and_local_to_scene(spook, "SpookEncounter")


## Verifies Waypoint3D remains Marker3D and delegates visualizer and detector shape sync.
func test_waypoint_3d_sync_helper_integration() -> void:
	var wp_a: Waypoint3D = WAYPOINT_SCENE.instantiate() as Waypoint3D
	var wp_b: Waypoint3D = WAYPOINT_SCENE.instantiate() as Waypoint3D
	wp_b.name = "NextNode"
	add_child_autofree(wp_b)
	wp_a.next_waypoint = wp_b
	add_child_autofree(wp_a)

	assert_true(wp_a is Marker3D)
	var vis: EditorTriggerVisualizer = wp_a._get_visualizer()
	assert_not_null(vis)
	assert_string_contains(vis.trigger_text, "NextNode")

	wp_a.arrival_radius = 2.5
	assert_eq(wp_a.trigger_size, Vector3(5.0, 5.0, 5.0))
	assert_eq(vis.trigger_size, Vector3(5.0, 5.0, 5.0))

	wp_a.shape_type = EditorTriggerVisualizer.ShapeType.CYLINDER
	wp_a.trigger_size = Vector3(4.0, 6.0, 4.0)
	var col: CollisionShape3D = wp_a._collision_shape
	assert_not_null(col)
	var cyl: CylinderShape3D = col.shape as CylinderShape3D
	assert_not_null(cyl, "Waypoint3D detector should support CYLINDER via TriggerVolumeSync.")
	assert_true(cyl.resource_local_to_scene)
	assert_almost_eq(cyl.radius, 2.0, 0.001)
	assert_almost_eq(cyl.height, 6.0, 0.001)
