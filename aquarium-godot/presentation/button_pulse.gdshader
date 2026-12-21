shader_type canvas_item;
render_mode unshaded;

// Equivalent to the sprite's warm additive copy on opaque pixels. Tint the
// rendered control itself so its lettering, outlines and icons pulse with it.
uniform vec3 boost = vec3(0.0);

void fragment() {
	COLOR.rgb = min(COLOR.rgb * (vec3(1.0) + boost), vec3(1.0));
}
