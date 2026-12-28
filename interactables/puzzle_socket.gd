@tool
## Manages puzzle socket interactions, power transmission states, and dynamic prompts.
class_name PuzzleSocket
extends StaticBody3D

## Emitted when the socket enters an active powered state.
signal socket_powered_on

## Emitted when socket loses power or connection is cut.
signal socket_powered_off

## Visual power states for socket indicator light and non-color badge.
enum PowerVisualState {
	UNPOWERED,
	PLUGGED_UNLINKED,
	ENERGIZED,
}

## Shader instance parameter name controlling the socket border ring mode.
const _PARAM_BORDER_MODE: StringName = &"border_mode"
## Border ring mode for idle power source sockets (clockwise green dot).
const BORDER_MODE_POWER_SOURCE: int = 0
## Border ring mode for unpowered sockets (pulsing amber-yellow bezel).
const BORDER_MODE_UNPOWERED: int = 1
## Border ring mode for energized sockets (static bright green bezel).
const BORDER_MODE_ACTIVATED: int = 2
## Node name used for the editor-only preview.
const PREVIEW_PARTICLES_NAME: String = "EditorPowerSourcePreview"
## Node name used when auto-creating the persistent state indicator label.
const STATE_INDICATOR_NODE_NAME: String = "StateIndicatorLabel"
## Persistent non-color symbol text displayed when the socket is unpowered.
const STATE_TEXT_UNPOWERED: String = "[ ] OFF"
## Persistent non-color symbol text displayed when a plug is inserted without a power link.
const STATE_TEXT_PLUGGED_UNLINKED: String = "[~] NO LINK"
## Persistent non-color symbol text displayed when the socket is energized.
const STATE_TEXT_ENERGIZED: String = "[+] POWER"

@export_group("Socket Settings")

## Determines if socket supplies power to connected plugs.
@export var is_power_source: bool = false:
	set(value):
		is_power_source = value
		if is_inside_tree():
			_update_editor_preview()
			_update_border_ring_visual()

## Requires active power loop to distribute energy.
@export var requires_power_link: bool = false

## Determines if inserted plug can be unplugged.
@export var can_be_unplugged: bool = true

## Reference point marker defining where plug locks.
@export var snap_position: Marker3D

## Light node indicating power connection status.
@export var indicator_light: Light3D

## In-world 3D label displaying interaction prompts.
@export var label: Label3D

## Persistent high-contrast label displaying non-color three-state power symbols.
@export var state_indicator_label: Label3D

## Component handling aim focus and interact triggers.
@export var socket_interact_comp: InteractComponent

## Component handling visual mesh highlight outlining.
@export var highlight_comp: Node

## Trigger area detecting when plug enters or exits.
@export var plug_trigger_area: Area3D

## Emissive bezel ring mesh displaying socket power status.
@export var border_ring_mesh: MeshInstance3D

## Optional override material applied to [member border_ring_mesh].
@export var border_ring_material: Material

## Particle texture displayed in editor for power source.
@export var power_source_texture: Texture2D:
	set(value):
		power_source_texture = value
		if is_inside_tree():
			_update_editor_preview()

@export_category("Connections")

## Transmitter passing logic triggers to targets.
@export var transmitter: OutputTransmitter3D:
	set(value):
		transmitter = value
		if is_inside_tree():
			_sync_transmitter()

## Array of destination nodes receiving power signals.
@export var targets: Array[Node3D] = []:
	set(value):
		targets = value
		if is_inside_tree():
			_sync_transmitter()

## Tracks whether plug is inserted and connected.
var is_powered: bool = false

## Reference to currently inserted plug node.
var current_plug: Node3D = null

## Prevents instant re-insertion right after unplug.
var is_cooling_down: bool = false

## Controls prompt text visibility from player settings.
var _show_text_prompts: bool = true

## Current visual power state driving both indicator light color and non-color symbol text.
var _power_visual_state: PowerVisualState = PowerVisualState.UNPOWERED


## Initializes component listeners and prompt settings.
func _ready() -> void:
	set_process(false)
	set_physics_process(false)
	print("PuzzleSocket: Initializing _ready() lifecycle.")
	_sync_transmitter()

	if not is_instance_valid(label):
		var n_label: Node = get_node_or_null("Label3D")
		label = n_label if n_label is Label3D else null

	if not is_instance_valid(state_indicator_label):
		var n_state_label: Node = get_node_or_null(STATE_INDICATOR_NODE_NAME)
		state_indicator_label = n_state_label if n_state_label is Label3D else null

	if not is_instance_valid(highlight_comp):
		highlight_comp = get_node_or_null("HighlightComponent")

	if not is_instance_valid(snap_position):
		var n_marker: Node = get_node_or_null("Marker3D")
		snap_position = n_marker if n_marker is Marker3D else null

	if not is_instance_valid(indicator_light):
		var n_light: Node = get_node_or_null("OmniLight3D")
		indicator_light = n_light if n_light is Light3D else null

	if not is_instance_valid(plug_trigger_area):
		var n_area: Node = get_node_or_null("PlugTriggerArea")
		plug_trigger_area = n_area if n_area is Area3D else null

	if not is_instance_valid(socket_interact_comp):
		var n_interact: Node = get_node_or_null("InteractComponent")
		socket_interact_comp = (n_interact if n_interact is InteractComponent else null)

	if not is_instance_valid(border_ring_mesh):
		var n_ring: Node = get_node_or_null("Model/BorderRingMesh")
		border_ring_mesh = n_ring if n_ring is MeshInstance3D else null

	if is_instance_valid(border_ring_mesh) and is_instance_valid(border_ring_material):
		border_ring_mesh.material_override = border_ring_material

	if is_instance_valid(label):
		label.hide()

	if Engine.is_editor_hint():
		_update_editor_preview()
		_update_border_ring_visual()
		return

	_remove_editor_preview()
	_ensure_state_indicator_label()
	_set_power_visual_state(PowerVisualState.UNPOWERED)

	if is_instance_valid(plug_trigger_area):
		plug_trigger_area.body_entered.connect(_on_body_entered)
		plug_trigger_area.body_exited.connect(_on_body_exited)
	else:
		print("PuzzleSocket: No PlugTriggerArea child node detected.")

	if is_instance_valid(GlobalSettings) and GlobalSettings.has_method(&"get_setting"):
		var raw_setting: Variant = GlobalSettings.call(
			&"get_setting", "Gameplay", "show_item_prompts", true
		)
		_show_text_prompts = raw_setting if raw_setting is bool else true

	if is_instance_valid(Events):
		if not Events.item_prompts_toggled.is_connected(_on_item_prompts_toggled):
			Events.item_prompts_toggled.connect(_on_item_prompts_toggled)

	if is_instance_valid(socket_interact_comp):
		print("PuzzleSocket: Binding signals to InteractComponent.")
		if not socket_interact_comp.interacted.is_connected(_on_socket_interacted):
			socket_interact_comp.interacted.connect(_on_socket_interacted)
		if not socket_interact_comp.focused.is_connected(_on_socket_focused):
			socket_interact_comp.focused.connect(_on_socket_focused)
		if not socket_interact_comp.unfocused.is_connected(_on_socket_unfocused):
			socket_interact_comp.unfocused.connect(_on_socket_unfocused)
	else:
		print("PuzzleSocket: No InteractComponent attached to ", name)


## Disconnects global event bus listeners and resets cooldown on tree exit.
func _exit_tree() -> void:
	is_cooling_down = false
	if (
		not Engine.is_editor_hint()
		and is_instance_valid(Events)
		and Events.item_prompts_toggled.is_connected(_on_item_prompts_toggled)
	):
		Events.item_prompts_toggled.disconnect(_on_item_prompts_toggled)


## Safely propagates target array to transmitter.
func _sync_transmitter() -> void:
	if not is_inside_tree() or not is_node_ready():
		return
	if is_instance_valid(transmitter):
		transmitter.targets = targets


## Manages editor-only lightning preview instance.
func _update_editor_preview() -> void:
	if not Engine.is_editor_hint() or not is_inside_tree():
		return

	var existing_preview: GPUParticles3D = (
		get_node_or_null(PREVIEW_PARTICLES_NAME) as GPUParticles3D
	)

	if is_power_source:
		if not is_instance_valid(existing_preview):
			var particles: GPUParticles3D = _build_lightning_particles()
			particles.name = PREVIEW_PARTICLES_NAME
			add_child(particles)
			if is_instance_valid(snap_position):
				particles.position = snap_position.position
		else:
			existing_preview.emitting = true
			existing_preview.visible = true
	elif is_instance_valid(existing_preview):
		existing_preview.queue_free()


## Cleans up editor preview nodes from runtime.
func _remove_editor_preview() -> void:
	var existing_preview: Node = get_node_or_null(PREVIEW_PARTICLES_NAME)
	if is_instance_valid(existing_preview):
		existing_preview.queue_free()


## Constructs procedural electric spark particles.
func _build_lightning_particles() -> GPUParticles3D:
	var particles: GPUParticles3D = GPUParticles3D.new()
	var particle_mat: ParticleProcessMaterial = ParticleProcessMaterial.new()

	particle_mat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	particle_mat.emission_sphere_radius = 0.22
	particle_mat.direction = Vector3.UP
	particle_mat.spread = 180.0
	particle_mat.initial_velocity_min = 0.4
	particle_mat.initial_velocity_max = 1.0
	particle_mat.gravity = Vector3.ZERO
	particle_mat.scale_min = 0.8
	particle_mat.scale_max = 1.2

	var quad_mesh: QuadMesh = QuadMesh.new()
	quad_mesh.size = Vector2(0.12, 0.30)

	var draw_mat: StandardMaterial3D = StandardMaterial3D.new()
	draw_mat.shading_mode = StandardMaterial3D.SHADING_MODE_UNSHADED
	draw_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	draw_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	draw_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	draw_mat.no_depth_test = true
	draw_mat.albedo_color = Color.WHITE

	if is_instance_valid(power_source_texture):
		draw_mat.albedo_texture = power_source_texture

	quad_mesh.material = draw_mat

	particles.amount = 4
	particles.lifetime = 0.35
	particles.speed_scale = 0.5
	particles.explosiveness = 0.1
	particles.process_material = particle_mat
	particles.draw_pass_1 = quad_mesh
	return particles


## Extracts plug and transfers it into player hands.
func _on_socket_interacted(character: CharacterBody3D) -> void:
	print("Socket: Player interacted with socket.")
	if not is_powered or not can_be_unplugged:
		return

	var released_plug: Node3D = current_plug
	unplug()

	if is_instance_valid(released_plug) and released_plug.has_method("pick_up"):
		var raw_hold: Variant = character.get("hold_position")
		var player_hand_marker: Marker3D = raw_hold if raw_hold is Marker3D else null

		if is_instance_valid(player_hand_marker):
			character.set("held_object", released_plug)

			if released_plug is RigidBody3D:
				var rb_plug: RigidBody3D = released_plug if released_plug is RigidBody3D else null
				PhysicsServer3D.body_set_state(
					rb_plug.get_rid(),
					PhysicsServer3D.BODY_STATE_TRANSFORM,
					player_hand_marker.global_transform
				)
				rb_plug.linear_velocity = Vector3.ZERO
				rb_plug.angular_velocity = Vector3.ZERO

			released_plug.call("pick_up", player_hand_marker, character)
			_on_socket_unfocused()
		else:
			print("Socket: No hold_position found on Player.")


## Direct interact method fallback invoked by scanner.
func interact_with(character: CharacterBody3D) -> void:
	print("Socket: interact_with fallback called by character.")
	_on_socket_interacted(character)


## Detects compatible plug entering trigger zone.
func _on_body_entered(body: Node3D) -> void:
	if not is_powered and body.is_in_group("plug") and not is_cooling_down:
		plug_in(body)


## Detects when active plug leaves trigger boundary.
func _on_body_exited(body: Node3D) -> void:
	if is_powered and body == current_plug:
		unplug()


## Connects plug, handles forced drop, and updates power.
func plug_in(plug: Node3D) -> void:
	print("Socket: Plugging in ", plug.name)
	if plug.has_method("drop") and plug.get("is_held") == true:
		print("Socket: Plug is currently held. Forcing drop.")
		plug.call("drop")

	is_powered = true
	current_plug = plug

	_trigger_delayed_snap(plug)

	if not can_be_unplugged:
		if "is_locked" in plug:
			plug.set("is_locked", true)

	if is_instance_valid(socket_interact_comp):
		if socket_interact_comp.get("is_currently_focused") == true:
			_on_socket_focused()

	if plug is TetheredPlug:
		var tethered_plug: TetheredPlug = plug as TetheredPlug
		if not tethered_plug.power_state_changed.is_connected(_on_plug_power_changed):
			tethered_plug.power_state_changed.connect(_on_plug_power_changed)

	if is_power_source:
		_set_power_visual_state(PowerVisualState.ENERGIZED)
		if plug.has_method("set_power_state"):
			plug.call("set_power_state", true)
	else:
		if _requires_energized_plug(plug):
			if plug.get("is_energized") == true:
				_set_power_visual_state(PowerVisualState.ENERGIZED)
				_energize_targets()
			else:
				_set_power_visual_state(PowerVisualState.PLUGGED_UNLINKED)
		else:
			_set_power_visual_state(PowerVisualState.ENERGIZED)
			_energize_targets()


## Waits for physics frame before aligning plug.
func _trigger_delayed_snap(plug: Node3D) -> void:
	if not is_inside_tree() or is_queued_for_deletion():
		return
	print("Socket: Awaiting physics frame to guarantee clean state.")
	await get_tree().physics_frame
	if not is_instance_valid(self) or not is_inside_tree() or is_queued_for_deletion():
		return

	if is_instance_valid(plug) and is_powered:
		_snap_and_freeze_plug(plug)


## Detaches current plug and resets circuit outputs.
func unplug() -> void:
	print("Socket: Unplug sequence initiated.")
	if not can_be_unplugged or not is_powered:
		return

	if is_instance_valid(current_plug):
		if is_power_source:
			if current_plug.has_method("set_power_state"):
				current_plug.call("set_power_state", false)
		else:
			if _requires_energized_plug(current_plug):
				if current_plug.get("is_energized") == true:
					_deenergize_targets()
			else:
				_deenergize_targets()

		if current_plug is TetheredPlug:
			var tethered_plug: TetheredPlug = current_plug as TetheredPlug
			if tethered_plug.power_state_changed.is_connected(_on_plug_power_changed):
				tethered_plug.power_state_changed.disconnect(_on_plug_power_changed)

	is_powered = false
	if is_inside_tree() and not is_queued_for_deletion():
		is_cooling_down = true
		get_tree().create_timer(1.0, false).timeout.connect(
			func() -> void:
				if not is_instance_valid(self) or not is_inside_tree() or is_queued_for_deletion():
					return
				is_cooling_down = false,
			Object.CONNECT_ONE_SHOT
		)
	else:
		is_cooling_down = false

	if current_plug is RigidBody3D:
		var rb_plug: RigidBody3D = current_plug as RigidBody3D
		rb_plug.set_deferred(&"freeze", false)
		if "is_locked" in rb_plug:
			rb_plug.set("is_locked", false)

	current_plug = null
	_set_power_visual_state(PowerVisualState.UNPOWERED)


## Displays context prompts and enables highlight.
func _on_socket_focused() -> void:
	print("Socket: _on_socket_focused() called.")
	if is_instance_valid(highlight_comp) and highlight_comp.has_method("set_highlighted"):
		highlight_comp.call("set_highlighted", true)

	if not is_instance_valid(label):
		print("Socket: Label node reference is NULL.")
		return

	var key_name: String = "E"
	var input_helper: Node = get_node_or_null("/root/InputHelper") if is_inside_tree() else null
	if is_instance_valid(input_helper) and input_helper.has_method(&"get_action_key_label"):
		key_name = str(input_helper.call(&"get_action_key_label", &"interact", "E"))

	var speech_text: String = ""

	if is_powered and can_be_unplugged:
		label.text = tr("Unplug [%s]") % key_name
		speech_text = label.text
	elif not is_powered:
		label.text = tr("Find the plug")
		speech_text = label.text
	else:
		label.text = ""

	print("Socket: Label text set to: '", label.text, "'")

	if _show_text_prompts and not label.text.is_empty():
		label.show()
	else:
		label.hide()

	if is_instance_valid(Events) and not speech_text.is_empty():
		print("Socket: Broadcasting object_focused prompt to TTSandy.")
		Events.object_focused.emit(speech_text, self)


## Hides prompt label and disables highlight on unfocus.
func _on_socket_unfocused() -> void:
	print("Socket: _on_socket_unfocused() called.")
	if is_instance_valid(highlight_comp) and highlight_comp.has_method("set_highlighted"):
		highlight_comp.call("set_highlighted", false)

	if is_instance_valid(label):
		label.hide()


## Synchronizes prompt visibility when toggled in menu.
func _on_item_prompts_toggled(enabled: bool) -> void:
	print("Socket: Item prompt visibility updated -> ", enabled)
	_show_text_prompts = enabled
	if not _show_text_prompts and is_instance_valid(label):
		label.hide()


## Returns true when [param plug] must already carry power to energize this socket.
func _requires_energized_plug(plug: Node3D) -> bool:
	if requires_power_link:
		return true
	if plug is TetheredPlug and is_instance_valid((plug as TetheredPlug).partner_plug):
		return true
	return false


## Reacts to power state modifications emitted by plug.
func _on_plug_power_changed(has_power: bool) -> void:
	if not is_power_source and is_powered and _requires_energized_plug(current_plug):
		if has_power:
			_set_power_visual_state(PowerVisualState.ENERGIZED)
			_energize_targets()
		else:
			_set_power_visual_state(PowerVisualState.PLUGGED_UNLINKED)
			_deenergize_targets()


## Returns the current visual power state of this socket.
func get_power_visual_state() -> PowerVisualState:
	return _power_visual_state


## Resolves or creates the persistent non-color three-state indicator label.
func _ensure_state_indicator_label() -> void:
	if is_instance_valid(state_indicator_label):
		return
	var existing: Node = get_node_or_null(STATE_INDICATOR_NODE_NAME)
	if existing is Label3D:
		state_indicator_label = existing as Label3D
		return
	var indicator: Label3D = Label3D.new()
	indicator.name = STATE_INDICATOR_NODE_NAME
	indicator.position = Vector3(0.0, 0.52, 0.12)
	indicator.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	indicator.double_sided = false
	indicator.no_depth_test = true
	indicator.pixel_size = 0.004
	indicator.font_size = 36
	indicator.outline_size = 12
	indicator.outline_modulate = Color.BLACK
	indicator.modulate = Color.WHITE
	add_child(indicator)
	state_indicator_label = indicator


## Updates both the indicator light color and the persistent non-color state symbol.
func _set_power_visual_state(state: PowerVisualState) -> void:
	_power_visual_state = state
	var light_color: Color = Color.RED
	var symbol_text: String = STATE_TEXT_UNPOWERED
	match state:
		PowerVisualState.UNPOWERED:
			light_color = Color.RED
			symbol_text = STATE_TEXT_UNPOWERED
		PowerVisualState.PLUGGED_UNLINKED:
			light_color = Color.YELLOW
			symbol_text = STATE_TEXT_PLUGGED_UNLINKED
		PowerVisualState.ENERGIZED:
			light_color = Color.GREEN
			symbol_text = STATE_TEXT_ENERGIZED

	if is_instance_valid(indicator_light):
		indicator_light.visible = true
		indicator_light.light_color = light_color

	if is_instance_valid(state_indicator_label):
		state_indicator_label.visible = true
		state_indicator_label.modulate = Color.WHITE
		state_indicator_label.text = symbol_text

	_update_border_ring_visual()


## Updates the shader instance parameter on [member border_ring_mesh].
func _update_border_ring_visual() -> void:
	if not is_instance_valid(border_ring_mesh):
		return
	var mode: int = BORDER_MODE_UNPOWERED
	if _power_visual_state == PowerVisualState.ENERGIZED:
		mode = BORDER_MODE_ACTIVATED
	elif is_power_source:
		mode = BORDER_MODE_POWER_SOURCE
	border_ring_mesh.set_instance_shader_parameter(_PARAM_BORDER_MODE, mode)


## Broadcasts power-on signal and notifies transmitter.
func _energize_targets() -> void:
	print("Socket: Energizing targets via Transmitter.")
	socket_powered_on.emit()
	if is_instance_valid(transmitter):
		transmitter.power_on()
	else:
		print("Socket: No OutputTransmitter3D assigned.")


## Broadcasts power-off signal and notifies transmitter.
func _deenergize_targets() -> void:
	print("Socket: De-energizing targets via Transmitter.")
	socket_powered_off.emit()
	if is_instance_valid(transmitter):
		transmitter.power_off()
	else:
		print("Socket: No OutputTransmitter3D assigned.")


## Freezes and locks plug transform to snap position.
func _snap_and_freeze_plug(plug: Node3D) -> void:
	print("Socket: Snapping and freezing plug to exact center.")
	if not is_instance_valid(plug) or not is_instance_valid(snap_position):
		return

	var target_transform: Transform3D = snap_position.global_transform

	var raw_marker: Variant = plug.get("snap_marker")
	if raw_marker is Marker3D and is_instance_valid(raw_marker):
		var marker: Marker3D = raw_marker as Marker3D
		target_transform = (target_transform * marker.transform.affine_inverse())

	if plug is RigidBody3D:
		var rb_plug: RigidBody3D = plug as RigidBody3D
		rb_plug.linear_velocity = Vector3.ZERO
		rb_plug.angular_velocity = Vector3.ZERO

		PhysicsServer3D.body_set_state(
			rb_plug.get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM, target_transform
		)

		rb_plug.global_transform = target_transform
		rb_plug.freeze = true
	else:
		plug.global_transform = target_transform
