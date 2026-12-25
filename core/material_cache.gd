## Runtime shader and material cache avoiding compilation hitches across dynamic entities.
class_name MaterialCache
extends Object

## Cache mapping material paths or composite keys to [WeakRef] wrappers of [Material] instances.
static var _material_cache: Dictionary[String, WeakRef] = {}


## Returns a live cached [Material] for [param key], erasing expired entries if freed.
static func _resolve_live_material(key: String) -> Material:
	if not _material_cache.has(key):
		return null

	var cached_ref: WeakRef = _material_cache[key]
	if cached_ref != null:
		var cached_obj: Variant = cached_ref.get_ref()
		if cached_obj is Material and is_instance_valid(cached_obj):
			return cached_obj as Material

	_material_cache.erase(key)
	return null


## Returns a cached clone of [param base_material] or registers a new copy.
static func get_instance(base_material: Material) -> Material:
	if base_material == null:
		return null

	var key: String = base_material.resource_path
	if key.is_empty():
		key = str(base_material.get_instance_id())

	var live_mat: Material = _resolve_live_material(key)
	if live_mat != null:
		return live_mat

	var new_instance: Material = base_material.duplicate() as Material
	if new_instance == null:
		return null
	_material_cache[key] = weakref(new_instance)
	print("[MaterialCache] Cached new material instance for: %s" % key)
	return new_instance


## Retrieves or creates a material clone mapped to a unique composite variant key.
static func get_variant(base_material: Material, variant_key: String) -> Material:
	if base_material == null:
		return null

	var base_id: String = base_material.resource_path
	if base_id.is_empty():
		base_id = str(base_material.get_instance_id())

	var composite_key: String = "%s:%s" % [base_id, variant_key]
	var live_mat: Material = _resolve_live_material(composite_key)
	if live_mat != null:
		return live_mat

	var new_inst: Material = base_material.duplicate() as Material
	if new_inst == null:
		return null
	_material_cache[composite_key] = weakref(new_inst)
	#print("[MaterialCache] Cached new variant [%s]" % composite_key)
	return new_inst


## Releases a cached material variant for [param base_material] and [param variant_key].
static func release_variant(base_material: Material, variant_key: String) -> void:
	if base_material == null:
		return

	var base_id: String = base_material.resource_path
	if base_id.is_empty():
		base_id = str(base_material.get_instance_id())

	var composite_key: String = "%s:%s" % [base_id, variant_key]
	_material_cache.erase(composite_key)


## Removes expired [WeakRef] entries whose [Material] has been freed and returns the pruned count.
static func prune_dead_entries() -> int:
	var dead_keys: Array[String] = []
	for key: String in _material_cache.keys():
		var cached_ref: WeakRef = _material_cache[key]
		if cached_ref == null:
			dead_keys.append(key)
			continue
		var cached_obj: Variant = cached_ref.get_ref()
		if not (cached_obj is Material and is_instance_valid(cached_obj)):
			dead_keys.append(key)

	for key: String in dead_keys:
		_material_cache.erase(key)

	return dead_keys.size()


## Clears all cached material instances to free graphics memory.
static func clear_cache() -> void:
	var count: int = _material_cache.size()
	_material_cache.clear()
	print("[MaterialCache] Cleared %d cached material instances" % count)
