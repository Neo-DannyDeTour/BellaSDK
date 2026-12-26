shader_type canvas_item;

// This grabs the rendered game world behind the UI
uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_nearest;

// Target highlight color and blend weight for aim assist locking
uniform vec4 target_tint : source_color = vec4(1.0, 0.2, 0.2, 1.0);
uniform float target_tint_weight : hint_range(0.0, 1.0) = 0.0;
// Non-color lock-on corner bracket visibility weight for aim assist locking
uniform float lock_bracket_weight : hint_range(0.0, 1.0) = 0.0;
// Non-color luminance-adaptive focus ring weight when aiming at an interactable
uniform float focus_ring_weight : hint_range(0.0, 1.0) = 0.0;

void fragment() {
    // 1. Get the color of the screen exactly behind this pixel
    vec4 screen_color = texture(screen_texture, SCREEN_UV);

    // 2. Calculate how bright the background is (Standard Luminance formula)
    float brightness = dot(screen_color.rgb, vec3(0.299, 0.587, 0.114));

    // 3. Get the shape and transparency of your actual UI circle texture
    vec4 circle_texture = texture(TEXTURE, UV);

    // 4. If the background brightness is > 0.5 (light), make the circle black.
    //    If it's < 0.5 (dark), make the circle white.
    vec3 base_color = mix(vec3(1.0), vec3(0.0), step(0.5, brightness));
    vec3 final_color = mix(base_color, target_tint.rgb, target_tint_weight);

    // 5. Draw non-color luminance-adaptive corner lock-on brackets when aim assist locks
    float bracket_alpha = 0.0;
    if (lock_bracket_weight > 0.001) {
        vec2 edge = min(UV, 1.0 - UV);
        float margin = 0.06;
        float thickness = 0.08;
        float arm_length = 0.30;
        float in_h_arm = step(margin, edge.y) * step(edge.y, margin + thickness)
            * step(margin, edge.x) * step(edge.x, margin + arm_length);
        float in_v_arm = step(margin, edge.x) * step(edge.x, margin + thickness)
            * step(margin, edge.y) * step(edge.y, margin + arm_length);
        bracket_alpha = clamp(in_h_arm + in_v_arm, 0.0, 1.0) * lock_bracket_weight;
    }

    // 6. Draw subtle luminance-adaptive focus ring when aiming at an interactable
    float ring_alpha = 0.0;
    if (focus_ring_weight > 0.001) {
        float dist = distance(UV, vec2(0.5));
        float inner_edge = smoothstep(0.32, 0.35, dist);
        float outer_edge = 1.0 - smoothstep(0.43, 0.46, dist);
        ring_alpha = clamp(inner_edge * outer_edge, 0.0, 1.0) * focus_ring_weight * 0.9;
    }

    vec3 bracket_color = mix(base_color, target_tint.rgb, target_tint_weight * 0.35);
    float overlay_alpha = max(bracket_alpha, ring_alpha);
    vec3 overlay_color = bracket_alpha >= ring_alpha ? bracket_color : base_color;
    vec3 out_color = overlay_alpha > circle_texture.a ? overlay_color : final_color;
    float out_alpha = max(circle_texture.a, overlay_alpha);

    // 7. Output the color, preserving reticle alpha, focus ring, and lock-on brackets
    COLOR = vec4(out_color, out_alpha);
}
