## Dedicated right-side HUD pickup history feed modeled on Half-Life 2 CHudHistoryResource.
class_name PickupHistoryHUD
extends Control

## Maximum number of simultaneous pickup rows displayed before evicting the oldest entry.
const MAX_VISIBLE_ROWS: int = 5

## Default duration in seconds each pickup row stays visible before fading out.
const DEFAULT_DISPLAY_DURATION: float = 4.0

## Default slide-in animation duration in seconds when motion is enabled.
const DEFAULT_SLIDE_IN_DURATION: float = 0.18

## Default fade-out animation duration in seconds when motion is enabled.
const DEFAULT_FADE_OUT_DURATION: float = 0.35

## Horizontal slide-in offset in pixels for new rows.
const SLIDE_OFFSET_X: float = 42.0

## Minimum dimensions for each pickup row slot in pixels.
const ROW_MIN_SIZE: Vector2 = Vector2(268.0, 40.0)

## Category identifier for ammunition pickups.
const CATEGORY_AMMO: StringName = &"ammo"

## Category identifier for healing pickups.
const CATEGORY_HEALTH: StringName = &"health"

## Category identifier for maximum health upgrades.
const CATEGORY_MAX_HEALTH: StringName = &"max_health"

## Category identifier for keycard clearance pickups.
const CATEGORY_KEYCARD: StringName = &"keycard"

## Category identifier for weapon pickups.
const CATEGORY_WEAPON: StringName = &"weapon"

## Category identifier for generic inventory item grants.
const CATEGORY_ITEM: StringName = &"item"

## Optional ammo box icon paths keyed by canonical ammo type.
const AMMO_ICON_PATHS: Dictionary[String, String] = {
	"revolver": "res://assets/weapons_ui_icons/revolver_ammobox.jpeg",
	"shotgun": "res://assets/weapons_ui_icons/shotgun_ammobox.jpeg",
}

## Optional keycard icon paths keyed by clearance card ID.
const KEYCARD_ICON_PATHS: Dictionary[String, String] = {
	"R": "res://assets/images/icon_keycard_r.png",
	"L": "res://assets/images/icon_keycard_l.png",
	"G": "res://assets/images/icon_keycard_g.png",
}

## Row background and category accent colors matching [WeaponSlotHUD] styling.
const COLOR_BG: Color = Color(0.07, 0.08, 0.11, 0.86)
const COLOR_ACCENT_AMMO: Color = Color(1.0, 0.76, 0.24, 1.0)
const COLOR_ACCENT_HEALTH: Color = Color(0.36, 0.88, 0.48, 1.0)
const COLOR_ACCENT_MAX_HEALTH: Color = Color(1.0, 0.42, 0.48, 1.0)
const COLOR_ACCENT_KEYCARD: Color = Color(0.34, 0.84, 1.0, 1.0)
const COLOR_ACCENT_WEAPON: Color = Color(0.95, 0.82, 0.45, 1.0)
const COLOR_ACCENT_ITEM: Color = Color(0.76, 0.82, 0.90, 1.0)
const COLOR_TEXT_PRIMARY: Color = Color(0.95, 0.96, 0.98, 1.0)

## Duration in seconds a row remains visible before auto-fading out.
@export var display_duration: float = DEFAULT_DISPLAY_DURATION

## Duration in seconds for the fade-out tween when motion is enabled.
@export var fade_duration: float = DEFAULT_FADE_OUT_DURATION

## Duration in seconds for the slide-in tween when motion is enabled.
@export var slide_in_duration: float = DEFAULT_SLIDE_IN_DURATION

## Maximum number of rows visible in the stack at once.
@export var max_visible_rows: int = MAX_VISIBLE_ROWS

## Accessibility flag replacing slide and fade tweens with instant show and hide.
var reduce_motion: bool = false

## Vertical stack container aligning active pickup rows above [AmmoHUD].
var _feed_container: VBoxContainer = null

## Ordered list of active row entry dictionaries (oldest at index 0, newest at back).
var _entries: Array[Dictionary] = []


## Builds the non-blocking feed container, loads settings, and connects [Events] signals.
func _ready() -> void:
	set_process(false)
	set_physics_process(false)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	_load_reduce_motion_setting()
	_build_ui_hierarchy()
	_connect_signals()


## Disconnects global signals, kills active row tweens, and stops timers on tree exit.
func _exit_tree() -> void:
	if is_instance_valid(Events):
		if Events.ammo_collected.is_connected(_on_ammo_collected):
			Events.ammo_collected.disconnect(_on_ammo_collected)
		if Events.inventory_item_given.is_connected(_on_inventory_item_given):
			Events.inventory_item_given.disconnect(_on_inventory_item_given)
		if Events.player_healed.is_connected(_on_player_healed):
			Events.player_healed.disconnect(_on_player_healed)
		if Events.player_max_health_increased.is_connected(_on_player_max_health_increased):
			Events.player_max_health_increased.disconnect(_on_player_max_health_increased)
		if Events.keycard_collected.is_connected(_on_keycard_collected):
			Events.keycard_collected.disconnect(_on_keycard_collected)
		if Events.weapon_tag_displayed.is_connected(_on_weapon_tag_displayed):
			Events.weapon_tag_displayed.disconnect(_on_weapon_tag_displayed)
		if Events.reduce_motion_toggled.is_connected(_on_reduce_motion_toggled):
			Events.reduce_motion_toggled.disconnect(_on_reduce_motion_toggled)
	if is_instance_valid(GlobalSettings):
		if GlobalSettings.setting_changed.is_connected(_on_setting_changed):
			GlobalSettings.setting_changed.disconnect(_on_setting_changed)

	for entry: Dictionary in _entries:
		var tween_val: Variant = entry.get("tween", null)
		if tween_val is Tween:
			Utilities.safe_kill_tween(tween_val as Tween)
		var timer_val: Variant = entry.get("timer", null)
		if timer_val is Timer and is_instance_valid(timer_val):
			(timer_val as Timer).stop()
	_entries.clear()


## Refreshes localized display labels on active rows when the locale changes.
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		for entry: Dictionary in _entries:
			var category: StringName = entry.get("category", CATEGORY_ITEM) as StringName
			var item_id: String = str(entry.get("item_id", ""))
			var name_label: Label = entry.get("name_label", null) as Label
			if is_instance_valid(name_label):
				name_label.text = _resolve_display_name(category, item_id)


## Returns the number of currently active rows in the pickup feed.
func get_visible_row_count() -> int:
	return _entries.size()


## Returns the ordered coalescing keys of currently active rows (oldest to newest).
func get_active_keys() -> Array[String]:
	var keys: Array[String] = []
	for entry: Dictionary in _entries:
		keys.append(str(entry.get("key", "")))
	return keys


## Returns the active entry dictionary matching [param entry_key], or an empty dictionary.
func get_entry_by_key(entry_key: String) -> Dictionary:
	for entry: Dictionary in _entries:
		if str(entry.get("key", "")) == entry_key:
			return entry
	return {}


## Immediately clears and frees all active pickup rows and kills any running tweens.
func clear_feed() -> void:
	for entry: Dictionary in _entries:
		_dispose_entry_nodes(entry)
	_entries.clear()


## Builds the vertical feed container anchored to fill this control.
func _build_ui_hierarchy() -> void:
	_feed_container = VBoxContainer.new()
	_feed_container.name = "FeedContainer"
	_feed_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_feed_container.alignment = BoxContainer.ALIGNMENT_END
	_feed_container.add_theme_constant_override("separation", 6)
	_feed_container.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_feed_container)


## Connects [Events] and [GlobalSettings] listeners.
func _connect_signals() -> void:
	if is_instance_valid(Events):
		if not Events.ammo_collected.is_connected(_on_ammo_collected):
			Events.ammo_collected.connect(_on_ammo_collected)
		if not Events.inventory_item_given.is_connected(_on_inventory_item_given):
			Events.inventory_item_given.connect(_on_inventory_item_given)
		if not Events.player_healed.is_connected(_on_player_healed):
			Events.player_healed.connect(_on_player_healed)
		if not Events.player_max_health_increased.is_connected(_on_player_max_health_increased):
			Events.player_max_health_increased.connect(_on_player_max_health_increased)
		if not Events.keycard_collected.is_connected(_on_keycard_collected):
			Events.keycard_collected.connect(_on_keycard_collected)
		if not Events.weapon_tag_displayed.is_connected(_on_weapon_tag_displayed):
			Events.weapon_tag_displayed.connect(_on_weapon_tag_displayed)
		if not Events.reduce_motion_toggled.is_connected(_on_reduce_motion_toggled):
			Events.reduce_motion_toggled.connect(_on_reduce_motion_toggled)
	if is_instance_valid(GlobalSettings):
		if not GlobalSettings.setting_changed.is_connected(_on_setting_changed):
			GlobalSettings.setting_changed.connect(_on_setting_changed)


## Loads initial [member reduce_motion] preference from [GlobalSettings].
func _load_reduce_motion_setting() -> void:
	if is_instance_valid(GlobalSettings):
		reduce_motion = GlobalSettings.get_setting_bool(
			SettingsSchema.SECTION_ACCESSIBILITY,
			SettingsSchema.KEY_REDUCE_MOTION,
			SettingsSchema.DEFAULT_REDUCE_MOTION
		)


## Handles [signal Events.ammo_collected] by pushing or coalescing an ammo feed row.
func _on_ammo_collected(ammo_type: StringName, amount: int) -> void:
	var ammo_id: String = String(ammo_type).strip_edges()
	if ammo_id.is_empty() or amount <= 0:
		return
	_push_pickup(CATEGORY_AMMO, ammo_id, amount, true)


## Handles [signal Events.inventory_item_given] by pushing or coalescing an item feed row.
func _on_inventory_item_given(item_name: String, amount: int) -> void:
	var clean_name: String = item_name.strip_edges()
	if clean_name.is_empty() or amount <= 0:
		return
	_push_pickup(CATEGORY_ITEM, clean_name, amount, true)


## Handles [signal Events.player_healed] by pushing or coalescing a health restoration row.
func _on_player_healed(amount: int) -> void:
	if amount <= 0:
		return
	_push_pickup(CATEGORY_HEALTH, "health", amount, true)


## Handles [signal Events.player_max_health_increased] for max-health upgrade pickups.
func _on_player_max_health_increased(amount: int) -> void:
	if amount <= 0:
		return
	_push_pickup(CATEGORY_MAX_HEALTH, "max_health", amount, true)


## Handles [signal Events.keycard_collected] by pushing a clearance keycard row.
func _on_keycard_collected(card_id: String) -> void:
	var clean_id: String = card_id.strip_edges()
	if clean_id.is_empty():
		return
	_push_pickup(CATEGORY_KEYCARD, clean_id, 1, false)


## Handles [signal Events.weapon_tag_displayed] by pushing a weapon pickup row.
func _on_weapon_tag_displayed(weapon_id: String) -> void:
	var clean_id: String = weapon_id.strip_edges()
	if clean_id.is_empty():
		return
	_push_pickup(CATEGORY_WEAPON, clean_id, 1, false)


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


## Adds a new pickup row or coalesces into an existing active row for the same category and ID.
func _push_pickup(category: StringName, item_id: String, amount: int, show_amount: bool) -> void:
	if not is_instance_valid(_feed_container):
		return

	var key: String = "%s:%s" % [String(category), item_id]
	for entry: Dictionary in _entries:
		if str(entry.get("key", "")) == key:
			_coalesce_entry(entry, amount)
			return

	var cap: int = maxi(max_visible_rows, 1)
	while _entries.size() >= cap:
		_evict_oldest_entry()

	var new_entry: Dictionary = _create_entry(key, category, item_id, amount, show_amount)
	_entries.append(new_entry)
	_animate_entry_in(new_entry)
	_start_entry_timer(new_entry)


## Updates an active row with an additional pickup amount and refreshes its display timer.
func _coalesce_entry(entry: Dictionary, delta_amount: int) -> void:
	var tween_val: Variant = entry.get("tween", null)
	if tween_val is Tween:
		Utilities.safe_kill_tween(tween_val as Tween)
	entry["tween"] = null

	var show_amount: bool = entry.get("show_amount", false) == true
	if show_amount:
		var updated_amount: int = int(entry.get("amount", 0)) + delta_amount
		entry["amount"] = updated_amount
		var amount_label: Label = entry.get("amount_label", null) as Label
		if is_instance_valid(amount_label):
			amount_label.text = "+%d" % updated_amount
			amount_label.visible = true

	var slot: Control = entry.get("slot", null) as Control
	var panel: PanelContainer = entry.get("panel", null) as PanelContainer
	if is_instance_valid(slot):
		slot.modulate.a = 1.0
	if is_instance_valid(panel):
		panel.position.x = 0.0

	_start_entry_timer(entry)


## Creates the UI nodes and timer for a single pickup history row.
func _create_entry(
	key: String, category: StringName, item_id: String, amount: int, show_amount: bool
) -> Dictionary:
	var accent: Color = _resolve_accent_color(category)

	var slot: Control = Control.new()
	slot.name = "PickupRow_%s" % key.validate_node_name()
	slot.custom_minimum_size = ROW_MIN_SIZE
	slot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slot.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var panel: PanelContainer = PanelContainer.new()
	panel.name = "RowPanel"
	panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = COLOR_BG
	style.border_color = accent
	style.border_width_left = 4
	style.border_width_top = 1
	style.border_width_right = 1
	style.border_width_bottom = 1
	style.set_corner_radius_all(4)
	style.content_margin_left = 10.0
	style.content_margin_right = 12.0
	style.content_margin_top = 6.0
	style.content_margin_bottom = 6.0
	panel.add_theme_stylebox_override("panel", style)
	slot.add_child(panel)

	var hbox: HBoxContainer = HBoxContainer.new()
	hbox.name = "RowHBox"
	hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hbox.add_theme_constant_override("separation", 10)
	panel.add_child(hbox)

	var icon_box: CenterContainer = CenterContainer.new()
	icon_box.name = "IconContainer"
	icon_box.custom_minimum_size = Vector2(28.0, 28.0)
	icon_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hbox.add_child(icon_box)

	var icon_rect: TextureRect = TextureRect.new()
	icon_rect.name = "ItemIcon"
	icon_rect.custom_minimum_size = Vector2(26.0, 26.0)
	icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var fallback_badge: Label = Label.new()
	fallback_badge.name = "FallbackBadge"
	fallback_badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	fallback_badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	fallback_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fallback_badge.add_theme_font_size_override("font_size", 13)
	fallback_badge.add_theme_color_override("font_color", accent)

	var icon_tex: Texture2D = _resolve_icon_texture(category, item_id, accent)
	if is_instance_valid(icon_tex):
		icon_rect.texture = icon_tex
		icon_rect.visible = true
		fallback_badge.visible = false
	else:
		icon_rect.visible = false
		fallback_badge.text = _resolve_fallback_badge(category, item_id)
		fallback_badge.visible = true

	icon_box.add_child(icon_rect)
	icon_box.add_child(fallback_badge)

	var name_label: Label = Label.new()
	name_label.name = "ItemNameLabel"
	name_label.text = _resolve_display_name(category, item_id)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	name_label.clip_text = true
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_label.add_theme_font_size_override("font_size", 15)
	name_label.add_theme_color_override("font_color", COLOR_TEXT_PRIMARY)
	hbox.add_child(name_label)

	var amount_label: Label = Label.new()
	amount_label.name = "AmountLabel"
	amount_label.text = "+%d" % amount if show_amount else ""
	amount_label.visible = show_amount
	amount_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	amount_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	amount_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	amount_label.add_theme_font_size_override("font_size", 16)
	amount_label.add_theme_color_override("font_color", accent)
	hbox.add_child(amount_label)

	var timer: Timer = Timer.new()
	timer.name = "FadeTimer"
	timer.one_shot = true
	slot.add_child(timer)

	_feed_container.add_child(slot)

	var entry: Dictionary = {
		"key": key,
		"category": category,
		"item_id": item_id,
		"amount": amount,
		"show_amount": show_amount,
		"slot": slot,
		"panel": panel,
		"name_label": name_label,
		"amount_label": amount_label,
		"timer": timer,
		"tween": null,
	}
	timer.timeout.connect(_on_entry_timer_timeout.bind(key))
	return entry


## Animates a newly created row sliding in (or snaps immediately under [member reduce_motion]).
func _animate_entry_in(entry: Dictionary) -> void:
	var slot: Control = entry.get("slot", null) as Control
	var panel: PanelContainer = entry.get("panel", null) as PanelContainer
	if not is_instance_valid(slot) or not is_instance_valid(panel):
		return

	if reduce_motion or not is_inside_tree():
		slot.modulate.a = 1.0
		panel.position.x = 0.0
		entry["tween"] = null
		return

	slot.modulate.a = 0.0
	panel.position.x = SLIDE_OFFSET_X
	var tween: Tween = Utilities.reset_tween(self, entry.get("tween", null) as Tween)
	if tween == null:
		slot.modulate.a = 1.0
		panel.position.x = 0.0
		return
	tween.set_parallel(true)
	(
		tween
		. tween_property(panel, "position:x", 0.0, slide_in_duration)
		. set_trans(Tween.TRANS_QUAD)
		. set_ease(Tween.EASE_OUT)
	)
	tween.tween_property(slot, "modulate:a", 1.0, slide_in_duration)
	entry["tween"] = tween


## Starts or restarts the row's display timer before auto-fade begins.
func _start_entry_timer(entry: Dictionary) -> void:
	if not is_inside_tree():
		return
	var timer: Timer = entry.get("timer", null) as Timer
	if is_instance_valid(timer):
		timer.start(maxf(display_duration, 0.01))


## Begins fade-out (or removes immediately under [member reduce_motion]) when a row timer expires.
func _on_entry_timer_timeout(entry_key: String) -> void:
	var idx: int = _find_entry_index(entry_key)
	if idx == -1:
		return

	var entry: Dictionary = _entries[idx]
	var slot: Control = entry.get("slot", null) as Control
	if reduce_motion or not is_inside_tree() or not is_instance_valid(slot):
		_remove_entry_at(idx)
		return

	var tween: Tween = Utilities.reset_tween(self, entry.get("tween", null) as Tween)
	if tween == null:
		_remove_entry_at(idx)
		return
	entry["tween"] = tween
	tween.tween_property(slot, "modulate:a", 0.0, fade_duration)
	tween.finished.connect(_on_entry_fade_finished.bind(entry_key))


## Removes a row once its fade-out tween completes.
func _on_entry_fade_finished(entry_key: String) -> void:
	var idx: int = _find_entry_index(entry_key)
	if idx != -1:
		_remove_entry_at(idx)


## Evicts the oldest active row (index 0) to enforce [member max_visible_rows].
func _evict_oldest_entry() -> void:
	if _entries.is_empty():
		return
	_remove_entry_at(0)


## Removes and disposes the entry at [param index].
func _remove_entry_at(index: int) -> void:
	if index < 0 or index >= _entries.size():
		return
	var entry: Dictionary = _entries[index]
	_entries.remove_at(index)
	_dispose_entry_nodes(entry)


## Kills tweens, stops timers, and removes/frees UI nodes for [param entry].
func _dispose_entry_nodes(entry: Dictionary) -> void:
	var tween_val: Variant = entry.get("tween", null)
	if tween_val is Tween:
		Utilities.safe_kill_tween(tween_val as Tween)
	entry["tween"] = null

	var timer_val: Variant = entry.get("timer", null)
	if timer_val is Timer and is_instance_valid(timer_val):
		(timer_val as Timer).stop()

	var slot: Control = entry.get("slot", null) as Control
	if is_instance_valid(slot):
		slot.visible = false
		slot.queue_free()


## Finds the index of [param entry_key] in [member _entries], or -1 if absent.
func _find_entry_index(entry_key: String) -> int:
	for i: int in range(_entries.size()):
		if str(_entries[i].get("key", "")) == entry_key:
			return i
	return -1


## Resolves the accent border and count color for [param category].
func _resolve_accent_color(category: StringName) -> Color:
	match category:
		CATEGORY_AMMO:
			return COLOR_ACCENT_AMMO
		CATEGORY_HEALTH:
			return COLOR_ACCENT_HEALTH
		CATEGORY_MAX_HEALTH:
			return COLOR_ACCENT_MAX_HEALTH
		CATEGORY_KEYCARD:
			return COLOR_ACCENT_KEYCARD
		CATEGORY_WEAPON:
			return COLOR_ACCENT_WEAPON
		_:
			return COLOR_ACCENT_ITEM


## Resolves an optional icon [Texture2D] using shared [WeaponSlotHUD] mappings and [AssetResolver].
func _resolve_icon_texture(
	category: StringName, item_id: String, fallback_color: Color
) -> Texture2D:
	var tex_path: String = ""
	match category:
		CATEGORY_WEAPON:
			if WeaponSlotHUD.WEAPON_ICON_PATHS.has(item_id):
				tex_path = WeaponSlotHUD.WEAPON_ICON_PATHS[item_id]
		CATEGORY_AMMO:
			if AMMO_ICON_PATHS.has(item_id):
				tex_path = AMMO_ICON_PATHS[item_id]
			elif WeaponSlotHUD.WEAPON_ICON_PATHS.has(item_id):
				tex_path = WeaponSlotHUD.WEAPON_ICON_PATHS[item_id]
		CATEGORY_KEYCARD:
			if KEYCARD_ICON_PATHS.has(item_id):
				tex_path = KEYCARD_ICON_PATHS[item_id]

	if tex_path.is_empty():
		return null
	return AssetResolver.get_texture(
		tex_path, &"ui_pickup_history", fallback_color, Vector2i(26, 26)
	)


## Resolves a short fallback glyph or badge label when no custom icon texture is mapped.
func _resolve_fallback_badge(category: StringName, _item_id: String) -> String:
	match category:
		CATEGORY_HEALTH:
			return "+"
		CATEGORY_MAX_HEALTH:
			return "♥"
		CATEGORY_KEYCARD:
			return "KEY"
		CATEGORY_WEAPON:
			return "WPN"
		CATEGORY_AMMO:
			return "AMO"
		_:
			return "•"


## Resolves a human-readable localized display label for [param category] and [param item_id].
func _resolve_display_name(category: StringName, item_id: String) -> String:
	match category:
		CATEGORY_HEALTH:
			return tr("PICKUP_HP")
		CATEGORY_MAX_HEALTH:
			return tr("PICKUP_MAX_HP")
		CATEGORY_WEAPON:
			if WeaponSlotHUD.WEAPON_DISPLAY_NAMES.has(item_id):
				return tr(WeaponSlotHUD.WEAPON_DISPLAY_NAMES[item_id])
			return WeaponSlotHUD.format_weapon_display_name(item_id)
		CATEGORY_AMMO:
			var weapon_label: String = (
				tr(WeaponSlotHUD.WEAPON_DISPLAY_NAMES[item_id])
				if WeaponSlotHUD.WEAPON_DISPLAY_NAMES.has(item_id)
				else WeaponSlotHUD.format_weapon_display_name(item_id)
			)
			return "%s %s" % [weapon_label, tr("PICKUP_AMMO")]
		CATEGORY_KEYCARD:
			return _format_keycard_name(item_id)
		_:
			return item_id.replace("_", " ").capitalize()


## Formats a keycard clearance ID into a readable HUD label.
func _format_keycard_name(card_id: String) -> String:
	var lower_id: String = card_id.to_lower()
	if "card" in lower_id:
		return card_id.replace("_", " ")
	return "%s %s" % [tr("PICKUP_KEYCARD"), card_id]
