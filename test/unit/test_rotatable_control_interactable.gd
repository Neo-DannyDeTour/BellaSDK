## Unit tests for [RotatableControlInteractable] shared by [ReflectorMirror] and
## [StationaryLaserStand].
class_name TestRotatableControlInteractable
extends GutTest

const REFLECTOR_MIRROR_SCENE: PackedScene = preload("res://interactables/reflector_mirror.tscn")
const STATIONARY_LASER_STAND_SCENE: PackedScene = preload(
	"res://interactables/stationary_laser_stand.tscn"
)


## Lightweight [Player] double recording machine lock transitions without full scene setup.
class _MockControlPlayer:
	extends Player

	var machine_locked: bool = false
	var lock_history: Array[bool] = []

	func _ready() -> void:
		set_process(false)
		set_physics_process(false)

	func set_machine_lock(locked: bool) -> void:
		machine_locked = locked
		lock_history.append(locked)


## Lightweight non-[Player] [CharacterBody3D] double recording machine lock transitions.
class _MockCharacter:
	extends CharacterBody3D

	var machine_locked: bool = false
	var lock_history: Array[bool] = []

	func set_machine_lock(locked: bool) -> void:
		machine_locked = locked
		lock_history.append(locked)


## Frees test children before waiting a frame so deferred HighlightComponent cleanup completes.
func after_each() -> void:
	for child: Node in get_children():
		if child != _awaiter and is_instance_valid(child) and not child.is_queued_for_deletion():
			child.queue_free()
	await get_tree().process_frame


## Verifies both subclasses inherit [RotatableControlInteractable] and preserve scene exports.
func test_inheritance_and_scene_contracts() -> void:
	var mirror: ReflectorMirror = REFLECTOR_MIRROR_SCENE.instantiate() as ReflectorMirror
	assert_not_null(mirror)
	add_child_autofree(mirror)
	assert_true(mirror is RotatableControlInteractable)
	assert_true((mirror as Node) is AnimatableBody3D)
	assert_almost_eq(mirror.rotation_speed, 1.5, 0.001)
	assert_almost_eq(mirror.mouse_sensitivity, 0.003, 0.0001)
	assert_eq(mirror._get_pivot_node(), mirror.mirror_head)
	assert_eq(mirror._get_stance_marker(), mirror.stance_marker)

	var stand: StationaryLaserStand = (
		STATIONARY_LASER_STAND_SCENE.instantiate() as StationaryLaserStand
	)
	assert_not_null(stand)
	add_child_autofree(stand)
	assert_true(stand is RotatableControlInteractable)
	assert_almost_eq(stand.rotation_speed, 1.5, 0.001)
	assert_almost_eq(stand.mouse_sensitivity, 0.003, 0.0001)
	assert_eq(stand._get_pivot_node(), stand.turret)
	assert_eq(stand._get_stance_marker(), stand.stance_marker)


## Verifies _take_control on ReflectorMirror outside the scene tree safely skips null tweens.
func test_reflector_mirror_take_control_outside_tree_handles_null_tween() -> void:
	var mirror: ReflectorMirror = REFLECTOR_MIRROR_SCENE.instantiate() as ReflectorMirror
	assert_not_null(mirror)
	autofree(mirror)
	mirror.stance_marker = mirror.get_node("MirrorHead/StanceMarker") as Marker3D
	assert_not_null(mirror.stance_marker)
	assert_false(mirror.is_inside_tree())

	var actor: _MockCharacter = _MockCharacter.new()
	autofree(actor)

	mirror._take_control(actor)

	assert_true(mirror.is_controlled)
	assert_eq(mirror.controlling_player, actor)
	assert_true(actor.machine_locked)
	assert_null(mirror._stance_tween)
	assert_false(mirror._is_aligning)


## Verifies _take_control cleans up stale tweens when stance_marker is invalid.
func test_take_control_without_stance_marker_kills_stale_tween() -> void:
	var mirror: ReflectorMirror = REFLECTOR_MIRROR_SCENE.instantiate() as ReflectorMirror
	assert_not_null(mirror)
	add_child_autofree(mirror)

	var actor: _MockCharacter = _MockCharacter.new()
	add_child_autofree(actor)

	mirror._take_control(actor)
	assert_not_null(mirror._stance_tween)
	assert_true(mirror._stance_tween.is_valid())
	assert_true(mirror._is_aligning)

	var stale_tween: Tween = mirror._stance_tween
	mirror.stance_marker = null
	mirror._take_control(actor)

	assert_false(stale_tween.is_valid(), "Stale tween must be killed when stance_marker is null.")
	assert_false(mirror._is_aligning)


## Verifies detach cooldown gating and viewport input consumption in _unhandled_input.
func test_detach_cooldown_gating_and_input_consumption() -> void:
	var mirror: ReflectorMirror = REFLECTOR_MIRROR_SCENE.instantiate() as ReflectorMirror
	assert_not_null(mirror)
	add_child_autofree(mirror)

	var actor: _MockCharacter = _MockCharacter.new()
	add_child_autofree(actor)

	mirror.interact_with(actor)
	assert_true(mirror.is_controlled)
	assert_true(mirror.is_physics_processing())

	var detach_event: InputEventAction = InputEventAction.new()
	detach_event.action = &"ui_cancel"
	detach_event.pressed = true

	# Before DETACH_COOLDOWN_SEC elapses, detachment must be ignored.
	mirror._control_timer = RotatableControlInteractable.DETACH_COOLDOWN_SEC * 0.5
	mirror._unhandled_input(detach_event)
	assert_true(mirror.is_controlled, "Must not detach before DETACH_COOLDOWN_SEC.")

	# After DETACH_COOLDOWN_SEC elapses, detachment must release control and consume input.
	mirror._control_timer = RotatableControlInteractable.DETACH_COOLDOWN_SEC
	mirror._unhandled_input(detach_event)
	assert_false(mirror.is_controlled, "Must detach once DETACH_COOLDOWN_SEC has elapsed.")
	assert_null(mirror.controlling_player)
	assert_false(actor.machine_locked)
	assert_true(
		mirror.get_viewport().is_input_handled(),
		"Detachment via _unhandled_input must mark the input event as handled."
	)


## Verifies StationaryLaserStand uses the same _unhandled_input detach and Player gating.
func test_stationary_laser_stand_player_gating_and_unhandled_detach() -> void:
	var stand: StationaryLaserStand = (
		STATIONARY_LASER_STAND_SCENE.instantiate() as StationaryLaserStand
	)
	assert_not_null(stand)
	add_child_autofree(stand)

	var non_player: _MockCharacter = _MockCharacter.new()
	add_child_autofree(non_player)
	stand.interact_with(non_player)
	assert_false(
		stand.is_controlled, "StationaryLaserStand must reject non-Player CharacterBody3D."
	)
	assert_null(stand.controlling_player)

	var player: _MockControlPlayer = _MockControlPlayer.new()
	add_child_autofree(player)
	stand.interact_with(player)
	assert_true(stand.is_controlled, "StationaryLaserStand must accept Player instances.")
	assert_eq(stand.controlling_player, player)
	assert_true(player.machine_locked)

	var detach_event: InputEventAction = InputEventAction.new()
	detach_event.action = &"ui_cancel"
	detach_event.pressed = true

	stand._control_timer = RotatableControlInteractable.DETACH_COOLDOWN_SEC
	stand._unhandled_input(detach_event)
	assert_false(stand.is_controlled)
	assert_false(player.machine_locked)
	assert_true(stand.get_viewport().is_input_handled())


## Verifies re-attach cooldown prevents immediate re-entry and disables idle mirror physics.
func test_reattach_cooldown_and_idle_physics_disable() -> void:
	var mirror: ReflectorMirror = REFLECTOR_MIRROR_SCENE.instantiate() as ReflectorMirror
	assert_not_null(mirror)
	add_child_autofree(mirror)

	var actor: _MockCharacter = _MockCharacter.new()
	add_child_autofree(actor)

	assert_false(mirror.is_physics_processing(), "Idle ReflectorMirror should not tick physics.")

	mirror.interact_with(actor)
	assert_true(mirror.is_controlled)
	assert_true(mirror.is_physics_processing())

	mirror._release_control()
	assert_false(mirror.is_controlled)
	assert_true(
		mirror.is_physics_processing(), "Physics should remain active while cooldown ticks."
	)

	# Re-attach attempt during cooldown must be rejected.
	mirror.interact_with(actor)
	assert_false(mirror.is_controlled, "Must reject interaction during REATTACH_COOLDOWN_SEC.")

	# Advance past re-attach cooldown.
	mirror._physics_process(RotatableControlInteractable.REATTACH_COOLDOWN_SEC + 0.05)
	assert_false(
		mirror.is_physics_processing(),
		"ReflectorMirror must disable physics ticks once idle and cooldown ends."
	)

	# Re-attach should now succeed.
	mirror.interact_with(actor)
	assert_true(mirror.is_controlled)


## Verifies auto-release triggers when player moves beyond 3m (dist_sq > 9.0).
func test_auto_release_beyond_three_meters() -> void:
	var mirror: ReflectorMirror = REFLECTOR_MIRROR_SCENE.instantiate() as ReflectorMirror
	assert_not_null(mirror)
	add_child_autofree(mirror)

	var actor: _MockCharacter = _MockCharacter.new()
	add_child_autofree(actor)

	mirror.interact_with(actor)
	assert_true(mirror.is_controlled)
	assert_true(actor.machine_locked)

	var anchor_pos: Vector3 = mirror.stance_marker.global_position
	actor.global_position = anchor_pos + Vector3(2.5, 0.0, 0.0)
	mirror._check_auto_release()
	assert_true(mirror.is_controlled, "Player within 3m must remain in control.")

	actor.global_position = anchor_pos + Vector3(3.1, 0.0, 0.0)
	mirror._check_auto_release()
	assert_false(mirror.is_controlled, "Player beyond 3m must auto-release.")
	assert_null(mirror.controlling_player)
	assert_false(actor.machine_locked, "Auto-release must unlock player via set_machine_lock.")
