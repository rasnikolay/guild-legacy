// Absolute seconds, daylight, moisture, wind.
uniform vec4 conditions = vec4(0.0, 0.78, 0.0, 0.35);
uniform vec3 temperature = vec3(1.0);

float fleck(vec2 cell) {
	vec3 v = fract(vec3(cell.xyx) * vec3(0.1031, 0.11369, 0.13787));
	v += dot(v, v.yzx + 19.19);
	return fract((v.x + v.y) * v.z);
}

float wash(vec2 p) {
	vec2 cell = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(fleck(cell), fleck(cell + vec2(1, 0)), f.x),
			mix(fleck(cell + vec2(0, 1)), fleck(cell + vec2(1, 1)), f.x), f.y);
}

float halo(vec2 offset) {
	return 1.0 / (1.0 + dot(offset, offset));
}

float flame(float t) {
	return 0.94 + 0.044 * sin(7.7*t) + 0.026 * sin(17.2*t + sin(3.0*t)) + 0.03 * sin(2.1*t);
}

vec3 palette(vec3 base, float sky_light) {
	float day = conditions.y;
	float wet = conditions.z;
	float value = dot(base, vec3(0.26, 0.61, 0.13));
	vec3 cold = base * vec3(0.25, 0.41, 0.61) + vec3(0.05, 0.13, 0.19) * value * value;
	vec3 clear = base * vec3(0.88, 0.93, 0.99) + sky_light * value * vec3(0.28, 0.17, 0.05);
	vec3 result = mix(cold, clear, day) * temperature;
	return mix(result, result * vec3(0.69, 0.76, 0.81) + value * vec3(0.05, 0.075, 0.10), wet);
}
