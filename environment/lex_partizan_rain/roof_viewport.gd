@tool
## Synchronizes [SubViewport] [member SubViewport.world_3d] with the parent [Viewport]
## and isolates the roof occlusion camera from heavy GI, fog, and post-process passes.
extends SubViewport

## Group tag excluding roof occlusion [SubViewport] from global video overrides.
const GROUP_IGNORE_SETTINGS: StringName = &"ignore_global_video_settings"


## Assigns parent [World3D], applies stripped environment limits, and disables frame polling.
func _ready() -> void:
	set_process(false)
	set_physics_process(false)
	if not is_in_group(GROUP_IGNORE_SETTINGS):
		add_to_group(GROUP_IGNORE_SETTINGS)

	positional_shadow_atlas_size = 0
	msaa_3d = Viewport.MSAA_DISABLED
	screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	use_taa = false
	use_debanding = false

	var roof_cam: Camera3D = get_node_or_null("roof_camera") as Camera3D
	if is_instance_valid(roof_cam):
		if not roof_cam.is_in_group(GROUP_IGNORE_SETTINGS):
			roof_cam.add_to_group(GROUP_IGNORE_SETTINGS)
		if not is_instance_valid(roof_cam.environment):
			var env: Environment = Environment.new()
			env.background_mode = Environment.BG_CLEAR_COLOR
			env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
			env.sdfgi_enabled = false
			env.ssao_enabled = false
			env.ssil_enabled = false
			env.ssr_enabled = false
			env.glow_enabled = false
			env.fog_enabled = false
			env.volumetric_fog_enabled = false
			roof_cam.environment = env

	var parent_vp: Viewport = get_parent().get_viewport() if get_parent() != null else null
	if is_instance_valid(parent_vp):
		world_3d = parent_vp.find_world_3d()
