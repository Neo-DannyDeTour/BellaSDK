## World ammunition crate replenishing matching player weapon reserves on interaction.
class_name AmmoBox
extends Node3D

# --------------------------------------
# ENUMS
# --------------------------------------
## Supported ammunition archetypes supplied by an [AmmoBox] pickup.
enum AmmoArchetype { REVOLVER, SHOTGUN }

# --------------------------------------
# EXPORTS
# --------------------------------------
## Archetype determining which weapon ammo category this crate replenishes.
@export var ammo_type: AmmoArchetype = AmmoArchetype.REVOLVER:
	set(value):
		ammo_type = value
		_update_resolved_ammo_id()

## Number of rounds granted to matching inventory weapons upon pickup.
@export var ammo_amount: int = 6

## Floating 3D prompt label displayed when the player focuses on this crate.
@export var label: Label3D

# --------------------------------------
# PRIVATE VARIABLES
# --------------------------------------
## StringName identifier resolved from [member ammo_type] for inventory lookup.
var _resolved_ammo_id: StringName = &"revolver"

## Cached interaction component attached under StaticBody3D when present.
var _interact_comp: InteractComponent = null


# --------------------------------------
# LIFECYCLE METHODS
# --------------------------------------
## Synchronizes resolved ammo ID, hides prompt label, and wires interaction signals.
func _ready() -> void:
	set_process(false)
	set_physics_process(false)
	_update_resolved_ammo_id()

	if not is_instance_valid(label):
		label = get_node_or_null("Label3D") as Label3D
	if is_instance_valid(label):
		label.hide()

	_interact_comp = get_node_or_null("StaticBody3D/InteractComponent") as InteractComponent
	if is_instance_valid(_interact_comp):
		Utilities.safe_connect(_interact_comp.focused, _on_interact_focused)
		Utilities.safe_connect(_interact_comp.unfocused, _on_interact_unfocused)
		Utilities.safe_connect(_interact_comp.interacted, _on_interact_component_interacted)


# --------------------------------------
# PRIVATE METHODS
# --------------------------------------
## Updates [member _resolved_ammo_id] to match the active [member ammo_type] enum value.
func _update_resolved_ammo_id() -> void:
	if ammo_type == AmmoArchetype.SHOTGUN:
		_resolved_ammo_id = &"shotgun"
	else:
		_resolved_ammo_id = &"revolver"


## Displays the interaction prompt label when targeted by the player scanner.
func _on_interact_focused() -> void:
	if is_instance_valid(label):
		label.visible = true


## Hides the interaction prompt label when no longer targeted.
func _on_interact_unfocused() -> void:
	if is_instance_valid(label):
		label.visible = false


## Replenishes matching reserve ammo in [param player_body]'s inventory and consumes the crate.
func _on_interact_component_interacted(player_body: Node) -> void:
	if not is_instance_valid(player_body):
		return

	var inv: WeaponInventoryComponent = (
		player_body.get_node_or_null("WeaponInventoryComponent") as WeaponInventoryComponent
	)
	if is_instance_valid(inv):
		inv.add_ammo(_resolved_ammo_id, ammo_amount)
	queue_free()
