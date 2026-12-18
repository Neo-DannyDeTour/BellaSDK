## Unit test suite verifying VaultController scan throttling, deduplication,
## prompt emission filtering, try_vault responsiveness, and NotificationHUD no-op guard.
class_name TestVaultController
extends GutTest


## Test subclass of [VaultController] that counts raycasts and injects synthetic ledge hits.
class SpyVaultController:
	extends VaultController

	## Number of raycasts executed through [method _cast_scan_ray].
	var raycast_count: int = 0

	## Number of times a scan body actually executed (past same-frame deduplication).
	var executed_scan_count: int = 0

	## Optional synthetic frame override; negative uses [method Engine.get_physics_frames].
	var mock_physics_frame: int = -1

	## When true, synthetic raycasts return a valid vaultable ledge.
	var simulate_ledge_hit: bool = false

	## Synthetic wall hit world position returned by forward raycasts.
	var wall_hit_pos: Vector3 = Vector3(0.0, 1.0, -0.8)

	## Synthetic ledge top world position returned by downward raycasts.
	var ledge_top_pos: Vector3 = Vector3(0.0, 1.2, -0.95)

	## Synthetic climbable collider node referenced by hit dictionaries.
	var ledge_collider: Node3D = null

	## No-op override to avoid global Events wiring in isolated unit tests.
	func _ready() -> void:
		pass

	## No-op override to avoid global Events teardown in isolated unit tests.
	func _exit_tree() -> void:
		pass

	## Returns [member mock_physics_frame] when set, otherwise real engine physics frame.
	func _get_physics_frame() -> int:
		if mock_physics_frame >= 0:
			return mock_physics_frame
		return super._get_physics_frame()

	## Tracks executed scans by checking whether [member _last_scan_physics_frame] or
	## [member _last_scan_reach_limit] would allow execution.
	func process_vault_scan(reach_limit: float = 2.1, force: bool = false) -> void:
		var prev_rays: int = raycast_count
		var will_run: bool = (
			force
			or _get_physics_frame() != _last_scan_physics_frame
			or not is_equal_approx(reach_limit, _last_scan_reach_limit)
		)
		super.process_vault_scan(reach_limit, force)
		if will_run or raycast_count > prev_rays:
			executed_scan_count += 1

	## Intercepts raycasts to count calls and return deterministic synthetic hits.
	func _cast_scan_ray(
		_space_state: PhysicsDirectSpaceState3D, origin: Vector3, target: Vector3
	) -> Dictionary:
		raycast_count += 1
		if not simulate_ledge_hit or not is_instance_valid(ledge_collider):
			return {}

		var delta: Vector3 = target - origin
		# Forward raycast: horizontal check
		if is_zero_approx(delta.y):
			return {
				"collider": ledge_collider,
				"position": wall_hit_pos,
				"normal": Vector3(0.0, 0.0, 1.0),
			}
		# Downward raycast: ledge top check
		if delta.y < 0.0:
			return {
				"collider": ledge_collider,
				"position": ledge_top_pos,
				"normal": Vector3.UP,
			}
		# Upward clearance raycast: open headroom
		return {}


## Test subclass of [NotificationHUD] that counts [method _update_process_state] calls.
class SpyNotificationHUD:
	extends NotificationHUD

	## Number of times [method _update_process_state] was invoked.
	var update_process_state_calls: int = 0

	## Creates minimal expected child hierarchy so @onready bindings resolve cleanly.
	func _init() -> void:
		var warn_container: Control = Control.new()
		warn_container.name = "WarningContainer"
		var warn_label: Label = Label.new()
		warn_label.name = "WarningLabel"
		warn_container.add_child(warn_label)
		add_child(warn_container)

		var note_overlay: CanvasLayer = CanvasLayer.new()
		note_overlay.name = "NoteOverlayUI"
		var note_text: RichTextLabel = RichTextLabel.new()
		note_text.name = "NoteText"
		note_overlay.add_child(note_text)
		add_child(note_overlay)

		var prompt_container: Control = Control.new()
		prompt_container.name = "VaultPromptContainer"
		prompt_container.size = prompt_size
		var key_icon: TextureRect = TextureRect.new()
		key_icon.name = "VaultKeyIcon"
		prompt_container.add_child(key_icon)
		add_child(prompt_container)

	## Minimal setup without connecting global Events signals.
	func _ready() -> void:
		set_process(false)
		vault_prompt_container.size = prompt_size

	## No-op exit hook for isolated unit testing.
	func _exit_tree() -> void:
		pass

	## Counts calls to [method _update_process_state] before delegating.
	func _update_process_state() -> void:
		update_process_state_calls += 1
		super._update_process_state()


var _world_root: Node3D = null
var _player_body: CharacterBody3D = null
var _camera: Camera3D = null
var _head: Node3D = null
var _eyes: Node3D = null
var _standing_col: CollisionShape3D = null
var _crouching_col: CollisionShape3D = null
var _ledge_node: StaticBody3D = null
var _vault_ctrl: SpyVaultController = null
var _prompt_events: Array[Dictionary] = []


func _on_vault_prompt_signal(is_available: bool, edge_pos: Vector3) -> void:
	_prompt_events.append({"available": is_available, "pos": edge_pos})


func before_each() -> void:
	_prompt_events.clear()
	Events.vault_prompt_updated.connect(_on_vault_prompt_signal)

	_world_root = Node3D.new()
	add_child_autofree(_world_root)

	_player_body = CharacterBody3D.new()
	_world_root.add_child(_player_body)

	_head = Node3D.new()
	_player_body.add_child(_head)

	_eyes = Node3D.new()
	_head.add_child(_eyes)

	_camera = Camera3D.new()
	_eyes.add_child(_camera)

	_standing_col = CollisionShape3D.new()
	_player_body.add_child(_standing_col)

	_crouching_col = CollisionShape3D.new()
	_player_body.add_child(_crouching_col)

	_ledge_node = StaticBody3D.new()
	_world_root.add_child(_ledge_node)

	_vault_ctrl = SpyVaultController.new()
	_vault_ctrl.player_body = _player_body
	_vault_ctrl.camera = _camera
	_vault_ctrl.head = _head
	_vault_ctrl.eyes = _eyes
	_vault_ctrl.standing_collision = _standing_col
	_vault_ctrl.crouching_collision = _crouching_col
	_vault_ctrl.ledge_collider = _ledge_node
	_player_body.add_child(_vault_ctrl)


func after_each() -> void:
	if (
		is_instance_valid(Events)
		and Events.vault_prompt_updated.is_connected(_on_vault_prompt_signal)
	):
		Events.vault_prompt_updated.disconnect(_on_vault_prompt_signal)


## Verifies scan_interval throttling and prompt suppression over 120 simulated physics frames.
func test_scan_interval_throttles_over_120_physics_frames() -> void:
	var delta: float = 1.0 / 60.0
	_vault_ctrl.simulate_ledge_hit = false

	for frame_idx: int in range(1, 121):
		_vault_ctrl.mock_physics_frame = frame_idx
		_vault_ctrl._physics_process(delta)

	var no_ledge_scans: int = _vault_ctrl.executed_scan_count
	var no_ledge_rays: int = _vault_ctrl.raycast_count
	var no_ledge_emits: int = _prompt_events.size()
	print(
		"POST_FIX_120_FRAMES_NO_LEDGE: scans=",
		no_ledge_scans,
		" raycasts=",
		no_ledge_rays,
		" prompt_emits=",
		no_ledge_emits
	)

	assert_eq(no_ledge_scans, 24, "120 frames at 60Hz with 0.08s interval should run 24 scans.")
	assert_eq(no_ledge_rays, 72, "24 no-ledge scans should cast 72 forward rays (down from 360).")
	assert_eq(no_ledge_emits, 0, "No-ledge scans should emit 0 vault_prompt_updated signals.")

	# Now simulate 120 frames facing a stationary ledge
	_vault_ctrl.executed_scan_count = 0
	_vault_ctrl.raycast_count = 0
	_prompt_events.clear()
	_vault_ctrl.simulate_ledge_hit = true

	for frame_idx: int in range(121, 241):
		_vault_ctrl.mock_physics_frame = frame_idx
		_vault_ctrl._physics_process(delta)

	print(
		"POST_FIX_120_FRAMES_STEADY_LEDGE: scans=",
		_vault_ctrl.executed_scan_count,
		" raycasts=",
		_vault_ctrl.raycast_count,
		" prompt_emits=",
		_prompt_events.size()
	)

	assert_eq(
		_vault_ctrl.executed_scan_count,
		24,
		"120 frames facing a ledge with 0.08s interval should run 24 scans."
	)
	assert_eq(
		_vault_ctrl.raycast_count,
		72,
		"24 steady-ledge scans should cast 72 rays (1 forward + 1 down + 1 clearance each)."
	)
	assert_eq(
		_prompt_events.size(), 1, "Stationary ledge should emit vault_prompt_updated exactly once."
	)
	assert_true(_prompt_events[0]["available"], "Initial ledge emission should mark available.")


## Verifies same-frame scan deduplication via Engine.get_physics_frames() and force/reach bypasses.
func test_same_frame_deduplication_via_engine_physics_frames() -> void:
	_vault_ctrl.mock_physics_frame = -1
	_vault_ctrl.simulate_ledge_hit = false

	_vault_ctrl.process_vault_scan(2.1)
	assert_eq(_vault_ctrl.executed_scan_count, 1, "First scan on frame should execute.")
	assert_eq(_vault_ctrl.raycast_count, 3, "First no-ledge scan casts 3 forward rays.")

	# Second scan on the same physics frame with same reach_limit should be deduplicated
	_vault_ctrl.process_vault_scan(2.1)
	assert_eq(
		_vault_ctrl.executed_scan_count,
		1,
		"Duplicate scan on same physics frame with same reach_limit must be skipped."
	)
	assert_eq(_vault_ctrl.raycast_count, 3, "Deduplicated scan must cast 0 additional rays.")

	# Force flag bypasses same-frame deduplication
	_vault_ctrl.process_vault_scan(2.1, true)
	assert_eq(_vault_ctrl.executed_scan_count, 2, "force=true must bypass same-frame guard.")

	# Different reach_limit bypasses same-frame deduplication
	_vault_ctrl.process_vault_scan(1.8)
	assert_eq(
		_vault_ctrl.executed_scan_count, 3, "Different reach_limit must bypass same-frame guard."
	)

	# Next real physics frame executes again
	await get_tree().physics_frame
	_vault_ctrl.process_vault_scan(1.8)
	assert_eq(
		_vault_ctrl.executed_scan_count,
		4,
		"Scan on a new Engine.get_physics_frames() tick must execute."
	)


## Verifies state-change and 0.0001 m^2 threshold filtering on Events.vault_prompt_updated.
func test_vault_prompt_emits_only_on_state_or_position_change() -> void:
	_vault_ctrl.simulate_ledge_hit = true
	_vault_ctrl.mock_physics_frame = 10
	_vault_ctrl.process_vault_scan(2.1)
	assert_eq(_prompt_events.size(), 1, "Ledge appearance should emit once.")
	assert_true(_prompt_events[0]["available"])

	# Move ledge by 0.005m (0.000025 m^2 <= 0.0001 m^2): must not re-emit
	_vault_ctrl.wall_hit_pos += Vector3(0.005, 0.0, 0.0)
	_vault_ctrl.mock_physics_frame = 11
	_vault_ctrl.process_vault_scan(2.1)
	assert_eq(
		_prompt_events.size(), 1, "Movement within 0.0001 m^2 threshold must not re-emit prompt."
	)

	# Move ledge by 0.05m (0.0025 m^2 > 0.0001 m^2): must re-emit
	_vault_ctrl.wall_hit_pos += Vector3(0.05, 0.0, 0.0)
	_vault_ctrl.mock_physics_frame = 12
	_vault_ctrl.process_vault_scan(2.1)
	assert_eq(_prompt_events.size(), 2, "Movement beyond 0.0001 m^2 threshold must re-emit prompt.")
	assert_true(_prompt_events[1]["available"])

	# Ledge disappears: emit false once
	_vault_ctrl.simulate_ledge_hit = false
	_vault_ctrl.mock_physics_frame = 13
	_vault_ctrl.process_vault_scan(2.1)
	assert_eq(_prompt_events.size(), 3, "Ledge disappearance should emit once.")
	assert_false(_prompt_events[2]["available"])

	# Subsequent no-ledge scans must not re-emit
	_vault_ctrl.mock_physics_frame = 14
	_vault_ctrl.process_vault_scan(2.1)
	assert_eq(_prompt_events.size(), 3, "Repeated unavailable scans must not re-emit.")


## Verifies NotificationHUD._on_vault_prompt_updated() skips redundant work when unchanged.
func test_notification_hud_no_op_guard() -> void:
	var hud: SpyNotificationHUD = SpyNotificationHUD.new()
	add_child_autofree(hud)

	# Already unavailable: repeated false updates should no-op
	hud._on_vault_prompt_updated(false, Vector3.ZERO)
	hud._on_vault_prompt_updated(false, Vector3.ZERO)
	assert_eq(
		hud.update_process_state_calls,
		0,
		"Repeated unavailable updates must not call _update_process_state()."
	)
	assert_false(hud.is_processing())

	# Become available: should update once
	var pos_a: Vector3 = Vector3(1.0, 2.0, 3.0)
	hud._on_vault_prompt_updated(true, pos_a)
	assert_eq(hud.update_process_state_calls, 1, "Becoming available must update process state.")
	assert_true(hud.is_processing())

	# Same availability and same position: should no-op
	for _i: int in range(5):
		hud._on_vault_prompt_updated(true, pos_a)
	assert_eq(
		hud.update_process_state_calls,
		1,
		"Unchanged available updates must not call _update_process_state()."
	)

	# Position changes while available: should update
	var pos_b: Vector3 = Vector3(1.5, 2.0, 3.0)
	hud._on_vault_prompt_updated(true, pos_b)
	assert_eq(hud.update_process_state_calls, 2, "Moved target position must update HUD state.")

	# Become unavailable: should update once, then no-op on repeats
	hud._on_vault_prompt_updated(false, Vector3.ZERO)
	assert_eq(hud.update_process_state_calls, 3, "Becoming unavailable must update process state.")
	assert_false(hud.is_processing())

	for _i: int in range(5):
		hud._on_vault_prompt_updated(false, Vector3.ZERO)
	assert_eq(hud.update_process_state_calls, 3, "Repeated false updates after hiding must no-op.")


## Verifies try_vault() scans immediately between throttled ticks and respects edge cases.
func test_try_vault_responsiveness_and_edge_cases() -> void:
	# 1. Ground vault responsiveness between throttled ticks
	_vault_ctrl.simulate_ledge_hit = true
	_vault_ctrl.mock_physics_frame = 50
	_vault_ctrl.can_vault_current_ledge = false
	var started: bool = _vault_ctrl.try_vault(false)
	assert_true(
		started, "try_vault() must trigger an immediate scan and succeed when ledge is in front."
	)
	assert_eq(_vault_ctrl.executed_scan_count, 1, "try_vault() should execute one immediate scan.")
	assert_true(_vault_ctrl.is_vaulting, "Vault should now be active.")

	# Finish simulated vault state for next checks
	_vault_ctrl.is_vaulting = false
	_vault_ctrl.can_vault_current_ledge = false

	# 2. Disabling auto_scan (e.g. StateJibCrane) skips scanning in try_vault()
	_vault_ctrl.auto_scan = false
	_vault_ctrl.mock_physics_frame = 51
	var count_before_disabled: int = _vault_ctrl.executed_scan_count
	assert_false(
		_vault_ctrl.try_vault(false),
		"try_vault() must return false without scanning when auto_scan is disabled."
	)
	assert_eq(
		_vault_ctrl.executed_scan_count,
		count_before_disabled,
		"try_vault() must not scan when auto_scan is false."
	)

	# 3. Null player_body or camera skips scanning and returns false cleanly
	var bare_vault: SpyVaultController = SpyVaultController.new()
	add_child_autofree(bare_vault)
	assert_false(bare_vault.try_vault(false), "try_vault() with null refs must return false.")
	assert_eq(bare_vault.executed_scan_count, 0, "try_vault() with null refs must not scan.")


## Verifies typed scan constants and cached _exclude_rids reuse across scans.
func test_constants_and_exclude_rids_reuse() -> void:
	assert_eq(VaultController.FORWARD_SCAN_HEIGHTS, [1.5, 1.0, 0.5])
	assert_eq(VaultController.DOWNWARD_SCAN_OFFSETS, [0.15, 0.08])
	assert_eq(VaultController.SCAN_COLLISION_MASK, (1 << 0) | (1 << 2))
	assert_almost_eq(_vault_ctrl.scan_interval, 0.08, 0.0001)

	_vault_ctrl.mock_physics_frame = 1
	_vault_ctrl.process_vault_scan(2.1)
	assert_eq(_vault_ctrl._exclude_rids.size(), 1)
	assert_eq(_vault_ctrl._exclude_rids[0], _player_body.get_rid())

	var other_body: CharacterBody3D = CharacterBody3D.new()
	_world_root.add_child(other_body)
	_vault_ctrl.player_body = other_body
	_vault_ctrl.mock_physics_frame = 2
	_vault_ctrl.process_vault_scan(2.1)
	assert_eq(_vault_ctrl._exclude_rids.size(), 1)
	assert_eq(
		_vault_ctrl._exclude_rids[0],
		other_body.get_rid(),
		"_exclude_rids must refresh when player_body RID changes."
	)
