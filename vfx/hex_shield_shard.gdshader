shader_type spatial;
render_mode blend_add, depth_draw_opaque, cull_disabled, unshaded;

// Shared visual configuration synced from the shattered HexShield material.
uniform vec4 base_color : source_color = vec4(0.02, 0.45, 1.0, 1.0);
uniform vec4 rim_color : source_color = vec4(0.55, 0.95, 1.0, 1.0);
uniform vec4 hit_color : source_color = vec4(1.0, 0.06, 0.04, 1.0);
uniform float hex_density : hint_range(1.0, 12.0) = 3.8;
uniform float emission_energy : hint_range(0.5, 10.0) = 3.0;
uniform float scatter_distance : hint_range(0.5, 5.0) = 1.6;
uniform float shatter_progress : hint_range(0.0, 1.0) = 0.0;

varying vec2 v_hex_pos;
varying float v_life;
varying float v_red_factor;
varying float v_energy;

// Flat-top regular hexagon SDF.
float sd_hex(vec2 p, float r) {
	const vec3 k = vec3(-0.866025404, 0.5, 0.577350269);
	p = abs(p);
	p -= 2.0 * min(dot(k.xy, p), 0.0) * k.xy;
	p -= vec2(clamp(p.x, -k.z * r, k.z * r), r);
	return length(p) * sign(p.y);
}

void vertex() {
	// INSTANCE_CUSTOM packs orig_meter.xy and per-cell random seed rnd.xy.
	vec2 orig_meter = INSTANCE_CUSTOM.xy;
	vec2 rnd = INSTANCE_CUSTOM.zw;

	float progress = clamp(shatter_progress, 0.0, 1.0);
	float ease_p = 1.0 - pow(1.0 - progress, 2.2);

	vec2 radial = normalize(orig_meter + (rnd - 0.5) * 0.35 + vec2(0.0001));
	vec2 rand_dir = normalize(rnd * 2.0 - 1.0 + vec2(0.001));
	vec2 fly_dir = normalize(mix(radial, rand_dir, 0.55));
	float speed = mix(0.8, 2.4, fract(rnd.x * 17.3));
	float life = clamp(1.0 - progress * mix(0.95, 1.45, rnd.y), 0.0, 1.0);

	vec2 moved_meter = orig_meter + fly_dir * ease_p * speed * scatter_distance;
	float tumble = max(0.28, abs(cos(ease_p * 5.5 + rnd.y * 6.28318)));
	float angle = (rnd.x - 0.5) * ease_p * 10.0;
	float ca = cos(-angle);
	float sa = sin(-angle);

	vec2 local_hex = VERTEX.xy * 1.1;
	v_hex_pos = local_hex;
	v_life = life;
	v_red_factor = clamp(progress * (1.0 - life) * 0.9, 0.0, 1.0);
	v_energy = mix(0.35, 0.95, fract(rnd.x * 7.13 + rnd.y * 13.7));

	float active_scale = step(0.01, life) * life;
	vec2 scaled = vec2(local_hex.x * tumble, local_hex.y) * active_scale;
	vec2 rotated = mat2(vec2(ca, -sa), vec2(sa, ca)) * scaled;
	vec2 pos_meter = moved_meter + rotated / max(hex_density, 0.001);

	VERTEX = vec3(pos_meter.x, pos_meter.y, 0.0);
}

void fragment() {
	if (v_life <= 0.01) {
		discard;
	}

	float hex_d = sd_hex(v_hex_pos, 0.44);
	float hex_fill = 1.0 - smoothstep(-0.07, 0.015, hex_d);
	if (hex_fill <= 0.001) {
		discard;
	}

	float hex_rim = smoothstep(-0.22, -0.02, hex_d) * hex_fill;
	vec3 cyan_col = mix(base_color.rgb, rim_color.rgb, clamp(hex_rim * 0.5, 0.0, 1.0));
	vec3 col = mix(cyan_col, hit_color.rgb, v_red_factor);

	float alpha = hex_fill * (0.12 + 0.55 * v_energy + 0.38 * hex_rim) * v_life;
	ALBEDO = col * emission_energy;
	ALPHA = clamp(alpha, 0.0, 1.0);
}
