## Industrial ventilator status neon plaque toggling between ON (green) and OFF (red).
class_name VentilatorNeonPlaque
extends StaticBody3D

## Emitted whenever the plaque ventilator state changes.
signal state_changed(is_on: bool)

## Base asset folder containing ventilator neon plaque materials.
const PLAQUE_ASSET_DIR: String = "res://assets/models/ventilator_neon_plaque/"
## Resource path to the default glowing ON material created by prop pipeline.
const DEFAULT_ON_MAT_PATH: String = PLAQUE_ASSET_DIR + "mat_plaque_on.tres"
## Resource path to the default OFF material created by prop pipeline.
const DEFAULT_OFF_MAT_PATH: String = PLAQUE_ASSET_DIR + "mat_plaque_off.tres"

@export_group("Plaque State & Materials")
## Initial and current ventilator active state.
@export var is_ventilator_on: bool = true:
	set(value):
		is_ventilator_on = value
		if is_inside_tree():
			_apply_visual_state()

## Material applied to [member sign_face] when ventilator is ON (bright green).
@export var on_material: Material = null

## Material applied to [member sign_face] when ventilator is OFF (crimson red).
@export var off_material: Material = null

@export_group("Node References & Lighting")
## Recessed [MeshInstance3D] displaying the ON/OFF plaque face.
@export var sign_face: MeshInstance3D = null

## Nearby [OmniLight3D] illuminating surrounding tunnel surfaces.
@export var glow_light: OmniLight3D = null

## Light color emitted when ventilator is ON.
@export var on_light_color: Color = Color(0.15, 0.95, 0.35, 1.0)

## Light color emitted when ventilator is OFF.
@export var off_light_color: Color = Color(1.0, 0.15, 0.1, 1.0)

## Light energy emitted when ventilator is ON.
@export var on_light_energy: float = 1.6

## Light energy emitted when ventilator is OFF.
@export var off_light_energy: float = 0.6


## Resolves sign mesh, glow light, and default plaque materials, then applies initial state.
func _ready() -> void:
	set_process(false)
	set_physics_process(false)
	_resolve_nodes()
	_resolve_default_materials()
	_apply_visual_state()


## Sets plaque state to ON ([param active] = true) or OFF ([param active] = false).
func set_ventilator_on(active: bool) -> void:
	if is_ventilator_on == active:
		_apply_visual_state()
		return
	print("VentilatorNeonPlaque: ", name, " state -> ", "ON" if active else "OFF")
	is_ventilator_on = active
	_apply_visual_state()
	state_changed.emit(is_ventilator_on)


## Switches the plaque to ON state (bright green).
func power_on() -> void:
	set_ventilator_on(true)


## Switches the plaque to OFF state (crimson red).
func power_off() -> void:
	set_ventilator_on(false)


## Locates [member sign_face] and [member glow_light] inside the scene hierarchy.
func _resolve_nodes() -> void:
	if not is_instance_valid(sign_face):
		var found_face: Node = find_child("SignFace", true, false)
		if found_face is MeshInstance3D:
			sign_face = found_face as MeshInstance3D
	if not is_instance_valid(glow_light):
		var direct_light: Node = get_node_or_null("GlowLight")
		if direct_light is OmniLight3D:
			glow_light = direct_light as OmniLight3D
		else:
			var found_light: Node = find_child("GlowLight", true, false)
			if found_light is OmniLight3D:
				glow_light = found_light as OmniLight3D


## Loads disk materials if available or synthesizes clean fallback materials for tests.
func _resolve_default_materials() -> void:
	if on_material == null:
		if ResourceLoader.exists(DEFAULT_ON_MAT_PATH):
			var loaded_on: Resource = ResourceLoader.load(DEFAULT_ON_MAT_PATH)
			if loaded_on is Material:
				on_material = loaded_on as Material
		if on_material == null:
			on_material = _make_fallback_material(on_light_color, 2.2)

	if off_material == null:
		if ResourceLoader.exists(DEFAULT_OFF_MAT_PATH):
			var loaded_off: Resource = ResourceLoader.load(DEFAULT_OFF_MAT_PATH)
			if loaded_off is Material:
				off_material = loaded_off as Material
		if off_material == null:
			off_material = _make_fallback_material(off_light_color, 0.9)


## Creates a simple emissive [StandardMaterial3D] fallback when `.tres` assets are absent.
func _make_fallback_material(color: Color, energy: float) -> StandardMaterial3D:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = color
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = energy
	return mat


## Swaps [member sign_face] material and updates [member glow_light] color/energy.
func _apply_visual_state() -> void:
	var active_mat: Material = on_material if is_ventilator_on else off_material
	if is_instance_valid(sign_face) and active_mat != null:
		sign_face.material_override = active_mat

	if is_instance_valid(glow_light):
		glow_light.light_color = on_light_color if is_ventilator_on else off_light_color
		glow_light.light_energy = on_light_energy if is_ventilator_on else off_light_energy
