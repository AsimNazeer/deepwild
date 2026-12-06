// Translucent water. Phase 5 replaces this with reflections/refraction.
shader_type spatial;
render_mode cull_disabled, depth_draw_always, blend_mix;

uniform vec3 fog_color : source_color = vec3(0.66, 0.78, 0.92);
uniform float fog_begin = 55.0;
uniform float fog_end = 92.0;
uniform sampler2DArray block_tex : source_color, filter_nearest_mipmap, repeat_enable;
uniform float opacity = 0.8;

varying flat float v_layer;
// 1 on moving (flowing or falling) water, 0 on still water.
varying flat float v_flow;
varying vec3 v_world;
varying vec3 v_nrm;

void vertex() {
	v_layer = UV2.x;
	v_flow = UV2.y;
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_nrm = NORMAL;
}

void fragment() {
	vec2 uv;
	float foam = 0.0;
	if (v_flow > 0.5 && abs(v_nrm.y) < 0.5) {
		// Side of a waterfall or a step in a stream: pour downward.
		uv = UV + vec2(sin(TIME * 2.0 + UV.y * 3.0) * 0.03, -TIME * 1.6);
		foam = smoothstep(0.55, 1.0, sin((UV.y - TIME * 1.6) * 9.0 + UV.x * 5.0)) * 0.35;
	} else if (v_flow > 0.5) {
		// Top of flowing water: a quick, rippling current.
		uv = UV + vec2(TIME * 0.45, TIME * 0.3) + 0.04 * vec2(sin(TIME * 3.0 + UV.y * 6.0), cos(TIME * 2.5 + UV.x * 6.0));
		foam = smoothstep(0.7, 1.0, sin((UV.x + UV.y) * 7.0 - TIME * 5.0)) * 0.2;
	} else {
		// Still water: slow drift with gentle swells.
		uv = UV + vec2(TIME * 0.05, TIME * 0.03) + 0.02 * vec2(sin(TIME * 1.2 + v_world.z * 0.8), cos(TIME * 1.1 + v_world.x * 0.8));
	}
	vec4 c = texture(block_tex, vec3(uv, v_layer));
	float swell = 0.94 + 0.06 * sin(TIME * 1.5 + v_world.x * 0.9 + v_world.z * 0.6);
	ALBEDO = c.rgb * swell + vec3(foam);
	ALPHA = opacity;
	ROUGHNESS = 0.25;
	SPECULAR = 0.25;
	// Per-pixel horizontal distance fog (identical on every renderer). Only
	// horizontal distance matters because chunks stream in horizontally.
	float dist = length(v_world.xz - CAMERA_POSITION_WORLD.xz);
	float fog_f = clamp((dist - fog_begin) / max(fog_end - fog_begin, 0.001), 0.0, 1.0);
	FOG = vec4(fog_color, fog_f * fog_f * (3.0 - 2.0 * fog_f));
}
