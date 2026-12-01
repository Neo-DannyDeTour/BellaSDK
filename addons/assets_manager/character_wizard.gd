@tool
extends ConfirmationDialog

signal status(message: String, is_error: bool)

const Controller = preload("res://addons/assets_manager/character_controller.gd")
const FORWARD := ["+Z", "-Z", "+Y", "-Y", "+X", "-X"]
const ROLES := ["Idle", "Walk", "Run", "Attack"]
enum ScaleMode { FIT_HEIGHT, SOURCE, CUSTOM }

var model: Node
var model_center := Vector3.ZERO
var model_size := Vector3.ZERO
var bounds_provider: Callable
var name_edit: LineEdit
var output_mode: OptionButton
var forward: OptionButton
var options: Dictionary = {}
var height: SpinBox
var radius: SpinBox
var scale_box: SpinBox
var scale_mode: OptionButton
var target_height: SpinBox
var auto_collider: CheckBox
var size_warning: Label
var walk_speed: SpinBox
var run_speed: SpinBox
var align_model: CheckBox
var save_dialog: FileDialog
var scroll: ScrollContainer


func _ready() -> void:
	title = "Create Character"
	get_ok_button().text = "Create"
	scroll = ScrollContainer.new()
	scroll.follow_focus = true
	add_child(scroll)
	var layout := VBoxContainer.new()
	layout.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(layout)
	var description := Label.new()
	description.text = "Create a CharacterBody3D with optional animations and a capsule collider."
	description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	layout.add_child(description)
	var grid := GridContainer.new()
	grid.columns = 2
	layout.add_child(grid)
	name_edit = LineEdit.new()
	_add_field(grid, "Character name", name_edit)
	output_mode = OptionButton.new()
	output_mode.add_item("Add to current 3D scene")
	output_mode.add_item("Save as project scene")
	_add_field(grid, "Output", output_mode)
	forward = OptionButton.new()
	for direction in FORWARD:
		forward.add_item(direction)
	forward.tooltip_text = "The direction the model faces in its original coordinates; the character faces -Z."
	_add_field(grid, "Model forward", forward)
	forward.item_selected.connect(_update_sizing)
	for role in ROLES:
		var option := OptionButton.new()
		option.fit_to_longest_item = false
		option.tooltip_text = "Optional %s animation" % role.to_lower()
		options[role] = option
		_add_field(grid, role + " animation", option)
	scale_mode = OptionButton.new()
	scale_mode.add_item("Fit to target height", ScaleMode.FIT_HEIGHT)
	scale_mode.add_item("Keep source scale", ScaleMode.SOURCE)
	scale_mode.add_item("Custom scale", ScaleMode.CUSTOM)
	scale_mode.item_selected.connect(_update_sizing)
	_add_field(grid, "Character sizing", scale_mode)
	target_height = _spin(0.001, 1000.0, 0.001, 1.8)
	target_height.tooltip_text = "Desired model height in Godot units after the forward-axis adjustment."
	target_height.value_changed.connect(_update_sizing)
	_add_field(grid, "Target height", target_height)
	scale_box = _spin(0.000000001, 1000000.0, 0.000000001, 1.0)
	scale_box.tooltip_text = "Uniform multiplier applied to the source model, including its imported transforms."
	scale_box.value_changed.connect(_update_sizing)
	_add_field(grid, "Model scale", scale_box)
	auto_collider = CheckBox.new()
	auto_collider.button_pressed = true
	auto_collider.tooltip_text = "Fit the capsule to the model's current bounds. Turn off to edit dimensions manually."
	auto_collider.toggled.connect(_update_sizing)
	_add_field(grid, "Fit collider automatically", auto_collider)
	height = _spin(0.000002, 1000000.0, 0.000001, 2.0)
	radius = _spin(0.000001, 500000.0, 0.000001, 0.4)
	walk_speed = _spin(0.0, 1000.0, 0.1, 3.0)
	run_speed = _spin(0.0, 1000.0, 0.1, 6.0)
	_add_field(grid, "Collider height", height)
	_add_field(grid, "Collider radius", radius)
	align_model = CheckBox.new()
	align_model.button_pressed = true
	align_model.tooltip_text = "Center the visible model and place its initial pose on the ground."
	_add_field(grid, "Center and ground model", align_model)
	_add_field(grid, "Walk speed", walk_speed)
	_add_field(grid, "Run speed", run_speed)
	size_warning = Label.new()
	size_warning.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	size_warning.hide()
	layout.add_child(size_warning)
	var hint := Label.new()
	hint.text = "Arrow keys move, Shift runs, and the ui_accept action attacks. Adjust the collider to fit the model."
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	layout.add_child(hint)
	confirmed.connect(_confirmed)
	save_dialog = FileDialog.new()
	save_dialog.access = FileDialog.ACCESS_RESOURCES
	save_dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	save_dialog.filters = PackedStringArray(["*.tscn ; Godot scene"])
	save_dialog.file_selected.connect(_save_scene)
	get_parent().add_child(save_dialog)


func _add_field(grid: GridContainer, text: String, control: Control) -> void:
	var label := Label.new()
	label.text = text
	grid.add_child(label)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_child(control)


func _spin(minimum: float, maximum: float, step: float, value: float) -> SpinBox:
	var spin := SpinBox.new()
	spin.min_value = minimum
	spin.max_value = maximum
	spin.step = step
	spin.value = value
	spin.allow_greater = true
	return spin


func open_for(source: Node, source_path: String, clips: Array[Dictionary], forward_index: int, bounds_center: Vector3, bounds_size: Vector3, get_bounds: Callable = Callable()) -> void:
	model = source
	model_center = bounds_center
	model_size = bounds_size
	bounds_provider = get_bounds
	name_edit.text = source_path.get_file().get_basename().validate_node_name()
	output_mode.select(0 if EditorInterface.get_edited_scene_root() is Node3D else 1)
	forward.select(clampi(forward_index, 0, FORWARD.size() - 1))
	for role in ROLES:
		var option: OptionButton = options[role]
		option.clear()
		option.add_item("None")
		option.set_item_metadata(0, {})
		var suggested := 0
		for clip in clips:
			var animation_player: AnimationPlayer = clip["player"]
			if not is_instance_valid(animation_player) or not model.is_ancestor_of(animation_player):
				continue
			var animation_name: String = clip["name"]
			var relative := model.get_path_to(animation_player)
			option.add_item("%s (%s)" % [animation_name, relative])
			var index := option.item_count - 1
			option.set_item_metadata(index, {"path": relative, "name": animation_name})
			if suggested == 0 and role.to_lower() in animation_name.to_lower():
				suggested = index
		option.select(suggested)
	_update_sizing()
	scroll.scroll_vertical = 0
	scroll.scroll_horizontal = 0
	var desired := Vector2i(620, 680) * EditorInterface.get_editor_scale()
	if is_embedded():
		popup_centered_clamped(desired, 0.85)
	else:
		var screen := get_parent().get_window().current_screen
		var usable := DisplayServer.screen_get_usable_rect(screen)
		var available := Vector2i(Vector2(usable.size) * 0.85)
		var popup_size := Vector2i(mini(desired.x, available.x), mini(desired.y, available.y))
		popup(Rect2i(usable.position + (usable.size - popup_size) / 2, popup_size))
	name_edit.grab_focus()


func has_open_dialog() -> bool:
	return visible or save_dialog.visible


func _alignment_basis(scale: float) -> Basis:
	var rotation := Vector3.ZERO
	match forward.selected:
		0: rotation.y = PI
		2: rotation.x = -PI / 2.0
		3: rotation.x = PI / 2.0
		4: rotation.y = PI / 2.0
		5: rotation.y = -PI / 2.0
	return Basis.from_euler(rotation).scaled(Vector3.ONE * scale)


func _model_bounds(scale: float) -> AABB:
	return Transform3D(_alignment_basis(scale), Vector3.ZERO) * AABB(model_center - model_size * 0.5, model_size)


func _update_sizing(_value: Variant = null) -> void:
	if not is_instance_valid(model):
		return
	var mode := scale_mode.get_selected_id()
	var unscaled := _model_bounds(1.0)
	var warning := ""
	target_height.editable = mode == ScaleMode.FIT_HEIGHT
	scale_box.editable = mode == ScaleMode.CUSTOM
	if mode == ScaleMode.FIT_HEIGHT:
		if not is_finite(unscaled.size.y) or unscaled.size.y <= 0.0:
			warning = "This model has no measurable height. Choose source or custom scale, or change its forward axis."
		else:
			var desired_scale := target_height.value / unscaled.size.y
			if not is_finite(desired_scale):
				warning = "The target height requires a scale that cannot be represented."
			else:
				scale_box.set_value_no_signal(desired_scale)
				if absf(unscaled.size.y * scale_box.value - target_height.value) > maxf(target_height.value * 0.00001, 0.000001):
					warning = "The target height requires a scale that cannot be represented."
	elif mode == ScaleMode.SOURCE:
		scale_box.set_value_no_signal(1.0)
	size_warning.text = warning
	size_warning.visible = not warning.is_empty()
	height.editable = not auto_collider.button_pressed
	radius.editable = not auto_collider.button_pressed
	if auto_collider.button_pressed and warning.is_empty():
		var bounds := _model_bounds(scale_box.value)
		height.set_value_no_signal(maxf(bounds.size.y, 0.000002))
		var horizontal_radius := maxf(bounds.size.x, bounds.size.z) * 0.5
		var max_radius := floorf(height.value * 0.5 * 1000000.0) / 1000000.0
		radius.set_value_no_signal(maxf(minf(horizontal_radius, max_radius), 0.000001))


func _refresh_model_bounds() -> bool:
	if not bounds_provider.is_valid():
		return true
	var bounds: Array[AABB] = bounds_provider.call(model)
	if bounds.is_empty():
		status.emit("The model has no measurable visible mesh geometry for character sizing.", true)
		return false
	var combined := bounds[0]
	for index in range(1, bounds.size()):
		combined = combined.merge(bounds[index])
	model_center = combined.get_center()
	model_size = combined.size
	_update_sizing()
	return true


func _confirmed() -> void:
	if not is_instance_valid(model):
		status.emit("The selected model is no longer available.", true)
		return
	if name_edit.text.strip_edges().validate_node_name().is_empty():
		status.emit("Enter a character name.", true)
		return
	if not _refresh_model_bounds():
		return
	if size_warning.visible:
		status.emit(size_warning.text, true)
		return
	if height.value < radius.value * 2.0:
		status.emit("Collider height must be at least twice its radius.", true)
		return
	if output_mode.selected == 0:
		_add_to_scene()
	else:
		var directory := EditorInterface.get_current_directory()
		save_dialog.current_dir = directory if directory.begins_with("res://") else "res://"
		save_dialog.current_file = name_edit.text.strip_edges().validate_filename() + ".tscn"
		hide()
		save_dialog.popup_centered_ratio(0.75)


func _build_character() -> CharacterBody3D:
	if not is_instance_valid(model):
		status.emit("The selected model is no longer available.", true)
		return null
	if not _refresh_model_bounds():
		return null
	if size_warning.visible:
		status.emit(size_warning.text, true)
		return null
	if height.value < radius.value * 2.0:
		status.emit("Collider height must be at least twice its radius.", true)
		return null
	var character := CharacterBody3D.new()
	character.name = name_edit.text.strip_edges().validate_node_name()
	character.set_script(Controller)
	character.set("walk_speed", walk_speed.value)
	character.set("run_speed", run_speed.value)
	var collider := CollisionShape3D.new()
	collider.name = "CollisionShape3D"
	var capsule := CapsuleShape3D.new()
	capsule.radius = radius.value
	capsule.height = height.value
	collider.shape = capsule
	character.add_child(collider)
	var visual := Node3D.new()
	visual.name = "Visual"
	character.add_child(visual)
	var alignment := Node3D.new()
	alignment.name = "Alignment"
	alignment.basis = _alignment_basis(scale_box.value)
	var bounds := _model_bounds(scale_box.value)
	if align_model.button_pressed:
		alignment.position = Vector3(-bounds.get_center().x, -bounds.position.y, -bounds.get_center().z)
		bounds.position += alignment.position
	collider.position = Vector3(bounds.get_center().x, bounds.position.y + height.value * 0.5, bounds.get_center().z)
	visual.add_child(alignment)
	var copy := model.duplicate(Node.DUPLICATE_SCRIPTS)
	if copy == null:
		character.free()
		status.emit("Could not duplicate the selected model.", true)
		return null
	copy.name = "Model"
	alignment.add_child(copy)
	_convert_importer_meshes(alignment)
	copy = alignment.get_node("Model")
	for role in ROLES:
		var option: OptionButton = options[role]
		var choice: Dictionary = option.get_item_metadata(option.selected)
		if choice.is_empty():
			continue
		var relative: NodePath = choice["path"]
		var player := copy.get_node_or_null(relative) as AnimationPlayer
		var clip: String = choice["name"]
		if player == null or not player.has_animation(clip):
			character.free()
			status.emit("The selected %s animation is no longer available." % role.to_lower(), true)
			return null
		var path := "Visual/Alignment/Model"
		if str(relative) != ".":
			path += "/" + str(relative)
		character.set(role.to_lower() + "_player", NodePath(path))
		character.set(role.to_lower() + "_animation", StringName(clip))
	return character


func _convert_importer_meshes(parent: Node) -> void:
	for child in parent.get_children():
		if child is ImporterMeshInstance3D:
			var replacement := Node3D.new()
			replacement.name = child.name
			replacement.transform = child.transform
			replacement.visible = child.visible
			var index := child.get_index()
			parent.remove_child(child)
			parent.add_child(replacement)
			parent.move_child(replacement, index)
			for grandchild in child.get_children():
				child.remove_child(grandchild)
				replacement.add_child(grandchild)
			child.free()
			_convert_importer_meshes(replacement)
		else:
			_convert_importer_meshes(child)


func _add_owner_operations(undo: EditorUndoRedoManager, node: Node, scene_root: Node) -> void:
	undo.add_do_method(node, "set_owner", scene_root)
	for child in node.get_children():
		_add_owner_operations(undo, child, scene_root)


func _add_to_scene() -> void:
	var scene_root := EditorInterface.get_edited_scene_root()
	if not scene_root is Node3D:
		status.emit("Open a 3D scene before adding a character, or choose Save as project scene.", true)
		return
	var character := _build_character()
	if character == null:
		return
	var undo := EditorInterface.get_editor_undo_redo()
	undo.create_action("Create Character", UndoRedo.MERGE_DISABLE, scene_root)
	undo.add_do_method(scene_root, "add_child", character, true)
	_add_owner_operations(undo, character, scene_root)
	undo.add_do_reference(character)
	undo.add_undo_method(scene_root, "remove_child", character)
	undo.commit_action()
	EditorInterface.get_selection().clear()
	EditorInterface.get_selection().add_node(character)
	status.emit("Character added to the current scene.", false)
	EditorInterface.set_main_screen_editor("3D")


func _set_owners(node: Node, scene_root: Node) -> void:
	for child in node.get_children():
		child.owner = scene_root
		_set_owners(child, scene_root)


func _save_scene(path: String) -> void:
	if not path.begins_with("res://") or path.get_extension().to_lower() != "tscn":
		status.emit("Choose a .tscn path inside the project.", true)
		return
	if FileAccess.file_exists(path):
		status.emit("The character scene already exists and was not overwritten: " + path, true)
		return
	var character := _build_character()
	if character == null:
		return
	_set_owners(character, character)
	var packed := PackedScene.new()
	var error := packed.pack(character)
	if error == OK:
		error = ResourceSaver.save(packed, path)
	character.free()
	if error != OK:
		status.emit("Could not save character scene: " + error_string(error), true)
		return
	EditorInterface.get_resource_filesystem().scan()
	status.emit("Character scene saved: " + path, false)
