// Garage / home-screen turntable under the player's car: polished dark
// floor, a soft spotlight pool in the middle and a glowing accent ring.
// Opaque (discard outside the disc): no blending cost.
shader_type spatial;
render_mode cull_back, specular_schlick_ggx;

uniform vec4 ring_color : source_color = vec4(1.0, 0.7, 0.12, 1.0);
uniform float ring_energy = 1.3;
uniform vec2 car_size = vec2(1.9, 4.6);   // width, length in metres (game.gd)
uniform float disc_size = 6.8;

void fragment() {
	float d = length(UV - 0.5) * 2.0;
	if (d > 1.0) {
		discard;
	}
	float aa = fwidth(d) * 1.5;
	float ring = smoothstep(0.952 - aa, 0.958, d) * (1.0 - smoothstep(0.968, 0.974 + aa, d));
	float rim = smoothstep(0.975, 0.985, d);
	// Fine concentric grooves, like a brushed turntable.
	// (faded out where they would shimmer: more than ~1 groove per pixel)
	float groove_fade = 1.0 - clamp(fwidth(d) * 260.0 / 3.0, 0.0, 1.0);
	float groove = 1.0 - 0.15 * groove_fade * (0.5 + 0.5 * sin(d * 260.0));
	float pool = 1.0 - smoothstep(0.0, 0.9, d);
	// Lit (not glowing) so the car's shadow lands on it and it stays grounded.
	// Soft contact shadow under the car: reflections of the sky would
	// otherwise fill the sun shadow and the car would seem to float.
	vec2 p = (UV - 0.5) * disc_size;
	float e = length(p / (car_size * 0.5));
	float occl = 1.0 - smoothstep(0.55, 1.25, e);
	ALBEDO = (vec3(0.018, 0.019, 0.022) * groove + vec3(0.03) * pool * pool) * (1.0 - 0.8 * occl) + vec3(0.3) * rim;
	METALLIC = 0.25;
	ROUGHNESS = mix(mix(0.16, 0.45, rim), 1.0, occl);
	SPECULAR = 0.5 * (1.0 - 0.95 * occl);
	EMISSION = ring_color.rgb * ring * ring_energy;
}
