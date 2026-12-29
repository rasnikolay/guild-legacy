shader_type canvas_item;

// Резкая полоса совпадает с координатами пути. Дальний план использует
// центральный фрагмент той же картины в исходных пропорциях.
uniform vec2 band = vec2(0.0, 1.0);
uniform float crop = 1.0;
varying vec4 tint;

void vertex() {
	tint = COLOR;
}

void fragment() {
	vec2 road_uv = vec2(UV.x, (UV.y - band.x) / band.y);
	vec3 road = texture(TEXTURE, road_uv).rgb;
	vec2 back_uv = vec2(0.5 + (UV.x - 0.5) * crop, UV.y);
	vec3 back = textureLod(TEXTURE, back_uv, 5.2).rgb;
	vec3 ink = vec3(0.035, 0.090, 0.133);
	float edge = min(road_uv.y, 1.0 - road_uv.y);
	float falloff = min(0.21, (1.0 - band.y) * 1.6);
	float weight = band.y >= 0.999 ? 1.0 : smoothstep(0.0, falloff, edge);
	vec3 scene = mix(mix(ink, back, 0.48), road, weight);
	float rim = abs(UV.x - 0.5) * 2.0;
	float y = min(UV.y, 1.0 - UV.y);
	float shade = 0.9 - 0.9 * smoothstep(0.0, 0.26, y);
	shade += 0.14 * rim * rim * rim * (1.0 - shade);
	COLOR = vec4(mix(scene, ink, shade), 1.0) * tint;
}
