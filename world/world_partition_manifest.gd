## Manifest describing a partitioned 3D world's cells, HLODs, and chapter anchors.
class_name WorldPartitionManifest
extends Resource

## Unique identifier for this partitioned world.
@export var world_id: StringName = &"main_world"

## Uniform cell dimensions in meters along X, Y (vertical), and Z axes.
@export var cell_size: Vector3 = Vector3(64.0, 32.0, 64.0)

## All 3D grid cells and named zones belonging to this world.
@export var cells: Array[WorldCellDescriptor] = []

## Named spawn transforms for chapters, hubs, and quick-jump dev anchors.
@export var chapter_anchors: Dictionary[StringName, Transform3D] = {}

## Runtime lookup map from [member WorldCellDescriptor.cell_id] to descriptor.
var _by_id: Dictionary[StringName, WorldCellDescriptor] = {}

## Runtime lookup map from [member WorldCellDescriptor.grid_coord] to descriptor.
var _by_coord: Dictionary[Vector3i, WorldCellDescriptor] = {}

## Cached count of [member cells] reflected by the current runtime index.
var _indexed_count: int = -1


## Rebuilds internal lookup maps if [member cells] changed since last query.
func ensure_index() -> void:
	if _indexed_count == cells.size() and not (_by_id.is_empty() and not cells.is_empty()):
		return
	rebuild_index()


## Forces a full rebuild of the ID and 3D coordinate lookup maps.
func rebuild_index() -> void:
	_by_id.clear()
	_by_coord.clear()
	for desc: WorldCellDescriptor in cells:
		if desc == null or desc.cell_id == &"":
			continue
		_by_id[desc.cell_id] = desc
		if not desc.is_zone:
			_by_coord[desc.grid_coord] = desc
	_indexed_count = cells.size()


## Returns the descriptor matching [param cell_id], or null if not found.
func get_cell(cell_id: StringName) -> WorldCellDescriptor:
	ensure_index()
	return _by_id.get(cell_id, null)


## Returns the uniform grid cell descriptor at [param coord], or null if empty.
func get_cell_at_coord(coord: Vector3i) -> WorldCellDescriptor:
	ensure_index()
	return _by_coord.get(coord, null)


## Converts a world-space position into a 3D cell coordinate using [member cell_size].
func world_to_grid_coord(world_pos: Vector3) -> Vector3i:
	var sx: float = maxf(cell_size.x, 1.0)
	var sy: float = maxf(cell_size.y, 1.0)
	var sz: float = maxf(cell_size.z, 1.0)
	return Vector3i(
		floori(world_pos.x / sx),
		floori(world_pos.y / sy),
		floori(world_pos.z / sz),
	)


## Returns true if a named chapter/spawn anchor exists in [member chapter_anchors].
func has_anchor(anchor_id: StringName) -> bool:
	return chapter_anchors.has(anchor_id)


## Returns the transform for [param anchor_id], or identity if absent.
func get_anchor(anchor_id: StringName) -> Transform3D:
	return chapter_anchors.get(anchor_id, Transform3D.IDENTITY)
