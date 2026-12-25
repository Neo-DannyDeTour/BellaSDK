shader_type canvas_item;

uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_nearest;
const int RADIUS = 3;

void fragment() {
    vec2 tex_size = SCREEN_PIXEL_SIZE;

    vec3 means[4] = vec3[](vec3(0.0), vec3(0.0), vec3(0.0), vec3(0.0));
    vec3 variances[4] = vec3[](vec3(0.0), vec3(0.0), vec3(0.0), vec3(0.0));

    float samples = float((RADIUS + 1) * (RADIUS + 1));

    for (int x = -RADIUS; x <= RADIUS; x++) {
        for (int y = -RADIUS; y <= RADIUS; y++) {
            vec3 color = texture(screen_texture, SCREEN_UV + vec2(float(x), float(y)) * tex_size).rgb;
            vec3 color_sq = color * color;

            if (x >= 0 && y >= 0) {
                means[0] += color;
                variances[0] += color_sq;
            }
            if (x >= 0 && y <= 0) {
                means[1] += color;
                variances[1] += color_sq;
            }
            if (x <= 0 && y >= 0) {
                means[2] += color;
                variances[2] += color_sq;
            }
            if (x <= 0 && y <= 0) {
                means[3] += color;
                variances[3] += color_sq;
            }
        }
    }

    float min_variance = 100.0;
    vec3 final_color = vec3(0.0);

    for (int k = 0; k < 4; k++) {
        means[k] /= samples;
        variances[k] = abs(variances[k] / samples - means[k] * means[k]);
        float total_variance = variances[k].r + variances[k].g + variances[k].b;

        if (total_variance < min_variance) {
            min_variance = total_variance;
            final_color = means[k];
        }
    }

    COLOR = vec4(final_color, 1.0);
}
