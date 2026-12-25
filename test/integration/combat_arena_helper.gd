## Reusable headless 3D combat arena pairing MockPlayer, HealthComponent, and FactionComponent.
class_name CombatArenaHelper
extends Node3D

## Physics mask matching hitscan/shotgun rays against world geometry and enemies.
const COMBAT_RAY_MASK: int = (
	CollisionLayers.MASK_ENVIRONMENT
	| CollisionLayers.MASK_ENEMIES
	| CollisionLayers.MASK_INTERACTIVE
)

## Preloaded melee weapon scene for close-quarters integration tests.
const WRENCH_SCENE: PackedScene = preload("res://weapons/shephard_wrench/shephard_wrench.tscn")

## Preloaded smoke grenade throwable weapon scene.
const SMOKE_WEAPON_SCENE: PackedScene = preload(
	"res://weapons/smoke_grenade/smoke_grenade_weapon.tscn"
)

## Preloaded signal rocket throwable weapon scene.
const ROCKET_WEAPON_SCENE: PackedScene = preload(
	"res://weapons/signal_rocket/signal_rocket_weapon.tscn"
)

## Ground plane body on Environment layer supporting grounded enemies and floor raycasts.
var floor_body: StaticBody3D = null

## Headless MockPlayer configured with health, faction, collision, camera, and weapon inventory.
var player: MockPlayer = null

## Active first-person Camera3D mounted on [member player].
var camera: Camera3D = null

## WeaponHolder socket node mounted under [member camera].
var weapon_holder: Node3D = null

## WeaponInventoryComponent attached to [member player].
var weapon_inventory: WeaponInventoryComponent = null

## Player HealthComponent reference exposed for direct assertions.
var player_health: HealthComponent = null

## Player FactionComponent configured as PLAYER hostile to ENEMY.
var player_faction: FactionComponent = null


## Builds and mounts a fresh [CombatArenaHelper] onto [param test_suite] via add_child_autofree.
static func create_in_test(test_suite: GutTest) -> CombatArenaHelper:
	var arena: CombatArenaHelper = CombatArenaHelper.new()
	arena.name = "CombatArena"
	test_suite.add_child_autofree(arena)
	arena.setup_arena()
	return arena


## Initializes floor collision, MockPlayer combat actor, camera, and faction/health components.
func setup_arena() -> void:
	_build_floor()
	_build_player()


## Aims [member camera] from eye height directly at [param world_target].
func aim_player_at(world_target: Vector3) -> void:
	if not is_instance_valid(camera):
		return
	var eye_pos: Vector3 = camera.global_position
	var delta_vec: Vector3 = world_target - eye_pos
	if delta_vec.length_squared() < 0.0001:
		return
	var up_axis: Vector3 = (
		Vector3.FORWARD if absf(delta_vec.normalized().dot(Vector3.UP)) > 0.99 else Vector3.UP
	)
	camera.look_at(world_target, up_axis)


## Spawns a static environment wall box inside the arena for occlusion and cover tests.
func spawn_wall(world_pos: Vector3, size: Vector3, prop_tag: StringName = &"") -> StaticBody3D:
	var wall: StaticBody3D = StaticBody3D.new()
	wall.name = "ArenaWall"
	wall.collision_layer = CollisionLayers.MASK_ENVIRONMENT
	wall.collision_mask = CollisionLayers.MASK_NONE
	var col: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = size
	col.shape = box
	wall.add_child(col)
	add_child(wall)
	wall.global_position = world_pos
	if prop_tag != &"":
		wall.set_meta(&"prop_tag", prop_tag)
		wall.add_to_group(&"tagged_prop")
	return wall


## Instantiates and equips [ShephardWrench] onto [member player].
func equip_melee_wrench() -> ShephardWrench:
	var wrench: ShephardWrench = WRENCH_SCENE.instantiate() as ShephardWrench
	add_child(wrench)
	wrench.equip_to_player(player)
	return wrench


## Instantiates and equips [SmokeGrenadeWeapon] onto [member player].
func equip_smoke_grenade(ammo: int = 2) -> ThrowableWeapon:
	var grenade: ThrowableWeapon = SMOKE_WEAPON_SCENE.instantiate() as ThrowableWeapon
	grenade.current_ammo = ammo
	add_child(grenade)
	grenade.equip_to_player(player)
	return grenade


## Instantiates and equips [SignalRocketWeapon] onto [member player].
func equip_signal_rocket(ammo: int = 2) -> ThrowableWeapon:
	var rocket: ThrowableWeapon = ROCKET_WEAPON_SCENE.instantiate() as ThrowableWeapon
	rocket.current_ammo = ammo
	add_child(rocket)
	rocket.equip_to_player(player)
	return rocket


## Casts a hitscan ray from [member camera] and delivers damage respecting [FactionComponent].
func fire_hitscan_ray(
	damage: int, max_range: float = 50.0, require_hostile: bool = true
) -> Dictionary:
	var dir: Vector3 = -camera.global_transform.basis.z.normalized()
	return _cast_and_apply_ray(camera.global_position, dir, damage, max_range, require_hostile)


## Casts a multi-pellet shotgun cone from [member camera] and returns all hit results.
func fire_shotgun_spread(
	pellet_count: int = 8,
	damage_per_pellet: int = 10,
	spread_deg: float = 1.5,
	max_range: float = 50.0,
	require_hostile: bool = true
) -> Array[Dictionary]:
	var hits: Array[Dictionary] = []
	var origin: Vector3 = camera.global_position
	var base_basis: Basis = camera.global_transform.basis
	var forward: Vector3 = -base_basis.z.normalized()
	var spread_rad: float = deg_to_rad(spread_deg)

	for i: int in range(pellet_count):
		var angle: float = (TAU / float(maxi(pellet_count, 1))) * float(i)
		var ring: float = 0.0 if i == 0 else spread_rad * 0.5
		var pellet_dir: Vector3 = (
			(forward + base_basis.x * (cos(angle) * ring) + base_basis.y * (sin(angle) * ring))
			. normalized()
		)
		var res: Dictionary = _cast_and_apply_ray(
			origin, pellet_dir, damage_per_pellet, max_range, require_hostile
		)
		if not res.is_empty():
			hits.append(res)

	return hits


## Sweeps root-level throwable projectiles, fog clouds, and SmokeManager registrations.
func cleanup_world_spawns() -> void:
	if not is_inside_tree():
		return
	var root: Window = get_tree().root
	for class_pattern: String in [
		"SmokeGrenadeProjectile",
		"SignalRocketProjectile",
		"SmokeGrenadeCloud",
		"FogVolume",
	]:
		for node: Node in root.find_children("*", class_pattern, true, false):
			if is_instance_valid(node) and not node.is_queued_for_deletion():
				node.queue_free()

	var smoke_manager: Node = root.get_node_or_null("SmokeManager")
	if is_instance_valid(smoke_manager) and smoke_manager.has_method(&"clear_all"):
		smoke_manager.call(&"clear_all")


## Builds a large static floor collider so grounded enemies and raycasts have solid terrain.
func _build_floor() -> void:
	floor_body = StaticBody3D.new()
	floor_body.name = "ArenaFloor"
	floor_body.collision_layer = CollisionLayers.MASK_ENVIRONMENT
	floor_body.collision_mask = CollisionLayers.MASK_NONE
	var col: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(80.0, 1.0, 80.0)
	col.shape = box
	floor_body.add_child(col)
	add_child(floor_body)
	floor_body.global_position = Vector3(0.0, -0.5, 0.0)


## Assembles MockPlayer with PhysicsBody collider, Camera3D, WeaponInventory, Health, and Faction.
func _build_player() -> void:
	player = MockPlayer.new()
	player.name = "ArenaMockPlayer"
	player.add_to_group(&"player")
	player.collision_layer = CollisionLayers.MASK_PLAYER
	player.collision_mask = CollisionLayers.MASK_ENVIRONMENT | CollisionLayers.MASK_ENEMIES

	var body_col: CollisionShape3D = CollisionShape3D.new()
	body_col.name = "CollisionShape3D"
	var capsule: CapsuleShape3D = CapsuleShape3D.new()
	capsule.radius = 0.4
	capsule.height = 1.8
	body_col.shape = capsule
	body_col.position = Vector3(0.0, 0.9, 0.0)
	player.add_child(body_col)

	camera = Camera3D.new()
	camera.name = "Camera3D"
	camera.position = Vector3(0.0, 1.6, 0.0)
	player.add_child(camera)

	weapon_holder = Node3D.new()
	weapon_holder.name = "WeaponHolder"
	camera.add_child(weapon_holder)

	weapon_inventory = WeaponInventoryComponent.new()
	weapon_inventory.name = "WeaponInventoryComponent"
	weapon_inventory.weapon_holder = weapon_holder
	weapon_inventory.camera = camera
	player.add_child(weapon_inventory)

	var components_node: Node = player.get_node_or_null("Components")
	if components_node == null:
		components_node = Node.new()
		components_node.name = "Components"
		player.add_child(components_node)

	player_health = player.health_component
	if is_instance_valid(player_health):
		player_health.is_player_health = true
		player_health.max_health = 100
		player_health.current_health = 100

	player_faction = FactionComponent.new()
	player_faction.name = "FactionComponent"
	player_faction.faction = Types.Faction.PLAYER
	player_faction.hostile_mask = int(Types.Faction.ENEMY)
	player_faction.is_passive = false
	components_node.add_child(player_faction)

	add_child(player)
	player.global_position = Vector3.ZERO
	camera.current = true


## Executes a single combat raycast and applies damage if the struck actor is hostile.
func _cast_and_apply_ray(
	origin: Vector3, dir: Vector3, damage: int, max_range: float, require_hostile: bool
) -> Dictionary:
	var world: World3D = get_world_3d()
	if not is_instance_valid(world):
		return {}
	var space_state: PhysicsDirectSpaceState3D = world.direct_space_state
	if not is_instance_valid(space_state):
		return {}

	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		origin, origin + dir * max_range, COMBAT_RAY_MASK, [player.get_rid()]
	)
	query.collide_with_bodies = true
	query.collide_with_areas = false

	var hit: Dictionary = space_state.intersect_ray(query)
	if hit.is_empty():
		return {}

	var collider_val: Variant = hit.get("collider")
	if not (collider_val is Node):
		return hit

	var target_node: Node = collider_val as Node
	var hit_pos: Vector3 = hit.get("position", origin + dir * max_range) as Vector3
	var target_faction: FactionComponent = FactionComponent.get_faction_component(target_node)

	if require_hostile and is_instance_valid(target_faction):
		if not player_faction.is_hostile_to(target_faction):
			hit["damaged"] = false
			return hit

	if target_node.has_method(&"take_damage"):
		target_node.call(&"take_damage", damage, hit_pos, dir)
		hit["damaged"] = true
	else:
		var hc: HealthComponent = _resolve_health_component(target_node)
		if is_instance_valid(hc):
			hc.take_damage(damage)
			hit["damaged"] = true
		else:
			hit["damaged"] = false

	return hit


## Finds a [HealthComponent] attached to [param target_node].
func _resolve_health_component(target_node: Node) -> HealthComponent:
	var direct: Node = target_node.get_node_or_null("Components/HealthComponent")
	if direct is HealthComponent:
		return direct as HealthComponent
	var child: Node = target_node.get_node_or_null("HealthComponent")
	if child is HealthComponent:
		return child as HealthComponent
	var found: Node = NodeQuery.find_first_child_of_type(target_node, HealthComponent)
	return found as HealthComponent if found is HealthComponent else null
