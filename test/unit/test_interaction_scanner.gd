## Unit tests verifying [PlayerInteractionScanner] terminal mode state.
class_name TestInteractionScanner
extends GutTest

## Preloaded script reference for the scanner component.
const SCANNER_SCRIPT: GDScript = preload("res://player/player_interaction_scanner.gd")

## The [PlayerInteractionScanner] instance under test.
var scanner: Node = null


## Instantiates [PlayerInteractionScanner] and registers autofree cleanup.
func before_each() -> void:
	print("TestInteractionScanner: Executing before_each() setup.")
	@warning_ignore("unsafe_method_access")
	scanner = SCANNER_SCRIPT.new()
	add_child_autofree(scanner)


## Verifies entering terminal mode sets flags and references correctly.
func test_enter_terminal_mode() -> void:
	print("TestInteractionScanner: Executing test_enter_terminal_mode().")
	var terminal: Node3D = Node3D.new()
	add_child_autofree(terminal)

	watch_signals(scanner)
	scanner.call("enter_terminal_mode", terminal)

	var in_mode_val: Variant = scanner.get("is_in_terminal_mode")
	var is_in_mode: bool = false
	if in_mode_val is bool:
		is_in_mode = in_mode_val
	assert_true(is_in_mode, "Scanner should be in terminal mode.")

	var active_val: Variant = scanner.get("active_terminal")
	var active_node: Node3D = null
	if active_val is Node3D:
		active_node = active_val
	assert_eq(active_node, terminal, "Active terminal reference should be stored.")
	assert_signal_emitted_with_parameters(scanner, "terminal_mode_toggled", [true])


## Verifies exiting terminal mode clears flags and references correctly.
func test_exit_terminal_mode() -> void:
	print("TestInteractionScanner: Executing test_exit_terminal_mode().")
	var terminal: Node3D = Node3D.new()
	add_child_autofree(terminal)

	scanner.call("enter_terminal_mode", terminal)
	watch_signals(scanner)
	scanner.call("exit_terminal_mode")

	var in_mode_val: Variant = scanner.get("is_in_terminal_mode")
	var is_in_mode: bool = true
	if in_mode_val is bool:
		is_in_mode = in_mode_val
	assert_false(is_in_mode, "Scanner should have exited terminal mode.")

	var active_val: Variant = scanner.get("active_terminal")
	var active_node: Node3D = null
	if active_val is Node3D:
		active_node = active_val
	assert_null(active_node, "Terminal reference should be cleared.")
	assert_signal_emitted_with_parameters(scanner, "terminal_mode_toggled", [false])


## Verifies setting up the master link injects dependency correctly.
func test_setup_master_link() -> void:
	print("TestInteractionScanner: Executing test_setup_master_link().")
	var master: PlayerInteractionComponent = PlayerInteractionComponent.new()
	add_child_autofree(master)

	scanner.call("setup_master_link", master)

	var master_val: Variant = scanner.get("master_component")
	var master_node: PlayerInteractionComponent = null
	if master_val is PlayerInteractionComponent:
		master_node = master_val
	assert_eq(master_node, master, "Scanner should properly link its Master reference.")


## Verifies single-caller ticking from PlayerInteractionComponent scans at 10 Hz.
func test_single_caller_scans_at_10hz() -> void:
	print("TestInteractionScanner: Executing test_single_caller_scans_at_10hz().")
	var spy_script: GDScript = GDScript.new()
	spy_script.source_code = """
extends InteractionScanner

## Counts completed scan sweeps triggered by scan_interval.
var scan_count: int = 0


## Avoids touching scene ShapeCast3D during unit test.
func _update_dynamic_reach() -> void:
	pass


## Counts each throttled scan sweep and returns no target.
func _get_interactable_component_at_shapecast() -> Node:
	scan_count += 1
	return null
"""
	spy_script.reload()
	var raw_spy: Variant = spy_script.new()
	var spy_scanner: InteractionScanner = raw_spy as InteractionScanner
	assert_not_null(spy_scanner, "Spy InteractionScanner should instantiate.")
	add_child_autofree(spy_scanner)

	var master: PlayerInteractionComponent = PlayerInteractionComponent.new()
	master.interaction_scanner = spy_scanner
	add_child_autofree(master)
	spy_scanner.setup_master_link(master)

	var delta_50hz: float = 0.02
	for _i: int in range(50):
		master.process_interaction(delta_50hz)

	var scans: int = int(spy_scanner.get("scan_count"))
	assert_eq(scans, 10, "Single caller with scan_interval=0.1 should scan at 10 Hz over 1s.")
