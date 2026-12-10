shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform vec4 void_albedo : source_color = vec4(0.008, 0.008, 0.01, 1.0);
uniform float void_roughness : hint_range(0.0, 1.0) = 0.98;
uniform float void_specular : hint_range(0.0, 1.0) = 0.02;
uniform vec4 rim_color : source_color = vec4(0.035, 0.035, 0.048, 1.0);
uniform float rim_power : hint_range(1.0, 8.0) = 3.8;
uniform float rim_strength : hint_range(0.0, 0.5) = 0.08;

uniform bool use_alpha_hash = false;
uniform sampler2D alpha_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform float alpha_hash_scale : hint_range(0.1, 2.0) = 1.0;

void fragment() {
	float ndotv = clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0);
	float fresnel = pow(1.0 - ndotv, rim_power);
	ALBEDO = mix(void_albedo.rgb, rim_color.rgb, fresnel * rim_strength);
	ROUGHNESS = void_roughness;
	METALLIC = 0.0;
	SPECULAR = void_specular;
	RIM = rim_strength;
	RIM_TINT = 0.2;
	EMISSION = rim_color.rgb * (fresnel * rim_strength * 0.35);

	ALPHA = use_alpha_hash ? texture(alpha_tex, UV).a : 1.0;
	ALPHA_HASH_SCALE = alpha_hash_scale;
}
