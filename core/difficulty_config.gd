## Centralized difficulty preset definitions and Half-Life 2–aligned scaling helpers.
class_name DifficultyConfig
extends RefCounted

## Difficulty tier index for Easy mode.
const DIFFICULTY_EASY: int = 0

## Difficulty tier index for Normal mode (default).
const DIFFICULTY_NORMAL: int = 1

## Difficulty tier index for Hard mode.
const DIFFICULTY_HARD: int = 2

## Minimum valid difficulty index.
const MIN_DIFFICULTY: int = DIFFICULTY_EASY

## Maximum valid difficulty index.
const MAX_DIFFICULTY: int = DIFFICULTY_HARD

## Localization key for the Easy difficulty label.
const LABEL_KEY_EASY: String = "DIFFICULTY_EASY"

## Localization key for the Normal difficulty label.
const LABEL_KEY_NORMAL: String = "DIFFICULTY_NORMAL"

## Localization key for the Hard difficulty label.
const LABEL_KEY_HARD: String = "DIFFICULTY_HARD"

## Ordered localization keys matching difficulty indices 0..2.
const LABEL_KEYS: Array[String] = [LABEL_KEY_EASY, LABEL_KEY_NORMAL, LABEL_KEY_HARD]

## Canonical English preset names matching difficulty indices 0..2.
const DIFFICULTY_NAMES: Array[String] = ["Easy", "Normal", "Hard"]

## Incoming player damage multipliers indexed by difficulty tier (0=Easy, 1=Normal, 2=Hard).
const PLAYER_DAMAGE_MULTIPLIERS: Array[float] = [0.50, 1.00, 1.50]

## Enemy damage taken multipliers indexed by difficulty tier (0=Easy, 1=Normal, 2=Hard).
const ENEMY_DAMAGE_MULTIPLIERS: Array[float] = [1.50, 1.00, 0.75]

## Ammo pickup quantity multipliers indexed by difficulty tier (0=Easy, 1=Normal, 2=Hard).
const AMMO_QUANTITY_MULTIPLIERS: Array[float] = [1.20, 1.00, 0.60]


## Normalizes [param level] to a valid difficulty index in 0..2, falling back to Normal (1).
static func normalize_difficulty(level: int) -> int:
	if level < MIN_DIFFICULTY or level > MAX_DIFFICULTY:
		return DIFFICULTY_NORMAL
	return level


## Returns the currently active difficulty index from [GlobalSettings], normalized to 0..2.
static func get_current_difficulty() -> int:
	if is_instance_valid(GlobalSettings):
		var raw: int = GlobalSettings.get_setting_int(
			SettingsSchema.SECTION_GAMEPLAY,
			SettingsSchema.KEY_DIFFICULTY,
			SettingsSchema.DEFAULT_DIFFICULTY
		)
		return normalize_difficulty(raw)
	return DIFFICULTY_NORMAL


## Returns the incoming player damage multiplier for [param level].
static func get_player_damage_multiplier(level: int) -> float:
	return PLAYER_DAMAGE_MULTIPLIERS[normalize_difficulty(level)]


## Returns the enemy damage taken multiplier for [param level].
static func get_enemy_damage_multiplier(level: int) -> float:
	return ENEMY_DAMAGE_MULTIPLIERS[normalize_difficulty(level)]


## Returns the ammo pickup quantity multiplier for [param level].
static func get_ammo_quantity_multiplier(level: int) -> float:
	return AMMO_QUANTITY_MULTIPLIERS[normalize_difficulty(level)]


## Returns the active incoming player damage multiplier for the current difficulty setting.
static func get_active_player_damage_multiplier() -> float:
	return get_player_damage_multiplier(get_current_difficulty())


## Returns the active enemy damage taken multiplier for the current difficulty setting.
static func get_active_enemy_damage_multiplier() -> float:
	return get_enemy_damage_multiplier(get_current_difficulty())


## Returns the active ammo pickup quantity multiplier for the current difficulty setting.
static func get_active_ammo_quantity_multiplier() -> float:
	return get_ammo_quantity_multiplier(get_current_difficulty())


## Scales [param amount] damage for [param level], clamping any positive hit to at least 1.
static func scale_damage_for_level(amount: int, is_player_target: bool, level: int) -> int:
	if amount <= 0:
		return 0
	var mult: float = (
		get_player_damage_multiplier(level)
		if is_player_target
		else get_enemy_damage_multiplier(level)
	)
	return maxi(1, roundi(float(amount) * mult))


## Scales [param amount] damage using the active difficulty setting.
static func scale_damage(amount: int, is_player_target: bool) -> int:
	return scale_damage_for_level(amount, is_player_target, get_current_difficulty())


## Scales [param amount] ammo pickup for [param level], clamping positive amounts to at least 1.
static func scale_ammo_for_level(amount: int, level: int) -> int:
	if amount <= 0:
		return amount
	var mult: float = get_ammo_quantity_multiplier(level)
	return maxi(1, roundi(float(amount) * mult))


## Scales [param amount] ammo pickup using the active difficulty setting.
static func scale_ammo(amount: int) -> int:
	return scale_ammo_for_level(amount, get_current_difficulty())


## Parses a `skill` console argument (`1`/`2`/`3` or `easy`/`normal`/`hard`) into 0..2, or -1.
static func parse_skill_arg(raw_arg: String) -> int:
	var token: String = raw_arg.strip_edges().to_lower()
	match token:
		"1", "easy":
			return DIFFICULTY_EASY
		"2", "normal":
			return DIFFICULTY_NORMAL
		"3", "hard":
			return DIFFICULTY_HARD
		_:
			return -1


## Converts a 0-based difficulty index (0..2) into the 1-based Half-Life 2 `skill` tier (1..3).
static func to_skill_number(level: int) -> int:
	return normalize_difficulty(level) + 1


## Returns the canonical English name for [param level] ("Easy", "Normal", or "Hard").
static func get_difficulty_name(level: int) -> String:
	return DIFFICULTY_NAMES[normalize_difficulty(level)]


## Returns the translation catalog key for [param level].
static func get_difficulty_label_key(level: int) -> String:
	return LABEL_KEYS[normalize_difficulty(level)]
