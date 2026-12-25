shader_type canvas_item;

uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_nearest;

// 0: Off
// 1: Protanopia (Red-blind)
// 2: Deuteranopia (Green-blind)
// 3: Tritanopia (Blue-blind)
// 4: Achromatopsia (Monochrome)
// 5: 4-Way Split Screen Debug (Protanopia | Deuteranopia // Tritanopia | Achromatopsia)
uniform int mode = 0;

// Divider configuration for 4-way split view
uniform bool show_split_lines = true;
uniform vec4 split_line_color : source_color = vec4(0.0, 0.0, 0.0, 1.0);
uniform float split_line_thickness = 0.002;

vec3 rgb_to_lms(vec3 c) {
	float l = (17.8824 * c.r) + (43.5161 * c.g) + (4.11935 * c.b);
	float m = (3.45565 * c.r) + (27.1554 * c.g) + (3.86714 * c.b);
	float s = (0.0299566 * c.r) + (0.184309 * c.g) + (1.46709 * c.b);
	return vec3(l, m, s);
}

vec3 lms_to_rgb(vec3 lms) {
	float r = (0.0809444479 * lms.x) + (-0.130504409 * lms.y) + (0.116721066 * lms.z);
	float g = (-0.0102485335 * lms.x) + (0.0540193266 * lms.y) + (-0.113614708 * lms.z);
	float b = (-0.000365296938 * lms.x) + (-0.00412161469 * lms.y) + (0.693511405 * lms.z);
	return vec3(r, g, b);
}

vec3 apply_protanopia(vec3 c) {
	vec3 lms = rgb_to_lms(c);
	vec3 sim_lms = vec3(
		(2.02344 * lms.y) + (-2.52581 * lms.z),
		lms.y,
		lms.z
	);
	vec3 sim_rgb = clamp(lms_to_rgb(max(sim_lms, vec3(0.0))), 0.0, 1.0);
	vec3 err = c - sim_rgb;
	vec3 shift = vec3(
		0.0,
		(0.7 * err.r) + err.g,
		(0.7 * err.r) + err.b
	);
	return clamp(c + shift, 0.0, 1.0);
}

vec3 apply_deuteranopia(vec3 c) {
	vec3 lms = rgb_to_lms(c);
	vec3 sim_lms = vec3(
		lms.x,
		(0.494207 * lms.x) + (1.24827 * lms.z),
		lms.z
	);
	vec3 sim_rgb = clamp(lms_to_rgb(max(sim_lms, vec3(0.0))), 0.0, 1.0);
	vec3 err = c - sim_rgb;
	vec3 shift = vec3(
		(0.7 * err.g) + err.r,
		0.0,
		(0.7 * err.g) + err.b
	);
	return clamp(c + shift, 0.0, 1.0);
}

vec3 apply_tritanopia(vec3 c) {
	vec3 lms = rgb_to_lms(c);
	vec3 sim_lms = vec3(
		lms.x,
		lms.y,
		(-0.395913 * lms.x) + (0.801109 * lms.y)
	);
	vec3 sim_rgb = clamp(lms_to_rgb(max(sim_lms, vec3(0.0))), 0.0, 1.0);
	vec3 err = c - sim_rgb;
	vec3 shift = vec3(
		err.r + (0.5 * err.b),
		err.g - (0.5 * err.b),
		0.0
	);
	return clamp(c + shift, 0.0, 1.0);
}

float achromatopsia_luma(vec3 c) {
	float lum = dot(c, vec3(0.299, 0.587, 0.114));
	float hue_offset = (c.r - c.g) * 0.18 + (c.b - 0.5 * (c.r + c.g)) * 0.12;
	return clamp(lum + hue_offset, 0.0, 1.0);
}

vec3 apply_achromatopsia(vec3 c, vec2 uv, vec2 pixel_size) {
	float center = achromatopsia_luma(c);
	vec3 c_left = texture(screen_texture, uv - vec2(pixel_size.x, 0.0)).rgb;
	vec3 c_right = texture(screen_texture, uv + vec2(pixel_size.x, 0.0)).rgb;
	vec3 c_up = texture(screen_texture, uv - vec2(0.0, pixel_size.y)).rgb;
	vec3 c_down = texture(screen_texture, uv + vec2(0.0, pixel_size.y)).rgb;

	float avg_luma = (
		achromatopsia_luma(c_left)
		+ achromatopsia_luma(c_right)
		+ achromatopsia_luma(c_up)
		+ achromatopsia_luma(c_down)
	) * 0.25;

	float local_contrast = (center - avg_luma) * 1.5;
	float chroma_edge = length(c - (c_left + c_right + c_up + c_down) * 0.25);
	float edge_sign = center >= avg_luma ? 1.0 : -1.0;

	float enhanced = (center - 0.5) * 1.2 + 0.5 + local_contrast + edge_sign * chroma_edge * 0.25;
	return vec3(clamp(enhanced, 0.0, 1.0));
}

void fragment() {
	vec3 c = texture(screen_texture, SCREEN_UV).rgb;

	if (mode == 1) {
		c = apply_protanopia(c);
	} else if (mode == 2) {
		c = apply_deuteranopia(c);
	} else if (mode == 3) {
		c = apply_tritanopia(c);
	} else if (mode == 4) {
		c = apply_achromatopsia(c, SCREEN_UV, SCREEN_PIXEL_SIZE);
	} else if (mode == 5) {
		// 4-Way Quadrant Split:
		// [Top-Left: Protanopia]       | [Top-Right: Deuteranopia]
		// -----------------------------+--------------------------
		// [Bottom-Left: Tritanopia]    | [Bottom-Right: Achromatopsia]
		if (SCREEN_UV.x < 0.5 && SCREEN_UV.y < 0.5) {
			c = apply_protanopia(c);
		} else if (SCREEN_UV.x >= 0.5 && SCREEN_UV.y < 0.5) {
			c = apply_deuteranopia(c);
		} else if (SCREEN_UV.x < 0.5 && SCREEN_UV.y >= 0.5) {
			c = apply_tritanopia(c);
		} else {
			c = apply_achromatopsia(c, SCREEN_UV, SCREEN_PIXEL_SIZE);
		}

		// Optional divider crosshair overlay
		if (show_split_lines) {
			if (abs(SCREEN_UV.x - 0.5) < split_line_thickness || abs(SCREEN_UV.y - 0.5) < split_line_thickness) {
				c = split_line_color.rgb;
			}
		}
	}

	COLOR = vec4(clamp(c, 0.0, 1.0), 1.0);
}
