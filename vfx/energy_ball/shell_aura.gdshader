shader_type spatial;
render_mode blend_add, depth_draw_never, cull_back, unshaded;

uniform sampler2D noise_tex : hint_default_black, filter_linear_mipmap, repeat_enable;
uniform vec2 scroll_speed = vec2(0.18, -0.32);
uniform float fresnel_power : hint_range(0.5, 6.0) = 2.2;
uniform float alpha_cutoff : hint_range(0.0, 1.0) = 0.15;

instance uniform vec4 aura_color : source_color = vec4(0.85, 0.95, 1.0, 1.0);
instance uniform float emission_energy : hint_range(0.0, 16.0) = 3.5;
instance uniform float pulse_speed : hint_range(0.0, 10.0) = 2.5;

void fragment() {
	vec2 uv_a = UV * 2.0 + TIME * scroll_speed;
	vec2 uv_b = UV * 3.0 - TIME * (scroll_speed * 0.7);
	float n = texture(noise_tex, uv_a).r * texture(noise_tex, uv_b).r;

	float fresnel = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), fresnel_power);
	float pulse = 0.85 + 0.15 * sin(TIME * pulse_speed);
	float mask = smoothstep(alpha_cutoff, 0.85, n + fresnel * 0.65);

	ALBEDO = aura_color.rgb * emission_energy * pulse;
	ALPHA = clamp(mask * aura_color.a, 0.0, 1.0);
}
