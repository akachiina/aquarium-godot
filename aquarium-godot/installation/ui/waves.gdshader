shader_type canvas_item;
// Two bands of colour with a double-sine edge and a diagonal halftone: the same formula as the
// art studies (tools/installer_art/render_previews.py waves()), in the blues of the original LOAD menu.
// It fills any size, so any window shape gets a backdrop with no texture memory.

uniform vec4 band_a : source_color = vec4(0.6, 0.824, 0.945, 1.0);
uniform vec4 band_b : source_color = vec4(0.733, 0.882, 0.961, 1.0);
uniform vec2 area = vec2(1920.0, 1080.0); // size in pixels of the design space
uniform float period = 230.0;
uniform float tilt = 0.16;
uniform vec2 amplitude = vec2(42.0, 17.0);
uniform float phase = 0.0; // advanced by WaveBackdrop for the slow drift
uniform float dots = 1.0;

void fragment() {
	vec2 p = UV * area;
	float s = (p.y + tilt * p.x + amplitude.x * sin(p.x / 173.0 + phase) + amplitude.y * sin(p.x / 58.0 + 1.7 + phase)) / period;
	float m = mod(s, 2.0);
	float dist = min(min(m, abs(m - 1.0)), 2.0 - m) * period;
	float weight = clamp(m < 1.0 ? 0.5 + dist / 2.4 : 0.5 - dist / 2.4, 0.0, 1.0);
	vec3 colour = mix(band_b.rgb, band_a.rgb, weight);
	float u = (p.x + p.y) * 0.70710678;
	float v = (p.x - p.y) * 0.70710678;
	float pitch = 15.0;
	vec2 d = vec2(mod(u, pitch) - pitch * 0.5, mod(v, pitch) - pitch * 0.5);
	float radius = 2.5 + 0.9 * sin(p.y / 240.0);
	float cover = (1.0 - smoothstep(radius - 0.7, radius + 0.7, length(d))) * dots;
	colour = mix(colour, vec3(1.0), 0.22 * cover);
	COLOR = vec4(colour, 1.0);
}
