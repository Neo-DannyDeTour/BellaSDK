## A custom [Resource] representing a playable chapter in the game.
##
## This resource holds metadata for displaying chapters in the UI
## and loading their respective scenes.
class_name ChapterData
extends Resource

## The display name of the chapter.
@export var chapter_name: String
## A detailed description of the chapter shown in the UI.
@export_multiline var description: String
## A preview image representing the chapter visually.
@export var image: Texture2D
## Optional resource path to a chapter preview image resolved dynamically when assets exist.
@export var image_path: String = ""
## The absolute file path to the scene (`.tscn` or `.scn`) that this chapter loads.
@export_file("*.scn", "*.tscn") var scene_path: String
## Optional spawn anchor ID inside a partitioned world scene.
@export var spawn_anchor_id: StringName = &""
## When true, hides this chapter on clean clones lacking the optional production asset archive.
@export var requires_full_production_assets: bool = false
## When true, hides this chapter from release builds so only curated player chapters appear.
@export var dev_only: bool = false
## 1-based campaign progression order index required to unlock this chapter.
@export var chapter_index: int = 1
## When true, this chapter is always playable regardless of unlocked progression.
@export var always_unlocked: bool = false
