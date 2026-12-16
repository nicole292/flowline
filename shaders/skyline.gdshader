// Distant city skyline: a band round the horizon (HighwayWorld._build_skyline)
// with procedural tower blocks and window grids. By day the towers sit pale
// in the haze; at night they go dark and thousands of windows light up.
// Unshaded and fog-free (the haze is mixed in here, so night windows are not
// fogged away), opaque with discard: one cheap draw.
shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled;

uniform vec4 tower_color : source_color = vec4(0.55, 0.6, 0.68, 1.0);
uniform vec4 haze_color : source_color = vec4(0.8, 0.84, 0.9, 1.0);
uniform float haze = 0.55;
uniform float amount = 1.0;           // 0 out on the open road .. 1 near a city: towers rise and sink
uniform float windows = 0.0;          // night: window glow strength
uniform vec4 window_color : source_color = vec4(1.0, 0.78, 0.45, 1.0);
const float COLS = 300.0;             // tower slots round the circle
const float BAND_H = 200.0;           // band height in metres (mesh)

float hash(float x) {
	return fract(sin(x * 127.1 + 311.7) * 43758.5453);
}

float vnoise(float x) {
	float i = floor(x);
	float f = fract(x);
	return mix(hash(i), hash(i + 1.0), f * f * (3.0 - 2.0 * f));
}

varying float local_y;
varying vec2 local_xz;

void vertex() {
	local_y = VERTEX.y;
	local_xz = VERTEX.xz;
}

void fragment() {
	float u = UV.x;
	float y = local_y + BAND_H * 0.5 - 6.0;    // metres above the ground line
	float c = floor(u * COLS);
	// Districts: dense downtown clusters with low suburbs between.
	float district = smoothstep(0.3, 0.8, vnoise(u * 14.0)) * 0.8 + 0.2 * vnoise(u * 41.0);
	// Downtown straight ahead, at the end of the highway: the tallest towers.
	float ahead = abs(atan(local_xz.x, -local_xz.y));
	float downtown = 1.0 - smoothstep(0.08, 0.5, ahead);
	district = max(district, downtown);
	float r = hash(c);
	float h = ((10.0 + (70.0 + 80.0 * downtown) * r * r) * district + 4.0 * hash(c + 9.0)) * amount;
	// Narrower towers: each slot has a gap on one side, so slots read as separate blocks.
	float in_slot = fract(u * COLS);
	float slim = 0.15 + 0.2 * hash(c + 3.0);
	if (y > h || in_slot < slim * hash(c + 5.0) || in_slot > 1.0 - slim * (1.0 - hash(c + 5.0))) {
		discard;
	}
	// Slight shading per tower and darker toward the ground.
	float shade = 0.85 + 0.3 * hash(c + 17.0);
	vec3 col = tower_color.rgb * shade * mix(0.8, 1.0, clamp(y / 40.0, 0.0, 1.0));
	// Windows: 5 m floor, 6 per slot; fade to their average where they would shimmer.
	float fx = u * COLS * 6.0;
	float fy = y / 3.6;
	vec2 cell = vec2(fract(fx), fract(fy));
	float win = step(0.25, cell.x) * step(cell.x, 0.75) * step(0.3, cell.y) * step(cell.y, 0.75);
	float lit = step(0.55, hash(floor(fx) * 1.37 + floor(fy) * 17.13 + c));
	float detail = 1.0 - clamp(max(fwidth(fx), fwidth(fy)) * 1.5 - 0.5, 0.0, 1.0);
	float glow = mix(0.25 * 0.45, win * lit, detail) * windows * step(2.0, y);
	col = mix(col, haze_color.rgb, haze);
	ALBEDO = col + window_color.rgb * glow;
}
