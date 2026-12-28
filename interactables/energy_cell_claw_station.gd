@tool
## Base class for energy cell stations with an articulated claw, rusted steel housing,
## focus-driven floating status label, temporary feedback, and held cell lookup.
class_name EnergyCellClawStation
extends StaticBody3D

# --------------------------------------
# CONSTANTS
# --------------------------------------
## Retracted local Z offset of [member _claw_arm] inside the station bay.
const CLAW_RETRACT_Z: float = 0.05
## Extended local Z offset of [member _claw_arm] when gripping or presenting a cell.
const CLAW_EXTEND_Z: float = 0.24
## Open pincer yaw angle in degrees.
const CLAW_OPEN_DEG: float = 28.0
## Closed pincer yaw angle in degrees when gripping a cell.
const CLAW_GRIP_DEG: float = 6.0
## Sub-mesh names under Model that receive [member rusted_material] overrides.
const STEEL_MESH_NAMES: Array[String] = [
	"Housing",
	"ClawBaseMesh",
	"ClawArmMesh",
	"ClawFingerLMesh",
	"ClawFingerRMesh",
]

# --------------------------------------
# EXPORTS
# --------------------------------------
@export_category("Configuration")
## Angle in degrees to tilt the cell forward when presenting it for grab.
@export var eject_tilt_degrees: float = 30.0

## Half height of the [EnergyCell] used as pivot offset for tilt.
@export var cell_half_height: float = 0.25

## Forward offset in meters when the claw presents a cell to the player.
@export var present_forward_offset: float = 0.20

@export_category("Components")
## Floating [Label3D] displaying instructions and status.
@export var status_label: Label3D

## The [InteractComponent] handling direct player interaction.
@export var interact_comp: InteractComponent

## The [HighlightComponent] managing outline effects on focus.
@export var highlight_comp: HighlightComponent

@export_category("Materials")
## Triplanar horror rusted metal material applied to housing and claw parts.
@export var rusted_material: ShaderMaterial

# --------------------------------------
# PRIVATE VARIABLES
# --------------------------------------
var _claw_tween: Tween = null
var _claw_arm: Node3D = null
var _claw_finger_l: Node3D = null
var _claw_finger_r: Node3D = null
var _feedback_timer: Timer = null


# --------------------------------------
# LIFECYCLE METHODS
# --------------------------------------
## Stops pending feedback timers when leaving the scene tree.
func _exit_tree() -> void:
	if is_instance_valid(_feedback_timer):
		_feedback_timer.stop()


# --------------------------------------
# PRIVATE METHODS
# --------------------------------------
## Returns the log prefix used by shared base handlers. Override in subclasses.
func _get_station_log_prefix() -> String:
	return "EnergyCellClawStation"


## Refreshes [member status_label] text for the station's current state. Override in subclasses.
func _update_label() -> void:
	pass


## Caches shared station components and articulated claw nodes from the imported model.
func _cache_claw_station_nodes() -> void:
	if Engine.is_editor_hint():
		return

	if not is_instance_valid(status_label):
		status_label = get_node_or_null("StatusLabel") as Label3D
	if not is_instance_valid(interact_comp):
		interact_comp = get_node_or_null("InteractComponent") as InteractComponent
	if not is_instance_valid(highlight_comp):
		highlight_comp = get_node_or_null("HighlightComponent") as HighlightComponent

	var model: Node = get_node_or_null("Model")
	if not is_instance_valid(model):
		return

	_claw_arm = model.find_child("ClawArm", true, false) as Node3D
	_claw_finger_l = model.find_child("ClawFingerL", true, false) as Node3D
	_claw_finger_r = model.find_child("ClawFingerR", true, false) as Node3D


## Applies [member rusted_material] overrides to the five shared steel housing and claw meshes.
func _apply_rusted_steel_materials() -> void:
	if Engine.is_editor_hint():
		return

	var model: Node = get_node_or_null("Model")
	if not is_instance_valid(model) or not is_instance_valid(rusted_material):
		return

	for mesh_name: String in STEEL_MESH_NAMES:
		var mi: MeshInstance3D = model.find_child(mesh_name, true, false) as MeshInstance3D
		if is_instance_valid(mi):
			mi.set_surface_override_material(0, rusted_material)


## Connects interaction focus signals to show and hide [member status_label].
func _bind_focus_signals() -> void:
	if Engine.is_editor_hint():
		return

	if is_instance_valid(interact_comp):
		Utilities.safe_connect(interact_comp.focused, _on_focus_gained)
		Utilities.safe_connect(interact_comp.unfocused, _on_focus_lost)


## Animates the claw reaching out, gripping [param cell], pulling it into the bay, and releasing.
func _animate_claw_pull_in(
	cell: EnergyCell, target_pos: Vector3, target_quat: Quaternion, on_complete: Callable
) -> void:
	if Engine.is_editor_hint():
		return

	_claw_tween = Utilities.reset_tween(self, _claw_tween)
	if is_instance_valid(_claw_arm):
		_claw_tween.tween_property(_claw_arm, "position:z", CLAW_EXTEND_Z, 0.14)
		_claw_tween.parallel().tween_property(_claw_arm, "rotation_degrees:x", 0.0, 0.14)
	if is_instance_valid(_claw_finger_l) and is_instance_valid(_claw_finger_r):
		_claw_tween.parallel().tween_property(
			_claw_finger_l, "rotation_degrees:y", -CLAW_OPEN_DEG, 0.12
		)
		_claw_tween.parallel().tween_property(
			_claw_finger_r, "rotation_degrees:y", CLAW_OPEN_DEG, 0.12
		)

	if is_instance_valid(_claw_finger_l) and is_instance_valid(_claw_finger_r):
		_claw_tween.tween_property(_claw_finger_l, "rotation_degrees:y", CLAW_GRIP_DEG, 0.12)
		_claw_tween.parallel().tween_property(
			_claw_finger_r, "rotation_degrees:y", -CLAW_GRIP_DEG, 0.12
		)

	(
		_claw_tween
		. tween_property(cell, "global_position", target_pos, 0.34)
		. set_trans(Tween.TRANS_QUAD)
		. set_ease(Tween.EASE_OUT)
	)
	(
		_claw_tween
		. parallel()
		. tween_property(cell, "quaternion", target_quat, 0.34)
		. set_trans(Tween.TRANS_QUAD)
		. set_ease(Tween.EASE_OUT)
	)
	if is_instance_valid(_claw_arm):
		(
			_claw_tween
			. parallel()
			. tween_property(_claw_arm, "position:z", CLAW_RETRACT_Z, 0.34)
			. set_trans(Tween.TRANS_QUAD)
			. set_ease(Tween.EASE_OUT)
		)

	if is_instance_valid(_claw_finger_l) and is_instance_valid(_claw_finger_r):
		_claw_tween.tween_property(_claw_finger_l, "rotation_degrees:y", -CLAW_OPEN_DEG, 0.12)
		_claw_tween.parallel().tween_property(
			_claw_finger_r, "rotation_degrees:y", CLAW_OPEN_DEG, 0.12
		)

	if on_complete.is_valid():
		_claw_tween.tween_callback(on_complete)


## Computes bottom-pivot tilt and animates the claw gripping and presenting [param cell] outward.
func _animate_claw_present(
	cell: EnergyCell, base_pos: Vector3, base_basis: Basis, on_complete: Callable
) -> void:
	if Engine.is_editor_hint():
		return

	var tilt_rot: Basis = Basis(Vector3.RIGHT, deg_to_rad(eject_tilt_degrees))
	var tilted_basis: Basis = (base_basis * tilt_rot).orthonormalized()
	var tilted_quat: Quaternion = tilted_basis.get_rotation_quaternion()
	var bottom_pivot: Vector3 = base_pos - (base_basis.y * cell_half_height)
	var tilted_pos: Vector3 = (
		bottom_pivot + (tilted_basis.y * cell_half_height) + (base_basis.z * present_forward_offset)
	)

	_claw_tween = Utilities.reset_tween(self, _claw_tween)
	if is_instance_valid(_claw_finger_l) and is_instance_valid(_claw_finger_r):
		_claw_tween.tween_property(_claw_finger_l, "rotation_degrees:y", CLAW_GRIP_DEG, 0.12)
		_claw_tween.parallel().tween_property(
			_claw_finger_r, "rotation_degrees:y", -CLAW_GRIP_DEG, 0.12
		)

	(
		_claw_tween
		. tween_property(cell, "global_position", tilted_pos, 0.36)
		. set_trans(Tween.TRANS_BACK)
		. set_ease(Tween.EASE_OUT)
	)
	(
		_claw_tween
		. parallel()
		. tween_property(cell, "quaternion", tilted_quat, 0.36)
		. set_trans(Tween.TRANS_BACK)
		. set_ease(Tween.EASE_OUT)
	)
	if is_instance_valid(_claw_arm):
		(
			_claw_tween
			. parallel()
			. tween_property(_claw_arm, "position:z", CLAW_EXTEND_Z, 0.36)
			. set_trans(Tween.TRANS_BACK)
			. set_ease(Tween.EASE_OUT)
		)
		(
			_claw_tween
			. parallel()
			. tween_property(_claw_arm, "rotation_degrees:x", 18.0, 0.36)
			. set_trans(Tween.TRANS_BACK)
			. set_ease(Tween.EASE_OUT)
		)

	if is_instance_valid(_claw_finger_l) and is_instance_valid(_claw_finger_r):
		_claw_tween.tween_property(_claw_finger_l, "rotation_degrees:y", -CLAW_OPEN_DEG, 0.12)
		_claw_tween.parallel().tween_property(
			_claw_finger_r, "rotation_degrees:y", CLAW_OPEN_DEG, 0.12
		)

	if on_complete.is_valid():
		_claw_tween.tween_callback(on_complete)


## Retracts the claw back into the station housing to its rest pose.
func _retract_claw_to_rest() -> void:
	if Engine.is_editor_hint():
		return

	_claw_tween = Utilities.reset_tween(self, _claw_tween)
	if is_instance_valid(_claw_arm):
		(
			_claw_tween
			. tween_property(_claw_arm, "position:z", CLAW_RETRACT_Z, 0.25)
			. set_trans(Tween.TRANS_QUAD)
			. set_ease(Tween.EASE_OUT)
		)
		(
			_claw_tween
			. parallel()
			. tween_property(_claw_arm, "rotation_degrees:x", 0.0, 0.25)
			. set_trans(Tween.TRANS_QUAD)
			. set_ease(Tween.EASE_OUT)
		)
	if is_instance_valid(_claw_finger_l) and is_instance_valid(_claw_finger_r):
		_claw_tween.parallel().tween_property(_claw_finger_l, "rotation_degrees:y", 0.0, 0.25)
		_claw_tween.parallel().tween_property(_claw_finger_r, "rotation_degrees:y", 0.0, 0.25)


## Reveals floating label when focused by player crosshair.
func _on_focus_gained() -> void:
	if Engine.is_editor_hint():
		return

	print("%s: Focus gained. Showing status label." % _get_station_log_prefix())
	if is_instance_valid(status_label):
		status_label.show()


## Hides floating label when player crosshair turns away.
func _on_focus_lost() -> void:
	if Engine.is_editor_hint():
		return

	print("%s: Focus lost. Hiding status label." % _get_station_log_prefix())
	if is_instance_valid(status_label):
		status_label.hide()


## Displays temporary feedback on the floating label before restoring default text.
func _show_feedback(msg: String) -> void:
	if Engine.is_editor_hint() or not is_inside_tree() or is_queued_for_deletion():
		return

	if not is_instance_valid(status_label):
		return
	status_label.text = msg
	status_label.show()
	var timer: Timer = _ensure_feedback_timer()
	timer.start(2.0)


## Lazily creates and attaches the one-shot child [Timer] used for temporary feedback.
func _ensure_feedback_timer() -> Timer:
	if not is_instance_valid(_feedback_timer):
		_feedback_timer = Timer.new()
		_feedback_timer.name = "FeedbackTimer"
		_feedback_timer.one_shot = true
		_feedback_timer.process_mode = Node.PROCESS_MODE_ALWAYS
		add_child(_feedback_timer)
		Utilities.safe_connect(_feedback_timer.timeout, _on_feedback_timeout)
	return _feedback_timer


## Restores default label text and hides the label if unfocused after feedback expires.
func _on_feedback_timeout() -> void:
	if not is_inside_tree() or is_queued_for_deletion():
		return
	_update_label()
	if (
		is_instance_valid(interact_comp)
		and not interact_comp.is_currently_focused
		and is_instance_valid(status_label)
	):
		status_label.hide()


## Finds an [EnergyCell] held by the specified player character.
func _find_held_cell(character: CharacterBody3D) -> EnergyCell:
	if Engine.is_editor_hint():
		return null

	print("Searching for held EnergyCell on character: ", character.name)
	var held_prop: Variant = character.get("held_object")
	if is_instance_valid(held_prop) and held_prop is EnergyCell:
		var held_cell: EnergyCell = held_prop as EnergyCell
		return held_cell

	var tree: SceneTree = get_tree()
	if not tree or not is_instance_valid(tree.root):
		return null

	var pickables: Array[Node] = NodeQuery.find_children_in_group(tree.root, &"pickable_objects")
	for node: Node in pickables:
		if node is EnergyCell:
			var cell: EnergyCell = node as EnergyCell
			if cell.holder == character:
				return cell

	return null
