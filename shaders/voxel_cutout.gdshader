// Alpha-tested voxels (leaves, glass, plants). Plants and leaves sway.
shader_type spatial;
render_mode cull_disabled, depth_draw_opaque;

#include "res://shaders/voxel_common.gdshaderinc"

varying flat float v_layer;
varying float v_blk;
varying vec3 v_world;

void vertex() {
	v_layer = UV2.x;
	vec2 ex = decode_extra(UV2.y);
	v_blk = ex.x;
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	if (ex.y > 3.0 && wind_strength > 0.0) {
		// Gusts roll across the land; plant tops bend, leaves shiver.
		float gust = 0.6 + 0.4 * sin(TIME * 0.35 + w.x * 0.05 + w.z * 0.04);
		float t = TIME * 1.8 + w.x * 0.45 + w.z * 0.35;
		float amp = (ex.y > 6.0 ? 0.035 : 0.11) * gust * wind_strength;
		vec3 sway = vec3(sin(t), 0.0, cos(t * 0.8 + 1.3)) * amp;
		if (ex.y > 6.0) {
			sway.y = sin(t * 1.3 + w.y) * amp * 0.4;
		}
		VERTEX += sway;  // section meshes are only translated
		w += sway;
	}
	v_world = w;
}

void fragment() {
	vec4 c = texture(block_tex, vec3(UV, v_layer));
	vec3 base = c.rgb * COLOR.rgb;
	vec3 alb;
	vec3 em;
	apply_voxel_light(base, COLOR.a, v_blk, alb, em);
	ALBEDO = alb;
	EMISSION = em;
	ALPHA = c.a;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
	ROUGHNESS = 0.85;
	SPECULAR = 0.2;
	FOG = vec4(fog_color, fog_amount(v_world, CAMERA_POSITION_WORLD));
}
