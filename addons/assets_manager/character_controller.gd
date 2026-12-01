extends CharacterBody3D

@export var walk_speed := 3.0
@export var run_speed := 6.0
@export var sprint_key: Key = KEY_SHIFT
@export var attack_action: StringName = &"ui_accept"
@export var visual_path: NodePath = ^"Visual"
@export var idle_player: NodePath
@export var idle_animation: StringName
@export var walk_player: NodePath
@export var walk_animation: StringName
@export var run_player: NodePath
@export var run_animation: StringName
@export var attack_player: NodePath
@export var attack_animation: StringName

var active_player: AnimationPlayer
var attack_remaining := 0.0


func _physics_process(delta: float) -> void:
	var input := Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down")
	var direction := Vector3(input.x, 0.0, input.y)
	var running := Input.is_key_pressed(sprint_key)
	var speed := run_speed if running else walk_speed
	velocity.x = direction.x * speed
	velocity.z = direction.z * speed
	if not is_on_floor():
		velocity.y -= float(ProjectSettings.get_setting("physics/3d/default_gravity")) * delta
	else:
		velocity.y = 0.0
	move_and_slide()
	var visual := get_node_or_null(visual_path) as Node3D
	if visual and direction.length_squared() > 0.0:
		visual.rotation.y = atan2(-direction.x, -direction.z)

	if not attack_action.is_empty() and InputMap.has_action(attack_action) and Input.is_action_just_pressed(attack_action):
		var attack := get_node_or_null(attack_player) as AnimationPlayer
		if attack and not attack_animation.is_empty() and attack.has_animation(attack_animation):
			attack_remaining = attack.get_animation(attack_animation).length
			_play_animation(attack_player, attack_animation, true)
	if attack_remaining > 0.0:
		attack_remaining -= delta
		return
	if direction.length_squared() == 0.0:
		_play_animation(idle_player, idle_animation)
	elif running and not run_animation.is_empty():
		_play_animation(run_player, run_animation)
	else:
		_play_animation(walk_player, walk_animation)


func _play_animation(path: NodePath, clip: StringName, restart: bool = false) -> void:
	var animation_player := get_node_or_null(path) as AnimationPlayer if not path.is_empty() else null
	if animation_player == null or clip.is_empty() or not animation_player.has_animation(clip):
		if active_player:
			active_player.stop()
			active_player = null
		return
	if active_player and active_player != animation_player:
		active_player.stop()
	active_player = animation_player
	if restart or animation_player.current_animation != clip or not animation_player.is_playing():
		animation_player.play(clip)
