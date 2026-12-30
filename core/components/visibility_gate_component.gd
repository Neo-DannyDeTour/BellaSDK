## Composable visibility and camera-distance gating component for world entities.
## Resolves or spawns a [VisibleOnScreenNotifier3D] and optionally polls active [Camera3D] distance.
class_name VisibilityGateComponent
extends Node

## Emitted when visibility inside the active camera frustum changes.
signal visibility_changed(on_screen: bool)
## Emitted when effective active state (frustum and optional camera range) changes.
signal active_state_changed(active: bool)

## Optional scene-placed [VisibleOnScreenNotifier3D] bound instead of auto-discovery.
@export var visibility_notifier: VisibleOnScreenNotifier3D = null
## Bounding box applied when spawning a fallback [VisibleOnScreenNotifier3D].
@export var fallback_aabb: AABB = AABB(Vector3(-2.0, -2.0, -2.0), Vector3(4.0, 4.0, 4.0))
## Node name assigned to a generated fallback [VisibleOnScreenNotifier3D].
@export var fallback_notifier_name: StringName = &"VisibilityNotifier"
## When true, spawns a fallback [VisibleOnScreenNotifier3D] if none is found.
@export var allow_create_fallback: bool = true
## When true, initializes [member is_on_screen] to true before the first cull pass.
@export var default_on_screen: bool = false
## Squared camera distance limit for active polling; values <= 0.0 disable distance checks.
@export var max_active_dist_sq: float = 0.0
## Repeating [Timer] interval in seconds for camera distance checks while polling.
@export var dist_check_interval: float = 0.25
## When false, polls active [Camera3D] distance without requiring frustum visibility.
@export var require_on_screen: bool = true

## Optional per-tick squared distance limit provider and force-active override predicate.
var dist_sq_provider: Callable = Callable()
var force_active_predicate: Callable = Callable()

## Whether the tracked bounds are currently considered inside the camera frustum.
var is_on_screen: bool:
	get:
		return _is_on_screen
## Whether the entity is active according to frustum visibility, range, and overrides.
var is_active: bool:
	get:
		return _is_active

var _is_on_screen: bool = false
var _is_active: bool = false
var _notifier: VisibleOnScreenNotifier3D = null
var _dist_timer: Timer = null
var _configured: bool = false
var _polling_enabled: bool = true


## Creates and attaches a [VisibilityGateComponent] to [param owner_node] as an internal child.
static func attach(
	owner_node: Node,
	aabb: AABB = AABB(Vector3(-2.0, -2.0, -2.0), Vector3(4.0, 4.0, 4.0)),
	notifier_name: StringName = &"VisibilityNotifier",
	dist_sq: float = 0.0,
	check_interval: float = 0.25,
	explicit_notifier: VisibleOnScreenNotifier3D = null,
	create_fallback: bool = true,
	start_on_screen: bool = false,
) -> VisibilityGateComponent:
	if not is_instance_valid(owner_node):
		return null
	var resolved: VisibleOnScreenNotifier3D = _resolve_or_spawn_notifier(
		owner_node, explicit_notifier, aabb, notifier_name, create_fallback, false
	)
	var gate: VisibilityGateComponent = VisibilityGateComponent.new()
	gate.name = &"VisibilityGateComponent"
	gate.visibility_notifier = resolved
	gate.fallback_aabb = aabb
	gate.fallback_notifier_name = notifier_name
	gate.max_active_dist_sq = dist_sq
	gate.dist_check_interval = check_interval
	gate.allow_create_fallback = create_fallback
	gate.default_on_screen = start_on_screen
	owner_node.add_child(gate, false, Node.INTERNAL_MODE_BACK)
	return gate


## Creates and attaches a distance-only [VisibilityGateComponent] without a notifier.
static func attach_distance_only(
	owner_node: Node,
	dist_sq: float,
	check_interval: float = 0.25,
	dist_provider: Callable = Callable(),
	force_active: Callable = Callable(),
) -> VisibilityGateComponent:
	if not is_instance_valid(owner_node):
		return null
	var gate: VisibilityGateComponent = VisibilityGateComponent.new()
	gate.name = &"VisibilityGateComponent"
	gate.require_on_screen = false
	gate.max_active_dist_sq = dist_sq
	gate.dist_check_interval = check_interval
	gate.dist_sq_provider = dist_provider
	gate.force_active_predicate = force_active
	owner_node.add_child(gate, false, Node.INTERNAL_MODE_BACK)
	return gate


## Resolves an explicit or child notifier on [param owner_node], or spawns an internal fallback.
static func _resolve_or_spawn_notifier(
	owner_node: Node,
	explicit_notifier: VisibleOnScreenNotifier3D,
	aabb: AABB,
	notifier_name: StringName,
	create_fallback: bool,
	defer_add: bool,
) -> VisibleOnScreenNotifier3D:
	if is_instance_valid(explicit_notifier):
		return explicit_notifier
	if not is_instance_valid(owner_node):
		return null
	var existing: Node = NodeQuery.find_first_child_of_type(owner_node, VisibleOnScreenNotifier3D)
	if existing is VisibleOnScreenNotifier3D:
		return existing as VisibleOnScreenNotifier3D
	if not create_fallback:
		return null
	var spawned: VisibleOnScreenNotifier3D = VisibleOnScreenNotifier3D.new()
	if not notifier_name.is_empty():
		spawned.name = notifier_name
	spawned.aabb = aabb
	if defer_add:
		owner_node.add_child.call_deferred(spawned, false, Node.INTERNAL_MODE_BACK)
	else:
		owner_node.add_child(spawned, false, Node.INTERNAL_MODE_BACK)
	return spawned


## Reconnects notifier and timer signals when re-entering the scene tree after reparenting.
func _enter_tree() -> void:
	if not _configured:
		return
	_connect_signals()
	_sync_timer()


## Resolves notifier, configures optional distance timer, and computes initial gating state.
func _ready() -> void:
	if require_on_screen:
		_notifier = _resolve_or_spawn_notifier(
			get_parent(),
			visibility_notifier,
			fallback_aabb,
			fallback_notifier_name,
			allow_create_fallback,
			true,
		)
	if not require_on_screen or max_active_dist_sq > 0.0 or dist_sq_provider.is_valid():
		_dist_timer = Timer.new()
		_dist_timer.name = &"DistanceCheckTimer"
		_dist_timer.wait_time = maxf(0.01, dist_check_interval)
		_dist_timer.one_shot = false
		_dist_timer.autostart = false
		add_child(_dist_timer, false, Node.INTERNAL_MODE_BACK)
	_connect_signals()

	_is_on_screen = (
		require_on_screen
		and (default_on_screen or (is_instance_valid(_notifier) and _notifier.is_on_screen()))
	)
	_sync_timer()
	_is_active = _compute_active_state()
	_configured = true


## Disconnects notifier and distance-timer signals when leaving the scene tree.
func _exit_tree() -> void:
	if is_instance_valid(_dist_timer):
		_dist_timer.stop()
		if _dist_timer.timeout.is_connected(evaluate_active_state):
			_dist_timer.timeout.disconnect(evaluate_active_state)
	if is_instance_valid(_notifier):
		if _notifier.screen_entered.is_connected(_on_screen_entered):
			_notifier.screen_entered.disconnect(_on_screen_entered)
		if _notifier.screen_exited.is_connected(_on_screen_exited):
			_notifier.screen_exited.disconnect(_on_screen_exited)


## Returns the resolved or generated [VisibleOnScreenNotifier3D], or null if none exists.
func get_notifier() -> VisibleOnScreenNotifier3D:
	return _notifier


## Returns the internal distance-polling [Timer], or null when distance polling is disabled.
func get_distance_timer() -> Timer:
	return _dist_timer


## Stops or resumes the internal distance-polling [Timer].
func set_polling_enabled(enabled: bool) -> void:
	_polling_enabled = enabled
	_sync_timer()


## Updates frustum visibility state, manages distance polling, and emits change signals.
func set_on_screen(on_screen: bool) -> void:
	var changed: bool = _is_on_screen != on_screen
	_is_on_screen = on_screen
	if changed:
		visibility_changed.emit(_is_on_screen)
	if require_on_screen:
		_sync_timer()
	evaluate_active_state()


## Re-evaluates active state from current visibility, overrides, and active [Camera3D] distance.
func evaluate_active_state() -> void:
	_set_active(_compute_active_state())


func _connect_signals() -> void:
	if is_instance_valid(_notifier):
		Utilities.safe_connect(_notifier.screen_entered, _on_screen_entered)
		Utilities.safe_connect(_notifier.screen_exited, _on_screen_exited)
	if is_instance_valid(_dist_timer):
		Utilities.safe_connect(_dist_timer.timeout, evaluate_active_state)


func _on_screen_entered() -> void:
	set_on_screen(true)


func _on_screen_exited() -> void:
	set_on_screen(false)


func _set_active(active: bool) -> void:
	if _is_active == active:
		return
	_is_active = active
	active_state_changed.emit(_is_active)


func _sync_timer() -> void:
	if not is_instance_valid(_dist_timer):
		return
	if _polling_enabled and (not require_on_screen or _is_on_screen) and is_inside_tree():
		if _dist_timer.is_stopped():
			_dist_timer.start()
	else:
		_dist_timer.stop()


func _compute_active_state() -> bool:
	if not is_inside_tree():
		return false
	if force_active_predicate.is_valid() and bool(force_active_predicate.call()):
		return true
	if require_on_screen and not _is_on_screen:
		return false
	if not require_on_screen or max_active_dist_sq > 0.0 or dist_sq_provider.is_valid():
		return _compute_within_range()
	return true


func _compute_within_range() -> bool:
	var limit_sq: float = (
		float(dist_sq_provider.call()) if dist_sq_provider.is_valid() else max_active_dist_sq
	)
	if limit_sq <= 0.0:
		return false
	var owner_3d: Node3D = get_parent() as Node3D
	if not is_instance_valid(owner_3d) or not owner_3d.is_inside_tree():
		return false
	var vp: Viewport = get_viewport()
	var cam: Camera3D = vp.get_camera_3d() if is_instance_valid(vp) else null
	if not is_instance_valid(cam):
		return false
	return owner_3d.global_position.distance_squared_to(cam.global_position) <= limit_sq
