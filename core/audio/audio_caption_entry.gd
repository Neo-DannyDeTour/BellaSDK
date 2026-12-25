## Resource descriptor mapping a gameplay audio asset path to a localized closed caption.
class_name AudioCaptionEntry
extends Resource

## Resource path (e.g. "res://assets/sounds/7_Door.wav") that triggers this caption.
@export var audio_path: String = ""

## Localization key resolved via [method Object.tr] (e.g. "CC_DOOR_SWING").
@export var caption_key: String = ""

## Semantic category ("combat", "hazard", "interaction", or "ambient").
@export var category: StringName = &"interaction"

## Display priority (0 = low, 1 = normal, 2 = high, 3 = critical).
@export_range(0, 3, 1) var priority: int = 1

## Maximum audible distance in meters for 3D cues (0.0 disables range culling).
@export_range(0.0, 200.0, 0.5) var max_range: float = 25.0

## Display lifetime in seconds before fade-out begins.
@export_range(0.5, 10.0, 0.1) var duration: float = 2.5


## Initializes a typed closed-caption registry entry.
func _init(
	p_audio_path: String = "",
	p_caption_key: String = "",
	p_category: StringName = &"interaction",
	p_priority: int = 1,
	p_max_range: float = 25.0,
	p_duration: float = 2.5
) -> void:
	audio_path = p_audio_path
	caption_key = p_caption_key
	category = p_category
	priority = p_priority
	max_range = p_max_range
	duration = p_duration
