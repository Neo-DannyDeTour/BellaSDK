@tool
extends Control

var model_orientation: Node3D
var camera: Camera3D

const AXIS_COLORS = [Color(1.0, 0.38, 0.38), Color(0.42, 0.9, 0.48), Color(0.42, 0.68, 1.0)]
const AXIS_NAMES = ["X", "Y", "Z"]


func _process(_delta: float) -> void:
	if visible and model_orientation and camera:
		queue_redraw()


func _camera_axes() -> Array[Vector3]:
	var basis := camera.global_transform.basis.inverse() * model_orientation.global_transform.basis
	return [basis.x.normalized(), basis.y.normalized(), basis.z.normalized()]


func _draw() -> void:
	if not model_orientation or not camera:
		return
	var scale := EditorInterface.get_editor_scale()
	var panel_size := Vector2(108, 108) * scale
	var panel := Rect2(Vector2(size.x - panel_size.x, 0), panel_size)
	var center := panel.position + Vector2(54, 48) * scale
	var axes := _camera_axes()
	var order := [0, 1, 2]
	order.sort_custom(func(a: int, b: int): return axes[a].z < axes[b].z)
	var font := get_theme_default_font()
	var font_size := maxi(int(12 * scale), 1)
	for index in order:
		var axis: Vector3 = axes[index]
		var end := center + Vector2(axis.x, -axis.y) * 29.0 * scale
		var color: Color = AXIS_COLORS[index]
		draw_line(center, end, color, 3.0 * scale, true)
		draw_circle(end, 4.0 * scale, color)
		if axis.z < -0.85:
			draw_line(end + Vector2(-2, -2) * scale, end + Vector2(2, 2) * scale, Color.BLACK, scale, true)
			draw_line(end + Vector2(-2, 2) * scale, end + Vector2(2, -2) * scale, Color.BLACK, scale, true)
	for index in range(3):
		var axis: Vector3 = axes[index]
		var end := center + Vector2(axis.x, -axis.y) * 29.0 * scale
		var label_position := end + Vector2(4, -4) * scale
		draw_string_outline(font, label_position, AXIS_NAMES[index], HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, 2, Color.BLACK)
		draw_string(font, label_position, AXIS_NAMES[index], HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, AXIS_COLORS[index])
