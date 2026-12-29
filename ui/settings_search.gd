## Search coordinator scanning panels, generating mirrors, and routing callbacks.
class_name SettingsSearch
extends HBoxContainer

## Emitted when selecting a search entry. Passes tab index and [Control].
signal setting_navigated(tab_index: int, target: Control)

## Emitted when the player presses Down or Cancel inside an idle search bar with no dropdown open.
signal search_escape_requested

## Maximum column step inspected when pairing labels to interactive inputs.
const MAX_SEARCH_INSPECT_STEP: int = 6

## Default fallback width assigned to the popup results panel.
const DEFAULT_RESULTS_WIDTH: float = 620.0

## Vertical separation offset between search bar and dropdown results.
const DROPDOWN_OFFSET_Y: float = 6.0

## Padding offset used when clamping dropdown bounds inside the viewport.
const DROPDOWN_VIEWPORT_PADDING: float = 16.0

## Target [LineEdit] field where player queries are entered.
@onready var search_bar: LineEdit = %SettingsSearchEdit

## Detached popup window holding dynamically generated query matches.
@onready var search_results_panel: Control = %SearchResultsPanel

## Scroll container hosting search result rows.
@onready var search_scroll: ScrollContainer = %SearchResultsPanel/ScrollContainer

## Vertical stack where matching rows are populated.
@onready var search_results_list: VBoxContainer = %SearchResultsList

## Shared inline empty-state banner shown inside the dropdown when a query has no matches.
var search_empty_banner: MenuStatusBanner = null

## Cached list of indexed settings metadata entries.
var _search_index: Array[Dictionary] = []

## Cached references to option panels for rebuilding the search catalog on locale change.
var _cached_option_panels: Array[Control] = []

## Cached references to tab buttons for rebuilding the search catalog on locale change.
var _cached_tab_buttons: Array[Button] = []


## Rebuilds the localized search catalog and refreshes active results on locale change.
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED:
		if is_instance_valid(search_bar):
			search_bar.placeholder_text = tr("Search settings...")
		if not _cached_option_panels.is_empty():
			build_index(_cached_option_panels, _cached_tab_buttons)
			if is_instance_valid(search_bar) and not search_bar.text.strip_edges().is_empty():
				_on_search_text_changed(search_bar.text)


## Lifecycle method configuring dropdown positioning and input bindings.
func _ready() -> void:
	print("UI: SettingsSearch component initialized.")
	_configure_search_nodes()


## Cleans up active search rows when this component exits the scene tree.
func _exit_tree() -> void:
	print("UI: SettingsSearch exiting tree. Clearing result rows.")
	_clear_result_rows()


## Evaluates clicks outside dropdown boundaries to collapse popup window.
func _input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton and event.is_pressed()):
		return

	var mouse_event: InputEventMouseButton = event if event is InputEventMouseButton else null
	var mouse_pos: Vector2 = mouse_event.global_position

	if is_instance_valid(search_bar):
		if search_bar.get_global_rect().has_point(mouse_pos):
			if not search_bar.text.strip_edges().is_empty():
				_on_search_text_changed(search_bar.text)
			return

	if is_instance_valid(search_results_panel) and search_results_panel.visible:
		if not search_results_panel.get_global_rect().has_point(mouse_pos):
			print("UI: Mouse clicked outside search results panel. Dismissing.")
			hide_search_results()


## Configures anchors, flags, and event bindings for search UI widgets.
func _configure_search_nodes() -> void:
	if not is_instance_valid(search_bar):
		return

	print("UI: Configuring search bar listeners and panel anchors.")
	search_bar.placeholder_text = tr("Search settings...")
	search_bar.text_changed.connect(_on_search_text_changed)
	search_bar.focus_entered.connect(_on_search_bar_focused)
	search_bar.gui_input.connect(_on_search_bar_gui_input)
	search_bar.text_submitted.connect(_on_search_bar_text_submitted)

	if is_instance_valid(search_results_panel):
		search_results_panel.top_level = true
		search_results_panel.visible = false
		search_results_panel.z_index = 100
		search_results_panel.custom_minimum_size.x = DEFAULT_RESULTS_WIDTH

	if is_instance_valid(search_scroll):
		search_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		search_scroll.horizontal_scroll_mode = (ScrollContainer.SCROLL_MODE_DISABLED)

	_ensure_empty_banner()


## Resolves or creates the shared empty-state banner inside [member search_results_panel].
func _ensure_empty_banner() -> void:
	if is_instance_valid(search_empty_banner):
		return
	var existing: Node = get_node_or_null("%SearchEmptyBanner")
	if not is_instance_valid(existing) and is_instance_valid(search_results_panel):
		existing = search_results_panel.get_node_or_null("SearchEmptyBanner")
	if existing is MenuStatusBanner:
		search_empty_banner = existing as MenuStatusBanner
		return
	if is_instance_valid(search_results_panel):
		var banner: MenuStatusBanner = MenuStatusBanner.new()
		banner.name = "SearchEmptyBanner"
		banner.set_anchors_preset(Control.PRESET_TOP_WIDE)
		banner.offset_left = 12.0
		banner.offset_top = 12.0
		banner.offset_right = -12.0
		banner.visible = false
		search_results_panel.add_child(banner)
		search_empty_banner = banner


## Closes floating search popup and clears any pending query text.
func hide_search_results() -> void:
	print("UI: Dismissing settings search dropdown.")
	var should_restore_focus: bool = _is_focus_inside_results_panel()
	_clear_search_bar_focus_neighbor()
	_clear_result_rows()
	if is_instance_valid(search_empty_banner):
		search_empty_banner.clear_status()
	if is_instance_valid(search_scroll):
		search_scroll.visible = true
	if is_instance_valid(search_results_panel):
		search_results_panel.visible = false
	if is_instance_valid(search_bar):
		search_bar.text = ""
		if should_restore_focus and search_bar.is_visible_in_tree():
			search_bar.grab_focus()


## Parses registered panel trees to populate the cached search catalog.
func build_index(option_panels: Array[Control], tab_buttons: Array[Button]) -> void:
	print("UI: SettingsSearch -> Rebuilding index catalog.")
	_cached_option_panels = option_panels.duplicate()
	_cached_tab_buttons = tab_buttons.duplicate()
	_search_index.clear()

	for tab_idx: int in range(option_panels.size()):
		var panel: Control = option_panels[tab_idx]
		if not is_instance_valid(panel):
			continue

		var raw_tab_name: String = ""
		if tab_idx < tab_buttons.size() and is_instance_valid(tab_buttons[tab_idx]):
			raw_tab_name = tab_buttons[tab_idx].text.strip_edges()
		if raw_tab_name.is_empty():
			raw_tab_name = panel.name.replace("Panel", "").replace("Options", "")
		var tab_name: String = tr(raw_tab_name)

		_scan_node_recursively(panel, tab_idx, tab_name)

	print("UI: SettingsSearch -> Indexed ", _search_index.size(), " entries.")


## Recursively scans containers to pair interactive controls with labels.
func _scan_node_recursively(root_node: Node, tab_idx: int, tab_name: String) -> void:
	if not is_instance_valid(root_node):
		return

	if root_node is Label:
		var label: Label = root_node if root_node is Label else null
		if not label.visible:
			return
		var label_text: String = label.text.strip_edges()
		var is_header: bool = (
			label.name == "HeaderLabel"
			or label.name.begins_with("SectionHeader")
			or label.theme_type_variation == "HeaderMedium"
		)
		if not label_text.is_empty() and not is_header:
			var parent: Node = label.get_parent()
			if parent:
				_inspect_row_siblings(parent, label, tab_idx, tab_name)

	for child: Node in root_node.get_children():
		if child != search_results_panel and child.name != "HeaderLabel":
			_scan_node_recursively(child, tab_idx, tab_name)


## Identifies control inputs grouped together beside a [Label].
func _inspect_row_siblings(parent: Node, label_node: Label, tab_idx: int, tab_name: String) -> void:
	var label_idx: int = label_node.get_index(true)
	if label_idx < 0:
		return

	var child_count: int = parent.get_child_count(true)
	var max_step: int = MAX_SEARCH_INSPECT_STEP
	if parent is GridContainer:
		var grid: GridContainer = parent if parent is GridContainer else null
		max_step = maxi(grid.columns, 4)

	var found_slider: HSlider = null
	var found_readout_lbl: Label = null
	var found_line_edit: LineEdit = null
	var found_primary_btn: Button = null
	var found_secondary_btn: Button = null
	var found_clear_btn: Button = null
	var generic_interactive: Control = null

	for step: int in range(1, max_step + 1):
		var target_idx: int = label_idx + step
		if target_idx >= child_count:
			break
		var sibling: Node = parent.get_child(target_idx, true)
		if not is_instance_valid(sibling):
			continue
		if sibling is CanvasItem and not (sibling as CanvasItem).visible:
			continue

		if sibling is HSeparator or sibling is VSeparator:
			continue

		if sibling is Button and (sibling as Button).has_meta("action"):
			var action_btn: Button = sibling if sibling is Button else null
			var slot: int = action_btn.get_meta("slot", 0)
			if slot == 0:
				found_primary_btn = action_btn
			elif slot == 1:
				found_secondary_btn = action_btn
			continue

		if found_primary_btn != null and sibling is Button:
			if (sibling as Button).text == "✕":
				found_clear_btn = sibling as Button
				continue

		if sibling is LineEdit:
			found_line_edit = sibling as LineEdit
			continue

		if sibling is HSlider:
			found_slider = sibling as HSlider
			continue

		if sibling is Label:
			var test_lbl: Label = sibling if sibling is Label else null
			var txt: String = test_lbl.text.strip_edges()
			var is_numeric: bool = (
				txt.is_valid_float()
				or txt.is_valid_int()
				or txt.ends_with("%")
				or txt.ends_with("px")
				or txt.length() <= 8
			)
			if is_numeric:
				found_readout_lbl = test_lbl
				continue
			else:
				break

		if _is_interactive(sibling) and generic_interactive == null:
			generic_interactive = sibling as Control

	var raw_label_key: String = str(label_node.get_meta("translation_key", label_node.text))
	var localized_title: String = tr(raw_label_key.strip_edges()).replace(":", "")
	_register_inspected_row(
		localized_title,
		tab_idx,
		tab_name,
		found_primary_btn,
		found_secondary_btn,
		found_clear_btn,
		found_slider,
		found_readout_lbl,
		found_line_edit,
		generic_interactive
	)


## Stores an inspected control item dictionary into the catalog.
func _register_inspected_row(
	title: String,
	tab_idx: int,
	tab_name: String,
	p_btn: Button,
	s_btn: Button,
	c_btn: Button,
	slider: HSlider,
	readout: Label,
	line_edit: LineEdit,
	generic: Control
) -> void:
	if title.is_empty():
		return

	if p_btn != null:
		var action_val: Variant = p_btn.get_meta("action", "")
		var action_str: String = str(action_val)
		_append_search_entry(
			{
				"title": title,
				"tab_index": tab_idx,
				"tab_name": tab_name,
				"type": "action",
				"target": p_btn,
				"action": action_str,
				"primary_btn": p_btn,
				"secondary_btn": s_btn,
				"clear_btn": c_btn,
			}
		)
	elif slider != null:
		var target_node: Control = slider
		if line_edit != null:
			target_node = line_edit

		_append_search_entry(
			{
				"title": title,
				"tab_index": tab_idx,
				"tab_name": tab_name,
				"type": "slider",
				"target": target_node,
				"slider": slider,
				"readout_lbl": readout,
				"line_edit": line_edit,
			}
		)
	elif line_edit != null:
		_append_search_entry(
			{
				"title": title,
				"tab_index": tab_idx,
				"tab_name": tab_name,
				"type": "line_edit",
				"target": line_edit,
				"line_edit": line_edit,
			}
		)
	elif generic != null:
		_append_search_entry(
			{
				"title": title,
				"tab_index": tab_idx,
				"tab_name": tab_name,
				"type": "generic",
				"target": generic,
			}
		)


## Adds an item dictionary to [member _search_index] avoiding duplicates.
func _append_search_entry(data: Dictionary) -> void:
	var clean_title: String = data["title"]
	for item: Dictionary in _search_index:
		if item["title"] == clean_title and item["tab_index"] == data["tab_index"]:
			return
	_search_index.append(data)


## Checks whether a given [Node] accepts interactive user manipulation.
func _is_interactive(node: Node) -> bool:
	return (
		node is OptionButton
		or node is CheckButton
		or node is CheckBox
		or node is HSlider
		or node is LineEdit
		or (
			node is Button
			and not (node is CheckButton or node is CheckBox or node is OptionButton)
			and node.name != "MasterBackButton"
		)
	)


## Updates dropdown list items based on active text input query.
func _on_search_text_changed(query: String) -> void:
	var clean_query: String = query.strip_edges().to_lower()
	print("UI: Processing search query -> '", clean_query, "'")

	_clear_result_rows()

	if clean_query.is_empty():
		_clear_search_bar_focus_neighbor()
		if is_instance_valid(search_empty_banner):
			search_empty_banner.clear_status()
		if is_instance_valid(search_scroll):
			search_scroll.visible = true
		if is_instance_valid(search_results_panel):
			search_results_panel.visible = false
		return

	if not is_instance_valid(search_results_list):
		return

	var matched_count: int = 0
	for item: Dictionary in _search_index:
		var title_str: String = item["title"]
		var category_str: String = item["tab_name"]

		var matches_title: bool = clean_query in title_str.to_lower()
		var matches_cat: bool = clean_query in category_str.to_lower()
		if matches_title or matches_cat:
			matched_count += 1
			var row: HBoxContainer = _create_result_row(item)
			search_results_list.add_child(row)

	_align_dropdown_panel()
	_ensure_empty_banner()
	if is_instance_valid(search_results_panel):
		search_results_panel.visible = true
	if matched_count > 0:
		if is_instance_valid(search_empty_banner):
			search_empty_banner.clear_status()
		if is_instance_valid(search_scroll):
			search_scroll.visible = true
		_link_result_focus_neighbors()
	else:
		if is_instance_valid(search_scroll):
			search_scroll.visible = false
		if is_instance_valid(search_empty_banner):
			search_empty_banner.show_empty("No matching settings found.")
		_clear_search_bar_focus_neighbor()


## Refreshes dropdown results when the player focuses the [LineEdit].
func _on_search_bar_focused() -> void:
	print("UI: Search input focused.")
	if is_instance_valid(search_results_panel) and search_results_panel.visible:
		return
	if is_instance_valid(search_bar):
		if not search_bar.text.strip_edges().is_empty():
			_on_search_text_changed(search_bar.text)


## Returns true when [member search_bar] is valid, visible in tree, and currently owns focus.
func is_search_bar_focused() -> bool:
	return (
		is_instance_valid(search_bar) and search_bar.is_visible_in_tree() and search_bar.has_focus()
	)


## Returns true when [member search_results_panel] is valid and currently visible.
func is_dropdown_open() -> bool:
	return is_instance_valid(search_results_panel) and search_results_panel.visible


## Moves focus from the search bar into the first visible result row, or exits search when idle.
func _on_search_bar_gui_input(event: InputEvent) -> void:
	if is_dropdown_open():
		if event.is_action_pressed(&"ui_down"):
			if _focus_first_result():
				search_bar.accept_event()
		return

	var is_joy_b: bool = (
		event is InputEventJoypadButton
		and (event as InputEventJoypadButton).pressed
		and (event as InputEventJoypadButton).button_index == JOY_BUTTON_B
	)
	if event.is_action_pressed(&"ui_down") or event.is_action_pressed(&"ui_cancel") or is_joy_b:
		search_escape_requested.emit()
		if is_search_bar_focused():
			_focus_visible_cached_panel()
		search_bar.accept_event()


## Fallback moving focus into the first visible cached options panel when used standalone.
func _focus_visible_cached_panel() -> void:
	if not is_instance_valid(UIFocusManager):
		return
	for panel: Control in _cached_option_panels:
		if is_instance_valid(panel) and panel.is_visible_in_tree():
			if is_instance_valid(UIFocusManager.focus_first_valid(panel)):
				return


## Moves focus from the search bar into the first visible result row on text submission.
func _on_search_bar_text_submitted(_submitted_text: String) -> void:
	if not is_instance_valid(search_results_panel) or not search_results_panel.visible:
		return
	_focus_first_result()


## Focuses the primary link button of the first visible search result row.
func _focus_first_result() -> bool:
	var first_btn: Button = _get_first_result_link_button()
	if not is_instance_valid(first_btn) or not first_btn.is_visible_in_tree():
		return false
	first_btn.grab_focus()
	return true


## Returns the primary link [Button] of the first visible result row, or null.
func _get_first_result_link_button() -> Button:
	if not is_instance_valid(search_results_list):
		return null
	for child: Node in search_results_list.get_children():
		if not (child is Control):
			continue
		var row: Control = child as Control
		if not row.visible:
			continue
		for row_child: Node in row.get_children():
			if row_child is Button and (row_child as Button).visible:
				return row_child as Button
	return null


## Returns all visible, focusable [Control] children inside a search result row.
func _get_row_focusable_controls(row: Control) -> Array[Control]:
	var controls: Array[Control] = []
	for child: Node in row.get_children():
		if not (child is Control):
			continue
		var ctrl: Control = child as Control
		if not ctrl.visible:
			continue
		if ctrl.focus_mode == Control.FOCUS_ALL or ctrl.focus_mode == Control.FOCUS_CLICK:
			controls.append(ctrl)
	return controls


## Links vertical focus neighbors between [member search_bar] and all visible result rows.
func _link_result_focus_neighbors() -> void:
	if not is_instance_valid(search_bar) or not is_instance_valid(search_results_list):
		return
	if not search_bar.is_inside_tree():
		return

	var rows_controls: Array[Array] = []
	for child: Node in search_results_list.get_children():
		if not (child is Control):
			continue
		var row: Control = child as Control
		if not row.visible or not row.is_inside_tree():
			continue
		var row_controls: Array[Control] = _get_row_focusable_controls(row)
		if not row_controls.is_empty():
			rows_controls.append(row_controls)

	if rows_controls.is_empty():
		_clear_search_bar_focus_neighbor()
		return

	var first_row_controls: Array = rows_controls[0]
	var first_link_btn: Control = first_row_controls[0] as Control
	search_bar.focus_neighbor_bottom = search_bar.get_path_to(first_link_btn)
	for ctrl_item: Variant in first_row_controls:
		var ctrl: Control = ctrl_item as Control
		ctrl.focus_neighbor_top = ctrl.get_path_to(search_bar)

	for row_idx: int in range(1, rows_controls.size()):
		var prev_controls: Array = rows_controls[row_idx - 1]
		var curr_controls: Array = rows_controls[row_idx]
		for prev_col: int in range(prev_controls.size()):
			var prev_ctrl: Control = prev_controls[prev_col] as Control
			var target_col: int = mini(prev_col, curr_controls.size() - 1)
			var target_ctrl: Control = curr_controls[target_col] as Control
			prev_ctrl.focus_neighbor_bottom = prev_ctrl.get_path_to(target_ctrl)
		for curr_col: int in range(curr_controls.size()):
			var curr_ctrl: Control = curr_controls[curr_col] as Control
			var target_col: int = mini(curr_col, prev_controls.size() - 1)
			var target_ctrl: Control = prev_controls[target_col] as Control
			curr_ctrl.focus_neighbor_top = curr_ctrl.get_path_to(target_ctrl)


## Clears the downward focus neighbor on [member search_bar].
func _clear_search_bar_focus_neighbor() -> void:
	if is_instance_valid(search_bar):
		search_bar.focus_neighbor_bottom = NodePath("")


## Returns true if the current viewport focus owner resides inside [member search_results_panel].
func _is_focus_inside_results_panel() -> bool:
	if not is_instance_valid(search_results_panel) or not is_inside_tree():
		return false
	var vp: Viewport = get_viewport()
	if not is_instance_valid(vp):
		return false
	var focus_owner: Control = vp.gui_get_focus_owner()
	if not is_instance_valid(focus_owner):
		return false
	return focus_owner == search_results_panel or search_results_panel.is_ancestor_of(focus_owner)


## Dynamically positions the dropdown list directly beneath the search field.
func _align_dropdown_panel() -> void:
	if not is_instance_valid(search_bar) or not is_instance_valid(search_results_panel):
		return

	var bar_pos: Vector2 = search_bar.global_position
	var bar_size: Vector2 = search_bar.size
	var width: float = maxf(bar_size.x, DEFAULT_RESULTS_WIDTH)

	search_results_panel.custom_minimum_size.x = width
	search_results_panel.size.x = width

	if is_instance_valid(search_scroll):
		search_scroll.custom_minimum_size.x = width
		search_scroll.size.x = width

	var target_x: float = bar_pos.x
	var vp_width: float = get_viewport().get_visible_rect().size.x
	if target_x + width > vp_width:
		target_x = maxf(0.0, vp_width - width - DROPDOWN_VIEWPORT_PADDING)

	search_results_panel.global_position = Vector2(
		target_x, bar_pos.y + bar_size.y + DROPDOWN_OFFSET_Y
	)


## Constructs a synchronized horizontal control row for an indexed item.
func _create_result_row(item: Dictionary) -> HBoxContainer:
	var row: HBoxContainer = HBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.custom_minimum_size.y = 34.0
	row.add_theme_constant_override("separation", 10)

	var title: String = item["title"]
	var category: String = item["tab_name"]
	var tab_idx: int = item["tab_index"]
	var target: Control = item["target"] if item["target"] is Control else null
	var row_type: String = item["type"]

	var link_btn: Button = Button.new()
	link_btn.text = "%s  [%s]" % [title, category]
	link_btn.flat = true
	link_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	link_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	link_btn.pressed.connect(
		func() -> void:
			print("UI: Selected search row: ", title)
			hide_search_results()
			setting_navigated.emit(tab_idx, target)
	)
	row.add_child(link_btn)

	match row_type:
		"slider":
			_build_mirrored_slider_row(row, item)
		"line_edit":
			_build_mirrored_line_edit_row(row, item)
		"action":
			_build_mirrored_action_row(row, item, tab_idx)
		"generic":
			if is_instance_valid(target):
				_build_mirrored_generic_row(row, target)

	return row


## Generates and attaches a mirrored synchronized slider control.
func _build_mirrored_slider_row(row: HBoxContainer, item: Dictionary) -> void:
	var orig_sl: HSlider = item["slider"] if item["slider"] is HSlider else null
	var orig_readout: Label = (
		item.get("readout_lbl", null) if item.get("readout_lbl", null) is Label else null
	)
	var orig_le: LineEdit = (
		item.get("line_edit", null) if item.get("line_edit", null) is LineEdit else null
	)
	var cloned_le: LineEdit = null
	var readout_lbl: Label = null

	if is_instance_valid(orig_le):
		cloned_le = LineEdit.new()
		cloned_le.text = orig_le.text
		cloned_le.placeholder_text = orig_le.placeholder_text
		cloned_le.alignment = orig_le.alignment
		cloned_le.custom_minimum_size.x = maxf(orig_le.custom_minimum_size.x, 56.0)
		cloned_le.size_flags_vertical = Control.SIZE_SHRINK_CENTER

		var sync_le: Callable = func(text: String) -> void:
			if is_instance_valid(cloned_le) and cloned_le.text != text:
				cloned_le.text = text

		cloned_le.text_submitted.connect(
			func(submitted: String) -> void:
				print("UI: Mirrored LineEdit submitted -> ", submitted)
				if is_instance_valid(orig_le) and orig_le.text != submitted:
					orig_le.text = submitted
				if submitted.is_valid_float() and is_instance_valid(orig_sl):
					var val: float = submitted.to_float()
					if not is_equal_approx(orig_sl.value, val):
						orig_sl.value = val
				elif is_instance_valid(orig_le):
					_notify_line_edit_submitted(orig_le, submitted)
		)
		cloned_le.text_changed.connect(
			func(changed: String) -> void:
				if is_instance_valid(orig_le) and orig_le.text != changed:
					orig_le.text = changed
		)
		orig_le.text_changed.connect(sync_le)
		cloned_le.tree_exited.connect(
			func() -> void:
				if is_instance_valid(orig_le) and orig_le.text_changed.is_connected(sync_le):
					orig_le.text_changed.disconnect(sync_le),
			CONNECT_ONE_SHOT
		)
		row.add_child(cloned_le)
	elif is_instance_valid(orig_readout):
		readout_lbl = Label.new()
		readout_lbl.custom_minimum_size.x = 48.0
		readout_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		readout_lbl.text = orig_readout.text
		row.add_child(readout_lbl)

	if is_instance_valid(orig_sl):
		var cloned_sl: HSlider = HSlider.new()
		cloned_sl.min_value = orig_sl.min_value
		cloned_sl.max_value = orig_sl.max_value
		cloned_sl.step = orig_sl.step
		cloned_sl.set_value_no_signal(orig_sl.value)
		cloned_sl.custom_minimum_size.x = 180.0
		cloned_sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER

		var sync_sl: Callable = func(val: float) -> void:
			if is_instance_valid(cloned_sl) and not is_equal_approx(cloned_sl.value, val):
				cloned_sl.set_value_no_signal(val)
			if is_instance_valid(readout_lbl):
				readout_lbl.text = (
					orig_readout.text if is_instance_valid(orig_readout) else ("%.2f" % val)
				)
			if is_instance_valid(cloned_le):
				var has_orig_le: bool = is_instance_valid(orig_le)
				cloned_le.text = (orig_le.text if has_orig_le else ("%.2f" % val))

		cloned_sl.value_changed.connect(
			func(val: float) -> void:
				# print("UI: Mirrored HSlider changed -> ", val)
				if is_instance_valid(orig_sl) and not is_equal_approx(orig_sl.value, val):
					orig_sl.value = val

				if is_instance_valid(readout_lbl):
					readout_lbl.text = (
						orig_readout.text if is_instance_valid(orig_readout) else ("%.2f" % val)
					)
				if is_instance_valid(cloned_le):
					var has_orig_le: bool = is_instance_valid(orig_le)
					cloned_le.text = (orig_le.text if has_orig_le else ("%.2f" % val))
		)
		orig_sl.value_changed.connect(sync_sl)
		cloned_sl.tree_exited.connect(
			func() -> void:
				if is_instance_valid(orig_sl) and orig_sl.value_changed.is_connected(sync_sl):
					orig_sl.value_changed.disconnect(sync_sl),
			CONNECT_ONE_SHOT
		)
		row.add_child(cloned_sl)


## Generates and attaches a mirrored standalone [LineEdit] control.
func _build_mirrored_line_edit_row(row: HBoxContainer, item: Dictionary) -> void:
	var orig_le: LineEdit = item["line_edit"] if item["line_edit"] is LineEdit else null
	if not is_instance_valid(orig_le):
		return

	var cloned_le: LineEdit = LineEdit.new()
	cloned_le.text = orig_le.text
	cloned_le.placeholder_text = orig_le.placeholder_text
	cloned_le.alignment = orig_le.alignment
	cloned_le.custom_minimum_size.x = 180.0
	cloned_le.size_flags_vertical = Control.SIZE_SHRINK_CENTER

	var sync_le: Callable = func(text: String) -> void:
		if is_instance_valid(cloned_le) and cloned_le.text != text:
			cloned_le.text = text

	cloned_le.text_submitted.connect(
		func(submitted: String) -> void:
			print("UI: Mirrored Standalone LineEdit submitted -> ", submitted)
			if is_instance_valid(orig_le) and orig_le.text != submitted:
				orig_le.text = submitted
				_notify_line_edit_submitted(orig_le, submitted)
	)
	cloned_le.text_changed.connect(
		func(changed: String) -> void:
			if is_instance_valid(orig_le) and orig_le.text != changed:
				orig_le.text = changed
	)
	orig_le.text_changed.connect(sync_le)
	cloned_le.tree_exited.connect(
		func() -> void:
			if is_instance_valid(orig_le) and orig_le.text_changed.is_connected(sync_le):
				orig_le.text_changed.disconnect(sync_le),
		CONNECT_ONE_SHOT
	)
	row.add_child(cloned_le)


## Relays [signal LineEdit.text_submitted] callbacks without emitting signals.
func _notify_line_edit_submitted(target_le: LineEdit, submitted: String) -> void:
	print("UI: Relaying text_submitted callbacks for ", target_le.name)
	for connection: Dictionary in target_le.text_submitted.get_connections():
		var callable: Callable = connection.get("callable", Callable())
		if callable.is_valid():
			callable.call(submitted)


## Relays [signal OptionButton.item_selected] callbacks without emitting signals.
func _notify_option_selected(target_ob: OptionButton, idx: int) -> void:
	print("UI: Relaying item_selected callbacks for ", target_ob.name)
	for connection: Dictionary in target_ob.item_selected.get_connections():
		var callable: Callable = connection.get("callable", Callable())
		if callable.is_valid():
			callable.call(idx)


## Generates mirrored action trigger and clear buttons for keybinding rows.
func _build_mirrored_action_row(row: HBoxContainer, item: Dictionary, tab_idx: int) -> void:
	var orig_p: Button = item["primary_btn"] if item["primary_btn"] is Button else null
	var orig_s: Button = item["secondary_btn"] if item["secondary_btn"] is Button else null
	var orig_c: Button = item["clear_btn"] if item["clear_btn"] is Button else null

	if is_instance_valid(orig_p):
		var cloned_p: Button = Button.new()
		cloned_p.text = (orig_p.text if not orig_p.text.is_empty() else tr("Primary"))
		cloned_p.custom_minimum_size.x = 90.0
		cloned_p.pressed.connect(
			func() -> void:
				hide_search_results()
				setting_navigated.emit(tab_idx, orig_p)
		)
		row.add_child(cloned_p)

	if is_instance_valid(orig_s):
		var cloned_s: Button = Button.new()
		cloned_s.text = (orig_s.text if not orig_s.text.is_empty() else tr("Secondary"))
		cloned_s.custom_minimum_size.x = 90.0
		cloned_s.pressed.connect(
			func() -> void:
				hide_search_results()
				setting_navigated.emit(tab_idx, orig_s)
		)
		row.add_child(cloned_s)

	if is_instance_valid(orig_c):
		var cloned_c: Button = Button.new()
		cloned_c.text = "✕"
		cloned_c.custom_minimum_size.x = 32.0
		cloned_c.pressed.connect(
			func() -> void:
				print("UI: Mirrored action clear button pressed -> ", item["action"])
				if orig_c.toggle_mode:
					orig_c.set_pressed_no_signal(true)
				else:
					for connection: Dictionary in orig_c.pressed.get_connections():
						var callable: Callable = connection.get("callable", Callable())
						if callable.is_valid():
							callable.call()
		)
		row.add_child(cloned_c)


## Generates mirrored generic checkbox, check button, or option buttons.
func _build_mirrored_generic_row(row: HBoxContainer, target: Control) -> void:
	if target is OptionButton:
		var orig_ob: OptionButton = target if target is OptionButton else null
		var cloned_ob: OptionButton = OptionButton.new()
		for i: int in range(orig_ob.item_count):
			cloned_ob.add_item(orig_ob.get_item_text(i), orig_ob.get_item_id(i))
		cloned_ob.selected = orig_ob.selected
		cloned_ob.custom_minimum_size.x = 180.0

		var sync_ob: Callable = func(idx: int) -> void:
			if is_instance_valid(cloned_ob) and cloned_ob.selected != idx:
				cloned_ob.select(idx)

		cloned_ob.item_selected.connect(
			func(idx: int) -> void:
				print("UI: Mirrored OptionButton changed -> ", idx)
				if is_instance_valid(orig_ob) and orig_ob.selected != idx:
					orig_ob.select(idx)
					_notify_option_selected(orig_ob, idx)
		)
		orig_ob.item_selected.connect(sync_ob)
		cloned_ob.tree_exited.connect(
			func() -> void:
				if is_instance_valid(orig_ob) and orig_ob.item_selected.is_connected(sync_ob):
					orig_ob.item_selected.disconnect(sync_ob),
			CONNECT_ONE_SHOT
		)
		row.add_child(cloned_ob)
	elif target is CheckButton:
		var orig_cb: CheckButton = target if target is CheckButton else null
		var cloned_cb: CheckButton = CheckButton.new()
		cloned_cb.set_pressed_no_signal(orig_cb.button_pressed)

		var sync_cb: Callable = func(pressed: bool) -> void:
			if is_instance_valid(cloned_cb) and cloned_cb.button_pressed != pressed:
				cloned_cb.set_pressed_no_signal(pressed)

		cloned_cb.toggled.connect(
			func(pressed: bool) -> void:
				print("UI: Mirrored CheckButton toggled -> ", pressed)
				if is_instance_valid(orig_cb) and orig_cb.button_pressed != pressed:
					orig_cb.button_pressed = pressed
		)
		orig_cb.toggled.connect(sync_cb)
		cloned_cb.tree_exited.connect(
			func() -> void:
				if is_instance_valid(orig_cb) and orig_cb.toggled.is_connected(sync_cb):
					orig_cb.toggled.disconnect(sync_cb),
			CONNECT_ONE_SHOT
		)
		row.add_child(cloned_cb)
	elif target is CheckBox:
		var orig_chk: CheckBox = target if target is CheckBox else null
		var cloned_chk: CheckBox = CheckBox.new()
		cloned_chk.set_pressed_no_signal(orig_chk.button_pressed)

		var sync_chk: Callable = func(pressed: bool) -> void:
			if is_instance_valid(cloned_chk) and cloned_chk.button_pressed != pressed:
				cloned_chk.set_pressed_no_signal(pressed)

		cloned_chk.toggled.connect(
			func(pressed: bool) -> void:
				print("UI: Mirrored CheckBox toggled -> ", pressed)
				if is_instance_valid(orig_chk) and orig_chk.button_pressed != pressed:
					orig_chk.button_pressed = pressed
		)
		orig_chk.toggled.connect(sync_chk)
		cloned_chk.tree_exited.connect(
			func() -> void:
				if is_instance_valid(orig_chk) and orig_chk.toggled.is_connected(sync_chk):
					orig_chk.toggled.disconnect(sync_chk),
			CONNECT_ONE_SHOT
		)
		row.add_child(cloned_chk)


## Detaches and frees current search result rows to prevent leaks and ghosts.
func _clear_result_rows() -> void:
	print("UI: Cleaning up search result rows.")
	if not is_instance_valid(search_results_list):
		return
	for child: Node in search_results_list.get_children():
		search_results_list.remove_child(child)
		child.queue_free()
