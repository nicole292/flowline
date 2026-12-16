// What a car body or window mirrors beside the highway: a street of
// buildings (city) or a tree line (countryside), traced per pixel as a wall
// running along the road on each side. The reflection ray from the car hits
// that wall, so the reflection has real perspective and slides along the
// bodywork as the car drives past, the way it does on a real car.
// car_street: x = right wall x, y = left wall x (metres, world), z = city
// 0..1, w = night 0..1. x <= 0: no street (garage, menu).
global uniform vec4 car_street;

float street_hash(float x) { return fract(sin(x * 12.9898) * 43758.5453); }

// wp: world position of the shaded point, r: world reflection direction,
// day: the horizon light (car_sky_horizon). Returns colour and coverage.
vec4 street_reflect(vec3 wp, vec3 r, vec3 day) {
	if (car_street.x <= 0.0 || abs(r.x) < 0.03) {
		return vec4(0.0);
	}
	float wall_x = r.x > 0.0 ? car_street.x : car_street.y;
	float d = (wall_x - wp.x) / r.x;
	if (d <= 0.0) {
		return vec4(0.0);
	}
	vec3 hp = wp + r * d;
	float side = sign(r.x);
	float night = car_street.w;
	// City: blocks 26 m long with gaps, 14-54 m tall, windows in a grid.
	float bid = floor(hp.z / 26.0);
	float hb = 14.0 + 40.0 * street_hash(bid + side * 41.0);
	float gap = step(0.86, fract(hp.z / 26.0));
	float in_b = step(hp.y, hb) * (1.0 - gap);
	vec2 cell = floor(vec2(hp.z / 2.9, hp.y / 3.3));
	vec2 wq = vec2(fract(hp.z / 2.9), fract(hp.y / 3.3));
	float detail = 1.0 - smoothstep(30.0, 110.0, d);   // fine grid fades before it shimmers
	float win = step(0.2, wq.x) * step(wq.x, 0.8) * step(0.3, wq.y) * step(wq.y, 0.85);
	vec3 wall = day * mix(0.38, 0.6, street_hash(bid * 0.37 + 3.0));
	vec3 bcol = mix(wall, mix(wall, day * 0.18, win), detail);
	float lit = step(0.72, street_hash(cell.x * 7.1 + cell.y * 13.7 + bid));
	vec3 bnight = mix(vec3(0.015), vec3(1.0, 0.8, 0.55) * 0.9, lit * win * detail);
	bcol = mix(bcol, bnight, night);
	// Countryside: a ragged tree line about 7-12 m tall.
	float th = 8.0 + 2.5 * sin(hp.z * 0.21) + 1.8 * sin(hp.z * 0.57 + 1.3) + 1.0 * sin(hp.z * 1.7 + side);
	float in_t = step(hp.y, th);
	vec3 tcol = day * vec3(0.11, 0.15, 0.09) * (1.0 - 0.9 * night);
	float city = car_street.z;
	float hit = mix(in_t, in_b, city) * step(0.0, hp.y) * (1.0 - smoothstep(160.0, 420.0, d));
	return vec4(mix(tcol, bcol, city), hit);
}
