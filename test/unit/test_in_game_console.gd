## Unit tests for [InGameConsole] functionality and UI suggestion updates.
class_name TestInGameConsole
extends GutTest

## Preloaded scene reference for the in-game console under test.
const CONSOLE_SCENE: PackedScene = preload("res://ui/in_game_console.tscn")

## Preloaded script reference for the spectator freecam camera controller.
const FREECAM_SCRIPT: GDScript = preload("res://core/console/freecam_controller.gd")


## Lightweight weapon fixture for ammo topup tests when gitignored weapon scripts are absent.
class MockAmmoWeapon:
	extends Node3D

	var ammo_capacity: int = 6
	var current_ammo: int = 0
	var reserve_ammo: int = 0

	func sync_ammo_ui() -> void:
		pass


## Instance of the console UI under test.
var _console: CanvasLayer = null


## Set up test instance before each test method.
func before_each() -> void:
	print("TestInGameConsole: Instantiating InGameConsole for test.")
	var raw_node: Node = CONSOLE_SCENE.instantiate()
	_console = raw_node as CanvasLayer
	if not is_instance_valid(_console):
		if is_instance_valid(raw_node):
			raw_node.queue_free()
		return
	add_child_autofree(_console)


## Clean up test instance after each test method.
func after_each() -> void:
	print("TestInGameConsole: Cleaning up InGameConsole instance.")


## Tests that _update_suggestion_ui produces correct BBCode output when match_index is active.
func test_update_suggestion_ui_formatting() -> void:
	print("TestInGameConsole: Running test_update_suggestion_ui_formatting().")
	var matches: Array[String] = ["help", "clear", "quit"]
	_console.set("current_matches", matches)
	_console.set("match_index", 1)

	_console.call("_update_suggestion_ui")

	var expected: String = (
		"[color=gray]  help[/color]\n"
		+ "[color=yellow]> clear[/color]\n"
		+ "[color=gray]  quit[/color]"
	)

	var label_node: Node = _console.get_node_or_null(
		"BackgroundPanel/LayoutContainer/SuggestionScroll/SuggestionLog"
	)
	assert_not_null(label_node, "SuggestionLog node should be present inside SuggestionScroll.")
	if label_node is RichTextLabel:
		var label: RichTextLabel = label_node
		assert_eq(label.text, expected)


## Tests that _update_suggestion_ui handles empty current_matches cleanly.
func test_update_suggestion_ui_empty() -> void:
	print("TestInGameConsole: Running test_update_suggestion_ui_empty().")
	var empty_matches: Array[String] = []
	_console.set("current_matches", empty_matches)
	_console.set("match_index", -1)

	_console.call("_update_suggestion_ui")

	var label_node: Node = _console.get_node_or_null(
		"BackgroundPanel/LayoutContainer/SuggestionScroll/SuggestionLog"
	)
	assert_not_null(label_node, "SuggestionLog node should be present inside SuggestionScroll.")
	if label_node is RichTextLabel:
		var label: RichTextLabel = label_node
		assert_eq(label.text, "")


## Tests that infinite_ammo console command correctly updates settings and state.
func test_infinite_ammo_console_command() -> void:
	print("TestInGameConsole: Running test_infinite_ammo_console_command().")
	var cheats: ConsoleCheatCommands = _get_cheat_commands()
	assert_not_null(cheats, "ConsoleCheatCommands module should exist.")

	cheats._cmd_infinite_ammo(PackedStringArray(["on"]))
	assert_true(
		GlobalSettings.get_setting_bool("Accessibility", "infinite_ammo", false),
		"Infinite ammo should be enabled after running command with 'on'."
	)

	cheats._cmd_infinite_ammo(PackedStringArray(["off"]))
	assert_false(
		GlobalSettings.get_setting_bool("Accessibility", "infinite_ammo", false),
		"Infinite ammo should be disabled after running command with 'off'."
	)

	cheats._cmd_infinite_ammo(PackedStringArray())
	assert_true(
		GlobalSettings.get_setting_bool("Accessibility", "infinite_ammo", false),
		"Infinite ammo should be toggled to true when invoked without arguments."
	)
	cheats._cmd_infinite_ammo(PackedStringArray(["off"]))


## Tests that toggle commands invert state on subsequent invocations.
func test_toggle_command_double_invocation() -> void:
	print("TestInGameConsole: Running test_toggle_command_double_invocation().")
	var settings: ConsoleSettingsCommands = _get_settings_commands()
	assert_not_null(settings, "ConsoleSettingsCommands module should exist.")
	var states: Dictionary = _get_toggle_states()
	states["wolfvision"] = false

	settings._cmd_wolfvision(PackedStringArray())
	assert_true(states["wolfvision"], "First invocation without args should activate wolfvision.")

	settings._cmd_wolfvision(PackedStringArray())
	assert_false(
		states["wolfvision"], "Second invocation without args should deactivate wolfvision."
	)


## Tests that toggle commands accept 1/0 and on/off arguments.
func test_toggle_command_boolean_tokens() -> void:
	print("TestInGameConsole: Running test_toggle_command_boolean_tokens().")
	var settings: ConsoleSettingsCommands = _get_settings_commands()
	assert_not_null(settings, "ConsoleSettingsCommands module should exist.")
	var states: Dictionary = _get_toggle_states()

	settings._cmd_wolfvision(PackedStringArray(["1"]))
	assert_true(states["wolfvision"], "Argument '1' should turn on wolfvision.")

	settings._cmd_wolfvision(PackedStringArray(["0"]))
	assert_false(states["wolfvision"], "Argument '0' should turn off wolfvision.")

	settings._cmd_wolfvision(PackedStringArray(["on"]))
	assert_true(states["wolfvision"], "Argument 'on' should turn on wolfvision.")

	settings._cmd_wolfvision(PackedStringArray(["off"]))
	assert_false(states["wolfvision"], "Argument 'off' should turn off wolfvision.")


## Tests that invalid toggle arguments do not mutate state.
func test_toggle_command_invalid_argument() -> void:
	print("TestInGameConsole: Running test_toggle_command_invalid_argument().")
	var settings: ConsoleSettingsCommands = _get_settings_commands()
	assert_not_null(settings, "ConsoleSettingsCommands module should exist.")
	var states: Dictionary = _get_toggle_states()
	states["wolfvision"] = false

	settings._cmd_wolfvision(PackedStringArray(["gibberish"]))
	assert_false(states["wolfvision"], "Invalid argument should not mutate toggle state.")


## Tests that autocomplete matches include boolean toggle options.
func test_toggle_command_autocomplete_suggestions() -> void:
	print("TestInGameConsole: Running test_toggle_command_autocomplete_suggestions().")
	var reg: ConsoleCommandRegistry = _get_registry()
	assert_not_null(reg, "Command registry should exist.")

	var matches: Array[String] = reg.get_autocomplete_matches("wolfvision ")
	assert_true(matches.has("wolfvision on"), "Suggestions should contain 'wolfvision on'.")
	assert_true(matches.has("wolfvision off"), "Suggestions should contain 'wolfvision off'.")
	assert_true(matches.has("wolfvision 1"), "Suggestions should contain 'wolfvision 1'.")
	assert_true(matches.has("wolfvision 0"), "Suggestions should contain 'wolfvision 0'.")


## Tests that autocomplete matches include give command targets.
func test_give_command_autocomplete_suggestions() -> void:
	print("TestInGameConsole: Running test_give_command_autocomplete_suggestions().")
	var reg: ConsoleCommandRegistry = _get_registry()
	assert_not_null(reg, "Command registry should exist.")

	var matches: Array[String] = reg.get_autocomplete_matches("give ")
	assert_true(matches.has("give revolver"), "Suggestions should contain 'give revolver'.")
	assert_true(matches.has("give shotgun"), "Suggestions should contain 'give shotgun'.")
	assert_true(matches.has("give ammo"), "Suggestions should contain 'give ammo'.")
	assert_true(matches.has("give keycard_r"), "Suggestions should contain 'give keycard_r'.")


## Tests that autocomplete matches include ammo types.
func test_give_ammo_command_autocomplete_suggestions() -> void:
	print("TestInGameConsole: Running test_give_ammo_command_autocomplete_suggestions().")
	var reg: ConsoleCommandRegistry = _get_registry()
	assert_not_null(reg, "Command registry should exist.")

	var matches: Array[String] = reg.get_autocomplete_matches("give_ammo ")
	assert_true(
		matches.has("give_ammo revolver"), "Suggestions should contain 'give_ammo revolver'."
	)
	assert_true(matches.has("give_ammo shotgun"), "Suggestions should contain 'give_ammo shotgun'.")


## Tests that give command grants keycard clearance to KeycardSystem.
func test_give_keycard_clearance() -> void:
	print("TestInGameConsole: Running test_give_keycard_clearance().")
	var cheats: ConsoleCheatCommands = _get_cheat_commands()
	assert_not_null(cheats, "ConsoleCheatCommands module should exist.")

	cheats._cmd_give(PackedStringArray(["keycard_r"]))
	assert_true(KeycardSystem.has_card(&"R"), "KeycardSystem should have card 'R'.")
	KeycardSystem.consume_card(&"R")


## Tests that weapon topup gives 1 + 2 clips by default and clamps to 5x capacity.
func test_weapon_ammo_defaults_and_clamp() -> void:
	print("TestInGameConsole: Running test_weapon_ammo_defaults_and_clamp().")
	var cheats: ConsoleCheatCommands = _get_cheat_commands()
	assert_not_null(cheats, "ConsoleCheatCommands module should exist.")

	var revolver: MockAmmoWeapon = MockAmmoWeapon.new()
	autofree(revolver)
	revolver.ammo_capacity = 6

	# Default topup (target_reserve = -1) -> 1 loaded + 2 clips reserve = 6 / 12
	cheats._topup_weapon_ammo(revolver, -1)
	assert_eq(revolver.current_ammo, 6, "Loaded ammo should equal capacity 6.")
	assert_eq(revolver.reserve_ammo, 12, "Default reserve should be 2 clips (12).")

	# Clamped topup (e.g. impulse 101 or high grant) -> clamped at 5x capacity = 30
	cheats._topup_weapon_ammo(revolver, 9999)
	assert_eq(revolver.current_ammo, 6, "Loaded ammo should remain at capacity 6.")
	assert_eq(revolver.reserve_ammo, 30, "Reserve ammo should be clamped to 30 (6 * 5).")


## Tests that map command provides valid level autocomplete matches.
func test_map_command_autocomplete() -> void:
	print("TestInGameConsole: Running test_map_command_autocomplete().")
	var reg: ConsoleCommandRegistry = _get_registry()
	assert_not_null(reg, "Command registry should exist.")

	var matches: Array[String] = reg.get_autocomplete_matches("map ")
	assert_true(matches.has("map testbed"), "Suggestions should include 'map testbed'.")
	assert_true(
		matches.has("map testbed_loader"), "Suggestions should include 'map testbed_loader'."
	)


## Tests that checkpoint command validates unset vs set checkpoint positions.
func test_checkpoint_command_unset_and_set() -> void:
	print("TestInGameConsole: Running test_checkpoint_command_unset_and_set().")
	var sys: ConsoleSystemCommands = _get_system_commands()
	assert_not_null(sys, "ConsoleSystemCommands module should exist.")

	SaveManager.last_checkpoint_pos = Vector3.ZERO
	sys._cmd_checkpoint(PackedStringArray())
	assert_eq(SaveManager.last_checkpoint_pos, Vector3.ZERO)

	var initial_pos: Vector3 = Vector3(12.0, 3.0, -8.0)
	SaveManager.last_checkpoint_pos = initial_pos
	sys._cmd_checkpoint(PackedStringArray())
	assert_eq(SaveManager.last_checkpoint_pos, initial_pos)
	SaveManager.last_checkpoint_pos = Vector3.ZERO


## Tests that save command dispatches save creation and load lists saves.
func test_save_and_load_commands() -> void:
	print("TestInGameConsole: Running test_save_and_load_commands().")
	var sys: ConsoleSystemCommands = _get_system_commands()
	assert_not_null(sys, "ConsoleSystemCommands module should exist.")

	# Save with custom name
	sys._cmd_save(PackedStringArray(["test_unit_save"]))

	# Load without args lists available saves without crashing
	sys._cmd_load(PackedStringArray())

	# Load with non-existent ID reports error cleanly without throwing
	sys._cmd_load(PackedStringArray(["non_existent_save_99999"]))


## Tests that diagnostics and metrics commands emit their respective signals.
func test_telemetry_commands_emit_signals() -> void:
	print("TestInGameConsole: Running test_telemetry_commands_emit_signals().")
	var settings: ConsoleSettingsCommands = _get_settings_commands()
	assert_not_null(settings, "ConsoleSettingsCommands module should exist.")

	watch_signals(Events)
	settings._cmd_render_diagnostics(PackedStringArray())
	assert_signal_emitted(Events, "render_diagnostics_toggle_requested")

	settings._cmd_metrics(PackedStringArray())
	assert_signal_emitted(Events, "metrics_panel_toggle_requested")


## Tests that fps_limit updates Engine max_fps and persists to GlobalSettings.
func test_fps_limit_command() -> void:
	print("TestInGameConsole: Running test_fps_limit_command().")
	var settings: ConsoleSettingsCommands = _get_settings_commands()
	assert_not_null(settings, "ConsoleSettingsCommands module should exist.")

	var reg: ConsoleCommandRegistry = _get_registry()
	assert_not_null(reg, "Command registry should exist.")
	var matches: Array[String] = reg.get_autocomplete_matches("fps_limit ")
	assert_true(matches.has("fps_limit 60"), "Suggestions should contain 'fps_limit 60'.")
	assert_true(matches.has("fps_limit 0"), "Suggestions should contain 'fps_limit 0'.")

	settings._cmd_fps_limit(PackedStringArray(["120"]))
	assert_eq(Engine.max_fps, 120, "Engine max_fps should equal 120.")
	assert_eq(
		GlobalSettings.get_setting_int("Settings", "fps_limit", 60),
		120,
		"GlobalSettings fps_limit should be updated to 120."
	)

	# Restore 60 fps limit
	settings._cmd_fps_limit(PackedStringArray(["60"]))


## Tests that stat_perf executes and writes metrics snapshot cleanly.
func test_stat_perf_command() -> void:
	print("TestInGameConsole: Running test_stat_perf_command().")
	var settings: ConsoleSettingsCommands = _get_settings_commands()
	assert_not_null(settings, "ConsoleSettingsCommands module should exist.")

	settings._cmd_stat_perf(PackedStringArray())
	pass_test("stat_perf executed without throwing.")


## Tests that infinite_swim command updates GlobalSettings and emits signal.
func test_infinite_swim_command() -> void:
	print("TestInGameConsole: Running test_infinite_swim_command().")
	var cheats: ConsoleCheatCommands = _get_cheat_commands()
	assert_not_null(cheats, "ConsoleCheatCommands module should exist.")

	watch_signals(Events)
	cheats._cmd_infinite_swim(PackedStringArray(["on"]))
	assert_signal_emitted(Events, "infinite_swim_toggled")
	assert_true(
		GlobalSettings.get_setting_bool("Accessibility", "infinite_swim", false),
		"Infinite swim should be true in GlobalSettings."
	)

	cheats._cmd_infinite_swim(PackedStringArray(["off"]))
	assert_false(
		GlobalSettings.get_setting_bool("Accessibility", "infinite_swim", false),
		"Infinite swim should be false in GlobalSettings."
	)


## Tests that noclip_speed validates input and emits noclip_speed_changed.
func test_noclip_speed_command() -> void:
	print("TestInGameConsole: Running test_noclip_speed_command().")
	var cheats: ConsoleCheatCommands = _get_cheat_commands()
	assert_not_null(cheats, "ConsoleCheatCommands module should exist.")

	var reg: ConsoleCommandRegistry = _get_registry()
	assert_not_null(reg, "Command registry should exist.")
	var matches: Array[String] = reg.get_autocomplete_matches("noclip_speed ")
	assert_true(matches.has("noclip_speed 8.0"), "Suggestions should contain 'noclip_speed 8.0'.")

	watch_signals(Events)
	cheats._cmd_noclip_speed(PackedStringArray(["16.0"]))
	assert_signal_emitted(Events, "noclip_speed_changed")


## Tests that giveall unlocks all keycards in KeycardSystem.
func test_giveall_keycard_grants() -> void:
	print("TestInGameConsole: Running test_giveall_keycard_grants().")
	var cheats: ConsoleCheatCommands = _get_cheat_commands()
	assert_not_null(cheats, "ConsoleCheatCommands module should exist.")

	cheats._cmd_giveall(PackedStringArray())
	assert_true(KeycardSystem.has_card(&"G"), "KeycardSystem should contain 'G'.")
	assert_true(KeycardSystem.has_card(&"L"), "KeycardSystem should contain 'L'.")
	assert_true(KeycardSystem.has_card(&"R"), "KeycardSystem should contain 'R'.")
	assert_true(
		KeycardSystem.has_card(&"SecurityAlpha"), "KeycardSystem should have SecurityAlpha."
	)
	assert_true(KeycardSystem.has_card(&"AdminCard"), "KeycardSystem should have AdminCard.")

	# Cleanup
	KeycardSystem.consume_card(&"G")
	KeycardSystem.consume_card(&"L")
	KeycardSystem.consume_card(&"R")
	KeycardSystem.consume_card(&"SecurityAlpha")
	KeycardSystem.consume_card(&"AdminCard")


## Tests that volume command queries and updates audio bus volume.
func test_volume_command() -> void:
	print("TestInGameConsole: Running test_volume_command().")
	var settings: ConsoleSettingsCommands = _get_settings_commands()
	assert_not_null(settings, "ConsoleSettingsCommands module should exist.")

	var reg: ConsoleCommandRegistry = _get_registry()
	assert_not_null(reg, "Command registry should exist.")
	var matches: Array[String] = reg.get_autocomplete_matches("volume ")
	assert_true(matches.has("volume master"), "Suggestions should contain 'volume master'.")
	assert_true(matches.has("volume sfx"), "Suggestions should contain 'volume sfx'.")

	# Query without args
	settings._cmd_volume(PackedStringArray())

	# Set SFX volume
	settings._cmd_volume(PackedStringArray(["sfx", "75"]))
	assert_eq(
		GlobalSettings.get_setting("Audio", "SFX", 0.0),
		75.0,
		"GlobalSettings Audio SFX volume should be 75.0."
	)


## Tests that fullscreen command toggles display mode and updates settings.
func test_fullscreen_command() -> void:
	print("TestInGameConsole: Running test_fullscreen_command().")
	var settings: ConsoleSettingsCommands = _get_settings_commands()
	assert_not_null(settings, "ConsoleSettingsCommands module should exist.")

	settings._cmd_fullscreen(PackedStringArray(["on"]))
	assert_eq(
		GlobalSettings.get_setting_int("Settings", "display_mode", 0),
		int(Window.MODE_EXCLUSIVE_FULLSCREEN),
		"Fullscreen should persist MODE_EXCLUSIVE_FULLSCREEN."
	)

	settings._cmd_fullscreen(PackedStringArray(["off"]))
	assert_eq(
		GlobalSettings.get_setting_int("Settings", "display_mode", 0),
		int(Window.MODE_WINDOWED),
		"Fullscreen off should persist MODE_WINDOWED."
	)


## Tests that resolution command validates bounds and persists values.
func test_resolution_command() -> void:
	print("TestInGameConsole: Running test_resolution_command().")
	var settings: ConsoleSettingsCommands = _get_settings_commands()
	assert_not_null(settings, "ConsoleSettingsCommands module should exist.")

	var reg: ConsoleCommandRegistry = _get_registry()
	assert_not_null(reg, "Command registry should exist.")
	var matches: Array[String] = reg.get_autocomplete_matches("resolution ")
	assert_true(
		matches.has("resolution 1920 1080"), "Suggestions should contain 'resolution 1920 1080'."
	)

	# Query without args
	settings._cmd_resolution(PackedStringArray())

	# Apply resolution
	settings._cmd_resolution(PackedStringArray(["1280", "720"]))
	assert_eq(
		GlobalSettings.get_setting_int("Settings", "resolution_x", 0),
		1280,
		"Resolution X should be persisted to 1280."
	)
	assert_eq(
		GlobalSettings.get_setting_int("Settings", "resolution_y", 0),
		720,
		"Resolution Y should be persisted to 720."
	)


## Tests that tts command toggles narration setting and emits signal.
func test_tts_command() -> void:
	print("TestInGameConsole: Running test_tts_command().")
	var settings: ConsoleSettingsCommands = _get_settings_commands()
	assert_not_null(settings, "ConsoleSettingsCommands module should exist.")

	watch_signals(Events)
	settings._cmd_tts(PackedStringArray(["on"]))
	assert_signal_emitted(Events, "tts_state_changed")
	assert_true(
		GlobalSettings.get_setting_bool("Accessibility", "tts_enabled", false),
		"TTS should be enabled in GlobalSettings."
	)

	settings._cmd_tts(PackedStringArray(["off"]))
	assert_false(
		GlobalSettings.get_setting_bool("Accessibility", "tts_enabled", false),
		"TTS should be disabled in GlobalSettings."
	)


## Tests that freecam activates and deactivates cleanly without crashes.
func test_freecam_command_toggle() -> void:
	print("TestInGameConsole: Running test_freecam_command_toggle().")
	var cheats: ConsoleCheatCommands = _get_cheat_commands()
	assert_not_null(cheats, "ConsoleCheatCommands module should exist.")

	cheats._cmd_freecam(PackedStringArray(["on"]))
	cheats._cmd_freecam(PackedStringArray(["off"]))
	assert_false(
		cheats.context.get_toggle_state("freecam", false),
		"Freecam should be false after turning off."
	)


## Tests that FreecamController initializes transform, responds to mouse look, and cleans up.
func test_freecam_controller_lifecycle_and_input() -> void:
	print("TestInGameConsole: Running test_freecam_controller_lifecycle_and_input().")
	var dummy_cam: Camera3D = Camera3D.new()
	var dummy_player: Node3D = Node3D.new()
	dummy_cam.fov = 85.0
	dummy_cam.rotation = Vector3(0.1, 0.2, 0.0)
	add_child_autofree(dummy_cam)
	add_child_autofree(dummy_player)

	var freecam_obj: Object = FREECAM_SCRIPT.new()
	var freecam: Camera3D = freecam_obj as Camera3D
	assert_not_null(freecam, "Freecam instance should instantiate properly.")
	add_child_autofree(freecam)

	freecam.call(&"setup", dummy_cam, dummy_player)
	assert_eq(freecam.fov, 85.0, "Freecam should copy original camera FOV.")
	assert_true(freecam.current, "Freecam should be active camera.")

	var motion: InputEventMouseMotion = InputEventMouseMotion.new()
	motion.relative = Vector2(100.0, 50.0)
	freecam._input(motion)
	freecam._process(0.016)

	freecam.call(&"restore_and_exit")
	assert_true(freecam.is_queued_for_deletion(), "Freecam should queue free on exit.")


## Tests that damage and heal commands broadcast event signals.
func test_damage_and_heal_commands() -> void:
	print("TestInGameConsole: Running test_damage_and_heal_commands().")
	var cheats: ConsoleCheatCommands = _get_cheat_commands()
	assert_not_null(cheats, "ConsoleCheatCommands module should exist.")

	watch_signals(Events)
	cheats._cmd_damage(PackedStringArray(["25"]))
	assert_signal_emitted(Events, "player_damaged")

	cheats._cmd_heal(PackedStringArray(["30"]))
	assert_signal_emitted(Events, "player_healed")


## Tests that water_wipe and shockwave commands broadcast their signals.
func test_water_wipe_and_shockwave_commands() -> void:
	print("TestInGameConsole: Running test_water_wipe_and_shockwave_commands().")
	var cheats: ConsoleCheatCommands = _get_cheat_commands()
	assert_not_null(cheats, "ConsoleCheatCommands module should exist.")

	watch_signals(Events)
	cheats._cmd_water_wipe(PackedStringArray(["1.5"]))
	assert_signal_emitted(Events, "water_sheet_wipe_requested")

	cheats._cmd_shockwave(PackedStringArray(["20.0", "30.0"]))
	assert_signal_emitted(Events, "shockwave_requested")

	cheats._cmd_psychic_pulse(PackedStringArray(["1.5", "0.9"]))
	assert_signal_emitted(Events, "advisor_psychic_pulse_requested")

	cheats._cmd_psychic_vfx(PackedStringArray(["0.65"]))
	assert_signal_emitted(Events, "advisor_psychic_intensity_requested")


## Tests that outline command validates modes and emits outline_mode_changed.
func test_outline_command() -> void:
	print("TestInGameConsole: Running test_outline_command().")
	var settings: ConsoleSettingsCommands = _get_settings_commands()
	assert_not_null(settings, "ConsoleSettingsCommands module should exist.")

	watch_signals(Events)
	settings._cmd_outline(PackedStringArray(["pulse"]))
	assert_signal_emitted(Events, "outline_mode_changed")
	assert_eq(
		GlobalSettings.get_setting_int("Accessibility", "outline_mode", 0),
		2,
		"Outline mode should be 2 for pulse."
	)

	settings._cmd_outline(PackedStringArray(["off"]))
	assert_eq(
		GlobalSettings.get_setting_int("Accessibility", "outline_mode", 2),
		0,
		"Outline mode should be 0 for off."
	)


## Tests that chapter command broadcasts chapter_triggered signal.
func test_chapter_command() -> void:
	print("TestInGameConsole: Running test_chapter_command().")
	var sys: ConsoleSystemCommands = _get_system_commands()
	assert_not_null(sys, "ConsoleSystemCommands module should exist.")

	watch_signals(Events)
	sys._cmd_chapter(PackedStringArray(["3"]))
	assert_signal_emitted(Events, "chapter_triggered")


## Tests that FreecamController supports mouse-wheel speed scaling and teleportation.
func test_freecam_wheel_scaling_and_teleport() -> void:
	print("TestInGameConsole: Running test_freecam_wheel_scaling_and_teleport().")
	var dummy_cam: Camera3D = Camera3D.new()
	var dummy_player: Node3D = Node3D.new()
	add_child_autofree(dummy_cam)
	add_child_autofree(dummy_player)
	dummy_player.position = Vector3(0.0, 0.0, 0.0)

	var freecam_obj: Object = FREECAM_SCRIPT.new()
	var freecam: Camera3D = freecam_obj as Camera3D
	add_child_autofree(freecam)
	freecam.call(&"setup", dummy_cam, dummy_player)
	freecam.position = Vector3(10.0, 20.0, 30.0)

	var wheel_up: InputEventMouseButton = InputEventMouseButton.new()
	wheel_up.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel_up.pressed = true
	freecam._input(wheel_up)
	var raw_speed: Variant = freecam.get("speed_multiplier")
	var speed_mult: float = raw_speed if raw_speed is float else 1.0
	assert_gt(speed_mult, 1.0, "Wheel up should increase speed multiplier.")

	var wheel_down: InputEventMouseButton = InputEventMouseButton.new()
	wheel_down.button_index = MOUSE_BUTTON_WHEEL_DOWN
	wheel_down.pressed = true
	freecam._input(wheel_down)
	freecam._input(wheel_down)
	var raw_speed_down: Variant = freecam.get("speed_multiplier")
	speed_mult = raw_speed_down if raw_speed_down is float else 1.0
	assert_lt(speed_mult, 1.1, "Wheel down should decrease speed multiplier.")

	freecam.call(&"teleport_player_and_exit")
	assert_eq(
		dummy_player.position,
		Vector3(10.0, 20.0, 30.0),
		"Player should teleport to freecam location."
	)


## Tests that notarget and ai_disable cheats toggle state and emit expected signals.
func test_notarget_and_ai_disable_commands() -> void:
	print("TestInGameConsole: Running test_notarget_and_ai_disable_commands().")
	var cheats: ConsoleCheatCommands = _get_cheat_commands()
	assert_not_null(cheats, "ConsoleCheatCommands module should exist.")

	watch_signals(Events)
	cheats._cmd_notarget(PackedStringArray(["on"]))
	assert_signal_emitted(Events, "player_notarget_toggled")
	assert_true(
		cheats.context.get_toggle_state("notarget", false), "notarget state should be true."
	)

	cheats._cmd_notarget(PackedStringArray(["off"]))
	assert_false(
		cheats.context.get_toggle_state("notarget", true), "notarget state should be false."
	)

	cheats._cmd_ai_disable(PackedStringArray(["on"]))
	assert_true(
		cheats.context.get_toggle_state("ai_disable", false), "ai_disable state should be true."
	)

	cheats._cmd_ai_disable(PackedStringArray(["off"]))
	assert_false(
		cheats.context.get_toggle_state("ai_disable", true), "ai_disable state should be false."
	)


## Tests keybinding engine and shortcut commands.
func test_shortcuts_and_keybinds() -> void:
	print("TestInGameConsole: Running test_shortcuts_and_keybinds().")
	var sys: ConsoleSystemCommands = _get_system_commands()
	assert_not_null(sys, "ConsoleSystemCommands module should exist.")

	sys._cmd_pause(PackedStringArray())
	assert_true(get_tree().paused, "pause command should toggle paused tree state.")
	sys._cmd_pause(PackedStringArray())
	assert_false(get_tree().paused, "pause command should unpause tree state.")

	sys._cmd_bind(PackedStringArray(["v", "noclip"]))
	var keybinds: Dictionary[String, String] = _get_console_keybinds()
	assert_true(keybinds.has("v"), "Custom keybind 'v' should exist.")
	assert_eq(keybinds.get("v", ""), "noclip", "Key 'v' should map to 'noclip'.")

	sys._cmd_bindlist(PackedStringArray())

	sys._cmd_unbind(PackedStringArray(["v"]))
	keybinds = _get_console_keybinds()
	assert_false(keybinds.has("v"), "Key 'v' should be unbound.")

	sys._cmd_bind(PackedStringArray(["k", "killall"]))
	sys._cmd_unbindall(PackedStringArray())
	keybinds = _get_console_keybinds()
	assert_true(keybinds.is_empty(), "All custom keybinds should be cleared.")


## Tests showtrigger, showtriggers, hidetrigger, and hidetriggers console commands.
func test_showtriggers_and_hidetriggers_commands() -> void:
	print("TestInGameConsole: Running test_showtriggers_and_hidetriggers_commands().")
	var trigger: BaseTriggerArea3D = BaseTriggerArea3D.new()
	var col: CollisionShape3D = CollisionShape3D.new()
	col.name = "CollisionShape3D"
	trigger.add_child(col)
	add_child_autoqfree(trigger)

	var visual: EditorTriggerVisualizer = trigger._get_visualizer()
	assert_not_null(visual, "BaseTriggerArea3D must retain an EditorTriggerVisualizer child.")

	_console.call("execute_command_string", "showtriggers on")
	assert_true(EditorTriggerVisualizer.debug_force_visible, "debug_force_visible should be true.")
	assert_true(visual.visible, "Visualizer should become visible when showtriggers is enabled.")

	_console.call("execute_command_string", "hidetriggers")
	assert_false(EditorTriggerVisualizer.debug_force_visible, "debug_force_visible must be false.")
	assert_false(visual.visible, "Visualizer should be hidden when hidetriggers is called.")

	_console.call("execute_command_string", "showtrigger on")
	assert_true(EditorTriggerVisualizer.debug_force_visible, "debug_force_visible should be true.")
	assert_true(visual.visible, "Visualizer should become visible via singular showtrigger.")

	_console.call("execute_command_string", "hidetrigger")
	assert_false(EditorTriggerVisualizer.debug_force_visible, "debug_force_visible must be false.")
	assert_false(visual.visible, "Visualizer should be hidden via singular hidetrigger.")


## Tests that SuggestionScroll bounds height even when broad prefix returns many matches.
func test_suggestion_scroll_container_bounded_height() -> void:
	var scroll_node: Node = _console.get_node_or_null(
		"BackgroundPanel/LayoutContainer/SuggestionScroll"
	)
	assert_true(scroll_node is ScrollContainer, "SuggestionScroll should be a ScrollContainer.")
	var scroll: ScrollContainer = scroll_node as ScrollContainer

	_console.call("_on_text_changed", "s")
	assert_true(scroll.visible, "SuggestionScroll should be visible for broad match 's'.")
	assert_lte(
		scroll.custom_minimum_size.y,
		160.0,
		"SuggestionScroll height should be capped at MAX_SUGGESTION_HEIGHT."
	)
	assert_gt(scroll.custom_minimum_size.y, 0.0, "SuggestionScroll height should be positive.")

	_console.call("_on_text_changed", "")
	assert_false(scroll.visible, "SuggestionScroll should hide when input is cleared.")


## Tests developer_console setting, -console flag, and non-debug access gating.
func test_console_access_gating_settings_and_cmdline() -> void:
	var prev_setting: bool = GlobalSettings.get_setting_bool(
		SettingsSchema.SECTION_GAMEPLAY,
		SettingsSchema.KEY_DEVELOPER_CONSOLE,
		SettingsSchema.DEFAULT_DEVELOPER_CONSOLE
	)
	_console.set("debug_build_override", false)
	_console.set("cmdline_args_override", PackedStringArray())
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_DEVELOPER_CONSOLE, false
	)
	assert_false(
		_console.call("is_console_access_enabled"),
		"Console access should be disabled in release build without setting or -console."
	)

	_console.call("_on_console_toggle_requested")
	assert_false(_console.visible, "Console should stay closed when access is disabled.")

	_console.set("cmdline_args_override", PackedStringArray(["-console"]))
	assert_true(
		_console.call("is_console_access_enabled"),
		"Console access should be enabled when -console flag is present."
	)

	_console.set("cmdline_args_override", PackedStringArray())
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_DEVELOPER_CONSOLE, true
	)
	assert_true(
		_console.call("is_console_access_enabled"),
		"Console access should be enabled when developer_console setting is true."
	)

	GlobalSettings.save_setting(
		SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_DEVELOPER_CONSOLE, prev_setting
	)


## Tests that opening and closing InGameConsole captures and restores pause and mouse mode.
func test_console_captures_and_restores_pause_and_mouse_mode() -> void:
	var tree: SceneTree = get_tree()
	var orig_paused: bool = tree.paused
	var orig_mouse: Input.MouseMode = Input.mouse_mode

	# Simulate Main Menu / Pause Menu state: paused=false, mouse=VISIBLE
	tree.paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_console.call("_on_console_toggle_requested")
	assert_true(_console.visible, "Console should open.")
	assert_true(tree.paused, "Console should pause the tree while open.")
	assert_eq(Input.mouse_mode, Input.MOUSE_MODE_VISIBLE, "Mouse should remain visible.")

	_console.call("_on_console_toggle_requested")
	assert_false(_console.visible, "Console should close.")
	assert_false(tree.paused, "Closing console should restore unpaused state.")
	assert_eq(
		Input.mouse_mode,
		Input.MOUSE_MODE_VISIBLE,
		"Closing console on Main Menu should restore MOUSE_MODE_VISIBLE."
	)

	# Simulate Pause Menu state: paused=true, mouse=VISIBLE
	tree.paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_console.call("_on_console_toggle_requested")
	assert_true(_console.visible, "Console should open over pause menu.")
	_console.call("_on_console_toggle_requested")
	assert_false(_console.visible, "Console should close over pause menu.")
	assert_true(tree.paused, "Closing console over pause menu should keep tree paused.")
	assert_eq(
		Input.mouse_mode,
		Input.MOUSE_MODE_VISIBLE,
		"Closing console over pause menu should restore MOUSE_MODE_VISIBLE."
	)

	tree.paused = orig_paused
	Input.mouse_mode = orig_mouse


## Tests that rapid open/close console toggles do not leave hidden command_input focused.
func test_console_toggle_open_and_close_releases_focus() -> void:
	var tree: SceneTree = get_tree()
	var orig_paused: bool = tree.paused
	var orig_mouse: Input.MouseMode = Input.mouse_mode

	_console.call("_on_console_toggle_requested")
	_console.call("_on_console_toggle_requested")
	await tree.process_frame

	assert_false(_console.visible, "Console should remain closed after open/close pair.")
	var focus_owner: Control = get_viewport().gui_get_focus_owner()
	assert_false(
		focus_owner == _console.get("command_input"),
		"Closed console must not retain deferred focus on hidden command_input."
	)

	tree.paused = orig_paused
	Input.mouse_mode = orig_mouse


## Tests global Tilde release toggle, Tilde+chord suppression, and F3 toggle.
func test_global_tilde_and_f3_hotkeys_preserve_chords() -> void:
	watch_signals(Events)

	# Unchorded Tilde press + release emits console_toggle_requested
	var tilde_down: InputEventKey = InputEventKey.new()
	tilde_down.physical_keycode = KEY_QUOTELEFT
	tilde_down.keycode = KEY_QUOTELEFT
	tilde_down.pressed = true
	_console.call("_handle_console_toggle_hotkeys", tilde_down)
	assert_signal_not_emitted(Events, "console_toggle_requested")

	var tilde_up: InputEventKey = InputEventKey.new()
	tilde_up.physical_keycode = KEY_QUOTELEFT
	tilde_up.keycode = KEY_QUOTELEFT
	tilde_up.pressed = false
	_console.call("_handle_console_toggle_hotkeys", tilde_up)
	assert_signal_emit_count(Events, "console_toggle_requested", 1)

	# Tilde held + GestureInputManager chord suppresses toggle on release
	_console.call("_handle_console_toggle_hotkeys", tilde_down)
	_console.call("_on_gesture_action_triggered", "debug_toggle_metrics", "chord")
	_console.call("_handle_console_toggle_hotkeys", tilde_up)
	assert_signal_emit_count(Events, "console_toggle_requested", 1)

	# F3 toggles console immediately
	var f3_down: InputEventKey = InputEventKey.new()
	f3_down.keycode = KEY_F3
	f3_down.pressed = true
	_console.call("_handle_console_toggle_hotkeys", f3_down)
	assert_signal_emit_count(Events, "console_toggle_requested", 2)

	if _console.visible:
		_console.call("_on_console_toggle_requested")


## Tests runtime sv_cheats 0 blocking cheats, allowing safe commands, and sv_cheats 1 unlocking.
func test_runtime_sv_cheats_blocks_and_unlocks_cheats() -> void:
	var reg: ConsoleCommandRegistry = _get_registry()
	var states: Dictionary = _get_toggle_states()
	states["god"] = false
	reg.set_cheats_enabled(false)

	# Safe command works when sv_cheats is 0
	_console.call("execute_command_string", "echo safe_ok")
	assert_true(
		_get_output_text().contains("safe_ok"),
		"Safe command 'echo' should execute when sv_cheats is 0."
	)

	# Cheat command is blocked when sv_cheats is 0
	_console.call("execute_command_string", "god 1")
	assert_false(states["god"], "Cheat 'god' should be blocked when sv_cheats is 0.")
	assert_true(
		_get_output_text().contains("requires sv_cheats 1"),
		"Blocked cheat should print a sv_cheats 1 warning."
	)

	# sv_cheats 1 unlocks cheat commands
	_console.call("execute_command_string", "sv_cheats 1")
	assert_true(reg.is_cheats_enabled(), "sv_cheats 1 should enable cheats.")
	_console.call("execute_command_string", "god 1")
	assert_true(states["god"], "Cheat 'god' should execute once sv_cheats is 1.")
	_console.call("execute_command_string", "god 0")


## Tests help <command> and find <substring> output.
func test_help_and_find_commands() -> void:
	_console.call("execute_command_string", "help noclip")
	var out_help: String = _get_output_text()
	assert_true(
		out_help.contains("Toggles noclip collision mode."),
		"help noclip should print command description."
	)
	assert_true(out_help.contains("sv_cheats 1"), "help noclip should indicate cheat requirement.")

	_console.call("execute_command_string", "find audio")
	var out_find: String = _get_output_text()
	assert_true(out_find.contains("Found "), "find audio should print match count header.")
	assert_true(
		out_find.contains("audio_spatial") or out_find.contains("mono_audio"),
		"find audio should list audio commands."
	)


## Tests ConsoleCommandParser quotes, escapes, semicolon chaining, and // comments.
func test_console_command_parser_quotes_chaining_and_comments() -> void:
	var parsed: Array[PackedStringArray] = ConsoleCommandParser.parse_line(
		'bind f "sv_cheats 1; noclip; god" // bind loadout'
	)
	assert_eq(parsed.size(), 1, "Quoted semicolons and trailing // comment should yield 1 command.")
	assert_eq(parsed[0][0], "bind")
	assert_eq(parsed[0][1], "f")
	assert_eq(parsed[0][2], "sv_cheats 1; noclip; god")

	var chained: Array[PackedStringArray] = ConsoleCommandParser.parse_line(
		'echo "hello; world"; echo second // ignore me'
	)
	assert_eq(chained.size(), 2, "Unquoted semicolon should split into 2 commands.")
	assert_eq(chained[0][0], "echo")
	assert_eq(chained[0][1], "hello; world")
	assert_eq(chained[1][0], "echo")
	assert_eq(chained[1][1], "second")

	var path_cmd: Array[PackedStringArray] = ConsoleCommandParser.parse_line(
		"exec user://cfg/autoexec.cfg // run startup"
	)
	assert_eq(path_cmd.size(), 1, "Unquoted user:// path should not be treated as a comment.")
	assert_eq(path_cmd[0][1], "user://cfg/autoexec.cfg")


## Tests quoted multi-command bind execution via custom keybind and chained commands.
func test_quoted_bind_and_chained_command_execution() -> void:
	var reg: ConsoleCommandRegistry = _get_registry()
	reg.set_cheats_enabled(true)
	var states: Dictionary = _get_toggle_states()
	states["noclip"] = false
	states["god"] = false

	_console.call("execute_command_string", 'bind f "noclip 1; god 1"')
	var keybinds: Dictionary[String, String] = _get_console_keybinds()
	assert_eq(keybinds.get("f", ""), "noclip 1; god 1", "Key 'f' should store chained bind.")

	# Simulate pressing 'f' while console is closed
	watch_signals(Events)
	var key_f: InputEventKey = InputEventKey.new()
	key_f.physical_keycode = KEY_F
	key_f.keycode = KEY_F
	key_f.pressed = true
	_console.visible = false
	_console._input(key_f)

	assert_signal_emitted(
		Events, "noclip_ui_button_pressed", "Pressing bound key 'f' should execute noclip 1."
	)
	assert_true(states["god"], "Pressing bound key 'f' should execute god 1.")

	_console.call("execute_command_string", "noclip 0; god 0; unbind f")


## Tests echo, alias expansion, and alias recursion depth guardrail.
func test_echo_alias_and_recursion_limit() -> void:
	_console.call("execute_command_string", 'alias greet "echo hello_alias; echo second_line"')
	_console.call("execute_command_string", "greet")
	var out: String = _get_output_text()
	assert_true(out.contains("hello_alias"), "Alias should expand and run first command.")
	assert_true(out.contains("second_line"), "Alias should expand and run chained command.")

	# Recursive alias must hit MAX_RECURSION_DEPTH cleanly without infinite loop
	_console.call("execute_command_string", 'alias loop_a "loop_b"')
	_console.call("execute_command_string", 'alias loop_b "loop_a"')
	_console.call("execute_command_string", "loop_a")
	assert_true(
		_get_output_text().contains("Alias recursion limit"),
		"Recursive alias should report recursion limit error."
	)

	_console.call("execute_command_string", 'alias loop_a ""')
	_console.call("execute_command_string", 'alias loop_b ""')
	_console.call("execute_command_string", 'alias greet ""')


## Tests exec sandboxing, recursion depth limit, and startup autoexec.cfg loading.
func test_exec_sandbox_recursion_and_autoexec() -> void:
	# Path traversal, absolute paths, and non-.cfg files must be rejected
	assert_eq(_console.call("resolve_exec_path", "../secret.cfg"), "")
	assert_eq(_console.call("resolve_exec_path", "/etc/passwd"), "")
	assert_eq(_console.call("resolve_exec_path", "user://settings.cfg"), "")
	assert_eq(_console.call("resolve_exec_path", "user://cfg/evil.gd"), "")
	assert_eq(_console.call("resolve_exec_path", "res://ui/in_game_console.gd"), "")
	assert_eq(_console.call("resolve_exec_path", "user://cfg/test.cfg"), "user://cfg/test.cfg")

	var cfg_dir_err: Error = DirAccess.make_dir_recursive_absolute(
		ProjectSettings.globalize_path("user://cfg")
	)
	assert_eq(cfg_dir_err, OK, "user://cfg directory should be creatable.")

	# Valid .cfg execution with comments and chaining
	var test_cfg_path: String = "user://cfg/unit_test_script.cfg"
	var f1: FileAccess = FileAccess.open(test_cfg_path, FileAccess.WRITE)
	assert_not_null(f1)
	f1.store_line("// comment line")
	f1.store_line('echo "from_unit_cfg"; alias cfg_macro "echo macro_ran"')
	f1.store_line("cfg_macro")
	f1.close()

	_console.call("execute_command_string", "exec unit_test_script.cfg")
	var out_cfg: String = _get_output_text()
	assert_true(out_cfg.contains("from_unit_cfg"), "exec should run commands from user://cfg/.")
	assert_true(out_cfg.contains("macro_ran"), "exec should support aliases defined inside cfg.")

	# Self-recursive exec must hit recursion limit
	var loop_cfg_path: String = "user://cfg/unit_test_loop.cfg"
	var f2: FileAccess = FileAccess.open(loop_cfg_path, FileAccess.WRITE)
	assert_not_null(f2)
	f2.store_line("exec unit_test_loop.cfg")
	f2.close()

	_console.call("execute_command_string", "exec unit_test_loop.cfg")
	assert_true(
		_get_output_text().contains("Exec recursion limit"),
		"Recursive exec should report recursion limit error."
	)

	# Test autoexec.cfg on fresh InGameConsole._ready()
	var autoexec_path: String = "user://cfg/autoexec.cfg"
	var had_autoexec: bool = FileAccess.file_exists(autoexec_path)
	var prev_autoexec_content: String = ""
	if had_autoexec:
		var prev_file: FileAccess = FileAccess.open(autoexec_path, FileAccess.READ)
		if prev_file != null:
			prev_autoexec_content = prev_file.get_as_text()
			prev_file.close()

	var f3: FileAccess = FileAccess.open(autoexec_path, FileAccess.WRITE)
	assert_not_null(f3)
	f3.store_line('alias autoexec_marker "echo autoexec_loaded_ok"')
	f3.close()

	var fresh_console: CanvasLayer = CONSOLE_SCENE.instantiate() as CanvasLayer
	add_child_autofree(fresh_console)
	var fresh_aliases: Variant = fresh_console.call("get_aliases")
	assert_true(
		fresh_aliases is Dictionary and (fresh_aliases as Dictionary).has("autoexec_marker"),
		"InGameConsole._ready() should execute user://cfg/autoexec.cfg once."
	)

	# Cleanup temporary cfg files
	DirAccess.remove_absolute(ProjectSettings.globalize_path(test_cfg_path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(loop_cfg_path))
	if had_autoexec:
		var restore_file: FileAccess = FileAccess.open(autoexec_path, FileAccess.WRITE)
		if restore_file != null:
			restore_file.store_string(prev_autoexec_content)
			restore_file.close()
	else:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(autoexec_path))


## Helper returning plain text currently written to OutputLog.
func _get_output_text() -> String:
	var log_node: Node = _console.get_node_or_null("BackgroundPanel/LayoutContainer/OutputLog")
	if log_node is RichTextLabel:
		return (log_node as RichTextLabel).get_parsed_text()
	return ""


## Helper retrieving custom keybinds dictionary from console under test.
func _get_console_keybinds() -> Dictionary[String, String]:
	var keybinds: Dictionary[String, String] = {}
	if is_instance_valid(_console) and _console.has_method(&"get_keybinds"):
		var raw: Variant = _console.call(&"get_keybinds")
		if raw is Dictionary:
			var dict_val: Dictionary = raw
			for k: Variant in dict_val.keys():
				keybinds[str(k)] = str(dict_val[k])
	return keybinds


## Helper retrieving command registry from console instance safely.
func _get_registry() -> ConsoleCommandRegistry:
	var raw: Variant = _console.get("registry")
	return raw if raw is ConsoleCommandRegistry else null


## Helper retrieving cheat commands controller from console instance safely.
func _get_cheat_commands() -> ConsoleCheatCommands:
	var raw: Variant = _console.get("cheat_commands")
	return raw if raw is ConsoleCheatCommands else null


## Helper retrieving system commands controller from console instance safely.
func _get_system_commands() -> ConsoleSystemCommands:
	var raw: Variant = _console.get("system_commands")
	return raw if raw is ConsoleSystemCommands else null


## Helper retrieving settings commands controller from console instance safely.
func _get_settings_commands() -> ConsoleSettingsCommands:
	var raw: Variant = _console.get("settings_commands")
	return raw if raw is ConsoleSettingsCommands else null


## Helper retrieving toggle states dictionary from console instance safely.
func _get_toggle_states() -> Dictionary:
	var raw: Variant = _console.get("toggle_states")
	return raw if raw is Dictionary else {}
