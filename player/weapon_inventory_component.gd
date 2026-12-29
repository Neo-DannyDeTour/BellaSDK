## Manages player weapon slots 1-5, quick switching, and active visibility.
class_name WeaponInventoryComponent
extends Node

## Pre-cached action names for inventory slot hotkeys to avoid string allocations.
const SLOT_ACTIONS: Array[StringName] = [
	&"weapon_slot_1",
	&"weapon_slot_2",
	&"weapon_slot_3",
	&"weapon_slot_4",
	&"weapon_slot_5",
]

## Action name for quick swapping to previous weapon slot.
const LAST_WEAPON_ACTION: StringName = &"last_weapon"

## Action name for cycling forward to the next occupied weapon slot.
const WEAPON_NEXT_ACTION: StringName = &"weapon_next"

## Action name for cycling backward to the previous occupied weapon slot.
const WEAPON_PREV_ACTION: StringName = &"weapon_prev"

## Total number of available weapon inventory slots.
const MAX_SLOT_COUNT: int = 5

## Auto-dismiss timeout in seconds for pending slot preview when fast switch is off.
const PENDING_PREVIEW_TIMEOUT: float = 2.5

## Scene group identifier enabling O(1) weapon inventory discovery.
const GROUP_WEAPON_INVENTORY: StringName = &"weapon_inventory"

## Scene group identifier for [SaveManager] serialization.
const GROUP_SAVEABLE: StringName = &"saveable"

## References mapped to inventory slots 0 through 4.
var slots: Array[Node3D] = [null, null, null, null, null]

## Index of currently equipped slot (-1 when empty).
var current_slot_index: int = -1

## Index of previously equipped slot for fast swapping.
var previous_slot_index: int = -1

## Index of pending preview slot when [member fast_weapon_switch] is disabled (-1 when inactive).
var pending_slot_index: int = -1

## When true, cycling or pressing slot keys equips immediately; when false, previews until confirm.
var fast_weapon_switch: bool = true

## Controls whether the currently equipped weapon is permitted to fire.
var can_fire: bool = true

## Remaining time in seconds before an unconfirmed pending slot preview auto-cancels.
var _pending_preview_timer: float = 0.0

## Cached flag tracking whether noclip or flight mode is active.
var _is_noclip_active: bool = false

## Cached flag tracking whether a readable note overlay is currently open.
var _is_note_open: bool = false

## Cached flag tracking whether the developer console overlay is currently open.
var _is_console_open: bool = false

## Cached flag tracking whether a 3D terminal or keypad interaction is currently active.
var _is_terminal_active: bool = false

## Cached ancestor player node discovered during [method _ready].
var _cached_player: Node = null

## Cached [SystemMenuController] node from [member _cached_player].
var _cached_system_menu: Node = null

## Cached [CanvasLayer] reference to `/root/InGameConsole`.
var _cached_console: CanvasLayer = null

## Reference to the [member weapon_holder] 3D socket node.
@export var weapon_holder: Node3D

## Reference to the primary player [Camera3D] node.
@export var camera: Camera3D


## Connects child listeners, caches scene references, and initializes slot states on ready.
func _ready() -> void:
	print("WeaponInventoryComponent: _ready() called. Initializing inventory.")
	add_to_group(GROUP_WEAPON_INVENTORY)
	add_to_group(GROUP_SAVEABLE)
	_load_fast_switch_setting()
	_cache_scene_references()
	_connect_global_listeners()
	_scan_existing_weapons()
	_emit_slots_updated(false)
	set_process(pending_slot_index != -1)


## Disconnects global settings and event listeners on tree exit.
func _exit_tree() -> void:
	if is_instance_valid(GlobalSettings):
		if GlobalSettings.setting_changed.is_connected(_on_setting_changed):
			GlobalSettings.setting_changed.disconnect(_on_setting_changed)
	if (
		is_instance_valid(GestureInputManager)
		and GestureInputManager.has_signal(&"action_triggered")
	):
		if GestureInputManager.action_triggered.is_connected(_on_gesture_action_triggered):
			GestureInputManager.action_triggered.disconnect(_on_gesture_action_triggered)
	if is_instance_valid(Events):
		if Events.weapon_ammo_changed.is_connected(_on_weapon_ammo_changed):
			Events.weapon_ammo_changed.disconnect(_on_weapon_ammo_changed)
		if Events.noclip_toggled.is_connected(_on_noclip_toggled):
			Events.noclip_toggled.disconnect(_on_noclip_toggled)
		if Events.flight_mode_toggled.is_connected(_on_noclip_toggled):
			Events.flight_mode_toggled.disconnect(_on_noclip_toggled)
		if Events.note_opened.is_connected(_on_note_opened):
			Events.note_opened.disconnect(_on_note_opened)
		if Events.note_closed.is_connected(_on_note_closed):
			Events.note_closed.disconnect(_on_note_closed)
		if Events.console_toggled.is_connected(_on_console_toggled):
			Events.console_toggled.disconnect(_on_console_toggled)
		if Events.terminal_mode_toggled.is_connected(_on_terminal_mode_toggled):
			Events.terminal_mode_toggled.disconnect(_on_terminal_mode_toggled)


## Updates the pending slot preview auto-dismiss timer while a preview is active.
func _process(delta: float) -> void:
	if pending_slot_index == -1:
		set_process(false)
		return
	_pending_preview_timer -= delta
	if _pending_preview_timer <= 0.0:
		cancel_pending_slot()


## Scans the [member weapon_holder] node for existing weapons in the scene.
func _scan_existing_weapons() -> void:
	if not is_instance_valid(weapon_holder):
		return
	for child: Node in weapon_holder.get_children():
		if child.has_method("shoot") and child is Node3D:
			register_weapon(child as Node3D)


## Registers a weapon into its preferred slot or first available free slot.
func register_weapon(weapon: Node3D) -> void:
	var weapon_tag_val: Variant = weapon.get("weapon_tag")
	var tag: String = str(weapon_tag_val) if weapon_tag_val != null else str(weapon.name)
	print("WeaponInventoryComponent: Registering weapon -> ", tag)

	var default_slot_val: Variant = weapon.get("default_slot")
	var slot_val: int = 1
	if default_slot_val is int:
		slot_val = default_slot_val
	elif default_slot_val is float:
		var float_slot: float = default_slot_val
		slot_val = int(float_slot)
	elif default_slot_val is bool:
		var bool_slot: bool = default_slot_val
		slot_val = int(bool_slot)

	var target_idx: int = clampi(slot_val - 1, 0, slots.size() - 1)

	if slots[target_idx] != null and slots[target_idx] != weapon:
		var placed: bool = false
		for i: int in range(slots.size()):
			if slots[i] == null:
				target_idx = i
				placed = true
				break
		if not placed:
			print("WeaponInventoryComponent: All slots full. Overriding slot ", target_idx + 1)

	slots[target_idx] = weapon
	if &"_cached_inventory" in weapon:
		weapon.set(&"_cached_inventory", self)
	print("WeaponInventoryComponent: Assigned ", tag, " to slot ", target_idx + 1)
	select_slot(target_idx)


## Equips weapon in slot [param index] and broadcasts [signal Events.active_weapon_changed].
func select_slot(index: int) -> void:
	if index < 0 or index >= slots.size():
		return
	if slots[index] == null:
		print("WeaponInventoryComponent: Slot ", index + 1, " is empty.")
		return
	if current_slot_index == index:
		_clear_pending_preview_silent()
		var current_gun: Node3D = slots[current_slot_index]
		var current_tag_val: Variant = current_gun.get("weapon_tag")
		var current_tag: String = (
			str(current_tag_val) if current_tag_val != null else String(current_gun.name)
		)
		if is_instance_valid(Events):
			Events.active_weapon_changed.emit(current_tag)
		if current_gun.has_method("sync_ammo_ui"):
			current_gun.call("sync_ammo_ui")
		_emit_slots_updated(true)
		return

	print("WeaponInventoryComponent: Switching to slot ", index + 1)
	if current_slot_index != -1 and current_slot_index < slots.size():
		var outgoing_gun: Node3D = slots[current_slot_index]
		if is_instance_valid(outgoing_gun) and outgoing_gun.has_method(&"on_unequip"):
			outgoing_gun.call(&"on_unequip")
		previous_slot_index = current_slot_index

	if index < 0 or index >= slots.size() or slots[index] == null:
		return

	_clear_pending_preview_silent()
	current_slot_index = index

	for i: int in range(slots.size()):
		var w: Node3D = slots[i]
		if is_instance_valid(w):
			var is_active: bool = i == current_slot_index
			w.visible = is_active
			w.set_process(is_active)
			w.set_physics_process(is_active)

	var active_gun: Node3D = slots[current_slot_index]
	var active_tag_val: Variant = active_gun.get("weapon_tag")
	var active_tag: String = (
		str(active_tag_val) if active_tag_val != null else String(active_gun.name)
	)
	if is_instance_valid(Events):
		Events.active_weapon_changed.emit(active_tag)
	if active_gun.has_method("sync_ammo_ui"):
		active_gun.call("sync_ammo_ui")
	_emit_slots_updated(true)


## Routes a player slot hotkey through immediate equip or pending preview based on fast-switch mode.
func request_slot_selection(index: int) -> void:
	if index < 0 or index >= slots.size() or not is_instance_valid(slots[index]):
		return
	if fast_weapon_switch:
		select_slot(index)
	else:
		set_pending_slot(index)


## Cycles forward to the next occupied slot, wrapping around and skipping empty slots.
func select_next_weapon() -> void:
	_cycle_occupied_slot(1)


## Cycles backward to the previous occupied slot, wrapping around and skipping empty slots.
func select_prev_weapon() -> void:
	_cycle_occupied_slot(-1)


## Returns true if a pending preview slot is currently awaiting confirmation.
func has_pending_slot() -> bool:
	return pending_slot_index != -1


## Sets [member pending_slot_index] for preview-then-confirm selection and starts timeout.
func set_pending_slot(index: int) -> void:
	if index < 0 or index >= slots.size() or not is_instance_valid(slots[index]):
		return
	pending_slot_index = index
	_pending_preview_timer = PENDING_PREVIEW_TIMEOUT
	set_process(true)
	var weapon: Node3D = slots[index]
	var tag: String = _get_weapon_tag(weapon)
	if is_instance_valid(Events):
		Events.weapon_slot_preview_changed.emit(pending_slot_index, tag)
	_emit_slots_updated(true)


## Equips the currently pending preview slot and clears preview state. Returns true if confirmed.
func confirm_pending_slot() -> bool:
	if pending_slot_index == -1:
		return false
	var target: int = pending_slot_index
	pending_slot_index = -1
	_pending_preview_timer = 0.0
	set_process(false)
	if is_instance_valid(Events):
		Events.weapon_slot_preview_changed.emit(-1, "")
	if target >= 0 and target < slots.size() and is_instance_valid(slots[target]):
		select_slot(target)
		return true
	_emit_slots_updated(false)
	return false


## Cancels any active pending preview slot without changing the equipped weapon.
func cancel_pending_slot() -> bool:
	if pending_slot_index == -1:
		return false
	pending_slot_index = -1
	_pending_preview_timer = 0.0
	set_process(false)
	if is_instance_valid(Events):
		Events.weapon_slot_preview_changed.emit(-1, "")
	_emit_slots_updated(false)
	return true


## Returns a structured 5-slot snapshot for [WeaponSlotHUD] and diagnostics.
func get_slots_snapshot() -> Array[Dictionary]:
	var snapshot: Array[Dictionary] = []
	for i: int in range(MAX_SLOT_COUNT):
		var weapon: Node3D = slots[i]
		var occupied: bool = is_instance_valid(weapon)
		var entry: Dictionary = {
			"index": i,
			"slot_number": i + 1,
			"occupied": occupied,
			"weapon_id": _get_weapon_tag(weapon) if occupied else "",
			"current_ammo": 0,
			"reserve_ammo": 0,
			"capacity": 0,
			"uses_ammo": false,
		}
		if occupied:
			var cur_val: Variant = weapon.get("current_ammo")
			var res_val: Variant = weapon.get("reserve_ammo")
			var cap_val: Variant = weapon.get("ammo_capacity")
			var max_val: Variant = weapon.get("max_ammo")
			var uses_ammo: bool = cur_val != null or cap_val != null or max_val != null
			entry["uses_ammo"] = uses_ammo
			if cur_val is int:
				entry["current_ammo"] = cur_val
			elif cur_val is float:
				entry["current_ammo"] = int(cur_val)
			if res_val is int:
				entry["reserve_ammo"] = res_val
			elif res_val is float:
				entry["reserve_ammo"] = int(res_val)
			if cap_val is int:
				entry["capacity"] = cap_val
			elif cap_val is float:
				entry["capacity"] = int(cap_val)
			elif max_val is int:
				entry["capacity"] = max_val
			elif max_val is float:
				entry["capacity"] = int(max_val)
		snapshot.append(entry)
	return snapshot


## Serializes occupied weapon slots, scene paths, tags, ammo counts, and selection indices.
func get_save_data() -> Dictionary:
	var serialized_slots: Array[Dictionary] = []
	for i: int in range(MAX_SLOT_COUNT):
		var weapon: Node3D = slots[i]
		if not is_instance_valid(weapon):
			continue
		var cur_ammo: int = _extract_int_property(weapon, &"current_ammo", 0)
		var res_ammo: int = _extract_int_property(weapon, &"reserve_ammo", 0)
		(
			serialized_slots
			. append(
				{
					"slot_index": i,
					"scene_file_path": weapon.scene_file_path,
					"weapon_tag": _get_weapon_tag(weapon),
					"current_ammo": cur_ammo,
					"reserve_ammo": res_ammo,
				}
			)
		)
	return {
		"slots": serialized_slots,
		"current_slot_index": current_slot_index,
		"previous_slot_index": previous_slot_index,
	}


## Restores occupied weapon slots, ammo counts, and active/previous selection from [param data].
func load_save_data(data: Dictionary) -> void:
	if data.is_empty() or not data.has("slots"):
		return

	var raw_slots: Variant = data.get("slots", [])
	if not (raw_slots is Array):
		push_warning("WeaponInventoryComponent: Invalid 'slots' field in save data.")
		return

	_clear_weapons_for_load()

	var slot_entries: Array = raw_slots as Array
	for raw_entry: Variant in slot_entries:
		if not (raw_entry is Dictionary):
			continue
		var entry: Dictionary = raw_entry as Dictionary
		var slot_idx: int = _extract_int_from_dict(entry, "slot_index", -1)
		if slot_idx < 0 or slot_idx >= MAX_SLOT_COUNT:
			continue

		var scene_path: String = str(entry.get("scene_file_path", "")).strip_edges()
		if scene_path.is_empty() or not ResourceLoader.exists(scene_path):
			push_warning(
				(
					"WeaponInventoryComponent: Skipping weapon with missing scene_file_path: "
					+ scene_path
				)
			)
			continue

		var packed_res: Resource = ResourceLoader.load(scene_path)
		var packed: PackedScene = packed_res as PackedScene
		if not is_instance_valid(packed):
			push_warning(
				"WeaponInventoryComponent: Failed to load weapon PackedScene: " + scene_path
			)
			continue

		var inst: Node = packed.instantiate()
		if not (inst is Node3D):
			if is_instance_valid(inst):
				inst.free()
			push_warning("WeaponInventoryComponent: Weapon scene root is not Node3D: " + scene_path)
			continue

		var weapon: Node3D = inst as Node3D
		if is_instance_valid(weapon_holder):
			weapon_holder.add_child(weapon)
			weapon.position = Vector3.ZERO
			weapon.rotation = Vector3.ZERO

		_prepare_restored_weapon(weapon)

		var saved_tag: String = str(entry.get("weapon_tag", "")).strip_edges()
		if not saved_tag.is_empty() and &"weapon_tag" in weapon:
			weapon.set(&"weapon_tag", saved_tag)

		if &"current_ammo" in weapon and entry.has("current_ammo"):
			weapon.set(&"current_ammo", _extract_int_from_dict(entry, "current_ammo", 0))
		if &"reserve_ammo" in weapon and entry.has("reserve_ammo"):
			weapon.set(&"reserve_ammo", _extract_int_from_dict(entry, "reserve_ammo", 0))

		if &"_cached_inventory" in weapon:
			weapon.set(&"_cached_inventory", self)

		weapon.visible = false
		weapon.set_process(false)
		weapon.set_physics_process(false)
		slots[slot_idx] = weapon

	var saved_current: int = _extract_int_from_dict(data, "current_slot_index", -1)
	var saved_previous: int = _extract_int_from_dict(data, "previous_slot_index", -1)

	if (
		saved_current >= 0
		and saved_current < MAX_SLOT_COUNT
		and is_instance_valid(slots[saved_current])
	):
		select_slot(saved_current)
	else:
		var fallback_slot: int = -1
		for i: int in range(MAX_SLOT_COUNT):
			if is_instance_valid(slots[i]):
				fallback_slot = i
				break
		if fallback_slot != -1:
			select_slot(fallback_slot)
		else:
			current_slot_index = -1

	if (
		saved_previous >= 0
		and saved_previous < MAX_SLOT_COUNT
		and is_instance_valid(slots[saved_previous])
		and saved_previous != current_slot_index
	):
		previous_slot_index = saved_previous
	else:
		previous_slot_index = -1

	_emit_slots_updated(false)


## Removes and queues freeing all currently registered weapons before restoring a saved loadout.
func _clear_weapons_for_load() -> void:
	_clear_pending_preview_silent()
	current_slot_index = -1
	previous_slot_index = -1
	for i: int in range(MAX_SLOT_COUNT):
		var existing: Node3D = slots[i]
		slots[i] = null
		if is_instance_valid(existing):
			if is_instance_valid(existing.get_parent()):
				existing.get_parent().remove_child(existing)
			existing.queue_free()


## Configures a freshly instantiated weapon node as equipped in viewmodel mode.
func _prepare_restored_weapon(weapon: Node3D) -> void:
	if &"is_equipped" in weapon:
		weapon.set(&"is_equipped", true)
	if &"static_body" in weapon:
		var raw_body: Variant = weapon.get(&"static_body")
		if raw_body is Node3D and is_instance_valid(raw_body):
			var body_node: Node3D = raw_body as Node3D
			body_node.process_mode = Node.PROCESS_MODE_DISABLED
			body_node.visible = false
	if &"highlight_comp" in weapon:
		var raw_hl: Variant = weapon.get(&"highlight_comp")
		if raw_hl is Node and is_instance_valid(raw_hl):
			var hl_node: Node = raw_hl as Node
			if hl_node.has_method(&"suppress"):
				hl_node.call(&"suppress", true)
	if &"label" in weapon:
		var raw_label: Variant = weapon.get(&"label")
		if raw_label is Node3D and is_instance_valid(raw_label):
			(raw_label as Node3D).visible = false
	if &"prompt_icon" in weapon:
		var raw_icon: Variant = weapon.get(&"prompt_icon")
		if raw_icon is Node3D and is_instance_valid(raw_icon):
			(raw_icon as Node3D).visible = false
	if &"_excluded_rids" in weapon and _cached_player is CollisionObject3D:
		var rids: Array[RID] = [(_cached_player as CollisionObject3D).get_rid()]
		weapon.set(&"_excluded_rids", rids)


## Reads an integer property from [param obj], returning [param default_val] if absent.
static func _extract_int_property(obj: Object, prop: StringName, default_val: int) -> int:
	var val: Variant = obj.get(prop)
	if val is int:
		return val as int
	if val is float:
		return int(val as float)
	return default_val


## Safely extracts an integer value from [param dict] with [param default_val] fallback.
static func _extract_int_from_dict(dict: Dictionary, key: String, default_val: int) -> int:
	if not dict.has(key):
		return default_val
	var val: Variant = dict.get(key)
	if val is int:
		return val as int
	if val is float:
		return int(val as float)
	return default_val


## Returns true when modal tools, menus, console, noclip, freecam, or terminals block cycling.
func is_weapon_cycling_blocked() -> bool:
	if _is_noclip_active or _is_note_open or _is_console_open or _is_terminal_active:
		return true

	var tree: SceneTree = get_tree()
	if not is_instance_valid(tree):
		return false
	if tree.paused:
		return true

	if is_instance_valid(_cached_console) and _cached_console.visible:
		return true

	if is_instance_valid(_cached_player):
		if _cached_player.get(&"is_in_terminal_mode") == true:
			return true
		if not is_instance_valid(_cached_system_menu):
			var sys_menu: Variant = _cached_player.get(&"system_menu")
			if sys_menu is Node and is_instance_valid(sys_menu):
				_cached_system_menu = sys_menu as Node

	if is_instance_valid(_cached_system_menu):
		if (
			_cached_system_menu.get(&"is_paused") == true
			or _cached_system_menu.get(&"is_menu_open") == true
			or _cached_system_menu.get(&"flying") == true
		):
			return true

	if not tree.get_nodes_in_group(&"freecam").is_empty():
		return true

	for reader: Node in tree.get_nodes_in_group(&"note_reader"):
		if is_instance_valid(reader) and reader.get(&"_is_reading") == true:
			return true

	for cctv: Node in tree.get_nodes_in_group(&"cctv_controller"):
		if is_instance_valid(cctv) and cctv.get(&"is_controlling") == true:
			return true

	return false


## Swaps directly back to previously equipped weapon slot.
func swap_to_previous() -> void:
	print("WeaponInventoryComponent: Fast swapping to previous weapon.")
	if previous_slot_index != -1 and slots[previous_slot_index] != null:
		select_slot(previous_slot_index)


## Triggers primary fire on the currently equipped weapon in [member slots].
func shoot_active_weapon() -> void:
	if not can_fire:
		return
	print("WeaponInventoryComponent: shoot_active_weapon() called.")
	if current_slot_index >= 0 and is_instance_valid(slots[current_slot_index]):
		if slots[current_slot_index].has_method("shoot"):
			slots[current_slot_index].call("shoot", camera)


## Triggers secondary fire (e.g. heavy melee swing) on the currently equipped weapon.
func secondary_fire_active_weapon() -> void:
	if not can_fire:
		return
	print("WeaponInventoryComponent: secondary_fire_active_weapon() called.")
	if current_slot_index >= 0 and is_instance_valid(slots[current_slot_index]):
		if slots[current_slot_index].has_method(&"secondary_fire"):
			slots[current_slot_index].call(&"secondary_fire", camera)


## Triggers reload on the currently equipped weapon in [member slots].
func reload_active_weapon() -> void:
	print("WeaponInventoryComponent: reload_active_weapon() called.")
	var player_node: Node = NodeQuery.find_ancestor_in_group(self, &"player")
	if is_instance_valid(player_node):
		var loc: Variant = player_node.get(&"locomotion_component")
		if loc is PlayerLocomotionComponent:
			var loco: PlayerLocomotionComponent = loc
			if loco.sprint_active:
				print("WeaponInventoryComponent: Reload blocked - player sprinting.")
				return

	if current_slot_index >= 0 and is_instance_valid(slots[current_slot_index]):
		if slots[current_slot_index].has_method("reload"):
			slots[current_slot_index].call("reload")


## Triggers procedural weapon inspection on the currently equipped weapon.
func inspect_active_weapon() -> bool:
	print("WeaponInventoryComponent: inspect_active_weapon() called.")
	if current_slot_index >= 0 and is_instance_valid(slots[current_slot_index]):
		var active_gun: Node3D = slots[current_slot_index]
		if active_gun.has_method(&"inspect"):
			var res_gun: Variant = active_gun.call(&"inspect")
			return res_gun if res_gun is bool else false
	if is_instance_valid(weapon_holder) and weapon_holder.has_method(&"inspect"):
		var res_holder: Variant = weapon_holder.call(&"inspect")
		return res_holder if res_holder is bool else false
	return false


## Adds reserve ammunition to weapons matching [param target_ammo_type], clamped to 5x capacity.
func add_ammo(target_ammo_type: StringName, amount: int) -> bool:
	print("WeaponInventoryComponent: Adding ", amount, " rounds of ", target_ammo_type)
	var applied: bool = false

	for weapon: Node3D in slots:
		if is_instance_valid(weapon) and weapon.get("ammo_type") == target_ammo_type:
			var cap_val: Variant = weapon.get("ammo_capacity")
			var max_res: int = (cap_val * 5) if cap_val is int else 30
			var current_res_val: Variant = weapon.get("reserve_ammo")
			var current_res: int = current_res_val if current_res_val is int else 0
			var new_res: int = clampi(current_res + amount, 0, max_res)
			weapon.set("reserve_ammo", new_res)
			var w_tag: String = str(weapon.get("weapon_tag"))
			print(w_tag, ": New reserve ammo count -> ", new_res, " (max: ", max_res, ")")
			if weapon.has_method("sync_ammo_ui"):
				weapon.call("sync_ammo_ui")
			applied = true

	if is_instance_valid(Events):
		Events.ammo_collected.emit(target_ammo_type, amount)
	if applied:
		_emit_slots_updated(false)
	return applied


## Clears weapon reference from [param index] and updates slot selection if active.
func clear_slot(index: int) -> void:
	if index < 0 or index >= slots.size():
		return
	var weapon: Node3D = slots[index]
	slots[index] = null
	print("WeaponInventoryComponent: Cleared slot ", index + 1)
	if pending_slot_index == index:
		_clear_pending_preview_silent()
	if current_slot_index == index:
		current_slot_index = -1
		if is_instance_valid(weapon):
			weapon.visible = false
			weapon.set_process(false)
			weapon.set_physics_process(false)
	_emit_slots_updated(_count_occupied_slots() > 0)


## Unregisters [param weapon] from its assigned inventory slot.
func remove_weapon(weapon: Node3D) -> void:
	if not is_instance_valid(weapon):
		return
	for i: int in range(slots.size()):
		if slots[i] == weapon:
			clear_slot(i)
			return


## Performs a quick throw using a registered [ThrowableWeapon] without swapping active slot.
func quick_throw_grenade() -> bool:
	if not can_fire:
		return false
	for weapon: Node3D in slots:
		if is_instance_valid(weapon) and weapon is ThrowableWeapon:
			var throwable: ThrowableWeapon = weapon as ThrowableWeapon
			if throwable.current_ammo > 0:
				print("WeaponInventoryComponent: Quick-throwing grenade: ", throwable.weapon_tag)
				return throwable.shoot(camera)
	return false


## Steps forward or backward across occupied slots, wrapping around and skipping empty slots.
func _cycle_occupied_slot(direction: int) -> void:
	if _count_occupied_slots() <= 1:
		return

	var origin: int = pending_slot_index if pending_slot_index != -1 else current_slot_index
	if origin < 0 or origin >= MAX_SLOT_COUNT:
		origin = 0 if direction > 0 else MAX_SLOT_COUNT - 1

	for offset: int in range(1, MAX_SLOT_COUNT + 1):
		var candidate: int = posmod(origin + direction * offset, MAX_SLOT_COUNT)
		if is_instance_valid(slots[candidate]):
			if fast_weapon_switch:
				select_slot(candidate)
			else:
				set_pending_slot(candidate)
			return


## Counts how many inventory slots currently hold a valid weapon instance.
func _count_occupied_slots() -> int:
	var count: int = 0
	for weapon: Node3D in slots:
		if is_instance_valid(weapon):
			count += 1
	return count


## Resolves the string weapon identifier tag for [param weapon].
func _get_weapon_tag(weapon: Node3D) -> String:
	if not is_instance_valid(weapon):
		return ""
	var weapon_tag_val: Variant = weapon.get("weapon_tag")
	return str(weapon_tag_val) if weapon_tag_val != null else String(weapon.name)


## Clears pending preview state and notifies preview listeners without emitting a full snapshot.
func _clear_pending_preview_silent() -> void:
	if pending_slot_index == -1:
		return
	pending_slot_index = -1
	_pending_preview_timer = 0.0
	set_process(false)
	if is_instance_valid(Events):
		Events.weapon_slot_preview_changed.emit(-1, "")


## Broadcasts the current 5-slot snapshot to [signal Events.weapon_slots_updated].
func _emit_slots_updated(show_hud: bool) -> void:
	if is_instance_valid(Events):
		Events.weapon_slots_updated.emit(
			get_slots_snapshot(), current_slot_index, pending_slot_index, show_hud
		)


## Loads [member fast_weapon_switch] from [GlobalSettings].
func _load_fast_switch_setting() -> void:
	if is_instance_valid(GlobalSettings):
		fast_weapon_switch = GlobalSettings.get_setting_bool(
			SettingsSchema.SECTION_GAMEPLAY,
			SettingsSchema.KEY_FAST_WEAPON_SWITCH,
			SettingsSchema.DEFAULT_FAST_WEAPON_SWITCH
		)


## Caches static ancestor and autoload references used by modal lock checks.
func _cache_scene_references() -> void:
	var tree: SceneTree = get_tree()
	if is_instance_valid(tree):
		# dynamic-autoload-lookup: ignore -- InGameConsole is a .tscn autoload (loader-thread safe)
		var console_node: Node = tree.root.get_node_or_null("InGameConsole")
		if is_instance_valid(console_node) and console_node is CanvasLayer:
			_cached_console = console_node as CanvasLayer

	_cached_player = NodeQuery.find_ancestor_in_group(self, &"player")
	if is_instance_valid(_cached_player):
		var sys_menu: Variant = _cached_player.get(&"system_menu")
		if sys_menu is Node and is_instance_valid(sys_menu):
			_cached_system_menu = sys_menu as Node


## Connects global setting, gesture input, and modal state listeners.
func _connect_global_listeners() -> void:
	if is_instance_valid(GlobalSettings):
		if not GlobalSettings.setting_changed.is_connected(_on_setting_changed):
			GlobalSettings.setting_changed.connect(_on_setting_changed)
	if (
		is_instance_valid(GestureInputManager)
		and GestureInputManager.has_signal(&"action_triggered")
	):
		if not GestureInputManager.action_triggered.is_connected(_on_gesture_action_triggered):
			GestureInputManager.action_triggered.connect(_on_gesture_action_triggered)
	if is_instance_valid(Events):
		if not Events.weapon_ammo_changed.is_connected(_on_weapon_ammo_changed):
			Events.weapon_ammo_changed.connect(_on_weapon_ammo_changed)
		if not Events.noclip_toggled.is_connected(_on_noclip_toggled):
			Events.noclip_toggled.connect(_on_noclip_toggled)
		if not Events.flight_mode_toggled.is_connected(_on_noclip_toggled):
			Events.flight_mode_toggled.connect(_on_noclip_toggled)
		if not Events.note_opened.is_connected(_on_note_opened):
			Events.note_opened.connect(_on_note_opened)
		if not Events.note_closed.is_connected(_on_note_closed):
			Events.note_closed.connect(_on_note_closed)
		if not Events.console_toggled.is_connected(_on_console_toggled):
			Events.console_toggled.connect(_on_console_toggled)
		if not Events.terminal_mode_toggled.is_connected(_on_terminal_mode_toggled):
			Events.terminal_mode_toggled.connect(_on_terminal_mode_toggled)


## Handles weapon slot, scroll-cycle, and last-weapon actions from [GestureInputManager].
func _on_gesture_action_triggered(action: String, _gesture: String) -> void:
	var action_name: StringName = StringName(action)
	var slot_idx: int = SLOT_ACTIONS.find(action_name)
	var is_weapon_action: bool = (
		slot_idx != -1
		or action_name == WEAPON_NEXT_ACTION
		or action_name == WEAPON_PREV_ACTION
		or action_name == LAST_WEAPON_ACTION
	)
	if not is_weapon_action:
		return

	if is_instance_valid(GestureInputManager):
		GestureInputManager.consume_buffered_action(action_name)

	if is_weapon_cycling_blocked():
		return

	if slot_idx != -1:
		print("WeaponInventoryComponent: Swapping via gesture to slot ", slot_idx + 1)
		request_slot_selection(slot_idx)
		return

	if action_name == WEAPON_NEXT_ACTION:
		select_next_weapon()
		return

	if action_name == WEAPON_PREV_ACTION:
		select_prev_weapon()
		return

	if action_name == LAST_WEAPON_ACTION:
		print("WeaponInventoryComponent: Swapping to last weapon via gesture.")
		swap_to_previous()


## Synchronizes [member fast_weapon_switch] when toggled in [GameplayPanel].
func _on_setting_changed(section: String, key: String, value: Variant) -> void:
	if (
		section == SettingsSchema.SECTION_GAMEPLAY
		and key == SettingsSchema.KEY_FAST_WEAPON_SWITCH
		and value is bool
	):
		fast_weapon_switch = value as bool
		if fast_weapon_switch and pending_slot_index != -1:
			cancel_pending_slot()


## Refreshes HUD slot ammo bars when active weapon ammo updates without forcing strip reveal.
func _on_weapon_ammo_changed(_current: int, _reserve: int, _capacity: int) -> void:
	_emit_slots_updated(false)


## Tracks noclip or flight mode toggles to block scroll cycling.
func _on_noclip_toggled(is_active: bool) -> void:
	_is_noclip_active = is_active


## Tracks note reader open state to block scroll cycling.
func _on_note_opened(_note_text: String) -> void:
	_is_note_open = true


## Tracks note reader close state to restore scroll cycling.
func _on_note_closed() -> void:
	_is_note_open = false


## Tracks developer console open state to block scroll cycling.
func _on_console_toggled(is_open: bool) -> void:
	_is_console_open = is_open


## Tracks terminal mode toggles to block weapon cycling and cancel pending previews.
func _on_terminal_mode_toggled(is_active: bool) -> void:
	_is_terminal_active = is_active
	if _is_terminal_active and pending_slot_index != -1:
		cancel_pending_slot()
	_drain_weapon_cycling_actions()


## Drains buffered slot hotkey, scroll cycling, and last-weapon swap inputs.
func _drain_weapon_cycling_actions() -> void:
	if not is_instance_valid(GestureInputManager):
		return
	for i: int in range(MAX_SLOT_COUNT):
		GestureInputManager.consume_buffered_action(SLOT_ACTIONS[i])
	GestureInputManager.consume_buffered_action(WEAPON_NEXT_ACTION)
	GestureInputManager.consume_buffered_action(WEAPON_PREV_ACTION)
	GestureInputManager.consume_buffered_action(LAST_WEAPON_ACTION)
