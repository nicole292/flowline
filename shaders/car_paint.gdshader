// Car paint: lit base coat plus a cheap clear-coat reflection of a simple
// sky / horizon / road world, strongest at glancing angles (Fresnel).
// It looks the same on every renderer (Android OpenGL, iPhone Metal, PC
// Vulkan), costs a few maths per pixel, and needs no reflection probes.
// The reflected colours follow the time of day (HighwayWorld.apply_env)
// and fade in tunnels (game.gd), through the car_* global uniforms.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, specular_schlick_ggx;

uniform vec4 paint : source_color = vec4(0.8, 0.8, 0.8, 1.0);
uniform float metallic : hint_range(0.0, 1.0) = 0.35;
uniform float roughness : hint_range(0.0, 1.0) = 0.28;
uniform float fresnel_min : hint_range(0.0, 1.0) = 0.07;  // head-on reflection (glass: more)
uniform float reflect_mul = 1.0;
uniform float pearl : hint_range(0.0, 1.0) = 0.0;  // colour shifts toward a second hue at glancing angles

// Liveries (player cars, garage): a gloss-black roof above roof_y and twin
// racing stripes down the middle (|x| between 0.07 and 0.24 m), in car space.
uniform float livery_roof = 0.0;
uniform float livery_stripes = 0.0;
uniform float roof_y = 1.0;
uniform vec4 stripe_color : source_color = vec4(0.95, 0.95, 0.95, 1.0);
varying vec3 car_pos;

global uniform vec4 car_sky_top;
global uniform vec4 car_sky_horizon;
global uniform vec4 car_ground;
global uniform float car_reflect;

void vertex() {
	car_pos = VERTEX;
}

void fragment() {
	vec3 base = paint.rgb;
	float aa = fwidth(car_pos.x) + 0.002;
	float ax = abs(car_pos.x);
	float stripe = livery_stripes * smoothstep(0.07 - aa, 0.07 + aa, ax) * (1.0 - smoothstep(0.24 - aa, 0.24 + aa, ax));
	base = mix(base, stripe_color.rgb, stripe);
	float roof = livery_roof * smoothstep(roof_y - 0.01, roof_y + 0.01, car_pos.y);
	base = mix(base, vec3(0.012, 0.012, 0.014), roof);
	ALBEDO = base * COLOR.rgb;
	METALLIC = mix(metallic, 0.3, roof);
	ROUGHNESS = mix(roughness, 0.12, roof);

	vec3 n = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vec3 v = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
	vec3 r = reflect(-v, n);
	float h = r.y;
	vec3 sky = mix(car_sky_horizon.rgb, car_sky_top.rgb, sqrt(clamp(h, 0.0, 1.0)));
	vec3 road = mix(car_sky_horizon.rgb * 0.35, car_ground.rgb, smoothstep(0.0, 0.12, -h));
	vec3 env = h > 0.0 ? sky : road;
	// The bright band where the sky meets the land: the line that makes paint read as glossy.
	env += car_sky_horizon.rgb * 0.5 * (1.0 - smoothstep(0.0, 0.035, abs(h - 0.02)));

	float nv = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	// Pearl: the base colour slides toward a cooler, lighter hue at the edges,
	// and the reflection picks up a faint rainbow tint.
	float edge = pearl * (1.0 - nv);
	ALBEDO = mix(ALBEDO, ALBEDO.brg * 0.5 + ALBEDO * 0.5 + vec3(0.06, 0.08, 0.12), edge);
	env *= mix(vec3(1.0), vec3(0.9, 1.0, 1.25), pearl);
	float fresnel = fresnel_min + (1.0 - fresnel_min) * pow(1.0 - nv, 5.0);
	// Darker paint shows its reflection more (as real clear coat does).
	float lum = dot(ALBEDO, vec3(0.3, 0.59, 0.11));
	EMISSION = env * fresnel * car_reflect * reflect_mul * mix(1.0, 0.55, lum) * COLOR.r;
}
