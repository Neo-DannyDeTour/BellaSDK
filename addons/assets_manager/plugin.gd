@tool
extends EditorPlugin

const Workspace = preload("res://addons/assets_manager/workspace.gd")

class FileSystemMenu extends EditorContextMenuPlugin:
	var plugin: EditorPlugin

	func _popup_menu(paths: PackedStringArray) -> void:
		for path in paths:
			if path.begins_with("res://") and FileAccess.file_exists(path) and not DirAccess.dir_exists_absolute(path):
				add_context_menu_item("Add to Asset Manager library", _add_files)
				return

	func _add_files(paths: Array) -> void:
		plugin.call("_add_files_to_library", paths)


var workspace: Control
var filesystem_menu: FileSystemMenu
var library_result: AcceptDialog
var library_result_text: RichTextLabel


func _enter_tree() -> void:
	workspace = Workspace.new()
	workspace.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	EditorInterface.get_editor_main_screen().add_child(workspace)
	workspace.hide()
	filesystem_menu = FileSystemMenu.new()
	filesystem_menu.plugin = self
	add_context_menu_plugin(EditorContextMenuPlugin.CONTEXT_SLOT_FILESYSTEM, filesystem_menu)
	library_result = AcceptDialog.new()
	library_result.title = "Add to Asset Manager library"
	EditorInterface.get_base_control().add_child(library_result)
	library_result_text = RichTextLabel.new()
	library_result_text.custom_minimum_size = Vector2(480, 200) * EditorInterface.get_editor_scale()
	library_result_text.selection_enabled = true
	library_result.add_child(library_result_text)


func _exit_tree() -> void:
	remove_context_menu_plugin(filesystem_menu)
	filesystem_menu.plugin = null
	filesystem_menu = null
	library_result.queue_free()
	workspace.queue_free()


func _add_files_to_library(paths: Array) -> void:
	var result: Dictionary = workspace.call("_copy_project_files_to_library", paths)
	library_result_text.text = result["message"]
	library_result.popup_centered_clamped(Vector2i(540, 300) * EditorInterface.get_editor_scale(), 0.85)


func _shortcut_input(event: InputEvent) -> void:
	if not event is InputEventKey:
		return
	var key := event as InputEventKey
	if key.pressed and not key.echo and key.keycode == KEY_G and key.is_command_or_control_pressed() and key.alt_pressed and not key.shift_pressed:
		if workspace.visible and workspace.call("has_open_dialog"):
			return
		EditorInterface.set_main_screen_editor(_get_plugin_name())
		workspace.call_deferred("focus_library")
		get_viewport().set_input_as_handled()


func _has_main_screen() -> bool:
	return true


func _make_visible(visible: bool) -> void:
	if workspace:
		workspace.visible = visible
		if visible:
			workspace.call_deferred("focus_library")


func _get_plugin_name() -> String:
	return "Asset Manager"


func _get_plugin_icon() -> Texture2D:
	return EditorInterface.get_editor_theme().get_icon("Node", "EditorIcons")
