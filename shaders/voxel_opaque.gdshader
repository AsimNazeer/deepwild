// Opaque voxel terrain. UV is in block units (greedy quads tile the texture).
shader_type spatial;
render_mode cull_back, depth_draw_opaque;

#include "res://shaders/voxel_common.gdshaderinc"

varying flat float v_layer;
varying float v_blk;
varying vec3 v_world;

void vertex() {
	v_layer = UV2.x;
	v_blk = decode_extra(UV2.y).x;
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec4 c = texture(block_tex, vec3(UV, v_layer));
	vec3 base = c.rgb * COLOR.rgb;
	vec3 alb;
	vec3 em;
	apply_voxel_light(base, COLOR.a, v_blk, alb, em);
	ALBEDO = alb;
	EMISSION = em;
	ROUGHNESS = 0.92;
	SPECULAR = 0.1;
	FOG = vec4(fog_color, fog_amount(v_world, CAMERA_POSITION_WORLD));
}
