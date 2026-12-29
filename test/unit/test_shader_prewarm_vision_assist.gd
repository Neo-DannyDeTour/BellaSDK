## Unit tests ensuring [ShaderPrewarm] skips VisionAssistMesh and clip-space POSITION shaders.
class_name TestShaderPrewarmVisionAssist
extends GutTest

const VISION_ASSIST_SHADER: Shader = preload("res://ui/VisionAssist.gdshader")


## Subclass of [ShaderPrewarm] exposing a deterministic scan root for headless tests.
class TestablePrewarm:
	extends ShaderPrewarm

	var scan_root: Node = null

	func _ready() -> void:
		set_process(false)
		set_physics_process(false)

	func _is_headless_display() -> bool:
		return false

	func _get_scan_root() -> Node:
		return scan_root


## Verifies ShaderPrewarm skips VisionAssistMesh, skip metadata, and POSITION-override shaders.
func test_skips_vision_assist_and_position_override_keeps_normal_mesh() -> void:
	var root: Node3D = Node3D.new()
	var normal_mesh: MeshInstance3D = MeshInstance3D.new()
	normal_mesh.name = "NormalWorldMesh"
	var normal_mat: StandardMaterial3D = StandardMaterial3D.new()
	normal_mesh.material_override = normal_mat
	root.add_child(normal_mesh)

	var va_mesh: MeshInstance3D = MeshInstance3D.new()
	va_mesh.name = "VisionAssistMesh"
	var va_mat: StandardMaterial3D = StandardMaterial3D.new()
	va_mesh.material_override = va_mat
	root.add_child(va_mesh)

	var meta_skip_mesh: MeshInstance3D = MeshInstance3D.new()
	meta_skip_mesh.name = "MetaSkipMesh"
	meta_skip_mesh.set_meta(&"skip_shader_prewarm", true)
	var meta_skip_mat: StandardMaterial3D = StandardMaterial3D.new()
	meta_skip_mesh.material_override = meta_skip_mat
	root.add_child(meta_skip_mesh)

	var fullscreen_shader_mesh: MeshInstance3D = MeshInstance3D.new()
	fullscreen_shader_mesh.name = "FullscreenShaderMesh"
	var va_shader_mat: ShaderMaterial = ShaderMaterial.new()
	va_shader_mat.shader = VISION_ASSIST_SHADER
	fullscreen_shader_mesh.material_override = va_shader_mat
	root.add_child(fullscreen_shader_mesh)

	var prewarm: TestablePrewarm = TestablePrewarm.new()
	prewarm.scan_root = root
	prewarm._step_scene_material_scan()

	assert_true(
		ShaderPrewarm._overrides_clip_space_position(VISION_ASSIST_SHADER),
		"VisionAssist.gdshader must be detected as a clip-space POSITION override."
	)
	assert_eq(
		prewarm._mesh_materials.size(),
		1,
		"Only the normal world mesh material should be queued for prewarming."
	)
	assert_true(
		prewarm._mesh_materials.has(normal_mat), "NormalWorldMesh material must remain queued."
	)
	assert_false(prewarm._mesh_materials.has(va_mat), "VisionAssistMesh material must be skipped.")
	assert_false(
		prewarm._mesh_materials.has(meta_skip_mat),
		"Nodes with skip_shader_prewarm metadata must be skipped."
	)
	assert_false(
		prewarm._mesh_materials.has(va_shader_mat),
		"POSITION-override VisionAssist.gdshader material must be skipped."
	)

	prewarm.free()
	root.free()
