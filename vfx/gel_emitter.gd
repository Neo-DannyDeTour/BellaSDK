@tool
## Gel emitter node managing dynamic particle pooling, shader textures, and splats.
class_name GelEmitter
extends Node3D

## Maximum number of simultaneous particles supported in the object pool.
const MAX_PARTICLES: int = 24

## Width in texels of the 1D GPU particle data texture.
const DATA_TEXTURE_WIDTH: int = 64

## Squared camera distance threshold (35m) beyond which simulation sleeps.
const MAX_ACTIVE_DIST_SQ: float = 1225.0

## Coarse interval in seconds for camera distance polling while on screen.
const DIST_CHECK_INTERVAL: float = 0.25

@export_group("Shader & Particle Parameters")

## Albedo tint color passed to [Particle] shader materials.
@export var p_color: Color = Color(0.0, 0.5, 1.0, 1.0):
	set(value):
		p_color = value
		if is_inside_tree():
			_update_all_particles()

## Opacity multiplier applied to active [Particle] nodes.
@export_range(0.0, 1.0) var p_opacity: float = 1.0:
	set(value):
		p_opacity = value
		if is_inside_tree():
			_update_all_particles()

## Base collision and render radius for spawned gel particles.
@export var p_size: float = 0.2:
	set(value):
		p_size = value
		if is_inside_tree():
			_update_all_particles()

## Downward linear velocity applied to falling particles.
@export var p_fall_speed: float = 5.0:
	set(value):
		p_fall_speed = value
		if is_inside_tree():
			_update_all_particles()

## Surface roughness applied to the gel particle shader material.
@export_range(0.0, 1.0) var p_roughness: float = 0.1:
	set(value):
		p_roughness = value
		if is_inside_tree():
			_update_all_particles()

## Metallic reflection parameter applied to the gel particle shader material.
@export_range(0.0, 1.0) var p_metallic: float = 0.6:
	set(value):
		p_metallic = value
		if is_inside_tree():
			_update_all_particles()

## Smooth minimum blend factor k for particle metaball merging.
@export var p_blend_k: float = 0.3:
	set(value):
		p_blend_k = value
		if is_inside_tree():
			_update_all_particles()

## Preloaded scene template used to instantiate pooled [Particle] nodes.
var subscene_instance: PackedScene = preload("res://vfx/particle.tscn")

## Fixed-size collection of pooled [Particle] instances.
var particle_pool: Array[Particle] = []

## Optional target [Node3D] decal receiving splat texture and count data.
var first_decal: Node3D = null

## Raw image buffer storing active particle position and radius vectors.
var data_texture: Image = Image.create(DATA_TEXTURE_WIDTH, 1, false, Image.FORMAT_RGBAF)

## Hardware texture resource displaying [member data_texture].
var tc: ImageTexture

## Packed float buffer containing serialized particle transforms.
var particle_data: PackedFloat32Array = PackedFloat32Array()

## Raw image buffer storing decal hit positions and emission timestamps.
var splat_pos: Image = Image.create(1024, 1, false, Image.FORMAT_RGBAF)

## Hardware texture resource displaying [member splat_pos].
var splat_tex: ImageTexture

## Total number of registered decal splats written to the texture.
var splat_count: int = 0

## Running elapsed scene time passed to shader uniforms.
var time: float = 0.0

## Delta accumulation tracker metering spawn intervals.
var spawn_accumulator: float = 0.0

## Target randomized duration before triggering the next particle spawn.
var current_spawn_wait: float = 0.0

## Particle emitter node triggered when a gel splat impacts surfaces.
var emitter: GPUParticles3D

## Tracks whether [member splat_pos] has pending changes to upload.
var _splat_dirty: bool = false

## Visibility notifier gating simulation and GPU texture uploads.
var _vis_notifier: VisibleOnScreenNotifier3D = null

## Coarse timer checking camera distance while emitter is on screen.
var _dist_timer: Timer = null

## Tracks whether the emitter volume is currently inside the camera frustum.
var _is_on_screen: bool = false

## Tracks whether emitter simulation and pooled particles are actively ticking.
var _is_sim_active: bool = false


## Cleans up editor duplicates, initializes GPU textures, and defers pool setup.
func _ready() -> void:
	print("GelEmitter: Initializing _ready() lifecycle.")
	if Engine.is_editor_hint():
		for child: Node in get_children():
			if child is Particle:
				child.queue_free()

	tc = ImageTexture.create_from_image(data_texture)
	splat_tex = ImageTexture.create_from_image(splat_pos)

	particle_data.resize(DATA_TEXTURE_WIDTH * 4)

	var emitter_node: Node = get_node_or_null("%splat_emitter")
	emitter = emitter_node if emitter_node is GPUParticles3D else null

	call_deferred(&"_initialize_pool")
	current_spawn_wait = randf_range(0.0, 0.1)

	if not Engine.is_editor_hint():
		set_process(false)
		_setup_visibility_gating()


## Instantiates, configures, and pools instances safely.
func _initialize_pool() -> void:
	print("GelEmitter: Initializing particle pool.")
	particle_pool.clear()
	for i: int in range(MAX_PARTICLES):
		var raw_instance: Node = subscene_instance.instantiate()
		var p: Particle = raw_instance if raw_instance is Particle else null
		if p == null:
			if raw_instance != null:
				raw_instance.free()
			continue

		p.visible = false
		p.is_active = false
		add_child(p)
		particle_pool.append(p)
		_apply_params_to_particle(p)


## Propagates exported parameter updates across all valid pooled instances.
func _update_all_particles() -> void:
	for p: Particle in particle_pool:
		if is_instance_valid(p):
			_apply_params_to_particle(p)


## Configures material and movement parameters on an individual [Particle].
func _apply_params_to_particle(particle: Particle) -> void:
	particle.initial_radius = p_size
	particle.fall_speed = p_fall_speed

	if not particle.is_melting:
		particle.current_radius = p_size

	particle.update_shader_params(p_color, p_opacity, p_roughness, p_metallic, p_blend_k)


## Advances simulation timers, spawns particles, and syncs GPU data textures.
func _process(delta: float) -> void:
	if Engine.is_editor_hint() and particle_pool.is_empty():
		_recover_pool_state()

	time += delta

	spawn_accumulator += delta
	if spawn_accumulator >= current_spawn_wait:
		spawn_accumulator = 0.0
		current_spawn_wait = randf_range(0.0, 0.05)
		_spawn_particle_from_pool()

	update_data_texture()


## Rebuilds [member particle_pool] from child nodes following an editor reload.
func _recover_pool_state() -> void:
	print("GelEmitter: Recovering pool state from editor children.")
	for child: Node in get_children():
		if child is Particle:
			var p_child: Particle = child
			particle_pool.append(p_child)


## Activates and positions the next available inactive particle in the pool.
func _spawn_particle_from_pool() -> void:
	for p: Particle in particle_pool:
		if not p.is_active:
			p.global_position = (
				global_position + Vector3(randf_range(-0.2, 0.2), 0.0, randf_range(-0.2, 0.2))
			)
			p.reset_particle()
			break


## Positions and triggers the splat [GPUParticles3D] system at target pos.
func spawn_splat(pos: Vector3) -> void:
	print("GelEmitter: spawn_splat() called at: ", pos)
	if first_decal != null and emitter != null:
		emitter.position = pos
		emitter.emitting = true


## Writes a new decal hit position to the splat position texture.
func spawn_decal(pos: Vector3) -> void:
	print("GelEmitter: spawn_decal() called at: ", pos)
	if splat_count >= 1024:
		return
	var dec_color: Color = Color(pos.x, pos.y, pos.z, time)
	splat_pos.set_pixel(splat_count, 0, dec_color)
	splat_count += 1
	_splat_dirty = true


## Serializes active particle positions to texture and updates decals.
func update_data_texture() -> void:
	if particle_pool.is_empty():
		return

	var active_count: int = 0
	particle_data.fill(0.0)

	for p: Particle in particle_pool:
		if not p.is_active:
			continue

		var pos: Vector3 = p.global_position
		var idx: int = active_count * 4

		particle_data[idx] = pos.x
		particle_data[idx + 1] = pos.y
		particle_data[idx + 2] = pos.z
		particle_data[idx + 3] = p.current_radius

		active_count += 1

	if active_count > 0:
		var byte_data: PackedByteArray = particle_data.to_byte_array()
		data_texture.set_data(DATA_TEXTURE_WIDTH, 1, false, Image.FORMAT_RGBAF, byte_data)
		tc.update(data_texture)

	if first_decal != null and _splat_dirty:
		_splat_dirty = false
		splat_tex.update(splat_pos)
		if first_decal.has_method(&"set_n_decals"):
			first_decal.call(&"set_n_decals", splat_count)
		if first_decal.has_method(&"set_pos_tex"):
			first_decal.call(&"set_pos_tex", splat_tex)

	if not particle_pool.is_empty():
		var ref_particle: Particle = particle_pool[0]
		if is_instance_valid(ref_particle):
			ref_particle.update_n_particles(active_count)
			ref_particle.set_particle_image(tc)


## Configures [VisibleOnScreenNotifier3D] and coarse distance timer for runtime gating.
func _setup_visibility_gating() -> void:
	var existing: Node = NodeQuery.find_first_child_of_type(self, VisibleOnScreenNotifier3D)
	if existing is VisibleOnScreenNotifier3D:
		_vis_notifier = existing as VisibleOnScreenNotifier3D
	else:
		_vis_notifier = VisibleOnScreenNotifier3D.new()
		_vis_notifier.name = "GelVisibilityNotifier"
		_vis_notifier.aabb = AABB(Vector3(-3.0, -6.0, -3.0), Vector3(6.0, 8.0, 6.0))
		add_child(_vis_notifier)

	Utilities.safe_connect(_vis_notifier.screen_entered, _on_screen_entered)
	Utilities.safe_connect(_vis_notifier.screen_exited, _on_screen_exited)

	_dist_timer = Timer.new()
	_dist_timer.wait_time = DIST_CHECK_INTERVAL
	_dist_timer.one_shot = false
	_dist_timer.autostart = false
	add_child(_dist_timer)
	Utilities.safe_connect(_dist_timer.timeout, _evaluate_active_state)

	_is_on_screen = _vis_notifier.is_on_screen()
	if _is_on_screen:
		_dist_timer.start()
		_evaluate_active_state()


## Wakes distance polling when emitter enters the camera frustum.
func _on_screen_entered() -> void:
	_is_on_screen = true
	if is_instance_valid(_dist_timer) and _dist_timer.is_stopped():
		_dist_timer.start()
	_evaluate_active_state()


## Sleeps emitter simulation and pooled particles when leaving the camera frustum.
func _on_screen_exited() -> void:
	_is_on_screen = false
	if is_instance_valid(_dist_timer):
		_dist_timer.stop()
	_set_sim_active(false)


## Evaluates camera distance to gate [method _process] and GPU texture uploads.
func _evaluate_active_state() -> void:
	if not _is_on_screen or not is_inside_tree():
		_set_sim_active(false)
		return
	var vp: Viewport = get_viewport()
	var cam: Camera3D = vp.get_camera_3d() if is_instance_valid(vp) else null
	if not is_instance_valid(cam):
		_set_sim_active(false)
		return
	var within_range: bool = (
		global_position.distance_squared_to(cam.global_position) <= MAX_ACTIVE_DIST_SQ
	)
	_set_sim_active(within_range)


## Toggles emitter processing and pauses or resumes active pooled particles.
func _set_sim_active(active: bool) -> void:
	if _is_sim_active == active:
		return
	_is_sim_active = active
	set_process(active)
	for p: Particle in particle_pool:
		if is_instance_valid(p):
			p.set_simulation_paused(not active)
