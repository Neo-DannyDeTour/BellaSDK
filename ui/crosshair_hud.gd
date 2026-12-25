## Manages central crosshair reticle states, aim zoom visuals, and terminal focus scaling.
class_name CrosshairHUD
extends CenterContainer

## Shader parameter name for target acquisition tint blending.
const PARAM_TARGET_TINT: StringName = &"shader_parameter/target_tint_weight"
## Shader parameter name for non-color aim-assist lock-on corner brackets.
const PARAM_LOCK_BRACKET: StringName = &"shader_parameter/lock_bracket_weight"
## Reticle scale applied to the center dot while aim assist is locked on a target.
const LOCK_RETICLE_SCALE: Vector2 = Vector2(1.35, 1.35)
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

## Tracks active target lock state to prevent per-frame tween recreation.
var _is_tint_active: bool = false

## Tracks whether the player has enabled the screen-center crosshair.
var _crosshair_enabled: bool = SettingsSchema.DEFAULT_CROSSHAIR_ENABLED


## Initializes crosshair element default transforms and connects event listeners.
func _ready() -> void:
	print("CrosshairHUD: _ready() called. Initializing reticle elements.")
	set_process(false)
	_initialize_reticle_elements()
	_load_crosshair_preference()
	_connect_signals()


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


## Connects global zoom, terminal interaction, and aim assist signals.
func _connect_signals() -> void:
	print("CrosshairHUD: Connecting global event bus signals.")
	if not Events.player_zoomed.is_connected(_on_player_zoomed):
		Events.player_zoomed.connect(_on_player_zoomed)
	if not Events.terminal_mode_toggled.is_connected(_on_terminal_mode_toggled):
		Events.terminal_mode_toggled.connect(_on_terminal_mode_toggled)
	if Events.has_signal(&"aim_assist_target_acquired"):
		if not Events.aim_assist_target_acquired.is_connected(_on_aim_assist_target_acquired):
			Events.aim_assist_target_acquired.connect(_on_aim_assist_target_acquired)
	if is_instance_valid(GlobalSettings) and GlobalSettings.has_signal(&"setting_changed"):
		if not GlobalSettings.setting_changed.is_connected(_on_setting_changed):
			GlobalSettings.setting_changed.connect(_on_setting_changed)


## Cleans up event connections on tree exit.
func _exit_tree() -> void:
	if is_instance_valid(GlobalSettings) and GlobalSettings.has_signal(&"setting_changed"):
		if GlobalSettings.setting_changed.is_connected(_on_setting_changed):
			GlobalSettings.setting_changed.disconnect(_on_setting_changed)
	if Events.player_zoomed.is_connected(_on_player_zoomed):
		Events.player_zoomed.disconnect(_on_player_zoomed)
	if Events.terminal_mode_toggled.is_connected(_on_terminal_mode_toggled):
		Events.terminal_mode_toggled.disconnect(_on_terminal_mode_toggled)
	if Events.has_signal(&"aim_assist_target_acquired"):
		if Events.aim_assist_target_acquired.is_connected(_on_aim_assist_target_acquired):
			Events.aim_assist_target_acquired.disconnect(_on_aim_assist_target_acquired)


## Loads persisted crosshair visibility preference from [GlobalSettings].
func _load_crosshair_preference() -> void:
	if is_instance_valid(GlobalSettings):
		_crosshair_enabled = GlobalSettings.get_setting_bool(
			SettingsSchema.SECTION_GAMEPLAY,
			SettingsSchema.KEY_CROSSHAIR_ENABLED,
			SettingsSchema.DEFAULT_CROSSHAIR_ENABLED
		)
	visible = _crosshair_enabled


## Updates crosshair visibility immediately when [constant SettingsSchema.KEY_CROSSHAIR_ENABLED]
## changes.
func _on_setting_changed(section: String, key: String, value: Variant) -> void:
	if (
		section == SettingsSchema.SECTION_GAMEPLAY
		and key == SettingsSchema.KEY_CROSSHAIR_ENABLED
		and value is bool
	):
		_crosshair_enabled = value as bool
		visible = _crosshair_enabled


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
	var target_scale: Vector2 = LOCK_RETICLE_SCALE if locked else Vector2.ONE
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
