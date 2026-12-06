// Block outline and mining-crack overlay.
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix;

uniform vec4 color : source_color = vec4(0.05, 0.05, 0.05, 0.85);
uniform float progress = 0.0;

void fragment() {
	// Thin outline: darken near quad edges; fill alpha grows with mining progress.
	vec2 e = min(UV, 1.0 - UV);
	float edge = step(min(e.x, e.y), 0.025);
	float crack = progress * step(0.5, fract(sin(dot(floor(UV * 8.0), vec2(12.9898, 78.233))) * 43758.5453) + progress * 0.6);
	ALBEDO = color.rgb;
	ALPHA = max(edge * color.a, crack * 0.55);
}
