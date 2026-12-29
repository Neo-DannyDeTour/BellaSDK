## Headless unit tests for [HandWinch] and [RailMovingPlatform] movement and reversal.
class_name TestRailWinchHeadless
extends GutTest

## Active headless [RailMovingPlatform] under test.
var _platform: RailMovingPlatform = null
## Active headless [HandWinch] linked to [member _platform].
var _winch: HandWinch = null


## Builds a linked [RailMovingPlatform] and [HandWinch] pair before each test.
func before_each() -> void:
	var pair: Dictionary = HeadlessGameplayFixtures.build_rail_winch_pair()
	_platform = pair["platform"] as RailMovingPlatform
	_winch = pair["winch"] as HandWinch
	add_child_autofree(_platform)
	add_child_autofree(_winch)


## Clears signal watchers and cached references after each test.
func after_each() -> void:
	clear_signal_watcher()
	_platform = null
	_winch = null


## Verifies [HandWinch] drives [RailMovingPlatform], rotates drum/crank, and reverses cleanly.
func test_hand_winch_drives_and_reverses_platform() -> void:
	await wait_physics_frames(2)
	assert_false(_platform.is_moving(), "Platform must start idle.")
	assert_almost_eq(_platform.get_progress(), 0.0, 0.001)
	assert_eq(_platform.get_cable_anchor(), _platform.cable_anchor)

	watch_signals(_winch)
	watch_signals(_platform)

	var start_z: float = _platform.position.z
	_winch.interact_with(null)
	assert_true(_platform.is_moving(), "First interact must start movement.")
	assert_true(_platform.is_targeting_end(), "First interact must target near end.")
	assert_signal_emitted_with_parameters(_winch, "winch_toggled", [true])

	await wait_physics_frames(15)
	var mid_z: float = _platform.position.z
	assert_gt(mid_z, start_z + 1.0, "Platform must advance along travel_offset.")
	assert_gt(absf(_winch.drum_node.rotation.x), 0.1, "Winch drum must rotate.")
	assert_gt(absf(_winch.crank_node.rotation.x), 0.1, "Winch crank must rotate.")
	assert_true(_winch.cable_mesh.visible, "CableMesh must be visible across span.")
	assert_signal_emitted(_platform, "progress_changed")

	_winch.interact_with(null)
	assert_false(_platform.is_targeting_end(), "Second interact must reverse direction.")
	assert_signal_emitted_with_parameters(_winch, "winch_toggled", [false])

	await wait_physics_frames(15)
	assert_lt(_platform.position.z, mid_z - 0.5, "Platform must reverse toward start.")


## Verifies [HandWinch] focus/unfocus prompt visibility and [RailMovingPlatform] arrival signal.
func test_winch_prompt_visibility_and_platform_arrival() -> void:
	_platform.travel_duration = 0.1
	await wait_physics_frames(1)

	assert_false(_winch.prompt_label.visible, "Prompt label must start hidden.")
	_winch._on_focused()
	assert_true(_winch.prompt_label.visible, "Prompt label must show on focus.")
	assert_eq(_winch.prompt_label.text, _winch.prompt_pull)

	watch_signals(_platform)
	_winch.interact_with(null)
	assert_eq(_winch.prompt_label.text, _winch.prompt_return)

	await wait_physics_frames(15)
	assert_false(_platform.is_moving(), "Platform must stop on arrival.")
	assert_almost_eq(_platform.get_progress(), 1.0, 0.001)
	assert_signal_emitted_with_parameters(_platform, "movement_finished", [true])

	_winch._on_unfocused()
	assert_false(_winch.prompt_label.visible, "Prompt label must hide on unfocus.")
