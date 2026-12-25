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


## Creates a minimal EnergyCellClawStation with status label and interact component.
func _create_claw_station() -> EnergyCellClawStation:
	var station: EnergyCellClawStation = EnergyCellClawStation.new()
	var label: Label3D = Label3D.new()
	label.name = "StatusLabel"
	station.add_child(label)
	station.status_label = label
	var interact_comp: InteractComponent = InteractComponent.new()
	interact_comp.name = "InteractComponent"
	station.add_child(interact_comp)
	station.interact_comp = interact_comp
	return station


## Verifies EnergyCellClawStation._show_feedback exits cleanly when freed before 2.0s timeout.
func test_claw_station_feedback_freed_before_timeout() -> void:
	Engine.time_scale = 20.0
	var station: EnergyCellClawStation = _create_claw_station()
	add_child(station)
	await get_tree().process_frame

	station._show_feedback("Find the energy cell")
	station.queue_free()

	await get_tree().create_timer(2.2).timeout
	await get_tree().process_frame

	assert_false(
		is_instance_valid(station), "EnergyCellClawStation feedback timer should free cleanly."
	)


## Verifies EnergyCellClawStation restarts its single feedback Timer and stops on tree removal.
func test_claw_station_feedback_restarts_and_stops_on_tree_exit() -> void:
	Engine.time_scale = 20.0
	var station: EnergyCellClawStation = _create_claw_station()
	add_child_autofree(station)
	await get_tree().process_frame

	station._show_feedback("First message")
	var first_timer: Timer = station._feedback_timer
	assert_not_null(first_timer, "FeedbackTimer child should be created on first feedback.")
	assert_false(first_timer.is_stopped(), "FeedbackTimer should be running after _show_feedback.")

	station._show_feedback("Second message")
	assert_eq(
		station._feedback_timer,
		first_timer,
		"Repeated _show_feedback should reuse and restart the single child Timer."
	)
	assert_eq(station.status_label.text, "Second message")

	remove_child(station)
	assert_true(
		first_timer.is_stopped(), "FeedbackTimer should stop when station exits the scene tree."
	)

	await get_tree().create_timer(2.2).timeout
	await get_tree().process_frame

	assert_false(station.is_inside_tree(), "Removed station should remain cleanly off-tree.")


## Creates a minimal EnergyCell satisfying PickableLiquidBottle @onready child requirements.
func _create_energy_cell() -> EnergyCell:
	var cell: EnergyCell = EnergyCell.new()
	var bottle_mesh: MeshInstance3D = MeshInstance3D.new()
	bottle_mesh.name = "BottleMesh"
	cell.add_child(bottle_mesh)
	var notifier: VisibleOnScreenNotifier3D = VisibleOnScreenNotifier3D.new()
	notifier.name = "LiquidVisibilityNotifier"
	cell.add_child(notifier)
	return cell


## Creates a minimal WallGenerator with SocketArea, StatusLabel, and Model/ClawArm children.
func _create_wall_generator() -> WallGenerator:
	var gen: WallGenerator = WallGenerator.new()
	gen.reinsertion_cooldown = 0.2
	var label: Label3D = Label3D.new()
	label.name = "StatusLabel"
	gen.add_child(label)
	gen.status_label = label
	var socket_area: Area3D = Area3D.new()
	socket_area.name = "SocketArea"
	gen.add_child(socket_area)
	gen.socket_area = socket_area
	var model: Node3D = Node3D.new()
	model.name = "Model"
	var claw_arm: Node3D = Node3D.new()
	claw_arm.name = "ClawArm"
	model.add_child(claw_arm)
	gen.add_child(model)
	return gen


## Verifies WallGenerator exits cleanly when freed mid-reinsertion cooldown.
func test_wall_generator_freed_before_reinsertion_timeout() -> void:
	Engine.time_scale = 10.0
	var gen: WallGenerator = _create_wall_generator()
	add_child(gen)
	var cell: EnergyCell = _create_energy_cell()
	add_child_autofree(cell)
	await get_tree().process_frame

	gen.current_cell = cell
	gen._on_cell_picked_up(cell, null)
	assert_true(gen._is_reinsert_locked, "WallGenerator should lock reinsertion on cell pickup.")
	gen.queue_free()

	await get_tree().create_timer(0.5).timeout
	await get_tree().process_frame

	assert_false(
		is_instance_valid(gen), "WallGenerator reinsertion timer should exit cleanly on free."
	)


## Verifies WallGenerator clears _is_reinsert_locked and stops timer when removed from tree.
func test_wall_generator_removed_from_tree_resets_lockout() -> void:
	Engine.time_scale = 10.0
	var gen: WallGenerator = _create_wall_generator()
	add_child_autofree(gen)
	var cell: EnergyCell = _create_energy_cell()
	add_child_autofree(cell)
	await get_tree().process_frame

	gen.current_cell = cell
	gen._on_cell_picked_up(cell, null)
	assert_true(gen._is_reinsert_locked, "WallGenerator should lock reinsertion during cooldown.")
	assert_false(gen._reinsertion_timer.is_stopped(), "ReinsertionTimer should be active.")

	remove_child(gen)
	assert_false(
		gen._is_reinsert_locked, "WallGenerator must reset _is_reinsert_locked on _exit_tree."
	)
	assert_true(gen._reinsertion_timer.is_stopped(), "ReinsertionTimer must stop on _exit_tree.")

	# Calling unlock check while detached must not dereference a null SceneTree.
	gen._check_reinsertion_unlock(cell)
	assert_false(gen._is_reinsert_locked, "Unlock check while off-tree should remain unlocked.")

	await get_tree().create_timer(0.5).timeout
	await get_tree().process_frame

	add_child(gen)
	assert_false(
		gen._is_reinsert_locked, "WallGenerator must accept interaction after re-entering tree."
	)


## Creates a minimal PressurizedFireJet with required exported child nodes.
func _create_fire_jet() -> PressurizedFireJet:
	var jet: PressurizedFireJet = PressurizedFireJet.new()
	var mesh: MeshInstance3D = MeshInstance3D.new()
	mesh.mesh = CylinderMesh.new()
	jet.add_child(mesh)
	jet.jet_mesh = mesh
	var light: OmniLight3D = OmniLight3D.new()
	jet.add_child(light)
	jet.jet_light = light
	var notifier: VisibleOnScreenNotifier3D = VisibleOnScreenNotifier3D.new()
	jet.add_child(notifier)
	jet.screen_notifier = notifier
	var area: Area3D = Area3D.new()
	var shape: CollisionShape3D = CollisionShape3D.new()
	area.add_child(shape)
	jet.add_child(area)
	jet.hazard_area = area
	jet.hazard_shape = shape
	jet.active_time = 0.1
	jet.inactive_time = 0.1
	jet.ramp_time = 0.0
	return jet


## Verifies PressurizedFireJet exits cleanly when freed mid-duty-cycle.
func test_pressurized_fire_jet_freed_mid_cycle() -> void:
	Engine.time_scale = 10.0
	var jet: PressurizedFireJet = _create_fire_jet()
	jet.cycle_enabled = true
	add_child(jet)
	await get_tree().process_frame

	assert_not_null(jet._cycle_timer, "PressurizedFireJet should create child CycleTimer.")
	jet.queue_free()

	await get_tree().create_timer(0.3).timeout
	await get_tree().process_frame

	assert_false(
		is_instance_valid(jet), "PressurizedFireJet cycle timer should exit cleanly on free."
	)


## Verifies PressurizedFireJet alternates phases via child Timer and stops cleanly on tree exit.
func test_pressurized_fire_jet_alternates_and_stops_on_tree_exit() -> void:
	var jet: PressurizedFireJet = _create_fire_jet()
	jet.active_time = 0.15
	jet.inactive_time = 0.15
	jet.cycle_enabled = true
	add_child_autofree(jet)

	assert_true(jet._cycle_phase_active, "Cycle should begin in active phase.")
	assert_false(jet._cycle_timer.is_stopped(), "CycleTimer should run during active phase.")

	await get_tree().create_timer(0.2).timeout
	await get_tree().process_frame

	assert_false(jet._cycle_phase_active, "Cycle should transition to inactive phase on timeout.")

	remove_child(jet)
	assert_true(
		jet._cycle_timer.is_stopped(), "CycleTimer must stop when PressurizedFireJet leaves tree."
	)


## Creates a minimal UIKeypad hierarchy with expected @onready child nodes.
func _create_ui_keypad() -> UIKeypad:
	var keypad: UIKeypad = UIKeypad.new()
	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.name = "VBoxContainer"
	var line_edit: LineEdit = LineEdit.new()
	line_edit.name = "LineEdit"
	var grid: GridContainer = GridContainer.new()
	grid.name = "GridContainer"
	vbox.add_child(line_edit)
	vbox.add_child(grid)
	keypad.add_child(vbox)
	return keypad


## Verifies UIKeypad.display_result exits cleanly when freed before 1.5s reset timeout.
func test_ui_keypad_freed_before_reset_timeout() -> void:
	Engine.time_scale = 20.0
	var keypad: UIKeypad = _create_ui_keypad()
	add_child(keypad)
	await get_tree().process_frame

	keypad.display_result(false)
	keypad.queue_free()

	await get_tree().create_timer(1.8).timeout
	await get_tree().process_frame

	assert_false(is_instance_valid(keypad), "UIKeypad reset timer should exit cleanly on free.")


## Verifies UIKeypad clears lockout on tree exit and tolerates freed line_edit on timeout.
func test_ui_keypad_removed_from_tree_resets_lockout_and_guards_line_edit() -> void:
	Engine.time_scale = 20.0
	var keypad: UIKeypad = _create_ui_keypad()
	add_child_autofree(keypad)
	await get_tree().process_frame

	keypad.display_result(true)
	assert_true(keypad.is_locked_out, "UIKeypad should lock out during display_result.")

	remove_child(keypad)
	assert_false(keypad.is_locked_out, "UIKeypad must clear is_locked_out on _exit_tree.")
	assert_true(keypad._reset_timer.is_stopped(), "UIKeypad ResetTimer must stop on _exit_tree.")

	add_child(keypad)
	assert_false(keypad.is_locked_out, "UIKeypad should remain unlocked after re-entering tree.")

	keypad.display_result(false)
	keypad.line_edit.queue_free()

	await get_tree().create_timer(1.8).timeout
	await get_tree().process_frame

	assert_false(
		keypad.is_locked_out, "UIKeypad reset callback should unlock safely with freed line_edit."
	)


## Creates a minimal UICircleTimingKeypad hierarchy with expected @onready child nodes.
func _create_circle_keypad() -> UICircleTimingKeypad:
	var circle: UICircleTimingKeypad = UICircleTimingKeypad.new()
	var canvas: Control = Control.new()
	canvas.name = "CircleCanvas"
	circle.add_child(canvas)
	var center: CenterContainer = CenterContainer.new()
	center.name = "CenterContainer"
	var icon: TextureRect = TextureRect.new()
	icon.name = "PromptIcon"
	var prompt: Label = Label.new()
	prompt.name = "PromptLabel"
	center.add_child(icon)
	center.add_child(prompt)
	circle.add_child(center)
	var status: Label = Label.new()
	status.name = "StatusLabel"
	circle.add_child(status)
	circle.max_tries = 1
	return circle


## Verifies UICircleTimingKeypad exits cleanly when freed before 1.6s overload restart timeout.
func test_ui_circle_keypad_freed_before_overload_timeout() -> void:
	Engine.time_scale = 20.0
	var circle: UICircleTimingKeypad = _create_circle_keypad()
	add_child(circle)
	await get_tree().process_frame

	circle.start_puzzle()
	circle._handle_failure()
	assert_true(circle.is_locked, "UICircleTimingKeypad should lock on overload.")
	circle.queue_free()

	await get_tree().create_timer(1.8).timeout
	await get_tree().process_frame

	assert_false(
		is_instance_valid(circle), "UICircleTimingKeypad overload timer should exit cleanly."
	)


## Verifies UICircleTimingKeypad clears lockout on tree exit and guards freed status_label.
func test_ui_circle_keypad_removed_from_tree_resets_lockout_and_guards_status_label() -> void:
	Engine.time_scale = 20.0
	var circle: UICircleTimingKeypad = _create_circle_keypad()
	add_child_autofree(circle)
	await get_tree().process_frame

	circle.start_puzzle()
	circle._handle_failure()
	assert_true(circle.is_locked, "UICircleTimingKeypad should enter overload lockout.")

	remove_child(circle)
	assert_false(circle.is_locked, "UICircleTimingKeypad must clear is_locked on _exit_tree.")
	assert_true(circle._overload_timer.is_stopped(), "OverloadTimer must stop on _exit_tree.")

	add_child(circle)
	assert_false(circle.is_locked, "UICircleTimingKeypad must remain unlocked on re-entry.")

	circle.start_puzzle()
	circle._handle_failure()
	circle.status_label.queue_free()

	await get_tree().create_timer(1.8).timeout
	await get_tree().process_frame

	assert_false(
		circle.is_locked,
		"UICircleTimingKeypad overload restart should complete safely with freed status_label."
	)


## Creates a minimal BurnableObstacle with a CollisionShape3D child.
func _create_burnable_obstacle() -> BurnableObstacle:
	var obstacle: BurnableObstacle = BurnableObstacle.new()
	obstacle.burn_duration = 0.2
	var shape: CollisionShape3D = CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	obstacle.add_child(shape)
	obstacle.collision_shape = shape
	return obstacle


## Verifies BurnableObstacle freed mid-burn exits cleanly and does not destroy the torch.
func test_burnable_obstacle_freed_before_burn_timers() -> void:
	Engine.time_scale = 10.0
	var obstacle: BurnableObstacle = _create_burnable_obstacle()
	add_child(obstacle)
	var torch: Node3D = Node3D.new()
	add_child_autofree(torch)
	await get_tree().process_frame

	obstacle._start_burn(torch, Vector3.ZERO)
	obstacle.queue_free()

	await get_tree().create_timer(1.2).timeout
	await get_tree().process_frame

	assert_false(is_instance_valid(obstacle), "BurnableObstacle should free cleanly mid-burn.")
	assert_true(
		is_instance_valid(torch),
		"Torch should not be destroyed after BurnableObstacle was freed early."
	)


## Verifies BurnableObstacle disables collision and destroys torch deferred when kept alive.
func test_burnable_obstacle_alive_disables_collision_and_destroys_torch() -> void:
	Engine.time_scale = 10.0
	var obstacle: BurnableObstacle = _create_burnable_obstacle()
	add_child_autofree(obstacle)
	var torch: Node3D = Node3D.new()
	add_child(torch)
	await get_tree().process_frame

	obstacle._start_burn(torch, Vector3.ZERO)
	assert_eq(
		obstacle._half_timer.process_mode,
		Node.PROCESS_MODE_PAUSABLE,
		"HalfBurnTimer should preserve pausable behavior."
	)
	assert_eq(
		obstacle._destroy_timer.process_mode,
		Node.PROCESS_MODE_PAUSABLE,
		"DestroyTorchTimer should preserve pausable behavior."
	)

	await get_tree().create_timer(1.2).timeout
	await get_tree().process_frame

	assert_true(
		obstacle.collision_shape.disabled,
		"BurnableObstacle should disable collision shape at midpoint."
	)
	assert_false(
		is_instance_valid(torch),
		"BurnableObstacle should destroy torch deferred when obstacle stays alive."
	)


## Verifies PokerProjectile freed before lifespan timeout frees its child Timer cleanly.
func test_poker_projectile_freed_and_removed_before_lifespan() -> void:
	Engine.time_scale = 10.0
	var proj_a: PokerProjectile = PokerProjectile.new()
	proj_a.lifespan = 0.2
	add_child(proj_a)
	var proj_b: PokerProjectile = PokerProjectile.new()
	proj_b.lifespan = 0.2
	add_child_autofree(proj_b)
	await get_tree().process_frame

	assert_not_null(proj_a._lifespan_timer, "PokerProjectile should own a child LifespanTimer.")
	proj_a.queue_free()
	remove_child(proj_b)
	assert_true(
		proj_b._lifespan_timer.is_stopped(),
		"PokerProjectile LifespanTimer must stop on _exit_tree."
	)

	await get_tree().create_timer(0.3).timeout
	await get_tree().process_frame

	assert_false(is_instance_valid(proj_a), "Freed PokerProjectile should exit cleanly.")
	assert_true(
		is_instance_valid(proj_b) and not proj_b.is_queued_for_deletion(),
		"Removed PokerProjectile must not queue_free while detached."
	)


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
