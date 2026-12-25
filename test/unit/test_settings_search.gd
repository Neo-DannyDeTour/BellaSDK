## Unit tests verifying keyboard and gamepad focus navigation in SettingsSearch.
class_name TestSettingsSearch
extends GutTest


## Cleans focus manager state before each test.
func before_each() -> void:
	if is_instance_valid(UIFocusManager):
		UIFocusManager.clear_history()
		UIFocusManager.set_input_modality(UIFocusManager.InputModality.MOUSE)


## Cleans focus manager state after each test and flushes queued row frees.
func after_each() -> void:
	if is_instance_valid(UIFocusManager):
		UIFocusManager.clear_history()
	await get_tree().process_frame


## Builds a lightweight SettingsSearch hierarchy with unique-named children.
func _create_settings_search(parent: Node = null) -> SettingsSearch:
	var search: SettingsSearch = SettingsSearch.new()

	var edit: LineEdit = LineEdit.new()
	edit.name = "SettingsSearchEdit"
	edit.unique_name_in_owner = true
	search.add_child(edit)
	edit.owner = search

	var anchor: Control = Control.new()
	anchor.name = "SearchDropdownAnchor"
	search.add_child(anchor)
	anchor.owner = search

	var panel: Panel = Panel.new()
	panel.name = "SearchResultsPanel"
	panel.unique_name_in_owner = true
	anchor.add_child(panel)
	panel.owner = search

	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.name = "ScrollContainer"
	scroll.follow_focus = true
	panel.add_child(scroll)
	scroll.owner = search

	var list: VBoxContainer = VBoxContainer.new()
	list.name = "SearchResultsList"
	list.unique_name_in_owner = true
	scroll.add_child(list)
	list.owner = search

	if is_instance_valid(parent):
		parent.add_child(search)
	else:
		add_child_autofree(search)
	return search


## Builds a mock options panel containing multiple searchable settings rows.
func _create_mock_options_panel() -> Dictionary:
	var panel: VBoxContainer = VBoxContainer.new()
	panel.name = "AudioPanel"
	add_child_autofree(panel)

	var row_slider: HBoxContainer = HBoxContainer.new()
	var slider_lbl: Label = Label.new()
	slider_lbl.text = "Audio Master Volume"
	var slider_readout: Label = Label.new()
	slider_readout.text = "80%"
	var slider: HSlider = HSlider.new()
	slider.min_value = 0.0
	slider.max_value = 100.0
	slider.value = 80.0
	row_slider.add_child(slider_lbl)
	row_slider.add_child(slider)
	row_slider.add_child(slider_readout)
	panel.add_child(row_slider)

	var row_toggle: HBoxContainer = HBoxContainer.new()
	var toggle_lbl: Label = Label.new()
	toggle_lbl.text = "Audio Mute On Focus Loss"
	var toggle: CheckButton = CheckButton.new()
	row_toggle.add_child(toggle_lbl)
	row_toggle.add_child(toggle)
	panel.add_child(row_toggle)

	var row_option: HBoxContainer = HBoxContainer.new()
	var option_lbl: Label = Label.new()
	option_lbl.text = "Audio Output Mode"
	var option_btn: OptionButton = OptionButton.new()
	option_btn.add_item("Stereo")
	option_btn.add_item("Mono")
	row_option.add_child(option_lbl)
	row_option.add_child(option_btn)
	panel.add_child(row_option)

	var tab_btn: Button = Button.new()
	tab_btn.text = "Audio"
	add_child_autofree(tab_btn)

	return {
		"panel": panel,
		"tab_btn": tab_btn,
		"slider": slider,
		"toggle": toggle,
		"option_btn": option_btn,
	}


## Verifies ui_down from search_bar moves focus to the first visible result row's link button.
func test_ui_down_moves_focus_from_search_bar_to_first_result() -> void:
	var search: SettingsSearch = _create_settings_search()
	var mock: Dictionary = _create_mock_options_panel()
	var panels: Array[Control] = [mock["panel"] as Control]
	var tabs: Array[Button] = [mock["tab_btn"] as Button]
	search.build_index(panels, tabs)

	search.search_bar.grab_focus()
	search.search_bar.text = "Audio"
	search.search_bar.text_changed.emit("Audio")
	assert_true(search.search_results_panel.visible, "Results panel should be visible for matches.")

	var first_row: HBoxContainer = search.search_results_list.get_child(0) as HBoxContainer
	var first_link_btn: Button = first_row.get_child(0) as Button

	var down_ev: InputEventAction = InputEventAction.new()
	down_ev.action = &"ui_down"
	down_ev.pressed = true
	search.search_bar.gui_input.emit(down_ev)

	assert_eq(
		get_viewport().gui_get_focus_owner(),
		first_link_btn,
		"Pressing ui_down in search_bar must focus the first result row's link button."
	)


## Verifies text_submitted from search_bar moves focus to the first visible result row.
func test_text_submitted_moves_focus_from_search_bar_to_first_result() -> void:
	var search: SettingsSearch = _create_settings_search()
	var mock: Dictionary = _create_mock_options_panel()
	var panels: Array[Control] = [mock["panel"] as Control]
	var tabs: Array[Button] = [mock["tab_btn"] as Button]
	search.build_index(panels, tabs)

	search.search_bar.grab_focus()
	search.search_bar.text = "Audio"
	search.search_bar.text_changed.emit("Audio")

	var first_row: HBoxContainer = search.search_results_list.get_child(0) as HBoxContainer
	var first_link_btn: Button = first_row.get_child(0) as Button

	search.search_bar.text_submitted.emit("Audio")

	assert_eq(
		get_viewport().gui_get_focus_owner(),
		first_link_btn,
		"Submitting search_bar must focus the first result row's link button."
	)


## Verifies vertical focus_neighbor_top and focus_neighbor_bottom chain across all result rows.
func test_focus_neighbors_chain_between_search_bar_and_result_rows() -> void:
	var search: SettingsSearch = _create_settings_search()
	var mock: Dictionary = _create_mock_options_panel()
	var panels: Array[Control] = [mock["panel"] as Control]
	var tabs: Array[Button] = [mock["tab_btn"] as Button]
	search.build_index(panels, tabs)

	search.search_bar.text = "Audio"
	search.search_bar.text_changed.emit("Audio")

	assert_eq(search.search_results_list.get_child_count(), 3, "Expected 3 matching Audio rows.")

	var row_0: HBoxContainer = search.search_results_list.get_child(0) as HBoxContainer
	var row_1: HBoxContainer = search.search_results_list.get_child(1) as HBoxContainer
	var row_2: HBoxContainer = search.search_results_list.get_child(2) as HBoxContainer

	var row_0_link: Button = row_0.get_child(0) as Button
	var row_0_slider: HSlider = row_0.get_child(2) as HSlider
	var row_1_link: Button = row_1.get_child(0) as Button
	var row_1_toggle: CheckButton = row_1.get_child(1) as CheckButton
	var row_2_link: Button = row_2.get_child(0) as Button
	var row_2_option: OptionButton = row_2.get_child(1) as OptionButton

	assert_eq(
		search.search_bar.get_node_or_null(search.search_bar.focus_neighbor_bottom),
		row_0_link,
		"search_bar.focus_neighbor_bottom must target row 0 link_btn."
	)
	assert_eq(
		row_0_link.get_node_or_null(row_0_link.focus_neighbor_top),
		search.search_bar,
		"Row 0 link_btn focus_neighbor_top must target search_bar."
	)
	assert_eq(
		row_0_slider.get_node_or_null(row_0_slider.focus_neighbor_top),
		search.search_bar,
		"Row 0 mirrored slider focus_neighbor_top must target search_bar."
	)
	assert_eq(
		row_0_link.get_node_or_null(row_0_link.focus_neighbor_bottom),
		row_1_link,
		"Row 0 link_btn focus_neighbor_bottom must target row 1 link_btn."
	)
	assert_eq(
		row_0_slider.get_node_or_null(row_0_slider.focus_neighbor_bottom),
		row_1_toggle,
		"Row 0 mirrored slider focus_neighbor_bottom must target row 1 mirrored toggle."
	)
	assert_eq(
		row_1_link.get_node_or_null(row_1_link.focus_neighbor_top),
		row_0_link,
		"Row 1 link_btn focus_neighbor_top must target row 0 link_btn."
	)
	assert_eq(
		row_1_toggle.get_node_or_null(row_1_toggle.focus_neighbor_top),
		row_0_slider,
		"Row 1 mirrored toggle focus_neighbor_top must target row 0 mirrored slider."
	)
	assert_eq(
		row_1_link.get_node_or_null(row_1_link.focus_neighbor_bottom),
		row_2_link,
		"Row 1 link_btn focus_neighbor_bottom must target row 2 link_btn."
	)
	assert_eq(
		row_2_link.get_node_or_null(row_2_link.focus_neighbor_top),
		row_1_link,
		"Row 2 link_btn focus_neighbor_top must target row 1 link_btn."
	)
	assert_eq(
		row_2_option.get_node_or_null(row_2_option.focus_neighbor_top),
		row_1_toggle,
		"Row 2 mirrored option focus_neighbor_top must target row 1 mirrored toggle."
	)
	assert_eq(
		search.search_bar.find_valid_focus_neighbor(SIDE_BOTTOM),
		row_0_link,
		"Engine focus traversal down from search_bar must resolve to row 0 link_btn."
	)
	assert_eq(
		row_0_link.find_valid_focus_neighbor(SIDE_TOP),
		search.search_bar,
		"Engine focus traversal up from row 0 link_btn must resolve to search_bar."
	)
	assert_eq(
		row_0_link.find_valid_focus_neighbor(SIDE_BOTTOM),
		row_1_link,
		"Engine focus traversal down from row 0 link_btn must resolve to row 1 link_btn."
	)


## Verifies returning focus to search_bar does not rebuild rows when results are already visible.
func test_returning_focus_to_search_bar_preserves_existing_rows() -> void:
	var search: SettingsSearch = _create_settings_search()
	var mock: Dictionary = _create_mock_options_panel()
	var panels: Array[Control] = [mock["panel"] as Control]
	var tabs: Array[Button] = [mock["tab_btn"] as Button]
	search.build_index(panels, tabs)

	search.search_bar.text = "Audio"
	search.search_bar.text_changed.emit("Audio")

	var original_row_0: Control = search.search_results_list.get_child(0) as Control
	var first_link_btn: Button = original_row_0.get_child(0) as Button
	first_link_btn.grab_focus()
	assert_eq(get_viewport().gui_get_focus_owner(), first_link_btn)

	search.search_bar.grab_focus()

	assert_true(search.search_results_panel.visible, "Results panel should remain visible.")
	assert_true(is_instance_valid(original_row_0), "Existing row instance should not be freed.")
	assert_eq(
		search.search_results_list.get_child(0),
		original_row_0,
		"Returning focus to search_bar must not rebuild visible result rows."
	)


## Verifies hide_search_results restores focus to search_bar and clears focus_neighbor_bottom.
func test_hide_search_results_restores_focus_to_search_bar() -> void:
	var search: SettingsSearch = _create_settings_search()
	var mock: Dictionary = _create_mock_options_panel()
	var panels: Array[Control] = [mock["panel"] as Control]
	var tabs: Array[Button] = [mock["tab_btn"] as Button]
	search.build_index(panels, tabs)

	search.search_bar.text = "Audio"
	search.search_bar.text_changed.emit("Audio")
	var first_row: HBoxContainer = search.search_results_list.get_child(0) as HBoxContainer
	var first_link_btn: Button = first_row.get_child(0) as Button
	first_link_btn.grab_focus()
	assert_eq(get_viewport().gui_get_focus_owner(), first_link_btn)

	search.hide_search_results()

	assert_false(search.search_results_panel.visible, "Results panel should hide on dismiss.")
	assert_eq(
		search.search_bar.focus_neighbor_bottom,
		NodePath(""),
		"search_bar.focus_neighbor_bottom must be cleared when results hide."
	)
	assert_eq(
		get_viewport().gui_get_focus_owner(),
		search.search_bar,
		"Dismissing results while focused inside panel must restore focus to search_bar."
	)


## Verifies activating a result row moves focus to the target option without deferred overwrite.
func test_activating_result_row_keeps_target_focus() -> void:
	var search: SettingsSearch = _create_settings_search()
	var mock: Dictionary = _create_mock_options_panel()
	var panels: Array[Control] = [mock["panel"] as Control]
	var tabs: Array[Button] = [mock["tab_btn"] as Button]
	search.build_index(panels, tabs)

	var navigated_target: Array[Control] = []
	search.setting_navigated.connect(
		func(_tab_idx: int, target: Control) -> void:
			navigated_target.append(target)
			if is_instance_valid(target):
				target.grab_focus()
	)

	search.search_bar.text = "Master Volume"
	search.search_bar.text_changed.emit("Master Volume")
	var first_row: HBoxContainer = search.search_results_list.get_child(0) as HBoxContainer
	var first_link_btn: Button = first_row.get_child(0) as Button
	first_link_btn.grab_focus()
	first_link_btn.pressed.emit()

	await get_tree().process_frame

	assert_eq(navigated_target.size(), 1, "setting_navigated should emit once.")
	assert_eq(
		get_viewport().gui_get_focus_owner(),
		mock["slider"],
		"Target option must retain focus after activating a search result row."
	)


## Verifies hide_search_results does not grab focus when search_bar is hidden in the tree.
func test_hide_search_results_skips_focus_restore_when_search_bar_hidden() -> void:
	var options_container: VBoxContainer = VBoxContainer.new()
	add_child_autofree(options_container)
	var search: SettingsSearch = _create_settings_search(options_container)

	var main_btn: Button = Button.new()
	main_btn.text = "Main Button"
	add_child_autofree(main_btn)

	var mock: Dictionary = _create_mock_options_panel()
	var panels: Array[Control] = [mock["panel"] as Control]
	var tabs: Array[Button] = [mock["tab_btn"] as Button]
	search.build_index(panels, tabs)

	search.search_bar.text = "Audio"
	search.search_bar.text_changed.emit("Audio")
	var first_row: HBoxContainer = search.search_results_list.get_child(0) as HBoxContainer
	var first_link_btn: Button = first_row.get_child(0) as Button
	first_link_btn.grab_focus()

	options_container.visible = false
	search.hide_search_results()
	main_btn.grab_focus()

	assert_eq(
		search.search_bar.focus_neighbor_bottom,
		NodePath(""),
		"search_bar.focus_neighbor_bottom must be cleared when hidden."
	)
	assert_eq(
		get_viewport().gui_get_focus_owner(),
		main_btn,
		"Hidden search_bar must not steal focus from the main menu."
	)


## Verifies UIFocusManager continues protecting LineEdit text input while search_bar is focused.
func test_ui_focus_manager_preserves_search_bar_text_input_protection() -> void:
	var search: SettingsSearch = _create_settings_search()
	search.search_bar.grab_focus()
	assert_eq(get_viewport().gui_get_focus_owner(), search.search_bar)

	var joy_ev: InputEventJoypadButton = InputEventJoypadButton.new()
	joy_ev.button_index = JOY_BUTTON_DPAD_DOWN
	joy_ev.pressed = true
	UIFocusManager._input(joy_ev)

	assert_false(
		UIFocusManager.is_using_keyboard_or_gamepad(),
		"UIFocusManager must keep text-input protection active while search_bar owns focus."
	)
	assert_eq(
		get_viewport().gui_get_focus_owner(),
		search.search_bar,
		"UIFocusManager._input must not steal focus from search_bar."
	)


## Builds a lightweight OptionsRouter with unique-named category panels and nested TabContainers.
func _create_mock_options_router() -> Dictionary:
	var router: OptionsRouter = OptionsRouter.new()

	var video_panel: Panel = Panel.new()
	video_panel.name = "VideoOptionsPanel"
	video_panel.unique_name_in_owner = true
	router.add_child(video_panel)
	video_panel.owner = router

	var video_tabs: TabContainer = TabContainer.new()
	video_tabs.name = "SettingsTabs"
	video_panel.add_child(video_tabs)

	var video_tab_0: VBoxContainer = VBoxContainer.new()
	video_tab_0.name = "DisplaySection"
	var display_row: HBoxContainer = HBoxContainer.new()
	var display_lbl: Label = Label.new()
	display_lbl.text = "Display Mode"
	var display_btn: Button = Button.new()
	display_btn.text = "Fullscreen"
	display_row.add_child(display_lbl)
	display_row.add_child(display_btn)
	video_tab_0.add_child(display_row)

	var video_tab_1: VBoxContainer = VBoxContainer.new()
	video_tab_1.name = "EffectsSection"
	var bloom_row: HBoxContainer = HBoxContainer.new()
	var bloom_lbl: Label = Label.new()
	bloom_lbl.text = "Bloom Intensity"
	var bloom_slider: HSlider = HSlider.new()
	bloom_slider.min_value = 0.0
	bloom_slider.max_value = 100.0
	bloom_slider.value = 50.0
	bloom_row.add_child(bloom_lbl)
	bloom_row.add_child(bloom_slider)
	video_tab_1.add_child(bloom_row)

	video_tabs.add_child(video_tab_0)
	video_tabs.add_child(video_tab_1)
	video_tabs.current_tab = 0

	var audio_panel: Panel = Panel.new()
	audio_panel.name = "AudioPanel"
	audio_panel.unique_name_in_owner = true
	audio_panel.visible = false
	router.add_child(audio_panel)
	audio_panel.owner = router

	var gameplay_panel: Panel = Panel.new()
	gameplay_panel.name = "GameplayPanel"
	gameplay_panel.unique_name_in_owner = true
	gameplay_panel.visible = false
	router.add_child(gameplay_panel)
	gameplay_panel.owner = router

	var controls_panel: Panel = Panel.new()
	controls_panel.name = "ControlsPanel"
	controls_panel.unique_name_in_owner = true
	controls_panel.visible = false
	router.add_child(controls_panel)
	controls_panel.owner = router

	var access_panel: Panel = Panel.new()
	access_panel.name = "AccessibilityPanel"
	access_panel.unique_name_in_owner = true
	access_panel.visible = false
	router.add_child(access_panel)
	access_panel.owner = router

	var access_tabs: TabContainer = TabContainer.new()
	access_tabs.name = "SettingsTabs"
	access_panel.add_child(access_tabs)

	var access_tab_0: VBoxContainer = VBoxContainer.new()
	access_tab_0.name = "Vision & Contrast"
	var vision_btn: CheckButton = CheckButton.new()
	access_tab_0.add_child(vision_btn)

	var access_tab_1: VBoxContainer = VBoxContainer.new()
	access_tab_1.name = "Audio & Subs"
	var mono_row: HBoxContainer = HBoxContainer.new()
	var mono_lbl: Label = Label.new()
	mono_lbl.text = "Mono Audio Mix"
	var mono_toggle: CheckButton = CheckButton.new()
	mono_row.add_child(mono_lbl)
	mono_row.add_child(mono_toggle)
	access_tab_1.add_child(mono_row)

	access_tabs.add_child(access_tab_0)
	access_tabs.add_child(access_tab_1)
	access_tabs.current_tab = 0

	for btn_name: String in [
		"VideoButton",
		"AudioButton",
		"GameplayButton",
		"ControlsButton",
		"AccessibilityButton",
		"MasterBackButton",
		"ResetDefaultsButton",
	]:
		var btn: Button = Button.new()
		btn.name = btn_name
		btn.text = btn_name.replace("Button", "")
		btn.unique_name_in_owner = true
		router.add_child(btn)
		btn.owner = router

	add_child_autofree(router)
	return {
		"router": router,
		"video_panel": video_panel,
		"video_tabs": video_tabs,
		"bloom_slider": bloom_slider,
		"access_panel": access_panel,
		"access_tabs": access_tabs,
		"mono_toggle": mono_toggle,
	}


## Verifies activating a search result in an inactive sub-tab switches both category and sub-tab.
func test_activating_search_result_in_inactive_sub_tab_switches_tabs_and_focuses_target() -> void:
	var search: SettingsSearch = _create_settings_search()
	var ctx: Dictionary = _create_mock_options_router()
	var router: OptionsRouter = ctx["router"] as OptionsRouter
	var access_panel: Panel = ctx["access_panel"] as Panel
	var access_tabs: TabContainer = ctx["access_tabs"] as TabContainer
	var mono_toggle: CheckButton = ctx["mono_toggle"] as CheckButton

	search.build_index(router.get_all_panels(), router.get_all_tab_buttons())
	search.setting_navigated.connect(
		func(tab_idx: int, target: Control) -> void: router.focus_setting_target(tab_idx, target)
	)

	assert_false(access_panel.visible, "Accessibility panel should start hidden.")
	assert_eq(access_tabs.current_tab, 0, "Accessibility sub-tabs should start on tab 0.")

	search.search_bar.text = "Mono Audio Mix"
	search.search_bar.text_changed.emit("Mono Audio Mix")
	assert_eq(search.search_results_list.get_child_count(), 1, "Expected 1 matching search row.")

	var row: HBoxContainer = search.search_results_list.get_child(0) as HBoxContainer
	var link_btn: Button = row.get_child(0) as Button
	link_btn.grab_focus()
	link_btn.pressed.emit()

	await get_tree().process_frame

	assert_true(access_panel.visible, "Top-level Accessibility panel must become visible.")
	assert_eq(access_tabs.current_tab, 1, "Nested SettingsTabs must switch to the target sub-tab.")
	assert_true(mono_toggle.is_visible_in_tree(), "Target control must be visible in tree.")
	assert_eq(
		get_viewport().gui_get_focus_owner(),
		mono_toggle,
		"Activating a hidden sub-tab search result must focus the target control."
	)


## Verifies OptionsRouter binds nested TabContainers during _ready() for sub-tab focus recovery.
func test_options_router_binds_nested_tab_containers_on_ready() -> void:
	var ctx: Dictionary = _create_mock_options_router()
	var video_tabs: TabContainer = ctx["video_tabs"] as TabContainer
	var bloom_slider: HSlider = ctx["bloom_slider"] as HSlider

	assert_gt(
		video_tabs.tab_changed.get_connections().size(),
		0,
		"OptionsRouter._ready must bind nested TabContainer tab_changed signals."
	)

	video_tabs.current_tab = 1
	assert_eq(
		get_viewport().gui_get_focus_owner(),
		bloom_slider,
		"Switching a bound nested sub-tab with no focus must focus the new page's first valid control."
	)
