@tool
extends EditorPlugin

const DOCK_TITLE: String = "Sunshine Clouds"

var dock: CloudsEditorController = null
var _dock_container: EditorDock = null

func _handles(object: Object) -> bool:
	return object is SunshineCloudsDriverGD

func _forward_3d_gui_input(viewport_camera: Camera3D, event: InputEvent) -> int:
	if not is_instance_valid(dock) or dock.currentDrawMode == CloudsEditorController.DRAWINGMODE.none:
		return EditorPlugin.AFTER_GUI_INPUT_PASS
	
	if (Input.is_key_pressed(KEY_ESCAPE)):
		dock.DrawModeCancel()
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	
	if (Input.is_key_pressed(KEY_CTRL)):
		dock.SetDrawInvert(true)
	else:
		dock.SetDrawInvert(false)
	
	if event is InputEventMouse:
		dock.IterateCursorLocation(viewport_camera, event)
	
	if (event is InputEventMouseButton):
		if (event.button_index == MOUSE_BUTTON_LEFT):
			if event.is_pressed():
				dock.BeginCursorDraw()
				Input.mouse_mode = Input.MOUSE_MODE_CONFINED_HIDDEN
				return EditorPlugin.AFTER_GUI_INPUT_STOP
			elif dock.drawingCurrently:
				dock.EndCursorDraw()
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		elif !Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
			if (event.button_index == MOUSE_BUTTON_WHEEL_UP):
				dock.ScaleDrawingCircleUp()
				return EditorPlugin.AFTER_GUI_INPUT_STOP
			elif (event.button_index == MOUSE_BUTTON_WHEEL_DOWN):
				dock.ScaleDrawingCircleDown()
				return EditorPlugin.AFTER_GUI_INPUT_STOP
	
	return EditorPlugin.AFTER_GUI_INPUT_PASS

func _enter_tree() -> void:
	dock = preload("res://addons/SunshineClouds2/Dock/CloudsEditorDock.tscn").instantiate() as CloudsEditorController
	_dock_container = EditorDock.new()
	_dock_container.title = DOCK_TITLE
	_dock_container.default_slot = EditorDock.DOCK_SLOT_LEFT_UR
	_dock_container.available_layouts = (
		EditorDock.DOCK_LAYOUT_VERTICAL | EditorDock.DOCK_LAYOUT_FLOATING
	)
	_dock_container.add_child(dock)
	add_dock(_dock_container)
	
	scene_changed.connect(dock.SceneChanged)
	dock.call_deferred(&"InitialSceneLoad")
	set_input_event_forwarding_always_enabled()


func _exit_tree() -> void:
	if is_instance_valid(dock) and scene_changed.is_connected(dock.SceneChanged):
		scene_changed.disconnect(dock.SceneChanged)
	
	if is_instance_valid(_dock_container):
		remove_dock(_dock_container)
		_dock_container.queue_free()
		_dock_container = null
	elif is_instance_valid(dock):
		dock.queue_free()
	dock = null
