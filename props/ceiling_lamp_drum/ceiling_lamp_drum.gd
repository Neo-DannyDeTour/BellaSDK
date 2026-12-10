@tool
## Fluted industrial-gothic ceiling drum lamp with toggleable emissive glass and OmniLight3D.
class_name CeilingLampDrum
extends StaticBody3D

## Warm amber albedo color for the fluted upper shade when lit.
const SHADE_ALBEDO_LIT: Color = Color(0.76, 0.56, 0.42, 1.0)
## Muted dusty brown albedo color for the fluted upper shade when turned off.
const SHADE_ALBEDO_OFF: Color = Color(0.28, 0.24, 0.21, 1.0)
## Warm amber emission color for the fluted upper shade.
const SHADE_EMISSION_LIT: Color = Color(1.0, 0.68, 0.38, 1.0)
## Warm cream albedo color for the bottom frosted diffuser when lit.
const DIFFUSER_ALBEDO_LIT: Color = Color(0.94, 0.90, 0.80, 1.0)
## Dim frosted glass albedo color for the bottom diffuser when turned off.
const DIFFUSER_ALBEDO_OFF: Color = Color(0.32, 0.33, 0.31, 1.0)
## Warm cream emission color for the bottom frosted diffuser.
const DIFFUSER_EMISSION_LIT: Color = Color(1.0, 0.92, 0.74, 1.0)

## Controls whether the drum shade, diffuser glass, and OmniLight3D are illuminated.
@export var is_lit: bool = true:
	set(value):
		is_lit = value
		if is_inside_tree():
			_apply_lit_state()

## Cached fluted shade mesh inside the imported GLB model.
@onready var _shade_mesh: MeshInstance3D = get_node_or_null("Model/ceiling_lamp_drum_shade")
## Cached bottom diffuser mesh inside the imported GLB model.
@onready var _diffuser_mesh: MeshInstance3D = get_node_or_null("Model/ceiling_lamp_drum_diffuser")
## Cached downward warm point light.
@onready var _omni_light: OmniLight3D = get_node_or_null("OmniLight3D")


## Disables per-frame processing and synchronizes initial lit/unlit visuals.
func _ready() -> void:
	set_process(false)
	set_physics_process(false)
	_apply_lit_state()


## Updates emissive material overrides on shade/diffuser meshes and toggles [OmniLight3D].
func _apply_lit_state() -> void:
	if is_instance_valid(_omni_light):
		_omni_light.visible = is_lit

	if is_instance_valid(_shade_mesh):
		var shade_mat: StandardMaterial3D = StandardMaterial3D.new()
		shade_mat.albedo_color = SHADE_ALBEDO_LIT if is_lit else SHADE_ALBEDO_OFF
		shade_mat.roughness = 0.52
		shade_mat.emission_enabled = is_lit
		shade_mat.emission = SHADE_EMISSION_LIT
		shade_mat.emission_energy_multiplier = 1.4 if is_lit else 0.0
		_shade_mesh.material_override = shade_mat

	if is_instance_valid(_diffuser_mesh):
		var diff_mat: StandardMaterial3D = StandardMaterial3D.new()
		diff_mat.albedo_color = DIFFUSER_ALBEDO_LIT if is_lit else DIFFUSER_ALBEDO_OFF
		diff_mat.roughness = 0.28
		diff_mat.emission_enabled = is_lit
		diff_mat.emission = DIFFUSER_EMISSION_LIT
		diff_mat.emission_energy_multiplier = 2.2 if is_lit else 0.0
		_diffuser_mesh.material_override = diff_mat
