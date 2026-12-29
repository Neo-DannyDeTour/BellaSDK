shader_type spatial;
render_mode blend_add, cull_disabled, unshaded, shadows_disabled;

uniform vec4 core_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform vec4 inner_color : source_color = vec4(1.0, 0.06, 0.12, 1.0);
uniform vec4 outer_color : source_color = vec4(0.9, 0.02, 0.04, 1.0);

uniform float core_power : hint_range(1.0, 60.0) = 18.0;
uniform float inner_power : hint_range(0.5, 20.0) = 4.2;
uniform float outer_power : hint_range(0.5, 10.0) = 1.6;

uniform float core_intensity : hint_range(1.0, 25.0) = 10.0;
uniform float inner_intensity : hint_range(0.5, 15.0) = 4.8;
uniform float outer_intensity : hint_range(0.1, 8.0) = 1.8;

instance uniform float segment_length = 1.0;

varying vec3 v_cylinder_axis;

void vertex() {
	v_cylinder_axis = normalize((MODELVIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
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
	float end_margin = min(0.06, 0.12 / safe_len);
	float longitudinal_fade = smoothstep(0.0, end_margin, UV.y) * smoothstep(1.0, 1.0 - end_margin, UV.y);

	float core = pow(ndotv, core_power) * core_intensity;
	float inner = pow(ndotv, inner_power) * inner_intensity;
	float outer = pow(ndotv, outer_power) * outer_intensity;

	vec3 beam_rgb = (core_color.rgb * core)
		+ (inner_color.rgb * inner)
		+ (outer_color.rgb * outer);

	float alpha = clamp(core + inner + outer, 0.0, 1.0) * longitudinal_fade;

	ALBEDO = beam_rgb;
	ALPHA = alpha;
}
