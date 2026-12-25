shader_type spatial;
// Photo-scanned asphalt (ambientCG Asphalt031, CC0) + procedural markings in
// world space, so the road mesh can follow the player while everything on it
// stays put. Every texture period divides the 1200 m rebase distance.

#include "res://shaders/bend.gdshaderinc"

// Mipmapped textures (fewer texture reads, no far shimmer); the bias keeps
// the near road and grass as crisp as the full-size texture looked.
const float MIP_BIAS = -1.0;
uniform sampler2D albedo_tex : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D normal_tex : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D rough_tex : repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D noise_tex : repeat_enable, filter_linear_mipmap;
uniform float tile = 3.0;
uniform float lane_width = 3.6;
uniform int lanes = 4;
uniform float center_x = 0.0;
uniform float dash_period = 12.0;
uniform float dash_length = 3.0;
uniform float darkness = 0.30;   // fresh, dark asphalt: the cars and lines stand out
uniform float wetness = 0.0;        // night: the road is wet after rain (darker, glossy, puddles, long light reflections)
uniform bool two_way = false;        // solid double centre line between lanes 2 and 3
uniform float lamps = 0.0;           // night: warm light pools under the median lamps
uniform float lamp_x = -6.25;
uniform float lamp_x2 = -11.75;
uniform float lamp_period = 60.0;
uniform float stud_period = 24.0;    // raised reflective road studs (cat's eyes) along the lines
// Tunnels: two world-z ranges (from, to with from > to). Inside, the road is
// out of the daylight and lit by the tunnel's lamp rows.
uniform vec4 tunnels = vec4(-1e9, 1e9, -1e9, 1e9);
// The player's low beams (set by game.gd each frame): x, z of the front
// bumper, the car's yaw, strength (0 = lights off; negative = a bike, one lamp).
global uniform vec4 player_beam;

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;   // straight: markings stay on the lanes
	bend_vertex(wpos.z, VERTEX, NORMAL);
}

float in_tunnel(float z) {
	float a = smoothstep(tunnels.x + 6.0, tunnels.x - 6.0, z) * smoothstep(tunnels.y - 6.0, tunnels.y + 6.0, z);
	float b = smoothstep(tunnels.z + 6.0, tunnels.z - 6.0, z) * smoothstep(tunnels.w - 6.0, tunnels.w + 6.0, z);
	return max(a, b);
}

// fw: how much of the road one pixel covers sideways (the same for every line).
float line_mask(float d, float half_w, float fw) {
	return 1.0 - smoothstep(half_w - fw, half_w + fw, abs(d));
}

void fragment() {
	vec2 p = wpos.xz;
	vec2 uv = p / tile;
	vec3 a1 = texture(albedo_tex, uv, MIP_BIAS).rgb;
	vec3 a2 = texture(albedo_tex, uv * 0.37 + vec2(0.31, 0.17), MIP_BIAS).rgb;
	float big = texture(noise_tex, p * 0.02).r;
	float mid = texture(noise_tex, p * 0.15).r;
	vec3 asphalt = mix(a1, a2, 0.4) * darkness * (0.78 + 0.38 * big) * (0.92 + 0.12 * mid);
	asphalt *= vec3(0.98, 0.99, 1.02);

	float lx_road = p.x - center_x;
	float half_road = lane_width * float(lanes) * 0.5;
	// Repair patches: darker, smoother rectangles of newer asphalt.
	float patch_n = texture(noise_tex, vec2(floor(lx_road / lane_width) * 0.37, floor(p.y / 20.0) * 0.25)).r;
	float patch = step(0.72, patch_n) * step(abs(lx_road), half_road);
	asphalt = mix(asphalt, asphalt * 0.9, patch);   // subtle: newer, a shade darker
	// Polished, darker tyre tracks and an oily centre stripe in each lane.
	float lx = mod(lx_road + half_road, lane_width) - lane_width * 0.5;
	float in_road = step(abs(lx_road), half_road);
	float track = smoothstep(0.45, 0.0, abs(abs(lx) - 0.86)) * in_road;
	float oil = smoothstep(0.35, 0.0, abs(lx)) * in_road;
	asphalt *= 1.0 - 0.16 * track - 0.08 * oil * mid;
	// (No crack sealing or painted skid marks: the user read them as a broken road.)
	float rough = texture(rough_tex, uv, MIP_BIAS).r * 0.25 + 0.68 - 0.12 * track - 0.06 * patch;

	// Rumble strips on the shoulders, just outside the edge lines: milled
	// grooves across the asphalt (dark ribs and a ridged normal).
	float sh = abs(lx_road) - half_road;
	float rumble = step(0.05, sh) * step(sh, 0.62);
	float rib = smoothstep(0.08, 0.0, abs(mod(p.y, 0.5) - 0.25) - 0.06);
	asphalt *= 1.0 - 0.32 * rumble * rib;

	// Edge lines: solid and wide, yellow by the median, white on the outside.
	float paint = 0.0;
	vec2 px = fwidth(p);
	float fwx = max(px.x, 0.0005);
	float edge_l = line_mask(lx_road + half_road - 0.25, 0.11, fwx);
	float edge_r = line_mask(lx_road - half_road + 0.25, 0.11, fwx);
	paint = max(edge_l, edge_r);
	float zz = mod(p.y, dash_period);
	float fwz = max(px.y, 0.001);
	float dash = smoothstep(0.0, fwz, zz) * (1.0 - smoothstep(dash_length - fwz, dash_length + fwz, zz));
	// Only the nearest line between two lanes can reach this pixel (two-way road:
	// the solid double line in the middle, or the dashed line beside it).
	float line_k = clamp(floor((lx_road + half_road) / lane_width + 0.5), 1.0, float(lanes) - 1.0);
	float line_d = abs(lx_road + half_road - line_k * lane_width);
	if (two_way) {
		paint = max(paint, line_mask(abs(lx_road) - 0.17, 0.065, fwx));
		paint = max(paint, line_mask(abs(lx_road) - lane_width, 0.075, fwx) * dash);
	} else {
		paint = max(paint, line_mask(line_d, 0.075, fwx) * dash);
	}
	// Lightly worn paint: a little aggregate shows through.
	paint *= smoothstep(0.0, 0.4, a1.r * 0.8 + mid * 0.5);
	vec3 line_col = mix(vec3(0.9, 0.9, 0.87), vec3(0.95, 0.68, 0.08), edge_l / max(paint, 0.001) * step(0.001, paint));

	// Road studs: small raised reflectors in the gaps between the dashes
	// and along both edge lines. By day white/amber dots; at night (lamps > 0)
	// they catch the headlights and glow far down the road.
	float sz = mod(p.y + stud_period * 0.5 - dash_length - 1.5, stud_period) - stud_period * 0.5;
	float sy = 1.0 - smoothstep(0.07, 0.07 + fwz, abs(sz));
	float amber = line_mask(lx_road + half_road - 0.48, 0.06, fwx) * sy;
	float sr = line_mask(lx_road - half_road + 0.48, 0.06, fwx) * sy;
	float stud = max(line_mask(line_d, 0.065, fwx) * sy, max(amber, sr));

	vec3 col = mix(asphalt, line_col, paint);
	vec3 stud_col = mix(vec3(0.85, 0.85, 0.8), vec3(1.0, 0.6, 0.05), amber);
	col = mix(col, stud_col, stud);
	float shoulder = smoothstep(half_road - 0.1, half_road + 0.05, abs(lx_road));
	col *= mix(1.0, 1.08, shoulder);
	float tun = in_tunnel(p.y);
	// Wet road: water darkens the asphalt and fills the low spots (puddles,
	// worn tyre tracks) with mirror-smooth water. Paint stays brighter.
	float puddle = smoothstep(0.5, 0.6, big * 0.7 + mid * 0.45 + track * 0.12) * wetness * (1.0 - tun);
	float wet = wetness * (1.0 - tun);
	col *= mix(1.0, mix(0.62, 0.85, paint), wet);
	col *= 1.0 - 0.35 * puddle;
	ALBEDO = col * mix(1.0, 0.3, tun);
	if (tun > 0.0) {
		// warm pools from the lamp rows above each lane edge
		float pool = 0.55 + 0.45 * smoothstep(0.0, 1.0, abs(lx_road) / half_road);
		EMISSION = col * tun * pool * vec3(1.0, 0.82, 0.6) * 1.3;
	}
	if (lamps > 0.0 && tun < 0.5) {
		float dz = mod(p.y + lamp_period * 0.5, lamp_period) - lamp_period * 0.5;
		// Each median column lights the whole carriageway, brightest under the
		// lamp, the way real highway lighting does (it reached only the lane
		// next to the median: the rest of the road was black at night).
		float pool = exp(-pow((p.x - lamp_x) / 7.5, 2.0) - pow(dz / 17.0, 2.0));
		pool += exp(-pow((p.x - lamp_x2) / 7.5, 2.0) - pow(dz / 17.0, 2.0));
		pool += 0.18;   // spill between the columns
		EMISSION += col * pool * lamps * vec3(1.0, 0.8, 0.6) * 4.0;
		// On the wet road each lamp also shows as a long, narrow reflection
		// stretched towards the viewer, brightest in the puddles.
		float dzr = mod(p.y + lamp_period * 0.5 - 14.0, lamp_period) - lamp_period * 0.5;
		float streak = exp(-pow((p.x - lamp_x) / 0.9, 2.0) - pow(dzr / 16.0, 2.0));
		streak += exp(-pow((p.x - lamp_x2) / 0.9, 2.0) - pow(dzr / 16.0, 2.0));
		EMISSION += vec3(1.0, 0.66, 0.32) * streak * lamps * wet * (0.35 + 0.9 * puddle) * (0.6 + 0.6 * mid);
	}
	// The player's low beams, lit like real light on the surface (it scales
	// the surface colour, so white paint lights up and dark asphalt only a
	// little; no glowing patch drawn on top). A low beam has a sharp cutoff:
	// the road starts to light a few metres ahead of the bumper, is fairly
	// even out to 10-15 m, then fades; the kerb side reaches further. The two
	// lamps show as two lobes close up and merge further out.
	if (player_beam.w != 0.0) {
		vec2 d = p - player_beam.xy;
		float s = sin(player_beam.z), c = cos(player_beam.z);
		float ahead = -(d.x * s + d.y * c);
		float side = d.x * c - d.y * s;
		float reach = ahead * mix(1.15, 0.85, smoothstep(-2.5, 2.5, side));
		float along = smoothstep(0.8, 6.5, ahead) * exp(-pow(max(reach - 9.0, 0.0) / 20.0, 2.0));
		float hw = 0.55 + ahead * 0.3;
		float lamp = player_beam.w > 0.0 ? 0.72 : 0.0;
		float lobes = exp(-pow((side - lamp) / hw, 2.0)) + exp(-pow((side + lamp) / hw, 2.0));
		float spread = min(lobes, 1.25) / 1.25;
		float beam_pool = along * spread * abs(player_beam.w) * (1.0 - 0.6 * tun);
		// The puddles are painted darker; in the beam they get a little extra
		// so the lit road reads as one even pool, not a blotchy pattern.
		beam_pool *= 1.0 + 0.4 * puddle;
		EMISSION += col * beam_pool * vec3(1.0, 0.95, 0.86) * 6.5;
	}
	// Retro-reflection at night: road paint has glass beads in it that send
	// headlight back to the driver, so the lines stay bright a long way
	// ahead (the road's shape is readable in the dark); studs glow.
	float cam_d = length(wpos - CAMERA_POSITION_WORLD);
	float beam = smoothstep(220.0, 30.0, cam_d);
	EMISSION += (stud_col * stud * 2.2 + line_col * paint * (0.05 + 0.55 * beam)) * lamps * (1.0 - tun);
	NORMAL_MAP = texture(normal_tex, uv, MIP_BIAS).rgb;
	NORMAL_MAP = mix(NORMAL_MAP, vec3(0.5, 0.5 + 0.35 * sin(p.y * 12.566), 1.0), rumble * 0.8);
	// Grain detail fades out with distance: far away (and at grazing angles)
	// a full-strength normal map turns into sparkling noise.
	float near_detail = 1.0 - smoothstep(0.02, 0.12, length(px) / tile);
	NORMAL_MAP_DEPTH = mix(0.15, 0.7, near_detail) * mix(1.0, 0.3, paint);
	ROUGHNESS = mix(mix(mix(max(rough, 0.78), 0.55, paint), 0.3, stud), mix(0.32, 0.04, puddle), wet);
	SPECULAR = mix(0.35, 0.6, wet);
	NORMAL_MAP_DEPTH *= 1.0 - 0.85 * puddle;   // standing water is flat
}
