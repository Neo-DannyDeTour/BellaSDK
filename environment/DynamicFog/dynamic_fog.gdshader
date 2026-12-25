shader_type fog;

#include "res://environment/DynamicFog/volumetric_fog_common.gdshaderinc"

uniform vec4 base_color : source_color = vec4(0.72, 0.78, 0.84, 1.0);
uniform vec4 emission_color : source_color = vec4(0.06, 0.09, 0.12, 1.0);
uniform float base_density : hint_range(0.0, 5.0) = 1.15;
uniform float height_falloff : hint_range(0.0, 10.0) = 3.2;
uniform float ground_hugging_height : hint_range(0.0, 1.0) = 0.28;
uniform float edge_fade : hint_range(0.01, 0.5) = 0.12;
uniform float wave_speed : hint_range(0.0, 3.0) = 0.38;
uniform float wave_scale : hint_range(0.05, 3.0) = 0.35;
uniform float clump_scale : hint_range(0.1, 4.0) = 0.75;
uniform float clump_contrast : hint_range(0.2, 3.0) = 1.45;
uniform float curl_advection_strength : hint_range(0.0, 4.0) = 1.35;

uniform int active_ray_count = 0;
uniform vec4 ray_starts[8];
uniform vec4 ray_ends[8];

uniform int active_actor_count = 0;
uniform vec4 actor_positions[8];
uniform vec4 actor_velocities[8];

float fbm3(vec3 p) {
	return volumetric_fbm3(p, 2.07);
}

vec3 sample_curl(vec3 p, float t) {
	return volumetric_sample_curl(p, t, vec3(0.22, -0.15, 0.19));
}

void fog() {
	DENSITY = 0.0;
	if (base_density > 0.001) {
		vec3 box_fade = smoothstep(vec3(0.0), vec3(edge_fade), UVW) *
				smoothstep(vec3(0.0), vec3(edge_fade), vec3(1.0) - UVW);
		float bounds_mask = box_fade.x * box_fade.y * box_fade.z;
		if (bounds_mask > 0.001) {
			float height_norm = clamp(UVW.y, 0.0, 1.0);
			float excess_h = max(0.0, height_norm - ground_hugging_height) /
					max(1.0 - ground_hugging_height, 0.001);
			float vertical_profile = exp(-excess_h * height_falloff);
			float base_envelope = base_density * vertical_profile * bounds_mask;
			if (base_envelope > 0.001) {
				// Early-out inside any active carve ray core where core_guard and hole_core are guaranteed 0.
				bool in_carve_core = false;
				if (active_ray_count > 0) {
					for (int i = 0; i < 8; i++) {
						if (i >= active_ray_count) {
							break;
						}
						float life_strength = ray_starts[i].w;
						if (life_strength <= 0.001) {
							continue;
						}
						float radius = max(ray_ends[i].w, 0.05);
						vec3 seg_pt = closest_point_on_segment(
								WORLD_POSITION,
								ray_starts[i].xyz,
								ray_ends[i].xyz
						);
						vec3 radial_vec = WORLD_POSITION - seg_pt;
						float hold_curve = smoothstep(0.0, 0.38, life_strength);
						float active_r = radius * hold_curve;
						float dist = sqrt(max(dot(radial_vec, radial_vec), 0.0001));
						if (dist <= active_r * 0.25) {
							in_carve_core = true;
							break;
						}
					}
				}

				if (!in_carve_core) {
					vec3 curl_vec = sample_curl(WORLD_POSITION * clump_scale * 0.85, TIME * wave_speed);
					vec3 advected_pos = WORLD_POSITION + curl_vec * (0.35 * curl_advection_strength);

					float carve_transmittance = 1.0;
					float rim_compression = 0.0;

					// 1. CS2 radial-closing bullet trajectory tunnels and explosion shockwaves.
					for (int i = 0; i < 8; i++) {
						if (i >= active_ray_count) {
							break;
						}
						float life_strength = ray_starts[i].w;
						if (life_strength <= 0.001) {
							continue;
						}
						float radius = max(ray_ends[i].w, 0.05);
						vec3 seg_pt = closest_point_on_segment(
								WORLD_POSITION,
								ray_starts[i].xyz,
								ray_ends[i].xyz
						);
						vec3 radial_vec = WORLD_POSITION - seg_pt;
						float dist_sq = dot(radial_vec, radial_vec);
						float max_reach = radius * 2.4;

						if (dist_sq < max_reach * max_reach) {
							float dist = sqrt(max(dist_sq, 0.0001));
							vec3 radial_dir = radial_vec / dist;

							float hold_curve = smoothstep(0.0, 0.38, life_strength);
							float active_r = radius * hold_curve;

							float core_guard = smoothstep(active_r * 0.25, active_r * 0.85, dist);
							float wall_warp = dot(curl_vec, radial_dir) * active_r * 0.42 * core_guard * (1.35 - 0.85 * hold_curve);
							float warped_dist = max(0.0, dist + wall_warp);

							float push_mask = (1.0 - smoothstep(0.0, active_r * 2.1, warped_dist)) * hold_curve;
							advected_pos -= radial_dir * (push_mask * active_r * curl_advection_strength);
							advected_pos += cross(radial_dir, curl_vec) * (push_mask * 0.65);

							float hole_core = smoothstep(active_r * 0.68, active_r * 1.15, warped_dist);
							carve_transmittance *= hole_core;

							float inner_rim = smoothstep(active_r * 0.65, active_r * 1.1, warped_dist);
							float outer_rim = 1.0 - smoothstep(active_r * 1.1, active_r * 2.0, warped_dist);
							rim_compression += inner_rim * outer_rim * hold_curve * 1.4;
						}
					}

					// 2. APEX/Arkham-style body displacement and trailing velocity wakes.
					for (int i = 0; i < 8; i++) {
						if (i >= active_actor_count) {
							break;
						}
						vec3 act_pos = actor_positions[i].xyz;
						float act_radius = max(actor_positions[i].w, 0.1);
						vec3 act_vel = actor_velocities[i].xyz;
						float wake_mult = actor_velocities[i].w;

						vec3 tail_end = act_pos - act_vel * wake_mult;
						vec3 wake_pt = closest_point_on_segment(WORLD_POSITION, act_pos, tail_end);

						vec3 delta_vec = WORLD_POSITION - wake_pt;
						delta_vec.y *= 0.62;
						float dist_sq = dot(delta_vec, delta_vec);
						float max_wake_r = act_radius * 2.5;

						if (dist_sq < max_wake_r * max_wake_r) {
							float dist = sqrt(max(dist_sq, 0.0001));
							vec3 push_dir = delta_vec / dist;
							float speed_factor = clamp(length(act_vel) * 0.25, 0.15, 1.0);

							float warp_dist = max(0.0, dist + dot(curl_vec, push_dir) * act_radius * 0.4);
							float displace_weight = 1.0 - smoothstep(0.0, act_radius * 2.2, warp_dist);

							vec3 vortex_dir = cross(push_dir, normalize(act_vel + vec3(0.0, 0.01, 0.0)));
							advected_pos -= push_dir * (displace_weight * act_radius * curl_advection_strength);
							advected_pos += vortex_dir * (displace_weight * speed_factor * curl_advection_strength);

							float body_carve = smoothstep(act_radius * 0.35, act_radius * 1.2, warp_dist);
							carve_transmittance *= mix(1.0, body_carve, 0.88);

							float wake_rim_in = smoothstep(act_radius * 0.7, act_radius * 1.25, warp_dist);
							float wake_rim_out = 1.0 - smoothstep(act_radius * 1.25, act_radius * 2.2, warp_dist);
							rim_compression += wake_rim_in * wake_rim_out * (0.65 + speed_factor * 0.9);
						}
					}

					if (carve_transmittance > 0.001) {
						// 3. Evaluate dynamic rolling waves and 3D clumps at the curl-advected coordinates.
						vec2 wave_phase = advected_pos.xz * wave_scale + vec2(TIME * wave_speed, -TIME * wave_speed * 0.7);
						float billow_wave = sin(wave_phase.x + curl_vec.x * 1.8) *
								cos(wave_phase.y + curl_vec.z * 1.8) * 0.5 + 0.5;

						vec3 sample_uvw = advected_pos * clump_scale + vec3(0.0, -TIME * wave_speed * 0.18, 0.0);
						float raw_clumps = fbm3(sample_uvw);
						float sculpted_clumps = clamp(pow(raw_clumps * 1.25, clump_contrast), 0.0, 1.6);

						float combined_structure = mix(sculpted_clumps, sculpted_clumps * (0.65 + 0.7 * billow_wave), 0.65);
						float final_density = base_envelope * (combined_structure + rim_compression * 0.75) * carve_transmittance;

						DENSITY = max(0.0, final_density);
						ALBEDO = base_color.rgb;
						EMISSION = emission_color.rgb * (1.0 + rim_compression * 0.4);
					}
				}
			}
		}
	}
}
