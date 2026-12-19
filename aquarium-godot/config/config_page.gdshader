shader_type canvas_item;
render_mode unshaded, blend_premul_alpha;

varying vec4 item_tint;

void vertex() {
	item_tint = COLOR;
}

void fragment() {
	// The page texture is already premultiplied; apply the fade to RGB as well.
	vec4 pixel = texture(TEXTURE, UV);
	COLOR = vec4(pixel.rgb * item_tint.rgb, pixel.a) * item_tint.a;
}
