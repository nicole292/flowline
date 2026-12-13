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
uniform float fresnel_min : hint_range(0.0, 1.0) = 0.04;  // head-on clear-coat reflection (real: 4%)
uniform float reflect_mul = 1.0;
uniform float pearl : hint_range(0.0, 1.0) = 0.0;  // colour shifts toward a second hue at glancing angles

// Liveries (player cars, garage): a gloss-black roof above roof_y and twin
// racing stripes down the middle (|x| between 0.07 and 0.24 m), in car space.
uniform float livery_roof = 0.0;
uniform float livery_stripes = 0.0;
uniform float roof_y = 1.0;
uniform vec4 stripe_color : source_color = vec4(0.95, 0.95, 0.95, 1.0);
varying vec3 car_pos;

// Textured cars (tools/blender/import_mint.py): the model's own texture, and a
// mask texture per texel: R paint, G glass, B rim, A lamp. Paint texels hold
// only their shade (grey, 0.5 = normal) and take the paint colour; glass texels
// become glossy dark glass; rim texels take the rim colour; lamp texels glow
// (on the back half: red, with the brake lights; in front: with the headlights).
uniform bool textured = false;
uniform sampler2D base_tex : source_color, filter_linear_mipmap;
uniform sampler2D mask_tex : filter_linear_mipmap;
uniform vec4 rim_color : source_color = vec4(0.7, 0.7, 0.72, 1.0);
uniform float rim_metallic = 0.9;
uniform float rim_roughness = 0.3;
uniform float tail_glow = 0.6;
uniform float head_glow = 1.0;
// the patrol car: its painted panels keep the model's own livery (gloss only)
uniform bool keep_texture = false;
// fine surface detail baked from the source model: panel gaps, creases, vents, handles
uniform bool has_normal_tex = false;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap;
uniform float normal_strength = 1.0;

global uniform vec4 car_sky_top;
global uniform vec4 car_sky_horizon;
global uniform vec4 car_ground;
global uniform float car_reflect;
// The sky panorama itself (the same HDR the sky draws), its yaw and brightness:
// clouds, sun glow and the tree line on the horizon in the clear coat.
global uniform sampler2D car_env : filter_linear, repeat_enable;
global uniform float car_env_yaw;
global uniform float car_env_energy;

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
	float f_min = fresnel_min;
	float refl = reflect_mul;
	vec3 lamp = vec3(0.0);
	if (textured) {
		if (has_normal_tex) {   // (z rebuilt: normal maps may be stored as two channels)
			vec2 nxy = (texture(normal_tex, UV).rg * 2.0 - 1.0) * normal_strength;
			vec3 nm = vec3(nxy, sqrt(max(0.0, 1.0 - dot(nxy, nxy))));
			NORMAL = normalize(TANGENT * nm.x + BINORMAL * nm.y + NORMAL * nm.z);
		}
		vec3 tx = texture(base_tex, UV).rgb;
		vec4 m = texture(mask_tex, UV);
		// (shut lines are baked very dark: below the normal shade range they darken fully)
		float seam = keep_texture ? 1.0 : mix(1.0, clamp(tx.g * 2.5, 0.0, 1.0), m.r);
		vec3 painted = keep_texture ? tx : base * mix(1.0, tx.g * 2.0, 0.35) * seam;
		float lum_t = dot(tx, vec3(0.3, 0.59, 0.11));
		vec3 alb = mix(tx, painted, m.r);
		alb = mix(alb, vec3(0.02, 0.025, 0.03), m.g);
		alb = mix(alb, rim_color.rgb * mix(1.0, lum_t * 1.6, 0.5), m.b);
		// lamps on the back half are tail lights: red lenses whatever the texture says
		float rear = smoothstep(0.4, 0.8, car_pos.z) * m.a;
		alb = mix(alb, vec3(0.4, 0.02, 0.02) * (0.6 + lum_t), rear);
		// and on the front half, clear headlamp lenses (the generated tint, often pink or blue, dropped)
		alb = mix(alb, mix(vec3(lum_t), tx, 0.2), (1.0 - smoothstep(0.4, 0.8, car_pos.z)) * m.a);
		ALBEDO = alb * COLOR.rgb;   // baked contact shadows (import_mint.py)
		METALLIC = mix(mix(mix(0.15, METALLIC, m.r), 0.1, m.g), rim_metallic, m.b);
		ROUGHNESS = mix(mix(mix(0.55, ROUGHNESS, m.r), 0.06, m.g), rim_roughness, m.b);
		f_min = mix(mix(0.03, fresnel_min, m.r), 0.05, m.g);
		refl = mix(mix(0.3, reflect_mul, m.r), 0.9, m.g) * seam;
		// headlamps glow white-ish whatever tint the generated texture gave the lens
		vec3 head_col = mix(vec3(lum_t), tx, 0.25);
		lamp = mix(head_col * m.a * head_glow, vec3(1.0, 0.06, 0.03) * (0.4 + lum_t) * m.a * tail_glow,
				smoothstep(0.4, 0.8, car_pos.z));
	}

	vec3 n = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vec3 v = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
	vec3 r = reflect(-v, n);
	float h = r.y;
	vec3 sky = mix(car_sky_horizon.rgb, car_sky_top.rgb, sqrt(clamp(h, 0.0, 1.0)));
	if (car_env_energy > 0.0) {
		float cy = cos(car_env_yaw), sy = sin(car_env_yaw);
		vec3 rl = vec3(r.x * cy - r.z * sy, r.y, r.x * sy + r.z * cy);   // into the panorama's frame
		vec2 puv = vec2(atan(rl.x, -rl.z) / TAU + 0.5, acos(clamp(rl.y, -1.0, 1.0)) / PI);
		vec3 pano = textureLod(car_env, puv, 0.0).rgb * car_env_energy;
		pano /= 1.0 + 0.3 * pano;   // the sun: bright, not blinding
		sky = mix(sky, pano, 0.85);
	}
	vec3 road = mix(car_sky_horizon.rgb * 0.35, car_ground.rgb, smoothstep(0.0, 0.12, -h));
	// Textured (generated) bodies are never perfectly fair: a hard horizon line zigzags
	// across their panels like smudges, so theirs is a soft gradient.
	// (rebuilt hulls with a detail map are fair: they keep a crisper horizon)
	float soft = textured ? (has_normal_tex ? 0.07 : 0.14) : 0.0;
	vec3 env = textured ? mix(road, sky, smoothstep(-soft, soft, h)) : (h > 0.0 ? sky : road);
	// (Untextured parts only: a bright band where the sky meets the land. Real paint
	// reflects what is there, the panorama, so textured cars get no invented band.)
	if (!textured) {
		env += car_sky_horizon.rgb * 0.5 * (1.0 - smoothstep(0.0, 0.035, abs(h - 0.02)));
	}

	float nv = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	// Pearl: the base colour slides toward a cooler, lighter hue at the edges,
	// and the reflection picks up a faint rainbow tint.
	float edge = pearl * (1.0 - nv);
	ALBEDO = mix(ALBEDO, ALBEDO.brg * 0.5 + ALBEDO * 0.5 + vec3(0.06, 0.08, 0.12), edge);
	env *= mix(vec3(1.0), vec3(0.9, 1.0, 1.25), pearl);
	// Clear coat (Schlick, f0 = 4%): the one sharp reflection on top. The base coat
	// under it is lit by the engine (its own, rougher sky reflection included), and
	// gets what the coat reflects away. (Before: the sky was reflected twice, with an
	// invented horizon band: the plastic, over-shiny look.)
	float fresnel = f_min + (1.0 - f_min) * pow(1.0 - nv, 5.0);
	float coat = clamp(fresnel * car_reflect * refl, 0.0, 1.0);
	ALBEDO *= 1.0 - coat;
	EMISSION = env * coat * COLOR.r + lamp;
}
