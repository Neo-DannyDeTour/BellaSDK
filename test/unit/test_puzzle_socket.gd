## Unit tests verifying PuzzleSocket plug-in, unplug, and power source logic.
class_name TestPuzzleSocket
extends GutTest

## The [PuzzleSocket] instance under test.
var socket: PuzzleSocket = null

## Mock plug node to test insertion logic.
var mock_plug: RigidBody3D = null


## Prepares mock dependencies and socket instance before each test.
func before_each() -> void:
	print("TestPuzzleSocket: before_each() setup started.")

	socket = PuzzleSocket.new()

	var mock_snap: Marker3D = Marker3D.new()
	mock_snap.name = "Marker3D"
	socket.add_child(mock_snap)
	socket.snap_position = mock_snap

	var mock_trigger: Area3D = Area3D.new()
	mock_trigger.name = "PlugTriggerArea"
	socket.add_child(mock_trigger)
	socket.plug_trigger_area = mock_trigger

	add_child_autofree(socket)

	mock_plug = RigidBody3D.new()
	mock_plug.add_to_group("plug")
	add_child_autofree(mock_plug)
	await get_tree().process_frame


## Validates socket powering on when plug is inserted.
func test_plug_in() -> void:
	print("TestPuzzleSocket: test_plug_in() called.")
	watch_signals(socket)

	socket.can_be_unplugged = true
	socket.is_power_source = false
	socket.requires_power_link = false

	socket.plug_in(mock_plug)

	assert_true(socket.is_powered, "Socket should be powered after plug inserted.")
	assert_eq(socket.current_plug, mock_plug, "Current plug should match mock.")
	assert_signal_emitted(socket, "socket_powered_on", "Should emit socket_powered_on signal.")


## Validates socket unpowering and clearing plug reference.
func test_unplug() -> void:
	print("TestPuzzleSocket: test_unplug() called.")
	socket.can_be_unplugged = true
	socket.plug_in(mock_plug)

	watch_signals(socket)

	socket.unplug()

	assert_false(socket.is_powered, "Socket should not be powered after unplug.")
	assert_null(socket.current_plug, "Socket should clear plug reference.")


## Validates border_mode shader parameter transitions across socket power states.
func test_border_ring_mode_transitions() -> void:
	var ring: MeshInstance3D = MeshInstance3D.new()
	ring.name = "BorderRingMesh"
	socket.add_child(ring)
	socket.border_ring_mesh = ring

	socket.is_power_source = false
	socket._update_border_ring_visual()
	assert_eq(
		ring.get_instance_shader_parameter(&"border_mode"),
		PuzzleSocket.BORDER_MODE_UNPOWERED,
		"Unpowered socket should use border mode 1."
	)

	socket.is_power_source = true
	assert_eq(
		ring.get_instance_shader_parameter(&"border_mode"),
		PuzzleSocket.BORDER_MODE_POWER_SOURCE,
		"Idle power source socket should use border mode 0."
	)

	socket.plug_in(mock_plug)
	assert_eq(
		ring.get_instance_shader_parameter(&"border_mode"),
		PuzzleSocket.BORDER_MODE_ACTIVATED,
		"Plugged-in power source socket should use border mode 2."
	)

	socket.unplug()
	assert_eq(
		ring.get_instance_shader_parameter(&"border_mode"),
		PuzzleSocket.BORDER_MODE_POWER_SOURCE,
		"Unplugged power source socket should return to border mode 0."
	)

	socket.is_power_source = false
	socket.plug_in(mock_plug)
	assert_eq(
		ring.get_instance_shader_parameter(&"border_mode"),
		PuzzleSocket.BORDER_MODE_ACTIVATED,
		"Energized standard socket should use border mode 2."
	)


## Validates double-cable plugs stay unlinked until their partner connects to power.
func test_double_cable_plug_requires_power_source_connection() -> void:
	var ring: MeshInstance3D = MeshInstance3D.new()
	ring.name = "BorderRingMesh"
	socket.add_child(ring)
	socket.border_ring_mesh = ring

	var plug_a: TetheredPlug = TetheredPlug.new()
	var plug_b: TetheredPlug = TetheredPlug.new()
	plug_a.partner_plug = plug_b
	plug_b.partner_plug = plug_a
	add_child_autofree(plug_a)
	add_child_autofree(plug_b)

	socket.is_power_source = false
	socket.requires_power_link = false
	watch_signals(socket)

	socket.plug_in(plug_a)
	assert_eq(
		socket.get_power_visual_state(),
		PuzzleSocket.PowerVisualState.PLUGGED_UNLINKED,
		"Unlinked double-cable plug should stay PLUGGED_UNLINKED."
	)
	assert_eq(
		ring.get_instance_shader_parameter(&"border_mode"),
		PuzzleSocket.BORDER_MODE_UNPOWERED,
		"Unlinked double-cable plug should keep border mode 1."
	)
	assert_signal_not_emitted(socket, "socket_powered_on")

	plug_b.set_power_state(true)
	assert_eq(
		socket.get_power_visual_state(),
		PuzzleSocket.PowerVisualState.ENERGIZED,
		"Partner power should energize connected non-source socket."
	)
	assert_eq(
		ring.get_instance_shader_parameter(&"border_mode"),
		PuzzleSocket.BORDER_MODE_ACTIVATED,
		"Energized double-cable socket should switch to border mode 2."
	)
	assert_signal_emitted(socket, "socket_powered_on")

	plug_b.set_power_state(false)
	assert_eq(
		socket.get_power_visual_state(),
		PuzzleSocket.PowerVisualState.PLUGGED_UNLINKED,
		"Losing partner power should revert socket to PLUGGED_UNLINKED."
	)
	assert_eq(
		ring.get_instance_shader_parameter(&"border_mode"),
		PuzzleSocket.BORDER_MODE_UNPOWERED,
		"Unpowered double-cable socket should revert to border mode 1."
	)
	assert_signal_emitted(socket, "socket_powered_off")


## Validates editor power-source lightning preview uses halved amount and speed.
func test_editor_lightning_particles_halved() -> void:
	var particles: GPUParticles3D = socket._build_lightning_particles()
	assert_eq(particles.amount, 4, "Editor lightning amount should be halved to 4.")
	assert_almost_eq(particles.speed_scale, 0.5, 0.001, "Editor lightning speed should be 0.5.")
	particles.free()
