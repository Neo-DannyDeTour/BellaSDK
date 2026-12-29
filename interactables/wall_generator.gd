@tool
## Generator socket with articulated claw that accepts a charged cell to power targets.
class_name WallGenerator
extends EnergyCellClawStation

# --------------------------------------
# SIGNALS
# --------------------------------------
## Emitted when an [EnergyCell] is successfully inserted.
signal cell_inserted(cell: EnergyCell)

## Emitted when an [EnergyCell] is removed from the generator.
signal cell_ejected(cell: EnergyCell)

# --------------------------------------
# CONSTANTS
# --------------------------------------
## Pre-allocated shader uniform name for indicator LED color.
const PARAM_LED_COLOR: StringName = &"led_color"
## Pre-allocated shader uniform name for indicator LED blink speed.
const PARAM_BLINK_SPEED: StringName = &"blink_speed"
## Pre-allocated shader uniform name for indicator LED emission intensity.
const PARAM_INTENSITY: StringName = &"intensity"
## Blink frequency in radians per second when generator is empty or depleted.
const RED_BLINK_SPEED: float = 8.0
## Node name used when auto-creating the persistent state indicator badge.
const STATE_INDICATOR_NODE_NAME: String = StateIndicatorBadge.DEFAULT_NODE_NAME
## Persistent non-color symbol text displayed when a charged cell powers the generator.
const STATE_TEXT_ONLINE: String = "[+] ONLINE"
## Persistent non-color symbol text displayed when a depleted cell is slotted.
const STATE_TEXT_DEPLETED: String = "[!] DEPLETED"
## Persistent non-color symbol text displayed when no cell is slotted.
const STATE_TEXT_EMPTY: String = "[ ] EMPTY"
## Default local offset placing the persistent badge cleanly above [member status_label].
const STATE_BADGE_OFFSET: Vector3 = Vector3(0.0, 1.24, 0.35)

# --------------------------------------
# EXPORTS
# --------------------------------------
@export_category("Transmitter")
## Targets powered by the generator. Forwarded to [OutputTransmitter3D].
@export var transmitter_targets: Array[Node3D] = []:
	set(value):
		transmitter_targets = value
		if not is_instance_valid(transmitter):
			transmitter = get_node_or_null("OutputTransmitter3D") as OutputTransmitter3D
		if is_instance_valid(transmitter):
			transmitter.targets = value

@export_category("Configuration")
## Cooldown duration in seconds before cell can re-enter after pickup.
@export var reinsertion_cooldown: float = 1.0

@export_category("Components")
## The [Marker3D] socket where the energy cell rests inside.
@export var socket_marker: Marker3D

## The [Area3D] detection zone for inserting cells.
@export var socket_area: Area3D

## The [OutputTransmitter3D] controlling target actor power.
@export var transmitter: OutputTransmitter3D

## Persistent high-contrast label displaying non-color online/depleted/empty symbols.
@export var state_indicator_label: Label3D = null

@export_category("Materials")
## Emissive LED shader material applied to indicator bulbs.
@export var led_material: ShaderMaterial

# --------------------------------------
# PUBLIC VARIABLES
# --------------------------------------
## The currently slotted [EnergyCell] powering the generator.
var current_cell: EnergyCell = null

# --------------------------------------
# PRIVATE VARIABLES
# --------------------------------------
var _is_animating: bool = false
var _is_reinsert_locked: bool = false
var _red_led: MeshInstance3D = null
var _green_led: MeshInstance3D = null
var _reinsertion_timer: Timer = null
var _pending_released_cell: EnergyCell = null


# --------------------------------------
# LIFECYCLE METHODS
# --------------------------------------
## Sets up transmitter targets, claw rig, materials, and signal connections.
func _ready() -> void:
	if not is_instance_valid(transmitter):
		transmitter = get_node_or_null("OutputTransmitter3D") as OutputTransmitter3D
	if is_instance_valid(transmitter):
		transmitter.targets = transmitter_targets

	if Engine.is_editor_hint():
		return

	set_process(false)
	set_physics_process(false)
	print("WallGenerator: Initializing generator: ", name)
	_cache_nodes()
	_apply_horror_materials()
	_bind_signals()

	if is_instance_valid(status_label):
		status_label.hide()

	_ensure_state_indicator_label()
	_update_label()
	_update_indicator_lights()


## Stops active timers, resets lockout state, and disconnects global listeners on tree exit.
func _exit_tree() -> void:
	super._exit_tree()
	if is_instance_valid(_reinsertion_timer):
		_reinsertion_timer.stop()
	_is_reinsert_locked = false
	_pending_released_cell = null
	if not Engine.is_editor_hint() and is_instance_valid(Events):
		if Events.item_picked_up.is_connected(_on_cell_picked_up):
			Events.item_picked_up.disconnect(_on_cell_picked_up)


# --------------------------------------
# PUBLIC METHODS
# --------------------------------------
## Handles player interaction; retrieves empty cell or docks held cell.
func interact_with(character: CharacterBody3D) -> void:
	print("WallGenerator: interact_with() called by ", character.name)
	if _is_animating:
		return

	if is_instance_valid(current_cell):
		if not current_cell.is_charged and not current_cell.is_locked:
			var player_interact: PlayerInteractionComponent = (
				character.get_node_or_null("PlayerInteractionComponent")
				as PlayerInteractionComponent
			)
			if is_instance_valid(player_interact):
				print("WallGenerator: Ejecting uncharged cell to player.")
				player_interact.force_grab_item(current_cell)
		return

	if _is_reinsert_locked:
		return

	var candidate_cell: EnergyCell = _find_held_cell(character)
	if is_instance_valid(candidate_cell):
		insert_cell(candidate_cell)
	else:
		_show_feedback("Find the energy cell")


## Inserts the specified [EnergyCell] into the generator socket using the metal claw.
func insert_cell(cell: EnergyCell) -> void:
	if (
		not is_instance_valid(cell)
		or _is_animating
		or is_instance_valid(current_cell)
		or _is_reinsert_locked
	):
		return

	print("WallGenerator: Slotted cell into generator socket.")
	_is_animating = true
	current_cell = cell

	if cell.is_held:
		cell.drop()

	cell.is_locked = true
	cell.set_deferred(&"freeze", true)
	cell.linear_velocity = Vector3.ZERO
	cell.angular_velocity = Vector3.ZERO

	if is_instance_valid(socket_area):
		socket_area.set_deferred(&"monitoring", false)

	var base_basis: Basis = (
		socket_marker.global_transform.basis.orthonormalized()
		if is_instance_valid(socket_marker)
		else global_transform.basis.orthonormalized()
	)
	var base_pos: Vector3 = (
		socket_marker.global_position if is_instance_valid(socket_marker) else global_position
	)

	if cell.is_charged:
		_animate_claw_pull_in(
			cell, base_pos, base_basis.get_rotation_quaternion(), _on_charged_cell_seated.bind(cell)
		)
	else:
		_animate_claw_present(cell, base_pos, base_basis, _on_depleted_cell_presented.bind(cell))


# --------------------------------------
# PRIVATE METHODS
# --------------------------------------
## Returns the station log prefix for base claw station handlers.
func _get_station_log_prefix() -> String:
	return "WallGenerator"


## Caches required scene components and articulated claw nodes from the model.
func _cache_nodes() -> void:
	_cache_claw_station_nodes()
	if not is_instance_valid(socket_marker):
		socket_marker = get_node_or_null("SocketMarker") as Marker3D
	if not is_instance_valid(socket_area):
		socket_area = get_node_or_null("SocketArea") as Area3D

	var model: Node = get_node_or_null("Model")
	if not is_instance_valid(model):
		return

	_red_led = model.find_child("RedLED", true, false) as MeshInstance3D
	_green_led = model.find_child("GreenLED", true, false) as MeshInstance3D


## Applies shared rusted steel and LED materials to the imported GLB sub-meshes.
func _apply_horror_materials() -> void:
	_apply_rusted_steel_materials()
	if is_instance_valid(led_material):
		if is_instance_valid(_red_led):
			_red_led.set_surface_override_material(0, led_material)
			_red_led.set_instance_shader_parameter(PARAM_LED_COLOR, Color(0.95, 0.08, 0.08, 1.0))
		if is_instance_valid(_green_led):
			_green_led.set_surface_override_material(0, led_material)
			_green_led.set_instance_shader_parameter(PARAM_LED_COLOR, Color(0.15, 0.95, 0.25, 1.0))


## Connects socket area and interaction focus signals.
func _bind_signals() -> void:
	if is_instance_valid(socket_area):
		Utilities.safe_connect(socket_area.body_entered, _on_socket_area_body_entered)
		Utilities.safe_connect(socket_area.body_exited, _on_socket_area_body_exited)

	_bind_focus_signals()


## Finalizes generator online state once a charged cell is seated.
func _on_charged_cell_seated(cell: EnergyCell) -> void:
	_is_animating = false
	if not is_instance_valid(cell):
		return
	print("WallGenerator: Cell inserted. Energizing system.")
	if is_instance_valid(transmitter):
		transmitter.power_on()
	_update_label()
	_update_indicator_lights()
	cell_inserted.emit(cell)


## Unlocks a presented depleted cell so the player can grab it.
func _on_depleted_cell_presented(cell: EnergyCell) -> void:
	_is_animating = false
	if not is_instance_valid(cell):
		return
	print("WallGenerator: Uncharged cell presented by claw.")
	cell.is_locked = false
	cell.freeze = true
	if is_instance_valid(cell.interact_comp):
		cell.interact_comp.process_mode = Node.PROCESS_MODE_INHERIT
		cell.interact_comp.is_currently_focused = false
	if is_instance_valid(status_label):
		status_label.text = "Cell Depleted - Recharge Required"
	_update_indicator_lights()
	Utilities.safe_connect(Events.item_picked_up, _on_cell_picked_up)


## Triggered when an entity enters the socket detection area.
func _on_socket_area_body_entered(body: Node3D) -> void:
	if _is_animating or is_instance_valid(current_cell) or _is_reinsert_locked:
		return

	if body is EnergyCell:
		print("WallGenerator: Detected cell in proximity: ", body.name)
		insert_cell(body as EnergyCell)


## Triggered when an entity exits socket trigger bounds.
func _on_socket_area_body_exited(body: Node3D) -> void:
	if body is EnergyCell:
		print("WallGenerator: Cell cleared socket trigger bounds: ", body.name)


## Clears tracking state, retracts claw, and initiates lockout when retrieved.
func _on_cell_picked_up(item: PickableObject, _holder: Node3D) -> void:
	if item == current_cell:
		print("WallGenerator: Empty cell retrieved. Locking reinsertion.")
		var released_cell: EnergyCell = current_cell
		current_cell = null
		_is_reinsert_locked = true
		_retract_claw_to_rest()
		_update_label()
		_update_indicator_lights()
		cell_ejected.emit(released_cell)

		if Events.item_picked_up.is_connected(_on_cell_picked_up):
			Events.item_picked_up.disconnect(_on_cell_picked_up)

		_pending_released_cell = released_cell
		if is_inside_tree() and not is_queued_for_deletion():
			var timer: Timer = _ensure_reinsertion_timer()
			timer.start(maxf(reinsertion_cooldown, 0.001))
		else:
			_is_reinsert_locked = false
			_pending_released_cell = null


## Lazily creates and attaches the one-shot child [Timer] governing reinsertion cooldown.
func _ensure_reinsertion_timer() -> Timer:
	if not is_instance_valid(_reinsertion_timer):
		_reinsertion_timer = Timer.new()
		_reinsertion_timer.name = "ReinsertionTimer"
		_reinsertion_timer.one_shot = true
		_reinsertion_timer.process_mode = Node.PROCESS_MODE_ALWAYS
		add_child(_reinsertion_timer)
		Utilities.safe_connect(_reinsertion_timer.timeout, _on_reinsertion_timer_timeout)
	return _reinsertion_timer


## Dispatches cooldown expiration to reinsertion unlock evaluation.
func _on_reinsertion_timer_timeout() -> void:
	_check_reinsertion_unlock(_pending_released_cell)


## Evaluates whether the cell is fully clear of socket bounds.
func _check_reinsertion_unlock(released_cell: EnergyCell) -> void:
	if not is_inside_tree() or is_queued_for_deletion():
		_is_reinsert_locked = false
		_pending_released_cell = null
		return
	print("WallGenerator: Evaluating reinsertion unlock conditions.")
	if not is_instance_valid(socket_area):
		_is_reinsert_locked = false
		_pending_released_cell = null
		return

	if not socket_area.monitoring:
		socket_area.monitoring = true

	if is_instance_valid(released_cell) and socket_area.overlaps_body(released_cell):
		print("WallGenerator: Cell still inside socket. Extending cooldown.")
		_pending_released_cell = released_cell
		if is_inside_tree() and not is_queued_for_deletion():
			var timer: Timer = _ensure_reinsertion_timer()
			timer.start(0.2)
		return

	print("WallGenerator: Reinsertion unlocked. Socket receptive.")
	_is_reinsert_locked = false
	_pending_released_cell = null


## Updates the floating [Label3D] text based on current state.
func _update_label() -> void:
	_update_state_indicator()
	if not is_instance_valid(status_label):
		return

	if is_instance_valid(current_cell):
		if current_cell.is_charged:
			status_label.text = "Generator Active (Online)"
		else:
			status_label.text = "Cell Depleted - Recharge Required"
	else:
		status_label.text = "Insert Energy Cell"


## Updates hood button indicator light emissions; blinks red when empty or depleted.
func _update_indicator_lights() -> void:
	var is_online: bool = is_instance_valid(current_cell) and current_cell.is_charged
	if is_instance_valid(_red_led):
		_red_led.set_instance_shader_parameter(PARAM_INTENSITY, 0.0 if is_online else 3.2)
		_red_led.set_instance_shader_parameter(
			PARAM_BLINK_SPEED, 0.0 if is_online else RED_BLINK_SPEED
		)
	if is_instance_valid(_green_led):
		_green_led.set_instance_shader_parameter(PARAM_INTENSITY, 3.0 if is_online else 0.0)
		_green_led.set_instance_shader_parameter(PARAM_BLINK_SPEED, 0.0)
	_update_state_indicator()


## Resolves or creates the persistent non-color state indicator badge.
func _ensure_state_indicator_label() -> void:
	state_indicator_label = StateIndicatorBadge.ensure_on(
		self, state_indicator_label, STATE_BADGE_OFFSET, STATE_INDICATOR_NODE_NAME
	)


## Updates the persistent non-color state indicator badge regardless of focus or LED blink mode.
func _update_state_indicator() -> void:
	var symbol_text: String = STATE_TEXT_EMPTY
	if is_instance_valid(current_cell):
		symbol_text = STATE_TEXT_ONLINE if current_cell.is_charged else STATE_TEXT_DEPLETED
	StateIndicatorBadge.update_label(state_indicator_label, symbol_text, true)
