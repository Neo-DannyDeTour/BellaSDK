## Multi-pellet pump-action shotgun extending [HitscanWeapon] with spread configuration.
class_name Shotgun
extends HitscanWeapon


# --------------------------------------
# LIFECYCLE METHODS
# --------------------------------------
## Initializes shotgun archetype defaults before scene tree entry.
func _init() -> void:
	weapon_tag = "shotgun"
	ammo_type = &"shotgun"
	default_slot = 3
	projectile_count = 8
	spread_angle = 4.0
	damage_per_shot = 10
	fire_rate = 1.0
	ammo_capacity = 6
	current_ammo = 6
	reserve_ammo = 6
