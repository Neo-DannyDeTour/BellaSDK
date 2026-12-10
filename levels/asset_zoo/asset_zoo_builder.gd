## Streams, grounds, spaces, freezes, and distance-culls showcase assets by zone.
@tool
class_name AssetZooBuilder
extends Node3D

## Emitted when all assets in a zone finish instantiating and grounding.
signal zone_ready(zone_name: String, teleport_pos: Vector3, item_count: int)

## Emitted once every zone in the catalog finishes building.
signal build_completed(total_items: int)

## Maximum number of assets instantiated per frame to preserve 60 FPS.
const BATCH_SIZE: int = 8

## Maximum concurrent threaded resource requests kept in flight.
const MAX_INFLIGHT_LOADS: int = 16

## Horizontal stride between adjacent showcase zones along the X axis (meters).
const ZONE_STRIDE_X: float = 80.0

## Maximum row width before wrapping to the next row within a zone (meters).
const MAX_ROW_WIDTH: float = 60.0

## Maximum items placed in a single row before wrapping to the next row.
const MAX_ITEMS_PER_ROW: int = 12

## Initial Z coordinate where each zone's first asset row starts.
const ZONE_START_Z: float = -12.0

## Z coordinate for player teleport pads in front of each zone banner.
const TELEPORT_Z: float = -3.0

## Y offset for player teleport pads to avoid floor clipping.
const TELEPORT_Y: float = 0.1

## Horizontal gap between adjacent asset AABBs in a row (meters).
const ITEM_PADDING_X: float = 2.0

## Depth gap between consecutive rows in a zone (meters).
const ROW_PADDING_Z: float = 4.5

## Maximum visibility distance for per-asset [Label3D] callouts (meters).
const LABEL_VISIBILITY_END: float = 25.0

## Distance threshold for culling entire zone containers (meters).
const ZONE_CULL_DISTANCE: float = 175.0

## Distance threshold for culling individual row containers (meters).
const ROW_CULL_DISTANCE: float = 95.0

## Interval between throttled distance-culling passes (seconds).
const CULL_INTERVAL_SEC: float = 0.25

## Fallback bounding box used for non-visual or empty scenes.
const DEFAULT_AABB: AABB = AABB(Vector3(-0.5, 0.0, -0.5), Vector3(1.0, 1.0, 1.0))

## Prefix used for dynamically spawned zone container node names.
const ZONE_CONTAINER_PREFIX: String = "Zone_"

## Prefix used for dynamically spawned row container node names.
const ROW_CONTAINER_PREFIX: String = "Row_"

## Bakes all catalog zones into the scene tree as owned nodes (press Ctrl+S to save).
@export_tool_button("Bake Zoo to Scene") var bake_zoo_action: Callable = _on_editor_bake_pressed

## Removes all baked zone containers from the scene tree.
@export_tool_button("Clear Baked Zoo") var clear_zoo_action: Callable = _on_editor_clear_pressed


## Tracks a single queued asset waiting for threaded load and placement.
class _QueuedAsset:
	extends RefCounted

	## Index of the owning zone in [member _zone_states].
	var zone_index: int = 0

	## Resource path (`res://...`) to load and instantiate.
	var path: String = ""

	## Initializes a queued asset entry.
	func _init(target_zone_index: int, asset_path: String) -> void:
		zone_index = target_zone_index
		path = asset_path


## Tracks a row container and its spatial bounds for distance culling.
class _RowRecord:
	extends RefCounted

	## Container node holding all assets and labels in this row.
	var container: Node3D = null

	## Approximate world-space center of the row.
	var center: Vector3 = Vector3.ZERO

	## Approximate horizontal radius of the row for cull padding.
	var radius: float = 10.0

	## Initializes a row tracking record.
	func _init(row_node: Node3D, row_center: Vector3) -> void:
		container = row_node
		center = row_center


## Tracks runtime layout cursors and containers for a single showcase zone.
class _ZoneState:
	extends RefCounted

	## Display name of this zone.
	var name: String = ""

	## Root container node for this zone.
	var container: Node3D = null

	## Overhead banner [Label3D] displayed at the zone entrance.
	var banner: Label3D = null

	## Player teleport destination at the zone entrance.
	var teleport_pos: Vector3 = Vector3.ZERO

	## Base X coordinate for this zone's aisle origin.
	var origin_x: float = 0.0

	## Current X cursor inside the active row.
	var cursor_x: float = 0.0

	## Current Z front edge of the active row.
	var cursor_z: float = ZONE_START_Z

	## Maximum Z depth among assets placed in the active row.
	var row_max_depth: float = 0.0

	## Number of items placed in the active row.
	var row_item_count: int = 0

	## Active row tracking record receiving newly spawned assets.
	var current_row: _RowRecord = null

	## All row records created for this zone.
	var rows: Array[_RowRecord] = []

	## Total catalog items scheduled for this zone.
	var planned_count: int = 0

	## Number of catalog items processed (spawned or skipped).
	var processed_count: int = 0

	## Number of items successfully spawned in this zone.
	var spawned_count: int = 0

	## Whether [signal zone_ready] has already been emitted for this zone.
	var ready_emitted: bool = false

	## Approximate world-space center of the zone for coarse distance culling.
	var center: Vector3 = Vector3.ZERO

	## Approximate horizontal radius of the zone for coarse distance culling.
	var radius: float = 35.0


var _viewer: Node3D = null
var _bake_owner: Node = null
var _cull_timer: Timer = null
var _zone_states: Array[_ZoneState] = []
var _zone_teleports: Dictionary[String, Vector3] = {}
var _zone_counts: Dictionary[String, int] = {}
var _pending_queue: Array[_QueuedAsset] = []
var _inflight_queue: Array[_QueuedAsset] = []
var _total_spawned: int = 0
var _is_building: bool = false


## Disables per-frame processing by default and initializes runtime distance culling.
func _ready() -> void:
	set_process(false)
	set_physics_process(false)
	if Engine.is_editor_hint():
		return
	_cull_timer = Timer.new()
	_cull_timer.name = "CullTimer"
	_cull_timer.wait_time = CULL_INTERVAL_SEC
	_cull_timer.one_shot = false
	_cull_timer.autostart = false
	add_child(_cull_timer)
	_cull_timer.timeout.connect(_on_cull_timer_timeout)


## Streams threaded loads and instantiates up to [constant BATCH_SIZE] assets per frame.
func _process(_delta: float) -> void:
	if not _is_building:
		set_process(false)
		return

	_refill_inflight_requests()

	var processed_this_frame: int = 0
	while processed_this_frame < BATCH_SIZE and not _inflight_queue.is_empty():
		var item: _QueuedAsset = _inflight_queue[0]
		var status: ResourceLoader.ThreadLoadStatus = (
			ResourceLoader
			. load_threaded_get_status(
				item.path,
			)
		)
		if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			break

		_inflight_queue.remove_at(0)
		processed_this_frame += 1

		if status == ResourceLoader.THREAD_LOAD_LOADED:
			var resource: Resource = ResourceLoader.load_threaded_get(item.path)
			_place_loaded_asset(item.zone_index, item.path, resource)
		else:
			push_warning("AssetZooBuilder: failed to load '%s' (status %d)." % [item.path, status])
			_record_item_processed(item.zone_index, false)

	_refill_inflight_requests()

	if _pending_queue.is_empty() and _inflight_queue.is_empty():
		_finish_build()


## Adopts baked zone children if present; otherwise streams catalog assets asynchronously.
func start_build(viewer: Node3D) -> void:
	_viewer = viewer
	_bake_owner = null
	if _has_baked_zones():
		_adopt_baked_zones()
		return
	_start_streaming_build(null)


## Streams all catalog zones into the tree with [param target_owner] so they persist on scene save.
func start_bake(target_owner: Node) -> void:
	_viewer = null
	_start_streaming_build(target_owner)


## Returns true if baked zone containers already exist as children of this builder.
func _has_baked_zones() -> bool:
	for child: Node in get_children():
		if is_instance_valid(child) and String(child.name).begins_with(ZONE_CONTAINER_PREFIX):
			return true
	return false


## Indexes pre-baked zone and row nodes for runtime teleports, freezing, and distance culling.
func _adopt_baked_zones() -> void:
	_is_building = false
	set_process(false)
	if is_instance_valid(_cull_timer):
		_cull_timer.stop()

	_zone_states.clear()
	_zone_teleports.clear()
	_zone_counts.clear()
	_pending_queue.clear()
	_inflight_queue.clear()
	_total_spawned = 0

	var zone_idx: int = 0
	for child: Node in get_children():
		if not is_instance_valid(child) or not (child is Node3D):
			continue
		var child_name: String = String(child.name)
		if not child_name.begins_with(ZONE_CONTAINER_PREFIX):
			continue

		var container: Node3D = child as Node3D
		var state: _ZoneState = _index_baked_zone(container, zone_idx)
		_zone_states.append(state)
		_zone_teleports[state.name] = state.teleport_pos
		_zone_counts[state.name] = state.spawned_count
		_total_spawned += state.spawned_count
		zone_ready.emit(state.name, state.teleport_pos, state.spawned_count)
		zone_idx += 1

	if not Engine.is_editor_hint() and is_instance_valid(_cull_timer):
		_cull_timer.start()
	_on_cull_timer_timeout()
	print(
		(
			"AssetZooBuilder: adopted %d baked assets across %d zones."
			% [_total_spawned, _zone_states.size()]
		),
	)
	build_completed.emit(_total_spawned)


## Builds a [_ZoneState] from an existing baked zone container and freezes its runtime assets.
func _index_baked_zone(container: Node3D, zone_idx: int) -> _ZoneState:
	var state: _ZoneState = _ZoneState.new()
	state.name = String(container.name).trim_prefix(ZONE_CONTAINER_PREFIX).replace("_", " ")
	state.container = container
	state.origin_x = float(zone_idx) * ZONE_STRIDE_X

	var banner: Label3D = container.get_node_or_null("ZoneBanner") as Label3D
	if is_instance_valid(banner):
		state.banner = banner
		state.origin_x = banner.position.x - 4.0
	state.teleport_pos = Vector3(state.origin_x + 4.0, TELEPORT_Y, TELEPORT_Z)

	var min_z: float = ZONE_START_Z
	var max_x: float = state.origin_x + MAX_ROW_WIDTH
	for row_child: Node in container.get_children():
		if not is_instance_valid(row_child) or not (row_child is Node3D):
			continue
		if not String(row_child.name).begins_with(ROW_CONTAINER_PREFIX):
			continue

		var row_node: Node3D = row_child as Node3D
		var row_min_x: float = INF
		var row_max_x: float = -INF
		var row_min_z: float = INF
		var row_max_z: float = -INF
		var row_items: int = 0

		for item_node: Node in row_node.get_children():
			if not is_instance_valid(item_node):
				continue
			if item_node is Label3D:
				continue
			row_items += 1
			freeze_entity_tree(item_node)
			if item_node is Node3D:
				var pos: Vector3 = (item_node as Node3D).position
				row_min_x = minf(row_min_x, pos.x)
				row_max_x = maxf(row_max_x, pos.x)
				row_min_z = minf(row_min_z, pos.z)
				row_max_z = maxf(row_max_z, pos.z)

		var row_center: Vector3 = Vector3(state.origin_x, 0.0, ZONE_START_Z)
		var row_radius: float = 10.0
		if row_items > 0 and row_min_x < INF:
			row_center = Vector3(
				(row_min_x + row_max_x) * 0.5,
				0.0,
				(row_min_z + row_max_z) * 0.5,
			)
			var half_x: float = maxf((row_max_x - row_min_x) * 0.5, 4.0)
			var half_z: float = maxf((row_max_z - row_min_z) * 0.5, 4.0)
			row_radius = maxf(half_x, half_z) + 6.0
			min_z = minf(min_z, row_min_z)
			max_x = maxf(max_x, row_max_x)

		var record: _RowRecord = _RowRecord.new(row_node, row_center)
		record.radius = row_radius
		state.rows.append(record)
		state.spawned_count += row_items

	state.planned_count = state.spawned_count
	state.processed_count = state.spawned_count
	state.ready_emitted = true
	var width_span: float = maxf(max_x - state.origin_x, MAX_ROW_WIDTH)
	var depth_span: float = absf(ZONE_START_Z - min_z)
	state.center = Vector3(
		state.origin_x + width_span * 0.5,
		0.0,
		(ZONE_START_Z + min_z) * 0.5,
	)
	state.radius = maxf(width_span * 0.5, depth_span * 0.5) + 12.0
	return state


## Starts asynchronous catalog discovery and staggered instantiation.
func _start_streaming_build(target_owner: Node) -> void:
	_clear_existing_zones()
	_bake_owner = target_owner

	var catalog: Array[AssetZooCatalog.ZoneData] = AssetZooCatalog.build_catalog()
	for zone_idx: int in range(catalog.size()):
		var zone_data: AssetZooCatalog.ZoneData = catalog[zone_idx]
		var state: _ZoneState = _create_zone_state(zone_idx, zone_data)
		_zone_states.append(state)
		_zone_teleports[state.name] = state.teleport_pos
		_zone_counts[state.name] = state.planned_count

		for asset_path: String in zone_data.paths:
			_pending_queue.append(_QueuedAsset.new(zone_idx, asset_path))

		if state.planned_count == 0:
			_finalize_zone(state)

	print(
		(
			"AssetZooBuilder: queued %d assets across %d zones."
			% [_pending_queue.size(), _zone_states.size()]
		),
	)

	if _pending_queue.is_empty():
		_finish_build()
		return

	_is_building = true
	set_process(true)
	if not Engine.is_editor_hint() and is_instance_valid(_cull_timer):
		_cull_timer.start()


## Returns a copy of zone names mapped to their entrance teleport coordinates.
func get_zone_teleports() -> Dictionary[String, Vector3]:
	var copy: Dictionary[String, Vector3] = {}
	for zone_name: String in _zone_teleports:
		copy[zone_name] = _zone_teleports[zone_name]
	return copy


## Returns a copy of zone names mapped to their item counts.
func get_zone_counts() -> Dictionary[String, int]:
	var copy: Dictionary[String, int] = {}
	for zone_name: String in _zone_counts:
		copy[zone_name] = _zone_counts[zone_name]
	return copy


## Freezes physics, AI, cameras, timers, and audio while preserving idle animations.
static func freeze_entity_tree(root: Node, stop_animations: bool = false) -> void:
	if not is_instance_valid(root):
		return

	root.set_process(false)
	root.set_physics_process(false)
	root.set_process_input(false)
	root.set_process_unhandled_input(false)
	root.process_mode = Node.PROCESS_MODE_DISABLED

	if root is RigidBody3D:
		var rigid_body: RigidBody3D = root as RigidBody3D
		rigid_body.freeze = true
		rigid_body.freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
		rigid_body.sleeping = true
	elif root is Area3D:
		var area: Area3D = root as Area3D
		area.monitoring = false
		area.monitorable = false
	elif root is Camera3D:
		var cam: Camera3D = root as Camera3D
		cam.current = false
	elif root is AudioStreamPlayer:
		var audio_player: AudioStreamPlayer = root as AudioStreamPlayer
		audio_player.stop()
		audio_player.autoplay = false
	elif root is AudioStreamPlayer3D:
		var audio_3d: AudioStreamPlayer3D = root as AudioStreamPlayer3D
		audio_3d.stop()
		audio_3d.autoplay = false
	elif root is Timer:
		var timer_node: Timer = root as Timer
		timer_node.stop()
		timer_node.autostart = false
	elif root is AnimationTree:
		var anim_tree: AnimationTree = root as AnimationTree
		anim_tree.active = false
	elif root is AnimationPlayer:
		var anim_player: AnimationPlayer = root as AnimationPlayer
		if Engine.is_editor_hint() or stop_animations:
			anim_player.stop()
		else:
			var idle_name: StringName = _find_idle_animation(anim_player)
			if idle_name != &"":
				anim_player.process_mode = Node.PROCESS_MODE_PAUSABLE
				anim_player.play(idle_name)

	for child: Node in root.get_children():
		freeze_entity_tree(child, stop_animations)


## Computes the combined [AABB] of all [VisualInstance3D] descendants in [param root] space.
static func compute_visual_aabb(root: Node3D) -> AABB:
	var result: AABB = AABB()
	var has_bounds: bool = false
	var stack: Array[Node] = [root]

	while not stack.is_empty():
		var current: Node = stack.pop_back() as Node
		if not is_instance_valid(current):
			continue
		if current is VisualInstance3D and not (current is Label3D):
			var visual: VisualInstance3D = current as VisualInstance3D
			var local_aabb: AABB = visual.get_aabb()
			if local_aabb.size.length_squared() > 0.000001:
				var rel_xform: Transform3D = _get_relative_transform(root, visual)
				var transformed: AABB = rel_xform * local_aabb
				if not has_bounds:
					result = transformed
					has_bounds = true
				else:
					result = result.merge(transformed)

		for child: Node in current.get_children():
			stack.append(child)

	if not has_bounds:
		return DEFAULT_AABB
	return result


## Starts baking all catalog zones into the currently edited scene in the editor.
func _on_editor_bake_pressed() -> void:
	if not Engine.is_editor_hint() or not is_inside_tree():
		return
	var scene_root: Node = get_tree().edited_scene_root
	if not is_instance_valid(scene_root):
		push_warning("AssetZooBuilder: cannot bake without an active edited_scene_root.")
		return
	print("AssetZooBuilder: Baking showcase zones into '%s'..." % scene_root.name)
	start_bake(scene_root)


## Clears all baked showcase zones from the currently edited scene in the editor.
func _on_editor_clear_pressed() -> void:
	if not Engine.is_editor_hint() or not is_inside_tree():
		return
	print("AssetZooBuilder: Clearing baked showcase zones.")
	_clear_existing_zones()


## Clears previous zone containers and resets builder queues.
func _clear_existing_zones() -> void:
	_is_building = false
	set_process(false)
	if is_instance_valid(_cull_timer):
		_cull_timer.stop()

	for state: _ZoneState in _zone_states:
		if is_instance_valid(state.container):
			if state.container.get_parent() == self:
				remove_child(state.container)
			state.container.queue_free()

	for child: Node in get_children():
		if is_instance_valid(child) and String(child.name).begins_with(ZONE_CONTAINER_PREFIX):
			remove_child(child)
			child.queue_free()

	_zone_states.clear()
	_zone_teleports.clear()
	_zone_counts.clear()
	_pending_queue.clear()
	_inflight_queue.clear()
	_total_spawned = 0


## Creates a zone container, overhead entrance banner, and initial row record.
func _create_zone_state(zone_idx: int, zone_data: AssetZooCatalog.ZoneData) -> _ZoneState:
	var state: _ZoneState = _ZoneState.new()
	state.name = zone_data.name
	state.planned_count = zone_data.paths.size()
	state.origin_x = float(zone_idx) * ZONE_STRIDE_X
	state.cursor_x = state.origin_x
	state.cursor_z = ZONE_START_Z
	state.teleport_pos = Vector3(state.origin_x + 4.0, TELEPORT_Y, TELEPORT_Z)
	state.center = Vector3(state.origin_x + MAX_ROW_WIDTH * 0.5, 0.0, ZONE_START_Z - 20.0)

	var container: Node3D = Node3D.new()
	container.name = "%s%s" % [ZONE_CONTAINER_PREFIX, zone_data.name.replace(" ", "_")]
	add_child(container)
	_apply_bake_owner(container)
	state.container = container

	var banner: Label3D = _create_zone_banner(zone_data.name, state.planned_count)
	banner.position = Vector3(state.origin_x + 4.0, 4.5, ZONE_START_Z + 4.5)
	container.add_child(banner)
	_apply_bake_owner(banner)
	state.banner = banner

	_begin_new_row(state)
	return state


## Starts a new row container inside [param state] at the current Z cursor.
func _begin_new_row(state: _ZoneState) -> void:
	var row_index: int = state.rows.size()
	var row_node: Node3D = Node3D.new()
	row_node.name = "%s%02d" % [ROW_CONTAINER_PREFIX, row_index]
	state.container.add_child(row_node)
	_apply_bake_owner(row_node)

	var initial_center: Vector3 = Vector3(state.origin_x, 0.0, state.cursor_z)
	var record: _RowRecord = _RowRecord.new(row_node, initial_center)
	state.rows.append(record)
	state.current_row = record
	state.cursor_x = state.origin_x
	state.row_max_depth = 0.0
	state.row_item_count = 0


## Refills the in-flight threaded loader queue up to [constant MAX_INFLIGHT_LOADS].
func _refill_inflight_requests() -> void:
	var max_inflight: int = 1 if is_instance_valid(_bake_owner) else MAX_INFLIGHT_LOADS
	while _inflight_queue.size() < max_inflight and not _pending_queue.is_empty():
		var next_item: _QueuedAsset = _pending_queue[0]
		_pending_queue.remove_at(0)
		var req_err: int = (
			ResourceLoader
			. load_threaded_request(
				next_item.path,
				"",
				false,
				ResourceLoader.CACHE_MODE_REUSE,
			)
		)
		if req_err != OK:
			push_warning(
				(
					"AssetZooBuilder: threaded request failed for '%s' (err %d)."
					% [next_item.path, req_err]
				),
			)
			_record_item_processed(next_item.zone_index, false)
			continue
		_inflight_queue.append(next_item)


## Instantiates a loaded [Resource], freezes it, grounds its AABB, and adds its label.
func _place_loaded_asset(zone_index: int, asset_path: String, resource: Resource) -> void:
	var asset_root: Node3D = _instantiate_resource(resource, asset_path)
	if asset_root == null:
		_record_item_processed(zone_index, false)
		return

	var state: _ZoneState = _zone_states[zone_index]
	var stop_anims: bool = is_instance_valid(_bake_owner)
	freeze_entity_tree(asset_root, stop_anims)

	var aabb: AABB = compute_visual_aabb(asset_root)
	var width: float = maxf(aabb.size.x, 0.5)
	var depth: float = maxf(aabb.size.z, 0.5)

	var exceeds_width: bool = (state.cursor_x - state.origin_x) + width > MAX_ROW_WIDTH
	var exceeds_count: bool = state.row_item_count >= MAX_ITEMS_PER_ROW
	if state.row_item_count > 0 and (exceeds_width or exceeds_count):
		state.cursor_z -= state.row_max_depth + ROW_PADDING_Z
		_begin_new_row(state)

	var slot_center_x: float = state.cursor_x + width * 0.5
	var slot_center_z: float = state.cursor_z - depth * 0.5
	var aabb_center: Vector3 = aabb.get_center()

	asset_root.position = Vector3(
		slot_center_x - aabb_center.x,
		-aabb.position.y,
		slot_center_z - aabb_center.z,
	)
	state.current_row.container.add_child(asset_root, true)
	_apply_asset_bake_owner(asset_root)
	# Re-freeze after _ready() in case a scene script re-enabled physics, audio, or cameras.
	freeze_entity_tree(asset_root, stop_anims)

	var label: Label3D = _create_asset_label(asset_path)
	label.position = Vector3(slot_center_x, 0.35, state.cursor_z + 0.7)
	state.current_row.container.add_child(label, true)
	_apply_bake_owner(label)

	state.cursor_x += width + ITEM_PADDING_X
	state.row_max_depth = maxf(state.row_max_depth, depth)
	state.row_item_count += 1

	var row_span_x: float = state.cursor_x - state.origin_x
	state.current_row.center = Vector3(
		state.origin_x + row_span_x * 0.5,
		0.0,
		state.cursor_z - state.row_max_depth * 0.5,
	)
	state.current_row.radius = maxf(row_span_x * 0.5, state.row_max_depth * 0.5) + 4.0

	_record_item_processed(zone_index, true)


## Converts a loaded [PackedScene] or [Mesh] into a displayable [Node3D].
func _instantiate_resource(resource: Resource, asset_path: String) -> Node3D:
	if resource == null:
		return null

	if resource is PackedScene:
		var packed: PackedScene = resource as PackedScene
		var instance: Node = packed.instantiate()
		if instance == null:
			return null
		var stem: String = asset_path.get_file().get_basename()
		if instance is Node3D:
			instance.name = stem
			return instance as Node3D
		var wrapper: Node3D = Node3D.new()
		wrapper.name = stem
		wrapper.add_child(instance)
		return wrapper

	if resource is Mesh:
		var mesh_res: Mesh = resource as Mesh
		var mesh_instance: MeshInstance3D = MeshInstance3D.new()
		mesh_instance.name = asset_path.get_file().get_basename()
		mesh_instance.mesh = mesh_res
		return mesh_instance

	push_warning("AssetZooBuilder: unsupported resource type for '%s'." % asset_path)
	return null


## Updates zone progress counters and emits [signal zone_ready] when a zone completes.
func _record_item_processed(zone_index: int, spawned: bool) -> void:
	var state: _ZoneState = _zone_states[zone_index]
	state.processed_count += 1
	if spawned:
		state.spawned_count += 1
		_total_spawned += 1

	if state.processed_count >= state.planned_count and not state.ready_emitted:
		_finalize_zone(state)


## Updates zone bounds and banner text, then emits [signal zone_ready].
func _finalize_zone(state: _ZoneState) -> void:
	state.ready_emitted = true
	_zone_counts[state.name] = state.spawned_count

	var min_z: float = state.cursor_z - state.row_max_depth
	var depth_span: float = absf(ZONE_START_Z - min_z)
	state.center = Vector3(
		state.origin_x + MAX_ROW_WIDTH * 0.5,
		0.0,
		(ZONE_START_Z + min_z) * 0.5,
	)
	state.radius = maxf(MAX_ROW_WIDTH * 0.5, depth_span * 0.5) + 12.0

	if is_instance_valid(state.banner):
		state.banner.text = "%s (%d)" % [state.name.to_upper(), state.spawned_count]

	zone_ready.emit(state.name, state.teleport_pos, state.spawned_count)


## Stops build processing, runs an initial cull pass, and emits [signal build_completed].
func _finish_build() -> void:
	_is_building = false
	set_process(false)
	_on_cull_timer_timeout()
	if is_instance_valid(_bake_owner):
		print(
			(
				"AssetZooBuilder: bake completed (%d items). Save scene (Ctrl+S) to persist."
				% _total_spawned
			),
		)
	else:
		print("AssetZooBuilder: build completed (%d items spawned)." % _total_spawned)
	build_completed.emit(_total_spawned)


## Assigns [member _bake_owner] to [param node] when baking into a saved scene.
func _apply_bake_owner(node: Node) -> void:
	if is_instance_valid(_bake_owner) and is_instance_valid(node):
		node.owner = _bake_owner


## Assigns [member _bake_owner] to [param asset_root] without flattening instanced subscenes.
func _apply_asset_bake_owner(asset_root: Node3D) -> void:
	if not is_instance_valid(_bake_owner) or not is_instance_valid(asset_root):
		return
	asset_root.owner = _bake_owner
	# If asset_root is a plain wrapper around a non-Node3D PackedScene, own its direct instance.
	if asset_root.scene_file_path.is_empty():
		for child: Node in asset_root.get_children():
			if is_instance_valid(child) and not child.scene_file_path.is_empty():
				child.owner = _bake_owner


## Distance-culls zone and row containers against [member _viewer] on a throttled timer.
func _on_cull_timer_timeout() -> void:
	if not is_instance_valid(_viewer):
		return

	var viewer_pos: Vector3 = _viewer.global_position
	for state: _ZoneState in _zone_states:
		if not is_instance_valid(state.container):
			continue
		var zone_limit: float = ZONE_CULL_DISTANCE + state.radius
		var zone_visible: bool = (
			viewer_pos.distance_squared_to(state.center) <= zone_limit * zone_limit
		)
		state.container.visible = zone_visible
		if not zone_visible:
			continue

		for row: _RowRecord in state.rows:
			if not is_instance_valid(row.container):
				continue
			var row_limit: float = ROW_CULL_DISTANCE + row.radius
			row.container.visible = (
				viewer_pos.distance_squared_to(row.center) <= row_limit * row_limit
			)


## Creates the overhead entrance banner [Label3D] for a zone.
func _create_zone_banner(zone_name: String, item_count: int) -> Label3D:
	var label: Label3D = Label3D.new()
	label.name = "ZoneBanner"
	label.text = "%s (%d)" % [zone_name.to_upper(), item_count]
	label.font_size = 96
	label.pixel_size = 0.015
	label.outline_size = 14
	label.modulate = Color(1.0, 0.94, 0.72, 1.0)
	label.shaded = false
	label.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	return label


## Creates the per-asset callout [Label3D] displaying filename and relative path.
func _create_asset_label(asset_path: String) -> Label3D:
	var file_name: String = asset_path.get_file().get_basename()
	var rel_path: String = asset_path.trim_prefix("res://")
	var label: Label3D = Label3D.new()
	label.name = "AssetLabel"
	label.text = "%s\n%s" % [file_name, rel_path]
	label.font_size = 24
	label.pixel_size = 0.005
	label.outline_size = 6
	label.modulate = Color(0.95, 0.97, 1.0, 1.0)
	label.shaded = false
	label.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	label.visibility_range_end = LABEL_VISIBILITY_END
	return label


## Finds the first animation name containing `"idle"` on [param anim_player].
static func _find_idle_animation(anim_player: AnimationPlayer) -> StringName:
	var anim_list: PackedStringArray = anim_player.get_animation_list()
	for anim_name: String in anim_list:
		if anim_name.to_lower().contains("idle"):
			return StringName(anim_name)
	return &""


## Computes [param target]'s transform relative to [param ancestor] without requiring tree entry.
static func _get_relative_transform(ancestor: Node3D, target: Node3D) -> Transform3D:
	var rel: Transform3D = Transform3D.IDENTITY
	var cursor: Node = target
	while cursor != null and cursor != ancestor:
		if cursor is Node3D:
			var cursor_3d: Node3D = cursor as Node3D
			rel = cursor_3d.transform * rel
		cursor = cursor.get_parent()
	return rel
