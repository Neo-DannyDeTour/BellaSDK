shader_type spatial;
render_mode blend_mix, depth_prepass_alpha, cull_disabled;

#include "res://shaders/anime_cel_common.gdshaderinc"

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D orm_tex : hint_default_white, filter_linear_mipmap, repeat_disable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_disable;

uniform vec4 albedo_tint : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform vec4 shadow_tint : source_color = vec4(0.84, 0.84, 0.94, 1.0);
uniform float shadow_threshold : hint_range(-0.5, 0.8) = 0.08;
uniform float shadow_softness : hint_range(0.001, 0.35) = 0.08;
uniform float shadow_floor : hint_range(0.0, 0.95) = 0.60;
uniform float shadow_ambient_lift : hint_range(0.0, 0.5) = 0.05;

uniform float specular_threshold : hint_range(0.05, 0.99) = 0.62;
uniform float specular_softness : hint_range(0.001, 0.25) = 0.05;
uniform float specular_strength : hint_range(0.0, 1.5) = 0.0;

uniform vec4 rim_color : source_color = vec4(0.94, 0.92, 1.0, 1.0);
uniform float rim_power : hint_range(0.5, 8.0) = 3.4;
uniform float rim_threshold : hint_range(0.05, 0.95) = 0.52;
uniform float rim_softness : hint_range(0.005, 0.4) = 0.12;
uniform float rim_strength : hint_range(0.0, 1.5) = 0.10;

uniform float roughness_scale : hint_range(0.1, 2.0) = 0.85;
uniform float metallic_scale : hint_range(0.0, 1.0) = 1.0;
uniform float normal_scale : hint_range(0.0, 2.0) = 0.0;
uniform float ao_strength : hint_range(0.0, 1.0) = 0.35;
uniform float diffuse_light_scale : hint_range(0.2, 2.0) = 0.72;
uniform float diffuse_ceiling : hint_range(0.3, 2.0) = 0.95;

uniform float alpha_scale : hint_range(0.0, 1.0) = 1.0;
uniform float alpha_scissor_threshold : hint_range(0.0, 1.0) = 0.0;
uniform bool double_sided = true;

uniform vec4 emission_color : source_color = vec4(0.0, 0.0, 0.0, 1.0);
uniform float emission_strength : hint_range(0.0, 2.0) = 0.0;

void fragment() {
	if (!double_sided && !FRONT_FACING) {
		discard;
	}

	vec4 tex = texture(albedo_tex, UV) * albedo_tint;
	vec3 orm = texture(orm_tex, UV).rgb;
	float alpha_out = clamp(tex.a * alpha_scale, 0.0, 1.0);

	if (alpha_scissor_threshold > 0.001) {
		if (alpha_out < alpha_scissor_threshold) {
			discard;
		}
		alpha_out = 1.0;
	} else if (alpha_out < 0.08) {
		discard;
	}

	ALBEDO = tex.rgb;
	ALPHA = alpha_out;
	anime_cel_compute_surface(
		tex.rgb,
		orm,
		ao_strength,
		roughness_scale,
		metallic_scale,
		shadow_tint.rgb,
		shadow_ambient_lift,
		emission_color.rgb,
		emission_strength,
		alpha_out,
		AO,
		ROUGHNESS,
		METALLIC,
		SPECULAR,
		EMISSION
	);
	NORMAL_MAP = texture(normal_tex, UV).rgb;
	NORMAL_MAP_DEPTH = normal_scale;
}

void light() {
	anime_cel_apply_light(
		NORMAL,
		LIGHT,
		VIEW,
		ALBEDO,
		ROUGHNESS,
		METALLIC,
		LIGHT_COLOR,
		ATTENUATION,
		LIGHT_IS_DIRECTIONAL,
		shadow_tint.rgb,
		shadow_threshold,
		shadow_softness,
		shadow_floor,
		diffuse_light_scale,
		diffuse_ceiling,
		specular_threshold,
		specular_softness,
		specular_strength,
		rim_color.rgb,
		rim_power,
		rim_threshold,
		rim_softness,
		rim_strength,
		ALPHA,
		DIFFUSE_LIGHT,
		SPECULAR_LIGHT
	);
}
