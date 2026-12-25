## Regression tests verifying SceneTreeTimer callbacks exit cleanly on node teardown.
class_name TestTimerTeardown
extends GutTest

## HighlightComponent script loaded for LogicButton teardown tests.
const HIGHLIGHT_COMPONENT_SCRIPT: GDScript = preload("res://environment/highlight_component.gd")


## Lightweight [Player] stub for WakeUpTrigger lifecycle tests.
class _MockWakeUpPlayer:
	extends Player

	## No-op override preventing full player subsystem initialization during unit tests.
	func _ready() -> void:
		pass

	## No-op override avoiding per-frame locomotion work during unit tests.
	func _physics_process(_delta: float) -> void:
		pass

	## No-op override avoiding per-frame visual updates during unit tests.
	func _process(_delta: float) -> void:
		pass


## Resets global timing state before each test case.
func before_each() -> void:
	get_tree().paused = false
	Engine.time_scale = 1.0


## Restores global timing state after each test case.
func after_each() -> void:
	get_tree().paused = false
	Engine.time_scale = 1.0


## Verifies SpikeTrap._on_spikes_fully_extended exits cleanly if freed before return_delay expires.
func test_spike_trap_extended_freed_before_timeout() -> void:
	var trap: SpikeTrap = SpikeTrap.new()
	trap.return_delay = 0.2
	var spike_body: AnimatableBody3D = AnimatableBody3D.new()
	trap.add_child(spike_body)
	trap.spike_body = spike_body
	add_child(trap)
	await get_tree().process_frame

	trap._is_triggered = true
	trap._on_spikes_fully_extended()
	trap.queue_free()

	await get_tree().create_timer(0.25).timeout
	await get_tree().process_frame

	assert_false(is_instance_valid(trap), "SpikeTrap should be freed cleanly without timer errors.")


## Verifies SpikeTrap._on_body_exited exits cleanly if freed before 0.2s retract timer expires.
func test_spike_trap_body_exited_freed_before_timeout() -> void:
	Engine.time_scale = 10.0
	var trap: SpikeTrap = SpikeTrap.new()
	var spike_body: AnimatableBody3D = AnimatableBody3D.new()
	trap.add_child(spike_body)
	trap.spike_body = spike_body
	add_child(trap)
	await get_tree().process_frame

	var mock_player: CharacterBody3D = CharacterBody3D.new()
	mock_player.add_to_group(&"player")
	add_child_autofree(mock_player)

	trap._is_triggered = true
	trap._players_in_zone = 1
	trap._on_body_exited(mock_player)
	trap.queue_free()

	await get_tree().create_timer(0.3).timeout
	await get_tree().process_frame

	assert_false(
		is_instance_valid(trap), "SpikeTrap exit timer should complete cleanly after queue_free."
	)


## Verifies SpikeTrap._try_retract exits safely if spike_body is freed before retraction.
func test_spike_trap_retract_skips_when_spike_body_freed() -> void:
	var trap: SpikeTrap = SpikeTrap.new()
	trap.return_delay = 0.05
	var spike_body: AnimatableBody3D = AnimatableBody3D.new()
	trap.add_child(spike_body)
	trap.spike_body = spike_body
	add_child_autofree(trap)
	await get_tree().process_frame

	trap._is_triggered = true
	trap._on_spikes_fully_extended()
	spike_body.queue_free()

	await get_tree().create_timer(0.1).timeout
	await get_tree().process_frame

	assert_false(
		trap._is_retracting, "SpikeTrap must not enter retracting state with freed spike_body."
	)


## Verifies SupplyShell.trigger_drop exits cleanly if freed before drop_delay expires.
func test_supply_shell_drop_freed_before_timeout() -> void:
	var shell: SupplyShell = SupplyShell.new()
	shell.drop_delay = 0.05
	add_child(shell)
	await get_tree().process_frame

	shell.trigger_drop()
	shell.queue_free()

	await get_tree().create_timer(0.1).timeout
	await get_tree().process_frame

	assert_false(
		is_instance_valid(shell), "SupplyShell should be freed cleanly without drop timer errors."
	)


## Verifies SupplyShell._on_touchdown smoke timer exits cleanly if freed before timeout.
func test_supply_shell_touchdown_smoke_freed_before_timeout() -> void:
	var shell: SupplyShell = SupplyShell.new()
	shell.landing_smoke_duration = 0.05
	shell.ammo_spawn_count = 0
	shell.trigger_shockwave_effect = false
	var smoke: GPUParticles3D = GPUParticles3D.new()
	shell.add_child(smoke)
	shell.landing_smoke = smoke
	add_child(shell)
	await get_tree().process_frame

	shell._on_touchdown()
	shell.queue_free()

	await get_tree().create_timer(0.1).timeout
	await get_tree().process_frame

	assert_false(
		is_instance_valid(shell), "SupplyShell touchdown smoke timer should exit cleanly on free."
	)


## Creates a minimal DoorInteract hierarchy with expected @onready child nodes.
func _create_door_interact() -> DoorInteract:
	var door: DoorInteract = DoorInteract.new()
	var body: AnimatableBody3D = AnimatableBody3D.new()
	body.name = "AnimatableBody3D"
	var anim_player: AnimationPlayer = AnimationPlayer.new()
	anim_player.name = "AnimationPlayer"
	var anim_lib: AnimationLibrary = AnimationLibrary.new()
	anim_lib.add_animation(&"open", Animation.new())
	anim_player.add_animation_library(&"", anim_lib)
	body.add_child(anim_player)
	door.add_child(body)
	var close_timer: Timer = Timer.new()
	close_timer.name = "Timer"
	door.add_child(close_timer)
	return door


## Verifies DoorInteract.toggle_open and _on_timer_timeout exit cleanly when freed before timeout.
func test_door_interact_freed_before_timeout() -> void:
	Engine.time_scale = 20.0
	var door_a: DoorInteract = _create_door_interact()
	add_child(door_a)
	var door_b: DoorInteract = _create_door_interact()
	door_b.open = true
	add_child(door_b)
	await get_tree().process_frame

	door_a.toggle_open()
	door_b._on_timer_timeout()
	door_a.queue_free()
	door_b.queue_free()

	await get_tree().create_timer(1.2).timeout
	await get_tree().process_frame

	assert_false(is_instance_valid(door_a), "DoorInteract toggle_open timer should exit cleanly.")
	assert_false(is_instance_valid(door_b), "DoorInteract auto-close timer should exit cleanly.")


## Verifies DoorInteract removed from tree during cooldown does not remain stuck on re-entry.
func test_door_interact_removed_from_tree_resets_cooldown() -> void:
	Engine.time_scale = 20.0
	var door: DoorInteract = _create_door_interact()
	add_child_autofree(door)
	await get_tree().process_frame

	door.toggle_open()
	assert_true(door.is_on_cooldown, "DoorInteract should enter cooldown when toggled in tree.")

	remove_child(door)
	assert_false(
		door.is_on_cooldown, "DoorInteract should clear cooldown upon leaving the scene tree."
	)

	await get_tree().create_timer(1.2).timeout
	await get_tree().process_frame

	add_child(door)
	assert_false(
		door.is_on_cooldown, "DoorInteract must not be stuck in cooldown after re-entering tree."
	)


## Verifies WakeUpTrigger._dispatch_intro_text does not emit Events signal if freed before timeout.
func test_wake_up_trigger_freed_before_timeout_does_not_emit() -> void:
	var trigger: WakeUpTrigger = WakeUpTrigger.new()
	trigger.intro_text = "Wake up test"
	trigger.text_delay = 0.05
	add_child(trigger)
	await get_tree().process_frame

	watch_signals(Events)
	trigger._dispatch_intro_text()
	trigger.queue_free()

	await get_tree().create_timer(0.1).timeout
	await get_tree().process_frame

	assert_signal_not_emitted(
		Events,
		"wake_up_text_requested",
		"Freed WakeUpTrigger must not emit wake_up_text_requested."
	)


## Verifies WakeUpTrigger removed from tree before timeout does not emit Events signal.
func test_wake_up_trigger_removed_from_tree_does_not_emit() -> void:
	var trigger: WakeUpTrigger = WakeUpTrigger.new()
	trigger.intro_text = "Wake up removed"
	trigger.text_delay = 0.05
	add_child_autofree(trigger)
	await get_tree().process_frame

	watch_signals(Events)
	trigger._dispatch_intro_text()
	remove_child(trigger)

	await get_tree().create_timer(0.1).timeout
	await get_tree().process_frame

	assert_signal_not_emitted(
		Events,
		"wake_up_text_requested",
		"Removed WakeUpTrigger must not emit wake_up_text_requested."
	)


## Verifies PuzzleSocket.unplug and _trigger_delayed_snap exit cleanly when freed before completion.
func test_puzzle_socket_freed_before_timeout_and_physics_frame() -> void:
	Engine.time_scale = 20.0
	var socket: PuzzleSocket = PuzzleSocket.new()
	var snap: Marker3D = Marker3D.new()
	snap.name = "Marker3D"
	socket.add_child(snap)
	socket.snap_position = snap
	add_child(socket)

	var plug: RigidBody3D = RigidBody3D.new()
	plug.add_to_group("plug")
	add_child_autofree(plug)
	await get_tree().process_frame

	socket.plug_in(plug)
	socket.unplug()
	socket.queue_free()

	await get_tree().physics_frame
	await get_tree().create_timer(1.2).timeout
	await get_tree().process_frame

	assert_false(
		is_instance_valid(socket),
		"PuzzleSocket delayed snap and cooldown timer should exit cleanly after queue_free."
	)


## Verifies PuzzleSocket removed from tree during cooldown does not remain stuck on re-entry.
func test_puzzle_socket_removed_from_tree_resets_cooldown() -> void:
	Engine.time_scale = 20.0
	var socket: PuzzleSocket = PuzzleSocket.new()
	add_child_autofree(socket)
	var plug: RigidBody3D = RigidBody3D.new()
	add_child_autofree(plug)
	await get_tree().process_frame

	socket.plug_in(plug)
	socket.unplug()
	assert_true(socket.is_cooling_down, "PuzzleSocket should be cooling down after unplug.")

	remove_child(socket)
	assert_false(
		socket.is_cooling_down, "PuzzleSocket should clear cooldown upon leaving the scene tree."
	)

	await get_tree().create_timer(1.2).timeout
	await get_tree().process_frame

	add_child(socket)
	assert_false(socket.is_cooling_down, "PuzzleSocket must not be stuck in cooldown on re-entry.")


## Verifies CrabShell.trigger_drop exits cleanly if freed before drop_delay expires.
func test_crab_shell_drop_freed_before_timeout() -> void:
	var shell: CrabShell = CrabShell.new()
	shell.drop_delay = 0.05
	add_child(shell)
	await get_tree().process_frame

	shell.trigger_drop()
	shell.queue_free()

	await get_tree().create_timer(0.1).timeout
	await get_tree().process_frame

	assert_false(
		is_instance_valid(shell), "CrabShell drop timer should exit cleanly after queue_free."
	)


## Verifies PhysicsCurtain.tug_curtain exits cleanly if freed before 0.5s timer expires.
func test_curtain_tug_freed_before_timeout() -> void:
	Engine.time_scale = 10.0
	var curtain: PhysicsCurtain = PhysicsCurtain.new()
	curtain.mesh = PlaneMesh.new()
	curtain.default_stiffness = 0.6
	add_child(curtain)
	await get_tree().process_frame

	curtain.tug_curtain(1.0)
	curtain.queue_free()

	await get_tree().create_timer(0.7).timeout
	await get_tree().process_frame

	assert_false(
		is_instance_valid(curtain), "PhysicsCurtain tug timer should exit cleanly on free."
	)


## Verifies PhysicsCurtain.tug_curtain exits cleanly if removed from tree before 0.5s timeout.
func test_curtain_removed_from_tree_before_timeout() -> void:
	Engine.time_scale = 10.0
	var curtain: PhysicsCurtain = PhysicsCurtain.new()
	curtain.mesh = PlaneMesh.new()
	curtain.default_stiffness = 0.6
	add_child_autofree(curtain)
	await get_tree().process_frame

	curtain.tug_curtain(1.0)
	assert_almost_eq(curtain.linear_stiffness, 0.1, 0.001, "Tug should lower linear_stiffness.")

	remove_child(curtain)

	await get_tree().create_timer(0.7).timeout
	await get_tree().process_frame

	assert_false(
		curtain.is_inside_tree(), "Removed PhysicsCurtain timer should exit cleanly off-tree."
	)


## Verifies LogicButton._on_interact exits cleanly if freed before 1.0s cooldown expires.
func test_logic_button_freed_before_timeout() -> void:
	Engine.time_scale = 20.0
	var button: LogicButton = LogicButton.new()
	var pressable: Node3D = Node3D.new()
	button.add_child(pressable)
	button.pressable_part = pressable
	var highlight_comp: HighlightComponent = HIGHLIGHT_COMPONENT_SCRIPT.new() as HighlightComponent
	highlight_comp.name = "HighlightComponent"
	button.add_child(highlight_comp)
	add_child(button)

	var mock_player: CharacterBody3D = CharacterBody3D.new()
	add_child_autofree(mock_player)
	await get_tree().process_frame

	button._on_interact(mock_player)
	button.queue_free()

	await get_tree().create_timer(1.2).timeout
	await get_tree().process_frame

	assert_false(
		is_instance_valid(button), "LogicButton cooldown timer should exit cleanly on free."
	)


## Verifies LogicButton removed from tree during cooldown does not remain stuck on re-entry.
func test_logic_button_removed_from_tree_resets_can_press() -> void:
	Engine.time_scale = 20.0
	var button: LogicButton = LogicButton.new()
	var pressable: Node3D = Node3D.new()
	button.add_child(pressable)
	button.pressable_part = pressable
	var highlight_comp: HighlightComponent = HIGHLIGHT_COMPONENT_SCRIPT.new() as HighlightComponent
	highlight_comp.name = "HighlightComponent"
	button.add_child(highlight_comp)
	add_child_autofree(button)

	var mock_player: CharacterBody3D = CharacterBody3D.new()
	add_child_autofree(mock_player)
	await get_tree().process_frame

	button._on_interact(mock_player)
	assert_false(button.can_press, "LogicButton should disable can_press during cooldown.")

	remove_child(button)
	assert_true(
		button.can_press, "LogicButton should restore can_press upon leaving the scene tree."
	)

	await get_tree().create_timer(1.2).timeout
	await get_tree().process_frame

	add_child(button)
	assert_true(button.can_press, "LogicButton must remain pressable after re-entering tree.")


## Builds a minimal [DoorSlide] hierarchy with a timed Open animation and 1.5s CloseTimer.
func _create_door_slide(anim_length: float = 0.05) -> DoorSlide:
	var door: DoorSlide = DoorSlide.new()
	var anim_player: AnimationPlayer = AnimationPlayer.new()
	anim_player.name = "Anim"
	var anim_lib: AnimationLibrary = AnimationLibrary.new()
	var open_anim: Animation = Animation.new()
	open_anim.length = anim_length
	anim_lib.add_animation(&"Open", open_anim)
	anim_player.add_animation_library(&"", anim_lib)
	door.add_child(anim_player)

	var close_timer: Timer = Timer.new()
	close_timer.name = "CloseTimer"
	close_timer.wait_time = 1.5
	close_timer.one_shot = true
	door.add_child(close_timer)
	return door


## Verifies WakeUpTrigger removed before player spawns emits zero errors and releases lock.
func test_wake_up_trigger_removed_before_player_spawns_releases_lock() -> void:
	watch_signals(Events)
	var trigger: WakeUpTrigger = WakeUpTrigger.new()
	trigger.trigger_on_start = true
	add_child_autofree(trigger)
	await get_tree().process_frame

	assert_true(
		Events.player_camera_registered.is_connected(trigger._on_player_camera_registered),
		"WakeUpTrigger should listen for player_camera_registered when no player exists yet."
	)
	assert_signal_emitted_with_parameters(Events, "player_cinematic_lock_requested", [true], 0)

	remove_child(trigger)
	await get_tree().process_frame

	assert_false(
		Events.player_camera_registered.is_connected(trigger._on_player_camera_registered),
		"WakeUpTrigger must disconnect player_camera_registered on _exit_tree."
	)
	assert_signal_emitted_with_parameters(Events, "player_cinematic_lock_requested", [false], 1)
	assert_signal_emitted_with_parameters(
		Events, "screen_blackout_instant_requested", [false, 0.0, trigger.fade_color], 1
	)


## Verifies WakeUpTrigger hands off to wake-up sequence when player_camera_registered fires.
func test_wake_up_trigger_starts_sequence_on_camera_registration() -> void:
	var trigger: WakeUpTrigger = WakeUpTrigger.new()
	trigger.trigger_on_start = true
	trigger.eye_open_duration = 0.05
	trigger.blur_clear_duration = 0.05
	trigger.look_up_duration = 0.05
	trigger.gaze_hold_duration = 0.02
	trigger.stand_up_duration = 0.05
	add_child_autofree(trigger)
	await get_tree().process_frame

	var player: _MockWakeUpPlayer = _MockWakeUpPlayer.new()
	player.add_to_group(&"player")
	var cam: Camera3D = Camera3D.new()
	cam.position = Vector3(0.0, 1.6, 0.0)
	cam.rotation_degrees = Vector3(0.0, 15.0, 0.0)
	player.add_child(cam)
	add_child_autofree(player)

	Events.player_camera_registered.emit(cam)
	await get_tree().process_frame

	assert_true(
		trigger._has_triggered,
		"WakeUpTrigger should trigger once Events.player_camera_registered fires."
	)
	assert_false(
		Events.player_camera_registered.is_connected(trigger._on_player_camera_registered),
		"WakeUpTrigger should disconnect player_camera_registered after handoff."
	)
	assert_not_null(trigger._seq_tween, "WakeUpTrigger should create sequence tween on handoff.")
	assert_true(
		trigger._seq_tween.is_valid(), "Sequence tween should be active after camera registration."
	)


## Verifies WakeUpTrigger releases lock and clears blackout when player wait timeout expires.
func test_wake_up_trigger_player_wait_timeout_releases_lock() -> void:
	watch_signals(Events)
	var trigger: WakeUpTrigger = WakeUpTrigger.new()
	trigger.trigger_on_start = true
	trigger._player_wait_timeout = 0.05
	add_child_autofree(trigger)
	await get_tree().process_frame

	await get_tree().create_timer(0.1).timeout
	await get_tree().process_frame

	assert_false(
		Events.player_camera_registered.is_connected(trigger._on_player_camera_registered),
		"WakeUpTrigger should disconnect player_camera_registered after wait timeout."
	)
	assert_signal_emitted_with_parameters(Events, "player_cinematic_lock_requested", [false], 1)
	assert_signal_emitted_with_parameters(
		Events, "screen_blackout_instant_requested", [false, 0.0, trigger.fade_color], 1
	)


## Verifies WakeUpTrigger handles a player with no Camera3D child and still releases the lock.
func test_wake_up_trigger_missing_camera_fallback_releases_lock() -> void:
	Engine.time_scale = 20.0
	watch_signals(Events)
	var trigger: WakeUpTrigger = WakeUpTrigger.new()
	trigger.eye_open_duration = 0.05
	trigger.blur_clear_duration = 0.05
	trigger.look_up_duration = 0.05
	trigger.gaze_hold_duration = 0.02
	trigger.stand_up_duration = 0.05
	add_child_autofree(trigger)

	var player: _MockWakeUpPlayer = _MockWakeUpPlayer.new()
	add_child_autofree(player)
	await get_tree().process_frame

	trigger._prepare_lying_pose(player)
	trigger._start_sequence(player)
	assert_null(trigger._active_camera, "Player without Camera3D should leave _active_camera null.")
	assert_not_null(trigger._seq_tween, "Sequence tween should still run without a camera.")

	await get_tree().create_timer(1.0).timeout
	await get_tree().process_frame

	assert_signal_emitted_with_parameters(Events, "player_cinematic_lock_requested", [false], 1)


## Verifies mid-sequence teardown kills tween, restores camera transforms, and releases lock.
func test_wake_up_trigger_mid_sequence_teardown_restores_camera_and_releases_lock() -> void:
	watch_signals(Events)
	var trigger: WakeUpTrigger = WakeUpTrigger.new()
	add_child_autofree(trigger)

	var player: _MockWakeUpPlayer = _MockWakeUpPlayer.new()
	var cam: Camera3D = Camera3D.new()
	var default_pos: Vector3 = Vector3(0.0, 1.65, 0.0)
	var default_rot: Vector3 = Vector3(0.0, 22.0, 0.0)
	cam.position = default_pos
	cam.rotation_degrees = default_rot
	player.add_child(cam)
	add_child_autofree(player)
	await get_tree().process_frame

	trigger._prepare_lying_pose(player)
	trigger._start_sequence(player)
	var active_tween: Tween = trigger._seq_tween
	assert_not_null(active_tween, "Active sequence tween should exist mid-sequence.")
	assert_true(active_tween.is_valid(), "Sequence tween should be valid before teardown.")
	assert_ne(cam.rotation_degrees, default_rot, "Camera should be tilted in lying pose.")

	remove_child(trigger)
	await get_tree().process_frame

	assert_false(active_tween.is_valid(), "Teardown must kill _seq_tween.")
	assert_almost_eq(cam.position.x, default_pos.x, 0.001)
	assert_almost_eq(cam.position.y, default_pos.y, 0.001)
	assert_almost_eq(cam.position.z, default_pos.z, 0.001)
	assert_almost_eq(cam.rotation_degrees.x, default_rot.x, 0.001)
	assert_almost_eq(cam.rotation_degrees.y, default_rot.y, 0.001)
	assert_almost_eq(cam.rotation_degrees.z, default_rot.z, 0.001)
	assert_signal_emitted_with_parameters(Events, "player_cinematic_lock_requested", [false], 1)
	assert_signal_emitted_with_parameters(
		Events, "screen_blackout_instant_requested", [false, 0.0, trigger.fade_color], 1
	)


## Verifies DoorSlide waits the full 1.5s CloseTimer delay before closing after player exit.
func test_door_slide_waits_close_timer_delay_before_closing() -> void:
	Engine.time_scale = 10.0
	var door: DoorSlide = _create_door_slide(0.05)
	add_child_autofree(door)
	var player: CharacterBody3D = CharacterBody3D.new()
	player.add_to_group(&"player")
	add_child_autofree(player)
	await get_tree().process_frame

	door._on_detector_body_entered(player)
	assert_true(door.is_moving, "DoorSlide should enter OPENING state on player entry.")
	assert_true(door.player_detected, "DoorSlide should record player_detected on entry.")

	await door.anim_player.animation_finished
	await get_tree().process_frame
	assert_true(door.is_open, "DoorSlide should reach OPEN after Open animation finishes.")
	assert_false(door.is_moving, "DoorSlide should not be moving once OPEN.")

	door._on_detector_body_exited(player)
	assert_false(door.player_detected, "Exiting detector should clear player_detected.")
	assert_true(door.is_open, "DoorSlide must stay open immediately after player exits.")
	assert_false(door.is_moving, "DoorSlide must not slam shut immediately on exit.")
	assert_false(door.close_timer.is_stopped(), "CloseTimer must be running after player exits.")
	assert_almost_eq(door.close_timer.wait_time, 1.5, 0.001, "CloseTimer wait_time must be 1.5s.")

	await get_tree().create_timer(0.5).timeout
	assert_true(door.is_open, "DoorSlide must remain open before 1.5s CloseTimer finishes.")
	assert_false(door.is_moving, "DoorSlide must not start closing before 1.5s elapses.")

	await door.close_timer.timeout
	assert_true(door.is_moving, "DoorSlide should start closing once CloseTimer finishes.")
	assert_false(door.is_open, "DoorSlide should leave OPEN state once closing starts.")

	await door.anim_player.animation_finished
	await get_tree().process_frame
	assert_false(door.is_open, "DoorSlide should be closed after close animation ends.")
	assert_false(door.is_moving, "DoorSlide should settle in CLOSED after close animation ends.")


## Verifies re-entering DoorSlide detector before CloseTimer expires cancels close and stays open.
func test_door_slide_rapid_reentry_cancels_close_timer() -> void:
	Engine.time_scale = 10.0
	var door: DoorSlide = _create_door_slide(0.05)
	add_child_autofree(door)
	var player: CharacterBody3D = CharacterBody3D.new()
	player.add_to_group(&"player")
	add_child_autofree(player)
	await get_tree().process_frame

	door._on_detector_body_entered(player)
	await door.anim_player.animation_finished
	await get_tree().process_frame
	assert_true(door.is_open, "DoorSlide should be OPEN before exit.")

	door._on_detector_body_exited(player)
	assert_false(door.close_timer.is_stopped(), "CloseTimer should start on exit.")

	await get_tree().create_timer(0.5).timeout
	door._on_detector_body_entered(player)
	assert_true(door.close_timer.is_stopped(), "Re-entering detector must cancel CloseTimer.")
	assert_true(door.player_detected, "Re-entering detector must restore player_detected.")

	await get_tree().create_timer(1.6).timeout
	await get_tree().process_frame
	assert_true(door.is_open, "DoorSlide must remain open after CloseTimer cancellation.")
	assert_false(door.is_moving, "DoorSlide must not close after re-entry canceled the timer.")


## Verifies re-entering DoorSlide while closing queues pending_open and reopens after close.
func test_door_slide_reentry_while_closing_reopens_door() -> void:
	Engine.time_scale = 10.0
	var door: DoorSlide = _create_door_slide(0.08)
	add_child_autofree(door)
	var player: CharacterBody3D = CharacterBody3D.new()
	player.add_to_group(&"player")
	add_child_autofree(player)
	await get_tree().process_frame

	door._on_detector_body_entered(player)
	await door.anim_player.animation_finished
	await get_tree().process_frame
	door._on_detector_body_exited(player)
	await door.close_timer.timeout
	assert_true(door.is_moving, "DoorSlide should be CLOSING after CloseTimer expires.")

	door._on_detector_body_entered(player)
	assert_true(door.pending_open, "Re-entering while CLOSING should set pending_open.")

	await door.anim_player.animation_finished
	assert_true(door.is_moving, "DoorSlide should transition to OPENING when close finishes.")
	await door.anim_player.animation_finished
	await get_tree().process_frame
	assert_true(door.is_open, "DoorSlide should finish reopened after pending_open.")
	assert_false(door.is_moving, "DoorSlide should not be moving after reopening completes.")
	assert_false(door.pending_open, "DoorSlide should clear pending_open once reopened.")


## Verifies removing and freeing DoorSlide mid-animation resets motion flags with zero errors.
func test_door_slide_mid_animation_teardown_resets_state() -> void:
	Engine.time_scale = 10.0
	var door_removed: DoorSlide = _create_door_slide(0.3)
	add_child_autofree(door_removed)
	var door_freed: DoorSlide = _create_door_slide(0.3)
	add_child(door_freed)
	var player: CharacterBody3D = CharacterBody3D.new()
	player.add_to_group(&"player")
	add_child_autofree(player)
	await get_tree().process_frame

	door_removed._on_detector_body_entered(player)
	door_freed._on_detector_body_entered(player)
	assert_true(door_removed.is_moving, "DoorSlide should be moving while opening.")
	assert_true(door_freed.is_moving, "DoorSlide should be moving while opening.")

	remove_child(door_removed)
	door_freed.queue_free()

	assert_false(door_removed.is_moving, "Removing DoorSlide must clear is_moving.")
	assert_false(door_removed.is_open, "Removing DoorSlide while opening must reset is_open.")
	assert_false(door_removed.player_detected, "Removing DoorSlide must clear player_detected.")
	assert_false(door_removed.pending_open, "Removing DoorSlide must clear pending_open.")
	assert_true(door_removed.close_timer.is_stopped(), "Removing DoorSlide must stop CloseTimer.")

	await get_tree().create_timer(0.5).timeout
	await get_tree().process_frame
	assert_false(is_instance_valid(door_freed), "Freed DoorSlide should clean up with zero errors.")
