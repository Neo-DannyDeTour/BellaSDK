## Collapsing overhead vent walkway triggered by scripted events.
##
## Plays a warning bend animation, camera shake, and shudder over [member bend_delay_sec]
## while remaining walkable, then drops [member _vent_body] to the floor below and
## emits an impact screenshake.
class_name BreakableVent
extends Node3D

## Duration in seconds of the warning bend/shudder before the vent drops.
@export var bend_delay_sec: float = 2.0
## Camera screenshake intensity during the warning bend phase.
@export var shake_intensity: float = 0.55
## Camera screenshake intensity when the vent impacts the ground.
@export var impact_shake_intensity: float = 0.75
## Fallback vertical drop distance in meters if downward raycast hits nothing.
@export var fall_distance: float = 6.5
## Duration in seconds of the fall tween to the ground.
@export var fall_duration_sec: float = 0.75
## Animation name played on the nested [AnimationPlayer] during warning bend.
@export var bend_anim_name: StringName = &"bend_warning"
## Optional 3D sound effect played when the vent breaks free and falls.
@export var fall_sfx: AudioStream = null
## Optional 3D sound effect played when the vent begins bending.
@export var bend_sfx: AudioStream = null

## Guards against triggering the collapse sequence more than once.
var _has_collapsed: bool = false
## Single active tween driving both warning shudder and ground fall.
var _collapse_tween: Tween = null

## Walkable vent body holding collision shapes and visual model.
@onready var _vent_body: StaticBody3D = $VentBody


## Disables per-frame processing and validates required [StaticBody3D] child.
func _ready() -> void:
	set_process(false)
	set_physics_process(false)
	assert(_vent_body != null, "BreakableVent: Missing VentBody StaticBody3D child.")


## Kills any active collapse tween when exiting the scene tree.
func _exit_tree() -> void:
	Utilities.safe_kill_tween(_collapse_tween)


## Starts the one-shot warning bend and subsequent vent collapse sequence.
func trigger_collapse() -> void:
	if _has_collapsed or not is_instance_valid(_vent_body):
		return
	_has_collapsed = true
	print("BreakableVent: Collapse triggered on ", name)

	var anim_player: AnimationPlayer = _find_animation_player()
	if is_instance_valid(anim_player) and anim_player.has_animation(bend_anim_name):
		anim_player.play(bend_anim_name)

	if is_instance_valid(Events):
		Events.screenshake_requested.emit(shake_intensity, bend_delay_sec)

	if bend_sfx != null and is_instance_valid(AudioPool):
		AudioPool.play_sfx_3d(bend_sfx, _vent_body.global_position)

	Utilities.safe_kill_tween(_collapse_tween)
	_collapse_tween = create_tween()

	if bend_delay_sec > 0.0:
		var base_rot: Vector3 = _vent_body.rotation
		var step_dur: float = bend_delay_sec * 0.25
		_collapse_tween.tween_property(
			_vent_body, "rotation", base_rot + Vector3(0.03, 0.0, 0.02), step_dur
		)
		_collapse_tween.tween_property(
			_vent_body, "rotation", base_rot + Vector3(-0.02, 0.0, -0.025), step_dur
		)
		_collapse_tween.tween_property(
			_vent_body, "rotation", base_rot + Vector3(0.045, 0.0, 0.03), step_dur
		)
		_collapse_tween.tween_property(
			_vent_body, "rotation", base_rot + Vector3(0.075, 0.0, -0.04), step_dur
		)

	_collapse_tween.tween_callback(_begin_fall)


## Disables walkway collision, raycasts ground, and tweens [member _vent_body] down.
func _begin_fall() -> void:
	if not is_instance_valid(self) or not is_inside_tree() or not is_instance_valid(_vent_body):
		return

	_disable_walkway_collision()

	var drop_dist: float = fall_distance
	var world_3d: World3D = get_world_3d()
	if is_instance_valid(world_3d):
		var space_state: PhysicsDirectSpaceState3D = world_3d.direct_space_state
		if is_instance_valid(space_state):
			var origin: Vector3 = _vent_body.global_position
			var target: Vector3 = origin + Vector3(0.0, -fall_distance, 0.0)
			var exclude: Array[RID] = [_vent_body.get_rid()]
			var hit: Dictionary = Utilities.raycast_3d(
				space_state, origin, target, CollisionLayers.MASK_ENVIRONMENT, exclude
			)
			if not hit.is_empty():
				var raw_pos: Variant = hit.get("position")
				if raw_pos is Vector3:
					var hit_pos: Vector3 = raw_pos
					drop_dist = maxf(0.1, origin.y - hit_pos.y)

	if fall_sfx != null and is_instance_valid(AudioPool):
		AudioPool.play_sfx_3d(fall_sfx, _vent_body.global_position)

	var end_y: float = _vent_body.global_position.y - drop_dist
	var crumpled_rot: Vector3 = _vent_body.rotation + Vector3(0.32, 0.0, -0.24)

	Utilities.safe_kill_tween(_collapse_tween)
	_collapse_tween = create_tween().set_parallel(true)
	_collapse_tween.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	_collapse_tween.tween_property(_vent_body, "global_position:y", end_y, fall_duration_sec)
	_collapse_tween.tween_property(_vent_body, "rotation", crumpled_rot, fall_duration_sec)
	_collapse_tween.chain().tween_callback(_on_impact)


## Emits impact screenshake once [member _vent_body] reaches the floor.
func _on_impact() -> void:
	if not is_instance_valid(self):
		return
	print("BreakableVent: Impact on ", name)
	if is_instance_valid(Events):
		Events.screenshake_requested.emit(impact_shake_intensity, 0.45)


## Disables collision on [member _vent_body] using deferred physics updates.
func _disable_walkway_collision() -> void:
	_vent_body.set_deferred(&"collision_layer", CollisionLayers.MASK_NONE)
	_vent_body.set_deferred(&"collision_mask", CollisionLayers.MASK_NONE)
	for child: Node in _vent_body.get_children():
		if child is CollisionShape3D:
			(child as CollisionShape3D).set_deferred(&"disabled", true)


## Locates an [AnimationPlayer] inside [member _vent_body]/Model if present.
func _find_animation_player() -> AnimationPlayer:
	var model_node: Node = _vent_body.get_node_or_null("Model")
	if not is_instance_valid(model_node):
		return null
	var direct: Node = model_node.get_node_or_null("AnimationPlayer")
	if direct is AnimationPlayer:
		return direct as AnimationPlayer
	var found: Node = model_node.find_child("AnimationPlayer", true, false)
	return found as AnimationPlayer if found is AnimationPlayer else null
