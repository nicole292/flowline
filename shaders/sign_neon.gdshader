shader_type spatial;
// Neon signs on the city buildings (assets/env/signs/neon.png): additive,
// so the black of the image adds nothing and only the tubes and their halo
// show. Off by day, bright at night. INSTANCE_CUSTOM.r = which sign (0..7, 4 x 2).
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;
uniform sampler2D atlas : source_color, filter_linear_mipmap;
uniform float night = 0.0;
varying flat float tile;

void vertex() {
	tile = INSTANCE_CUSTOM.r;
}

void fragment() {
	vec2 cell = vec2(mod(tile, 4.0), floor(tile / 4.0));
	vec2 uv = (clamp(UV, vec2(0.004), vec2(0.996)) + cell) / vec2(4.0, 2.0);
	ALBEDO = texture(atlas, uv).rgb * mix(0.0, 3.0, night);   // unlit tubes are invisible from the road by day
}
// (warm-up: game._warm_up draws this as a MultiMesh)
