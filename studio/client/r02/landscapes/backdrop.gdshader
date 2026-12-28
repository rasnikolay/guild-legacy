shader_type canvas_item;
render_mode unshaded;

uniform bool grove;
uniform int scene_id = 1;
uniform float room = 1.0;
uniform float seconds;
uniform float passage;

float hash(vec2 p) {
	vec3 q = fract(p.xyx * vec3(0.1031, 0.1030, 0.0973));
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

float noise_at(vec2 p) {
	vec2 cell = floor(p);
	vec2 w = smoothstep(vec2(0.0), vec2(1.0), fract(p));
	float top = mix(hash(cell), hash(cell + vec2(1.0, 0.0)), w.x);
	float bottom = mix(hash(cell + vec2(0.0, 1.0)), hash(cell + vec2(1.0)), w.x);
	return mix(top, bottom, w.y);
}

float bell(float x) {
	return exp2(-x * x);
}

void fragment() {
	// Левое поле занимает [-1280, 0), правое [0, 1280). Номер определяет
	// разворот рисунка и мировую координату дымки даже при прямом входе.
	vec2 p = UV * vec2(2560.0, 720.0) - vec2(1280.0, 0.0);
	float index = room - 2.0 + step(0.0, p.x);
	float u = fract(p.x / 1280.0);
	if (index == 1.0) {
		u = 1.0 - u;
	}
	vec3 paint = texture(TEXTURE, vec2(u, UV.y)).rgb;

	// На стыке продолжаем открытый участок земли из середины той же арены.
	// Рваный край остаётся на месте, над ним движется только воздух.
	float path = bell((p.y - 390.0) / 108.0);
	float join = 0.0;
	if (passage > 0.0 && abs(p.x) < 400.0) {
		float edge = noise_at(p / vec2(40.0, 23.0)) - 0.5;
		float width = 145.0 + 130.0 * path + 78.0 * edge;
		join = passage * (1.0 - smoothstep(width - 73.0, width + 76.0, abs(p.x)));
		vec2 trail = vec2(0.5 + p.x / 1400.0, (390.0 + (p.y - 390.0) * 0.87) / 720.0);
		paint = mix(paint, texture(TEXTURE, trail).rgb, join);
	}

	float blend = max(0.01, passage * 260.0);
	float tone = min(2.0, room - 2.0 + smoothstep(-blend, blend, p.x));
	float mist = 1.0 - abs(tone - 1.0);
	float dusk = max(0.0, tone - 1.0);
	vec3 tint = vec3(0.88, 1.06, 0.96);
	tint = mix(tint, vec3(0.73, 0.94, 1.12), mist);
	tint = mix(tint, vec3(0.69, 0.79, 0.96), dusk);
	vec3 beam_color = mix(vec3(0.79, 1.0, 0.62), vec3(0.36, 0.92, 0.92), dusk);
	beam_color = mix(beam_color, vec3(0.61, 0.83, 1.0), mist);

	float world_x = p.x + (room - 1.0) * 1280.0;
	float wind = seconds * (grove ? 9.0 : 17.0);
	float cloud = noise_at(vec2((world_x - wind) / 157.0, p.y / 35.0));
	float wisp = noise_at(vec2((world_x - wind * 1.6) / 72.0, p.y / 17.0));
	float bank = bell((p.y - 235.0 - 43.0 * wisp) / 66.0) + 0.64 * bell((p.y - 561.0) / 42.0);
	float fog = bank * (0.05 + 0.19 * mist + 0.13 * join) * (0.32 + cloud * wisp);

	// Узкие блики по сторонам. В центре оставляем контраст силуэтов и меток.
	float side = smoothstep(0.17, 0.40, abs(u - 0.5));
	float ray = u * 1280.0 - 115.0 - p.y * 0.49 + 14.0 * sin(seconds * 0.54);
	float shafts = bell(ray / 74.0) + 0.53 * bell((ray + 107.0) / 21.0)
			+ 0.31 * bell((ray - 94.0) / 14.0);
	float sun = shafts * (0.07 + 0.13 * cloud) * (1.0 - smoothstep(120.0, 540.0, p.y));
	if (scene_id >= 3) {
		vec2 local_p = vec2(u * 1280.0, p.y);
		float quiet = (1.0 - side) * smoothstep(163.0, 237.0, p.y);
		paint = mix(paint, vec3(0.16, 0.19, 0.23) + 0.36 * paint, quiet * 0.39);
		tint = mix(vec3(0.96, 1.04, 1.10), vec3(1.13, 0.91, 0.76), mist);
		tint = mix(tint, vec3(0.61, 0.76, 0.94), dusk);
		if (scene_id == 3) {
			beam_color = vec3(0.55, 0.96, 0.91);
			float tide = sin(0.76 * p.y + 13.0 * wisp + 1.4 * seconds);
			paint += beam_color * smoothstep(0.76, 1.0, tide) * cloud * 0.29
					* smoothstep(147.0, 155.0, p.y) * (1.0 - smoothstep(160.0, 174.0, p.y))
					* (1.0 - join);
		} else if (scene_id == 4) {
			beam_color = vec3(1.0, 0.59, 0.24);
			float lamp = bell(distance(local_p, vec2(118.0, 289.0)) / 123.0)
					+ bell(distance(local_p, vec2(1145.0, 384.0)) / 141.0);
			paint += lamp * beam_color * (0.16 + 0.14 * dusk + 0.02 * sin(seconds * 3.2))
					* (1.0 - join);
			fog *= 0.36;
			sun *= 1.7;
		} else if (scene_id == 6) {
			// Bronze reflected from the rim, then cool light across the slate.
			beam_color = vec3(1.0, 0.63, 0.32);
			vec2 rim = vec2(min(local_p.x, 1280.0 - local_p.x) - 158.0, p.y - 278.0);
			float amber = bell(length(rim / vec2(94.0, 148.0)));
			paint += beam_color * amber * (0.13 + 0.19 * dusk + 0.09 * wisp) * (1.0 - join);
			fog *= 0.48;
			sun *= 1.34;
		} else if (scene_id == 7) {
			beam_color = vec3(0.70, 0.99, 0.97);
			// A broken reflection moves downstream. Keep the deck, sail
			// and right-hand lights out of the current, even when mirrored.
			float bank_x = min(local_p.x, 1280.0 - local_p.x);
			float river = max(1.0 - smoothstep(122.0, 146.0, p.y),
					1.0 - smoothstep(186.0, 228.0, bank_x));
			float hull = smoothstep(0.78, 1.12, length((local_p - vec2(137.0, 256.0)) / vec2(94.0, 178.0)));
			float shore = 1.0 - smoothstep(1050.0, 1140.0, local_p.x);
			river *= hull * shore * (1.0 - join);
			float flow = noise_at(vec2(local_p.x / 16.0, (p.y - seconds * 68.0) / 47.0));
			float glint = sin(local_p.x * 0.21 + 7.0 * flow + 0.05 * p.y - seconds * 3.4);
			paint += beam_color * river * smoothstep(0.70, 1.0, glint) * (0.09 + 0.22 * flow);
			float lantern = bell(distance(local_p, vec2(1192.0, 285.0)) / 106.0)
					+ bell(distance(local_p, vec2(1134.0, 119.0)) / 76.0);
			paint += vec3(1.0, 0.53, 0.18) * lantern * (0.12 + 0.32 * dusk) * (1.0 - join);
			fog *= 0.53;
		} else if (scene_id == 8 || scene_id == 9) {
			float side_x = min(local_p.x, 1280.0 - local_p.x);
			bool mill = scene_id == 8;
			beam_color = mill ? vec3(0.54, 1.0, 0.91) : vec3(1.0, 0.51, 0.14);
			float falloff = bell(length((vec2(side_x, p.y) - vec2(123.0, 280.0)) / vec2(175.0, 202.0)));
			float stroke = mill ? sin(p.y * 0.41 - seconds * 5.2 + wisp * 7.0) : sin(seconds * 3.1);
			paint += beam_color * falloff * (0.09 + dusk * 0.15 + 0.055 * stroke) * (1.0 - join);
			fog *= mill ? 0.92 : 0.42;
		} else {
			beam_color = vec3(0.78, 0.89, 1.0);
			paint *= 0.85 + 0.24 * cloud;
			fog *= 0.68 + side;
		}
	} else if (grove) {
		// Moving shade follows the canopy across the seam. Use the existing noise.
		float shade = smoothstep(0.42, 0.76, 0.64 * cloud + 0.36 * wisp);
		// Compress highlights under the formation. Preserve the exposed
		// leaf edges at the banks and reuse the two canopy samples.
		float clearing = (1.0 - side) * smoothstep(128.0, 237.0, p.y);
		float leaf = smoothstep(0.055, 0.23, paint.g - paint.r);
		paint *= 1.0 - shade * (0.05 + 0.19 * side);
		paint = mix(paint, vec3(0.08, 0.13, 0.14) + paint * 0.44, clearing * 0.47);
		paint += vec3(0.13, 0.11, 0.025) * leaf * side * (1.0 - shade) * (1.0 - dusk);
		float moss = bell((p.y - 488.0) / 88.0) * side * (1.0 - passage);
		paint += vec3(0.12, 0.86, 0.68) * moss * (0.05 + 0.17 * dusk + 0.06 * shade);
		sun *= 1.36 - 0.64 * shade;
	} else {
		tint = mix(vec3(1.03, 1.04, 0.97), vec3(1.13, 0.86, 0.70), mist);
		tint = mix(tint, vec3(0.48, 0.63, 0.89), dusk);
		beam_color = mix(vec3(1.0, 0.83, 0.52), vec3(1.0, 0.56, 0.25), mist);
		beam_color = mix(beam_color, vec3(0.5, 0.81, 1.0), dusk);
		// Darken detail under the silhouettes without moving the stone pattern.
		float floor_mask = bell((p.y - 394.0) / 181.0) * (1.0 - side);
		float value = dot(paint, vec3(0.2126, 0.7152, 0.0722));
		// Blue stone catches the reflected sky. Ochre areas keep a dry,
		// diffuse edge. Reuse cloud samples, never pan the painted grain.
		float stone = smoothstep(0.22, 0.48, paint.b) * (1.0 - smoothstep(0.08, 0.25, paint.r - paint.b));
		float sail = smoothstep(0.31, 0.79, 0.57 * cloud + 0.43 * wisp);
		float shadow = (0.18 + 0.05 * mist) * (1.0 - sail) * (1.0 - 0.74 * dusk);
		paint *= 1.0 - shadow * (0.35 + 0.65 * side);
		paint = mix(paint, vec3(0.21, 0.21, 0.24) + 0.30 * value, floor_mask * 0.34);
		float gleam = smoothstep(0.48, 0.99, sin(0.67 * p.y + 2.8 * wisp + 0.63 * seconds));
		vec3 sky = mix(vec3(0.64, 0.90, 1.0), vec3(1.0, 0.72, 0.43), mist);
		paint += sky * stone * floor_mask * (0.015 + 0.057 * gleam * sail);
		sun *= 0.73 + 0.67 * sail;
		vec2 bowl = vec2(fract(p.x / 1280.0) * 1280.0 - 1150.0, p.y - 264.0);
		float glow = bell(length(bowl / vec2(133.0, 122.0))) * (1.0 - passage);
		paint += vec3(1.0, 0.42, 0.09) * glow * (0.12 + 0.21 * dusk + 0.02 * sin(7.7 * seconds));
	}
	vec3 rgb = paint * tint * (1.0 - side * 0.12 * dusk);
	rgb += beam_color * (sun * side + fog + join * path * (0.04 + cloud * 0.07));
	COLOR = vec4(rgb, 1.0);
}
