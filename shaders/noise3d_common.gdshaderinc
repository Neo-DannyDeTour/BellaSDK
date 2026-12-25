// Shared procedural 3D hash, trilinear value noise, and 3-octave FBM helpers.
// Preserves exact hash constants for visual parity across environment, prop, interactable, and VFX shaders.

// --- Variant 1: vec3(443.897, 441.423, 437.195) + p.yzx + 19.19 ---

float hash31(vec3 p) {
	p = fract(p * vec3(443.897, 441.423, 437.195));
	p += dot(p, p.yzx + 19.19);
	return fract((p.x + p.y) * p.z);
}

float value_noise3d(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(
			mix(hash31(i + vec3(0.0, 0.0, 0.0)), hash31(i + vec3(1.0, 0.0, 0.0)), f.x),
			mix(hash31(i + vec3(0.0, 1.0, 0.0)), hash31(i + vec3(1.0, 1.0, 0.0)), f.x),
			f.y
		),
		mix(
			mix(hash31(i + vec3(0.0, 0.0, 1.0)), hash31(i + vec3(1.0, 0.0, 1.0)), f.x),
			mix(hash31(i + vec3(0.0, 1.0, 1.0)), hash31(i + vec3(1.0, 1.0, 1.0)), f.x),
			f.y
		),
		f.z
	);
}

float fbm3d(vec3 p, float lacunarity, vec3 shift) {
	float v = 0.0;
	float amp = 0.5;
	for (int i = 0; i < 3; i++) {
		v += value_noise3d(p) * amp;
		p = p * lacunarity + shift;
		amp *= 0.5;
	}
	return v;
}

// --- Variant 2: 0.1031 + p.zyx + 31.32 ---

float hash31_01031(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

float value_noise3d_01031(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(
			mix(hash31_01031(i + vec3(0.0, 0.0, 0.0)), hash31_01031(i + vec3(1.0, 0.0, 0.0)), f.x),
			mix(hash31_01031(i + vec3(0.0, 1.0, 0.0)), hash31_01031(i + vec3(1.0, 1.0, 0.0)), f.x),
			f.y
		),
		mix(
			mix(hash31_01031(i + vec3(0.0, 0.0, 1.0)), hash31_01031(i + vec3(1.0, 0.0, 1.0)), f.x),
			mix(hash31_01031(i + vec3(0.0, 1.0, 1.0)), hash31_01031(i + vec3(1.0, 1.0, 1.0)), f.x),
			f.y
		),
		f.z
	);
}

float fbm3d_01031(vec3 p, float lacunarity, vec3 shift) {
	float v = 0.0;
	float amp = 0.5;
	for (int i = 0; i < 3; i++) {
		v += value_noise3d_01031(p) * amp;
		p = p * lacunarity + shift;
		amp *= 0.5;
	}
	return v;
}

// --- Variant 3: 0.1031 + p.yzx + 33.33 ---

float hash31_01031_yzx(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}

float value_noise3d_01031_yzx(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(
			mix(hash31_01031_yzx(i + vec3(0.0, 0.0, 0.0)), hash31_01031_yzx(i + vec3(1.0, 0.0, 0.0)), f.x),
			mix(hash31_01031_yzx(i + vec3(0.0, 1.0, 0.0)), hash31_01031_yzx(i + vec3(1.0, 1.0, 0.0)), f.x),
			f.y
		),
		mix(
			mix(hash31_01031_yzx(i + vec3(0.0, 0.0, 1.0)), hash31_01031_yzx(i + vec3(1.0, 0.0, 1.0)), f.x),
			mix(hash31_01031_yzx(i + vec3(0.0, 1.0, 1.0)), hash31_01031_yzx(i + vec3(1.0, 1.0, 1.0)), f.x),
			f.y
		),
		f.z
	);
}

float fbm3d_01031_yzx(vec3 p, float lacunarity, vec3 shift) {
	float v = 0.0;
	float amp = 0.5;
	for (int i = 0; i < 3; i++) {
		v += value_noise3d_01031_yzx(p) * amp;
		p = p * lacunarity + shift;
		amp *= 0.5;
	}
	return v;
}
