shader_type spatial;
// Blend mix combined with screen sampling gives us the high contrast inversion needed for sunlight.
render_mode unshaded, blend_mix, depth_test_disabled, cull_back;

global uniform bool visual_safety_photosensitivity;

uniform vec4 highlight_color : source_color = vec4(0.0, 1.0, 0.5, 1.0);
uniform float blink_speed : hint_range(0.0, 20.0) = 8.0;
uniform float min_intensity : hint_range(0.0, 1.0) = 0.2;
uniform float max_intensity : hint_range(0.0, 5.0) = 1.0;

// Required to calculate color inversion for extreme sunlight visibility
uniform sampler2D screen_texture : hint_screen_texture, filter_linear;

void fragment() {
	// abs(dot(NORMAL, VIEW)) keeps single-sided flat 3D surfaces visible from any angle.
	float fresnel = pow(1.0 - clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0), 1.5);
	float rim_alpha = clamp(fresnel + 0.25, 0.0, 1.0);

	float effective_blink_speed = visual_safety_photosensitivity ? 0.0 : blink_speed;
	float pulse = (sin(TIME * effective_blink_speed) + 1.0) / 2.0;
	float current_intensity = mix(min_intensity, max_intensity, pulse);

	// Sunlight check: Read the existing screen pixels behind the overlay and invert them
	vec3 background_color = texture(screen_texture, SCREEN_UV).rgb;
	vec3 inverted_background = vec3(1.0) - background_color;

	// Mix the inverted screen color with the chosen highlight color
	vec3 final_color = mix(inverted_background, highlight_color.rgb, 0.65);

	ALBEDO = final_color;
	ALPHA = current_intensity * rim_alpha;
}
