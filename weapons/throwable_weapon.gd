## Base class for throwable weapons managing inventory slots, stacking, and physics launch.
class_name ThrowableWeapon
extends Node3D

# --------------------------------------
# SIGNALS
# --------------------------------------
## Emitted when ammunition count changes. Passes current, reserve, and max capacity.
signal ammo_updated(current: int, reserve: int, maximum: int)

# --------------------------------------
# CONSTANTS
# --------------------------------------
## Default inventory slot index assigned to throwable ordnance.
const DEFAULT_THROWABLE_SLOT: int = 4

## Maximum held capacity for stacked throwables.
const DEFAULT_MAX_AMMO: int = 3

# --------------------------------------
# EXPORTS
# --------------------------------------
@export_category("Throwable Properties")
## Unique string identifier sent with weapon tag events.
@export var weapon_tag: String = "throwable"

## Preferred inventory slot number ranging from 1 to 5.
@export var default_slot: int = DEFAULT_THROWABLE_SLOT

## Packed scene instantiated and launched into the world on throw.
@export var projectile_scene: PackedScene

## Forward impulse speed in meters per second applied to thrown projectile.
@export var throw_speed: float = 16.0

## Upward arc boost in meters per second applied to thrown projectile.
@export var upward_boost: float = 2.5

## Minimum interval duration between throws in seconds.
@export_range(0.1, 3.0, 0.05) var fire_rate: float = 0.8

## Dedicated 3D audio player for throw release sound effects.
@export var throw_audio: AudioStreamPlayer3D

@export_category("Ammunition")
## Ammunition identifier matching ammo pickups.
@export var ammo_type: StringName = &"throwable"

## Current number of held throwables available.
@export var current_ammo: int = 1

## Maximum number of throwables the player can carry in this stack.
@export var max_ammo: int = DEFAULT_MAX_AMMO

@export_category("Interaction Prompt")
## Floating 3D label rendering equip and grab instructions.
@export var label: Label3D

## Sprite display rendering hardware button prompt icon.
@export var prompt_icon: Sprite3D

# --------------------------------------
# PUBLIC VARIABLES
# --------------------------------------
## Active equipping state flag.
var is_equipped: bool = false

## Millisecond timestamp when weapon was last thrown.
var last_throw_time: float = -1000.0

# --------------------------------------
# PRIVATE VARIABLES
# --------------------------------------
## Shared helper managing GlobalSettings prompt reads, InputHelper lookup, and label/icon state.
var _prompt_helper: PickupPromptHelper = PickupPromptHelper.new()

## Cached array of RIDs excluded from clearance raycasts.
var _excluded_rids: Array[RID] = []

## Cached reference to the owning [WeaponInventoryComponent] avoiding tree scans.
var _cached_inventory: Node = null

# --------------------------------------
# ONREADY VARIABLES
# --------------------------------------
## Reference to muzzle marker node.
@onready var muzzle_point: Marker3D = get_node_or_null("MuzzlePoint")

## Interaction component trigger node.
@onready var interact_comp: InteractComponent = (
	get_node_or_null("StaticBody3D/InteractComponent") as InteractComponent
)

## Physical collider body representing the pickup in the world.
@onready var static_body: StaticBody3D = get_node_or_null("StaticBody3D")

## Visual outline highlight component.
@onready var highlight_comp: HighlightComponent = (
	get_node_or_null("HighlightComponent") as HighlightComponent
)


# --------------------------------------
# LIFECYCLE METHODS
# --------------------------------------
## Binds interaction signals, caches UI nodes, and hides world prompts.
func _ready() -> void:
	set_process(false)
	set_physics_process(false)
	print(weapon_tag, ": ThrowableWeapon _ready() called.")

	if not is_instance_valid(label):
		label = get_node_or_null("Label3D") as Label3D
	if not is_instance_valid(prompt_icon):
		prompt_icon = get_node_or_null("PromptIcon") as Sprite3D

	_prompt_helper.setup(self, label, prompt_icon)

	if is_instance_valid(interact_comp):
		Utilities.safe_connect(interact_comp.focused, _on_interact_focused)
		Utilities.safe_connect(interact_comp.unfocused, _on_interact_unfocused)
		Utilities.safe_connect(interact_comp.interacted, _on_interact_component_interacted)


## Disconnects global event listeners on tree exit.
func _exit_tree() -> void:
	_prompt_helper.teardown()


# --------------------------------------
# PUBLIC METHODS
# --------------------------------------
## Attaches weapon to player socket, registers with inventory, and hides world pickup collider.
func equip_to_player(player_body: CharacterBody3D) -> void:
	print(weapon_tag, ": Equipping throwable to player.")
	is_equipped = true

	_prompt_helper.hide_prompts(label, prompt_icon)

	if is_instance_valid(static_body):
		static_body.process_mode = PROCESS_MODE_DISABLED
		static_body.visible = false

	if is_instance_valid(highlight_comp):
		highlight_comp.suppress(true)

	var inv: Node = _find_inventory(player_body)
	if is_instance_valid(player_body):
		_excluded_rids = [player_body.get_rid()]

	var weapon_holder: Node3D = null
	var raw_holder: Variant = inv.get(&"weapon_holder") if is_instance_valid(inv) else null
	if raw_holder is Node3D:
		weapon_holder = raw_holder as Node3D
	elif is_instance_valid(player_body):
		weapon_holder = (player_body.find_child("WeaponHolder", true, false) as Node3D)

	if is_instance_valid(weapon_holder):
		reparent(weapon_holder, false)
		position = Vector3.ZERO
		rotation = Vector3.ZERO

	visible = false
	set_process(false)
	set_physics_process(false)

	if is_instance_valid(inv) and inv.has_method(&"register_weapon"):
		print(weapon_tag, ": Found inventory -> registering in slot ", default_slot)
		inv.call(&"register_weapon", self)
	else:
		push_error("ThrowableWeapon: Missing WeaponInventoryComponent in scene!")

	Events.weapon_tag_displayed.emit(weapon_tag)
	if _is_active_in_inventory(inv):
		sync_ammo_ui()


## Increments held ammunition count up to [member max_ammo] and updates HUD.
func add_grenade(amount: int = 1) -> bool:
	if current_ammo >= max_ammo:
		print(weapon_tag, ": Ammo stack already full.")
		return false

	var space_left: int = max_ammo - current_ammo
	var to_add: int = mini(amount, space_left)
	current_ammo += to_add
	print(weapon_tag, ": Added ", to_add, " grenade(s). Count: ", current_ammo, "/", max_ammo)
	sync_ammo_ui()
	return true


## Broadcasts current stacked count to the global event bus.
func sync_ammo_ui() -> void:
	print(weapon_tag, ": Syncing ammo UI. Count: ", current_ammo, " Max: ", max_ammo)
	ammo_updated.emit(current_ammo, 0, max_ammo)
	Events.weapon_ammo_changed.emit(current_ammo, 0, max_ammo)


## Primary throw entrypoint verifying rate limit, magazine count, and camera validity.
func shoot(player_camera: Camera3D) -> bool:
	print(weapon_tag, ": shoot() called for throwable.")
	if not is_equipped or not is_instance_valid(player_camera):
		return false

	var current_time: float = Time.get_ticks_msec()
	if current_time - last_throw_time < fire_rate * 1000.0:
		return false

	if current_ammo <= 0:
		print(weapon_tag, ": No throwables remaining in stack.")
		visible = false
		return false

	last_throw_time = current_time
	current_ammo -= 1

	_play_throw_audio()
	_spawn_projectile(player_camera)
	sync_ammo_ui()

	if current_ammo <= 0:
		visible = false
		set_process(false)
		set_physics_process(false)
		_handle_depleted()

	return true


## Unequips throwable when switching away from this weapon slot.
func on_unequip() -> void:
	visible = false
	set_process(false)
	set_physics_process(false)


# --------------------------------------
# PRIVATE METHODS
# --------------------------------------
## Spawns physical projectile into the active world scene with forward impulse.
func _spawn_projectile(player_camera: Camera3D) -> void:
	var projectile: RigidBody3D = _spawn_projectile_with_velocity(
		player_camera, throw_speed, upward_boost
	)
	if is_instance_valid(projectile):
		print(weapon_tag, ": Launched projectile safely at ", projectile.global_position)


## Spawns physical projectile with clearance raycast and explicit launch impulse.
func _spawn_projectile_with_velocity(
	player_camera: Camera3D, forward_speed: float, up_boost: float
) -> RigidBody3D:
	if not is_instance_valid(player_camera):
		return null

	if not is_instance_valid(projectile_scene):
		push_error("ThrowableWeapon: projectile_scene is not assigned!")
		return null

	var inst: Node = projectile_scene.instantiate()
	var projectile: RigidBody3D = inst as RigidBody3D
	if not is_instance_valid(projectile):
		if is_instance_valid(inst):
			inst.queue_free()
		return null

	var forward_dir: Vector3 = -player_camera.global_transform.basis.z.normalized()
	var cam_pos: Vector3 = player_camera.global_position
	var desired_pos: Vector3 = cam_pos + forward_dir * 0.65
	if is_instance_valid(muzzle_point):
		desired_pos = muzzle_point.global_position

	var space_state: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var spawn_pos: Vector3 = desired_pos

	if is_instance_valid(space_state):
		var hit: Dictionary = Utilities.raycast_3d(
			space_state, cam_pos, desired_pos, CollisionLayers.MASK_SOLID_WORLD, _excluded_rids
		)
		if not hit.is_empty():
			var raw_pos: Variant = hit.get("position", cam_pos)
			var hit_pos: Vector3 = raw_pos if raw_pos is Vector3 else cam_pos
			var raw_normal: Variant = hit.get("normal", Vector3.UP)
			var hit_normal: Vector3 = raw_normal if raw_normal is Vector3 else Vector3.UP
			spawn_pos = hit_pos + hit_normal * 0.12

	var scene_root: Node = get_tree().current_scene
	if not is_instance_valid(scene_root):
		scene_root = get_tree().root
	scene_root.add_child(projectile)
	projectile.global_position = spawn_pos
	projectile.linear_velocity = (forward_dir * forward_speed) + (Vector3.UP * up_boost)
	projectile.angular_velocity = Vector3(4.0, 1.5, -2.0)
	return projectile


## Plays throw audio effect through throttled audio manager.
func _play_throw_audio() -> void:
	if not is_instance_valid(throw_audio) or throw_audio.stream == null:
		return

	var spawn_pos: Vector3 = (
		muzzle_point.global_position if is_instance_valid(muzzle_point) else global_position
	)
	if is_instance_valid(AudioManager):
		AudioManager.play_sfx_3d_throttled(throw_audio.stream, spawn_pos, throw_audio.bus)
	else:
		throw_audio.play()


## Returns true when no inventory exists or this throwable is the currently active slot weapon.
func _is_active_in_inventory(inv: Node) -> bool:
	if not is_instance_valid(inv):
		return true
	var raw_slots: Variant = inv.get(&"slots")
	var raw_idx: Variant = inv.get(&"current_slot_index")
	if not (raw_slots is Array) or not (raw_idx is int):
		return true
	var slots_arr: Array = raw_slots as Array
	var active_idx: int = raw_idx as int
	return active_idx >= 0 and active_idx < slots_arr.size() and slots_arr[active_idx] == self


## Swaps player to previous weapon and removes depleted throwable from inventory.
func _handle_depleted() -> void:
	print(weapon_tag, ": Ammunition depleted -> auto-swapping to previous weapon.")
	var inv: Node = _find_inventory(null)
	if is_instance_valid(inv):
		var raw_prev: Variant = inv.get(&"previous_slot_index")
		var prev_idx: int = raw_prev if raw_prev is int else -1
		var raw_slots: Variant = inv.get(&"slots")
		var slots_arr: Array = raw_slots if raw_slots is Array else []
		var switched: bool = false
		var prev_is_valid: bool = (
			prev_idx >= 0
			and prev_idx < slots_arr.size()
			and slots_arr[prev_idx] != null
			and slots_arr[prev_idx] != self
		)
		if prev_is_valid and inv.has_method(&"select_slot"):
			inv.call(&"select_slot", prev_idx)
			switched = true
		elif inv.has_method(&"select_slot"):
			for i: int in range(slots_arr.size()):
				var candidate: Variant = slots_arr[i]
				if candidate is Node3D and is_instance_valid(candidate) and candidate != self:
					inv.call(&"select_slot", i)
					switched = true
					break

		if not switched:
			inv.set(&"current_slot_index", -1)
		if inv.has_method(&"remove_weapon"):
			inv.call(&"remove_weapon", self)

	queue_free()


## Handles world interaction: stacks into existing weapon or equips into inventory.
func _on_interact_component_interacted(player_body: CharacterBody3D = null) -> void:
	print(weapon_tag, ": Interaction triggered on world pickup.")
	if is_equipped:
		return

	var target_player: CharacterBody3D = player_body
	if not is_instance_valid(target_player):
		target_player = (get_tree().get_first_node_in_group("player") as CharacterBody3D)

	if not is_instance_valid(target_player):
		return

	var inv: Node = _find_inventory(target_player)
	if not is_instance_valid(inv):
		equip_to_player(target_player)
		return

	var existing_throwable: ThrowableWeapon = _find_matching_throwable(inv)
	if is_instance_valid(existing_throwable):
		if existing_throwable.current_ammo < existing_throwable.max_ammo:
			var added: bool = existing_throwable.add_grenade(current_ammo)
			if added:
				print(weapon_tag, ": Consuming world pickup into existing inventory stack.")
				if is_instance_valid(Events):
					Events.weapon_tag_displayed.emit(weapon_tag)
				queue_free()
		else:
			print(weapon_tag, ": Player inventory already at maximum ammo capacity.")
	else:
		equip_to_player(target_player)


## Returns the localized HUD interaction prompt for this throwable pickup.
func get_interaction_prompt() -> String:
	var inv: Node = _find_inventory(null)
	var existing: ThrowableWeapon = (
		_find_matching_throwable(inv) if is_instance_valid(inv) else null
	)
	if is_instance_valid(existing) and existing.current_ammo >= existing.max_ammo:
		return tr("Full (%d/%d)") % [existing.current_ammo, existing.max_ammo]
	return tr("Grab")


## Updates prompt labels and hardware icons when crosshair focuses pickup.
func _on_interact_focused() -> void:
	print(weapon_tag, ": Focus gained.")
	if is_equipped:
		return

	var inv: Node = _find_inventory(null)
	var existing: ThrowableWeapon = (
		_find_matching_throwable(inv) if is_instance_valid(inv) else null
	)
	var override_text: String = ""
	if is_instance_valid(existing) and existing.current_ammo >= existing.max_ammo:
		override_text = "Full (%d/%d)" % [existing.current_ammo, existing.max_ammo]

	_prompt_helper.show_focused(label, prompt_icon, override_text)


## Hides prompt visual elements when crosshair moves away.
func _on_interact_unfocused() -> void:
	print(weapon_tag, ": Focus lost.")
	_prompt_helper.hide_prompts(label, prompt_icon)


## Locates and caches the player's [WeaponInventoryComponent] without root tree scans.
func _find_inventory(player_node: CharacterBody3D) -> Node:
	if is_instance_valid(_cached_inventory):
		return _cached_inventory

	var target_player: Node = player_node
	if not is_instance_valid(target_player) and is_inside_tree():
		target_player = NodeQuery.get_single_node_in_group(get_tree(), &"player")

	if is_instance_valid(target_player):
		var raw_inv: Variant = target_player.get(&"weapon_inventory_component")
		if raw_inv is Node and is_instance_valid(raw_inv):
			_cached_inventory = raw_inv
			return _cached_inventory
		var player_inv: Node = NodeQuery.find_first_child_of_type(
			target_player, WeaponInventoryComponent
		)
		if is_instance_valid(player_inv):
			_cached_inventory = player_inv
			return _cached_inventory

	if is_inside_tree():
		var group_inv: Node = get_tree().get_first_node_in_group(&"weapon_inventory")
		if is_instance_valid(group_inv):
			_cached_inventory = group_inv
			return _cached_inventory
	return null


## Finds registered [ThrowableWeapon] in inventory matching this weapon's [member ammo_type].
func _find_matching_throwable(inv: Node) -> ThrowableWeapon:
	if not is_instance_valid(inv):
		return null

	var raw_slots: Variant = inv.get(&"slots")
	if not (raw_slots is Array):
		return null
	var slots_arr: Array = raw_slots
	for w: Variant in slots_arr:
		if w is ThrowableWeapon and is_instance_valid(w):
			var candidate: ThrowableWeapon = w as ThrowableWeapon
			if candidate.ammo_type == ammo_type or candidate.weapon_tag == weapon_tag:
				return candidate
	return null
