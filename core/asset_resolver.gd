@tool
## Centralized optional-asset loader with cached procedural fallbacks for clean clones.
class_name AssetResolver
extends Object

## Number of silent 16-bit mono PCM samples in the cached fallback audio stream.
const SILENT_AUDIO_SAMPLE_COUNT: int = 441

## Sample rate (Hz) for the cached silent fallback [AudioStreamWAV].
const SILENT_AUDIO_MIX_RATE: int = 22050

## Git LFS pointer file header prefix used to detect un-pulled LFS assets on clean clones.
const LFS_POINTER_HEADER: String = "version https://git-lfs.github.com/"

## Cached existence lookup results keyed by resource path (includes LFS pointer checks).
static var _asset_exists_cache: Dictionary[String, bool] = {}

## Cached loaded [Resource] instances keyed by resource path.
static var _resource_cache: Dictionary[String, Resource] = {}

## Cached fallback [ImageTexture] instances keyed by dimensions and RGBA hex.
static var _texture_cache: Dictionary[String, Texture2D] = {}

## Cached fallback [StandardMaterial3D] instances keyed by PBR parameters.
static var _material_cache: Dictionary[String, Material] = {}

## Cached fallback [Mesh] instances keyed by shape and dimensions.
static var _mesh_cache: Dictionary[String, Mesh] = {}

## Cached extracted [Mesh] resources from on-disk glTF scenes keyed by resource path.
static var _glb_mesh_cache: Dictionary[String, Mesh] = {}

## Cached silent [AudioStreamWAV] reused across all missing audio requests.
static var _silent_audio: AudioStreamWAV = null

## Tracks missing asset groups already logged so fallback mode emits one message per group.
static var _logged_missing_groups: Dictionary[StringName, bool] = {}


## Returns true when a resource exists at [param path] on disk or in the resource registry.
static func has_asset(path: String) -> bool:
	if path.is_empty():
		return false
	if _asset_exists_cache.has(path):
		return _asset_exists_cache[path]
	var exists: bool = ResourceLoader.exists(path) and not _is_lfs_pointer(path)
	_asset_exists_cache[path] = exists
	return exists


## Returns true if [param path] is a small text file starting with the Git LFS pointer header.
static func _is_lfs_pointer(path: String) -> bool:
	if not FileAccess.file_exists(path):
		return false
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		return false
	if file.get_length() > 512:
		return false
	var first_line: String = file.get_line()
	return first_line.begins_with(LFS_POINTER_HEADER)


## Loads and caches [param path] without emitting missing-group logs.
static func _load_cached_resource(path: String) -> Resource:
	if path.is_empty():
		return null
	if _resource_cache.has(path):
		var cached: Resource = _resource_cache[path]
		if cached != null:
			return cached
		_resource_cache.erase(path)
	if not has_asset(path):
		return null
	var loaded: Resource = ResourceLoader.load(path)
	if loaded != null:
		_resource_cache[path] = loaded
		return loaded
	_asset_exists_cache[path] = false
	return null


## Loads [param path] if present, or logs once for [param group] and returns [code]null[/code].
static func try_load(path: String, group: StringName = &"external_assets") -> Resource:
	var loaded: Resource = _load_cached_resource(path)
	if loaded != null:
		return loaded
	_log_missing_group_once(group, path)
	return null


## Loads a [Texture2D] at [param path], or returns a cached solid [ImageTexture] fallback.
static func get_texture(
	path: String,
	group: StringName = &"textures",
	fallback_color: Color = Color(0.5, 0.5, 0.5, 1.0),
	size: Vector2i = Vector2i(16, 16),
) -> Texture2D:
	var loaded: Resource = try_load(path, group)
	if loaded is Texture2D:
		return loaded as Texture2D

	var width: int = maxi(size.x, 1)
	var height: int = maxi(size.y, 1)
	var cache_key: String = "%dx%d:%s" % [width, height, fallback_color.to_html(true)]
	if _texture_cache.has(cache_key):
		return _texture_cache[cache_key]

	var img: Image = Image.create_empty(width, height, false, Image.FORMAT_RGBA8)
	img.fill(fallback_color)
	var tex: ImageTexture = ImageTexture.create_from_image(img)
	_texture_cache[cache_key] = tex
	return tex


## Loads an [AudioStream] at [param path], or returns a cached silent [AudioStreamWAV].
static func get_audio(path: String, group: StringName = &"audio") -> AudioStream:
	var loaded: Resource = try_load(path, group)
	if _is_playable_audio_stream(loaded):
		return loaded as AudioStream
	if loaded != null:
		_log_missing_group_once(group, path)
	return get_silent_audio()


## Returns true when [param res] is a playable [AudioStream] (rejects 0-length WAV stubs).
static func _is_playable_audio_stream(res: Resource) -> bool:
	if not (res is AudioStream):
		return false
	var stream: AudioStream = res as AudioStream
	if stream is AudioStreamWAV:
		var wav: AudioStreamWAV = stream as AudioStreamWAV
		return not wav.data.is_empty() and wav.get_length() > 0.0
	return true


## Returns the shared cached silent [AudioStreamWAV] for missing audio streams.
static func get_silent_audio() -> AudioStreamWAV:
	if _silent_audio != null:
		return _silent_audio

	var wav: AudioStreamWAV = AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SILENT_AUDIO_MIX_RATE
	wav.stereo = false
	var pcm_bytes: PackedByteArray = PackedByteArray()
	pcm_bytes.resize(SILENT_AUDIO_SAMPLE_COUNT * 2)
	wav.data = pcm_bytes
	_silent_audio = wav
	return _silent_audio


## Builds an [AudioStreamRandomizer] from [param paths], falling back to silent audio if absent.
static func build_audio_randomizer(
	paths: PackedStringArray,
	group: StringName = &"audio",
	weights: PackedFloat32Array = PackedFloat32Array(),
) -> AudioStreamRandomizer:
	var randomizer: AudioStreamRandomizer = AudioStreamRandomizer.new()
	var added_count: int = 0
	for idx: int in range(paths.size()):
		var asset_path: String = paths[idx]
		var loaded: Resource = _load_cached_resource(asset_path)
		if _is_playable_audio_stream(loaded):
			var weight: float = weights[idx] if idx < weights.size() else 1.0
			randomizer.add_stream(-1, loaded as AudioStream, weight)
			added_count += 1

	if added_count == 0:
		var sample_path: String = paths[0] if not paths.is_empty() else ""
		_log_missing_group_once(group, sample_path)
		randomizer.add_stream(-1, get_silent_audio(), 1.0)

	return randomizer


## Loads a [Material] at [param path], or returns a cached procedural [StandardMaterial3D].
static func get_material(
	path: String,
	group: StringName = &"materials",
	fallback_color: Color = Color(0.5, 0.5, 0.5, 1.0),
	metallic: float = 0.0,
	roughness: float = 0.7,
	emission_color: Color = Color.BLACK,
	emission_energy: float = 0.0,
) -> Material:
	if not path.is_empty():
		var loaded: Resource = try_load(path, group)
		if loaded is Material:
			return loaded as Material
	else:
		_log_missing_group_once(group, "")

	var cache_key: String = (
		"%s:%.2f:%.2f:%s:%.2f"
		% [
			fallback_color.to_html(true),
			metallic,
			roughness,
			emission_color.to_html(true),
			emission_energy,
		]
	)
	if _material_cache.has(cache_key):
		return _material_cache[cache_key]

	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = fallback_color
	mat.metallic = metallic
	mat.roughness = roughness
	if emission_energy > 0.0:
		mat.emission_enabled = true
		mat.emission = emission_color
		mat.emission_energy_multiplier = emission_energy
	_material_cache[cache_key] = mat
	return mat


## Loads a [Mesh] at [param path], or returns a cached procedural [BoxMesh] or [PlaneMesh].
static func get_mesh(
	path: String,
	group: StringName = &"meshes",
	fallback_size: Vector3 = Vector3.ONE,
	use_plane: bool = false,
	plane_subdivisions: int = 1,
) -> Mesh:
	var loaded: Resource = try_load(path, group)
	if loaded is Mesh:
		return loaded as Mesh

	var kind: String = "plane:%d" % maxi(plane_subdivisions, 0) if use_plane else "box"
	var cache_key: String = (
		"%s:%.3f:%.3f:%.3f" % [kind, fallback_size.x, fallback_size.y, fallback_size.z]
	)
	if _mesh_cache.has(cache_key):
		return _mesh_cache[cache_key]

	var fallback_mesh: Mesh = null
	if use_plane:
		var plane: PlaneMesh = PlaneMesh.new()
		plane.size = Vector2(maxf(fallback_size.x, 0.1), maxf(fallback_size.z, 0.1))
		plane.subdivide_width = maxi(plane_subdivisions, 0)
		plane.subdivide_depth = maxi(plane_subdivisions, 0)
		fallback_mesh = plane
	else:
		var box: BoxMesh = BoxMesh.new()
		box.size = Vector3(
			maxf(fallback_size.x, 0.01),
			maxf(fallback_size.y, 0.01),
			maxf(fallback_size.z, 0.01),
		)
		fallback_mesh = box

	_mesh_cache[cache_key] = fallback_mesh
	return fallback_mesh


## Extracts the first [Mesh] inside a glTF scene at [param glb_path], or returns a cached box mesh.
static func extract_glb_mesh(
	glb_path: String,
	group: StringName = &"models",
	fallback_size: Vector3 = Vector3.ONE,
) -> Mesh:
	if _glb_mesh_cache.has(glb_path):
		return _glb_mesh_cache[glb_path]

	var packed: PackedScene = get_scene(glb_path, group)
	if packed != null:
		var inst: Node = packed.instantiate()
		if is_instance_valid(inst):
			var found: Mesh = _find_first_mesh_in_node(inst)
			inst.free()
			if found != null:
				_glb_mesh_cache[glb_path] = found
				return found

	return get_mesh("", group, fallback_size, false)


## Loads an optional [PackedScene] at [param path], or returns [code]null[/code] if unavailable.
static func get_scene(path: String, group: StringName = &"scenes") -> PackedScene:
	var loaded: Resource = try_load(path, group)
	if loaded is PackedScene:
		return loaded as PackedScene
	return null


## Instantiates an optional [PackedScene] at [param path], or returns [code]null[/code] if absent.
static func instantiate_optional_scene(path: String, group: StringName = &"scenes") -> Node:
	var packed: PackedScene = get_scene(path, group)
	if packed == null:
		return null
	return packed.instantiate()


## Returns true if fallback mode has already logged a missing-asset message for [param group].
static func has_logged_missing_group(group: StringName) -> bool:
	return _logged_missing_groups.has(group)


## Clears all cached existence checks, loaded resources, procedural fallbacks, and glTF meshes.
static func clear_cache() -> void:
	_asset_exists_cache.clear()
	_resource_cache.clear()
	_texture_cache.clear()
	_material_cache.clear()
	_mesh_cache.clear()
	_glb_mesh_cache.clear()
	_silent_audio = null


## Resets the once-per-group missing-asset log tracker (primarily for unit tests).
static func reset_logged_groups() -> void:
	_logged_missing_groups.clear()


## Recursively locates the first non-null [Mesh] on a [MeshInstance3D] under [param root].
static func _find_first_mesh_in_node(root: Node) -> Mesh:
	if root is MeshInstance3D:
		var direct_mesh: Mesh = (root as MeshInstance3D).mesh
		if direct_mesh != null:
			return direct_mesh
	for child: Node in root.find_children("*", "MeshInstance3D", true, false):
		if child is MeshInstance3D:
			var child_mesh: Mesh = (child as MeshInstance3D).mesh
			if child_mesh != null:
				return child_mesh
	return null


## Emits a single informational log line per missing asset group when fallback mode activates.
static func _log_missing_group_once(group: StringName, sample_path: String) -> void:
	if _logged_missing_groups.has(group):
		return
	_logged_missing_groups[group] = true
	if sample_path.is_empty():
		print(
			(
				(
					"[AssetResolver] Optional external asset group '%s' is not installed; "
					+ "using built-in fallback resources."
				)
				% String(group)
			)
		)
	else:
		print(
			(
				(
					"[AssetResolver] Optional external asset group '%s' is not installed "
					+ "(e.g. %s); using built-in fallback resources."
				)
				% [String(group), sample_path]
			)
		)
