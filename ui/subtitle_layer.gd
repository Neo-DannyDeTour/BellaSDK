## Manages on-screen subtitle rendering, speaker identification, and accessibility styling.
# class_name SubtitleLayer
extends CanvasLayer

## Additional time in seconds to keep the text visible after typing finishes.
const READING_GRACE_PERIOD: float = 3.0

## Speed threshold fallback in characters per second if duration is zero.
const DEFAULT_CPS: float = 25.0

## Transition animation speed in seconds for alpha fade transitions.
const FADE_DURATION: float = 0.2

## Canvas layer priority ensuring subtitles render above menus.
const SUBTITLE_LAYER_INDEX: int = 125

## Maximum number of pending gameplay subtitles retained in the FIFO queue.
const MAX_QUEUE_SIZE: int = 16

## Maximum number of simultaneous stacked closed-caption rows rendered on screen.
const MAX_CAPTION_SLOTS: int = 4

## Fallback lifetime in seconds for closed captions with non-positive duration.
const DEFAULT_CAPTION_DURATION: float = 2.5

## Directional chevron shown when a 3D sound originates ahead of the camera.
const CAPTION_ARROW_FRONT: String = "^"

## Directional chevron shown when a 3D sound originates to the right of the camera.
const CAPTION_ARROW_RIGHT: String = ">"

## Directional chevron shown when a 3D sound originates to the left of the camera.
const CAPTION_ARROW_LEFT: String = "<"

## Directional chevron shown when a 3D sound originates behind the camera.
const CAPTION_ARROW_BACK: String = "v"

## Localization key used for live settings preview captions.
const PREVIEW_CAPTION_KEY: String = "CC_PREVIEW_CAPTION"

## Horizontal content padding inside each closed-caption row panel (left and right).
const CAPTION_PANEL_PADDING_X: float = 12.0

## Horizontal separation between directional arrow and text inside each closed-caption row.
const CAPTION_ROW_SEPARATION: int = 8

## Minimum width reserved for the directional arrow chevron inside each closed-caption row.
const CAPTION_ARROW_MIN_WIDTH: float = 20.0

## Fallback reference viewport width when [member caption_margin_container] is not yet laid out.
const CAPTION_FALLBACK_VIEWPORT_WIDTH: float = 1280.0

## Minimum allowed wrap width for closed-caption text labels.
const CAPTION_MIN_TEXT_WRAP_WIDTH: float = 120.0


## Pre-allocated UI and state record for a single pooled closed-caption row.
class CaptionSlot:
	extends RefCounted

	## Backing panel container styled with active subtitle background color and opacity.
	var panel: PanelContainer = null

	## Inline label displaying the directional chevron (<, >, ^, v).
	var arrow_label: Label = null

	## Inline label displaying localized caption text and optional repeat indicator.
	var text_label: Label = null

	## True while this pooled row is visible and counting down.
	var active: bool = false

	## Raw localization key of the currently displayed cue.
	var caption_key: String = ""

	## Semantic category ("combat", "hazard", "interaction", "ambient").
	var category: StringName = &""

	## Priority level used for eviction when all caption slots are occupied.
	var priority: int = 0

	## World-space origin of the sound for directional azimuth calculation.
	var world_pos: Vector3 = Vector3.ZERO

	## Whether this cue has a 3D world position for directional arrows.
	var is_positional: bool = false

	## Maximum audible range in meters for this cue.
	var max_range: float = 0.0

	## Remaining visibility time in seconds before hiding.
	var remaining_time: float = 0.0

	## Total configured duration in seconds.
	var total_duration: float = DEFAULT_CAPTION_DURATION

	## Number of coalesced occurrences for identical repeated captions.
	var repeat_count: int = 1


## Main background panel providing contrast backing behind subtitle text.
@onready var background_panel: PanelContainer = $MarginContainer/BackgroundPanel

## Container managing layout margins and internal padding for text.
@onready var margin_container: MarginContainer = $MarginContainer

## Label displaying speaker names and dialogue text.
@onready
var subtitle_label: RichTextLabel = $MarginContainer/BackgroundPanel/MarginContainer/SubtitleLabel

## Margin container anchoring the stacked closed-caption feed above dialogue.
@onready var caption_margin_container: MarginContainer = (
	get_node_or_null("CaptionMarginContainer") as MarginContainer
)

## Vertical container holding the pooled closed-caption row panels.
@onready var caption_feed_vbox: VBoxContainer = (
	get_node_or_null("CaptionMarginContainer/CaptionFeedVBox") as VBoxContainer
)

## Active tween handling subtitle fade-in, text typing, delay, and fade-out.
var fade_tween: Tween

## Current configured font size for subtitle rendering.
var active_font_size: float = 24.0

## Current background panel opacity scalar (0.0 to 1.0).
var active_bg_opacity: float = 0.7

## Base text color code or name applied to dialogue body text.
var active_text_color: String = "white"

## Color code or name applied to the speaker identifier tag.
var active_speaker_color: String = "cyan"

## Color code or name applied to the background panel backing.
var active_bg_color: String = "black"

## Controls whether speaker names are rendered before dialogue text.
var is_speaker_name_shown: bool = true

## Controls whether speaker names render with a distinct speaker color.
var is_speaker_colors_enabled: bool = true

## Master toggle determining if subtitles are permitted to render on screen.
var is_subtitles_enabled: bool = true

## Master toggle determining if gameplay sound closed captions are displayed.
var is_closed_captions_enabled: bool = false

## Filter mode for closed captions (0 = All Sounds, 1 = Threats Only).
var closed_caption_filter_mode: int = 0

## Toggle controlling whether directional arrows (<, >, ^, v) appear on 3D captions.
var is_caption_arrows_enabled: bool = true

## Cached raw text string of the dialogue currently displayed.
var _current_raw_text: String = ""

## Cached speaker name of the dialogue currently displayed.
var _current_speaker: String = ""

## Pre-allocated pool of closed-caption row slots (zero runtime allocation).
var _caption_slots: Array[CaptionSlot] = []

## Shared [StyleBoxFlat] reused across all closed-caption row panels.
var _caption_panel_style: StyleBoxFlat = null

## Cached active [Camera3D] used to compute horizontal azimuth for directional arrows.
var _active_camera: Camera3D = null

## Cached active font override applied to dialogue and closed-caption labels.
var _active_font_override: Font = null

## Bounded FIFO queue of pending gameplay subtitle entries.
var _subtitle_queue: Array[Dictionary] = []

## Tracks whether a subtitle is currently active on screen.
var _is_subtitle_active: bool = false

## Tracks whether the currently active subtitle is a settings preview.
var _is_active_preview: bool = false


## Marks SubtitleLayer to opt out of global font-size and high-contrast overrides before tree entry.
func _init() -> void:
	set_meta(Events.FONT_SCALE_OPT_OUT_META, true)
	set_meta(HighContrastManager.HIGH_CONTRAST_OPT_OUT_META, true)


## Initializes layer priority, node properties, saved settings, and signals.
func _ready() -> void:
	print("SubtitleLayer: _ready() called. Initializing subtitle display.")
	set_meta(Events.FONT_SCALE_OPT_OUT_META, true)
	set_meta(HighContrastManager.HIGH_CONTRAST_OPT_OUT_META, true)
	layer = SUBTITLE_LAYER_INDEX
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = true

	if is_instance_valid(margin_container):
		margin_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if is_instance_valid(background_panel):
		background_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE

	if is_instance_valid(subtitle_label):
		subtitle_label.set_meta(Events.FONT_SCALE_OPT_OUT_META, true)
		subtitle_label.set_meta(HighContrastManager.HIGH_CONTRAST_OPT_OUT_META, true)
		subtitle_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		subtitle_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		subtitle_label.visible_characters_behavior = (TextServer.VC_CHARS_BEFORE_SHAPING)
		subtitle_label.scroll_following = false
		subtitle_label.add_theme_constant_override("line_separation", 4)

	_init_caption_slots()
	_load_saved_settings()
	_hide_subtitles_immediate()
	_connect_signals()
	set_process(false)


## Disconnects global [Events] listeners when leaving the scene tree.
func _exit_tree() -> void:
	if is_instance_valid(caption_margin_container):
		if caption_margin_container.resized.is_connected(_update_caption_max_widths):
			caption_margin_container.resized.disconnect(_update_caption_max_widths)
	if not is_instance_valid(Events):
		return
	if Events.subtitle_requested.is_connected(show_subtitle):
		Events.subtitle_requested.disconnect(show_subtitle)
	if Events.subtitle_preview_requested.is_connected(show_preview_subtitle):
		Events.subtitle_preview_requested.disconnect(show_preview_subtitle)
	if Events.subtitle_canceled.is_connected(hide_subtitle):
		Events.subtitle_canceled.disconnect(hide_subtitle)
	if Events.subtitles_toggled.is_connected(_on_subtitles_toggled):
		Events.subtitles_toggled.disconnect(_on_subtitles_toggled)
	if Events.subtitle_size_changed.is_connected(_on_subtitle_size_changed):
		Events.subtitle_size_changed.disconnect(_on_subtitle_size_changed)
	if Events.subtitle_bg_opacity_changed.is_connected(_on_subtitle_bg_opacity_changed):
		Events.subtitle_bg_opacity_changed.disconnect(_on_subtitle_bg_opacity_changed)
	if Events.subtitle_text_color_changed.is_connected(_on_subtitle_text_color_changed):
		Events.subtitle_text_color_changed.disconnect(_on_subtitle_text_color_changed)
	if Events.subtitle_bg_color_changed.is_connected(_on_subtitle_bg_color_changed):
		Events.subtitle_bg_color_changed.disconnect(_on_subtitle_bg_color_changed)
	if Events.subtitle_speaker_color_changed.is_connected(_on_subtitle_speaker_color_changed):
		Events.subtitle_speaker_color_changed.disconnect(_on_subtitle_speaker_color_changed)
	if Events.subtitle_show_names_toggled.is_connected(_on_subtitle_show_names_toggled):
		Events.subtitle_show_names_toggled.disconnect(_on_subtitle_show_names_toggled)
	if Events.subtitle_colors_toggled.is_connected(_on_subtitle_colors_toggled):
		Events.subtitle_colors_toggled.disconnect(_on_subtitle_colors_toggled)
	if Events.font_changed.is_connected(_on_font_changed):
		Events.font_changed.disconnect(_on_font_changed)
	if Events.closed_caption_requested.is_connected(show_closed_caption):
		Events.closed_caption_requested.disconnect(show_closed_caption)
	if Events.closed_captions_toggled.is_connected(_on_closed_captions_toggled):
		Events.closed_captions_toggled.disconnect(_on_closed_captions_toggled)
	if Events.closed_caption_filter_changed.is_connected(_on_closed_caption_filter_changed):
		Events.closed_caption_filter_changed.disconnect(_on_closed_caption_filter_changed)
	if Events.closed_caption_arrows_toggled.is_connected(_on_closed_caption_arrows_toggled):
		Events.closed_caption_arrows_toggled.disconnect(_on_closed_caption_arrows_toggled)
	if Events.player_camera_registered.is_connected(_on_player_camera_registered):
		Events.player_camera_registered.disconnect(_on_player_camera_registered)


## Pulls active settings directly from [GlobalSettings] at launch.
func _load_saved_settings() -> void:
	print("SubtitleLayer: Loading settings from GlobalSettings.")
	var gs: Node = get_node_or_null("/root/GlobalSettings")
	if not is_instance_valid(gs) or not gs.has_method("get_setting"):
		return

	var sub_enabled_raw: Variant = gs.call(
		&"get_setting", "Accessibility", "subtitles_enabled", true
	)
	is_subtitles_enabled = sub_enabled_raw == true

	var font_size_raw: Variant = gs.call(&"get_setting", "Accessibility", "subtitle_size", 24.0)
	if font_size_raw is float:
		var size_f: float = font_size_raw
		active_font_size = size_f
	elif font_size_raw is int:
		var size_i: int = font_size_raw
		active_font_size = float(size_i)
	_on_subtitle_size_changed(active_font_size)

	var bg_pct_raw: Variant = gs.call(&"get_setting", "Accessibility", "subtitle_bg_opacity", 50.0)
	var bg_pct: float = 50.0
	if bg_pct_raw is float:
		bg_pct = bg_pct_raw
	elif bg_pct_raw is int:
		var pct_int: int = bg_pct_raw
		bg_pct = float(pct_int)
	active_bg_opacity = clampf(bg_pct / 100.0, 0.0, 1.0)

	var color_names: Array[String] = [
		"Cyan", "Blue", "Yellow", "Green", "Red", "Magenta", "White", "Black"
	]

	var text_idx_raw: Variant = gs.call(&"get_setting", "Accessibility", "subtitle_text_color", 6)
	var text_idx: int = text_idx_raw if text_idx_raw is int else 6
	if text_idx >= 0 and text_idx < color_names.size():
		active_text_color = color_names[text_idx].to_lower()

	var spk_idx_raw: Variant = gs.call(&"get_setting", "Accessibility", "subtitle_speaker_color", 0)
	var spk_idx: int = spk_idx_raw if spk_idx_raw is int else 0
	if spk_idx >= 0 and spk_idx < color_names.size():
		active_speaker_color = color_names[spk_idx].to_lower()

	var bg_idx_raw: Variant = gs.call(&"get_setting", "Accessibility", "subtitle_bg_color", 7)
	var bg_idx: int = bg_idx_raw if bg_idx_raw is int else 7
	if bg_idx >= 0 and bg_idx < color_names.size():
		active_bg_color = color_names[bg_idx].to_lower()

	_update_panel_stylebox()
	var show_names_raw: Variant = gs.call(
		&"get_setting", "Accessibility", "subtitle_show_names", true
	)
	is_speaker_name_shown = show_names_raw == true
	var sub_colors_raw: Variant = gs.call(&"get_setting", "Accessibility", "subtitle_colors", true)
	is_speaker_colors_enabled = sub_colors_raw == true

	var cc_enabled_raw: Variant = gs.call(
		&"get_setting",
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_CLOSED_CAPTIONS_ENABLED,
		SettingsSchema.DEFAULT_CLOSED_CAPTIONS_ENABLED
	)
	is_closed_captions_enabled = cc_enabled_raw == true

	var cc_filter_raw: Variant = gs.call(
		&"get_setting",
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_CLOSED_CAPTION_FILTER,
		SettingsSchema.DEFAULT_CLOSED_CAPTION_FILTER
	)
	if cc_filter_raw is int:
		var filter_i: int = cc_filter_raw
		closed_caption_filter_mode = filter_i
	elif cc_filter_raw is float:
		var filter_f: float = cc_filter_raw
		closed_caption_filter_mode = int(filter_f)
	else:
		closed_caption_filter_mode = SettingsSchema.DEFAULT_CLOSED_CAPTION_FILTER

	var cc_arrows_raw: Variant = gs.call(
		&"get_setting",
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_CLOSED_CAPTION_ARROWS,
		SettingsSchema.DEFAULT_CLOSED_CAPTION_ARROWS
	)
	is_caption_arrows_enabled = cc_arrows_raw == true
	_apply_caption_styles()
	print("SubtitleLayer: Subtitles enabled state: ", is_subtitles_enabled)


## Binds subtitle and dialogue customization signals from the global [Events] bus.
func _connect_signals() -> void:
	print("SubtitleLayer: Connecting subtitle event bus signals.")
	if not Events.subtitle_requested.is_connected(show_subtitle):
		Events.subtitle_requested.connect(show_subtitle)
	if not Events.subtitle_preview_requested.is_connected(show_preview_subtitle):
		Events.subtitle_preview_requested.connect(show_preview_subtitle)
	if not Events.subtitle_canceled.is_connected(hide_subtitle):
		Events.subtitle_canceled.connect(hide_subtitle)
	if not Events.subtitles_toggled.is_connected(_on_subtitles_toggled):
		Events.subtitles_toggled.connect(_on_subtitles_toggled)
	if not Events.subtitle_size_changed.is_connected(_on_subtitle_size_changed):
		Events.subtitle_size_changed.connect(_on_subtitle_size_changed)
	if not Events.subtitle_bg_opacity_changed.is_connected(_on_subtitle_bg_opacity_changed):
		Events.subtitle_bg_opacity_changed.connect(_on_subtitle_bg_opacity_changed)
	if not Events.subtitle_text_color_changed.is_connected(_on_subtitle_text_color_changed):
		Events.subtitle_text_color_changed.connect(_on_subtitle_text_color_changed)
	if not Events.subtitle_bg_color_changed.is_connected(_on_subtitle_bg_color_changed):
		Events.subtitle_bg_color_changed.connect(_on_subtitle_bg_color_changed)
	if not Events.subtitle_speaker_color_changed.is_connected(_on_subtitle_speaker_color_changed):
		Events.subtitle_speaker_color_changed.connect(_on_subtitle_speaker_color_changed)
	if not Events.subtitle_show_names_toggled.is_connected(_on_subtitle_show_names_toggled):
		Events.subtitle_show_names_toggled.connect(_on_subtitle_show_names_toggled)
	if not Events.subtitle_colors_toggled.is_connected(_on_subtitle_colors_toggled):
		Events.subtitle_colors_toggled.connect(_on_subtitle_colors_toggled)
	if not Events.font_changed.is_connected(_on_font_changed):
		Events.font_changed.connect(_on_font_changed)
	if not Events.closed_caption_requested.is_connected(show_closed_caption):
		Events.closed_caption_requested.connect(show_closed_caption)
	if not Events.closed_captions_toggled.is_connected(_on_closed_captions_toggled):
		Events.closed_captions_toggled.connect(_on_closed_captions_toggled)
	if not Events.closed_caption_filter_changed.is_connected(_on_closed_caption_filter_changed):
		Events.closed_caption_filter_changed.connect(_on_closed_caption_filter_changed)
	if not Events.closed_caption_arrows_toggled.is_connected(_on_closed_caption_arrows_toggled):
		Events.closed_caption_arrows_toggled.connect(_on_closed_caption_arrows_toggled)
	if not Events.player_camera_registered.is_connected(_on_player_camera_registered):
		Events.player_camera_registered.connect(_on_player_camera_registered)


## Instantly resets subtitle visibility, scrolls, and alpha modulation to zero.
func _hide_subtitles_immediate() -> void:
	print("SubtitleLayer: Resetting subtitle layer to hidden state.")
	if is_instance_valid(subtitle_label):
		subtitle_label.scroll_following = false
		subtitle_label.visible_characters = 0
		var scroll_bar: VScrollBar = subtitle_label.get_v_scroll_bar()
		if is_instance_valid(scroll_bar):
			scroll_bar.value = 0.0
	if is_instance_valid(background_panel):
		background_panel.visible = false
		background_panel.modulate.a = 0.0


## Renders typewriter subtitle dialogue synced to duration with reading grace time.
## Overlapping gameplay requests wait in a bounded FIFO queue.
func show_subtitle(speaker: String, text: String, duration: float) -> void:
	if not is_subtitles_enabled:
		print("SubtitleLayer: Subtitles disabled; dropping request.")
		return

	if not is_instance_valid(subtitle_label) or not is_instance_valid(background_panel):
		push_warning("SubtitleLayer: Subtitle UI nodes are invalid.")
		return

	if _is_subtitle_active and not _is_active_preview:
		if _subtitle_queue.size() < MAX_QUEUE_SIZE:
			(
				_subtitle_queue
				. append(
					{
						"speaker": speaker,
						"text": text,
						"duration": duration,
					}
				)
			)
		return

	_play_subtitle_entry(speaker, text, duration, false)


## Displays or immediately replaces an active settings preview subtitle without queuing.
func show_preview_subtitle(speaker: String, text: String, duration: float) -> void:
	if not is_subtitles_enabled:
		print("SubtitleLayer: Subtitles disabled; dropping preview request.")
		return

	if not is_instance_valid(subtitle_label) or not is_instance_valid(background_panel):
		push_warning("SubtitleLayer: Subtitle UI nodes are invalid.")
		return

	_play_subtitle_entry(speaker, text, duration, true)


## Returns the number of pending gameplay subtitles waiting in the FIFO queue.
func get_queued_subtitle_count() -> int:
	return _subtitle_queue.size()


## Starts rendering a single subtitle line and schedules fade-out and queue advancement.
func _play_subtitle_entry(speaker: String, text: String, duration: float, is_preview: bool) -> void:
	print("SubtitleLayer: Displaying dialogue from '", speaker, "'.")
	var was_showing_preview: bool = (
		_is_active_preview and background_panel.visible and background_panel.modulate.a > 0.2
	)
	_current_speaker = speaker
	_current_raw_text = text
	_is_subtitle_active = true
	_is_active_preview = is_preview

	fade_tween = Utilities.reset_tween(self, fade_tween)

	_format_and_apply_text()

	var parsed_len: int = subtitle_label.get_parsed_text().length()
	var total_chars: int = maxi(parsed_len, subtitle_label.get_total_character_count())
	if total_chars <= 0:
		total_chars = text.length()

	background_panel.visible = true

	if is_preview and was_showing_preview:
		background_panel.modulate.a = 1.0
		subtitle_label.visible_characters = -1
		fade_tween.tween_interval(duration + READING_GRACE_PERIOD)
		(
			fade_tween
			. tween_property(background_panel, "modulate:a", 0.0, FADE_DURATION)
			. set_trans(Tween.TRANS_SINE)
			. set_ease(Tween.EASE_IN)
		)
		fade_tween.tween_callback(_on_subtitle_finished)
		return

	subtitle_label.scroll_following = false
	subtitle_label.visible_characters = 0

	var scroll_bar: VScrollBar = subtitle_label.get_v_scroll_bar()
	if is_instance_valid(scroll_bar):
		scroll_bar.value = 0.0

	var type_dur: float = duration if duration > 0.0 else (float(total_chars) / DEFAULT_CPS)

	(
		fade_tween
		. tween_property(background_panel, "modulate:a", 1.0, FADE_DURATION)
		. set_trans(Tween.TRANS_SINE)
		. set_ease(Tween.EASE_OUT)
	)

	fade_tween.tween_callback(
		func() -> void:
			if is_instance_valid(subtitle_label):
				subtitle_label.scroll_following = true
	)

	(
		fade_tween
		. tween_method(_animate_typing_and_scroll, 0, total_chars, type_dur)
		. set_trans(Tween.TRANS_LINEAR)
		. set_ease(Tween.EASE_IN_OUT)
	)

	fade_tween.tween_interval(READING_GRACE_PERIOD)
	(
		fade_tween
		. tween_property(background_panel, "modulate:a", 0.0, FADE_DURATION)
		. set_trans(Tween.TRANS_SINE)
		. set_ease(Tween.EASE_IN)
	)
	fade_tween.tween_callback(_on_subtitle_finished)


## Advances the FIFO queue when the active subtitle completes, or hides the overlay.
func _on_subtitle_finished() -> void:
	if is_subtitles_enabled and not _subtitle_queue.is_empty():
		var next_entry: Dictionary = _subtitle_queue.pop_front()
		var next_speaker: String = str(next_entry.get("speaker", ""))
		var next_text: String = str(next_entry.get("text", ""))
		var raw_dur: Variant = next_entry.get("duration", 0.0)
		var next_dur: float = raw_dur if raw_dur is float else 0.0
		_play_subtitle_entry(next_speaker, next_text, next_dur, false)
		return
	_is_subtitle_active = false
	_is_active_preview = false
	_hide_subtitles_immediate()


## Escapes literal opening square brackets so user text cannot inject BBCode tags.
static func escape_bbcode(raw: String) -> String:
	return raw.replace("[", "[lb]")


## Formats stored speaker and dialogue text using active BBCode palette colors.
func _format_and_apply_text() -> void:
	print("SubtitleLayer: Formatting dialogue text.")
	if not is_instance_valid(subtitle_label):
		return
	var formatted_body: String = ""
	if is_speaker_name_shown and not _current_speaker.is_empty():
		var localized_speaker: String = escape_bbcode(tr(_current_speaker))
		var speaker_color: String = (
			active_speaker_color if is_speaker_colors_enabled else active_text_color
		)
		formatted_body = ("[color=" + speaker_color + "]" + localized_speaker + ":[/color] ")
	var localized_text: String = escape_bbcode(tr(_current_raw_text))
	formatted_body += ("[color=" + active_text_color + "]" + localized_text + "[/color]")
	subtitle_label.text = formatted_body


## Refreshes visible subtitles and closed captions when the active game locale changes.
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED:
		_refresh_current_dialogue()
		_refresh_active_caption_texts()


## Updates visible dialogue in real time when styling preferences change.
func _refresh_current_dialogue() -> void:
	if not is_instance_valid(background_panel) or not background_panel.visible:
		return
	print("SubtitleLayer: Refreshing active subtitle styling on screen.")
	_format_and_apply_text()
	subtitle_label.visible_characters = -1


## Updates visible character count and forces the active line fully into frame.
func _animate_typing_and_scroll(char_count: int) -> void:
	if not is_instance_valid(subtitle_label):
		return

	subtitle_label.visible_characters = char_count
	var scroll_bar: VScrollBar = subtitle_label.get_v_scroll_bar()
	if not is_instance_valid(scroll_bar):
		return

	if char_count <= 0:
		scroll_bar.value = 0.0
		return

	var current_line: int = subtitle_label.get_character_line(maxi(0, char_count - 1))
	var total_lines: int = subtitle_label.get_line_count()

	if current_line >= total_lines - 1 and char_count >= subtitle_label.get_total_character_count():
		scroll_bar.value = scroll_bar.max_value - scroll_bar.page
	else:
		subtitle_label.scroll_to_line(current_line)


## Clears queued subtitles and fades out active subtitle dialogue.
func hide_subtitle() -> void:
	print("SubtitleLayer: Hiding active subtitle dialogue.")
	_subtitle_queue.clear()
	_is_subtitle_active = false
	_is_active_preview = false
	if not is_instance_valid(background_panel):
		return

	fade_tween = Utilities.reset_tween(self, fade_tween)
	fade_tween.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	fade_tween.tween_property(background_panel, "modulate:a", 0.0, FADE_DURATION)
	fade_tween.tween_callback(_hide_subtitles_immediate)


## Updates the subtitle font resource dynamically when selected.
func _on_font_changed(font_id: String) -> void:
	print("SubtitleLayer: Updating subtitle label font -> ", font_id)
	if not is_instance_valid(subtitle_label):
		return

	var gs: Node = get_node_or_null("/root/GlobalSettings")
	var font_res: Font = null
	if is_instance_valid(gs) and gs.has_method("get_font_resource"):
		var raw_font: Variant = gs.call(&"get_font_resource", font_id)
		if raw_font is Font:
			font_res = raw_font

	_active_font_override = font_res if is_instance_valid(font_res) else null
	if is_instance_valid(font_res):
		subtitle_label.add_theme_font_override("normal_font", font_res)
	else:
		subtitle_label.remove_theme_font_override("normal_font")
	_apply_caption_styles()


## Toggles global master visibility for the subtitle layer.
func _on_subtitles_toggled(is_active: bool) -> void:
	print("SubtitleLayer: Master subtitle visibility toggled -> ", is_active)
	is_subtitles_enabled = is_active
	if not is_active:
		_subtitle_queue.clear()
		_is_subtitle_active = false
		_is_active_preview = false
		if is_instance_valid(fade_tween) and fade_tween.is_running():
			fade_tween.kill()
		_hide_subtitles_immediate()


## Updates default font size for subtitle rendering.
func _on_subtitle_size_changed(font_size: float) -> void:
	print("SubtitleLayer: Subtitle font size adjusted -> ", font_size)
	active_font_size = font_size
	if is_instance_valid(subtitle_label):
		var size_int: int = int(font_size)
		subtitle_label.add_theme_font_size_override("normal_font_size", size_int)
		subtitle_label.add_theme_font_size_override("bold_font_size", size_int)
		subtitle_label.add_theme_font_size_override("italics_font_size", size_int)
		subtitle_label.add_theme_font_size_override("bold_italics_font_size", size_int)
	_apply_caption_styles()


## Rebuilds background [StyleBoxFlat] using active color and opacity.
func _update_panel_stylebox() -> void:
	#print("SubtitleLayer: Updating background panel stylebox.")
	if not is_instance_valid(background_panel):
		return

	var base_col: Color = Color.from_string(active_bg_color, Color.BLACK)
	base_col.a = active_bg_opacity

	var style: StyleBoxFlat
	var existing_style: StyleBox = background_panel.get_theme_stylebox("panel")
	if existing_style is StyleBoxFlat:
		style = existing_style.duplicate() as StyleBoxFlat
	else:
		style = StyleBoxFlat.new()

	style.bg_color = base_col
	background_panel.add_theme_stylebox_override("panel", style)
	_update_caption_panel_stylebox(base_col)


## Updates background panel opacity.
func _on_subtitle_bg_opacity_changed(opacity: float) -> void:
	print("SubtitleLayer: Background opacity adjusted -> ", opacity)
	active_bg_opacity = clampf(opacity, 0.0, 1.0)
	_update_panel_stylebox()


## Updates dialogue body text color string.
func _on_subtitle_text_color_changed(color_key: String) -> void:
	print("SubtitleLayer: Dialogue text color updated -> ", color_key)
	active_text_color = color_key
	_refresh_current_dialogue()
	_apply_caption_styles()


## Updates background panel tint color.
func _on_subtitle_bg_color_changed(color_key: String) -> void:
	print("SubtitleLayer: Subtitle background color updated -> ", color_key)
	active_bg_color = color_key
	_update_panel_stylebox()


## Updates speaker tag highlight color string.
func _on_subtitle_speaker_color_changed(color_key: String) -> void:
	print("SubtitleLayer: Speaker tag color updated -> ", color_key)
	active_speaker_color = color_key
	_refresh_current_dialogue()
	_apply_caption_styles()


## Toggles whether speaker names precede dialogue text.
func _on_subtitle_show_names_toggled(enabled: bool) -> void:
	print("SubtitleLayer: Show speaker names toggled -> ", enabled)
	is_speaker_name_shown = enabled
	_refresh_current_dialogue()


## Toggles whether speaker names render with a distinct speaker color.
func _on_subtitle_colors_toggled(enabled: bool) -> void:
	print("SubtitleLayer: Subtitle speaker colors toggled -> ", enabled)
	is_speaker_colors_enabled = enabled
	_refresh_current_dialogue()


# --------------------------------------
# CLOSED CAPTIONS & DIRECTIONAL ARROWS
# --------------------------------------
## Computes the horizontal directional chevron (<, >, ^, v) from camera basis to [param target_pos].
static func compute_direction_arrow(
	camera_pos: Vector3, camera_forward: Vector3, camera_right: Vector3, target_pos: Vector3
) -> String:
	var to_target: Vector3 = Vector3(target_pos.x - camera_pos.x, 0.0, target_pos.z - camera_pos.z)
	if to_target.length_squared() < 0.0001:
		return CAPTION_ARROW_FRONT

	var fwd_xz: Vector3 = Vector3(camera_forward.x, 0.0, camera_forward.z)
	var right_xz: Vector3 = Vector3(camera_right.x, 0.0, camera_right.z)
	if fwd_xz.length_squared() < 0.0001 or right_xz.length_squared() < 0.0001:
		return CAPTION_ARROW_FRONT

	var dir_norm: Vector3 = to_target.normalized()
	var fwd_norm: Vector3 = fwd_xz.normalized()
	var right_norm: Vector3 = right_xz.normalized()

	var forward_dot: float = fwd_norm.dot(dir_norm)
	var right_dot: float = right_norm.dot(dir_norm)
	var azimuth: float = atan2(right_dot, forward_dot)
	var quarter_pi: float = PI * 0.25
	var three_quarter_pi: float = PI * 0.75

	if absf(azimuth) <= quarter_pi:
		return CAPTION_ARROW_FRONT
	if azimuth > quarter_pi and azimuth < three_quarter_pi:
		return CAPTION_ARROW_RIGHT
	if azimuth < -quarter_pi and azimuth > -three_quarter_pi:
		return CAPTION_ARROW_LEFT
	return CAPTION_ARROW_BACK


## Pre-allocates reusable caption row nodes for zero runtime allocation.
func _init_caption_slots() -> void:
	if not _caption_slots.is_empty():
		return
	if not is_instance_valid(caption_feed_vbox):
		return

	_caption_panel_style = StyleBoxFlat.new()
	_caption_panel_style.content_margin_left = CAPTION_PANEL_PADDING_X
	_caption_panel_style.content_margin_right = CAPTION_PANEL_PADDING_X
	_caption_panel_style.content_margin_top = 6.0
	_caption_panel_style.content_margin_bottom = 6.0
	_caption_panel_style.corner_radius_top_left = 4
	_caption_panel_style.corner_radius_top_right = 4
	_caption_panel_style.corner_radius_bottom_left = 4
	_caption_panel_style.corner_radius_bottom_right = 4

	for i: int in range(MAX_CAPTION_SLOTS):
		var slot: CaptionSlot = CaptionSlot.new()
		var panel: PanelContainer = PanelContainer.new()
		panel.name = "CaptionSlot_%d" % i
		panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		panel.visible = false
		panel.modulate.a = 0.0
		panel.add_theme_stylebox_override("panel", _caption_panel_style)

		var row: HBoxContainer = HBoxContainer.new()
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_theme_constant_override("separation", CAPTION_ROW_SEPARATION)
		panel.add_child(row)

		var arrow_lbl: Label = Label.new()
		arrow_lbl.name = "DirectionArrow"
		arrow_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		arrow_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		arrow_lbl.custom_minimum_size = Vector2(CAPTION_ARROW_MIN_WIDTH, 0.0)
		arrow_lbl.visible = false
		row.add_child(arrow_lbl)

		var text_lbl: Label = Label.new()
		text_lbl.name = "CaptionText"
		text_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		text_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		row.add_child(text_lbl)

		caption_feed_vbox.add_child(panel)
		slot.panel = panel
		slot.arrow_label = arrow_lbl
		slot.text_label = text_lbl
		_caption_slots.append(slot)

	if is_instance_valid(caption_margin_container):
		if not caption_margin_container.resized.is_connected(_update_caption_max_widths):
			caption_margin_container.resized.connect(_update_caption_max_widths)


## Displays or coalesces a closed caption entry in the stacked HUD feed.
func show_closed_caption(
	caption_key: String,
	category: StringName = AudioCaptionRegistry.CATEGORY_INTERACTION,
	priority: int = AudioCaptionRegistry.PRIORITY_NORMAL,
	world_pos: Vector3 = Vector3.ZERO,
	is_positional: bool = false,
	max_range: float = 0.0,
	duration: float = DEFAULT_CAPTION_DURATION
) -> void:
	if not is_closed_captions_enabled or caption_key.is_empty():
		return
	if _caption_slots.is_empty():
		return
	if closed_caption_filter_mode == 1 and not AudioCaptionRegistry.is_threat_category(category):
		return

	var cam: Camera3D = _resolve_active_camera()
	if is_positional and max_range > 0.0 and is_instance_valid(cam):
		if cam.global_position.distance_squared_to(world_pos) > max_range * max_range:
			return

	var effective_duration: float = duration if duration > 0.0 else DEFAULT_CAPTION_DURATION

	# Coalesce identical active captions instead of flooding the stack.
	for slot: CaptionSlot in _caption_slots:
		if slot.active and slot.caption_key == caption_key:
			slot.repeat_count += 1
			slot.remaining_time = maxf(slot.remaining_time, effective_duration)
			slot.total_duration = effective_duration
			slot.world_pos = world_pos
			slot.is_positional = is_positional
			slot.max_range = max_range
			slot.priority = maxi(slot.priority, priority)
			slot.panel.modulate.a = 1.0
			_update_slot_visuals(slot, cam)
			set_process(true)
			return

	# Find an inactive slot or evict the lowest-priority (oldest) active slot.
	var target_slot: CaptionSlot = _acquire_caption_slot(priority)
	if target_slot == null:
		return

	target_slot.active = true
	target_slot.caption_key = caption_key
	target_slot.category = category
	target_slot.priority = priority
	target_slot.world_pos = world_pos
	target_slot.is_positional = is_positional
	target_slot.max_range = max_range
	target_slot.remaining_time = effective_duration
	target_slot.total_duration = effective_duration
	target_slot.repeat_count = 1
	target_slot.panel.visible = true
	target_slot.panel.modulate.a = 1.0
	_update_slot_visuals(target_slot, cam)
	set_process(true)


## Advances active closed-caption timers, fade-out alpha, and real-time directional arrows.
func _process(delta: float) -> void:
	var any_active: bool = false
	var cam: Camera3D = _resolve_active_camera()

	for slot: CaptionSlot in _caption_slots:
		if not slot.active:
			continue
		slot.remaining_time -= delta
		if slot.remaining_time <= 0.0:
			_deactivate_caption_slot(slot)
			continue

		any_active = true
		if slot.remaining_time < FADE_DURATION:
			slot.panel.modulate.a = clampf(slot.remaining_time / FADE_DURATION, 0.0, 1.0)
		else:
			slot.panel.modulate.a = 1.0

		if slot.is_positional:
			_update_slot_arrow(slot, cam)

	if not any_active:
		set_process(false)


## Immediately hides and resets all closed-caption slots.
func clear_closed_captions() -> void:
	for slot: CaptionSlot in _caption_slots:
		_deactivate_caption_slot(slot)
	set_process(false)


## Returns the number of currently active closed-caption rows.
func get_active_caption_count() -> int:
	var count: int = 0
	for slot: CaptionSlot in _caption_slots:
		if slot.active:
			count += 1
	return count


## Returns the visible caption text strings of all active closed-caption rows.
func get_active_caption_texts() -> Array[String]:
	var texts: Array[String] = []
	for slot: CaptionSlot in _caption_slots:
		if slot.active and is_instance_valid(slot.text_label):
			texts.append(slot.text_label.text)
	return texts


## Returns the first inactive [CaptionSlot], or evicts the lowest-priority slot when full.
func _acquire_caption_slot(incoming_priority: int) -> CaptionSlot:
	for slot: CaptionSlot in _caption_slots:
		if not slot.active:
			return slot

	var victim: CaptionSlot = null
	for slot: CaptionSlot in _caption_slots:
		if victim == null:
			victim = slot
		elif slot.priority < victim.priority:
			victim = slot
		elif slot.priority == victim.priority and slot.remaining_time < victim.remaining_time:
			victim = slot

	if victim != null and incoming_priority >= victim.priority:
		return victim
	return null


## Deactivates and hides a single pooled [CaptionSlot].
func _deactivate_caption_slot(slot: CaptionSlot) -> void:
	slot.active = false
	slot.caption_key = ""
	slot.remaining_time = 0.0
	slot.repeat_count = 1
	if is_instance_valid(slot.panel):
		slot.panel.visible = false
		slot.panel.modulate.a = 0.0
	if is_instance_valid(slot.arrow_label):
		slot.arrow_label.visible = false
		slot.arrow_label.text = ""
	if is_instance_valid(slot.text_label):
		slot.text_label.text = ""
		slot.text_label.custom_minimum_size.x = 0.0


## Updates localized text and directional chevron for [param slot].
func _update_slot_visuals(slot: CaptionSlot, cam: Camera3D) -> void:
	var localized: String = tr(slot.caption_key)
	if slot.repeat_count > 1:
		slot.text_label.text = "%s (x%d)" % [localized, slot.repeat_count]
	else:
		slot.text_label.text = localized
	_update_slot_arrow(slot, cam)
	_update_slot_text_width(slot)


## Updates the directional arrow label on [param slot] from [param cam] orientation.
func _update_slot_arrow(slot: CaptionSlot, cam: Camera3D) -> void:
	if not is_instance_valid(slot.arrow_label):
		return
	if not is_caption_arrows_enabled or not slot.is_positional:
		slot.arrow_label.visible = false
		slot.arrow_label.text = ""
		return

	if is_instance_valid(cam):
		var cam_basis: Basis = cam.global_transform.basis
		slot.arrow_label.text = compute_direction_arrow(
			cam.global_position, -cam_basis.z, cam_basis.x, slot.world_pos
		)
		slot.arrow_label.visible = true
	elif slot.caption_key == PREVIEW_CAPTION_KEY:
		slot.arrow_label.text = CAPTION_ARROW_RIGHT
		slot.arrow_label.visible = true
	else:
		slot.arrow_label.visible = false
		slot.arrow_label.text = ""


## Refreshes localized strings on all active closed-caption rows.
func _refresh_active_caption_texts() -> void:
	var cam: Camera3D = _resolve_active_camera()
	for slot: CaptionSlot in _caption_slots:
		if slot.active:
			_update_slot_visuals(slot, cam)


## Resolves the active [Camera3D] from cached registration or viewport fallback.
func _resolve_active_camera() -> Camera3D:
	if is_instance_valid(_active_camera) and _active_camera.is_inside_tree():
		return _active_camera
	if is_inside_tree():
		var vp: Viewport = get_viewport()
		if is_instance_valid(vp):
			return vp.get_camera_3d()
	return null


## Applies subtitle font size, colors, font override, and panel style to caption slots.
func _apply_caption_styles() -> void:
	var text_col: Color = Color.from_string(active_text_color, Color.WHITE)
	var arrow_col: Color = Color.from_string(active_speaker_color, Color.CYAN)
	var size_int: int = maxi(12, int(roundf(active_font_size * 0.85)))
	var bg_col: Color = Color.from_string(active_bg_color, Color.BLACK)
	bg_col.a = active_bg_opacity
	_update_caption_panel_stylebox(bg_col)

	for slot: CaptionSlot in _caption_slots:
		if is_instance_valid(slot.text_label):
			slot.text_label.add_theme_font_size_override("font_size", size_int)
			slot.text_label.add_theme_color_override("font_color", text_col)
			if is_instance_valid(_active_font_override):
				slot.text_label.add_theme_font_override("font", _active_font_override)
			else:
				slot.text_label.remove_theme_font_override("font")
		if is_instance_valid(slot.arrow_label):
			slot.arrow_label.add_theme_font_size_override("font_size", size_int)
			slot.arrow_label.add_theme_color_override("font_color", arrow_col)
			if is_instance_valid(_active_font_override):
				slot.arrow_label.add_theme_font_override("font", _active_font_override)
			else:
				slot.arrow_label.remove_theme_font_override("font")
	_update_caption_max_widths()


## Returns the available horizontal inner width of [member caption_margin_container].
func _compute_caption_inner_width() -> float:
	var margin_left: float = 340.0
	var margin_right: float = 340.0
	var container_width: float = 0.0
	if is_instance_valid(caption_margin_container):
		margin_left = float(caption_margin_container.get_theme_constant("margin_left"))
		margin_right = float(caption_margin_container.get_theme_constant("margin_right"))
		container_width = caption_margin_container.size.x
	if container_width <= 0.0 and is_inside_tree():
		var vp: Viewport = get_viewport()
		if is_instance_valid(vp):
			container_width = vp.get_visible_rect().size.x
	if container_width <= 0.0:
		container_width = CAPTION_FALLBACK_VIEWPORT_WIDTH
	return maxf(CAPTION_MIN_TEXT_WRAP_WIDTH, container_width - margin_left - margin_right)


## Computes the maximum allowed width for a closed-caption [Label] inside its row panel.
func _compute_max_caption_text_width() -> float:
	var inner_width: float = _compute_caption_inner_width()
	var panel_padding: float = CAPTION_PANEL_PADDING_X * 2.0
	if _caption_panel_style != null:
		panel_padding = (
			_caption_panel_style.content_margin_left + _caption_panel_style.content_margin_right
		)
	var arrow_width: float = CAPTION_ARROW_MIN_WIDTH
	var size_int: int = maxi(12, int(roundf(active_font_size * 0.85)))
	var font: Font = _active_font_override
	if not is_instance_valid(font) and not _caption_slots.is_empty():
		var sample_lbl: Label = _caption_slots[0].arrow_label
		if is_instance_valid(sample_lbl):
			font = sample_lbl.get_theme_font("font")
	if is_instance_valid(font):
		var glyph_width: float = maxf(
			font.get_string_size(CAPTION_ARROW_RIGHT, HORIZONTAL_ALIGNMENT_LEFT, -1, size_int).x,
			font.get_string_size(CAPTION_ARROW_FRONT, HORIZONTAL_ALIGNMENT_LEFT, -1, size_int).x
		)
		arrow_width = maxf(arrow_width, ceilf(glyph_width))
	var reserved: float = panel_padding + float(CAPTION_ROW_SEPARATION) + arrow_width
	return maxf(CAPTION_MIN_TEXT_WRAP_WIDTH, inner_width - reserved)


## Constrains [param slot]'s caption label width so short rows stay compact and long rows wrap.
func _update_slot_text_width(slot: CaptionSlot) -> void:
	if slot == null or not is_instance_valid(slot.text_label):
		return
	var text_lbl: Label = slot.text_label
	var max_text_width: float = _compute_max_caption_text_width()
	if text_lbl.text.is_empty():
		text_lbl.custom_minimum_size.x = 0.0
		return
	var font: Font = text_lbl.get_theme_font("font")
	var font_size: int = text_lbl.get_theme_font_size("font_size")
	if is_instance_valid(font) and font_size > 0:
		var natural_width: float = (
			font.get_string_size(text_lbl.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		)
		text_lbl.custom_minimum_size.x = minf(ceilf(natural_width) + 2.0, max_text_width)
	else:
		text_lbl.custom_minimum_size.x = max_text_width


## Recomputes caption text wrap widths for all active slots (e.g. on font or viewport resize).
func _update_caption_max_widths() -> void:
	for slot: CaptionSlot in _caption_slots:
		if slot.active:
			_update_slot_text_width(slot)


## Updates shared closed-caption backing panel color and alpha.
func _update_caption_panel_stylebox(bg_col: Color) -> void:
	if _caption_panel_style != null:
		_caption_panel_style.bg_color = bg_col


## Caches the active player [Camera3D] when registered on the event bus.
func _on_player_camera_registered(camera: Camera3D) -> void:
	_active_camera = camera


## Handles global closed-caption toggle updates.
func _on_closed_captions_toggled(is_active: bool) -> void:
	is_closed_captions_enabled = is_active
	if not is_active:
		clear_closed_captions()


## Handles closed-caption filter mode updates (0 = All, 1 = Threats Only).
func _on_closed_caption_filter_changed(mode: int) -> void:
	closed_caption_filter_mode = clampi(mode, 0, 1)
	if closed_caption_filter_mode == 1:
		for slot: CaptionSlot in _caption_slots:
			if slot.active and not AudioCaptionRegistry.is_threat_category(slot.category):
				_deactivate_caption_slot(slot)


## Handles closed-caption directional arrow visibility updates.
func _on_closed_caption_arrows_toggled(enabled: bool) -> void:
	is_caption_arrows_enabled = enabled
	var cam: Camera3D = _resolve_active_camera()
	for slot: CaptionSlot in _caption_slots:
		if slot.active:
			_update_slot_arrow(slot, cam)
