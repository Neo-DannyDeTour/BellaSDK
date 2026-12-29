shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back;

global uniform bool visual_safety_photosensitivity;

uniform vec4 base_tint : source_color = vec4(0.15, 0.18, 0.2, 0.82);
uniform float roughness_value : hint_range(0.0, 1.0) = 0.14;
uniform float metallic_value : hint_range(0.0, 1.0) = 0.05;
uniform float fresnel_power : hint_range(0.5, 6.0) = 2.8;
uniform float rim_boost : hint_range(0.0, 2.0) = 0.55;

instance uniform vec4 glow_color : source_color = vec4(0.1, 1.0, 0.35, 1.0);
instance uniform float glow_energy = 1.8;
instance uniform float pulse_speed = 0.0;

void fragment() {
	float ndotv = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float fresnel = pow(1.0 - ndotv, fresnel_power);

	float effective_speed = visual_safety_photosensitivity ? 0.0 : pulse_speed;
	float pulse = 1.0;
	if (effective_speed > 0.001) {
		pulse = 0.45 + 0.55 * (0.5 + 0.5 * sin(TIME * effective_speed));
	}

	float core_fill = mix(0.65, 1.0, ndotv);
	float glow_mix = (0.35 + fresnel * 0.25) * clamp(glow_energy, 0.0, 1.0);
	vec3 glass_albedo = mix(base_tint.rgb, glow_color.rgb, glow_mix);
	vec3 emission = glow_color.rgb * glow_energy * pulse * (core_fill + fresnel * rim_boost);

	ALBEDO = glass_albedo;
	ROUGHNESS = roughness_value;
	METALLIC = metallic_value;
	EMISSION = emission;
	ALPHA = clamp(base_tint.a + fresnel * 0.18, 0.0, 1.0);
}
