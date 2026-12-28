## Unit tests verifying [WorldStateLedger] deltas, roamer dedup, checkpoints, and save round-trip.
class_name TestWorldStateLedger
extends GutTest


## Verifies recording, merging, and reading entity deltas per cell.
func test_record_and_merge_deltas() -> void:
	var ledger: WorldStateLedger = WorldStateLedger.new()
	add_child_autofree(ledger)

	ledger.record_delta(&"cell_0_0_0", &"door_1", {&"open": true})
	ledger.record_delta(&"cell_0_0_0", &"door_1", {&"locked": false})

	assert_true(ledger.has_cell_deltas(&"cell_0_0_0"))
	assert_eq(ledger.get_delta_count(), 1)
	var snap: Dictionary = ledger.get_cell_deltas(&"cell_0_0_0")
	var door_state: Dictionary = snap[&"door_1"] as Dictionary
	assert_true(bool(door_state[&"open"]))
	assert_false(bool(door_state[&"locked"]))


## Verifies live registered roamers inject freed=true into origin cell snapshot to avoid duplicates.
func test_roamer_deduplication_on_origin_reload() -> void:
	var ledger: WorldStateLedger = WorldStateLedger.new()
	add_child_autofree(ledger)

	var roamer: Node3D = Node3D.new()
	roamer.name = "GuardRoamer"
	add_child_autofree(roamer)

	ledger.register_roamer(&"cell_1_0_0", &"GuardRoamer", roamer)
	var snap: Dictionary = ledger.get_cell_deltas(&"cell_1_0_0")
	assert_true(snap.has(&"GuardRoamer"))
	var payload: Dictionary = snap[&"GuardRoamer"] as Dictionary
	assert_true(bool(payload.get(WorldStateLedger.KEY_FREED, false)))


## Verifies checkpoint capture and restore mark affected cells dirty for fast soft reset.
func test_checkpoint_capture_and_restore() -> void:
	var ledger: WorldStateLedger = WorldStateLedger.new()
	add_child_autofree(ledger)

	ledger.record_delta(&"cell_0_0_0", &"lever_a", {&"pulled": true})
	ledger.capture_checkpoint()
	ledger.clear_dirty_flags()

	ledger.record_delta(&"cell_0_0_0", &"enemy_1", {WorldStateLedger.KEY_FREED: true})
	ledger.record_delta(&"cell_2_0_0", &"pickup_1", {WorldStateLedger.KEY_FREED: true})

	ledger.restore_checkpoint()
	var dirty: Array[StringName] = ledger.get_dirty_cell_ids()
	assert_true(dirty.has(&"cell_0_0_0"))
	assert_true(dirty.has(&"cell_2_0_0"))
	assert_true(ledger.has_cell_deltas(&"cell_0_0_0"))
	assert_false(ledger.has_cell_deltas(&"cell_2_0_0"))


## Verifies SaveManager round-trip serialization via get_save_data and load_save_data.
func test_save_data_round_trip() -> void:
	var src: WorldStateLedger = WorldStateLedger.new()
	add_child_autofree(src)
	src.record_delta(&"cell_0_0_0", &"door_main", {&"open": true})
	src.record_delta(&"cell_0_2_0", &"boss_1", {WorldStateLedger.KEY_FREED: true})

	var saved: Dictionary = src.get_save_data()

	var dst: WorldStateLedger = WorldStateLedger.new()
	add_child_autofree(dst)
	dst.load_save_data(saved)

	assert_eq(dst.get_delta_count(), 2)
	var c0: Dictionary = dst.get_cell_deltas(&"cell_0_0_0")
	assert_true(bool((c0[&"door_main"] as Dictionary)[&"open"]))
	var c2: Dictionary = dst.get_cell_deltas(&"cell_0_2_0")
	assert_true(bool((c2[&"boss_1"] as Dictionary)[WorldStateLedger.KEY_FREED]))


## Verifies [WorldCellRoot] applies freed deltas before activation.
func test_world_cell_root_applies_freed_delta() -> void:
	var cell: WorldCellRoot = WorldCellRoot.new()
	cell.cell_id = &"cell_0_0_0"
	var crate: Node3D = Node3D.new()
	crate.name = "CrateA"
	crate.add_to_group(WorldCellRoot.GROUP_PERSISTENT, true)
	cell.add_child(crate)
	add_child_autofree(cell)

	cell.apply_ledger_deltas({&"CrateA": {WorldStateLedger.KEY_FREED: true}})
	assert_null(cell.get_node_or_null("CrateA"))
