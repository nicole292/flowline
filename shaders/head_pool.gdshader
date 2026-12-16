shader_type spatial;
// Night: the pool of light a car's headlights throw on the road ahead of it,
// two overlapping beams fading with distance. Additive and unshaded: one
// cheap quad per car, only drawn at night (CarVisual.set_wet).
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;

uniform vec4 color : source_color = vec4(1.0, 0.9, 0.72, 1.0);
uniform float energy = 0.55;
uniform float lamp_u = 0.22;    // beam centres, share of the quad width from the middle (0: one beam)

void fragment() {
	// UV.y 0 at the bumper, 1 at the far end of the pool.
	float d = UV.y;
	float spread = 0.06 + 0.2 * d;   // beams widen away from the car
	float u = UV.x - 0.5;
	float b = exp(-pow((u - lamp_u * (1.0 - d * 0.6)) / spread, 2.0))
			+ exp(-pow((u + lamp_u * (1.0 - d * 0.6)) / spread, 2.0));
	float along = smoothstep(0.0, 0.12, d) * (1.0 - smoothstep(0.35, 1.0, d));
	float sides = 1.0 - smoothstep(0.36, 0.5, abs(u));   // never a hard edge at the quad's sides
	ALBEDO = color.rgb * min(b, 1.3) * along * sides * energy;
}
