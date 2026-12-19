shader_type canvas_item;
render_mode unshaded;

uniform float white_level : hint_range(0.0, 1.0) = 0.0;
varying vec4 item_tint;

void vertex() {
	item_tint = COLOR;
}

void fragment() {
	vec4 pixel = texture(TEXTURE, UV);
	COLOR = vec4(mix(pixel.rgb, vec3(1.0), white_level), pixel.a) * item_tint;
}
