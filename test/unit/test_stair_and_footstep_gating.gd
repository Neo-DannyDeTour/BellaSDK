## Unit tests and benchmark validating StairController and FootstepManager query gating.
class_name TestStairAndFootstepGating
extends GutTest

## Sentinel target position used to verify whether stairs_below_cast was touched.
const SENTINEL_CAST_TARGET: Vector3 = Vector3(0.0, -99.0, 0.0)


## Builds a minimal [CharacterBody3D] with a capsule collider and optional [StairController].
func _create_test_body(spawn_pos: Vector3, add_to_tree: bool = true) -> CharacterBody3D:
	var body: CharacterBody3D = CharacterBody3D.new()
	var col: CollisionShape3D = CollisionShape3D.new()
	var shape: CapsuleShape3D = CapsuleShape3D.new()
	shape.radius = 0.35
	shape.height = 1.8
	col.shape = shape
	col.position = Vector3(0.0, 0.9, 0.0)
	body.add_child(col)
	if add_to_tree:
		add_child_autofree(body)
		body.global_position = spawn_pos
	else:
		body.position = spawn_pos
	return body


## Builds a [StaticBody3D] box floor at [param floor_pos] with [param size].
func _create_test_floor(floor_pos: Vector3, size: Vector3) -> StaticBody3D:
	var floor_body: StaticBody3D = StaticBody3D.new()
	floor_body.collision_layer = CollisionLayers.MASK_ENVIRONMENT
	floor_body.collision_mask = 0
	var col: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = size
	col.shape = box
	floor_body.add_child(col)
	add_child_autofree(floor_body)
	floor_body.global_position = floor_pos
	return floor_body


## Instantiates a [StairController] wired to [param body] and [param cast] before entering tree.
func _create_stair_controller(
	body: CharacterBody3D, cast: RayCast3D, spawn_pos: Vector3
) -> StairController:
	if is_instance_valid(cast):
		cast.name = "StairsBelowCast"
		body.add_child(cast)
		cast.owner = body
		cast.unique_name_in_owner = true
	else:
		var placeholder_cast: RayCast3D = RayCast3D.new()
		placeholder_cast.name = "StairsBelowCast"
		body.add_child(placeholder_cast)
		placeholder_cast.owner = body
		placeholder_cast.unique_name_in_owner = true

	var ctrl: StairController = StairController.new()
	body.add_child(ctrl)
	ctrl.owner = body
	add_child_autofree(body)
	body.global_position = spawn_pos
	if not is_instance_valid(cast):
		ctrl.stairs_below_cast = null
	return ctrl


## Instantiates a testable [FootstepManager] subclass that records raycasts and resolutions.
func _create_spy_footstep_manager(body: CharacterBody3D) -> FootstepManager:
	var fm_script: GDScript = GDScript.new()
	fm_script.source_code = """
extends FootstepManager

## Number of fallback raycasts invoked via _cast_surface_ray.
var raycast_count: int = 0

## Number of full surface resolutions executed on cache misses.
var resolve_count: int = 0

## Optional synthetic slide collider returned by _find_floor_slide_collider.
var mock_slide_collider: Node = null

## Synthetic hit position associated with mock_slide_collider.
var mock_slide_hit_pos: Vector3 = Vector3.ZERO

## Optional synthetic raycast result returned by _cast_surface_ray.
var mock_ray_result: Dictionary = {}

## When true, uses mock_slide_collider instead of real physics slide collisions.
var use_mock_slide: bool = false

## When true, uses mock_ray_result instead of real physics raycasts.
var use_mock_ray: bool = false


## Initializes exclusion RIDs without requiring scene-exported properties first.
func _ready() -> void:
	set_process(false)
	set_physics_process(false)
	active_stream = sound_default
	if is_instance_valid(player_body):
		_exclude_rids = [player_body.get_rid()]


## Returns either the injected mock slide collider or real slide collision data.
func _find_floor_slide_collider() -> Node:
	if use_mock_slide:
		if is_instance_valid(mock_slide_collider):
			_slide_contact_hit_pos = mock_slide_hit_pos
			return mock_slide_collider
		return null
	return super._find_floor_slide_collider()


## Counts every fallback raycast invocation.
func _cast_surface_ray() -> Dictionary:
	raycast_count += 1
	if use_mock_ray:
		return mock_ray_result
	return super._cast_surface_ray()


## Counts every uncached surface resolution (ancestor walks).
func _resolve_surface_for_collider(target_node: Node) -> void:
	resolve_count += 1
	super._resolve_surface_for_collider(target_node)
"""
	fm_script.reload()
	var raw_fm: Variant = fm_script.new()
	var fm: FootstepManager = raw_fm as FootstepManager
	fm.player_body = body
	fm.sound_default = AudioStreamWAV.new()
	fm.sound_ice = AudioStreamWAV.new()
	fm.sound_snow = AudioStreamWAV.new()
	fm.sound_stone = AudioStreamWAV.new()
	add_child_autofree(fm)
	return fm


## Instantiates a lightweight [SnowGround] subclass that records deform_at calls.
func _create_spy_snow_ground() -> SnowGround:
	var snow_script: GDScript = GDScript.new()
	snow_script.source_code = """
extends SnowGround

## Number of deform_at invocations recorded.
var deform_count: int = 0

## Most recent world position passed to deform_at.
var last_deform_pos: Vector3 = Vector3.ZERO


## Bypasses viewport shader setup for lightweight unit tests.
func _ready() -> void:
	set_process(false)
	set_physics_process(false)


## Records deformation parameters without requiring a SubViewport.
func deform_at(
	world_position: Vector3,
	_radius_px: float = 28.0,
	_intensity: float = 0.6,
	_angle_rad: float = 0.0,
	_is_slam: bool = false
) -> void:
	deform_count += 1
	last_deform_pos = world_position
"""
	snow_script.reload()
	var raw_snow: Variant = snow_script.new()
	var snow_node: SnowGround = raw_snow as SnowGround
	var viewport: SubViewport = SubViewport.new()
	viewport.name = "DeformViewport"
	var painter: SnowPainter = SnowPainter.new()
	painter.name = "SnowPainter"
	painter.footprint_texture = PlaceholderTexture2D.new()
	viewport.add_child(painter)
	snow_node.add_child(viewport)
	var static_body: StaticBody3D = StaticBody3D.new()
	static_body.name = "StaticBody3D"
	var col_shape: CollisionShape3D = CollisionShape3D.new()
	col_shape.name = "CollisionShape3D"
	static_body.add_child(col_shape)
	snow_node.add_child(static_body)
	add_child_autofree(snow_node)
	return snow_node


## Verifies StairController skips stairs_below_cast raycast when player is grounded.
func test_stair_snap_down_skips_raycast_when_grounded() -> void:
	_create_test_floor(Vector3(0.0, -0.5, 0.0), Vector3(10.0, 1.0, 10.0))
	var spawn_pos: Vector3 = Vector3(0.0, 0.02, 0.0)
	var body: CharacterBody3D = _create_test_body(spawn_pos, false)
	var cast: RayCast3D = RayCast3D.new()
	cast.target_position = SENTINEL_CAST_TARGET
	var ctrl: StairController = _create_stair_controller(body, cast, spawn_pos)

	await get_tree().physics_frame
	body.velocity = Vector3(0.0, -2.0, 0.0)
	body.move_and_slide()
	assert_true(body.is_on_floor(), "Body should be grounded on test floor.")

	ctrl.track_floor_state()
	ctrl.snap_down_to_stairs_check()

	assert_eq(
		cast.target_position,
		SENTINEL_CAST_TARGET,
		"Grounded player must return early before updating or firing stairs_below_cast."
	)


## Verifies StairController skips stairs_below_cast raycast when ascending.
func test_stair_snap_down_skips_raycast_when_ascending() -> void:
	var spawn_pos: Vector3 = Vector3(0.0, 5.0, 0.0)
	var body: CharacterBody3D = _create_test_body(spawn_pos, false)
	var cast: RayCast3D = RayCast3D.new()
	cast.target_position = SENTINEL_CAST_TARGET
	var ctrl: StairController = _create_stair_controller(body, cast, spawn_pos)

	ctrl._last_frame_was_on_floor = Engine.get_physics_frames() - 1
	body.velocity = Vector3(0.0, 3.0, 0.0)
	ctrl.snap_down_to_stairs_check()

	assert_eq(
		cast.target_position,
		SENTINEL_CAST_TARGET,
		"Ascending player must skip downward stair raycast."
	)


## Verifies StairController skips raycast when airborne without a recent floor frame.
func test_stair_snap_down_skips_raycast_when_airborne_without_prior_floor() -> void:
	var spawn_pos: Vector3 = Vector3(0.0, 5.0, 0.0)
	var body: CharacterBody3D = _create_test_body(spawn_pos, false)
	var cast: RayCast3D = RayCast3D.new()
	cast.target_position = SENTINEL_CAST_TARGET
	var ctrl: StairController = _create_stair_controller(body, cast, spawn_pos)

	ctrl._last_frame_was_on_floor = 0
	ctrl._snapped_to_stairs_last_frame = false
	body.velocity = Vector3(0.0, -1.0, 0.0)
	ctrl.snap_down_to_stairs_check()

	assert_eq(
		cast.target_position,
		SENTINEL_CAST_TARGET,
		"Airborne player with no recent floor state must skip downward stair raycast."
	)


## Verifies StairController safely returns when stairs_below_cast is null.
func test_stair_snap_down_handles_invalid_raycast_safely() -> void:
	var spawn_pos: Vector3 = Vector3(0.0, 5.0, 0.0)
	var body: CharacterBody3D = _create_test_body(spawn_pos, false)
	var ctrl: StairController = _create_stair_controller(body, null, spawn_pos)

	ctrl._last_frame_was_on_floor = Engine.get_physics_frames() - 1
	body.velocity = Vector3(0.0, -0.5, 0.0)
	ctrl.snap_down_to_stairs_check()

	assert_false(
		ctrl._snapped_to_stairs_last_frame,
		"Null stairs_below_cast should return cleanly without snapping."
	)


## Verifies StairController updates and fires stairs_below_cast when stepping off a ledge.
func test_stair_snap_down_casts_and_snaps_on_ledge_step_off() -> void:
	_create_test_floor(Vector3(0.0, -0.75, 0.0), Vector3(10.0, 1.0, 10.0))
	var spawn_pos: Vector3 = Vector3(0.0, 0.05, 0.0)
	var body: CharacterBody3D = _create_test_body(spawn_pos, false)
	var cast: RayCast3D = RayCast3D.new()
	cast.collision_mask = CollisionLayers.MASK_ENVIRONMENT
	cast.target_position = SENTINEL_CAST_TARGET
	var ctrl: StairController = _create_stair_controller(body, cast, spawn_pos)

	await get_tree().physics_frame
	ctrl._last_frame_was_on_floor = Engine.get_physics_frames() - 1
	body.velocity = Vector3(0.0, -0.1, 0.0)
	var initial_y: float = body.global_position.y

	ctrl.snap_down_to_stairs_check()

	assert_eq(
		cast.target_position,
		Vector3(0.0, -StairController.MAX_STEP_HEIGHT - 0.2, 0.0),
		"Ledge step-off must update and fire stairs_below_cast."
	)
	assert_true(
		ctrl._snapped_to_stairs_last_frame,
		"Ledge step-off above valid lower step should snap player down."
	)
	assert_lt(body.global_position.y, initial_y, "Player Y position should drop onto lower step.")


## Verifies stationary player on ice reuses slide collision and caches surface lookup.
func test_footstep_stationary_slide_collision_skips_raycast_and_caches_ice() -> void:
	var body: CharacterBody3D = _create_test_body(Vector3.ZERO)
	var fm: FootstepManager = _create_spy_footstep_manager(body)

	var ice_parent: Node3D = Node3D.new()
	ice_parent.add_to_group(FootstepManager.SURFACE_ICE)
	var ice_collider: StaticBody3D = StaticBody3D.new()
	ice_parent.add_child(ice_collider)
	add_child_autofree(ice_parent)

	fm.set("use_mock_slide", true)
	fm.set("mock_slide_collider", ice_collider)
	fm.set("mock_slide_hit_pos", Vector3(1.0, 0.0, 2.0))

	for _i: int in range(10):
		fm.process_surface_and_footsteps(0.016, true, 0.0, false, false)

	assert_true(fm.is_on_ice, "Stationary player on ice floor must detect ice via slide collision.")
	assert_eq(fm.active_stream, fm.sound_ice, "Active stream should match cached ice audio.")
	assert_eq(
		fm._last_hit_position,
		Vector3(1.0, 0.0, 2.0),
		"Hit position should update from floor slide collision."
	)
	assert_eq(int(fm.get("raycast_count")), 0, "Slide collision hit must not trigger cast_ray.")
	assert_eq(
		int(fm.get("resolve_count")),
		1,
		"Repeated ticks on same floor collider must hit cache and resolve only once."
	)


## Verifies snow ground ancestor lookup is cached while hit position keeps updating.
func test_footstep_stationary_slide_collision_caches_snow_ground_and_updates_hit_pos() -> void:
	var body: CharacterBody3D = _create_test_body(Vector3.ZERO)
	var fm: FootstepManager = _create_spy_footstep_manager(body)
	var snow_ground: SnowGround = _create_spy_snow_ground()
	var snow_collider: StaticBody3D = StaticBody3D.new()
	snow_ground.add_child(snow_collider)

	fm.set("use_mock_slide", true)
	fm.set("mock_slide_collider", snow_collider)
	fm.set("mock_slide_hit_pos", Vector3(2.0, 0.0, 3.0))
	fm.process_surface_and_footsteps(0.016, true, 0.0, false, false)

	fm.set("mock_slide_hit_pos", Vector3(4.0, 0.0, 5.0))
	fm.process_surface_and_footsteps(0.016, true, 0.0, false, false)

	assert_true(fm.is_on_snow, "SnowGround ancestor should set is_on_snow.")
	assert_eq(fm._current_snow_ground, snow_ground, "SnowGround reference should be cached.")
	assert_eq(fm.active_stream, fm.sound_snow, "Snow audio stream should be selected.")
	assert_eq(
		fm._last_hit_position,
		Vector3(4.0, 0.0, 5.0),
		"_last_hit_position should update from the latest slide collision even on cache hit."
	)
	assert_eq(int(fm.get("raycast_count")), 0, "Snow slide collision should not cast rays.")
	assert_eq(int(fm.get("resolve_count")), 1, "SnowGround ancestor walk should happen once.")


## Verifies stationary player with no slide collision skips fallback raycast.
func test_footstep_stationary_without_slide_collision_skips_fallback_raycast() -> void:
	var body: CharacterBody3D = _create_test_body(Vector3.ZERO)
	var fm: FootstepManager = _create_spy_footstep_manager(body)

	fm.set("use_mock_slide", true)
	fm.set("mock_slide_collider", null)
	fm.set("use_mock_ray", true)

	fm.process_surface_and_footsteps(0.016, true, 0.25, false, false)

	assert_eq(
		int(fm.get("raycast_count")),
		0,
		"Stationary player (velocity_length <= 0.5) must skip fallback raycast."
	)


## Verifies moving player with no slide collision uses fallback raycast.
func test_footstep_moving_without_slide_collision_uses_fallback_raycast() -> void:
	var body: CharacterBody3D = _create_test_body(Vector3.ZERO)
	var fm: FootstepManager = _create_spy_footstep_manager(body)
	var stone_node: StaticBody3D = StaticBody3D.new()
	stone_node.add_to_group(FootstepManager.SURFACE_STONE)
	add_child_autofree(stone_node)

	fm.set("use_mock_slide", true)
	fm.set("mock_slide_collider", null)
	fm.set("use_mock_ray", true)
	fm.set("mock_ray_result", {"collider": stone_node, "position": Vector3(0.0, 0.0, 1.0)})

	fm.process_surface_and_footsteps(0.016, true, 3.0, false, false)

	assert_eq(
		int(fm.get("raycast_count")),
		1,
		"Moving player without slide collision should use fallback raycast."
	)
	assert_eq(fm.active_stream, fm.sound_stone, "Fallback raycast should resolve stone surface.")


## Verifies stamp_landing_crater keeps raycast fallback enabled when slide collisions are empty.
func test_footstep_stamp_landing_crater_uses_raycast_fallback_for_snow() -> void:
	var body: CharacterBody3D = _create_test_body(Vector3.ZERO)
	var fm: FootstepManager = _create_spy_footstep_manager(body)
	var snow_ground: SnowGround = _create_spy_snow_ground()
	var snow_collider: StaticBody3D = StaticBody3D.new()
	snow_ground.add_child(snow_collider)

	fm.set("use_mock_slide", true)
	fm.set("mock_slide_collider", null)
	fm.set("use_mock_ray", true)
	fm.set("mock_ray_result", {"collider": snow_collider, "position": Vector3(1.5, 0.0, -2.0)})

	fm.stamp_landing_crater(-8.0)

	assert_eq(
		int(fm.get("raycast_count")),
		1,
		"stamp_landing_crater must allow fallback raycast when slide collisions are empty."
	)
	assert_eq(
		int(snow_ground.get("deform_count")),
		1,
		"Landing crater should deform SnowGround at raycast hit position."
	)
	assert_eq(
		snow_ground.get("last_deform_pos"),
		Vector3(1.5, 0.0, -2.0),
		"Crater position should match fallback raycast hit position."
	)


## Verifies ungrounded transition clears cached collider and freed colliders are handled safely.
func test_footstep_ungrounded_clears_cache_and_freed_collider_is_safe() -> void:
	var body: CharacterBody3D = _create_test_body(Vector3.ZERO)
	var fm: FootstepManager = _create_spy_footstep_manager(body)
	var temp_ice: StaticBody3D = StaticBody3D.new()
	temp_ice.add_to_group(FootstepManager.SURFACE_ICE)
	add_child(temp_ice)

	fm.set("use_mock_slide", true)
	fm.set("mock_slide_collider", temp_ice)
	fm.process_surface_and_footsteps(0.016, true, 0.0, false, false)
	assert_true(fm.is_on_ice, "Initial ice surface should be detected.")

	temp_ice.free()
	fm.set("mock_slide_collider", null)
	fm.process_surface_and_footsteps(0.016, true, 0.0, false, false)
	assert_false(fm.is_on_ice, "Freed cached collider must not retain stale ice flag.")

	var fresh_ice: StaticBody3D = StaticBody3D.new()
	fresh_ice.add_to_group(FootstepManager.SURFACE_ICE)
	add_child_autofree(fresh_ice)
	fm.set("mock_slide_collider", fresh_ice)
	fm.process_surface_and_footsteps(0.016, true, 0.0, false, false)
	assert_true(fm.is_on_ice, "Fresh ice surface should be detected.")

	fm.process_surface_and_footsteps(0.016, false, 0.0, false, false)
	assert_false(fm.is_on_ice, "Going ungrounded must reset is_on_ice.")
	assert_null(fm._cached_floor_collider, "Going ungrounded must clear cached floor collider.")


## Benchmarks per-tick query counts over 50 grounded ticks (1s at 50 Hz) vs pre-fix baseline.
func test_grounded_per_tick_query_count_benchmark() -> void:
	var ticks: int = 50
	var delta_step: float = 0.02

	_create_test_floor(Vector3(0.0, -0.5, 0.0), Vector3(10.0, 1.0, 10.0))
	var spawn_pos: Vector3 = Vector3(0.0, 0.02, 0.0)
	var body: CharacterBody3D = _create_test_body(spawn_pos, false)
	var cast: RayCast3D = RayCast3D.new()
	cast.target_position = SENTINEL_CAST_TARGET
	var ctrl: StairController = _create_stair_controller(body, cast, spawn_pos)
	var fm: FootstepManager = _create_spy_footstep_manager(body)

	var spy_scanner_script: GDScript = GDScript.new()
	spy_scanner_script.source_code = """
extends InteractionScanner

## Counts completed scan sweeps triggered by scan_interval.
var scan_count: int = 0


## Avoids touching scene ShapeCast3D during benchmark.
func _update_dynamic_reach() -> void:
	pass


## Counts each throttled scan sweep.
func _get_interactable_component_at_shapecast() -> Node:
	scan_count += 1
	return null
"""
	spy_scanner_script.reload()
	var raw_scanner: Variant = spy_scanner_script.new()
	var spy_scanner: InteractionScanner = raw_scanner as InteractionScanner
	add_child_autofree(spy_scanner)

	var master: PlayerInteractionComponent = PlayerInteractionComponent.new()
	master.interaction_scanner = spy_scanner
	add_child_autofree(master)
	spy_scanner.setup_master_link(master)

	await get_tree().physics_frame
	body.velocity = Vector3(0.0, -2.0, 0.0)
	body.move_and_slide()
	assert_true(body.is_on_floor(), "Benchmark body should be grounded.")

	var stair_raycasts: int = 0
	var start_usec: int = Time.get_ticks_usec()
	for _i: int in range(ticks):
		cast.target_position = SENTINEL_CAST_TARGET
		ctrl.snap_down_to_stairs_check()
		if cast.target_position != SENTINEL_CAST_TARGET:
			stair_raycasts += 1
		ctrl.track_floor_state()
		fm.process_surface_and_footsteps(delta_step, true, 0.0, false, false)
		master.process_interaction(delta_step)
	var elapsed_usec: int = Time.get_ticks_usec() - start_usec

	var footstep_raycasts: int = int(fm.get("raycast_count"))
	var footstep_resolves: int = int(fm.get("resolve_count"))
	var scanner_sweeps: int = int(spy_scanner.get("scan_count"))

	print(
		(
			(
				"Benchmark (50 grounded ticks / 1.0s, %d usec): "
				+ "stair_raycasts=%d (pre-fix=50), "
				+ "footstep_raycasts=%d (pre-fix=50), "
				+ "footstep_resolves=%d (pre-fix=50), "
				+ "scanner_sweeps=%d (pre-fix=20)"
			)
			% [elapsed_usec, stair_raycasts, footstep_raycasts, footstep_resolves, scanner_sweeps]
		)
	)

	assert_eq(stair_raycasts, 0, "Grounded ticks should execute 0 downward stair raycasts.")
	assert_eq(footstep_raycasts, 0, "Grounded slide ticks should execute 0 footstep raycasts.")
	assert_eq(footstep_resolves, 1, "Static floor should resolve surface once and hit cache.")
	assert_eq(scanner_sweeps, 10, "InteractionScanner should run at 10 Hz (10 sweeps/sec).")
