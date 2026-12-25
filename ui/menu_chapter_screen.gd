## Screen controller for selecting and launching game chapters.
class_name ChapterScreen
extends Control

## Scene path loaded on demand to manage background streaming.
const LOADING_SCREEN_SCENE_PATH: String = "res://ui/loading_screen_anim.tscn"

## Fallback thumbnail texture used when a [ChapterData] entry has no image assigned.
const FALLBACK_CHAPTER_THUMBNAIL: Texture2D = preload("res://assets/Bella_SDK_Logo.svg")

## Optional production play icon texture assigned to chapter cards when installed.
const PLAY_ICON_PATH: String = (
	"res://assets/kenney_input-prompts_1.5/"
	+ "Steam Controller/Default/steam_button_start_icon.png"
)

## Optional production vector play overlay texture assigned when installed.
const PLAY_OVERLAY_ICON_PATH: String = (
	"res://assets/kenney_input-prompts_1.5/" + "Steam Controller/Vector/steam_button_start_icon.svg"
)

## Procedural fallback card color used when a chapter has no installed preview image.
const FALLBACK_CHAPTER_COLOR: Color = Color(0.14, 0.16, 0.2, 1.0)

## Procedural fallback card texture size in pixels.
const FALLBACK_CHAPTER_SIZE: Vector2i = Vector2i(320, 180)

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

## Number of eligible chapters currently hidden because full production assets are not installed.
var _hidden_production_count: int = 0

## Number of chapters currently rendered in the chapter list.
var _visible_chapter_count: int = 0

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

## Shared inline status banner for asset-pack notices, empty chapter lists, and pre-loader errors.
@onready var status_banner: MenuStatusBanner = get_node_or_null("%StatusBanner") as MenuStatusBanner


## Initializes signals and populates chapter selection list.
func _ready() -> void:
	print("ChapterScreen: _ready() initializing chapter menu screen.")
	process_mode = Node.PROCESS_MODE_ALWAYS
	active_instance = self
	if not is_instance_valid(status_banner):
		status_banner = find_child("StatusBanner", true, false) as MenuStatusBanner
	chapter_button_template.hide()
	play_button.pressed.connect(_on_play_pressed)
	back_button.pressed.connect(_on_back_pressed)

	var has_full_assets: bool = _has_full_production_assets()
	var include_dev_only: bool = OS.is_debug_build()
	var optional_play_icon: Texture2D = null
	var optional_overlay_icon: Texture2D = null
	if has_full_assets:
		optional_play_icon = AssetResolver.try_load(PLAY_ICON_PATH, &"chapter_screen") as Texture2D
		optional_overlay_icon = (
			AssetResolver.try_load(PLAY_OVERLAY_ICON_PATH, &"chapter_screen") as Texture2D
		)

	var visible_chapters: Array[ChapterData] = get_visible_chapters(
		include_dev_only, has_full_assets
	)
	_hidden_production_count = get_hidden_production_chapter_count(
		include_dev_only, has_full_assets
	)
	_visible_chapter_count = visible_chapters.size()
	var first_chapter_btn: HorrorButton = null
	for i: int in range(visible_chapters.size()):
		var chapter: ChapterData = visible_chapters[i]
		var item: Control = chapter_button_template.duplicate() as Control
		if not is_instance_valid(item):
			continue
		item.show()

		var btn: HorrorButton = item.get_node_or_null("HorrorButton") as HorrorButton
		var label: Label = item.get_node_or_null("ChapterTitle") as Label

		if is_instance_valid(label):
			label.text = str(i + 1) + ". " + tr(chapter.chapter_name)
			_card_labels.append(label)
			_card_chapters.append(chapter)
		if is_instance_valid(btn):
			if is_instance_valid(optional_play_icon):
				btn.play_icon = optional_play_icon
			var overlay_node: TextureRect = btn.get_node_or_null("PlayOverlay") as TextureRect
			if is_instance_valid(overlay_node) and is_instance_valid(optional_overlay_icon):
				overlay_node.texture = optional_overlay_icon
			var card_tex: Texture2D = resolve_chapter_texture(chapter, has_full_assets)
			btn.setup_chapter_card(chapter, card_tex)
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
		play_button.disabled = false
		_on_chapter_selected(visible_chapters[0])
	else:
		selected_chapter = null
		play_button.disabled = true
		if is_instance_valid(desc_title):
			desc_title.text = ""
		if is_instance_valid(desc_text):
			desc_text.text = ""

	_refresh_default_status_banner()

	var initial_focus: Control = (
		first_chapter_btn if is_instance_valid(first_chapter_btn) else back_button
	)
	if is_instance_valid(UIFocusManager):
		UIFocusManager.push_menu_layer(self, initial_focus)
	elif is_instance_valid(initial_focus):
		initial_focus.grab_focus()


## Returns true when the optional full production asset archive is installed.
func _has_full_production_assets() -> bool:
	return DevTestbedLoader.has_full_production_assets()


## Returns how many eligible chapters are hidden due to missing full production assets.
func get_hidden_production_chapter_count(
	include_dev_only: bool = OS.is_debug_build(),
	include_production_only: bool = _has_full_production_assets(),
) -> int:
	if include_production_only:
		return 0
	var hidden_count: int = 0
	for chapter: ChapterData in chapters:
		if chapter == null:
			continue
		if chapter.dev_only and not include_dev_only:
			continue
		if chapter.requires_full_production_assets:
			hidden_count += 1
	return hidden_count


## Updates [member status_banner] to reflect empty-list or clean-clone asset-pack state.
func _refresh_default_status_banner() -> void:
	if not is_instance_valid(status_banner):
		return
	if _visible_chapter_count <= 0:
		if _hidden_production_count > 0:
			status_banner.show_empty(
				(
					"No playable chapters available. Install the optional full production "
					+ "asset pack to unlock hidden chapters."
				)
			)
		else:
			status_banner.show_empty("No chapters are currently available.")
	elif _hidden_production_count > 0:
		status_banner.show_info(
			"Some chapters require the optional full production asset pack (%d hidden).",
			[_hidden_production_count]
		)
	else:
		status_banner.clear_status()


## Returns chapters eligible for display, composing dev_only and production-asset gates.
func get_visible_chapters(
	include_dev_only: bool = OS.is_debug_build(),
	include_production_only: bool = _has_full_production_assets(),
) -> Array[ChapterData]:
	var visible_chapters: Array[ChapterData] = []
	for chapter: ChapterData in chapters:
		if chapter == null:
			continue
		if chapter.dev_only and not include_dev_only:
			continue
		if chapter.requires_full_production_assets and not include_production_only:
			continue
		visible_chapters.append(chapter)
	return visible_chapters


## Resolves [param chapter]'s preview texture or returns [constant FALLBACK_CHAPTER_THUMBNAIL].
func resolve_chapter_texture(
	chapter: ChapterData,
	include_production_assets: bool = _has_full_production_assets(),
) -> Texture2D:
	if chapter != null and chapter.image != null:
		return chapter.image
	if chapter != null and include_production_assets and not chapter.image_path.is_empty():
		var loaded: Texture2D = (
			AssetResolver.try_load(chapter.image_path, &"chapter_screen") as Texture2D
		)
		if is_instance_valid(loaded):
			return loaded
	return FALLBACK_CHAPTER_THUMBNAIL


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
	background.texture = resolve_chapter_texture(chapter, _has_full_production_assets())
	if (
		is_instance_valid(status_banner)
		and status_banner.visible
		and status_banner.get_tone() == MenuStatusBanner.Tone.ERROR
	):
		_refresh_default_status_banner()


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
		if is_instance_valid(status_banner):
			status_banner.show_error("Unable to launch chapter: scene path is not configured.")
		return

	print("ChapterScreen: Launching chapter: ", selected_chapter.chapter_name)
	_is_transitioning = true
	play_button.disabled = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	var parent: Node = get_parent()
	if is_instance_valid(parent) and parent.has_method(&"prepare_for_level_transition"):
		await parent.call(&"prepare_for_level_transition")

	var raw_loader: Node = _instantiate_loading_screen()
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
		if is_instance_valid(status_banner):
			status_banner.show_error(
				"Unable to launch chapter: loading screen could not be initialized."
			)


## Loads and instantiates the [LoadingScreen] scene on demand.
func _instantiate_loading_screen() -> Node:
	var loading_scene: PackedScene = ResourceLoader.load(LOADING_SCREEN_SCENE_PATH) as PackedScene
	return loading_scene.instantiate() if is_instance_valid(loading_scene) else null


## Resets interactive state when [LoadingScreen] reports a transition failure.
func _on_loading_transition_failed(_target_path: String, _reason: String) -> void:
	print("ChapterScreen: LoadingScreen reported transition failure; restoring menu controls.")
	_reset_transition_state()


## Restores chapter selection interactivity after a failed transition.
func _reset_transition_state() -> void:
	_is_transitioning = false
	if is_instance_valid(play_button):
		play_button.disabled = (selected_chapter == null)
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
	background.texture = resolve_chapter_texture(chapter, _has_full_production_assets())
	desc_title.text = tr(chapter.chapter_name)
	desc_text.text = tr(chapter.description)


## Restores preview details back to selected chapter on mouse exit.
func _on_chapter_unhovered() -> void:
	print("ChapterScreen: Unhovered chapter card.")
	_hovered_chapter = null
	if is_instance_valid(selected_chapter):
		background.texture = resolve_chapter_texture(
			selected_chapter, _has_full_production_assets()
		)
		desc_title.text = tr(selected_chapter.chapter_name)
		desc_text.text = tr(selected_chapter.description)
