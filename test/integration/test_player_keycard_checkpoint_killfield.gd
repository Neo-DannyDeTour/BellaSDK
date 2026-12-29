## Cross-system integration tests for keycards, locks, checkpoints, and killfield respawn.
class_name TestPlayerKeycardCheckpointKillfield
extends GutTest


## Minimal player actor recording [method teleport_to] calls from [Killfield].
class MockTeleportPlayer:
	extends CharacterBody3D

	## Mirrors player noclip flag checked by [Checkpoint] and [Killfield].
	var noclip: bool = false
	## Number of times [method teleport_to] was invoked.
	var teleport_count: int = 0
	## Last destination passed to [method teleport_to].
	var last_teleport_pos: Vector3 = Vector3.ZERO

	## Teleports player to [param target_pos] and records call telemetry.
	func teleport_to(target_pos: Vector3, _fade_duration: float = 0.0) -> void:
		teleport_count += 1
		last_teleport_pos = target_pos
		global_position = target_pos


## Powered target verifying [KeycardLock] -> [OutputTransmitter3D] delivery.
class MockSecurityGate:
	extends Node3D

	## True once [method power_on] has been received.
	var is_powered: bool = false

	## Energizes the security gate.
	func power_on() -> void:
		is_powered = true


## Cached prior checkpoint position restored after each test.
var _saved_checkpoint_pos: Vector3 = Vector3.ZERO


## Resets global [KeycardSystem] and snapshots [SaveManager] checkpoint state before each test.
func before_each() -> void:
	_saved_checkpoint_pos = SaveManager.last_checkpoint_pos
	SaveManager.last_checkpoint_pos = Vector3.ZERO
	KeycardSystem.clear_inventory()


## Restores [SaveManager], clears [KeycardSystem], and resets signal watchers after each test.
func after_each() -> void:
	clear_signal_watcher()
	KeycardSystem.clear_inventory()
	SaveManager.last_checkpoint_pos = _saved_checkpoint_pos


## Verifies KeycardPickup -> KeycardSystem -> KeycardLock -> OutputTransmitter3D gate unlock.
func test_keycard_pickup_to_lock_and_transmitter_lifecycle() -> void:
	var player: MockTeleportPlayer = MockTeleportPlayer.new()
	player.name = "Player"
	player.add_to_group(&"player")
	add_child_autofree(player)

	var gate: MockSecurityGate = MockSecurityGate.new()
	gate.name = "SecurityGate"
	add_child_autofree(gate)

	var card_data: KeycardData = KeycardData.new()
	card_data.card_id = &"RED_SEC"

	var pickup: KeycardPickup = KeycardPickup.new()
	pickup.name = "RedKeycardPickup"
	pickup.card_data = card_data
	var pickup_interact: InteractComponent = InteractComponent.new()
	pickup_interact.name = "InteractComponent"
	pickup.add_child(pickup_interact)
	pickup.interact_component = pickup_interact
	add_child_autofree(pickup)

	var lock: KeycardLock = KeycardLock.new()
	lock.name = "RedKeycardLock"
	lock.required_card_id = &"RED_SEC"
	var lock_interact: InteractComponent = InteractComponent.new()
	lock_interact.name = "InteractComponent"
	lock.add_child(lock_interact)
	lock.interact_component = lock_interact
	var tx: OutputTransmitter3D = OutputTransmitter3D.new()
	tx.name = "OutputTransmitter3D"
	lock.add_child(tx)
	lock.output_transmitter = tx
	lock.transmitter_targets = [gate]
	var status_label: Label3D = Label3D.new()
	status_label.name = "StatusLabel"
	lock.add_child(status_label)
	lock.status_label = status_label
	add_child_autofree(lock)

	watch_signals(Events)
	watch_signals(KeycardSystem)
	watch_signals(lock)

	# Attempting to unlock without keycard must deny access and keep gate unpowered.
	lock_interact.interact_with(player)
	assert_false(gate.is_powered, "Lock must not energize gate without keycard.")
	assert_signal_not_emitted(lock, "access_granted")
	assert_eq(lock.state_indicator_label.text, KeycardLock.STATE_TEXT_LOCKED)

	# Picking up keycard registers clearance in KeycardSystem and broadcasts event.
	pickup_interact.interact_with(player)
	assert_true(KeycardSystem.has_card(&"RED_SEC"), "KeycardSystem must store collected card.")
	assert_signal_emitted_with_parameters(Events, "keycard_collected", [&"RED_SEC"])
	assert_signal_emitted_with_parameters(KeycardSystem, "card_picked_up", [&"RED_SEC"])

	# Presenting keycard consumes it, emits access_granted, and powers the gate.
	lock_interact.interact_with(player)
	assert_false(KeycardSystem.has_card(&"RED_SEC"), "Unlocking must consume required card.")
	assert_signal_emitted_with_parameters(KeycardSystem, "card_used", [&"RED_SEC"])
	assert_signal_emitted(lock, "access_granted")
	assert_true(gate.is_powered, "Unlocked KeycardLock must power target via OutputTransmitter3D.")
	assert_eq(lock.state_indicator_label.text, KeycardLock.STATE_TEXT_UNLOCKED)


## Verifies Checkpoint activation, prior checkpoint deactivation, and Killfield respawn + noclip.
func test_checkpoint_activation_and_killfield_respawn_lifecycle() -> void:
	var player: MockTeleportPlayer = MockTeleportPlayer.new()
	player.name = "Player"
	player.add_to_group(&"player")
	player.add_to_group(&"Player")
	add_child_autofree(player)

	var cp_a: Checkpoint = Checkpoint.new()
	cp_a.name = "CheckpointA"
	add_child_autofree(cp_a)
	cp_a.global_position = Vector3(4.0, 1.0, -6.0)

	var cp_b: Checkpoint = Checkpoint.new()
	cp_b.name = "CheckpointB"
	add_child_autofree(cp_b)
	cp_b.global_position = Vector3(12.0, 2.0, -14.0)

	var killfield: Killfield = Killfield.new()
	killfield.name = "PitKillfield"
	killfield.spawn_height_offset = 1.5
	add_child_autofree(killfield)

	# Noclip player must not activate checkpoints.
	player.noclip = true
	cp_a._on_body_entered(player)
	assert_false(cp_a.is_activated, "Noclip player must not activate checkpoint.")
	assert_eq(SaveManager.last_checkpoint_pos, Vector3.ZERO)

	# Normal player activates CheckpointA, then CheckpointB deactivates CheckpointA.
	player.noclip = false
	cp_a._on_body_entered(player)
	assert_true(cp_a.is_activated)
	assert_eq(SaveManager.last_checkpoint_pos, cp_a.global_position)

	cp_b._on_body_entered(player)
	assert_true(cp_b.is_activated)
	assert_false(cp_a.is_activated, "Activating a newer checkpoint must deactivate earlier ones.")
	assert_eq(SaveManager.last_checkpoint_pos, cp_b.global_position)

	# Entering Killfield teleports player to active checkpoint + spawn_height_offset.
	killfield._on_body_entered(player)
	assert_eq(player.teleport_count, 1, "Killfield must teleport player to active checkpoint.")
	assert_eq(
		player.last_teleport_pos,
		cp_b.global_position + Vector3(0.0, 1.5, 0.0),
	)

	# Noclip player is immune to Killfield respawn.
	player.noclip = true
	killfield._on_body_entered(player)
	assert_eq(player.teleport_count, 1, "Killfield must ignore noclip player.")
