## Regression tests verifying SceneTreeTimer callbacks exit cleanly on node teardown.
class_name TestTimerTeardown
extends GutTest

## HighlightComponent script loaded for LogicButton teardown tests.
const HIGHLIGHT_COMPONENT_SCRIPT: GDScript = preload("res://environment/highlight_component.gd")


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
