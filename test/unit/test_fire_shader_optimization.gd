## Unit tests verifying fire.gdshader optimizations, VolumetricFire tight bounds, and fallback pass.
class_name TestFireShaderOptimization
extends GutTest

## Preloaded volumetric raymarch fire shader.
const FIRE_RAYMARCH_SHADER: Shader = preload("res://vfx/fire.gdshader")
## Preloaded VolumetricFire scene.
const VOLUMETRIC_FIRE_SCENE: PackedScene = preload("res://enemies/fire.tscn")
## Path to the burning metro train scene.
const BURNING_TRAIN_SCENE_PATH: String = "res://props/burning_train/burning_metro_train.tscn"


## Verifies fire.gdshader uses early-Z, no matrix inversions, radial early-out, and tight bounds.
func test_fire_shader_optimization_invariants() -> void:
	assert_not_null(FIRE_RAYMARCH_SHADER, "vfx/fire.gdshader must load cleanly.")
	assert_eq(FIRE_RAYMARCH_SHADER.get_mode(), Shader.MODE_SPATIAL)

	var code: String = FIRE_RAYMARCH_SHADER.code
	assert_false(
		code.contains("inverse(VIEW_MATRIX)"),
		"fire.gdshader must not call inverse(VIEW_MATRIX) per vertex or per fragment."
	)
	assert_true(
		code.contains("INV_VIEW_MATRIX[3].xyz"),
		"fire.gdshader vertex() must use built-in INV_VIEW_MATRIX[3].xyz."
	)
	assert_true(
		code.contains("length(view_pos.xyz)"),
		"fire.gdshader fragment() must compute view-space depth directly via length(view_pos.xyz)."
	)
	assert_true(
		code.contains("render_mode unshaded, cull_back, blend_mix, depth_draw_never;"),
		"fire.gdshader must enable hardware depth testing with cull_back by default."
	)
	assert_false(
		code.contains("depth_test_disabled"),
		"Default fire.gdshader must not disable hardware depth testing."
	)

	var early_out_idx: int = code.find("if (dist >= max_inward_shift)")
	var first_noise_idx: int = code.find("texture(sample_noise")
	assert_gt(early_out_idx, 0, "flame_sdf() must contain radial early-out check.")
	assert_gt(first_noise_idx, early_out_idx, "Radial early-out must precede 3D noise fetches.")
	assert_true(
		code.contains("fire_width * 0.5 + noise_margin"),
		"box_min_world/box_max_world must use fire_width * 0.5 + noise_margin."
	)
	assert_false(
		code.contains("max_reach * 0.7"),
		"Legacy max_reach * 0.7 bounding heuristic must be removed."
	)

	var uniforms: Array = FIRE_RAYMARCH_SHADER.get_shader_uniform_list(true)
	var uniform_names: Array[String] = []
	for entry: Variant in uniforms:
		if entry is Dictionary:
			uniform_names.append(str((entry as Dictionary).get("name", "")))
	for expected: String in [
		"raymarch_steps",
		"sample_jitter",
		"sample_noise",
		"time_scale",
		"noise_scale",
		"noise_threshold",
		"fire_height",
		"fire_width",
		"box_center",
		"sharpness_cutoff",
		"wind_direction",
		"wind_strength",
		"emission_strength",
		"color_core",
		"color_mid",
		"color_outer",
		"color_smoke",
	]:
		assert_true(
			uniform_names.has(expected), "fire.gdshader must preserve uniform '%s'." % expected
		)


## Verifies VolumetricFire._update_volume_mesh() builds a tight BoxMesh with zero underground waste.
func test_volumetric_fire_tight_volume_mesh_sizing() -> void:
	var fire: VolumetricFire = VOLUMETRIC_FIRE_SCENE.instantiate() as VolumetricFire
	assert_not_null(fire, "enemies/fire.tscn must instantiate VolumetricFire.")
	add_child_autofree(fire)

	assert_not_null(fire.mesh_instance, "VolumetricFire must have a mesh_instance.")
	assert_true(fire.mesh_instance.mesh is BoxMesh, "FireMesh must use a BoxMesh.")
	var box: BoxMesh = fire.mesh_instance.mesh as BoxMesh

	var min_y: float = fire.mesh_instance.position.y - box.size.y * 0.5
	assert_almost_eq(min_y, 0.0, 0.001, "Tight BoxMesh must not extend below the floor (y=0).")
	assert_lt(box.size.x, 2.5, "Tight BoxMesh X span must be far smaller than legacy 7.93m box.")
	assert_lt(box.size.y, 3.1, "Tight BoxMesh Y span must be far smaller than legacy 6.63m box.")
	assert_lt(box.size.z, 2.0, "Tight BoxMesh Z span must be far smaller than legacy 7.93m box.")

	var mat: ShaderMaterial = fire.mesh_instance.material_override as ShaderMaterial
	assert_not_null(mat, "VolumetricFire must assign a ShaderMaterial override.")
	var box_center_val: Variant = mat.get_shader_parameter(VolumetricFire.PARAM_BOX_CENTER)
	assert_true(box_center_val is Vector3, "box_center uniform must be a Vector3.")
	if box_center_val is Vector3:
		var anchor: Vector3 = fire.mesh_instance.position + (box_center_val as Vector3)
		assert_almost_eq(
			anchor.length(), 0.0, 0.001, "mesh_instance.position + box_center must stay at origin."
		)

	fire.set_fire_width(2.0)
	fire.set_fire_height(3.0)
	fire.set_wind_direction(Vector3(0.0, 0.0, -1.0))
	fire.set_wind_strength(1.0)

	var updated_box: BoxMesh = fire.mesh_instance.mesh as BoxMesh
	var expected_horiz: float = 2.0 * 0.5 + 0.38 * 0.80
	assert_almost_eq(updated_box.size.x, expected_horiz * 2.0, 0.01)
	assert_almost_eq(updated_box.size.z, expected_horiz * 2.0 + 1.0, 0.01)
	assert_almost_eq(updated_box.size.y, 3.38, 0.01)
	assert_almost_eq(fire.mesh_instance.position.z, -0.5, 0.01)
	assert_almost_eq(fire.mesh_instance.position.y - updated_box.size.y * 0.5, 0.0, 0.001)


## Verifies VolumetricFire switches to back-face fallback only while the camera is inside bounds.
func test_volumetric_fire_camera_inside_fallback() -> void:
	var fire: VolumetricFire = VOLUMETRIC_FIRE_SCENE.instantiate() as VolumetricFire
	add_child_autofree(fire)

	var mat: ShaderMaterial = fire.mesh_instance.material_override as ShaderMaterial
	assert_not_null(mat)
	assert_true(mat.shader.code.contains("cull_back"), "Default shader must use cull_back.")
	assert_false(
		mat.shader.code.contains("depth_test_disabled"),
		"Default shader must keep depth testing enabled."
	)

	fire.update_camera_inside_state(fire.mesh_instance.global_position)
	assert_true(
		mat.shader.code.contains("cull_front"),
		"Camera inside bounds must switch to cull_front fallback shader."
	)
	assert_true(
		mat.shader.code.contains("depth_test_disabled"),
		"Camera inside bounds fallback must disable depth test so back faces remain visible."
	)
	assert_almost_eq(
		float(mat.get_shader_parameter(VolumetricFire.PARAM_FIRE_HEIGHT)),
		fire.fire_height,
		0.001,
		"Shader parameters must be preserved when switching to inside fallback."
	)

	fire.update_camera_inside_state(Vector3(40.0, 2.0, 40.0))
	assert_true(
		mat.shader.code.contains("cull_back"),
		"Camera exiting bounds must restore cull_back depth-tested shader."
	)
	assert_false(
		mat.shader.code.contains("depth_test_disabled"),
		"Restored front-face shader must re-enable hardware depth testing."
	)


## Verifies BurningMetroTrain flame volumes are tightly fitted and non-overlapping along Z.
func test_burning_train_flame_volumes_tight_and_non_overlapping() -> void:
	var train_scene: PackedScene = load(BURNING_TRAIN_SCENE_PATH) as PackedScene
	assert_not_null(train_scene, "burning_metro_train.tscn must load cleanly.")
	var train: Node3D = train_scene.instantiate() as Node3D
	add_child_autofree(train)

	var rear: MeshInstance3D = (
		train.get_node_or_null(^"TrainBody/FlameVolumeRear") as MeshInstance3D
	)
	var mid: MeshInstance3D = train.get_node_or_null(^"TrainBody/FlameVolumeMid") as MeshInstance3D
	var front: MeshInstance3D = (
		train.get_node_or_null(^"TrainBody/FlameVolumeFront") as MeshInstance3D
	)
	assert_not_null(rear)
	assert_not_null(mid)
	assert_not_null(front)
	assert_true(mid.mesh is BoxMesh)
	var box: BoxMesh = mid.mesh as BoxMesh
	assert_lte(box.size.x, 3.0, "Train flame BoxMesh X size must be tightened.")
	assert_lte(box.size.y, 3.0, "Train flame BoxMesh Y size must be tightened.")
	assert_lte(box.size.z, 4.5, "Train flame BoxMesh Z size must be tightened.")

	var rear_max_z: float = rear.position.z + box.size.z * 0.5
	var mid_min_z: float = mid.position.z - box.size.z * 0.5
	var mid_max_z: float = mid.position.z + box.size.z * 0.5
	var front_min_z: float = front.position.z - box.size.z * 0.5
	assert_lt(rear_max_z, mid_min_z, "Rear and Mid train flame volumes must not overlap.")
	assert_lt(mid_max_z, front_min_z, "Mid and Front train flame volumes must not overlap.")
