// Water: animated currents, waves, sky reflection (fresnel) and sun glints.
shader_type spatial;
render_mode cull_disabled, depth_draw_always, blend_mix;

#include "res://shaders/voxel_common.gdshaderinc"

uniform float opacity = 0.72;
uniform vec3 sky_top : source_color = vec3(0.24, 0.47, 0.85);
uniform vec3 sky_horizon : source_color = vec3(0.66, 0.78, 0.92);
uniform vec3 deep_tint : source_color = vec3(0.10, 0.28, 0.45);
// 0 = flat (Low preset), 1 = full waves and reflections.
uniform float wave_quality = 1.0;

varying flat float v_layer;
// 1 on moving (flowing or falling) water, 0 on still water.
varying flat float v_flow;
varying float v_blk;
varying vec3 v_world;
varying vec3 v_nrm;

float wave_h(vec2 p, float t) {
	return sin(p.x * 0.9 + t * 1.3) * 0.5 + sin(p.y * 1.1 - t * 1.1) * 0.35
			+ sin((p.x + p.y) * 2.1 + t * 2.3) * 0.15;
}

void vertex() {
	v_layer = UV2.x;
	vec2 ex = decode_extra(UV2.y);
	v_blk = ex.x;
	v_flow = ex.y > 1.0 ? 1.0 : 0.0;
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_nrm = NORMAL;
	if (NORMAL.y > 0.5 && wave_quality > 0.0) {
		// Gentle rise and fall of the surface.
		float h = wave_h(w.xz, TIME) * 0.035 * wave_quality * wind_strength;
		VERTEX.y += h;
		w.y += h;
	}
	v_world = w;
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
	vec3 base = mix(c.rgb * swell, deep_tint, 0.4) + vec3(foam);

	// Wave normal from the analytic height field (top faces only).
	vec3 n_world = normalize(v_nrm);
	if (v_nrm.y > 0.5 && wave_quality > 0.0) {
		float e = 0.15;
		float t = TIME;
		float h0 = wave_h(v_world.xz, t);
		float hx = wave_h(v_world.xz + vec2(e, 0.0), t);
		float hz = wave_h(v_world.xz + vec2(0.0, e), t);
		// Ripples fade with distance so far water does not sparkle into noise.
		float far = clamp(length(v_world.xz - CAMERA_POSITION_WORLD.xz) / 48.0, 0.0, 1.0);
		float k = 0.09 * wave_quality * max(wind_strength, 0.3) * (1.0 - 0.8 * far);
		n_world = normalize(vec3(-(hx - h0) / e * k, 1.0, -(hz - h0) / e * k));
		NORMAL = normalize((VIEW_MATRIX * vec4(n_world, 0.0)).xyz);
	}
	// Fresnel sky reflection: grazing angles mirror the sky.
	vec3 view_w = normalize(CAMERA_POSITION_WORLD - v_world);
	float ndv = clamp(dot(n_world, view_w), 0.0, 1.0);
	float fres = pow(1.0 - ndv, 4.0) * wave_quality;
	vec3 refl = reflect(-view_w, n_world);
	vec3 sky_c = mix(sky_horizon, sky_top, clamp(refl.y * 2.0 + 0.3, 0.0, 1.0)) * 0.85;
	float sky_vis = light_curve(COLOR.a);  // no sky reflection in caves
	base = mix(base, sky_c, fres * 0.5 * sky_vis);

	vec3 alb;
	vec3 em;
	apply_voxel_light(base, COLOR.a, v_blk, alb, em);
	ALBEDO = alb;
	EMISSION = em;
	ALPHA = clamp(opacity + fres * 0.25, 0.0, 0.96);
	ROUGHNESS = mix(0.35, 0.22, wave_quality);
	SPECULAR = mix(0.2, 0.35, wave_quality);
	FOG = vec4(fog_color, fog_amount(v_world, CAMERA_POSITION_WORLD));
}
