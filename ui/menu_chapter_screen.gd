## Screen controller for selecting and launching game chapters.
class_name ChapterScreen
extends Control

## Scene path loaded on demand to manage background streaming.
const LOADING_SCREEN_SCENE_PATH: String = "res://ui/loading_screen_anim.tscn"

## Reusable confirmation dialog scene used as a fallback when not instanced in-scene.
const MENU_CONFIRM_DIALOG_SCENE: PackedScene = preload("res://ui/menu_confirm_dialog.tscn")

## Localized title key for confirming chapter launch while a gameplay session is paused.
const CONFIRM_CHAPTER_TITLE: String = "Start New Chapter?"

## Localized body key warning about unsaved progress before launching a chapter while paused.
const CONFIRM_CHAPTER_BODY: String = (
	"Any unsaved progress will be lost. " + "Are you sure you want to load this chapter?"
)

## Localized confirm verb key for launching the selected chapter.
const CONFIRM_CHAPTER_ACTION: String = "Play"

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

## Spoiler-safe description shown for chapters not yet unlocked by player progression.
const LOCKED_CHAPTER_HINT: String = "Locked. Reach this chapter in gameplay to unlock it."

## Suffix appended to locked chapter card titles.
const LOCKED_CHAPTER_SUFFIX: String = " [Locked]"

## Dimmed modulate tint applied to locked chapter card title labels.
const LOCKED_LABEL_MODULATE: Color = Color(0.6, 0.6, 0.6, 0.85)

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

## Ordered list of instantiated [HorrorButton] chapter cards matching [_card_chapters].
var _card_buttons: Array[HorrorButton] = []

## Cached debug-build flag used when evaluating dev_only unlock rules.
var _include_dev_only: bool = false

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

## Reusable confirmation dialog guarding chapter switches while a game session is paused.
@onready
var confirm_dialog: MenuConfirmDialog = get_node_or_null("%MenuConfirmDialog") as MenuConfirmDialog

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
	_include_dev_only = include_dev_only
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
	var initial_chapter: ChapterData = null
	for i: int in range(visible_chapters.size()):
		var chapter: ChapterData = visible_chapters[i]
		var unlocked: bool = is_chapter_unlocked(chapter, include_dev_only)
		var item: Control = chapter_button_template.duplicate() as Control
		if not is_instance_valid(item):
			continue
		item.show()

		var btn: HorrorButton = item.get_node_or_null("HorrorButton") as HorrorButton
		var label: Label = item.get_node_or_null("ChapterTitle") as Label

		_card_chapters.append(chapter)
		_card_labels.append(label)
		_card_buttons.append(btn)

		if is_instance_valid(label):
			label.text = _format_card_label(i, chapter, unlocked)
			label.modulate = Color.WHITE if unlocked else LOCKED_LABEL_MODULATE
		if is_instance_valid(btn):
			if is_instance_valid(optional_play_icon):
				btn.play_icon = optional_play_icon
			var overlay_node: TextureRect = btn.get_node_or_null("PlayOverlay") as TextureRect
			if is_instance_valid(overlay_node) and is_instance_valid(optional_overlay_icon):
				overlay_node.texture = optional_overlay_icon
			var card_tex: Texture2D = resolve_chapter_texture(chapter, has_full_assets)
			btn.setup_chapter_card(chapter, card_tex, not unlocked)
			btn.mouse_entered.connect(_on_chapter_hovered.bind(chapter))
			btn.mouse_exited.connect(_on_chapter_unhovered)
			btn.focus_entered.connect(_on_chapter_hovered.bind(chapter))
			btn.focus_exited.connect(_on_chapter_unhovered)
			btn.pressed.connect(_on_chapter_clicked.bind(chapter))
			btn.gui_input.connect(_on_image_gui_input.bind(chapter, btn))
			if first_chapter_btn == null:
				first_chapter_btn = btn

		if initial_chapter == null and unlocked:
			initial_chapter = chapter

		chapter_list.add_child(item)

	if is_instance_valid(GlobalSettings):
		if not GlobalSettings.setting_changed.is_connected(_on_global_setting_changed):
			GlobalSettings.setting_changed.connect(_on_global_setting_changed)

	if not visible_chapters.is_empty():
		if initial_chapter == null:
			initial_chapter = visible_chapters[0]
		_on_chapter_selected(initial_chapter)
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
	return AssetAvailability.has_full_production_assets()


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


## Returns true when [param chapter] is unlocked for play under current progression.
func is_chapter_unlocked(
	chapter: ChapterData, include_dev_only: bool = OS.is_debug_build()
) -> bool:
	if chapter == null:
		return false
	if chapter.always_unlocked:
		return true
	if chapter.dev_only and include_dev_only:
		return true
	var unlocked_chapters: int = SettingsSchema.DEFAULT_UNLOCKED_CHAPTERS
	if is_instance_valid(GlobalSettings):
		unlocked_chapters = GlobalSettings.get_unlocked_chapters()
	return chapter.chapter_index <= unlocked_chapters


## Formats the card title label text for [param chapter], appending a locked suffix when locked.
func _format_card_label(index: int, chapter: ChapterData, unlocked: bool) -> String:
	var title: String = str(index + 1) + ". " + tr(chapter.chapter_name)
	if not unlocked:
		title += tr(LOCKED_CHAPTER_SUFFIX)
	return title


## Updates preview title, spoiler-safe description, and background for [param chapter].
func _apply_chapter_preview(chapter: ChapterData) -> void:
	var unlocked: bool = is_chapter_unlocked(chapter, _include_dev_only)
	if is_instance_valid(background):
		background.texture = resolve_chapter_texture(chapter, _has_full_production_assets())
	if is_instance_valid(desc_title):
		desc_title.text = tr(chapter.chapter_name)
	if is_instance_valid(desc_text):
		desc_text.text = tr(chapter.description) if unlocked else tr(LOCKED_CHAPTER_HINT)


## Refreshes all chapter cards, preview text, and play button state from current progression.
func _refresh_chapter_lock_states() -> void:
	var count: int = _card_chapters.size()
	for i: int in range(count):
		var chapter: ChapterData = _card_chapters[i]
		if not is_instance_valid(chapter):
			continue
		var unlocked: bool = is_chapter_unlocked(chapter, _include_dev_only)
		if i < _card_labels.size() and is_instance_valid(_card_labels[i]):
			_card_labels[i].text = _format_card_label(i, chapter, unlocked)
			_card_labels[i].modulate = Color.WHITE if unlocked else LOCKED_LABEL_MODULATE
		if i < _card_buttons.size() and is_instance_valid(_card_buttons[i]):
			_card_buttons[i].set_chapter_locked(not unlocked)

	var preview_chapter: ChapterData = (
		_hovered_chapter if is_instance_valid(_hovered_chapter) else selected_chapter
	)
	if is_instance_valid(preview_chapter):
		_apply_chapter_preview(preview_chapter)

	if is_instance_valid(play_button):
		if is_instance_valid(selected_chapter):
			play_button.disabled = (
				_is_transitioning or not is_chapter_unlocked(selected_chapter, _include_dev_only)
			)
		else:
			play_button.disabled = true


## Reacts to live progression changes (such as sv_unlockedchapters) from [GlobalSettings].
func _on_global_setting_changed(category: String, key: String, _value: Variant) -> void:
	if (
		category == SettingsSchema.SECTION_PROGRESSION
		and key == SettingsSchema.KEY_UNLOCKED_CHAPTERS
	):
		_refresh_chapter_lock_states()


## Cleans up static active instance reference upon scene exit.
func _exit_tree() -> void:
	print("ChapterScreen: _exit_tree() cleaning up active instance.")
	if is_instance_valid(GlobalSettings):
		if GlobalSettings.setting_changed.is_connected(_on_global_setting_changed):
			GlobalSettings.setting_changed.disconnect(_on_global_setting_changed)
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
			var unlocked: bool = is_chapter_unlocked(chapter, _include_dev_only)
			label.text = _format_card_label(i, chapter, unlocked)

	var preview_chapter: ChapterData = (
		_hovered_chapter if is_instance_valid(_hovered_chapter) else selected_chapter
	)
	if is_instance_valid(preview_chapter):
		_apply_chapter_preview(preview_chapter)


## Returns true when this chapter screen was opened from an active paused game session.
func is_in_pause_context() -> bool:
	var parent: Node = get_parent()
	if is_instance_valid(parent) and parent.has_method(&"is_pause_mode"):
		return bool(parent.call(&"is_pause_mode"))
	if is_instance_valid(parent):
		var grandparent: Node = parent.get_parent()
		if is_instance_valid(grandparent) and grandparent.has_method(&"toggle_pause"):
			return true
	var tree: SceneTree = get_tree()
	return is_instance_valid(tree) and tree.paused


## Hides any open chapter confirmation dialog without altering focus.
func reset_confirm_dialog() -> void:
	if is_instance_valid(confirm_dialog):
		confirm_dialog.reset_dialog()


## Intercepts UI cancel actions to dismiss open confirmation dialogs or navigate back safely.
func _input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel") or _is_joypad_b_pressed(event):
		if is_instance_valid(confirm_dialog) and confirm_dialog.close_active_dialog():
			print("ChapterScreen: _input() closed active confirmation dialog.")
			var vp: Viewport = get_viewport()
			if is_instance_valid(vp):
				vp.set_input_as_handled()
			return
		print("ChapterScreen: _input() captured ui_cancel.")
		_on_back_pressed()
		var vp_back: Viewport = get_viewport()
		if is_instance_valid(vp_back):
			vp_back.set_input_as_handled()


## Returns true when [param event] is a Gamepad B button press.
func _is_joypad_b_pressed(event: InputEvent) -> bool:
	if event is InputEventJoypadButton:
		var joy_btn: InputEventJoypadButton = event as InputEventJoypadButton
		return joy_btn.is_pressed() and joy_btn.button_index == JOY_BUTTON_B
	return false


## Ensures [member confirm_dialog] is instantiated and attached to this screen.
func _ensure_confirm_dialog() -> MenuConfirmDialog:
	if is_instance_valid(confirm_dialog):
		return confirm_dialog
	var raw_dialog: Node = MENU_CONFIRM_DIALOG_SCENE.instantiate()
	var dlg: MenuConfirmDialog = raw_dialog as MenuConfirmDialog
	if is_instance_valid(dlg):
		add_child(dlg)
		confirm_dialog = dlg
		return confirm_dialog
	if is_instance_valid(raw_dialog):
		raw_dialog.queue_free()
	return null


## Handles selection updates when a chapter is selected.
func _on_chapter_selected(chapter: ChapterData) -> void:
	print("ChapterScreen: Selected chapter: ", chapter.chapter_name)
	selected_chapter = chapter
	if _hovered_chapter != chapter:
		_hovered_chapter = null
	_apply_chapter_preview(chapter)
	if is_instance_valid(play_button):
		play_button.disabled = (
			_is_transitioning or not is_chapter_unlocked(chapter, _include_dev_only)
		)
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


## Executes game scene launch logic, prompting for confirmation first when paused.
func _on_play_pressed(trigger_control: Control = null) -> void:
	print("ChapterScreen: _on_play_pressed() triggered.")
	if _is_transitioning:
		print("ChapterScreen: Transition underway. Ignoring play press.")
		return

	if selected_chapter == null or selected_chapter.scene_path.is_empty():
		push_warning("ChapterScreen: No valid scene path assigned!")
		if is_instance_valid(status_banner):
			status_banner.show_error("Unable to launch chapter: scene path is not configured.")
		return

	if not is_chapter_unlocked(selected_chapter, _include_dev_only):
		print("ChapterScreen: Selected chapter is locked. Ignoring play press.")
		if is_instance_valid(play_button):
			play_button.disabled = true
		return

	if is_in_pause_context():
		var dlg: MenuConfirmDialog = _ensure_confirm_dialog()
		if is_instance_valid(dlg):
			var focus_trigger: Control = (
				trigger_control if is_instance_valid(trigger_control) else play_button
			)
			(
				dlg
				. open_prompt(
					CONFIRM_CHAPTER_TITLE,
					CONFIRM_CHAPTER_BODY,
					CONFIRM_CHAPTER_ACTION,
					_launch_selected_chapter,
					focus_trigger,
					self,
				)
			)
			return

	_launch_selected_chapter()


## Performs the actual chapter transition after any required confirmation succeeds.
func _launch_selected_chapter() -> void:
	if _is_transitioning:
		return
	if selected_chapter == null or selected_chapter.scene_path.is_empty():
		push_warning("ChapterScreen: No valid scene path assigned!")
		return
	if not is_chapter_unlocked(selected_chapter, _include_dev_only):
		print("ChapterScreen: Blocked launch of locked chapter: ", selected_chapter.chapter_name)
		return

	print("ChapterScreen: Launching chapter: ", selected_chapter.chapter_name)
	_is_transitioning = true
	play_button.disabled = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	var parent: Node = get_parent()
	if is_instance_valid(parent) and parent.has_method(&"prepare_for_level_transition"):
		await parent.call(&"prepare_for_level_transition")

	if _is_fast_level_loader_available():
		if not FastLevelLoader.load_failed.is_connected(_on_loading_transition_failed):
			FastLevelLoader.load_failed.connect(_on_loading_transition_failed, CONNECT_ONE_SHOT)
		FastLevelLoader.load_scene_fast(
			selected_chapter.scene_path, selected_chapter.spawn_anchor_id
		)
	else:
		print("ChapterScreen: FastLevelLoader unavailable; restoring menu controls.")
		_reset_transition_state()
		if is_instance_valid(status_banner):
			status_banner.show_error(
				"Unable to launch chapter: loading screen could not be initialized."
			)


## Returns true when [FastLevelLoader] autoload is available to launch chapters.
func _is_fast_level_loader_available() -> bool:
	return is_instance_valid(FastLevelLoader)


## Resets interactive state when [LoadingScreen] reports a transition failure.
func _on_loading_transition_failed(_target_path: String, _reason: String) -> void:
	print("ChapterScreen: LoadingScreen reported transition failure; restoring menu controls.")
	_reset_transition_state()


## Restores chapter selection interactivity after a failed transition.
func _reset_transition_state() -> void:
	_is_transitioning = false
	if is_instance_valid(play_button):
		play_button.disabled = (
			selected_chapter != null
			and not is_chapter_unlocked(selected_chapter, _include_dev_only)
		)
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


## Double-click on chapter image initiates chapter launch (confirming first when paused).
func _on_image_gui_input(
	event: InputEvent, chapter: ChapterData, trigger_btn: Control = null
) -> void:
	if _is_transitioning:
		return

	if event is InputEventMouseButton:
		var mb_event: InputEventMouseButton = event if event is InputEventMouseButton else null
		if mb_event.button_index == MOUSE_BUTTON_LEFT and mb_event.double_click:
			print("ChapterScreen: Double-clicked chapter: ", chapter.chapter_name)
			_on_chapter_selected(chapter)
			if is_chapter_unlocked(chapter, _include_dev_only):
				_on_play_pressed(trigger_btn)


## Updates background and labels preview on mouse hover.
func _on_chapter_hovered(chapter: ChapterData) -> void:
	print("ChapterScreen: Hovered over chapter: ", chapter.chapter_name)
	_hovered_chapter = chapter
	_apply_chapter_preview(chapter)


## Restores preview details back to selected chapter on mouse exit.
func _on_chapter_unhovered() -> void:
	print("ChapterScreen: Unhovered chapter card.")
	_hovered_chapter = null
	if is_instance_valid(selected_chapter):
		_apply_chapter_preview(selected_chapter)
