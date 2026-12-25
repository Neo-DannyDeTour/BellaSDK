@tool
class_name MolotokOrthoGridOverlay
extends Control
## World-space adaptive orthogonal grid overlay for Molotok Hammer viewports.

## Strict cardinal basis alignment threshold (cosine ~ 0.8 deg).
const CARDINAL_DOT_THRESHOLD: float = 0.9999

## Minimum pixel spacing between minor grid lines before doubling step.
const MIN_PIXEL_GAP: float = 10.0

## Hard cap on rendered grid lines per axis to prevent zoom-out stalls.
const MAX_LINES_PER_AXIS: int = 256

## Minor grid line color.
const COLOR_MINOR: Color = Color(0.28, 0.32, 0.38, 0.72)

## Major grid line color (every 4 minor subdivisions).
const COLOR_MAJOR: Color = Color(0.48, 0.54, 0.62, 0.90)

## World X origin axis color.
const COLOR_AXIS_X: Color = Color(0.92, 0.28, 0.28, 0.95)

## World Y origin axis color.
const COLOR_AXIS_Y: Color = Color(0.32, 0.88, 0.36, 0.95)

## World Z origin axis color.
const COLOR_AXIS_Z: Color = Color(0.30, 0.56, 0.96, 0.95)

## HUD pill background color.
const COLOR_HUD_BG: Color = Color(0.08, 0.09, 0.11, 0.78)

## HUD pill border color.
const COLOR_HUD_BORDER: Color = Color(0.32, 0.36, 0.42, 0.85)

## HUD pill text color.
const COLOR_HUD_TEXT: Color = Color(0.88, 0.91, 0.95, 0.95)

var _camera: Camera3D = null
var _target_control: Control = null
var _view_label: String = "Ortho"
var _grid_step: float = 0.25
var _brush_tool: MolotokBrushTool = null
var _live_dimension_summary: String = ""

var _cached_transform: Transform3D = Transform3D.IDENTITY
var _cached_cam_size: float = -1.0
var _cached_size: Vector2 = Vector2(-1.0, -1.0)
var _cached_grid_step: float = -1.0
var _cached_h_offset: float = 0.0
var _cached_v_offset: float = 0.0
var _cached_live_summary: String = ""
var _had_ortho_draw: bool = false


## Initializes overlay input filter, clipping, and full-rect anchors.
func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true
	anchors_preset = Control.PRESET_FULL_RECT


## Ensures full-rect layout and enables frame polling on tree entry.
func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true
	anchors_preset = Control.PRESET_FULL_RECT
	_sync_target_rect()
	set_process(true)


## Syncs rect to target container and polls camera geometry, queueing redraw when changed.
func _process(_delta: float) -> void:
	if not visible:
		return
	_sync_target_rect()
	if not is_instance_valid(_camera) or _camera.projection != Camera3D.PROJECTION_ORTHOGONAL:
		if _had_ortho_draw:
			_had_ortho_draw = false
			queue_redraw()
		return

	var cam_xform: Transform3D = _camera.global_transform
	var cam_size: float = _camera.size
	var h_off: float = _camera.h_offset
	var v_off: float = _camera.v_offset
	var live_summary: String = _resolve_live_dimension_summary()
	var changed: bool = (
		not _had_ortho_draw
		or cam_xform != _cached_transform
		or not is_equal_approx(cam_size, _cached_cam_size)
		or not is_equal_approx(h_off, _cached_h_offset)
		or not is_equal_approx(v_off, _cached_v_offset)
		or size != _cached_size
		or not is_equal_approx(_grid_step, _cached_grid_step)
		or live_summary != _cached_live_summary
	)
	if not changed:
		return

	_cached_transform = cam_xform
	_cached_cam_size = cam_size
	_cached_h_offset = h_off
	_cached_v_offset = v_off
	_cached_size = size
	_cached_grid_step = _grid_step
	_cached_live_summary = live_summary
	_had_ortho_draw = true
	queue_redraw()


## Draws adaptive minor/major grid lines, RGB origin axes, and HUD pill.
func _draw() -> void:
	if not visible or not is_instance_valid(_camera):
		return
	if _camera.projection != Camera3D.PROJECTION_ORTHOGONAL:
		return
	if size.x <= 1.0 or size.y <= 1.0:
		return

	var cam_size: float = maxf(_camera.size, 0.001)
	var pixels_per_meter: float = size.y / cam_size
	if _camera.keep_aspect == Camera3D.KEEP_WIDTH:
		pixels_per_meter = size.x / cam_size
	if pixels_per_meter <= 0.0001:
		return

	var minor_step: float = _grid_step
	if cam_size >= 2.0:
		minor_step = MolotokGridMath.compute_adaptive_step(
			_grid_step, pixels_per_meter, MIN_PIXEL_GAP
		)
	var half_w: float = (size.x * 0.5) / pixels_per_meter
	var half_h: float = (size.y * 0.5) / pixels_per_meter
	var max_span: float = maxf(half_w * 2.0, half_h * 2.0)
	var guard_iters: int = 0
	while (max_span / minor_step) > float(MAX_LINES_PER_AXIS) and guard_iters < 32:
		minor_step *= 2.0
		guard_iters += 1

	var cam_xform: Transform3D = _camera.global_transform
	var right_axis: Vector3 = cam_xform.basis.x.normalized()
	var up_axis: Vector3 = cam_xform.basis.y.normalized()
	var back_axis: Vector3 = cam_xform.basis.z.normalized()
	var is_cardinal: bool = (
		_is_cardinal_axis(right_axis)
		and _is_cardinal_axis(up_axis)
		and _is_cardinal_axis(back_axis)
	)

	if is_cardinal:
		var world_center: Vector3 = cam_xform.origin
		var u_center: float = world_center.dot(right_axis) + _camera.h_offset
		var v_center: float = world_center.dot(up_axis) + _camera.v_offset

		var u_min: float = u_center - half_w
		var u_max: float = u_center + half_w
		var v_min: float = v_center - half_h
		var v_max: float = v_center + half_h

		_draw_axis_lines(u_min, u_max, u_center, pixels_per_meter, minor_step, true, false)
		_draw_axis_lines(v_min, v_max, v_center, pixels_per_meter, minor_step, false, false)
		_draw_axis_lines(u_min, u_max, u_center, pixels_per_meter, minor_step, true, true)
		_draw_axis_lines(v_min, v_max, v_center, pixels_per_meter, minor_step, false, true)
		_draw_origin_axes(right_axis, up_axis, u_center, v_center, pixels_per_meter)
	else:
		_draw_tilted_world_grid(cam_xform, back_axis, minor_step, max_span)

	var resolved_label: String = _resolve_hud_view_label(cam_xform.basis, is_cardinal)
	_draw_hud_pill(minor_step, resolved_label)


## Configures target camera, view label, base grid step, and optional tracked viewport Control.
func configure(
	target_camera: Camera3D,
	view_label: String,
	step: float,
	target_control: Control = null,
) -> void:
	_camera = target_camera
	_target_control = target_control
	_view_label = view_label if not view_label.is_empty() else "Ortho"
	_grid_step = maxf(step, 0.01)
	_cached_cam_size = -1.0
	_sync_target_rect()
	queue_redraw()


## Sets the tracked SubViewportContainer Control used to sync overlay position and size.
func set_target_control(target_control: Control) -> void:
	_target_control = target_control
	_cached_size = Vector2(-1.0, -1.0)
	_sync_target_rect()
	queue_redraw()


## Updates base grid step and invalidates cached draw state.
func set_grid_step(step: float) -> void:
	_grid_step = maxf(step, 0.01)
	_cached_grid_step = -1.0
	queue_redraw()


## Binds the active [MolotokBrushTool] so the HUD pill reflects live drag dimensions.
func set_brush_tool(brush_tool: MolotokBrushTool) -> void:
	_brush_tool = brush_tool
	var next_summary: String = _resolve_live_dimension_summary()
	if next_summary != _cached_live_summary:
		_cached_live_summary = next_summary
		queue_redraw()


## Updates the transient live drag dimension summary appended to the HUD pill.
func set_live_dimension_summary(summary: String) -> void:
	if _live_dimension_summary == summary:
		return
	_live_dimension_summary = summary
	_cached_live_summary = _resolve_live_dimension_summary()
	queue_redraw()


## Returns the currently active live dimension summary shown in the HUD pill.
func get_live_dimension_summary() -> String:
	return _resolve_live_dimension_summary()


## Formats the ortho HUD pill text, appending [param live_summary] only when non-empty.
static func format_hud_text(
	view_label: String, minor_step: float, live_summary: String = ""
) -> String:
	var base_text: String = "%s | %sm" % [view_label, String.num(minor_step, 2)]
	if live_summary.is_empty():
		return base_text
	return "%s | %s" % [base_text, live_summary]


## Resolves the live drag dimension summary, returning empty when no drag is active.
func _resolve_live_dimension_summary() -> String:
	if is_instance_valid(_brush_tool):
		if not _brush_tool.is_any_drag_active():
			return ""
		var readout: Dictionary = _brush_tool.get_live_dimension_readout()
		var raw_active: Variant = readout.get("active", false)
		if raw_active is bool and raw_active:
			return str(readout.get("summary", ""))
		return ""
	return _live_dimension_summary


## Syncs overlay position and size to [_target_control] or parent Control so size never collapses.
func _sync_target_rect() -> void:
	if not is_instance_valid(_target_control):
		return
	var target_size: Vector2 = _target_control.size
	if target_size.x <= 1.0 or target_size.y <= 1.0:
		var fallback_rect: Rect2 = _target_control.get_rect()
		if fallback_rect.size.x > 1.0 and fallback_rect.size.y > 1.0:
			target_size = fallback_rect.size
	if target_size.x <= 1.0 or target_size.y <= 1.0:
		var parent_ctrl: Control = get_parent() as Control
		if is_instance_valid(parent_ctrl):
			target_size = parent_ctrl.size
	if target_size.x <= 1.0 or target_size.y <= 1.0:
		return

	var target_pos: Vector2 = Vector2.ZERO
	var parent_node: Node = get_parent()
	if is_instance_valid(parent_node) and parent_node == _target_control.get_parent():
		target_pos = _target_control.position
	elif (
		is_instance_valid(parent_node)
		and parent_node != _target_control
		and parent_node is Control
		and is_inside_tree()
		and _target_control.is_inside_tree()
	):
		var parent_control: Control = parent_node as Control
		target_pos = _target_control.global_position - parent_control.global_position

	if position != target_pos:
		position = target_pos
	if size != target_size:
		size = target_size


## Returns true when [param axis] aligns with any world cardinal axis within threshold.
func _is_cardinal_axis(axis: Vector3) -> bool:
	var max_comp: float = maxf(absf(axis.x), maxf(absf(axis.y), absf(axis.z)))
	return max_comp >= CARDINAL_DOT_THRESHOLD


## Resolves HUD view label from camera orientation and cardinal lock state.
func _resolve_hud_view_label(cam_basis: Basis, is_cardinal: bool) -> String:
	var back_axis: Vector3 = cam_basis.z.normalized()
	var base_label: String = _view_label
	if base_label == "Ortho":
		if is_cardinal:
			if back_axis.y >= CARDINAL_DOT_THRESHOLD:
				return "Top"
			if back_axis.y <= -CARDINAL_DOT_THRESHOLD:
				return "Bottom"
			if back_axis.z >= CARDINAL_DOT_THRESHOLD:
				return "Front"
			if back_axis.z <= -CARDINAL_DOT_THRESHOLD:
				return "Back"
			if back_axis.x >= CARDINAL_DOT_THRESHOLD:
				return "Right"
			if back_axis.x <= -CARDINAL_DOT_THRESHOLD:
				return "Left"
		else:
			if absf(back_axis.y) >= absf(back_axis.x) and absf(back_axis.y) >= absf(back_axis.z):
				base_label = "Top" if back_axis.y > 0.0 else "Bottom"
			elif absf(back_axis.z) >= absf(back_axis.x):
				base_label = "Front" if back_axis.z > 0.0 else "Back"
			else:
				base_label = "Right" if back_axis.x > 0.0 else "Left"
	if not is_cardinal:
		return "%s (Tilted)" % base_label
	return base_label


## Projects real 3D world grid lines onto viewport space when ortho camera is tilted.
func _draw_tilted_world_grid(
	cam_xform: Transform3D,
	back_axis: Vector3,
	minor_step: float,
	max_span: float,
) -> void:
	var plane_normal: Vector3 = Vector3.UP
	var axis_a: Vector3 = Vector3.RIGHT
	var axis_b: Vector3 = Vector3.BACK
	if absf(back_axis.y) >= absf(back_axis.x) and absf(back_axis.y) >= absf(back_axis.z):
		plane_normal = Vector3.UP
		axis_a = Vector3.RIGHT
		axis_b = Vector3.BACK
	elif absf(back_axis.z) >= absf(back_axis.x):
		plane_normal = Vector3.BACK
		axis_a = Vector3.RIGHT
		axis_b = Vector3.UP
	else:
		plane_normal = Vector3.RIGHT
		axis_a = Vector3.BACK
		axis_b = Vector3.UP

	var center_pt: Vector3 = _project_screen_pt_to_world_plane(
		size * 0.5, cam_xform.origin, plane_normal
	)
	var half_extent: float = maxf(max_span * 0.85, minor_step * 4.0)
	var c_a: float = center_pt.dot(axis_a)
	var c_b: float = center_pt.dot(axis_b)
	var a_min: float = c_a - half_extent
	var a_max: float = c_a + half_extent
	var b_min: float = c_b - half_extent
	var b_max: float = c_b + half_extent

	var corners: Array[Vector2] = [
		Vector2.ZERO,
		Vector2(size.x, 0.0),
		Vector2(size.x, size.y),
		Vector2(0.0, size.y),
	]
	var corners_ok: bool = true
	var min_ca: float = INF
	var max_ca: float = -INF
	var min_cb: float = INF
	var max_cb: float = -INF
	for corner: Vector2 in corners:
		var ray_dir: Vector3 = _camera.project_ray_normal(corner)
		if absf(plane_normal.dot(ray_dir)) < 0.08:
			corners_ok = false
			break
		var hit_pt: Vector3 = _project_screen_pt_to_world_plane(
			corner, cam_xform.origin, plane_normal
		)
		var pa: float = hit_pt.dot(axis_a)
		var pb: float = hit_pt.dot(axis_b)
		min_ca = minf(min_ca, pa)
		max_ca = maxf(max_ca, pa)
		min_cb = minf(min_cb, pb)
		max_cb = maxf(max_cb, pb)

	if corners_ok:
		var max_allowed_span: float = minor_step * float(MAX_LINES_PER_AXIS)
		a_min = maxf(min_ca, c_a - max_allowed_span * 0.5)
		a_max = minf(max_ca, c_a + max_allowed_span * 0.5)
		b_min = maxf(min_cb, c_b - max_allowed_span * 0.5)
		b_max = minf(max_cb, c_b + max_allowed_span * 0.5)

	var vp_scale: Vector2 = _get_unproject_scale()
	_draw_tilted_axis_family(
		axis_a, axis_b, a_min, a_max, b_min, b_max, minor_step, false, vp_scale
	)
	_draw_tilted_axis_family(
		axis_b, axis_a, b_min, b_max, a_min, a_max, minor_step, false, vp_scale
	)
	_draw_tilted_axis_family(axis_a, axis_b, a_min, a_max, b_min, b_max, minor_step, true, vp_scale)
	_draw_tilted_axis_family(axis_b, axis_a, b_min, b_max, a_min, a_max, minor_step, true, vp_scale)

	var color_a: Color = _resolve_axis_color(axis_a)
	if color_a.a > 0.0 and 0.0 >= b_min and 0.0 <= b_max:
		var p0_a: Vector2 = _camera.unproject_position(axis_a * a_min) * vp_scale
		var p1_a: Vector2 = _camera.unproject_position(axis_a * a_max) * vp_scale
		draw_line(p0_a, p1_a, color_a, 1.5)

	var color_b: Color = _resolve_axis_color(axis_b)
	if color_b.a > 0.0 and 0.0 >= a_min and 0.0 <= a_max:
		var p0_b: Vector2 = _camera.unproject_position(axis_b * b_min) * vp_scale
		var p1_b: Vector2 = _camera.unproject_position(axis_b * b_max) * vp_scale
		draw_line(p0_b, p1_b, color_b, 1.5)


## Draws one family of projected 3D world grid lines onto the overlay.
func _draw_tilted_axis_family(
	step_axis: Vector3,
	span_axis: Vector3,
	step_min: float,
	step_max: float,
	span_min: float,
	span_max: float,
	minor_step: float,
	draw_major: bool,
	vp_scale: Vector2,
) -> void:
	var k_start: int = ceili(step_min / minor_step)
	var k_end: int = floori(step_max / minor_step)
	var color: Color = COLOR_MAJOR if draw_major else COLOR_MINOR
	var line_count: int = 0
	var k: int = k_start
	while k <= k_end and line_count < MAX_LINES_PER_AXIS:
		var is_major: bool = posmod(k, 4) == 0
		if is_major == draw_major and k != 0:
			var offset_val: float = float(k) * minor_step
			var w0: Vector3 = step_axis * offset_val + span_axis * span_min
			var w1: Vector3 = step_axis * offset_val + span_axis * span_max
			var s0: Vector2 = _camera.unproject_position(w0) * vp_scale
			var s1: Vector2 = _camera.unproject_position(w1) * vp_scale
			draw_line(s0, s1, color, 1.0)
		line_count += 1
		k += 1


## Intersects unbounded camera ray at [param screen_pos] with world origin plane.
func _project_screen_pt_to_world_plane(
	screen_pos: Vector2,
	fallback_origin: Vector3,
	plane_normal: Vector3,
) -> Vector3:
	var vp_scale: Vector2 = _get_unproject_scale()
	var cam_pos_px: Vector2 = Vector2(
		screen_pos.x / maxf(vp_scale.x, 0.001),
		screen_pos.y / maxf(vp_scale.y, 0.001),
	)
	var ray_origin: Vector3 = _camera.project_ray_origin(cam_pos_px)
	var ray_dir: Vector3 = _camera.project_ray_normal(cam_pos_px)
	var denom: float = plane_normal.dot(ray_dir)
	if absf(denom) < 0.001:
		return fallback_origin - plane_normal * fallback_origin.dot(plane_normal)
	var t_val: float = -plane_normal.dot(ray_origin) / denom
	return ray_origin + ray_dir * t_val


## Returns ratio converting SubViewport coordinates to this overlay Control's pixel size.
func _get_unproject_scale() -> Vector2:
	var vp: Viewport = _camera.get_viewport()
	if not is_instance_valid(vp):
		return Vector2.ONE
	var vp_size: Vector2 = vp.get_visible_rect().size
	if vp_size.x <= 1.0 or vp_size.y <= 1.0:
		return Vector2.ONE
	return Vector2(size.x / vp_size.x, size.y / vp_size.y)


## Draws either minor or major grid lines along one screen axis.
func _draw_axis_lines(
	span_min: float,
	span_max: float,
	center_val: float,
	pixels_per_meter: float,
	minor_step: float,
	is_vertical_lines: bool,
	draw_major: bool
) -> void:
	var k_start: int = ceili(span_min / minor_step)
	var k_end: int = floori(span_max / minor_step)
	var color: Color = COLOR_MAJOR if draw_major else COLOR_MINOR
	var line_count: int = 0
	var k: int = k_start
	while k <= k_end and line_count < MAX_LINES_PER_AXIS:
		var is_major: bool = posmod(k, 4) == 0
		if is_major == draw_major:
			var world_val: float = float(k) * minor_step
			if is_vertical_lines:
				var sx: float = size.x * 0.5 + (world_val - center_val) * pixels_per_meter
				draw_line(Vector2(sx, 0.0), Vector2(sx, size.y), color, 1.0)
			else:
				var sy: float = size.y * 0.5 - (world_val - center_val) * pixels_per_meter
				draw_line(Vector2(0.0, sy), Vector2(size.x, sy), color, 1.0)
		line_count += 1
		k += 1


## Draws RGB world origin axis lines when aligned axes cross the viewport.
func _draw_origin_axes(
	right_axis: Vector3, up_axis: Vector3, u_center: float, v_center: float, pixels_per_meter: float
) -> void:
	var sx_origin: float = size.x * 0.5 - u_center * pixels_per_meter
	var sy_origin: float = size.y * 0.5 + v_center * pixels_per_meter

	if sy_origin >= 0.0 and sy_origin <= size.y:
		var horiz_color: Color = _resolve_axis_color(right_axis)
		if horiz_color.a > 0.0:
			draw_line(Vector2(0.0, sy_origin), Vector2(size.x, sy_origin), horiz_color, 1.5)

	if sx_origin >= 0.0 and sx_origin <= size.x:
		var vert_color: Color = _resolve_axis_color(up_axis)
		if vert_color.a > 0.0:
			draw_line(Vector2(sx_origin, 0.0), Vector2(sx_origin, size.y), vert_color, 1.5)


## Maps a cardinal world axis vector to its RGB axis color.
func _resolve_axis_color(axis: Vector3) -> Color:
	if absf(axis.x) >= CARDINAL_DOT_THRESHOLD:
		return COLOR_AXIS_X
	if absf(axis.y) >= CARDINAL_DOT_THRESHOLD:
		return COLOR_AXIS_Y
	if absf(axis.z) >= CARDINAL_DOT_THRESHOLD:
		return COLOR_AXIS_Z
	return Color(0.0, 0.0, 0.0, 0.0)


## Draws compact bottom-left HUD pill showing view label and active grid step.
func _draw_hud_pill(minor_step: float, view_label: String) -> void:
	var font: Font = get_theme_default_font()
	if not is_instance_valid(font):
		return

	var font_size: int = maxi(get_theme_default_font_size() - 2, 11)
	var hud_text: String = format_hud_text(
		view_label, minor_step, _resolve_live_dimension_summary()
	)
	var text_size: Vector2 = font.get_string_size(
		hud_text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size
	)
	var pad_x: float = 8.0
	var pad_y: float = 4.0
	var margin_left: float = 10.0
	var margin_bottom: float = 10.0
	var pill_w: float = text_size.x + pad_x * 2.0
	var pill_h: float = text_size.y + pad_y * 2.0
	var pill_y: float = maxf(size.y - pill_h - margin_bottom, 4.0)
	var pill_rect: Rect2 = Rect2(margin_left, pill_y, pill_w, pill_h)

	draw_rect(pill_rect, COLOR_HUD_BG, true)
	draw_rect(pill_rect, COLOR_HUD_BORDER, false, 1.0)
	var baseline_y: float = pill_rect.position.y + pad_y + font.get_ascent(font_size)
	var text_pos: Vector2 = Vector2(pill_rect.position.x + pad_x, baseline_y)
	draw_string(
		font, text_pos, hud_text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size, COLOR_HUD_TEXT
	)
