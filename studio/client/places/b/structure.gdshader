shader_type canvas_item;
render_mode unshaded;
#include "res://places/b/light.gdshaderinc"

float lamp(vec2 p, vec2 center, float size, float time) {
	vec2 offset = (p - center) / size;
	float inner = halo(offset);
	return (inner * inner + 0.30 * halo(offset * 0.48)) * flame(time);
}

// Conservative inner contour of the exposed paving in structure.svg (1280 x 720).
float paving_mask(vec2 p) {
	float across = (p.x - 640.0) / 640.0;
	float back = 320.0 + 13.0 * across * across;
	back += 31.0 * (1.0 - smoothstep(251.0, 318.0, p.x));
	back += 37.0 * smoothstep(919.0, 978.0, p.x);
	float depth = smoothstep(back, back + 21.0, p.y) * (1.0 - smoothstep(515.0, 536.0, p.y));

	// Follow the rope at left and the two near corners, fading in on the floor side.
	float start_x = 220.0 - 92.0 * smoothstep(425.0, 467.0, p.y)
			+ 38.0 * smoothstep(484.0, 512.0, p.y);
	float end_x = 1153.0 - 55.0 * smoothstep(460.0, 494.0, p.y);
	return depth * smoothstep(start_x, start_x + 60.0, p.x)
			* (1.0 - smoothstep(end_x - 48.0, end_x, p.x));
}

void fragment() {
	vec2 p = UV * vec2(1280.0, 720.0);
	float t = conditions.x;
	float day = conditions.y;
	float wet = conditions.z;
	vec4 paint = texture(TEXTURE, UV);
	float light_pool = halo((p - vec2(362.0, 320.0)) / vec2(463.0, 262.0));
	float cloud = wash((p - vec2(9.0 * t + 21.0 * conditions.w * sin(0.39 * t), 0.0)) / vec2(233.0, 176.0));
	vec3 rgb = palette(paint.rgb, light_pool * (0.66 + cloud * 0.59));
	float left = lamp(p, vec2(162.0, 211.0), 43.0, t);
	float right = lamp(p, vec2(1017.0, 230.0), 33.0, t + 0.42);
	float warmth = (left + right) * (1.0 - 0.61 * day);
	float diffuse_area = smoothstep(319.0, 339.0, p.y) * (1.0 - smoothstep(520.0, 542.0, p.y));
	float pools = halo((p - vec2(147.0, 355.0)) / vec2(102.0, 55.0)) * flame(t)
			+ halo((p - vec2(1065.0, 343.0)) / vec2(96.0, 48.0)) * flame(t + 0.42);
	rgb += vec3(1.0, 0.46, 0.13) * pools * (1.0 - 0.6 * day) * diffuse_area * 0.43;
	if (wet > 0.0 && p.y > 320.0 && p.y < 536.0) {
		float pools_mask = wash(p / vec2(83.0, 14.0)) + 0.33 * wash(p / vec2(23.0, 3.0));
		float film = smoothstep(0.71, 0.92, pools_mask) * paving_mask(p) * wet;
		float sparkle = wash(p / vec2(12.0, 2.3) - vec2(t, 1.6 * t));
		float glint = halo((p - vec2(401.0, 393.0)) / vec2(161.0, 117.0));
		vec3 reflected = vec3(0.38, 0.55, 0.64) * (0.12 + 0.23 * glint / (1.0 + 0.8 * glint))
				+ vec3(1.0, 0.57, 0.22) * pools * 0.36;
		rgb += film * reflected * (0.23 + 0.33 * sparkle);
	}
	float grain = (fleck(floor(p)) - 0.5) * 0.055;
	float stain = wash(p / vec2(19.0, 6.0)) + wash(p / vec2(5.0, 2.5)) - 1.0;
	rgb += grain + stain * 0.065;
	rgb += vec3(0.62, 0.29, 0.081) * warmth;
	float glass = smoothstep(0.39, 0.64, paint.r - paint.b) * smoothstep(0.72, 0.94, paint.r);
	rgb = mix(rgb, paint.rgb * 1.14, glass);
	float glow = clamp(warmth * 0.61 - 0.011, 0.0, 0.65);
	COLOR = vec4(mix(vec3(1.0, 0.51, 0.14), rgb, paint.a), paint.a + glow * (1.0 - paint.a));
}
