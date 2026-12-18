## Draining water tank test block that lowers its water level to the lowest bullet impact height.
extends StaticBody3D

## Target normalized Y scale matching the lowest bullet hole height.
var target_scale_y: float = 1.0

## Vertical scale reduction rate per second while draining.
var drain_speed: float = 0.5

## Child wrapper scaling the visual water volume along Y.
@onready var water_wrapper: Node3D = $WaterWrapper


## Disables idle per-frame processing until shot.
func _ready() -> void:
	assert(is_instance_valid(water_wrapper), "water_cube_test requires WaterWrapper child.")
	set_process(false)
	set_physics_process(false)


## Smoothly lowers [member water_wrapper] Y scale toward [member target_scale_y] and sleeps on snap.
func _process(delta: float) -> void:
	if water_wrapper.scale.y > target_scale_y:
		water_wrapper.scale.y -= drain_speed * delta

		if water_wrapper.scale.y <= target_scale_y:
			water_wrapper.scale.y = target_scale_y
			set_process(false)

			if target_scale_y <= 0.0:
				queue_free()
	else:
		set_process(false)


## Lowers [member target_scale_y] to the local Y height of [param hit_pos] and wakes draining.
func leak_at(hit_pos: Vector3) -> void:
	var local_hit: Vector3 = to_local(hit_pos)
	var new_scale: float = local_hit.y

	if new_scale <= 0.05:
		new_scale = 0.0
		print("Fatal hit! Draining completely.")

	if new_scale < target_scale_y and new_scale >= 0.0:
		target_scale_y = new_scale
		set_process(true)
		print("Water draining down to height: ", target_scale_y)
