## Pooled radial damage indicator HUD matching Source [code]CHudDamageIndicator[/code] arcs.
class_name DamageIndicatorHUD
extends Control

## Fixed number of pre-allocated radial arc slots reused across rapid hits.
const POOL_SIZE: int = 8

## Number of angular segments used to tessellate each tapered radial arc.
const ARC_SEGMENTS: int = 16

## Minimum fade duration in seconds for light hits.
const MIN_DURATION: float = 0.65

## Maximum fade duration in seconds for heavy hits.
const MAX_DURATION: float = 0.90

## Minimum peak opacity for light hits before visual safety scaling.
const MIN_ALPHA: float = 0.65

## Maximum peak opacity for heavy hits before visual safety scaling.
const MAX_ALPHA: float = 0.95

## Minimum angular half-span in radians for light hits.
const MIN_HALF_SPAN: float = 0.28

## Maximum angular half-span in radians for heavy hits.
const MAX_HALF_SPAN: float = 0.52

## Minimum radial arc thickness in pixels at the midpoint.
const MIN_THICKNESS: float = 14.0

## Maximum radial arc thickness in pixels at the midpoint.
const MAX_THICKNESS: float = 24.0

## Damage amount at which opacity, width, and duration reach maximum scale.
const DAMAGE_SCALE_CAP: float = 50.0

## Inner radius in pixels where each directional arc starts around screen center.
@export var start_radius: float = 96.0

## Outer radius in pixels toward which each directional arc animates as it fades.
@export var end_radius: float = 144.0

## Base tint color for directional damage arcs.
@export var arc_color: Color = Color(0.95, 0.12, 0.10, 1.0)

## Pre-allocated pool of directional arc slots.
var _slots: Array[_ArcSlot] = []

## Reusable vertex buffer for zero-allocation arc rendering.
var _polygon_points: PackedVector2Array = PackedVector2Array()

## Reusable vertex color buffer for zero-allocation arc rendering.
var _polygon_colors: PackedColorArray = PackedColorArray()

## Pre-computed triangle index buffer for exact concave radial arc triangulation.
var _triangle_indices: PackedInt32Array = PackedInt32Array()


## Internal pooled state for a single radial damage arc.
class _ArcSlot:
	var active: bool = false
	var source_position: Vector3 = Vector3.ZERO
	var elapsed: float = 0.0
	var duration: float = 0.75
	var base_alpha: float = 0.85
	var arc_half_span: float = 0.35
	var arc_thickness: float = 18.0
	var current_angle: float = -PI * 0.5


## Pre-allocates the fixed arc slot pool and polygon draw buffers.
func _init() -> void:
	_slots.resize(POOL_SIZE)
	for i: int in range(POOL_SIZE):
		_slots[i] = _ArcSlot.new()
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


## Configures mouse pass-through, disables idle processing, and connects directional damage events.
func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_process(false)
	set_physics_process(false)
	if is_instance_valid(Events):
		if not Events.player_damaged_directional.is_connected(_on_player_damaged_directional):
			Events.player_damaged_directional.connect(_on_player_damaged_directional)


## Disconnects global directional damage signals cleanly when leaving the scene tree.
func _exit_tree() -> void:
	if is_instance_valid(Events):
		if Events.player_damaged_directional.is_connected(_on_player_damaged_directional):
			Events.player_damaged_directional.disconnect(_on_player_damaged_directional)


## Projects [param source_position] relative to [param camera_transform] onto the horizontal plane.
## Returns a 2D screen-space angle in radians where -PI/2 is top (front), 0 is right,
## +PI/2 is bottom (back), and PI/-PI is left.
static func compute_camera_relative_angle(
	camera_transform: Transform3D, source_position: Vector3
) -> float:
	var to_source: Vector3 = source_position - camera_transform.origin
	var flat_to_source: Vector3 = Vector3(to_source.x, 0.0, to_source.z)
	if flat_to_source.length_squared() < 0.000001:
		return -PI * 0.5

	var cam_right_3d: Vector3 = camera_transform.basis.x
	var cam_forward_3d: Vector3 = -camera_transform.basis.z
	var flat_right: Vector3 = Vector3(cam_right_3d.x, 0.0, cam_right_3d.z)
	var flat_forward: Vector3 = Vector3(cam_forward_3d.x, 0.0, cam_forward_3d.z)

	if flat_right.length_squared() < 0.000001:
		flat_right = Vector3.RIGHT
	else:
		flat_right = flat_right.normalized()

	if flat_forward.length_squared() < 0.000001:
		flat_forward = Vector3.UP.cross(flat_right)
		if flat_forward.length_squared() < 0.000001:
			flat_forward = Vector3.FORWARD
		else:
			flat_forward = flat_forward.normalized()
	else:
		flat_forward = flat_forward.normalized()

	var forward_dot: float = flat_to_source.dot(flat_forward)
	var right_dot: float = flat_to_source.dot(flat_right)
	return atan2(-forward_dot, right_dot)


## Claims a pooled arc slot for a directional hit of [param amount] from [param source_position].
func add_directional_hit(amount: int, source_position: Vector3) -> void:
	if amount <= 0 or not source_position.is_finite():
		return

	var slot: _ArcSlot = _claim_slot()
	var intensity: float = clampf(float(amount) / DAMAGE_SCALE_CAP, 0.0, 1.0)
	var raw_alpha: float = lerpf(MIN_ALPHA, MAX_ALPHA, intensity)
	var scaled_alpha: float = (
		VisualSafetyManager.scale_screen_effect(raw_alpha)
		if is_instance_valid(VisualSafetyManager)
		else raw_alpha
	)

	slot.active = true
	slot.source_position = source_position
	slot.elapsed = 0.0
	slot.duration = lerpf(MIN_DURATION, MAX_DURATION, intensity)
	slot.base_alpha = scaled_alpha
	slot.arc_half_span = lerpf(MIN_HALF_SPAN, MAX_HALF_SPAN, intensity)
	slot.arc_thickness = lerpf(MIN_THICKNESS, MAX_THICKNESS, intensity)

	var cam: Camera3D = _get_active_camera()
	if is_instance_valid(cam):
		slot.current_angle = compute_camera_relative_angle(cam.global_transform, source_position)
	else:
		slot.current_angle = -PI * 0.5

	set_process(true)
	queue_redraw()


## Returns the number of currently active pooled damage arcs.
func get_active_arc_count() -> int:
	var count: int = 0
	for slot: _ArcSlot in _slots:
		if slot.active:
			count += 1
	return count


## Deactivates all pooled damage arcs and returns the overlay to idle state.
func clear_arcs() -> void:
	for slot: _ArcSlot in _slots:
		slot.active = false
		slot.elapsed = 0.0
	set_process(false)
	queue_redraw()


## Advances active arc timers, updates camera-relative angles, and idles when all slots expire.
func _process(delta: float) -> void:
	var cam: Camera3D = _get_active_camera()
	var any_active: bool = false

	for slot: _ArcSlot in _slots:
		if not slot.active:
			continue
		slot.elapsed += delta
		if slot.elapsed >= slot.duration:
			slot.active = false
			continue
		any_active = true
		if is_instance_valid(cam):
			slot.current_angle = compute_camera_relative_angle(
				cam.global_transform, slot.source_position
			)

	queue_redraw()
	if not any_active:
		set_process(false)


## Renders all active tapered radial arcs around the center of this control.
func _draw() -> void:
	var center: Vector2 = size * 0.5
	for slot: _ArcSlot in _slots:
		if not slot.active:
			continue
		var progress: float = clampf(slot.elapsed / maxf(slot.duration, 0.001), 0.0, 1.0)
		var ease_out: float = 1.0 - pow(1.0 - progress, 2.0)
		var radius: float = lerpf(start_radius, end_radius, ease_out)
		var fade: float = 1.0 - pow(progress, 1.6)
		var alpha: float = slot.base_alpha * fade
		if alpha <= 0.002:
			continue
		_draw_tapered_arc(
			center, radius, slot.current_angle, slot.arc_half_span, slot.arc_thickness, alpha
		)


## Handles [signal Events.player_damaged_directional] by activating a pooled radial arc.
func _on_player_damaged_directional(amount: int, source_position: Vector3) -> void:
	add_directional_hit(amount, source_position)


## Returns the first inactive slot, or recycles the oldest active slot when the pool is full.
func _claim_slot() -> _ArcSlot:
	var oldest_slot: _ArcSlot = _slots[0]
	var oldest_progress: float = -1.0
	for slot: _ArcSlot in _slots:
		if not slot.active:
			return slot
		var progress: float = slot.elapsed / maxf(slot.duration, 0.001)
		if progress > oldest_progress:
			oldest_progress = progress
			oldest_slot = slot
	return oldest_slot


## Returns the current active [Camera3D] from the viewport if inside the scene tree.
func _get_active_camera() -> Camera3D:
	var vp: Viewport = get_viewport()
	if vp == null:
		return null
	return vp.get_camera_3d()


## Populates reusable polygon buffers and draws a single smooth tapered crescent arc.
func _draw_tapered_arc(
	center: Vector2,
	radius: float,
	center_angle: float,
	half_span: float,
	thickness: float,
	alpha: float
) -> void:
	var steps: int = ARC_SEGMENTS + 1
	for i: int in range(steps):
		var u: float = float(i) / float(ARC_SEGMENTS)
		var angle: float = center_angle + lerpf(-half_span, half_span, u)
		var taper: float = sin(u * PI)
		var radial_width: float = thickness * maxf(0.12, taper)
		var inner_r: float = maxf(4.0, radius)
		var outer_r: float = inner_r + radial_width
		var dir: Vector2 = Vector2(cos(angle), sin(angle))
		var vert_alpha: float = alpha * (0.25 + 0.75 * taper)
		var col: Color = Color(arc_color.r, arc_color.g, arc_color.b, vert_alpha)

		var outer_idx: int = i * 2
		var inner_idx: int = outer_idx + 1
		_polygon_points[outer_idx] = center + dir * outer_r
		_polygon_colors[outer_idx] = col
		_polygon_points[inner_idx] = center + dir * inner_r
		_polygon_colors[inner_idx] = col

	RenderingServer.canvas_item_add_triangle_array(
		get_canvas_item(), _triangle_indices, _polygon_points, _polygon_colors
	)
