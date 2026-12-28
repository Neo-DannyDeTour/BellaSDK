shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back;

global uniform bool visual_safety_photosensitivity;

instance uniform int border_mode = 1;

uniform vec4 power_source_base_color : source_color = vec4(0.06, 0.42, 0.16, 1.0);
uniform vec4 power_source_dot_color : source_color = vec4(0.35, 1.0, 0.55, 1.0);
uniform vec4 unpowered_color : source_color = vec4(1.0, 0.72, 0.10, 1.0);
uniform vec4 activated_color : source_color = vec4(0.12, 0.96, 0.34, 1.0);
uniform float chase_speed = 0.65;
uniform float pulse_speed = 2.2;
uniform float ring_base_energy = 0.9;
uniform float dot_peak_energy = 4.2;
uniform float static_green_energy = 2.8;
uniform float pulse_min_energy = 0.35;
uniform float pulse_max_energy = 2.4;

void fragment() {
	// Soft bezel falloff along UV.y to read as a recessed frosted lens.
	float inner_edge = smoothstep(0.0, 0.22, UV.y);
	float outer_edge = smoothstep(1.0, 0.78, UV.y);
	float lens_mask = inner_edge * outer_edge;

	vec3 base_albedo = vec3(0.04, 0.05, 0.04);
	vec3 emit_col = vec3(0.0);
	float emit_energy = 0.0;

	if (border_mode == 0) {
		if (!visual_safety_photosensitivity) {
			float head = fract(TIME * chase_speed);
			float d = fract(head - UV.x);
			float tail = exp(-d * 10.0);
			float dot_glow = exp(-min(d, 1.0 - d) * 38.0);
			float accent = clamp(dot_glow + tail * 0.45, 0.0, 1.0);
			emit_col = mix(power_source_base_color.rgb, power_source_dot_color.rgb, accent);
			emit_energy = mix(ring_base_energy, dot_peak_energy, accent);
			base_albedo = mix(power_source_base_color.rgb * 0.25, power_source_dot_color.rgb * 0.35, accent);
		} else {
			emit_col = power_source_base_color.rgb;
			emit_energy = ring_base_energy + 0.55;
			base_albedo = power_source_base_color.rgb * 0.30;
		}
	} else if (border_mode == 1) {
		float wave = 0.6;
		if (!visual_safety_photosensitivity) {
			wave = 0.5 - 0.5 * cos(TIME * pulse_speed);
		}
		emit_col = unpowered_color.rgb;
		emit_energy = mix(pulse_min_energy, pulse_max_energy, wave);
		base_albedo = unpowered_color.rgb * 0.28;
	} else {
		emit_col = activated_color.rgb;
		emit_energy = static_green_energy;
		base_albedo = activated_color.rgb * 0.32;
	}

	ALBEDO = base_albedo;
	ROUGHNESS = 0.28;
	METALLIC = 0.05;
	EMISSION = emit_col * emit_energy * lens_mask;
}
