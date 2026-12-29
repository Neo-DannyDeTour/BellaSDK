@tool
## Physics trigger volume initiating a campaign map transition with player state carryover.
##
## Follows Half-Life 2 [code]trigger_changelevel[/code] conventions: when the player enters,
## arms [member Global.transition_carryover] with [member landmark_name],
## [member target_spawn_anchor], and [member preserve_keycards], then transitions via
## [FastLevelLoader] or [SceneTransition].
class_name TriggerChangelevel
extends BaseTriggerArea3D

@export_category("Changelevel Settings")
## Target map scene path (e.g. "res://levels/chapter_02.tscn") to load when entered.
@export_file("*.tscn", "*.scn") var target_scene_path: String = ""

## Shared [InfoLandmark] identifier linking outgoing and incoming spaces across maps.
@export var landmark_name: StringName = &""

## Optional fallback spawn anchor ID used when no matching [InfoLandmark] exists in target map.
@export var target_spawn_anchor: StringName = &""

## If true, routes the transition through [FastLevelLoader]; otherwise uses [SceneTransition].
@export var use_fast_loader: bool = true

## If true, preserves collected [KeycardSystem] keycards across the map transition.
@export var preserve_keycards: bool = true

## Fade duration in seconds when [member use_fast_loader] is false and [SceneTransition] is used.
@export_range(0.0, 3.0, 0.05) var fade_duration: float = 0.4


## Initializes editor visualizer defaults and defers consumption until transition is accepted.
func _ready() -> void:
	auto_consume_on_entry = false
	if trigger_text == "TRIGGER":
		trigger_text = "CHANGELEVEL"
	if trigger_color == Color(0.9, 0.5, 0.1, 0.25):
		trigger_color = Color(0.2, 0.65, 0.95, 0.25)
	if outline_color == Color(1.0, 0.8, 0.3, 0.9):
		outline_color = Color(0.4, 0.85, 1.0, 0.9)
	super._ready()


## Arms player state carryover and initiates the configured map transition when the player enters.
func _on_player_entered(_player: Node3D) -> void:
	var clean_path: String = target_scene_path.strip_edges()
	if clean_path.is_empty():
		push_warning("TriggerChangelevel: target_scene_path is empty on node '" + name + "'.")
		return

	if is_instance_valid(FastLevelLoader) and FastLevelLoader.is_loading():
		return
	if (
		is_instance_valid(SceneTransition)
		and SceneTransition.get_state() != SceneTransition.TransitionState.IDLE
	):
		return

	if is_instance_valid(Global) and is_instance_valid(Global.transition_carryover):
		Global.transition_carryover.arm(landmark_name, target_spawn_anchor, preserve_keycards)

	if trigger_once:
		_has_triggered = true

	print(
		"TriggerChangelevel: Transitioning to '",
		clean_path,
		"' (landmark='",
		String(landmark_name),
		"', anchor='",
		String(target_spawn_anchor),
		"', fast=",
		use_fast_loader,
		", preserve_keycards=",
		preserve_keycards,
		")."
	)

	if use_fast_loader:
		if is_instance_valid(FastLevelLoader):
			FastLevelLoader.load_scene_fast(clean_path, target_spawn_anchor)
	else:
		if is_instance_valid(SceneTransition):
			SceneTransition.change_scene_to_file(clean_path, fade_duration)
