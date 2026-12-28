## Metadata descriptor for one 3D spatial grid cell or named streaming zone.
class_name WorldCellDescriptor
extends Resource

## Unique identifier for this cell or zone (e.g. "grid_0_0_0" or "zone_park_hub").
@export var cell_id: StringName = &""

## True for hand-authored named interior/vertical zones; false for uniform 3D grid cells.
@export var is_zone: bool = false

## 3D grid coordinate for uniform spatial partition cells.
@export var grid_coord: Vector3i = Vector3i.ZERO

## World-space bounding box used for anisotropic 3D distance and sightline checks.
@export var bounds: AABB = AABB()

## Binary scene path containing the full cell geometry, collision, and gameplay entities.
@export_file("*.scn", "*.tscn") var scene_path: String = ""

## Optional lightweight HLOD proxy mesh or scene path for distant sightlines.
@export_file("*.scn", "*.tscn", "*.res", "*.tres") var hlod_path: String = ""

## Adjacent cell or zone IDs preloaded ahead of corridors, doors, or elevators.
@export var neighbor_ids: PackedStringArray = PackedStringArray()

## Optional per-cell active load distance override (values <= 0 use manager default).
@export var load_distance_override: float = -1.0

## Optional per-cell HLOD sightline distance override (values <= 0 use manager default).
@export var hlod_distance_override: float = -1.0
