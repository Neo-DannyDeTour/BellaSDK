## Unit tests for the [Teleport] component verifying transitions and audio.
class_name TestTeleport
extends GutTest

## The [Teleport] instance under test.
var _teleport: Teleport = null
## The mock player node instance.
var _player: Node3D = null
## The destination [Area3D] portal node.
var _target_portal: Area3D = null


## Creates a non-empty silent [AudioStreamWAV] so playback does not race to finish immediately.
static func _make_dummy_wav() -> AudioStreamWAV:
	var wav: AudioStreamWAV = AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = 22050
	var pcm: PackedByteArray = PackedByteArray()
	pcm.resize(22050 * 2)
	wav.data = pcm
	return wav


## Prepares test nodes and wiring before each test execution.
func before_each() -> void:
	print("TestTeleport: Setting up test environment.")
	_teleport = Teleport.new()

	var portal_sound: AudioStreamPlayer = AudioStreamPlayer.new()
	portal_sound.name = "AudioStreamPlayer"
	var dummy_stream: AudioStreamGenerator = AudioStreamGenerator.new()
	portal_sound.stream = dummy_stream
	_teleport.add_child(portal_sound)
	_teleport.portal_sound = portal_sound
	add_child_autoqfree(_teleport)

	_target_portal = Area3D.new()
	add_child_autoqfree(_target_portal)
	_target_portal.global_transform.origin = Vector3(10.0, 20.0, 30.0)

	_teleport.connect_portal = _target_portal

	_player = Node3D.new()
	_player.name = "Player"
	add_child_autoqfree(_player)
	_player.global_transform.origin = Vector3.ZERO


## Clears local instance references after each test execution.
func after_each() -> void:
	print("TestTeleport: Tearing down test environment.")
	_teleport = null
	_target_portal = null
	_player = null


## Verifies that a player body entering the portal updates position and audio.
func test_player_enters_teleport() -> void:
	print("TestTeleport: test_player_enters_teleport() called.")
	_teleport._on_body_entered(_player)

	assert_eq(
		_player.global_position,
		Vector3(10.0, 20.0, 30.0),
		"Player should be teleported to the target portal's location."
	)
	assert_true(_teleport.portal_sound.playing, "Portal sound should be playing.")


## Verifies that non-player bodies entering the portal are ignored.
func test_non_player_enters_teleport() -> void:
	print("TestTeleport: test_non_player_enters_teleport() called.")
	var other_body: Node3D = Node3D.new()
	other_body.name = "Enemy"
	add_child_autoqfree(other_body)
	other_body.global_position = Vector3.ZERO

	_teleport._on_body_entered(other_body)

	assert_eq(
		other_body.global_position, Vector3.ZERO, "Non-player entity should not be teleported."
	)
	assert_false(_teleport.portal_sound.playing, "Portal sound should not be playing.")


## Verifies that no teleportation occurs when no destination portal is bound.
func test_no_connect_portal_assigned() -> void:
	print("TestTeleport: test_no_connect_portal_assigned() called.")
	_teleport.connect_portal = null

	_teleport._on_body_entered(_player)

	assert_eq(
		_player.global_position,
		Vector3.ZERO,
		"Player should not be teleported if no connect_portal is assigned."
	)
	assert_false(
		_teleport.portal_sound.playing,
		"Portal sound should not be playing if teleportation didn't occur."
	)


## Verifies that teleportation completes even if portal_sound is unassigned.
func test_no_portal_sound_assigned() -> void:
	print("TestTeleport: test_no_portal_sound_assigned() called.")
	if is_instance_valid(_teleport.portal_sound):
		var old_sound: AudioStreamPlayer = _teleport.portal_sound
		_teleport.portal_sound = null
		_teleport.remove_child(old_sound)
		old_sound.free()

	_teleport._on_body_entered(_player)

	assert_eq(
		_player.global_position,
		Vector3(10.0, 20.0, 30.0),
		"Player should still be teleported even if portal_sound is missing."
	)


## Verifies mutually linked Teleport portals suppress immediate ping-pong and re-enable on exit.
func test_mutually_linked_portals_suppress_retrigger_until_exit() -> void:
	var portal_a: Teleport = Teleport.new()
	portal_a.name = "PortalA"
	var sound_a: AudioStreamPlayer = AudioStreamPlayer.new()
	sound_a.stream = AudioStreamGenerator.new()
	portal_a.add_child(sound_a)
	portal_a.portal_sound = sound_a
	add_child_autoqfree(portal_a)
	portal_a.global_position = Vector3(0.0, 0.0, 0.0)

	var portal_b: Teleport = Teleport.new()
	portal_b.name = "PortalB"
	var sound_b: AudioStreamPlayer = AudioStreamPlayer.new()
	sound_b.stream = AudioStreamGenerator.new()
	portal_b.add_child(sound_b)
	portal_b.portal_sound = sound_b
	add_child_autoqfree(portal_b)
	portal_b.global_position = Vector3(25.0, 0.0, 0.0)

	portal_a.connect_portal = portal_b
	portal_b.connect_portal = portal_a

	# Enter portal A -> lands at portal B
	portal_a._on_body_entered(_player)
	assert_eq(
		_player.global_position,
		portal_b.global_position,
		"Entering portal A must move player to portal B."
	)

	# Immediate overlap entry on portal B must be suppressed (no ping-pong back to portal A)
	portal_b._on_body_entered(_player)
	assert_eq(
		_player.global_position,
		portal_b.global_position,
		"Portal B must suppress immediate re-trigger so player does not loop back to portal A."
	)
	assert_false(
		portal_b.portal_sound.playing, "Suppressed destination portal must not play teleport sound."
	)

	# Exiting portal B clears suppression, allowing subsequent return travel to portal A
	portal_b._on_body_exited(_player)
	portal_b._on_body_entered(_player)
	assert_eq(
		_player.global_position,
		portal_a.global_position,
		"Re-entering portal B after exiting must teleport player back to portal A."
	)


## Verifies destination portal suppression also expires automatically after cooldown.
func test_mutually_linked_portal_suppression_clears_after_cooldown() -> void:
	var portal_a: Teleport = Teleport.new()
	add_child_autoqfree(portal_a)
	portal_a.global_position = Vector3(0.0, 0.0, 0.0)

	var portal_b: Teleport = Teleport.new()
	add_child_autoqfree(portal_b)
	portal_b.global_position = Vector3(15.0, 0.0, 0.0)

	portal_a.connect_portal = portal_b
	portal_b.connect_portal = portal_a

	portal_a._on_body_entered(_player)
	assert_eq(_player.global_position, portal_b.global_position)

	# Re-suppress with a short test cooldown to verify timer expiry without slow test waits
	portal_b.suppress_body_arrival(_player, 0.05)
	portal_b._on_body_entered(_player)
	assert_eq(
		_player.global_position,
		portal_b.global_position,
		"Portal B must remain suppressed before cooldown elapses."
	)

	await wait_seconds(0.08)
	portal_b._on_body_entered(_player)
	assert_eq(
		_player.global_position,
		portal_a.global_position,
		"Portal B must allow teleporting again after cooldown expires."
	)
