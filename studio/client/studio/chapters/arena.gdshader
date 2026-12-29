shader_type canvas_item;

// В отличие от меток на карте бойцы привязаны к полю. Фон берём
// по центру без растяжения, в высоком окне сохраняем линию берега.
uniform sampler2D clearing : source_color, filter_linear_mipmap, repeat_disable;
uniform vec2 crop = vec2(1.0, 1.0);
uniform vec3 ground_color : source_color = vec3(1.0);
uniform bool local_view = true;
varying vec4 tint;

void vertex() {
	tint = COLOR;
}

void fragment() {
	vec2 uv = vec2(0.5, 0.32) + (UV - vec2(0.5, 0.32)) * crop;
	vec3 scene = texture(clearing, uv).rgb;
	if (!local_view) {
		// Вдали продолжается пейзаж выбранного участка. Стыкуем его
		// с беспредметной частью земли чуть ниже горизонта.
		vec2 view = vec2(0.5 + (uv.x - 0.5)*0.84, 0.03 + UV.y * crop.y);
		vec3 panorama = textureLod(TEXTURE, view, 1.35).rgb;
		float light = dot(scene, vec3(0.3, 0.57, 0.13));
		vec3 soil = light * (ground_color * 0.82 + vec3(0.34));
		soil = mix(soil, scene, 0.12);
		float edge = smoothstep(0.31, 0.435, UV.y);
		vec3 mist = vec3(0.6, 0.68, 0.71) * 0.11 * sin(3.141593 * edge);
		scene = mix(panorama, soil, edge) + mist;
	}
	float sky = 1.0 - smoothstep(0.0, 0.24, UV.y);
	float shade = smoothstep(0.70, 1.0, UV.y);
	float rim = smoothstep(0.52, 1.0, 2.0 * abs(UV.x - 0.5));
	vec3 ink = vec3(0.032, 0.073, 0.110);
	float vignette = clamp(sky * 0.67 + shade * 0.54 + rim * 0.26, 0.0, 0.83);
	COLOR = vec4(mix(scene * 0.94, ink, vignette), 1.0) * tint;
}
