shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, vertex_lighting;

uniform vec4 albedo_color : source_color = vec4(0.82, 0.77, 0.68, 0.55);
uniform float drift_speed : hint_range(0.0, 5.0) = 0.8;
uniform float proximity_fade_distance : hint_range(0.01, 2.0) = 0.3;
uniform sampler2D depth_texture : hint_depth_texture, repeat_disable, filter_nearest;

varying float v_life_alpha;

void vertex() {
	float seed = float(INSTANCE_ID % 1024) * 0.293 + INSTANCE_CUSTOM.x * 6.28318;
	float age = INSTANCE_CUSTOM.y;
	v_life_alpha = smoothstep(0.0, 0.15, age) * (1.0 - smoothstep(0.75, 1.0, age));

	float t = TIME * drift_speed + seed;
	float ca = cos(t * 0.4);
	float sa = sin(t * 0.4);
	mat2 rot = mat2(vec2(ca, sa), vec2(-sa, ca));

	// Irregular aspect ratio per mote (lint/fiber/speck variation)
	float aspect = 0.55 + 0.75 * fract(seed * 4.13);
	vec2 local_xy = rot * (VERTEX.xy * vec2(1.0, aspect));

	vec3 cam_right = normalize(INV_VIEW_MATRIX[0].xyz);
	vec3 cam_up = normalize(INV_VIEW_MATRIX[1].xyz);
	vec3 world_origin = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;

	vec3 world_pos = world_origin + cam_right * local_xy.x + cam_up * local_xy.y;
	VERTEX = (VIEW_MATRIX * vec4(world_pos, 1.0)).xyz;
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(world_pos, 1.0);
	NORMAL = vec3(0.0, 0.0, 1.0);
}

void fragment() {
	vec2 uv = UV * 2.0 - 1.0;
	float dist = length(uv);
	float mote_mask = 1.0 - smoothstep(0.15, 0.85, dist);
	mote_mask *= mote_mask;

	float depth_raw = texture(depth_texture, SCREEN_UV).r;
	vec4 upos = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth_raw, 1.0);
	float pixel_depth = -upos.z / upos.w;
	float prox_fade = clamp((pixel_depth - (-VERTEX.z)) / proximity_fade_distance, 0.0, 1.0);

	ALBEDO = albedo_color.rgb * COLOR.rgb;
	ALPHA = mote_mask * albedo_color.a * COLOR.a * v_life_alpha * prox_fade;
}
