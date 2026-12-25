shader_type spatial;
// City buildings along the highway: one unit box per building part in a
// MultiMesh (origin at the bottom centre, scaled to the part's size). All
// detail is procedural, but with real depth cues instead of flat paint:
//  - windows show the room behind them (interior mapping: a box room traced
//    per pixel, so walls, floor and ceiling move with parallax as you pass),
//    some with blinds half down; the glass on top reflects the real sky;
//  - concrete facades have recessed openings (lintel shadow, a protruding sill),
//    a slab ledge at each floor and balconies on some blocks, lit by the sun
//    through a bent normal so the ledges cast light and shade;
//  - curtain-wall towers: each glass panel tilts very slightly, which breaks
//    the reflection up the way real glazing does;
//  - rain streaks under sills, darker dirt at the base, stained roofs.
// INSTANCE_CUSTOM: r = random seed, g = style (0 glass tower, 1 concrete
// block, 2 pavement slab, 3 steel), b = hue pick 0..1, a = 1 for a plain part
// (cornice, rooftop plant, canopy: no windows), a >= 2 for a set-back upper
// part standing a - 2 metres above the street (its facade carries on).
// Compiled at start-up (game._warm_up).
render_mode cull_back;

uniform float night = 0.0;          // 0 day .. 1 night: lit rooms, crown lights
uniform float sunset = 0.0;         // golden hour: a few early lights
uniform sampler2D noise_tex : repeat_enable, filter_linear_mipmap;

varying vec3 lpos;      // metres from the part's bottom centre
varying vec3 lnrm;
varying vec3 size;
varying vec3 cam_l;     // camera, in the same local metres
varying vec3 wn;        // world-space face normal and up, to bend the normal for ledges
varying vec3 wup;
varying flat vec4 cust;   // flat: interpolation error, amplified by hash(), made the facades glitter

void vertex() {
	size = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	lpos = VERTEX * size;
	lnrm = NORMAL;
	cust = INSTANCE_CUSTOM;
	cam_l = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz * size;
	wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	wup = normalize(MODEL_MATRIX[1].xyz);
}

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }

vec3 hue(float h) {
	vec3 a = vec3(0.1, 0.85, 1.0);
	vec3 b = vec3(1.0, 0.15, 0.6);
	vec3 c = vec3(1.0, 0.6, 0.1);
	vec3 d = vec3(0.55, 0.3, 1.0);
	vec3 e = vec3(1.0, 0.12, 0.1);
	return h < 0.2 ? a : h < 0.4 ? b : h < 0.6 ? c : h < 0.8 ? d : e;
}

// The room behind a window: p = point on the glass in room units (x across,
// y up, 0..1), r = view ray in room units (z into the building). Returns the
// colour of whatever the ray hits first, as seen in daylight.
vec3 room(vec2 p, vec3 r, float rnd, out float depth) {
	vec3 o = vec3(p, 0.0);
	r.z = max(r.z, 0.001);
	vec3 tv = vec3((r.x > 0.0 ? 1.0 - o.x : -o.x) / (abs(r.x) > 1e-4 ? r.x : 1e-4),
			(r.y > 0.0 ? 1.0 - o.y : -o.y) / (abs(r.y) > 1e-4 ? r.y : 1e-4),
			1.0 / r.z);
	float t = min(tv.x, min(tv.y, tv.z));
	vec3 h = o + r * t;
	depth = h.z;
	vec3 wall = mix(vec3(0.62, 0.6, 0.56), vec3(0.5, 0.55, 0.6), step(0.5, rnd));
	wall = mix(wall, vec3(0.7, 0.66, 0.6), step(0.8, fract(rnd * 7.0)));
	vec3 c;
	if (t == tv.z) {
		c = wall;
		// a door or a cabinet on some back walls, a picture on others
		float door = step(0.55, fract(rnd * 3.7)) * step(abs(h.x - fract(rnd * 5.3) * 0.6 - 0.2), 0.09) * step(h.y, 0.75);
		c = mix(c, vec3(0.3, 0.24, 0.18), door);
	} else if (t == tv.y) {
		c = r.y > 0.0 ? vec3(0.78, 0.78, 0.76) * (0.85 + 0.15 * step(0.5, fract(h.x * 2.0 + h.z * 1.5)))   // ceiling tiles
				: mix(vec3(0.22, 0.2, 0.18), vec3(0.34, 0.3, 0.26), step(0.5, rnd));               // floor
	} else {
		c = wall * 0.8;
	}
	// rooms get darker towards the back, away from the window
	return c * mix(1.0, 0.55, clamp(depth, 0.0, 1.0));
}

void fragment() {
	float seed = cust.r;
	float style = cust.g;
	bool plain = cust.a > 0.5 && cust.a < 1.5;
	vec3 an = abs(lnrm);
	bool roof = an.y > 0.5;
	float across = an.x > 0.5 ? lpos.z * sign(lnrm.x) * -1.0 : lpos.x * sign(lnrm.z);
	float up = lpos.y + max(cust.a - 2.0, 0.0);   // a >= 2: an upper part, a - 2 metres above the street
	float lights = max(night, sunset * 0.35);
	float dist = length(lpos - cam_l);

	if (style > 2.5) {
		// Steel: billboard poles and frames, dark galvanised.
		ALBEDO = vec3(0.12, 0.125, 0.13);
		METALLIC = 0.4;
		ROUGHNESS = 0.6;
	} else if (style > 1.5) {
		// Pavement: concrete slabs with joints, a granite kerb along the road edge.
		vec2 q = lpos.xz;
		float joint = max(step(0.96, fract(q.x / 2.0)), step(0.96, fract(q.y / 2.0)));
		float n = texture(noise_tex, q * 0.05).r;
		float n2 = texture(noise_tex, q * 0.4).r;
		float slab = hash(floor(q / 2.0));
		vec3 col = vec3(0.36, 0.355, 0.35) * (0.82 + 0.25 * n + 0.08 * slab + 0.1 * n2);
		col *= 1.0 - 0.45 * joint;
		float kerb = 1.0 - step(0.4, size.x * 0.5 - abs(lpos.x));   // the last 40 cm at the road edge
		col = mix(col, vec3(0.46, 0.46, 0.45) * (0.9 + 0.2 * n2), kerb);
		ALBEDO = col;
		ROUGHNESS = mix(0.88 - 0.1 * n2, 0.35, night * 0.8);
		SPECULAR = 0.4;
	} else {

	// Facade material: grey concrete, warm sandstone, red-brown brick or charcoal panels.
	float mpick = fract(seed * 7.3);
	vec3 tint = mpick < 0.3 ? vec3(0.42, 0.42, 0.41) : mpick < 0.55 ? vec3(0.5, 0.44, 0.36)
			: mpick < 0.8 ? vec3(0.42, 0.26, 0.2) : vec3(0.24, 0.25, 0.27);
	tint *= 0.9 + 0.2 * fract(seed * 13.7);
	vec3 glass = mix(vec3(0.05, 0.08, 0.11), vec3(0.06, 0.1, 0.1), fract(seed * 3.1));
	glass = mix(glass, vec3(0.1, 0.08, 0.06), step(0.7, fract(seed * 5.7)));            // bronze glass
	float n_big = texture(noise_tex, vec2(across * 0.02, up * 0.01) + seed).r;

	if (roof) {
		vec2 q = lpos.xz;
		float edge = 1.0 - smoothstep(0.0, 0.6, min(size.x * 0.5 - abs(q.x), size.z * 0.5 - abs(q.y)));
		float n = texture(noise_tex, q * 0.08 + seed).r;
		ALBEDO = mix(vec3(0.2, 0.2, 0.19) * (0.7 + 0.5 * n), tint * 0.8, edge);   // gravel roof, stone coping
		ROUGHNESS = 0.92;
	} else if (plain) {
		// cornices, rooftop plant, canopies: plain stone or metal cladding
		float n = texture(noise_tex, vec2(across * 0.1, up * 0.3) + seed).r;
		ALBEDO = mix(tint * 0.95, vec3(0.32, 0.33, 0.34), step(0.5, fract(seed * 9.1))) * (0.85 + 0.25 * n);
		ROUGHNESS = 0.8;
		METALLIC = 0.1 * step(0.5, fract(seed * 9.1));
	} else {

	bool tower = style < 0.5;
	float floor_h = tower ? 3.6 : 3.2;
	float bay = tower ? 1.5 : mix(2.6, 3.6, fract(seed * 4.9));
	float lobby_h = tower ? 5.4 : 4.2;
	vec2 cell = vec2(floor(across / bay), floor((up - lobby_h) / floor_h));
	vec2 f = vec2(fract(across / bay), fract((up - lobby_h) / floor_h));
	float lobby = 1.0 - step(lobby_h, up);
	float top = smoothstep(size.y - 1.6, size.y - 1.2, up);
	float rnd = hash(cell + seed * 13.0);

	// Window opening inside the bay (room units), per building style.
	float ribbon = step(0.75, fract(seed * 2.9));    // long horizontal strip windows on some blocks
	vec2 w0 = tower ? vec2(0.035, 0.1) : vec2(mix(0.2, 0.3, fract(seed * 2.3)) * (1.0 - ribbon), 0.28);
	vec2 w1 = tower ? vec2(0.965, 0.92) : vec2(1.0 - w0.x, 0.8);
	float in_win = step(w0.x, f.x) * step(f.x, w1.x) * step(w0.y, f.y) * step(f.y, w1.y);
	in_win *= (1.0 - top) * (1.0 - lobby);
	// Balconies on some apartment blocks: a slab at each floor with a railing.
	float balc = (tower ? 0.0 : step(0.6, fract(seed * 6.1))) * (1.0 - lobby) * (1.0 - top);
	float balc_bay = balc * step(0.5, fract(cell.x * 0.5 + seed));      // every other bay

	// The view ray in room units: across, up, into the building.
	vec3 tdir = an.x > 0.5 ? vec3(0.0, 0.0, -sign(lnrm.x)) : vec3(sign(lnrm.z), 0.0, 0.0);
	vec3 nrm_l = vec3(sign(lnrm.x) * step(0.5, an.x), 0.0, sign(lnrm.z) * step(0.5, an.z));
	vec3 rd = normalize(lpos - cam_l);
	float room_d = tower ? 5.0 : 4.0;
	vec2 wsz = (w1 - w0);
	vec2 wp = (f - w0) / wsz;                    // 0..1 inside the window
	vec3 rr = vec3(dot(rd, tdir) / (bay * wsz.x), rd.y / (floor_h * wsz.y), dot(rd, -nrm_l) / room_d);
	// Rooms are only worked out where their glass is (> 0: the windows fade out
	// under the parapet); everywhere else they would be multiplied by zero.
	vec3 inside = vec3(0.0);
	float blind_on = 0.0;
	if (in_win > 0.0) {
		float depth;
		inside = room(wp, rr, rnd, depth);
		// blinds: down to a random height in some windows
		float blind = step(0.55, hash(cell * 1.3 + seed)) * hash(cell * 2.1 + seed) * 0.85;
		blind_on = step(1.0 - blind, wp.y);
		inside = mix(inside, vec3(0.75, 0.72, 0.66) * (0.9 + 0.1 * step(0.5, fract(wp.y * 30.0))), blind_on);
	}

	// Lobby: a tall glazed ground floor with its own deep room.
	vec2 lf = vec2(fract(across / 4.0), up / lobby_h);
	vec3 lr = vec3(dot(rd, tdir) / 4.0, rd.y / lobby_h, dot(rd, -nrm_l) / 8.0);
	float lobby_glass = lobby * step(0.06, lf.x) * step(lf.x, 0.94) * step(0.04, lf.y) * step(lf.y, 0.82);
	vec3 lobby_in = vec3(0.0);
	if (lobby_glass > 0.0) {
		float ld;
		lobby_in = room(lf, lr, hash(vec2(floor(across / 4.0), seed)), ld) * 1.1;
	}

	float is_glass = max(in_win, lobby_glass);
	vec3 view_in = mix(inside, lobby_in, lobby_glass);

	// Wall between the windows.
	vec3 wallc = tower ? mix(vec3(0.14, 0.15, 0.16), glass * 0.9 + vec3(0.03), step(0.08, f.y) * step(f.y, 0.94))   // spandrel / mullion
			: tint;
	// brick coursing on brick facades
	float brick = step(0.55, mpick) * step(mpick, 0.8);
	vec2 bq = vec2(across / 0.24 + step(0.5, fract(up / 0.15)) * 0.5, up / 0.075);
	float mortar = max(step(0.9, fract(bq.x)), step(0.85, fract(bq.y)));
	wallc *= mix(1.0, 0.82 + 0.3 * mortar, brick * smoothstep(60.0, 20.0, dist));
	// a slab ledge at every floor (concrete) and a lighter lobby band
	float ledge = tower ? 0.0 : (1.0 - step(0.06, f.y)) * (1.0 - lobby);
	wallc = mix(wallc, tint * 1.12, ledge);
	// window surrounds: a dark frame, a deep reveal shadow under the lintel, a stone sill
	vec2 de = min(f - w0, w1 - f);
	float frame = in_win * (1.0 - step(0.035, min(de.x * bay, de.y * floor_h)));
	float near_win = step(w0.x - 0.03, f.x) * step(f.x, w1.x + 0.03) * (1.0 - top) * (1.0 - lobby) * (tower ? 0.0 : 1.0);
	float sill = near_win * step(w0.y - 0.04, f.y) * step(f.y, w0.y) * (1.0 - in_win);
	float lintel = in_win * (1.0 - smoothstep(0.0, 0.07, w1.y - f.y)) * (tower ? 0.0 : 1.0);

	vec3 col = wallc;
	// rain streaks: darker vertical runs under the sills, and overall facade weathering
	float streak = texture(noise_tex, vec2(across * 0.9, up * 0.015) + seed * 3.0).r;
	float under = near_win * smoothstep(w0.y, w0.y - 0.6, f.y) * step(0.0, f.y) ;
	col *= 1.0 - (0.25 * under * smoothstep(0.45, 0.8, streak) + 0.12 * smoothstep(0.4, 0.9, n_big)) * (1.0 - float(tower) * 0.7);
	col *= mix(0.72, 1.0, smoothstep(0.0, 4.0, up));                // dirt at the base
	col = mix(col, tint * 1.05, sill);
	// balcony: slab edge and a railing with balusters in front of every other bay
	float b_slab = balc_bay * (1.0 - step(0.07, f.y));
	float b_rail = balc_bay * step(0.07, f.y) * step(f.y, 0.36);
	float baluster = step(0.75, fract(across * 7.0));
	float rail_top = step(0.33, f.y);
	col = mix(col, tint * 1.2, b_slab);

	// The glass: the room in it (darker than outside in daylight) plus the
	// real reflection of the sky, which the renderer adds through low roughness.
	float day_in = mix(0.05, 0.0, night);   // rooms seen by daylight: a faint hint, no glow
	vec3 glass_alb = tower ? glass : glass * 0.25;
	vec3 albedo = mix(col, glass_alb, is_glass);
	albedo = mix(albedo, vec3(0.06, 0.065, 0.07), frame);
	albedo = mix(albedo, vec3(0.04), lintel * 0.6);
	float rail = b_rail * max(baluster, rail_top);
	albedo = mix(albedo, vec3(0.08, 0.085, 0.09), rail);
	albedo = mix(albedo, tint * 0.85, top);
	ALBEDO = albedo;
	float glass_now = is_glass * (1.0 - frame) * (1.0 - rail) * (1.0 - top);
	METALLIC = glass_now * (tower ? 0.08 : 0.0) + frame * 0.3;
	ROUGHNESS = mix(0.88 - 0.1 * ledge, mix(0.32, 0.42, fract(seed * 8.3)), glass_now);   // dusty city glass, not mirrors
	SPECULAR = mix(0.3, tower ? 0.4 : 0.35, glass_now);

	// Bent normals: ledges and sills face up/down so the sun lights their top
	// and shades their underside; tower panels tilt a hair each.
	float tilt = 0.0;
	tilt += ledge * mix(-0.9, 0.9, step(0.03, f.y));        // underside down, top up
	tilt += sill * 0.8 + b_slab * mix(-0.9, 0.9, step(0.035, f.y));
	tilt -= lintel * 0.6;
	vec3 wn2 = normalize(wn + wup * tilt);
	if (tower && glass_now > 0.5) {
		vec2 pan = vec2(hash(cell + 3.1 + seed), hash(cell + 7.7 + seed)) - 0.5;
		vec3 side_w = normalize(cross(wup, wn));
		wn2 = normalize(wn + (wup * pan.y + side_w * pan.x) * 0.05);
	}
	NORMAL = normalize((VIEW_MATRIX * vec4(wn2, 0.0)).xyz);

	// Night: rooms lit at random (whole floors of some), warm or cool white;
	// the lobby glows; architectural light under the parapet of some.
	vec3 em = view_in * day_in * (1.0 - frame) * is_glass * (1.0 - rail);     // daylight inside
	// By day none of this is lit, and behind a wall there is nothing to light.
	if (lights > 0.0) {
		if (in_win > 0.0) {
			float h = hash(cell + floor(seed * 97.0));
			float floor_on = step(0.55, hash(vec2(cell.y, seed * 31.0)));
			float lit = step(mix(0.8, 0.55, floor_on), h);
			vec3 office = mix(vec3(1.0, 0.84, 0.6), vec3(0.8, 0.9, 1.0), step(0.6, hash(cell.yx + seed)));
			vec3 room_light = inside * office * lit * (0.7 + 0.6 * hash(cell * 1.7)) * (1.0 - blind_on * 0.4);
			em += room_light * in_win * (1.0 - frame) * lights;
		}
		if (lobby_glass > 0.0) {
			float shop = step(0.4, hash(vec2(floor(across / 8.0), seed * 5.0)));
			em += lobby_in * vec3(1.0, 0.85, 0.65) * lobby_glass * shop * 0.7 * lights;
		}
		vec3 crown_col = mix(vec3(1.0, 0.9, 0.75), hue(cust.b), step(0.8, fract(seed * 7.1)) * 0.7);
		em += crown_col * smoothstep(size.y - 2.4, size.y - 2.0, up) * (1.0 - top) * 1.1 * night * step(0.55, fract(seed * 4.3));
	}
	EMISSION = em;
	}
	}
}
// (warm-up: game._warm_up draws this as a MultiMesh)
