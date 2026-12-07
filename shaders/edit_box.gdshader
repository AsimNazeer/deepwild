// World editor selection box: thin edges in world units plus a faint fill.
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix;

uniform vec4 color : source_color = vec4(0.25, 0.85, 1.0, 0.9);
uniform vec3 size = vec3(1.0);
varying vec3 lp;

void vertex() {
	lp = VERTEX;
}

void fragment() {
	vec3 p = lp * size;
	vec3 d = min(p, size - p);
	float n = step(d.x, 0.06) + step(d.y, 0.06) + step(d.z, 0.06);
	float edge = step(1.5, n);
	ALBEDO = color.rgb;
	ALPHA = max(edge * color.a, 0.07);
}
