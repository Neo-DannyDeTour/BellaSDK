## Source-style top-center 5-slot weapon selector strip with ammo bars and preview highlights.
class_name WeaponSlotHUD
extends Control

## Total number of fixed weapon slots displayed in ascending order (1 to 5).
const SLOT_COUNT: int = 5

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

## Cached styleboxes per tile for state highlighting without runtime allocations.
var _tile_styles: Array[StyleBoxFlat] = []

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
	_connect_signals()
	_sync_from_existing_inventory()


## Disconnects signals and cleans up tweens and timers on tree exit.
func _exit_tree() -> void:
	if is_instance_valid(Events):
		if Events.weapon_slots_updated.is_connected(_on_weapon_slots_updated):
			Events.weapon_slots_updated.disconnect(_on_weapon_slots_updated)
		if Events.weapon_slot_preview_changed.is_connected(_on_weapon_slot_preview_changed):
			Events.weapon_slot_preview_changed.disconnect(_on_weapon_slot_preview_changed)
		if Events.reduce_motion_toggled.is_connected(_on_reduce_motion_toggled):
			Events.reduce_motion_toggled.disconnect(_on_reduce_motion_toggled)
	if is_instance_valid(GlobalSettings) and GlobalSettings.has_signal(&"setting_changed"):
		if GlobalSettings.setting_changed.is_connected(_on_setting_changed):
			GlobalSettings.setting_changed.disconnect(_on_setting_changed)
	Utilities.safe_kill_tween(_strip_tween)
	if is_instance_valid(_dismiss_timer):
		_dismiss_timer.stop()


## Refreshes visible slot tiles from [member _slots_snapshot] when the locale changes.
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		_refresh_tiles_from_snapshot()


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
	_ammo_fill_styles.clear()

	for i: int in range(SLOT_COUNT):
		var tile: PanelContainer = _create_slot_tile(i)
		_slots_container.add_child(tile)
		_slot_tiles.append(tile)

	_dismiss_timer = Timer.new()
	_dismiss_timer.name = "DismissTimer"
	_dismiss_timer.one_shot = true
	_dismiss_timer.timeout.connect(_on_dismiss_timeout)
	add_child(_dismiss_timer)


## Builds a single numbered weapon slot tile with icon, fallback badge, label, and ammo bar.
func _create_slot_tile(slot_index: int) -> PanelContainer:
	var tile: PanelContainer = PanelContainer.new()
	tile.name = "SlotTile_%d" % (slot_index + 1)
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

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.name = "TileVBox"
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_theme_constant_override("separation", 2)
	tile.add_child(vbox)

	var header_row: HBoxContainer = HBoxContainer.new()
	header_row.name = "HeaderRow"
	header_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(header_row)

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
	var fill_style: StyleBoxFlat = _ammo_fill_styles[index]
	if not is_instance_valid(tile):
		return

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

	if is_pending:
		style.bg_color = COLOR_BG_PENDING
		style.border_color = COLOR_BORDER_PENDING
		style.set_border_width_all(3)
		tile.modulate = Color(1.0, 1.0, 1.0, 1.0)
	elif is_active:
		style.bg_color = COLOR_BG_ACTIVE
		style.border_color = COLOR_BORDER_ACTIVE
		style.set_border_width_all(3)
		tile.modulate = Color(1.0, 1.0, 1.0, 1.0)
	elif occupied:
		style.bg_color = COLOR_BG_OCCUPIED
		style.border_color = COLOR_BORDER_OCCUPIED
		style.set_border_width_all(1)
		tile.modulate = Color(0.92, 0.92, 0.95, 0.90)
	else:
		style.bg_color = COLOR_BG_EMPTY
		style.border_color = COLOR_BORDER_EMPTY
		style.set_border_width_all(1)
		tile.modulate = Color(0.75, 0.75, 0.80, 0.42)

	if is_instance_valid(status_label):
		if is_pending:
			status_label.text = tr("EQUIP")
			status_label.add_theme_color_override("font_color", COLOR_BORDER_PENDING)
		elif is_active:
			status_label.text = "●"
			status_label.add_theme_color_override("font_color", COLOR_BORDER_ACTIVE)
		else:
			status_label.text = ""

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


## Connects [Events] and [GlobalSettings] listeners.
func _connect_signals() -> void:
	if is_instance_valid(Events):
		if not Events.weapon_slots_updated.is_connected(_on_weapon_slots_updated):
			Events.weapon_slots_updated.connect(_on_weapon_slots_updated)
		if not Events.weapon_slot_preview_changed.is_connected(_on_weapon_slot_preview_changed):
			Events.weapon_slot_preview_changed.connect(_on_weapon_slot_preview_changed)
		if not Events.reduce_motion_toggled.is_connected(_on_reduce_motion_toggled):
			Events.reduce_motion_toggled.connect(_on_reduce_motion_toggled)
	if is_instance_valid(GlobalSettings) and GlobalSettings.has_signal(&"setting_changed"):
		if not GlobalSettings.setting_changed.is_connected(_on_setting_changed):
			GlobalSettings.setting_changed.connect(_on_setting_changed)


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


## Mirrors [member reduce_motion] updates from [GlobalSettings].
func _on_setting_changed(section: String, key: String, value: Variant) -> void:
	if (
		section == SettingsSchema.SECTION_ACCESSIBILITY
		and key == SettingsSchema.KEY_REDUCE_MOTION
		and value is bool
	):
		reduce_motion = value as bool
