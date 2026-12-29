## Dedicated HUD component displaying current and reserve ammunition numbers.
class_name AmmoHUD
extends Control

## Magazine fill ratio threshold below which loaded ammo displays in low-ammo warning color.
const LOW_AMMO_RATIO_THRESHOLD: float = 0.35

## Toggle state indicating whether infinite reserve ammunition is active.
var is_infinite_ammo: bool = false

## Cached numeric reserve ammo count for restoring upon toggle off.
var _cached_reserve: int = 0

## Cached loaded magazine count for live high-contrast refreshes.
var _cached_current: int = 0

## Cached magazine capacity for live high-contrast refreshes.
var _cached_capacity: int = 0

## Tracks whether at least one ammo update has been received.
var _has_ammo_data: bool = false

## Tracks whether the currently equipped weapon consumes ammunition.
var _active_weapon_uses_ammo: bool = false

## Cached lookup mapping weapon identifiers to whether they consume ammunition.
var _weapon_uses_ammo_by_id: Dictionary[String, bool] = {}

## Label rendering currently loaded ammunition.
@onready var current_label: Label = (
	get_node_or_null("MarginContainer/HBoxContainer/CurrentAmmoLabel") as Label
)

## Label rendering reserve ammunition pool.
@onready var reserve_label: Label = (
	get_node_or_null("MarginContainer/HBoxContainer/ReserveAmmoLabel") as Label
)


## Connects global ammunition and inventory listeners on enter tree.
func _ready() -> void:
	print("AmmoHUD: Initializing ammunition display listeners.")
	hide()

	is_infinite_ammo = GlobalSettings.get_setting_bool("Accessibility", "infinite_ammo", false)

	Events.weapon_ammo_changed.connect(_on_weapon_ammo_changed)
	Events.active_weapon_changed.connect(_on_active_weapon_changed)
	Events.weapon_slots_updated.connect(_on_weapon_slots_updated)
	Events.infinite_ammo_toggled.connect(_on_infinite_ammo_toggled)
	Events.high_contrast_toggled.connect(_on_high_contrast_toggled)


## Cleans up event listeners on exit tree.
func _exit_tree() -> void:
	if not is_instance_valid(Events):
		return

	if Events.weapon_ammo_changed.is_connected(_on_weapon_ammo_changed):
		Events.weapon_ammo_changed.disconnect(_on_weapon_ammo_changed)

	if Events.active_weapon_changed.is_connected(_on_active_weapon_changed):
		Events.active_weapon_changed.disconnect(_on_active_weapon_changed)

	if Events.weapon_slots_updated.is_connected(_on_weapon_slots_updated):
		Events.weapon_slots_updated.disconnect(_on_weapon_slots_updated)

	if Events.infinite_ammo_toggled.is_connected(_on_infinite_ammo_toggled):
		Events.infinite_ammo_toggled.disconnect(_on_infinite_ammo_toggled)

	if Events.high_contrast_toggled.is_connected(_on_high_contrast_toggled):
		Events.high_contrast_toggled.disconnect(_on_high_contrast_toggled)


## Updates current and reserve ammo counter text and readiness colors.
## [param current] Loaded rounds.
## [param reserve] Spare rounds in inventory.
## [param capacity] Maximum capacity of weapon magazine.
func _on_weapon_ammo_changed(current: int, reserve: int, capacity: int) -> void:
	print("AmmoHUD: Updating counter display -> ", current, " / ", reserve)
	_active_weapon_uses_ammo = true
	_cached_current = current
	_cached_reserve = reserve
	_cached_capacity = capacity
	_has_ammo_data = true
	_refresh_current_label()
	_refresh_reserve_label()
	show()


## Responds to weapon slot changes without showing stale counters for melee weapons.
## [param weapon_id] String identifier of active weapon.
func _on_active_weapon_changed(weapon_id: String) -> void:
	print("AmmoHUD: Active weapon changed to -> ", weapon_id)
	if _weapon_uses_ammo_by_id.has(weapon_id):
		_active_weapon_uses_ammo = _weapon_uses_ammo_by_id[weapon_id]
	if _active_weapon_uses_ammo:
		show()
	else:
		hide()


## Synchronizes visibility against inventory slot snapshots, hiding HUD on melee weapons.
func _on_weapon_slots_updated(
	snapshot: Array[Dictionary], active_slot_index: int, _pending_slot_index: int, _show_hud: bool
) -> void:
	for entry: Dictionary in snapshot:
		var occupied: bool = entry.get("occupied", false) == true
		if not occupied:
			continue
		var weapon_id: String = str(entry.get("weapon_id", ""))
		if not weapon_id.is_empty():
			_weapon_uses_ammo_by_id[weapon_id] = entry.get("uses_ammo", false) == true

	if active_slot_index >= 0 and active_slot_index < snapshot.size():
		var active_entry: Dictionary = snapshot[active_slot_index]
		var is_occupied: bool = active_entry.get("occupied", false) == true
		_active_weapon_uses_ammo = is_occupied and active_entry.get("uses_ammo", false) == true
	else:
		_active_weapon_uses_ammo = false

	if not _active_weapon_uses_ammo:
		hide()


## Responds to infinite ammo toggle changes and refreshes reserve counter.
func _on_infinite_ammo_toggled(enabled: bool) -> void:
	print("AmmoHUD: Infinite ammo toggled -> ", enabled)
	is_infinite_ammo = enabled
	_refresh_reserve_label()


## Refreshes ammo label colors immediately when high contrast mode toggles.
func _on_high_contrast_toggled(_toggled_on: bool) -> void:
	if _has_ammo_data:
		_refresh_current_label()
		_refresh_reserve_label()


## Refreshes current magazine label text and high-contrast-aware readiness color.
func _refresh_current_label() -> void:
	if not is_instance_valid(current_label):
		return
	current_label.text = str(_cached_current)
	current_label.add_theme_color_override(
		"font_color", _resolve_current_ammo_color(_cached_current, _cached_capacity)
	)


## Computes the readiness tier color for the loaded magazine count.
func _resolve_current_ammo_color(current: int, capacity: int) -> Color:
	var default_color: Color = WeaponSlotHUD.COLOR_AMMO_READY
	var role: int = HighContrastManager.SemanticRole.SUCCESS
	if current <= 0:
		default_color = WeaponSlotHUD.COLOR_AMMO_EMPTY
		role = HighContrastManager.SemanticRole.ALERT
	elif capacity > 0:
		var ratio: float = clampf(float(current) / float(capacity), 0.0, 1.0)
		if ratio < LOW_AMMO_RATIO_THRESHOLD:
			default_color = WeaponSlotHUD.COLOR_AMMO_LOW
			role = HighContrastManager.SemanticRole.WARNING
	if is_instance_valid(HighContrastManager):
		return HighContrastManager.resolve_color(default_color, role)
	return default_color


## Refreshes reserve label text and tint while preserving high-contrast foreground color.
func _refresh_reserve_label() -> void:
	if not is_instance_valid(reserve_label):
		return
	reserve_label.text = "∞" if is_infinite_ammo else str(_cached_reserve)
	if is_infinite_ammo or _cached_reserve > 0:
		if is_instance_valid(HighContrastManager):
			HighContrastManager.clear_or_preserve_text_color(reserve_label, &"font_color")
		else:
			reserve_label.remove_theme_color_override("font_color")
	else:
		var empty_color: Color = (
			HighContrastManager.resolve_color(
				WeaponSlotHUD.COLOR_AMMO_EMPTY, HighContrastManager.SemanticRole.ALERT
			)
			if is_instance_valid(HighContrastManager)
			else WeaponSlotHUD.COLOR_AMMO_EMPTY
		)
		reserve_label.add_theme_color_override("font_color", empty_color)
