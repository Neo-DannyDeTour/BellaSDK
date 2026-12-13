@tool
## Controls checkpoint triggers, in-game holograms, and level design editor visualizers.
## Syncs collision boundaries with an integrated [EditorTriggerVisualizer] gizmo.
class_name Checkpoint
extends EditorVolumeArea3D

@export_group("Trigger Debug Visualizer")
## Debug fill color applied to the visualizer when activated.
@export var active_color: Color = Color(0.0, 0.9, 0.4, 0.35):
	set(value):
		active_color = value
		if is_inside_tree() and is_activated:
			_update_bounds()

## Outline edge color applied to the visualizer when activated.
@export var active_outline_color: Color = Color(0.2, 1.0, 0.5, 0.95):
	set(value):
		active_outline_color = value
		if is_inside_tree() and is_activated:
			_update_bounds()

## Debug text displayed on the 3D billboard visualizer when activated.
@export var active_text: String = "CHECKPOINT ACTIVATED":
	set(value):
		active_text = value
		if is_inside_tree() and is_activated:
			_update_bounds()

@export_group("Hologram Settings")
## In-game floating [Label3D] text displayed over the hologram.
@export var label_text: String = "Checkpoint":
	set(value):
		label_text = value
		if is_inside_tree():
			_update_hologram()

## Primary emission color for the scrolling hologram lines.
@export var line_color: Color = Color.GREEN:
	set(value):
		line_color = value
		if is_inside_tree():
			_update_hologram()

## Translucent albedo base color of the in-game hologram cylinder.
@export var base_color: Color = Color(0.0, 0.2, 0.8, 0.1):
	set(value):
		base_color = value
		if is_inside_tree():
			_update_hologram()

## Vertical scrolling velocity of the in-game hologram effect.
@export var speed: float = 1.0:
	set(value):
		speed = value
		if is_inside_tree():
			_update_hologram()

## Total count of horizontal scanlines drawn across the hologram.
@export var line_count: float = 2.0:
	set(value):
		line_count = value
		if is_inside_tree():
			_update_hologram()

## Normalized width and thickness of the scrolling hologram stripes.
@export_range(0.01, 1.0) var line_thickness: float = 0.1:
	set(value):
		line_thickness = value
		if is_inside_tree():
			_update_hologram()

## Glow intensity factor amplifying emission on hologram stripes.
@export var glow_multiplier: float = 2.0:
	set(value):
		glow_multiplier = value
		if is_inside_tree():
			_update_hologram()

@export_group("Audio Settings")
## The [AudioStream] sound played upon first checkpoint activation.
@export var activation_sound: AudioStream

## Child [AudioStreamPlayer3D] used for checkpoint audio cues.
@onready var audio_player: AudioStreamPlayer3D = (
	get_node_or_null("AudioStreamPlayer3D") as AudioStreamPlayer3D
)

## Tracks whether this checkpoint is currently the active respawn point.
var is_activated: bool = false

## Original hologram label text cached to restore visual state if deactivated.
var original_label_text: String = ""

## Original hologram speed cached to restore visual state if deactivated.
var original_speed: float = 1.0

## Original line thickness cached to restore visual state if deactivated.
var original_line_thickness: float = 0.1

## Original base color cached to restore visual state if deactivated.
var original_base_color: Color = Color(0.0, 0.2, 0.8, 0.1)


## Configures default volume offset and debug visualizer styling for checkpoints.
func _init() -> void:
	trigger_offset = Vector3(0.0, 1.0, 0.0)
	trigger_color = Color(0.1, 0.5, 0.9, 0.25)
	outline_color = Color(0.3, 0.8, 1.0, 0.9)
	trigger_text = "CHECKPOINT"


## Initializes shape, syncs visualizer and hologram, and connects callbacks.
func _ready() -> void:
	#print("Checkpoint: Initializing checkpoint instance at ", name)
	super._ready()
	_update_hologram()

	if not Engine.is_editor_hint():
		add_to_group(&"checkpoints")
		original_label_text = label_text
		original_speed = speed
		original_line_thickness = line_thickness
		original_base_color = base_color

		if not body_entered.is_connected(_on_body_entered):
			body_entered.connect(_on_body_entered)


## Compatibility forwarder synchronizing collision and visualizer bounds.
func _update_trigger_shape() -> void:
	_update_bounds()


## Returns active fill tint when activated, otherwise the inactive trigger color.
func _get_effective_trigger_color() -> Color:
	return active_color if is_activated else trigger_color


## Returns active outline tint when activated, otherwise the inactive outline color.
func _get_effective_outline_color() -> Color:
	return active_outline_color if is_activated else outline_color


## Returns active debug label when activated, otherwise the inactive trigger label.
func _get_effective_trigger_text() -> String:
	return active_text if is_activated else trigger_text


## Passes color, scanline, and speed properties to the hologram shader.
func _update_hologram() -> void:
	if not is_inside_tree():
		return

	var mesh: MeshInstance3D = _get_hologram_mesh()
	if is_instance_valid(mesh):
		mesh.set_instance_shader_parameter("line_color", line_color)
		mesh.set_instance_shader_parameter("base_color", base_color)
		mesh.set_instance_shader_parameter("speed", speed)
		mesh.set_instance_shader_parameter("line_count", line_count)
		mesh.set_instance_shader_parameter("line_thickness", line_thickness)
		mesh.set_instance_shader_parameter("glow_multiplier", glow_multiplier)

	var label: Label3D = _get_hologram_label()
	if is_instance_valid(label):
		label.text = label_text


## Safely retrieves the child hologram [MeshInstance3D] instance.
func _get_hologram_mesh() -> MeshInstance3D:
	return get_node_or_null("HologramMesh") as MeshInstance3D


## Safely retrieves the child floating [Label3D] node.
func _get_hologram_label() -> Label3D:
	return get_node_or_null("Label3D") as Label3D


## Evaluates physics body entry to activate checkpoint for the player.
func _on_body_entered(body: Node3D) -> void:
	if Engine.is_editor_hint():
		return

	if body.name == "Player" or body.is_in_group("Player"):
		if "noclip" in body and body.get("noclip") == true:
			return

		if not is_activated:
			activate_checkpoint()


## Activates checkpoint, updates [SaveManager] position, and updates visuals.
func activate_checkpoint() -> void:
	print("Checkpoint: Activating checkpoint at ", global_position)
	get_tree().call_group(&"checkpoints", "deactivate_checkpoint")

	is_activated = true
	SaveManager.last_checkpoint_pos = global_position
	print("Checkpoint: Saved player position -> ", SaveManager.last_checkpoint_pos)

	label_text = "Checkpoint Activated"
	speed = -1.0
	line_thickness = 0.8
	base_color = Color(0.0, 0.906, 0.471, 0.102)
	_update_hologram()
	_update_bounds()

	if is_instance_valid(audio_player) and activation_sound:
		print("Checkpoint: Playing activation sound.")
		audio_player.stream = activation_sound
		audio_player.play()
	else:
		print("Checkpoint: Warning - No audio_player or activation_sound assigned.")


## Deactivates checkpoint and restores cached original visual parameters.
func deactivate_checkpoint() -> void:
	if not is_activated:
		return

	print("Checkpoint: Deactivating checkpoint at ", global_position)
	is_activated = false

	label_text = original_label_text
	speed = original_speed
	line_thickness = original_line_thickness
	base_color = original_base_color
	_update_hologram()
	_update_bounds()
