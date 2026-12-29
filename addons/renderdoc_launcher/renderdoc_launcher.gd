@tool
extends EditorPlugin

## The packed scene containing the UI layout for the RenderDoc toolbar button.
static var button_res: PackedScene = preload(
	"res://addons/renderdoc_launcher/res/renderdoc_button.tscn"
)

## Read-only template file bundled with the plugin.
const DEFAULT_SETTINGS_TEMPLATE_PATH: String = (
	"res://addons/renderdoc_launcher/res/default_settings.cap"
)

## The file path where the RenderDoc executable location is saved as a custom resource.
static var path_tres: String = "user://renderdoc_launcher/renderdoc_path.tres"

## The file path where the dynamic capture settings for RenderDoc are stored.
static var renderdoc_settings_path: String = "user://renderdoc_launcher/settings.cap"

## An unused thread variable, potentially intended for asynchronous background launching.
var thread: Thread

## The loaded custom resource that holds OS-specific executable paths for RenderDoc.
var renderdoc_path: RenderDocPath

## The instantiated UI button control added to the Godot editor toolbar.
var button: Control

## The native file dialog used to locate the RenderDoc executable on the host system.
var file_dialog: FileDialog

## The dropdown menu used to select whether to capture the Main scene or the Current scene.
var option_button: OptionButton

## A flag tracking whether the toolbar button has been successfully added to the editor.
var added: bool = false


func _enter_tree() -> void:
	if create_renderdoc_path_tres() != OK:
		printerr("Failed to create renderdoc_path.tres.")
		return

	button = button_res.instantiate() as Control
	add_control_to_container(EditorPlugin.CONTAINER_TOOLBAR, button)

	var container: HBoxContainer = button.get_node("Panel/HBoxContainer") as HBoxContainer
	container.get_node("RenderDocButton").pressed.connect(open_renderdoc)

	option_button = container.get_node("OptionButton") as OptionButton
	option_button.add_item("Main")
	option_button.add_item("Current")

	file_dialog = button.get_node("FileDialog") as FileDialog
	file_dialog.file_selected.connect(save_path)
	file_dialog.title = "RenderDoc Location"

	added = true
	print("Added RenderDoc Launcher Button to Toolbar.")


func _exit_tree() -> void:
	if added and is_instance_valid(button):
		remove_control_from_container(EditorPlugin.CONTAINER_TOOLBAR, button)
		button.queue_free()  # Safely destroy the node to prevent memory leaks/ghost signals
		added = false
		print("Removed RenderDoc Launcher Button from Toolbar.")


func open_renderdoc() -> void:
	if create_renderdoc_path_tres() != OK:
		printerr("Failed to create renderdoc_path.tres.")
		return

	var path: String = get_renderdoc_path()
	if path == null or path == "" or not FileAccess.file_exists(path):
		print("RenderDoc path empty or not valid, please locate RenderDoc on your system.")
		print(
			"Typical Windows installation would be at 'C:\\Program Files\\RenderDoc\\qrenderdoc.exe'."
		)
		file_dialog.popup_centered()
	else:
		execute_renderdoc()


func execute_renderdoc() -> void:
	if create_renderdoc_settings() != OK:
		printerr("Error creating settings.cap for RenderDoc!")
		return

	var file: FileAccess = FileAccess.open(renderdoc_settings_path, FileAccess.READ)
	if not file:
		printerr("Error opening settings.cap!")
		return

	var text: String = file.get_as_text()
	var json: JSON = JSON.new()
	var error: Error = json.parse(text)
	var data: Dictionary

	if error == OK:
		data = json.data as Dictionary
		match option_button.get_selected_id():
			0:
				data["settings"]["commandLine"] = (
					'--path "%s"' % ProjectSettings.globalize_path("res://")
				)
			1:
				var current_scene: Node = get_editor_interface().get_edited_scene_root()
				if current_scene:
					var scene_path: String = current_scene.scene_file_path
					var abs_scene_path: String = ProjectSettings.globalize_path(scene_path)
					var abs_project_path: String = ProjectSettings.globalize_path("res://")
					data["settings"]["commandLine"] = (
						'--path "%s" --scene "%s"' % [abs_project_path, abs_scene_path]
					)

		data["settings"]["executable"] = OS.get_executable_path()
	else:
		print("JSON Parse Error: ", error)
		return

	file.close()  # Ensure the read handle is released before opening in WRITE mode

	file = FileAccess.open(renderdoc_settings_path, FileAccess.WRITE)
	if not file:
		printerr("Error opening settings.cap for writing!")
		return

	file.store_string(json.stringify(data))
	file.close()

	await get_tree().process_frame
	print("Launching RenderDoc.")

	# Always globalize paths before passing them to external processes
	var global_settings_path: String = ProjectSettings.globalize_path(renderdoc_settings_path)
	OS.create_process(get_renderdoc_path(), PackedStringArray([global_settings_path]))


func save_path(path: String) -> void:
	match OS.get_name():
		"Windows":
			renderdoc_path.win_path = path
		"macOS":
			renderdoc_path.osx_path = path
		"Linux", "FreeBSD", "NetBSD", "OpenBSD", "BSD":
			renderdoc_path.x11_path = path
		_:
			printerr("RenderDoc can only be launched from a desktop platform!")
			return

	var dir_err: Error = ensure_user_data_dir()
	if dir_err != OK:
		return

	var error: Error = ResourceSaver.save(renderdoc_path, path_tres)
	if error != OK:
		printerr("Error saving RenderDoc path in renderdoc_path.tres!")
		return

	print("Saved '%s' as the RenderDoc location for the OS %s." % [path, OS.get_name()])
	execute_renderdoc()


func get_renderdoc_path() -> String:
	match OS.get_name():
		"Windows":
			return renderdoc_path.win_path as String
		"macOS":
			return renderdoc_path.osx_path as String
		"Linux", "FreeBSD", "NetBSD", "OpenBSD", "BSD":
			return renderdoc_path.x11_path as String
		_:
			printerr("RenderDoc can only be launched from a desktop platform!")
			return ""


static func ensure_dir_for_file(file_path: String) -> Error:
	var target_dir: String = file_path.get_base_dir()
	var err: Error = DirAccess.make_dir_recursive_absolute(target_dir)
	if err != OK:
		printerr("Failed to create RenderDoc launcher data directory: ", target_dir)
	return err


static func load_or_create_renderdoc_path(target_path: String) -> RenderDocPath:
	if ensure_dir_for_file(target_path) != OK:
		return null

	# Safely check if the file exists without locking the file handle
	if not FileAccess.file_exists(target_path):
		var new_path: RenderDocPath = RenderDocPath.new()
		var error: Error = ResourceSaver.save(new_path, target_path)
		if error != OK:
			return null
		print("Created renderdoc_path.tres.")
		return new_path

	return ResourceLoader.load(target_path) as RenderDocPath


static func ensure_renderdoc_settings_file(
	target_path: String, template_path: String = DEFAULT_SETTINGS_TEMPLATE_PATH
) -> Error:
	var dir_err: Error = ensure_dir_for_file(target_path)
	if dir_err != OK:
		return dir_err

	if not FileAccess.file_exists(target_path):
		if not FileAccess.file_exists(template_path):
			printerr("Default Renderdoc settings not found!")
			return ERR_FILE_NOT_FOUND

		var default_settings_file: FileAccess = FileAccess.open(template_path, FileAccess.READ)
		if not default_settings_file:
			printerr("Failed to open default RenderDoc settings template!")
			return ERR_FILE_CANT_OPEN

		var content: String = default_settings_file.get_as_text()
		default_settings_file.close()

		var renderdoc_settings_file: FileAccess = FileAccess.open(target_path, FileAccess.WRITE)
		if not renderdoc_settings_file:
			return ERR_FILE_CANT_WRITE

		renderdoc_settings_file.store_string(content)
		renderdoc_settings_file.close()

	return OK


func ensure_user_data_dir() -> Error:
	var err: Error = ensure_dir_for_file(path_tres)
	if err != OK:
		return err
	return ensure_dir_for_file(renderdoc_settings_path)


func create_renderdoc_path_tres() -> Error:
	renderdoc_path = load_or_create_renderdoc_path(path_tres)
	return OK if renderdoc_path != null else ERR_FILE_CANT_OPEN


func create_renderdoc_settings() -> Error:
	return ensure_renderdoc_settings_file(renderdoc_settings_path)
