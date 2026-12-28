## Manages player item picking, throwing, inventory anchoring, and scanner routing.
class_name PlayerInteractionComponent
extends Node

## Minimum mass in kilograms required for an object to be considered heavy.
const HEAVY_OBJECT_MASS_THRESHOLD: float = 10.0

## Cooldown duration in milliseconds after dropping before re-grab is allowed.
const DROP_REPICK_COOLDOWN_MSEC: int = 400

## Maximum distance in meters for acquiring a wolf claw attack target.
const CLAW_ATTACK_RANGE: float = 10.0

## Squared maximum distance in meters for acquiring a wolf claw attack target.
const CLAW_ATTACK_RANGE_SQ: float = 100.0

## Minimum dot product between camera forward and target (approx 35 deg cone).
const CLAW_AIM_DOT_THRESHOLD: float = 0.819

## Lunge travel speed in meters per second during wolf claw attack.
const CLAW_LUNGE_SPEED: float = 35.0

## Damage dealt by wolf claw lunge attack.
const CLAW_ATTACK_DAMAGE: int = 100

## Candidate groups queried when scanning for wolf claw targets.
const CLAW_TARGET_GROUPS: Array[StringName] = [&"enemy", &"enemies"]

## Interval in seconds between full wolf claw target scans (20 Hz).
const CLAW_SCAN_INTERVAL: float = 0.05

## Maximum number of line-of-sight raycasts executed per wolf claw scan.
const MAX_CLAW_RAYCASTS: int = 4

## Padding in meters added to claw attack range for coarse position pre-filtering.
const CLAW_COARSE_RANGE_PADDING: float = 2.0

## Squared coarse pre-filter radius in meters before faction and AABB lookups.
const CLAW_COARSE_RANGE_SQ: float = (
	(CLAW_ATTACK_RANGE + CLAW_COARSE_RANGE_PADDING)
	* (CLAW_ATTACK_RANGE + CLAW_COARSE_RANGE_PADDING)
)

## Optional capability hook queried on held items before allowing mid-air drops.
const METHOD_CAN_DROP: StringName = &"can_drop"

@export_category("Item Handling")
## Impulse force magnitude applied when throwing a held physical item.
@export var throw_strength: float = 15.0

@export_category("Node References")
## Shape cast used for detecting short-range physics items to grab.
@export var interact_cast: ShapeCast3D

## Marker indicating anchor point for picked-up items in front of player.
@export var hold_position: Marker3D

## Socket node holding equipped weapons and tools for the player.
@export var weapon_holder: Node3D

## Reference to the primary player camera node.
@export var camera: Camera3D

## Reference to the [InteractionScanner] sub-component.
@export var interaction_scanner: InteractionScanner

## Injected reference to the player's [WeaponInventoryComponent].
@export var weapon_inventory: WeaponInventoryComponent

## Reference to the parent [CharacterBody3D] character entity.
var player: CharacterBody3D = null

## The [RigidBody3D] currently carried by the player.
var held_item: RigidBody3D = null:
	set(value):
		var changed: bool = held_item != value
		held_item = value
		if changed:
			var is_holding: bool = is_instance_valid(held_item)
			print("InteractionComponent: Held item state changed -> ", is_holding)
			Events.held_item_changed.emit(is_holding)

## Indicates whether the player is currently operating fixed machinery.
var is_operating_machine: bool = false

## Tracks if a carried object or lifting state restricts sprint and jump.
var is_heavy_carrying: bool = false

## Indicates whether the player is carrying a heavy two-handed object.
var is_heavy_lifting: bool = false:
	set(value):
		is_heavy_lifting = value
		update_heavy_carry_state()

## Yaw heading baseline used for heavy lifting rotation clamping.
var heavy_lift_yaw_base: float = 0.0

## Indicates whether terminal focus mode is currently active.
var is_in_terminal_mode: bool = false

## Currently locked hostile target [Node3D] for wolf claw attack.
var current_claw_target: Node3D = null

## Timestamp in milliseconds of the last grab execution.
var _last_grab_time: int = 0

## Timestamp in milliseconds of the last drop execution to debounce re-grabs.
var _last_drop_time: int = 0

## Tracks whether a wolf claw lunge tween is actively executing.
var _is_claw_lunging: bool = false

## Active managed tween driving wolf claw lunge motion.
var _claw_lunge_tween: Tween = null

## Reusable RID exclusion array for wolf claw line-of-sight raycasts.
var _claw_exclude_rids: Array[RID] = []

## Elapsed time accumulator throttling full wolf claw target scans.
var _claw_scan_timer: float = CLAW_SCAN_INTERVAL

## Tracks whether a locked wolf claw target was last emitted to the HUD.
var _has_emitted_claw_target: bool = false

## Last world center coordinate emitted via Events.claw_target_updated.
var _last_claw_target_pos: Vector3 = Vector3.ZERO

## Reusable per-scan instance-ID dictionary deduplicating enemies across groups.
var _claw_seen_ids: Dictionary = {}

## Preallocated candidate node buffer ranked before claw line-of-sight raycasts.
var _claw_candidate_nodes: Array[Node3D] = []

## Preallocated candidate center positions aligned with _claw_candidate_nodes.
var _claw_candidate_centers: Array[Vector3] = []

## Preallocated candidate scores aligned with _claw_candidate_nodes.
var _claw_candidate_scores: PackedFloat32Array = PackedFloat32Array()

## Number of line-of-sight raycasts executed during the most recent claw scan.
var _last_claw_scan_raycast_count: int = 0

## Number of unique candidate nodes evaluated during the most recent claw scan.
var _last_claw_scan_evaluated_count: int = 0

## Cumulative count of full wolf claw target scans executed.
var _total_claw_scan_count: int = 0

## Cumulative count of wolf claw line-of-sight raycasts executed.
var _total_claw_raycast_count: int = 0

## Reusable transition payload dictionary for claw lunge air state transition.
var _claw_transition_msg: Dictionary = {&"jump": true}

## Tracks continuous hold duration in seconds on the reload action button.
var _reload_hold_time: float = 0.0

## Indicates whether hold reload triggered inspect on current press.
var _reload_hold_inspect_triggered: bool = false

## Suppresses stale just-triggered inspect frames drained while in terminal mode.
var _suppress_inspect_until_trigger_clears: bool = false

## Suppresses stale same-frame secondary_fire presses captured while in terminal mode.
var _suppress_secondary_fire_until_trigger_clears: bool = false


## Disables unused per-frame callbacks; component is ticked by [Player].
func _ready() -> void:
	set_process(false)
	set_physics_process(false)


## Disconnects global event bus listeners when leaving the scene tree.
func _exit_tree() -> void:
	if is_instance_valid(Events) and Events.item_dropped.is_connected(_on_global_item_dropped):
		Events.item_dropped.disconnect(_on_global_item_dropped)


## Initializes component, caches player, and binds scanner and event listeners.
func initialize(p_player: CharacterBody3D) -> void:
	print("InteractionComponent: initialize() called. Caching player reference.")
	player = p_player

	if not is_instance_valid(weapon_inventory) and is_instance_valid(player):
		if "weapon_inventory" in player:
			var raw_inv: Variant = player.get("weapon_inventory")
			if raw_inv is WeaponInventoryComponent:
				weapon_inventory = raw_inv
		if not is_instance_valid(weapon_inventory):
			var found_inv: Node = NodeQuery.find_first_child_of_type(
				player, WeaponInventoryComponent
			)
			if found_inv is WeaponInventoryComponent:
				weapon_inventory = found_inv

	if (
		is_instance_valid(interaction_scanner)
		and interaction_scanner.has_method(&"setup_master_link")
	):
		interaction_scanner.setup_master_link(self)

	Utilities.safe_connect(Events.item_dropped, _on_global_item_dropped)


## Evaluates physics frame tick updates and polls action inputs consistently.
func process_interaction(delta: float) -> void:
	if is_instance_valid(interaction_scanner):
		interaction_scanner.process_interaction(delta)

	if is_in_terminal_mode:
		_process_terminal_mode_interaction()
		return

	_process_wolf_claw_targeting(delta)

	if is_instance_valid(held_item):
		var is_throw_triggered: bool = (
			GestureInputManager.consume_buffered_action("shoot")
			or GestureInputManager.consume_buffered_action("grenade_throw")
		)

		if is_throw_triggered:
			print("InteractionComponent: Throw input validated. Throwing item.")
			throw_held_item()
			return

	var is_interact_triggered: bool = GestureInputManager.consume_buffered_action("interact")

	if is_interact_triggered:
		if is_instance_valid(held_item):
			if (
				held_item.has_method(METHOD_CAN_DROP)
				and held_item.call(METHOD_CAN_DROP, player) == false
			):
				return

			if Time.get_ticks_msec() - _last_grab_time < 200:
				return

			print("InteractionComponent: Interact pressed while holding. Drop.")
			drop_held_item()
			return

		var time_since_drop: int = Time.get_ticks_msec() - _last_drop_time
		if time_since_drop < DROP_REPICK_COOLDOWN_MSEC:
			return

		if _try_pick_up():
			return

		if is_instance_valid(interaction_scanner):
			print("InteractionComponent: Forwarding interact to scanner.")
			interaction_scanner.handle_interact_input()
			return

	if not is_instance_valid(held_item):
		var is_grenade_triggered: bool = GestureInputManager.consume_buffered_action(
			"grenade_throw"
		)
		if is_grenade_triggered and is_instance_valid(weapon_inventory):
			print("InteractionComponent: Quick grenade throw triggered.")
			weapon_inventory.quick_throw_grenade()

		var is_shoot_triggered: bool = GestureInputManager.consume_buffered_action("shoot")
		if is_shoot_triggered:
			print("InteractionComponent: Processing shoot trigger.")
			if is_instance_valid(weapon_inventory) and weapon_inventory.has_pending_slot():
				print("InteractionComponent: Confirming pending weapon slot without firing.")
				weapon_inventory.confirm_pending_slot()
				return
			if is_instance_valid(player) and player.get(&"is_wolf_mode") == true:
				if is_instance_valid(current_claw_target) and not _is_claw_lunging:
					_execute_claw_lunge(current_claw_target)
				return
			if is_instance_valid(weapon_inventory):
				weapon_inventory.shoot_active_weapon()
			elif is_instance_valid(interaction_scanner):
				interaction_scanner.handle_shoot_input()

		var is_secondary_just_pressed: bool = (
			InputMap.has_action(&"secondary_fire")
			and Input.is_action_just_pressed(&"secondary_fire")
		)
		if not is_secondary_just_pressed:
			_suppress_secondary_fire_until_trigger_clears = false

		if (
			is_secondary_just_pressed
			and not _suppress_secondary_fire_until_trigger_clears
			and is_instance_valid(weapon_inventory)
		):
			if weapon_inventory.has_pending_slot():
				print("InteractionComponent: Canceling pending weapon slot via secondary_fire.")
				weapon_inventory.cancel_pending_slot()
			else:
				print("InteractionComponent: Processing secondary_fire trigger.")
				weapon_inventory.secondary_fire_active_weapon()

		if not GestureInputManager.is_action_just_triggered("weapon_inspect"):
			_suppress_inspect_until_trigger_clears = false
		var is_inspect_triggered: bool = (
			GestureInputManager.consume_buffered_action("weapon_inspect")
			or (
				not _suppress_inspect_until_trigger_clears
				and GestureInputManager.is_action_just_triggered("weapon_inspect")
			)
		)

		if InputMap.has_action("reload") and Input.is_action_pressed("reload"):
			_reload_hold_time += delta
			if _reload_hold_time >= 0.45 and not _reload_hold_inspect_triggered:
				_reload_hold_inspect_triggered = true
				is_inspect_triggered = true
				print("InteractionComponent: Held reload detected -> triggering inspect.")
		else:
			_reload_hold_time = 0.0
			_reload_hold_inspect_triggered = false

		if is_inspect_triggered and is_instance_valid(weapon_inventory):
			print("InteractionComponent: Triggering weapon inspect.")
			weapon_inventory.inspect_active_weapon()

		var is_reload_triggered: bool = GestureInputManager.consume_buffered_action("reload")
		if is_reload_triggered and not _reload_hold_inspect_triggered:
			var loco: PlayerLocomotionComponent = _get_player_locomotion(player)
			var is_sprinting: bool = is_instance_valid(loco) and loco.sprint_active
			if is_sprinting:
				print("InteractionComponent: Reload blocked while sprinting.")
			else:
				print("InteractionComponent: Processing reload trigger.")
				if is_instance_valid(weapon_inventory):
					weapon_inventory.reload_active_weapon()
				elif is_instance_valid(interaction_scanner):
					interaction_scanner.handle_reload_input()


## Routes interact and shoot inputs to the active terminal while suppressing combat actions.
func _process_terminal_mode_interaction() -> void:
	_claw_scan_timer = CLAW_SCAN_INTERVAL
	_clear_claw_target()
	_reload_hold_time = 0.0
	_reload_hold_inspect_triggered = false

	var is_interact_triggered: bool = GestureInputManager.consume_buffered_action("interact")
	var is_shoot_triggered: bool = GestureInputManager.consume_buffered_action("shoot")
	GestureInputManager.consume_buffered_action("grenade_throw")
	var had_inspect_trigger: bool = (
		GestureInputManager.consume_buffered_action("weapon_inspect")
		or GestureInputManager.is_action_just_triggered("weapon_inspect")
	)
	if had_inspect_trigger:
		_suppress_inspect_until_trigger_clears = true
	if InputMap.has_action(&"secondary_fire") and Input.is_action_just_pressed(&"secondary_fire"):
		_suppress_secondary_fire_until_trigger_clears = true
	GestureInputManager.consume_buffered_action("reload")

	if is_interact_triggered:
		if is_instance_valid(interaction_scanner):
			print("InteractionComponent: Forwarding terminal interact to scanner.")
			interaction_scanner.handle_interact_input()
		return

	if is_shoot_triggered:
		if is_instance_valid(interaction_scanner):
			print("InteractionComponent: Forwarding terminal shoot to scanner.")
			interaction_scanner.handle_shoot_input()


## Evaluates unhandled input events for gesture-resolved input routing.
func process_unhandled_input(_event: InputEvent = null) -> void:
	pass


## Attempts to detect and grab a nearby physics item using [NodeQuery].
func _try_pick_up() -> bool:
	var time_since_drop: int = Time.get_ticks_msec() - _last_drop_time
	if time_since_drop < DROP_REPICK_COOLDOWN_MSEC:
		return false

	interact_cast.force_shapecast_update()
	if interact_cast.is_colliding():
		for i: int in range(interact_cast.get_collision_count()):
			var collider: Object = interact_cast.get_collider(i)
			if not (collider is Node3D):
				continue
			var target_body: Node3D = collider if collider is Node3D else null
			if target_body is Area3D:
				var parent_node: Node = target_body.get_parent()
				target_body = parent_node if parent_node is Node3D else null

			if not is_instance_valid(target_body):
				continue

			var root_node: Node3D = NodeQuery.resolve_interactable_root(target_body)
			if root_node is RigidBody3D and root_node.has_method(&"pick_up"):
				print("InteractionComponent: Short-range grab on ", root_node.name)
				var rb_root: RigidBody3D = root_node
				force_grab_item(rb_root)
				return true

			if target_body is RigidBody3D and target_body.has_method(&"pick_up"):
				print("InteractionComponent: Short-range grab on ", target_body.name)
				var rb_target: RigidBody3D = target_body
				force_grab_item(rb_target)
				return true

	return false


## Throws currently held physics object forward along camera orientation.
func throw_held_item() -> void:
	print("InteractionComponent: throw_held_item() called.")
	if not is_instance_valid(held_item):
		return

	_last_drop_time = Time.get_ticks_msec()
	var item_to_throw: RigidBody3D = held_item
	held_item = null
	update_heavy_carry_state()

	var throw_dir: Vector3 = -camera.global_transform.basis.z.normalized()
	throw_dir.y += 0.2
	var throw_force: Vector3 = throw_dir.normalized() * throw_strength

	if item_to_throw.has_method(&"throw"):
		item_to_throw.call(&"throw", throw_force)
	elif item_to_throw.has_method(&"throw_item"):
		item_to_throw.call(&"throw_item", throw_force, get_tree().current_scene)


## Releases and drops currently held physics object down to the floor.
func drop_held_item() -> void:
	print("InteractionComponent: drop_held_item() called. Placing item on ground.")
	if not is_instance_valid(held_item):
		return

	_last_drop_time = Time.get_ticks_msec()
	var item_to_drop: RigidBody3D = held_item
	held_item = null
	update_heavy_carry_state()
	_set_weapon_active(true)

	if item_to_drop.has_method(&"drop"):
		item_to_drop.call(&"drop")
	elif item_to_drop.has_method(&"drop_item"):
		item_to_drop.call(&"drop_item", get_tree().current_scene, player.global_position)


## Clears hands and restores weapons when an item is dropped globally.
func _on_global_item_dropped(_item: Node3D, actor: Node3D) -> void:
	if actor == player:
		print("InteractionComponent: Global drop received. Restoring weapons.")
		_last_drop_time = Time.get_ticks_msec()
		held_item = null
		update_heavy_carry_state()
		_set_weapon_active(true)


## Clears tracking state for carried items and restores active weapons.
func force_clear_hands() -> void:
	print("InteractionComponent: force_clear_hands() called.")
	_last_drop_time = Time.get_ticks_msec()
	if is_instance_valid(held_item) and held_item.has_method(&"drop"):
		held_item.call(&"drop")
	held_item = null
	update_heavy_carry_state()
	_set_weapon_active(true)


## Enables or disables active weapon holder visibility and processing.
func _set_weapon_active(active: bool) -> void:
	if is_instance_valid(weapon_holder):
		print("InteractionComponent: Setting weapon active state to: ", active)
		weapon_holder.visible = active
		weapon_holder.set_process(active)
		weapon_holder.set_physics_process(active)


## Synchronizes heavy carry state, updates movement, and emits event signal.
func update_heavy_carry_state() -> void:
	var is_heavy: bool = (
		is_heavy_lifting
		or (is_instance_valid(held_item) and held_item.mass >= HEAVY_OBJECT_MASS_THRESHOLD)
	)
	if is_heavy_carrying != is_heavy:
		is_heavy_carrying = is_heavy
		print("InteractionComponent: Heavy carry toggled -> ", is_heavy_carrying)
		var locomotion: PlayerLocomotionComponent = _get_player_locomotion(player)
		if is_instance_valid(locomotion):
			locomotion.can_sprint = not is_heavy_carrying
			locomotion.can_jump = not is_heavy_carrying
		Events.heavy_carry_toggled.emit(is_heavy_carrying)


## Directly forces the player to grab and hold a designated physics object.
func force_grab_item(item: RigidBody3D) -> void:
	print("InteractionComponent: force_grab_item() taking ownership of ", item.name)
	if is_instance_valid(held_item):
		drop_held_item()

	held_item = item
	_last_grab_time = Time.get_ticks_msec()
	update_heavy_carry_state()

	if held_item.has_method(&"pick_up"):
		held_item.call(&"pick_up", hold_position, player)

	_set_weapon_active(false)


## Attaches an item to the weapon holder socket using [Utilities].
func attach_item_to_weapon_holder(
	item: Node3D, item_anchor: Marker3D, p_player: CharacterBody3D = null
) -> void:
	print("InteractionComponent: attach_item_to_weapon_holder() reparenting item.")
	Utilities.reparent_keep_transform(item, weapon_holder, true)

	var offset: Vector3 = item.global_position - item_anchor.global_position
	item.global_position = hold_position.global_position + offset
	item.transform.basis = Basis.IDENTITY

	var target_player: CharacterBody3D = p_player if p_player != null else player
	var locomotion: PlayerLocomotionComponent = _get_player_locomotion(target_player)
	if is_instance_valid(locomotion):
		locomotion.can_sprint = false


## Sets heavy lifting state, restricts player sprint, and emits global event.
func _set_heavy_lifting(active: bool) -> void:
	if is_heavy_lifting == active:
		return

	print("InteractionComponent: Setting heavy lifting state to: ", active)
	is_heavy_lifting = active

	var locomotion: PlayerLocomotionComponent = _get_player_locomotion(player)
	if is_instance_valid(locomotion):
		locomotion.can_sprint = not active

	Events.heavy_carry_toggled.emit(active)


## Resolves the [PlayerLocomotionComponent] from [param target_player] if present.
func _get_player_locomotion(target_player: CharacterBody3D) -> PlayerLocomotionComponent:
	if not is_instance_valid(target_player) or not (&"locomotion_component" in target_player):
		return null
	var raw_loco: Variant = target_player.get(&"locomotion_component")
	if raw_loco is PlayerLocomotionComponent:
		return raw_loco
	return null


## Ensures preallocated wolf claw candidate buffers match MAX_CLAW_RAYCASTS.
func _ensure_claw_candidate_buffers() -> void:
	if _claw_candidate_nodes.size() != MAX_CLAW_RAYCASTS:
		_claw_candidate_nodes.resize(MAX_CLAW_RAYCASTS)
	if _claw_candidate_centers.size() != MAX_CLAW_RAYCASTS:
		_claw_candidate_centers.resize(MAX_CLAW_RAYCASTS)
	if _claw_candidate_scores.size() != MAX_CLAW_RAYCASTS:
		_claw_candidate_scores.resize(MAX_CLAW_RAYCASTS)


## Emits Events.claw_target_updated only when target availability or world position changes.
func _emit_claw_target_update(is_available: bool, world_pos: Vector3) -> void:
	var target_pos: Vector3 = world_pos if is_available else Vector3.ZERO
	var state_changed: bool = is_available != _has_emitted_claw_target
	var pos_changed: bool = is_available and not target_pos.is_equal_approx(_last_claw_target_pos)
	if state_changed or pos_changed:
		_has_emitted_claw_target = is_available
		_last_claw_target_pos = target_pos
		Events.claw_target_updated.emit(is_available, target_pos)


## Checks whether an already-locked wolf claw target remains valid, visible, and alive.
func _is_claw_target_still_valid(target: Node3D) -> bool:
	if not is_instance_valid(target):
		return false
	if target.is_queued_for_deletion() or not target.is_inside_tree():
		return false
	if not target.visible or target.get(&"_is_dead") == true:
		return false
	return true


## Scans nearby hostile entities in wolf mode at 20 Hz and updates claw mark UI.
func _process_wolf_claw_targeting(delta: float) -> void:
	if not is_instance_valid(player) or not is_instance_valid(camera):
		_claw_scan_timer = CLAW_SCAN_INTERVAL
		_clear_claw_target()
		return

	var is_wolf: bool = player.get(&"is_wolf_mode") == true
	if not is_wolf or _is_claw_lunging:
		_claw_scan_timer = CLAW_SCAN_INTERVAL
		_clear_claw_target()
		return

	_claw_scan_timer += delta
	if _claw_scan_timer + 0.0001 >= CLAW_SCAN_INTERVAL:
		_claw_scan_timer = 0.0
		_total_claw_scan_count += 1
		current_claw_target = _find_best_claw_target()
	elif current_claw_target != null:
		if not _is_claw_target_still_valid(current_claw_target):
			_clear_claw_target()
			return

	if is_instance_valid(current_claw_target):
		var center_pos: Vector3 = _get_target_center(current_claw_target)
		_emit_claw_target_update(true, center_pos)
	else:
		_emit_claw_target_update(false, Vector3.ZERO)


## Clears active wolf claw target and hides the HUD mark.
func _clear_claw_target() -> void:
	current_claw_target = null
	_emit_claw_target_update(false, Vector3.ZERO)


## Evaluates candidate enemies within proximity, view cone, and line of sight.
func _find_best_claw_target() -> Node3D:
	_last_claw_scan_raycast_count = 0
	_last_claw_scan_evaluated_count = 0
	if not is_inside_tree():
		return null

	var tree: SceneTree = get_tree()
	if not is_instance_valid(tree):
		return null

	_ensure_claw_candidate_buffers()
	_claw_seen_ids.clear()

	var player_pos: Vector3 = player.global_position
	var cam_pos: Vector3 = camera.global_position
	var cam_fwd: Vector3 = -camera.global_transform.basis.z.normalized()
	var player_fc: FactionComponent = FactionComponent.get_faction_component(player)
	var candidate_count: int = 0

	for grp: StringName in CLAW_TARGET_GROUPS:
		var nodes: Array[Node] = tree.get_nodes_in_group(grp)
		for raw_node: Node in nodes:
			var candidate: Node3D = raw_node as Node3D
			if (
				not is_instance_valid(candidate)
				or candidate.is_queued_for_deletion()
				or not candidate.visible
			):
				continue

			var candidate_id: int = candidate.get_instance_id()
			if _claw_seen_ids.has(candidate_id):
				continue
			_claw_seen_ids[candidate_id] = true
			_last_claw_scan_evaluated_count += 1

			if candidate.get(&"_is_dead") == true:
				continue

			if player_pos.distance_squared_to(candidate.global_position) > CLAW_COARSE_RANGE_SQ:
				continue

			var target_fc: FactionComponent = FactionComponent.get_faction_component(candidate)
			if not _is_valid_hostile_target(player_fc, target_fc):
				continue

			var target_center: Vector3 = _get_target_center(candidate)
			var dist_sq: float = player_pos.distance_squared_to(target_center)
			if dist_sq > CLAW_ATTACK_RANGE_SQ or dist_sq < 0.01:
				continue

			var dir_to_target: Vector3 = cam_pos.direction_to(target_center)
			var aim_dot: float = cam_fwd.dot(dir_to_target)
			if aim_dot < CLAW_AIM_DOT_THRESHOLD:
				continue

			var score: float = aim_dot - (dist_sq / CLAW_ATTACK_RANGE_SQ) * 0.25
			if (
				candidate_count < MAX_CLAW_RAYCASTS
				or score > _claw_candidate_scores[candidate_count - 1]
			):
				var insert_idx: int = candidate_count
				if insert_idx >= MAX_CLAW_RAYCASTS:
					insert_idx = MAX_CLAW_RAYCASTS - 1
				else:
					candidate_count += 1
				while insert_idx > 0 and score > _claw_candidate_scores[insert_idx - 1]:
					_claw_candidate_scores[insert_idx] = _claw_candidate_scores[insert_idx - 1]
					_claw_candidate_nodes[insert_idx] = _claw_candidate_nodes[insert_idx - 1]
					_claw_candidate_centers[insert_idx] = _claw_candidate_centers[insert_idx - 1]
					insert_idx -= 1
				_claw_candidate_scores[insert_idx] = score
				_claw_candidate_nodes[insert_idx] = candidate
				_claw_candidate_centers[insert_idx] = target_center

	var best_node: Node3D = null
	for idx: int in candidate_count:
		_last_claw_scan_raycast_count += 1
		_total_claw_raycast_count += 1
		if _has_claw_line_of_sight(
			cam_pos, _claw_candidate_centers[idx], _claw_candidate_nodes[idx]
		):
			best_node = _claw_candidate_nodes[idx]
			break

	for idx: int in candidate_count:
		_claw_candidate_nodes[idx] = null

	return best_node


## Verifies hostility between player and candidate target via [FactionComponent].
func _is_valid_hostile_target(player_fc: FactionComponent, target_fc: FactionComponent) -> bool:
	if not is_instance_valid(target_fc) or target_fc.is_passive:
		return false
	if is_instance_valid(player_fc):
		return player_fc.is_hostile_to(target_fc) or target_fc.is_hostile_to(player_fc)
	return target_fc.faction == Types.Faction.ENEMY


## Computes the 3D torso/center coordinate of a candidate enemy.
func _get_target_center(target: Node3D) -> Vector3:
	var mesh_inst: MeshInstance3D = target.get_node_or_null("MeshInstance3D") as MeshInstance3D
	if is_instance_valid(mesh_inst):
		var aabb: AABB = mesh_inst.get_aabb()
		return mesh_inst.to_global(aabb.get_center())
	return target.global_position


## Raycasts from camera to target center to verify unobstructed line of sight.
func _has_claw_line_of_sight(from_pos: Vector3, to_pos: Vector3, target: Node3D) -> bool:
	var space: PhysicsDirectSpaceState3D = player.get_world_3d().direct_space_state
	if not is_instance_valid(space):
		return false

	_claw_exclude_rids.clear()
	_claw_exclude_rids.append(player.get_rid())

	var mask: int = (
		CollisionLayers.MASK_ENVIRONMENT
		| CollisionLayers.MASK_INTERACTIVE
		| CollisionLayers.MASK_ENEMIES
	)
	var hit: Dictionary = NodeQuery.cast_ray(space, from_pos, to_pos, mask, _claw_exclude_rids)
	if hit.is_empty():
		return true

	var raw_collider: Variant = hit.get(&"collider")
	if raw_collider == target:
		return true
	if raw_collider is Node:
		var hit_node: Node = raw_collider
		return target.is_ancestor_of(hit_node) or hit_node.is_ancestor_of(target)
	return false


## Flies player rapidly toward [param target] and deals 100 claw damage on arrival.
func _execute_claw_lunge(target: Node3D) -> void:
	if not is_instance_valid(player) or not is_instance_valid(target):
		return

	print("InteractionComponent: Executing wolf claw lunge on ", target.name)
	_is_claw_lunging = true
	_claw_scan_timer = CLAW_SCAN_INTERVAL
	current_claw_target = null
	_emit_claw_target_update(false, Vector3.ZERO)

	var start_pos: Vector3 = player.global_position
	var target_center: Vector3 = _get_target_center(target)
	var to_target: Vector3 = target_center - start_pos
	var dist: float = to_target.length()
	var attack_dir: Vector3 = to_target.normalized() if dist > 0.01 else Vector3.FORWARD
	var arrival_pos: Vector3 = target_center - (attack_dir * 1.1)
	arrival_pos.y = maxf(arrival_pos.y - 0.8, target.global_position.y - 0.8)

	var duration: float = clampf(dist / CLAW_LUNGE_SPEED, 0.06, 0.35)
	player.velocity = Vector3.ZERO

	_claw_lunge_tween = Utilities.reset_tween(self, _claw_lunge_tween)
	if not is_instance_valid(_claw_lunge_tween):
		_apply_claw_strike_damage(target, target_center, attack_dir)
		_is_claw_lunging = false
		return

	_claw_lunge_tween.set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
	(
		_claw_lunge_tween
		. tween_property(player, "global_position", arrival_pos, duration)
		. set_trans(Tween.TRANS_QUAD)
		. set_ease(Tween.EASE_IN)
	)
	_claw_lunge_tween.tween_callback(
		func() -> void:
			_apply_claw_strike_damage(target, target_center, attack_dir)
			_is_claw_lunging = false
			if is_instance_valid(player):
				player.velocity = (-attack_dir * 4.0) + Vector3(0.0, 4.5, 0.0)
				var raw_sm: Variant = player.get(&"state_machine")
				if raw_sm is StateMachine and is_instance_valid(raw_sm):
					var sm: StateMachine = raw_sm
					sm.transition_to(&"Air", _claw_transition_msg)
	)


## Applies 100 damage to [param target] via take_damage or [HealthComponent].
func _apply_claw_strike_damage(target: Node3D, hit_pos: Vector3, attack_dir: Vector3) -> void:
	if not is_instance_valid(target):
		return

	print("InteractionComponent: Claw strike landed on ", target.name, " for 100 damage.")
	if target.has_method(&"take_damage"):
		target.call(&"take_damage", CLAW_ATTACK_DAMAGE, hit_pos, attack_dir)
		return

	var raw_hc: Variant = target.get(&"health_component")
	if raw_hc is HealthComponent and is_instance_valid(raw_hc):
		var hc: HealthComponent = raw_hc
		hc.take_damage(CLAW_ATTACK_DAMAGE)
		return

	var child_hc: Node = NodeQuery.find_first_child_of_type(target, HealthComponent)
	if child_hc is HealthComponent and is_instance_valid(child_hc):
		var found_hc: HealthComponent = child_hc
		found_hc.take_damage(CLAW_ATTACK_DAMAGE)
