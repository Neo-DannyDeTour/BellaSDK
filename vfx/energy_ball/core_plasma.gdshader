shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D orm_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform vec2 pan_speed_primary = vec2(0.12, 0.08);
uniform vec2 pan_speed_secondary = vec2(-0.07, 0.15);
uniform float normal_strength : hint_range(0.0, 2.0) = 1.1;

instance uniform vec4 core_color : source_color = vec4(0.75, 0.92, 1.0, 1.0);
instance uniform float core_emission : hint_range(0.0, 20.0) = 4.5;

void fragment() {
	vec2 uv_a = UV + TIME * pan_speed_primary;
	vec2 uv_b = UV * 1.5 + TIME * pan_speed_secondary;

	vec3 alb_a = texture(albedo_tex, uv_a).rgb;
	vec3 alb_b = texture(albedo_tex, uv_b).rgb;
	vec3 base_alb = mix(alb_a, alb_b, 0.45) * core_color.rgb;

	vec3 nrm_a = texture(normal_tex, uv_a).xyz;
	vec3 nrm_b = texture(normal_tex, uv_b).xyz;
	vec3 orm = texture(orm_tex, uv_a).rgb;

	// Luminance ridges drive hotter emissive plasma veins.
	float ridge = smoothstep(0.35, 0.85, dot(alb_a, vec3(0.333)));

	ALBEDO = base_alb;
	NORMAL_MAP = normalize(mix(nrm_a, nrm_b, 0.5));
	NORMAL_MAP_DEPTH = normal_strength;
	AO = orm.r;
	ROUGHNESS = orm.g;
	METALLIC = orm.b;
	EMISSION = base_alb * core_emission * (0.4 + ridge * 1.2);
}
