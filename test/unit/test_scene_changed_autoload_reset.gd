## Unit tests verifying LoadingScreen scene_changed emission, pending-scene cleanup,
## and autoload scene-reset hooks with clean _exit_tree() disconnection.
class_name TestSceneChangedAutoloadReset
extends GutTest

@warning_ignore("inferred_declaration")
const BLOOD_MANAGER_SCRIPT := preload("res://vfx/blood_manager.gd")
@warning_ignore("inferred_declaration")
const SHOCKWAVE_MANAGER_SCRIPT := preload("res://vfx/ShockwaveManager3D.gd")
@warning_ignore("inferred_declaration")
const SMOKE_MANAGER_SCRIPT := preload("res://environment/DynamicFog/smoke_manager.gd")
@warning_ignore("inferred_declaration")
const KEYCARD_SYSTEM_SCRIPT := preload("res://core/KeycardSystem.gd")
@warning_ignore("inferred_declaration")
const AUDIO_POOL_SCRIPT := preload("res://core/audio/audio_pool.gd")
@warning_ignore("inferred_declaration")
const AUDIO_MANAGER_SCRIPT := preload("res://core/audio/audio_manager.gd")
@warning_ignore("inferred_declaration") const GLOBAL_SCRIPT := preload("res://core/global.gd")


## Subclass isolating LoadingScreen transitions from threaded disk loads and GUT runner eviction.
class MockLoadingScreen:
	extends LoadingScreen

	var mock_packed_scene: PackedScene = null
	var evict_targets: Array[Node] = []

	func _ready() -> void:
		process_mode = Node.PROCESS_MODE_ALWAYS
		set_process(false)

	func _retrieve_loaded_scene() -> PackedScene:
		return mock_packed_scene

	func _collect_scenes_to_evict(_root: Window) -> Array[Node]:
		return evict_targets

	func _reapply_active_video_settings() -> void:
		pass


var _scene_changed_count: int = 0
var _scene_at_emit: Node = null
var _parent_at_emit: Node = null


func before_each() -> void:
	LoadingScreen.is_transition_active = false
	_scene_changed_count = 0
	_scene_at_emit = null
	_parent_at_emit = null


func after_each() -> void:
	LoadingScreen.is_transition_active = false
	var tree: SceneTree = get_tree()
	if is_instance_valid(tree) and tree.scene_changed.is_connected(_record_scene_changed):
		tree.scene_changed.disconnect(_record_scene_changed)
	SystemLocator.clear_cache()


func _record_scene_changed() -> void:
	_scene_changed_count += 1
	var tree: SceneTree = get_tree()
	if is_instance_valid(tree):
		_scene_at_emit = tree.current_scene
		if is_instance_valid(_scene_at_emit):
			_parent_at_emit = _scene_at_emit.get_parent()


## Verifies LoadingScreen emits SceneTree.scene_changed once after mounting and resets autoloads.
func test_loading_screen_emits_scene_changed_and_clears_subscribers() -> void:
	var tree: SceneTree = get_tree()
	var prev_current_scene: Node = tree.current_scene
	tree.scene_changed.connect(_record_scene_changed)

	# Seed state in existing subscribers (ImpactManager, DebrisBudget) and updated autoloads.
	var wall: StaticBody3D = StaticBody3D.new()
	wall.collision_layer = CollisionLayers.MASK_ENVIRONMENT
	add_child_autofree(wall)
	ImpactManager.call(&"_on_bullet_impact_requested", Vector3(1.0, 2.0, 3.0), Vector3.UP, wall)
	assert_gt(
		int(ImpactManager.get(&"_idx")), 0, "ImpactManager should record a decal before swap."
	)

	var debris: RigidBody3D = RigidBody3D.new()
	add_child_autofree(debris)
	DebrisBudget.register_debris(debris)
	assert_eq(DebrisBudget.get_active_count(), 1, "DebrisBudget should track active debris.")

	KeycardSystem.add_card(&"test_restart_card")
	assert_true(KeycardSystem.has_card(&"test_restart_card"), "Keycard should be present.")

	Global.cache_value(&"transient_restart_key", "stale")
	assert_eq(Global.get_cached_value(&"transient_restart_key"), "stale")

	var old_sentinel: Node = Node.new()
	old_sentinel.name = "OldLevelSentinel"
	tree.root.add_child(old_sentinel)

	var loader: MockLoadingScreen = _build_testable_loading_screen(_make_mock_scene("NewLevel"))
	loader.evict_targets = [old_sentinel]
	loader.progress_bar.value = 100.0
	tree.root.add_child(loader)

	await loader._finalize_scene_transition()

	assert_eq(_scene_changed_count, 1, "LoadingScreen must emit scene_changed exactly once.")
	assert_not_null(_scene_at_emit, "current_scene must be assigned before scene_changed emits.")
	assert_eq(_scene_at_emit.name, &"NewLevel", "current_scene must be the newly mounted scene.")
	assert_eq(_parent_at_emit, tree.root, "new_scene must be parented to root before signal emits.")

	assert_eq(int(ImpactManager.get(&"_idx")), 0, "ImpactManager must reset on LoadingScreen swap.")
	assert_eq(DebrisBudget.get_active_count(), 0, "DebrisBudget must clear on LoadingScreen swap.")
	assert_false(
		KeycardSystem.has_card(&"test_restart_card"),
		"KeycardSystem must clear on LoadingScreen swap."
	)
	assert_true(Global.cached_data.is_empty(), "Global.cached_data must clear on swap.")

	var mounted_scene: Node = _scene_at_emit
	tree.current_scene = prev_current_scene
	if is_instance_valid(mounted_scene):
		mounted_scene.queue_free()
	if is_instance_valid(loader):
		loader.queue_free()
	await tree.process_frame


## Verifies freeing LoadingScreen during an await frees _pending_scene with zero orphan leaks.
func test_loading_screen_early_free_during_await_leaves_zero_orphans() -> void:
	var tree: SceneTree = get_tree()
	await tree.process_frame
	var orphans_before: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))

	var loader: MockLoadingScreen = _build_testable_loading_screen(_make_mock_scene("AbortedLevel"))
	tree.root.add_child(loader)

	# Start transition coroutine; it instantiates _pending_scene then suspends at first await.
	loader._finalize_scene_transition()
	var pending_scene: Node = loader.get(&"_pending_scene") as Node
	assert_true(is_instance_valid(pending_scene), "Pending scene must be tracked before parenting.")
	assert_false(pending_scene.is_inside_tree(), "Pending scene must not be parented yet.")

	# Free LoadingScreen synchronously while suspended at await.
	loader.free()
	assert_false(
		is_instance_valid(pending_scene),
		"Pending scene must be freed immediately when LoadingScreen exits tree early."
	)

	await tree.process_frame
	await tree.process_frame
	var orphans_after: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	assert_eq(
		orphans_after,
		orphans_before,
		"Early exit during LoadingScreen await must leave zero orphan nodes."
	)


## Verifies BloodManager resets decals, tweens, particle pools, indices, and disconnects cleanly.
func test_blood_manager_resets_on_scene_changed_and_disconnects() -> void:
	var bm: BLOOD_MANAGER_SCRIPT = BLOOD_MANAGER_SCRIPT.new()
	add_child(bm)

	var decal_pool: Array = bm.get(&"_decal_pool")
	var hit_pool: Array = bm.get(&"_hit_pool")
	var death_pool: Array = bm.get(&"_death_pool")
	var death_spray: Array = bm.get(&"_death_spray_emitters")
	var death_mist: Array = bm.get(&"_death_mist_emitters")

	assert_eq(decal_pool.size(), 40, "BloodManager should pre-allocate 40 decals.")
	assert_eq(hit_pool.size(), 32, "BloodManager should pre-allocate 32 hit sprays.")
	assert_eq(death_pool.size(), 10, "BloodManager should pre-allocate 10 death bursts.")

	bm.call(&"_place_decal", Vector3.ZERO, Vector3.UP, 1.0)
	bm.call(&"_trigger_hit_spray", Vector3.ZERO, Vector3.FORWARD)
	bm.call(&"_trigger_death_burst", Vector3.ZERO, Vector3.FORWARD)

	var first_decal: Decal = decal_pool[0] as Decal
	var tweens: Array = bm.get(&"_decal_tweens")
	var first_tween: Tween = tweens[0] as Tween
	assert_true(first_decal.visible, "Placed decal should be visible before scene change.")
	assert_true(is_instance_valid(first_tween), "Fade tween should be active before scene change.")
	assert_eq(int(bm.get(&"_decal_idx")), 1)
	assert_eq(int(bm.get(&"_hit_idx")), 1)
	assert_eq(int(bm.get(&"_death_idx")), 1)

	get_tree().scene_changed.emit()

	assert_false(first_tween.is_valid(), "Active fade tween must be killed on scene change.")
	for decal_item: Variant in decal_pool:
		var decal: Decal = decal_item as Decal
		assert_false(decal.visible, "All blood decals must be hidden on scene change.")
	for hit_item: Variant in hit_pool:
		var emitter: GPUParticles3D = hit_item as GPUParticles3D
		assert_false(emitter.emitting, "All blood hit sprays must stop on scene change.")
	for spray_item: Variant in death_spray:
		var emitter: GPUParticles3D = spray_item as GPUParticles3D
		assert_false(emitter.emitting, "All death spray emitters must stop on scene change.")
	for mist_item: Variant in death_mist:
		var emitter: GPUParticles3D = mist_item as GPUParticles3D
		assert_false(emitter.emitting, "All death mist emitters must stop on scene change.")

	assert_eq(int(bm.get(&"_decal_idx")), 0, "Decal ring index must reset to 0.")
	assert_eq(int(bm.get(&"_hit_idx")), 0, "Hit spray ring index must reset to 0.")
	assert_eq(int(bm.get(&"_death_idx")), 0, "Death burst ring index must reset to 0.")
	assert_eq(decal_pool.size(), 40, "Decal pool must remain pre-allocated.")
	assert_eq(hit_pool.size(), 32, "Hit pool must remain pre-allocated.")
	assert_eq(death_pool.size(), 10, "Death pool must remain pre-allocated.")

	var cb: Callable = bm._on_scene_changed
	assert_true(get_tree().scene_changed.is_connected(cb))
	bm.free()
	assert_false(
		get_tree().scene_changed.is_connected(cb),
		"BloodManager must disconnect from scene_changed in _exit_tree()."
	)


## Verifies ShockwaveManager stops all 6 pooled particles, resets _pool_index, and disconnects.
func test_shockwave_manager_resets_on_scene_changed_and_disconnects() -> void:
	var sw: SHOCKWAVE_MANAGER_SCRIPT = SHOCKWAVE_MANAGER_SCRIPT.new()
	sw.set(&"shockwave_scene", _make_mock_particle_scene())
	add_child(sw)

	var pool: Array = sw.get(&"_particles_pool")
	assert_eq(pool.size(), 6, "ShockwaveManager should pre-allocate 6 particle nodes.")

	sw.call(&"trigger_shockwave", Vector3(1.0, 2.0, 3.0), 4.0, 2.0)
	assert_eq(int(sw.get(&"_pool_index")), 1, "Pool index should advance after trigger.")
	var first_effect: GPUParticles3D = pool[0] as GPUParticles3D
	assert_true(first_effect.emitting, "Triggered shockwave should be emitting.")

	get_tree().scene_changed.emit()

	for item: Variant in pool:
		var effect: GPUParticles3D = item as GPUParticles3D
		assert_false(effect.emitting, "All pooled shockwaves must stop emitting on scene change.")
	assert_eq(int(sw.get(&"_pool_index")), 0, "Pool index must reset to 0 on scene change.")
	assert_eq(pool.size(), 6, "Shockwave pool must remain pre-allocated.")

	var cb: Callable = sw._on_scene_changed
	assert_true(get_tree().scene_changed.is_connected(cb))
	sw.free()
	assert_false(
		get_tree().scene_changed.is_connected(cb),
		"ShockwaveManager must disconnect from scene_changed in _exit_tree()."
	)


## Verifies SmokeManager clears zones and grenade clouds on scene_changed and disconnects.
func test_smoke_manager_resets_on_scene_changed_and_disconnects() -> void:
	var sm: SMOKE_MANAGER_SCRIPT = SMOKE_MANAGER_SCRIPT.new()
	add_child(sm)

	var zone: FogVolume = FogVolume.new()
	add_child_autofree(zone)
	var cloud: FogVolume = FogVolume.new()
	add_child_autofree(cloud)

	sm.call(&"register_zone", zone)
	sm.call(&"register_cloud", cloud)

	var zones: Array = sm.get(&"_zones")
	var clouds: Array = sm.get(&"_grenade_clouds")
	assert_eq(zones.size(), 1)
	assert_eq(clouds.size(), 1)

	get_tree().scene_changed.emit()

	assert_true(zones.is_empty(), "SmokeManager must clear registered fog zones on scene change.")
	assert_true(clouds.is_empty(), "SmokeManager must clear grenade clouds on scene change.")
	assert_true(cloud.is_queued_for_deletion(), "Grenade cloud must be queued for deletion.")

	var cb: Callable = sm.clear_all
	assert_true(get_tree().scene_changed.is_connected(cb))
	sm.free()
	assert_false(
		get_tree().scene_changed.is_connected(cb),
		"SmokeManager must disconnect from scene_changed in _exit_tree()."
	)


## Verifies KeycardSystem clears inventory on scene_changed and disconnects in _exit_tree().
func test_keycard_system_clears_inventory_on_scene_changed_and_disconnects() -> void:
	var ks: KEYCARD_SYSTEM_SCRIPT = KEYCARD_SYSTEM_SCRIPT.new()
	add_child(ks)

	ks.call(&"add_card", &"alpha_card")
	ks.call(&"add_card", &"beta_card")
	assert_true(bool(ks.call(&"has_card", &"alpha_card")))
	assert_true(bool(ks.call(&"has_card", &"beta_card")))

	get_tree().scene_changed.emit()

	assert_false(
		bool(ks.call(&"has_card", &"alpha_card")), "alpha_card must clear on scene change."
	)
	assert_false(bool(ks.call(&"has_card", &"beta_card")), "beta_card must clear on scene change.")

	ks.call(&"add_card", &"gamma_card")
	ks.call(&"clear_inventory")
	assert_false(bool(ks.call(&"has_card", &"gamma_card")), "clear_inventory() must clear cards.")

	var cb: Callable = ks._on_scene_changed
	assert_true(get_tree().scene_changed.is_connected(cb))
	ks.free()
	assert_false(
		get_tree().scene_changed.is_connected(cb),
		"KeycardSystem must disconnect from scene_changed in _exit_tree()."
	)


## Verifies AudioPool stops all 16 2D / 32 3D players and AudioManager clears active SFX counts.
func test_audio_pool_and_audio_manager_reset_on_scene_changed_and_disconnect() -> void:
	var pool_node: AUDIO_POOL_SCRIPT = AUDIO_POOL_SCRIPT.new()
	var mgr_node: AUDIO_MANAGER_SCRIPT = AUDIO_MANAGER_SCRIPT.new()
	add_child(pool_node)
	add_child(mgr_node)

	var stream: AudioStreamWAV = AudioStreamWAV.new()
	stream.take_over_path("res://core/audio/test_scene_reset_mock.wav")

	var p2d: AudioStreamPlayer = pool_node.call(&"play_sfx_2d", stream, &"SFX") as AudioStreamPlayer
	var p3d: AudioStreamPlayer3D = (
		pool_node.call(&"play_sfx_3d", stream, Vector3.ZERO, &"SFX") as AudioStreamPlayer3D
	)
	assert_not_null(p2d)
	assert_not_null(p3d)
	assert_eq(int(pool_node.get(&"_index_2d")), 1)
	assert_eq(int(pool_node.get(&"_index_3d")), 1)

	mgr_node.call(&"play_sfx_2d_throttled", stream, &"SFX", Vector2(1.0, 1.0), 4)
	var counts: Dictionary = mgr_node.get(&"_active_sfx_counts")
	assert_false(counts.is_empty(), "AudioManager should track active SFX count before reset.")

	get_tree().scene_changed.emit()

	var pool_2d: Array = pool_node.get(&"_pool_2d")
	var pool_3d: Array = pool_node.get(&"_pool_3d")
	assert_eq(pool_2d.size(), 16, "AudioPool 2D pool must remain pre-allocated.")
	assert_eq(pool_3d.size(), 32, "AudioPool 3D pool must remain pre-allocated.")
	for item_2d: Variant in pool_2d:
		var player_2d: AudioStreamPlayer = item_2d as AudioStreamPlayer
		assert_false(player_2d.playing, "All 2D pooled players must stop on scene change.")
	for item_3d: Variant in pool_3d:
		var player_3d: AudioStreamPlayer3D = item_3d as AudioStreamPlayer3D
		assert_false(player_3d.playing, "All 3D pooled players must stop on scene change.")
	assert_eq(int(pool_node.get(&"_index_2d")), 0, "AudioPool 2D index must reset to 0.")
	assert_eq(int(pool_node.get(&"_index_3d")), 0, "AudioPool 3D index must reset to 0.")

	counts = mgr_node.get(&"_active_sfx_counts")
	assert_true(counts.is_empty(), "AudioManager._active_sfx_counts must clear on scene change.")
	var active_players: Dictionary = mgr_node.get(&"_active_players")
	var active_callbacks: Dictionary = mgr_node.get(&"_active_player_callbacks")
	assert_true(
		active_players.is_empty(), "AudioManager._active_players must clear on scene change."
	)
	assert_true(
		active_callbacks.is_empty(),
		"AudioManager._active_player_callbacks must clear on scene change."
	)

	var pool_cb: Callable = pool_node._on_scene_changed
	var mgr_cb: Callable = mgr_node._on_scene_changed
	assert_true(get_tree().scene_changed.is_connected(pool_cb))
	assert_true(get_tree().scene_changed.is_connected(mgr_cb))
	pool_node.free()
	mgr_node.free()
	assert_false(
		get_tree().scene_changed.is_connected(pool_cb),
		"AudioPool must disconnect from scene_changed in _exit_tree()."
	)
	assert_false(
		get_tree().scene_changed.is_connected(mgr_cb),
		"AudioManager must disconnect from scene_changed in _exit_tree()."
	)


## Verifies Global clears transient cached_data on scene_changed and disconnects in _exit_tree().
func test_global_clears_cached_data_on_scene_changed_and_disconnects() -> void:
	var global_node: GLOBAL_SCRIPT = GLOBAL_SCRIPT.new()
	add_child(global_node)

	global_node.call(&"cache_value", &"level_temp_flag", true)
	assert_eq(global_node.call(&"get_cached_value", &"level_temp_flag"), true)

	get_tree().scene_changed.emit()

	var cached: Dictionary = global_node.get(&"cached_data")
	assert_true(cached.is_empty(), "Global.cached_data must clear on scene change.")

	var cb: Callable = global_node._on_scene_changed
	assert_true(get_tree().scene_changed.is_connected(cb))
	global_node.free()
	assert_false(
		get_tree().scene_changed.is_connected(cb),
		"Global must disconnect from scene_changed in _exit_tree()."
	)


## Verifies SystemLocator prunes dynamic scene services while preserving valid root autoloads.
func test_system_locator_prunes_stale_services_preserves_autoloads_and_disconnects() -> void:
	SystemLocator.clear_cache()
	var locator: SystemLocator = SystemLocator.new()
	add_child(locator)

	var root_autoload: Node = get_tree().root.get_node_or_null("KeycardSystem")
	assert_not_null(root_autoload, "KeycardSystem autoload must exist under root.")
	SystemLocator.register_service(&"KeycardSystem", root_autoload)

	var dynamic_scene_node: Node = Node.new()
	dynamic_scene_node.name = "DynamicLevelService"
	add_child_autofree(dynamic_scene_node)
	SystemLocator.register_service(&"DynamicLevelService", dynamic_scene_node)

	var unparented_node: Node = Node.new()
	SystemLocator.register_service(&"UnparentedService", unparented_node)
	unparented_node.free()

	get_tree().scene_changed.emit()

	assert_eq(
		SystemLocator._services.get(&"KeycardSystem", null),
		root_autoload,
		"Valid root autoload reference must be preserved across scene_changed."
	)
	assert_false(
		SystemLocator._services.has(&"DynamicLevelService"),
		"Dynamic scene service reference must be pruned on scene_changed."
	)
	assert_false(
		SystemLocator._services.has(&"UnparentedService"),
		"Freed service reference must be pruned on scene_changed."
	)

	var cb: Callable = locator._on_scene_changed
	assert_true(get_tree().scene_changed.is_connected(cb))
	locator.free()
	assert_false(
		get_tree().scene_changed.is_connected(cb),
		"SystemLocator must disconnect from scene_changed in _exit_tree()."
	)


func _make_mock_scene(scene_name: String) -> PackedScene:
	var root_node: Node3D = Node3D.new()
	root_node.name = scene_name
	var packed: PackedScene = PackedScene.new()
	packed.pack(root_node)
	root_node.free()
	return packed


func _make_mock_particle_scene() -> PackedScene:
	var particles: GPUParticles3D = GPUParticles3D.new()
	particles.name = "MockShockwave"
	var packed: PackedScene = PackedScene.new()
	packed.pack(particles)
	particles.free()
	return packed


func _build_testable_loading_screen(packed: PackedScene) -> MockLoadingScreen:
	var loader: MockLoadingScreen = MockLoadingScreen.new()
	loader.mock_packed_scene = packed
	loader.level_scene_path = "res://levels/mock_test_level.tscn"

	var visual_root: Control = Control.new()
	visual_root.name = "VisualRoot"
	loader.add_child(visual_root)

	var static_splash: TextureRect = TextureRect.new()
	static_splash.name = "StaticSplash"
	visual_root.add_child(static_splash)

	var center: CenterContainer = CenterContainer.new()
	center.name = "CenterContainer"
	visual_root.add_child(center)

	var anchor: Control = Control.new()
	anchor.name = "SpriteAnchor"
	center.add_child(anchor)

	var anim: AnimatedSprite2D = AnimatedSprite2D.new()
	anim.name = "AnimatedSprite2D"
	anchor.add_child(anim)

	var pbar: ProgressBar = ProgressBar.new()
	pbar.name = "ProgressBar"
	anchor.add_child(pbar)

	var audio: AudioStreamPlayer = AudioStreamPlayer.new()
	audio.name = "AudioStreamPlayer"
	visual_root.add_child(audio)

	loader.visual_root = visual_root
	loader.static_splash = static_splash
	loader.animation = anim
	loader.progress_bar = pbar
	loader.audio_player = audio
	return loader
