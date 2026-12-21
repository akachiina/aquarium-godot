shader_type canvas_item;
uniform vec4 paper : source_color;
varying vec4 vertex_tint;

void vertex() {
	vertex_tint = COLOR;
}

void fragment() {
	vec4 original = texture(TEXTURE, UV);
	// Recolor the pixels without changing the original gradient, mask, or CONFIG opacity.
	float texture_tone = dot(original.rgb, vec3(0.21, 0.72, 0.07));
	vec3 shade = paper.rgb * mix(0.69, 1.0, texture_tone);
	if (paper.r < 0.5) {
		shade = paper.rgb + vec3(0.08, 0.095, 0.12) * texture_tone;
	}
	COLOR = vec4(shade, original.a) * vertex_tint;
}
