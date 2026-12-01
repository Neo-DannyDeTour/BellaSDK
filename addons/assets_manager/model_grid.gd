@tool
extends MeshInstance3D

const METRIC := Vector3(0.001, 0.01, 1.0)
const IMPERIAL := Vector3(0.0015875, 0.0254, 0.3048)
const GRID_SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;

uniform vec3 spacings = vec3(0.001, 0.01, 1.0);
uniform vec2 grid_origin = vec2(0.0);
varying vec2 grid_position;

void vertex() {
	grid_position = VERTEX.xz + grid_origin;
}

float grid_line(vec2 position, float spacing, float thickness) {
	vec2 cells = position / spacing;
	vec2 pixel_width = max(fwidth(cells), vec2(0.000001));
	vec2 distance_to_line = abs(fract(cells + 0.5) - 0.5) / pixel_width;
	float coverage = 1.0 - smoothstep(thickness, thickness + 1.0, min(distance_to_line.x, distance_to_line.y));
	float fade = 1.0 - smoothstep(0.2, 0.5, max(pixel_width.x, pixel_width.y));
	return coverage * fade;
}

void fragment() {
	float fine = grid_line(grid_position, spacings.x, 0.4) * 0.22;
	float medium = grid_line(grid_position, spacings.y, 0.8) * 0.42;
	float major = grid_line(grid_position, spacings.z, 1.4) * 0.75;
	ALBEDO = vec3(0.65, 0.72, 0.8);
	ALPHA = max(max(fine, medium), major);
}
"""

var grid_material: ShaderMaterial


func configure(center: Vector3, bounds: Vector3, radius: float, imperial: bool) -> void:
	var plane := PlaneMesh.new()
	mesh = plane
	set_bounds(bounds, radius)
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var shader := Shader.new()
	shader.code = GRID_SHADER
	grid_material = ShaderMaterial.new()
	grid_material.shader = shader
	material_override = grid_material
	grid_material.set_shader_parameter("grid_origin", Vector2(center.x, center.z))
	set_imperial(imperial)


func set_bounds(bounds: Vector3, radius: float) -> void:
	(mesh as PlaneMesh).size = Vector2.ONE * maxf(radius * 20.0, 2.0)
	position = Vector3(0, -bounds.y * 0.5 - maxf(radius * 0.001, 0.00001), 0)


func set_imperial(imperial: bool) -> void:
	grid_material.set_shader_parameter("spacings", IMPERIAL if imperial else METRIC)
