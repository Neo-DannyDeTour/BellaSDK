shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, unshaded;

instance uniform float pulse_phase : hint_range(0.0, 1.0) = 0.0;

group_uniforms Bubble_Motion;
uniform float wobble_amplitude : hint_range(0.0, 0.6, 0.01) = 0.22;
uniform float wobble_frequency : hint_range(0.5, 5.0, 0.05) = 1.85;
uniform float pulse_inflation : hint_range(0.0, 0.5, 0.01) = 0.24;

group_uniforms Liquid_Flow;
uniform sampler3D fluid_noise : repeat_enable, filter_linear;
uniform vec3 flow_speed_primary = vec3(0.35, 0.72, -0.28);
uniform vec3 flow_speed_secondary = vec3(-0.52, 0.34, 0.46);
uniform float fluid_scale : hint_range(0.5, 6.0, 0.05) = 2.1;

group_uniforms Distortion;
uniform float distortion_strength : hint_range(0.0, 0.25, 0.001) = 0.095;
uniform float lens_refraction : hint_range(0.0, 0.2, 0.001) = 0.055;

group_uniforms Fluid_Haze;
uniform vec4 orange_fluid_color : source_color = vec4(0.95, 0.38, 0.06, 0.55);
uniform vec4 cyan_fluid_color : source_color = vec4(0.12, 0.78, 0.96, 0.55);
uniform float haze_intensity : hint_range(0.0, 2.0, 0.05) = 0.75;
uniform float depth_softness : hint_range(0.01, 2.0, 0.01) = 0.45;

uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_linear;
uniform sampler2D depth_texture : hint_depth_texture, repeat_disable, filter_nearest;

varying vec3 v_obj_pos;

void vertex() {
	v_obj_pos = VERTEX;
	float active_surge = sin(pulse_phase * 3.14159265);

	float harmonic = sin(TIME * wobble_frequency + VERTEX.y * 1.7)
		* cos(TIME * (wobble_frequency * 0.73) + VERTEX.x * 1.5)
		* sin(TIME * (wobble_frequency * 0.57) - VERTEX.z * 1.6);
	vec3 vertex_noise_uv = VERTEX * 0.108 + vec3(TIME * 0.052, -TIME * 0.068, TIME * 0.036);
	float surface_wave = textureLod(fluid_noise, vertex_noise_uv, 0.0).r - 0.5;

	float wobble = (harmonic * 0.55 + surface_wave * 0.85)
		* wobble_amplitude * (0.7 + active_surge * 0.65);
	float inflation = active_surge * pulse_inflation;

	VERTEX += NORMAL * (wobble + inflation);
}

void fragment() {
	float noise_scale = fluid_scale * 0.08;
	vec3 p_b = v_obj_pos * (noise_scale * 0.78) + (flow_speed_secondary * (TIME * 0.08));
	float sample_b = texture(fluid_noise, p_b).r;

	vec3 warp_offset = vec3(sample_b - 0.5) * 0.18;
	vec3 p_a = v_obj_pos * noise_scale + (flow_speed_primary * (TIME * 0.08)) + warp_offset;
	float sample_a = texture(fluid_noise, p_a).r;

	float fluid_val = mix(sample_a, sample_b, 0.42);
	float meniscus = smoothstep(0.32, 0.74, fluid_val);

	float grad_x = dFdx(fluid_val) / max(length(dFdx(v_obj_pos)), 0.002);
	float grad_y = dFdy(fluid_val) / max(length(dFdy(v_obj_pos)), 0.002);
	float grad_z = (sample_a - sample_b) * 2.0;
	vec3 combined_grad = clamp(vec3(grad_x, grad_y, grad_z), vec3(-1.5), vec3(1.5));
	vec2 blended_flow = combined_grad.xy + combined_grad.zy * 0.5;

	float raw_depth = texture(depth_texture, SCREEN_UV).r;
	vec3 ndc = vec3(SCREEN_UV * 2.0 - 1.0, raw_depth);
	vec4 view_coords = INV_PROJECTION_MATRIX * vec4(ndc, 1.0);
	view_coords.xyz /= view_coords.w;
	float scene_depth = -view_coords.z;
	float frag_depth = -VERTEX.z;
	float depth_fade = clamp((scene_depth - frag_depth) / depth_softness, 0.0, 1.0);

	float active_surge = sin(pulse_phase * 3.14159265);
	vec3 wet_normal = normalize(NORMAL + combined_grad * 0.42);
	float ndotv = clamp(dot(wet_normal, VIEW), 0.0, 1.0);
	float fresnel = pow(1.0 - ndotv, 2.4);

	// Full-sphere distortion warps InnerCore and background alike
	vec2 sphere_lens = -wet_normal.xy * lens_refraction * (0.35 + (1.0 - ndotv) * 0.65);
	vec2 flow_offset = blended_flow * distortion_strength * (0.85 + active_surge * 0.45);
	vec2 offset = (flow_offset + sphere_lens) * depth_fade;

	vec3 background_color = texture(screen_texture, SCREEN_UV + offset).rgb;

	// Keep pitch-black refracted InnerCore center un-tinted while tinting glowing edges & background
	float bg_luma = max(background_color.r, max(background_color.g, background_color.b));
	float void_preserve = clamp(smoothstep(0.01, 0.18, bg_luma) + fresnel * 0.85, 0.0, 1.0);

	float orange_w = smoothstep(0.0, 0.45, pulse_phase)
		* (1.0 - smoothstep(0.45, 0.65, pulse_phase));
	float cyan_w = smoothstep(0.45, 0.65, pulse_phase);
	float color_mix = orange_w / max(orange_w + cyan_w + 0.001, 0.001);

	vec4 fluid_tint = mix(cyan_fluid_color, orange_fluid_color, color_mix);
	float haze_alpha = clamp(
		(meniscus * 0.55 + fresnel * 0.65)
		* fluid_tint.a * depth_fade * haze_intensity * void_preserve,
		0.0,
		1.0
	);

	vec3 specular_glint = mix(vec3(0.35, 0.92, 1.0), vec3(1.0, 0.58, 0.18), color_mix)
		* pow(fresnel, 2.4) * (0.75 + active_surge * 0.85);
	vec3 final_rgb = mix(background_color, fluid_tint.rgb * (0.75 + meniscus * 0.65), haze_alpha)
		+ specular_glint * depth_fade * void_preserve;

	ALBEDO = final_rgb;
	ALPHA = clamp(depth_fade * 2.0, 0.0, 1.0);
}
