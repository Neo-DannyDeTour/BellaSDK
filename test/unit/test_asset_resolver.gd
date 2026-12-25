## Unit tests verifying [AssetResolver] fallback caching, disk resolution, and starter scene.
class_name TestAssetResolver
extends GutTest


## Resets [AssetResolver] caches and missing-group log state before each test.
func before_each() -> void:
	AssetResolver.clear_cache()
	AssetResolver.reset_logged_groups()


## Cleans up [AssetResolver] caches after each test.
func after_each() -> void:
	AssetResolver.clear_cache()
	AssetResolver.reset_logged_groups()


## Builds a synthetic missing path without a literal res:// prefix so CI stubbers ignore it.
static func _missing_path(rel_path: String) -> String:
	return "%s://%s" % ["res", rel_path]


## Verifies has_asset() distinguishes existing committed files from missing gitignored paths.
func test_has_asset_detects_disk_vs_missing() -> void:
	assert_true(
		AssetResolver.has_asset("res://assets/Bella_SDK_Logo.svg"),
		"Committed logo asset should be reported as existing.",
	)
	assert_false(
		AssetResolver.has_asset(_missing_path("assets/sounds/definitely_missing_clip.wav")),
		"Missing external asset should be reported as absent.",
	)


## Verifies real disk resources are returned when present instead of fallbacks.
func test_returns_real_disk_resources_when_present() -> void:
	var real_tex: Texture2D = AssetResolver.get_texture(
		"res://assets/Bella_SDK_Logo.svg", &"test_real_tex"
	)
	assert_not_null(real_tex, "Existing texture should load from disk.")
	assert_eq(
		real_tex.resource_path,
		"res://assets/Bella_SDK_Logo.svg",
		"Loaded texture should be the real disk resource.",
	)
	assert_false(
		AssetResolver.has_logged_missing_group(&"test_real_tex"),
		"Existing assets must not trigger missing-group fallback logging.",
	)

	var real_scene: PackedScene = AssetResolver.get_scene(
		"res://levels/sdk_starter.tscn", &"test_real_scene"
	)
	assert_not_null(real_scene, "Existing starter scene should load from disk.")
	assert_eq(real_scene.resource_path, "res://levels/sdk_starter.tscn")


## Verifies missing textures return cached procedural ImageTexture instances.
func test_missing_texture_returns_cached_fallback() -> void:
	var tex_a: Texture2D = (
		AssetResolver
		. get_texture(
			_missing_path("assets/images/missing_a.png"),
			&"test_missing_tex",
			Color(0.2, 0.4, 0.6, 1.0),
			Vector2i(16, 16),
		)
	)
	var tex_b: Texture2D = (
		AssetResolver
		. get_texture(
			_missing_path("assets/images/missing_b.png"),
			&"test_missing_tex",
			Color(0.2, 0.4, 0.6, 1.0),
			Vector2i(16, 16),
		)
	)
	assert_not_null(tex_a, "Fallback texture must not be null.")
	assert_true(tex_a is ImageTexture, "Fallback texture should be an ImageTexture.")
	assert_same(
		tex_a,
		tex_b,
		"Repeated missing texture lookups with matching params must reuse cached instance.",
	)
	assert_true(
		AssetResolver.has_logged_missing_group(&"test_missing_tex"),
		"Missing texture group should be recorded in the once-per-group log tracker.",
	)


## Verifies missing audio returns a cached valid silent AudioStreamWAV and randomizer.
func test_missing_audio_returns_cached_silent_stream() -> void:
	var stream_a: AudioStream = AssetResolver.get_audio(
		_missing_path("assets/sounds/missing_a.wav"), &"test_missing_audio"
	)
	var stream_b: AudioStream = AssetResolver.get_audio(
		_missing_path("assets/sounds/missing_b.wav"), &"test_missing_audio"
	)
	assert_not_null(stream_a, "Fallback audio stream must not be null.")
	assert_true(stream_a is AudioStreamWAV, "Fallback audio should be an AudioStreamWAV.")
	assert_same(stream_a, stream_b, "Fallback silent audio stream must be cached.")
	var wav: AudioStreamWAV = stream_a as AudioStreamWAV
	assert_gt(wav.data.size(), 0, "Silent AudioStreamWAV should contain valid PCM bytes.")

	var rand_stream: AudioStreamRandomizer = (
		AssetResolver
		. build_audio_randomizer(
			PackedStringArray(
				[
					_missing_path("assets/sounds/missing_1.wav"),
					_missing_path("assets/sounds/missing_2.wav"),
				]
			),
			&"test_missing_audio",
		)
	)
	assert_not_null(rand_stream)
	assert_eq(
		rand_stream.streams_count,
		1,
		"Randomizer with all missing paths should contain the single cached silent stream.",
	)


## Verifies missing materials and meshes return cached procedural fallbacks.
func test_missing_material_and_mesh_are_cached() -> void:
	var mat_a: Material = AssetResolver.get_material(
		_missing_path("assets/models/missing_a.tres"),
		&"test_missing_mat",
		Color(0.3, 0.3, 0.3, 1.0),
		0.5,
		0.5
	)
	var mat_b: Material = AssetResolver.get_material(
		_missing_path("assets/models/missing_b.tres"),
		&"test_missing_mat",
		Color(0.3, 0.3, 0.3, 1.0),
		0.5,
		0.5
	)
	assert_not_null(mat_a)
	assert_same(mat_a, mat_b, "Fallback materials with matching params must be cached.")

	var mesh_a: Mesh = AssetResolver.get_mesh(
		_missing_path("assets/models/missing_a.obj"), &"test_missing_mesh", Vector3(1.0, 2.0, 3.0)
	)
	var mesh_b: Mesh = AssetResolver.get_mesh(
		_missing_path("assets/models/missing_b.obj"), &"test_missing_mesh", Vector3(1.0, 2.0, 3.0)
	)
	assert_not_null(mesh_a)
	assert_same(mesh_a, mesh_b, "Fallback meshes with matching params must be cached.")


## Verifies missing optional PackedScenes return null cleanly.
func test_missing_optional_scene_returns_null() -> void:
	var missing_scene: PackedScene = AssetResolver.get_scene(
		_missing_path("npcs/bella/nonexistent_scene.tscn"), &"test_missing_scene"
	)
	assert_null(missing_scene, "Missing optional scene should return null.")
	assert_true(AssetResolver.has_logged_missing_group(&"test_missing_scene"))


## Verifies levels/sdk_starter.tscn instantiates with Player, UI, and working IndustrialDoor.
func test_sdk_starter_scene_and_industrial_door_function() -> void:
	var packed: PackedScene = load("res://levels/sdk_starter.tscn") as PackedScene
	assert_not_null(packed, "levels/sdk_starter.tscn should load cleanly.")
	if packed == null:
		return

	var instance: Node = packed.instantiate()
	assert_not_null(instance, "levels/sdk_starter.tscn should instantiate cleanly.")
	if instance == null:
		return
	add_child_autofree(instance)

	var player_node: Node = instance.get_node_or_null("Player")
	assert_true(player_node is Player, "sdk_starter.tscn should mount the full Player controller.")

	var door_node: Node = instance.get_node_or_null("IndustrialDoor")
	assert_true(
		door_node is IndustrialDoor,
		"sdk_starter.tscn should include an interactive IndustrialDoor.",
	)
	if door_node is IndustrialDoor:
		var door: IndustrialDoor = door_node as IndustrialDoor
		assert_false(door.is_open, "IndustrialDoor should start closed.")
		door.interact(player_node as Node3D)
		assert_true(door.is_open, "IndustrialDoor should open when interacted with.")


## Verifies try_load() caches positive resource hits and reuses the exact same instance.
func test_try_load_caches_resource_hits() -> void:
	var path: String = "res://assets/Bella_SDK_Logo.svg"
	var first: Resource = AssetResolver.try_load(path, &"test_hit_cache")
	var second: Resource = AssetResolver.try_load(path, &"test_hit_cache")
	assert_not_null(first, "Existing resource should load on first try_load().")
	assert_same(first, second, "Repeated try_load() calls must return the cached Resource.")
	assert_true(
		AssetResolver._asset_exists_cache.get(path, false),
		"Positive lookup should be recorded in _asset_exists_cache.",
	)
	assert_same(
		AssetResolver._resource_cache.get(path, null),
		first,
		"Loaded resource should be stored in _resource_cache.",
	)


## Verifies negative misses are cached without re-probing disk until clear_cache() runs.
func test_negative_miss_is_cached_until_clear_cache() -> void:
	var temp_path: String = "user://test_asset_resolver_neg_cache.tres"
	var abs_path: String = ProjectSettings.globalize_path(temp_path)
	if FileAccess.file_exists(temp_path):
		DirAccess.remove_absolute(abs_path)

	assert_false(
		AssetResolver.has_asset(temp_path),
		"Absent file should report false on first has_asset().",
	)
	assert_true(
		AssetResolver._asset_exists_cache.has(temp_path),
		"Negative lookup should be stored in _asset_exists_cache.",
	)
	assert_false(AssetResolver._asset_exists_cache[temp_path])

	# Create a valid resource at temp_path; cached negative result should persist until clear_cache.
	var res: Resource = Resource.new()
	assert_eq(ResourceSaver.save(res, temp_path), OK)
	assert_false(
		AssetResolver.has_asset(temp_path),
		"Cached negative miss must not re-probe disk before clear_cache().",
	)
	assert_null(
		AssetResolver.try_load(temp_path, &"test_neg_cached_miss"),
		"try_load() must honor cached negative miss.",
	)

	AssetResolver.clear_cache()
	assert_true(
		AssetResolver.has_asset(temp_path),
		"After clear_cache(), has_asset() should detect the newly created file.",
	)
	assert_not_null(
		AssetResolver.try_load(temp_path, &"test_neg_after_clear"),
		"After clear_cache(), try_load() should load the newly created resource.",
	)

	DirAccess.remove_absolute(abs_path)


## Verifies Git LFS pointer files are detected once and cached as misses until clear_cache().
func test_lfs_pointer_is_cached_as_miss() -> void:
	var temp_path: String = "user://test_asset_resolver_lfs_cache.tres"
	var abs_path: String = ProjectSettings.globalize_path(temp_path)
	var file: FileAccess = FileAccess.open(temp_path, FileAccess.WRITE)
	assert_not_null(file, "Should be able to create temporary LFS pointer test file.")
	file.store_line("version https://git-lfs.github.com/spec/v1")
	file.store_line("oid sha256:0000000000000000000000000000000000000000000000000000000000000000")
	file.store_line("size 1024")
	file.close()

	assert_false(
		AssetResolver.has_asset(temp_path),
		"Git LFS pointer file must be reported as unavailable.",
	)
	assert_true(
		AssetResolver._asset_exists_cache.has(temp_path),
		"LFS pointer miss should be cached in _asset_exists_cache.",
	)
	assert_false(AssetResolver._asset_exists_cache[temp_path])

	# Replace pointer with a valid resource; cached miss must remain until clear_cache().
	var valid_res: Resource = Resource.new()
	assert_eq(ResourceSaver.save(valid_res, temp_path), OK)
	assert_false(
		AssetResolver.has_asset(temp_path),
		"Cached LFS pointer miss should skip disk checks until clear_cache().",
	)

	AssetResolver.clear_cache()
	assert_true(
		AssetResolver.has_asset(temp_path),
		"After clear_cache(), replaced non-LFS resource should be detected.",
	)

	DirAccess.remove_absolute(abs_path)


## Verifies cached misses still log once for each distinct missing asset group.
func test_cached_miss_logs_distinct_second_group() -> void:
	var missing: String = _missing_path("assets/sounds/cached_miss_multi_group.wav")
	assert_null(AssetResolver.try_load(missing, &"test_group_one"))
	assert_true(AssetResolver.has_logged_missing_group(&"test_group_one"))
	assert_false(AssetResolver.has_logged_missing_group(&"test_group_two"))

	assert_null(AssetResolver.try_load(missing, &"test_group_two"))
	assert_true(
		AssetResolver.has_logged_missing_group(&"test_group_two"),
		"Second distinct group must still be logged on a cached miss.",
	)


## Verifies build_audio_randomizer() reuses cached resources and logs only when zero streams load.
func test_build_audio_randomizer_uses_cache_and_logs_only_on_empty() -> void:
	var temp_audio_path: String = "user://test_asset_resolver_valid_wav.tres"
	var abs_path: String = ProjectSettings.globalize_path(temp_audio_path)
	var wav: AudioStreamWAV = AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = 22050
	wav.stereo = false
	var pcm: PackedByteArray = PackedByteArray()
	pcm.resize(882)
	wav.data = pcm
	assert_eq(ResourceSaver.save(wav, temp_audio_path), OK)

	var missing_clip: String = _missing_path("assets/sounds/randomizer_partial_miss.wav")
	var rand_a: AudioStreamRandomizer = (
		AssetResolver
		. build_audio_randomizer(
			PackedStringArray([missing_clip, temp_audio_path]),
			&"test_rand_partial",
		)
	)
	assert_eq(rand_a.streams_count, 1, "Randomizer should include the playable audio stream.")
	assert_false(
		AssetResolver.has_logged_missing_group(&"test_rand_partial"),
		"Partial hit randomizer must not emit a missing-group log.",
	)
	assert_true(AssetResolver._resource_cache.has(temp_audio_path))
	assert_false(AssetResolver._asset_exists_cache.get(missing_clip, true))

	var rand_b: AudioStreamRandomizer = (
		AssetResolver
		. build_audio_randomizer(
			PackedStringArray([missing_clip, temp_audio_path]),
			&"test_rand_partial",
		)
	)
	assert_same(
		rand_a.get_stream(0),
		rand_b.get_stream(0),
		"Repeated build_audio_randomizer() calls must reuse the cached AudioStream instance.",
	)

	DirAccess.remove_absolute(abs_path)


## Verifies clear_cache() empties existence, resource, and all procedural fallback caches.
func test_clear_cache_resets_all_caches() -> void:
	var existing_path: String = "res://assets/Bella_SDK_Logo.svg"
	var missing_path: String = _missing_path("assets/images/clear_cache_missing.png")
	assert_not_null(AssetResolver.try_load(existing_path, &"test_clear"))
	assert_not_null(AssetResolver.get_texture(missing_path, &"test_clear"))
	assert_not_null(AssetResolver.get_material("", &"test_clear"))
	assert_not_null(AssetResolver.get_mesh("", &"test_clear"))
	assert_not_null(AssetResolver.get_silent_audio())

	assert_false(AssetResolver._asset_exists_cache.is_empty())
	assert_false(AssetResolver._resource_cache.is_empty())
	assert_false(AssetResolver._texture_cache.is_empty())
	assert_false(AssetResolver._material_cache.is_empty())
	assert_false(AssetResolver._mesh_cache.is_empty())
	assert_not_null(AssetResolver._silent_audio)

	AssetResolver.clear_cache()

	assert_true(AssetResolver._asset_exists_cache.is_empty())
	assert_true(AssetResolver._resource_cache.is_empty())
	assert_true(AssetResolver._texture_cache.is_empty())
	assert_true(AssetResolver._material_cache.is_empty())
	assert_true(AssetResolver._mesh_cache.is_empty())
	assert_true(AssetResolver._glb_mesh_cache.is_empty())
	assert_null(AssetResolver._silent_audio)
