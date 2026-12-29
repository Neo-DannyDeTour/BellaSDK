@tool
## Dynamic hexagonal energy shield on Physics Layer 5 with inspector sizing and hex shatter.
class_name HexShield
extends StaticBody3D

## Emitted once health reaches zero and the shatter sequence begins.
signal shield_shattered

## Physics Layer 5 bitmask value corresponding to Enemies.
const LAYER_ENEMIES: int = 1 << 4

## Instance shader parameter storing world-meter shield width and height.
const PARAM_SHIELD_SIZE: StringName = &"shield_size"

## Instance shader parameter storing active QuadMesh canvas dimensions.
const PARAM_CANVAS_SIZE: StringName = &"canvas_size"

## Instance shader parameter storing local-space hit coordinates.
const PARAM_HIT_POS: StringName = &"hit_local_pos"

## Instance shader parameter driving expanding red ring and edge blink (0.0 to 1.0).
const PARAM_HIT_PROGRESS: StringName = &"hit_progress"

## Instance shader parameter driving hexagon scatter and fade out.
const PARAM_SHATTER: StringName = &"shatter_progress"

## Instanced O(1) shard shader used by [MultiMeshInstance3D] during shatter.
const SHARD_SHADER: Shader = preload("res://vfx/hex_shield_shard.gdshader")

## Isotropic flat-top hex grid cell spacing matching [code]vfx/hex_shield.gdshader[/code].
const HEX_GRID_STEP: Vector2 = Vector2(1.7320508, 1.0)

## Default fallback colors and scalar parameters when no [ShaderMaterial] is attached.
const DEFAULT_BASE_COLOR: Color = Color(0.02, 0.45, 1.0, 1.0)
const DEFAULT_RIM_COLOR: Color = Color(0.55, 0.95, 1.0, 1.0)
const DEFAULT_HIT_COLOR: Color = Color(1.0, 0.06, 0.04, 1.0)
const DEFAULT_HEX_DENSITY: float = 3.8
const DEFAULT_EMISSION_ENERGY: float = 3.0
const DEFAULT_CORNER_RADIUS: float = 0.22
const DEFAULT_SCATTER_DISTANCE: float = 1.6

## Shield width and height in meters, synced live to mesh, collider, and shader.
@export var shield_size: Vector2 = Vector2(3.0, 2.0):
	set(value):
		shield_size = Vector2(maxf(value.x, 0.2), maxf(value.y, 0.2))
		if is_inside_tree():
			_sync_dimensions()

## Thickness of the BoxShape3D collider in meters.
@export_range(0.05, 1.0, 0.05) var collider_thickness: float = 0.15:
	set(value):
		collider_thickness = value
		if is_inside_tree():
			_sync_dimensions()

## Maximum shield hit points before shattering.
@export var max_health: int = 100

## Duration in seconds for the red ring wave and border blink on impact.
@export_range(0.1, 2.0, 0.05) var hit_wave_duration: float = 0.55

## Duration in seconds for flying hexagons to scatter and disappear.
@export_range(0.2, 3.0, 0.05) var shatter_duration: float = 0.9

## Extra meter padding around the shield bounding volume during shatter.
@export_range(0.5, 6.0, 0.25) var shatter_margin: float = 2.5

## Current active health points remaining.
var _current_health: int = 100

## True once health hits zero and shatter animation has triggered.
var _is_shattered: bool = false

## Active tween animating hit shockwave and red border blink.
var _hit_tween: Tween

## Active tween animating shatter progression.
var _shatter_tween: Tween

## Spawned instanced shard renderer active during shatter.
var _shard_multimesh_instance: MultiMeshInstance3D

## Shader material driving [member _shard_multimesh_instance] shatter progress.
var _shard_material: ShaderMaterial

## Visual shield mesh holding the hex shader material.
@onready var mesh_instance: MeshInstance3D = get_node_or_null("MeshInstance3D")

## Physics collider receiving raycast hits from [HitscanWeapon].
@onready
var collision_shape: CollisionShape3D = get_node_or_null("CollisionShape3D") as CollisionShape3D


## Configures Physics Layer 5, validates child nodes, and syncs dimensions.
func _ready() -> void:
	set_process(false)
	set_physics_process(false)

	if not Engine.is_editor_hint():
		assert(is_instance_valid(mesh_instance), "HexShield requires a MeshInstance3D child.")
		assert(is_instance_valid(collision_shape), "HexShield requires a CollisionShape3D child.")

	_current_health = max_health
	collision_layer = LAYER_ENEMIES
	collision_mask = 0

	_sync_dimensions()
	if is_instance_valid(mesh_instance):
		mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mesh_instance.set_instance_shader_parameter(PARAM_HIT_POS, Vector3.ZERO)
		mesh_instance.set_instance_shader_parameter(PARAM_HIT_PROGRESS, 1.0)
		mesh_instance.set_instance_shader_parameter(PARAM_SHATTER, 0.0)

	if not Engine.is_editor_hint():
		print(name, ": HexShield ready on Layer 5 | Size: ", shield_size, " HP: ", _current_health)


## Kills active tweens when leaving the scene tree to prevent teardown leaks.
func _exit_tree() -> void:
	if is_instance_valid(_hit_tween):
		_hit_tween.kill()
		_hit_tween = null
	if is_instance_valid(_shatter_tween):
		_shatter_tween.kill()
		_shatter_tween = null


## Receives hitscan damage from [HitscanWeapon], triggers red edge blink and expanding ring.
func take_damage(amount: int, hit_pos: Vector3, _shot_dir: Vector3 = Vector3.ZERO) -> void:
	if _is_shattered or amount <= 0:
		return

	_current_health = maxi(_current_health - amount, 0)
	print(name, ": Shield hit at ", hit_pos, " | Remaining HP: ", _current_health)

	var local_hit: Vector3 = mesh_instance.to_local(hit_pos)
	mesh_instance.set_instance_shader_parameter(PARAM_HIT_POS, local_hit)
	mesh_instance.set_instance_shader_parameter(PARAM_HIT_PROGRESS, 0.0)

	if is_instance_valid(_hit_tween):
		_hit_tween.kill()

	_hit_tween = create_tween()
	(
		_hit_tween
		. tween_method(_set_hit_progress, 0.0, 1.0, hit_wave_duration)
		. set_trans(Tween.TRANS_CUBIC)
		. set_ease(Tween.EASE_OUT)
	)

	if _current_health == 0:
		_shatter()


## Resizes the QuadMesh, BoxShape3D, and shader uniforms to match [member shield_size].
func _sync_dimensions() -> void:
	if not is_instance_valid(mesh_instance):
		mesh_instance = get_node_or_null("MeshInstance3D") as MeshInstance3D
	if not is_instance_valid(collision_shape):
		collision_shape = get_node_or_null("CollisionShape3D") as CollisionShape3D

	if is_instance_valid(mesh_instance):
		var quad: QuadMesh = mesh_instance.mesh as QuadMesh
		if not is_instance_valid(quad):
			quad = QuadMesh.new()
			mesh_instance.mesh = quad
		quad.size = shield_size
		mesh_instance.set_instance_shader_parameter(PARAM_SHIELD_SIZE, shield_size)
		mesh_instance.set_instance_shader_parameter(PARAM_CANVAS_SIZE, shield_size)

	if is_instance_valid(collision_shape):
		var box: BoxShape3D = collision_shape.shape as BoxShape3D
		if not is_instance_valid(box):
			box = BoxShape3D.new()
			collision_shape.shape = box
		box.size = Vector3(shield_size.x, shield_size.y, collider_thickness)


## Hides the intact quad, spawns instanced flying hex shards, disables collision, and tweens fade.
func _shatter() -> void:
	_is_shattered = true
	print(name, ": Shield HP depleted -> scattering hexagons.")

	set_deferred("collision_layer", 0)
	if is_instance_valid(collision_shape):
		collision_shape.set_deferred("disabled", true)

	if is_instance_valid(mesh_instance):
		mesh_instance.visible = false

	_spawn_shatter_shards()
	shield_shattered.emit()

	if is_instance_valid(_shatter_tween):
		_shatter_tween.kill()

	_shatter_tween = create_tween()
	(
		_shatter_tween
		. tween_method(_set_shatter_progress, 0.0, 1.0, shatter_duration)
		. set_trans(Tween.TRANS_QUAD)
		. set_ease(Tween.EASE_OUT)
	)
	_shatter_tween.tween_callback(queue_free)


## Updates per-instance hit wave progress uniform on [member mesh_instance].
func _set_hit_progress(val: float) -> void:
	if is_instance_valid(mesh_instance):
		mesh_instance.set_instance_shader_parameter(PARAM_HIT_PROGRESS, val)


## Updates shatter progress uniform on the spawned instanced shard material.
func _set_shatter_progress(val: float) -> void:
	if is_instance_valid(_shard_material):
		_shard_material.set_shader_parameter(PARAM_SHATTER, val)


## Spawns a single [MultiMeshInstance3D] draw call containing all active hexagonal shield shards.
func _spawn_shatter_shards() -> void:
	var source_mat: ShaderMaterial = _get_source_shader_material()
	var base_color: Color = _get_shader_color(source_mat, &"base_color", DEFAULT_BASE_COLOR)
	var rim_color: Color = _get_shader_color(source_mat, &"rim_color", DEFAULT_RIM_COLOR)
	var hit_color: Color = _get_shader_color(source_mat, &"hit_color", DEFAULT_HIT_COLOR)
	var hex_density: float = maxf(
		_get_shader_float(source_mat, &"hex_density", DEFAULT_HEX_DENSITY), 0.1
	)
	var emission_energy: float = _get_shader_float(
		source_mat, &"emission_energy", DEFAULT_EMISSION_ENERGY
	)
	var corner_radius: float = _get_shader_float(
		source_mat, &"corner_radius", DEFAULT_CORNER_RADIUS
	)
	var scatter_distance: float = _get_shader_float(
		source_mat, &"scatter_distance", DEFAULT_SCATTER_DISTANCE
	)

	var half_extents: Vector2 = shield_size * 0.5 - Vector2(0.02, 0.02)
	var max_x: int = int(ceilf((half_extents.x + 0.05) * hex_density / HEX_GRID_STEP.x)) + 1
	var max_y: int = int(ceilf((half_extents.y + 0.05) * hex_density / HEX_GRID_STEP.y)) + 1

	var shard_custom_data: Array[Color] = []
	for y_idx: int in range(-max_y, max_y + 1):
		for x_idx: int in range(-max_x, max_x + 1):
			for sub: int in range(2):
				var offset: Vector2 = Vector2(0.5, 0.5) if sub == 1 else Vector2.ZERO
				var cell_id: Vector2 = Vector2(float(x_idx), float(y_idx)) + offset
				var orig_center: Vector2 = (cell_id + Vector2(0.5, 0.5)) * HEX_GRID_STEP
				var orig_meter: Vector2 = orig_center / hex_density
				if _sd_rounded_box(orig_meter, half_extents, corner_radius) <= 0.02:
					var rnd: Vector2 = _hash22(cell_id)
					shard_custom_data.append(Color(orig_meter.x, orig_meter.y, rnd.x, rnd.y))

	if shard_custom_data.is_empty():
		return

	_shard_material = ShaderMaterial.new()
	_shard_material.shader = SHARD_SHADER
	_shard_material.set_shader_parameter(&"base_color", base_color)
	_shard_material.set_shader_parameter(&"rim_color", rim_color)
	_shard_material.set_shader_parameter(&"hit_color", hit_color)
	_shard_material.set_shader_parameter(&"hex_density", hex_density)
	_shard_material.set_shader_parameter(&"emission_energy", emission_energy)
	_shard_material.set_shader_parameter(&"scatter_distance", scatter_distance)
	_shard_material.set_shader_parameter(PARAM_SHATTER, 0.0)

	var shard_quad: QuadMesh = QuadMesh.new()
	shard_quad.size = Vector2(1.0, 1.0)
	shard_quad.subdivide_width = 0
	shard_quad.subdivide_depth = 0
	shard_quad.material = _shard_material

	var multimesh: MultiMesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_custom_data = true
	multimesh.mesh = shard_quad
	multimesh.instance_count = shard_custom_data.size()

	var pad: float = maxf(shatter_margin, scatter_distance * 2.5 + 0.5)
	var bounds_half: Vector3 = Vector3(shield_size.x * 0.5 + pad, shield_size.y * 0.5 + pad, 0.5)
	var shard_aabb: AABB = AABB(-bounds_half, bounds_half * 2.0)
	multimesh.custom_aabb = shard_aabb

	for idx: int in range(shard_custom_data.size()):
		multimesh.set_instance_transform(idx, Transform3D.IDENTITY)
		multimesh.set_instance_custom_data(idx, shard_custom_data[idx])

	_shard_multimesh_instance = MultiMeshInstance3D.new()
	_shard_multimesh_instance.name = "ShatterShards"
	_shard_multimesh_instance.multimesh = multimesh
	_shard_multimesh_instance.custom_aabb = shard_aabb
	_shard_multimesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if is_instance_valid(mesh_instance):
		_shard_multimesh_instance.transform = mesh_instance.transform
		_shard_multimesh_instance.layers = mesh_instance.layers
		_shard_multimesh_instance.visibility_range_end = mesh_instance.visibility_range_end
		_shard_multimesh_instance.visibility_range_end_margin = (
			mesh_instance.visibility_range_end_margin
		)
		_shard_multimesh_instance.visibility_range_fade_mode = (
			mesh_instance.visibility_range_fade_mode
		)
	add_child(_shard_multimesh_instance)


## Resolves the active [ShaderMaterial] on [member mesh_instance], if any.
func _get_source_shader_material() -> ShaderMaterial:
	if not is_instance_valid(mesh_instance):
		return null
	if mesh_instance.material_override is ShaderMaterial:
		return mesh_instance.material_override as ShaderMaterial
	if mesh_instance.get_surface_override_material_count() > 0:
		var override_mat: Material = mesh_instance.get_surface_override_material(0)
		if override_mat is ShaderMaterial:
			return override_mat as ShaderMaterial
	var primitive: PrimitiveMesh = mesh_instance.mesh as PrimitiveMesh
	if is_instance_valid(primitive) and primitive.material is ShaderMaterial:
		return primitive.material as ShaderMaterial
	if is_instance_valid(mesh_instance.mesh) and mesh_instance.mesh.get_surface_count() > 0:
		var surface_mat: Material = mesh_instance.mesh.surface_get_material(0)
		if surface_mat is ShaderMaterial:
			return surface_mat as ShaderMaterial
	return null


## Reads a float shader parameter with a safe typed fallback.
func _get_shader_float(mat: ShaderMaterial, param: StringName, fallback: float) -> float:
	if not is_instance_valid(mat):
		return fallback
	var value: Variant = mat.get_shader_parameter(param)
	if value is float:
		return value as float
	if value is int:
		return float(value as int)
	return fallback


## Reads a [Color] shader parameter with a safe typed fallback.
func _get_shader_color(mat: ShaderMaterial, param: StringName, fallback: Color) -> Color:
	if not is_instance_valid(mat):
		return fallback
	var value: Variant = mat.get_shader_parameter(param)
	if value is Color:
		return value as Color
	return fallback


## Rounded-box signed distance matching [code]sd_rounded_box()[/code] in hex_shield.gdshader.
static func _sd_rounded_box(p: Vector2, half_extents: Vector2, radius: float) -> float:
	var q: Vector2 = p.abs() - half_extents + Vector2(radius, radius)
	var outside: Vector2 = Vector2(maxf(q.x, 0.0), maxf(q.y, 0.0))
	return minf(maxf(q.x, q.y), 0.0) + outside.length() - radius


## Deterministic 2D hash matching [code]hash22()[/code] in hex_shield.gdshader.
static func _hash22(p: Vector2) -> Vector2:
	var p3: Vector3 = Vector3(p.x, p.y, p.x) * Vector3(0.1031, 0.1030, 0.0973)
	p3 = Vector3(p3.x - floorf(p3.x), p3.y - floorf(p3.y), p3.z - floorf(p3.z))
	var dot_val: float = p3.dot(Vector3(p3.y, p3.z, p3.x) + Vector3(33.33, 33.33, 33.33))
	p3 += Vector3(dot_val, dot_val, dot_val)
	var rx: float = (p3.x + p3.y) * p3.z
	var ry: float = (p3.x + p3.z) * p3.y
	return Vector2(rx - floorf(rx), ry - floorf(ry))
