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
uniform float blink_side = 0.0;   // player's turn signal: that side's tail lamp blinks amber (2 = both)
uniform float head_glow = 1.0;
uniform float drl_strength = 0.9;   // LED running-light outline round the headlamps (0: classic lamps)
// the patrol car: its painted panels keep the model's own livery (gloss only)
uniform bool keep_texture = false;
// Clean paint: flat colour; only the darkest texels (real panel gaps) still show.
uniform bool clean_paint = false;
// fine surface detail baked from the source model: panel gaps, creases, vents, handles
uniform bool has_normal_tex = false;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap;
uniform float normal_strength = 1.0;
// Road dust (0 clean .. 1 dusty): settles low on the body and in the gaps, dulls the coat.
uniform float dirt : hint_range(0.0, 1.0) = 0.0;
// Clear coat: how sharp the sun's highlight in it is (a real coat is nearly a mirror).
uniform float coat_roughness : hint_range(0.02, 0.5) = 0.28;

// Passed to light(): the clear coat's strength here, and the metallic flakes
// (a tiny tilted mirror per cell, and how many of them can be seen at this distance).
varying float coat_k;
varying float flake_k;
varying vec3 flake_n;

global uniform vec4 car_sky_top;
global uniform vec4 car_sky_horizon;
global uniform vec4 car_ground;
global uniform float car_reflect;
// The sky panorama itself (the same HDR the sky draws), its yaw and brightness:
// clouds, sun glow and the tree line on the horizon in the clear coat.
global uniform sampler2D car_env : filter_linear, repeat_enable;
global uniform float car_env_yaw;
global uniform float car_env_energy;
#include "res://shaders/street_refl.gdshaderinc"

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
	float pm = 1.0;     // paint (vs glass, trim, lamps)
	float glass = 0.0;
	float lens = 0.0;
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
		if (clean_paint) {
			seam = mix(1.0, 0.25 + 0.75 * smoothstep(0.04, 0.12, tx.g), m.r);
		}
		vec3 painted = keep_texture ? tx : base * (clean_paint ? 1.0 : mix(1.0, tx.g * 2.0, 0.35)) * seam;
		float lum_t = dot(tx, vec3(0.3, 0.59, 0.11));
		vec3 alb = mix(tx, painted, m.r);
		alb = mix(alb, vec3(0.02, 0.025, 0.03), m.g);
		alb = mix(alb, rim_color.rgb * mix(1.0, lum_t * 1.6, 0.5), m.b);
		// lamps on the back half are tail lights: red lenses whatever the texture says
		float rear = smoothstep(0.4, 0.8, car_pos.z) * m.a;
		alb = mix(alb, vec3(0.4, 0.02, 0.02) * (0.6 + lum_t), rear);
		// and on the front half, headlamp units: a clear lens over a chrome reflector
		// (dark, mirror-like: it shows the sky, as real lamps do by day), outlined by a
		// thin running-light strip along the lamp's edge. (Before: the generated
		// texture's flat white blob.)
		float front = (1.0 - smoothstep(0.4, 0.8, car_pos.z));
		float head = front * smoothstep(0.35, 0.65, m.a);
		float drl = front * smoothstep(0.08, 0.3, m.a) * (1.0 - smoothstep(0.4, 0.75, m.a));
		alb = mix(alb, vec3(0.05, 0.055, 0.06) + 0.12 * lum_t, head);
		// Everything else (grilles, intakes, diffusers, mirror bases, window surrounds,
		// badges): the generated texture's smudgy shades become real materials. Bright,
		// colourless texels are chrome; the rest is black plastic trim, its detail kept
		// as light and shade.
		float other = clamp(1.0 - m.r - m.g - m.b - m.a, 0.0, 1.0);
		float tmax = max(tx.r, max(tx.g, tx.b));
		float tsat = (tmax - min(tx.r, min(tx.g, tx.b))) / max(tmax, 0.001);
		float chrome = other * smoothstep(0.5, 0.68, lum_t) * (1.0 - smoothstep(0.12, 0.25, tsat));
		float plastic = other - chrome;
		alb = mix(alb, vec3(0.03, 0.031, 0.034) * (0.6 + 1.4 * lum_t), plastic * 0.85);
		alb = mix(alb, vec3(0.78, 0.79, 0.8), chrome);
		ALBEDO = alb * COLOR.rgb;   // baked contact shadows (import_mint.py)
		METALLIC = mix(mix(mix(mix(mix(0.15, METALLIC, m.r), 0.1, m.g), rim_metallic, m.b), 0.0, head), 1.0, chrome);
		ROUGHNESS = mix(mix(mix(mix(mix(mix(0.55, ROUGHNESS, m.r), 0.06, m.g), rim_roughness, m.b), 0.05, head), 0.6, plastic), 0.14, chrome);
		f_min = mix(mix(mix(0.03, fresnel_min, m.r), 0.05, m.g), 0.45, head);
		refl = mix(mix(mix(0.3, reflect_mul, m.r), 0.9, m.g) * seam, 1.0, head);
		// headlamps glow white-ish whatever tint the generated texture gave the lens
		pm = m.r;
		glass = m.g;
		lens = m.a;
		vec3 head_col = vec3(0.95, 0.97, 1.0);
		lamp = mix(head_col * (m.a * head_glow + drl * drl_strength), mix(vec3(1.0, 0.035, 0.02) * tail_glow, vec3(1.0, 0.36, 0.02) * 3.0,
				(abs(blink_side) > 1.5 || car_pos.x * blink_side > 0.0) ? 1.0 : 0.0) * (0.4 + lum_t) * m.a,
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
	// The street beside the road, mirrored in the paint (buildings or trees).
	vec4 st = street_reflect((INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz, r, car_sky_horizon.rgb);
	env = mix(env, st.rgb, st.a * smoothstep(-0.02, 0.02, h));

	float nv = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	// Metallic paint: brighter where it faces you, darker and deeper toward the
	// edges (the aluminium flakes lie flat in the paint: "flop"), and in close-up
	// single flakes sparkle in the sun (light()). Solid colours (gloss) do neither.
	float metal = smoothstep(0.2, 0.55, metallic) * pm;
	ALBEDO *= mix(1.0, 0.62 + 0.5 * pow(nv, 0.7), metal);
	float cells = 300.0;   // flakes about 3 mm across, gone once smaller than a pixel
	vec3 cid = floor(car_pos * cells);
	vec3 rnd = fract(sin(vec3(dot(cid, vec3(127.1, 311.7, 74.7)), dot(cid, vec3(269.5, 183.3, 246.1)),
			dot(cid, vec3(113.5, 271.9, 124.6)))) * 43758.5453);
	float px = length(fwidth(car_pos)) * cells;
	flake_k = metal * (1.0 - smoothstep(0.5, 1.4, px)) * step(0.82, rnd.x);
	flake_n = normalize(NORMAL + (rnd - 0.5) * 0.3);
	// Road dust: heavier low down (sills, bumpers, behind the wheels) and in the
	// shadowed gaps (the baked contact shadow), in soft patches; dulls the shine.
	vec3 q = car_pos * vec3(2.3, 3.1, 1.7);
	float dn = sin(q.x + 1.7 * sin(q.z)) * sin(q.z * 1.3 + 1.3 * sin(q.y * 2.0)) * 0.5
			+ sin(q.x * 3.7 + q.y * 2.9 + q.z * 4.1) * 0.25;   // soft patches, -0.75..0.75
	float low = 1.0 - smoothstep(0.15, 0.85, car_pos.y + dn * 0.12);   // sills, bumpers, behind the wheels
	float dm = dirt * (0.08 + 0.82 * low) * (0.85 + 0.25 * dn) * (0.8 + 0.4 * (1.0 - COLOR.r)) * (1.0 - lens);
	dm = clamp(dm * mix(1.0, 0.4, glass), 0.0, 0.85);
	ALBEDO = mix(ALBEDO, vec3(0.36, 0.33, 0.29) * COLOR.rgb, dm * 0.8);
	ROUGHNESS = mix(ROUGHNESS, 0.85, dm);
	METALLIC = mix(METALLIC, 0.0, dm);
	refl *= 1.0 - 0.85 * dm;
	flake_k *= 1.0 - dm;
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
	coat_k = clamp(refl, 0.0, 1.0) * (textured ? max(pm, glass) : 1.0) * COLOR.r;
}

// Lighting by the sun and lamps, with their shadows: the engine's usual diffuse and
// GGX specular for the base coat, plus the clear coat's own sharp highlight (the
// sun as a bright point on the bonnet) and the flakes' sparkle. Without this the
// coat could only reflect the sky (fragment(), no shadows), so the sun glint showed
// up in shade too.
void light() {
	float ndl = clamp(dot(NORMAL, LIGHT), 0.0, 1.0);
	vec3 lc = LIGHT_COLOR * ATTENUATION * ndl;
	DIFFUSE_LIGHT += lc / PI;
	vec3 hv = normalize(VIEW + LIGHT);
	float ndh = clamp(dot(NORMAL, hv), 0.0, 1.0);
	float ndv = clamp(dot(NORMAL, VIEW), 0.001, 1.0);
	float vdh = clamp(dot(VIEW, hv), 0.0, 1.0);
	float fv = pow(1.0 - vdh, 5.0);
	// base coat
	float a = max(ROUGHNESS * ROUGHNESS, 0.002);
	float a2 = a * a;
	float dd = ndh * ndh * (a2 - 1.0) + 1.0;
	float k = a * 0.5;
	float vis = 0.25 / ((ndl * (1.0 - k) + k) * (ndv * (1.0 - k) + k));
	vec3 f0 = mix(vec3(0.04), ALBEDO, METALLIC);
	SPECULAR_LIGHT += lc * (a2 / (PI * dd * dd)) * vis * (f0 + (1.0 - f0) * fv);
	// clear coat (f0 4%)
	float ac = coat_roughness * coat_roughness;
	float ac2 = ac * ac;
	float dc = ndh * ndh * (ac2 - 1.0) + 1.0;
	float kc = ac * 0.5;
	float visc = 0.25 / ((ndl * (1.0 - kc) + kc) * (ndv * (1.0 - kc) + kc));
	SPECULAR_LIGHT += lc * (ac2 / (PI * dc * dc)) * visc * (0.04 + 0.96 * fv) * coat_k * 0.4;
	// flakes: each a tiny mirror tilted its own way, so a few catch the sun
	if (flake_k > 0.0) {
		SPECULAR_LIGHT += lc * pow(clamp(dot(flake_n, hv), 0.0, 1.0), 400.0) * flake_k * 1.6 * mix(vec3(1.0), normalize(ALBEDO + 0.01) * 1.7, 0.5);
	}
}
