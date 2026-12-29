shader_type canvas_item;
render_mode unshaded;

uniform sampler2D figures : hint_screen_texture, filter_linear, repeat_disable;

void fragment() {
	// CanvasGroup уже собрал все части доспехов на прозрачном фоне.
	// Смешиваем соседние пиксели до деления на альфу, чтобы по краю
	// плаща не возникала тёмная полоса. Мостовую не фильтруем.
	float radius = clamp(0.65 / (1280.0 * SCREEN_PIXEL_SIZE.x), 0.4, 0.65);
	vec2 d = SCREEN_PIXEL_SIZE * radius;
	vec4 c = textureLod(figures, SCREEN_UV, 0.0) * 0.32;
	c += textureLod(figures, SCREEN_UV + d, 0.0) * 0.17;
	c += textureLod(figures, SCREEN_UV - d, 0.0) * 0.17;
	c += textureLod(figures, SCREEN_UV + vec2(d.x, -d.y), 0.0) * 0.17;
	c += textureLod(figures, SCREEN_UV + vec2(-d.x, d.y), 0.0) * 0.17;
	c.rgb /= max(c.a, 0.0001);
	COLOR *= c;
}
