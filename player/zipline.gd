## Universal cable extension providing interactive zipline traversal and audio feedback.
@tool
class_name Zipline
extends UniversalCable3D

# --------------------------------------
# CONSTANTS
# --------------------------------------
## Canonical group name registering this entity as an interactable volume.
const GROUP_INTERACTABLE: StringName = &"interactable"

# --------------------------------------
# EXPORTS
# --------------------------------------
## Vertical offset positioning dynamic 3D interaction label near cable hit point.
@export var label_offset_amount: float = 0.35

# --------------------------------------
# PUBLIC VARIABLES
# --------------------------------------
## Indicates whether a player character is currently mounted on this zipline.
var player_on_zipline: bool = false

## Reference to the mounted character entity.
var current_player: CharacterBody3D = null

## Cached world coordinate of mounted character from preceding physics frame.
var last_player_pos: Vector3 = Vector3.ZERO

## Estimated linear transit velocity calculated across physics frames.
var current_travel_velocity: Vector3 = Vector3.ZERO

# --------------------------------------
# PRIVATE VARIABLES
# --------------------------------------
## Cached active camera reference from the main viewport.
var _cached_camera: Camera3D = null

## Cached [InputHelper] autoload reference resolved once on ready.
var _input_helper: Node = null

# --------------------------------------
# ONREADY REFERENCES
# --------------------------------------
## Crosshair interaction component child of interact area.
@onready var interact_component: InteractComponent = (
	$InteractArea/InteractComponent
	if $InteractArea/InteractComponent is InteractComponent
	else null
)

## Visual outline shader component managing focus effects.
@onready var highlight_component: HighlightComponent = (
	$InteractArea/HighlightComponent
	if $InteractArea/HighlightComponent is HighlightComponent
	else null
)

## 3D billboard text label displaying interaction key hints.
@onready
var interact_label: Label3D = $InteractArea/Label3D if $InteractArea/Label3D is Label3D else null

## Airborne proximity area detecting player body entries.
@onready var proximity_area: Area3D = get_node_or_null("ProximityArea") as Area3D

## 3D audio player for downhill slide whoosh sounds.
@onready
var slide_audio: AudioStreamPlayer3D = $SlideAudio if $SlideAudio is AudioStreamPlayer3D else null

## 3D audio player for uphill hand climbing sounds.
@onready
var climb_audio: AudioStreamPlayer3D = $ClimbAudio if $ClimbAudio is AudioStreamPlayer3D else null


# --------------------------------------
# LIFECYCLE METHODS
# --------------------------------------
## Initializes groups, input action labels, and binds interaction and proximity signals.
func _ready() -> void:
	print("Zipline: _ready() - Initializing zipline interactable.")
	super._ready()

	add_to_group(GROUP_INTERACTABLE)
	add_to_group(&"interactables")

	if Engine.is_editor_hint():
		return

	if not is_instance_valid(interact_component):
		push_error("Zipline: InteractComponent not found!")
		return

	if is_instance_valid(interact_label):
		interact_label.hide()
		_input_helper = get_node_or_null("/root/InputHelper") if is_inside_tree() else null
		if is_instance_valid(_input_helper) and _input_helper.has_method(&"get_action_key_label"):
			var key_name: String = str(_input_helper.call(&"get_action_key_label", &"interact", ""))
			if not key_name.is_empty():
				interact_label.text = "[" + key_name + "] to use ZIPLINE"

	interact_component.interacted.connect(_on_interact_component_interacted)

	if not interact_component.focused.is_connected(_on_focused):
		interact_component.focused.connect(_on_focused)
	if not interact_component.unfocused.is_connected(_on_unfocused):
		interact_component.unfocused.connect(_on_unfocused)

	if is_instance_valid(proximity_area):
		if not proximity_area.body_entered.is_connected(_on_proximity_body_entered):
			proximity_area.body_entered.connect(_on_proximity_body_entered)

	set_physics_process(false)


## Disconnects proximity signals and cleans up on tree exit.
func _exit_tree() -> void:
	if Engine.is_editor_hint():
		return

	if is_instance_valid(proximity_area):
		if proximity_area.body_entered.is_connected(_on_proximity_body_entered):
			proximity_area.body_entered.disconnect(_on_proximity_body_entered)


## Tracks player travel velocity, adjusts audio playback, and updates hint label.
func _physics_process(delta: float) -> void:
	if not is_inside_tree() or Engine.is_editor_hint():
		return

	if player_on_zipline and is_instance_valid(current_player):
		if is_instance_valid(slide_audio):
			slide_audio.global_position = current_player.global_position
		if is_instance_valid(climb_audio):
			climb_audio.global_position = current_player.global_position

		current_travel_velocity = ((current_player.global_position - last_player_pos) / delta)
		var speed: float = current_travel_velocity.length()

		if speed < 0.5:
			if is_instance_valid(slide_audio) and slide_audio.playing:
				slide_audio.stop()
			if is_instance_valid(climb_audio) and climb_audio.playing:
				climb_audio.stop()
		elif current_travel_velocity.y < -0.1:
			if is_instance_valid(climb_audio) and climb_audio.playing:
				climb_audio.stop()
			if is_instance_valid(slide_audio) and not slide_audio.playing:
				slide_audio.play()
		elif current_travel_velocity.y > 0.1:
			if is_instance_valid(slide_audio) and slide_audio.playing:
				slide_audio.stop()
			if is_instance_valid(climb_audio) and not climb_audio.playing:
				climb_audio.play()
		else:
			if is_instance_valid(climb_audio) and climb_audio.playing:
				climb_audio.stop()
			if is_instance_valid(slide_audio) and not slide_audio.playing:
				slide_audio.play()

		last_player_pos = current_player.global_position

	if (
		is_instance_valid(interact_component)
		and interact_component.is_currently_focused
		and not player_on_zipline
	):
		var cam: Camera3D = _get_camera()
		if is_instance_valid(cam) and is_instance_valid(interact_label):
			var hit_point_val: Variant = interact_component.last_hit_position
			var hit_point: Vector3 = hit_point_val if hit_point_val is Vector3 else Vector3.ZERO

			var cam_right: Vector3 = cam.global_transform.basis.x
			var cam_up: Vector3 = cam.global_transform.basis.y

			var final_pos: Vector3 = hit_point + (cam_right * label_offset_amount) + (cam_up * 0.1)
			interact_label.global_position = final_pos


# --------------------------------------
# PUBLIC METHODS
# --------------------------------------
## Validates player cooldown and initializes zipline attachment kinematics.
func force_grab_zipline(player: CharacterBody3D) -> void:
	print("Zipline: force_grab_zipline() called for ", player.name)
	if player_on_zipline or not is_instance_valid(player):
		return

	if player.has_method(&"has_zipline_cooldown"):
		var cooldown_val: Variant = player.call(&"has_zipline_cooldown")
		if cooldown_val == true:
			print("Zipline: Player has cooldown. Rejecting grab.")
			return

	if player.has_method(&"_on_zipline_grabbed"):
		print("Zipline: Player accepted. Attaching to cable.")
		player_on_zipline = true
		current_player = player

		last_player_pos = current_player.global_position

		if is_instance_valid(interact_label):
			interact_label.hide()

		var count: int = curve.get_point_count()
		var point_a: Vector3 = to_global(curve.get_point_position(0))
		var point_b: Vector3 = to_global(curve.get_point_position(count - 1))

		player.call(&"_on_zipline_grabbed", self, point_a, point_b)

		if is_instance_valid(highlight_component):
			highlight_component.suppress(true)

		_sync_physics_process()


## Passes manual interaction call directly into zipline attachment flow.
func interact_with(character: CharacterBody3D) -> void:
	print("Zipline: interact_with() called.")
	force_grab_zipline(character)


## Cleans up active player references, stops audio, and un-suppresses outlines.
func on_player_released() -> void:
	print("Zipline: on_player_released() called. Resetting zipline state.")
	player_on_zipline = false
	current_player = null

	if is_instance_valid(slide_audio) and slide_audio.playing:
		slide_audio.stop()
	if is_instance_valid(climb_audio) and climb_audio.playing:
		climb_audio.stop()

	if is_instance_valid(highlight_component):
		highlight_component.suppress(false)

	_sync_physics_process()


## Returns estimated linear transit velocity calculated across frames.
func get_current_travel_velocity() -> Vector3:
	return current_travel_velocity


# --------------------------------------
# PRIVATE METHODS
# --------------------------------------
## Displays interact prompt label when player focuses zipline volume.
func _on_focused() -> void:
	if not player_on_zipline and is_instance_valid(interact_label):
		interact_label.show()
	_sync_physics_process()


## Hides interact prompt label when player looks away from zipline volume.
func _on_unfocused() -> void:
	if is_instance_valid(interact_label):
		interact_label.hide()
	_sync_physics_process()


## Handles interact component interaction signal to mount player to zipline.
func _on_interact_component_interacted(player: CharacterBody3D) -> void:
	print("Zipline: _on_interact_component_interacted() called.")
	force_grab_zipline(player)


## Handles airborne player entering proximity area to trigger auto-grab.
func _on_proximity_body_entered(body: Node3D) -> void:
	if not is_instance_valid(body) or player_on_zipline:
		return

	var character: CharacterBody3D = body as CharacterBody3D
	if not is_instance_valid(character):
		return

	var is_floor_val: Variant = character.call(&"is_on_floor")
	if is_floor_val == true or character.is_on_floor():
		return

	if character.has_method(&"has_zipline_cooldown"):
		var cooldown_val: Variant = character.call(&"has_zipline_cooldown")
		if cooldown_val == true:
			return

	force_grab_zipline.call_deferred(character)


## Caches and returns active player [Camera3D] from current viewport.
func _get_camera() -> Camera3D:
	if not is_instance_valid(_cached_camera):
		var vp: Viewport = get_viewport()
		if is_instance_valid(vp):
			_cached_camera = vp.get_camera_3d()
	return _cached_camera


## Enables [method _physics_process] only while ridden or focused.
func _sync_physics_process() -> void:
	if Engine.is_editor_hint():
		return
	var is_focused: bool = (
		is_instance_valid(interact_component) and interact_component.is_currently_focused
	)
	set_physics_process(player_on_zipline or is_focused)
