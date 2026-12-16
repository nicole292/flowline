shader_type spatial;
render_mode cull_back;
// A plain material for long things that follow the curved highway (barriers,
// rails, posts, lamp columns, tunnels). See bend.gdshaderinc.
#include "res://shaders/bend.gdshaderinc"

// Mipmapped textures (fewer texture reads, no far shimmer); the bias keeps
// the near road and grass as crisp as the full-size texture looked.
const float MIP_BIAS = -1.0;
uniform vec4 albedo : source_color = vec4(1.0);
uniform bool use_tex = false;     // world-space (triplanar) texture, like the concrete
uniform sampler2D albedo_tex : source_color, hint_default_white, repeat_enable, filter_linear_mipmap_anisotropic;
uniform float tex_scale = 0.5;
uniform float roughness_v = 0.8;
uniform float metallic_v = 0.0;
uniform vec4 emission_color : source_color = vec4(0.0, 0.0, 0.0, 1.0);
uniform float emission_energy = 0.0;
uniform float dash_period = 0.0;  // > 0: emission only on part of every period along z (light rows)
uniform float dash_fill = 0.5;
// Tunnel walls: below tile_top (m) light matte panels in one even colour,
// above it darker painted concrete. tile_top < 0: off.
uniform float tile_top = -1.0;
uniform vec4 tile_color : source_color = vec4(0.84, 0.85, 0.83, 1.0);
uniform float tile_z = 1.2;
uniform float tile_y = 0.6;
// Two world-z ranges (from, to with from > to) where whole instances are
// hidden, e.g. lamp columns inside a tunnel. Decided per instance origin.
uniform vec4 hide = vec4(-1e9, 1e9, -1e9, 1e9);

varying vec3 wpos;
varying vec3 wnrm;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	float oz = MODEL_MATRIX[3].z;
	if ((oz <= hide.x && oz >= hide.y) || (oz <= hide.z && oz >= hide.w)) {
		VERTEX = vec3(0.0);
	} else {
		bend_vertex(wpos.z, VERTEX, NORMAL);
	}
}

void fragment() {
	vec3 col = albedo.rgb;
	if (use_tex) {
		vec3 w = abs(wnrm);
		w /= (w.x + w.y + w.z);
		vec3 p = wpos * tex_scale;
		col *= texture(albedo_tex, p.zy, MIP_BIAS).rgb * w.x + texture(albedo_tex, p.xz, MIP_BIAS).rgb * w.y
				+ texture(albedo_tex, p.xy, MIP_BIAS).rgb * w.z;
	}
	float rough = roughness_v;
	if (tile_top > 0.0) {
		if (wpos.y < tile_top) {
			// One even colour: matte painted panels (the glazed tiles, each a
			// different shade with tilted edges, flickered like a mirror).
			vec3 t = tile_color.rgb * 0.78;
			t *= mix(0.82, 1.0, smoothstep(0.0, 0.9, wpos.y));   // a little road grime at the foot
			col = t;
			rough = 0.88;
		} else {
			col *= 0.55;
		}
	}
	ALBEDO = col;
	ROUGHNESS = rough;
	METALLIC = metallic_v;
	float e = emission_energy;
	if (dash_period > 0.0) {
		e *= step(fract(wpos.z / dash_period), dash_fill);
	}
	// Textured surfaces glow with their texture (light bouncing round a lit
	// tunnel), not as a flat colour.
	vec3 tex_k = use_tex ? col / max(albedo.rgb, vec3(0.001)) : vec3(1.0);
	EMISSION = emission_color.rgb * e * tex_k;
}
