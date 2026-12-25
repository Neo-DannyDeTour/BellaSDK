// Shared procedural 3D noise, curl advection, and segment distance helpers for volumetric fog shaders.

#include "res://shaders/noise3d_common.gdshaderinc"

float volumetric_fbm3(vec3 p, float lacunarity) {
	float v = 0.0;
	float amp = 0.55;
	vec3 shift = vec3(13.7, 29.3, 7.1);
	for (int i = 0; i < 3; i++) {
		v += amp * value_noise3d(p);
		p = p * lacunarity + shift;
		amp *= 0.45;
	}
	return v;
}

// Tetrahedral finite-difference approximation for divergence-free 3D curl swirl.
vec3 volumetric_sample_curl(vec3 p, float t, vec3 drift_rate) {
	const float eps = 0.18;
	vec3 q = p + drift_rate * t;
	float n1 = value_noise3d(q + vec3(eps, 0.0, 0.0)) - value_noise3d(q - vec3(eps, 0.0, 0.0));
	float n2 = value_noise3d(q + vec3(0.0, eps, 0.0)) - value_noise3d(q - vec3(0.0, eps, 0.0));
	float n3 = value_noise3d(q + vec3(0.0, 0.0, eps)) - value_noise3d(q - vec3(0.0, 0.0, eps));
	vec3 grad_a = vec3(n1, n2, n3) / (2.0 * eps);

	vec3 q2 = q + vec3(31.4, 47.2, 19.8);
	float m1 = value_noise3d(q2 + vec3(eps, 0.0, 0.0)) - value_noise3d(q2 - vec3(eps, 0.0, 0.0));
	float m2 = value_noise3d(q2 + vec3(0.0, eps, 0.0)) - value_noise3d(q2 - vec3(0.0, eps, 0.0));
	float m3 = value_noise3d(q2 + vec3(0.0, 0.0, eps)) - value_noise3d(q2 - vec3(0.0, 0.0, eps));
	vec3 grad_b = vec3(m1, m2, m3) / (2.0 * eps);

	return cross(grad_a, grad_b);
}

vec3 closest_point_on_segment(vec3 p, vec3 a, vec3 b) {
	vec3 ab = b - a;
	float len_sq = max(dot(ab, ab), 0.0001);
	float t = clamp(dot(p - a, ab) / len_sq, 0.0, 1.0);
	return a + ab * t;
}
