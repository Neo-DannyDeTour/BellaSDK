## Screen controller for selecting and launching game chapters.
class_name ChapterScreen
extends Control

## Preloaded loading screen scene to manage background streaming.
const LOADING_SCREEN_SCENE: PackedScene = preload("res://ui/loading_screen_anim.tscn")

## Fallback thumbnail texture used when a [ChapterData] entry has no image assigned.
const FALLBACK_CHAPTER_THUMBNAIL: Texture2D = preload("res://assets/Bella_SDK_Logo.svg")

## Optional gitignored chapter preview images keyed by chapter display name.
const OPTIONAL_CHAPTER_IMAGE_PATHS: Dictionary[String, String] = {
	"Gameplay Sandbox": "res://assets/images/chapter_imgs/TestBED.png",
	"Visual Showcase": "res://assets/images/chapter_imgs/VisTEST.png",
	"Procedural Labyrinth": "res://assets/images/chapter_imgs/ProceduralTEST.png",
}

## Base directory for optional gitignored Kenney Steam Controller input prompt icons.
const OPTIONAL_PLAY_ICON_DIR: String = "res://assets/kenney_input-prompts_1.5/Steam Controller/"

## Optional gitignored play icon texture for chapter card overlays.
const OPTIONAL_PLAY_ICON_PATH: String = (
	OPTIONAL_PLAY_ICON_DIR + "Default/steam_button_start_icon.png"
)

## Optional gitignored play overlay SVG texture for chapter card overlays.
const OPTIONAL_PLAY_OVERLAY_PATH: String = (
	OPTIONAL_PLAY_ICON_DIR + "Vector/steam_button_start_icon.svg"
)

## Stores the currently active instance of this screen.
static var active_instance: Control = null

## An array of [ChapterData] resources used to populate the list.
@export var chapters: Array[ChapterData] = []

## Holds the currently selected [ChapterData] to pass to the game.
var selected_chapter: ChapterData = null

## Atomic flag preventing concurrent scene load executions.
var _is_transitioning: bool = false

## Tracks the currently hovered [ChapterData], if any, for locale refresh.
var _hovered_chapter: ChapterData = null

## Ordered list of instantiated chapter card title labels.
var _card_labels: Array[Label] = []

## Ordered list of [ChapterData] matching [_card_labels].
var _card_chapters: Array[ChapterData] = []

## The [HBoxContainer] that organizes chapter buttons horizontally.
@onready var chapter_list: HBoxContainer = %ChapterList

## The template container used to clone new chapter buttons.
@onready var chapter_button_template: VBoxContainer = %ChapterButtonTemplate

## The label used to display the currently selected chapter title.
@onready var desc_title: Label = %DescTitle

## The rich text label used to display the chapter description.
@onready var desc_text: RichTextLabel = %DescText

## The button used to start the game with the selected chapter.
@onready var play_button: Button = %PlayButton

## The button used to return to previous menu.
@onready var back_button: Button = %BackButton

## The texture rect used to display the chapter background image.
@onready var background: TextureRect = %Background


## Initializes signals and populates chapter selection list.
func _ready() -> void:
	print("ChapterScreen: _ready() initializing chapter menu screen.")
	process_mode = Node.PROCESS_MODE_ALWAYS
	active_instance = self
	_apply_optional_chapter_visuals()
	chapter_button_template.hide()
	play_button.pressed.connect(_on_play_pressed)
	back_button.pressed.connect(_on_back_pressed)

	var visible_chapters: Array[ChapterData] = get_visible_chapters()
	var first_chapter_btn: HorrorButton = null
	for i: int in range(visible_chapters.size()):
		var chapter: ChapterData = visible_chapters[i]
		var item: Control = chapter_button_template.duplicate() as Control
		if not is_instance_valid(item):
			continue
		item.show()

		var btn: HorrorButton = item.get_node("HorrorButton") as HorrorButton
		var label: Label = item.get_node("ChapterTitle") as Label

		if is_instance_valid(label):
			label.text = str(i + 1) + ". " + tr(chapter.chapter_name)
			_card_labels.append(label)
			_card_chapters.append(chapter)
		if is_instance_valid(btn):
			btn.setup_chapter_card(chapter)
			btn.mouse_entered.connect(_on_chapter_hovered.bind(chapter))
			btn.mouse_exited.connect(_on_chapter_unhovered)
			btn.focus_entered.connect(_on_chapter_hovered.bind(chapter))
			btn.focus_exited.connect(_on_chapter_unhovered)
			btn.pressed.connect(_on_chapter_clicked.bind(chapter))
			btn.gui_input.connect(_on_image_gui_input.bind(chapter))
			if first_chapter_btn == null:
				first_chapter_btn = btn

		chapter_list.add_child(item)

	if not visible_chapters.is_empty():
		_on_chapter_selected(visible_chapters[0])

	if is_instance_valid(UIFocusManager):
		UIFocusManager.push_menu_layer(self, first_chapter_btn)
	elif is_instance_valid(first_chapter_btn):
		first_chapter_btn.grab_focus()


## Returns the chapters eligible for display, filtering out dev-only entries in release builds.
func get_visible_chapters(include_dev_only: bool = OS.is_debug_build()) -> Array[ChapterData]:
	var visible_chapters: Array[ChapterData] = []
	for chapter: ChapterData in chapters:
		if chapter == null:
			continue
		if chapter.dev_only and not include_dev_only:
			continue
		visible_chapters.append(chapter)
	return visible_chapters


## Returns [param chapter]'s thumbnail texture, or a guaranteed fallback when unset.
func resolve_chapter_texture(chapter: ChapterData) -> Texture2D:
	if chapter != null and chapter.image != null:
		return chapter.image
	return FALLBACK_CHAPTER_THUMBNAIL


## Hydrates optional gitignored chapter preview images and play icons when present on disk.
func _apply_optional_chapter_visuals() -> void:
	for chapter: ChapterData in chapters:
		if not is_instance_valid(chapter) or chapter.image != null:
			continue
		if OPTIONAL_CHAPTER_IMAGE_PATHS.has(chapter.chapter_name):
			var img_path: String = OPTIONAL_CHAPTER_IMAGE_PATHS[chapter.chapter_name]
			var loaded: Resource = AssetResolver.try_load(img_path, &"chapter_screen_visuals")
			if loaded is Texture2D:
				chapter.image = loaded as Texture2D

	if is_instance_valid(chapter_button_template):
		var tpl_btn: HorrorButton = (
			chapter_button_template.get_node_or_null("HorrorButton") as HorrorButton
		)
		if is_instance_valid(tpl_btn):
			if tpl_btn.play_icon == null:
				var icon_res: Resource = AssetResolver.try_load(
					OPTIONAL_PLAY_ICON_PATH, &"chapter_screen_visuals"
				)
				if icon_res is Texture2D:
					tpl_btn.play_icon = icon_res as Texture2D
			var overlay: TextureRect = tpl_btn.get_node_or_null("PlayOverlay") as TextureRect
			if is_instance_valid(overlay) and overlay.texture == null:
				var overlay_res: Resource = AssetResolver.try_load(
					OPTIONAL_PLAY_OVERLAY_PATH, &"chapter_screen_visuals"
				)
				if overlay_res is Texture2D:
					overlay.texture = overlay_res as Texture2D


## Cleans up static active instance reference upon scene exit.
func _exit_tree() -> void:
	print("ChapterScreen: _exit_tree() cleaning up active instance.")
	if active_instance == self:
		active_instance = null


## Refreshes localized chapter card titles and preview text when the active locale changes.
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED:
		_refresh_localized_texts()


## Updates all chapter card labels and the preview panel for the current locale.
func _refresh_localized_texts() -> void:
	for i: int in range(mini(_card_labels.size(), _card_chapters.size())):
		var label: Label = _card_labels[i]
		var chapter: ChapterData = _card_chapters[i]
		if is_instance_valid(label) and is_instance_valid(chapter):
			label.text = str(i + 1) + ". " + tr(chapter.chapter_name)

	var preview_chapter: ChapterData = (
		_hovered_chapter if is_instance_valid(_hovered_chapter) else selected_chapter
	)
	if is_instance_valid(preview_chapter):
		if is_instance_valid(desc_title):
			desc_title.text = tr(preview_chapter.chapter_name)
		if is_instance_valid(desc_text):
			desc_text.text = tr(preview_chapter.description)


## Intercepts UI cancel actions to handle back navigation safely.
func _input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel"):
		print("ChapterScreen: _input() captured ui_cancel.")
		_on_back_pressed()
		get_viewport().set_input_as_handled()


## Handles selection updates when a chapter is selected.
func _on_chapter_selected(chapter: ChapterData) -> void:
	print("ChapterScreen: Selected chapter: ", chapter.chapter_name)
	selected_chapter = chapter
	desc_title.text = tr(chapter.chapter_name)
	desc_text.text = tr(chapter.description)
	background.texture = resolve_chapter_texture(chapter)


## Selects the chapter card on click.
func _on_chapter_clicked(chapter: ChapterData) -> void:
	print("ChapterScreen: Clicked chapter card: ", chapter.chapter_name)
	_on_chapter_selected(chapter)


## Executes game scene launch logic with strict mutual exclusion.
func _on_play_pressed() -> void:
	print("ChapterScreen: _on_play_pressed() triggered.")
	if _is_transitioning:
		print("ChapterScreen: Transition underway. Ignoring play press.")
		return

	if selected_chapter == null or selected_chapter.scene_path.is_empty():
		push_warning("ChapterScreen: No valid scene path assigned!")
		return

	print("ChapterScreen: Launching chapter: ", selected_chapter.chapter_name)
	_is_transitioning = true
	play_button.disabled = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	var parent: Node = get_parent()
	if is_instance_valid(parent) and parent.has_method(&"prepare_for_level_transition"):
		await parent.call(&"prepare_for_level_transition")

	var raw_loader: Node = LOADING_SCREEN_SCENE.instantiate()
	if raw_loader is LoadingScreen:
		var loader: LoadingScreen = raw_loader as LoadingScreen
		loader.level_scene_path = selected_chapter.scene_path
		loader.transition_failed.connect(_on_loading_transition_failed)
		get_tree().root.add_child(loader)
	else:
		print("ChapterScreen: Failed to cast scene to LoadingScreen; freeing instance.")
		if is_instance_valid(raw_loader):
			raw_loader.queue_free()
		_reset_transition_state()


## Resets interactive state when [LoadingScreen] reports a transition failure.
func _on_loading_transition_failed(_target_path: String, _reason: String) -> void:
	print("ChapterScreen: LoadingScreen reported transition failure; restoring menu controls.")
	_reset_transition_state()


## Restores chapter selection interactivity after a failed transition.
func _reset_transition_state() -> void:
	_is_transitioning = false
	if is_instance_valid(play_button):
		play_button.disabled = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)


## Returns to previous menu or transitions via [SceneTransition].
func _on_back_pressed() -> void:
	print("ChapterScreen: Navigating back.")
	if _is_transitioning:
		return

	var parent: Node = get_parent()
	if is_instance_valid(parent) and &"main_buttons" in parent:
		var raw_mb: Variant = parent.get(&"main_buttons")
		var mb: CanvasItem = raw_mb as CanvasItem if raw_mb is CanvasItem else null
		if is_instance_valid(mb):
			mb.show()
		queue_free()
	else:
		SceneTransition.change_scene_to_file("res://ui/main_menu.tscn", 0.3)


## Double-click on chapter image immediately executes game launch.
func _on_image_gui_input(event: InputEvent, chapter: ChapterData) -> void:
	if _is_transitioning:
		return

	if event is InputEventMouseButton:
		var mb_event: InputEventMouseButton = event if event is InputEventMouseButton else null
		if mb_event.button_index == MOUSE_BUTTON_LEFT and mb_event.double_click:
			print("ChapterScreen: Double-clicked chapter: ", chapter.chapter_name)
			_on_chapter_selected(chapter)
			_on_play_pressed()


## Updates background and labels preview on mouse hover.
func _on_chapter_hovered(chapter: ChapterData) -> void:
	print("ChapterScreen: Hovered over chapter: ", chapter.chapter_name)
	_hovered_chapter = chapter
	background.texture = resolve_chapter_texture(chapter)
	desc_title.text = tr(chapter.chapter_name)
	desc_text.text = tr(chapter.description)


## Restores preview details back to selected chapter on mouse exit.
func _on_chapter_unhovered() -> void:
	print("ChapterScreen: Unhovered chapter card.")
	_hovered_chapter = null
	if is_instance_valid(selected_chapter):
		background.texture = resolve_chapter_texture(selected_chapter)
		desc_title.text = tr(selected_chapter.chapter_name)
		desc_text.text = tr(selected_chapter.description)
