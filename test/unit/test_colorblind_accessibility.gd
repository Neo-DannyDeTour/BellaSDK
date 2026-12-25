## Unit tests validating colorblind Daltonization math and component-level non-color cues.
class_name TestColorblindAccessibility
extends GutTest

const COLORBLIND_SHADER_PATH: String = "res://vfx/colorblind.gdshader"
const OUTLINE_SHADER_PATH: String = "res://vfx/outline_shader_adaptable.gdshader"
const KEYCARD_LOCK_SCRIPT: GDScript = preload("res://interactables/keycard_lock.gd")


func _rgb_to_lms(c: Vector3) -> Vector3:
	var l_val: float = (17.8824 * c.x) + (43.5161 * c.y) + (4.11935 * c.z)
	var m_val: float = (3.45565 * c.x) + (27.1554 * c.y) + (3.86714 * c.z)
	var s_val: float = (0.0299566 * c.x) + (0.184309 * c.y) + (1.46709 * c.z)
	return Vector3(l_val, m_val, s_val)


func _lms_to_rgb(lms: Vector3) -> Vector3:
	var r_val: float = (0.0809444479 * lms.x) + (-0.130504409 * lms.y) + (0.116721066 * lms.z)
	var g_val: float = (-0.0102485335 * lms.x) + (0.0540193266 * lms.y) + (-0.113614708 * lms.z)
	var b_val: float = (-0.000365296938 * lms.x) + (-0.00412161469 * lms.y) + (0.693511405 * lms.z)
	return Vector3(r_val, g_val, b_val)


func _clamp01(v: Vector3) -> Vector3:
	return Vector3(clampf(v.x, 0.0, 1.0), clampf(v.y, 0.0, 1.0), clampf(v.z, 0.0, 1.0))


func _max_zero(v: Vector3) -> Vector3:
	return Vector3(maxf(v.x, 0.0), maxf(v.y, 0.0), maxf(v.z, 0.0))


func _sim_protanopia(c: Vector3) -> Vector3:
	var lms: Vector3 = _rgb_to_lms(c)
	var sim_lms: Vector3 = Vector3((2.02344 * lms.y) + (-2.52581 * lms.z), lms.y, lms.z)
	return _clamp01(_lms_to_rgb(_max_zero(sim_lms)))


func _sim_deuteranopia(c: Vector3) -> Vector3:
	var lms: Vector3 = _rgb_to_lms(c)
	var sim_lms: Vector3 = Vector3(lms.x, (0.494207 * lms.x) + (1.24827 * lms.z), lms.z)
	return _clamp01(_lms_to_rgb(_max_zero(sim_lms)))


func _sim_tritanopia(c: Vector3) -> Vector3:
	var lms: Vector3 = _rgb_to_lms(c)
	var sim_lms: Vector3 = Vector3(lms.x, lms.y, (-0.395913 * lms.x) + (0.801109 * lms.y))
	return _clamp01(_lms_to_rgb(_max_zero(sim_lms)))


func _apply_protanopia(c: Vector3) -> Vector3:
	var err: Vector3 = c - _sim_protanopia(c)
	var shift: Vector3 = Vector3(0.0, (0.7 * err.x) + err.y, (0.7 * err.x) + err.z)
	return _clamp01(c + shift)


func _apply_deuteranopia(c: Vector3) -> Vector3:
	var err: Vector3 = c - _sim_deuteranopia(c)
	var shift: Vector3 = Vector3((0.7 * err.y) + err.x, 0.0, (0.7 * err.y) + err.z)
	return _clamp01(c + shift)


func _apply_tritanopia(c: Vector3) -> Vector3:
	var err: Vector3 = c - _sim_tritanopia(c)
	var shift: Vector3 = Vector3(err.x + (0.5 * err.z), err.y - (0.5 * err.z), 0.0)
	return _clamp01(c + shift)


func _extract_glsl_function(source: String, fn_header: String) -> String:
	var start_idx: int = source.find(fn_header)
	if start_idx == -1:
		return ""
	var open_idx: int = source.find("{", start_idx)
	if open_idx == -1:
		return ""
	var depth: int = 0
	for i: int in range(open_idx, source.length()):
		var ch: String = source.substr(i, 1)
		if ch == "{":
			depth += 1
		elif ch == "}":
			depth -= 1
			if depth == 0:
				return source.substr(start_idx, i - start_idx + 1)
	return ""


## Verifies colorblind.gdshader uses the err.g deuteranopia shift and preserves other modes.
func test_colorblind_shader_deuteranopia_formula_and_preserved_modes() -> void:
	var shader_res: Resource = ResourceLoader.load(COLORBLIND_SHADER_PATH)
	assert_true(shader_res is Shader, "colorblind.gdshader should load as a Shader.")
	var source: String = (shader_res as Shader).code if shader_res is Shader else ""

	var deutan_fn: String = _extract_glsl_function(source, "vec3 apply_deuteranopia(vec3 c)")
	assert_ne(deutan_fn, "", "apply_deuteranopia() must exist in colorblind.gdshader.")
	assert_true(
		deutan_fn.contains("(0.7 * err.g) + err.r"),
		"apply_deuteranopia must shift err.g into the red channel."
	)
	assert_true(
		deutan_fn.contains("(0.7 * err.g) + err.b"),
		"apply_deuteranopia must shift err.g into the blue channel."
	)
	assert_false(
		deutan_fn.contains("(0.7 * err.r) + err.g"),
		"apply_deuteranopia must not reuse the protanopia err.r shift."
	)

	var protan_fn: String = _extract_glsl_function(source, "vec3 apply_protanopia(vec3 c)")
	assert_true(
		protan_fn.contains("(0.7 * err.r) + err.g") and protan_fn.contains("(0.7 * err.r) + err.b"),
		"apply_protanopia shift formula must remain unchanged."
	)

	var tritan_fn: String = _extract_glsl_function(source, "vec3 apply_tritanopia(vec3 c)")
	assert_true(
		tritan_fn.contains("err.r + (0.5 * err.b)") and tritan_fn.contains("err.g - (0.5 * err.b)"),
		"apply_tritanopia shift formula must remain unchanged."
	)

	assert_true(
		source.contains("vec3 apply_achromatopsia("),
		"apply_achromatopsia must remain present in colorblind.gdshader."
	)
	assert_true(
		source.contains("else if (mode == 5)"),
		"Split-screen mode 5 must remain intact in colorblind.gdshader."
	)


func _apply_deuteranopia_legacy_bug(c: Vector3) -> Vector3:
	var err: Vector3 = c - _sim_deuteranopia(c)
	var shift: Vector3 = Vector3(0.0, (0.7 * err.x) + err.y, (0.7 * err.x) + err.z)
	return _clamp01(c + shift)


## Verifies Daltonization RGB outputs and perceived contrast separation for all three dichromacies.
func test_daltonization_math_outputs_and_contrast_separation() -> void:
	var pure_red: Vector3 = Vector3(1.0, 0.0, 0.0)
	var pure_green: Vector3 = Vector3(0.0, 1.0, 0.0)
	var pure_blue: Vector3 = Vector3(0.0, 0.0, 1.0)
	var pure_yellow: Vector3 = Vector3(1.0, 1.0, 0.0)

	# Deuteranopia: perceived red-green separation rises from 0.4940 (buggy) to 0.6210 (fixed)
	var uncomp_deutan_dist: float = _sim_deuteranopia(pure_red).distance_to(
		_sim_deuteranopia(pure_green)
	)
	var buggy_deutan_dist: float = (
		_sim_deuteranopia(_apply_deuteranopia_legacy_bug(pure_red))
		. distance_to(_sim_deuteranopia(_apply_deuteranopia_legacy_bug(pure_green)))
	)
	var comp_deutan_red: Vector3 = _apply_deuteranopia(pure_red)
	var comp_deutan_green: Vector3 = _apply_deuteranopia(pure_green)
	var comp_deutan_dist: float = _sim_deuteranopia(comp_deutan_red).distance_to(
		_sim_deuteranopia(comp_deutan_green)
	)
	assert_almost_eq(
		uncomp_deutan_dist,
		0.5866,
		0.001,
		"Baseline uncompensated deuteranope red-green distance should be ~0.5866."
	)
	assert_almost_eq(
		buggy_deutan_dist,
		0.4940,
		0.001,
		"Legacy protanopia-shift bug reduced deuteranope red-green distance to ~0.4940."
	)
	assert_almost_eq(
		comp_deutan_dist,
		0.6210,
		0.0005,
		"Corrected deuteranopia red-green distance should be ~0.6210."
	)
	assert_gt(
		comp_deutan_dist,
		uncomp_deutan_dist,
		"Deuteranopia Daltonization must improve perceived separation over uncompensated colors."
	)
	assert_gt(
		comp_deutan_dist,
		buggy_deutan_dist + 0.12,
		"Corrected deuteranopia shift must substantially outperform legacy protanopia shift."
	)
	assert_almost_eq(comp_deutan_red.x, 1.0, 0.001)
	assert_almost_eq(comp_deutan_red.y, 0.0, 0.001)
	assert_almost_eq(comp_deutan_red.z, 0.0, 0.001)
	assert_almost_eq(comp_deutan_green.x, 0.0, 0.001)
	assert_almost_eq(comp_deutan_green.y, 1.0, 0.001)
	assert_almost_eq(comp_deutan_green.z, 0.1826, 0.001)

	# Protanopia: verify unchanged Daltonization RGB outputs for pure red and pure green
	var comp_protan_red: Vector3 = _apply_protanopia(pure_red)
	var comp_protan_green: Vector3 = _apply_protanopia(pure_green)
	assert_almost_eq(comp_protan_red.x, 1.0, 0.001)
	assert_almost_eq(comp_protan_red.y, 0.5089, 0.001)
	assert_almost_eq(comp_protan_red.z, 0.6173, 0.001)
	assert_almost_eq(comp_protan_green.x, 0.0, 0.001)
	assert_almost_eq(comp_protan_green.y, 0.4911, 0.001)
	assert_almost_eq(comp_protan_green.z, 0.0, 0.001)

	# Tritanopia: verify unchanged Daltonization RGB outputs and valid separation
	var comp_tritan_blue: Vector3 = _apply_tritanopia(pure_blue)
	var comp_tritan_yellow: Vector3 = _apply_tritanopia(pure_yellow)
	assert_almost_eq(comp_tritan_blue.x, 0.0, 0.001)
	assert_almost_eq(comp_tritan_blue.y, 0.0, 0.001)
	assert_almost_eq(comp_tritan_blue.z, 1.0, 0.001)
	assert_almost_eq(comp_tritan_yellow.x, 1.0, 0.001)
	assert_almost_eq(comp_tritan_yellow.y, 1.0, 0.001)
	assert_almost_eq(comp_tritan_yellow.z, 0.0, 0.001)
	var comp_tritan_dist: float = _sim_tritanopia(comp_tritan_blue).distance_to(
		_sim_tritanopia(comp_tritan_yellow)
	)
	assert_gt(comp_tritan_dist, 1.7, "Tritanopia blue-yellow separation must remain high.")


## Verifies KeycardLock shows persistent non-color locked/unlocked cues while clearing status_label.
func test_keycard_lock_persistent_non_color_state_indicator() -> void:
	var prev_photo: bool = VisualSafetyManager.is_photosensitivity_active()
	VisualSafetyManager.set_photosensitivity_enabled(true)

	var lock: KeycardLock = KEYCARD_LOCK_SCRIPT.new()
	var status_lbl: Label3D = Label3D.new()
	lock.status_label = status_lbl
	lock.add_child(status_lbl)
	lock.required_card_id = &"B2"
	add_child_autofree(lock)

	assert_eq(lock.lock_color, Color.RED, "Default lock_color export must be preserved.")
	assert_not_null(
		lock.state_indicator_label, "KeycardLock should provide a persistent state indicator label."
	)
	assert_true(
		lock.state_indicator_label.visible, "State indicator must be visible without aim focus."
	)
	assert_eq(lock.state_indicator_label.text, KeycardLock.STATE_TEXT_LOCKED)
	assert_eq(status_lbl.text, "", "status_label should start blank when unfocused.")

	lock.call(&"_on_focused")
	assert_eq(status_lbl.text, "LOCKED - requires B2 card")
	lock.call(&"_on_unfocused")
	assert_eq(status_lbl.text, "", "Unfocusing must clear status_label.")
	assert_true(
		lock.state_indicator_label.visible,
		"Persistent state indicator must remain visible after unfocus."
	)
	assert_eq(lock.state_indicator_label.text, KeycardLock.STATE_TEXT_LOCKED)

	var dummy_player: CharacterBody3D = CharacterBody3D.new()
	add_child_autofree(dummy_player)
	lock.call(&"_on_interacted", dummy_player)
	assert_eq(status_lbl.text, "DENIED")
	assert_eq(lock.state_indicator_label.text, KeycardLock.STATE_TEXT_LOCKED)

	KeycardSystem.add_card(&"B2")
	lock.call(&"_on_interacted", dummy_player)
	assert_eq(status_lbl.text, "GRANTED")
	assert_true(lock.state_indicator_label.visible)
	assert_eq(lock.state_indicator_label.text, KeycardLock.STATE_TEXT_UNLOCKED)
	assert_ne(
		KeycardLock.STATE_TEXT_LOCKED,
		KeycardLock.STATE_TEXT_UNLOCKED,
		"Locked and unlocked non-color state symbols must be distinct."
	)

	KeycardSystem.consume_card(&"B2")
	VisualSafetyManager.set_photosensitivity_enabled(prev_photo)


## Verifies PuzzleSocket displays three distinct persistent non-color states for all power states.
func test_puzzle_socket_three_state_non_color_indicator() -> void:
	var socket: PuzzleSocket = PuzzleSocket.new()
	var light: OmniLight3D = OmniLight3D.new()
	light.name = "OmniLight3D"
	socket.add_child(light)
	socket.indicator_light = light

	var prompt_label: Label3D = Label3D.new()
	prompt_label.name = "Label3D"
	socket.add_child(prompt_label)
	socket.label = prompt_label

	var snap: Marker3D = Marker3D.new()
	snap.name = "Marker3D"
	socket.add_child(snap)
	socket.snap_position = snap

	socket.is_power_source = false
	socket.requires_power_link = true
	socket.can_be_unplugged = true
	add_child_autofree(socket)

	assert_not_null(
		socket.state_indicator_label,
		"PuzzleSocket should provide a persistent state indicator label."
	)
	assert_false(
		prompt_label.visible, "Interaction prompt label should stay hidden when unfocused."
	)
	assert_true(
		socket.state_indicator_label.visible, "State indicator must be visible when unfocused."
	)
	assert_eq(socket.get_power_visual_state(), PuzzleSocket.PowerVisualState.UNPOWERED)
	assert_eq(socket.state_indicator_label.text, PuzzleSocket.STATE_TEXT_UNPOWERED)
	assert_eq(light.light_color, Color.RED)

	var mock_plug: RigidBody3D = RigidBody3D.new()
	mock_plug.add_to_group("plug")
	add_child_autofree(mock_plug)

	# Plugged without power link
	socket.plug_in(mock_plug)
	assert_eq(socket.get_power_visual_state(), PuzzleSocket.PowerVisualState.PLUGGED_UNLINKED)
	assert_eq(socket.state_indicator_label.text, PuzzleSocket.STATE_TEXT_PLUGGED_UNLINKED)
	assert_eq(light.light_color, Color.YELLOW)
	assert_true(socket.state_indicator_label.visible)

	# Energized via power link
	socket._on_plug_power_changed(true)
	assert_eq(socket.get_power_visual_state(), PuzzleSocket.PowerVisualState.ENERGIZED)
	assert_eq(socket.state_indicator_label.text, PuzzleSocket.STATE_TEXT_ENERGIZED)
	assert_eq(light.light_color, Color.GREEN)
	assert_true(socket.state_indicator_label.visible)

	# Unplugged reverts to unpowered
	socket.unplug()
	assert_eq(socket.get_power_visual_state(), PuzzleSocket.PowerVisualState.UNPOWERED)
	assert_eq(socket.state_indicator_label.text, PuzzleSocket.STATE_TEXT_UNPOWERED)
	assert_eq(light.light_color, Color.RED)

	# All three non-color labels must be pairwise distinct and non-empty
	assert_ne(PuzzleSocket.STATE_TEXT_UNPOWERED, "")
	assert_ne(PuzzleSocket.STATE_TEXT_UNPOWERED, PuzzleSocket.STATE_TEXT_PLUGGED_UNLINKED)
	assert_ne(PuzzleSocket.STATE_TEXT_PLUGGED_UNLINKED, PuzzleSocket.STATE_TEXT_ENERGIZED)
	assert_ne(PuzzleSocket.STATE_TEXT_UNPOWERED, PuzzleSocket.STATE_TEXT_ENERGIZED)


## Verifies CrosshairHUD non-color lock-on bracket uniform and scale transitions and clean revert.
func test_crosshair_hud_aim_assist_non_color_lock_cues() -> void:
	var prev_reduce_motion: bool = VisualSafetyManager.is_reduce_motion_active()
	var prev_photo: bool = VisualSafetyManager.is_photosensitivity_active()

	var shader_res: Resource = ResourceLoader.load(OUTLINE_SHADER_PATH)
	assert_true(shader_res is Shader, "outline_shader_adaptable.gdshader should load as a Shader.")

	var hud: CrosshairHUD = CrosshairHUD.new()
	var dot: TextureRect = TextureRect.new()
	dot.name = "CenterDot"
	dot.custom_minimum_size = Vector2(32.0, 32.0)
	dot.size = Vector2(32.0, 32.0)
	var mat: ShaderMaterial = ShaderMaterial.new()
	mat.shader = shader_res as Shader
	dot.material = mat
	var zoom_outer: TextureRect = TextureRect.new()
	zoom_outer.name = "UICircleZoom"
	var zoom_inner: TextureRect = TextureRect.new()
	zoom_inner.name = "UICircleZoomInner"
	hud.add_child(dot)
	hud.add_child(zoom_outer)
	hud.add_child(zoom_inner)
	add_child_autofree(hud)

	assert_eq(CrosshairHUD.PARAM_LOCK_BRACKET, &"shader_parameter/lock_bracket_weight")
	assert_false(hud.is_target_locked())

	# Under reduce-motion + photosensitivity, lock cues snap immediately with zero flashing
	VisualSafetyManager.set_photosensitivity_enabled(true)
	VisualSafetyManager.set_reduce_motion_enabled(true)

	hud._on_aim_assist_target_acquired(true, Vector2(640.0, 360.0))
	assert_true(hud.is_target_locked(), "CrosshairHUD should report active lock on target.")
	assert_eq(dot.scale, CrosshairHUD.LOCK_RETICLE_SCALE)
	var lock_weight_on: Variant = mat.get_shader_parameter(&"lock_bracket_weight")
	assert_true(lock_weight_on is float)
	if lock_weight_on is float:
		assert_almost_eq(lock_weight_on as float, 1.0, 0.001)

	hud._on_aim_assist_target_acquired(false, Vector2.ZERO)
	assert_false(hud.is_target_locked(), "CrosshairHUD should clear lock when target is dropped.")
	assert_eq(dot.scale, Vector2.ONE)
	var lock_weight_off: Variant = mat.get_shader_parameter(&"lock_bracket_weight")
	assert_true(lock_weight_off is float)
	if lock_weight_off is float:
		assert_almost_eq(lock_weight_off as float, 0.0, 0.001)

	# Restore VisualSafetyManager flags and verify normal tweened mode works without material too
	VisualSafetyManager.set_reduce_motion_enabled(false)
	VisualSafetyManager.set_photosensitivity_enabled(false)
	dot.material = null
	hud._on_aim_assist_target_acquired(true, Vector2(640.0, 360.0))
	assert_true(hud.is_target_locked())
	hud._on_aim_assist_target_acquired(false, Vector2.ZERO)
	assert_false(hud.is_target_locked())

	VisualSafetyManager.set_reduce_motion_enabled(prev_reduce_motion)
	VisualSafetyManager.set_photosensitivity_enabled(prev_photo)
