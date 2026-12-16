shader_type spatial;
// Lamp flares on traffic: a soft glow at each tail lamp (red) and, at night,
// each headlamp (white). One mesh per car: every vertex sits at its lamp's
// centre, UV holds the corner (-1..1), and the quad is built facing the
// camera here. It never gets smaller than a few pixels, so a car far down
// the road still shows as two red dots, the way real traffic does; up close
// it is just a soft glow round the lamp. Depth-tested, so the car's own body
// hides the lamps on its far side.
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform vec4 color : source_color = vec4(1.0, 0.1, 0.05, 1.0);
uniform float energy = 1.0;
uniform float size = 0.16;         // radius in metres up close
uniform float min_px = 0.0016;     // minimum radius as a share of the distance (~ a few pixels)
uniform float far_fade = 700.0;
uniform float near_from = 14.0;  // up close the real lamp takes over (night: nearer, so dark cars still show)

varying float fade;

void vertex() {
	vec3 c = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float d = max(-c.z, 0.1);
	float r = max(size, d * min_px);
	// Only for spotting traffic far ahead: gone up close, where the real lamp is seen.
	fade = (1.0 - smoothstep(far_fade * 0.6, far_fade, d)) * smoothstep(near_from, near_from * 2.5, d);
	// a little towards the camera, out of the lamp's own glass
	vec3 p = c + vec3(UV * r, 0.0) + normalize(-c) * 0.25;
	POSITION = PROJECTION_MATRIX * vec4(p, 1.0);
}

void fragment() {
	float q = dot(UV, UV);
	float core = exp(-q * 9.0);
	float halo = exp(-q * 2.5) * 0.25;
	ALBEDO = color.rgb * (core + halo) * energy * fade;
}
// (warm-up: game._warm_up draws it on the hidden traffic cars)
