shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

#include "res://shaders/noise3d_common.gdshaderinc"

uniform vec3 base_color : source_color = vec3(0.42, 0.43, 0.41);
uniform vec3 grime_color : source_color = vec3(0.18, 0.17, 0.15);
uniform float noise_scale : hint_range(1.0, 100.0) = 28.0;
uniform float bump_strength : hint_range(0.0, 2.0) = 0.45;
instance uniform float grime_seed : hint_range(0.0, 100.0) = 0.0;

varying vec3 v_obj_pos;
varying vec3 v_obj_normal;

void vertex() {
	v_obj_pos = VERTEX;
	v_obj_normal = abs(NORMAL);
}

void fragment() {
	vec3 seed_offset = vec3(grime_seed * 1.37, grime_seed * 2.91, grime_seed * 0.73);
	vec3 p = (v_obj_pos * noise_scale) + seed_offset;

	float pores = fbm3d(p, 2.15, vec3(0.0));
	float macro_grime = fbm3d(v_obj_pos * 4.5 + seed_offset, 2.15, vec3(0.0));
	float cavity_ao = COLOR.r;

	vec3 col = mix(grime_color, base_color, smoothstep(0.25, 0.75, pores * macro_grime));
	ALBEDO = col * cavity_ao;
	ROUGHNESS = clamp(mix(0.96, 0.78, pores), 0.0, 1.0);
	SPECULAR = 0.15;

	float eps = 0.02;
	float dx = fbm3d(p + vec3(eps, 0.0, 0.0), 2.15, vec3(0.0)) - pores;
	float dy = fbm3d(p + vec3(0.0, eps, 0.0), 2.15, vec3(0.0)) - pores;
	NORMAL_MAP = normalize(vec3(-dx * bump_strength, -dy * bump_strength, 1.0)) * 0.5 + 0.5;
}
