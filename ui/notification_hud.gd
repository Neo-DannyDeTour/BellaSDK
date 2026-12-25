## Manages on-screen warning messages, contextual prompts, and note reading overlays.
class_name NotificationHUD
extends Control

## Path to the optional texture displayed at the center of a wolf claw attack target.
const CLAW_ATTACK_TEXTURE_PATH: String = "res://assets/images/claw_attack_UI.png"
## Shader resource rendering the animated fire outline around the claw mark.
const CLAW_FIRE_SHADER: Shader = preload("res://ui/claw_fire_outline.gdshader")

@export_category("Vault Prompt Settings")
## Display size for the Kenney jump prompt icon widget.
@export var prompt_size: Vector2 = Vector2(64.0, 64.0)
## Vertical pixel offset positioning the prompt below the center crosshair.
@export var center_dot_offset_y: float = 40.0
## Display size for the wolf claw attack target mark widget.
@export var claw_mark_size: Vector2 = Vector2(128.0, 128.0)

## Container used to control warning label opacity and layout position.
@onready var warning_container: Control = $WarningContainer
## Label displaying temporary hint or warning text to the player.
@onready var warning_label: Label = $WarningContainer/WarningLabel
## Container for the note reading screen dimming and text presentation.
@onready var note_overlay_ui: CanvasLayer = $NoteOverlayUI
## Rich text label displaying the formatted note content.
@onready var note_text_label: RichTextLabel = $NoteOverlayUI/NoteText
## Dynamic parent container holding the vault prompt icon.
@onready var vault_prompt_container: Control = $VaultPromptContainer
## Texture display node holding the Kenney jump keybind icon.
@onready var vault_key_icon: TextureRect = $VaultPromptContainer/VaultKeyIcon

## Animates visibility fade transitions for warning banners.
var warning_tween: Tween
## Animates visibility fade transitions for the vault prompt.
var vault_prompt_tween: Tween
## Animates visibility fade transitions for the claw mark overlay.
var claw_mark_tween: Tween
## Dynamic container holding the wolf claw mark icon over targeted enemies.
var claw_mark_container: Control = null
## TextureRect rendering claw_attack_UI.png with fire outline shader.
var claw_mark_icon: TextureRect = null
## Target 2D screen coordinate actively interpolated by the prompt container.
var _target_prompt_pos: Vector2 = Vector2.ZERO
## World coordinate of the active ledge target edge.
var _target_world_pos: Vector3 = Vector3.ZERO
## Tracks whether a vault ledge is currently available.
var _is_vault_available: bool = false
## Tracks whether the prompt widget is currently faded in.
var _is_prompt_showing: bool = false
## Tracks whether the player is currently holding an object.
var _is_holding_item: bool = false
## World coordinate of the active wolf claw target center.
var _claw_target_world_pos: Vector3 = Vector3.ZERO
## Tracks whether a wolf claw target is currently locked.
var _is_claw_target_available: bool = false
## Tracks whether the wolf claw mark widget is currently visible.
var _is_claw_mark_showing: bool = false


## Initializes UI components and binds global bus listeners.
func _ready() -> void:
	print("NotificationHUD: _ready() called. Initializing UI.")
	set_process(false)
	if is_instance_valid(note_overlay_ui):
		note_overlay_ui.hide()

	if is_instance_valid(warning_label):
		warning_label.modulate.a = 0.0
		warning_label.add_theme_color_override("font_outline_color", Color.BLACK)
		warning_label.add_theme_constant_override("outline_size", 12)

	if is_instance_valid(vault_prompt_container):
		vault_prompt_container.top_level = true
		vault_prompt_container.custom_minimum_size = prompt_size
		vault_prompt_container.size = prompt_size
		vault_prompt_container.pivot_offset = prompt_size * 0.5
		vault_prompt_container.modulate.a = 0.0
		vault_prompt_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_update_vault_key_icon()

	_setup_claw_mark_ui()
	_connect_signals()


## Disconnects global [Events] signals when removed from the scene tree.
func _exit_tree() -> void:
	if not is_instance_valid(Events):
		return
	if Events.hint_requested.is_connected(show_warning_message):
		Events.hint_requested.disconnect(show_warning_message)
	if Events.note_opened.is_connected(_on_note_opened):
		Events.note_opened.disconnect(_on_note_opened)
	if Events.note_closed.is_connected(_on_note_closed):
		Events.note_closed.disconnect(_on_note_closed)
	if Events.vault_prompt_updated.is_connected(_on_vault_prompt_updated):
		Events.vault_prompt_updated.disconnect(_on_vault_prompt_updated)
	if Events.held_item_changed.is_connected(_on_held_item_changed):
		Events.held_item_changed.disconnect(_on_held_item_changed)
	if (
		Events.has_signal(&"claw_target_updated")
		and Events.claw_target_updated.is_connected(_on_claw_target_updated)
	):
		Events.claw_target_updated.disconnect(_on_claw_target_updated)
	var helper: Node = _resolve_input_helper()
	if is_instance_valid(helper) and helper.has_signal(&"active_device_changed"):
		if Signal(helper, &"active_device_changed").is_connected(_on_active_device_changed):
			Signal(helper, &"active_device_changed").disconnect(_on_active_device_changed)
	if is_instance_valid(helper) and helper.has_signal(&"controller_family_changed"):
		if Signal(helper, &"controller_family_changed").is_connected(_on_controller_family_changed):
			Signal(helper, &"controller_family_changed").disconnect(_on_controller_family_changed)


## Interpolates prompt position across 2D viewport coordinates.
## [param delta] Elapsed frame delta time in seconds.
func _process(delta: float) -> void:
	_process_claw_mark()

	if not _is_prompt_showing and not _is_vault_available:
		return
	if not is_instance_valid(vault_prompt_container):
		return

	var viewport_size: Vector2 = get_viewport_rect().size
	var icon_size: Vector2 = vault_prompt_container.size
	var resting_pos: Vector2 = Vector2(
		(viewport_size.x - icon_size.x) * 0.5,
		((viewport_size.y - icon_size.y) * 0.5) + center_dot_offset_y
	)

	var camera: Camera3D = get_viewport().get_camera_3d()
	if is_instance_valid(camera) and _target_world_pos != Vector3.ZERO:
		var is_behind: bool = camera.is_position_behind(_target_world_pos)
		var screen_2d: Vector2 = camera.unproject_position(_target_world_pos)
		var is_on_screen: bool = not is_behind and get_viewport_rect().has_point(screen_2d)

		if is_on_screen:
			_target_prompt_pos = screen_2d - (icon_size * 0.5)
		else:
			_target_prompt_pos = resting_pos
	else:
		_target_prompt_pos = resting_pos

	vault_prompt_container.global_position = (vault_prompt_container.global_position.lerp(
		_target_prompt_pos, delta * 20.0
	))


## Binds notification and prompt events from the global [Events] bus.
func _connect_signals() -> void:
	print("NotificationHUD: Connecting global event bus signals.")
	if not Events.hint_requested.is_connected(show_warning_message):
		Events.hint_requested.connect(show_warning_message)
	if not Events.note_opened.is_connected(_on_note_opened):
		Events.note_opened.connect(_on_note_opened)
	if not Events.note_closed.is_connected(_on_note_closed):
		Events.note_closed.connect(_on_note_closed)
	if not Events.vault_prompt_updated.is_connected(_on_vault_prompt_updated):
		Events.vault_prompt_updated.connect(_on_vault_prompt_updated)
	if not Events.held_item_changed.is_connected(_on_held_item_changed):
		Events.held_item_changed.connect(_on_held_item_changed)
	if (
		Events.has_signal(&"claw_target_updated")
		and not Events.claw_target_updated.is_connected(_on_claw_target_updated)
	):
		Events.claw_target_updated.connect(_on_claw_target_updated)
	var helper: Node = _resolve_input_helper()
	if is_instance_valid(helper) and helper.has_signal(&"active_device_changed"):
		if not Signal(helper, &"active_device_changed").is_connected(_on_active_device_changed):
			Signal(helper, &"active_device_changed").connect(_on_active_device_changed)
	if is_instance_valid(helper) and helper.has_signal(&"controller_family_changed"):
		if not Signal(helper, &"controller_family_changed").is_connected(
			_on_controller_family_changed
		):
			Signal(helper, &"controller_family_changed").connect(_on_controller_family_changed)


## Builds the wolf claw attack mark UI overlay with fire outline shader.
func _setup_claw_mark_ui() -> void:
	claw_mark_container = get_node_or_null("ClawMarkContainer") as Control
	if not is_instance_valid(claw_mark_container):
		claw_mark_container = Control.new()
		claw_mark_container.name = "ClawMarkContainer"
		add_child(claw_mark_container)

	claw_mark_container.top_level = true
	claw_mark_container.custom_minimum_size = claw_mark_size
	claw_mark_container.size = claw_mark_size
	claw_mark_container.pivot_offset = claw_mark_size * 0.5
	claw_mark_container.modulate.a = 0.0
	claw_mark_container.visible = false
	claw_mark_container.mouse_filter = Control.MOUSE_FILTER_IGNORE

	claw_mark_icon = claw_mark_container.get_node_or_null("ClawMarkIcon") as TextureRect
	if not is_instance_valid(claw_mark_icon):
		claw_mark_icon = TextureRect.new()
		claw_mark_icon.name = "ClawMarkIcon"
		claw_mark_container.add_child(claw_mark_icon)

	claw_mark_icon.set_anchors_preset(Control.PRESET_FULL_RECT)
	claw_mark_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	claw_mark_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	claw_mark_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	claw_mark_icon.texture = AssetResolver.get_texture(
		CLAW_ATTACK_TEXTURE_PATH, &"ui_textures", Color(1.0, 0.25, 0.15, 0.85), Vector2i(64, 64)
	)

	var fire_mat: ShaderMaterial = ShaderMaterial.new()
	fire_mat.shader = CLAW_FIRE_SHADER
	claw_mark_icon.material = fire_mat


## Updates 2D screen position of the claw mark over the locked enemy center.
func _process_claw_mark() -> void:
	if not _is_claw_mark_showing and not _is_claw_target_available:
		return
	if not is_instance_valid(claw_mark_container):
		return

	var camera: Camera3D = get_viewport().get_camera_3d()
	if is_instance_valid(camera) and _claw_target_world_pos != Vector3.ZERO:
		var is_behind: bool = camera.is_position_behind(_claw_target_world_pos)
		if is_behind:
			claw_mark_container.visible = false
			return
		claw_mark_container.visible = true
		var screen_2d: Vector2 = camera.unproject_position(_claw_target_world_pos)
		claw_mark_container.global_position = screen_2d - (claw_mark_container.size * 0.5)


## Receives wolf claw target availability and 3D world center updates.
func _on_claw_target_updated(is_available: bool, world_pos: Vector3) -> void:
	if not is_instance_valid(claw_mark_container):
		return

	_is_claw_target_available = is_available
	_claw_target_world_pos = world_pos

	if _is_claw_target_available:
		_process_claw_mark()
		if not _is_claw_mark_showing:
			_is_claw_mark_showing = true
			claw_mark_container.visible = true
			_fade_claw_mark(1.0)
	else:
		if _is_claw_mark_showing:
			_is_claw_mark_showing = false
			_fade_claw_mark(0.0)
	_update_process_state()


## Smoothly animates the alpha opacity of the wolf claw mark widget.
func _fade_claw_mark(target_alpha: float) -> void:
	if is_instance_valid(claw_mark_tween) and claw_mark_tween.is_valid():
		claw_mark_tween.kill()

	claw_mark_tween = create_tween().set_trans(Tween.TRANS_SINE)
	claw_mark_tween.tween_property(claw_mark_container, "modulate:a", target_alpha, 0.1)
	if is_zero_approx(target_alpha):
		claw_mark_tween.tween_callback(
			func() -> void:
				if is_instance_valid(claw_mark_container) and not _is_claw_target_available:
					claw_mark_container.visible = false
		)


## Resolves the global InputHelper autoload node safely.
func _resolve_input_helper() -> Node:
	var helper: Node = get_node_or_null("/root/InputHelper")
	if not is_instance_valid(helper):
		helper = get_node_or_null("/root/InputHelperClass")
	return helper


## Refreshes vault prompt icon when the active input device switches.
func _on_active_device_changed(_device_type: int, _joypad_id: int) -> void:
	_update_vault_key_icon()


## Refreshes the vault prompt icon when the connected controller family changes.
func _on_controller_family_changed(_family: String) -> void:
	_update_vault_key_icon()


## Refreshes the vault icon texture matching the jump action for the active input device.
func _update_vault_key_icon() -> void:
	print("NotificationHUD: Updating vault keybind icon.")
	if not is_instance_valid(vault_key_icon):
		return

	var helper: Node = _resolve_input_helper()
	if not is_instance_valid(helper) or not InputMap.has_action(&"jump"):
		return

	var primary_ev: InputEvent = null
	if helper.has_method(&"get_primary_action_event"):
		var raw_ev: Variant = helper.call(&"get_primary_action_event", &"jump")
		if raw_ev is InputEvent:
			primary_ev = raw_ev as InputEvent
	if primary_ev == null:
		var events: Array[InputEvent] = InputMap.action_get_events(&"jump")
		if events.is_empty():
			return
		primary_ev = events[0]

	var raw_icon: Variant = helper.call(&"get_event_icon", primary_ev)
	var icon_tex: Texture2D = raw_icon if raw_icon is Texture2D else null
	vault_key_icon.texture = icon_tex
	if is_instance_valid(icon_tex):
		vault_key_icon.custom_minimum_size = prompt_size


## Receives vault availability updates and target ledge world positions.
## [param is_available] Flags if a vaultable ledge is currently nearby.
## [param world_pos] 3D world coordinate of the ledge edge point.
func _on_vault_prompt_updated(is_available: bool, world_pos: Vector3) -> void:
	if not is_instance_valid(vault_prompt_container):
		return

	var effective_available: bool = is_available and not _is_holding_item
	if (
		effective_available == _is_vault_available
		and effective_available == _is_prompt_showing
		and (not effective_available or world_pos.is_equal_approx(_target_world_pos))
	):
		return

	_is_vault_available = effective_available
	_target_world_pos = world_pos

	if _is_vault_available:
		if not _is_prompt_showing:
			_is_prompt_showing = true
			var viewport_size: Vector2 = get_viewport_rect().size
			var icon_size: Vector2 = vault_prompt_container.size
			_target_prompt_pos = Vector2(
				(viewport_size.x - icon_size.x) * 0.5,
				((viewport_size.y - icon_size.y) * 0.5) + center_dot_offset_y
			)
			vault_prompt_container.global_position = _target_prompt_pos
			_fade_vault_prompt(1.0)
	else:
		if _is_prompt_showing:
			_is_prompt_showing = false
			_fade_vault_prompt(0.0)
	_update_process_state()


## Handles held item status changes, immediately hiding prompt when carrying.
## [param is_holding] True if an object is actively carried.
func _on_held_item_changed(is_holding: bool) -> void:
	print("NotificationHUD: _on_held_item_changed() called -> ", is_holding)
	_is_holding_item = is_holding
	if _is_holding_item and _is_prompt_showing:
		_is_prompt_showing = false
		_fade_vault_prompt(0.0)
	_update_process_state()


## Enables or disables per-frame processing based on active prompt or claw mark state.
func _update_process_state() -> void:
	set_process(
		(
			_is_prompt_showing
			or _is_vault_available
			or _is_claw_mark_showing
			or _is_claw_target_available
		)
	)


## Smoothly animates the alpha opacity of the vault prompt widget.
## [param target_alpha] The destination alpha transparency float.
func _fade_vault_prompt(target_alpha: float) -> void:
	print("NotificationHUD: Fading vault prompt to alpha: ", target_alpha)
	if is_instance_valid(vault_prompt_tween) and vault_prompt_tween.is_valid():
		vault_prompt_tween.kill()

	vault_prompt_tween = create_tween().set_trans(Tween.TRANS_SINE)
	vault_prompt_tween.tween_property(vault_prompt_container, "modulate:a", target_alpha, 0.15)


## Fades in a centered notification banner with the provided text.
## [param message] String content to present to the user.
## [param duration] Visible display duration before fading out.
func show_warning_message(message: String, duration: float = 2.0) -> void:
	print("NotificationHUD: Displaying warning '", message, "' for ", duration, "s.")
	if not is_instance_valid(warning_label):
		return

	warning_label.text = tr(message)

	if is_instance_valid(warning_tween) and warning_tween.is_valid():
		warning_tween.kill()

	warning_tween = create_tween().set_trans(Tween.TRANS_SINE)
	warning_tween.tween_property(warning_label, "modulate:a", 1.0, 0.1)
	warning_tween.tween_interval(duration)
	warning_tween.tween_property(warning_label, "modulate:a", 0.0, 0.5)


## Shows the note reading interface populated with formatted note text.
## [param note_text] Raw text string loaded from the note entity.
func _on_note_opened(note_text: String) -> void:
	print("NotificationHUD: _on_note_opened() received.")
	if is_instance_valid(note_overlay_ui) and is_instance_valid(note_text_label):
		var formatted_text: String = tr(note_text.replace("\\n", "\n"))
		note_text_label.text = formatted_text
		note_overlay_ui.show()


## Hides the note reading canvas layer.
func _on_note_closed() -> void:
	print("NotificationHUD: _on_note_closed() received.")
	if is_instance_valid(note_overlay_ui):
		note_overlay_ui.hide()
