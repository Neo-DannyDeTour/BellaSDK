## Unit tests verifying [GuardianPillar] perception throttling, 60 Hz tracking, and smoke caching.
class_name TestGuardianPillarPerception
extends GutTest

const GUARDIAN_PILLAR_SCENE: PackedScene = preload("res://enemies/guardian_pillar.tscn")
const TICK_DELTA: float = 1.0 / 60.0


## Subclass counting perception query invocations while preserving base behavior.
class CountingGuardianPillar:
	extends GuardianPillar

	var vision_sweep_count: int = 0
	var los_check_count: int = 0

	func _detect_player_in_cone() -> void:
		vision_sweep_count += 1
		super._detect_player_in_cone()

	func _has_line_of_sight(target: Node3D) -> bool:
		los_check_count += 1
		return super._has_line_of_sight(target)


## Minimal smoke manager stub for deterministic occlusion testing.
class MockSmokeManager:
	extends Node

	var obscured: bool = false
	var query_count: int = 0

	func is_line_of_sight_obscured(_from: Vector3, _to: Vector3) -> bool:
		query_count += 1
		return obscured


## Cleans up global smoke registrations after each test.
func after_each() -> void:
	var smoke_mgr: Node = get_tree().root.get_node_or_null("SmokeManager")
	if is_instance_valid(smoke_mgr) and smoke_mgr.has_method(&"clear_all"):
		smoke_mgr.call(&"clear_all")


## Instantiates a CountingGuardianPillar backed by the production scene hierarchy.
func _make_counting_pillar() -> CountingGuardianPillar:
	var base: Node = GUARDIAN_PILLAR_SCENE.instantiate()
	base.set_script(CountingGuardianPillar)
	var pillar: CountingGuardianPillar = base as CountingGuardianPillar
	add_child_autofree(pillar)
	pillar.global_position = Vector3.ZERO
	pillar.set_physics_process(false)
	return pillar


## Instantiates a minimal player body on [CollisionLayers.MASK_PLAYER].
func _make_player(pos: Vector3) -> CharacterBody3D:
	var player: CharacterBody3D = CharacterBody3D.new()
	player.name = "GuardianTestPlayer"
	player.add_to_group(&"player")
	player.collision_layer = CollisionLayers.MASK_PLAYER
	player.collision_mask = CollisionLayers.MASK_NONE
	var col: CollisionShape3D = CollisionShape3D.new()
	var sphere: SphereShape3D = SphereShape3D.new()
	sphere.radius = 0.5
	col.shape = sphere
	player.add_child(col)
	add_child_autofree(player)
	player.global_position = pos
	return player


## Verifies 60 Hz head rotation continues while vision sweeps are throttled to 5 Hz.
func test_scanning_rotates_every_tick_and_throttles_vision_sweeps() -> void:
	assert_almost_eq(GuardianPillar.PERCEPTION_POLL_INTERVAL, 0.2, 0.0001)

	var pillar: CountingGuardianPillar = _make_counting_pillar()
	var prev_yaw: float = pillar.head.rotation.y

	for _tick: int in range(60):
		pillar._physics_process(TICK_DELTA)
		var next_yaw: float = pillar.head.rotation.y
		assert_ne(next_yaw, prev_yaw, "Head must rotate on every 60 Hz physics tick.")
		prev_yaw = next_yaw

	assert_eq(
		pillar.vision_sweep_count,
		5,
		"Vision cone sweeps must run at 5 Hz (5 polls per 60 ticks = 12x reduction)."
	)


## Verifies _vision_shape.radius only updates when vision_radius changes.
func test_vision_shape_radius_syncs_when_changed() -> void:
	var pillar: CountingGuardianPillar = _make_counting_pillar()
	var shape: SphereShape3D = pillar.get(&"_vision_shape") as SphereShape3D
	assert_not_null(shape)
	assert_almost_eq(shape.radius, pillar.vision_radius, 0.0001)

	pillar.vision_radius = 22.5
	pillar.set(&"_vision_poll_timer", 0.0)
	pillar._physics_process(TICK_DELTA)
	assert_almost_eq(
		shape.radius, 22.5, 0.0001, "Updated vision_radius must propagate on next vision poll."
	)


## Verifies 60 Hz head/laser tracking continues while LOS raycasts run at 5 Hz.
func test_targeting_tracks_every_tick_and_throttles_los() -> void:
	var pillar: CountingGuardianPillar = _make_counting_pillar()
	var player: CharacterBody3D = _make_player(Vector3(0.0, 1.5, -5.0))
	await get_tree().physics_frame
	await get_tree().physics_frame

	pillar.target_player = player
	pillar.call(&"_change_state", GuardianPillar.State.TARGETING)
	pillar.set_physics_process(false)
	assert_almost_eq(
		float(pillar.get(&"_los_poll_timer")),
		GuardianPillar.PERCEPTION_POLL_INTERVAL,
		0.0001,
		"Entering TARGETING must initialize _los_poll_timer to PERCEPTION_POLL_INTERVAL."
	)

	var prev_laser_scale_y: float = pillar.laser_mesh.scale.y
	for i: int in range(60):
		# Move along -Z so the ray from head to target_pos still intersects the
		# physics body at -5.0 during synchronous ticks while distance grows every tick.
		player.global_position = Vector3(0.0, 1.5, -5.0 - float(i + 1) * 0.1)
		pillar._physics_process(TICK_DELTA)
		assert_eq(pillar.current_state, GuardianPillar.State.TARGETING)
		var expected_dist: float = pillar.head.global_position.distance_to(player.global_position)
		assert_almost_eq(
			pillar.laser_mesh.scale.y,
			expected_dist * 0.5,
			0.01,
			"Laser scale must track target distance on every 60 Hz tick."
		)
		assert_ne(
			pillar.laser_mesh.scale.y,
			prev_laser_scale_y,
			"Laser scale must update continuously between LOS polls."
		)
		prev_laser_scale_y = pillar.laser_mesh.scale.y

	assert_eq(
		pillar.los_check_count,
		5,
		"LOS raycasts during TARGETING must run at 5 Hz (5 polls per 60 ticks = 12x reduction)."
	)

	# Verify head.look_at() rotates toward a lateral target on a non-LOS-poll tick.
	var prev_forward: Vector3 = -pillar.head.global_basis.z
	player.global_position = Vector3(4.0, 1.5, -5.0)
	pillar._physics_process(TICK_DELTA)
	var new_forward: Vector3 = -pillar.head.global_basis.z
	assert_gt(
		new_forward.dot(pillar.head.global_position.direction_to(player.global_position)),
		0.99,
		"Head must smoothly look_at target on every 60 Hz tick between LOS polls."
	)
	assert_ne(new_forward, prev_forward)


## Verifies is_friendly and invalid targets abort TARGETING immediately at 60 Hz.
func test_targeting_aborts_immediately_on_friendly_or_invalid_target() -> void:
	var pillar: CountingGuardianPillar = _make_counting_pillar()
	var player: CharacterBody3D = _make_player(Vector3(0.0, 1.5, -5.0))
	await get_tree().physics_frame

	# Friendly toggle aborts on the very next tick without waiting for LOS poll.
	pillar.target_player = player
	pillar.call(&"_change_state", GuardianPillar.State.TARGETING)
	pillar.set_physics_process(false)
	pillar.is_friendly = true
	pillar._physics_process(TICK_DELTA)
	assert_eq(pillar.current_state, GuardianPillar.State.SCANNING)
	assert_eq(
		pillar.los_check_count, 0, "Friendly abort must not perform an unnecessary LOS raycast."
	)
	assert_almost_eq(
		float(pillar.get(&"_vision_poll_timer")),
		0.0,
		0.0001,
		"Entering SCANNING must reset _vision_poll_timer to 0.0."
	)

	# Freed target aborts on the very next tick without waiting for LOS poll.
	pillar.is_friendly = false
	var ephemeral: Node3D = Node3D.new()
	add_child(ephemeral)
	pillar.target_player = ephemeral
	pillar.call(&"_change_state", GuardianPillar.State.TARGETING)
	pillar.set_physics_process(false)
	ephemeral.free()

	pillar._physics_process(TICK_DELTA)
	assert_eq(pillar.current_state, GuardianPillar.State.SCANNING)
	assert_eq(pillar.los_check_count, 0, "Invalid target abort must not perform a LOS raycast.")


## Verifies cached SmokeManager is used for occlusion and absent SmokeManager is handled safely.
func test_cached_smoke_manager_occlusion_and_null_safety() -> void:
	var pillar: CountingGuardianPillar = _make_counting_pillar()
	var expected_autoload: Node = get_tree().root.get_node_or_null("SmokeManager")
	assert_eq(
		pillar.get(&"_smoke_manager"),
		expected_autoload,
		"GuardianPillar must cache /root/SmokeManager during _ready()."
	)

	var player: CharacterBody3D = _make_player(Vector3(0.0, 1.5, -5.0))
	await get_tree().physics_frame
	await get_tree().physics_frame

	# Inject mock smoke manager directly into the cached reference to verify no tree lookup is needed.
	var mock_smoke: MockSmokeManager = MockSmokeManager.new()
	add_child_autofree(mock_smoke)
	pillar.set(&"_smoke_manager", mock_smoke)

	pillar.target_player = player
	pillar.call(&"_change_state", GuardianPillar.State.TARGETING)
	pillar.set_physics_process(false)

	mock_smoke.obscured = true
	# Tick 11 times (< 0.2 s): still targeting, no LOS poll yet.
	for _i: int in range(11):
		pillar._physics_process(TICK_DELTA)
	assert_eq(pillar.current_state, GuardianPillar.State.TARGETING)
	assert_eq(mock_smoke.query_count, 0)

	# Tick 12 (reaches 0.2 s): LOS poll fires, cached smoke manager obscures LOS -> SCANNING.
	pillar._physics_process(TICK_DELTA)
	assert_eq(mock_smoke.query_count, 1, "Cached smoke manager must be queried on LOS poll.")
	assert_eq(
		pillar.current_state,
		GuardianPillar.State.SCANNING,
		"Smoke occlusion must abort TARGETING back to SCANNING."
	)

	# Null cached smoke manager skips smoke check safely and still resolves clear physics LOS.
	pillar.set(&"_smoke_manager", null)
	assert_true(
		bool(pillar.call(&"_has_line_of_sight", player)),
		"Missing _smoke_manager must safely skip smoke check and return true for clear LOS."
	)


## Verifies GuardianPillar reuses pooled EnergyBlast instances and EnergyBlast caches query objects.
func test_projectile_pool_reuses_instances_and_cached_explosion_query() -> void:
	var pillar: GuardianPillar = GUARDIAN_PILLAR_SCENE.instantiate() as GuardianPillar
	add_child_autofree(pillar)
	pillar.global_position = Vector3.ZERO
	pillar.set_physics_process(false)
	await get_tree().process_frame

	var pool: Array = pillar.get(&"_projectile_pool") as Array
	assert_eq(
		pool.size(),
		GuardianPillar.PROJECTILE_POOL_SIZE,
		"GuardianPillar must pre-allocate its bounded EnergyBlast ring buffer."
	)

	var pool_ids: Dictionary[int, bool] = {}
	for entry: Variant in pool:
		var blast: EnergyBlast = entry as EnergyBlast
		assert_not_null(blast)
		assert_true(blast.is_pooled)
		assert_false(blast.is_active(), "Pooled EnergyBlast must start inactive.")
		assert_false(blast.visible, "Pooled EnergyBlast must start hidden.")
		assert_false(blast.is_physics_processing())
		pool_ids[blast.get_instance_id()] = true

	var container: Node = pillar.get_parent()
	var baseline_children: int = container.get_child_count()

	# Fire a full ring buffer + wrap-around shots without creating any new nodes.
	var first_blast: EnergyBlast = pool[0] as EnergyBlast
	var shape_before: SphereShape3D = first_blast.get(&"_explosion_shape") as SphereShape3D
	var query_before: PhysicsShapeQueryParameters3D = (
		first_blast.get(&"_explosion_query") as PhysicsShapeQueryParameters3D
	)
	assert_not_null(shape_before, "EnergyBlast must pre-allocate _explosion_shape.")
	assert_not_null(query_before, "EnergyBlast must pre-allocate _explosion_query.")
	var shape_id: int = shape_before.get_instance_id()
	var query_id: int = query_before.get_instance_id()

	for _shot: int in range(GuardianPillar.PROJECTILE_POOL_SIZE + 2):
		pillar.call(&"_shoot_projectile")

	assert_eq(
		container.get_child_count(),
		baseline_children,
		"Repeated GuardianPillar shots must create zero new nodes after pool warm-up."
	)
	for entry: Variant in pool:
		var blast: EnergyBlast = entry as EnergyBlast
		assert_true(pool_ids.has(blast.get_instance_id()))
		assert_false(blast.is_queued_for_deletion())

	# Trigger _explode() twice on the same pooled EnergyBlast and verify query object reuse.
	first_blast._explode()
	assert_true(first_blast.is_exploding)
	assert_eq(
		(first_blast.get(&"_explosion_shape") as SphereShape3D).get_instance_id(),
		shape_id,
		"EnergyBlast._explode() must reuse cached SphereShape3D."
	)
	assert_eq(
		(first_blast.get(&"_explosion_query") as PhysicsShapeQueryParameters3D).get_instance_id(),
		query_id,
		"EnergyBlast._explode() must reuse cached PhysicsShapeQueryParameters3D."
	)

	await wait_for_signal(first_blast.explosion_timer.timeout, 1.0)
	assert_false(
		first_blast.is_queued_for_deletion(),
		"Pooled EnergyBlast must deactivate instead of calling queue_free()."
	)
	assert_false(first_blast.is_active(), "Exploded pooled EnergyBlast must deactivate.")
	assert_false(first_blast.is_exploding, "Exploded pooled EnergyBlast must reset is_exploding.")
	assert_false(first_blast.visible, "Exploded pooled EnergyBlast must hide.")
	assert_eq(first_blast.mesh.scale, Vector3.ONE, "Deactivated EnergyBlast must reset mesh scale.")

	# Next shot must acquire and reactivate the newly idle first_blast instance.
	pillar.call(&"_shoot_projectile")
	assert_true(first_blast.is_active(), "Idle pooled EnergyBlast must be reused on next shot.")
	assert_true(first_blast.visible)
	assert_eq(container.get_child_count(), baseline_children)

	first_blast._explode()
	assert_eq((first_blast.get(&"_explosion_shape") as SphereShape3D).get_instance_id(), shape_id)
	assert_eq(
		(first_blast.get(&"_explosion_query") as PhysicsShapeQueryParameters3D).get_instance_id(),
		query_id
	)


## Verifies freeing GuardianPillar cleans up all turret-owned pooled EnergyBlast nodes.
func test_pillar_free_cleans_up_pooled_projectiles_without_orphans() -> void:
	var pillar: GuardianPillar = GUARDIAN_PILLAR_SCENE.instantiate() as GuardianPillar
	add_child(pillar)
	pillar.set_physics_process(false)
	await get_tree().process_frame

	var owned_blasts: Array[EnergyBlast] = []
	var pool: Array = pillar.get(&"_projectile_pool") as Array
	for entry: Variant in pool:
		if entry is EnergyBlast:
			owned_blasts.append(entry as EnergyBlast)
	assert_eq(owned_blasts.size(), GuardianPillar.PROJECTILE_POOL_SIZE)

	pillar.call(&"_shoot_projectile")
	pillar.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame

	for blast: EnergyBlast in owned_blasts:
		assert_false(
			is_instance_valid(blast),
			"All GuardianPillar-owned pooled EnergyBlast nodes must be freed on _exit_tree()."
		)


## Verifies GuardianPillar delegates distance wake checks and reacts to vision_radius changes.
func test_guardian_pillar_distance_only_wake_and_dynamic_vision_radius() -> void:
	# Without an active Camera3D, pillar must sleep immediately on _ready().
	var pillar: GuardianPillar = GUARDIAN_PILLAR_SCENE.instantiate() as GuardianPillar
	pillar.vision_radius = 25.0
	add_child_autofree(pillar)
	pillar.global_position = Vector3.ZERO

	var gate: VisibilityGateComponent = pillar.get(&"_vis_gate") as VisibilityGateComponent
	assert_not_null(gate, "GuardianPillar must attach a VisibilityGateComponent.")
	assert_false(gate.require_on_screen, "GuardianPillar must use distance-only mode.")
	assert_null(gate.get_notifier(), "Distance-only GuardianPillar must not spawn a notifier.")
	var timer: Timer = gate.get_distance_timer()
	assert_not_null(timer, "GuardianPillar gate must create an internal distance Timer.")
	assert_almost_eq(timer.wait_time, GuardianPillar.WAKE_CHECK_INTERVAL, 0.001)
	assert_false(
		pillar.is_physics_processing(),
		"GuardianPillar must sleep when no Camera3D is active.",
	)

	# Place active Camera3D at 35m: within 25 + 20 = 45m wake radius -> wakes on tick.
	var cam: Camera3D = Camera3D.new()
	add_child_autofree(cam)
	cam.current = true
	cam.global_position = Vector3(0.0, 0.0, 35.0)
	timer.timeout.emit()
	assert_true(
		pillar.is_physics_processing(),
		"GuardianPillar must wake when camera is within vision_radius + WAKE_DIST_MARGIN.",
	)

	# Shrink vision_radius to 10m (wake radius 30m < 35m) -> sleeps on next tick.
	pillar.vision_radius = 10.0
	timer.timeout.emit()
	assert_false(
		pillar.is_physics_processing(),
		"GuardianPillar must sleep on next tick after vision_radius shrinks below camera range.",
	)

	# Expand vision_radius to 20m (wake radius 40m >= 35m) -> wakes on next tick.
	pillar.vision_radius = 20.0
	timer.timeout.emit()
	assert_true(
		pillar.is_physics_processing(),
		"GuardianPillar must wake on next tick after vision_radius expands past camera range.",
	)
