shader_type spatial;
render_mode blend_add, cull_disabled, unshaded, shadows_disabled, depth_draw_never;

uniform vec4 smoke_color : source_color = vec4(1.0, 0.08, 0.12, 1.0);
uniform sampler2D noise_texture : repeat_enable, filter_linear_mipmap;
uniform float smoke_scale : hint_range(0.1, 8.0) = 0.85;
uniform float smoke_speed : hint_range(0.05, 5.0) = 0.9;
uniform float smoke_intensity : hint_range(0.0, 4.0) = 1.25;
uniform float radial_softness : hint_range(0.5, 6.0) = 2.2;

instance uniform float segment_length = 1.0;

varying vec3 v_cylinder_axis;
varying vec3 v_world_up_proj;

void vertex() {
	v_cylinder_axis = normalize((MODELVIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
	v_world_up_proj = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
}

void fragment() {
	vec3 view_dir = normalize(-VERTEX);
	vec3 v_perp = view_dir - dot(view_dir, v_cylinder_axis) * v_cylinder_axis;
	float len_perp = length(v_perp);
	float ndotv = 1.0;
	if (len_perp > 0.001) {
		ndotv = clamp(abs(dot(NORMAL, v_perp / len_perp)), 0.0, 1.0);
	}

	float safe_len = max(segment_length, 0.05);
	float end_margin = min(0.08, 0.25 / safe_len);
	float longitudinal_fade = smoothstep(0.0, end_margin, UV.y) * smoothstep(1.0, 1.0 - end_margin, UV.y);

	// Gentle upward thermal bias perpendicular to the beam.
	float thermal_bias = clamp(dot(NORMAL, v_world_up_proj) * 0.35 + 0.65, 0.25, 1.0);

	float scaled_y = UV.y * smoke_scale * safe_len;
	vec2 uv_a = vec2(
		UV.x * 1.5 + TIME * (smoke_speed * 0.14),
		scaled_y - TIME * smoke_speed
	);
	vec2 uv_b = vec2(
		UV.x * -1.25 - TIME * (smoke_speed * 0.18),
		scaled_y * 0.72 + TIME * (smoke_speed * 0.42)
	);

	float n_a = texture(noise_texture, uv_a).r;
	float n_b = texture(noise_texture, uv_b).r;
	float wisps = smoothstep(0.18, 0.85, n_a * n_b * 2.2);

	// Soft Fresnel falloff: brighter curling wisps around outer sheath, clear fade at silhouette edge.
	float outer_fade = pow(ndotv, radial_softness);
	float edge_rim = smoothstep(0.02, 0.28, ndotv);
	float envelope = outer_fade * edge_rim * thermal_bias;

	float density = wisps * envelope * smoke_intensity * longitudinal_fade;
	ALBEDO = smoke_color.rgb * density;
	ALPHA = clamp(density, 0.0, 1.0);
}
