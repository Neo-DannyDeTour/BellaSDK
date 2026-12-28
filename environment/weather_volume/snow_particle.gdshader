shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, vertex_lighting;

uniform vec4 albedo_color : source_color = vec4(0.95, 0.97, 1.0, 0.9);
uniform float flutter_speed : hint_range(0.0, 10.0) = 3.2;
uniform float flutter_amplitude : hint_range(0.0, 0.2) = 0.035;
uniform float proximity_fade_distance : hint_range(0.01, 2.0) = 0.25;
uniform sampler2D depth_texture : hint_depth_texture, repeat_disable, filter_nearest;

varying float v_life_alpha;

void vertex() {
	float seed = float(INSTANCE_ID % 1024) * 0.137 + INSTANCE_CUSTOM.x * 6.28318;
	float age = INSTANCE_CUSTOM.y;
	v_life_alpha = smoothstep(0.0, 0.1, age) * (1.0 - smoothstep(0.8, 1.0, age));

	float t = TIME * flutter_speed + seed;
	float angle = t * 0.6 + sin(t) * 0.4;
	float ca = cos(angle);
	float sa = sin(angle);
	mat2 rot = mat2(vec2(ca, sa), vec2(-sa, ca));

	vec2 local_xy = rot * VERTEX.xy;
	// Anisotropic tumble perspective squash so flakes look tilted in 3D
	local_xy.y *= 0.65 + 0.35 * sin(t * 1.3);

	vec3 cam_right = normalize(INV_VIEW_MATRIX[0].xyz);
	vec3 cam_up = normalize(INV_VIEW_MATRIX[1].xyz);
	vec3 world_origin = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;

	vec3 flutter_offset = vec3(
		sin(t) * flutter_amplitude,
		cos(t * 1.7) * flutter_amplitude * 0.4,
		cos(t * 0.85) * flutter_amplitude
	);

	vec3 world_pos = world_origin + flutter_offset + cam_right * local_xy.x + cam_up * local_xy.y;
	VERTEX = (VIEW_MATRIX * vec4(world_pos, 1.0)).xyz;
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(world_pos, 1.0);
	NORMAL = vec3(0.0, 0.0, 1.0);
}

void fragment() {
	vec2 uv = UV * 2.0 - 1.0;
	vec2 p = abs(uv);
	float hex_dist = max(p.x * 0.8660254 + p.y * 0.5, p.y);
	float radial = length(uv);
	float shape_dist = mix(radial, hex_dist, 0.45);

	float flake_mask = 1.0 - smoothstep(0.32, 0.88, shape_dist);
	float core_glow = 1.0 - smoothstep(0.0, 0.45, radial);
	flake_mask *= 0.78 + 0.22 * core_glow;

	float depth_raw = texture(depth_texture, SCREEN_UV).r;
	vec4 upos = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth_raw, 1.0);
	float pixel_depth = -upos.z / upos.w;
	float prox_fade = clamp((pixel_depth - (-VERTEX.z)) / proximity_fade_distance, 0.0, 1.0);

	ALBEDO = albedo_color.rgb * COLOR.rgb;
	ALPHA = flake_mask * albedo_color.a * COLOR.a * v_life_alpha * prox_fade;
}
