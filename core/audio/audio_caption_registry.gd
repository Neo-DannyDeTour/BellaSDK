## Central registry mapping audio resource paths to localized closed-caption metadata.
class_name AudioCaptionRegistry
extends Resource

## Category identifier for enemy and weapon combat audio cues.
const CATEGORY_COMBAT: StringName = &"combat"

## Category identifier for environmental and explosive hazard cues.
const CATEGORY_HAZARD: StringName = &"hazard"

## Category identifier for world interaction feedback cues.
const CATEGORY_INTERACTION: StringName = &"interaction"

## Category identifier for background environmental audio cues.
const CATEGORY_AMBIENT: StringName = &"ambient"

## Low priority tier for ambient cues.
const PRIORITY_LOW: int = 0

## Normal priority tier for world interaction cues.
const PRIORITY_NORMAL: int = 1

## High priority tier for active combat and hazard cues.
const PRIORITY_HIGH: int = 2

## Critical priority tier for imminent lethal threats (aim lock, explosions, orb attacks).
const PRIORITY_CRITICAL: int = 3

## Shared cached default registry instance for zero-allocation runtime lookups.
static var _default_instance: AudioCaptionRegistry = null

## Exported list of audio-to-caption mapping entries.
@export var entries: Array[AudioCaptionEntry] = []

## Cached O(1) lookup table mapping normalized audio resource paths to entries.
var _path_index: Dictionary[String, AudioCaptionEntry] = {}

## Tracks whether [member _path_index] reflects current [member entries].
var _is_index_dirty: bool = true


## Returns true if [param category] represents a combat or hazard threat.
static func is_threat_category(category: StringName) -> bool:
	return category == CATEGORY_COMBAT or category == CATEGORY_HAZARD


## Returns the shared default [AudioCaptionRegistry], building it once on first access.
static func get_default() -> AudioCaptionRegistry:
	if _default_instance == null:
		_default_instance = create_default()
	return _default_instance


## Resets the cached default registry singleton (primarily for unit tests).
static func reset_default() -> void:
	_default_instance = null


## Builds a populated default [AudioCaptionRegistry] covering gameplay audio assets.
static func create_default() -> AudioCaptionRegistry:
	var registry: AudioCaptionRegistry = AudioCaptionRegistry.new()

	# Enemy combat cues
	registry.register_entry(
		"res://assets/sounds/imp/imp_grunt_aggro.wav",
		"CC_IMP_AGGRO",
		CATEGORY_COMBAT,
		PRIORITY_HIGH,
		35.0,
		2.8
	)
	registry.register_entry(
		"res://assets/sounds/ping_emitter_sound.mp3",
		"CC_IMP_AIM_LOCK",
		CATEGORY_COMBAT,
		PRIORITY_CRITICAL,
		40.0,
		2.5
	)
	registry.register_entry(
		"res://assets/sounds/imp/imp_lightning_zap.wav",
		"CC_IMP_ELECTRIC",
		CATEGORY_COMBAT,
		PRIORITY_CRITICAL,
		40.0,
		2.6
	)
	registry.register_entry(
		"res://assets/sounds/imp/imp_grunt_hurt.wav",
		"CC_IMP_HURT",
		CATEGORY_COMBAT,
		PRIORITY_NORMAL,
		30.0,
		2.0
	)
	registry.register_entry(
		"res://assets/sounds/imp/imp_grunt_death.wav",
		"CC_IMP_DEATH",
		CATEGORY_COMBAT,
		PRIORITY_HIGH,
		35.0,
		2.5
	)
	registry.register_entry(
		"res://assets/sounds/imp/imp_laugh_01.wav",
		"CC_IMP_LAUGH",
		CATEGORY_COMBAT,
		PRIORITY_HIGH,
		35.0,
		2.5
	)
	registry.register_entry(
		"res://assets/sounds/imp/imp_laugh_02.wav",
		"CC_IMP_LAUGH",
		CATEGORY_COMBAT,
		PRIORITY_HIGH,
		35.0,
		2.5
	)

	# Weapon combat cues
	registry.register_entry(
		"res://assets/audio/sfx/shotgun_blast.wav",
		"CC_WEAPON_SHOTGUN",
		CATEGORY_COMBAT,
		PRIORITY_HIGH,
		45.0,
		2.2
	)
	registry.register_entry(
		"res://assets/audio/sfx/shotgun_elevenlabs.wav",
		"CC_WEAPON_SHOTGUN",
		CATEGORY_COMBAT,
		PRIORITY_HIGH,
		45.0,
		2.2
	)
	registry.register_entry(
		"res://assets/audio/sfx/shotgun_elevenlabs.mp3",
		"CC_WEAPON_SHOTGUN",
		CATEGORY_COMBAT,
		PRIORITY_HIGH,
		45.0,
		2.2
	)
	registry.register_entry(
		"res://assets/audio/test_shotgun.wav",
		"CC_WEAPON_SHOTGUN",
		CATEGORY_COMBAT,
		PRIORITY_HIGH,
		45.0,
		2.2
	)

	# Hazard cues
	registry.register_entry(
		"res://assets/sounds/watch_out_hazard_sound.mp3",
		"CC_HAZARD_WARNING",
		CATEGORY_HAZARD,
		PRIORITY_CRITICAL,
		35.0,
		2.8
	)
	registry.register_entry(
		"res://assets/audio/sfx/fire/fire_crackle_loop.wav",
		"CC_FIRE_CRACKLE",
		CATEGORY_HAZARD,
		PRIORITY_NORMAL,
		18.0,
		2.5
	)
	registry.register_entry(
		"res://assets/sounds/hydraulic_air_release.mp3",
		"CC_HYDRAULIC_HISS",
		CATEGORY_HAZARD,
		PRIORITY_HIGH,
		25.0,
		2.5
	)

	# World interaction cues (doors, keypads, buttons, dispensers, mechanisms)
	registry.register_entry(
		"res://assets/sounds/Keypad.wav",
		"CC_KEYPAD_BEEP",
		CATEGORY_INTERACTION,
		PRIORITY_NORMAL,
		16.0,
		2.0
	)
	registry.register_entry(
		"res://assets/sounds/7_Door.wav",
		"CC_DOOR_SWING",
		CATEGORY_INTERACTION,
		PRIORITY_NORMAL,
		20.0,
		2.2
	)
	registry.register_entry(
		"res://assets/sounds/18_LightSwitch.wav",
		"CC_DOOR_LOCKED",
		CATEGORY_INTERACTION,
		PRIORITY_NORMAL,
		16.0,
		2.0
	)
	registry.register_entry(
		"res://assets/sounds/16_HydraulicDoor.wav",
		"CC_HYDRAULIC_DOOR",
		CATEGORY_INTERACTION,
		PRIORITY_NORMAL,
		25.0,
		2.5
	)
	registry.register_entry(
		"res://assets/audio/sfx/fence_door_open.wav",
		"CC_FENCE_DOOR_OPEN",
		CATEGORY_INTERACTION,
		PRIORITY_NORMAL,
		20.0,
		2.2
	)
	registry.register_entry(
		"res://assets/audio/sfx/fence_door_close.wav",
		"CC_FENCE_DOOR_CLOSE",
		CATEGORY_INTERACTION,
		PRIORITY_NORMAL,
		20.0,
		2.2
	)
	registry.register_entry(
		"res://assets/audio/sfx/fence_door_shake_01.wav",
		"CC_FENCE_DOOR_RATTLE",
		CATEGORY_INTERACTION,
		PRIORITY_NORMAL,
		18.0,
		2.0
	)
	registry.register_entry(
		"res://assets/audio/sfx/fence_door_shake_02.wav",
		"CC_FENCE_DOOR_RATTLE",
		CATEGORY_INTERACTION,
		PRIORITY_NORMAL,
		18.0,
		2.0
	)
	registry.register_entry(
		"res://assets/audio/sfx/fence_door_shake_03.wav",
		"CC_FENCE_DOOR_RATTLE",
		CATEGORY_INTERACTION,
		PRIORITY_NORMAL,
		18.0,
		2.0
	)
	registry.register_entry(
		"res://assets/sounds/Button.mp3",
		"CC_BUTTON_CLICK",
		CATEGORY_INTERACTION,
		PRIORITY_NORMAL,
		15.0,
		1.8
	)
	registry.register_entry(
		"res://assets/sounds/Valve_Move.wav",
		"CC_VALVE_TURN",
		CATEGORY_INTERACTION,
		PRIORITY_NORMAL,
		18.0,
		2.2
	)
	registry.register_entry(
		"res://assets/audio/sfx/health_dispenser_heal_01.wav",
		"CC_HEALTH_DISPENSER_HEAL",
		CATEGORY_INTERACTION,
		PRIORITY_NORMAL,
		16.0,
		2.4
	)
	registry.register_entry(
		"res://assets/audio/sfx/health_dispenser_heal_02.wav",
		"CC_HEALTH_DISPENSER_HEAL",
		CATEGORY_INTERACTION,
		PRIORITY_NORMAL,
		16.0,
		2.4
	)
	registry.register_entry(
		"res://assets/audio/sfx/health_dispenser_close.wav",
		"CC_HEALTH_DISPENSER_CLOSE",
		CATEGORY_INTERACTION,
		PRIORITY_NORMAL,
		16.0,
		2.0
	)
	registry.register_entry(
		"res://assets/audio/sfx/ramp_stop_clunk.wav",
		"CC_HEAVY_CLUNK",
		CATEGORY_INTERACTION,
		PRIORITY_NORMAL,
		25.0,
		2.2
	)
	registry.register_entry(
		"res://props/garage_gate/sfx/gate_stop_clunk.wav",
		"CC_HEAVY_CLUNK",
		CATEGORY_INTERACTION,
		PRIORITY_NORMAL,
		25.0,
		2.2
	)
	registry.register_entry(
		"res://assets/sounds/Teleport.wav",
		"CC_TELEPORT",
		CATEGORY_INTERACTION,
		PRIORITY_NORMAL,
		25.0,
		2.4
	)
	registry.register_entry(
		"res://assets/sounds/Teleport_2.wav",
		"CC_TELEPORT",
		CATEGORY_INTERACTION,
		PRIORITY_NORMAL,
		25.0,
		2.4
	)
	registry.register_entry(
		"res://assets/sounds/Checkpoint.mp3",
		"CC_CHECKPOINT",
		CATEGORY_INTERACTION,
		PRIORITY_NORMAL,
		0.0,
		2.2
	)
	registry.register_entry(
		"res://assets/sounds/Interact_None.wav",
		"CC_INTERACT_DENIED",
		CATEGORY_INTERACTION,
		PRIORITY_LOW,
		0.0,
		1.5
	)

	# Ambient & environmental cues
	registry.register_entry(
		"res://assets/sounds/WaterSplash.mp3",
		"CC_WATER_SPLASH",
		CATEGORY_AMBIENT,
		PRIORITY_NORMAL,
		25.0,
		2.2
	)
	registry.register_entry(
		"res://assets/audio/sfx/vent_crawl_rattle_01.wav",
		"CC_VENT_RATTLE",
		CATEGORY_AMBIENT,
		PRIORITY_NORMAL,
		22.0,
		2.2
	)
	registry.register_entry(
		"res://assets/audio/sfx/vent_crawl_scrape_01.wav",
		"CC_VENT_RATTLE",
		CATEGORY_AMBIENT,
		PRIORITY_NORMAL,
		22.0,
		2.2
	)
	registry.register_entry(
		"res://assets/audio/sfx/vent_crawl_thump_01.wav",
		"CC_VENT_RATTLE",
		CATEGORY_AMBIENT,
		PRIORITY_NORMAL,
		22.0,
		2.2
	)
	registry.register_entry(
		"res://assets/sounds/WaterLeak_2.wav",
		"CC_WATER_DRIP",
		CATEGORY_AMBIENT,
		PRIORITY_LOW,
		14.0,
		2.0
	)
	registry.register_entry(
		"res://assets/sounds/WaterLeak_3.wav",
		"CC_WATER_DRIP",
		CATEGORY_AMBIENT,
		PRIORITY_LOW,
		14.0,
		2.0
	)
	registry.register_entry(
		"res://assets/sounds/echo_sound.mp3",
		"CC_SONAR_PING",
		CATEGORY_AMBIENT,
		PRIORITY_NORMAL,
		30.0,
		2.0
	)
	registry.register_entry(
		"res://assets/sounds/waypoint_sound.mp3",
		"CC_SONAR_PING",
		CATEGORY_AMBIENT,
		PRIORITY_NORMAL,
		30.0,
		2.0
	)

	registry._rebuild_index()
	return registry


## Registers or updates an audio path mapping in [member entries] and [member _path_index].
func register_entry(
	audio_path: String,
	caption_key: String,
	category: StringName = CATEGORY_INTERACTION,
	priority: int = PRIORITY_NORMAL,
	max_range: float = 25.0,
	duration: float = 2.5
) -> AudioCaptionEntry:
	var entry: AudioCaptionEntry = AudioCaptionEntry.new(
		audio_path, caption_key, category, priority, max_range, duration
	)
	entries.append(entry)
	if not audio_path.is_empty():
		_path_index[audio_path] = entry
	_is_index_dirty = false
	return entry


## Resolves an [AudioCaptionEntry] for [param path], or returns null when unregistered.
func lookup_path(path: String) -> AudioCaptionEntry:
	if path.is_empty():
		return null
	if _is_index_dirty:
		_rebuild_index()
	return _path_index.get(path, null)


## Resolves an [AudioCaptionEntry] for [param stream] via its [member Resource.resource_path].
func lookup_stream(stream: AudioStream) -> AudioCaptionEntry:
	if stream == null:
		return null
	return lookup_path(stream.resource_path)


## Rebuilds [member _path_index] from [member entries].
func _rebuild_index() -> void:
	_path_index.clear()
	for entry: AudioCaptionEntry in entries:
		if entry != null and not entry.audio_path.is_empty():
			_path_index[entry.audio_path] = entry
	_is_index_dirty = false
