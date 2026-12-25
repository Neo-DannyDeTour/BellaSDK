## Unit tests verifying Kuwahara screen filter shader deduplication and math equivalence.
class_name TestKuwaharaShaderOptimization
extends GutTest

## Path to the Kuwahara post-process canvas_item shader.
const KUWAHARA_SHADER_PATH: String = "res://vfx/kuwahara.gdshader"

## Filter radius matching `const int RADIUS = 3;` in kuwahara.gdshader.
const RADIUS: int = 3

## Width and height of the 7x7 sampling window.
const GRID_SIZE: int = RADIUS * 2 + 1

## Maximum floating-point tolerance for reordered quadrant accumulations.
const EPSILON: float = 1e-5


## Resets PostProcessLayer screen filter state after each test.
func after_each() -> void:
	if is_instance_valid(PostProcessLayer):
		PostProcessLayer.set_screen_filter("off")


## Reads a texel at integer offset (x, y) in [-RADIUS, RADIUS] from a flattened 7x7 grid.
func _sample_grid(grid: Array[Vector3], x: int, y: int) -> Vector3:
	return grid[(y + RADIUS) * GRID_SIZE + (x + RADIUS)]


## Selects the minimum-variance quadrant mean using the exact shader formula.
func _select_kuwahara_color(
	means: Array[Vector3],
	variances: Array[Vector3],
) -> Dictionary:
	var samples: float = float((RADIUS + 1) * (RADIUS + 1))
	var min_variance: float = 100.0
	var final_color: Vector3 = Vector3.ZERO
	var selected_quadrant: int = -1

	for k: int in range(4):
		means[k] /= samples
		var raw_var: Vector3 = variances[k] / samples - means[k] * means[k]
		variances[k] = Vector3(absf(raw_var.x), absf(raw_var.y), absf(raw_var.z))
		var total_variance: float = variances[k].x + variances[k].y + variances[k].z
		if total_variance < min_variance:
			min_variance = total_variance
			final_color = means[k]
			selected_quadrant = k

	return {
		"color": final_color,
		"means": means,
		"variances": variances,
		"selected_quadrant": selected_quadrant,
	}


## Evaluates the legacy 4-loop (64-fetch) Kuwahara algorithm on a 7x7 neighborhood.
func _evaluate_four_loop_reference(grid: Array[Vector3]) -> Dictionary:
	var means: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]
	var variances: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]
	var fetches: int = 0

	for i: int in range(RADIUS + 1):
		for j: int in range(RADIUS + 1):
			var c: Vector3 = _sample_grid(grid, i, j)
			fetches += 1
			means[0] += c
			variances[0] += c * c

	for i: int in range(RADIUS + 1):
		for j: int in range(RADIUS + 1):
			var c: Vector3 = _sample_grid(grid, i, -j)
			fetches += 1
			means[1] += c
			variances[1] += c * c

	for i: int in range(RADIUS + 1):
		for j: int in range(RADIUS + 1):
			var c: Vector3 = _sample_grid(grid, -i, j)
			fetches += 1
			means[2] += c
			variances[2] += c * c

	for i: int in range(RADIUS + 1):
		for j: int in range(RADIUS + 1):
			var c: Vector3 = _sample_grid(grid, -i, -j)
			fetches += 1
			means[3] += c
			variances[3] += c * c

	var result: Dictionary = _select_kuwahara_color(means, variances)
	result["fetches"] = fetches
	return result


## Evaluates the deduplicated single-pass 7x7 (49-fetch) Kuwahara algorithm.
func _evaluate_single_pass_reference(grid: Array[Vector3]) -> Dictionary:
	var means: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]
	var variances: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]
	var fetches: int = 0

	for x: int in range(-RADIUS, RADIUS + 1):
		for y: int in range(-RADIUS, RADIUS + 1):
			var c: Vector3 = _sample_grid(grid, x, y)
			var c_sq: Vector3 = c * c
			fetches += 1

			if x >= 0 and y >= 0:
				means[0] += c
				variances[0] += c_sq
			if x >= 0 and y <= 0:
				means[1] += c
				variances[1] += c_sq
			if x <= 0 and y >= 0:
				means[2] += c
				variances[2] += c_sq
			if x <= 0 and y <= 0:
				means[3] += c
				variances[3] += c_sq

	var result: Dictionary = _select_kuwahara_color(means, variances)
	result["fetches"] = fetches
	return result


## Asserts fetch-count reduction and numerical equivalence between 4-loop and 1-loop passes.
func _assert_reference_equivalence(grid: Array[Vector3], case_name: String) -> Dictionary:
	var legacy: Dictionary = _evaluate_four_loop_reference(grid)
	var single: Dictionary = _evaluate_single_pass_reference(grid)

	assert_eq(int(legacy["fetches"]), 64, "%s: legacy 4-loop must issue 64 fetches." % case_name)
	assert_eq(int(single["fetches"]), 49, "%s: single-pass must issue 49 fetches." % case_name)

	var legacy_means: Array[Vector3] = legacy["means"] as Array[Vector3]
	var single_means: Array[Vector3] = single["means"] as Array[Vector3]
	var legacy_vars: Array[Vector3] = legacy["variances"] as Array[Vector3]
	var single_vars: Array[Vector3] = single["variances"] as Array[Vector3]

	for k: int in range(4):
		assert_almost_eq(
			single_means[k],
			legacy_means[k],
			Vector3(EPSILON, EPSILON, EPSILON),
			"%s: quadrant %d mean must match legacy output." % [case_name, k]
		)
		assert_almost_eq(
			single_vars[k],
			legacy_vars[k],
			Vector3(EPSILON, EPSILON, EPSILON),
			"%s: quadrant %d variance must match legacy output." % [case_name, k]
		)

	assert_almost_eq(
		single["color"] as Vector3,
		legacy["color"] as Vector3,
		Vector3(EPSILON, EPSILON, EPSILON),
		"%s: final Kuwahara color must match legacy output." % case_name
	)
	return single


## Verifies kuwahara.gdshader compiles cleanly and enforces single-pass fetch invariants.
func test_kuwahara_shader_compilation_and_invariants() -> void:
	var shader: Shader = load(KUWAHARA_SHADER_PATH) as Shader
	assert_not_null(shader, "kuwahara.gdshader must load cleanly.")
	assert_eq(
		shader.get_mode(), Shader.MODE_CANVAS_ITEM, "Kuwahara shader must be a canvas_item shader."
	)

	var uniforms: Array = shader.get_shader_uniform_list(true)
	assert_eq(
		uniforms.size(),
		0,
		"Kuwahara shader should not add inspector uniforms beyond hint_screen_texture."
	)

	var code: String = shader.code
	assert_true(
		(
			code
			. contains(
				"uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_nearest;"
			)
		),
		"Shader must preserve screen_texture sampler hints."
	)
	assert_true(code.contains("const int RADIUS = 3;"), "Shader must preserve RADIUS = 3.")
	assert_eq(
		code.count("texture(screen_texture,"),
		1,
		"Shader must issue a single texture(screen_texture, ...) call in the 7x7 loop."
	)
	assert_eq(code.count("color * color"), 1, "Shader must square color once per unique texel.")
	assert_true(
		code.contains("for (int x = -RADIUS; x <= RADIUS; x++)"),
		"Shader must scan x across [-RADIUS, RADIUS] in one outer loop."
	)
	assert_true(
		code.contains("for (int y = -RADIUS; y <= RADIUS; y++)"),
		"Shader must scan y across [-RADIUS, RADIUS] in one inner loop."
	)
	assert_true(
		code.contains("for (int k = 0; k < 4; k++)"),
		"Shader must preserve the 4-quadrant variance selection loop."
	)


## Verifies 4-loop and 1-loop equivalence on a uniform color neighborhood.
func test_cpu_reference_uniform_input() -> void:
	var grid: Array[Vector3] = []
	var constant_color: Vector3 = Vector3(0.25, 0.5, 0.75)
	for _i: int in range(GRID_SIZE * GRID_SIZE):
		grid.append(constant_color)

	var result: Dictionary = _assert_reference_equivalence(grid, "uniform")
	assert_almost_eq(
		result["color"] as Vector3,
		constant_color,
		Vector3(EPSILON, EPSILON, EPSILON),
		"Uniform neighborhood must preserve its exact color."
	)


## Verifies 4-loop and 1-loop equivalence on a smooth directional gradient.
func test_cpu_reference_gradient_input() -> void:
	var grid: Array[Vector3] = []
	for y: int in range(-RADIUS, RADIUS + 1):
		for x: int in range(-RADIUS, RADIUS + 1):
			var r: float = float(x + RADIUS) / float(GRID_SIZE - 1)
			var g: float = float(y + RADIUS) / float(GRID_SIZE - 1)
			var b: float = clampf(0.5 * r + 0.5 * g, 0.0, 1.0)
			grid.append(Vector3(r, g, b))

	_assert_reference_equivalence(grid, "gradient")


## Verifies 4-loop and 1-loop equivalence across horizontal, vertical, and diagonal step edges.
func test_cpu_reference_step_edge_inputs() -> void:
	var dark: Vector3 = Vector3(0.1, 0.12, 0.15)
	var bright: Vector3 = Vector3(0.92, 0.84, 0.76)

	var vertical_edge: Array[Vector3] = []
	var horizontal_edge: Array[Vector3] = []
	var diagonal_edge: Array[Vector3] = []
	for y: int in range(-RADIUS, RADIUS + 1):
		for x: int in range(-RADIUS, RADIUS + 1):
			vertical_edge.append(bright if x >= 0 else dark)
			horizontal_edge.append(bright if y >= 0 else dark)
			diagonal_edge.append(bright if (x + y) >= 0 else dark)

	var v_res: Dictionary = _assert_reference_equivalence(vertical_edge, "vertical_step_edge")
	assert_almost_eq(
		v_res["color"] as Vector3,
		bright,
		Vector3(EPSILON, EPSILON, EPSILON),
		"Vertical step edge must select the zero-variance bright quadrant."
	)

	var h_res: Dictionary = _assert_reference_equivalence(horizontal_edge, "horizontal_step_edge")
	assert_almost_eq(
		h_res["color"] as Vector3,
		bright,
		Vector3(EPSILON, EPSILON, EPSILON),
		"Horizontal step edge must select the zero-variance bright quadrant."
	)

	_assert_reference_equivalence(diagonal_edge, "diagonal_step_edge")


## Verifies 4-loop and 1-loop equivalence on a symmetric exact-variance-tie input.
func test_cpu_reference_variance_tie_input() -> void:
	var grid: Array[Vector3] = []
	for y: int in range(-RADIUS, RADIUS + 1):
		for x: int in range(-RADIUS, RADIUS + 1):
			var dist: float = float(absi(x) + absi(y)) / float(RADIUS * 2)
			grid.append(Vector3(dist, 1.0 - dist, 0.5 * dist))

	var result: Dictionary = _assert_reference_equivalence(grid, "variance_tie")
	assert_eq(
		int(result["selected_quadrant"]),
		0,
		"Symmetric exact-variance tie must deterministically select quadrant 0."
	)


## Verifies PostProcessLayer activates kuwahara cleanly with the optimized shader.
func test_post_process_layer_applies_kuwahara_shader() -> void:
	PostProcessLayer.set_screen_filter("kuwahara")
	assert_eq(PostProcessLayer.active_screen_filter, "kuwahara")
	assert_true(PostProcessLayer.screen_filter_rect.visible)
	assert_true(PostProcessLayer.screen_filter_rect.material is ShaderMaterial)
	var mat: ShaderMaterial = PostProcessLayer.screen_filter_rect.material as ShaderMaterial
	assert_eq(mat.shader, load(KUWAHARA_SHADER_PATH))
