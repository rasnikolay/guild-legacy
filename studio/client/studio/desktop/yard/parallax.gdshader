shader_type canvas_item;

uniform vec2 shift;

void vertex() {
	// Вес плана передан в UV. Координаты краски берём до сдвига.
	vec2 weight = UV;
	UV = VERTEX * TEXTURE_PIXEL_SIZE;
	VERTEX += weight * shift;
}
