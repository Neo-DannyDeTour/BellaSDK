## Split unit tests from test_molotok.gd for PR #352.
class_name TestMolotokOnboarding
extends GutTest


## Helper building a pressed InputEventKey for shortcut routing tests.
func _make_key_event(
	keycode: Key,
	ctrl: bool = false,
	shift: bool = false,
	alt: bool = false,
) -> InputEventKey:
	var ev: InputEventKey = InputEventKey.new()
	ev.pressed = true
	ev.echo = false
	ev.keycode = keycode
	ev.ctrl_pressed = ctrl
	ev.shift_pressed = shift
	ev.alt_pressed = alt
	return ev


## Verifies Molotok plugin gates keyboard shortcuts behind active context and supports Ctrl+Shift+M.
func test_plugin_context_gated_shortcut_routing() -> void:
	var plugin_script: GDScript = ResourceLoader.load("res://addons/molotok/plugin.gd") as GDScript
	assert_not_null(plugin_script, "Molotok plugin.gd should load cleanly.")

	var shortcuts: MolotokShortcuts = MolotokShortcuts.new()
	var brush_tool: MolotokBrushTool = MolotokBrushTool.new()
	var pipe_tool: MolotokPipeTool = MolotokPipeTool.new()
	var placer: MolotokPlacer = MolotokPlacer.new()

	# 1. Idle state (ToolMode.NONE, no brush selected, no placer armed): native 3D keys pass through.
	assert_false(
		bool(plugin_script.call(&"is_context_active", brush_tool, pipe_tool, placer, null)),
		"Idle Molotok context should be inactive."
	)
	var idle_keys: Array[InputEventKey] = [
		_make_key_event(KEY_X),
		_make_key_event(KEY_C),
		_make_key_event(KEY_1),
		_make_key_event(KEY_2),
		_make_key_event(KEY_3),
		_make_key_event(KEY_4),
		_make_key_event(KEY_BRACKETLEFT),
		_make_key_event(KEY_BRACKETRIGHT),
		_make_key_event(KEY_I),
		_make_key_event(KEY_F),
		_make_key_event(KEY_G),
		_make_key_event(KEY_M),
		_make_key_event(KEY_B),
		_make_key_event(KEY_V),
		_make_key_event(KEY_BACKSPACE),
		_make_key_event(KEY_N, false, false, true),
		_make_key_event(KEY_ESCAPE),
	]
	for ev: InputEventKey in idle_keys:
		var action: StringName = StringName(
			plugin_script.call(
				&"resolve_shortcut_action", shortcuts, ev, brush_tool, pipe_tool, placer, null
			)
		)
		assert_eq(
			action,
			&"",
			(
				"Idle Molotok must return empty action (AFTER_GUI_INPUT_PASS) for %s."
				% OS.get_keycode_string(ev.keycode)
			)
		)

	# 2. Enter Molotok mode from idle via conflict-free Ctrl+Shift+M chord.
	var toggle_ev: InputEventKey = _make_key_event(KEY_M, true, true, false)
	assert_eq(
		StringName(
			(
				plugin_script
				. call(
					&"resolve_shortcut_action",
					shortcuts,
					toggle_ev,
					brush_tool,
					pipe_tool,
					placer,
					null,
				)
			)
		),
		&"toggle_molotok_mode",
		"Ctrl+Shift+M should resolve to toggle_molotok_mode even when idle."
	)

	# 3. Active tool state: single-key tool & grid shortcuts resolve and Escape resolves to cancel.
	brush_tool.set_mode(int(MolotokBrushTool.ToolMode.SELECT))
	assert_true(
		bool(plugin_script.call(&"is_context_active", brush_tool, pipe_tool, placer, null)),
		"Active BrushTool should enable Molotok context."
	)
	assert_eq(
		StringName(
			(
				plugin_script
				. call(
					&"resolve_shortcut_action",
					shortcuts,
					_make_key_event(KEY_2),
					brush_tool,
					pipe_tool,
					placer,
					null,
				)
			)
		),
		&"tool_vertex",
		"Active Molotok should resolve '2' to tool_vertex."
	)
	assert_eq(
		StringName(
			(
				plugin_script
				. call(
					&"resolve_shortcut_action",
					shortcuts,
					_make_key_event(KEY_X),
					brush_tool,
					pipe_tool,
					placer,
					null,
				)
			)
		),
		&"tool_clip",
		"Active Molotok should resolve 'X' to tool_clip."
	)
	assert_eq(
		StringName(
			(
				plugin_script
				. call(
					&"resolve_shortcut_action",
					shortcuts,
					_make_key_event(KEY_C),
					brush_tool,
					pipe_tool,
					placer,
					null,
				)
			)
		),
		&"tool_cut",
		"Active Molotok should resolve 'C' to tool_cut."
	)
	assert_eq(
		StringName(
			(
				plugin_script
				. call(
					&"resolve_shortcut_action",
					shortcuts,
					_make_key_event(KEY_BRACKETRIGHT),
					brush_tool,
					pipe_tool,
					placer,
					null,
				)
			)
		),
		&"grid_larger",
		"Active Molotok should resolve ']' to grid_larger."
	)
	assert_eq(
		StringName(
			(
				plugin_script
				. call(
					&"resolve_shortcut_action",
					shortcuts,
					_make_key_event(KEY_ESCAPE),
					brush_tool,
					pipe_tool,
					placer,
					null,
				)
			)
		),
		&"cancel",
		"Pressing Escape while active should resolve to cancel."
	)
	brush_tool.set_mode(int(MolotokBrushTool.ToolMode.NONE))

	# 4. Selected MolotokBrush context: shortcuts work even from ToolMode.NONE.
	var brush: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX, {"width": 2.0, "height": 2.0, "depth": 2.0}
	)
	add_child_autofree(brush)
	assert_true(
		bool(plugin_script.call(&"is_context_active", brush_tool, pipe_tool, placer, brush)),
		"Selecting a MolotokBrush should enable Molotok context."
	)
	assert_eq(
		StringName(
			(
				plugin_script
				. call(
					&"resolve_shortcut_action",
					shortcuts,
					_make_key_event(KEY_4),
					brush_tool,
					pipe_tool,
					placer,
					brush,
				)
			)
		),
		&"tool_face",
		"Selected MolotokBrush should resolve '4' to tool_face."
	)

	# 5. Armed placer context: grid shortcuts work and Escape resolves to cancel.
	var edited_root: Node3D = Node3D.new()
	add_child_autofree(edited_root)
	assert_true(
		placer.arm("res://prefabs/primitives/prim_cube_1m.tscn", edited_root),
		"Placer should arm prim_cube_1m.tscn."
	)
	assert_true(
		bool(plugin_script.call(&"is_context_active", brush_tool, pipe_tool, placer, null)),
		"Armed placer should enable Molotok context."
	)
	assert_eq(
		StringName(
			(
				plugin_script
				. call(
					&"resolve_shortcut_action",
					shortcuts,
					_make_key_event(KEY_BRACKETLEFT),
					brush_tool,
					pipe_tool,
					placer,
					null,
				)
			)
		),
		&"grid_smaller",
		"Armed placer should resolve '[' to grid_smaller."
	)
	assert_eq(
		StringName(
			(
				plugin_script
				. call(
					&"resolve_shortcut_action",
					shortcuts,
					_make_key_event(KEY_ESCAPE),
					brush_tool,
					pipe_tool,
					placer,
					null,
				)
			)
		),
		&"cancel",
		"Escape while placer is armed should resolve to cancel."
	)

	placer.cancel()
	brush_tool.cleanup()
	pipe_tool.cleanup()
	await get_tree().process_frame


## Verifies toggle_molotok_mode defaults, legacy config preservation, and dialog scoping note.
func test_molotok_shortcuts_scoping_dialog_and_legacy_config() -> void:
	var shortcuts: MolotokShortcuts = MolotokShortcuts.new()
	assert_has(
		MolotokShortcuts.ACTION_ORDER,
		&"toggle_molotok_mode",
		"ACTION_ORDER should include toggle_molotok_mode."
	)
	assert_eq(
		shortcuts.format_shortcut(&"toggle_molotok_mode"),
		"Ctrl+Shift+M",
		"toggle_molotok_mode should default to Ctrl+Shift+M."
	)

	# Simulate a legacy user://molotok_shortcuts.cfg without toggle_molotok_mode keys.
	var legacy_path: String = "user://test_molotok_legacy_shortcuts.cfg"
	var cfg: ConfigFile = ConfigFile.new()
	cfg.set_value(MolotokShortcuts.CONFIG_SECTION, "tool_clip_keycode", int(KEY_K))
	cfg.set_value(MolotokShortcuts.CONFIG_SECTION, "tool_clip_ctrl", true)
	cfg.set_value(MolotokShortcuts.CONFIG_SECTION, "tool_clip_shift", false)
	cfg.set_value(MolotokShortcuts.CONFIG_SECTION, "tool_clip_alt", false)
	assert_eq(cfg.save(legacy_path), OK, "Legacy config fixture should save cleanly.")

	var reloaded: MolotokShortcuts = MolotokShortcuts.new()
	assert_eq(reloaded.load_from_config(legacy_path), OK, "Loading legacy config should succeed.")
	assert_eq(
		reloaded.format_shortcut(&"tool_clip"),
		"Ctrl+K",
		"Existing user keybinding for tool_clip must be preserved."
	)
	assert_eq(
		reloaded.format_shortcut(&"toggle_molotok_mode"),
		"Ctrl+Shift+M",
		"Missing toggle_molotok_mode key should fall back to Ctrl+Shift+M."
	)
	DirAccess.remove_absolute(legacy_path)

	var dialog: AcceptDialog = reloaded.build_shortcuts_dialog(Callable())
	add_child_autofree(dialog)
	var scope_lbl: Label = dialog.find_child("ScopeInfoLabel", true, false) as Label
	assert_not_null(scope_lbl, "Shortcuts dialog should include ScopeInfoLabel.")
	if is_instance_valid(scope_lbl):
		assert_true(
			scope_lbl.text.contains("Ctrl+Shift+M"),
			"ScopeInfoLabel should display the active entry chord."
		)
		assert_true(
			scope_lbl.text.contains("MolotokBrush"),
			"ScopeInfoLabel should document active-context scoping."
		)


## Verifies MolotokToolRail collapse toggle, compact-label mode, headers, and ARCH_PRIMITIVE icon.
func test_molotok_tool_rail_collapse_labels_and_arch_icon() -> void:
	var rail: MolotokToolRail = MolotokToolRail.new()
	add_child_autofree(rail)

	assert_false(rail.is_collapsed(), "Tool rail should start expanded.")
	assert_false(rail.are_labels_visible(), "Tool rail compact labels should default to hidden.")
	assert_ne(
		MolotokToolRail.ICON_ARCH_PRIMITIVE,
		MolotokToolRail.ICON_ARC,
		"ARCH_PRIMITIVE must use a dedicated icon distinct from ICON_ARC."
	)

	var arch_btn: Button = (
		rail._buttons_by_mode.get(int(MolotokBrushTool.ToolMode.ARCH_PRIMITIVE)) as Button
	)
	assert_not_null(arch_btn, "ARCH_PRIMITIVE button should exist on the rail.")
	if is_instance_valid(arch_btn):
		assert_eq(
			arch_btn.icon,
			MolotokToolRail.ICON_ARCH_PRIMITIVE,
			"ARCH_PRIMITIVE button should render ICON_ARCH_PRIMITIVE."
		)
		assert_eq(arch_btn.text, "", "Tool button text should be empty when labels are hidden.")

	rail.set_labels_visible(true)
	assert_true(rail.are_labels_visible(), "set_labels_visible(true) should enable labels.")
	assert_eq(
		rail._edit_header_label.text,
		"Edit Tools",
		"Edit section header should expand when labels are visible."
	)
	assert_eq(
		rail._primitives_header_label.text,
		"Primitives",
		"Primitives section header should expand when labels are visible."
	)
	for mode: int in rail._buttons_by_mode.keys():
		var btn: Button = rail._buttons_by_mode[mode]
		assert_false(
			btn.text.is_empty(),
			"Every tool button should display a label when compact-label mode is enabled."
		)

	rail.set_collapsed(true)
	assert_true(rail.is_collapsed(), "set_collapsed(true) should collapse the rail.")
	assert_false(
		rail._tools_container.visible, "Collapsing the rail should hide the tools container."
	)
	rail.set_collapsed(false)
	assert_true(
		rail._tools_container.visible, "Expanding the rail should show the tools container again."
	)
