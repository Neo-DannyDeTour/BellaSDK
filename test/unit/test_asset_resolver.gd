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
