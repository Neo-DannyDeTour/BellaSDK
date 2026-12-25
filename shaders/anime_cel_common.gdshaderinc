// Shared ORM surface and cel-lighting helpers for anime cel shaders.
// Pure functions with no global uniform dependencies.

void anime_cel_compute_surface(
	vec3 albedo,
	vec3 orm,
	float ao_strength,
	float roughness_scale,
	float metallic_scale,
	vec3 shadow_tint_rgb,
	float shadow_ambient_lift,
	vec3 emission_color_rgb,
	float emission_strength,
	float alpha_weight,
	out float ao,
	out float roughness,
	out float metallic,
	out float specular,
	out vec3 emission
) {
	float metal = smoothstep(0.10, 0.90, orm.b) * metallic_scale;
	ao = mix(1.0, orm.r, ao_strength);
	roughness = clamp(orm.g * roughness_scale, 0.08, 0.96);
	metallic = metal;
	specular = mix(0.35, 0.85, metal);
	emission = (emission_color_rgb * emission_strength
		+ albedo * shadow_tint_rgb * (shadow_ambient_lift * ao * (1.0 - metal))) * alpha_weight;
}

void anime_cel_apply_light(
	vec3 normal,
	vec3 light,
	vec3 view,
	vec3 albedo,
	float roughness,
	float metallic,
	vec3 light_color,
	float attenuation,
	bool light_is_directional,
	vec3 shadow_tint_rgb,
	float shadow_threshold,
	float shadow_softness,
	float shadow_floor,
	float diffuse_light_scale,
	float diffuse_ceiling,
	float specular_threshold,
	float specular_softness,
	float specular_strength,
	vec3 rim_color_rgb,
	float rim_power,
	float rim_threshold,
	float rim_softness,
	float rim_strength,
	float spec_alpha_scale,
	inout vec3 diffuse_light,
	inout vec3 specular_light
) {
	float ndotl = dot(normal, light);
	float ndotl_band = smoothstep(
		shadow_threshold - shadow_softness,
		shadow_threshold + shadow_softness,
		ndotl
	);
	float shadow_mask = light_is_directional
		? smoothstep(0.10, 0.65, attenuation)
		: 1.0;
	float cel_band = ndotl_band * shadow_mask;

	// Clamp floor_wrap >= 0.45 so recessed cavities/mouth keep warm shadow tint instead of black.
	float floor_wrap = light_is_directional ? 1.0 : max(0.45, smoothstep(-0.85, 0.05, ndotl));
	float atten_diffuse = light_is_directional ? 1.0 : attenuation;
	vec3 shadow_col = shadow_tint_rgb * shadow_floor * floor_wrap;
	vec3 cel_diffuse = mix(shadow_col, vec3(1.0), cel_band);
	vec3 light_col = light_color * 0.318309886;
	vec3 contrib = cel_diffuse * light_col * atten_diffuse * diffuse_light_scale * (1.0 - metallic * 0.85);
	float ceil_v = max(diffuse_ceiling, 0.25);
	vec3 headroom = max(vec3(ceil_v) - diffuse_light, vec3(0.0));
	diffuse_light += contrib * (headroom / (vec3(ceil_v) + contrib));

	vec3 half_vec = normalize(light + view);
	float ndoth = max(dot(normal, half_vec), 0.0);
	float spec_pow = pow(ndoth, mix(64.0, 8.0, roughness));
	float spec_band = smoothstep(
		specular_threshold - specular_softness,
		specular_threshold + specular_softness,
		spec_pow
	);

	float ndotv = clamp(dot(normal, view), 0.0, 1.0);
	float fresnel = pow(1.0 - ndotv, rim_power);
	float rim_mask = smoothstep(
		rim_threshold - rim_softness,
		rim_threshold + rim_softness,
		fresnel
	);
	float rim_wrap = 0.25 + 0.75 * clamp(ndotl, 0.0, 1.0);

	float effective_spec = mix(specular_strength, 0.45, metallic);
	vec3 spec_tint = mix(vec3(1.0), albedo, metallic);
	vec3 rim_tint_col = mix(
		rim_color_rgb,
		rim_color_rgb * clamp(albedo * 3.0, vec3(0.12), vec3(1.0)),
		0.72
	);
	vec3 metal_band = mix(vec3(0.16, 0.18, 0.24), vec3(0.55, 0.58, 0.65), cel_band);
	vec3 metal_sheen = albedo * metallic * metal_band * atten_diffuse;
	vec3 spec_add = light_col * (
		attenuation * spec_tint * spec_band * effective_spec * cel_band
		+ attenuation * rim_tint_col * rim_mask * rim_strength * rim_wrap
		+ metal_sheen
	) * spec_alpha_scale;
	vec3 spec_headroom = max(vec3(0.85) - specular_light, vec3(0.0));
	specular_light += spec_add * (spec_headroom / (vec3(0.85) + spec_add));
}
