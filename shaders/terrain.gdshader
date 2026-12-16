shader_type spatial;
// Roadside ground: photo grass (ambientCG Grass004, CC0) with large-scale
// colour variation, and a gravel verge (Gravel023) next to the road.
// All periods divide the 1200 m rebase distance.

#include "res://shaders/bend.gdshaderinc"

// Mipmapped textures (fewer texture reads, no far shimmer); the bias keeps
// the near road and grass as crisp as the full-size texture looked.
const float MIP_BIAS = -1.5;
uniform sampler2D grass_tex : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D grass_nrm : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D gravel_tex : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D gravel_nrm : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D noise_tex : repeat_enable, filter_linear_mipmap;
uniform float verge_in = 9.0;   // |x| where gravel starts (inner edge)
uniform float verge_out = 11.5; // |x| where grass takes over
uniform float verge_center = 0.0;
uniform float verge_in2 = -1.0; // optional second verge (other carriageway)
uniform float verge_out2 = -1.0;
uniform float verge_center2 = 0.0;

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	bend_vertex(wpos.z, VERTEX, NORMAL);
}

void fragment() {
	vec2 p = wpos.xz;
	float n1 = texture(noise_tex, p * 0.0125).r;
	float n2 = texture(noise_tex, p * 0.1).r;
	vec3 g = texture(grass_tex, p / 2.0, MIP_BIAS).rgb;
	vec3 g2 = texture(grass_tex, p / 7.5 + vec2(0.4, 0.1), MIP_BIAS).rgb;
	g = mix(g, g2, 0.35);
	// Real grass is darker and cooler than the photo under a midday sun:
	// lush deep-green stretches, a few straw-coloured dry patches, darker
	// clumps and tufts up close, never one flat lime colour.
	g *= vec3(0.78, 0.86, 0.72);
	float n3 = texture(noise_tex, p * 0.55).r;
	vec3 lush = g * vec3(0.8, 0.95, 0.85);
	vec3 dry = mix(g, vec3(0.42, 0.38, 0.26) * (0.8 + 0.4 * n2), 0.55);
	g = mix(lush, g, smoothstep(0.3, 0.6, n1));
	g = mix(g, dry, smoothstep(0.62, 0.85, n1) * 0.8);
	g *= (0.78 + 0.3 * n2) * (0.82 + 0.25 * smoothstep(0.25, 0.75, n3));
	vec3 gr = texture(gravel_tex, p / 1.5, MIP_BIAS).rgb * 0.5;
	float d1 = abs(p.x - verge_center);
	float v = 1.0 - smoothstep(verge_in, verge_out + n2 * 1.5, d1);
	if (verge_in2 > 0.0) {
		float d2 = abs(p.x - verge_center2);
		v = max(v, 1.0 - smoothstep(verge_in2, verge_out2 + n2 * 1.5, d2));
	}
	ALBEDO = mix(g, gr, v);
	NORMAL_MAP = mix(texture(grass_nrm, p / 2.0, MIP_BIAS).rgb, texture(gravel_nrm, p / 1.5, MIP_BIAS).rgb, v);
	ROUGHNESS = 0.95;
	SPECULAR = 0.25;
}
