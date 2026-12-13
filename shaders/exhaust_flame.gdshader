// Exhaust flame for the pops and crackles: two crossed quads pointing back
// from the pipe, blue at the base, orange at the tip. Drawn additively;
// `flame` 0 draws nothing (the mesh stays visible, so no compile stalls).
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, fog_disabled;

uniform float flame = 0.0;
uniform float seed = 0.0;
uniform float nitro = 0.0;   // 1: a long blue nitro flame

void fragment() {
	float along = UV.y;            // 0 at the pipe, 1 at the tip
	float across = abs(UV.x - 0.5) * 2.0;
	float flicker = 0.8 + 0.2 * sin(TIME * 90.0 + seed * 7.0 + along * 12.0);
	float width = mix(0.85, 0.2, along) * flicker;
	float shape = (1.0 - smoothstep(width * 0.4, width, across)) * (1.0 - smoothstep(0.35 * flame + 0.2, 1.0, along));
	vec3 col = mix(vec3(0.35, 0.55, 1.0), vec3(1.0, 0.38, 0.04), smoothstep(0.05, 0.3, along));
	col = mix(col, mix(vec3(0.6, 0.8, 1.0), vec3(0.2, 0.4, 1.0), along), nitro);
	col = mix(col, vec3(1.0, 0.8, 0.45), (1.0 - across) * 0.2);
	ALBEDO = col * shape * flame * 2.2;
}
