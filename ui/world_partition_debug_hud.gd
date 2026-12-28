## Lightweight debug-only telemetry overlay for [WorldPartitionManager].
class_name WorldPartitionDebugHUD
extends CanvasLayer

## Refresh interval in seconds for telemetry label updates.
const REFRESH_INTERVAL: float = 0.25

## Target [WorldPartitionManager] observed by this HUD.
@export var partition_manager: WorldPartitionManager

## When true, hides automatically in release builds.
@export var debug_only: bool = true

## Label displaying formatted 3D partition telemetry.
var _stats_label: Label = null

## Timer driving low-overhead periodic text refreshes.
var _refresh_timer: Timer = null


## Builds lightweight label UI and starts discrete refresh timer in debug builds.
func _ready() -> void:
	set_process(false)
	set_physics_process(false)
	layer = 90
	if debug_only and not OS.is_debug_build():
		visible = false
		return

	_stats_label = Label.new()
	_stats_label.name = "StatsLabel"
	_stats_label.position = Vector2(16.0, 16.0)
	_stats_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_stats_label)

	_refresh_timer = Timer.new()
	_refresh_timer.name = "RefreshTimer"
	_refresh_timer.wait_time = REFRESH_INTERVAL
	_refresh_timer.one_shot = false
	add_child(_refresh_timer)
	Utilities.safe_connect(_refresh_timer.timeout, _refresh)
	_refresh_timer.start()
	_refresh()


## Disconnects timer signal on tree exit.
func _exit_tree() -> void:
	if is_instance_valid(_refresh_timer) and _refresh_timer.timeout.is_connected(_refresh):
		_refresh_timer.timeout.disconnect(_refresh)


## Pulls live telemetry snapshot from [member partition_manager] and updates label text.
func _refresh() -> void:
	if not is_instance_valid(_stats_label):
		return
	if not is_instance_valid(partition_manager):
		_stats_label.text = "WorldPartition: (unlinked)"
		return
	var s: Dictionary = partition_manager.get_debug_stats()
	var coord: Vector3i = s["grid_coord"] as Vector3i
	var active_c: int = s["active_cells"] as int
	var hlod_c: int = s["active_hlods"] as int
	var inflight: int = s["in_flight_io"] as int
	var queued: int = s["queued_io"] as int
	var unloads: int = s["pending_unloads"] as int
	var attach_ms: float = s["last_attach_ms"] as float
	var detach_ms: float = s["last_detach_ms"] as float
	var deltas: int = s["ledger_deltas"] as int
	_stats_label.text = (
		"WP %s | Act:%d HLOD:%d IO:%d/%d Unl:%d | +%.2fms -%.2fms | Deltas:%d"
		% [str(coord), active_c, hlod_c, inflight, queued, unloads, attach_ms, detach_ms, deltas]
	)
