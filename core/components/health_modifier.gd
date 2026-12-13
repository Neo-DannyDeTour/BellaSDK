@tool
## Area3D volume modifying health with togglable debug trigger visualizer bounds.
class_name HealthModifier
extends EditorVolumeArea3D

@export_group("Health Modifier")
## The amount of health to modify per tick. Negative deals damage, positive heals.
@export var modify_amount: int = -25

## Time interval in seconds between consecutive health modifications.
@export var tick_interval: float = 1.0

## Internal timer used for scheduling periodic health ticks.
var _tick_timer: Timer

## Maps overlapping physics bodies to their resolved [HealthComponent].
var _health_cache: Dictionary[Node3D, HealthComponent] = {}


## Configures default debug visualizer styling for health modifier volumes.
func _init() -> void:
	trigger_color = Color(0.9, 0.2, 0.2, 0.25)
	outline_color = Color(1.0, 0.3, 0.3, 0.9)
	show_orientation = false
	trigger_text = "HEALTH MODIFIER"


## Initializes visualizer, collision hull, and runtime damage ticking.
func _ready() -> void:
	print("HealthModifier: Initializing health modifier volume at ", name)
	super._ready()

	if Engine.is_editor_hint():
		return

	if not body_entered.is_connected(_on_body_entered):
		body_entered.connect(_on_body_entered)
	if not body_exited.is_connected(_on_body_exited):
		body_exited.connect(_on_body_exited)

	_tick_timer = Timer.new()
	_tick_timer.name = "TickTimer"
	_tick_timer.wait_time = tick_interval
	_tick_timer.autostart = false
	add_child(_tick_timer)
	_tick_timer.timeout.connect(_on_tick_timer_timeout)


## Resolves and caches [HealthComponent] when a body enters the volume.
func _on_body_entered(body: Node3D) -> void:
	print("HealthModifier: Body entered volume -> ", body.name)
	var comp: HealthComponent = _resolve_health_node(body)
	if is_instance_valid(comp):
		_health_cache[body] = comp
	if is_instance_valid(_tick_timer) and _tick_timer.is_stopped():
		_tick_timer.start()


## Clears the body from the health component cache upon exit.
func _on_body_exited(body: Node3D) -> void:
	print("HealthModifier: Body exited volume -> ", body.name)
	_health_cache.erase(body)
	if is_instance_valid(_tick_timer) and get_overlapping_bodies().is_empty():
		_tick_timer.stop()


## Resolves [HealthComponent] on target via direct property or typed search.
func _resolve_health_node(body: Node3D) -> HealthComponent:
	print("HealthModifier: Resolving health component for -> ", body.name)
	if not is_instance_valid(body):
		return null

	if "health_component" in body:
		var comp: Variant = body.get("health_component")
		if comp is HealthComponent:
			var typed_comp: HealthComponent = comp
			return typed_comp

	var direct_path_comp: Node = body.get_node_or_null("Components/HealthComponent")
	if direct_path_comp is HealthComponent:
		var typed_path: HealthComponent = direct_path_comp
		return typed_path

	var child_comp: Node = NodeQuery.find_first_child_of_type(body, HealthComponent)
	if child_comp is HealthComponent:
		var typed_child: HealthComponent = child_comp
		return typed_child

	var comp_folder: Node = body.get_node_or_null("Components")
	if is_instance_valid(comp_folder):
		var folder_comp: Node = NodeQuery.find_first_child_of_type(comp_folder, HealthComponent)
		if folder_comp is HealthComponent:
			var typed_folder: HealthComponent = folder_comp
			return typed_folder

	return null


## Retrieves overlapping bodies within the area. Can be overridden for tests.
func _get_target_bodies() -> Array[Node3D]:
	return get_overlapping_bodies()


## Periodically modifies health on cached and newly resolved overlapping bodies.
func _on_tick_timer_timeout() -> void:
	var bodies: Array[Node3D] = _get_target_bodies()
	if bodies.is_empty():
		if is_instance_valid(_tick_timer):
			_tick_timer.stop()
		return

	for body: Node3D in bodies:
		if not is_instance_valid(body):
			_health_cache.erase(body)
			continue

		var comp: HealthComponent = _health_cache.get(body, null)
		if not is_instance_valid(comp):
			comp = _resolve_health_node(body)
			if is_instance_valid(comp):
				_health_cache[body] = comp
			else:
				continue

		if modify_amount < 0:
			comp.take_damage(absi(modify_amount))
		elif modify_amount > 0:
			comp.heal(modify_amount)
