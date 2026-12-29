## Horror UI button featuring wide octagon slabs, spring physics, and mouse tilt parallax.
## Manages text glitch cycles, flashlight highlights, and responsive interactive feedback.
@tool
class_name HorrorButton
extends Button

## Optional production background textures resolved dynamically when full assets exist.
const DEFAULT_BACKGROUND_IMAGE_PATHS: PackedStringArray = [
	"res://assets/images/Menu/blood_splatter_ui.png",
	"res://assets/images/Menu/evil_eyes_ui.png",
	"res://assets/images/Menu/gasmasks_ui.png",
	"res://assets/images/Menu/skulls_ui.png",
]

## Optional production flashlight mask texture resolved dynamically when full assets exist.
const DEFAULT_FLASHLIGHT_TEXTURE_PATH: String = "res://assets/images/UI/flashlight_pattern_ui.png"

## Pre-allocated shader uniform key for hover intensity.
const PARAM_HOVER_INTENSITY: StringName = &"hover_intensity"

## Pre-allocated shader uniform key for 3D UI parallax tilt vector.
const PARAM_UI_TILT: StringName = &"ui_tilt"

## Pre-allocated shader uniform key for normalized cursor UV position.
const PARAM_MOUSE_POS_UV: StringName = &"mouse_pos_uv"

## Total active [HorrorButton] instances currently tracked in scene.
static var active_horror_buttons: int = 0

## Toggles complete background slab visibility for external placement.
@export var invisible_background: bool = false:
	set(value):
		invisible_background = value
		if is_instance_valid(bg_rect) and is_inside_tree():
			bg_rect.visible = not value

## Corner chamfer cut distance in pixels forming an octagon silhouette.
@export var corner_cut: float = 14.0:
	set(value):
		corner_cut = value
		if is_inside_tree():
			_update_corner_cuts()

## Button text displayed in inspector and updated live in the scene.
@export var custom_text: String = "":
	set(value):
		custom_text = value
		if is_instance_valid(text_label) and is_inside_tree():
			text_label.text = value
		if is_inside_tree():
			_refresh_minimum_size()

## Horizontal and vertical padding for container layout calculations.
@export var text_padding: Vector2 = Vector2(32.0, 16.0):
	set(value):
		text_padding = value
		if is_inside_tree():
			_refresh_minimum_size()

## Optional maximum button width in pixels (0.0 disables horizontal clamping).
@export var max_button_width: float = 0.0:
	set(value):
		max_button_width = maxf(0.0, value)
		if is_inside_tree():
			_refresh_minimum_size()

## Minimum font size used when fitting long localized text within [member max_button_width].
@export var min_fit_font_size: int = 18

## Visual scale multiplier applied to offset transform when hovered.
@export var hover_scale: Vector2 = Vector2(1.08, 1.08)

## Spring stiffness determining bounce responsiveness for hover animations.
@export var spring_stiffness: float = 240.0

## Spring damping factor controlling bounce settling and oscillation.
@export var spring_damping: float = 14.0

## Interpolation speed for smooth hover transitions and parallax.
@export var response_speed: float = 12.0

## Visual scale multiplier applied to button while pressed down.
@export var press_scale: Vector2 = Vector2(0.94, 0.94)

## Vertical pixel translation simulating physical press depth.
@export var press_depth: float = 8.0

## Interpolation speed for button press and release animations.
@export var press_speed: float = 20.0

## Optional background textures randomly selected on ready.
@export var background_images: Array[Texture2D] = []

## Scratch and pit texture to break up specular shine sweep.
@export var scratch_texture: Texture2D

## Ambient horizontal drift speed for idle text shadows.
@export var walk_speed: float = 0.2

## Fast tracking speed for shadows chasing cursor on hover.
@export var hunt_speed: float = 6.0

## Corrupted glitch text shown during terror animation cycles.
@export var glitch_text: String = "":
	set(value):
		glitch_text = value
		can_glitch = not value.is_empty()
		if is_inside_tree():
			_refresh_minimum_size()

## Duration in seconds that text corruption glitch remains active.
@export var glitch_duration: float = 0.666

## Minimum wait duration in seconds before next glitch sequence.
@export var min_glitch_time: float = 15.0

## Maximum wait duration in seconds before next glitch sequence.
@export var max_glitch_time: float = 20.0

## Frequency speed of text pulsing animation during hover.
@export var pulse_speed: float = 6.0

## Scale intensity multiplier for text hover pulse oscillation.
@export var pulse_intensity: float = 0.08

## Maximum rotational degrees applied during mouse parallax tilt.
@export var max_rotation_degrees: float = 8.0

## Movement scale factor applied to text parallax displacement.
@export var parallax_intensity: float = 3.0

## Mask texture used for flashlight illumination highlights.
@export var flashlight_texture: Texture2D

## Texture displayed on button face for chapter previews and card graphics.
@export var button_image: Texture2D = null:
	set(value):
		button_image = value
		if is_inside_tree():
			_update_button_image()

## Dedicated minimum size override for card thumbnail mode.
@export var card_size: Vector2 = Vector2(240.0, 135.0)

## Default idle brightness intensity maintained for chapter card previews.
@export var card_base_brightness: float = 0.85

## Hovered brightness intensity applied when cursor enters chapter card.
@export var card_hover_brightness: float = 1.0

## Icon texture used for chapter play overlay button.
@export var play_icon: Texture2D

## Internal or child texture rect representing the play icon overlay.
var play_overlay: TextureRect

## Dedicated child node rendering projected contact drop shadow.
var shadow_rect: Control

## Cached internal [Label] node presenting button text.
var text_label: Label

## Shader material handling ghosting and text drop-shadows.
var label_material: ShaderMaterial

## Internal [ColorRect] node serving as background slab.
var bg_rect: ColorRect

## Shader material controlling metal slab shine and lighting.
var bg_material: ShaderMaterial

## Internal [ColorRect] node providing the border contour.
var border_rect: ColorRect

## Shader material generating border outline hover glow.
var border_material: ShaderMaterial

## Current interpolation weight for active hover shaders.
var current_hover_intensity: float = 0.0

## Tracks whether mouse cursor is inside button bounds.
var is_mouse_over: bool = false

## Tracks whether this button currently holds keyboard or gamepad focus.
var is_focused: bool = false

## Tracks whether mouse button is currently held pressed.
var is_clicking: bool = false

## Initial visual scale recorded at start for reset transitions.
var original_scale: Vector2

## Velocity vector governing damped spring scale oscillations.
var scale_velocity: Vector2 = Vector2.ZERO

## Current horizontal offsets of dual haunting text shadows.
var shadows_x: Array[float] = [0.0, 0.0]

## Target horizontal destination positions for roaming shadows.
var target_shadows_x: Array[float] = [0.0, 0.0]

## Cooldown timers governing when roaming shadows pick targets.
var pace_timers: Array[float] = [0.0, 0.0]

## Randomized movement drift velocities for text shadows.
var walk_speeds: Array[float] = [0.0, 0.0]

## Active tween animating light sweep across button face.
var shine_tween: Tween

## Current 2D tilt deformation applied from cursor offset.
var current_tilt: Vector2 = Vector2.ZERO

## Backed up text string restored after glitch event concludes.
var original_button_text: String = ""

## Countdown timer tracking time until next glitch trigger.
var glitch_timer: float = 0.0

## Indicates whether text glitch corruption is actively running.
var is_glitching: bool = false

## Safety status confirming glitch text parameter is defined.
var can_glitch: bool = false

## Previous control dimensions cached to detect resize changes.
var _last_known_size: Vector2 = Vector2.ZERO

## Tracks if button acts as a chapter card to skip random backgrounds.
var is_chapter_card: bool = false

## Tracks whether this chapter card is currently locked by campaign progression.
var is_chapter_locked: bool = false

## Initial inspector-configured minimum size preserved across locale changes.
var _base_custom_minimum_size: Vector2 = Vector2.ZERO

## Initial authored font size preserved across locale and theme changes.
var _base_font_size: int = 0

## Re-entrancy guard while applying fitted label font size overrides.
var _is_refreshing_size: bool = false

## Unique variant key used to register and release per-instance [MaterialCache] clones.
var _material_variant_key: String = ""

## Original background material retained so its [MaterialCache] variant can be released on delete.
var _bg_base_material: Material = null

## Original border material retained so its [MaterialCache] variant can be released on delete.
var _border_base_material: Material = null

## Original label material retained so its [MaterialCache] variant can be released on delete.
var _label_base_material: Material = null

## Tracks whether this instance incremented [member active_horror_buttons] during runtime ready.
var _is_runtime_registered: bool = false


## Handles engine notifications for layout resizing, locale changes, theme updates, and cleanup.
func _notification(what: int) -> void:
	if what == NOTIFICATION_THEME_CHANGED or what == NOTIFICATION_TRANSLATION_CHANGED:
		if not _is_refreshing_size:
			_refresh_minimum_size()
			_sync_child_rects()
	elif what == NOTIFICATION_RESIZED:
		_sync_child_rects()
	elif what == NOTIFICATION_PREDELETE:
		_release_cached_materials()


## Releases per-instance shader material variants from [MaterialCache] when the button exits/frees.
func _release_cached_materials() -> void:
	if _material_variant_key.is_empty():
		return
	MaterialCache.release_variant(_bg_base_material, _material_variant_key)
	MaterialCache.release_variant(_border_base_material, _material_variant_key)
	MaterialCache.release_variant(_label_base_material, _material_variant_key)
	_bg_base_material = null
	_border_base_material = null
	_label_base_material = null
	bg_material = null
	border_material = null
	label_material = null
	_material_variant_key = ""


## Cleans up active runtime counters, tweens, signal connections, and cached materials on exit.
func _exit_tree() -> void:
	set_process(false)
	is_mouse_over = false
	is_focused = false
	is_clicking = false

	if is_instance_valid(shine_tween):
		shine_tween.kill()
		shine_tween = null

	if button_down.is_connected(_on_button_down):
		button_down.disconnect(_on_button_down)
	if button_up.is_connected(_on_button_up):
		button_up.disconnect(_on_button_up)
	if mouse_entered.is_connected(_on_mouse_entered):
		mouse_entered.disconnect(_on_mouse_entered)
	if mouse_exited.is_connected(_on_mouse_exited):
		mouse_exited.disconnect(_on_mouse_exited)
	if focus_entered.is_connected(_on_focus_entered):
		focus_entered.disconnect(_on_focus_entered)
	if focus_exited.is_connected(_on_focus_exited):
		focus_exited.disconnect(_on_focus_exited)

	if _is_runtime_registered:
		active_horror_buttons = maxi(0, active_horror_buttons - 1)
		_is_runtime_registered = false

	_release_cached_materials()


## Calculates required minimum [Vector2] bounds including text padding.
func _get_minimum_size() -> Vector2:
	if is_chapter_card:
		return card_size

	if not is_instance_valid(text_label):
		_find_internal_nodes()

	var fit_info: Dictionary = _compute_text_layout_fit()
	var required_size: Vector2 = fit_info.get("size", Vector2.ZERO) as Vector2
	var total: Vector2 = required_size + text_padding
	if max_button_width > 0.0:
		total.x = minf(total.x, max_button_width)
	return total


## Computes the fitted font size and measured text dimensions for the active locale.
func _compute_text_layout_fit() -> Dictionary:
	var font: Font = null
	var base_size: int = _base_font_size

	if is_instance_valid(text_label):
		font = text_label.get_theme_font(&"font", &"Label")
		if base_size <= 0:
			base_size = text_label.get_theme_font_size(&"font_size", &"Label")
	else:
		font = get_theme_font(&"font", &"Button")
		if base_size <= 0:
			base_size = get_theme_font_size(&"font_size", &"Button")

	if font == null:
		font = ThemeDB.fallback_font
	if base_size <= 0:
		base_size = ThemeDB.fallback_font_size

	var primary_str: String = custom_text
	if primary_str.is_empty() and is_instance_valid(text_label):
		primary_str = text_label.text
	if primary_str.is_empty():
		primary_str = text

	if font == null or primary_str.is_empty():
		return {"font_size": base_size, "size": Vector2.ZERO}

	var translated_primary: String = tr(primary_str)
	var translated_glitch: String = tr(glitch_text) if not glitch_text.is_empty() else ""

	var single_primary: Vector2 = font.get_string_size(
		translated_primary, HORIZONTAL_ALIGNMENT_CENTER, -1.0, base_size
	)
	var single_glitch: Vector2 = Vector2.ZERO
	if not translated_glitch.is_empty():
		single_glitch = font.get_string_size(
			translated_glitch, HORIZONTAL_ALIGNMENT_CENTER, -1.0, base_size
		)

	var single_size: Vector2 = Vector2(
		maxf(single_primary.x, single_glitch.x), maxf(single_primary.y, single_glitch.y)
	)
	if max_button_width <= 0.0:
		return {"font_size": base_size, "size": single_size}

	var avail_width: float = maxf(1.0, max_button_width - text_padding.x)
	if single_size.x <= avail_width:
		return {"font_size": base_size, "size": single_size}

	var floor_size: int = clampi(min_fit_font_size, 10, base_size)
	var candidate: int = base_size - 2
	while candidate >= floor_size:
		var cand_primary: Vector2 = font.get_string_size(
			translated_primary, HORIZONTAL_ALIGNMENT_CENTER, -1.0, candidate
		)
		var cand_glitch: Vector2 = Vector2.ZERO
		if not translated_glitch.is_empty():
			cand_glitch = font.get_string_size(
				translated_glitch, HORIZONTAL_ALIGNMENT_CENTER, -1.0, candidate
			)
		var cand_size: Vector2 = Vector2(
			maxf(cand_primary.x, cand_glitch.x), maxf(cand_primary.y, cand_glitch.y)
		)
		if cand_size.x <= avail_width:
			return {"font_size": candidate, "size": cand_size}
		candidate -= 2

	var wrap_flags: int = (
		TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND | TextServer.BREAK_ADAPTIVE
	)
	var m_primary: Vector2 = font.get_multiline_string_size(
		translated_primary, HORIZONTAL_ALIGNMENT_CENTER, avail_width, floor_size, -1, wrap_flags
	)
	var m_glitch: Vector2 = Vector2.ZERO
	if not translated_glitch.is_empty():
		m_glitch = font.get_multiline_string_size(
			translated_glitch, HORIZONTAL_ALIGNMENT_CENTER, avail_width, floor_size, -1, wrap_flags
		)
	var line_height: float = font.get_height(floor_size)
	var line_spacing: float = 3.0
	if is_instance_valid(text_label):
		line_spacing = float(text_label.get_theme_constant(&"line_spacing", &"Label"))
	var est_lines: int = maxi(2, int(ceilf(maxf(m_primary.y, m_glitch.y) / maxf(1.0, line_height))))
	var safe_height: float = maxf(
		maxf(m_primary.y, m_glitch.y),
		float(est_lines) * line_height + float(est_lines - 1) * line_spacing
	)
	var bounds: Vector2 = Vector2(minf(avail_width, maxf(m_primary.x, m_glitch.x)), safe_height)
	return {"font_size": floor_size, "size": bounds}


## Updates background shader or rect texture when a preview image is assigned.
func _update_button_image() -> void:
	print("HorrorButton: [", name, "] updating button preview image.")
	if is_instance_valid(bg_material) and button_image != null:
		bg_material.set_shader_parameter("blood_texture", button_image)


## Dynamically loads optional production button textures when the full asset pack is installed.
func _resolve_optional_production_textures() -> void:
	if not AssetAvailability.has_full_production_assets():
		return
	if flashlight_texture == null:
		flashlight_texture = (
			AssetResolver.try_load(DEFAULT_FLASHLIGHT_TEXTURE_PATH, &"horror_button") as Texture2D
		)
	if not is_chapter_card and background_images.is_empty():
		var resolved: Array[Texture2D] = []
		for tex_path: String in DEFAULT_BACKGROUND_IMAGE_PATHS:
			var loaded: Texture2D = AssetResolver.try_load(tex_path, &"horror_button") as Texture2D
			if is_instance_valid(loaded):
				resolved.append(loaded)
		background_images = resolved


## Initializes node components, materials, styling, and signal hooks.
func _ready() -> void:
	set_process(false)
	_base_custom_minimum_size = custom_minimum_size
	mouse_filter = Control.MOUSE_FILTER_STOP
	_find_internal_nodes()
	if is_instance_valid(text_label):
		_base_font_size = text_label.get_theme_font_size(&"font_size", &"Label")
	else:
		_base_font_size = get_theme_font_size(&"font_size", &"Button")
	_configure_child_anchors()

	if is_instance_valid(bg_rect):
		bg_rect.visible = not invisible_background

	if is_instance_valid(text_label) and not custom_text.is_empty():
		text_label.text = custom_text

	_refresh_minimum_size()
	_sync_child_rects()
	_update_corner_cuts()

	if Engine.is_editor_hint():
		return

	print("HorrorButton: [", name, "] initializing runtime state.")
	active_horror_buttons += 1
	_is_runtime_registered = true
	flat = true
	offset_transform_enabled = true
	z_as_relative = true

	var empty_style: StyleBoxEmpty = StyleBoxEmpty.new()
	add_theme_stylebox_override("normal", empty_style)
	add_theme_stylebox_override("hover", empty_style)
	add_theme_stylebox_override("pressed", empty_style)
	add_theme_stylebox_override("disabled", empty_style)
	add_theme_stylebox_override("focus", empty_style)

	randomize()
	original_scale = offset_transform_scale

	Utilities.safe_connect(button_down, _on_button_down)
	Utilities.safe_connect(button_up, _on_button_up)

	glitch_timer = randf_range(min_glitch_time, max_glitch_time)
	_resolve_optional_production_textures()
	_material_variant_key = str(get_instance_id())

	if is_instance_valid(bg_rect) and bg_rect.material is ShaderMaterial:
		_bg_base_material = bg_rect.material
		bg_material = (
			MaterialCache.get_variant(_bg_base_material, _material_variant_key) as ShaderMaterial
		)
		bg_rect.material = bg_material
		bg_material.set_shader_parameter("hover_intensity", 0.0)
		bg_material.set_shader_parameter(
			"blood_offset", Vector2(randf_range(0.0, 100.0), randf_range(0.0, 100.0))
		)
		bg_material.set_shader_parameter("custom_light_texture", flashlight_texture)
		if scratch_texture != null:
			bg_material.set_shader_parameter("scratch_texture", scratch_texture)

		if not is_chapter_card and not background_images.is_empty():
			var random_index: int = randi() % background_images.size()
			bg_material.set_shader_parameter("blood_texture", background_images[random_index])
	else:
		bg_material = null

	if is_instance_valid(border_rect) and border_rect.material is ShaderMaterial:
		_border_base_material = border_rect.material
		border_material = (
			MaterialCache.get_variant(_border_base_material, _material_variant_key)
			as ShaderMaterial
		)
		border_rect.material = border_material
		border_material.set_shader_parameter("hover_intensity", 0.0)
	else:
		border_material = null

	if is_instance_valid(text_label):
		if not custom_text.is_empty():
			text_label.text = custom_text
			original_button_text = custom_text
		else:
			original_button_text = text_label.text

	can_glitch = not glitch_text.is_empty()

	if is_instance_valid(text_label) and text_label.material is ShaderMaterial:
		_label_base_material = text_label.material
		label_material = (
			MaterialCache.get_variant(_label_base_material, _material_variant_key) as ShaderMaterial
		)
		text_label.material = label_material

		for i: int in 2:
			shadows_x[i] = randf_range(-0.5, 1.5)
			target_shadows_x[i] = shadows_x[i]
			pace_timers[i] = randf_range(0.0, 2.0)
			walk_speeds[i] = randf_range(walk_speed * 0.6, walk_speed * 1.4)
	else:
		label_material = null

	Utilities.safe_connect(mouse_entered, _on_mouse_entered)
	Utilities.safe_connect(mouse_exited, _on_mouse_exited)
	Utilities.safe_connect(focus_entered, _on_focus_entered)
	Utilities.safe_connect(focus_exited, _on_focus_exited)

	_refresh_minimum_size()
	_sync_child_rects()
	_update_corner_cuts()


## Synchronizes [member Control.custom_minimum_size] with calculated text bounds.
func _refresh_minimum_size() -> void:
	if _is_refreshing_size:
		return
	_is_refreshing_size = true
	if not is_chapter_card:
		var fit_info: Dictionary = _compute_text_layout_fit()
		var fitted_font_size: int = int(fit_info.get("font_size", _base_font_size))
		if is_instance_valid(text_label) and max_button_width > 0.0 and fitted_font_size > 0:
			text_label.add_theme_font_size_override(&"font_size", fitted_font_size)
		var required_size: Vector2 = fit_info.get("size", Vector2.ZERO) as Vector2
		var calc_min: Vector2 = required_size + text_padding
		if max_button_width > 0.0:
			calc_min.x = minf(calc_min.x, max_button_width)
		var next_x: float = maxf(_base_custom_minimum_size.x, calc_min.x)
		if max_button_width > 0.0:
			next_x = minf(next_x, max_button_width)
		custom_minimum_size = Vector2(next_x, maxf(_base_custom_minimum_size.y, calc_min.y))
	update_minimum_size()
	_is_refreshing_size = false


## Locates internal child nodes and enforces input passthrough filters.
func _find_internal_nodes() -> void:
	for child: Node in get_children():
		if child is Control:
			(child as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE

		if child is Label:
			text_label = child as Label
		elif child is ColorRect and child.name == "Border":
			border_rect = child as ColorRect
		elif child is ColorRect and child.name == "Background":
			bg_rect = child as ColorRect
		elif child is TextureRect and child.name == "PlayOverlay":
			play_overlay = child as TextureRect
		elif child is TextureRect or child.name == "Shadow":
			shadow_rect = child as Control


## Sets full rect anchoring and centering presets for internal children.
func _configure_child_anchors() -> void:
	for node: Control in [bg_rect, border_rect, text_label, shadow_rect]:
		if is_instance_valid(node):
			node.mouse_filter = Control.MOUSE_FILTER_IGNORE
			node.set_anchors_preset(Control.PRESET_FULL_RECT)
			node.offset_left = 0.0
			node.offset_top = 0.0
			node.offset_right = 0.0
			node.offset_bottom = 0.0

	if is_instance_valid(shadow_rect):
		shadow_rect.show_behind_parent = true
		shadow_rect.modulate.a = 0.0

	if is_instance_valid(text_label):
		text_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		text_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		text_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART


## Synchronizes dimensions and pivots to child shaders via [Utilities].
func _sync_child_rects() -> void:
	if size == _last_known_size:
		return

	_last_known_size = size
	Utilities.center_control(self)

	if is_instance_valid(shadow_rect):
		Utilities.center_control(shadow_rect)
	if is_instance_valid(text_label):
		Utilities.center_control(text_label)

	if is_instance_valid(bg_material):
		bg_material.set_shader_parameter("rect_size", size)
	if is_instance_valid(border_material):
		border_material.set_shader_parameter("rect_size", size)
	if is_instance_valid(label_material):
		label_material.set_shader_parameter("rect_size", size)


## Updates corner cut parameters across internal shader materials.
func _update_corner_cuts() -> void:
	if is_instance_valid(bg_material):
		bg_material.set_shader_parameter("corner_cut", corner_cut)
	if is_instance_valid(border_material):
		border_material.set_shader_parameter("corner_cut", corner_cut)


## Marks the button as pressed and enables animation processing.
func _on_button_down() -> void:
	print("HorrorButton: [", name, "] pressed.")
	is_clicking = true
	set_process(true)


## Clears the pressed state and enables release animation processing.
func _on_button_up() -> void:
	print("HorrorButton: [", name, "] released.")
	is_clicking = false
	set_process(true)


## Triggers hover transitions, elevates z-index, and starts sweep tween.
func _on_mouse_entered() -> void:
	print("HorrorButton: [", name, "] mouse hover entered.")
	is_mouse_over = true
	z_index = 2
	set_process(true)
	if is_instance_valid(play_overlay):
		play_overlay.visible = not is_chapter_locked
	_trigger_shine_sweep()


## Resets hover state, lowers z-index, and clears click tracker.
func _on_mouse_exited() -> void:
	print("HorrorButton: [", name, "] mouse hover exited.")
	is_mouse_over = false
	is_clicking = false
	if not is_focused:
		z_index = 0
		if is_instance_valid(play_overlay):
			play_overlay.visible = false
		for i: int in 2:
			pace_timers[i] = 0.0
	set_process(true)


## Activates focus highlight, glow, scale lift, and play overlay without mouse tilt.
func _on_focus_entered() -> void:
	print("HorrorButton: [", name, "] focus entered.")
	is_focused = true
	z_index = 2
	set_process(true)
	if is_instance_valid(play_overlay):
		play_overlay.visible = not is_chapter_locked
	_trigger_shine_sweep()


## Clears focus highlight state when focus leaves and mouse is not hovering.
func _on_focus_exited() -> void:
	print("HorrorButton: [", name, "] focus exited.")
	is_focused = false
	if not is_mouse_over:
		is_clicking = false
		z_index = 0
		if is_instance_valid(play_overlay):
			play_overlay.visible = false
		for i: int in 2:
			pace_timers[i] = 0.0
	set_process(true)


## Plays the specular light sweep animation across the button surface.
func _trigger_shine_sweep() -> void:
	if is_instance_valid(bg_material):
		shine_tween = Utilities.reset_tween(self, shine_tween)
		if is_instance_valid(shine_tween):
			bg_material.set_shader_parameter("sweep_progress", -0.3)
			(
				shine_tween
				. tween_method(
					func(val: float) -> void:
						if is_instance_valid(bg_material):
							bg_material.set_shader_parameter("sweep_progress", val),
					-0.3,
					1.8,
					0.55
				)
				. set_trans(Tween.TRANS_QUAD)
				. set_ease(Tween.EASE_OUT)
			)


## Drives damped spring physics toward target scale via [method MathUtils.damped_spring].
func _update_spring_scale(delta: float, target_scale: Vector2) -> void:
	var sx: Dictionary = MathUtils.damped_spring(
		offset_transform_scale.x,
		target_scale.x,
		scale_velocity.x,
		spring_stiffness,
		spring_damping,
		delta
	)
	var sy: Dictionary = MathUtils.damped_spring(
		offset_transform_scale.y,
		target_scale.y,
		scale_velocity.y,
		spring_stiffness,
		spring_damping,
		delta
	)
	offset_transform_scale.x = sx[&"position"]
	scale_velocity.x = sx[&"velocity"]
	offset_transform_scale.y = sy[&"position"]
	scale_velocity.y = sy[&"velocity"]


## Updates contact shadow position and alpha based on tilt and lift.
func _update_shadow_projection() -> void:
	if not is_instance_valid(shadow_rect):
		return

	var lift: float = current_hover_intensity
	var drop: float = press_depth if is_clicking else 0.0
	var offset: Vector2 = Vector2(
		current_tilt.x * 10.0, (14.0 * lift) + (current_tilt.y * 6.0) - (drop * 0.4)
	)
	shadow_rect.position = offset
	shadow_rect.modulate.a = lift * 0.8
	var shadow_scale: float = 1.0 + (0.04 * lift)
	shadow_rect.scale = Vector2(shadow_scale, shadow_scale)


## Processes 3D parallax tilting, spring scales, and hover settle checks.
func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		set_process(false)
		return

	if size.x <= 0.1 or size.y <= 0.1:
		return

	var target_rotation: float = 0.0
	var tilt_target: Vector2 = Vector2.ZERO
	var target_scale: Vector2 = original_scale

	if is_mouse_over:
		var mouse_pos: Vector2 = get_local_mouse_position()
		var center_x: float = size.x * 0.5
		var center_y: float = size.y * 0.5

		current_hover_intensity = move_toward(current_hover_intensity, 1.0, 3.5 * delta)
		var norm_x: float = clampf((mouse_pos.x - center_x) / center_x, -1.0, 1.0)
		var norm_y: float = clampf((mouse_pos.y - center_y) / center_y, -1.0, 1.0)
		var max_rad: float = deg_to_rad(max_rotation_degrees)
		target_rotation = MathUtils.clamp_angle_rad(max_rad * norm_x, -max_rad, max_rad)
		tilt_target = Vector2(norm_x, norm_y)

		if is_clicking:
			target_scale = press_scale
		else:
			var pitch: float = 1.0 - (absf(norm_y) * 0.04)
			target_scale = hover_scale * Vector2(1.0, pitch)
	elif is_focused:
		current_hover_intensity = move_toward(current_hover_intensity, 1.0, 3.5 * delta)
		target_rotation = 0.0
		tilt_target = Vector2.ZERO
		target_scale = press_scale if is_clicking else hover_scale
	else:
		current_hover_intensity = move_toward(current_hover_intensity, 0.0, 3.0 * delta)
		target_scale = original_scale

	_update_spring_scale(delta, target_scale)
	offset_transform_rotation = lerpf(
		offset_transform_rotation, target_rotation, response_speed * delta
	)
	current_tilt = current_tilt.lerp(tilt_target, response_speed * delta)
	_update_shadow_projection()
	_process_text_heartbeat()

	var is_settled: bool = (
		not is_mouse_over
		and not is_focused
		and not is_clicking
		and current_hover_intensity <= 0.001
		and offset_transform_scale.distance_squared_to(original_scale) <= 0.00001
		and scale_velocity.length_squared() <= 0.0001
		and absf(offset_transform_rotation) <= 0.001
		and current_tilt.length_squared() <= 0.0001
	)

	if is_settled:
		current_hover_intensity = 0.0
		offset_transform_scale = original_scale
		scale_velocity = Vector2.ZERO
		offset_transform_rotation = 0.0
		current_tilt = Vector2.ZERO
		_update_shadow_projection()
		_process_text_heartbeat()

	if is_instance_valid(bg_material):
		bg_material.set_shader_parameter(PARAM_HOVER_INTENSITY, current_hover_intensity)
		bg_material.set_shader_parameter(PARAM_UI_TILT, current_tilt * current_hover_intensity)
		if is_mouse_over and is_instance_valid(bg_rect):
			var local_mouse_pos: Vector2 = bg_rect.get_local_mouse_position()
			var mouse_uv: Vector2 = Vector2(
				local_mouse_pos.x / bg_rect.size.x, local_mouse_pos.y / bg_rect.size.y
			)
			bg_material.set_shader_parameter(PARAM_MOUSE_POS_UV, mouse_uv)
		elif is_focused:
			bg_material.set_shader_parameter(PARAM_MOUSE_POS_UV, Vector2(0.5, 0.5))

	if is_instance_valid(border_material):
		border_material.set_shader_parameter(PARAM_HOVER_INTENSITY, current_hover_intensity)
		border_material.set_shader_parameter(PARAM_UI_TILT, current_tilt * current_hover_intensity)

	if is_instance_valid(label_material):
		label_material.set_shader_parameter(PARAM_HOVER_INTENSITY, current_hover_intensity)
		label_material.set_shader_parameter(PARAM_UI_TILT, current_tilt * current_hover_intensity)

	if is_settled:
		set_process(false)


## Fallback card thumbnail texture used when a [ChapterData] entry has no image assigned.
const FALLBACK_CARD_THUMBNAIL: Texture2D = preload("res://assets/Bella_SDK_Logo.svg")

## Dimmed modulate tint applied to locked chapter cards.
const LOCKED_CHAPTER_MODULATE: Color = Color(0.45, 0.45, 0.45, 0.75)


## Updates locked visual state for a chapter card, dimming the card and hiding play overlay.
func set_chapter_locked(locked: bool) -> void:
	is_chapter_locked = locked
	modulate = LOCKED_CHAPTER_MODULATE if locked else Color.WHITE
	if is_instance_valid(play_overlay) and locked:
		play_overlay.visible = false


## Configures button as a chapter card using [ChapterData] properties.
func setup_chapter_card(
	chapter: ChapterData, fallback_texture: Texture2D = null, is_locked: bool = false
) -> void:
	print("HorrorButton: [", name, "] setup chapter card executed.")
	is_chapter_card = true
	corner_cut = 0.0
	custom_text = ""
	text = ""
	glitch_text = ""
	can_glitch = false
	custom_minimum_size = card_size
	set_chapter_locked(is_locked)

	if not is_inside_tree():
		await ready

	_find_internal_nodes()

	if is_instance_valid(text_label):
		text_label.visible = false

	if is_instance_valid(bg_material):
		bg_material.set_shader_parameter("is_card_mode", true)
		bg_material.set_shader_parameter("corner_cut", 0.0)
		bg_material.set_shader_parameter("hover_intensity", 0.0)
		var card_texture: Texture2D = chapter.image if chapter != null else null
		if card_texture == null:
			card_texture = (
				fallback_texture if fallback_texture != null else FALLBACK_CARD_THUMBNAIL
			)
		bg_material.set_shader_parameter("blood_texture", card_texture)

	if is_instance_valid(border_material):
		border_material.set_shader_parameter("hover_intensity", 0.0)
		border_material.set_shader_parameter("corner_cut", 0.0)

	if is_instance_valid(play_overlay):
		play_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
		play_overlay.z_index = 1
		play_overlay.visible = false
		if play_icon != null:
			play_overlay.texture = play_icon

	set_chapter_locked(is_chapter_locked)
	_update_corner_cuts()
	_sync_child_rects()


## Applies physical heartbeat scaling directly to the text label.
func _process_text_heartbeat() -> void:
	if not is_instance_valid(text_label):
		return

	if current_hover_intensity <= 0.001:
		text_label.scale = Vector2.ONE
		return

	var phase: float = fmod(Time.get_ticks_msec() * 0.0045, PI)
	var beat1: float = pow(clampf(sin(phase * 2.0), 0.0, 1.0), 12.0)
	var beat2: float = pow(clampf(sin((phase - 0.35) * 2.0), 0.0, 1.0), 10.0) * 0.65
	var total_pulse: float = (beat1 + beat2) * pulse_intensity * current_hover_intensity

	text_label.scale = Vector2.ONE + Vector2(total_pulse, total_pulse)
