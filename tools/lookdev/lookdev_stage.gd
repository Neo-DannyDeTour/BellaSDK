@tool
class_name LookDevStage
extends Node3D
## Neutral Forward+ look-dev stage for MCP visual QA of assets and PBR materials.
##
## Exposes [member camera_preset] and [member preview_material] for editor and runtime
## inspection via [Camera3D], [MeshInstance3D] shader ball, and grazing-angle tile wall.

## Camera framing presets for asset silhouettes, face likeness, and grazing PBR checks.
enum CameraPreset {
	HERO_34,
	FRONT,
	SIDE,
	BACK,
	CLOSEUP_FACE,
	GRAZING_MATERIAL,
}

## Camera position for 3/4 hero framing around [member _asset_mount].
const POS_HERO_34: Vector3 = Vector3(2.2, 1.7, 2.6)
## Look target for 3/4 hero framing.
const TARGET_HERO_34: Vector3 = Vector3(0.0, 0.9, 0.0)
## Camera position for front elevation check.
const POS_FRONT: Vector3 = Vector3(0.0, 1.2, 3.0)
## Look target for front, side, and back elevation checks.
const TARGET_MID_BODY: Vector3 = Vector3(0.0, 0.9, 0.0)
## Camera position for right-side profile check.
const POS_SIDE: Vector3 = Vector3(3.0, 1.2, 0.0)
## Camera position for rear silhouette check.
const POS_BACK: Vector3 = Vector3(0.0, 1.2, -3.0)
## Camera position for tight portrait / face likeness check.
const POS_CLOSEUP_FACE: Vector3 = Vector3(0.0, 1.55, 0.85)
## Look target for tight portrait / face likeness check.
const TARGET_CLOSEUP_FACE: Vector3 = Vector3(0.0, 1.5, 0.0)
## Camera position for grazing-angle tiling and roughness check on [member _tile_wall].
const POS_GRAZING_MATERIAL: Vector3 = Vector3(2.3, 1.7, -1.7)
## Look target on the 4m x 4m [member _tile_wall].
const TARGET_GRAZING_MATERIAL: Vector3 = Vector3(-0.3, 1.7, -3.0)

## Standard FOV in degrees for full-asset inspection presets.
const FOV_STANDARD: float = 40.0
## Narrow portrait FOV in degrees for [enum CameraPreset.CLOSEUP_FACE].
const FOV_CLOSEUP: float = 35.0
## Wider FOV in degrees for [enum CameraPreset.GRAZING_MATERIAL].
const FOV_GRAZING: float = 42.0

## Active look-dev camera framing preset; auto-applies in editor and runtime.
@export var camera_preset: CameraPreset = CameraPreset.HERO_34:
	set(value):
		camera_preset = value
		_apply_camera_preset()

## Optional [Material] override applied to [member _shader_ball] and [member _tile_wall].
@export var preview_material: Material = null:
	set(value):
		preview_material = value
		_apply_preview_material()

@onready var _asset_mount: Node3D = $AssetMount
@onready var _shader_ball: MeshInstance3D = $ShaderBall
@onready var _tile_wall: MeshInstance3D = $TileWall
@onready var _lookdev_camera: Camera3D = $LookDevCamera


## Disables per-frame loops, validates stage nodes, and applies initial inspector state.
func _ready() -> void:
	set_process(false)
	set_physics_process(false)
	assert(_asset_mount != null, "LookDevStage requires AssetMount Node3D child.")
	assert(_shader_ball != null, "LookDevStage requires ShaderBall MeshInstance3D child.")
	assert(_tile_wall != null, "LookDevStage requires TileWall MeshInstance3D child.")
	assert(_lookdev_camera != null, "LookDevStage requires LookDevCamera Camera3D child.")
	_apply_camera_preset()
	_apply_preview_material()


## Repositions [member _lookdev_camera] to match [member camera_preset].
func _apply_camera_preset() -> void:
	if not is_inside_tree():
		return
	var cam: Camera3D = _resolve_camera()
	if not is_instance_valid(cam):
		return
	var cam_pos: Vector3 = POS_HERO_34
	var look_target: Vector3 = TARGET_HERO_34
	var target_fov: float = FOV_STANDARD
	match camera_preset:
		CameraPreset.HERO_34:
			cam_pos = POS_HERO_34
			look_target = TARGET_HERO_34
			target_fov = FOV_STANDARD
		CameraPreset.FRONT:
			cam_pos = POS_FRONT
			look_target = TARGET_MID_BODY
			target_fov = FOV_STANDARD
		CameraPreset.SIDE:
			cam_pos = POS_SIDE
			look_target = TARGET_MID_BODY
			target_fov = FOV_STANDARD
		CameraPreset.BACK:
			cam_pos = POS_BACK
			look_target = TARGET_MID_BODY
			target_fov = FOV_STANDARD
		CameraPreset.CLOSEUP_FACE:
			cam_pos = POS_CLOSEUP_FACE
			look_target = TARGET_CLOSEUP_FACE
			target_fov = FOV_CLOSEUP
		CameraPreset.GRAZING_MATERIAL:
			cam_pos = POS_GRAZING_MATERIAL
			look_target = TARGET_GRAZING_MATERIAL
			target_fov = FOV_GRAZING
	cam.fov = target_fov
	cam.look_at_from_position(cam_pos, look_target, Vector3.UP)


## Applies [member preview_material] to [member _shader_ball] and [member _tile_wall].
func _apply_preview_material() -> void:
	if not is_inside_tree():
		return
	var ball: MeshInstance3D = _resolve_mesh_node(_shader_ball, ^"ShaderBall")
	if is_instance_valid(ball):
		ball.material_override = preview_material
	var wall: MeshInstance3D = _resolve_mesh_node(_tile_wall, ^"TileWall")
	if is_instance_valid(wall):
		wall.material_override = preview_material


## Resolves [member _lookdev_camera] safely even if called from an editor setter pre-ready.
func _resolve_camera() -> Camera3D:
	if is_instance_valid(_lookdev_camera):
		return _lookdev_camera
	var node: Node = get_node_or_null(^"LookDevCamera")
	if node is Camera3D:
		return node as Camera3D
	return null


## Resolves a [MeshInstance3D] child safely even if called from an editor setter pre-ready.
func _resolve_mesh_node(cached: MeshInstance3D, node_path: NodePath) -> MeshInstance3D:
	if is_instance_valid(cached):
		return cached
	var node: Node = get_node_or_null(node_path)
	if node is MeshInstance3D:
		return node as MeshInstance3D
	return null
