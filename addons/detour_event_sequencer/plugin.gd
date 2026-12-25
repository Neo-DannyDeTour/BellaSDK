## Editor plugin registering [EventSequencerDock] and [EventSequencerGizmoPlugin].
@tool
extends EditorPlugin

## Title displayed on the bottom panel tab.
const PANEL_TITLE: String = "Event Sequence"

## Active dock instance managed by this plugin.
var dock_instance: EventSequencerDock = null

## Editor dock container hosting [member dock_instance] in the bottom panel.
var _dock_container: EditorDock = null

## Active 3D gizmo plugin rendering connection arrows.
var gizmo_plugin: EventSequencerGizmoPlugin = null


## Instantiates and registers the dock container and 3D gizmo when plugin enters tree.
func _enter_tree() -> void:
	print("EventSequencerPlugin: Entering tree.")
	dock_instance = EventSequencerDock.new()
	dock_instance.set_undo_redo(get_undo_redo())
	_dock_container = EditorDock.new()
	_dock_container.title = PANEL_TITLE
	_dock_container.default_slot = EditorDock.DOCK_SLOT_BOTTOM
	_dock_container.available_layouts = (
		EditorDock.DOCK_LAYOUT_HORIZONTAL | EditorDock.DOCK_LAYOUT_FLOATING
	)
	_dock_container.transient = true
	_dock_container.global = false
	_dock_container.add_child(dock_instance)
	add_dock(_dock_container)

	gizmo_plugin = EventSequencerGizmoPlugin.new()
	dock_instance.set_gizmo_plugin(gizmo_plugin)
	add_node_3d_gizmo_plugin(gizmo_plugin)


## Removes and frees the dock container and 3D gizmo when plugin exits tree.
func _exit_tree() -> void:
	print("EventSequencerPlugin: Exiting tree.")
	if is_instance_valid(gizmo_plugin):
		remove_node_3d_gizmo_plugin(gizmo_plugin)
		gizmo_plugin = null

	if is_instance_valid(dock_instance):
		dock_instance.set_gizmo_plugin(null)
		dock_instance.set_undo_redo(null)
	if is_instance_valid(_dock_container):
		remove_dock(_dock_container)
		_dock_container.queue_free()
		_dock_container = null
	elif is_instance_valid(dock_instance):
		dock_instance.queue_free()
	dock_instance = null


## Returns true when [param object] is a [Node3D] (trigger or potential link target).
func _handles(object: Object) -> bool:
	return object is Node3D


## Passes selected trigger or target [Node3D] to [member dock_instance] and refreshes gizmos.
func _edit(object: Object) -> void:
	if not is_instance_valid(dock_instance):
		return
	if object is EventSequenceTrigger:
		var trigger: EventSequenceTrigger = object as EventSequenceTrigger
		dock_instance.inspect_trigger(trigger)
		trigger.update_gizmos()
	elif object is Node3D:
		var node_3d: Node3D = object as Node3D
		dock_instance.inspect_node(node_3d)
	else:
		dock_instance.inspect_node(null)


## Shows the dock when selecting an [EventSequenceTrigger] or node with incoming links.
func _make_visible(visible: bool) -> void:
	if not is_instance_valid(_dock_container):
		return
	if visible:
		if not is_instance_valid(dock_instance) or dock_instance.should_auto_show():
			_dock_container.make_visible()
	elif _dock_container.is_visible_in_tree():
		_dock_container.close()
