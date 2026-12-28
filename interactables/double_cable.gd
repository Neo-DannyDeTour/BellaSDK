@tool
## Root controller exposing per-instance cable settings directly on DoubleCable without editables.
class_name DoubleCable
extends Node3D

@export_category("Cable Settings")
## Maximum cable length in meters for this DoubleCable instance.
@export_range(0.5, 30.0, 0.25) var cable_length_meters: float = 3.0:
	set(value):
		cable_length_meters = maxf(0.5, value)
		_apply_settings()

## Visual thickness radius of the seamless cable tube in meters.
@export_range(0.01, 0.2, 0.005) var thickness: float = 0.020:
	set(value):
		thickness = clampf(value, 0.01, 0.2)
		_apply_settings()

## Base unpowered color of the cable.
@export var cable_color: Color = Color(0.1, 0.1, 0.1):
	set(value):
		cable_color = value
		_apply_settings()

## Optional custom material overriding the procedural cable material.
@export var cable_material: Material:
	set(value):
		cable_material = value
		_apply_settings()

## Initial local offset of Plug_B relative to this DoubleCable origin.
@export var plug_b_offset: Vector3 = Vector3(2.0, 0.0, 0.0):
	set(value):
		plug_b_offset = value
		if Engine.is_editor_hint():
			_apply_plug_offset()

@export_category("Editor Debug")
## Shows a translucent reach sphere in the editor visualizing [member cable_length_meters].
@export var show_length_area: bool = false:
	set(value):
		show_length_area = value
		_apply_settings()

## Child [TetheredPlug] A endpoint.
@onready var plug_a: TetheredPlug = get_node_or_null("Plug_A") as TetheredPlug

## Child [TetheredPlug] B endpoint.
@onready var plug_b: TetheredPlug = get_node_or_null("Plug_B") as TetheredPlug

## Child [PhysicsCable3D] connecting both plugs.
@onready var physics_cable: PhysicsCable3D = get_node_or_null("PhysicsCable") as PhysicsCable3D


## Applies exported per-instance settings immediately on ready.
func _ready() -> void:
	_apply_plug_offset()
	_apply_settings()


## Synchronizes exported settings down to the child [PhysicsCable3D] and both plugs.
func _apply_settings() -> void:
	if not is_inside_tree():
		return
	var cable: PhysicsCable3D = (
		physics_cable if is_instance_valid(physics_cable) else get_node_or_null("PhysicsCable")
		as PhysicsCable3D
	)
	if is_instance_valid(cable):
		cable.cable_length_meters = cable_length_meters
		cable.thickness = thickness
		cable.cable_color = cable_color
		cable.cable_material = cable_material
		cable.show_debug_sphere = show_length_area

	var pa: TetheredPlug = (
		plug_a if is_instance_valid(plug_a) else get_node_or_null("Plug_A") as TetheredPlug
	)
	var pb: TetheredPlug = (
		plug_b if is_instance_valid(plug_b) else get_node_or_null("Plug_B") as TetheredPlug
	)
	if is_instance_valid(pa):
		pa.max_cable_length = cable_length_meters
	if is_instance_valid(pb):
		pb.max_cable_length = cable_length_meters


## Places Plug_B at [member plug_b_offset] without requiring Editable Children.
func _apply_plug_offset() -> void:
	if not is_inside_tree():
		return
	var pb: Node3D = plug_b if is_instance_valid(plug_b) else get_node_or_null("Plug_B") as Node3D
	if is_instance_valid(pb):
		pb.position = plug_b_offset
