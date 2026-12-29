shader_type canvas_item;
render_mode unshaded;
#include "res://places/b/light.gdshaderinc"

uniform vec2 parallax = vec2(0.0);

vec3 shoreline(vec3 paint, float left, float t) {
	float hearth = smoothstep(0.13, 0.39, paint.r - paint.b)
			* smoothstep(0.49, 0.87, paint.r);
	vec3 rgb = palette(paint, left);
	return mix(rgb, paint * vec3(1.15, 0.96, 0.86) * flame(t), hearth * (1.0 - 0.37 * conditions.y));
}

void fragment() {
	// Берег, линия воды и отражение получают одни координаты.
	// На внешних кромках сдвиг по нормали к краю сходит к нулю.
	vec2 uv = UV - parallax * smoothstep(vec2(0.0), vec2(0.08), min(UV, vec2(1.0) - UV));
	vec2 p = uv * vec2(1280.0, 720.0);
	float t = conditions.x;
	float day = conditions.y;
	float wet = conditions.z;
	float wind = conditions.w;
	float left = halo((p - vec2(346.0, 35.0)) / vec2(330.0, 257.0));
	vec3 rgb;
	if (p.y < 240.0) {
		vec3 paint = texture(TEXTURE, vec2(uv.x, uv.y * 3.0)).rgb;
		rgb = shoreline(paint, left, t);
		float haze = wash((p - vec2(10.0 * t + wind * 41.0 * sin(t * 0.32), 0.0)) / vec2(155.0, 17.0));
		float bank = halo((p - vec2(472.0, 174.0)) / vec2(404.0, 26.0));
		rgb += mix(vec3(0.04, 0.10, 0.13), vec3(0.24, 0.21, 0.16), day)
				* haze * (bank + wet * 0.34);
		rgb += left * left * vec3(0.08, 0.16, 0.20) * (1.0-day) * (1.0-wet);
	} else {
		// In the near opening the water is wider, the reflection shorter and more broken.
		float close = smoothstep(380.0, 580.0, p.y);
		float depth = mix(p.y - 240.0, 65.0 + (p.y - 580.0) * 0.46, close);
		float size = 0.78 + depth * 0.006 + close * 0.6;
		float speed = 0.86 * t + 0.32 * wind * sin(1.47 * t);
		vec2 q = vec2(p.x / (39.0 * size), log(1.0 + depth / 67.0) * 38.0);
		float swell = wash(q * vec2(0.49, 0.38) - vec2(speed * 0.65, speed * 0.74));
		float band = wash(q + vec2(-speed * 1.7, speed * 1.19) + swell * 2.0);
		float ripple = wash(q * vec2(1.83, 2.24) + vec2(speed * 1.1, -speed * 1.6) + band);
		float slope = (band - 0.5) * 0.80 + (ripple - 0.5) * (0.55 + 0.33 * wet);
		float chop = (0.68 + 0.61 * wind + wet * 0.24) * smoothstep(0.0, 16.0, depth);
		vec2 reflected = vec2(p.x + (swell - 0.5) * chop * 34.0 + slope * 17.0,
				240.0 - depth * 1.28 + slope * (40.0 + depth * 0.58) * chop);
		vec3 paint = texture(TEXTURE, clamp(reflected / vec2(1280.0, 240.0), vec2(0.002), vec2(0.998))).rgb;
		vec3 water = palette(vec3(0.145, 0.28, 0.335), left);
		rgb = mix(water, shoreline(paint, left, t), 0.54 + 0.21 * slope - 0.13 * wet);
		rgb *= 0.89 + 0.41 * slope + 0.18 * swell;
		float sky = halo(vec2((reflected.x - 389.0) / (75.0 + depth * 0.56), 0.0));
		float lit = halo(vec2((reflected.x - 798.0) / 23.0, 0.0))
				+ halo(vec2((reflected.x - 166.0) / 32.0, 0.0))
				+ halo(vec2((reflected.x - 1044.0) / 32.0, 0.0))
				+ halo(vec2((reflected.x - 548.0) / 10.0, 0.0)) * 0.6;
		float crest = smoothstep(0.19, 0.43, slope);
		rgb += mix(vec3(0.47, 0.82, 1.0), vec3(1.0, 0.97, 0.78), day)
				* (sky * 0.23 + (0.12 + sky * 0.83) * crest) * (1.0 - 0.58 * wet);
		rgb += vec3(1.0, 0.49, 0.12) * lit * (crest * 1.23 + 0.21 * band)
				* (1.0 - 0.52 * day) * flame(t);
		float shade = 0.48 + 0.51 * smoothstep(590.0, 710.0, p.y);
		rgb *= mix(1.0, shade, close);
	}
	rgb += (fleck(floor(UV * vec2(1280.0, 720.0))) - 0.5) * 0.029;
	COLOR = vec4(rgb, 1.0);
}
