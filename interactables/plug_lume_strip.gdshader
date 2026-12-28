shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back;

instance uniform float energized_boost = 0.0;

uniform vec3 albedo_color : source_color = vec3(0.68, 0.84, 0.72);
uniform float surface_roughness = 0.42;
uniform float base_emission_energy = 0.85;
uniform float energized_emission_energy = 1.75;
uniform vec3 lume_color : source_color = vec3(0.42, 0.95, 0.58);

void fragment() {
	float boost = clamp(energized_boost, 0.0, 1.0);
	float energy = mix(base_emission_energy, energized_emission_energy, boost);
	ALBEDO = albedo_color;
	ROUGHNESS = surface_roughness;
	METALLIC = 0.0;
	EMISSION = lume_color * energy;
}
