// Opaque, self-lit lava with slow churning UV motion.
shader_type spatial;
render_mode cull_disabled;

uniform vec3 fog_color : source_color = vec3(0.66, 0.78, 0.92);
uniform float fog_begin = 55.0;
uniform float fog_end = 92.0;
uniform sampler2DArray block_tex : source_color, filter_nearest_mipmap, repeat_enable;

varying flat float v_layer;
varying flat float v_flow;
varying vec3 v_world;
varying vec3 v_nrm;

void vertex() {
	v_layer = UV2.x;
	v_flow = UV2.y;
	v_nrm = NORMAL;
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 uv = UV + vec2(sin(TIME * 0.4 + UV.y * 1.7) * 0.06, TIME * 0.02);
	if (v_flow > 0.5) {
		// Moving lava creeps: downward on falls, sideways on top.
		uv += abs(v_nrm.y) < 0.5 ? vec2(0.0, -TIME * 0.35) : vec2(TIME * 0.12, TIME * 0.08);
	}
	vec4 c = texture(block_tex, vec3(uv, v_layer));
	float pulse = 0.85 + 0.15 * sin(TIME * 1.3 + v_world.x * 0.7 + v_world.z * 0.5);
	ALBEDO = c.rgb * 0.35;
	EMISSION = c.rgb * pulse * 1.1;
	ROUGHNESS = 0.9;
	SPECULAR = 0.1;
	float dist = length(v_world.xz - CAMERA_POSITION_WORLD.xz);
	float fog_f = clamp((dist - fog_begin) / max(fog_end - fog_begin, 0.001), 0.0, 1.0);
	FOG = vec4(fog_color, fog_f * fog_f * (3.0 - 2.0 * fog_f));
}
