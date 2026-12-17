// Car windows (player cars: the "Glass" part, tools/blender/import_mint.py split_glass):
// dark privacy glass with the sky mirrored in it: the cabin behind is not seen
// (transmission 0; raise it to let some of the inside show through). Toward glancing
// angles it reflects more and more of the sky (Fresnel, f0 4%) until it is a mirror.
// Premultiplied alpha: the reflection is added on top, the cabin seen through is
// only dimmed, so the reflection never gets washed out by the transparency.
shader_type spatial;
render_mode blend_premul_alpha, depth_draw_never, cull_back, specular_schlick_ggx;

uniform vec4 tint : source_color = vec4(0.018, 0.024, 0.026, 1.0);
uniform float transmission : hint_range(0.0, 1.0) = 0.0;  // head-on, how much of the inside shows (0: dark privacy glass)
uniform float reflect_mul = 1.0;

global uniform vec4 car_sky_top;
global uniform vec4 car_sky_horizon;
global uniform vec4 car_ground;
global uniform float car_reflect;
global uniform sampler2D car_env : filter_linear, repeat_enable;
global uniform float car_env_yaw;
global uniform float car_env_energy;
#include "res://shaders/street_refl.gdshaderinc"

void fragment() {
	vec3 n = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vec3 v = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
	vec3 r = reflect(-v, n);
	float h = r.y;
	vec3 sky = mix(car_sky_horizon.rgb, car_sky_top.rgb, sqrt(clamp(h, 0.0, 1.0)));
	if (car_env_energy > 0.0) {
		float cy = cos(car_env_yaw), sy = sin(car_env_yaw);
		vec3 rl = vec3(r.x * cy - r.z * sy, r.y, r.x * sy + r.z * cy);
		vec2 puv = vec2(atan(rl.x, -rl.z) / TAU + 0.5, acos(clamp(rl.y, -1.0, 1.0)) / PI);
		vec3 pano = textureLod(car_env, puv, 0.0).rgb * car_env_energy;
		pano /= 1.0 + 0.3 * pano;
		sky = mix(sky, pano, 0.85);
	}
	vec3 road = mix(car_sky_horizon.rgb * 0.35, car_ground.rgb, smoothstep(0.0, 0.12, -h));
	vec3 env = mix(road, sky, smoothstep(-0.07, 0.07, h));
	vec4 st = street_reflect((INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz, r, car_sky_horizon.rgb);
	env = mix(env, st.rgb, st.a * smoothstep(-0.02, 0.02, h));
	float nv = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float fresnel = 0.04 + 0.96 * pow(1.0 - nv, 5.0);
	float refl = clamp(fresnel * car_reflect * reflect_mul * 1.6, 0.0, 1.0);
	// coverage: the tint absorbs (1 - transmission), the reflection hides the rest
	float cover = 1.0 - transmission * (1.0 - refl);
	ALBEDO = tint.rgb * cover;   // (premultiplied)
	ROUGHNESS = 0.05;
	METALLIC = 0.0;
	SPECULAR = 0.22;
	EMISSION = env * refl * COLOR.r;
	ALPHA = cover;
}
