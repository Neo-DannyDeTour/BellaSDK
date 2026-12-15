## Base class for hitscan firearms managing raycast firing, cooldowns, ammo, and muzzle VFX.
class_name HitscanWeapon
extends Node3D

# --------------------------------------
# CONSTANTS
# --------------------------------------
## Render layer bitmask for equipped first-person viewmodels (Layer 2).
const RENDER_LAYER_PLAYER: int = CollisionLayers.RENDER_MASK_PLAYER

## Render layer bitmask for unequipped world pickup meshes (Layer 3).
const RENDER_LAYER_INTERACTIVE: int = CollisionLayers.RENDER_MASK_INTERACTIVE

## Default physics collision mask for hitscan bullet raycasts.
const DEFAULT_RAY_MASK: int = (
	CollisionLayers.MASK_ENVIRONMENT
	| CollisionLayers.MASK_INTERACTIVE
	| CollisionLayers.MASK_DEBRIS
	| CollisionLayers.MASK_ENEMIES
)

# --------------------------------------
# EXPORTS
# --------------------------------------
@export_category("Weapon Properties")
## Unique string identifier broadcast with weapon HUD events.
@export var weapon_tag: String = "revolver"

## Preferred inventory slot number ranging from 1 to 5.
@export var default_slot: int = 2

## Damage applied per raycast hit to damageable targets.
@export var damage_per_shot: int = 25

## Maximum raycast distance in meters for hitscan shots.
@export var max_range: float = 50.0

## Minimum cooldown interval between shots in seconds.
@export_range(0.05, 5.0, 0.05) var fire_rate: float = 0.5

## Number of raycast pellets fired per trigger pull.
@export var projectile_count: int = 1

## Cone spread angle in degrees applied to each pellet ray.
@export var spread_angle: float = 0.0

@export_category("Ammunition")
## Ammunition category identifier matching [AmmoBox] pickups.
@export var ammo_type: StringName = &"revolver"

## Maximum rounds held in a loaded magazine or cylinder.
@export var ammo_capacity: int = 6

## Current rounds loaded in the weapon.
@export var current_ammo: int = 6

## Reserve rounds available for reloading.
@export var reserve_ammo: int = 6

@export_category("Interaction Prompt")
## Floating 3D label displaying pickup instructions in the world.
@export var label: Label3D

## Sprite display rendering hardware button prompt icon.
@export var prompt_icon: Sprite3D

# --------------------------------------
# PUBLIC VARIABLES
# --------------------------------------
## Active equipping state flag controlling whether firing is allowed.
var is_equipped: bool = false

## Cached muzzle flash VFX controller mounted under MuzzlePoint.
var muzzle_flash: MuzzleFlash = null

# --------------------------------------
# PRIVATE VARIABLES
# --------------------------------------
## Monotonic millisecond timestamp when the weapon last fired.
var _last_shot_time_ms: int = -1000000

## Cached reference to the owning [WeaponInventoryComponent].
var _cached_inventory: Node = null

## Cached muzzle origin marker node.
var _muzzle_point: Marker3D = null

## Cached world pickup interaction component.
var _interact_comp: InteractComponent = null

## Cached world pickup static collider body.
var _static_body: StaticBody3D = null


# --------------------------------------
# LIFECYCLE METHODS
# --------------------------------------
## Caches optional child nodes, hides world prompts, and connects pickup signals.
func _ready() -> void:
	set_process(false)
	set_physics_process(false)

	_muzzle_point = get_node_or_null("MuzzlePoint") as Marker3D
	muzzle_flash = get_node_or_null("MuzzlePoint/MuzzleFlash") as MuzzleFlash
	_static_body = get_node_or_null("StaticBody3D") as StaticBody3D
	_interact_comp = get_node_or_null("StaticBody3D/InteractComponent") as InteractComponent

	if not is_instance_valid(label):
		label = get_node_or_null("Label3D") as Label3D
	if not is_instance_valid(prompt_icon):
		prompt_icon = get_node_or_null("PromptIcon") as Sprite3D

	if is_instance_valid(label):
		label.hide()
	if is_instance_valid(prompt_icon):
		prompt_icon.hide()

	if is_instance_valid(_interact_comp):
		Utilities.safe_connect(_interact_comp.focused, _on_interact_focused)
		Utilities.safe_connect(_interact_comp.unfocused, _on_interact_unfocused)
		Utilities.safe_connect(_interact_comp.interacted, _on_interact_component_interacted)


# --------------------------------------
# PUBLIC METHODS
# --------------------------------------
## Fires a hitscan shot from [param camera] if equipped, loaded, and off cooldown.
func shoot(camera: Camera3D) -> bool:
	if not is_equipped:
		return false
	if current_ammo <= 0:
		return false

	var now_ms: int = Time.get_ticks_msec()
	var cooldown_ms: int = int(roundf(fire_rate * 1000.0))
	if now_ms - _last_shot_time_ms < cooldown_ms:
		return false

	_last_shot_time_ms = now_ms
	current_ammo -= 1

	if is_instance_valid(muzzle_flash):
		muzzle_flash.trigger()

	if is_instance_valid(camera):
		_execute_shot_rays(camera)

	_on_shot_fired()
	sync_ammo_ui()
	return true


## Transfers rounds from [member reserve_ammo] into [member current_ammo] up to capacity.
func reload() -> void:
	if current_ammo >= ammo_capacity or reserve_ammo <= 0:
		return

	var needed: int = ammo_capacity - current_ammo
	var to_load: int = mini(needed, reserve_ammo)
	current_ammo += to_load
	reserve_ammo -= to_load
	sync_ammo_ui()


## Emits [signal Events.weapon_ammo_changed] with current magazine, reserve, and capacity counts.
func sync_ammo_ui() -> void:
	if is_instance_valid(Events):
		Events.weapon_ammo_changed.emit(current_ammo, reserve_ammo, ammo_capacity)


## Attaches this weapon to [param player_body]'s inventory socket and disables world pickup physics.
func equip_to_player(player_body: CharacterBody3D) -> void:
	is_equipped = true

	if is_instance_valid(label):
		label.hide()
	if is_instance_valid(prompt_icon):
		prompt_icon.hide()
	if is_instance_valid(_static_body):
		_static_body.collision_layer = CollisionLayers.MASK_NONE
		_static_body.collision_mask = CollisionLayers.MASK_NONE

	var inv: WeaponInventoryComponent = (
		player_body.get_node_or_null("WeaponInventoryComponent") as WeaponInventoryComponent
	)
	if is_instance_valid(inv):
		_cached_inventory = inv
		if is_instance_valid(inv.weapon_holder):
			if get_parent() != inv.weapon_holder:
				if get_parent() != null:
					get_parent().remove_child(self)
				inv.weapon_holder.add_child(self)
			transform = Transform3D.IDENTITY
		inv.register_weapon(self)
	sync_ammo_ui()


# --------------------------------------
# PRIVATE METHODS
# --------------------------------------
## Hook invoked immediately after a valid shot consumes ammo and fires rays.
func _on_shot_fired() -> void:
	pass


## Casts [member projectile_count] hitscan rays from [param camera] with optional spread.
func _execute_shot_rays(camera: Camera3D) -> void:
	var world: World3D = camera.get_world_3d()
	if not is_instance_valid(world):
		return

	var space_state: PhysicsDirectSpaceState3D = world.direct_space_state
	var origin: Vector3 = camera.global_position
	var forward: Vector3 = -camera.global_transform.basis.z.normalized()
	var spread_rad: float = deg_to_rad(spread_angle)
	var smoke_mgr: Node = get_node_or_null("/root/SmokeManager")

	for _i: int in range(maxi(projectile_count, 1)):
		var shot_dir: Vector3 = _apply_spread(forward, camera.global_transform.basis, spread_rad)
		var end_pos: Vector3 = origin + shot_dir * max_range

		if is_instance_valid(smoke_mgr) and smoke_mgr.has_method(&"add_bullet_hole"):
			smoke_mgr.call(&"add_bullet_hole", origin, shot_dir, max_range)

		var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
			origin, end_pos, DEFAULT_RAY_MASK
		)
		var result: Dictionary = space_state.intersect_ray(query)
		if not result.is_empty():
			_process_hit(result, shot_dir)


## Applies random angular cone spread to [param forward] using [param basis].
func _apply_spread(forward: Vector3, basis: Basis, spread_rad: float) -> Vector3:
	if spread_rad <= 0.0:
		return forward
	var yaw: float = randf_range(-spread_rad, spread_rad)
	var pitch: float = randf_range(-spread_rad, spread_rad)
	var dir: Vector3 = forward.rotated(basis.y.normalized(), yaw)
	dir = dir.rotated(basis.x.normalized(), pitch)
	return dir.normalized()


## Processes a single raycast hit result, applying damage and emitting bullet impact VFX.
func _process_hit(result: Dictionary, shot_dir: Vector3) -> void:
	var collider_var: Variant = result.get("collider")
	var collider: Object = collider_var as Object if collider_var is Object else null
	var pos_var: Variant = result.get("position", Vector3.ZERO)
	var hit_pos: Vector3 = pos_var as Vector3 if pos_var is Vector3 else Vector3.ZERO
	var norm_var: Variant = result.get("normal", Vector3.UP)
	var hit_normal: Vector3 = norm_var as Vector3 if norm_var is Vector3 else Vector3.UP

	if is_instance_valid(Events):
		Events.bullet_impact_requested.emit(hit_pos, hit_normal, collider)

	if is_instance_valid(collider) and collider.has_method(&"take_damage"):
		collider.call(&"take_damage", damage_per_shot, hit_pos, shot_dir)


## Shows the world interaction prompt label when looked at while unequipped.
func _on_interact_focused() -> void:
	if is_equipped:
		return
	if is_instance_valid(label):
		label.show()


## Hides the world interaction prompt label when gaze leaves the pickup.
func _on_interact_unfocused() -> void:
	if is_instance_valid(label):
		label.hide()


## Equips the weapon when interacted with by a player [CharacterBody3D].
func _on_interact_component_interacted(player_body: Node) -> void:
	if is_equipped:
		return
	if player_body is CharacterBody3D:
		equip_to_player(player_body as CharacterBody3D)
