shader_type spatial;
// The digital instrument display behind the wheel: a speed dial on the
// left, a rev dial on the right (red zone at the top end), and between them
// a driver-assist view of the lane ahead with the dashes streaming past.
// The numbers are Label3Ds on top (cockpit.gd). UV: x across, y down.
render_mode unshaded, cull_back, shadows_disabled;

uniform float aspect = 3.2;      // width / height
uniform float speed_frac = 0.0;  // 0..1 of the dial
uniform float rpm = 0.0;         // 0..1
uniform float dist = 0.0;        // metres driven (streams the lane dashes)
uniform vec4 accent : source_color = vec4(0.2, 0.6, 1.0, 1.0);
uniform float bright = 1.0;

float ring(vec2 p, vec2 c, float r, float w) {
	return 1.0 - smoothstep(w * 0.5 - 0.004, w * 0.5 + 0.004, abs(length(p - c) - r));
}

// angle along a 240-degree dial, 0 at the bottom left .. 1 at the bottom right
float dial_t(vec2 p, vec2 c) {
	vec2 d = p - c;
	float a = atan(d.x, -d.y);            // 0 straight down, +-PI straight up
	a = a < 0.0 ? a + 2.0 * PI : a;       // 0..2PI clockwise from the bottom
	return (a - radians(60.0)) / radians(240.0);
}

vec3 gauge(vec2 p, vec2 c, float r, float val, float red_from, inout float hit) {
	float t = dial_t(p, c);
	float on_arc = step(0.0, t) * step(t, 1.0);
	vec3 col = vec3(0.0);
	float track = ring(p, c, r, 0.035) * on_arc;
	col += vec3(0.12, 0.13, 0.15) * track;
	float lit = track * step(t, val);
	vec3 lc = mix(accent.rgb, vec3(1.0, 0.18, 0.12), step(red_from, t));
	col = mix(col, lc * 1.2, lit);
	// ticks every 1/12, longer every 1/4
	float tk = fract(t * 12.0 + 0.5) - 0.5;
	float major = step(abs(fract(t * 4.0 + 0.5) - 0.5), 0.02);
	float tick = (1.0 - smoothstep(0.01, 0.03, abs(tk))) * on_arc
			* step(length(p - c), r - 0.035) * step(r - mix(0.075, 0.11, major), length(p - c));
	col += vec3(0.75) * tick * mix(0.55, 1.0, major) * mix(1.0, 1.4, step(red_from, t)) * mix(vec3(1.0), vec3(1.0, 0.35, 0.3), step(red_from, t));
	// a soft glow inside the lit arc, and a thin outer bezel ring
	col += lc * 0.18 * exp(-pow((length(p - c) - r) / 0.05, 2.0)) * on_arc * step(t, val);
	col += vec3(0.25) * ring(p, c, r + 0.07, 0.006);
	hit = max(hit, step(length(p - c), r + 0.08));
	return col;
}

void fragment() {
	vec2 p = vec2(UV.x * aspect, UV.y);
	// glass: deep blue-black, a little lighter at the top
	vec3 col = mix(vec3(0.02, 0.025, 0.035), vec3(0.005, 0.007, 0.01), UV.y);
	float hit = 0.0;
	float r = 0.36;
	vec2 cl = vec2(0.5 + 0.05 * aspect, 0.52);
	vec2 cr = vec2(aspect - 0.5 - 0.05 * aspect, 0.52);
	col += gauge(p, cl, r, speed_frac, 1.1, hit);
	col += gauge(p, cr, r, rpm, 0.85, hit);
	// The lane ahead between the dials, in perspective: two lane lines
	// converging to a vanishing point, dashes streaming towards you, and your
	// car as a small shape at the bottom.
	float mx = aspect * 0.5;
	float span = cr.x - cl.x - 2.0 * r - 0.1;
	if (abs(p.x - mx) < span * 0.5 && span > 0.15) {
		float y = (p.y - 0.18) / 0.72;                 // 0 at the horizon .. 1 near
		if (y > 0.0 && y < 1.0) {
			float persp = 0.06 + y * 0.94;
			float lane = (p.x - mx) / (span * 0.5 * persp);   // -1..1 across the lane at this depth
			float edge = 1.0 - smoothstep(0.02, 0.06, abs(abs(lane) - 1.0) * persp);
			float depth = 1.0 / (0.08 + y);                   // fake distance
			float dash = step(0.5, fract(depth * 0.9 + dist * 0.09));
			col += vec3(0.85) * edge * (0.25 + 0.75 * dash) * smoothstep(0.0, 0.3, y);
			col += vec3(0.1, 0.11, 0.13) * step(abs(lane), 1.0) * y;   // road surface, neutral grey
		}
		// your car
		vec2 q = (p - vec2(mx, 0.8)) / vec2(0.1, 0.07);
		float car = step(abs(q.x), 1.0) * step(abs(q.y), 1.0) * step(dot(q, q), 1.6);
		col = mix(col, vec3(0.85, 0.88, 0.92), car);
	}
	// thin lit line along the top edge
	col += accent.rgb * 0.5 * (1.0 - smoothstep(0.0, 0.015, UV.y));
	ALBEDO = col * bright;
}
