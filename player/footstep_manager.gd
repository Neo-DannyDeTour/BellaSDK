## Plays context-aware footsteps and stamps snow using [CollisionLayers] and [AudioPool].
class_name FootstepManager
extends Node3D

## Fast lookup string for ice surface group checks.
const SURFACE_ICE: StringName = &"ice"

## Fast lookup string for metal surface group checks.
const SURFACE_METAL: StringName = &"metal"

## Fast lookup string for stone surface group checks.
const SURFACE_STONE: StringName = &"stone"

## Fast lookup string for wet dirt surface group checks.
const SURFACE_WET: StringName = &"wet_dirt"

## Fast lookup string for snow surface group checks.
const SURFACE_SNOW: StringName = &"snow"

## Squared distance threshold (0.3m) before carving a new slide stamp.
const SLIDE_CARVE_DIST_SQ: float = 0.09

## Minimum downward fall speed required to stamp a landing crater.
const MIN_CRATER_FALL_SPEED: float = 2.0

## Optional external audio paths for default surface footsteps.
const DEFAULT_FOOTSTEP_PATHS: PackedStringArray = [
	"res://assets/sounds/ConcreteFS_1.wav",
	"res://assets/sounds/ConcreteFS_2.wav",
	"res://assets/sounds/ConcreteFS_3.wav",
	"res://assets/sounds/2_Footstep1.wav",
	"res://assets/sounds/2_Footstep2.wav",
	"res://assets/sounds/2_Footstep3.wav",
]

## Weights matching [constant DEFAULT_FOOTSTEP_PATHS] in the default randomizer.
const DEFAULT_FOOTSTEP_WEIGHTS: PackedFloat32Array = [1.0, 1.0, 0.4, 1.0, 1.0, 1.0]

## Optional external audio paths for metal surface footsteps.
const METAL_FOOTSTEP_PATHS: PackedStringArray = [
	"res://assets/sounds/MetalFS_1.wav",
	"res://assets/sounds/MetalFS_2.wav",
	"res://assets/sounds/MetalFS_3.wav",
]

## Optional external audio paths for stone surface footsteps.
const STONE_FOOTSTEP_PATHS: PackedStringArray = [
	"res://assets/sounds/FootstepStone1.wav",
	"res://assets/sounds/FootstepStone2.wav",
	"res://assets/sounds/FootstepStone3.wav",
	"res://assets/sounds/FootstepStone4.wav",
	"res://assets/sounds/3_FootstepStone5.wav",
	"res://assets/sounds/3_FootstepStone6.wav",
]

## Optional external audio paths for wet dirt surface footsteps.
const WET_FOOTSTEP_PATHS: PackedStringArray = [
	"res://assets/sounds/WetFS_1.wav",
	"res://assets/sounds/WetFS_2.wav",
	"res://assets/sounds/WetFS_3.wav",
	"res://assets/sounds/WetFS_04.wav",
	"res://assets/sounds/WetFS_05.wav",
	"res://assets/sounds/WetFS_06.wav",
]

## Optional external audio paths for metal ladder climbing steps.
const LADDER_FOOTSTEP_PATHS: PackedStringArray = [
	"res://assets/sounds/10_LadderMetal1.wav",
	"res://assets/sounds/10_LadderMetal2.wav",
	"res://assets/sounds/10_LadderMetal3.wav",
	"res://assets/sounds/10_LadderMetal4.wav",
	"res://assets/sounds/10_LadderMetal5.wav",
	"res://assets/sounds/10_LadderMetal6.wav",
]

## Optional external audio path for monkey bar traversal.
const MONKEY_BAR_SFX_PATH: String = "res://assets/sounds/MonkeyBar.wav"

@export_category("Node References")

## Reference to main player body used as origin for downward raycasts.
@export var player_body: CharacterBody3D

@export_category("Audio Streams")

## Default footstep sound played when no surface matches.
@export var sound_default: AudioStream

## Footstep sound for metal grid and panel surfaces.
@export var sound_metal: AudioStream

## Footstep sound for hard stone and concrete surfaces.
@export var sound_stone: AudioStream

## Footstep sound for mud or wet dirt surfaces.
@export var sound_wet_dirt: AudioStream

## Footstep sound for slippery ice surfaces.
@export var sound_ice: AudioStream

## Footstep sound played when traversing snow surfaces.
@export var sound_snow: AudioStream

## Climbing sound used while traversing ladders.
@export var sound_ladder: AudioStream

## Audio stream used for monkey bar traversal.
@export var sound_monkey_bar: AudioStream

@export_category("Timing Intervals")

## Time gap between footstep sounds while walking normally.
@export var walk_step_interval: float = 0.45

## Time gap between footstep sounds while sprinting.
@export var sprint_step_interval: float = 0.28

## Time gap between footstep sounds while crouch walking.
@export var crouch_step_interval: float = 0.65

## Time gap between climbing sounds while ascending or descending ladders.
@export var ladder_step_interval: float = 0.55

## Time gap between grabbing sounds while on monkey bars.
@export var monkey_bar_step_interval: float = 0.65

@export_category("Deformation Settings")

## Base radius in pixels stamped into snow terrain during footsteps.
@export var snow_stamp_radius: float = 24.0

## Radius in pixels stamped into snow terrain while sliding.
@export var snow_slide_radius: float = 34.0

## Tracks remaining time before next footstep sound can trigger.
var step_timer: float = 0.0

## Flags if player is currently standing on ice surface.
var is_on_ice: bool = false

## Flags if player is currently standing on deformable snow.
var is_on_snow: bool = false

## Currently selected audio stream based on surface detection.
var active_stream: AudioStream = null

## Active [SnowGround] node currently beneath player body.
var _current_snow_ground: SnowGround = null

## World coordinate of most recent floor raycast collision.
var _last_hit_position: Vector3 = Vector3.ZERO

## World position of previous slide deformation stamp.
var _last_slide_carve_pos: Vector3 = Vector3.ZERO

## Reference to pooled looping player used for monkey bar traversal.
var _looping_player: AudioStreamPlayer = null

## Cached RID exclusion array to avoid per-frame raycast allocations.
var _exclude_rids: Array[RID] = []

## Cached floor collider node from the most recent surface scan.
var _cached_floor_collider: Node = null

## Cached audio stream resolved for [member _cached_floor_collider].
var _cached_active_stream: AudioStream = null

## Cached ice surface flag resolved for [member _cached_floor_collider].
var _cached_is_on_ice: bool = false

## Cached snow surface flag resolved for [member _cached_floor_collider].
var _cached_is_on_snow: bool = false

## Cached [SnowGround] node resolved for [member _cached_floor_collider].
var _cached_snow_ground: SnowGround = null

## World coordinate captured from the most recent floor slide collision.
var _slide_contact_hit_pos: Vector3 = Vector3.ZERO


## Initializes footstep manager and verifies audio dependencies.
func _ready() -> void:
	set_process(false)
	set_physics_process(false)
	print("FootstepManager: _ready() initialized.")
	assert(is_instance_valid(player_body), "FootstepManager: Missing player_body export.")
	_resolve_optional_audio_streams()
	active_stream = sound_default
	if is_instance_valid(player_body):
		_exclude_rids = [player_body.get_rid()]


## Populates optional footstep randomizers and child players via [AssetResolver] when unset.
func _resolve_optional_audio_streams() -> void:
	if sound_default == null:
		sound_default = AssetResolver.build_audio_randomizer(
			DEFAULT_FOOTSTEP_PATHS, &"player_audio", DEFAULT_FOOTSTEP_WEIGHTS
		)
	if sound_metal == null:
		sound_metal = AssetResolver.build_audio_randomizer(METAL_FOOTSTEP_PATHS, &"player_audio")
	if sound_stone == null:
		sound_stone = AssetResolver.build_audio_randomizer(STONE_FOOTSTEP_PATHS, &"player_audio")
	if sound_wet_dirt == null:
		sound_wet_dirt = AssetResolver.build_audio_randomizer(WET_FOOTSTEP_PATHS, &"player_audio")
	if sound_ladder == null:
		sound_ladder = AssetResolver.build_audio_randomizer(LADDER_FOOTSTEP_PATHS, &"player_audio")
	if sound_monkey_bar == null:
		sound_monkey_bar = AssetResolver.get_audio(MONKEY_BAR_SFX_PATH, &"player_audio")

	_assign_child_stream("DefaultAudio", sound_default)
	_assign_child_stream("MetalAudio", sound_metal)
	_assign_child_stream("StoneAudio", sound_stone)
	_assign_child_stream("WetDirtAudio", sound_wet_dirt)
	_assign_child_stream("LadderAudio", sound_ladder)
	_assign_child_stream("MonkeBarAudio", sound_monkey_bar)


## Assigns [param stream] to a child [AudioStreamPlayer] if present and currently empty.
func _assign_child_stream(node_name: String, stream: AudioStream) -> void:
	var player_node: AudioStreamPlayer = get_node_or_null(node_name) as AudioStreamPlayer
	if is_instance_valid(player_node) and player_node.stream == null:
		player_node.stream = stream


## Evaluates speed and surface material to trigger audio and snow stamps.
func process_surface_and_footsteps(
	delta: float,
	is_grounded: bool,
	velocity_length: float,
	is_sprinting: bool,
	is_crouching: bool,
	is_on_ladder: bool = false,
	is_on_monkey_bar: bool = false
) -> void:
	if is_on_monkey_bar:
		_clear_surface_cache()
		active_stream = sound_monkey_bar
		if velocity_length > 0.1:
			if not is_instance_valid(_looping_player) or not _looping_player.playing:
				print("FootstepManager: Playing monkey bar traversal sound.")
				_looping_player = AudioPool.play_sfx_2d(active_stream)
		else:
			stop_looping_sounds()
		return

	stop_looping_sounds()

	if is_on_ladder:
		_clear_surface_cache()
		active_stream = sound_ladder
		if velocity_length > 0.5:
			step_timer -= delta
			if step_timer <= 0.0:
				print("FootstepManager: Playing ladder climbing sound.")
				AudioPool.play_sfx_2d(active_stream)
				step_timer = ladder_step_interval
		else:
			step_timer = 0.0
		return

	if not is_grounded:
		step_timer = 0.0
		is_on_ice = false
		is_on_snow = false
		_current_snow_ground = null
		_clear_surface_cache()
		return

	var allow_raycast_fallback: bool = velocity_length > 0.5
	_scan_surface_material(allow_raycast_fallback)

	if velocity_length > 0.5:
		step_timer -= delta
		if step_timer <= 0.0:
			print("FootstepManager: Playing surface footstep sound via AudioPool.")
			if is_instance_valid(active_stream):
				AudioPool.play_sfx_2d(active_stream)

			if is_on_snow and is_instance_valid(_current_snow_ground):
				_stamp_snow_footstep(is_sprinting, is_crouching)

			_reset_timer(is_sprinting, is_crouching)
	else:
		step_timer = 0.0


## Carves continuous displacement impressions into [SnowGround] while sliding.
func carve_slide(_delta: float, speed_ratio: float) -> void:
	if not is_on_snow or not is_instance_valid(_current_snow_ground):
		return

	var dist_sq: float = player_body.global_position.distance_squared_to(_last_slide_carve_pos)
	if dist_sq < SLIDE_CARVE_DIST_SQ:
		return

	_last_slide_carve_pos = player_body.global_position
	var radius: float = snow_slide_radius * clampf(speed_ratio, 0.7, 1.3)
	print("FootstepManager: Carving snow slide groove at ", _last_hit_position)
	_current_snow_ground.deform_at(_last_hit_position, radius, 0.9, 0.0, true)


## Halts playback of continuous audio streams like monkey bar sound.
func stop_looping_sounds() -> void:
	if is_instance_valid(_looping_player) and _looping_player.playing:
		print("FootstepManager: Stopping looping audio player.")
		_looping_player.stop()
		_looping_player = null


## Stamps circular landing crater into snow based on vertical fall speed.
func stamp_landing_crater(fall_speed: float) -> void:
	if absf(fall_speed) < MIN_CRATER_FALL_SPEED:
		return

	_scan_surface_material(true)
	if not is_on_snow or not is_instance_valid(_current_snow_ground):
		return

	var speed_factor: float = clampf(absf(fall_speed) / 12.0, 0.5, 2.0)
	var radius: float = snow_stamp_radius * 2.2 * speed_factor
	var intensity: float = clampf(0.5 + (speed_factor * 0.3), 0.5, 1.0)

	print("FootstepManager: Stamping landing slam crater at ", _last_hit_position)
	_current_snow_ground.deform_at(_last_hit_position, radius, intensity, 0.0, true)


## Identifies ground surface from floor slide collisions with optional raycast fallback.
func _scan_surface_material(allow_raycast_fallback: bool = true) -> void:
	if not is_instance_valid(player_body):
		return

	var target_node: Node = _find_floor_slide_collider()
	var hit_position: Vector3 = _slide_contact_hit_pos

	if not is_instance_valid(target_node):
		if not allow_raycast_fallback:
			if not is_instance_valid(_cached_floor_collider):
				_reset_surface_state()
			return

		var result: Dictionary = _cast_surface_ray()
		if result.is_empty():
			_clear_surface_cache()
			_reset_surface_state()
			return

		var raw_collider: Variant = result.get("collider")
		target_node = raw_collider as Node
		var raw_pos: Variant = result.get("position", Vector3.ZERO)
		hit_position = raw_pos if raw_pos is Vector3 else Vector3.ZERO

	_last_hit_position = hit_position

	if not is_instance_valid(target_node):
		_clear_surface_cache()
		_reset_surface_state()
		return

	if (
		is_instance_valid(_cached_floor_collider)
		and target_node == _cached_floor_collider
		and (_cached_snow_ground == null or is_instance_valid(_cached_snow_ground))
	):
		active_stream = _cached_active_stream
		is_on_ice = _cached_is_on_ice
		is_on_snow = _cached_is_on_snow
		_current_snow_ground = _cached_snow_ground
		return

	_resolve_surface_for_collider(target_node)


## Inspects [member player_body] slide collisions for a floor contact without allocating.
func _find_floor_slide_collider() -> Node:
	var collision_count: int = player_body.get_slide_collision_count()
	for i: int in range(collision_count):
		var collision: KinematicCollision3D = player_body.get_slide_collision(i)
		if (
			is_instance_valid(collision)
			and collision.get_normal().dot(player_body.up_direction) > 0.5
		):
			var slide_collider: Node = collision.get_collider() as Node
			if is_instance_valid(slide_collider):
				_slide_contact_hit_pos = collision.get_position()
				return slide_collider
	return null


## Projects a downward fallback ray using [NodeQuery] and [CollisionLayers].
func _cast_surface_ray() -> Dictionary:
	var world_3d: World3D = player_body.get_world_3d()
	if not is_instance_valid(world_3d):
		return {}

	var space_state: PhysicsDirectSpaceState3D = world_3d.direct_space_state
	var ray_start: Vector3 = player_body.global_position + Vector3(0.0, 0.5, 0.0)
	var ray_end: Vector3 = player_body.global_position + Vector3(0.0, -1.0, 0.0)

	return NodeQuery.cast_ray(
		space_state, ray_start, ray_end, CollisionLayers.MASK_ENVIRONMENT, _exclude_rids
	)


## Resolves surface audio stream and snow/ice flags for [param target_node] and caches them.
func _resolve_surface_for_collider(target_node: Node) -> void:
	_reset_surface_state()

	var snow_node: SnowGround = target_node as SnowGround
	if not is_instance_valid(snow_node):
		snow_node = NodeQuery.find_ancestor_of_type(target_node, SnowGround) as SnowGround

	if is_instance_valid(snow_node):
		_current_snow_ground = snow_node
		is_on_snow = true
	elif (
		target_node.is_in_group(SURFACE_SNOW)
		or NodeQuery.find_ancestor_in_group(target_node, SURFACE_SNOW) != null
	):
		is_on_snow = true

	if is_on_snow and is_instance_valid(sound_snow):
		active_stream = sound_snow
	elif (
		target_node.is_in_group(SURFACE_ICE)
		or NodeQuery.find_ancestor_in_group(target_node, SURFACE_ICE) != null
	):
		is_on_ice = true
		if is_instance_valid(sound_ice):
			active_stream = sound_ice
	elif (
		(
			target_node.is_in_group(SURFACE_METAL)
			or NodeQuery.find_ancestor_in_group(target_node, SURFACE_METAL) != null
		)
		and is_instance_valid(sound_metal)
	):
		active_stream = sound_metal
	elif (
		(
			target_node.is_in_group(SURFACE_STONE)
			or NodeQuery.find_ancestor_in_group(target_node, SURFACE_STONE) != null
		)
		and is_instance_valid(sound_stone)
	):
		active_stream = sound_stone
	elif (
		(
			target_node.is_in_group(SURFACE_WET)
			or NodeQuery.find_ancestor_in_group(target_node, SURFACE_WET) != null
		)
		and is_instance_valid(sound_wet_dirt)
	):
		active_stream = sound_wet_dirt

	_cached_floor_collider = target_node
	_cached_active_stream = active_stream
	_cached_is_on_ice = is_on_ice
	_cached_is_on_snow = is_on_snow
	_cached_snow_ground = _current_snow_ground


## Resets active surface flags and stream back to defaults.
func _reset_surface_state() -> void:
	active_stream = sound_default
	is_on_ice = false
	is_on_snow = false
	_current_snow_ground = null


## Clears cached floor collider and resolved surface fields.
func _clear_surface_cache() -> void:
	_cached_floor_collider = null
	_cached_active_stream = null
	_cached_is_on_ice = false
	_cached_is_on_snow = false
	_cached_snow_ground = null


## Stamps footprint depression into active [SnowGround] at impact point.
func _stamp_snow_footstep(is_sprinting: bool, is_crouching: bool) -> void:
	if not is_instance_valid(_current_snow_ground):
		return

	var radius: float = snow_stamp_radius
	var intensity: float = 0.6
	if is_sprinting:
		radius *= 1.25
		intensity = 0.85
	elif is_crouching:
		radius *= 0.85
		intensity = 0.45

	var travel_forward: Vector3 = player_body.global_transform.basis.z.normalized()
	var rotation_angle: float = atan2(-travel_forward.x, travel_forward.z)

	print("FootstepManager: Stamping boot print at ", _last_hit_position)
	_current_snow_ground.deform_at(_last_hit_position, radius, intensity, rotation_angle, false)


## Recharges footstep step timer based on movement state.
func _reset_timer(is_sprinting: bool, is_crouching: bool) -> void:
	if is_sprinting:
		step_timer = sprint_step_interval
	elif is_crouching:
		step_timer = crouch_step_interval
	else:
		step_timer = walk_step_interval
