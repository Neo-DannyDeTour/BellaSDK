## Pooled bullet hole [Decal] ring buffer and 3-pass [ImpactVfxBurst] impact VFX manager.
## Listens to [signal Events.bullet_impact_requested]; clears on [signal SceneTree.scene_changed].
#class_name ImpactManager
extends Node3D

## Number of pooled bullet hole [Decal] nodes recycled oldest-first.
const POOL_SIZE: int = 64

## Number of pooled [ImpactVfxBurst] nodes recycled oldest-first.
const VFX_POOL_SIZE: int = 16

## Maximum [ImpactVfxBurst] triggers permitted within a single process frame (shotgun throttle).
const MAX_VFX_BURSTS_PER_FRAME: int = 3

## Physics collision mask eligible for bullet impact particle bursts (environment + interactive).
const VFX_COLLISION_MASK: int = CollisionLayers.MASK_ENVIRONMENT | CollisionLayers.MASK_INTERACTIVE

## Number of procedural bullet hole texture variations baked per surface at startup.
const VARIANT_COUNT: int = 4

## Resolution in pixels for each procedural bullet hole texture.
const TEX_SIZE: int = 64

## Decal projection depth in meters; shallow to avoid bleeding through thin walls.
const PROJECTION_DEPTH: float = 0.1

## Fade applied where the surface normal diverges from projection axis (corners).
const NORMAL_FADE: float = 0.5

## Minimum randomized bullet hole diameter in meters.
const HOLE_SIZE_MIN: float = 0.08

## Maximum randomized bullet hole diameter in meters.
const HOLE_SIZE_MAX: float = 0.12

## Camera distance in meters where GPU distance fade begins.
const FADE_BEGIN: float = 25.0

## Distance in meters over which decals fade to invisible past [constant FADE_BEGIN].
const FADE_LENGTH: float = 5.0

## Preloaded concrete bullet hole albedo textures baked offline by tools/bake_decal_textures.gd.
const CONCRETE_ALBEDOS: Array[Texture2D] = [
	preload("res://assets/vfx/impacts/concrete_0_albedo.png"),
	preload("res://assets/vfx/impacts/concrete_1_albedo.png"),
	preload("res://assets/vfx/impacts/concrete_2_albedo.png"),
	preload("res://assets/vfx/impacts/concrete_3_albedo.png"),
]

## Preloaded concrete bullet hole normal maps.
const CONCRETE_NORMALS: Array[Texture2D] = [
	preload("res://assets/vfx/impacts/concrete_0_normal.png"),
	preload("res://assets/vfx/impacts/concrete_1_normal.png"),
	preload("res://assets/vfx/impacts/concrete_2_normal.png"),
	preload("res://assets/vfx/impacts/concrete_3_normal.png"),
]

## Preloaded wood splintered gouge albedo textures.
const WOOD_ALBEDOS: Array[Texture2D] = [
	preload("res://assets/vfx/impacts/wood_0_albedo.png"),
	preload("res://assets/vfx/impacts/wood_1_albedo.png"),
	preload("res://assets/vfx/impacts/wood_2_albedo.png"),
	preload("res://assets/vfx/impacts/wood_3_albedo.png"),
]

## Preloaded wood bullet hole normal maps.
const WOOD_NORMALS: Array[Texture2D] = [
	preload("res://assets/vfx/impacts/wood_0_normal.png"),
	preload("res://assets/vfx/impacts/wood_1_normal.png"),
	preload("res://assets/vfx/impacts/wood_2_normal.png"),
	preload("res://assets/vfx/impacts/wood_3_normal.png"),
]

## Preloaded metal dent albedo textures.
const METAL_ALBEDOS: Array[Texture2D] = [
	preload("res://assets/vfx/impacts/metal_0_albedo.png"),
	preload("res://assets/vfx/impacts/metal_1_albedo.png"),
	preload("res://assets/vfx/impacts/metal_2_albedo.png"),
	preload("res://assets/vfx/impacts/metal_3_albedo.png"),
]

## Preloaded metal dent normal maps.
const METAL_NORMALS: Array[Texture2D] = [
	preload("res://assets/vfx/impacts/metal_0_normal.png"),
	preload("res://assets/vfx/impacts/metal_1_normal.png"),
	preload("res://assets/vfx/impacts/metal_2_normal.png"),
	preload("res://assets/vfx/impacts/metal_3_normal.png"),
]

## Preloaded metal ORM textures giving a shiny metallic rim around a dark dent.
const METAL_ORMS: Array[Texture2D] = [
	preload("res://assets/vfx/impacts/metal_0_orm.png"),
	preload("res://assets/vfx/impacts/metal_1_orm.png"),
	preload("res://assets/vfx/impacts/metal_2_orm.png"),
	preload("res://assets/vfx/impacts/metal_3_orm.png"),
]

## Preloaded dirt divot albedo textures.
const DIRT_ALBEDOS: Array[Texture2D] = [
	preload("res://assets/vfx/impacts/dirt_0_albedo.png"),
	preload("res://assets/vfx/impacts/dirt_1_albedo.png"),
	preload("res://assets/vfx/impacts/dirt_2_albedo.png"),
	preload("res://assets/vfx/impacts/dirt_3_albedo.png"),
]

## Preloaded dirt divot normal maps.
const DIRT_NORMALS: Array[Texture2D] = [
	preload("res://assets/vfx/impacts/dirt_0_normal.png"),
	preload("res://assets/vfx/impacts/dirt_1_normal.png"),
	preload("res://assets/vfx/impacts/dirt_2_normal.png"),
	preload("res://assets/vfx/impacts/dirt_3_normal.png"),
]

## Preloaded glass star-fracture albedo textures.
const GLASS_ALBEDOS: Array[Texture2D] = [
	preload("res://assets/vfx/impacts/glass_0_albedo.png"),
	preload("res://assets/vfx/impacts/glass_1_albedo.png"),
	preload("res://assets/vfx/impacts/glass_2_albedo.png"),
	preload("res://assets/vfx/impacts/glass_3_albedo.png"),
]

## Preloaded glass star-fracture normal maps.
const GLASS_NORMALS: Array[Texture2D] = [
	preload("res://assets/vfx/impacts/glass_0_normal.png"),
	preload("res://assets/vfx/impacts/glass_1_normal.png"),
	preload("res://assets/vfx/impacts/glass_2_normal.png"),
	preload("res://assets/vfx/impacts/glass_3_normal.png"),
]

## Preloaded shared matte ORM texture giving non-metal holes a rough, non-metallic finish.
const MATTE_ORM_TEXTURE: Texture2D = preload("res://assets/vfx/impacts/impact_matte_orm.png")

## Ring buffer of pre-instantiated bullet hole [Decal] nodes.
var _pool: Array[Decal] = []

## Startup-baked concrete albedo textures; swap for preloaded PNGs without other changes.
var _albedos: Array[Texture2D] = []

## Startup-baked concrete normal maps matching [member _albedos] indices.
var _normals: Array[Texture2D] = []

## Startup-baked wood splintered gouge albedo textures.
var _wood_albedos: Array[Texture2D] = []

## Startup-baked wood normal maps matching [member _wood_albedos] indices.
var _wood_normals: Array[Texture2D] = []

## Startup-baked metal dent albedo textures.
var _metal_albedos: Array[Texture2D] = []

## Startup-baked metal normal maps matching [member _metal_albedos] indices.
var _metal_normals: Array[Texture2D] = []

## Startup-baked metal ORM textures giving a shiny metallic rim around a dark dent.
var _metal_orms: Array[Texture2D] = []

## Startup-baked dirt divot albedo textures.
var _dirt_albedos: Array[Texture2D] = []

## Startup-baked dirt normal maps matching [member _dirt_albedos] indices.
var _dirt_normals: Array[Texture2D] = []

## Startup-baked glass star-fracture albedo textures.
var _glass_albedos: Array[Texture2D] = []

## Startup-baked glass normal maps matching [member _glass_albedos] indices.
var _glass_normals: Array[Texture2D] = []

## Shared matte ORM texture giving non-metal holes a rough, non-metallic finish.
var _orm: Texture2D = null

## Next ring buffer slot index in [member _pool].
var _idx: int = 0

## Dedicated child container holding pooled [ImpactVfxBurst] nodes after the 64 decals.
var _vfx_container: Node3D = null

## Ring buffer of pre-instantiated [ImpactVfxBurst] nodes inside [member _vfx_container].
var _vfx_pool: Array[ImpactVfxBurst] = []

## Next ring buffer slot index in [member _vfx_pool].
var _vfx_idx: int = 0

## Process frame counter of the last triggered [ImpactVfxBurst] for per-frame throttling.
var _last_vfx_frame: int = -1

## Number of [ImpactVfxBurst] triggers emitted during [member _last_vfx_frame].
var _frame_burst_count: int = 0


## Loads pre-baked surface textures, pre-allocates decal and VFX pools, and connects signals.
func _ready() -> void:
	print("ImpactManager: Pre-warming ", POOL_SIZE, " decals and ", VFX_POOL_SIZE, " VFX bursts.")
	set_process(false)
	set_physics_process(false)

	_load_prebaked_textures()
	_build_pool()

	assert(_pool.size() == POOL_SIZE, "ImpactManager: Pool size mismatch.")
	assert(_albedos.size() == VARIANT_COUNT, "ImpactManager: Albedo variant count mismatch.")
	assert(_normals.size() == VARIANT_COUNT, "ImpactManager: Normal variant count mismatch.")
	assert(_wood_albedos.size() == VARIANT_COUNT, "ImpactManager: Wood albedo mismatch.")
	assert(_metal_albedos.size() == VARIANT_COUNT, "ImpactManager: Metal albedo mismatch.")
	assert(_metal_orms.size() == VARIANT_COUNT, "ImpactManager: Metal ORM mismatch.")
	assert(_vfx_pool.size() == VFX_POOL_SIZE, "ImpactManager: VFX pool size mismatch.")

	Events.bullet_impact_requested.connect(_on_bullet_impact_requested)
	get_tree().scene_changed.connect(_on_scene_changed)


## Disconnects global [Events] and [SceneTree] signals when exiting the tree.
func _exit_tree() -> void:
	if Events.bullet_impact_requested.is_connected(_on_bullet_impact_requested):
		Events.bullet_impact_requested.disconnect(_on_bullet_impact_requested)
	var tree: SceneTree = get_tree()
	if is_instance_valid(tree) and tree.scene_changed.is_connected(_on_scene_changed):
		tree.scene_changed.disconnect(_on_scene_changed)


## Classifies [param collider], triggers throttled VFX burst, and places decals on static env.
func _on_bullet_impact_requested(hit_pos: Vector3, hit_normal: Vector3, collider: Object) -> void:
	if not _is_vfx_collider(collider):
		return

	var surface: SurfaceClassifier.SurfaceType = SurfaceClassifier.classify(collider)
	var current_frame: int = Engine.get_process_frames()
	if current_frame != _last_vfx_frame:
		_last_vfx_frame = current_frame
		_frame_burst_count = 0

	if _frame_burst_count < MAX_VFX_BURSTS_PER_FRAME:
		_trigger_vfx_burst(hit_pos, hit_normal, surface)
		_frame_burst_count += 1

	if _is_static_environment(collider):
		_place(hit_pos, hit_normal, surface)


## Hides every pooled decal and resets every pooled [ImpactVfxBurst] on scene change.
func _on_scene_changed() -> void:
	print("ImpactManager: Scene changed, clearing bullet holes and impact bursts.")
	for decal: Decal in _pool:
		decal.visible = false
	_idx = 0
	for burst: ImpactVfxBurst in _vfx_pool:
		burst.reset()
	_vfx_idx = 0
	_last_vfx_frame = -1
	_frame_burst_count = 0


## Returns true when [param collider] sits on environment or interactive physics layers.
func _is_vfx_collider(collider: Object) -> bool:
	if not is_instance_valid(collider):
		return false
	var layer: int = 0
	if collider is CollisionObject3D:
		layer = (collider as CollisionObject3D).collision_layer
	elif collider is CSGShape3D:
		layer = (collider as CSGShape3D).collision_layer
	return (layer & VFX_COLLISION_MASK) != 0


## Returns true when [param collider] sits on environment layer and cannot move.
func _is_static_environment(collider: Object) -> bool:
	if not is_instance_valid(collider):
		return false
	# AnimatableBody3D extends StaticBody3D, so reject movers before reading layers.
	if collider is RigidBody3D or collider is CharacterBody3D or collider is AnimatableBody3D:
		return false

	var layer: int = 0
	if collider is CollisionObject3D:
		layer = (collider as CollisionObject3D).collision_layer
	elif collider is CSGShape3D:
		layer = (collider as CSGShape3D).collision_layer
	return (layer & CollisionLayers.MASK_ENVIRONMENT) != 0


## Triggers the next pooled [ImpactVfxBurst] at [param hit_pos] along [param hit_normal].
func _trigger_vfx_burst(
	hit_pos: Vector3, hit_normal: Vector3, surface: SurfaceClassifier.SurfaceType
) -> void:
	var burst: ImpactVfxBurst = _vfx_pool[_vfx_idx]
	_vfx_idx = (_vfx_idx + 1) % VFX_POOL_SIZE
	burst.play(hit_pos, hit_normal, surface)


## Aligns the next pooled [Decal] to [param surface_normal] with [param surface] textures.
func _place(
	surface_pos: Vector3,
	surface_normal: Vector3,
	surface: SurfaceClassifier.SurfaceType = SurfaceClassifier.SurfaceType.CONCRETE
) -> void:
	var decal: Decal = _pool[_idx]
	var variant: int = randi() % VARIANT_COUNT
	_idx = (_idx + 1) % POOL_SIZE

	var normal: Vector3 = (
		surface_normal.normalized() if not surface_normal.is_zero_approx() else Vector3.UP
	)

	# Godot 4 Decals project along -Y; align local +Y with surface normal.
	var ref_vec: Vector3 = Vector3.UP if absf(normal.dot(Vector3.UP)) < 0.98 else Vector3.RIGHT
	var tangent: Vector3 = ref_vec.cross(normal).normalized()
	var bitangent: Vector3 = normal.cross(tangent).normalized()
	var aligned_basis: Basis = Basis(tangent, normal, bitangent).rotated(normal, randf() * TAU)

	var diameter: float = randf_range(HOLE_SIZE_MIN, HOLE_SIZE_MAX)
	decal.size = Vector3(diameter, PROJECTION_DEPTH, diameter)
	decal.global_transform = Transform3D(aligned_basis, surface_pos)
	_apply_decal_textures(decal, surface, variant)
	decal.visible = true


## Assigns surface-matched albedo, normal, and ORM textures for [param variant] onto [param decal].
func _apply_decal_textures(
	decal: Decal, surface: SurfaceClassifier.SurfaceType, variant: int
) -> void:
	match surface:
		SurfaceClassifier.SurfaceType.WOOD:
			decal.texture_albedo = _wood_albedos[variant]
			decal.texture_normal = _wood_normals[variant]
			decal.texture_orm = _orm
		SurfaceClassifier.SurfaceType.METAL:
			decal.texture_albedo = _metal_albedos[variant]
			decal.texture_normal = _metal_normals[variant]
			decal.texture_orm = _metal_orms[variant]
		SurfaceClassifier.SurfaceType.DIRT:
			decal.texture_albedo = _dirt_albedos[variant]
			decal.texture_normal = _dirt_normals[variant]
			decal.texture_orm = _orm
		SurfaceClassifier.SurfaceType.GLASS:
			decal.texture_albedo = _glass_albedos[variant]
			decal.texture_normal = _glass_normals[variant]
			decal.texture_orm = _orm
		_:
			decal.texture_albedo = _albedos[variant]
			decal.texture_normal = _normals[variant]
			decal.texture_orm = _orm


## Instantiates all 64 [Decal] nodes first as direct children, then [member _vfx_container].
func _build_pool() -> void:
	for i: int in range(POOL_SIZE):
		var decal: Decal = Decal.new()
		decal.texture_albedo = _albedos[i % VARIANT_COUNT]
		decal.texture_normal = _normals[i % VARIANT_COUNT]
		decal.texture_orm = _orm
		decal.cull_mask = CollisionLayers.RENDER_MASK_ENVIRONMENT
		decal.normal_fade = NORMAL_FADE
		decal.upper_fade = 0.0
		decal.lower_fade = 0.0
		decal.distance_fade_enabled = true
		decal.distance_fade_begin = FADE_BEGIN
		decal.distance_fade_length = FADE_LENGTH
		decal.visible = false
		add_child(decal)
		_pool.append(decal)

	_vfx_container = Node3D.new()
	_vfx_container.name = "ImpactVfxContainer"
	add_child(_vfx_container)

	for j: int in range(VFX_POOL_SIZE):
		var burst: ImpactVfxBurst = ImpactVfxBurst.new()
		burst.name = "ImpactVfxBurst_%d" % j
		_vfx_container.add_child(burst)
		_vfx_pool.append(burst)


## Populates surface texture arrays from pre-imported static PNG assets.
func _load_prebaked_textures() -> void:
	_orm = MATTE_ORM_TEXTURE
	_albedos.assign(CONCRETE_ALBEDOS)
	_normals.assign(CONCRETE_NORMALS)
	_wood_albedos.assign(WOOD_ALBEDOS)
	_wood_normals.assign(WOOD_NORMALS)
	_metal_albedos.assign(METAL_ALBEDOS)
	_metal_normals.assign(METAL_NORMALS)
	_metal_orms.assign(METAL_ORMS)
	_dirt_albedos.assign(DIRT_ALBEDOS)
	_dirt_normals.assign(DIRT_NORMALS)
	_glass_albedos.assign(GLASS_ALBEDOS)
	_glass_normals.assign(GLASS_NORMALS)
