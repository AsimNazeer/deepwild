// Translucent water. Phase 5 replaces this with reflections/refraction.
shader_type spatial;
render_mode cull_disabled, depth_draw_always, blend_mix;

uniform vec3 fog_color : source_color = vec3(0.66, 0.78, 0.92);
uniform float fog_begin = 55.0;
uniform float fog_end = 92.0;
uniform sampler2DArray block_tex : source_color, filter_nearest_mipmap, repeat_enable;
uniform float opacity = 0.8;

varying flat float v_layer;
varying vec3 v_world;

void vertex() {
	v_layer = UV2.x;
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 uv = UV + vec2(TIME * 0.05, TIME * 0.03);
	vec4 c = texture(block_tex, vec3(uv, v_layer));
	ALBEDO = c.rgb;
	ALPHA = opacity;
	ROUGHNESS = 0.25;
	SPECULAR = 0.25;
	// Per-pixel horizontal distance fog (identical on every renderer). Only
	// horizontal distance matters because chunks stream in horizontally.
	float dist = length(v_world.xz - CAMERA_POSITION_WORLD.xz);
	float fog_f = clamp((dist - fog_begin) / max(fog_end - fog_begin, 0.001), 0.0, 1.0);
	FOG = vec4(fog_color, fog_f * fog_f * (3.0 - 2.0 * fog_f));
}
