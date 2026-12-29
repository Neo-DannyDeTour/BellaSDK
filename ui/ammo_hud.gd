## Dedicated HUD component displaying current and reserve ammunition numbers.
class_name AmmoHUD
extends Control

## Magazine fill ratio threshold below which loaded ammo displays in low-ammo warning color.
const LOW_AMMO_RATIO_THRESHOLD: float = 0.35

## Toggle state indicating whether infinite reserve ammunition is active.
var is_infinite_ammo: bool = false

## Cached numeric reserve ammo count for restoring upon toggle off.
var _cached_reserve: int = 0

## Tracks whether the currently equipped weapon consumes ammunition.
var _active_weapon_uses_ammo: bool = false

## Tracks whether gameplay HUD overlays are globally hidden by [UIController].
var _is_ui_hidden: bool = false

## Cached lookup mapping weapon identifiers to whether they consume ammunition.
var _weapon_uses_ammo_by_id: Dictionary[String, bool] = {}

## Label rendering currently loaded ammunition.
@onready var current_label: Label = _resolve_ammo_label("CurrentAmmoLabel")

## Label rendering reserve ammunition pool.
@onready var reserve_label: Label = _resolve_ammo_label("ReserveAmmoLabel")


## Connects global ammunition and inventory listeners on enter tree.
func _ready() -> void:
	print("AmmoHUD: Initializing ammunition display listeners.")
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sync_visibility()

	is_infinite_ammo = GlobalSettings.get_setting_bool("Accessibility", "infinite_ammo", false)

	Events.weapon_ammo_changed.connect(_on_weapon_ammo_changed)
	Events.active_weapon_changed.connect(_on_active_weapon_changed)
	Events.weapon_slots_updated.connect(_on_weapon_slots_updated)
	Events.infinite_ammo_toggled.connect(_on_infinite_ammo_toggled)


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


## Updates global UI suppression state and synchronizes counter visibility.
## [param hidden] When true, forces the ammo counter hidden regardless of equipped weapon.
func set_ui_hidden(hidden: bool) -> void:
	_is_ui_hidden = hidden
	_sync_visibility()


## Updates current and reserve ammo counter text and readiness colors.
## [param current] Loaded rounds.
## [param reserve] Spare rounds in inventory.
## [param capacity] Maximum capacity of weapon magazine.
func _on_weapon_ammo_changed(current: int, reserve: int, capacity: int) -> void:
	print("AmmoHUD: Updating counter display -> ", current, " / ", reserve)
	_active_weapon_uses_ammo = true
	_cached_reserve = reserve
	if is_instance_valid(current_label):
		current_label.text = str(current)
		current_label.add_theme_color_override(
			"font_color", _resolve_current_ammo_color(current, capacity)
		)
	_refresh_reserve_label()
	_sync_visibility()


## Responds to weapon slot changes without showing stale counters for melee weapons.
## [param weapon_id] String identifier of active weapon.
func _on_active_weapon_changed(weapon_id: String) -> void:
	print("AmmoHUD: Active weapon changed to -> ", weapon_id)
	if _weapon_uses_ammo_by_id.has(weapon_id):
		_active_weapon_uses_ammo = _weapon_uses_ammo_by_id[weapon_id]
	_sync_visibility()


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
		_sync_visibility()


## Synchronizes visibility from active weapon ammo usage and global UI suppression.
func _sync_visibility() -> void:
	visible = _active_weapon_uses_ammo and not _is_ui_hidden


## Resolves an ammo label from the panel container hierarchy with legacy fallback.
func _resolve_ammo_label(label_name: String) -> Label:
	var panel_label: Label = get_node_or_null("PanelContainer/HBoxContainer/" + label_name) as Label
	if is_instance_valid(panel_label):
		return panel_label
	return get_node_or_null("MarginContainer/HBoxContainer/" + label_name) as Label


## Responds to infinite ammo toggle changes and refreshes reserve counter.
func _on_infinite_ammo_toggled(enabled: bool) -> void:
	print("AmmoHUD: Infinite ammo toggled -> ", enabled)
	is_infinite_ammo = enabled
	_refresh_reserve_label()


## Computes the readiness tier color for the loaded magazine count.
func _resolve_current_ammo_color(current: int, capacity: int) -> Color:
	if current <= 0:
		return WeaponSlotHUD.COLOR_AMMO_EMPTY
	if capacity > 0:
		var ratio: float = clampf(float(current) / float(capacity), 0.0, 1.0)
		if ratio < LOW_AMMO_RATIO_THRESHOLD:
			return WeaponSlotHUD.COLOR_AMMO_LOW
	return WeaponSlotHUD.COLOR_AMMO_READY


## Refreshes reserve label text and tint while keeping infinite ammo untinted.
func _refresh_reserve_label() -> void:
	if not is_instance_valid(reserve_label):
		return
	reserve_label.text = "∞" if is_infinite_ammo else str(_cached_reserve)
	if is_infinite_ammo or _cached_reserve > 0:
		reserve_label.remove_theme_color_override("font_color")
	else:
		reserve_label.add_theme_color_override("font_color", WeaponSlotHUD.COLOR_AMMO_EMPTY)
