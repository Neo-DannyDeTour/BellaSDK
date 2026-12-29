## Reusable inline status banner for empty states, async progress, asset notices, and errors.
class_name MenuStatusBanner
extends PanelContainer

## Visual and semantic tone for the status banner.
enum Tone {
	INFO,
	EMPTY,
	LOADING,
	SUCCESS,
	ERROR,
}

## Palette definitions per [enum Tone] storing background, border, and text colors.
const TONE_STYLES: Dictionary = {
	Tone.INFO:
	{
		"bg": Color(0.10, 0.14, 0.20, 0.92),
		"border": Color(0.35, 0.58, 0.85, 0.88),
		"text": Color(0.86, 0.93, 1.0, 1.0),
	},
	Tone.EMPTY:
	{
		"bg": Color(0.11, 0.11, 0.13, 0.90),
		"border": Color(0.40, 0.40, 0.46, 0.78),
		"text": Color(0.84, 0.84, 0.88, 1.0),
	},
	Tone.LOADING:
	{
		"bg": Color(0.18, 0.15, 0.08, 0.92),
		"border": Color(0.82, 0.64, 0.24, 0.88),
		"text": Color(0.99, 0.93, 0.76, 1.0),
	},
	Tone.SUCCESS:
	{
		"bg": Color(0.09, 0.17, 0.12, 0.92),
		"border": Color(0.30, 0.72, 0.45, 0.88),
		"text": Color(0.84, 0.98, 0.88, 1.0),
	},
	Tone.ERROR:
	{
		"bg": Color(0.22, 0.08, 0.09, 0.94),
		"border": Color(0.85, 0.28, 0.28, 0.92),
		"text": Color(1.0, 0.86, 0.86, 1.0),
	},
}

## Active banner tone.
var _tone: Tone = Tone.INFO

## Canonical translation key currently displayed, or empty when hidden.
var _message_key: String = ""

## Optional format arguments applied to the translated message string.
var _format_args: Array = []

## Internal margin container padding the banner label.
var _margin: MarginContainer = null

## Internal label rendering the localized status message.
var _message_label: Label = null

## Owned one-shot timer used for optional auto-hiding confirmations.
var _auto_hide_timer: Timer = null


## Initializes non-focusable banner defaults and internal UI nodes.
func _ready() -> void:
	_ensure_ui()
	if is_instance_valid(Events):
		if not Events.high_contrast_toggled.is_connected(_on_high_contrast_toggled):
			Events.high_contrast_toggled.connect(_on_high_contrast_toggled)
	if _message_key.is_empty():
		visible = false
	else:
		_apply_tone_style()
		refresh_localization()


## Disconnects global high-contrast signal listener when leaving the scene tree.
func _exit_tree() -> void:
	if is_instance_valid(Events):
		if Events.high_contrast_toggled.is_connected(_on_high_contrast_toggled):
			Events.high_contrast_toggled.disconnect(_on_high_contrast_toggled)


## Re-translates the visible message automatically when the active locale changes.
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED:
		refresh_localization()


## Displays a localized status message with [param tone] and optional [param auto_hide_sec].
func show_status(
	tone: Tone, message_key: String, format_args: Array = [], auto_hide_sec: float = 0.0
) -> void:
	_ensure_ui()
	_tone = tone
	_message_key = message_key
	_format_args = format_args.duplicate()
	_apply_tone_style()
	refresh_localization()
	visible = not _message_key.is_empty()

	if is_instance_valid(_auto_hide_timer):
		_auto_hide_timer.stop()
		if auto_hide_sec > 0.0 and visible and is_inside_tree():
			_auto_hide_timer.start(auto_hide_sec)


## Displays an informational notice banner.
func show_info(message_key: String, format_args: Array = [], auto_hide_sec: float = 0.0) -> void:
	show_status(Tone.INFO, message_key, format_args, auto_hide_sec)


## Displays an empty-state guidance banner.
func show_empty(message_key: String, format_args: Array = []) -> void:
	show_status(Tone.EMPTY, message_key, format_args, 0.0)


## Displays an in-progress loading or saving banner.
func show_loading(message_key: String, format_args: Array = []) -> void:
	show_status(Tone.LOADING, message_key, format_args, 0.0)


## Displays a confirmation or success banner with optional auto-hide.
func show_success(message_key: String, format_args: Array = [], auto_hide_sec: float = 0.0) -> void:
	show_status(Tone.SUCCESS, message_key, format_args, auto_hide_sec)


## Displays an inline error banner.
func show_error(message_key: String, format_args: Array = []) -> void:
	show_status(Tone.ERROR, message_key, format_args, 0.0)


## Hides the banner, clears stored translation state, and cancels any pending auto-hide.
func clear_status() -> void:
	_message_key = ""
	_format_args.clear()
	if is_instance_valid(_auto_hide_timer):
		_auto_hide_timer.stop()
	if is_instance_valid(_message_label):
		_message_label.text = ""
	visible = false


## Reapplies [method Object.tr] and format arguments to the banner label.
func refresh_localization() -> void:
	if _message_key.is_empty():
		return
	_ensure_ui()
	if not is_instance_valid(_message_label):
		return
	var translated: String = tr(_message_key)
	if not _format_args.is_empty():
		_message_label.text = translated % _format_args
	else:
		_message_label.text = translated


## Returns the currently rendered localized message text.
func get_message_text() -> String:
	if is_instance_valid(_message_label):
		return _message_label.text
	return ""


## Returns the canonical translation key currently assigned to the banner.
func get_message_key() -> String:
	return _message_key


## Returns the active [enum Tone] of the banner.
func get_tone() -> Tone:
	return _tone


## Lazily builds internal container, label, and auto-hide timer nodes.
func _ensure_ui() -> void:
	focus_mode = Control.FOCUS_NONE
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size_flags_horizontal = Control.SIZE_EXPAND_FILL

	if not is_instance_valid(_margin):
		_margin = MarginContainer.new()
		_margin.name = "BannerMargin"
		_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_margin.add_theme_constant_override("margin_left", 14)
		_margin.add_theme_constant_override("margin_top", 10)
		_margin.add_theme_constant_override("margin_right", 14)
		_margin.add_theme_constant_override("margin_bottom", 10)
		add_child(_margin)

	if not is_instance_valid(_message_label):
		_message_label = Label.new()
		_message_label.name = "BannerLabel"
		_message_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_message_label.focus_mode = Control.FOCUS_NONE
		_message_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_message_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_message_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_margin.add_child(_message_label)

	if not is_instance_valid(_auto_hide_timer):
		_auto_hide_timer = Timer.new()
		_auto_hide_timer.name = "AutoHideTimer"
		_auto_hide_timer.one_shot = true
		_auto_hide_timer.process_mode = Node.PROCESS_MODE_ALWAYS
		_auto_hide_timer.timeout.connect(clear_status)
		add_child(_auto_hide_timer)


## Applies the panel [StyleBoxFlat] and label font color for [member _tone].
func _apply_tone_style() -> void:
	var raw_palette: Variant = TONE_STYLES.get(_tone, TONE_STYLES[Tone.INFO])
	var palette: Dictionary = raw_palette if raw_palette is Dictionary else TONE_STYLES[Tone.INFO]
	var bg_color: Color = palette.get("bg", Color(0.10, 0.14, 0.20, 0.92))
	var border_color: Color = palette.get("border", Color(0.35, 0.58, 0.85, 0.88))
	var text_color: Color = palette.get("text", Color(0.90, 0.94, 0.98, 1.0))

	if is_instance_valid(HighContrastManager):
		bg_color = HighContrastManager.resolve_color(
			bg_color, HighContrastManager.SemanticRole.BACKGROUND
		)
		border_color = HighContrastManager.resolve_color(border_color, _resolve_border_role(_tone))
		text_color = HighContrastManager.resolve_color(text_color, _resolve_text_role(_tone))

	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = bg_color
	style.border_color = border_color
	style.border_width_left = 4
	style.border_width_top = 1
	style.border_width_right = 1
	style.border_width_bottom = 1
	style.set_corner_radius_all(4)
	add_theme_stylebox_override("panel", style)

	if is_instance_valid(_message_label):
		_message_label.add_theme_color_override("font_color", text_color)


## Maps banner [param tone] to its high-contrast semantic border role.
func _resolve_border_role(tone: Tone) -> int:
	match tone:
		Tone.EMPTY:
			return HighContrastManager.SemanticRole.MUTED
		Tone.LOADING:
			return HighContrastManager.SemanticRole.WARNING
		Tone.SUCCESS:
			return HighContrastManager.SemanticRole.SUCCESS
		Tone.ERROR:
			return HighContrastManager.SemanticRole.ALERT
		_:
			return HighContrastManager.SemanticRole.INFO


## Maps banner [param tone] to its high-contrast semantic text role.
func _resolve_text_role(tone: Tone) -> int:
	match tone:
		Tone.EMPTY:
			return HighContrastManager.SemanticRole.TEXT
		Tone.LOADING:
			return HighContrastManager.SemanticRole.WARNING
		Tone.SUCCESS:
			return HighContrastManager.SemanticRole.SUCCESS
		Tone.ERROR:
			return HighContrastManager.SemanticRole.ALERT
		_:
			return HighContrastManager.SemanticRole.INFO


## Reapplies banner colors immediately when high contrast mode toggles.
func _on_high_contrast_toggled(_toggled_on: bool) -> void:
	if is_instance_valid(_message_label) or not _message_key.is_empty():
		_apply_tone_style()
