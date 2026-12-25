## Interactive inspection rig rendering documents and handling 3D magnifying glass.
class_name NoteReader
extends Marker3D

## Preloaded shader used for the magnifying glass zoom mask quad.
const ZOOM_SHADER: Shader = preload("res://vfx/zoom_mask.gdshader")

## Multiplier for angular note sway when moving the mouse freely.
@export var sway_multiplier: float = 0.002

## Maximum deflection angle in radians the note can sway freely.
@export var max_sway_angle: float = 0.1

## Damping rate at which note sway returns to center.
@export var sway_return_speed: float = 5.0

## Rotation rate in radians per second when inspecting via keys.
@export var key_rotation_speed: float = 3.0

## Sensitivity scalar when dragging mouse to rotate inspectable note.
@export var mouse_rotation_speed: float = 0.005

## Tilt strength factor applied to proxy mesh from viewport mouse offset.
@export var hover_tilt_strength: float = 0.15

## Distance in meters the note is held in front of the camera.
@export var reading_distance: float = 0.6

## Maximum radius in UV coordinates for the 3D magnifying glass shader.
@export var max_radius: float = 0.4

## Minimum radius in UV coordinates for the 3D magnifying glass shader.
@export var min_radius: float = 0.15

## Maximum zoom factor scalar for the 3D magnifying glass shader.
@export var max_zoom: float = 5.0

## Minimum zoom factor scalar for the 3D magnifying glass shader.
@export var min_zoom: float = 1.5

## Normalized UV cursor speed per second when steering the lens without a mouse.
@export var virtual_lens_speed: float = 0.65

## Target rotation angle calculated from relative mouse input.
var _target_sway: Vector3 = Vector3.ZERO

## Target rotation radians applied to proxy mesh via drag or keys.
var _target_rot: Vector2 = Vector2.ZERO

## Tracks whether a note is currently being read by the player.
var _is_reading: bool = false

## Tracks whether the player is holding click to inspect the note.
var _is_inspecting: bool = false

## Tracks whether the rotation axes are inverted for inspection.
var _is_inverted: bool = false

## Tracks whether the 3D magnifying glass overlay is currently active.
var _is_glass_active: bool = false

## Current zoom multiplier passed to the 3D magnification shader.
var _current_zoom: float = 2.0

## Current glass radius passed to the 3D magnification shader.
var _current_radius: float = 0.2

## Normalized screen UV coordinate used by the magnifying lens in non-mouse mode.
var _virtual_lens_uv: Vector2 = Vector2(0.5, 0.5)

## Reference to the original world note entity being inspected.
var _current_note: Node3D = null

## Reusable 3D mesh instance holding the document texture in view.
var _proxy_mesh_instance: MeshInstance3D = null

## Cached [QuadMesh] driving the proxy document geometry.
var _proxy_quad: QuadMesh = null

## Cached [StandardMaterial3D] displaying the unshaded note texture.
var _proxy_material: StandardMaterial3D = null

## Reusable 3D mesh instance rendering the magnified shader quad.
var _zoomed_mesh_instance: MeshInstance3D = null

## Cached [QuadMesh] driving the magnified zoom overlay geometry.
var _zoomed_quad: QuadMesh = null

## Cached [ShaderMaterial] executing the high-res zoom shader.
var _zoomed_material: ShaderMaterial = null

## Reference to the interacting player character body.
var _current_player: CharacterBody3D = null

## Reusable background mesh instance dimming the world behind the note.
var _bg_dimmer: MeshInstance3D = null

## Cached [QuadMesh] driving the background dimmer geometry.
var _dimmer_quad: QuadMesh = null

## Cached [StandardMaterial3D] applying translucent black shading.
var _dimmer_material: StandardMaterial3D = null

## Fallback [CanvasLayer] displaying inspection keybindings.
var _instruction_ui: CanvasLayer = null

## Cached [Label] displaying control instructions on HUD.
var _instruction_label: Label = null


## Pre-allocates inspection quads, materials, and HUD elements on load.
func _ready() -> void:
	add_to_group(&"note_reader")
	set_process(false)
	set_physics_process(false)
	#print("NoteReader: Initializing zero-allocation inspection hierarchy.")
	_setup_proxy_hierarchy()
	_setup_dimmer()
	_setup_instruction_ui()
	if is_instance_valid(UIFocusManager):
		if not UIFocusManager.input_modality_changed.is_connected(_on_input_modality_changed):
			UIFocusManager.input_modality_changed.connect(_on_input_modality_changed)


## Disconnects global modality signal on tree exit.
func _exit_tree() -> void:
	if is_instance_valid(UIFocusManager):
		if UIFocusManager.input_modality_changed.is_connected(_on_input_modality_changed):
			UIFocusManager.input_modality_changed.disconnect(_on_input_modality_changed)


## Handles keyboard, gamepad, mouse motion, and button events during reading.
func _input(event: InputEvent) -> void:
	if not _is_reading or _current_note == null:
		return

	if event.is_action_pressed(&"zoom") and not event.is_echo():
		_toggle_3d_glass()
		get_viewport().set_input_as_handled()
		return

	if _is_glass_active:
		var zoom_dir: float = _get_zoom_step_direction(event)
		if not is_zero_approx(zoom_dir):
			_adjust_3d_glass(zoom_dir)
			get_viewport().set_input_as_handled()
			return

	if _is_reset_rotation_event(event):
		_reset_note_rotation()
		get_viewport().set_input_as_handled()
		return

	if _is_invert_axis_event(event):
		_toggle_invert_axes()
		get_viewport().set_input_as_handled()
		return

	if event is InputEventMouseButton:
		var mouse_event: InputEventMouseButton = event as InputEventMouseButton
		if _is_glass_active and mouse_event.pressed:
			if mouse_event.button_index == MOUSE_BUTTON_WHEEL_UP:
				_adjust_3d_glass(1.0)
				get_viewport().set_input_as_handled()
				return
			if mouse_event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				_adjust_3d_glass(-1.0)
				get_viewport().set_input_as_handled()
				return

		if mouse_event.double_click:
			if mouse_event.button_index == MOUSE_BUTTON_LEFT:
				_reset_note_rotation()
				print("NoteReader: Double L-Click detected. Resetting rotation.")
			elif mouse_event.button_index == MOUSE_BUTTON_RIGHT:
				_toggle_invert_axes()
				print("NoteReader: Double R-Click detected. Axis inverted: ", _is_inverted)

	if event.is_action_pressed(&"interact"):
		get_viewport().set_input_as_handled()
		close_note()
		return

	if event.is_action_pressed(&"shoot"):
		_is_inspecting = true
		print("NoteReader: Started mouse dragging inspection.")
	elif event.is_action_released(&"shoot"):
		_is_inspecting = false
		print("NoteReader: Stopped mouse dragging inspection.")

	if event is InputEventMouseMotion:
		var motion_event: InputEventMouseMotion = event
		if _is_inspecting:
			var invert_mult: float = -1.0 if _is_inverted else 1.0
			_target_rot.y -= motion_event.relative.x * mouse_rotation_speed * invert_mult
			_target_rot.x += motion_event.relative.y * mouse_rotation_speed * invert_mult
		else:
			_target_sway.y -= motion_event.relative.x * sway_multiplier
			_target_sway.x -= motion_event.relative.y * sway_multiplier
			_target_sway.y = clampf(_target_sway.y, -max_sway_angle, max_sway_angle)
			_target_sway.x = clampf(_target_sway.x, -max_sway_angle, max_sway_angle)


## Damps sway, applies rotation input, and updates active shader uniforms.
func _process(delta: float) -> void:
	if not _is_reading or not is_instance_valid(_proxy_mesh_instance):
		set_process(false)
		return

	var input_dir: Vector2 = GestureInputManager.get_vector(
		&"left", &"right", &"forward", &"backward"
	)
	if input_dir.length_squared() > 0.01:
		var invert_mult: float = -1.0 if _is_inverted else 1.0
		_target_rot.y -= input_dir.x * key_rotation_speed * delta * invert_mult
		_target_rot.x += input_dir.y * key_rotation_speed * delta * invert_mult

	_target_rot.x = wrapf(_target_rot.x, -PI, PI)
	_target_rot.y = wrapf(_target_rot.y, -PI, PI)

	var screen_size: Vector2 = get_viewport().get_visible_rect().size
	var is_non_mouse: bool = (
		is_instance_valid(UIFocusManager) and UIFocusManager.is_using_keyboard_or_gamepad()
	)
	var hover_tilt_x: float = 0.0
	var hover_tilt_y: float = 0.0
	var lens_pos: Vector2 = screen_size * _virtual_lens_uv

	if is_non_mouse:
		if _is_glass_active:
			var lens_dir: Vector2 = _get_virtual_lens_input()
			if lens_dir.length_squared() > 0.0001:
				_virtual_lens_uv = (_virtual_lens_uv + lens_dir * virtual_lens_speed * delta).clamp(
					Vector2.ZERO, Vector2.ONE
				)
			lens_pos = _virtual_lens_uv * screen_size
	else:
		var mouse_pos: Vector2 = get_viewport().get_mouse_position()
		lens_pos = mouse_pos
		if screen_size.x > 0.0 and screen_size.y > 0.0:
			var center: Vector2 = screen_size * 0.5
			var mouse_offset: Vector2 = (mouse_pos - center) / center
			hover_tilt_x = mouse_offset.y * hover_tilt_strength
			hover_tilt_y = -mouse_offset.x * hover_tilt_strength
			_virtual_lens_uv = (mouse_pos / screen_size).clamp(Vector2.ZERO, Vector2.ONE)

	position = Vector3(0.0, 0.0, -reading_distance)

	rotation.x = MathUtils.damp(rotation.x, _target_sway.x, sway_return_speed, delta)
	rotation.y = MathUtils.damp(rotation.y, _target_sway.y, sway_return_speed, delta)

	var final_x: float = _target_rot.x + hover_tilt_x
	var final_y: float = _target_rot.y + hover_tilt_y

	var damp_weight: float = 1.0 - exp(-sway_return_speed * delta)
	_proxy_mesh_instance.rotation.x = lerp_angle(
		_proxy_mesh_instance.rotation.x, final_x, damp_weight
	)
	_proxy_mesh_instance.rotation.y = lerp_angle(
		_proxy_mesh_instance.rotation.y, final_y, damp_weight
	)

	_target_sway = MathUtils.damp_v3(_target_sway, Vector3.ZERO, sway_return_speed * 0.5, delta)

	if _is_glass_active and is_instance_valid(_zoomed_mesh_instance):
		if screen_size.x > 0.0 and screen_size.y > 0.0:
			_update_magnifier_shader(lens_pos, screen_size)


## Reparents to camera, displays proxy meshes, and opens note view.
func open_note(note_node: Node3D, note_text: String, player_character: CharacterBody3D) -> void:
	print("NoteReader: Opening note inspection view.")
	_is_reading = true
	_is_inverted = false
	_is_glass_active = false
	_current_zoom = 2.0
	_current_radius = 0.2
	_virtual_lens_uv = Vector2(0.5, 0.5)
	_current_note = note_node
	_current_player = player_character

	_target_rot = Vector2.ZERO
	_target_sway = Vector3.ZERO

	if _current_player.has_method(&"start_operating_machine"):
		_current_player.call(&"start_operating_machine")

	var cam: Camera3D = get_viewport().get_camera_3d()
	if cam != null and get_parent() != cam:
		reparent(cam)

	position = Vector3(0.0, 0.0, -reading_distance)
	rotation = Vector3.ZERO

	_current_note.visible = false

	_configure_proxy_texture(cam)
	_bg_dimmer.visible = true
	_proxy_mesh_instance.visible = true
	_zoomed_mesh_instance.visible = false

	if is_instance_valid(_instruction_ui):
		_instruction_ui.visible = true
	_update_instruction_text()
	set_process(true)

	Events.note_opened.emit(note_text)


## Hides inspection quads, unfreezes player, and restores world note.
func close_note() -> void:
	print("NoteReader: Closing note inspection view.")
	_is_reading = false
	_is_inspecting = false
	set_process(false)

	if is_instance_valid(_instruction_ui):
		_instruction_ui.visible = false

	var global_label_node: Node = get_tree().get_first_node_in_group(&"note_instruction_label")
	if global_label_node is Label:
		var global_label: Label = global_label_node
		if is_instance_valid(global_label):
			global_label.hide()

	if is_instance_valid(_current_player) and _current_player.has_method(&"stop_operating_machine"):
		_current_player.call(&"stop_operating_machine")

	_current_player = null

	if is_instance_valid(_bg_dimmer):
		_bg_dimmer.visible = false
	if is_instance_valid(_proxy_mesh_instance):
		_proxy_mesh_instance.visible = false
	if is_instance_valid(_zoomed_mesh_instance):
		_zoomed_mesh_instance.visible = false

	if is_instance_valid(_current_note):
		_current_note.visible = true
		var col_node: Node = _current_note.get_node_or_null("CollisionShape3D")
		if col_node is CollisionShape3D:
			var col: CollisionShape3D = col_node
			if is_instance_valid(col):
				col.disabled = false
		_current_note = null

	Events.note_closed.emit()


## Adjusts magnifying glass zoom factor and aperture radius.
func _adjust_3d_glass(direction: float) -> void:
	_current_zoom = clampf(_current_zoom + (0.5 * direction), min_zoom, max_zoom)
	_current_radius = clampf(_current_radius + (0.05 * direction), min_radius, max_radius)
	print("NoteReader: Glass scaled | Zoom: ", _current_zoom, " | Radius: ", _current_radius)


## Toggles the 3D magnifying glass overlay and centers virtual lens cursor in non-mouse mode.
func _toggle_3d_glass() -> void:
	_is_glass_active = not _is_glass_active
	if (
		_is_glass_active
		and is_instance_valid(UIFocusManager)
		and UIFocusManager.is_using_keyboard_or_gamepad()
	):
		_virtual_lens_uv = Vector2(0.5, 0.5)
	if is_instance_valid(_zoomed_mesh_instance):
		_zoomed_mesh_instance.visible = _is_glass_active
	print("NoteReader: 3D Magnifying glass toggled -> ", _is_glass_active)


## Resets target note rotation to its default upright orientation.
func _reset_note_rotation() -> void:
	_target_rot = Vector2.ZERO
	if is_instance_valid(_proxy_mesh_instance):
		_proxy_mesh_instance.rotation.x = wrapf(_proxy_mesh_instance.rotation.x, -PI, PI)
		_proxy_mesh_instance.rotation.y = wrapf(_proxy_mesh_instance.rotation.y, -PI, PI)


## Toggles inverted inspection axes and refreshes on-screen control hints.
func _toggle_invert_axes() -> void:
	_is_inverted = not _is_inverted
	_update_instruction_text()


## Returns +1.0 for zoom-in, -1.0 for zoom-out, or 0.0 for unrelated keyboard/gamepad events.
func _get_zoom_step_direction(event: InputEvent) -> float:
	if event.is_echo():
		return 0.0
	if event.is_action_pressed(&"ui_page_up"):
		return 1.0
	if event.is_action_pressed(&"ui_page_down"):
		return -1.0
	if event is InputEventKey and event.is_pressed():
		var key_ev: InputEventKey = event as InputEventKey
		var code: Key = (
			key_ev.physical_keycode if key_ev.physical_keycode != KEY_NONE else key_ev.keycode
		)
		if code == KEY_EQUAL or code == KEY_PLUS or code == KEY_KP_ADD or code == KEY_BRACKETRIGHT:
			return 1.0
		if code == KEY_MINUS or code == KEY_KP_SUBTRACT or code == KEY_BRACKETLEFT:
			return -1.0
	elif event is InputEventJoypadButton:
		var joy_ev: InputEventJoypadButton = event as InputEventJoypadButton
		if joy_ev.pressed:
			if joy_ev.button_index == JOY_BUTTON_RIGHT_SHOULDER:
				return 1.0
			if joy_ev.button_index == JOY_BUTTON_LEFT_SHOULDER:
				return -1.0
	return 0.0


## Returns true when [param event] is a non-mouse rotation reset binding.
func _is_reset_rotation_event(event: InputEvent) -> bool:
	if event.is_echo():
		return false
	if event is InputEventKey and event.is_pressed():
		var key_ev: InputEventKey = event as InputEventKey
		var code: Key = (
			key_ev.physical_keycode if key_ev.physical_keycode != KEY_NONE else key_ev.keycode
		)
		return code == KEY_R
	if event is InputEventJoypadButton:
		var joy_ev: InputEventJoypadButton = event as InputEventJoypadButton
		return joy_ev.pressed and joy_ev.button_index == JOY_BUTTON_Y
	return false


## Returns true when [param event] is a non-mouse axis inversion binding.
func _is_invert_axis_event(event: InputEvent) -> bool:
	if event.is_echo():
		return false
	if event is InputEventKey and event.is_pressed():
		var key_ev: InputEventKey = event as InputEventKey
		var code: Key = (
			key_ev.physical_keycode if key_ev.physical_keycode != KEY_NONE else key_ev.keycode
		)
		return code == KEY_I
	if event is InputEventJoypadButton:
		var joy_ev: InputEventJoypadButton = event as InputEventJoypadButton
		return joy_ev.pressed and joy_ev.button_index == JOY_BUTTON_B
	return false


## Samples directional arrows, D-pad, and gamepad right stick to steer the virtual lens cursor.
func _get_virtual_lens_input() -> Vector2:
	var dir: Vector2 = Input.get_vector(&"ui_left", &"ui_right", &"ui_up", &"ui_down")
	var pad_vec: Vector2 = Vector2(
		Input.get_joy_axis(0, JOY_AXIS_RIGHT_X),
		Input.get_joy_axis(0, JOY_AXIS_RIGHT_Y),
	)
	if pad_vec.length() >= 0.2:
		dir += pad_vec
	if dir.length() > 1.0:
		dir = dir.normalized()
	return dir


## Refreshes on-screen control prompts whenever the active input modality changes.
func _on_input_modality_changed(_modality: int) -> void:
	if _is_reading:
		_update_instruction_text()


## Updates shader parameters and computes raycast UV coordinates on quad.
func _update_magnifier_shader(mouse_pos: Vector2, screen_size: Vector2) -> void:
	_zoomed_mesh_instance.rotation = _proxy_mesh_instance.rotation
	var aspect: float = screen_size.x / screen_size.y
	var mouse_uv: Vector2 = mouse_pos / screen_size

	_zoomed_material.set_shader_parameter(&"mouse_uv", mouse_uv)
	_zoomed_material.set_shader_parameter(&"aspect_ratio", aspect)
	_zoomed_material.set_shader_parameter(&"zoom", _current_zoom)
	_zoomed_material.set_shader_parameter(&"glass_radius_uv", _current_radius)

	var cam: Camera3D = get_viewport().get_camera_3d()
	if cam == null:
		return

	var ray_origin: Vector3 = cam.project_ray_origin(mouse_pos)
	var ray_dir: Vector3 = cam.project_ray_normal(mouse_pos)
	var normal: Vector3 = _proxy_mesh_instance.global_transform.basis.z
	var plane: Plane = Plane(normal, _proxy_mesh_instance.global_position)
	var hit_variant: Variant = plane.intersects_ray(ray_origin, ray_dir)

	if hit_variant is Vector3:
		var hit_point: Vector3 = hit_variant
		var local_pt: Vector3 = _proxy_mesh_instance.global_transform.affine_inverse() * hit_point
		var u: float = (local_pt.x / _proxy_quad.size.x) + 0.5
		var v: float = 0.5 - (local_pt.y / _proxy_quad.size.y)
		_zoomed_material.set_shader_parameter(&"focus_uv", Vector2(u, v))


## Pre-allocates proxy and zoom meshes with persistent materials.
func _setup_proxy_hierarchy() -> void:
	print("NoteReader: Pre-allocating proxy mesh nodes and materials.")
	_proxy_mesh_instance = MeshInstance3D.new()
	_proxy_quad = QuadMesh.new()
	_proxy_material = StandardMaterial3D.new()

	_proxy_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_proxy_material.no_depth_test = true
	_proxy_material.render_priority = 2
	_proxy_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_proxy_material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR

	_proxy_mesh_instance.mesh = _proxy_quad
	_proxy_mesh_instance.material_override = _proxy_material
	_proxy_mesh_instance.visible = false
	add_child(_proxy_mesh_instance)

	_zoomed_mesh_instance = MeshInstance3D.new()
	_zoomed_quad = QuadMesh.new()
	_zoomed_material = ShaderMaterial.new()
	_zoomed_material.shader = ZOOM_SHADER
	_zoomed_material.render_priority = 3

	_zoomed_mesh_instance.mesh = _zoomed_quad
	_zoomed_mesh_instance.material_override = _zoomed_material
	_zoomed_mesh_instance.scale = Vector3(5.0, 5.0, 5.0)
	_zoomed_mesh_instance.visible = false
	add_child(_zoomed_mesh_instance)


## Configures quad dimensions and texture filtering without allocations.
func _configure_proxy_texture(cam: Camera3D) -> void:
	print("NoteReader: Configuring proxy quad texture and aspect ratio.")
	var tex: Texture2D = null
	if _current_note != null:
		var raw_tex: Variant = _current_note.get(&"note_texture")
		if raw_tex is Texture2D:
			tex = raw_tex

	if tex != null:
		var fov: float = cam.fov
		var frustum_h: float = 2.0 * reading_distance * tan(deg_to_rad(fov * 0.5))
		var v_size: Vector2 = get_viewport().get_visible_rect().size
		var frustum_w: float = frustum_h * (v_size.x / v_size.y)
		var max_h: float = frustum_h * 0.63
		var max_w: float = frustum_w * 0.63

		var aspect: float = float(tex.get_width()) / float(tex.get_height())
		var quad_w: float = max_h * aspect
		var quad_h: float = max_h

		if quad_w > max_w:
			quad_w = max_w
			quad_h = quad_w / aspect

		_proxy_quad.size = Vector2(quad_w, quad_h)
		_zoomed_quad.size = _proxy_quad.size

		_proxy_material.albedo_texture = tex
		_zoomed_material.set_shader_parameter(&"albedo_tex", tex)
		_zoomed_material.set_shader_parameter(&"mesh_scale", 5.0)
	else:
		_proxy_quad.size = Vector2(0.3, 0.3)
		_zoomed_quad.size = _proxy_quad.size


## Pre-allocates background dimmer plane mesh and material.
func _setup_dimmer() -> void:
	print("NoteReader: Pre-allocating background dimmer quad.")
	_bg_dimmer = MeshInstance3D.new()
	_dimmer_quad = QuadMesh.new()
	_dimmer_quad.size = Vector2(10.0, 10.0)

	_dimmer_material = StandardMaterial3D.new()
	_dimmer_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_dimmer_material.albedo_color = Color(0.0, 0.0, 0.0, 0.85)
	_dimmer_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_dimmer_material.no_depth_test = true
	_dimmer_material.render_priority = 1

	_bg_dimmer.mesh = _dimmer_quad
	_bg_dimmer.material_override = _dimmer_material
	_bg_dimmer.position = Vector3(0.0, 0.0, -0.2)
	_bg_dimmer.visible = false
	add_child(_bg_dimmer)


## Pre-allocates fallback UI CanvasLayer and Label.
func _setup_instruction_ui() -> void:
	print("NoteReader: Pre-allocating instruction CanvasLayer.")
	_instruction_ui = CanvasLayer.new()
	_instruction_ui.layer = 100
	_instruction_ui.visible = false
	add_child(_instruction_ui)

	_instruction_label = Label.new()
	_instruction_label.name = "InstructionLabel"
	_instruction_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_instruction_label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	_instruction_label.set_anchors_and_offsets_preset(
		Control.PRESET_BOTTOM_WIDE, Control.PRESET_MODE_MINSIZE
	)
	_instruction_label.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_instruction_label.offset_bottom = -40

	_instruction_label.add_theme_color_override(&"font_outline_color", Color.BLACK)
	_instruction_label.add_theme_constant_override(&"outline_size", 10)
	_instruction_label.add_theme_font_size_override(&"font_size", 20)
	_instruction_ui.add_child(_instruction_label)


## Updates instruction text on UI label according to active input modality and bindings.
func _update_instruction_text() -> void:
	var ui_label: Label = _instruction_label
	var global_label_node: Node = get_tree().get_first_node_in_group(&"note_instruction_label")
	if global_label_node is Label:
		var global_label: Label = global_label_node
		if is_instance_valid(global_label):
			ui_label = global_label
			ui_label.show()

	if not is_instance_valid(ui_label):
		return

	var is_gamepad: bool = is_instance_valid(UIFocusManager) and UIFocusManager.is_using_gamepad()
	var is_non_mouse: bool = (
		is_instance_valid(UIFocusManager) and UIFocusManager.is_using_keyboard_or_gamepad()
	)
	var mode_str: String = "INVERTED" if _is_inverted else "DEFAULT"

	var zoom_k: String = _get_action_label(&"zoom", is_gamepad, "R3" if is_gamepad else "Z")
	var interact_k: String = _get_action_label(&"interact", is_gamepad, "X" if is_gamepad else "E")

	if is_gamepad:
		var text_pad: String = (
			"--- [ %s MODE ] ---\n"
			+ "Use [L-Stick] to Rotate | [Y] to Reset | [B] to Invert Axis.\n"
			+ "Press %s for Magnifying Glass (R-Stick / D-Pad to Aim, LB / RB to Scale)"
			+ " | Press %s to Close."
		)
		ui_label.text = text_pad % [mode_str, zoom_k, interact_k]
	elif is_non_mouse:
		var forward_k: String = _get_action_label(&"forward", false, "W")
		var left_k: String = _get_action_label(&"left", false, "A")
		var back_k: String = _get_action_label(&"backward", false, "S")
		var right_k: String = _get_action_label(&"right", false, "D")
		var text_kb: String = (
			"--- [ %s MODE ] ---\n"
			+ "Use %s%s%s%s to Rotate | [R] to Reset | [I] to Invert Axis.\n"
			+ "Press %s for Magnifying Glass (Arrows to Aim, +/- to Scale)"
			+ " | Press %s to Close."
		)
		ui_label.text = (
			text_kb % [mode_str, forward_k, left_k, back_k, right_k, zoom_k, interact_k]
		)
	else:
		var forward_k: String = _get_action_label(&"forward", false, "W")
		var left_k: String = _get_action_label(&"left", false, "A")
		var back_k: String = _get_action_label(&"backward", false, "S")
		var right_k: String = _get_action_label(&"right", false, "D")
		var shoot_k: String = _get_action_label(&"shoot", false, "LMB")
		var text_mouse: String = (
			"--- [ %s MODE ] ---\n"
			+ "Use %s%s%s%s or Hold %s + Mouse to Rotate.\n"
			+ "Double L-Click or [R] to Reset | Double R-Click or [I] to Invert Axis.\n"
			+ "Press %s for Magnifying Glass (Scroll or +/- to Scale) | Press %s to Close."
		)
		ui_label.text = (
			text_mouse % [mode_str, forward_k, left_k, back_k, right_k, shoot_k, zoom_k, interact_k]
		)

	print("NoteReader: Instruction text updated.")


## Resolves bracketed display label for [param action_name] via [InputHelper].
func _get_action_label(action_name: StringName, prefer_gamepad: bool, fallback: String) -> String:
	if is_instance_valid(InputHelper):
		var resolved: String = InputHelper.get_action_label_for_modality(
			action_name, prefer_gamepad, fallback
		)
		return "[" + resolved + "]"
	return "[" + fallback + "]"
