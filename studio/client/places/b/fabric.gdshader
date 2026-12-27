shader_type canvas_item;
render_mode unshaded;
#include "res://places/b/light.gdshaderinc"

void fragment() {
	vec2 p = UV * vec2(194.0, 164.0);
	float loose = clamp((p.x - 15.0) / 166.0, 0.0, 1.0);
	float wet = conditions.z;
	float wind = conditions.w;
	float t = conditions.x * 3.65 + 1.24 * wind * sin(1.75 * conditions.x);
	float fold = 7.3 * loose - t + 0.009 * p.y;
	float roll = sin(fold) + 0.36 * sin(1.82 * fold - 0.67 * t);
	float drop = (23.0 * (1.0 - wind) + 6.0 * wet) * loose;
	p.y -= drop + loose * (7.5 + 13.0 * wind) * roll;
	p.x += loose * ((1.0 - wind) * 14.0 + 5.0 * cos(fold));
	vec4 paint = texture(TEXTURE, clamp(p / vec2(194.0, 164.0), vec2(0.0), vec2(1.0)));
	vec3 rgb = palette(paint.rgb, 0.96);
	rgb *= 1.02 + loose * (0.32 * cos(fold) + 0.15 * sin(2.0 * fold));
	rgb += paint.rgb * vec3(0.21, 0.115, 0.07) * (1.0 - conditions.y);
	COLOR = vec4(rgb, paint.a);
}
