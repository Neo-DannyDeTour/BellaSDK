## Procedural crosshair quick-info overlay rendering left health and right magazine ammo arcs.
## Mirrors Half-Life 2 [code]CHUDQuickInfo[/code] with zero-allocation [method _draw] buffers.
class_name CrosshairQuickInfo
extends Control

## Number of angular segments used to tessellate each curved bracket arc.
const ARC_SEGMENTS: int = 16

## Centerline radius in pixels from the reticle center to each curved arc.
const ARC_RADIUS: float = 38.0

## Radial thickness in pixels of the health and ammo fill bars.
const ARC_THICKNESS: float = 4.5

## Radial padding in pixels added around each arc for the dark contrast backing outline.
const BACKING_PADDING: float = 1.5

## Angular padding in radians added to each end of the dark contrast backing outline.
const BACKING_ANGLE_PADDING: float = 0.035

## Half-span in radians for each vertical bracket arc (~42 degrees above and below horizontal).
const ARC_HALF_SPAN: float = 0.733038

## Default player maximum health capacity matching player scene defaults.
const DEFAULT_MAX_HEALTH: int = 300

## Opacity when an arc has recently updated or is in a steady warning state.
const ACTIVE_ALPHA: float = 0.88

## Opacity when an arc has been unchanged for longer than [constant IDLE_HOLD_DURATION].
const IDLE_ALPHA: float = 0.22

## Duration in seconds an updated arc remains at full opacity before dimming.
const IDLE_HOLD_DURATION: float = 2.0

## Duration in seconds for an idle arc to fade from active to idle opacity.
const IDLE_FADE_DURATION: float = 0.6

## Angular frequency (radians/sec) for gentle warning pulses when visual safety is inactive.
const WARNING_PULSE_SPEED: float = 5.0

## Neutral fill color used for healthy status, ready magazine ammo, and infinite ammo.
const COLOR_NEUTRAL: Color = Color(0.92, 0.96, 1.0, 1.0)

## Dark backing outline color drawn behind each arc for legibility on bright surfaces.
const COLOR_BACKING: Color = Color(0.04, 0.05, 0.07, 0.58)

## Subtle empty-track color drawn inside the backing along the full arc span.
const COLOR_TRACK: Color = Color(1.0, 1.0, 1.0, 0.14)

## Current tracked player health points.
var current_health: int = DEFAULT_MAX_HEALTH

## Current tracked player maximum health capacity.
var max_health: int = DEFAULT_MAX_HEALTH

## Whether infinite ammunition mode is currently enabled.
var is_infinite_ammo: bool = false

## Currently loaded rounds in the active firearm magazine.
var _current_ammo: int = 0

## Maximum magazine capacity of the active firearm.
var _ammo_capacity: int = 0

## Whether the currently equipped weapon consumes ammunition.
var _active_weapon_uses_ammo: bool = false

## Cached lookup mapping weapon identifiers to whether they consume ammunition.
var _weapon_uses_ammo_by_id: Dictionary[String, bool] = {}

## Current opacity for the left health arc.
var _health_alpha: float = IDLE_ALPHA

## Remaining hold time in seconds before the health arc starts dimming.
var _health_hold_remaining: float = 0.0

## Current opacity for the right ammo arc.
var _ammo_alpha: float = IDLE_ALPHA

## Remaining hold time in seconds before the ammo arc starts dimming.
var _ammo_hold_remaining: float = 0.0

## Accumulated time in seconds driving warning pulse animation when motion is allowed.
var _warning_pulse_time: float = 0.0

## Reusable vertex buffer for zero-allocation arc rendering.
var _polygon_points: PackedVector2Array = PackedVector2Array()

## Reusable vertex color buffer for zero-allocation arc rendering.
var _polygon_colors: PackedColorArray = PackedColorArray()

## Pre-computed triangle index buffer for arc strip triangulation.
var _triangle_indices: PackedInt32Array = PackedInt32Array()


## Pre-allocates reusable polygon draw buffers for zero-allocation arc rendering.
func _init() -> void:
	var vert_count: int = (ARC_SEGMENTS + 1) * 2
	_polygon_points.resize(vert_count)
	_polygon_colors.resize(vert_count)
	_triangle_indices.resize(ARC_SEGMENTS * 6)
	for s: int in range(ARC_SEGMENTS):
		var o0: int = s * 2
		var i0: int = o0 + 1
		var o1: int = o0 + 2
		var i1: int = o0 + 3
		var base_idx: int = s * 6
		_triangle_indices[base_idx] = o0
		_triangle_indices[base_idx + 1] = o1
		_triangle_indices[base_idx + 2] = i1
		_triangle_indices[base_idx + 3] = o0
		_triangle_indices[base_idx + 4] = i1
		_triangle_indices[base_idx + 5] = i0


## Configures input pass-through, disables idle processing, and connects event listeners.
func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_process(false)
	set_physics_process(false)

	if is_instance_valid(GlobalSettings):
		is_infinite_ammo = GlobalSettings.get_setting_bool(
			SettingsSchema.SECTION_ACCESSIBILITY,
			SettingsSchema.KEY_INFINITE_AMMO,
			SettingsSchema.DEFAULT_INFINITE_AMMO
		)

	_connect_signals()
	queue_redraw()


## Disconnects all global event listeners cleanly on tree exit.
func _exit_tree() -> void:
	if not is_instance_valid(Events):
		return
	if Events.player_health_changed.is_connected(_on_player_health_changed):
		Events.player_health_changed.disconnect(_on_player_health_changed)
	if Events.player_max_health_increased.is_connected(_on_player_max_health_increased):
		Events.player_max_health_increased.disconnect(_on_player_max_health_increased)
	if Events.weapon_ammo_changed.is_connected(_on_weapon_ammo_changed):
		Events.weapon_ammo_changed.disconnect(_on_weapon_ammo_changed)
	if Events.active_weapon_changed.is_connected(_on_active_weapon_changed):
		Events.active_weapon_changed.disconnect(_on_active_weapon_changed)
	if Events.weapon_slots_updated.is_connected(_on_weapon_slots_updated):
		Events.weapon_slots_updated.disconnect(_on_weapon_slots_updated)
	if Events.infinite_ammo_toggled.is_connected(_on_infinite_ammo_toggled):
		Events.infinite_ammo_toggled.disconnect(_on_infinite_ammo_toggled)
	if Events.reduce_motion_toggled.is_connected(_on_visual_safety_changed):
		Events.reduce_motion_toggled.disconnect(_on_visual_safety_changed)
	if Events.photosensitivity_mode_toggled.is_connected(_on_visual_safety_changed):
		Events.photosensitivity_mode_toggled.disconnect(_on_visual_safety_changed)


## Stops per-frame processing when hidden and refreshes processing state when shown.
func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED:
		if not visible:
			set_process(false)
		else:
			_refresh_process_state()
			queue_redraw()


## Advances idle dimming timers and optional warning pulse, disabling itself once settled.
func _process(delta: float) -> void:
	if not visible:
		set_process(false)
		return

	var steady_warning: bool = should_use_steady_warning()
	var health_warn: bool = is_low_health()
	var ammo_warn: bool = is_ammo_arc_visible() and is_low_or_empty_ammo()

	_step_health_alpha(delta, health_warn)
	_step_ammo_alpha(delta, ammo_warn)

	var pulse_active: bool = (health_warn or ammo_warn) and not steady_warning
	if pulse_active:
		_warning_pulse_time += delta
	else:
		_warning_pulse_time = 0.0

	queue_redraw()

	if not _needs_processing():
		set_process(false)


## Renders the left health arc and, when applicable, the right magazine ammo arc.
func _draw() -> void:
	var center: Vector2 = size * 0.5
	var inner_r: float = ARC_RADIUS - ARC_THICKNESS * 0.5
	var outer_r: float = ARC_RADIUS + ARC_THICKNESS * 0.5

	var health_ratio: float = get_health_ratio()
	var health_color: Color = get_health_color()
	var health_opacity: float = _resolve_effective_alpha(_health_alpha, is_low_health())
	_draw_left_arc(center, inner_r, outer_r, health_ratio, health_color, health_opacity)

	if is_ammo_arc_visible():
		var ammo_ratio: float = get_ammo_ratio()
		var ammo_color: Color = get_ammo_color()
		var ammo_opacity: float = _resolve_effective_alpha(_ammo_alpha, is_low_or_empty_ammo())
		_draw_right_arc(center, inner_r, outer_r, ammo_ratio, ammo_color, ammo_opacity)


## Returns normalized player health fill ratio in [0.0, 1.0].
func get_health_ratio() -> float:
	if max_health <= 0:
		return 0.0
	return clampf(float(current_health) / float(max_health), 0.0, 1.0)


## Returns normalized magazine ammo fill ratio in [0.0, 1.0] (1.0 during infinite ammo).
func get_ammo_ratio() -> float:
	if is_infinite_ammo:
		return 1.0
	if _ammo_capacity <= 0:
		return 0.0
	return clampf(float(_current_ammo) / float(_ammo_capacity), 0.0, 1.0)


## Returns true when the right magazine ammo arc should be rendered.
func is_ammo_arc_visible() -> bool:
	return _active_weapon_uses_ammo


## Returns true when player health is at or below [constant PlayerStatusHUD.LOW_HEALTH_THRESHOLD].
func is_low_health() -> bool:
	return current_health <= PlayerStatusHUD.LOW_HEALTH_THRESHOLD


## Returns true when loaded magazine ammo is empty or below low-ammo threshold.
func is_low_or_empty_ammo() -> bool:
	if is_infinite_ammo or not _active_weapon_uses_ammo:
		return false
	if _current_ammo <= 0:
		return true
	if _ammo_capacity > 0:
		return get_ammo_ratio() < AmmoHUD.LOW_AMMO_RATIO_THRESHOLD
	return false


## Returns the active tint color for the left health arc.
func get_health_color() -> Color:
	if is_low_health():
		return PlayerStatusHUD.LOW_HEALTH_PULSE_COLOR
	return COLOR_NEUTRAL


## Returns the active tint color for the right magazine ammo arc.
func get_ammo_color() -> Color:
	if is_infinite_ammo:
		return COLOR_NEUTRAL
	if _current_ammo <= 0:
		return WeaponSlotHUD.COLOR_AMMO_EMPTY
	if _ammo_capacity > 0 and get_ammo_ratio() < AmmoHUD.LOW_AMMO_RATIO_THRESHOLD:
		return WeaponSlotHUD.COLOR_AMMO_LOW
	return COLOR_NEUTRAL


## Returns true when warning states must render as steady tints without pulsing animation.
func should_use_steady_warning() -> bool:
	if not is_instance_valid(VisualSafetyManager):
		return false
	return (
		VisualSafetyManager.is_reduce_motion_active()
		or VisualSafetyManager.is_photosensitivity_active()
	)


## Returns true when a warning pulse animation is currently active.
func is_warning_pulsing() -> bool:
	if not visible or should_use_steady_warning():
		return false
	return is_low_health() or (is_ammo_arc_visible() and is_low_or_empty_ammo())


## Returns the current opacity of the left health arc.
func get_health_alpha() -> float:
	return _health_alpha


## Returns the current opacity of the right ammo arc.
func get_ammo_alpha() -> float:
	return _ammo_alpha


## Connects health, weapon, ammo, and visual safety signals on [Events].
func _connect_signals() -> void:
	if not is_instance_valid(Events):
		return
	if not Events.player_health_changed.is_connected(_on_player_health_changed):
		Events.player_health_changed.connect(_on_player_health_changed)
	if not Events.player_max_health_increased.is_connected(_on_player_max_health_increased):
		Events.player_max_health_increased.connect(_on_player_max_health_increased)
	if not Events.weapon_ammo_changed.is_connected(_on_weapon_ammo_changed):
		Events.weapon_ammo_changed.connect(_on_weapon_ammo_changed)
	if not Events.active_weapon_changed.is_connected(_on_active_weapon_changed):
		Events.active_weapon_changed.connect(_on_active_weapon_changed)
	if not Events.weapon_slots_updated.is_connected(_on_weapon_slots_updated):
		Events.weapon_slots_updated.connect(_on_weapon_slots_updated)
	if not Events.infinite_ammo_toggled.is_connected(_on_infinite_ammo_toggled):
		Events.infinite_ammo_toggled.connect(_on_infinite_ammo_toggled)
	if not Events.reduce_motion_toggled.is_connected(_on_visual_safety_changed):
		Events.reduce_motion_toggled.connect(_on_visual_safety_changed)
	if not Events.photosensitivity_mode_toggled.is_connected(_on_visual_safety_changed):
		Events.photosensitivity_mode_toggled.connect(_on_visual_safety_changed)


## Updates tracked health points and brightens the left health arc.
func _on_player_health_changed(new_health: int) -> void:
	current_health = maxi(0, new_health)
	if current_health > max_health:
		max_health = current_health
	_brighten_health_arc()
	_refresh_process_state()
	queue_redraw()


## Expands maximum health capacity and brightens the left health arc.
func _on_player_max_health_increased(amount: int) -> void:
	if amount <= 0:
		return
	max_health += amount
	_brighten_health_arc()
	_refresh_process_state()
	queue_redraw()


## Updates active firearm magazine counts and brightens the right ammo arc.
func _on_weapon_ammo_changed(current: int, _reserve: int, capacity: int) -> void:
	_active_weapon_uses_ammo = true
	_current_ammo = maxi(0, current)
	_ammo_capacity = maxi(0, capacity)
	_brighten_ammo_arc()
	_refresh_process_state()
	queue_redraw()


## Synchronizes ammo arc visibility when the active weapon changes.
func _on_active_weapon_changed(weapon_id: String) -> void:
	if _weapon_uses_ammo_by_id.has(weapon_id):
		_active_weapon_uses_ammo = _weapon_uses_ammo_by_id[weapon_id]
	if _active_weapon_uses_ammo:
		_brighten_ammo_arc()
	_refresh_process_state()
	queue_redraw()


## Synchronizes weapon-slot ammo usage lookup and hides the right arc on melee weapons.
func _on_weapon_slots_updated(
	snapshot: Array[Dictionary], active_slot_index: int, _pending_slot_index: int, _show_hud: bool
) -> void:
	for entry: Dictionary in snapshot:
		var occupied: bool = entry.get("occupied", false) == true
		if not occupied:
			continue
		var weapon_id: String = str(entry.get("weapon_id", ""))
		if not weapon_id.is_empty():
			_weapon_uses_ammo_by_id[weapon_id] = entry.get("uses_ammo", false) == true

	if active_slot_index >= 0 and active_slot_index < snapshot.size():
		var active_entry: Dictionary = snapshot[active_slot_index]
		var is_occupied: bool = active_entry.get("occupied", false) == true
		_active_weapon_uses_ammo = is_occupied and active_entry.get("uses_ammo", false) == true
	else:
		_active_weapon_uses_ammo = false

	if _active_weapon_uses_ammo:
		_brighten_ammo_arc()
	_refresh_process_state()
	queue_redraw()


## Updates infinite ammo display state and refreshes the right ammo arc.
func _on_infinite_ammo_toggled(enabled: bool) -> void:
	is_infinite_ammo = enabled
	if _active_weapon_uses_ammo:
		_brighten_ammo_arc()
	_refresh_process_state()
	queue_redraw()


## Refreshes steady-tint warning state when reduce-motion or photosensitivity toggles.
func _on_visual_safety_changed(_is_active: bool) -> void:
	if should_use_steady_warning():
		_warning_pulse_time = 0.0
	_refresh_process_state()
	queue_redraw()


## Restores left health arc to active opacity and resets its idle hold timer.
func _brighten_health_arc() -> void:
	_health_alpha = ACTIVE_ALPHA
	_health_hold_remaining = IDLE_HOLD_DURATION


## Restores right ammo arc to active opacity and resets its idle hold timer.
func _brighten_ammo_arc() -> void:
	_ammo_alpha = ACTIVE_ALPHA
	_ammo_hold_remaining = IDLE_HOLD_DURATION


## Advances left health arc hold timer and fades toward idle opacity when not warning.
func _step_health_alpha(delta: float, is_warning: bool) -> void:
	if is_warning:
		_health_alpha = ACTIVE_ALPHA
		_health_hold_remaining = 0.0
		return
	if _health_hold_remaining > 0.0:
		_health_hold_remaining = maxf(0.0, _health_hold_remaining - delta)
		return
	if _health_alpha > IDLE_ALPHA:
		var fade_rate: float = (ACTIVE_ALPHA - IDLE_ALPHA) / maxf(IDLE_FADE_DURATION, 0.001)
		_health_alpha = maxf(IDLE_ALPHA, _health_alpha - fade_rate * delta)


## Advances right ammo arc hold timer and fades toward idle opacity when not warning.
func _step_ammo_alpha(delta: float, is_warning: bool) -> void:
	if not _active_weapon_uses_ammo:
		_ammo_alpha = IDLE_ALPHA
		_ammo_hold_remaining = 0.0
		return
	if is_warning:
		_ammo_alpha = ACTIVE_ALPHA
		_ammo_hold_remaining = 0.0
		return
	if _ammo_hold_remaining > 0.0:
		_ammo_hold_remaining = maxf(0.0, _ammo_hold_remaining - delta)
		return
	if _ammo_alpha > IDLE_ALPHA:
		var fade_rate: float = (ACTIVE_ALPHA - IDLE_ALPHA) / maxf(IDLE_FADE_DURATION, 0.001)
		_ammo_alpha = maxf(IDLE_ALPHA, _ammo_alpha - fade_rate * delta)


## Returns true if any hold timer, fade transition, or allowed warning pulse needs per-frame ticks.
func _needs_processing() -> bool:
	if not visible:
		return false
	if is_warning_pulsing():
		return true
	if not is_low_health() and (_health_hold_remaining > 0.0 or _health_alpha > IDLE_ALPHA):
		return true
	if (
		_active_weapon_uses_ammo
		and not is_low_or_empty_ammo()
		and (_ammo_hold_remaining > 0.0 or _ammo_alpha > IDLE_ALPHA)
	):
		return true
	return false


## Enables or disables [method _process] to guarantee zero idle CPU overhead.
func _refresh_process_state() -> void:
	set_process(_needs_processing())


## Computes final draw opacity applying gentle warning modulation only when visual safety allows.
func _resolve_effective_alpha(base_alpha: float, is_warning: bool) -> float:
	if not is_warning:
		return base_alpha
	if should_use_steady_warning():
		return ACTIVE_ALPHA
	var wave: float = 0.5 + 0.5 * sin(_warning_pulse_time * WARNING_PULSE_SPEED)
	return ACTIVE_ALPHA * lerpf(0.65, 1.0, wave)


## Draws the left curved health bracket with dark backing, subtle track, and bottom-to-top fill.
func _draw_left_arc(
	center: Vector2, inner_r: float, outer_r: float, ratio: float, fill_color: Color, opacity: float
) -> void:
	var bottom_angle: float = PI - ARC_HALF_SPAN
	var top_angle: float = PI + ARC_HALF_SPAN
	_draw_arc_backing_and_track(center, inner_r, outer_r, bottom_angle, top_angle, opacity)

	if ratio > 0.001:
		var fill_end: float = lerpf(bottom_angle, top_angle, ratio)
		var tinted: Color = Color(fill_color.r, fill_color.g, fill_color.b, opacity)
		_draw_arc_band(center, inner_r, outer_r, bottom_angle, fill_end, tinted)


## Draws the right curved ammo bracket with dark backing, subtle track, and bottom-to-top fill.
func _draw_right_arc(
	center: Vector2, inner_r: float, outer_r: float, ratio: float, fill_color: Color, opacity: float
) -> void:
	var top_angle: float = -ARC_HALF_SPAN
	var bottom_angle: float = ARC_HALF_SPAN
	_draw_arc_backing_and_track(center, inner_r, outer_r, top_angle, bottom_angle, opacity)

	if ratio > 0.001:
		var fill_top: float = lerpf(bottom_angle, top_angle, ratio)
		var tinted: Color = Color(fill_color.r, fill_color.g, fill_color.b, opacity)
		_draw_arc_band(center, inner_r, outer_r, fill_top, bottom_angle, tinted)
	elif is_low_or_empty_ammo():
		var empty_tint: Color = Color(fill_color.r, fill_color.g, fill_color.b, opacity * 0.45)
		_draw_arc_band(center, inner_r, outer_r, top_angle, bottom_angle, empty_tint)


## Draws the dark contrast backing outline and subtle empty track behind a bracket arc.
func _draw_arc_backing_and_track(
	center: Vector2,
	inner_r: float,
	outer_r: float,
	start_angle: float,
	end_angle: float,
	opacity: float
) -> void:
	var backing_col: Color = Color(
		COLOR_BACKING.r, COLOR_BACKING.g, COLOR_BACKING.b, COLOR_BACKING.a * opacity
	)
	_draw_arc_band(
		center,
		maxf(2.0, inner_r - BACKING_PADDING),
		outer_r + BACKING_PADDING,
		start_angle - BACKING_ANGLE_PADDING,
		end_angle + BACKING_ANGLE_PADDING,
		backing_col
	)
	var track_col: Color = Color(
		COLOR_TRACK.r, COLOR_TRACK.g, COLOR_TRACK.b, COLOR_TRACK.a * opacity
	)
	_draw_arc_band(center, inner_r, outer_r, start_angle, end_angle, track_col)


## Populates reusable polygon buffers and submits a single constant-width arc strip.
func _draw_arc_band(
	center: Vector2,
	inner_r: float,
	outer_r: float,
	start_angle: float,
	end_angle: float,
	color: Color
) -> void:
	var a0: float = minf(start_angle, end_angle)
	var a1: float = maxf(start_angle, end_angle)
	if a1 - a0 <= 0.0001 or color.a <= 0.001:
		return

	var steps: int = ARC_SEGMENTS + 1
	for i: int in range(steps):
		var u: float = float(i) / float(ARC_SEGMENTS)
		var angle: float = lerpf(a0, a1, u)
		var dir: Vector2 = Vector2(cos(angle), sin(angle))
		var outer_idx: int = i * 2
		var inner_idx: int = outer_idx + 1
		_polygon_points[outer_idx] = center + dir * outer_r
		_polygon_colors[outer_idx] = color
		_polygon_points[inner_idx] = center + dir * inner_r
		_polygon_colors[inner_idx] = color

	RenderingServer.canvas_item_add_triangle_array(
		get_canvas_item(), _triangle_indices, _polygon_points, _polygon_colors
	)
