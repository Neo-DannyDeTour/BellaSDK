# class_name IndustrialTable
## Static environment industrial workbench table prop with compound collisions.
extends StaticBody3D

@onready var _mesh_instance: MeshInstance3D = $Model/IndustrialTableMesh as MeshInstance3D


## Disables per-frame processing and locks environment render and physics layers.
func _ready() -> void:
	set_process(false)
	set_physics_process(false)

	assert(_mesh_instance != null, "Model/IndustrialTableMesh child missing.")
	assert(get_child_count() >= 6, "Expected Model + 5 compound collision shapes.")

	collision_layer = CollisionLayers.MASK_ENVIRONMENT
	collision_mask = CollisionLayers.MASK_NONE
	_mesh_instance.layers = CollisionLayers.RENDER_MASK_ENVIRONMENT
