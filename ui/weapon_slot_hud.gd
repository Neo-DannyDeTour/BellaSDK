## Source-style top-center 5-slot weapon selector strip with ammo bars and preview highlights.
class_name WeaponSlotHUD
extends Control

## Total number of fixed weapon slots displayed in ascending order (1 to 5).
const SLOT_COUNT: int = 5

## Ordered input action names corresponding to weapon slots 1 through 5.
const SLOT_ACTIONS: Array[StringName] = [
	&"weapon_slot_1",
	&"weapon_slot_2",
	&"weapon_slot_3",
	&"weapon_slot_4",
	&"weapon_slot_5",
]

## Input action name for cycling to the previous occupied weapon slot.
const WEAPON_PREV_ACTION: StringName = &"weapon_prev"

## Input action name for cycling to the next occupied weapon slot.
const WEAPON_NEXT_ACTION: StringName = &"weapon_next"

## Duration in seconds the strip stays visible before retracting off-screen.
const DISPLAY_DURATION: float = 2.5

## Resting Y position of the slot strip when visible.
const SHOWN_Y: float = 16.0

## Retracted Y position of the slot strip when hidden above the viewport.
const HIDDEN_Y: float = -128.0

## Minimum tile dimensions in pixels.
const TILE_MIN_SIZE: Vector2 = Vector2(98.0, 86.0)

## Custom icon texture paths keyed by weapon tag.
const WEAPON_ICON_PATHS: Dictionary[String, String] = {
	"shephard_wrench": "res://assets/weapons_ui_icons/wrench_weapon_ui.png",
	"revolver": "res://assets/weapons_ui_icons/tag_revolver.png",
	"shotgun": "res://assets/weapons_ui_icons/tag_shotgun.png",
	"smoke_grenade": "res://assets/weapons_ui_icons/tag_smoke_grenade.png",
}

## Short human-readable fallback badge labels keyed by weapon tag.
const WEAPON_DISPLAY_NAMES: Dictionary[String, String] = {
	"shephard_wrench": "WRENCH",
	"revolver": "REVOLVER",
	"shotgun": "SHOTGUN",
	"signal_rocket": "FLARE",
	"smoke_grenade": "SMOKE",
}

## Style colors for tile states.
const COLOR_BG_EMPTY: Color = Color(0.06, 0.07, 0.09, 0.45)
const COLOR_BG_OCCUPIED: Color = Color(0.08, 0.10, 0.13, 0.84)
const COLOR_BG_ACTIVE: Color = Color(0.18, 0.14, 0.06, 0.94)
const COLOR_BG_PENDING: Color = Color(0.06, 0.16, 0.22, 0.94)

const COLOR_BORDER_EMPTY: Color = Color(0.28, 0.30, 0.34, 0.45)
const COLOR_BORDER_OCCUPIED: Color = Color(0.45, 0.48, 0.54, 0.85)
const COLOR_BORDER_ACTIVE: Color = Color(1.0, 0.74, 0.22, 1.0)
const COLOR_BORDER_PENDING: Color = Color(0.32, 0.88, 1.0, 1.0)

## Ammo bar fill colors by readiness tier.
const COLOR_AMMO_READY: Color = Color(0.38, 0.86, 0.48, 1.0)
const COLOR_AMMO_LOW: Color = Color(1.0, 0.72, 0.20, 1.0)
const COLOR_AMMO_EMPTY: Color = Color(0.92, 0.26, 0.24, 1.0)
const COLOR_AMMO_MELEE: Color = Color(0.75, 0.82, 0.90, 0.85)
const COLOR_AMMO_BG: Color = Color(0.12, 0.13, 0.16, 0.90)

## Currently equipped 0-based slot index (-1 when none).
var active_slot_index: int = -1

## Currently previewed 0-based slot index (-1 when none).
var pending_slot_index: int = -1

## Accessibility flag that disables drop/fade tweens when enabled.
var reduce_motion: bool = false

## Cached snapshot of all 5 slot dictionaries.
var _slots_snapshot: Array[Dictionary] = []

## Container holding the 5 slot tiles in ascending order (1 to 5).
var _slots_container: HBoxContainer = null

## Ordered array of 5 slot tile [PanelContainer] nodes.
var _slot_tiles: Array[PanelContainer] = []

## Flanking left prompt container showing the gamepad binding for [constant WEAPON_PREV_ACTION].
var _prev_prompt_panel: PanelContainer = null

## Flanking right prompt container showing the gamepad binding for [constant WEAPON_NEXT_ACTION].
var _next_prompt_panel: PanelContainer = null

## Cached styleboxes per tile for state highlighting without runtime allocations.
var _tile_styles: Array[StyleBoxFlat] = []

## Cached high-contrast styleboxes per tile so default snapshots stay unmodified.
var _hc_tile_styles: Array[StyleBoxFlat] = []

## Cached ammo bar fill styleboxes per tile.
var _ammo_fill_styles: Array[StyleBoxFlat] = []

## Auto-dismiss timer retracting the strip after [constant DISPLAY_DURATION].
var _dismiss_timer: Timer = null

## Active show/hide tween (null when [member reduce_motion] is enabled or idle).
var _strip_tween: Tween = null

## Tracks whether the strip is currently revealed on screen.
var _is_shown: bool = false


## Builds the 5-slot strip hierarchy, reads initial settings, and connects global signals.
func _ready() -> void:
	set_process(false)
	set_physics_process(false)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	_load_reduce_motion_setting()
	_build_ui_hierarchy()
	_refresh_input_prompts()
	_connect_signals()
	_sync_from_existing_inventory()
	if _slots_snapshot.is_empty():
		_refresh_tiles_from_snapshot()


## Disconnects signals and cleans up tweens and timers on tree exit.
func _exit_tree() -> void:
	if is_instance_valid(Events):
		if Events.weapon_slots_updated.is_connected(_on_weapon_slots_updated):
			Events.weapon_slots_updated.disconnect(_on_weapon_slots_updated)
		if Events.weapon_slot_preview_changed.is_connected(_on_weapon_slot_preview_changed):
			Events.weapon_slot_preview_changed.disconnect(_on_weapon_slot_preview_changed)
		if Events.reduce_motion_toggled.is_connected(_on_reduce_motion_toggled):
			Events.reduce_motion_toggled.disconnect(_on_reduce_motion_toggled)
		if Events.high_contrast_toggled.is_connected(_on_high_contrast_toggled):
			Events.high_contrast_toggled.disconnect(_on_high_contrast_toggled)
	if is_instance_valid(GlobalSettings):
		if GlobalSettings.setting_changed.is_connected(_on_setting_changed):
			GlobalSettings.setting_changed.disconnect(_on_setting_changed)
	if is_instance_valid(InputHelper):
		if InputHelper.active_device_changed.is_connected(_on_active_device_changed):
			InputHelper.active_device_changed.disconnect(_on_active_device_changed)
		if InputHelper.controller_family_changed.is_connected(_on_controller_family_changed):
			InputHelper.controller_family_changed.disconnect(_on_controller_family_changed)
	Utilities.safe_kill_tween(_strip_tween)
	if is_instance_valid(_dismiss_timer):
		_dismiss_timer.stop()


## Refreshes visible slot tiles from [member _slots_snapshot] when the locale changes.
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		_refresh_tiles_from_snapshot()
		_refresh_input_prompts()


## Re-renders all 5 slot tiles from the cached snapshot without altering strip visibility.
func _refresh_tiles_from_snapshot() -> void:
	for i: int in range(SLOT_COUNT):
		var entry: Dictionary = _find_slot_entry(_slots_snapshot, i)
		_update_tile(i, entry)


## Applies a structured 5-slot snapshot to all tiles and optionally reveals the HUD strip.
func apply_snapshot(
	snapshot: Array[Dictionary], p_active_idx: int, p_pending_idx: int, show_strip: bool = true
) -> void:
	_slots_snapshot = snapshot.duplicate(true)
	active_slot_index = p_active_idx
	pending_slot_index = p_pending_idx

	for i: int in range(SLOT_COUNT):
		var entry: Dictionary = _find_slot_entry(snapshot, i)
		_update_tile(i, entry)

	if show_strip or pending_slot_index != -1:
		_show_strip()


## Returns the [PanelContainer] tile for 0-based [param slot_index], or null if out of range.
func get_slot_tile(slot_index: int) -> PanelContainer:
	if slot_index < 0 or slot_index >= _slot_tiles.size():
		return null
	return _slot_tiles[slot_index]


## Returns the 1-based slot numbers in visual container order ([1, 2, 3, 4, 5]).
func get_slot_order() -> Array[int]:
	var order: Array[int] = []
	if not is_instance_valid(_slots_container):
		return order
	for child: Node in _slots_container.get_children():
		if child.has_meta("slot_number"):
			order.append(int(child.get_meta("slot_number")))
			continue
		var num_lbl: Label = child.get_node_or_null("TileVBox/HeaderRow/SlotNumberLabel") as Label
		if is_instance_valid(num_lbl):
			order.append(int(num_lbl.text))
	return order


## Returns true if the slot strip is currently revealed.
func is_strip_visible() -> bool:
	return _is_shown


## Formats a localized fallback badge label for [param weapon_id] when no custom icon exists.
static func format_weapon_display_name(weapon_id: String) -> String:
	if weapon_id.is_empty():
		return "—"
	if WEAPON_DISPLAY_NAMES.has(weapon_id):
		return TranslationServer.translate(WEAPON_DISPLAY_NAMES[weapon_id])
	return weapon_id.replace("_", " ").to_upper()


## Constructs the top-center strip container, 5 numbered slot tiles, and auto-dismiss timer.
func _build_ui_hierarchy() -> void:
	_slots_container = HBoxContainer.new()
	_slots_container.name = "SlotsContainer"
	_slots_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_slots_container.alignment = BoxContainer.ALIGNMENT_CENTER
	_slots_container.add_theme_constant_override("separation", 8)
	_slots_container.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_slots_container.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_slots_container.position = Vector2(0.0, HIDDEN_Y)
	_slots_container.modulate.a = 0.0
	add_child(_slots_container)

	_slot_tiles.clear()
	_tile_styles.clear()
	_hc_tile_styles.clear()
	_ammo_fill_styles.clear()

	_prev_prompt_panel = _create_cycle_prompt("PrevCyclePrompt")
	_slots_container.add_child(_prev_prompt_panel)

	for i: int in range(SLOT_COUNT):
		var tile: PanelContainer = _create_slot_tile(i)
		_slots_container.add_child(tile)
		_slot_tiles.append(tile)

	_next_prompt_panel = _create_cycle_prompt("NextCyclePrompt")
	_slots_container.add_child(_next_prompt_panel)

	_dismiss_timer = Timer.new()
	_dismiss_timer.name = "DismissTimer"
	_dismiss_timer.one_shot = true
	_dismiss_timer.timeout.connect(_on_dismiss_timeout)
	add_child(_dismiss_timer)


## Builds a compact flanking prompt panel for gamepad weapon cycling ([weapon_prev]/[weapon_next]).
func _create_cycle_prompt(prompt_name: String) -> PanelContainer:
	var panel: PanelContainer = PanelContainer.new()
	panel.name = prompt_name
	panel.custom_minimum_size = Vector2(38.0, 42.0)
	panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.visible = false

	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = COLOR_BG_OCCUPIED
	style.border_color = COLOR_BORDER_OCCUPIED
	style.set_border_width_all(1)
	style.set_corner_radius_all(4)
	style.content_margin_left = 4.0
	style.content_margin_right = 4.0
	style.content_margin_top = 4.0
	style.content_margin_bottom = 4.0
	panel.add_theme_stylebox_override("panel", style)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.name = "PromptVBox"
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(vbox)

	var icon_rect: TextureRect = TextureRect.new()
	icon_rect.name = "PromptIcon"
	icon_rect.custom_minimum_size = Vector2(28.0, 28.0)
	icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon_rect.visible = false
	vbox.add_child(icon_rect)

	var fallback_lbl: Label = Label.new()
	fallback_lbl.name = "PromptFallbackLabel"
	fallback_lbl.text = ""
	fallback_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	fallback_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	fallback_lbl.clip_text = true
	fallback_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	fallback_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fallback_lbl.add_theme_font_size_override("font_size", 10)
	fallback_lbl.visible = false
	vbox.add_child(fallback_lbl)

	return panel


## Builds a single numbered weapon slot tile with icon, fallback badge, label, and ammo bar.
func _create_slot_tile(slot_index: int) -> PanelContainer:
	var tile: PanelContainer = PanelContainer.new()
	tile.name = "SlotTile_%d" % (slot_index + 1)
	tile.set_meta("slot_number", slot_index + 1)
	tile.custom_minimum_size = TILE_MIN_SIZE
	tile.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = COLOR_BG_EMPTY
	style.border_color = COLOR_BORDER_EMPTY
	style.set_border_width_all(2)
	style.set_corner_radius_all(4)
	style.content_margin_left = 6.0
	style.content_margin_right = 6.0
	style.content_margin_top = 4.0
	style.content_margin_bottom = 5.0
	tile.add_theme_stylebox_override("panel", style)
	_tile_styles.append(style)

	var hc_style: StyleBoxFlat = StyleBoxFlat.new()
	hc_style.bg_color = HighContrastManager.HIGH_CONTRAST_BG_COLOR
	hc_style.border_color = HighContrastManager.HIGH_CONTRAST_MUTED_COLOR
	hc_style.set_border_width_all(1)
	hc_style.set_corner_radius_all(4)
	hc_style.content_margin_left = 6.0
	hc_style.content_margin_right = 6.0
	hc_style.content_margin_top = 4.0
	hc_style.content_margin_bottom = 5.0
	_hc_tile_styles.append(hc_style)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.name = "TileVBox"
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_theme_constant_override("separation", 2)
	tile.add_child(vbox)

	var header_row: HBoxContainer = HBoxContainer.new()
	header_row.name = "HeaderRow"
	header_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(header_row)

	var prompt_icon: TextureRect = TextureRect.new()
	prompt_icon.name = "SlotPromptIcon"
	prompt_icon.custom_minimum_size = Vector2(18.0, 18.0)
	prompt_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	prompt_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	prompt_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	prompt_icon.visible = false
	header_row.add_child(prompt_icon)

	var num_label: Label = Label.new()
	num_label.name = "SlotNumberLabel"
	num_label.text = str(slot_index + 1)
	num_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	num_label.add_theme_font_size_override("font_size", 14)
	header_row.add_child(num_label)

	var spacer: Control = Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header_row.add_child(spacer)

	var status_label: Label = Label.new()
	status_label.name = "StatusLabel"
	status_label.text = ""
	status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status_label.clip_text = true
	status_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	status_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	status_label.add_theme_font_size_override("font_size", 10)
	header_row.add_child(status_label)

	var icon_center: CenterContainer = CenterContainer.new()
	icon_center.name = "IconContainer"
	icon_center.custom_minimum_size = Vector2(0.0, 38.0)
	icon_center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	icon_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(icon_center)

	var icon_rect: TextureRect = TextureRect.new()
	icon_rect.name = "WeaponIcon"
	icon_rect.custom_minimum_size = Vector2(44.0, 36.0)
	icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon_rect.visible = false
	icon_center.add_child(icon_rect)

	var fallback_badge: Label = Label.new()
	fallback_badge.name = "FallbackBadge"
	fallback_badge.text = "—"
	fallback_badge.custom_minimum_size = Vector2(82.0, 0.0)
	fallback_badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	fallback_badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	fallback_badge.clip_text = true
	fallback_badge.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	fallback_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fallback_badge.add_theme_font_size_override("font_size", 13)
	icon_center.add_child(fallback_badge)

	var name_label: Label = Label.new()
	name_label.name = "WeaponNameLabel"
	name_label.text = "—"
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_label.clip_text = true
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_label.add_theme_font_size_override("font_size", 11)
	vbox.add_child(name_label)

	var ammo_bar: ProgressBar = ProgressBar.new()
	ammo_bar.name = "AmmoBar"
	ammo_bar.custom_minimum_size = Vector2(0.0, 6.0)
	ammo_bar.min_value = 0.0
	ammo_bar.max_value = 1.0
	ammo_bar.value = 0.0
	ammo_bar.show_percentage = false
	ammo_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var bg_style: StyleBoxFlat = StyleBoxFlat.new()
	bg_style.bg_color = COLOR_AMMO_BG
	bg_style.set_corner_radius_all(2)
	ammo_bar.add_theme_stylebox_override("background", bg_style)

	var fill_style: StyleBoxFlat = StyleBoxFlat.new()
	fill_style.bg_color = COLOR_AMMO_READY
	fill_style.set_corner_radius_all(2)
	ammo_bar.add_theme_stylebox_override("fill", fill_style)
	_ammo_fill_styles.append(fill_style)
	vbox.add_child(ammo_bar)

	return tile


## Updates visual appearance, icon/badge, ammo bar, and highlight state of tile [param index].
func _update_tile(index: int, entry: Dictionary) -> void:
	if index < 0 or index >= _slot_tiles.size():
		return
	var tile: PanelContainer = _slot_tiles[index]
	var style: StyleBoxFlat = _tile_styles[index]
	var hc_style: StyleBoxFlat = _hc_tile_styles[index]
	var fill_style: StyleBoxFlat = _ammo_fill_styles[index]
	if not is_instance_valid(tile):
		return

	var hc_active: bool = is_instance_valid(HighContrastManager) and HighContrastManager.is_active
	var occupied: bool = entry.get("occupied", false) == true
	var weapon_id: String = str(entry.get("weapon_id", ""))
	var is_active: bool = occupied and index == active_slot_index
	var is_pending: bool = occupied and index == pending_slot_index

	var status_label: Label = tile.get_node_or_null("TileVBox/HeaderRow/StatusLabel") as Label
	var icon_rect: TextureRect = (
		tile.get_node_or_null("TileVBox/IconContainer/WeaponIcon") as TextureRect
	)
	var fallback_badge: Label = (
		tile.get_node_or_null("TileVBox/IconContainer/FallbackBadge") as Label
	)
	var name_label: Label = tile.get_node_or_null("TileVBox/WeaponNameLabel") as Label
	var ammo_bar: ProgressBar = tile.get_node_or_null("TileVBox/AmmoBar") as ProgressBar

	var default_modulate: Color = Color(0.75, 0.75, 0.80, 0.42)
	if is_pending:
		style.bg_color = COLOR_BG_PENDING
		style.border_color = COLOR_BORDER_PENDING
		style.set_border_width_all(3)
		default_modulate = Color(1.0, 1.0, 1.0, 1.0)
	elif is_active:
		style.bg_color = COLOR_BG_ACTIVE
		style.border_color = COLOR_BORDER_ACTIVE
		style.set_border_width_all(3)
		default_modulate = Color(1.0, 1.0, 1.0, 1.0)
	elif occupied:
		style.bg_color = COLOR_BG_OCCUPIED
		style.border_color = COLOR_BORDER_OCCUPIED
		style.set_border_width_all(1)
		default_modulate = Color(0.92, 0.92, 0.95, 0.90)
	else:
		style.bg_color = COLOR_BG_EMPTY
		style.border_color = COLOR_BORDER_EMPTY
		style.set_border_width_all(1)

	if hc_active:
		hc_style.bg_color = HighContrastManager.get_semantic_color(
			HighContrastManager.SemanticRole.BACKGROUND
		)
		if is_pending:
			hc_style.border_color = HighContrastManager.get_semantic_color(
				HighContrastManager.SemanticRole.INFO
			)
			hc_style.set_border_width_all(3)
		elif is_active:
			hc_style.border_color = HighContrastManager.get_semantic_color(
				HighContrastManager.SemanticRole.ACCENT
			)
			hc_style.set_border_width_all(3)
		elif occupied:
			hc_style.border_color = HighContrastManager.get_semantic_color(
				HighContrastManager.SemanticRole.BORDER
			)
			hc_style.set_border_width_all(2)
		else:
			hc_style.border_color = HighContrastManager.get_semantic_color(
				HighContrastManager.SemanticRole.MUTED
			)
			hc_style.set_border_width_all(1)
		tile.add_theme_stylebox_override(&"panel", hc_style)
	elif tile.get_theme_stylebox(&"panel") != style:
		tile.add_theme_stylebox_override(&"panel", style)

	tile.modulate = (
		HighContrastManager.resolve_modulate(default_modulate)
		if is_instance_valid(HighContrastManager)
		else default_modulate
	)

	if is_instance_valid(status_label):
		if is_pending:
			status_label.text = tr("EQUIP")
			if is_instance_valid(HighContrastManager):
				HighContrastManager.apply_text_color_override(
					status_label, COLOR_BORDER_PENDING, HighContrastManager.SemanticRole.INFO
				)
			else:
				status_label.add_theme_color_override("font_color", COLOR_BORDER_PENDING)
		elif is_active:
			status_label.text = "●"
			if is_instance_valid(HighContrastManager):
				HighContrastManager.apply_text_color_override(
					status_label, COLOR_BORDER_ACTIVE, HighContrastManager.SemanticRole.ACCENT
				)
			else:
				status_label.add_theme_color_override("font_color", COLOR_BORDER_ACTIVE)
		else:
			status_label.text = ""
			if is_instance_valid(HighContrastManager):
				HighContrastManager.clear_or_preserve_text_color(status_label, &"font_color")
			else:
				status_label.remove_theme_color_override("font_color")

	var display_name: String = "—"
	if occupied:
		if WEAPON_DISPLAY_NAMES.has(weapon_id):
			display_name = tr(WEAPON_DISPLAY_NAMES[weapon_id])
		else:
			display_name = format_weapon_display_name(weapon_id)
	if is_instance_valid(name_label):
		name_label.text = display_name

	if occupied:
		var icon_tex: Texture2D = _resolve_weapon_icon(weapon_id)
		if is_instance_valid(icon_tex):
			if is_instance_valid(icon_rect):
				icon_rect.texture = icon_tex
				icon_rect.visible = true
			if is_instance_valid(fallback_badge):
				fallback_badge.visible = false
		else:
			if is_instance_valid(icon_rect):
				icon_rect.texture = null
				icon_rect.visible = false
			if is_instance_valid(fallback_badge):
				fallback_badge.text = display_name
				fallback_badge.visible = true
	else:
		if is_instance_valid(icon_rect):
			icon_rect.texture = null
			icon_rect.visible = false
		if is_instance_valid(fallback_badge):
			fallback_badge.text = "—"
			fallback_badge.visible = true

	if is_instance_valid(ammo_bar):
		if not occupied:
			ammo_bar.value = 0.0
			fill_style.bg_color = COLOR_AMMO_BG
		else:
			var uses_ammo: bool = entry.get("uses_ammo", false) == true
			if not uses_ammo:
				ammo_bar.value = 1.0
				fill_style.bg_color = COLOR_AMMO_MELEE
			else:
				var cur_ammo: int = int(entry.get("current_ammo", 0))
				var res_ammo: int = int(entry.get("reserve_ammo", 0))
				var cap: int = int(entry.get("capacity", 0))
				var ratio: float = 0.0
				if cap > 0 and cur_ammo > 0:
					ratio = clampf(float(cur_ammo) / float(cap), 0.0, 1.0)
				elif cur_ammo > 0:
					ratio = 1.0
				elif res_ammo > 0:
					ratio = 0.2
				else:
					ratio = 0.0
				ammo_bar.value = ratio
				if cur_ammo <= 0 and res_ammo <= 0:
					fill_style.bg_color = COLOR_AMMO_EMPTY
				elif ratio < 0.35:
					fill_style.bg_color = COLOR_AMMO_LOW
				else:
					fill_style.bg_color = COLOR_AMMO_READY


## Resolves a custom UI texture for [param weapon_id], returning null if none is registered.
func _resolve_weapon_icon(weapon_id: String) -> Texture2D:
	if not WEAPON_ICON_PATHS.has(weapon_id):
		return null
	var tex_path: String = WEAPON_ICON_PATHS[weapon_id]
	return AssetResolver.get_texture(
		tex_path, &"ui_weapon_slots", Color(0.85, 0.85, 0.85, 1.0), Vector2i(32, 32)
	)


## Finds the dictionary for 0-based [param slot_index] in [param snapshot].
func _find_slot_entry(snapshot: Array[Dictionary], slot_index: int) -> Dictionary:
	for entry: Dictionary in snapshot:
		if int(entry.get("index", -1)) == slot_index:
			return entry
	return {
		"index": slot_index,
		"slot_number": slot_index + 1,
		"occupied": false,
		"weapon_id": "",
		"current_ammo": 0,
		"reserve_ammo": 0,
		"capacity": 0,
		"uses_ammo": false,
	}


## Reveals the slot strip (skipping drop/fade tweens when [member reduce_motion] is enabled).
func _show_strip() -> void:
	if not is_inside_tree() or not is_instance_valid(_slots_container):
		return
	Utilities.safe_kill_tween(_strip_tween)
	_strip_tween = null
	_is_shown = true

	if reduce_motion:
		_slots_container.position.y = SHOWN_Y
		_slots_container.modulate.a = 1.0
	else:
		_strip_tween = Utilities.reset_tween(self, _strip_tween)
		if _strip_tween != null:
			_strip_tween.set_parallel(true)
			(
				_strip_tween
				. tween_property(_slots_container, "position:y", SHOWN_Y, 0.22)
				. set_trans(Tween.TRANS_QUAD)
				. set_ease(Tween.EASE_OUT)
			)
			_strip_tween.tween_property(_slots_container, "modulate:a", 1.0, 0.18)

	if is_instance_valid(_dismiss_timer):
		_dismiss_timer.start(DISPLAY_DURATION)


## Retracts the slot strip off-screen (snapping immediately when [member reduce_motion] is true).
func _hide_strip() -> void:
	if not is_inside_tree() or not is_instance_valid(_slots_container):
		return
	Utilities.safe_kill_tween(_strip_tween)
	_strip_tween = null
	_is_shown = false

	if reduce_motion:
		_slots_container.position.y = HIDDEN_Y
		_slots_container.modulate.a = 0.0
		return

	_strip_tween = Utilities.reset_tween(self, _strip_tween)
	if _strip_tween != null:
		_strip_tween.set_parallel(true)
		(
			_strip_tween
			. tween_property(_slots_container, "position:y", HIDDEN_Y, 0.28)
			. set_trans(Tween.TRANS_QUAD)
			. set_ease(Tween.EASE_IN)
		)
		_strip_tween.tween_property(_slots_container, "modulate:a", 0.0, 0.22)


## Connects [Events], [GlobalSettings], and [InputHelper] listeners.
func _connect_signals() -> void:
	if is_instance_valid(Events):
		if not Events.weapon_slots_updated.is_connected(_on_weapon_slots_updated):
			Events.weapon_slots_updated.connect(_on_weapon_slots_updated)
		if not Events.weapon_slot_preview_changed.is_connected(_on_weapon_slot_preview_changed):
			Events.weapon_slot_preview_changed.connect(_on_weapon_slot_preview_changed)
		if not Events.reduce_motion_toggled.is_connected(_on_reduce_motion_toggled):
			Events.reduce_motion_toggled.connect(_on_reduce_motion_toggled)
		if not Events.high_contrast_toggled.is_connected(_on_high_contrast_toggled):
			Events.high_contrast_toggled.connect(_on_high_contrast_toggled)
	if is_instance_valid(GlobalSettings):
		if not GlobalSettings.setting_changed.is_connected(_on_setting_changed):
			GlobalSettings.setting_changed.connect(_on_setting_changed)
	if is_instance_valid(InputHelper):
		if not InputHelper.active_device_changed.is_connected(_on_active_device_changed):
			InputHelper.active_device_changed.connect(_on_active_device_changed)
		if not InputHelper.controller_family_changed.is_connected(_on_controller_family_changed):
			InputHelper.controller_family_changed.connect(_on_controller_family_changed)


## Refreshes flanking cycle prompts and per-tile header prompts for the active input device.
func _refresh_input_prompts() -> void:
	var gamepad_active: bool = is_instance_valid(InputHelper) and InputHelper.is_gamepad_active()
	_update_cycle_prompt(_prev_prompt_panel, WEAPON_PREV_ACTION, gamepad_active)
	_update_cycle_prompt(_next_prompt_panel, WEAPON_NEXT_ACTION, gamepad_active)
	for i: int in range(SLOT_COUNT):
		_update_tile_prompt(i, gamepad_active)


## Updates a flanking cycle prompt panel for [param action] based on gamepad visibility.
func _update_cycle_prompt(panel: PanelContainer, action: StringName, gamepad_active: bool) -> void:
	if not is_instance_valid(panel):
		return
	var icon_rect: TextureRect = panel.get_node_or_null("PromptVBox/PromptIcon") as TextureRect
	var fallback_lbl: Label = panel.get_node_or_null("PromptVBox/PromptFallbackLabel") as Label
	if not gamepad_active or not is_instance_valid(InputHelper):
		panel.visible = false
		if is_instance_valid(icon_rect):
			icon_rect.texture = null
			icon_rect.visible = false
		if is_instance_valid(fallback_lbl):
			fallback_lbl.text = ""
			fallback_lbl.visible = false
		return

	var gamepad_ev: InputEvent = _find_action_event_for_device(action, true)
	if gamepad_ev == null:
		panel.visible = false
		if is_instance_valid(icon_rect):
			icon_rect.texture = null
			icon_rect.visible = false
		if is_instance_valid(fallback_lbl):
			fallback_lbl.text = ""
			fallback_lbl.visible = false
		return

	var formatted_label: String = InputHelper.format_event_label(gamepad_ev)
	var icon_tex: Texture2D = InputHelper.get_action_icon(action)
	panel.visible = true
	if is_instance_valid(icon_tex):
		if is_instance_valid(icon_rect):
			icon_rect.texture = icon_tex
			icon_rect.visible = true
		if is_instance_valid(fallback_lbl):
			fallback_lbl.text = formatted_label
			fallback_lbl.visible = false
	else:
		if is_instance_valid(icon_rect):
			icon_rect.texture = null
			icon_rect.visible = false
		if is_instance_valid(fallback_lbl):
			fallback_lbl.text = formatted_label
			fallback_lbl.visible = true


## Updates a single slot tile header with keyboard key, custom gamepad glyph, or slot index.
func _update_tile_prompt(slot_index: int, gamepad_active: bool) -> void:
	if slot_index < 0 or slot_index >= _slot_tiles.size():
		return
	var tile: PanelContainer = _slot_tiles[slot_index]
	if not is_instance_valid(tile):
		return
	var num_lbl: Label = tile.get_node_or_null("TileVBox/HeaderRow/SlotNumberLabel") as Label
	var prompt_icon: TextureRect = (
		tile.get_node_or_null("TileVBox/HeaderRow/SlotPromptIcon") as TextureRect
	)
	var slot_fallback: String = str(slot_index + 1)
	var action: StringName = SLOT_ACTIONS[slot_index]

	if gamepad_active and is_instance_valid(InputHelper):
		var gamepad_ev: InputEvent = _find_action_event_for_device(action, true)
		if gamepad_ev != null:
			var gp_label: String = InputHelper.format_event_label(gamepad_ev)
			var gp_icon: Texture2D = InputHelper.get_action_icon(action)
			if is_instance_valid(gp_icon):
				if is_instance_valid(prompt_icon):
					prompt_icon.texture = gp_icon
					prompt_icon.visible = true
				if is_instance_valid(num_lbl):
					num_lbl.text = gp_label
					num_lbl.visible = false
				return
			if is_instance_valid(prompt_icon):
				prompt_icon.texture = null
				prompt_icon.visible = false
			if is_instance_valid(num_lbl):
				num_lbl.text = gp_label
				num_lbl.visible = true
			return

		if is_instance_valid(prompt_icon):
			prompt_icon.texture = null
			prompt_icon.visible = false
		if is_instance_valid(num_lbl):
			num_lbl.text = slot_fallback
			num_lbl.visible = true
		return

	if is_instance_valid(prompt_icon):
		prompt_icon.texture = null
		prompt_icon.visible = false
	if is_instance_valid(num_lbl):
		var kb_ev: InputEvent = _find_action_event_for_device(action, false)
		if kb_ev != null and is_instance_valid(InputHelper):
			var kb_label: String = InputHelper.format_event_label(kb_ev)
			num_lbl.text = kb_label if not kb_label.is_empty() else slot_fallback
		else:
			num_lbl.text = slot_fallback
		num_lbl.visible = true


## Returns the first [InputEvent] bound to [param action] matching gamepad or keyboard/mouse mode.
func _find_action_event_for_device(action: StringName, want_gamepad: bool) -> InputEvent:
	if not InputMap.has_action(action):
		return null
	for ev: InputEvent in InputMap.action_get_events(action):
		var is_gp: bool = ev is InputEventJoypadButton or ev is InputEventJoypadMotion
		if want_gamepad and is_gp:
			return ev
		if not want_gamepad and (ev is InputEventKey or ev is InputEventMouseButton):
			return ev
	return null


## Pulls the current slot snapshot from an already-initialized [WeaponInventoryComponent].
func _sync_from_existing_inventory() -> void:
	var tree: SceneTree = get_tree()
	if not is_instance_valid(tree):
		return
	var inv: Node = tree.get_first_node_in_group(&"weapon_inventory")
	if is_instance_valid(inv) and inv.has_method(&"get_slots_snapshot"):
		var raw_snap: Variant = inv.call(&"get_slots_snapshot")
		if raw_snap is Array:
			var snap: Array[Dictionary] = []
			for item: Variant in raw_snap:
				if item is Dictionary:
					snap.append(item as Dictionary)
			var act_val: Variant = inv.get(&"current_slot_index")
			var pend_val: Variant = inv.get(&"pending_slot_index")
			var act_idx: int = act_val if act_val is int else -1
			var pend_idx: int = pend_val if pend_val is int else -1
			apply_snapshot(snap, act_idx, pend_idx, false)


## Loads [member reduce_motion] from [GlobalSettings].
func _load_reduce_motion_setting() -> void:
	if is_instance_valid(GlobalSettings):
		reduce_motion = GlobalSettings.get_setting_bool(
			SettingsSchema.SECTION_ACCESSIBILITY,
			SettingsSchema.KEY_REDUCE_MOTION,
			SettingsSchema.DEFAULT_REDUCE_MOTION
		)


## Handles structured slot updates from [WeaponInventoryComponent].
func _on_weapon_slots_updated(
	snapshot: Array[Dictionary], active_idx: int, pending_idx: int, show_hud: bool
) -> void:
	apply_snapshot(snapshot, active_idx, pending_idx, show_hud)


## Handles preview slot changes (including cancel -> hide or refresh).
func _on_weapon_slot_preview_changed(p_pending_idx: int, _weapon_id: String) -> void:
	pending_slot_index = p_pending_idx
	if not _slots_snapshot.is_empty():
		for i: int in range(SLOT_COUNT):
			_update_tile(i, _find_slot_entry(_slots_snapshot, i))
	if pending_slot_index != -1:
		_show_strip()


## Handles auto-dismiss timeout when no pending preview is active.
func _on_dismiss_timeout() -> void:
	if pending_slot_index == -1:
		_hide_strip()
	elif is_instance_valid(_dismiss_timer):
		_dismiss_timer.start(DISPLAY_DURATION)


## Updates [member reduce_motion] when toggled via [Events].
func _on_reduce_motion_toggled(is_active: bool) -> void:
	reduce_motion = is_active


## Refreshes all slot tile borders, opacity, and status colors when high contrast toggles.
func _on_high_contrast_toggled(_is_active: bool) -> void:
	_refresh_tiles_from_snapshot()


## Mirrors [member reduce_motion] and control binding updates from [GlobalSettings].
func _on_setting_changed(section: String, key: String, value: Variant) -> void:
	if (
		section == SettingsSchema.SECTION_ACCESSIBILITY
		and key == SettingsSchema.KEY_REDUCE_MOTION
		and value is bool
	):
		reduce_motion = value as bool
	elif section == SettingsSchema.SECTION_CONTROLS:
		_refresh_input_prompts()


## Refreshes weapon strip prompts when the active input device switches.
func _on_active_device_changed(_device_type: InputHelper.InputDeviceType, _joypad_id: int) -> void:
	_refresh_input_prompts()


## Refreshes weapon strip prompts when the connected controller family changes.
func _on_controller_family_changed(_family: String) -> void:
	_refresh_input_prompts()
