shader_type fog;

#include "res://environment/DynamicFog/volumetric_fog_common.gdshaderinc"

uniform vec4 smoke_albedo : source_color = vec4(0.68, 0.72, 0.76, 1.0);
uniform vec4 emission_color : source_color = vec4(0.05, 0.07, 0.09, 1.0);
uniform float base_density : hint_range(0.5, 24.0) = 12.0;
uniform float clump_scale : hint_range(0.2, 4.0) = 0.95;
uniform float clump_contrast : hint_range(0.3, 3.0) = 1.35;
uniform float wave_speed : hint_range(0.0, 3.0) = 0.48;
uniform float curl_advection_strength : hint_range(0.0, 4.0) = 1.45;

uniform float expansion_progress : hint_range(0.0, 1.0) = 1.0;
uniform float dissipation_alpha : hint_range(0.0, 1.0) = 1.0;

uniform vec4 lobe_spheres[10];

uniform int active_ray_count = 0;
uniform vec4 ray_starts[8];
uniform vec4 ray_ends[8];

uniform int active_actor_count = 0;
uniform vec4 actor_positions[8];
uniform vec4 actor_velocities[8];

uniform sampler3D noise_lut : filter_linear, repeat_enable;

float fbm3(vec3 p) {
	return texture(noise_lut, p * 0.25).a;
}

vec3 sample_curl(vec3 p, float t) {
	vec3 q = (p + vec3(0.24, -0.18, 0.21) * t) * 0.25;
	return (texture(noise_lut, q).rgb * 2.0 - 1.0) * 1.5;
}

float smin(float a, float b, float k) {
	float h = clamp(0.5 + 0.5 * (b - a) / max(k, 0.0001), 0.0, 1.0);
	return mix(b, a, h) - k * h * (1.0 - h);
}

void fog() {
	DENSITY = 0.0;
	if (dissipation_alpha > 0.001) {
		vec3 box_fade = smoothstep(vec3(0.0), vec3(0.08), UVW) *
				smoothstep(vec3(0.0), vec3(0.08), vec3(1.0) - UVW);
		float bounds_mask = box_fade.x * box_fade.y * box_fade.z;
		if (bounds_mask > 0.001) {
			// 1. Evaluate multi-lobe wall-conforming SDF before any procedural noise.
			float sdf_dist = 100.0;
			float expand = max(expansion_progress, 0.05);
			for (int i = 0; i < 10; i++) {
				float lobe_r = lobe_spheres[i].w * expand;
				if (lobe_r <= 0.01) {
					continue;
				}
				vec3 delta_p = WORLD_POSITION - lobe_spheres[i].xyz;
				// Flatten vertical profile slightly so smoke hugs floor and forms a dense dome.
				delta_p.y *= 1.18;
				float d = length(delta_p) - lobe_r;
				sdf_dist = smin(sdf_dist, d, 0.75 * expand);
			}

			// fbm3 >= 0.0 => billow_disp >= -0.425, so sdf_dist + billow_disp * expand >= 0.35.
			if (sdf_dist < 0.35 + 0.425 * expand) {
				vec3 curl_vec = sample_curl(WORLD_POSITION * clump_scale * 0.85, TIME * wave_speed);
				vec3 advected_pos = WORLD_POSITION + curl_vec * (0.35 * curl_advection_strength);

				float plume_shell = 1.0;
				// fbm3 <= 0.908875 => billow_disp <= 0.347544, so core froxels always have plume_shell = 1.0.
				if (sdf_dist > -0.35 - 0.35 * expand) {
					float billow_disp = (fbm3(advected_pos * clump_scale + vec3(0.0, -TIME * wave_speed * 0.3, 0.0)) - 0.5) * 0.85;
					plume_shell = 1.0 - smoothstep(-0.35, 0.35, sdf_dist + billow_disp * expand);
				}

				if (plume_shell > 0.001) {
					float core_opacity_boost = 1.0 + (1.0 - smoothstep(-1.1, -0.15, sdf_dist)) * 0.85;
					float carve_transmittance = 1.0;
					float rim_compression = 0.0;

					// 2. CS2 bullet trajectory tunnels and radial explosion shockwaves.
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

							float wall_warp = dot(curl_vec, radial_dir) * radius * 0.48 * (1.5 - life_strength);
							float warped_dist = max(0.0, dist + wall_warp);

							float expand_phase = smoothstep(0.0, 0.12, life_strength);
							float active_r = radius * expand_phase * (0.55 + 0.45 * life_strength);

							float push_mask = (1.0 - smoothstep(0.0, active_r * 2.1, warped_dist)) * life_strength;
							advected_pos -= radial_dir * (push_mask * active_r * curl_advection_strength);
							advected_pos += cross(radial_dir, curl_vec) * (push_mask * 0.75);

							float hole_core = smoothstep(active_r * 0.32, active_r * 1.15, warped_dist);
							carve_transmittance *= mix(1.0, hole_core, life_strength);

							float inner_rim = smoothstep(active_r * 0.6, active_r * 1.1, warped_dist);
							float outer_rim = 1.0 - smoothstep(active_r * 1.1, active_r * 2.0, warped_dist);
							rim_compression += inner_rim * outer_rim * life_strength * 1.45;
						}
					}

					// 3. APEX-style actor wake turbulence (capped at 45% carve to preserve LoS cover).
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
						delta_vec.y *= 0.65;
						float dist_sq = dot(delta_vec, delta_vec);
						float max_wake_r = act_radius * 2.4;

						if (dist_sq < max_wake_r * max_wake_r) {
							float dist = sqrt(max(dist_sq, 0.0001));
							vec3 push_dir = delta_vec / dist;
							float speed_factor = clamp(length(act_vel) * 0.25, 0.0, 1.0);

							float warp_dist = max(0.0, dist + dot(curl_vec, push_dir) * act_radius * 0.4);
							float displace_weight = 1.0 - smoothstep(0.0, act_radius * 2.1, warp_dist);

							vec3 vortex_dir = cross(push_dir, normalize(act_vel + vec3(0.0, 0.01, 0.0)));
							advected_pos -= push_dir * (displace_weight * act_radius * curl_advection_strength);
							advected_pos += vortex_dir * (displace_weight * speed_factor * curl_advection_strength * 1.25);

							float body_carve = smoothstep(act_radius * 0.35, act_radius * 1.2, warp_dist);
							carve_transmittance *= mix(1.0, body_carve, 0.45 * speed_factor);

							float wake_rim_in = smoothstep(act_radius * 0.7, act_radius * 1.25, warp_dist);
							float wake_rim_out = 1.0 - smoothstep(act_radius * 1.25, act_radius * 2.1, warp_dist);
							rim_compression += wake_rim_in * wake_rim_out * speed_factor * 0.85;
						}
					}

					vec3 sample_uvw = advected_pos * clump_scale + vec3(0.0, -TIME * wave_speed * 0.22, 0.0);
					float raw_clumps = fbm3(sample_uvw);
					float sculpted_clumps = clamp(pow(raw_clumps * 1.35, clump_contrast), 0.65, 1.75);

					float final_density = base_density * plume_shell * core_opacity_boost * bounds_mask * dissipation_alpha;
					final_density *= (sculpted_clumps + rim_compression * 0.8) * carve_transmittance;

					DENSITY = max(0.0, final_density);
					ALBEDO = smoke_albedo.rgb * mix(0.82, 1.08, raw_clumps);
					EMISSION = smoke_albedo.rgb * mix(0.38, 0.68, raw_clumps) +
							emission_color.rgb * (1.0 + rim_compression * 0.45);
				}
			}
		}
	}
}
