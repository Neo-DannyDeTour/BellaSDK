## Regression tests for procedural rainy window shader layer cap, math cleanup,
## and RainyWindow material/culling configuration in levels/testbed.tscn.
class_name TestRainyWindowOptimization
extends GutTest

## Path to the procedural rainy window spatial shader.
const RAINY_WINDOW_SHADER_PATH: String = "res://environment/rainy_window_procedural.gdshader"

## Path to the testbed level scene containing RainyWindow.
const TESTBED_SCENE_PATH: String = "res://levels/testbed.tscn"

## Maximum allowed rain drop layers for rainy_window_procedural.gdshader.
const MAX_ALLOWED_LAYERS: int = 4

## All public uniforms preserved by rainy_window_procedural.gdshader.
const REQUIRED_UNIFORMS: Array[String] = [
	"glass_tint",
	"glass_opacity",
	"brightness_boost",
	"scale",
	"speed",
	"wiggle",
	"drop_strength",
	"trail_strength",
	"refraction",
	"blur",
	"fade_distance",
	"layers",
]


## Verifies shader caps layers, avoids pow(), and enables backface culling.
func test_rainy_window_shader_invariants() -> void:
	var shader: Shader = load(RAINY_WINDOW_SHADER_PATH) as Shader
	assert_not_null(shader, "rainy_window_procedural.gdshader must load cleanly.")
	if shader == null:
		return

	assert_eq(
		shader.get_mode(),
		Shader.MODE_SPATIAL,
		"rainy_window_procedural.gdshader must remain MODE_SPATIAL."
	)

	var uniform_names: Array[String] = _collect_uniform_names(shader)
	for expected_name: String in REQUIRED_UNIFORMS:
		assert_true(
			uniform_names.has(expected_name),
			"rainy_window_procedural.gdshader must preserve uniform '%s'." % expected_name
		)

	var code: String = shader.code
	assert_false(
		code.contains("cull_disabled"),
		"rainy_window_procedural.gdshader must not set cull_disabled."
	)
	assert_true(
		code.contains("uniform int layers : hint_range(1, 4)"),
		"layers uniform must declare hint_range(1, 4)."
	)
	assert_true(code.contains("clamp(layers, 1, 4)"), "fragment() must clamp layers to 1..4.")
	assert_false(
		code.contains("pow("),
		"rainy_window_procedural.gdshader must replace pow() with direct squaring and sqrt()."
	)
	assert_true(
		code.contains("sqrt(max(0.0, fwidth(uv.x) * fade_distance))"),
		"RainDrops() must use sqrt(max(0.0, fwidth(uv.x) * fade_distance)) for distance fade."
	)


## Verifies RainyWindow in testbed.tscn enforces layer cap, fade, shadow off, and culling.
func test_testbed_rainy_window_material_and_culling() -> void:
	var scene_text: String = FileAccess.get_file_as_string(TESTBED_SCENE_PATH)
	assert_false(scene_text.is_empty(), "levels/testbed.tscn must be readable.")
	if scene_text.is_empty():
		return

	var rainy_node_block: String = _extract_section(
		scene_text, '[node name="RainyWindow" type="MeshInstance3D"'
	)
	assert_false(rainy_node_block.is_empty(), "RainyWindow node must exist in levels/testbed.tscn.")
	if rainy_node_block.is_empty():
		return

	var cast_shadow_str: String = _get_property_value(rainy_node_block, "cast_shadow")
	assert_false(cast_shadow_str.is_empty(), "RainyWindow must explicitly set cast_shadow.")
	assert_eq(
		int(cast_shadow_str),
		GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
		"RainyWindow must disable shadow casting (cast_shadow == 0)."
	)

	var vis_end_str: String = _get_property_value(rainy_node_block, "visibility_range_end")
	var vis_margin_str: String = _get_property_value(
		rainy_node_block, "visibility_range_end_margin"
	)
	var vis_fade_str: String = _get_property_value(rainy_node_block, "visibility_range_fade_mode")
	assert_false(vis_end_str.is_empty(), "RainyWindow must set visibility_range_end.")
	assert_gt(float(vis_end_str), 0.0, "RainyWindow visibility_range_end must be > 0.0.")
	assert_almost_eq(
		float(vis_end_str), 45.0, 0.001, "RainyWindow visibility_range_end must be 45.0."
	)
	assert_false(vis_margin_str.is_empty(), "RainyWindow must set visibility_range_end_margin.")
	assert_almost_eq(
		float(vis_margin_str), 5.0, 0.001, "RainyWindow visibility_range_end_margin must be 5.0."
	)
	assert_eq(
		int(vis_fade_str),
		GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF,
		"RainyWindow visibility_range_fade_mode must be VISIBILITY_RANGE_FADE_SELF (1)."
	)

	var mesh_ref: String = _get_property_value(rainy_node_block, "mesh")
	var mesh_id: String = _extract_sub_resource_id(mesh_ref)
	assert_false(mesh_id.is_empty(), "RainyWindow must reference a SubResource PlaneMesh.")
	var mesh_block: String = _extract_section(
		scene_text, '[sub_resource type="PlaneMesh" id="%s"]' % mesh_id
	)
	assert_false(mesh_block.is_empty(), "PlaneMesh sub_resource '%s' must exist." % mesh_id)

	var mat_ref: String = _get_property_value(mesh_block, "material")
	var mat_id: String = _extract_sub_resource_id(mat_ref)
	assert_false(mat_id.is_empty(), "RainyWindow PlaneMesh must reference a ShaderMaterial.")
	var mat_block: String = _extract_section(
		scene_text, '[sub_resource type="ShaderMaterial" id="%s"]' % mat_id
	)
	assert_false(mat_block.is_empty(), "ShaderMaterial sub_resource '%s' must exist." % mat_id)

	var layers_str: String = _get_property_value(mat_block, "shader_parameter/layers")
	assert_false(layers_str.is_empty(), "RainyWindow ShaderMaterial must override layers.")
	var layers_val: int = int(layers_str)
	assert_gte(layers_val, 1, "RainyWindow layers must be >= 1.")
	assert_lte(layers_val, MAX_ALLOWED_LAYERS, "RainyWindow layers must be <= 4.")
	assert_eq(layers_val, 3, "RainyWindow layers must be tuned to 3.")

	var fade_str: String = _get_property_value(mat_block, "shader_parameter/fade_distance")
	assert_false(fade_str.is_empty(), "RainyWindow ShaderMaterial must override fade_distance.")
	var fade_val: float = float(fade_str)
	assert_gt(fade_val, 0.0, "RainyWindow fade_distance must be > 0.0.")
	assert_almost_eq(fade_val, 10.0, 0.001, "RainyWindow fade_distance must be 10.0.")


func _collect_uniform_names(shader: Shader) -> Array[String]:
	var names: Array[String] = []
	for entry: Variant in shader.get_shader_uniform_list(true):
		if entry is Dictionary:
			var info: Dictionary = entry as Dictionary
			var uniform_name: String = str(info.get("name", ""))
			if not uniform_name.is_empty():
				names.append(uniform_name)
	return names


func _extract_section(scene_text: String, header_prefix: String) -> String:
	var start_idx: int = scene_text.find(header_prefix)
	if start_idx == -1:
		return ""
	var next_section_idx: int = scene_text.find("\n[", start_idx + 1)
	if next_section_idx == -1:
		return scene_text.substr(start_idx)
	return scene_text.substr(start_idx, next_section_idx - start_idx)


func _get_property_value(section_text: String, prop_name: String) -> String:
	var prefix: String = "%s = " % prop_name
	for line: String in section_text.split("\n"):
		if line.begins_with(prefix):
			return line.substr(prefix.length()).strip_edges()
	return ""


func _extract_sub_resource_id(value: String) -> String:
	var prefix: String = 'SubResource("'
	var start_idx: int = value.find(prefix)
	if start_idx == -1:
		return ""
	var id_start: int = start_idx + prefix.length()
	var end_idx: int = value.find('")', id_start)
	if end_idx == -1:
		return ""
	return value.substr(id_start, end_idx - id_start)
