shader_type spatial;
// The infotainment screen: a dark-mode navigation map that scrolls as you
// drive (streets, blocks, a park, a river, the highway with your route on
// it in blue and your car's arrow), a status bar along the top, and a
// now-playing card on the right. All drawn here; nothing is a texture.
render_mode unshaded, cull_back, shadows_disabled;

uniform float aspect = 1.85;
uniform float dist = 0.0;       // metres driven
uniform vec4 accent : source_color = vec4(0.2, 0.6, 1.0, 1.0);
uniform float bright = 1.0;

float h21(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }

void fragment() {
	vec2 p = vec2(UV.x * aspect, UV.y);
	vec3 col = vec3(0.045, 0.05, 0.06);
	float map_w = aspect * 0.68;
	if (p.x < map_w && p.y > 0.1) {
		// map coordinates in metres: the map turns with the route (north up
		// would scroll sideways); 1 screen height = 600 m
		vec2 m = vec2((p.x - map_w * 0.5) * 600.0, (p.y - 0.78) * 600.0 - dist);
		vec2 blk = floor(m / 90.0);
		vec2 f = fract(m / 90.0);
		float kind = h21(blk);
		vec3 ground = vec3(0.075, 0.08, 0.09);
		ground = mix(ground, vec3(0.06, 0.1, 0.07), step(0.86, kind));          // parks
		ground = mix(ground, vec3(0.1, 0.105, 0.115), step(0.5, kind) * step(kind, 0.86) * step(0.12, f.x) * step(f.x, 0.88) * step(0.12, f.y) * step(f.y, 0.88));   // buildings
		col = ground;
		// a river winding across now and then
		float rv = abs(m.x - 140.0 * sin(m.y * 0.004) - 160.0);
		col = mix(col, vec3(0.06, 0.1, 0.16), 1.0 - smoothstep(18.0, 22.0, rv));
		// streets on the block grid, wider avenues every 4th
		vec2 sd = min(f, 1.0 - f) * 90.0;
		float ave = max(step(fract(blk.x / 4.0), 0.01), step(fract(blk.y / 4.0), 0.01));
		float street = 1.0 - smoothstep(2.5, 4.0, min(sd.x, sd.y));
		col = mix(col, vec3(0.2, 0.21, 0.23) + 0.06 * ave, street);
		// the highway up the middle and the route on it
		float hw = abs(m.x);
		col = mix(col, vec3(0.32, 0.3, 0.24), 1.0 - smoothstep(9.0, 11.0, hw));
		col = mix(col, accent.rgb * 1.1, (1.0 - smoothstep(4.5, 6.5, hw)) * step(m.y + dist, 40.0));
		// your position: an arrow with a soft halo
		vec2 a = (p - vec2(map_w * 0.5, 0.78)) / 0.045;
		float arrow = step(abs(a.x) * 1.6 - a.y * 0.8, 0.8) * step(-0.9, a.y) * step(a.y, 1.0) * step(abs(a.x), 1.0);
		col += accent.rgb * 0.25 * exp(-dot(a, a) * 0.4);
		col = mix(col, vec3(0.95), arrow * step(0.0, 1.0 - a.y));
		// next-turn panel in the top-left corner of the map
		float panel = step(p.x, map_w * 0.42) * step(0.12, p.y) * step(p.y, 0.3) * step(0.02, p.x);
		col = mix(col, vec3(0.05, 0.12, 0.2), panel * 0.9);
	} else if (p.y > 0.1) {
		// now-playing card: album art (a gradient), track bars, progress
		vec2 c = vec2((p.x - map_w) / (aspect - map_w), (p.y - 0.1) / 0.9);
		col = vec3(0.06, 0.065, 0.075);
		float art = step(0.12, c.x) * step(c.x, 0.88) * step(0.06, c.y) * step(c.y, 0.5);
		vec3 art_c = mix(vec3(0.9, 0.3, 0.45), vec3(0.25, 0.3, 0.9), c.x + c.y * 0.5);
		col = mix(col, art_c * 0.8, art);
		float line1 = step(0.12, c.x) * step(c.x, 0.8) * step(0.58, c.y) * step(c.y, 0.63);
		float line2 = step(0.12, c.x) * step(c.x, 0.6) * step(0.68, c.y) * step(c.y, 0.72);
		col = mix(col, vec3(0.8), line1);
		col = mix(col, vec3(0.45), line2);
		float bar = step(0.12, c.x) * step(c.x, 0.88) * step(0.82, c.y) * step(c.y, 0.84);
		float prog = step(c.x, 0.12 + 0.76 * fract(dist * 0.0003));
		col = mix(col, mix(vec3(0.25), accent.rgb, prog), bar);
	} else {
		// status bar: clock and icons as small light blocks
		col = vec3(0.02, 0.022, 0.026);
		float ic = step(0.035, p.y) * step(p.y, 0.065);
		for (int k = 0; k < 4; k++) {
			float x0 = aspect - 0.08 - float(k) * 0.07;
			col = mix(col, vec3(0.7), ic * step(x0, p.x) * step(p.x, x0 + 0.04));
		}
		col = mix(col, vec3(0.85), ic * step(0.04, p.x) * step(p.x, 0.2));
	}
	ALBEDO = col * bright;
}
