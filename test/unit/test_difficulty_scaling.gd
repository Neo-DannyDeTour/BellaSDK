## Unit tests for centralized difficulty scaling across config, combat, ammo, UI, and console.
class_name TestDifficultyScaling
extends GutTest

const GAMEPLAY_PANEL_SCENE: PackedScene = preload("res://ui/GameplayPanel.tscn")
const CHAPTER_SCREEN_SCENE: PackedScene = preload("res://ui/menu_chapter_screen.tscn")
const CONSOLE_SCENE: PackedScene = preload("res://ui/in_game_console.tscn")

var _saved_difficulty: int = SettingsSchema.DEFAULT_DIFFICULTY
var _saved_godmode: bool = false
var _saved_locale: String = "en"


## Lightweight weapon fixture for verifying ammo pickup scaling.
class MockScalableWeapon:
	extends Node3D

	var ammo_type: StringName = &"pistol"
	var ammo_capacity: int = 20
	var reserve_ammo: int = 0
	var weapon_tag: String = "mock_pistol"
	var default_slot: int = 0

	func sync_ammo_ui() -> void:
		pass


## Saves global state and resets difficulty to Normal before each test.
func before_each() -> void:
	_saved_difficulty = GlobalSettings.get_setting_int(
		SettingsSchema.SECTION_GAMEPLAY,
		SettingsSchema.KEY_DIFFICULTY,
		SettingsSchema.DEFAULT_DIFFICULTY
	)
	_saved_godmode = Events.is_godmode
	_saved_locale = TranslationServer.get_locale()
	Events.is_godmode = false
	TranslationServer.set_locale("en")
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_GAMEPLAY,
		SettingsSchema.KEY_DIFFICULTY,
		DifficultyConfig.DIFFICULTY_NORMAL
	)


## Restores global state after each test to prevent cross-test pollution.
func after_each() -> void:
	Events.is_godmode = _saved_godmode
	TranslationServer.set_locale(_saved_locale)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_DIFFICULTY, _saved_difficulty
	)


## Verifies DifficultyConfig multipliers, scaling math, clamping, and fallback behavior.
func test_difficulty_config_multipliers_and_fallbacks() -> void:
	# Easy (0)
	assert_almost_eq(
		DifficultyConfig.get_player_damage_multiplier(DifficultyConfig.DIFFICULTY_EASY), 0.50, 0.001
	)
	assert_almost_eq(
		DifficultyConfig.get_enemy_damage_multiplier(DifficultyConfig.DIFFICULTY_EASY), 1.50, 0.001
	)
	assert_almost_eq(
		DifficultyConfig.get_ammo_quantity_multiplier(DifficultyConfig.DIFFICULTY_EASY), 1.20, 0.001
	)

	# Normal (1)
	assert_almost_eq(
		DifficultyConfig.get_player_damage_multiplier(DifficultyConfig.DIFFICULTY_NORMAL),
		1.00,
		0.001
	)
	assert_almost_eq(
		DifficultyConfig.get_enemy_damage_multiplier(DifficultyConfig.DIFFICULTY_NORMAL),
		1.00,
		0.001
	)
	assert_almost_eq(
		DifficultyConfig.get_ammo_quantity_multiplier(DifficultyConfig.DIFFICULTY_NORMAL),
		1.00,
		0.001
	)

	# Hard (2)
	assert_almost_eq(
		DifficultyConfig.get_player_damage_multiplier(DifficultyConfig.DIFFICULTY_HARD), 1.50, 0.001
	)
	assert_almost_eq(
		DifficultyConfig.get_enemy_damage_multiplier(DifficultyConfig.DIFFICULTY_HARD), 0.75, 0.001
	)
	assert_almost_eq(
		DifficultyConfig.get_ammo_quantity_multiplier(DifficultyConfig.DIFFICULTY_HARD), 0.60, 0.001
	)

	# Out-of-range values fall back safely to Normal (1).
	assert_eq(DifficultyConfig.normalize_difficulty(-5), DifficultyConfig.DIFFICULTY_NORMAL)
	assert_eq(DifficultyConfig.normalize_difficulty(99), DifficultyConfig.DIFFICULTY_NORMAL)
	assert_almost_eq(DifficultyConfig.get_player_damage_multiplier(-1), 1.00, 0.001)
	assert_almost_eq(DifficultyConfig.get_enemy_damage_multiplier(42), 1.00, 0.001)
	assert_almost_eq(DifficultyConfig.get_ammo_quantity_multiplier(42), 1.00, 0.001)

	# Positive hits and ammo clamp to at least 1; non-positive stays <= 0.
	assert_eq(DifficultyConfig.scale_damage_for_level(1, true, DifficultyConfig.DIFFICULTY_EASY), 1)
	assert_eq(DifficultyConfig.scale_damage_for_level(0, true, DifficultyConfig.DIFFICULTY_HARD), 0)
	assert_eq(DifficultyConfig.scale_ammo_for_level(1, DifficultyConfig.DIFFICULTY_HARD), 1)
	assert_eq(DifficultyConfig.scale_ammo_for_level(0, DifficultyConfig.DIFFICULTY_EASY), 0)

	# Skill argument parser accepts 1/2/3 and easy/normal/hard.
	assert_eq(DifficultyConfig.parse_skill_arg("1"), DifficultyConfig.DIFFICULTY_EASY)
	assert_eq(DifficultyConfig.parse_skill_arg("easy"), DifficultyConfig.DIFFICULTY_EASY)
	assert_eq(DifficultyConfig.parse_skill_arg("2"), DifficultyConfig.DIFFICULTY_NORMAL)
	assert_eq(DifficultyConfig.parse_skill_arg("Normal"), DifficultyConfig.DIFFICULTY_NORMAL)
	assert_eq(DifficultyConfig.parse_skill_arg("3"), DifficultyConfig.DIFFICULTY_HARD)
	assert_eq(DifficultyConfig.parse_skill_arg("HARD"), DifficultyConfig.DIFFICULTY_HARD)
	assert_eq(DifficultyConfig.parse_skill_arg("nightmare"), -1)


## Verifies HealthComponent scales player and enemy damage per preset, preserves godmode & unscaled.
func test_health_component_difficulty_scaling_godmode_and_unscaled() -> void:
	var player_actor: Node3D = Node3D.new()
	add_child_autofree(player_actor)
	var player_hc: HealthComponent = HealthComponent.new()
	player_hc.is_player_health = true
	player_hc.max_health = 100
	player_actor.add_child(player_hc)
	player_hc.current_health = 100

	var enemy_actor: Node3D = Node3D.new()
	add_child_autofree(enemy_actor)
	var enemy_hc: HealthComponent = HealthComponent.new()
	enemy_hc.is_player_health = false
	enemy_hc.max_health = 100
	enemy_actor.add_child(enemy_hc)
	enemy_hc.current_health = 100

	# Easy (0): 20 dmg -> 10 player, 30 enemy
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_GAMEPLAY,
		SettingsSchema.KEY_DIFFICULTY,
		DifficultyConfig.DIFFICULTY_EASY
	)
	player_hc.take_damage(20)
	enemy_hc.take_damage(20)
	assert_eq(player_hc.current_health, 90, "Easy should halve incoming player damage (20 -> 10).")
	assert_eq(enemy_hc.current_health, 70, "Easy should boost enemy damage taken (20 -> 30).")

	# Normal (1): 20 dmg -> 20 player, 20 enemy
	player_hc.current_health = 100
	enemy_hc.current_health = 100
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_GAMEPLAY,
		SettingsSchema.KEY_DIFFICULTY,
		DifficultyConfig.DIFFICULTY_NORMAL
	)
	player_hc.take_damage(20)
	enemy_hc.take_damage(20)
	assert_eq(player_hc.current_health, 80, "Normal should apply 1.0x player damage.")
	assert_eq(enemy_hc.current_health, 80, "Normal should apply 1.0x enemy damage.")

	# Hard (2): 20 dmg -> 30 player, 15 enemy
	player_hc.current_health = 100
	enemy_hc.current_health = 100
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_GAMEPLAY,
		SettingsSchema.KEY_DIFFICULTY,
		DifficultyConfig.DIFFICULTY_HARD
	)
	player_hc.take_damage(20)
	enemy_hc.take_damage(20)
	assert_eq(player_hc.current_health, 70, "Hard should increase player damage (20 -> 30).")
	assert_eq(enemy_hc.current_health, 85, "Hard should reduce enemy damage taken (20 -> 15).")

	# Godmode still blocks all player damage on Hard.
	player_hc.current_health = 100
	Events.is_godmode = true
	player_hc.take_damage(50)
	assert_eq(player_hc.current_health, 100, "Godmode must block player damage on Hard.")
	Events.is_godmode = false

	# Unscaled hits bypass Easy reduction (e.g., lethal fall / self-destruct).
	player_hc.current_health = 100
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_GAMEPLAY,
		SettingsSchema.KEY_DIFFICULTY,
		DifficultyConfig.DIFFICULTY_EASY
	)
	player_hc.take_damage(100, Vector3.INF, true)
	assert_eq(player_hc.current_health, 0, "Unscaled lethal damage must not be weakened on Easy.")


## Verifies WeaponInventoryComponent.add_ammo scales pickups and allows exact cheat grants.
func test_weapon_inventory_ammo_scaling_and_exact_cheat() -> void:
	var inv: WeaponInventoryComponent = WeaponInventoryComponent.new()
	add_child_autofree(inv)
	var weapon: MockScalableWeapon = MockScalableWeapon.new()
	add_child_autofree(weapon)
	inv.register_weapon(weapon)

	# Easy: 10 rounds -> 12
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_GAMEPLAY,
		SettingsSchema.KEY_DIFFICULTY,
		DifficultyConfig.DIFFICULTY_EASY
	)
	weapon.reserve_ammo = 0
	inv.add_ammo(&"pistol", 10)
	assert_eq(weapon.reserve_ammo, 12, "Easy should grant 1.2x ammo (10 -> 12).")

	# Normal: 10 rounds -> 10
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_GAMEPLAY,
		SettingsSchema.KEY_DIFFICULTY,
		DifficultyConfig.DIFFICULTY_NORMAL
	)
	weapon.reserve_ammo = 0
	inv.add_ammo(&"pistol", 10)
	assert_eq(weapon.reserve_ammo, 10, "Normal should grant 1.0x ammo (10 -> 10).")

	# Hard: 10 rounds -> 6
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_GAMEPLAY,
		SettingsSchema.KEY_DIFFICULTY,
		DifficultyConfig.DIFFICULTY_HARD
	)
	weapon.reserve_ammo = 0
	inv.add_ammo(&"pistol", 10)
	assert_eq(weapon.reserve_ammo, 6, "Hard should grant 0.6x ammo (10 -> 6).")

	# Exact cheat grant bypasses difficulty scaling even on Hard.
	weapon.reserve_ammo = 0
	inv.add_ammo(&"pistol", 10, false)
	assert_eq(weapon.reserve_ammo, 10, "Unscaled cheat ammo grant should add exact amount.")


## Verifies GameplayPanel and ChapterScreen bind DifficultyOption to GlobalSettings.
func test_gameplay_panel_and_chapter_screen_difficulty_selectors() -> void:
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_GAMEPLAY,
		SettingsSchema.KEY_DIFFICULTY,
		DifficultyConfig.DIFFICULTY_HARD
	)

	var gameplay: GameplayPanel = GAMEPLAY_PANEL_SCENE.instantiate() as GameplayPanel
	var chapter: ChapterScreen = CHAPTER_SCREEN_SCENE.instantiate() as ChapterScreen
	add_child_autofree(gameplay)
	add_child_autofree(chapter)

	assert_not_null(gameplay.difficulty_option)
	assert_true(gameplay.difficulty_option.visible)
	assert_eq(gameplay.difficulty_option.item_count, 3)
	assert_eq(gameplay.difficulty_option.get_item_text(0), "Easy")
	assert_eq(gameplay.difficulty_option.get_item_text(1), "Normal")
	assert_eq(gameplay.difficulty_option.get_item_text(2), "Hard")
	assert_eq(gameplay.difficulty_option.selected, DifficultyConfig.DIFFICULTY_HARD)

	assert_not_null(chapter.difficulty_option)
	assert_true(chapter.difficulty_option.visible)
	assert_eq(chapter.difficulty_option.item_count, 3)
	assert_eq(chapter.difficulty_option.selected, DifficultyConfig.DIFFICULTY_HARD)

	# Changing selection on ChapterScreen saves to GlobalSettings and syncs GameplayPanel.
	chapter._on_difficulty_selected(DifficultyConfig.DIFFICULTY_EASY)
	assert_eq(
		GlobalSettings.get_setting_int(
			SettingsSchema.SECTION_GAMEPLAY,
			SettingsSchema.KEY_DIFFICULTY,
			SettingsSchema.DEFAULT_DIFFICULTY
		),
		DifficultyConfig.DIFFICULTY_EASY
	)
	assert_eq(gameplay.difficulty_option.selected, DifficultyConfig.DIFFICULTY_EASY)


## Verifies the `skill` console command updates GlobalSettings, syncs UI, and scales combat.
func test_skill_console_command_updates_settings_ui_and_combat() -> void:
	var console: CanvasLayer = CONSOLE_SCENE.instantiate() as CanvasLayer
	var gameplay: GameplayPanel = GAMEPLAY_PANEL_SCENE.instantiate() as GameplayPanel
	add_child_autofree(console)
	add_child_autofree(gameplay)

	var settings_cmds: ConsoleSettingsCommands = (
		console.get("settings_commands") as ConsoleSettingsCommands
	)
	assert_not_null(settings_cmds, "ConsoleSettingsCommands module should exist on InGameConsole.")

	# `skill 3` sets Hard (2) and updates GameplayPanel dropdown immediately.
	settings_cmds._cmd_skill(PackedStringArray(["3"]))
	assert_eq(
		GlobalSettings.get_setting_int(
			SettingsSchema.SECTION_GAMEPLAY,
			SettingsSchema.KEY_DIFFICULTY,
			SettingsSchema.DEFAULT_DIFFICULTY
		),
		DifficultyConfig.DIFFICULTY_HARD
	)
	assert_eq(gameplay.difficulty_option.selected, DifficultyConfig.DIFFICULTY_HARD)

	# `skill easy` sets Easy (0).
	settings_cmds._cmd_skill(PackedStringArray(["easy"]))
	assert_eq(DifficultyConfig.get_current_difficulty(), DifficultyConfig.DIFFICULTY_EASY)
	assert_eq(gameplay.difficulty_option.selected, DifficultyConfig.DIFFICULTY_EASY)

	# `skill hard` sets Hard (2) and applies immediately to HealthComponent.
	settings_cmds._cmd_skill(PackedStringArray(["hard"]))
	var actor: Node3D = Node3D.new()
	add_child_autofree(actor)
	var hc: HealthComponent = HealthComponent.new()
	hc.is_player_health = true
	hc.max_health = 100
	actor.add_child(hc)
	hc.current_health = 100
	hc.take_damage(20)
	assert_eq(hc.current_health, 70, "skill hard should immediately scale player damage to 30.")

	# Invalid argument leaves current setting intact.
	settings_cmds._cmd_skill(PackedStringArray(["invalid_tier"]))
	assert_eq(DifficultyConfig.get_current_difficulty(), DifficultyConfig.DIFFICULTY_HARD)
