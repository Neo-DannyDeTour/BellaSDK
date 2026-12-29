## Unit tests for DevHologramTool across dev_cylinder and dev_arrow scenes.
class_name TestDevHologramTool
extends GutTest

## Packed scene for the developer cylinder hologram tool.
const DEV_CYLINDER_SCENE: PackedScene = preload("res://tools/dev_cylinder.tscn")

## Packed scene for the developer arrow hologram tool.
const DEV_ARROW_SCENE: PackedScene = preload("res://ui/dev_arrow.tscn")


## Verifies dev_cylinder.tscn uses DevHologramTool and updates label and shader uniforms.
func test_dev_cylinder_updates_label_and_shader_uniforms() -> void:
	var cylinder: DevHologramTool = DEV_CYLINDER_SCENE.instantiate() as DevHologramTool
	assert_not_null(cylinder, "dev_cylinder.tscn root should be a DevHologramTool.")
	add_child_autofree(cylinder)

	var cylinder_mesh: MeshInstance3D = cylinder.get_node("Hologram") as MeshInstance3D
	var label_node: Label3D = cylinder.get_node("Label3D") as Label3D
	assert_same(
		cylinder.target_mesh,
		cylinder_mesh,
		"dev_cylinder.tscn should wire target_mesh to Hologram."
	)
	assert_same(
		cylinder.target_label, label_node, "dev_cylinder.tscn should wire target_label to Label3D."
	)
	assert_almost_eq(
		cylinder.speed,
		-1.0,
		0.001,
		"dev_cylinder.tscn should preserve its speed = -1.0 scene override."
	)
	assert_almost_eq(
		float(cylinder_mesh.get_instance_shader_parameter("speed")),
		-1.0,
		0.001,
		"Initial shader speed uniform should match the -1.0 scene override."
	)

	var expected_label: String = "Extraction Point"
	var expected_line_color: Color = Color(1.0, 0.25, 0.5, 1.0)
	var expected_base_color: Color = Color(0.1, 0.4, 0.9, 0.35)
	var expected_speed: float = 2.5
	var expected_line_count: float = 6.0
	var expected_line_thickness: float = 0.42
	var expected_glow_multiplier: float = 3.75

	cylinder.label_text = expected_label
	cylinder.line_color = expected_line_color
	cylinder.base_color = expected_base_color
	cylinder.speed = expected_speed
	cylinder.line_count = expected_line_count
	cylinder.line_thickness = expected_line_thickness
	cylinder.glow_multiplier = expected_glow_multiplier

	assert_eq(label_node.text, expected_label, "Updating label_text should update Label3D.text.")
	assert_eq(
		cylinder_mesh.get_instance_shader_parameter("line_color"),
		expected_line_color,
		"Updating line_color should update the line_color instance shader parameter."
	)
	assert_eq(
		cylinder_mesh.get_instance_shader_parameter("base_color"),
		expected_base_color,
		"Updating base_color should update the base_color instance shader parameter."
	)
	assert_almost_eq(
		float(cylinder_mesh.get_instance_shader_parameter("speed")),
		expected_speed,
		0.001,
		"Updating speed should update the speed instance shader parameter."
	)
	assert_almost_eq(
		float(cylinder_mesh.get_instance_shader_parameter("line_count")),
		expected_line_count,
		0.001,
		"Updating line_count should update the line_count instance shader parameter."
	)
	assert_almost_eq(
		float(cylinder_mesh.get_instance_shader_parameter("line_thickness")),
		expected_line_thickness,
		0.001,
		"Updating line_thickness should update the line_thickness instance shader parameter."
	)
	assert_almost_eq(
		float(cylinder_mesh.get_instance_shader_parameter("glow_multiplier")),
		expected_glow_multiplier,
		0.001,
		"Updating glow_multiplier should update the glow_multiplier instance shader parameter."
	)


## Verifies dev_arrow.tscn uses DevHologramTool with null target_label and updates uniforms.
func test_dev_arrow_updates_shader_uniforms_without_label() -> void:
	var arrow: DevHologramTool = DEV_ARROW_SCENE.instantiate() as DevHologramTool
	assert_not_null(arrow, "dev_arrow.tscn root should be a DevHologramTool.")
	add_child_autofree(arrow)

	var arrow_mesh: MeshInstance3D = arrow.get_node("MeshInstance3D") as MeshInstance3D
	assert_same(
		arrow.target_mesh, arrow_mesh, "dev_arrow.tscn should wire target_mesh to MeshInstance3D."
	)
	assert_null(arrow.target_label, "dev_arrow.tscn should leave target_label unset.")

	var expected_line_color: Color = Color(0.9, 0.8, 0.1, 1.0)
	var expected_base_color: Color = Color(0.2, 0.05, 0.6, 0.25)
	var expected_speed: float = -3.25
	var expected_line_count: float = 4.5
	var expected_line_thickness: float = 0.28
	var expected_glow_multiplier: float = 4.2

	arrow.label_text = "No Label Target"
	arrow.line_color = expected_line_color
	arrow.base_color = expected_base_color
	arrow.speed = expected_speed
	arrow.line_count = expected_line_count
	arrow.line_thickness = expected_line_thickness
	arrow.glow_multiplier = expected_glow_multiplier

	assert_eq(
		arrow.label_text,
		"No Label Target",
		"Setting label_text without a target_label should store the value safely."
	)
	assert_eq(
		arrow_mesh.get_instance_shader_parameter("line_color"),
		expected_line_color,
		"Updating line_color on dev_arrow should update the line_color shader parameter."
	)
	assert_eq(
		arrow_mesh.get_instance_shader_parameter("base_color"),
		expected_base_color,
		"Updating base_color on dev_arrow should update the base_color shader parameter."
	)
	assert_almost_eq(
		float(arrow_mesh.get_instance_shader_parameter("speed")),
		expected_speed,
		0.001,
		"Updating speed on dev_arrow should update the speed shader parameter."
	)
	assert_almost_eq(
		float(arrow_mesh.get_instance_shader_parameter("line_count")),
		expected_line_count,
		0.001,
		"Updating line_count on dev_arrow should update the line_count shader parameter."
	)
	assert_almost_eq(
		float(arrow_mesh.get_instance_shader_parameter("line_thickness")),
		expected_line_thickness,
		0.001,
		"Updating line_thickness on dev_arrow should update the line_thickness shader parameter."
	)
	assert_almost_eq(
		float(arrow_mesh.get_instance_shader_parameter("glow_multiplier")),
		expected_glow_multiplier,
		0.001,
		"Updating glow_multiplier on dev_arrow should update the glow_multiplier shader parameter."
	)
