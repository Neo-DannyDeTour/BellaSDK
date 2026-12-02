shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D orm_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform float normal_scale : hint_range(0.0, 2.0) = 1.0;
uniform vec3 grime_color : source_color = vec3(0.07, 0.065, 0.055);
uniform float grime_height : hint_range(0.05, 1.0) = 0.45;

instance uniform float grime_amount : hint_range(0.0, 1.0) = 0.25;

void fragment() {
	vec3 base_albedo = texture(albedo_tex, UV).rgb;
	vec3 orm = texture(orm_tex, UV).rgb;

	// glTF flips V on export: UV.y = 1.0 at ground base, 0.0 at domed cap apex.
	float height_mask = smoothstep(1.0 - grime_height, 1.0, UV.y);
	float grime_mix = clamp(height_mask * grime_amount, 0.0, 0.92);

	ALBEDO = mix(base_albedo, grime_color, grime_mix);
	AO = orm.r;
	ROUGHNESS = clamp(mix(orm.g, 0.95, grime_mix), 0.04, 1.0);
	METALLIC = orm.b * (1.0 - grime_mix);
	NORMAL_MAP = texture(normal_tex, UV).rgb;
	NORMAL_MAP_DEPTH = normal_scale;
}
