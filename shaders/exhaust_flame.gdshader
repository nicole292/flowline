// Exhaust flame for the pops and crackles: two crossed quads pointing back
// from the pipe, blue at the base, orange at the tip. Drawn additively;
// `flame` 0 draws nothing (the mesh stays visible, so no compile stalls).
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, fog_disabled;

uniform float flame = 0.0;
uniform float seed = 0.0;
uniform float nitro = 0.0;   // 1: the long boost flame (orange-red)

void fragment() {
	float along = UV.y;            // 0 at the pipe, 1 at the tip
	float across = abs(UV.x - 0.5) * 2.0;
	float flicker = 0.8 + 0.2 * sin(TIME * 90.0 + seed * 7.0 + along * 12.0);
	float width = mix(0.85, 0.2, along) * flicker;
	float shape = (1.0 - smoothstep(width * 0.4, width, across)) * (1.0 - smoothstep(0.35 * flame + 0.2, 1.0, along));
	vec3 col = mix(vec3(0.35, 0.55, 1.0), vec3(1.0, 0.38, 0.04), smoothstep(0.05, 0.3, along));
	// Boost (nitro = 1): a natural fuel flame, warm yellow-orange at the pipe
	// fading to deep orange-red at the tip; kept below white (playtest: "the
	// boost flame is white, make it orange-red but natural").
	vec3 boost = mix(vec3(1.0, 0.52, 0.12), vec3(0.85, 0.16, 0.02), smoothstep(0.0, 0.8, along));
	col = mix(col, boost, nitro);
	col = mix(col, vec3(1.0, 0.7, 0.3), (1.0 - across) * 0.15 * (1.0 - along));
	ALBEDO = col * shape * flame * mix(2.2, 1.15, nitro);
}
