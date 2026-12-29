## Regression tests for waterfall_3d shader sin-free hash, octave cap, depth draw mode,
## and Geometry/MeshInstance3D5 material/culling configuration in levels/testbed.tscn.
class_name TestWaterfall3DOptimization
extends GutTest

## Path to the 3D waterfall spatial shader.
const WATERFALL_SHADER_PATH: String = "res://vfx/waterfall_3d.gdshader"

## Path to the testbed level scene containing Geometry/MeshInstance3D5.
const TESTBED_SCENE_PATH: String = "res://levels/testbed.tscn"

## Maximum allowed fractal octaves for waterfall_3d.gdshader.
const MAX_ALLOWED_OCTAVES: float = 4.0

## All nine public uniforms preserved by waterfall_3d.gdshader.
const REQUIRED_UNIFORMS: Array[String] = [
	"resolution",
	"speed",
	"octaves",
	"density",
	"cut",
	"color",
	"brightness",
	"opacity",
	"smoothness",
]


## Verifies shader uses depth_draw_never, sin-free hash22(), precomputed inv_smoothness,
## and clamps octaves to 1..4 with a statically bounded loop.
func test_waterfall_3d_shader_invariants() -> void:
	var shader: Shader = load(WATERFALL_SHADER_PATH) as Shader
	assert_not_null(shader, "waterfall_3d.gdshader must load cleanly.")
	if shader == null:
		return

	assert_eq(
		shader.get_mode(), Shader.MODE_SPATIAL, "waterfall_3d.gdshader must remain MODE_SPATIAL."
	)

	var uniform_names: Array[String] = _collect_uniform_names(shader)
	for expected_name: String in REQUIRED_UNIFORMS:
		assert_true(
			uniform_names.has(expected_name),
			"waterfall_3d.gdshader must preserve uniform '%s'." % expected_name
		)

	var code: String = shader.code
	assert_true(
		code.contains("depth_draw_never"), "waterfall_3d.gdshader must set depth_draw_never."
	)
	assert_false(
		code.contains("depth_draw_opaque"), "waterfall_3d.gdshader must not set depth_draw_opaque."
	)
	assert_true(
		code.contains("blend_mix") and code.contains("cull_disabled") and code.contains("unshaded"),
		"waterfall_3d.gdshader must preserve blend_mix, cull_disabled, and unshaded."
	)

	assert_true(
		code.contains("uniform float octaves : hint_range(1.0, 4.0, 1.0) = 3.0;"),
		"octaves uniform must declare hint_range(1.0, 4.0, 1.0) with default 3.0."
	)
	assert_true(
		code.contains("const int MAX_OCTAVES = 4;"),
		"waterfall_3d.gdshader must define const int MAX_OCTAVES = 4."
	)
	assert_true(
		code.contains("for (int i = 0; i < MAX_OCTAVES; i++)"),
		"fbm() must loop with a bounded integer counter up to MAX_OCTAVES."
	)
	assert_true(
		code.contains("clamp(int(round(octaves)), 1, MAX_OCTAVES)"),
		"fragment() must clamp octaves to 1..MAX_OCTAVES."
	)
	assert_true(
		code.contains("1.0 / max(smoothness, 1.0)"),
		"fragment() must precompute 1.0 / max(smoothness, 1.0) once."
	)

	var hash22_block: String = _extract_function_block(code, "vec2 hash22(")
	assert_false(hash22_block.is_empty(), "hash22() function must exist in waterfall_3d.gdshader.")
	assert_false(hash22_block.contains("sin("), "hash22() must not call sin().")


## Verifies Geometry/MeshInstance3D5 in testbed.tscn disables shadows/GI, tightens culling,
## and keeps ShaderMaterial_wb3wn octaves <= 4.0.
func test_testbed_waterfall_3d_material_and_culling() -> void:
	var scene_text: String = FileAccess.get_file_as_string(TESTBED_SCENE_PATH)
	assert_false(scene_text.is_empty(), "levels/testbed.tscn must be readable.")
	if scene_text.is_empty():
		return

	var waterfall_node_block: String = _extract_section(
		scene_text, '[node name="MeshInstance3D5" type="MeshInstance3D" parent="Geometry"'
	)
	assert_false(
		waterfall_node_block.is_empty(),
		"Geometry/MeshInstance3D5 node must exist in levels/testbed.tscn."
	)
	if waterfall_node_block.is_empty():
		return

	var cast_shadow_str: String = _get_property_value(waterfall_node_block, "cast_shadow")
	assert_false(
		cast_shadow_str.is_empty(), "Geometry/MeshInstance3D5 must explicitly set cast_shadow."
	)
	assert_eq(
		int(cast_shadow_str),
		GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
		"Geometry/MeshInstance3D5 must disable shadow casting (cast_shadow == 0)."
	)

	var gi_mode_str: String = _get_property_value(waterfall_node_block, "gi_mode")
	assert_false(gi_mode_str.is_empty(), "Geometry/MeshInstance3D5 must explicitly set gi_mode.")
	assert_eq(
		int(gi_mode_str),
		GeometryInstance3D.GI_MODE_DISABLED,
		"Geometry/MeshInstance3D5 must disable GI participation (gi_mode == 0)."
	)

	var vis_end_str: String = _get_property_value(waterfall_node_block, "visibility_range_end")
	var vis_margin_str: String = _get_property_value(
		waterfall_node_block, "visibility_range_end_margin"
	)
	var vis_fade_str: String = _get_property_value(
		waterfall_node_block, "visibility_range_fade_mode"
	)
	assert_false(vis_end_str.is_empty(), "Geometry/MeshInstance3D5 must set visibility_range_end.")
	assert_almost_eq(
		float(vis_end_str),
		45.0,
		0.001,
		"Geometry/MeshInstance3D5 visibility_range_end must be 45.0."
	)
	assert_false(
		vis_margin_str.is_empty(), "Geometry/MeshInstance3D5 must set visibility_range_end_margin."
	)
	assert_almost_eq(
		float(vis_margin_str),
		5.0,
		0.001,
		"Geometry/MeshInstance3D5 visibility_range_end_margin must be 5.0."
	)
	assert_eq(
		int(vis_fade_str),
		GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF,
		"Geometry/MeshInstance3D5 visibility_range_fade_mode must be VISIBILITY_RANGE_FADE_SELF (1)."
	)

	var mesh_ref: String = _get_property_value(waterfall_node_block, "mesh")
	var mesh_id: String = _extract_sub_resource_id(mesh_ref)
	assert_false(
		mesh_id.is_empty(), "Geometry/MeshInstance3D5 must reference a SubResource QuadMesh."
	)
	var mesh_block: String = _extract_section(
		scene_text, '[sub_resource type="QuadMesh" id="%s"]' % mesh_id
	)
	assert_false(mesh_block.is_empty(), "QuadMesh sub_resource '%s' must exist." % mesh_id)

	var mat_ref: String = _get_property_value(mesh_block, "material")
	var mat_id: String = _extract_sub_resource_id(mat_ref)
	assert_false(
		mat_id.is_empty(), "Geometry/MeshInstance3D5 QuadMesh must reference a ShaderMaterial."
	)
	var mat_block: String = _extract_section(
		scene_text, '[sub_resource type="ShaderMaterial" id="%s"]' % mat_id
	)
	assert_false(mat_block.is_empty(), "ShaderMaterial sub_resource '%s' must exist." % mat_id)

	var octaves_str: String = _get_property_value(mat_block, "shader_parameter/octaves")
	assert_false(
		octaves_str.is_empty(), "Waterfall ShaderMaterial must override shader_parameter/octaves."
	)
	var octaves_val: float = float(octaves_str)
	assert_gte(octaves_val, 1.0, "Waterfall octaves must be >= 1.0.")
	assert_lte(octaves_val, MAX_ALLOWED_OCTAVES, "Waterfall octaves must be <= 4.0.")
	assert_almost_eq(octaves_val, 3.0, 0.001, "Waterfall octaves must be tuned to 3.0.")


func _collect_uniform_names(shader: Shader) -> Array[String]:
	var names: Array[String] = []
	for entry: Variant in shader.get_shader_uniform_list(true):
		if entry is Dictionary:
			var info: Dictionary = entry as Dictionary
			var uniform_name: String = str(info.get("name", ""))
			if not uniform_name.is_empty():
				names.append(uniform_name)
	return names


func _extract_function_block(code: String, signature_prefix: String) -> String:
	var start_idx: int = code.find(signature_prefix)
	if start_idx == -1:
		return ""
	var open_brace_idx: int = code.find("{", start_idx)
	if open_brace_idx == -1:
		return ""
	var depth: int = 0
	for i: int in range(open_brace_idx, code.length()):
		var ch: String = code.substr(i, 1)
		if ch == "{":
			depth += 1
		elif ch == "}":
			depth -= 1
			if depth == 0:
				return code.substr(start_idx, i - start_idx + 1)
	return ""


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
