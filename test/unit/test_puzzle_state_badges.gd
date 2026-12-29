## Unit tests verifying shared high-contrast 3D state badges across puzzle objects.
class_name TestPuzzleStateBadges
extends GutTest


## Verifies [StateIndicatorBadge] applies white-on-black high-contrast defaults and reuses nodes.
func test_state_indicator_badge_defaults_and_reuse() -> void:
	var host: Node3D = Node3D.new()
	add_child_autofree(host)

	var badge: Label3D = StateIndicatorBadge.ensure_on(host, null, Vector3(0.0, 0.5, 0.1))
	assert_not_null(badge, "ensure_on must create a StateIndicatorBadge when none exists.")
	assert_true(badge is StateIndicatorBadge, "Auto-created badge must be a StateIndicatorBadge.")
	assert_eq(badge.name, StateIndicatorBadge.DEFAULT_NODE_NAME)
	assert_eq(badge.position, Vector3(0.0, 0.5, 0.1))
	assert_eq(badge.billboard, BaseMaterial3D.BILLBOARD_ENABLED)
	assert_false(badge.double_sided)
	assert_true(badge.no_depth_test)
	assert_almost_eq(badge.pixel_size, 0.004, 0.0001)
	assert_eq(badge.font_size, 36)
	assert_eq(badge.outline_size, 12)
	assert_eq(badge.modulate, Color.WHITE)
	assert_eq(badge.outline_modulate, Color.BLACK)

	var reused: Label3D = StateIndicatorBadge.ensure_on(host, null, Vector3(1.0, 2.0, 3.0))
	assert_eq(reused, badge, "ensure_on must reuse an existing StateIndicatorLabel child.")


## Verifies [EmergencyVentButton] shows [O] READY on load and [X] PRESSED after pressing.
func test_emergency_vent_button_state_badge() -> void:
	var button: EmergencyVentButton = EmergencyVentButton.new()
	var prompt: Label3D = Label3D.new()
	prompt.name = "LabelInteract"
	prompt.text = "[E] Emergency Fan Stop"
	button.add_child(prompt)
	add_child_autofree(button)

	assert_not_null(
		button.state_indicator_label,
		"EmergencyVentButton must create a persistent state_indicator_label on load."
	)
	assert_ne(
		button.state_indicator_label,
		prompt,
		"Persistent state badge must remain separate from LabelInteract."
	)
	assert_true(
		button.state_indicator_label.visible,
		"EmergencyVentButton badge must be visible without player focus."
	)
	assert_eq(button.state_indicator_label.text, EmergencyVentButton.STATE_TEXT_READY)
	assert_eq(button.state_indicator_label.text, "[O] READY")
	assert_false(prompt.visible, "Focus prompt LabelInteract should remain hidden when unfocused.")

	button.call(&"_on_focus")
	assert_true(prompt.visible, "Focusing should reveal LabelInteract.")
	assert_eq(
		button.state_indicator_label.text,
		"[O] READY",
		"Focusing must not overwrite the persistent state badge."
	)

	button.call(&"_on_unfocus")
	assert_false(prompt.visible, "Unfocusing should hide LabelInteract.")
	assert_true(
		button.state_indicator_label.visible,
		"Unfocusing must keep the persistent state badge visible."
	)

	button.press_button()
	assert_true(button.has_been_pressed)
	assert_true(button.state_indicator_label.visible)
	assert_eq(button.state_indicator_label.text, EmergencyVentButton.STATE_TEXT_PRESSED)
	assert_eq(button.state_indicator_label.text, "[X] PRESSED")


## Creates a minimal [EnergyCell] with the child nodes required by [PickableLiquidBottle].
func _create_energy_cell(charged: bool = false) -> EnergyCell:
	var cell: EnergyCell = EnergyCell.new()
	cell.is_charged = charged
	var bottle_mesh: MeshInstance3D = MeshInstance3D.new()
	bottle_mesh.name = "BottleMesh"
	cell.add_child(bottle_mesh)
	var notifier: VisibleOnScreenNotifier3D = VisibleOnScreenNotifier3D.new()
	notifier.name = "LiquidVisibilityNotifier"
	cell.add_child(notifier)
	add_child_autofree(cell)
	return cell


## Verifies [EnergyCell] displays [ ] EMPTY and [+] CHARGED across charge and fill updates.
func test_energy_cell_state_badge_transitions() -> void:
	var cell: EnergyCell = _create_energy_cell(false)

	assert_not_null(
		cell.state_indicator_label,
		"EnergyCell must create a persistent state_indicator_label on load."
	)
	assert_true(cell.state_indicator_label.visible)
	assert_eq(cell.state_indicator_label.text, "[ ] EMPTY")

	cell.set_charged(true)
	assert_true(cell.state_indicator_label.visible)
	assert_eq(cell.state_indicator_label.text, "[+] CHARGED")

	cell.set_charged(false)
	assert_true(cell.state_indicator_label.visible)
	assert_eq(cell.state_indicator_label.text, "[ ] EMPTY")

	cell.set_fill_progress(0.5)
	assert_eq(
		cell.state_indicator_label.text,
		"[ ] EMPTY",
		"Partial fill progress should still display [ ] EMPTY."
	)

	cell.set_fill_progress(1.0)
	assert_eq(
		cell.state_indicator_label.text,
		"[+] CHARGED",
		"Full fill_progress via set_fill_progress(1.0) must display [+] CHARGED."
	)

	cell.set_fill_progress(0.0)
	assert_eq(
		cell.state_indicator_label.text,
		"[ ] EMPTY",
		"Zero fill_progress via set_fill_progress(0.0) must display [ ] EMPTY."
	)


## Verifies [EnergyCell] initialized as charged starts with [+] CHARGED badge.
func test_energy_cell_starts_charged_badge() -> void:
	var cell: EnergyCell = _create_energy_cell(true)

	assert_not_null(cell.state_indicator_label)
	assert_true(cell.state_indicator_label.visible)
	assert_eq(cell.state_indicator_label.text, "[+] CHARGED")


## Verifies [WallGenerator] displays [ ] EMPTY, [!] DEPLETED, and [+] ONLINE while unfocused.
func test_wall_generator_state_badge_unfocused_and_photosensitivity() -> void:
	var generator: WallGenerator = WallGenerator.new()
	var focus_label: Label3D = Label3D.new()
	focus_label.name = "StatusLabel"
	generator.add_child(focus_label)
	generator.status_label = focus_label
	add_child_autofree(generator)

	assert_not_null(
		generator.state_indicator_label,
		"WallGenerator must create a persistent state_indicator_label on load."
	)
	assert_ne(
		generator.state_indicator_label,
		focus_label,
		"Persistent state badge must stay separate from focus-only StatusLabel."
	)
	assert_false(focus_label.visible, "StatusLabel must stay hidden while unfocused.")
	assert_true(generator.state_indicator_label.visible, "State badge must be visible unfocused.")
	assert_eq(generator.state_indicator_label.text, "[ ] EMPTY")

	var prev_photo: Variant = RenderingServer.global_shader_parameter_get(
		&"visual_safety_photosensitivity"
	)
	RenderingServer.global_shader_parameter_set(&"visual_safety_photosensitivity", true)

	var depleted_cell: EnergyCell = _create_energy_cell(false)
	generator.current_cell = depleted_cell
	generator.call(&"_on_depleted_cell_presented", depleted_cell)

	assert_false(focus_label.visible, "StatusLabel must remain hidden when unfocused.")
	assert_true(
		generator.state_indicator_label.visible,
		"State badge must remain visible in photosensitivity mode while unfocused."
	)
	assert_eq(generator.state_indicator_label.text, "[!] DEPLETED")

	var charged_cell: EnergyCell = _create_energy_cell(true)
	generator.current_cell = charged_cell
	generator.call(&"_on_charged_cell_seated", charged_cell)

	assert_false(focus_label.visible, "StatusLabel must remain hidden when unfocused.")
	assert_true(generator.state_indicator_label.visible)
	assert_eq(generator.state_indicator_label.text, "[+] ONLINE")

	generator.call(&"_on_focus_gained")
	assert_true(focus_label.visible, "Focusing should reveal StatusLabel.")
	assert_eq(generator.state_indicator_label.text, "[+] ONLINE")

	generator.call(&"_on_focus_lost")
	assert_false(focus_label.visible, "Unfocusing should hide StatusLabel.")
	assert_true(generator.state_indicator_label.visible)

	generator.call(&"_on_cell_picked_up", charged_cell, null)
	assert_true(generator.state_indicator_label.visible)
	assert_eq(generator.state_indicator_label.text, "[ ] EMPTY")

	if prev_photo is bool:
		RenderingServer.global_shader_parameter_set(&"visual_safety_photosensitivity", prev_photo)
	else:
		RenderingServer.global_shader_parameter_set(&"visual_safety_photosensitivity", false)


## Verifies [VentilatorNeonPlaque] shows [+] VENT ON and [X] VENT OFF on fallback materials.
func test_ventilator_neon_plaque_fallback_badge() -> void:
	var plaque: VentilatorNeonPlaque = VentilatorNeonPlaque.new()
	add_child_autofree(plaque)

	assert_not_null(
		plaque.state_indicator_label,
		"VentilatorNeonPlaque must create a persistent state_indicator_label on load."
	)
	assert_true(
		plaque.state_indicator_label.visible,
		"Badge must be visible when fallback materials replace missing disk assets."
	)
	assert_eq(plaque.state_indicator_label.text, "[+] VENT ON")

	plaque.power_off()
	assert_true(plaque.state_indicator_label.visible)
	assert_eq(plaque.state_indicator_label.text, "[X] VENT OFF")

	plaque.power_on()
	assert_true(plaque.state_indicator_label.visible)
	assert_eq(plaque.state_indicator_label.text, "[+] VENT ON")

	var baked_img: Image = Image.create_empty(4, 4, false, Image.FORMAT_RGBA8)
	baked_img.fill(Color.GREEN)
	var baked_tex: ImageTexture = ImageTexture.create_from_image(baked_img)
	var baked_on_mat: StandardMaterial3D = StandardMaterial3D.new()
	baked_on_mat.albedo_texture = baked_tex

	plaque.on_material = baked_on_mat
	plaque.set_ventilator_on(true)
	assert_false(
		plaque.state_indicator_label.visible,
		"Fallback badge should hide when a baked textured material is active."
	)
