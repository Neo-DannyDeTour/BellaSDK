@tool
## Spawns horror silhouettes behind the player that vanish instantly when turned toward.
## Designed as a standalone [Area3D] level design trigger zone in Godot 4.
class_name SpookEncounter
extends EditorVolumeArea3D

## Emitted when the spook spawns. Passes [param spawn_pos] world position.
signal spook_spawned(spawn_pos: Vector3)

## Emitted when the spook vanishes after the player turns around.
signal spook_vanished

## Compatibility alias for [member show_in_game].
var show_gizmo_in_game: bool:
	get:
		return show_in_game
	set(value):
		show_in_game = value

@export_group("Spook Visuals & Variety")

## Primary texture displaying the horror entity silhouette.
@export var spook_texture: Texture2D:
	set(value):
		spook_texture = value
		if is_inside_tree():
			_update_sprite_properties()

## Optional alternate textures chosen at random for encounter variety.
@export var alternate_textures: Array[Texture2D] = []

## Size of one sprite pixel in 3D meters, controlling base scale.
@export var pixel_size: float = 0.005:
	set(value):
		pixel_size = value
		if is_inside_tree():
			_update_sprite_properties()

## Minimum random scale multiplier applied to the spawned sprite.
@export_range(0.2, 2.0, 0.05) var min_scale: float = 0.85

## Maximum random scale multiplier applied to the spawned sprite.
@export_range(0.5, 3.0, 0.05) var max_scale: float = 1.35

## Randomly flips the silhouette horizontally for visual variety.
@export var random_flip_h: bool = true

## Applies subtle random brightness variance to the silhouette.
@export var randomize_tint: bool = true

## Height offset in meters added above the detected floor position.
@export var floor_offset: float = 0.0:
	set(value):
		floor_offset = value
		if is_inside_tree():
			_update_sprite_properties()

## Displays the preview sprite in the 3D editor viewport.
@export var preview_spook_in_editor: bool = true:
	set(value):
		preview_spook_in_editor = value
		if is_inside_tree():
			_update_sprite_visibility()

## Renders sprite unshaded so it remains readable in darkness.
@export var unshaded_sprite: bool = true:
	set(value):
		unshaded_sprite = value
		if is_inside_tree():
			_update_sprite_properties()

## Enables double-sided shadow casting on the silhouette sprite.
@export var enable_shadow_casting: bool = true:
	set(value):
		enable_shadow_casting = value
		if is_inside_tree():
			_update_sprite_properties()

@export_group("Behind Spawn & Gaze Despawn")

## Distance in meters directly behind the player's back to spawn.
@export_range(1.0, 10.0, 0.25) var spawn_behind_distance: float = 3.0

## Forward camera view alignment threshold (dot product) triggering despawn.
@export_range(-0.2, 0.8, 0.05) var turn_around_threshold: float = 0.15

## Delay in seconds after entering trigger before spawning behind the player.
@export_range(0.0, 5.0, 0.1) var spawn_delay: float = 0.5

@export_group("Spawn Parameters")

## Probability between 0.0 and 1.0 of spawning on trigger entry.
@export_range(0.0, 1.0, 0.05) var spawn_chance: float = 1.0

## Destroys this encounter node after vanishing to prevent re-trigger.
@export var one_shot: bool = true

var _spook_sprite: Sprite3D
var _notifier: VisibleOnScreenNotifier3D

var _player_camera: Camera3D
var _tracked_player: Node3D
var _spawn_timer: float = 0.0
var _is_active: bool = false
var _has_triggered: bool = false
var _active_lifetime: float = 0.0


## Configures default volume dimensions and visualizer styling for spook encounters.
func _init() -> void:
	trigger_size = Vector3(4.0, 2.5, 4.0)
	trigger_color = Color(0.8, 0.1, 0.1, 0.15)
	outline_color = Color(1.0, 0.2, 0.2, 0.85)
	trigger_text = "SPOOK TRIGGER"


## Initializes layers, child nodes, gizmo meshes, and collision links.
func _ready() -> void:
	print("SpookEncounter: Initializing encounter node -> ", name)
	collision_layer = CollisionLayers.MASK_NONE
	collision_mask = CollisionLayers.MASK_PLAYER

	_ensure_child_nodes()
	super._ready()
	_update_sprite_visibility()

	if not Engine.is_editor_hint():
		set_process(false)
		body_entered.connect(_on_body_entered)
		body_exited.connect(_on_body_exited)


## Checks rear spawn readiness and detects turn-around gaze each frame.
func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		return

	if not is_instance_valid(_player_camera):
		_player_camera = get_viewport().get_camera_3d()
		if not is_instance_valid(_player_camera):
			return

	if _is_active:
		_active_lifetime += delta
		# Grace period: ignore despawn for the first 0.35s to allow shadow rendering
		if _active_lifetime > 0.35 and _is_player_looking_at_spook():
			print("SpookEncounter: Player turned around! Despawning instantly.")
			_despawn_spook()
		return

	if is_instance_valid(_tracked_player) and not (_has_triggered and one_shot):
		_spawn_timer -= delta
		if _spawn_timer <= 0.0:
			var roll: float = randf()
			if roll <= spawn_chance:
				_has_triggered = true
				_spawn_spook_behind(_tracked_player)
			else:
				# print("SpookEncounter: Spawn roll missed (", roll, " > ", spawn_chance, ").")
				_tracked_player = null
				set_process(false)
	else:
		set_process(false)


## Instantiates collision, sprite, and notifier nodes if missing.
func _ensure_child_nodes() -> void:
	print("SpookEncounter: Ensuring presence of required child nodes.")
	if not is_instance_valid(_collision_shape):
		_collision_shape = get_node_or_null("CollisionShape3D") as CollisionShape3D
		if not is_instance_valid(_collision_shape):
			_collision_shape = CollisionShape3D.new()
			_collision_shape.name = "CollisionShape3D"
			add_child(_collision_shape)

	if not is_instance_valid(_spook_sprite):
		_spook_sprite = get_node_or_null("Sprite3D") as Sprite3D
		if not is_instance_valid(_spook_sprite):
			_spook_sprite = Sprite3D.new()
			_spook_sprite.name = "Sprite3D"
			add_child(_spook_sprite)

	if not is_instance_valid(_notifier):
		_notifier = get_node_or_null("VisibleNotifier") as VisibleOnScreenNotifier3D
		if not is_instance_valid(_notifier) and is_instance_valid(_spook_sprite):
			_notifier = (
				_spook_sprite.get_node_or_null("VisibleNotifier") as VisibleOnScreenNotifier3D
			)
		if not is_instance_valid(_notifier):
			_notifier = VisibleOnScreenNotifier3D.new()
			_notifier.name = "VisibleNotifier"
			add_child(_notifier)


## Keeps preview sprite elevation synchronized whenever trigger bounds change.
func _on_bounds_updated() -> void:
	_update_sprite_properties()


## Configures billboard, pixel size, shadow casting, and preview position.
func _update_sprite_properties() -> void:
	# print("SpookEncounter: Configuring sprite parameters and shadow modes.")
	if not is_instance_valid(_spook_sprite):
		return

	_spook_sprite.texture = spook_texture
	_spook_sprite.pixel_size = pixel_size
	_spook_sprite.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	_spook_sprite.double_sided = true
	_spook_sprite.shaded = not unshaded_sprite

	# Shadow and cutout requirements for Godot 4:
	_spook_sprite.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	_spook_sprite.alpha_scissor_threshold = 0.5
	_spook_sprite.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED

	var half_y: float = trigger_size.y * 0.5
	var sprite_h: float = 2.0
	if spook_texture != null:
		sprite_h = float(spook_texture.get_height()) * pixel_size
	var base_y: float = -half_y + (sprite_h * 0.5) + floor_offset

	if Engine.is_editor_hint():
		_spook_sprite.top_level = false
		_spook_sprite.position = Vector3(0.0, base_y, 0.0)
		_spook_sprite.scale = Vector3.ONE
		_spook_sprite.flip_h = false
		_spook_sprite.modulate = Color.WHITE


## Toggles sprite visibility between editor preview and active state.
func _update_sprite_visibility() -> void:
	# print("SpookEncounter: Updating sprite visibility toggle.")
	if not is_instance_valid(_spook_sprite):
		return
	if Engine.is_editor_hint():
		_spook_sprite.visible = preview_spook_in_editor
	else:
		_spook_sprite.visible = _is_active


## Raycasts downward onto Environment Layer 1 to find floor height.
func _find_floor_position(candidate_pos: Vector3) -> Vector3:
	print("SpookEncounter: Raycasting floor height at -> ", candidate_pos)
	var world: World3D = get_world_3d()
	if not is_instance_valid(world):
		return candidate_pos

	var space_state: PhysicsDirectSpaceState3D = world.direct_space_state
	if not is_instance_valid(space_state):
		return candidate_pos

	var ray_top: Vector3 = candidate_pos + Vector3(0.0, 2.0, 0.0)
	var ray_bottom: Vector3 = candidate_pos - Vector3(0.0, 8.0, 0.0)

	var hit: Dictionary = NodeQuery.cast_ray(
		space_state, ray_top, ray_bottom, CollisionLayers.MASK_ENVIRONMENT
	)
	if not hit.is_empty():
		var raw_pos: Variant = hit.get(&"position")
		if raw_pos is Vector3:
			var hit_pos: Vector3 = raw_pos
			print("SpookEncounter: Floor surface detected at -> ", hit_pos)
			return hit_pos

	print("SpookEncounter: Floor raycast missed. Falling back to trigger bottom.")
	return Vector3(candidate_pos.x, global_position.y - (trigger_size.y * 0.5), candidate_pos.z)


## Computes spawn position behind player back avoiding obstacle collision.
func _calculate_behind_spawn_position(player_node: Node3D) -> Vector3:
	print("SpookEncounter: Calculating rear spawn location behind player.")
	var cam_fwd: Vector3 = -_player_camera.global_transform.basis.z
	var planar_fwd: Vector3 = Vector3(cam_fwd.x, 0.0, cam_fwd.z)
	if planar_fwd.is_zero_approx():
		planar_fwd = -player_node.global_transform.basis.z
		planar_fwd = Vector3(planar_fwd.x, 0.0, planar_fwd.z)
	planar_fwd = planar_fwd.normalized()

	var back_dir: Vector3 = -planar_fwd
	var player_pos: Vector3 = player_node.global_position
	var desired_rear: Vector3 = player_pos + (back_dir * spawn_behind_distance)

	var world: World3D = get_world_3d()
	if is_instance_valid(world):
		var space_state: PhysicsDirectSpaceState3D = world.direct_space_state
		if is_instance_valid(space_state):
			var head_height: Vector3 = Vector3(0.0, 1.2, 0.0)
			var wall_hit: Dictionary = NodeQuery.cast_ray(
				space_state,
				player_pos + head_height,
				desired_rear + head_height,
				CollisionLayers.MASK_ENVIRONMENT
			)
			if not wall_hit.is_empty():
				var raw_wall_pos: Variant = wall_hit.get(&"position")
				var hit_point: Vector3 = raw_wall_pos if raw_wall_pos is Vector3 else desired_rear
				print("SpookEncounter: Obstructing wall hit behind player at ", hit_point)
				desired_rear = hit_point - (back_dir * 0.4)

	return _find_floor_position(desired_rear)


## Checks whether player camera has rotated toward the spook silhouette.
func _is_player_looking_at_spook() -> bool:
	if not is_instance_valid(_player_camera) or not is_instance_valid(_spook_sprite):
		return false

	var cam_pos: Vector3 = _player_camera.global_position
	var spook_pos: Vector3 = _spook_sprite.global_position
	var to_spook: Vector3 = (spook_pos - cam_pos).normalized()
	var cam_fwd: Vector3 = -_player_camera.global_transform.basis.z.normalized()
	var dot: float = cam_fwd.dot(to_spook)

	# 0.35 means looking directly at it (approx 70-degree cone)
	if dot > 0.35 and _has_line_of_sight():
		return true

	return false


## Spawns spook behind player with shadow casting enabled.
func _spawn_spook_behind(player_node: Node3D) -> void:
	print("SpookEncounter: Spawning silhouette behind player back.")
	var chosen_tex: Texture2D = spook_texture
	if not alternate_textures.is_empty():
		var all_textures: Array[Texture2D] = alternate_textures.duplicate()
		if spook_texture != null:
			all_textures.append(spook_texture)
		chosen_tex = all_textures.pick_random()

	if chosen_tex == null:
		push_warning("SpookEncounter: No valid texture assigned to spook.")
		return

	_spook_sprite.texture = chosen_tex
	var chosen_scale: float = randf_range(min_scale, max_scale)
	_spook_sprite.scale = Vector3(chosen_scale, chosen_scale, chosen_scale)

	if random_flip_h:
		_spook_sprite.flip_h = randf() > 0.5
	if randomize_tint:
		var tint_val: float = randf_range(0.75, 1.0)
		_spook_sprite.modulate = Color(tint_val, tint_val, tint_val, 1.0)
	else:
		_spook_sprite.modulate = Color.WHITE

	var floor_point: Vector3 = _calculate_behind_spawn_position(player_node)
	var sprite_h: float = float(chosen_tex.get_height()) * pixel_size * chosen_scale
	var target_y: float = floor_point.y + (sprite_h * 0.5) + floor_offset

	_spook_sprite.top_level = true
	_spook_sprite.global_position = Vector3(floor_point.x, target_y, floor_point.z)

	# Orient sprite flat towards player's forward direction so the rear light hits it square
	var cam_fwd: Vector3 = -_player_camera.global_transform.basis.z
	var planar_fwd: Vector3 = Vector3(cam_fwd.x, 0.0, cam_fwd.z).normalized()
	if not planar_fwd.is_zero_approx():
		_spook_sprite.look_at(_spook_sprite.global_position + planar_fwd, Vector3.UP)

	if is_instance_valid(_notifier):
		_notifier.global_position = _spook_sprite.global_position

	_active_lifetime = 0.0
	_is_active = true
	_spook_sprite.visible = true

	print(
		"SpookEncounter: Silhouette positioned at ",
		_spook_sprite.global_position,
		" behind player."
	)
	spook_spawned.emit(_spook_sprite.global_position)


## Hides sprite, cleans state, and emits [signal spook_vanished].
func _despawn_spook() -> void:
	print("SpookEncounter: Silhouette vanished instantly.")
	_is_active = false
	_spook_sprite.visible = false
	set_process(false)
	spook_vanished.emit()

	if one_shot:
		queue_free()


## Tests environment occlusion between camera and spook chest.
func _has_line_of_sight() -> bool:
	if not is_instance_valid(_player_camera):
		return false

	var world: World3D = get_world_3d()
	if not is_instance_valid(world):
		return false

	var space_state: PhysicsDirectSpaceState3D = world.direct_space_state
	if not is_instance_valid(space_state):
		return false

	var sprite_h: float = 2.0
	if _spook_sprite.texture != null:
		sprite_h = (
			float(_spook_sprite.texture.get_height())
			* _spook_sprite.pixel_size
			* _spook_sprite.scale.y
		)
	var target_chest: Vector3 = _spook_sprite.global_position + Vector3(0.0, sprite_h * 0.2, 0.0)

	var hit: Dictionary = NodeQuery.cast_ray(
		space_state, _player_camera.global_position, target_chest, CollisionLayers.MASK_ENVIRONMENT
	)
	return hit.is_empty()


## Registers player entry, initializes camera, and starts spawn timer.
func _on_body_entered(body: Node3D) -> void:
	print("SpookEncounter: Body entered trigger volume -> ", body.name)
	if _is_active or (_has_triggered and one_shot):
		return

	_tracked_player = body
	_player_camera = get_viewport().get_camera_3d()
	_spawn_timer = spawn_delay
	set_process(true)


## Clears tracked player reference when leaving the trigger area.
func _on_body_exited(body: Node3D) -> void:
	print("SpookEncounter: Body exited trigger volume -> ", body.name)
	if _tracked_player == body:
		_tracked_player = null
		if _is_active:
			_despawn_spook()
		else:
			set_process(false)
