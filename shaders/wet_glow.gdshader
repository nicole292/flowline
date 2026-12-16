shader_type spatial;
// Night: the red light a car's tail lamps throw on the road behind it, a
// soft glow under each lamp fading out within a few metres.
// Additive and unshaded: one cheap quad per car, only drawn at night.
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform vec4 color : source_color = vec4(1.0, 0.08, 0.04, 1.0);
uniform float energy = 0.7;
uniform float lamp_u = 0.256;    // lamp distance from the centre, as a share of the quad width (0 = one centre lamp)
uniform float lamp_w = 0.045;

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	// Soft red light thrown on the road behind each tail lamp, the way real
	// lamps light the tarmac: wide, brightest just behind the bumper, gone
	// within a couple of metres, plus a faint spill under the whole tail.
	// (It was a long thin streak per lamp: it read as red lines, not light.)
	float u = UV.x - 0.5;
	float y = UV.y;                       // 0 at the bumper .. 1 at the far end
	float lamps = exp(-pow((abs(u) - lamp_u) / (lamp_w * 2.8 * (1.0 + 1.2 * y)), 2.0));
	float along = exp(-y * 3.2) * smoothstep(0.0, 0.05, y);
	float spill = exp(-pow(u / 0.42, 2.0)) * exp(-y * 4.5) * smoothstep(0.0, 0.05, y) * 0.35;
	float rip = 0.9 + 0.1 * sin(wpos.z * 5.0 + sin(wpos.z * 1.3) * 2.0);   // a little shimmer on the wet road
	ALBEDO = color.rgb * (lamps * along + spill) * rip * energy;
}
