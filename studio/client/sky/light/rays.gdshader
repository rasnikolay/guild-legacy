shader_type canvas_item;
render_mode unshaded, blend_add;

uniform float sun = 0.0;
uniform vec4 sway;
uniform vec4 flow;

varying vec2 point;

void vertex() {
	point = VERTEX;
}

float hash1(float x) {
	float h = fract(x * 0.1031);
	h *= h + 33.33;
	return fract(2.0 * h * h);
}

float variation(float x) {
	float i = floor(x);
	float f = smoothstep(0.0, 1.0, fract(x));
	return mix(hash1(i), hash1(i + 1.0), f);
}

float lobe(float x, float width) {
	float d = x / width;
	return exp2(-d * d);
}

// Поперечный профиль в плоскости просвета. С глубиной полутени сливаются.
float aperture(float u, float depth) {
	float blur = 6.0 * depth;
	float shafts = 0.49 * lobe(u + 82.0 + 5.0 * sway.x, 19.0 + blur)
		+ 0.28 * lobe(u + 126.0 - 4.0 * sway.y, 6.0 + blur)
		+ 0.96 * lobe(u - 3.0 * sway.z, 34.0 + blur)
		+ 0.59 * lobe(u - 65.0 + 6.0 * sway.w, 12.0 + blur)
		+ 0.22 * lobe(u - 119.0 - 8.0 * sway.x, 26.0 + blur);
	float leaves = variation((u + 12.0 * sway.x) / 26.0 + 7.3);
	float small_gaps = variation((u + 5.0 * sway.y - 2.0 * sway.z) / 8.0 + 31.7);
	float edges = variation((u + 2.0 * sway.w) / 3.3 + 92.4);
	float transmission = 0.37 + 0.63 * smoothstep(0.16, 0.85, leaves);
	transmission *= mix(0.51, 1.0, small_gaps) * mix(0.79, 1.0, edges);
	return shafts * mix(transmission, 0.51, depth * 0.58);
}

vec3 grain_seed(vec2 cell) {
	vec3 h = fract(cell.xyx * vec3(0.1031, 0.1030, 0.0973));
	h += dot(h, h.yxz + 33.33);
	return fract((h.xxy + h.yzz) * h.zyx);
}

float dust(vec2 p) {
	vec2 grid = p / 51.0 - flow.xy;
	vec3 seed = grain_seed(mod(floor(grid), vec2(64.0)));
	vec2 turn = seed.xy * 2.0 - 1.0;
	vec2 eddy = vec2(dot(turn, flow.zw), dot(turn, vec2(-flow.w, flow.z)));
	vec2 delta = 51.0 * (fract(grid) - 0.5 - 0.29 * turn - 0.065 * eddy);
	float radius = mix(0.68, 1.65, seed.z * seed.z);
	float d2 = dot(delta, delta) / (radius * radius);
	float core = exp2(-d2);
	float halo = 0.105 * exp2(-0.25 * d2);
	float edge = 1.0 - smoothstep(8.0, 12.0, d2);
	return (core + halo) * edge * smoothstep(0.18, 0.83, seed.z);
}

void fragment() {
	// Проекция к верхней кромке от удалённого источника (-454, -1000).
	float u = (point.x - 346.0 - 0.8 * point.y) / (1.0 + 0.001 * point.y);
	float depth = point.y / 640.0;
	float direct = aperture(u, depth);
	float fringe = 1.0 - smoothstep(145.0, 218.0, abs(u));
	float air = 0.85 + 0.15 * variation(point.y / 147.0 + u / 96.0 + 0.36 * sway.z);
	float falloff = exp2(-2.0 * depth) * (1.0 - smoothstep(0.60, 0.99, depth));
	float center = 1.0 - smoothstep(130.0, 310.0, abs(point.x - 640.0));
	float visibility = 1.0 - 0.84 * center * smoothstep(212.0, 399.0, point.y);
	float scatter = (0.32 * direct + 0.046 * lobe(u, 107.0)) * air;
	float motes = 0.76 * dust(point) * smoothstep(0.028, 0.29, direct);
	vec3 tint = mix(vec3(1.0, 0.72, 0.42), vec3(1.0, 0.91, 0.70), sun);
	float alpha = sun * visibility * falloff * fringe * mix(scatter, 1.0, motes);
	COLOR *= vec4(tint, alpha);
}
