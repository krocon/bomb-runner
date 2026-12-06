shader_type canvas_item;

uniform float scanline_opacity : hint_range(0.0, 0.35) = 0.13;
uniform float vignette_strength : hint_range(0.0, 0.6) = 0.22;

void fragment() {
	vec2 uv = SCREEN_UV;
	// Crisp horizontal CRT scanlines
	float scan = sin(uv.y * 480.0 * 3.14159265) * 0.5 + 0.5;
	float line_alpha = (1.0 - scan) * scanline_opacity;

	// Subtle warm retro monitor corner vignette
	vec2 centered = uv - vec2(0.5);
	float vig = dot(centered, centered) * vignette_strength * 2.2;

	float total_alpha = clamp(line_alpha + vig, 0.0, 0.45);
	COLOR = vec4(0.02, 0.02, 0.05, total_alpha);
}
