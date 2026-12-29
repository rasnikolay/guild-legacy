shader_type canvas_item;

void fragment() {
	float glow = 1.0 - smoothstep(0.0, 1.1, length((UV - vec2(0.2, -0.07)) * vec2(1.05, 0.9)));
	COLOR.rgb *= mix(vec3(0.67, 0.76, 0.81), vec3(1.55, 1.67, 1.58), glow * glow);
}
