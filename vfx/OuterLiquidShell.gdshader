shader_type spatial;
// Use native alpha blending for the translucent liquid shell
render_mode specular_schlick_ggx, blend_mix;

uniform vec4 base_color : source_color = vec4(0.1, 0.25, 0.35, 0.4);
uniform float deformation_speed = 2.0;
uniform float deformation_strength = 0.08;

// --- Surface Ripple Uniforms ---
uniform float ripple_grid_size = 6.0;
uniform float ripple_frequency = 25.0;
uniform float ripple_speed = 1.0;
uniform float ripple_strength = 0.2;

// High quality, stable hash function for pseudo-randomness without slow sin() calculations
vec3 hash32(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yxz + 33.33);
    return fract((p3.xxy + p3.yzz) * p3.zyx);
}

// Computes the tangent-space ripple normal directly from the analytic UV height gradient
vec3 compute_ripple_normal(vec2 uv, float time, float grid_size, float strength) {
    vec2 scaled_uv = uv * grid_size;
    vec2 id = floor(scaled_uv);
    vec2 local_uv = fract(scaled_uv);
    vec2 grad = vec2(0.0);

    // Sample the current cell and 8 surrounding cells (3x3) in a single pass
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            vec2 offset = vec2(float(x), float(y));
            vec2 cell_id = id + offset;

            vec3 rand = hash32(cell_id);
            vec2 drop_pos = offset + rand.xy;
            vec2 d = local_uv - drop_pos;
            float dist = length(d);

            float drop_life = fract(time + rand.z);
            float current_radius = drop_life * 1.5;

            if (dist >= current_radius || dist <= current_radius - 0.5) {
                continue;
            }

            float t1 = clamp((current_radius - dist) / 0.15, 0.0, 1.0);
            float m1 = t1 * t1 * (3.0 - 2.0 * t1);
            float dm1_ddist = -(6.0 * t1 * (1.0 - t1)) / 0.15;

            float t2 = clamp((dist - (current_radius - 0.5)) / 0.4, 0.0, 1.0);
            float m2 = t2 * t2 * (3.0 - 2.0 * t2);
            float dm2_ddist = (6.0 * t2 * (1.0 - t2)) / 0.4;

            float mask = m1 * m2;
            float dmask_ddist = dm1_ddist * m2 + m1 * dm2_ddist;

            float phase = (dist - current_radius) * ripple_frequency + rand.z * 6.2831;
            float wave = sin(phase);
            float dwave_ddist = cos(phase) * ripple_frequency;

            float age_fade = 1.0 - drop_life;
            age_fade *= age_fade;

            float dh_ddist = (dwave_ddist * mask + wave * dmask_ddist) * age_fade;
            vec2 dir = d / max(dist, 0.0001);
            grad += dir * dh_ddist;
        }
    }

    return normalize(vec3(-grad * strength, 1.0));
}

void vertex() {
    // Generate organic ripples over the sphere surface (Shape Deformation)
    float wave_x = sin(VERTEX.y * 4.0 + TIME * deformation_speed);
    float wave_y = cos(VERTEX.x * 4.0 + TIME * deformation_speed * 1.2);
    float combined_wave = (wave_x + wave_y) * 0.5;

    VERTEX += NORMAL * combined_wave * deformation_strength;
}

void fragment() {
    // 1. Generate Tangent-Space Ripple Normal
    vec3 ripple_normal = compute_ripple_normal(UV, TIME * ripple_speed, ripple_grid_size, ripple_strength);
    NORMAL_MAP = ripple_normal;

    // 2. Final Output (native blend_mix alpha blending)
    ALBEDO = base_color.rgb;
    ALPHA = base_color.a;

    ROUGHNESS = 0.1;
    METALLIC = 0.9;

    float fresnel = sqrt(max(1.0 - dot(NORMAL, VIEW), 0.0));
    EMISSION = vec3(0.1, 0.3, 0.5) * fresnel * 0.5;
}
