shader_type canvas_item;

// Резкая полоса совпадает с координатами пути. Дальний план использует
// центральный фрагмент той же картины в исходных пропорциях.
uniform vec2 band = vec2(0.0, 1.0);
uniform float crop = 1.0;
uniform vec2 parallax = vec2(0.0);
uniform vec2 still_band = vec2(0.0, 1.0);
// Номер среды, время видимого поля и источник света в координатах картины.
uniform vec4 climate = vec4(-1.0, 0.0, 0.0, 0.0);
varying vec4 tint;

vec3 illuminate(vec3 paint, vec2 uv) {
	if (climate.x < 0.0) { return paint; }
	vec2 p = uv - climate.zw;
	float t = climate.y;
	float luma = dot(paint, vec3(0.27, 0.60, 0.13));
	float high = 1.0 - smoothstep(0.06, 0.58, uv.y);
	float fan = (p.x + 0.28 * p.y) / (0.46 + max(0.0, p.y));
	float cloud = sin(uv.x * 8.0 + uv.y * 3.0 - 0.39 * t);
	float rays = smoothstep(0.13, 0.89, sin(19.0 * fan + 0.42 * cloud)
			* 0.55 + 0.45 * sin(35.0 * fan + 0.24 * t));
	float sun = (1.0 - smoothstep(0.0, 0.40, abs(fan))) * high;
	float glint = 0.5 + 0.5 * sin(uv.y * 196.0 + 5.0 * cloud + 1.72 * t);
	float cool = smoothstep(0.012, 0.14, min(paint.b, paint.g) - paint.r * 0.94);
	float stream = cool * smoothstep(0.45, 0.72, uv.y) * glint * glint;
	vec3 rgb = paint * (1.02 - 0.10 * (1.0 - luma) * (1.0 - high));
	if (climate.x < 0.5) {
		rgb *= 0.98 + 0.065 * cloud;
		rgb += vec3(1.0, 0.76, 0.37) * sun * (0.16 + 0.18 * rays);
		rgb += vec3(0.69, 0.92, 0.91) * (stream * 0.14);
	} else if (climate.x < 1.5) {
		rgb += vec3(0.43, 0.73, 0.87) * high * (0.1 + 0.05 * cloud);
		rgb += vec3(1.0, 0.82, 0.65) * sun * (0.09 + 0.14 * rays);
		rgb += mix(vec3(0.23, 0.86, 0.92), vec3(1.0), luma) * stream * 0.26;
	} else if (climate.x < 2.5) {
		float heat = smoothstep(0.13, 0.44, paint.r - paint.b) * smoothstep(0.42, 0.82, paint.r);
		float pulse = 0.78 + 0.14 * sin(1.92 * t + uv.x * 24.0) + 0.08 * cloud;
		rgb += vec3(1.0, 0.44, 0.10) * heat * pulse * 0.29;
		rgb += vec3(0.57, 0.36, 0.56) * high * (sun * 0.21 + 0.07);
	} else if (climate.x < 3.5) {
		vec3 haze = mix(vec3(0.39, 0.48, 0.82), vec3(1.0, 0.81, 0.62), 0.5 + 0.5 * cloud);
		rgb += haze * high * 0.09 + vec3(1.0, 0.93, 0.73) * sun * (0.08 + 0.15 * rays);
		rgb += vec3(0.81, 0.86, 1.0) * stream * 0.10;
	} else {
		rgb += vec3(0.32, 0.86, 1.0) * (stream * 0.19 + cool * 0.06);
		rgb += vec3(0.84, 0.91, 1.0) * high * (0.07 + 0.09 * sun);
	}
	return min(rgb, vec3(1.0));
}

void vertex() {
	tint = COLOR;
}

void fragment() {
	vec2 road_uv = vec2(UV.x, (UV.y - band.x) / band.y);
	vec2 back_uv = vec2(0.5 + (UV.x - 0.5) * crop, UV.y);
	float edge = min(road_uv.y, 1.0 - road_uv.y);
	if (parallax != vec2(0.0)) {
		// Внутри полосы оба слоя неподвижны. За её пределами даль и
		// передний план расходятся, границы рисунка и растушёвка стоят.
		vec2 depth = smoothstep(vec2(0.0), vec2(0.16), vec2(still_band.x - UV.y, UV.y - still_band.y));
		vec2 delta = parallax * (depth.x - 0.72 * depth.y);
		vec2 border = smoothstep(vec2(0.0), vec2(0.10), min(UV, vec2(1.0) - UV));
		back_uv -= delta * border * vec2(crop, 1.0) * 0.45;
		road_uv -= delta * vec2(border.x, smoothstep(0.0, 0.10, edge) / band.y);
	}
	vec3 road = illuminate(texture(TEXTURE, road_uv).rgb, road_uv);
	vec3 back = textureLod(TEXTURE, back_uv, 5.2).rgb;
	vec3 ink = vec3(0.035, 0.090, 0.133);
	float falloff = min(0.21, (1.0 - band.y) * 1.6);
	float weight = band.y >= 0.999 ? 1.0 : smoothstep(0.0, falloff, edge);
	vec3 scene = mix(mix(ink, back, 0.48), road, weight);
	float rim = abs(UV.x - 0.5) * 2.0;
	float y = min(UV.y, 1.0 - UV.y);
	float shade = 0.9 - 0.9 * smoothstep(0.0, 0.26, y);
	shade += 0.14 * rim * rim * rim * (1.0 - shade);
	COLOR = vec4(mix(scene, ink, shade), 1.0) * tint;
}
