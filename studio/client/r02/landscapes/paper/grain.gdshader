shader_type canvas_item;

// Raw channel values, not a second colour layer. Keep the grain on the
// moving painting, below every road, marker and keyboard focus ring.
uniform sampler2D paper : repeat_enable, filter_linear;
uniform vec2 painting_size;

void fragment() {
	vec2 sheet = UV * painting_size / vec2(textureSize(paper, 0));
	float fibre = texture(paper, sheet).g - 144.44 / 255.0;
	// Limit dark flecks in the source and preserve deep ink shadows.
	float relief = clamp(fibre, -0.10, 0.10);
	vec3 ink = COLOR.rgb;
	COLOR.rgb = ink + relief * (1.8 * ink * (1.0 - ink));
}
