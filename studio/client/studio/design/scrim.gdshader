shader_type canvas_item;

uniform sampler2D backdrop : hint_screen_texture, filter_linear_mipmap, repeat_disable;

void fragment() {
	vec3 behind = textureLod(backdrop, SCREEN_UV, 2.0).rgb;
	COLOR = vec4(mix(behind, COLOR.rgb, COLOR.a), 1.0);
}
