shader_type spatial;
// Roadside billboard faces (assets/env/signs/billboards.png, made by
// tools/art/make_signs.py): lit by the sun by day, backlit at night.
// INSTANCE_CUSTOM.r = which ad (0..3 in the 2 x 2 atlas).
uniform sampler2D atlas : source_color, filter_linear_mipmap_anisotropic;
uniform float night = 0.0;
varying flat float tile;

void vertex() {
	tile = INSTANCE_CUSTOM.r;
}

void fragment() {
	vec2 cell = vec2(mod(tile, 2.0), floor(tile / 2.0));
	vec2 uv = (clamp(UV, vec2(0.004), vec2(0.996)) + cell) / 2.0;
	vec3 c = texture(atlas, uv).rgb;
	ALBEDO = c;
	ROUGHNESS = 0.55;
	SPECULAR = 0.3;
	EMISSION = c * night * 0.9;
}
// (warm-up: game._warm_up draws this as a MultiMesh)
