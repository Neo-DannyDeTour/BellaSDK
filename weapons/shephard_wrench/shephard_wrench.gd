## First-person melee pipe wrench weapon ("ПАСТУХ МОДЕЛЬ 99") with light, heavy, and recoil anims.
class_name ShephardWrench
extends Node3D

# --------------------------------------
# SIGNALS
# --------------------------------------
## Emitted when a melee swing lands on a solid surface, physics body, or enemy.
signal melee_hit(collider: Object, hit_position: Vector3, damage: int, is_heavy: bool)

# --------------------------------------
# CONSTANTS
# --------------------------------------
## Preferred inventory slot index for the starting melee weapon.
const DEFAULT_MELEE_SLOT: int = 1

## Animation clip name for looping idle guard stance.
const ANIM_IDLE: StringName = &"idle"

## Animation clip name for fast diagonal light swing.
const ANIM_SWING_LIGHT: StringName = &"swing_light"

## Animation clip name for heavy overhead crush slam.
const ANIM_SWING_HEAVY: StringName = &"swing_heavy"

## Animation clip name for solid-contact recoil bounce.
const ANIM_HIT_IMPACT: StringName = &"hit_impact"

## Time in seconds from start of [constant ANIM_SWING_LIGHT] to strike apex (frame 11 / 60).
const LIGHT_HIT_TIME_SEC: float = 0.183

## Time in seconds from start of [constant ANIM_SWING_HEAVY] to strike apex (frame 20 / 60).
const HEAVY_HIT_TIME_SEC: float = 0.333

## Crossfade blend duration in seconds when returning to idle stance.
const IDLE_BLEND_SEC: float = 0.12

## Radius in meters for close-range sphere sweep fallback when center ray misses.
const SWEEP_FALLBACK_RADIUS: float = 0.18

## Physics collision mask hit by melee strikes (Environment, Interactive, Debris, Enemies).
const MELEE_HIT_MASK: int = (
	CollisionLayers.MASK_ENVIRONMENT
	| CollisionLayers.MASK_INTERACTIVE
	| CollisionLayers.MASK_DEBRIS
	| CollisionLayers.MASK_ENEMIES
)

## Method name invoked by the embedded Call Method Track at swing apex.
const METHOD_MELEE_HIT: StringName = &"_perform_melee_hit"

## Optional external glTF model path for the Shephard pipe wrench.
const WRENCH_MODEL_PATH: String = "res://assets/models/shephard_wrench/shephard_wrench.glb"

# --------------------------------------
# EXPORTS
# --------------------------------------
@export_category("Wrench Properties")
## Unique weapon identifier broadcast via [signal Events.active_weapon_changed].
@export var weapon_tag: String = "shephard_wrench"

## Preferred inventory slot number (1-5).
@export var default_slot: int = DEFAULT_MELEE_SLOT

## Melee strike reach distance in meters from camera eye.
@export_range(1.0, 4.0, 0.1) var reach_distance: float = 2.2

## Damage dealt by primary light swing.
@export_range(5, 100, 1) var light_damage: int = 25

## Damage dealt by secondary heavy overhead smash.
@export_range(10, 200, 5) var heavy_damage: int = 60

## Cooldown duration in seconds between light swings.
@export_range(0.15, 2.0, 0.05) var light_cooldown: float = 0.45

## Cooldown duration in seconds between heavy swings.
@export_range(0.3, 3.0, 0.05) var heavy_cooldown: float = 0.95

## Physics impulse magnitude applied to [RigidBody3D] targets on light hit.
@export var light_impulse: float = 7.5

## Physics impulse magnitude applied to [RigidBody3D] targets on heavy hit.
@export var heavy_impulse: float = 16.0

@export_category("Audio")
## Optional 3D whoosh sound played when initiating a swing.
@export var swing_whoosh_sfx: AudioStream

## Optional 3D metallic clang sound played when striking hard surfaces or props.
@export var hit_metal_sfx: AudioStream

## Optional 3D blunt impact thud played when striking enemies.
@export var hit_flesh_sfx: AudioStream

@export_category("Interaction Prompt")
## Floating 3D label rendering pickup instructions when dropped in the world.
@export var label: Label3D

## Sprite display rendering hardware button prompt icon.
@export var prompt_icon: Sprite3D

# --------------------------------------
# PUBLIC VARIABLES
# --------------------------------------
## True when mounted in the player's viewmodel holder.
var is_equipped: bool = false

# --------------------------------------
# PRIVATE VARIABLES
# --------------------------------------
## Active camera used for melee raycast during an in-flight swing.
var _active_camera: Camera3D = null

## Timestamp in milliseconds when the next swing is permitted.
var _next_swing_ready_msec: float = 0.0

## True if the currently executing swing is a heavy overhead attack.
var _pending_heavy_swing: bool = false

## Guards against duplicate hit evaluation within a single swing.
var _swing_hit_pending: bool = false

## Reusable sphere shape for close-range fallback sweeps (zero per-swing allocation).
var _fallback_sphere: SphereShape3D = null

## Cached RIDs excluded from melee traces (owning player body).
var _excluded_rids: Array[RID] = []

## Toggle state governing item text prompt visibility.
var _show_text_prompts: bool = true

# --------------------------------------
# ONREADY VARIABLES
# --------------------------------------
## Instanced 3D GLB model containing skeleton, mesh, and [AnimationPlayer].
@onready var model_root: Node3D = get_node_or_null("WrenchModel") as Node3D

## Embedded [AnimationPlayer] driving idle, swing, and recoil animations.
@onready var anim_player: AnimationPlayer = (
	get_node_or_null("WrenchModel/AnimationPlayer") as AnimationPlayer
)

## Physical collider body representing the world pickup.
@onready var static_body: StaticBody3D = get_node_or_null("StaticBody3D")

## Interaction component trigger node for world pickup.
@onready var interact_comp: InteractComponent = (
	get_node_or_null("StaticBody3D/InteractComponent") as InteractComponent
)

## Visual outline highlight component for world pickup.
@onready var highlight_comp: HighlightComponent = (
	get_node_or_null("HighlightComponent") as HighlightComponent
)


# --------------------------------------
# LIFECYCLE METHODS
# --------------------------------------
## Configures animation tracks, disables per-frame polling, and binds pickup or viewmodel mode.
func _ready() -> void:
	set_process(false)
	set_physics_process(false)

	_fallback_sphere = SphereShape3D.new()
	_fallback_sphere.radius = SWEEP_FALLBACK_RADIUS

	if not is_instance_valid(label):
		label = get_node_or_null("Label3D") as Label3D
	if not is_instance_valid(prompt_icon):
		prompt_icon = get_node_or_null("PromptIcon") as Sprite3D

	if is_instance_valid(label):
		label.hide()
	if is_instance_valid(prompt_icon):
		prompt_icon.hide()

	_ensure_wrench_model()
	_setup_animations()
	_bind_pickup_signals()

	if _is_mounted_in_viewmodel():
		_configure_as_equipped()
		print(weapon_tag, ": Ready as equipped Slot ", default_slot, " viewmodel.")
	else:
		_set_mesh_render_layers(CollisionLayers.RENDER_MASK_INTERACTIVE)
		print(weapon_tag, ": Ready as world pickup.")


## Mounts the optional glTF wrench model or a cached procedural fallback mesh.
func _ensure_wrench_model() -> void:
	if is_instance_valid(model_root):
		return

	var loaded_inst: Node = AssetResolver.instantiate_optional_scene(
		WRENCH_MODEL_PATH, &"weapons_models"
	)
	if loaded_inst is Node3D:
		loaded_inst.name = "WrenchModel"
		add_child(loaded_inst)
		model_root = loaded_inst as Node3D
		anim_player = loaded_inst.get_node_or_null("AnimationPlayer") as AnimationPlayer
		return

	var fallback_root: Node3D = Node3D.new()
	fallback_root.name = "WrenchModel"
	var handle_mesh: MeshInstance3D = MeshInstance3D.new()
	handle_mesh.name = "FallbackHandle"
	handle_mesh.mesh = AssetResolver.get_mesh("", &"weapons_models", Vector3(0.035, 0.36, 0.04))
	handle_mesh.material_override = AssetResolver.get_material(
		"", &"weapons_materials", Color(0.55, 0.16, 0.12, 1.0), 0.55, 0.45
	)
	handle_mesh.position = Vector3(0.0, 0.12, 0.0)
	fallback_root.add_child(handle_mesh)

	var jaw_mesh: MeshInstance3D = MeshInstance3D.new()
	jaw_mesh.name = "FallbackJaw"
	jaw_mesh.mesh = AssetResolver.get_mesh("", &"weapons_models", Vector3(0.055, 0.09, 0.09))
	jaw_mesh.material_override = AssetResolver.get_material(
		"", &"weapons_materials", Color(0.32, 0.34, 0.36, 1.0), 0.85, 0.35
	)
	jaw_mesh.position = Vector3(0.0, 0.30, -0.02)
	fallback_root.add_child(jaw_mesh)

	add_child(fallback_root)
	model_root = fallback_root


## Disconnects global signals when removed from the scene tree.
func _exit_tree() -> void:
	if is_instance_valid(Events):
		if Events.item_prompts_toggled.is_connected(_on_item_prompts_toggled):
			Events.item_prompts_toggled.disconnect(_on_item_prompts_toggled)
	if is_instance_valid(anim_player):
		if anim_player.animation_finished.is_connected(_on_animation_finished):
			anim_player.animation_finished.disconnect(_on_animation_finished)


# --------------------------------------
# PUBLIC METHODS
# --------------------------------------
## Equips the wrench into the player's [WeaponHolder] and registers it in Slot 1.
func equip_to_player(player_body: CharacterBody3D) -> void:
	if is_equipped or not is_instance_valid(player_body):
		return

	var holder: Node3D = _find_weapon_holder(player_body)
	if not is_instance_valid(holder):
		print(weapon_tag, ": Failed to locate WeaponHolder on player.")
		return

	if get_parent() != holder:
		reparent(holder, false)
	transform = Transform3D.IDENTITY

	_excluded_rids.clear()
	_excluded_rids.append(player_body.get_rid())
	_configure_as_equipped()

	var inv: WeaponInventoryComponent = _find_weapon_inventory(player_body)
	if is_instance_valid(inv):
		inv.register_weapon(self)
	if is_instance_valid(Events):
		Events.weapon_tag_displayed.emit(weapon_tag)
	print(weapon_tag, ": Equipped to player in Slot ", default_slot, ".")


## Executes a fast diagonal light melee swing (primary fire / LMB).
func shoot(player_camera: Camera3D) -> bool:
	return _start_swing(player_camera, false)


## Executes a heavy overhead crush slam (secondary fire / RMB).
func secondary_fire(player_camera: Camera3D) -> bool:
	return _start_swing(player_camera, true)


## Cancels any pending swing hit when the player switches away from this weapon.
func on_unequip() -> void:
	_swing_hit_pending = false
	_active_camera = null
	if is_instance_valid(anim_player) and anim_player.has_animation(ANIM_IDLE):
		anim_player.play(ANIM_IDLE)
	print(weapon_tag, ": Unequipped.")


## Synchronizes melee weapon HUD state (no ammunition counter required).
func sync_ammo_ui() -> void:
	pass


# --------------------------------------
# PRIVATE METHODS
# --------------------------------------
## Configures loop mode and injects Call Method Tracks for melee strike apexes.
func _setup_animations() -> void:
	if not is_instance_valid(anim_player):
		return

	if not anim_player.animation_finished.is_connected(_on_animation_finished):
		anim_player.animation_finished.connect(_on_animation_finished)

	if anim_player.has_animation(ANIM_IDLE):
		var idle_anim: Animation = anim_player.get_animation(ANIM_IDLE)
		if is_instance_valid(idle_anim):
			idle_anim.loop_mode = Animation.LOOP_LINEAR

	_ensure_hit_method_track(ANIM_SWING_LIGHT, LIGHT_HIT_TIME_SEC)
	_ensure_hit_method_track(ANIM_SWING_HEAVY, HEAVY_HIT_TIME_SEC)


## Adds a Call Method Track on [param anim_name] at [param hit_time] for melee strikes.
func _ensure_hit_method_track(anim_name: StringName, hit_time: float) -> void:
	if not is_instance_valid(anim_player) or not anim_player.has_animation(anim_name):
		return
	var anim: Animation = anim_player.get_animation(anim_name)
	if not is_instance_valid(anim):
		return

	var target_path: NodePath = anim_player.get_parent().get_path_to(self)
	for track_idx: int in range(anim.get_track_count()):
		if (
			anim.track_get_type(track_idx) == Animation.TYPE_METHOD
			and anim.track_get_path(track_idx) == target_path
		):
			return

	var new_track: int = anim.add_track(Animation.TYPE_METHOD)
	anim.track_set_path(new_track, target_path)
	var call_dict: Dictionary[String, Variant] = {
		"method": String(METHOD_MELEE_HIT),
		"args": [],
	}
	anim.track_insert_key(new_track, hit_time, call_dict)


## Connects pickup interaction and UI prompt signals.
func _bind_pickup_signals() -> void:
	if is_instance_valid(interact_comp):
		if not interact_comp.interacted.is_connected(_on_interacted):
			interact_comp.interacted.connect(_on_interacted)
		if not interact_comp.focused.is_connected(_on_focused):
			interact_comp.focused.connect(_on_focused)
		if not interact_comp.unfocused.is_connected(_on_unfocused):
			interact_comp.unfocused.connect(_on_unfocused)

	if is_instance_valid(Events):
		if not Events.item_prompts_toggled.is_connected(_on_item_prompts_toggled):
			Events.item_prompts_toggled.connect(_on_item_prompts_toggled)


## Returns true if this weapon is already parented under the player's viewmodel holder.
func _is_mounted_in_viewmodel() -> bool:
	var parent_node: Node = get_parent()
	if not is_instance_valid(parent_node):
		return false
	return parent_node is WeaponProceduralAnimator or parent_node.name == &"WeaponHolder"


## Switches visuals, collision, and animations into first-person equipped mode.
func _configure_as_equipped() -> void:
	is_equipped = true
	if is_instance_valid(static_body):
		static_body.collision_layer = 0
		static_body.collision_mask = 0
		var col: CollisionShape3D = (
			static_body.get_node_or_null("CollisionShape3D") as CollisionShape3D
		)
		if is_instance_valid(col):
			col.set_deferred(&"disabled", true)

	if is_instance_valid(highlight_comp):
		highlight_comp.set_process(false)
	if is_instance_valid(label):
		label.hide()
	if is_instance_valid(prompt_icon):
		prompt_icon.hide()

	_set_mesh_render_layers(CollisionLayers.RENDER_MASK_PLAYER)

	var player_node: Node = NodeQuery.find_ancestor_in_group(self, &"player")
	if player_node is CollisionObject3D:
		var player_col: CollisionObject3D = player_node as CollisionObject3D
		var rid: RID = player_col.get_rid()
		if not _excluded_rids.has(rid):
			_excluded_rids.append(rid)

	if is_instance_valid(anim_player) and anim_player.has_animation(ANIM_IDLE):
		anim_player.play(ANIM_IDLE)


## Starts either a light or heavy melee swing if cooldown has elapsed.
func _start_swing(player_camera: Camera3D, is_heavy: bool) -> bool:
	if not is_equipped or not is_instance_valid(player_camera):
		return false

	var now_msec: float = float(Time.get_ticks_msec())
	if now_msec < _next_swing_ready_msec:
		return false

	var cooldown_sec: float = heavy_cooldown if is_heavy else light_cooldown
	_next_swing_ready_msec = now_msec + cooldown_sec * 1000.0
	_pending_heavy_swing = is_heavy
	_swing_hit_pending = true
	_active_camera = player_camera

	var clip_name: StringName = ANIM_SWING_HEAVY if is_heavy else ANIM_SWING_LIGHT
	if is_instance_valid(anim_player) and anim_player.has_animation(clip_name):
		anim_player.stop()
		anim_player.play(clip_name)
	else:
		_perform_melee_hit()

	if swing_whoosh_sfx != null and is_instance_valid(AudioPool):
		AudioPool.play_sfx_3d(swing_whoosh_sfx, global_position)

	print(weapon_tag, ": Triggered ", String(clip_name), ".")
	return true


## Executes camera-forward raycast + sphere sweep fallback at swing apex.
func _perform_melee_hit() -> void:
	if not _swing_hit_pending or not is_instance_valid(_active_camera):
		return
	_swing_hit_pending = false

	var world: World3D = get_world_3d()
	if not is_instance_valid(world):
		return
	var space_state: PhysicsDirectSpaceState3D = world.direct_space_state
	if not is_instance_valid(space_state):
		return

	var origin: Vector3 = _active_camera.global_position
	var forward: Vector3 = -_active_camera.global_transform.basis.z.normalized()
	var target_end: Vector3 = origin + forward * reach_distance

	var hit: Dictionary = _trace_melee_ray(space_state, origin, target_end)
	if hit.is_empty():
		hit = _trace_melee_sphere_fallback(space_state, origin, forward)
	if hit.is_empty():
		return

	var collider_val: Variant = hit.get("collider")
	if not (collider_val is Object):
		return
	var collider: Object = collider_val as Object
	var pos_val: Variant = hit.get("position")
	var hit_pos: Vector3 = pos_val if pos_val is Vector3 else target_end
	var norm_val: Variant = hit.get("normal")
	var hit_normal: Vector3 = norm_val if norm_val is Vector3 else -forward

	var dmg: int = heavy_damage if _pending_heavy_swing else light_damage
	var impulse_mag: float = heavy_impulse if _pending_heavy_swing else light_impulse

	var hit_enemy: bool = _apply_melee_damage(collider, dmg, hit_pos, forward)
	_apply_melee_impulse(collider, hit_pos, forward * impulse_mag)

	if is_instance_valid(Events):
		Events.bullet_impact_requested.emit(hit_pos, hit_normal, collider)

	_play_impact_audio(hit_pos, hit_enemy)
	_play_hit_recoil()
	melee_hit.emit(collider, hit_pos, dmg, _pending_heavy_swing)
	print(weapon_tag, ": Melee hit ", collider, " for ", dmg, " dmg.")


## Casts primary center-screen ray for exact melee contact.
func _trace_melee_ray(
	space_state: PhysicsDirectSpaceState3D, origin: Vector3, target_end: Vector3
) -> Dictionary:
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		origin, target_end, MELEE_HIT_MASK, _excluded_rids
	)
	query.collide_with_areas = false
	query.collide_with_bodies = true
	return space_state.intersect_ray(query)


## Performs forgiving short-range sphere check when primary ray narrowly misses.
func _trace_melee_sphere_fallback(
	space_state: PhysicsDirectSpaceState3D, origin: Vector3, forward: Vector3
) -> Dictionary:
	var shape_query: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()
	shape_query.shape = _fallback_sphere
	shape_query.collision_mask = MELEE_HIT_MASK
	shape_query.exclude = _excluded_rids
	shape_query.collide_with_areas = false
	shape_query.collide_with_bodies = true
	shape_query.transform = Transform3D(Basis.IDENTITY, origin + forward * (reach_distance * 0.65))

	var results: Array[Dictionary] = space_state.intersect_shape(shape_query, 1)
	if results.is_empty():
		return {}

	var first_hit: Dictionary = results[0]
	var col_val: Variant = first_hit.get("collider")
	if not (col_val is Object):
		return {}
	var hit_point: Vector3 = origin + forward * (reach_distance * 0.65)
	if col_val is Node3D:
		hit_point = (col_val as Node3D).global_position
	return {
		"collider": col_val,
		"position": hit_point,
		"normal": -forward,
	}


## Delivers damage to [param collider] or its parent; returns true if target is an enemy.
func _apply_melee_damage(
	collider: Object, damage: int, hit_pos: Vector3, direction: Vector3
) -> bool:
	if not is_instance_valid(collider):
		return false
	CombatUtils.apply_damage(collider, damage, hit_pos, direction)
	return _is_enemy_collider(collider)


## Returns true if [param collider] or its parent belongs to the enemy collision layer.
func _is_enemy_collider(collider: Object) -> bool:
	if collider is CollisionObject3D:
		var col_obj: CollisionObject3D = collider as CollisionObject3D
		if (col_obj.collision_layer & CollisionLayers.MASK_ENEMIES) != 0:
			return true
	if collider is Node:
		var parent_node: Node = (collider as Node).get_parent()
		if parent_node is CollisionObject3D:
			var parent_col: CollisionObject3D = parent_node as CollisionObject3D
			return (parent_col.collision_layer & CollisionLayers.MASK_ENEMIES) != 0
	return false


## Applies directional impulse to struck [RigidBody3D] targets.
func _apply_melee_impulse(collider: Object, hit_pos: Vector3, impulse: Vector3) -> void:
	if collider is RigidBody3D:
		var body: RigidBody3D = collider as RigidBody3D
		body.apply_impulse(impulse, hit_pos - body.global_position)


## Plays flesh or metal impact sound through [AudioPool].
func _play_impact_audio(hit_pos: Vector3, hit_enemy: bool) -> void:
	if not is_instance_valid(AudioPool):
		return
	var stream: AudioStream = hit_flesh_sfx if hit_enemy else hit_metal_sfx
	if stream == null:
		stream = hit_metal_sfx if hit_metal_sfx != null else hit_flesh_sfx
	if stream != null:
		AudioPool.play_sfx_3d(stream, hit_pos)


## Interrupts active swing into the recoil bounce animation on solid hit.
func _play_hit_recoil() -> void:
	if is_instance_valid(anim_player) and anim_player.has_animation(ANIM_HIT_IMPACT):
		anim_player.stop()
		anim_player.play(ANIM_HIT_IMPACT)


## Applies [param layer_mask] recursively to all [MeshInstance3D] nodes under [member model_root].
func _set_mesh_render_layers(layer_mask: int) -> void:
	if not is_instance_valid(model_root):
		return
	var stack: Array[Node] = [model_root]
	while not stack.is_empty():
		var current: Node = stack.pop_back()
		if current is MeshInstance3D:
			var mesh_inst: MeshInstance3D = current as MeshInstance3D
			mesh_inst.layers = layer_mask
		for child: Node in current.get_children():
			stack.append(child)


## Locates the player's [WeaponHolder] socket node.
func _find_weapon_holder(player_body: Node) -> Node3D:
	var holder: Node = player_body.find_child("WeaponHolder", true, false)
	return holder as Node3D if holder is Node3D else null


## Locates the player's [WeaponInventoryComponent].
func _find_weapon_inventory(player_body: Node) -> WeaponInventoryComponent:
	var inv: Node = player_body.find_child("WeaponInventoryComponent", true, false)
	return inv as WeaponInventoryComponent if inv is WeaponInventoryComponent else null


## Blends smoothly back to idle stance when a one-shot swing or recoil clip finishes.
func _on_animation_finished(anim_name: StringName) -> void:
	if not is_equipped or anim_name == ANIM_IDLE:
		return
	if is_instance_valid(anim_player) and anim_player.has_animation(ANIM_IDLE):
		anim_player.play(ANIM_IDLE, IDLE_BLEND_SEC)


## Handles world pickup interaction triggered by the player.
func _on_interacted(interactor: Node) -> void:
	if is_equipped:
		return
	if interactor is CharacterBody3D:
		equip_to_player(interactor as CharacterBody3D)


## Shows pickup prompt when player looks at the world wrench.
func _on_focused() -> void:
	if is_equipped:
		return
	if is_instance_valid(label) and _show_text_prompts:
		label.show()
	if is_instance_valid(prompt_icon):
		prompt_icon.show()


## Hides pickup prompt when player looks away.
func _on_unfocused() -> void:
	if is_instance_valid(label):
		label.hide()
	if is_instance_valid(prompt_icon):
		prompt_icon.hide()


## Updates text prompt visibility when accessibility prompt setting changes.
func _on_item_prompts_toggled(enabled: bool) -> void:
	_show_text_prompts = enabled
	if not enabled and is_instance_valid(label):
		label.hide()
