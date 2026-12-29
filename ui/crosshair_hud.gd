## Manages central crosshair reticle states, aim zoom visuals, interaction prompts, and focus cues.
class_name CrosshairHUD
extends CenterContainer

## Shader parameter name for target acquisition tint blending.
const PARAM_TARGET_TINT: StringName = &"shader_parameter/target_tint_weight"
## Shader parameter name for non-color aim-assist lock-on corner brackets.
const PARAM_LOCK_BRACKET: StringName = &"shader_parameter/lock_bracket_weight"
## Shader parameter name for non-color luminance-adaptive interactable focus ring.
const PARAM_FOCUS_RING: StringName = &"shader_parameter/focus_ring_weight"
## Input action queried for the unified interaction prompt icon and key label.
const ACTION_INTERACT: StringName = &"interact"
## Reticle scale applied to the center dot while aim assist is locked on a target.
const LOCK_RETICLE_SCALE: Vector2 = Vector2(1.35, 1.35)
## Subtle reticle scale applied to the center dot while aiming at a valid interactable.
const FOCUS_RETICLE_SCALE: Vector2 = Vector2(1.18, 1.18)
## Squared pixel threshold for stopping smoothed crosshair assist interpolation.
const ASSIST_CONVERGENCE_THRESHOLD_SQ: float = 0.05
## Optional outer zoom reticle texture path.
const ZOOM_OUTER_TEX_PATH: String = "res://assets/images/UI/UI_Circle_Zoom.png"
## Optional inner zoom reticle texture path.
const ZOOM_INNER_TEX_PATH: String = "res://assets/images/UI/UI_Circle_Zoom_Inner.png"

## The central dot texture of the crosshair.
@onready var center_dot: TextureRect = $CenterDot

## The outer circular texture shown when zooming.
@onready var ui_circle_zoom: TextureRect = $UICircleZoom

## The inner circular texture shown when zooming.
@onready var ui_circle_zoom_inner: TextureRect = $UICircleZoomInner

## Container anchoring the unified interaction prompt below the center reticle.
var interaction_prompt_container: MarginContainer = null

## Procedural health and ammo quick-info overlay flanking the center reticle.
var quick_info_overlay: CrosshairQuickInfo = null

## Texture display node for the active keyboard or gamepad interact icon.
var prompt_key_icon: TextureRect = null

## Styled keycap badge shown when no icon texture is available for the active binding.
var prompt_key_badge: PanelContainer = null

## Label inside [member prompt_key_badge] displaying the bound key or button name.
var prompt_key_label: Label = null

## Label displaying the localized action description for the focused interactable.
var prompt_action_label: Label = null

## Animates the crosshair scaling and transformations.
var crosshair_tween: Tween

## Animates the UI elements when the player enters or exits zoom mode.
var zoom_tween: Tween

## Stores the default dimensions of the center crosshair dot.
var default_crosshair_size: Vector2

## Target screen offset vector for magnetic aim assist visual pull.
var _assist_target_offset: Vector2 = Vector2.ZERO

## Current smoothed offset vector applied to the center crosshair dot.
var _assist_current_offset: Vector2 = Vector2.ZERO

## Tween controlling target tint weight on the adaptable outline shader.
var _tint_tween: Tween

## Tween controlling interactable focus ring weight and subtle reticle scale.
var _focus_tween: Tween

## Tracks active target lock state to prevent per-frame tween recreation.
var _is_tint_active: bool = false

## Tracks whether the player has enabled the screen-center crosshair.
var _crosshair_enabled: bool = SettingsSchema.DEFAULT_CROSSHAIR_ENABLED

## Tracks whether the player has enabled crosshair health and ammo quick-info arcs.
var _quick_info_enabled: bool = SettingsSchema.DEFAULT_CROSSHAIR_QUICK_INFO

## Tracks whether the player has enabled on-screen item prompt text.
var _show_item_prompts: bool = SettingsSchema.DEFAULT_SHOW_ITEM_PROMPTS

## Tracks whether a valid interactable object is currently focused.
var _is_interactable_focused: bool = false

## Tracks whether terminal focus mode is currently active.
var _is_in_terminal_mode: bool = false

## Tracks whether player aim zoom is currently active.
var _is_zooming: bool = false

## Reference to the currently focused interactable node for live locale refreshes.
var _focused_target: Node = null

## Cached prompt text for the currently focused interactable.
var _focused_prompt_text: String = ""


## Initializes crosshair element default transforms and connects event listeners.
func _ready() -> void:
	print("CrosshairHUD: _ready() called. Initializing reticle elements.")
	set_process(false)
	_resolve_prompt_nodes()
	quick_info_overlay = get_node_or_null("QuickInfoOverlay") as CrosshairQuickInfo
	_initialize_reticle_elements()
	_load_crosshair_preference()
	_load_quick_info_preference()
	_load_item_prompt_preference()
	_connect_signals()
	_update_interaction_prompt_visibility()
	_update_quick_info_visibility()


## Refreshes localized interaction prompt text and key label when the active locale changes.
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and _is_interactable_focused:
		_refresh_focused_prompt_text()
		_refresh_interaction_prompt_display()


## Updates smoothed spring offset towards target position while assist is active.
func _process(delta: float) -> void:
	if not is_instance_valid(center_dot):
		set_process(false)
		return

	if not _assist_current_offset.is_finite() or not _assist_target_offset.is_finite():
		_assist_current_offset = Vector2.ZERO
		_assist_target_offset = Vector2.ZERO

	_assist_current_offset = _assist_current_offset.lerp(_assist_target_offset, delta * 16.0)
	var base_center: Vector2 = (size - center_dot.size) * 0.5
	center_dot.position = base_center + _assist_current_offset

	if (
		_assist_current_offset.distance_squared_to(_assist_target_offset)
		< ASSIST_CONVERGENCE_THRESHOLD_SQ
	):
		_assist_current_offset = _assist_target_offset
		center_dot.position = base_center + _assist_current_offset
		if _assist_target_offset == Vector2.ZERO:
			queue_sort()
		set_process(false)


## Resolves optional unified interaction prompt child nodes without failing in minimal tests.
func _resolve_prompt_nodes() -> void:
	interaction_prompt_container = (
		get_node_or_null("InteractionPromptContainer") as MarginContainer
	)
	if not is_instance_valid(interaction_prompt_container):
		return
	var row: Node = interaction_prompt_container.get_node_or_null(
		"InteractionPromptPanel/PromptRow"
	)
	if not is_instance_valid(row):
		return
	prompt_key_icon = row.get_node_or_null("PromptKeyIcon") as TextureRect
	prompt_key_badge = row.get_node_or_null("PromptKeyBadge") as PanelContainer
	prompt_key_label = row.get_node_or_null("PromptKeyBadge/PromptKeyLabel") as Label
	prompt_action_label = row.get_node_or_null("PromptActionLabel") as Label


## Sets default sizes, pivot offsets, and initial visibility for zoom reticles.
func _initialize_reticle_elements() -> void:
	print("CrosshairHUD: Setting initial reticle transformations and pivots.")
	if ui_circle_zoom.texture == null:
		ui_circle_zoom.texture = AssetResolver.get_texture(
			ZOOM_OUTER_TEX_PATH, &"ui_textures", Color(1.0, 1.0, 1.0, 0.35), Vector2i(32, 32)
		)
	if ui_circle_zoom_inner.texture == null:
		ui_circle_zoom_inner.texture = AssetResolver.get_texture(
			ZOOM_INNER_TEX_PATH, &"ui_textures", Color(1.0, 1.0, 1.0, 0.55), Vector2i(16, 16)
		)
	ui_circle_zoom.pivot_offset = ui_circle_zoom.custom_minimum_size / 2.0
	ui_circle_zoom.scale = Vector2.ZERO
	ui_circle_zoom.modulate.a = 0.0
	ui_circle_zoom.hide()

	ui_circle_zoom_inner.pivot_offset = ui_circle_zoom_inner.custom_minimum_size / 2.0
	ui_circle_zoom_inner.scale = Vector2.ZERO
	ui_circle_zoom_inner.modulate.a = 0.0
	ui_circle_zoom_inner.hide()

	default_crosshair_size = center_dot.custom_minimum_size
	if default_crosshair_size == Vector2.ZERO:
		default_crosshair_size = center_dot.size

	if center_dot.texture == null:
		center_dot.texture = _create_default_center_dot_texture()

	var dot_mat: ShaderMaterial = center_dot.material as ShaderMaterial
	if is_instance_valid(dot_mat):
		dot_mat.set_shader_parameter(&"focus_ring_weight", 0.0)


## Generates a crisp 32x32 anti-aliased center dot texture when no external reticle texture is set.
func _create_default_center_dot_texture() -> ImageTexture:
	var tex_size: int = 32
	var img: Image = Image.create_empty(tex_size, tex_size, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.0, 0.0, 0.0, 0.0))
	var center: Vector2 = Vector2(float(tex_size - 1) * 0.5, float(tex_size - 1) * 0.5)
	var inner_r: float = 2.6
	var outer_r: float = 3.8
	for y: int in range(tex_size):
		for x: int in range(tex_size):
			var dist: float = Vector2(float(x), float(y)).distance_to(center)
			if dist <= outer_r:
				var alpha: float = clampf((outer_r - dist) / (outer_r - inner_r), 0.0, 1.0)
				img.set_pixel(x, y, Color(1.0, 1.0, 1.0, alpha))
	return ImageTexture.create_from_image(img)


## Connects global zoom, terminal interaction, aim assist, focus, and input signals.
func _connect_signals() -> void:
	print("CrosshairHUD: Connecting global event bus signals.")
	if not Events.player_zoomed.is_connected(_on_player_zoomed):
		Events.player_zoomed.connect(_on_player_zoomed)
	if not Events.terminal_mode_toggled.is_connected(_on_terminal_mode_toggled):
		Events.terminal_mode_toggled.connect(_on_terminal_mode_toggled)
	if not Events.aim_assist_target_acquired.is_connected(_on_aim_assist_target_acquired):
		Events.aim_assist_target_acquired.connect(_on_aim_assist_target_acquired)
	if not Events.object_focused.is_connected(_on_object_focused):
		Events.object_focused.connect(_on_object_focused)
	if not Events.object_unfocused.is_connected(_on_object_unfocused):
		Events.object_unfocused.connect(_on_object_unfocused)
	if not Events.item_prompts_toggled.is_connected(_on_item_prompts_toggled):
		Events.item_prompts_toggled.connect(_on_item_prompts_toggled)
	if is_instance_valid(GlobalSettings):
		if not GlobalSettings.setting_changed.is_connected(_on_setting_changed):
			GlobalSettings.setting_changed.connect(_on_setting_changed)
	if is_instance_valid(InputHelper):
		if not InputHelper.active_device_changed.is_connected(_on_input_device_changed):
			InputHelper.active_device_changed.connect(_on_input_device_changed)
		if not InputHelper.controller_family_changed.is_connected(_on_controller_family_changed):
			InputHelper.controller_family_changed.connect(_on_controller_family_changed)


## Cleans up event connections and active tweens on tree exit.
func _exit_tree() -> void:
	if _focus_tween and _focus_tween.is_valid():
		_focus_tween.kill()
		_focus_tween = null
	if _tint_tween and _tint_tween.is_valid():
		_tint_tween.kill()
		_tint_tween = null
	if zoom_tween and zoom_tween.is_valid():
		zoom_tween.kill()
		zoom_tween = null
	if crosshair_tween and crosshair_tween.is_valid():
		crosshair_tween.kill()
		crosshair_tween = null
	if is_instance_valid(GlobalSettings):
		if GlobalSettings.setting_changed.is_connected(_on_setting_changed):
			GlobalSettings.setting_changed.disconnect(_on_setting_changed)
	if is_instance_valid(InputHelper):
		if InputHelper.active_device_changed.is_connected(_on_input_device_changed):
			InputHelper.active_device_changed.disconnect(_on_input_device_changed)
		if InputHelper.controller_family_changed.is_connected(_on_controller_family_changed):
			InputHelper.controller_family_changed.disconnect(_on_controller_family_changed)
	if Events.player_zoomed.is_connected(_on_player_zoomed):
		Events.player_zoomed.disconnect(_on_player_zoomed)
	if Events.terminal_mode_toggled.is_connected(_on_terminal_mode_toggled):
		Events.terminal_mode_toggled.disconnect(_on_terminal_mode_toggled)
	if Events.aim_assist_target_acquired.is_connected(_on_aim_assist_target_acquired):
		Events.aim_assist_target_acquired.disconnect(_on_aim_assist_target_acquired)
	if Events.object_focused.is_connected(_on_object_focused):
		Events.object_focused.disconnect(_on_object_focused)
	if Events.object_unfocused.is_connected(_on_object_unfocused):
		Events.object_unfocused.disconnect(_on_object_unfocused)
	if Events.item_prompts_toggled.is_connected(_on_item_prompts_toggled):
		Events.item_prompts_toggled.disconnect(_on_item_prompts_toggled)


## Loads persisted crosshair visibility preference from [GlobalSettings].
func _load_crosshair_preference() -> void:
	if is_instance_valid(GlobalSettings):
		_crosshair_enabled = GlobalSettings.get_setting_bool(
			SettingsSchema.SECTION_GAMEPLAY,
			SettingsSchema.KEY_CROSSHAIR_ENABLED,
			SettingsSchema.DEFAULT_CROSSHAIR_ENABLED
		)
	visible = _crosshair_enabled


## Loads persisted crosshair quick-info arc preference from [GlobalSettings].
func _load_quick_info_preference() -> void:
	if is_instance_valid(GlobalSettings):
		_quick_info_enabled = GlobalSettings.get_setting_bool(
			SettingsSchema.SECTION_GAMEPLAY,
			SettingsSchema.KEY_CROSSHAIR_QUICK_INFO,
			SettingsSchema.DEFAULT_CROSSHAIR_QUICK_INFO
		)


## Loads persisted item prompt visibility preference from [GlobalSettings].
func _load_item_prompt_preference() -> void:
	if is_instance_valid(GlobalSettings):
		_show_item_prompts = GlobalSettings.get_setting_bool(
			SettingsSchema.SECTION_GAMEPLAY,
			SettingsSchema.KEY_SHOW_ITEM_PROMPTS,
			SettingsSchema.DEFAULT_SHOW_ITEM_PROMPTS
		)


## Updates crosshair, prompt visibility, locale, or keybinds when settings change.
func _on_setting_changed(section: String, key: String, value: Variant) -> void:
	if (
		section == SettingsSchema.SECTION_GAMEPLAY
		and key == SettingsSchema.KEY_CROSSHAIR_ENABLED
		and value is bool
	):
		_crosshair_enabled = value as bool
		visible = _crosshair_enabled
		_update_quick_info_visibility()
	elif (
		section == SettingsSchema.SECTION_GAMEPLAY
		and key == SettingsSchema.KEY_CROSSHAIR_QUICK_INFO
		and value is bool
	):
		_quick_info_enabled = value as bool
		_update_quick_info_visibility()
	elif (
		section == SettingsSchema.SECTION_GAMEPLAY
		and key == SettingsSchema.KEY_SHOW_ITEM_PROMPTS
		and value is bool
	):
		_on_item_prompts_toggled(value as bool)
	elif section == SettingsSchema.SECTION_GAMEPLAY and key == SettingsSchema.KEY_LANGUAGE:
		if _is_interactable_focused:
			_refresh_focused_prompt_text()
			_refresh_interaction_prompt_display()
	elif section == SettingsSchema.SECTION_CONTROLS:
		if _is_interactable_focused:
			_refresh_interaction_prompt_display()


## Updates unified prompt visibility when [signal Events.item_prompts_toggled] fires.
func _on_item_prompts_toggled(enabled: bool) -> void:
	_show_item_prompts = enabled
	_update_interaction_prompt_visibility()


## Refreshes displayed interact key or gamepad icon when active input device changes.
func _on_input_device_changed(_device_type: int, _joypad_id: int) -> void:
	if _is_interactable_focused:
		_refresh_interaction_prompt_display()


## Refreshes displayed gamepad icon when connected controller family changes.
func _on_controller_family_changed(_family: String) -> void:
	if _is_interactable_focused:
		_refresh_interaction_prompt_display()


## Displays the unified prompt and activates the crosshair focus cue on object focus.
func _on_object_focused(text: String, caller: Node) -> void:
	if caller is TTSInteractComponent:
		return
	if (
		_is_interactable_focused
		and is_instance_valid(_focused_target)
		and is_instance_valid(caller)
		and _focused_target.is_ancestor_of(caller)
	):
		return

	_is_interactable_focused = true
	_focused_target = caller
	var cleaned_text: String = text.strip_edges()
	if cleaned_text.is_empty():
		cleaned_text = InteractionScanner.resolve_target_prompt_text(caller)
	_focused_prompt_text = cleaned_text

	_refresh_interaction_prompt_display()
	_update_interaction_prompt_visibility()
	_apply_interact_focus_visuals(not _is_in_terminal_mode)


## Clears the unified prompt and crosshair focus cue when focus leaves an interactable.
func _on_object_unfocused(caller: Node) -> void:
	if (
		caller != null
		and is_instance_valid(_focused_target)
		and caller != _focused_target
		and not _focused_target.is_ancestor_of(caller)
	):
		return

	_is_interactable_focused = false
	_focused_target = null
	_focused_prompt_text = ""

	_update_interaction_prompt_visibility()
	_apply_interact_focus_visuals(false)


## Returns true when an interactable object is currently focused by the reticle.
func is_interactable_focused() -> bool:
	return _is_interactable_focused


## Returns true when the unified HUD interaction prompt container is currently visible.
func is_interaction_prompt_visible() -> bool:
	return is_instance_valid(interaction_prompt_container) and interaction_prompt_container.visible


## Re-resolves localized prompt text from the focused target after a locale change.
func _refresh_focused_prompt_text() -> void:
	if is_instance_valid(_focused_target):
		_focused_prompt_text = InteractionScanner.resolve_target_prompt_text(_focused_target)
	elif not _focused_prompt_text.is_empty():
		_focused_prompt_text = tr(_focused_prompt_text)


## Populates the unified prompt key icon, keycap fallback label, and action description.
func _refresh_interaction_prompt_display() -> void:
	if not is_instance_valid(interaction_prompt_container):
		return

	var key_label: String = "E"
	var icon_tex: Texture2D = null
	if is_instance_valid(InputHelper):
		key_label = InputHelper.get_action_key_label(ACTION_INTERACT, "E")
		icon_tex = InputHelper.get_action_icon(ACTION_INTERACT)

	if is_instance_valid(prompt_key_icon):
		prompt_key_icon.texture = icon_tex
		prompt_key_icon.visible = icon_tex != null

	if is_instance_valid(prompt_key_badge):
		prompt_key_badge.visible = icon_tex == null

	if is_instance_valid(prompt_key_label):
		prompt_key_label.text = key_label

	if is_instance_valid(prompt_action_label):
		prompt_action_label.text = _focused_prompt_text


## Updates prompt container visibility from focus, settings, terminal, and zoom state.
func _update_interaction_prompt_visibility() -> void:
	if not is_instance_valid(interaction_prompt_container):
		return
	var should_show: bool = (
		_is_interactable_focused
		and _show_item_prompts
		and not _is_in_terminal_mode
		and not _is_zooming
		and not _focused_prompt_text.is_empty()
	)
	interaction_prompt_container.visible = should_show


## Updates quick-info arc overlay visibility from crosshair, quick-info, zoom, and terminal state.
func _update_quick_info_visibility() -> void:
	if not is_instance_valid(quick_info_overlay):
		return
	var should_show: bool = (
		_crosshair_enabled and _quick_info_enabled and not _is_zooming and not _is_in_terminal_mode
	)
	quick_info_overlay.visible = should_show


## Returns desired center dot scale honoring aim-assist precedence over interact focus.
func _get_desired_reticle_scale() -> Vector2:
	if _is_tint_active:
		return LOCK_RETICLE_SCALE
	if _is_interactable_focused and not _is_in_terminal_mode:
		return FOCUS_RETICLE_SCALE
	return Vector2.ONE


## Updates the luminance-adaptive focus ring shader weight and subtle reticle scale cue.
func _apply_interact_focus_visuals(focused: bool) -> void:
	if not is_instance_valid(center_dot):
		return

	if _focus_tween and _focus_tween.is_valid():
		_focus_tween.kill()

	var dot_size: Vector2 = center_dot.size
	if dot_size == Vector2.ZERO:
		dot_size = default_crosshair_size
	center_dot.pivot_offset = dot_size * 0.5

	var target_ring: float = 1.0 if focused else 0.0
	var target_scale: Vector2 = _get_desired_reticle_scale()
	var mat: ShaderMaterial = center_dot.material as ShaderMaterial
	var reduce_motion: bool = (
		is_instance_valid(VisualSafetyManager) and VisualSafetyManager.is_reduce_motion_active()
	)

	if reduce_motion:
		if not _is_tint_active:
			center_dot.scale = target_scale
		if is_instance_valid(mat):
			mat.set_shader_parameter(&"focus_ring_weight", target_ring)
		return

	var duration: float = 0.12 if focused else 0.18
	_focus_tween = (create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(
		Tween.EASE_OUT
	))
	if not _is_tint_active:
		_focus_tween.tween_property(center_dot, "scale", target_scale, duration)
	if is_instance_valid(mat):
		_focus_tween.tween_property(mat, NodePath(PARAM_FOCUS_RING), target_ring, duration)


## Pulls center dot toward target screen position and blends target tint on state change.
func _on_aim_assist_target_acquired(has_target: bool, screen_pos: Vector2 = Vector2.ZERO) -> void:
	if not is_instance_valid(center_dot):
		return

	var valid_target: bool = has_target and screen_pos.is_finite() and screen_pos != Vector2.ZERO

	var new_target_offset: Vector2 = Vector2.ZERO
	if valid_target:
		var viewport_center: Vector2 = get_viewport_rect().size * 0.5
		var delta_to_target: Vector2 = screen_pos - viewport_center
		var dist: float = delta_to_target.length()
		if dist > 0.001:
			var pull_distance: float = minf(dist * 0.35, 50.0)
			new_target_offset = (delta_to_target / dist) * pull_distance

	var offset_changed: bool = new_target_offset.distance_squared_to(_assist_target_offset) > 0.0001
	_assist_target_offset = new_target_offset

	if (
		offset_changed
		or (
			_assist_current_offset.distance_squared_to(_assist_target_offset)
			>= ASSIST_CONVERGENCE_THRESHOLD_SQ
		)
	):
		set_process(true)

	if valid_target != _is_tint_active:
		_is_tint_active = valid_target
		_apply_target_lock_visuals(_is_tint_active)


## Returns true when aim assist currently has an active target lock.
func is_target_locked() -> bool:
	return _is_tint_active


## Updates both color tint and non-color lock-on bracket/scale cues on the center reticle.
func _apply_target_lock_visuals(locked: bool) -> void:
	if not is_instance_valid(center_dot):
		return

	if _tint_tween and _tint_tween.is_valid():
		_tint_tween.kill()

	var dot_size: Vector2 = center_dot.size
	if dot_size == Vector2.ZERO:
		dot_size = default_crosshair_size
	center_dot.pivot_offset = dot_size * 0.5

	var target_weight: float = 1.0 if locked else 0.0
	var target_scale: Vector2 = _get_desired_reticle_scale()
	var mat: ShaderMaterial = center_dot.material as ShaderMaterial
	var reduce_motion: bool = (
		is_instance_valid(VisualSafetyManager) and VisualSafetyManager.is_reduce_motion_active()
	)

	if reduce_motion:
		center_dot.scale = target_scale
		if is_instance_valid(mat):
			mat.set_shader_parameter(&"target_tint_weight", target_weight)
			mat.set_shader_parameter(&"lock_bracket_weight", target_weight)
		return

	var duration: float = 0.15 if locked else 0.25
	_tint_tween = (create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(
		Tween.EASE_OUT
	))
	_tint_tween.tween_property(center_dot, "scale", target_scale, duration)
	if is_instance_valid(mat):
		_tint_tween.tween_property(mat, NodePath(PARAM_TARGET_TINT), target_weight, duration)
		_tint_tween.tween_property(mat, NodePath(PARAM_LOCK_BRACKET), target_weight, duration)


## Tweens reticle rings when entering or exiting aim zoom.
## [param is_zooming] True if the player is actively zoomed in.
func _on_player_zoomed(is_zooming: bool) -> void:
	print("CrosshairHUD: _on_player_zoomed() called. State: ", is_zooming)
	_is_zooming = is_zooming
	_update_interaction_prompt_visibility()
	_update_quick_info_visibility()

	if zoom_tween and zoom_tween.is_valid():
		zoom_tween.kill()

	zoom_tween = (create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(
		Tween.EASE_OUT
	))

	if is_zooming:
		center_dot.hide()
		ui_circle_zoom.show()
		ui_circle_zoom_inner.show()

		ui_circle_zoom.scale = Vector2.ZERO
		ui_circle_zoom.modulate.a = 0.0
		ui_circle_zoom_inner.scale = Vector2.ZERO
		ui_circle_zoom_inner.modulate.a = 0.0

		zoom_tween.tween_property(ui_circle_zoom, "scale", Vector2.ONE, 0.5).from(Vector2.ZERO)
		zoom_tween.tween_property(ui_circle_zoom, "modulate:a", 1.0, 0.3).from(0.0)
		zoom_tween.tween_property(ui_circle_zoom, "rotation", deg_to_rad(15), 1.0).from(0.0)

		zoom_tween.tween_property(ui_circle_zoom_inner, "scale", Vector2.ONE, 0.5).from(
			Vector2.ZERO
		)
		zoom_tween.tween_property(ui_circle_zoom_inner, "modulate:a", 0.1, 0.3).from(0.0)
		zoom_tween.tween_property(ui_circle_zoom_inner, "rotation", deg_to_rad(-45), 1.0).from(0.0)
	else:
		center_dot.show()
		zoom_tween.tween_property(ui_circle_zoom, "scale", Vector2.ZERO, 0.5)
		zoom_tween.tween_property(ui_circle_zoom, "modulate:a", 0.0, 0.3)
		zoom_tween.tween_property(ui_circle_zoom, "rotation", deg_to_rad(0), 0.25)

		zoom_tween.tween_property(ui_circle_zoom_inner, "scale", Vector2.ZERO, 0.5)
		zoom_tween.tween_property(ui_circle_zoom_inner, "modulate:a", 0.0, 0.3)
		zoom_tween.tween_property(ui_circle_zoom_inner, "rotation", deg_to_rad(0), 0.25)

		zoom_tween.finished.connect(_on_zoom_out_finished)


## Callback triggered when zoom out tween completes to hide inner nodes.
func _on_zoom_out_finished() -> void:
	ui_circle_zoom.hide()
	ui_circle_zoom_inner.hide()


## Expands the crosshair dot into terminal interaction bounds.
## [param is_active] True if the player is currently focused on an active terminal.
func _on_terminal_mode_toggled(is_active: bool) -> void:
	print("CrosshairHUD: Terminal mode toggled: ", is_active)
	_is_in_terminal_mode = is_active
	_update_interaction_prompt_visibility()
	_update_quick_info_visibility()
	_apply_interact_focus_visuals(_is_interactable_focused and not _is_in_terminal_mode)

	if crosshair_tween and crosshair_tween.is_valid():
		crosshair_tween.kill()

	crosshair_tween = (create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(
		Tween.EASE_OUT
	))

	if is_active:
		var target_size: Vector2 = Vector2(16.0, 16.0)
		crosshair_tween.tween_property(center_dot, "custom_minimum_size", target_size, 0.3)
		crosshair_tween.tween_property(center_dot, "size", target_size, 0.3)
	else:
		crosshair_tween.tween_property(
			center_dot, "custom_minimum_size", default_crosshair_size, 0.3
		)
		crosshair_tween.tween_property(center_dot, "size", default_crosshair_size, 0.3)
