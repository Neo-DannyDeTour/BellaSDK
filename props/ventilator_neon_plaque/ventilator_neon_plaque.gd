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
## Node name used when auto-creating the persistent state indicator badge.
const STATE_INDICATOR_NODE_NAME: String = StateIndicatorBadge.DEFAULT_NODE_NAME
## Persistent non-color symbol text displayed when ventilator is ON with fallback material.
const STATE_TEXT_ON: String = "[+] VENT ON"
## Persistent non-color symbol text displayed when ventilator is OFF with fallback material.
const STATE_TEXT_OFF: String = "[X] VENT OFF"
## Default local offset placing the persistent badge above the recessed neon lightbox.
const STATE_BADGE_OFFSET: Vector3 = Vector3(0.0, 1.38, 0.16)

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

## Persistent high-contrast label displaying ON/OFF symbols when fallback materials are active.
@export var state_indicator_label: Label3D = null


## Resolves sign mesh, glow light, and default plaque materials, then applies initial state.
func _ready() -> void:
	set_process(false)
	set_physics_process(false)
	_resolve_nodes()
	_resolve_default_materials()
	_ensure_state_indicator_label()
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


## Loads disk materials if available or synthesizes clean fallback materials via [AssetResolver].
func _resolve_default_materials() -> void:
	if on_material == null:
		on_material = (
			AssetResolver
			. get_material(
				DEFAULT_ON_MAT_PATH,
				&"props_materials",
				on_light_color,
				0.0,
				0.7,
				on_light_color,
				2.2,
			)
		)

	if off_material == null:
		off_material = (
			AssetResolver
			. get_material(
				DEFAULT_OFF_MAT_PATH,
				&"props_materials",
				off_light_color,
				0.0,
				0.7,
				off_light_color,
				0.9,
			)
		)


## Swaps [member sign_face] material and updates [member glow_light] color/energy.
func _apply_visual_state() -> void:
	var active_mat: Material = on_material if is_ventilator_on else off_material
	if is_instance_valid(sign_face) and active_mat != null:
		sign_face.material_override = active_mat

	if is_instance_valid(glow_light):
		glow_light.light_color = on_light_color if is_ventilator_on else off_light_color
		glow_light.light_energy = on_light_energy if is_ventilator_on else off_light_energy

	_update_state_indicator(active_mat)


## Resolves or creates the persistent non-color state indicator badge.
func _ensure_state_indicator_label() -> void:
	state_indicator_label = StateIndicatorBadge.ensure_on(
		self, state_indicator_label, STATE_BADGE_OFFSET, STATE_INDICATOR_NODE_NAME
	)


## Returns true when [param mat] lacks baked text textures and relies on solid fallback color.
func _is_fallback_material(mat: Material) -> bool:
	if mat == null:
		return true
	if mat is StandardMaterial3D:
		var std_mat: StandardMaterial3D = mat as StandardMaterial3D
		return std_mat.albedo_texture == null and std_mat.emission_texture == null
	return false


## Updates the fallback text badge so ON/OFF state stays readable without baked textures.
func _update_state_indicator(active_mat: Material) -> void:
	var show_badge: bool = _is_fallback_material(active_mat)
	var symbol_text: String = STATE_TEXT_ON if is_ventilator_on else STATE_TEXT_OFF
	StateIndicatorBadge.update_label(state_indicator_label, symbol_text, show_badge)
