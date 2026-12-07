// Shared terrain lighting and fog (Phase 5).
// Vertex data from ChunkMesher: COLOR.rgb = tint * ambient occlusion,
// COLOR.a = smooth sky light, UV2.x = texture layer,
// UV2.y = block light + flag (2 moving liquid, 4 plant top, 8 leaves).
uniform vec3 fog_color : source_color = vec3(0.66, 0.78, 0.92);
uniform float fog_begin = 55.0;
uniform float fog_end = 92.0;
uniform sampler2DArray block_tex : source_color, filter_nearest_mipmap, repeat_enable;
// 0 at night .. 1 at noon (set by the game every frame).
uniform float daylight = 1.0;
// Darkest a surface may get (high in Emberdeep, which has no sky).
uniform float min_light = 0.0;
uniform vec3 torch_color : source_color = vec3(1.0, 0.76, 0.48);
uniform float torch_strength = 1.0;
// Faint light everywhere so the darkest caves are not solid black.
uniform float cave_floor = 0.045;
// Night Sight potion: lights every surface evenly (0 = off, 1 = on).
uniform float night_vision = 0.0;
// Graphics presets: 0 turns wind and waves off.
uniform float wind_strength = 1.0;

// Classic 0.8-per-level falloff: 15 -> 1.0, 0 -> 0.035.
float light_curve(float l) {
	return pow(0.8, (1.0 - clamp(l, 0.0, 1.0)) * 15.0);
}

float sky_factor(float sky) {
	return max(light_curve(sky), min_light);
}

float block_factor(float b) {
	return b <= 0.01 ? 0.0 : (light_curve(b) - 0.035) / 0.965;
}

// Splits UV2.y into block light (x) and the flag (y).
vec2 decode_extra(float code) {
	float flag = code >= 7.5 ? 8.0 : (code >= 3.5 ? 4.0 : (code >= 1.5 ? 2.0 : 0.0));
	return vec2(code - flag, flag);
}

float fog_amount(vec3 world, vec3 cam) {
	// Horizontal distance fog, identical on every renderer: chunks stream in
	// horizontally, so only horizontal distance matters.
	float dist = length(world.xz - cam.xz);
	float f = clamp((dist - fog_begin) / max(fog_end - fog_begin, 0.001), 0.0, 1.0);
	return f * f * (3.0 - 2.0 * f);
}

// Albedo multiplier and emission for a surface with base colour `base`.
void apply_voxel_light(vec3 base, float sky, float blk, out vec3 albedo, out vec3 emission) {
	float sf = sky_factor(sky);
	float bf = block_factor(blk);
	albedo = base * sf;
	// Torch light fades out where daylight already lights the surface.
	float sun_here = light_curve(sky) * daylight;
	emission = base * torch_color * bf * torch_strength * (1.0 - 0.85 * sun_here) * 1.3
			+ base * (cave_floor + night_vision * 0.55);
}
