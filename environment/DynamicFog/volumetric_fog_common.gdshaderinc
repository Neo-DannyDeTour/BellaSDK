// Shared procedural 3D noise, curl advection, and segment distance helpers for volumetric fog shaders.

float hash31(vec3 p) {
	p = fract(p * vec3(443.897, 441.423, 437.195));
	p += dot(p, p.yzx + 19.19);
	return fract((p.x + p.y) * p.z);
}

float value_noise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);

	float n000 = hash31(i + vec3(0.0, 0.0, 0.0));
	float n100 = hash31(i + vec3(1.0, 0.0, 0.0));
	float n010 = hash31(i + vec3(0.0, 1.0, 0.0));
	float n110 = hash31(i + vec3(1.0, 1.0, 0.0));
	float n001 = hash31(i + vec3(0.0, 0.0, 1.0));
	float n101 = hash31(i + vec3(1.0, 0.0, 1.0));
	float n011 = hash31(i + vec3(0.0, 1.0, 1.0));
	float n111 = hash31(i + vec3(1.0, 1.0, 1.0));

	float nx00 = mix(n000, n100, f.x);
	float nx10 = mix(n010, n110, f.x);
	float nx01 = mix(n001, n101, f.x);
	float nx11 = mix(n011, n111, f.x);

	float nxy0 = mix(nx00, nx10, f.y);
	float nxy1 = mix(nx01, nx11, f.y);

	return mix(nxy0, nxy1, f.z);
}

float volumetric_fbm3(vec3 p, float lacunarity) {
	float v = 0.0;
	float amp = 0.55;
	vec3 shift = vec3(13.7, 29.3, 7.1);
	for (int i = 0; i < 3; i++) {
		v += amp * value_noise(p);
		p = p * lacunarity + shift;
		amp *= 0.45;
	}
	return v;
}

// Tetrahedral finite-difference approximation for divergence-free 3D curl swirl.
vec3 volumetric_sample_curl(vec3 p, float t, vec3 drift_rate) {
	const float eps = 0.18;
	vec3 q = p + drift_rate * t;
	float n1 = value_noise(q + vec3(eps, 0.0, 0.0)) - value_noise(q - vec3(eps, 0.0, 0.0));
	float n2 = value_noise(q + vec3(0.0, eps, 0.0)) - value_noise(q - vec3(0.0, eps, 0.0));
	float n3 = value_noise(q + vec3(0.0, 0.0, eps)) - value_noise(q - vec3(0.0, 0.0, eps));
	vec3 grad_a = vec3(n1, n2, n3) / (2.0 * eps);

	vec3 q2 = q + vec3(31.4, 47.2, 19.8);
	float m1 = value_noise(q2 + vec3(eps, 0.0, 0.0)) - value_noise(q2 - vec3(eps, 0.0, 0.0));
	float m2 = value_noise(q2 + vec3(0.0, eps, 0.0)) - value_noise(q2 - vec3(0.0, eps, 0.0));
	float m3 = value_noise(q2 + vec3(0.0, 0.0, eps)) - value_noise(q2 - vec3(0.0, 0.0, eps));
	vec3 grad_b = vec3(m1, m2, m3) / (2.0 * eps);

	return cross(grad_a, grad_b);
}

vec3 closest_point_on_segment(vec3 p, vec3 a, vec3 b) {
	vec3 ab = b - a;
	float len_sq = max(dot(ab, ab), 0.0001);
	float t = clamp(dot(p - a, ab) / len_sq, 0.0, 1.0);
	return a + ab * t;
}
